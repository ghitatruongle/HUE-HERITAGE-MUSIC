import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/models/lesson.dart';
import 'package:hue_heritage_music/services/learning/local_lesson_engine.dart';
import 'package:hue_heritage_music/services/local_pitch.dart';

Uint8List _wavFromSamples(List<double> samples, {int sr = 16000}) {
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
    final v = (samples[i] * 32767.0).round().clamp(-32768, 32767);
    out.setInt16(44 + i * 2, v, Endian.little);
  }
  return bytes;
}

List<double> _synth(List<(double, double)> seq, {int sr = 16000, double amp = 0.35}) {
  final out = <double>[];
  var phase = 0.0;
  for (final item in seq) {
    final n = (sr * item.$2).round();
    for (var i = 0; i < n; i++) {
      phase += 2.0 * math.pi * item.$1 / sr;
      out.add(amp * math.sin(phase));
    }
  }
  return out;
}

List<double> _broadband(List<(double, double)> seq, {int sr = 16000, int seed = 11}) {
  final rng = math.Random(seed);
  final out = <double>[];
  var phase = 0.0;
  for (final item in seq) {
    final n = (sr * item.$2).round();
    for (var i = 0; i < n; i++) {
      phase += 2.0 * math.pi * item.$1 / sr;
      final sig = 0.28 * math.sin(phase);
      final noise = (rng.nextDouble() * 2.0 - 1.0) * 0.14;
      out.add((sig + noise).clamp(-0.95, 0.95).toDouble());
    }
  }
  return out;
}

LessonDetail _detailFromRef(Uint8List refWav, double dur) {
  final res = LocalPitch.analyze(refWav)!;
  return LessonDetail(
    id: 'v010_b1',
    title: 'B1',
    lyrics: 'a b c d e',
    modeSystem: 'Bắc',
    bpm: 64,
    alignmentMode: 'manual',
    sections: [
      LessonSection(index: 0, start: 0, end: dur, duration: dur, lyrics: 'a b c d e'),
    ],
    contourTimes: [for (final p in res.points) p.t],
    contourF0: [for (final p in res.points) p.f0],
  );
}

void main() {
  double hz(double c) => 220.0 * math.pow(2.0, c / 1200.0).toDouble();

  test('reversed phrase rejected without leaking freestyle score', () async {
    final seq = [(hz(0), 0.55), (hz(200), 0.55), (hz(400), 0.55), (hz(700), 0.55), (hz(900), 0.55)];
    final refS = _synth(seq);
    final refWav = _wavFromSamples(refS);
    final revWav = _wavFromSamples(refS.reversed.toList());
    final detail = _detailFromRef(refWav, 2.75);
    final r = await LocalLessonEngine.gradeSection(
      lesson: detail,
      section: detail.sections.first,
      rawBytes: revWav,
      mode: 'freestyle',
    );
    expect(r.metrics.qualityStatus, equals('retry_recording'));
    expect(r.metrics.qualityIssues, contains('reversed_phrase'));
    expect(r.metrics.scoreValid, isFalse);
    expect(r.metrics.freestyleScore, isNull);
    expect(r.metrics.score, equals(0.0));
  });

  test('one note repeated marks flat_pitch and clears freestyle score', () async {
    final seq = [(hz(0), 0.55), (hz(200), 0.55), (hz(400), 0.55), (hz(700), 0.55), (hz(400), 0.55)];
    final refWav = _wavFromSamples(_synth(seq));
    final flatWav = _wavFromSamples(_synth([(220.0, 2.75)]));
    final detail = _detailFromRef(refWav, 2.75);
    final r = await LocalLessonEngine.gradeSection(
      lesson: detail,
      section: detail.sections.first,
      rawBytes: flatWav,
      mode: 'freestyle',
    );
    expect(r.metrics.qualityIssues, contains('flat_pitch'));
    expect(r.metrics.qualityStatus, equals('insufficient_evidence'));
    expect(r.metrics.scoreValid, isFalse);
    expect(r.metrics.freestyleScore, isNull);
    expect(r.metrics.score, equals(0.0));
  });

  test('reference bleed detected when referenceWavBytes supplied without self false positive', () async {
    final seq = [(hz(0), 0.55), (hz(200), 0.55), (hz(400), 0.55), (hz(700), 0.55), (hz(400), 0.55)];
    final refS = _broadband(seq);
    final refWav = _wavFromSamples(refS);
    const delay = 800;
    final bleedS = List<double>.generate(
      refS.length,
      (i) => ((i >= delay ? refS[i - delay] * 0.85 : 0.0) + 0.04 * math.sin(2.0 * math.pi * 196.0 * i / 16000.0))
          .clamp(-0.98, 0.98)
          .toDouble(),
    );
    final bleedWav = _wavFromSamples(bleedS);
    final detail = _detailFromRef(refWav, 2.75);
    final rBleed = await LocalLessonEngine.gradeSection(
      lesson: detail,
      section: detail.sections.first,
      rawBytes: bleedWav,
      mode: 'freestyle',
      referenceWavBytes: refWav,
    );
    expect(rBleed.metrics.qualityStatus, equals('retry_recording'));
    expect(rBleed.metrics.qualityIssues, contains('reference_bleed'));
    expect(rBleed.metrics.scoreValid, isFalse);
    expect(rBleed.metrics.score, equals(0.0));

    final rSelf = await LocalLessonEngine.gradeSection(
      lesson: detail,
      section: detail.sections.first,
      rawBytes: refWav,
      mode: 'freestyle',
      referenceWavBytes: refWav,
    );
    expect(rSelf.metrics.qualityIssues, isNot(contains('reference_bleed')));
  });

  test('freestyle local octave jump matches server without octave folding', () async {
    final baseSeq = [(hz(0), 0.55), (hz(200), 0.55), (hz(400), 0.55), (hz(700), 0.55), (hz(400), 0.55)];
    final jumpSeq = [(hz(0), 0.55), (hz(200), 0.55), (hz(1600), 0.55), (hz(700), 0.55), (hz(400), 0.55)];
    final refWav = _wavFromSamples(_synth(baseSeq));
    final jumpWav = _wavFromSamples(_synth(jumpSeq));
    final detail = _detailFromRef(refWav, 2.75);
    final r = await LocalLessonEngine.gradeSection(
      lesson: detail,
      section: detail.sections.first,
      rawBytes: jumpWav,
      mode: 'freestyle',
    );
    expect(r.metrics.qualityStatus, equals('ok'));
    expect(r.metrics.scoreValid, isTrue);
    expect(r.metrics.score, closeTo(80.0, 0.5));
  });
}
