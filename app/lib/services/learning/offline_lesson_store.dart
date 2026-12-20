import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/lesson.dart';
import 'offline_lesson_store_stub.dart'
    if (dart.library.io) 'offline_lesson_store_io.dart';

class OfflineLessonStore {
  static const String _lessonsKey = 'hue_offline_lessons_v1';
  static const String _detailPrefix = 'hue_offline_lesson_detail_v1_';
  static const String _progressKey = 'hue_offline_progress_v1';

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
              'sample_url': s.sampleUrl,
              'practice_url': s.practiceUrl,
              'audio_url': s.audioUrl,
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
      await _storage.writeText('lessons_index.json', raw);
    } catch (_) {}
  }

  Future<List<Lesson>> loadCachedLessons() async {
    try {
      var raw = await _storage.readText('lessons_index.json');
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

  Future<void> saveLessonDetail(LessonDetail detail) async {
    try {
      final prev = await loadLessonDetail(detail.id);
      if (prev != null) {
        final metaChanged = prev.alignmentMode != detail.alignmentMode ||
            prev.manualAligned != detail.manualAligned ||
            (prev.audioDuration - detail.audioDuration).abs() > 0.1;
        final byIdx = {for (final s in detail.sections) s.index: s};
        final deleted = <int>{};
        for (final oldSec in prev.sections) {
          final nextSec = byIdx[oldSec.index];
          final changed = metaChanged ||
              nextSec == null ||
              (nextSec.start - oldSec.start).abs() > 0.05 ||
              (nextSec.end - oldSec.end).abs() > 0.05 ||
              nextSec.hasSample != oldSec.hasSample ||
              nextSec.sampleUrl != oldSec.sampleUrl ||
              nextSec.practiceUrl != oldSec.practiceUrl ||
              nextSec.sampleRev != oldSec.sampleRev ||
              nextSec.audioUrl != oldSec.audioUrl;
          if (changed) {
            deleted.add(oldSec.index);
            await _storage.deleteFile('sec_${detail.id}_${oldSec.index}.wav');
          }
        }
        if (metaChanged) {
          for (final s in detail.sections) {
            if (deleted.add(s.index)) {
              await _storage.deleteFile('sec_${detail.id}_${s.index}.wav');
            }
          }
        }
      }
      final raw = jsonEncode(_detailToJson(detail));
      await _storage.writeText('detail_${detail.id}.json', raw);
      if (kIsWeb) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('$_detailPrefix${detail.id}', raw);
      }
    } catch (_) {}
  }

  Future<LessonDetail?> loadLessonDetail(String id) async {
    try {
      var raw = await _storage.readText('detail_$id.json');
      if (raw == null || raw.isEmpty) {
        final prefs = await SharedPreferences.getInstance();
        raw = prefs.getString('$_detailPrefix$id');
      }
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return LessonDetail.fromJson(Map<String, dynamic>.from(decoded));
    } catch (_) {
      return null;
    }
  }

  Future<bool> saveSectionAudio(String lessonId, int sectionIndex, Uint8List bytes) async {
    if (bytes.isEmpty) return false;
    return _storage.writeBytes('sec_${lessonId}_$sectionIndex.wav', bytes);
  }

  Future<Uint8List?> loadSectionAudio(String lessonId, int sectionIndex) async {
    return _storage.readBytes('sec_${lessonId}_$sectionIndex.wav');
  }

  Future<bool> hasSectionAudio(String lessonId, int sectionIndex) async {
    return _storage.hasFile('sec_${lessonId}_$sectionIndex.wav');
  }

  Future<int> cachedSectionAudioCount(String lessonId, Iterable<int> indices) async {
    var count = 0;
    for (final idx in indices) {
      if (await hasSectionAudio(lessonId, idx)) {
        count++;
      }
    }
    return count;
  }

  Future<bool> saveFullAudio(String lessonId, Uint8List bytes) async {
    if (bytes.isEmpty) return false;
    return _storage.writeBytes('full_$lessonId.audio', bytes);
  }

  Future<bool> hasFullAudio(String lessonId) async {
    return _storage.hasFile('full_$lessonId.audio');
  }

  Future<Uint8List?> loadFullAudio(String lessonId) async {
    return _storage.readBytes('full_$lessonId.audio');
  }

  Future<void> appendProgress(ProgressEntry entry) async {
    try {
      final current = await loadProgress();
      final next = [entry, ...current].take(120).toList();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _progressKey,
        jsonEncode([
          for (final e in next)
            {
              'lesson_id': e.lessonId,
              'section': e.section,
              'score': e.score,
              'pitch_score': e.pitchScore,
              'rhythm_score': e.rhythmScore,
              'stability_score': e.stabilityScore,
              'created_at': e.createdAt,
            }
        ]),
      );
    } catch (_) {}
  }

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
          .where((e) => lessonId == null || lessonId.isEmpty || e.lessonId == lessonId)
          .toList();
      return out;
    } catch (_) {
      return const [];
    }
  }
}
