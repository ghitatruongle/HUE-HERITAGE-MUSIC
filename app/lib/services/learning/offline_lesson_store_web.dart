import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

class OfflineLessonStorageImpl {
  Future<web.IDBDatabase> _open() {
    final done = Completer<web.IDBDatabase>();
    final request = web.window.indexedDB.open('hhm-practice-v2', 1);
    request.onupgradeneeded = ((web.Event _) {
      (request.result as web.IDBDatabase).createObjectStore('lessons');
    }).toJS;
    request.onsuccess = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      if (done.isCompleted) {
        db.close();
      } else {
        done.complete(db);
      }
    }).toJS;
    void fail(web.Event _) {
      if (!done.isCompleted) {
        done.completeError(StateError('storage_unavailable'));
      }
    }

    request.onerror = fail.toJS;
    request.onblocked = fail.toJS;
    return done.future;
  }

  Future<Uint8List?> _access(String name,
      {Uint8List? bytes, bool remove = false}) async {
    web.IDBDatabase? db;
    try {
      db = await _open();
      final writing = remove || bytes != null;
      final tx =
          db.transaction('lessons'.toJS, writing ? 'readwrite' : 'readonly');
      final store = tx.objectStore('lessons');
      final request = remove
          ? store.delete(name.toJS)
          : bytes == null
              ? store.get(name.toJS)
              : store.put(bytes.toJS, name.toJS);
      final done = Completer<Uint8List?>();
      tx.onabort = ((web.Event _) {
        if (!done.isCompleted) done.complete(null);
      }).toJS;
      tx.onerror = ((web.Event _) {
        if (!done.isCompleted) done.complete(null);
      }).toJS;
      tx.oncomplete = ((web.Event _) {
        if (done.isCompleted) return;
        try {
          done.complete(
              writing ? bytes : (request.result as JSUint8Array?)?.toDart);
        } catch (_) {
          done.complete(null);
        }
      }).toJS;
      return await done.future;
    } catch (_) {
      return null;
    } finally {
      db?.close();
    }
  }

  Future<bool> writeText(String name, String content) =>
      writeBytes(name, utf8.encode(content));
  Future<String?> readText(String name) async {
    final bytes = await readBytes(name);
    return bytes == null ? null : utf8.decode(bytes);
  }

  Future<bool> writeBytes(String name, Uint8List bytes) async =>
      await _access(name, bytes: bytes) != null;
  Future<Uint8List?> readBytes(String name) => _access(name);
  Future<bool> hasFile(String name) async =>
      (await readBytes(name))?.isNotEmpty == true;
  Future<void> deleteFile(String name) async {
    await _access(name, remove: true);
  }
}
