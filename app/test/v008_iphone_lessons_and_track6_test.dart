import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/api/endpoints/lesson_api.dart';
import 'package:hue_heritage_music/api/endpoints/restoration_api.dart';
import 'package:hue_heritage_music/api/endpoints/transcription_api.dart';
import 'package:hue_heritage_music/core/theme/app_theme.dart';
import 'package:hue_heritage_music/models/instrument_result.dart';
import 'package:hue_heritage_music/models/lesson.dart';
import 'package:hue_heritage_music/models/restore_result.dart';
import 'package:hue_heritage_music/models/transcribe_result.dart';
import 'package:hue_heritage_music/services/learning/offline_lesson_store.dart';
import 'package:hue_heritage_music/services/locale_provider.dart';
import 'package:hue_heritage_music/services/midi_synth_wav.dart';
import 'package:hue_heritage_music/widgets/sheet_music_view.dart';
import 'package:hue_heritage_music/widgets/waveform_view.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CaptureAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.path.contains('/api/lessons')) {
      return ResponseBody.fromString(
        jsonEncode([
          {
            'id': 'clip_1',
            'title': 'Ly Muoi Thuong',
            'type': 'Ca Hue',
            'artist': '',
            'mode_system': 'bac',
            'has_ornaments': false,
            'sections': 1,
          }
        ]),
        200,
        headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
      );
    }
    return ResponseBody.fromString(
      jsonEncode({
        'label': 'ok',
        'sha': 'abc12345',
        'bpm': 90,
        'detected_bpm': 90,
        'engine': 'dsp',
        'engine_error': 'fallback',
        'sample_rate': 16000,
        'duration': 2.0,
        'duration_full': 2.0,
        'truncated': false,
        'preset': 'archival',
        'channels': 2,
        'dc_removed': 0.0,
        'clicks_fixed': 1,
        'peak_before': 0.5,
        'peak_after': 0.89,
        'noise_floor_db': -48.0,
        'notes': [],
      }),
      200,
      headers: {Headers.contentTypeHeader: [Headers.jsonContentType]},
    );
  }

  @override
  void close({bool force = false}) {}
}

Uint8List _buildPcmWav({int bits = 16, int audioFormat = 1, int channels = 1, int frames = 128}) {
  final sampleBytes = bits ~/ 8;
  final dataBytes = frames * channels * sampleBytes;
  final out = Uint8List(44 + dataBytes);
  final bd = ByteData.sublistView(out);
  out.setRange(0, 4, const [0x52, 0x49, 0x46, 0x46]);
  bd.setUint32(4, 36 + dataBytes, Endian.little);
  out.setRange(8, 12, const [0x57, 0x41, 0x56, 0x45]);
  out.setRange(12, 16, const [0x66, 0x6D, 0x74, 0x20]);
  bd.setUint32(16, 16, Endian.little);
  bd.setUint16(20, audioFormat, Endian.little);
  bd.setUint16(22, channels, Endian.little);
  bd.setUint32(24, 16000, Endian.little);
  bd.setUint32(28, 16000 * channels * sampleBytes, Endian.little);
  bd.setUint16(32, channels * sampleBytes, Endian.little);
  bd.setUint16(34, bits, Endian.little);
  out.setRange(36, 40, const [0x64, 0x61, 0x74, 0x61]);
  bd.setUint32(40, dataBytes, Endian.little);
  for (int i = 0; i < frames * channels; i++) {
    final off = 44 + i * sampleBytes;
    if (audioFormat == 3 && bits == 32) {
      bd.setFloat32(off, 0.5, Endian.little);
    } else if (bits == 8) {
      bd.setUint8(off, 200);
    } else if (bits == 16) {
      bd.setInt16(off, 16000, Endian.little);
    } else if (bits == 24) {
      out[off] = 0;
      out[off + 1] = 0;
      out[off + 2] = 0x40;
    } else if (bits == 32) {
      bd.setInt32(off, 0x40000000, Endian.little);
    }
  }
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('LessonApi.list always sends include_practice_clips=true', () async {
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost'));
    final adapter = _CaptureAdapter();
    dio.httpClientAdapter = adapter;
    final items = await LessonApi(dio).list();
    expect(items, hasLength(1));
    expect(adapter.requests.first.queryParameters['include_practice_clips'], true);
  });

  test('OfflineLessonStore preserves practice audio and video IDs in cached detail', () async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('ghm_offline_prac_');
    addTearDown(() => dir.deleteSync(recursive: true));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => dir.path,
    );
    final store = OfflineLessonStore();
    final detail = LessonDetail(
      id: 'l_prac',
      practiceVideoId: 'abcdefghijk',
      referenceVideoId: 'lmnopqrstuv',
      title: 'Ho Mai Nhi',
      lyrics: 'Ho o',
      modeSystem: 'nam',
      sections: [
        LessonSection(
          index: 0,
          start: 0,
          end: 5,
          duration: 5,
          lyrics: 'Ho o',
          practiceUrl: '/api/lessons/l_prac/sections/0/practice.wav',
        ),
      ],
      contourTimes: const [],
      contourF0: const [],
    );
    await store.saveLessonDetail(detail);
    final loaded = await store.loadLessonDetail('l_prac');
    expect(loaded, isNotNull);
    expect(loaded!.practiceVideoId, 'abcdefghijk');
    expect(loaded.referenceVideoId, 'lmnopqrstuv');
    expect(loaded.sections.first.practiceUrl, '/api/lessons/l_prac/sections/0/practice.wav');
  });

  test('RestorationApi and TranscriptionApi support presets, autoBpm, and transcribeItem', () async {
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost'));
    final adapter = _CaptureAdapter();
    dio.httpClientAdapter = adapter;
    final rApi = RestorationApi(dio);
    final res = await rApi.restoreItem('item_1', preset: 'archival');
    expect(res.preset, 'archival');
    expect(res.channels, 2);
    expect(rApi.restoredUrl('abc'), 'http://localhost/api/music/restored/abc');
    expect(rApi.restoredUrl('abc', preset: 'archival'), 'http://localhost/api/music/restored/abc?preset=archival');
    final parsedRestore = RestoreResult.fromJson({
      'sha': 'x',
      'duration': 5.0,
      'duration_full': 200.0,
      'truncated': true,
      'preset': 'gentle',
      'channels': 2,
    });
    expect(parsedRestore.truncated, isTrue);
    expect(parsedRestore.durationFull, 200.0);

    final tApi = TranscriptionApi(dio);
    final tr = await tApi.transcribeItem('item_1', bpm: 60, engine: 'dsp', autoBpm: true);
    expect(tr.detectedBpm, 90);
    expect(tr.engineError, 'fallback');
    expect(tApi.xmlUrl('abc', bpm: 60.9), 'http://localhost/api/music/musicxml/abc?bpm=60');
  });

  test('InstrumentResult parses summary and top_k candidates', () {
    final r = InstrumentResult.fromJson({
      'label': 'auto',
      'sample_rate': 16000,
      'duration': 2.0,
      'duration_full': 90.0,
      'truncated': true,
      'summary': [
        {'instrument': 'Dan tranh', 'duration': 2.0, 'share': 1.0, 'avg_confidence': 0.8},
      ],
      'segments': [
        {
          'start': 0.0,
          'end': 2.0,
          'instrument': 'Dan tranh',
          'confidence': 0.8,
          'top_k': [
            {'instrument': 'Dan tranh', 'confidence': 0.8},
            {'instrument': 'Dan nhi', 'confidence': 0.5},
          ],
        },
      ],
    });
    expect(r.truncated, isTrue);
    expect(r.summary.first.instrument, 'Dan tranh');
    expect(r.segments.first.topK.length, 2);
  });

  test('WaveformData supports 8/16/24/32-bit PCM, float32, and rejects corrupt bytes safely', () {
    expect(WaveformData.fromWavBytes(Uint8List.fromList([1, 2, 3])).peaks, isEmpty);
    expect(WaveformData.fromWavBytes(Uint8List(64)).peaks, isEmpty);
    expect(WaveformData.fromWavBytes(_buildPcmWav(bits: 8)).peaks.first, greaterThan(0.4));
    expect(WaveformData.fromWavBytes(_buildPcmWav(bits: 16, channels: 2)).peaks.first, greaterThan(0.4));
    expect(WaveformData.fromWavBytes(_buildPcmWav(bits: 24)).peaks.first, greaterThan(0.4));
    expect(WaveformData.fromWavBytes(_buildPcmWav(bits: 32)).peaks.first, greaterThan(0.4));
    expect(WaveformData.fromWavBytes(_buildPcmWav(bits: 32, audioFormat: 3)).peaks.first, greaterThan(0.4));
  });

  test('MidiSynthWav renders valid RIFF WAV and SheetNote implements value equality', () {
    final wav = MidiSynthWav.render([TransNote(midi: 69, name: 'A4', start: 0, end: 0.5)]);
    expect(wav.length, greaterThan(44));
    expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    expect(
      const SheetNote(midi: 60, start: 0, end: 1),
      equals(const SheetNote(midi: 60, start: 0, end: 1)),
    );
    expect(const SheetNote(midi: 60, start: 0, end: 1).hueName, 'Ho');
  });

  testWidgets('SheetMusicView switches between Piano Roll, Staff, and Hue notation', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<LocaleProvider>.value(
        value: LocaleProvider()..setLocale('en'),
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: SheetMusicView(
              bpm: 90,
              notes: [
                SheetNote(midi: 60, start: 0, end: 0.5),
                SheetNote(midi: 64, start: 0.5, end: 1.0),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Staff'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Western'));
    await tester.pumpAndSettle();
    expect(find.text('Hue Scale'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
