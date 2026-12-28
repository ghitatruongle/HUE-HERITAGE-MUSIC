import 'dart:async';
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
  final double bytesPerSecond;
  final int? etaSeconds;
  final double verifyFraction;

  const LocalDownloadProgress({
    required this.bundleId,
    required this.currentFileName,
    required this.fileIndex,
    required this.fileCount,
    required this.bytesReceived,
    required this.bytesTotal,
    this.verifyingChecksum = false,
    this.bytesPerSecond = 0.0,
    this.etaSeconds,
    this.verifyFraction = 0.0,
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
  final List<String> allPaths;

  const LocalBundlePaths({
    required this.ditPath,
    required this.textEncoderPath,
    required this.vaePath,
    this.allPaths = const [],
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

void _sha256IsolateEntry(List<Object> args) {
  final filePath = args[0] as String;
  final sendPort = args[1] as SendPort;
  try {
    final file = File(filePath);
    final total = file.lengthSync();
    final sink = _DigestSink();
    final input = sha256.startChunkedConversion(sink);
    final raf = file.openSync(mode: FileMode.read);
    var processed = 0;
    var lastReported = 0;
    const reportStep = 8 * 1024 * 1024;
    try {
      final buf = Uint8List(1024 * 1024);
      while (true) {
        final read = raf.readIntoSync(buf);
        if (read <= 0) break;
        input.add(buf.sublist(0, read));
        processed += read;
        if (total > 0 && (processed - lastReported >= reportStep || processed >= total)) {
          lastReported = processed;
          sendPort.send(['progress', (processed / total).clamp(0.0, 1.0)]);
        }
      }
    } finally {
      raf.closeSync();
    }
    input.close();
    sendPort.send(['done', sink.value?.toString().toLowerCase() ?? '']);
  } catch (e) {
    sendPort.send(['error', e.toString()]);
  }
}

class LocalModelManager {
  final Future<Directory> Function()? _rootDirProvider;
  final Dio _dio;
  final Future<bool> Function(String path)? _excludeBackupHook;
  final int _maxRetries;
  final Duration _retryBaseDelay;

  LocalModelManager({
    Future<Directory> Function()? rootDirProvider,
    Dio? dio,
    Future<bool> Function(String path)? excludeBackupHook,
    int maxRetries = 4,
    Duration retryBaseDelay = const Duration(seconds: 1),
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
        _excludeBackupHook = excludeBackupHook,
        _maxRetries = maxRetries < 0 ? 0 : maxRetries,
        _retryBaseDelay = retryBaseDelay;

  Future<Directory> modelsRootDir() async {
    final base = _rootDirProvider != null
        ? await _rootDirProvider()
        : Directory('${(await getApplicationSupportDirectory()).path}/local_ai_models');
    if (!base.existsSync()) {
      base.createSync(recursive: true);
    }
    return base;
  }

  File _manifestCacheFile(Directory root) => File('${root.path}/manifest_cache.json');

  Future<LocalModelManifest?> loadCachedManifest() async {
    if (kIsWeb) return null;
    try {
      final root = await modelsRootDir();
      final f = _manifestCacheFile(root);
      if (!f.existsSync()) return null;
      final raw = await f.readAsString();
      if (raw.isEmpty) return null;
      return LocalModelManifest.tryFromJsonString(raw);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCachedManifest(LocalModelManifest manifest) async {
    if (kIsWeb) return;
    try {
      final root = await modelsRootDir();
      final target = _manifestCacheFile(root);
      final tmp = File('${target.path}.tmp');
      await tmp.writeAsString(jsonEncode(manifest.toJson()), flush: true);
      if (target.existsSync()) {
        target.deleteSync();
      }
      tmp.renameSync(target.path);
    } catch (_) {}
  }

  bool _isLegacyModel(String modelId) => modelId.isEmpty || modelId == 'ghm_v1_preview';

  File _artifactFile(
    Directory root,
    LocalArtifactSpec spec, {
    String modelId = '',
    LocalModelManifest? manifest,
  }) {
    final legacyFile = File('${root.path}/${spec.repoPath}');
    final fileName = spec.repoPath.split('/').last;
    if (spec.shared) {
      if (legacyFile.existsSync() && (spec.bytes <= 0 || legacyFile.lengthSync() == spec.bytes)) {
        return legacyFile;
      }
      if (spec.sha256.length == 64) {
        if (manifest != null) {
          for (final other in manifest.artifactsByPath.values) {
            if (other.sha256 == spec.sha256 && other.repoPath != spec.repoPath) {
              final otherLegacy = File('${root.path}/${other.repoPath}');
              if (otherLegacy.existsSync() &&
                  (spec.bytes <= 0 || otherLegacy.lengthSync() == spec.bytes)) {
                return otherLegacy;
              }
            }
          }
        }
        final sharedFile = File('${root.path}/shared/${spec.sha256.substring(0, 16)}_$fileName');
        if (sharedFile.existsSync() && (spec.bytes <= 0 || sharedFile.lengthSync() == spec.bytes)) {
          return sharedFile;
        }
        if (!_isLegacyModel(modelId)) {
          return sharedFile;
        }
      }
      return legacyFile;
    }
    if (!_isLegacyModel(modelId) && !spec.repoPath.startsWith('models/$modelId/')) {
      return File('${root.path}/models/$modelId/${spec.repoPath}');
    }
    return legacyFile;
  }

  File _partialFile(Directory root, LocalArtifactSpec spec) {
    final key = spec.sha256.length == 64 ? 'sha_${spec.sha256.substring(0, 24)}' : spec.id;
    final legacyPart = File('${root.path}/.partial/${spec.id}.part');
    if (legacyPart.existsSync()) {
      return legacyPart;
    }
    return File('${root.path}/.partial/$key.part');
  }

  File _etagFile(File partFile) => File('${partFile.path}.etag');

  String _readEtag(File partFile) {
    try {
      final f = _etagFile(partFile);
      if (!f.existsSync()) return '';
      return f.readAsStringSync().trim();
    } catch (_) {
      return '';
    }
  }

  void _writeEtag(File partFile, Headers headers) {
    try {
      final etag = headers.value('etag')?.trim() ?? '';
      final lastMod = headers.value('last-modified')?.trim() ?? '';
      final token = etag.isNotEmpty ? etag : lastMod;
      if (token.isNotEmpty) {
        _etagFile(partFile).writeAsStringSync(token, flush: true);
      }
    } catch (_) {}
  }

  void _deleteEtag(File partFile) {
    try {
      final f = _etagFile(partFile);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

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
      LocalModelManifest? parsed;
      if (data is Map) {
        final candidate = LocalModelManifest.fromModelInfoJson(
          data.map((k, v) => MapEntry(k.toString(), v)),
        );
        if (candidate.bundles.isNotEmpty && candidate.artifactsByPath.isNotEmpty) {
          parsed = candidate;
        }
      } else if (data is String && data.isNotEmpty) {
        final decoded = jsonDecode(data);
        if (decoded is Map) {
          final candidate = LocalModelManifest.fromModelInfoJson(
            decoded.map((k, v) => MapEntry(k.toString(), v)),
          );
          if (candidate.bundles.isNotEmpty && candidate.artifactsByPath.isNotEmpty) {
            parsed = candidate;
          }
        }
      }
      if (parsed != null) {
        await saveCachedManifest(parsed);
        return parsed;
      }
      if (throwOnError) {
        throw StateError('manifest_invalid');
      }
    } catch (e) {
      if (throwOnError) rethrow;
    }
    final cached = await loadCachedManifest();
    if (cached != null) return cached;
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
        final finalFile = _artifactFile(
          root,
          spec,
          modelId: bundle.modelId,
          manifest: manifest,
        );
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
    final counted = <String>{};
    var total = 0;
    void addFile(File f) {
      if (!f.existsSync()) return;
      if (counted.add(f.path)) {
        total += f.lengthSync();
      }
    }

    for (final bundle in manifest.bundles) {
      for (final spec in manifest.artifactsForBundle(bundle)) {
        addFile(_artifactFile(root, spec, modelId: bundle.modelId, manifest: manifest));
        addFile(_partialFile(root, spec));
      }
    }
    for (final spec in manifest.artifactsByPath.values) {
      addFile(_artifactFile(root, spec, manifest: manifest));
      addFile(_partialFile(root, spec));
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
      final finalFile = _artifactFile(
        root,
        spec,
        modelId: bundle.modelId,
        manifest: manifest,
      );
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

  final _verified = <String,(int,DateTime,DateTime,String)>{};

  Future<bool> _matches(File file, int length, String digest, {CancelToken? cancelToken}) async {
    final stat = await file.stat();
    if(stat.type != FileSystemEntityType.file || stat.size != length) return false;
    if(digest.length != 64) return true;
    final signature = (length,stat.modified,stat.changed,digest);
    if(_verified[file.path] == signature) return true;
    final actual = await _computeSha256(file,cancelToken:cancelToken);
    if(actual != digest) {
      _verified.remove(file.path);
      return false;
    }
    _verified[file.path] = signature;
    return true;
  }

  Future<LocalBundlePaths?> resolveInstalledPaths(LocalModelManifest manifest, String bundleId) async {
    if (kIsWeb) return null;
    final bundle = manifest.bundleById(bundleId);
    if (bundle == null) return null;
    final root = await modelsRootDir();
    final specs = manifest.artifactsForBundle(bundle);
    if (specs.isEmpty) return null;

    final allPaths = <String>[];
    for (final spec in specs) {
      final f = _artifactFile(root, spec, modelId: bundle.modelId, manifest: manifest);
      if (!await _matches(f,spec.bytes,spec.sha256)) {
        return null;
      }
      allPaths.add(f.path);
    }

    String pathFor(String repoPath) {
      if (repoPath.isEmpty) return '';
      final spec = manifest.artifactsByPath[repoPath];
      if (spec == null) return '';
      final f = _artifactFile(root, spec, modelId: bundle.modelId, manifest: manifest);
      return (f.existsSync() && f.lengthSync() == spec.bytes) ? f.path : '';
    }

    final ditPath = pathFor(bundle.ditPath);
    final tePath = pathFor(bundle.textEncoderPath);
    final vaePath = pathFor(bundle.vaePath);
    if (bundle.ditPath.isNotEmpty && ditPath.isEmpty) return null;
    if (bundle.textEncoderPath.isNotEmpty && tePath.isEmpty) return null;
    if (bundle.vaePath.isNotEmpty && vaePath.isEmpty) return null;

    return LocalBundlePaths(
      ditPath: ditPath,
      textEncoderPath: tePath,
      vaePath: vaePath,
      allPaths: allPaths,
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
    if (specs.isEmpty) {
      throw StateError('Incomplete manifest artifacts for $bundleId');
    }

    final root = await modelsRootDir();
    final exclude = _excludeBackupHook ?? LocalAiNativeChannel.instance.excludeFromBackup;
    await exclude(root.path);

    final totalBytes = specs.fold<int>(0, (acc, s) => acc + s.bytes);
    var completedBaseBytes = 0;

    for (var i = 0; i < specs.length; i++) {
      final spec = specs[i];
      final finalFile = _artifactFile(
        root,
        spec,
        modelId: bundle.modelId,
        manifest: manifest,
      );
      final fileName = spec.repoPath.split('/').last;

      if (await _matches(finalFile,spec.bytes,spec.sha256,cancelToken:cancelToken)) {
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

  bool _isTransientError(Object error) {
    if (error is SocketException || error is HttpException || error is TimeoutException) {
      return true;
    }
    if (error is DioException) {
      if (error.type == DioExceptionType.cancel) return false;
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.connectionError ||
          error.type == DioExceptionType.unknown) {
        return true;
      }
      final status = error.response?.statusCode;
      if (status == 429 || status == 500 || status == 502 || status == 503 || status == 504) {
        return true;
      }
    }
    return false;
  }

  bool _contentRangeMatchesOffset(String? header, int expectedStart) {
    if (header == null || header.trim().isEmpty) return true;
    final match = RegExp(r'^bytes\s+(\d+)-(\d+|\*)/(\d+|\*)$', caseSensitive: false)
        .firstMatch(header.trim());
    if (match == null) return false;
    final start = int.tryParse(match.group(1) ?? '');
    return start == expectedStart;
  }

  Future<void> _delayWithCancel(Duration delay, CancelToken? cancelToken) async {
    if (delay <= Duration.zero) return;
    if (cancelToken?.isCancelled == true) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: ''),
        reason: 'cancelled',
      );
    }
    final completer = Completer<void>();
    final timer = Timer(delay, () {
      if (!completer.isCompleted) completer.complete();
    });
    cancelToken?.whenCancel.then((err) {
      timer.cancel();
      if (!completer.isCompleted) completer.completeError(err);
    });
    await completer.future;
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
    final urls = manifest.resolveDownloadUrls(spec.repoPath);
    Object? lastError;

    for (var urlIdx = 0; urlIdx < urls.length; urlIdx++) {
      final url = urls[urlIdx];
      var existingLen = partFile.existsSync() ? partFile.lengthSync() : 0;
      if (existingLen > spec.bytes) {
        partFile.deleteSync();
        _deleteEtag(partFile);
        existingLen = 0;
      }

      if (existingLen < spec.bytes) {
        var urlSucceeded = false;
        for (var attempt = 0; attempt <= _maxRetries; attempt++) {
          if (cancelToken?.isCancelled == true) {
            throw DioException.requestCancelled(
              requestOptions: RequestOptions(path: url),
              reason: 'cancelled',
            );
          }
          existingLen = partFile.existsSync() ? partFile.lengthSync() : 0;
          if (existingLen > spec.bytes) {
            partFile.deleteSync();
            _deleteEtag(partFile);
            existingLen = 0;
          }
          try {
            final savedEtag = existingLen > 0 ? _readEtag(partFile) : '';
            final reqHeaders = <String, dynamic>{
              if (existingLen > 0) 'Range': 'bytes=$existingLen-',
              if (existingLen > 0 && savedEtag.isNotEmpty) 'If-Range': savedEtag,
            };
            Response<ResponseBody> response;
            try {
              response = await _dio.get<ResponseBody>(
                url,
                cancelToken: cancelToken,
                options: Options(
                  responseType: ResponseType.stream,
                  headers: reqHeaders.isNotEmpty ? reqHeaders : null,
                  validateStatus: (status) =>
                      status != null &&
                      (status == 200 ||
                          status == 206 ||
                          status == 416 ||
                          status == 429 ||
                          status == 500 ||
                          status == 502 ||
                          status == 503 ||
                          status == 504),
                ),
              );
            } on DioException catch (e) {
              if (e.response?.statusCode == 416 && partFile.existsSync()) {
                partFile.deleteSync();
                _deleteEtag(partFile);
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

            final code = response.statusCode ?? 0;
            if (code == 429 || code == 500 || code == 502 || code == 503 || code == 504) {
              await response.data?.stream.drain<void>().catchError((_) {});
              throw DioException.badResponse(
                statusCode: code,
                requestOptions: response.requestOptions,
                response: response,
              );
            }

            if (code == 416) {
              if (partFile.existsSync()) {
                partFile.deleteSync();
              }
              _deleteEtag(partFile);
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

            final respCode = response.statusCode ?? 0;
            final contentRange = response.headers.value('content-range');
            final rangeOk = respCode == 206 &&
                existingLen > 0 &&
                _contentRangeMatchesOffset(contentRange, existingLen);
            var receivedForFile = rangeOk ? existingLen : 0;
            final sink = partFile.openWrite(
              mode: rangeOk ? FileMode.append : FileMode.write,
            );
            _writeEtag(partFile, response.headers);

            var lastUiTick = DateTime.now();
            var windowBytes = 0;
            var smoothedBps = 0.0;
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
                windowBytes += chunk.length;
                final now = DateTime.now();
                final dtMs = now.difference(lastUiTick).inMilliseconds;
                if (dtMs >= 120 || receivedForFile >= spec.bytes) {
                  final instBps = dtMs > 0 ? (windowBytes * 1000.0) / dtMs : 0.0;
                  if (instBps > 0) {
                    smoothedBps = smoothedBps <= 0
                        ? instBps
                        : (smoothedBps * 0.65 + instBps * 0.35);
                  }
                  lastUiTick = now;
                  windowBytes = 0;
                  final totalReceived = completedBaseBytes + receivedForFile;
                  final remBytes = totalBytes - totalReceived;
                  final etaSec = (smoothedBps > 1024 && remBytes > 0)
                      ? (remBytes / smoothedBps).ceil()
                      : null;
                  onProgress(
                    LocalDownloadProgress(
                      bundleId: bundleId,
                      currentFileName: fileName,
                      fileIndex: fileIndex,
                      fileCount: fileCount,
                      bytesReceived: totalReceived,
                      bytesTotal: totalBytes,
                      bytesPerSecond: smoothedBps,
                      etaSeconds: etaSec,
                    ),
                  );
                }
              }
              await sink.flush();
              urlSucceeded = true;
              break;
            } finally {
              await sink.close();
            }
          } catch (e) {
            if (e is DioException && e.type == DioExceptionType.cancel) rethrow;
            lastError = e;
            if (attempt < _maxRetries && _isTransientError(e)) {
              final factor = 1 << attempt;
              final delay = _retryBaseDelay * factor;
              await _delayWithCancel(delay, cancelToken);
              continue;
            }
            break;
          }
        }
        if (!urlSucceeded) {
          if (urlIdx + 1 < urls.length) {
            continue;
          }
          if (lastError != null) {
            throw lastError;
          }
          throw StateError('Failed to download $fileName');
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
          verifyFraction: 0.0,
        ),
      );

      if (spec.bytes > 0 && partFile.lengthSync() != spec.bytes) {
        partFile.deleteSync();
        _deleteEtag(partFile);
        lastError = StateError('Size mismatch for $fileName');
        if (urlIdx + 1 < urls.length) {
          continue;
        }
        throw lastError;
      }

      if (spec.sha256.length == 64) {
        final actual = await _computeSha256(
          partFile,
          cancelToken: cancelToken,
          onProgress: (frac) {
            onProgress(
              LocalDownloadProgress(
                bundleId: bundleId,
                currentFileName: fileName,
                fileIndex: fileIndex,
                fileCount: fileCount,
                bytesReceived: completedBaseBytes + spec.bytes,
                bytesTotal: totalBytes,
                verifyingChecksum: true,
                verifyFraction: frac,
              ),
            );
          },
        );
        if (actual != spec.sha256) {
          partFile.deleteSync();
          _deleteEtag(partFile);
          final err = LocalModelChecksumException(spec.repoPath, spec.sha256, actual);
          lastError = err;
          if (urlIdx + 1 < urls.length) {
            continue;
          }
          throw err;
        }
      }

      if (finalFile.existsSync()) {
        finalFile.deleteSync();
      }
      partFile.renameSync(finalFile.path);
      if (spec.sha256.length == 64) {
        final stat = finalFile.statSync();
        _verified[finalFile.path] = (stat.size,stat.modified,stat.changed,spec.sha256);
      }
      _deleteEtag(partFile);
      return;
    }

    if (lastError != null) {
      throw lastError;
    }
    throw StateError('Failed to download $fileName');
  }

  Future<String> _computeSha256(
    File file, {
    CancelToken? cancelToken,
    void Function(double fraction)? onProgress,
  }) async {
    if (cancelToken?.isCancelled == true) {
      throw DioException.requestCancelled(
        requestOptions: RequestOptions(path: file.path),
        reason: 'cancelled',
      );
    }
    final receivePort = ReceivePort();
    final completer = Completer<String>();
    Isolate? isolate;
    var finished = false;

    void cleanup() {
      if (!finished) {
        finished = true;
        receivePort.close();
        isolate?.kill(priority: Isolate.immediate);
        isolate = null;
      }
    }

    isolate = await Isolate.spawn(_sha256IsolateEntry, [file.path, receivePort.sendPort]);
    cancelToken?.whenCancel.then((err) {
      if (!completer.isCompleted) {
        cleanup();
        completer.completeError(err);
      }
    });

    receivePort.listen((message) {
      if (message is List && message.isNotEmpty) {
        final kind = message[0]?.toString() ?? '';
        if (kind == 'progress' && message.length >= 2) {
          final frac = (message[1] as num?)?.toDouble() ?? 0.0;
          onProgress?.call(frac.clamp(0.0, 1.0));
        } else if (kind == 'done' && message.length >= 2) {
          final digest = message[1]?.toString() ?? '';
          cleanup();
          if (!completer.isCompleted) {
            completer.complete(digest);
          }
        } else if (kind == 'error' && message.length >= 2) {
          final msg = message[1]?.toString() ?? 'sha256_failed';
          cleanup();
          if (!completer.isCompleted) {
            completer.completeError(StateError(msg));
          }
        }
      }
    });

    return completer.future;
  }

  Future<void> deleteBundle(LocalModelManifest manifest, String bundleId) async {
    final target = manifest.bundleById(bundleId);
    if (target == null) return;
    final root = await modelsRootDir();

    final remainingStatuses = await inspectAll(manifest);
    final remainingActive = manifest.bundles.where((b) {
      if (b.id == bundleId) return false;
      if (remainingStatuses[b.id]?.state == LocalBundleInstallState.installed) {
        return true;
      }
      if (b.ditPath.isNotEmpty) {
        final ditSpec = manifest.artifactsByPath[b.ditPath];
        if (ditSpec != null) {
          final df = _artifactFile(root, ditSpec, modelId: b.modelId, manifest: manifest);
          if (df.existsSync()) return true;
          final dp = _partialFile(root, ditSpec);
          if (dp.existsSync() && dp.lengthSync() > 0) return true;
        }
      }
      return false;
    }).toList();

    final usedFinalPaths = <String>{};
    final usedPartPaths = <String>{};
    final usedShas = <String>{};
    for (final b in remainingActive) {
      for (final spec in manifest.artifactsForBundle(b)) {
        usedFinalPaths.add(
          _artifactFile(root, spec, modelId: b.modelId, manifest: manifest).path,
        );
        usedPartPaths.add(_partialFile(root, spec).path);
        if (spec.sha256.length == 64) {
          usedShas.add(spec.sha256);
        }
      }
    }

    for (final spec in manifest.artifactsForBundle(target)) {
      final finalF = _artifactFile(root, spec, modelId: target.modelId, manifest: manifest);
      final partF = _partialFile(root, spec);
      final shaReferenced = spec.sha256.length == 64 && usedShas.contains(spec.sha256);
      final finalReferenced = usedFinalPaths.contains(finalF.path) || shaReferenced;
      final partReferenced = usedPartPaths.contains(partF.path) || shaReferenced;

      if (!partReferenced && partF.existsSync()) {
        partF.deleteSync();
        _deleteEtag(partF);
      }
      if (!partReferenced) {
        final legacyPart = File('${root.path}/.partial/${spec.id}.part');
        if (legacyPart.existsSync()) {
          legacyPart.deleteSync();
          _deleteEtag(legacyPart);
        }
      }
      if (!finalReferenced && finalF.existsSync()) {
        finalF.deleteSync();
      }
    }
  }
}
