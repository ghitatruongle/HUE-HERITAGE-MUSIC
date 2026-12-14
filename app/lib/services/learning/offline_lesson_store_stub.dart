import 'dart:typed_data';

class OfflineLessonStorageImpl {
  Future<void> writeText(String name, String content) async {}

  Future<String?> readText(String name) async => null;

  Future<bool> writeBytes(String name, Uint8List bytes) async => false;

  Future<Uint8List?> readBytes(String name) async => null;

  Future<bool> hasFile(String name) async => false;

  Future<void> deleteFile(String name) async {}
}
