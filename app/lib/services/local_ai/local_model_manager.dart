import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import 'local_ai_native_channel.dart';
import 'local_model_manifest.dart';

enum LocalBundleInstallState { notInstalled, partial, installed }

class LocalBundleStatus {
  final String bundleId;
  final LocalBundleInstallState state;
  final int installedBytes;
  final int partialBytes;
  final int totalBytes;

  const LocalBundleStatus({
    required this.bundleId,
    required this.state,
    required this.installedBytes,
    required this.partialBytes,
    required this.totalBytes,
  });
}

class LocalDownloadProgress {
  final String bundleId;
  final String currentFileName;
  final int fileIndex;
  final int fileCount;
  final int bytesReceived;
  final int bytesTotal;
  final bool verifyingChecksum;

  const LocalDownloadProgress({
    required this.bundleId,
    required this.currentFileName,
    required this.fileIndex,
    required this.fileCount,
    required this.bytesReceived,
    required this.bytesTotal,
    this.verifyingChecksum = false,
  });

  double get fraction {
    if (bytesTotal <= 0) return 0.0;
    return (bytesReceived / bytesTotal).clamp(0.0, 1.0);
  }
}

class LocalBundlePaths {
  final String ditPath;
  final String textEncoderPath;
  final String vaePath;

  const LocalBundlePaths({
    required this.ditPath,
    required this.textEncoderPath,
    required this.vaePath,
  });
}

class LocalModelChecksumException implements Exception {
  final String artifactPath;
  final String expected;
  final String actual;

  const LocalModelChecksumException(this.artifactPath, this.expected, this.actual);

  @override
  String toString() => 'SHA256 mismatch for $artifactPath';
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

String _computeSha256Sync(String filePath) {
  final sink = _DigestSink();
  final input = sha256.startChunkedConversion(sink);
  final raf = File(filePath).openSync(mode: FileMode.read);
  try {
    final buf = Uint8List(1024 * 1024);
    while (true) {
      final read = raf.readIntoSync(buf);
      if (read <= 0) break;
      input.add(buf.sublist(0, read));
    }
  } finally {
    raf.closeSync();
  }
  input.close();
  return sink.value?.toString().toLowerCase() ?? '';
}

class LocalModelManager {
  final Future<Directory> Function()? _rootDirProvider;
  final Dio _dio;
  final Future<bool> Function(String path)? _excludeBackupHook;

  LocalModelManager({
    Future<Directory> Function()? rootDirProvider,
    Dio? dio,
    Future<bool> Function(String path)? excludeBackupHook,
  })  : _rootDirProvider = rootDirProvider,
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(minutes: 10),
                followRedirects: true,
                maxRedirects: 8,
              ),
            ),
        _excludeBackupHook = excludeBackupHook;

  Future<Directory> modelsRootDir() async {
    final base = _rootDirProvider != null
        ? await _rootDirProvider()
        : Directory('${(await getApplicationSupportDirectory()).path}/local_ai_models');
    if (!base.existsSync()) {
      base.createSync(recursive: true);
    }
    return base;
  }

  File _artifactFile(Directory root, String repoPath) => File('${root.path}/$repoPath');

  File _partialFile(Directory root, LocalArtifactSpec spec) =>
      File('${root.path}/.partial/${spec.id}.part');

  Future<LocalModelManifest> refreshManifest({
    String? manifestUrl,
    bool throwOnError = false,
  }) async {
    try {
      final res = await _dio.get<Object?>(
        manifestUrl ?? LocalModelManifest.defaultManifestUrl,
        options: Options(
          receiveTimeout: const Duration(seconds: 12),
          responseType: ResponseType.json,
        ),
      );
      final data = res.data;
      if (data is Map) {
        final parsed = LocalModelManifest.fromModelInfoJson(
          data.map((k, v) => MapEntry(k.toString(), v)),
        );
        if (parsed.bundles.isNotEmpty && parsed.artifactsByPath.isNotEmpty) {
          return parsed;
        }
      } else if (data is String && data.isNotEmpty) {
        final decoded = jsonDecode(data);
        if (decoded is Map) {
          final parsed = LocalModelManifest.fromModelInfoJson(
            decoded.map((k, v) => MapEntry(k.toString(), v)),
          );
          if (parsed.bundles.isNotEmpty && parsed.artifactsByPath.isNotEmpty) {
            return parsed;
          }
        }
      }
      if (throwOnError) {
        throw StateError('manifest_invalid');
      }
    } catch (e) {
      if (throwOnError) rethrow;
    }
    return LocalModelManifest.embeddedFallback();
  }

  Future<Map<String, LocalBundleStatus>> inspectAll(LocalModelManifest manifest) async {
    if (kIsWeb) return const {};
    final root = await modelsRootDir();
    final out = <String, LocalBundleStatus>{};

    for (final bundle in manifest.bundles) {
      final specs = manifest.artifactsForBundle(bundle);
      var installedCount = 0;
      var installedBytes = 0;
      var partialBytes = 0;
      var totalBytes = 0;

      for (final spec in specs) {
        totalBytes += spec.bytes;
        final finalFile = _artifactFile(root, spec.repoPath);
        if (finalFile.existsSync() && finalFile.lengthSync() == spec.bytes) {
          installedCount++;
          installedBytes += spec.bytes;
        } else {
          final partFile = _partialFile(root, spec);
          if (partFile.existsSync()) {
            partialBytes += partFile.lengthSync();
          }
        }
      }

      LocalBundleInstallState state;
      if (specs.isNotEmpty && installedCount == specs.length) {
        state = LocalBundleInstallState.installed;
      } else if (installedBytes > 0 || partialBytes > 0) {
        state = LocalBundleInstallState.partial;
      } else {
        state = LocalBundleInstallState.notInstalled;
      }

      out[bundle.id] = LocalBundleStatus(
        bundleId: bundle.id,
        state: state,
        installedBytes: installedBytes,
        partialBytes: partialBytes,
        totalBytes: totalBytes,
      );
    }

    return out;
  }

  Future<int> computeDiskUsageBytes(LocalModelManifest manifest) async {
    if (kIsWeb) return 0;
    final root = await modelsRootDir();
    var total = 0;
    for (final spec in manifest.artifactsByPath.values) {
      final f = _artifactFile(root, spec.repoPath);
      if (f.existsSync()) {
        total += f.lengthSync();
      }
      final pf = _partialFile(root, spec);
      if (pf.existsSync()) {
        total += pf.lengthSync();
      }
    }
    return total;
  }

  Future<int> remainingDownloadBytes(LocalModelManifest manifest, String bundleId) async {
    if (kIsWeb) return 0;
    final bundle = manifest.bundleById(bundleId);
    if (bundle == null) return 0;
    final root = await modelsRootDir();
    var remaining = 0;
    for (final spec in manifest.artifactsForBundle(bundle)) {
      final finalFile = _artifactFile(root, spec.repoPath);
      if (finalFile.existsSync() && finalFile.lengthSync() == spec.bytes) {
        continue;
      }
      final partFile = _partialFile(root, spec);
      final partLen = partFile.existsSync() ? partFile.lengthSync() : 0;
      final needed = spec.bytes - (partLen <= spec.bytes ? partLen : 0);
      if (needed > 0) {
        remaining += needed;
      }
    }
    return remaining;
  }

  Future<LocalBundlePaths?> resolveInstalledPaths(LocalModelManifest manifest, String bundleId) async {
    if (kIsWeb) return null;
    final bundle = manifest.bundleById(bundleId);
    if (bundle == null) return null;
    final root = await modelsRootDir();
    final ditSpec = manifest.artifactsByPath[bundle.ditPath];
    final teSpec = manifest.artifactsByPath[bundle.textEncoderPath];
    final vaeSpec = manifest.artifactsByPath[bundle.vaePath];
    if (ditSpec == null || teSpec == null || vaeSpec == null) return null;

    final ditF = _artifactFile(root, ditSpec.repoPath);
    final teF = _artifactFile(root, teSpec.repoPath);
    final vaeF = _artifactFile(root, vaeSpec.repoPath);

    if (!ditF.existsSync() || ditF.lengthSync() != ditSpec.bytes) return null;
    if (!teF.existsSync() || teF.lengthSync() != teSpec.bytes) return null;
    if (!vaeF.existsSync() || vaeF.lengthSync() != vaeSpec.bytes) return null;

    return LocalBundlePaths(
      ditPath: ditF.path,
      textEncoderPath: teF.path,
      vaePath: vaeF.path,
    );
  }

  Future<LocalBundlePaths> downloadBundle(
    LocalModelManifest manifest,
    String bundleId, {
    required void Function(LocalDownloadProgress progress) onProgress,
    CancelToken? cancelToken,
  }) async {
    final bundle = manifest.bundleById(bundleId);
    if (bundle == null) {
      throw ArgumentError('Unknown bundle: $bundleId');
    }
    final specs = manifest.artifactsForBundle(bundle);
    if (specs.length != 3) {
      throw StateError('Incomplete manifest artifacts for $bundleId');
    }

    final root = await modelsRootDir();
    final exclude = _excludeBackupHook ?? LocalAiNativeChannel.instance.excludeFromBackup;
    await exclude(root.path);

    final totalBytes = specs.fold<int>(0, (acc, s) => acc + s.bytes);
    var completedBaseBytes = 0;

    for (var i = 0; i < specs.length; i++) {
      final spec = specs[i];
      final finalFile = _artifactFile(root, spec.repoPath);
      final fileName = spec.repoPath.split('/').last;

      if (finalFile.existsSync() && finalFile.lengthSync() == spec.bytes) {
        completedBaseBytes += spec.bytes;
        onProgress(
          LocalDownloadProgress(
            bundleId: bundleId,
            currentFileName: fileName,
            fileIndex: i + 1,
            fileCount: specs.length,
            bytesReceived: completedBaseBytes,
            bytesTotal: totalBytes,
          ),
        );
        continue;
      }

      if (finalFile.existsSync()) {
        finalFile.deleteSync();
      }
      finalFile.parent.createSync(recursive: true);

      final partFile = _partialFile(root, spec);
      partFile.parent.createSync(recursive: true);

      await _downloadSingleArtifact(
        manifest: manifest,
        bundleId: bundleId,
        spec: spec,
        partFile: partFile,
        finalFile: finalFile,
        fileIndex: i + 1,
        fileCount: specs.length,
        completedBaseBytes: completedBaseBytes,
        totalBytes: totalBytes,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );

      completedBaseBytes += spec.bytes;
    }

    final resolved = await resolveInstalledPaths(manifest, bundleId);
    if (resolved == null) {
      throw StateError('Downloaded files could not be resolved for $bundleId');
    }
    return resolved;
  }

  Future<void> _downloadSingleArtifact({
    required LocalModelManifest manifest,
    required String bundleId,
    required LocalArtifactSpec spec,
    required File partFile,
    required File finalFile,
    required int fileIndex,
    required int fileCount,
    required int completedBaseBytes,
    required int totalBytes,
    required void Function(LocalDownloadProgress progress) onProgress,
    CancelToken? cancelToken,
  }) async {
    final fileName = spec.repoPath.split('/').last;
    var existingLen = partFile.existsSync() ? partFile.lengthSync() : 0;
    if (existingLen > spec.bytes) {
      partFile.deleteSync();
      existingLen = 0;
    }

    if (existingLen < spec.bytes) {
      final url = manifest.resolveDownloadUrl(spec.repoPath);
      Response<ResponseBody> response;
      try {
        response = await _dio.get<ResponseBody>(
          url,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.stream,
            headers: existingLen > 0 ? {'Range': 'bytes=$existingLen-'} : null,
            validateStatus: (status) =>
                status != null && (status == 200 || status == 206 || status == 416),
          ),
        );
      } on DioException catch (e) {
        if (e.response?.statusCode == 416 && partFile.existsSync()) {
          partFile.deleteSync();
          existingLen = 0;
          response = await _dio.get<ResponseBody>(
            url,
            cancelToken: cancelToken,
            options: Options(
              responseType: ResponseType.stream,
              validateStatus: (status) => status != null && status == 200,
            ),
          );
        } else {
          rethrow;
        }
      }

      if (response.statusCode == 416) {
        if (partFile.existsSync()) {
          partFile.deleteSync();
        }
        existingLen = 0;
        response = await _dio.get<ResponseBody>(
          url,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.stream,
            validateStatus: (status) => status != null && status == 200,
          ),
        );
      }

      final isPartialAppend = response.statusCode == 206 && existingLen > 0;
      var receivedForFile = isPartialAppend ? existingLen : 0;
      final sink = partFile.openWrite(
        mode: isPartialAppend ? FileMode.append : FileMode.write,
      );

      var lastUiTick = DateTime.fromMillisecondsSinceEpoch(0);
      try {
        final stream = response.data?.stream;
        if (stream == null) {
          throw StateError('Empty response stream for $fileName');
        }
        await for (final chunk in stream) {
          if (cancelToken?.isCancelled == true) {
            throw DioException.requestCancelled(
              requestOptions: response.requestOptions,
              reason: 'cancelled',
            );
          }
          sink.add(chunk);
          receivedForFile += chunk.length;
          final now = DateTime.now();
          if (now.difference(lastUiTick).inMilliseconds >= 120 ||
              receivedForFile >= spec.bytes) {
            lastUiTick = now;
            onProgress(
              LocalDownloadProgress(
                bundleId: bundleId,
                currentFileName: fileName,
                fileIndex: fileIndex,
                fileCount: fileCount,
                bytesReceived: completedBaseBytes + receivedForFile,
                bytesTotal: totalBytes,
              ),
            );
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
    }

    onProgress(
      LocalDownloadProgress(
        bundleId: bundleId,
        currentFileName: fileName,
        fileIndex: fileIndex,
        fileCount: fileCount,
        bytesReceived: completedBaseBytes + spec.bytes,
        bytesTotal: totalBytes,
        verifyingChecksum: true,
      ),
    );

    if (spec.bytes > 0 && partFile.lengthSync() != spec.bytes) {
      partFile.deleteSync();
      throw StateError('Size mismatch for $fileName');
    }

    if (spec.sha256.length == 64) {
      final actual = await _computeSha256(partFile, cancelToken: cancelToken);
      if (actual != spec.sha256) {
        partFile.deleteSync();
        throw LocalModelChecksumException(spec.repoPath, spec.sha256, actual);
      }
    }

    if (finalFile.existsSync()) {
      finalFile.deleteSync();
    }
    partFile.renameSync(finalFile.path);
  }

  Future<String> _computeSha256(File file, {CancelToken? cancelToken}) async {
    if (cancelToken?.isCancelled == true) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: file.path),
        reason: 'cancelled',
      );
    }
    final digest = await Isolate.run(() => _computeSha256Sync(file.path));
    if (cancelToken?.isCancelled == true) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: file.path),
        reason: 'cancelled',
      );
    }
    return digest;
  }

  Future<void> deleteBundle(LocalModelManifest manifest, String bundleId) async {
    final target = manifest.bundleById(bundleId);
    if (target == null) return;
    final root = await modelsRootDir();

    for (final path in [target.ditPath, target.textEncoderPath, target.vaePath]) {
      final spec = manifest.artifactsByPath[path];
      if (spec != null) {
        final pf = _partialFile(root, spec);
        if (pf.existsSync()) {
          pf.deleteSync();
        }
      }
    }

    final ditF = _artifactFile(root, target.ditPath);
    if (ditF.existsSync()) {
      ditF.deleteSync();
    }

    final remainingStatuses = await inspectAll(manifest);
    final remainingActive = manifest.bundles.where((b) {
      if (b.id == bundleId) return false;
      if (remainingStatuses[b.id]?.state == LocalBundleInstallState.installed) {
        return true;
      }
      if (_artifactFile(root, b.ditPath).existsSync()) return true;
      final ditSpec = manifest.artifactsByPath[b.ditPath];
      if (ditSpec != null && _partialFile(root, ditSpec).existsSync()) return true;
      return false;
    }).toList();

    final teStillUsed = remainingActive.any((b) => b.textEncoderPath == target.textEncoderPath);
    if (!teStillUsed) {
      final teF = _artifactFile(root, target.textEncoderPath);
      if (teF.existsSync()) {
        teF.deleteSync();
      }
    }

    final vaeStillUsed = remainingActive.any((b) => b.vaePath == target.vaePath);
    if (!vaeStillUsed) {
      final vaeF = _artifactFile(root, target.vaePath);
      if (vaeF.existsSync()) {
        vaeF.deleteSync();
      }
    }
  }
}
