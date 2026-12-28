import 'package:hue_heritage_music/services/learning/progress_sync.dart';
import 'package:hue_heritage_music/services/recording_controller.dart';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/models/lesson.dart';
import 'package:hue_heritage_music/services/audio_wav_utils.dart';
import 'package:hue_heritage_music/services/learning/offline_lesson_store.dart';
import 'package:hue_heritage_music/services/learning/practice_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('A long rest during a slowed phrase does not end recording', () {
    expect(RecordingController.shouldStopAfterRest(5000, 7, 6, 0.5), isFalse);
    expect(RecordingController.shouldStopAfterRest(5000, 12, 6, 0.5), isTrue);
    expect(RecordingController.shouldStopAfterRest(1000, 14, 6, 0.5), isFalse);
  });
  test('Offline score retries preserve a unique take and send only scores',
      () async {
    SharedPreferences.setMockInitialValues({});
    final store = OfflineLessonStore.scoped('server', 'listener');
    final sync = ProgressSync(store);
    final id = ProgressSync.takeId();
    final entry = ProgressEntry(
        lessonId: 'a',
        section: 0,
        score: 90,
        pitchScore: 88,
        rhythmScore: 93,
        stabilityScore: 92,
        createdAt: DateTime.now().toUtc().toIso8601String(),
        takeId: id,
        pending: true);
    await Future.wait(
        [store.appendProgress(entry), store.appendProgress(entry)]);
    await sync.flush((_) async => throw StateError('offline'),
        active: () => true);
    expect((await store.loadProgress()).single.pending, isTrue);
    var sent = 0;
    for (int i = 0; i < 3; i++) {
      await sync.flush((batch) async {
        sent++;
        expect(
            batch.single.toJson().keys,
            unorderedEquals([
              'lesson_id',
              'section',
              'take_id',
              'score',
              'pitch_score',
              'rhythm_score',
              'stability_score',
              'created_at'
            ]));
        return {id};
      }, active: () => true);
    }
    expect(sent, 1);
    expect((await store.loadProgress()).single.pending, isFalse);
    expect(await OfflineLessonStore.scoped('server', 'other').loadProgress(),
        isEmpty);
  });
  final wav = AudioWavUtils.ensureWavBytes(Uint8List(32000));
  final hash = sha256.convert(wav).toString();
  LessonDetail lesson([int rev = 1]) => LessonDetail.fromJson({
        'id': 'abc',
        'title': 'Test',
        'sections': [
          for (int i = 0; i < 2; i++)
            {
              'index': i,
              'start': i,
              'end': i + 1,
              'duration': 1,
              'sample_rev': i == 0 ? rev : 1,
              'practice_url': '/api/lessons/abc/sections/$i/practice.wav',
              'practice_sha256': hash
            },
        ],
      });
  test('WAV validation rejects damaged content and mismatched revisions', () {
    expect(PracticeAudio.valid(wav, hash), isTrue);
    expect(PracticeAudio.valid(wav.sublist(0, wav.length - 2), ''), isFalse);
    expect(PracticeAudio.valid(wav, '0' * 64), isFalse);
    expect(PracticeAudio.valid(Uint8List(55), ''), isFalse);
    expect(PracticeAudio.publicClip('abc', lesson().sections.first), isTrue);
    expect(PracticeAudio.publicClip('def', lesson().sections.first), isFalse);
  });
  test(
      'Web IndexedDB reopens a guest lesson, isolates scopes and invalidates only changed clips',
      () async {
    SharedPreferences.setMockInitialValues({});
    OfflineLessonStore store(String host, String? name) =>
        OfflineLessonStore.scoped(host, name);
    final guest = store('server-a', null);
    await guest.removeLesson('abc');
    expect(await guest.saveLessonDetail(lesson()), isTrue);
    for (final i in [0, 1]) {
      expect(await guest.saveSectionAudio('abc', i, wav), isTrue);
    }
    final reopened = store('server-a', null);
    expect((await reopened.loadLessonDetail('abc'))?.sections.length, 2);
    expect(await reopened.loadSectionAudio('abc', 0), wav);
    expect(await store('server-b', null).loadLessonDetail('abc'), isNull);
    expect(await store('server-a', 'guest').loadSectionAudio('abc', 0), isNull);
    expect(await reopened.saveSectionAudio('abc', 0, Uint8List(30)), isFalse);
    expect(await reopened.hasSectionAudio('abc', 0), isTrue);
    await reopened.saveLessonDetail(lesson(2));
    expect(await reopened.hasSectionAudio('abc', 0), isFalse);
    expect(await reopened.hasSectionAudio('abc', 1), isTrue);
    await reopened.removeLesson('abc');
    expect(await reopened.loadLessonDetail('abc'), isNull);
    expect(await reopened.hasSectionAudio('abc', 1), isFalse);
  }, skip: !kIsWeb);
}
