import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/models/lesson.dart';
import 'package:hue_heritage_music/services/audio_wav_utils.dart';
import 'package:hue_heritage_music/services/learning/local_lesson_engine.dart';
import 'package:hue_heritage_music/services/local_pitch.dart';

Uint8List syntheticWav(int melody, int kind) {
  final seq = melody == 0
      ? [220, 247, 277, 330, 294, 247]
      : [262, 294, 330, 392, 349, 294];
  final length = kind == 5 ? 16000 : (kind == 6 ? 6000 : 8000);
  final buffer = Int16List(seq.length * length);
  var seed = 3;
  for (final (k, hz) in seq.indexed) {
    var phase = 0;
    for (int i = 0; i < length; i++) {
      var f = hz;
      if (kind == 1 && k.isOdd) f += 32;
      if (kind == 2) f *= 2;
      if (kind == 3) f = seq[(k + 1) % seq.length];
      if (kind == 4 && k.isOdd) f += 12;
      if (kind == 10) f += (5 * math.sin(i * math.pi / 1600)).toInt();
      seed = (seed * 16807) % 2147483647;
      phase = (phase + f) % 16000;
      var sample = (9000 *
              math.sin((kind == 10 ? phase : i * f % 16000) * math.pi / 8000))
          .toInt();
      if (kind == 7 || (kind == 9 && [1, 3, 4].contains(k))) sample = 0;
      if (kind == 8) sample = seed % 18000 - 9000;
      if (i < (kind == 11 && k.isOdd ? length ~/ 2 : length ~/ 10)) sample = 0;
      buffer[k * length + i] = sample;
    }
  }
  return AudioWavUtils.ensureWavBytes(buffer.buffer.asUint8List(),
      sampleRate: 16000);
}

void main() {
  for (final melody in [0, 1]) {
    test('Web and native F0 and DTW for 12 synthetic takes $melody', () async {
      final ref = await LocalPitch.analyzeAsync(syntheticWav(melody, 0));
      final section =
          LessonSection(index: 0, start: 0, end: 3, duration: 3, lyrics: '');
      final detail = LessonDetail(
          id: 'test',
          title: '',
          lyrics: '',
          modeSystem: '',
          sections: [section],
          contourTimes: [for (final p in ref!.points) p.t],
          contourF0: [for (final p in ref.points) p.f0]);
      final scores = <double>[];
      for (int kind = 0; kind < 12; kind++) {
        final data = syntheticWav(melody, kind);
        final speed = kind == 5 ? 0.5 : (kind == 6 ? 4 / 3 : 1.0);
        var score = 0.0;
        try {
          final result = await LocalLessonEngine.gradeSection(
              lesson: detail, section: section, rawBytes: data, speed: speed);
          score = result.metrics.score;
          expect(score, inInclusiveRange(0, 100));
        } on FormatException {
          expect(kind, anyOf(7, 8));
        }
        scores.add(score);
        debugPrint(
            'tech ${melody * 12 + kind} ${sha256.convert(data).toString().substring(0, 16)} $score');
      }
      expect(scores[7], 0);
      expect(scores[0], greaterThan(scores[11]));
      expect(scores[0], greaterThan(scores[1]));
      expect(scores[0], greaterThan(scores[8]));
    });
  }
}
