import 'dart:math' as math;
import 'dart:typed_data';

import '../../models/lesson.dart';
import '../audio_wav_utils.dart';
import '../local_pitch.dart';

class _ScaleDef {
  final String id;
  final String name;
  final List<double> cents;
  final List<String> noteNames;

  const _ScaleDef({
    required this.id,
    required this.name,
    required this.cents,
    required this.noteNames,
  });
}

class LocalScaleEngine {
  static const double rootRefHz = 261.63;
  static const double matchToleranceCents = 130.0;
  static const double noteSeconds = 0.9;
  static const double gapSeconds = 0.15;
  static const double leadInSeconds = 0.3;
  static const double contourStep = 0.016;
  static const int maxScaleSeconds = 60;

  static const Map<String, _ScaleDef> _defs = {
    'bac': _ScaleDef(
      id: 'bac',
      name: 'Ngũ cung Bắc',
      cents: [0.0, 154.0, 386.0, 498.0, 702.0],
      noteNames: ['Cung', 'Thương', 'Tần', 'Xứng', 'Phu', 'Cung cao'],
    ),
    'nam': _ScaleDef(
      id: 'nam',
      name: 'Ngũ cung Nam',
      cents: [0.0, 154.0, 386.0, 631.0, 702.0],
      noteNames: ['Cung', 'Thương', 'Tần', 'Xứng', 'Phu', 'Cung cao'],
    ),
  };

  static List<ScaleInfo> listScales() {
    return [
      for (final d in _defs.values)
        ScaleInfo(id: d.id, name: d.name, noteNames: d.noteNames),
    ];
  }

  static double _freqFromCents(double cent, int transpose) {
    return rootRefHz * math.pow(2.0, (cent + transpose * 100.0) / 1200.0);
  }

  static List<double> _transposedFrequencies(_ScaleDef def, int transpose) {
    final t = transpose.clamp(-12, 12);
    return [
      for (final c in def.cents) _freqFromCents(c, t),
      _freqFromCents(1200.0, t),
    ];
  }

  static List<double> _scaleCenters(_ScaleDef def, int transpose) {
    final shift = (transpose * 100.0) % 1200.0;
    return [
      for (final c in def.cents) ((c + shift) % 1200.0 + 1200.0) % 1200.0,
    ];
  }

  static double _centsClass(double freq) {
    final raw = 1200.0 * (math.log(freq / rootRefHz) / math.ln2);
    return ((raw % 1200.0) + 1200.0) % 1200.0;
  }

  static double _wrapCentsDist(double a, double b) {
    final d = (a - b).abs() % 1200.0;
    return math.min(d, 1200.0 - d);
  }

  static Uint8List referenceWav(String scaleId, {int transpose = 0}) {
    final def = _defs[scaleId] ?? _defs['bac']!;
    final freqs = _transposedFrequencies(def, transpose);
    final seq = [...freqs, ...freqs.sublist(0, freqs.length - 1).reversed];
    const sr = 22050;
    final leadSamples = (sr * leadInSeconds).round();
    final noteSamples = (sr * noteSeconds).round();
    final gapSamples = (sr * gapSeconds).round();
    final total = leadSamples + seq.length * (noteSamples + gapSamples);
    final pcm = Int16List(total);
    var offset = leadSamples;
    for (final freq in seq) {
      for (var i = 0; i < noteSamples; i++) {
        final k = i / noteSamples;
        final env = math.min(1.0, math.min(k / 0.08, (1.0 - k) / 0.15));
        final t = i / sr;
        final sig = 0.72 * math.sin(2.0 * math.pi * freq * t) +
            0.20 * math.sin(4.0 * math.pi * freq * t) +
            0.08 * math.sin(6.0 * math.pi * freq * t);
        pcm[offset + i] = (9000.0 * env * sig).round().clamp(-32767, 32767);
      }
      offset += noteSamples + gapSamples;
    }
    return AudioWavUtils.encodePcm16Wav(pcm, sampleRate: sr);
  }

  static Future<ScalePractice> practiceScale(
    String scaleId,
    Uint8List rawBytes, {
    int transpose = 0,
  }) async {
    final def = _defs[scaleId];
    if (def == null) {
      throw ArgumentError('unknown scale');
    }
    final t = transpose.clamp(-12, 12);
    final wav = AudioWavUtils.ensureWavBytes(rawBytes);
    final pitch = await LocalPitch.analyzeAsync(wav, secondsLimit: maxScaleSeconds);
    if (pitch == null) {
      throw const FormatException('wav decode failed');
    }
    final voicedPts = pitch.points.where((p) => p.f0 > 0).toList();
    if (voicedPts.isEmpty) {
      throw const FormatException('empty pitch contour (silence or unvoiced audio)');
    }

    final centers = _scaleCenters(def, t);
    final assigned = List<int>.filled(centers.length, 0);
    var onCount = 0;
    for (final pt in voicedPts) {
      final c = _centsClass(pt.f0);
      var bestD = 1200.0;
      var bestIdx = 0;
      for (var i = 0; i < centers.length; i++) {
        final d = _wrapCentsDist(c, centers[i]);
        if (d < bestD) {
          bestD = d;
          bestIdx = i;
        }
      }
      if (bestD <= matchToleranceCents) {
        onCount++;
        assigned[bestIdx]++;
      }
    }
    final onScaleShare = onCount / voicedPts.length;

    final freqs = _transposedFrequencies(def, t);
    final seqFreqs = [...freqs, ...freqs.sublist(0, freqs.length - 1).reversed];
    final seqNames = [...def.noteNames, ...def.noteNames.sublist(0, def.noteNames.length - 1).reversed];

    final firstVoicedT = voicedPts.first.t;
    final shift = leadInSeconds - firstVoicedT;
    final alignedPts = [
      for (final p in pitch.points)
        LocalPitchPoint(p.t + shift, p.f0),
    ];

    final perf = <ScalePerformanceNote>[];
    final absErrors = <double>[];
    final onsetErrors = <double>[];
    final counts = <String, int>{'ok': 0, 'minor': 0, 'off': 0, 'unclear': 0};
    final stdSum = <double>[];

    for (var k = 0; k < seqFreqs.length; k++) {
      final refStart = leadInSeconds + k * (noteSeconds + gapSeconds);
      final refEnd = refStart + noteSeconds;
      final win = alignedPts
          .where((p) => p.t >= refStart - 0.15 && p.t <= refEnd + 0.15)
          .toList();
      final winVoiced = win.where((p) => p.f0 > 0).toList();
      if (winVoiced.isEmpty) {
        counts['unclear'] = (counts['unclear'] ?? 0) + 1;
        perf.add(ScalePerformanceNote(
          name: seqNames[k],
          errCents: null,
          onsetErrMs: 0,
          verdict: 'Chưa rõ',
          verdictCode: 'unclear',
          hint: '',
          hintCodes: const ['unclear_voice'],
        ));
        continue;
      }
      final refF = seqFreqs[k];
      final centsErrs = <double>[
        for (final p in winVoiced) 1200.0 * (math.log(p.f0 / refF) / math.ln2),
      ];
      centsErrs.sort();
      final medErr = centsErrs[centsErrs.length ~/ 2];
      final absE = medErr.abs();
      absErrors.add(absE);

      final onsetDiffMs = (winVoiced.first.t - refStart) * 1000.0;
      onsetErrors.add(onsetDiffMs.abs());

      final meanErr = centsErrs.reduce((a, b) => a + b) / centsErrs.length;
      var varSum = 0.0;
      for (final e in centsErrs) {
        varSum += (e - meanErr) * (e - meanErr);
      }
      stdSum.add(math.sqrt(varSum / centsErrs.length));

      String vCode;
      String verdict;
      final hints = <String>[];
      if (absE <= 30.0) {
        vCode = 'ok';
        verdict = 'Chuẩn';
      } else if (absE <= 65.0) {
        vCode = 'minor';
        verdict = 'Lệch nhẹ';
        hints.add(medErr > 0 ? 'pitch_slightly_high' : 'pitch_slightly_low');
      } else {
        vCode = 'off';
        verdict = 'Lệch';
        hints.add(medErr > 0 ? 'pitch_high' : 'pitch_low');
      }
      if (onsetDiffMs > 180.0) {
        hints.add('onset_late');
      } else if (onsetDiffMs < -180.0) {
        hints.add('onset_early');
      }
      counts[vCode] = (counts[vCode] ?? 0) + 1;
      perf.add(ScalePerformanceNote(
        name: seqNames[k],
        errCents: double.parse(medErr.toStringAsFixed(1)),
        onsetErrMs: double.parse(onsetDiffMs.toStringAsFixed(0)),
        verdict: verdict,
        verdictCode: vCode,
        hint: '',
        hintCodes: hints,
      ));
    }

    final meanAbsCents = absErrors.isEmpty
        ? 120.0
        : absErrors.reduce((a, b) => a + b) / absErrors.length;
    final meanOnsetMs = onsetErrors.isEmpty
        ? 250.0
        : onsetErrors.reduce((a, b) => a + b) / onsetErrors.length;
    final meanStd = stdSum.isEmpty
        ? 45.0
        : stdSum.reduce((a, b) => a + b) / stdSum.length;

    final pitchScore = (100.0 - meanAbsCents * 0.95).clamp(0.0, 100.0);
    final rhythmScore = (100.0 - meanOnsetMs * 0.14).clamp(0.0, 100.0);
    final stabilityScore = (100.0 - meanStd * 0.9).clamp(0.0, 100.0);
    final baseScore = 0.55 * pitchScore + 0.25 * rhythmScore + 0.20 * stabilityScore;
    final totalScore = (baseScore * (0.4 + 0.6 * (absErrors.length / seqFreqs.length)))
        .clamp(0.0, 100.0);

    final hits = <ScaleNoteHit>[];
    for (var i = 0; i < centers.length; i++) {
      final share = double.parse((assigned[i] / voicedPts.length).toStringAsFixed(3));
      hits.add(ScaleNoteHit(
        name: def.noteNames[i],
        share: share,
        hit: share >= 0.05,
      ));
    }

    final summaryCodes = <String>[
      if ((counts['ok'] ?? 0) > 0) 'ok_count',
      if ((counts['minor'] ?? 0) > 0) 'minor_count',
      if ((counts['off'] ?? 0) > 0) 'off_count',
      if ((counts['unclear'] ?? 0) > 0) 'unclear_count',
    ];

    return ScalePractice(
      score: double.parse(totalScore.toStringAsFixed(1)),
      scaleName: def.name,
      onScaleShare: double.parse(onScaleShare.toStringAsFixed(3)),
      notes: hits,
      pitchScore: double.parse(pitchScore.toStringAsFixed(1)),
      rhythmScore: double.parse(rhythmScore.toStringAsFixed(1)),
      stabilityScore: double.parse(stabilityScore.toStringAsFixed(1)),
      transpose: t,
      performance: perf,
      summaryHint: '',
      verdictCounts: counts,
      summaryCodes: summaryCodes,
    );
  }
}
