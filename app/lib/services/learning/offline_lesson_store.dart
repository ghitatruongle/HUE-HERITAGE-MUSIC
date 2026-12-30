import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/lesson.dart';
import 'practice_audio.dart';
import 'offline_lesson_store_stub.dart'
    if (dart.library.js_interop) 'offline_lesson_store_web.dart'
    if (dart.library.io) 'offline_lesson_store_io.dart';

class OfflineLessonStore {
  final String _scope;
  OfflineLessonStore() : _scope = 'local';
  OfflineLessonStore.scoped(String server, String? user)
      : _scope =
            _digest([server.trim().replaceFirst(RegExp(r'/+$'), ''), user]);

  static String _digest(Object value) => sha256
      .convert(utf8.encode(jsonEncode(value)))
      .toString()
      .substring(0, 32);
  String get _lessonsKey => 'hhm_${_scope}_index';
  String get _progressKey => 'hhm_${_scope}_progress';
  String _key(String id) => '${_scope}_${_digest(id)}';
  String _clip(LessonDetail d, LessonSection s) {
    final revision = _digest([
      d.alignmentMode,
      d.manualAligned,
      d.audioDuration,
      s.start,
      s.end,
      s.duration,
      s.hasSample,
      s.sampleRev,
      s.sampleUrl,
      s.practiceUrl,
      s.practiceSha256,
      s.audioUrl
    ]);
    return '${_key(d.id)}_${s.index}_$revision.wav';
  }

  String _safePath(String path) {
    final uri = Uri.tryParse(path);
    if (uri == null ||
        uri.hasAuthority ||
        uri.hasScheme ||
        uri.hasQuery ||
        uri.hasFragment) {
      return '';
    }
    return path;
  }

  final OfflineLessonStorageImpl _storage = OfflineLessonStorageImpl();

  Map<String, dynamic> _lessonToJson(Lesson l) => {
        'id': l.id,
        'title': l.title,
        'type': l.type,
        'artist': l.artist,
        'mode_system': l.modeSystem,
        'bpm': l.bpm,
        'has_ornaments': l.hasOrnaments,
        'sections': l.sections,
        'lyrics_only': l.lyricsOnly,
      };

  Map<String, dynamic> _detailToJson(LessonDetail d) => {
        'id': d.id,
        'title': d.title,
        'practice_video_id': d.practiceVideoId,
        'reference_video_id': d.referenceVideoId,
        'lyrics': d.lyrics,
        'lyrics_plain': d.plainLyrics,
        'lyrics_with_ornaments': d.ornamentedLyrics,
        'mode_system': d.modeSystem,
        'bpm': d.bpm,
        'alignment_mode': d.alignmentMode,
        'pitch_source': d.pitchSource,
        'manual_aligned': d.manualAligned,
        'audio_duration': d.audioDuration,
        'lyrics_hash': d.lyricsHash,
        'contour': {'times': d.contourTimes, 'f0': d.contourF0},
        'sections': [
          for (final s in d.sections)
            {
              'index': s.index,
              'start': s.start,
              'end': s.end,
              'duration': s.duration,
              'lyrics': s.lyrics,
              'has_sample': s.hasSample,
              'sample_rev': s.sampleRev,
              'sample_url': _safePath(s.sampleUrl),
              'practice_sha256': s.practiceSha256,
              'practice_url': _safePath(s.practiceUrl),
              'audio_url': _safePath(s.audioUrl),
              'line_times': [
                for (final lt in s.lineTimes) {'start': lt.start, 'end': lt.end}
              ],
            }
        ],
      };

  Future<void> saveLessons(List<Lesson> lessons) async {
    try {
      final raw = jsonEncode([for (final l in lessons) _lessonToJson(l)]);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lessonsKey, raw);
      await _storage.writeText('$_lessonsKey.json', raw);
    } catch (_) {}
  }

  Future<List<Lesson>> loadCachedLessons() async {
    try {
      var raw = await _storage.readText('$_lessonsKey.json');
      if (raw == null || raw.isEmpty) {
        final prefs = await SharedPreferences.getInstance();
        raw = prefs.getString(_lessonsKey);
      }
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => Lesson.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  bool needsUpdate = false;

  Future<bool> saveLessonDetail(LessonDetail detail) async {
    try {
      needsUpdate = false;
      final prev = await loadLessonDetail(detail.id);
      final raw = jsonEncode(_detailToJson(detail));
      if (!await _storage.writeText('${_key(detail.id)}.json', raw)) {
        return false;
      }
      if (prev != null) {
        final next = {for (final s in detail.sections) _clip(detail, s)};
        for (final s in prev.sections) {
          final old = _clip(prev, s);
          if (!next.contains(old)) {
            if (await _storage.hasFile(old)) needsUpdate = true;
            await _storage.deleteFile(old);
          }
        }
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<LessonDetail?> loadLessonDetail(String id) async {
    try {
      final raw = await _storage.readText('${_key(id)}.json');
      if (raw == null || raw.isEmpty) return null;
      final detail =
          LessonDetail.fromJson(jsonDecode(raw) as Map<String, dynamic>);
      return detail.id == id ? detail : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> removeLesson(String id) async {
    final detail = await loadLessonDetail(id);
    if (detail == null) return;
    for (final s in detail.sections) {
      await _storage.deleteFile(_clip(detail, s));
    }
    await _storage.deleteFile('${_key(id)}.json');
  }

  Future<(String, String)?> _source(
      String id, int index, LessonDetail? expected) async {
    final d = await loadLessonDetail(id);
    if (d == null) return null;
    final section = d.sections.where((s) => s.index == index).firstOrNull;
    if (section == null || (kIsWeb && !PracticeAudio.publicClip(id, section))) {
      return null;
    }
    final key = _clip(d, section);
    if (expected != null) {
      final original =
          expected.sections.where((s) => s.index == index).firstOrNull;
      if (original == null || _clip(expected, original) != key) return null;
    }
    return (key, section.practiceSha256);
  }

  Future<bool> saveSectionAudio(
      String lessonId, int sectionIndex, Uint8List bytes,
      {LessonDetail? expected}) async {
    final source = await _source(lessonId, sectionIndex, expected);
    if (source == null || !PracticeAudio.valid(bytes, source.$2)) return false;
    if (!await _storage.writeBytes(source.$1, bytes)) return false;
    final saved = await _storage.readBytes(source.$1);
    return saved != null && PracticeAudio.valid(saved, source.$2);
  }

  Future<Uint8List?> loadSectionAudio(String lessonId, int sectionIndex,
      {LessonDetail? expected}) async {
    final source = await _source(lessonId, sectionIndex, expected);
    if (source == null) return null;
    final bytes = await _storage.readBytes(source.$1);
    return bytes != null && PracticeAudio.valid(bytes, source.$2)
        ? bytes
        : null;
  }

  Future<bool> hasSectionAudio(String lessonId, int sectionIndex,
      {LessonDetail? expected}) async {
    return await loadSectionAudio(lessonId, sectionIndex, expected: expected) !=
        null;
  }

  Future<int> cachedSectionAudioCount(String lessonId, Iterable<int> indices,
      {LessonDetail? expected}) async {
    var count = 0;
    for (final idx in indices) {
      if (await hasSectionAudio(lessonId, idx, expected: expected)) {
        count++;
      }
    }
    return count;
  }

  Future<bool> saveFullAudio(String lessonId, Uint8List bytes) async {
    if (bytes.isEmpty) return false;
    return _storage.writeBytes('${_key(lessonId)}.audio', bytes);
  }

  Future<bool> hasFullAudio(String lessonId) async {
    return _storage.hasFile('${_key(lessonId)}.audio');
  }

  Future<Uint8List?> loadFullAudio(String lessonId) async {
    return _storage.readBytes('${_key(lessonId)}.audio');
  }

  static Future<void> _writing = Future.value();

  Future<void> _updateProgress(
      List<ProgressEntry> Function(List<ProgressEntry>) update) {
    final write = _writing.then((_) async {
      final entries = update(await loadProgress());
      final prefs = await SharedPreferences.getInstance();
      final payload = jsonEncode([
        for (final e in entries) e.toLocalJson()
      ]);
      if (!await prefs.setString(_progressKey, payload)) {
        throw StateError('storage_unavailable');
      }
    });
    _writing = write.catchError((_) {});
    return write;
  }

  Future<void> appendProgress(ProgressEntry entry) =>
      _updateProgress((current) {
        final entries = [
          entry,
          ...current
              .where((e) => entry.takeId.isEmpty || e.takeId != entry.takeId)
        ];
        return [
          for (final (i, e) in entries.indexed)
            if (i < 120 || e.pending) e
        ];
      });

  Future<void> acknowledge(List<ProgressEntry> sent, Set<String> ids) =>
      _updateProgress((current) {
        final accepted = {
          for (final e in sent)
            if (ids.contains(e.takeId)) e.takeId: e.createdAt
        };
        return [
          for (final e in current)
            if (e.pending && accepted[e.takeId] == e.createdAt)
              ProgressEntry.fromJson({...e.toLocalJson(), 'pending': false})
            else
              e
        ];
      });

  Future<List<ProgressEntry>> loadProgress({String? lessonId}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_progressKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final out = decoded
          .whereType<Map>()
          .map((m) => ProgressEntry.fromJson(Map<String, dynamic>.from(m)))
          .where((e) =>
              lessonId == null || lessonId.isEmpty || e.lessonId == lessonId)
          .toList();
      return out;
    } catch (_) {
      return const [];
    }
  }
}
