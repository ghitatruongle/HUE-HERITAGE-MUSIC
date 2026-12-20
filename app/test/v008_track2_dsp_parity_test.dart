import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/models/lesson.dart';
import 'package:hue_heritage_music/services/learning/freestyle_scorer.dart';
import 'package:hue_heritage_music/services/learning/local_lesson_engine.dart';
import 'package:hue_heritage_music/services/local_pitch.dart';

Uint8List _toneWav(List<(double, double)> seq, {int sr = 16000, double amp = 0.35, double vibHz = 0, double vibCents = 0}) {
  final samples = <int>[];
  var phase = 0.0;
  var tAll = 0.0;
  for (final item in seq) {
    final freq = item.$1;
    final dur = item.$2;
    final n = (sr * dur).round();
    for (var i = 0; i < n; i++) {
      final t = tAll + i / sr;
      if (freq <= 0) {
        samples.add(0);
      } else {
        final instFreq = vibHz > 0 ? freq * math.pow(2.0, (vibCents * math.sin(2 * math.pi * vibHz * t)) / 1200.0) : freq;
        phase += 2.0 * math.pi * instFreq / sr;
        final v = (amp * math.sin(phase) * 32767.0).round().clamp(-32768, 32767);
        samples.add(v);
      }
    }
    tAll += dur;
  }
  final dataLen = samples.length * 2;
  final out = ByteData(44 + dataLen);
  final bytes = out.buffer.asUint8List();
  bytes.setRange(0, 4, utf8.encode('RIFF'));
  out.setUint32(4, 36 + dataLen, Endian.little);
  bytes.setRange(8, 12, utf8.encode('WAVE'));
  bytes.setRange(12, 16, utf8.encode('fmt '));
  out.setUint32(16, 16, Endian.little);
  out.setUint16(20, 1, Endian.little);
  out.setUint16(22, 1, Endian.little);
  out.setUint32(24, sr, Endian.little);
  out.setUint32(28, sr * 2, Endian.little);
  out.setUint16(32, 2, Endian.little);
  out.setUint16(34, 16, Endian.little);
  bytes.setRange(36, 40, utf8.encode('data'));
  out.setUint32(40, dataLen, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    out.setInt16(44 + i * 2, samples[i], Endian.little);
  }
  return bytes;
}

void main() {
  test('FreestyleScorer matches kiem_thu.json 12/12', () {
    final f = File('../docs/GHM_Vocal_V1_Preview/kiem_thu.json');
    if (!f.existsSync()) return;
    final data = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    final ref = (data['reference_cents'] as List).map((e) => (e as num).toDouble()).toList();
    for (final raw in data['cases'] as List) {
      final c = raw as Map<String, dynamic>;
      final take = (c['take'] as List).map((e) => e == null ? null : (e as num).toDouble()).toList();
      final res = scoreFreestyleAnchors(ref, take);
      final exp = c['expected_score'];
      if (exp == null) {
        expect(res.score, isNull, reason: c['id'].toString());
      } else {
        expect(res.score, closeTo((exp as num).toDouble(), 0.01), reason: c['id'].toString());
      }
    }
  });

  test('LocalPitch YIN CMNDF + Viterbi accuracy at 16kHz', () {
    final pure = _toneWav([(220.0, 0.8), (330.0, 0.8)]);
    final res = LocalPitch.analyze(pure);
    expect(res, isNotNull);
    final voiced = res!.points.where((p) => p.f0 > 0).map((p) => p.f0).toList();
    expect(voiced.length, greaterThan(15));
    expect(voiced.first, closeTo(220.0, 4.0));
    expect(voiced.last, closeTo(330.0, 6.0));
    expect(res.quality.voicedRatio, greaterThan(0.7));
    expect(res.quality.clipRatio, equals(0.0));
  });

  test('LocalLessonEngine vibrato fairness, freestyle shift, and quality gate', () {
    final freqs = [220.0, 261.63, 293.66, 329.63, 293.66];
    final contourTimes = <double>[];
    final contourF0 = <double>[];
    var t = 0.0;
    for (final f in freqs) {
      for (var i = 0; i < 16; i++) {
        contourTimes.add(t);
        contourF0.add(f);
        t += 0.032;
      }
    }
    final detail = LessonDetail(
      id: 't_v008',
      title: 'Test',
      lyrics: 'a b c d e',
      modeSystem: 'Bắc',
      bpm: 64,
      plainLyrics: 'a b c d e',
      ornamentedLyrics: '',
      alignmentMode: 'auto_dsp',
      sections: [
        LessonSection(
          index: 0,
          start: 0,
          end: t,
          duration: t,
          lyrics: 'a b c d e',
          lineTimes: const [],
          hasSample: false,
          sampleRev: 0,
        ),
      ],
      contourTimes: contourTimes,
      contourF0: contourF0,
    );

    final vibWav = _toneWav([for (final f in freqs) (f, 0.512)], vibHz: 5.5, vibCents: 30.0);
    final resVib = LocalLessonEngine.gradeSection(
      lesson: detail,
      section: detail.sections.first,
      rawBytes: vibWav,
      speed: 1.0,
      mode: 'standard',
    );
    return resVib.then((r) async {
      expect(r.metrics.score, greaterThanOrEqualTo(75.0));

      final shiftedWav = _toneWav([for (final f in freqs) (f * 2.0, 0.512)]);
      final rFree = await LocalLessonEngine.gradeSection(
        lesson: detail,
        section: detail.sections.first,
        rawBytes: shiftedWav,
        speed: 1.0,
        mode: 'freestyle',
      );
      expect(rFree.metrics.mode, equals('freestyle'));
      expect(rFree.metrics.keyShiftCents, closeTo(1200.0, 60.0));
      expect(rFree.metrics.score, greaterThanOrEqualTo(80.0));

      final quietWav = _toneWav([(220.0, 1.0)], amp: 0.002);
      final rQuiet = await LocalLessonEngine.gradeSection(
        lesson: detail,
        section: detail.sections.first,
        rawBytes: quietWav,
        speed: 1.0,
      );
      expect(rQuiet.metrics.qualityStatus, isNot(equals('ok')));
    });
  });
}
