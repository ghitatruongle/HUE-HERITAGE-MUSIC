import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/models/heritage_item.dart';
import 'package:hue_heritage_music/models/lesson.dart';
import 'package:hue_heritage_music/services/audio_wav_utils.dart';
import 'package:hue_heritage_music/services/history_service.dart';
import 'package:hue_heritage_music/services/learning/offline_lesson_store.dart';
import 'package:hue_heritage_music/services/local_ai/local_creations_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final temp = Directory.systemTemp.createTempSync('hhm-test');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => temp.path);
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      temp.deleteSync(recursive: true);
    });
  });
  test('Vietnamese search handles decomposed accents and D stroke', () {
    expect(HeritageItem.searchKey('Tứ Đại Cảnh'), 'tu dai canh');
    expect(
        HeritageItem.searchKey('HO\u0300 GIA\u0303 GA\u0323O'), 'ho gia gao');
  });
  test(
      'History and generated tracks stay with the original user across server changes',
      () async {
    final history = HistoryService();
    final store = LocalCreationsStore();
    Future<void> select(String host, String? user) async {
      await history.selectAccount(host, user);
      await store.selectAccount(host, user);
    }

    await select('host', 'a');
    await history.add(HistoryEntry(
        id: 'one',
        kind: 'practice',
        title: 'Test',
        status: 'done',
        at: DateTime.now()));
    final support =
        await const MethodChannel('plugins.flutter.io/path_provider')
            .invokeMethod<String>('getApplicationSupportPath');
    final dir = Directory('$support/${store.directoryName}')
      ..createSync(recursive: true);
    File('${dir.path}/example.wav')
        .writeAsBytesSync(AudioWavUtils.ensureWavBytes(Uint8List(32000)));
    await store.refresh();
    expect(store.entries, hasLength(1));
    for (final (host, user) in [
      ('host', null),
      ('host', 'b'),
      ('different', 'a')
    ]) {
      await select(host, user);
      expect(store.entries, isEmpty);
      expect(history.entries, isEmpty);
    }
    await select('host', 'a');
    expect(store.entries, hasLength(1));
    expect(history.entries, hasLength(1));
  });
  test(
      'Native guest cache handles partial downloads, stale writes, corruption and removal',
      () async {
    final guest = OfflineLessonStore.scoped('host', null);
    final audio = AudioWavUtils.ensureWavBytes(Uint8List(32000));
    LessonDetail detail(int rev) => LessonDetail.fromJson({
          'id': 'demo',
          'sections': [
            for (final i in [0, 1])
              {
                'index': i,
                'start': i,
                'end': i + 1,
                'sample_rev': i == 0 ? rev : 0,
                'practice_url': '/api/lessons/demo/sections/$i/practice.wav'
              },
          ]
        });
    final first = detail(1);
    expect(await guest.saveLessonDetail(first), isTrue);
    expect(await guest.saveSectionAudio('demo', 0, audio), isTrue);
    final reopened = OfflineLessonStore.scoped('host', null);
    expect(await reopened.cachedSectionAudioCount('demo', [0, 1]), 1);
    expect(await reopened.saveSectionAudio('demo', 1, audio), isTrue);
    expect(await reopened.cachedSectionAudioCount('demo', [0, 1]), 2);
    expect(
        await OfflineLessonStore.scoped('host', 'member')
            .loadLessonDetail('demo'),
        isNull);
    expect(await reopened.saveLessonDetail(detail(2)), isTrue);
    expect(reopened.needsUpdate, isTrue);
    expect(await guest.saveSectionAudio('demo', 0, audio, expected: first),
        isFalse);
    expect(await reopened.cachedSectionAudioCount('demo', [0, 1]), 1);
    final support =
        await const MethodChannel('plugins.flutter.io/path_provider')
            .invokeMethod<String>('getApplicationSupportPath');
    final wav = Directory('$support/offline_lessons')
        .listSync()
        .whereType<File>()
        .singleWhere((f) => f.path.endsWith('.wav'));
    wav.writeAsBytesSync(audio.sublist(0, 64));
    expect(await reopened.hasSectionAudio('demo', 1), isFalse);
    await reopened.removeLesson('demo');
    expect(await guest.loadLessonDetail('demo'), isNull);
  });
}
