import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

class OfflineLessonStorageImpl {
  final Future<Directory?> Function()? _dirOverride;

  OfflineLessonStorageImpl([this._dirOverride]);

  Directory? _cachedDir;

  Future<Directory> _baseDir() async {
    if (_cachedDir != null) return _cachedDir!;
    final override = _dirOverride;
    if (override != null) {
      final d = await override();
      if (d != null) {
        if (!d.existsSync()) d.createSync(recursive: true);
        _cachedDir = d;
        return d;
      }
    }
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/offline_lessons');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    _cachedDir = dir;
    return dir;
  }

  String _safeName(String name) {
    return name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  }

  Future<bool> writeText(String name, String content) =>
      writeBytes(name, utf8.encode(content));

  Future<String?> readText(String name) async {
    try {
      final dir = await _baseDir();
      final f = File('${dir.path}/${_safeName(name)}');
      if (!f.existsSync()) return null;
      return f.readAsStringSync();
    } catch (_) {
      return null;
    }
  }

  Future<bool> writeBytes(String name, Uint8List bytes) async {
    try {
      final dir = await _baseDir();
      final f = File('${dir.path}/${_safeName(name)}');
      final temp = await dir.createTemp('pending_');
      try {
        final part = File('${temp.path}/item');
        await part.writeAsBytes(bytes, flush: true);
        if (await part.length() != bytes.length) return false;
        await part.rename(f.path);
        return true;
      } finally {
        await temp.delete(recursive: true);
      }
    } catch (_) {
      return false;
    }
  }

  Future<Uint8List?> readBytes(String name) async {
    try {
      final dir = await _baseDir();
      final f = File('${dir.path}/${_safeName(name)}');
      if (!f.existsSync()) return null;
      return await f.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<bool> hasFile(String name) async {
    try {
      final dir = await _baseDir();
      final f = File('${dir.path}/${_safeName(name)}');
      return f.existsSync() && f.lengthSync() > 0;
    } catch (_) {
      return false;
    }
  }

  Future<void> deleteFile(String name) async {
    try {
      final dir = await _baseDir();
      final f = File('${dir.path}/${_safeName(name)}');
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
}
