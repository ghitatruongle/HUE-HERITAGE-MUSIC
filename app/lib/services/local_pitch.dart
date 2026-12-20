import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute, kIsWeb;

class LocalPitchQuality {
  final double clipRatio;
  final double rmsDb;
  final double voicedRatio;
  final double meanClarity;
  final double f0IqrCents;

  const LocalPitchQuality({
    this.clipRatio = 0.0,
    this.rmsDb = -60.0,
    this.voicedRatio = 0.0,
    this.meanClarity = 0.0,
    this.f0IqrCents = 0.0,
  });
}

class LocalPitchPoint {
  final double t;
  final double f0;
  const LocalPitchPoint(this.t, this.f0);
}

class LocalPitchResult {
  final double duration;
  final int sampleRate;
  final List<LocalPitchPoint> points;
  final LocalPitchQuality quality;

  const LocalPitchResult(
    this.duration,
    this.sampleRate,
    this.points, {
    this.quality = const LocalPitchQuality(),
  });

  double get meanF0 {
    final voiced = points.where((p) => p.f0 > 0).map((p) => p.f0).toList();
    if (voiced.isEmpty) return 0;
    return voiced.reduce((a, b) => a + b) / voiced.length;
  }

  int get voicedCount => points.where((p) => p.f0 > 0).length;
}

class _YinCandidate {
  final double f0;
  final double cost;
  const _YinCandidate(this.f0, this.cost);
}

class LocalPitch {
  static const int frameSize = 1024;
  static const int hop = 512;
  static const double fMin = 50;
  static const double fMax = 1000;
  static const int maxSeconds = 20;
  static const int chunkFrames = 24;

  static int _frameFor(int sr, int lmax) {
    final need = 2 * lmax + 1;
    var frame = frameSize;
    while (frame < need) {
      frame <<= 1;
    }
    return frame;
  }

  static LocalPitchResult? analyze(Uint8List bytes, {int? secondsLimit}) {
    final parsed = _parsePcm16(bytes);
    if (parsed == null) return null;
    final samples = parsed.$1;
    final sr = parsed.$2;
    if (sr <= 0 || samples.isEmpty) return null;
    final limit = math.min(samples.length, sr * (secondsLimit ?? maxSeconds));
    final lmin = math.max(1, (sr / fMax).floor());
    final lmax = (sr / fMin).floor();
    if (lmax <= lmin) return LocalPitchResult(limit / sr, sr, const []);
    final frame = _frameFor(sr, lmax);
    final wLen = math.max(16, frame - lmax);
    final cmndfBuf = Float64List(lmax + 1);

    final times = <double>[];
    final activeFlags = <bool>[];
    final minVals = <double>[];
    final frameCmndf = <Float64List>[];

    var clipCount = 0;
    var sqSum = 0.0;
    for (int i = 0; i < limit; i++) {
      final v = samples[i];
      if (v.abs() >= 0.995) clipCount++;
      sqSum += v * v;
    }
    final rmsAll = math.sqrt(sqSum / math.max(1, limit));
    final rmsDb = 20.0 * math.log(math.max(rmsAll, 1e-6)) / math.ln10;
    final clipRatio = clipCount / math.max(1, limit);

    for (int pos = 0; pos + frame <= limit; pos += hop) {
      final t = pos / sr;
      times.add(t);
      var energy = 0.0;
      for (int i = 0; i < frame; i++) {
        final v = samples[pos + i];
        energy += v * v;
      }
      energy /= frame;
      if (energy < 0.000001) {
        activeFlags.add(false);
        minVals.add(1.0);
        frameCmndf.add(Float64List(0));
        continue;
      }
      final minVal = _computeCmndf(samples, pos, lmin, lmax, wLen, cmndfBuf);
      activeFlags.add(true);
      minVals.add(minVal);
      frameCmndf.add(Float64List.fromList(cmndfBuf.sublist(lmin, lmax + 1)));
    }
    return _finalizeYin(times, activeFlags, minVals, frameCmndf, sr, lmin, limit / sr, clipRatio, rmsDb);
  }

  static LocalPitchResult? _analyzeIsolateEntry((Uint8List, int?) args) {
    return analyze(args.$1, secondsLimit: args.$2);
  }

  static Future<LocalPitchResult?> analyzeAsync(Uint8List bytes, {int? secondsLimit}) {
    if (kIsWeb) {
      return analyzeChunked(bytes, secondsLimit: secondsLimit);
    }
    return compute(_analyzeIsolateEntry, (bytes, secondsLimit));
  }

  static Future<LocalPitchResult?> analyzeChunked(
    Uint8List bytes, {
    int? secondsLimit,
    int framesPerChunk = chunkFrames,
  }) async {
    final parsed = _parsePcm16(bytes);
    if (parsed == null) return null;
    final samples = parsed.$1;
    final sr = parsed.$2;
    if (sr <= 0 || samples.isEmpty) return null;
    final limit = math.min(samples.length, sr * (secondsLimit ?? maxSeconds));
    final lmin = math.max(1, (sr / fMax).floor());
    final lmax = (sr / fMin).floor();
    if (lmax <= lmin) return LocalPitchResult(limit / sr, sr, const []);
    final frame = _frameFor(sr, lmax);
    final wLen = math.max(16, frame - lmax);
    final cmndfBuf = Float64List(lmax + 1);

    final times = <double>[];
    final activeFlags = <bool>[];
    final minVals = <double>[];
    final frameCmndf = <Float64List>[];

    var clipCount = 0;
    var sqSum = 0.0;
    for (int i = 0; i < limit; i++) {
      final v = samples[i];
      if (v.abs() >= 0.995) clipCount++;
      sqSum += v * v;
    }
    final rmsAll = math.sqrt(sqSum / math.max(1, limit));
    final rmsDb = 20.0 * math.log(math.max(rmsAll, 1e-6)) / math.ln10;
    final clipRatio = clipCount / math.max(1, limit);

    var framesInChunk = 0;
    for (int pos = 0; pos + frame <= limit; pos += hop) {
      final t = pos / sr;
      times.add(t);
      var energy = 0.0;
      for (int i = 0; i < frame; i++) {
        final v = samples[pos + i];
        energy += v * v;
      }
      energy /= frame;
      if (energy < 0.000001) {
        activeFlags.add(false);
        minVals.add(1.0);
        frameCmndf.add(Float64List(0));
      } else {
        final minVal = _computeCmndf(samples, pos, lmin, lmax, wLen, cmndfBuf);
        activeFlags.add(true);
        minVals.add(minVal);
        frameCmndf.add(Float64List.fromList(cmndfBuf.sublist(lmin, lmax + 1)));
      }
      framesInChunk++;
      if (framesInChunk >= framesPerChunk) {
        framesInChunk = 0;
        await Future<void>.delayed(Duration.zero);
      }
    }
    return _finalizeYin(times, activeFlags, minVals, frameCmndf, sr, lmin, limit / sr, clipRatio, rmsDb);
  }

  static double _computeCmndf(
    Float64List samples,
    int pos,
    int lmin,
    int lmax,
    int wLen,
    Float64List out,
  ) {
    out[0] = 1.0;
    var running = 0.0;
    var minVal = 1.0;
    final step = lmax > 512 ? 2 : 1;
    if (step == 1) {
      for (int tau = 1; tau <= lmax; tau++) {
        var sum = 0.0;
        for (int k = 0; k < wLen; k++) {
          final d = samples[pos + k] - samples[pos + k + tau];
          sum += d * d;
        }
        running += sum;
        final val = running > 1e-12 ? (sum * tau / running) : 1.0;
        out[tau] = val;
        if (tau >= lmin && val < minVal) minVal = val;
      }
      return minVal;
    }
    final cumSum = Float64List(lmax + 1);
    for (int tau = 1; tau <= lmax; tau++) {
      out[tau] = 1.0;
    }
    for (int tau = 1; tau <= lmax; tau += 2) {
      var sum = 0.0;
      for (int k = 0; k < wLen; k++) {
        final d = samples[pos + k] - samples[pos + k + tau];
        sum += d * d;
      }
      running += sum * 2.0;
      cumSum[tau] = running;
      final val = running > 1e-12 ? (sum * tau / running) : 1.0;
      out[tau] = val;
      if (tau >= lmin && val < minVal) minVal = val;
    }
    final refineThr = math.min(0.65, minVal * 1.8 + 0.12);
    for (int tau = math.max(2, lmin); tau <= lmax; tau++) {
      if (tau.isOdd) continue;
      final left = out[tau - 1];
      final right = tau + 1 <= lmax ? out[tau + 1] : left;
      if (left <= refineThr || right <= refineThr) {
        var sum = 0.0;
        for (int k = 0; k < wLen; k++) {
          final d = samples[pos + k] - samples[pos + k + tau];
          sum += d * d;
        }
        final localRunning = tau + 1 <= lmax
            ? 0.5 * (cumSum[tau - 1] + cumSum[tau + 1])
            : (cumSum[tau - 1] + sum);
        final val = localRunning > 1e-12 ? (sum * tau / localRunning) : 1.0;
        out[tau] = val;
        if (tau >= lmin && val < minVal) minVal = val;
      } else {
        out[tau] = 0.5 * (left + right);
      }
    }
    return minVal;
  }

  static double _parabolic(Float64List arr, int idx) {
    if (idx <= 0 || idx >= arr.length - 1) return idx.toDouble();
    final y0 = arr[idx - 1];
    final y1 = arr[idx];
    final y2 = arr[idx + 1];
    final den = y0 - 2.0 * y1 + y2;
    if (den.abs() < 1e-12) return idx.toDouble();
    final delta = 0.5 * (y0 - y2) / den;
    if (delta.abs() <= 1.0) return idx + delta;
    return idx.toDouble();
  }

  static List<_YinCandidate> _extractCandidates(
    Float64List sub,
    int lmin,
    int sr,
    double dipThr,
  ) {
    if (sub.length < 3) return const [];
    final good = <int>[];
    for (int i = 1; i < sub.length - 1; i++) {
      if (sub[i] <= sub[i - 1] && sub[i] <= sub[i + 1] && sub[i] <= dipThr) {
        good.add(i);
      }
    }
    if (good.isEmpty) {
      var bestI = 0;
      var bestV = sub[0];
      for (int i = 1; i < sub.length; i++) {
        if (sub[i] < bestV) {
          bestV = sub[i];
          bestI = i;
        }
      }
      if (bestV > dipThr) return const [];
      final lag = math.max(1.0, lmin + _parabolic(sub, bestI));
      return [_YinCandidate(sr / lag, bestV)];
    }
    int? firstDeep;
    for (final gi in good) {
      if (sub[gi] <= 0.15) {
        firstDeep = gi;
        break;
      }
    }
    if (firstDeep == null) {
      var minGood = sub[good[0]];
      for (final gi in good) {
        if (sub[gi] < minGood) minGood = sub[gi];
      }
      final thrFirst = math.min(dipThr, minGood + 0.05);
      for (final gi in good) {
        if (sub[gi] <= thrFirst) {
          firstDeep = gi;
          break;
        }
      }
    }
    good.sort((a, b) => sub[a].compareTo(sub[b]));
    final picked = <int>[];
    if (firstDeep != null) picked.add(firstDeep);
    for (final gi in good) {
      if (picked.contains(gi)) continue;
      if (picked.any((p) => (gi - p).abs() <= 2)) continue;
      picked.add(gi);
      if (picked.length >= 3) break;
    }
    final out = <_YinCandidate>[];
    for (final p in picked) {
      final lag = math.max(1.0, lmin + _parabolic(sub, p));
      final cost = sub[p] + ((firstDeep != null && p > firstDeep) ? 0.18 : 0.0);
      out.add(_YinCandidate(sr / lag, cost));
    }
    return out;
  }

  static List<double> _viterbiTrack(List<List<_YinCandidate>> candLists) {
    final n = candLists.length;
    final out = List<double>.filled(n, 0.0);
    var i = 0;
    while (i < n) {
      if (candLists[i].isEmpty) {
        i++;
        continue;
      }
      var j = i;
      while (j < n && candLists[j].isNotEmpty) {
        j++;
      }
      final segLen = j - i;
      if (segLen == 1) {
        var best = candLists[i][0];
        for (final c in candLists[i]) {
          if (c.cost < best.cost) best = c;
        }
        out[i] = best.f0;
        i = j;
        continue;
      }
      final dp = List<List<double>>.generate(
        segLen,
        (t) => List<double>.filled(candLists[i + t].length, 0.0),
      );
      final bt = List<List<int>>.generate(
        segLen,
        (t) => List<int>.filled(candLists[i + t].length, 0),
      );
      for (int k = 0; k < candLists[i].length; k++) {
        dp[0][k] = candLists[i][k].cost;
      }
      for (int t = 1; t < segLen; t++) {
        final prev = candLists[i + t - 1];
        final cur = candLists[i + t];
        for (int ck = 0; ck < cur.length; ck++) {
          var bestVal = 1e18;
          var bestPk = 0;
          for (int pk = 0; pk < prev.length; pk++) {
            final dc = (1200.0 * math.log(cur[ck].f0 / prev[pk].f0) / math.ln2).abs();
            final trans = dc <= 600.0 ? 0.0008 * dc : (0.48 + 0.0004 * (dc - 600.0));
            final val = dp[t - 1][pk] + trans + cur[ck].cost;
            if (val < bestVal) {
              bestVal = val;
              bestPk = pk;
            }
          }
          dp[t][ck] = bestVal;
          bt[t][ck] = bestPk;
        }
      }
      var lastK = 0;
      for (int k = 1; k < dp.last.length; k++) {
        if (dp.last[k] < dp.last[lastK]) lastK = k;
      }
      for (int t = segLen - 1; t >= 0; t--) {
        out[i + t] = candLists[i + t][lastK].f0;
        lastK = bt[t][lastK];
      }
      i = j;
    }
    return out;
  }

  static LocalPitchResult _finalizeYin(
    List<double> times,
    List<bool> activeFlags,
    List<double> minVals,
    List<Float64List> frameCmndf,
    int sr,
    int lmin,
    double duration,
    double clipRatio,
    double rmsDb,
  ) {
    final activeClarities = <double>[];
    for (int i = 0; i < activeFlags.length; i++) {
      if (activeFlags[i]) {
        activeClarities.add((1.0 - minVals[i]).clamp(0.0, 1.0));
      }
    }
    double dipThr = 0.45;
    if (activeClarities.isNotEmpty) {
      activeClarities.sort();
      final medC = activeClarities[activeClarities.length ~/ 2];
      final thrC = (medC * 0.55).clamp(0.48, 0.62);
      dipThr = 1.0 - thrC;
    }

    final candLists = <List<_YinCandidate>>[];
    final voicedClarities = <double>[];
    for (int i = 0; i < times.length; i++) {
      if (!activeFlags[i] || minVals[i] > dipThr) {
        candLists.add(const []);
        continue;
      }
      final cands = _extractCandidates(frameCmndf[i], lmin, sr, dipThr);
      if (cands.isEmpty) {
        candLists.add(const []);
        continue;
      }
      candLists.add(cands);
      voicedClarities.add((1.0 - minVals[i]).clamp(0.0, 1.0));
    }

    final tracked = _viterbiTrack(candLists);
    final rawPoints = [
      for (int i = 0; i < times.length; i++) LocalPitchPoint(times[i], tracked[i]),
    ];
    final fixed = _spikeFix(rawPoints, window: 1, passes: 1);
    final voiced = fixed.where((p) => p.f0 > 0).map((p) => p.f0).toList();
    final vr = times.isEmpty ? 0.0 : voiced.length / times.length;
    final meanClarity = voicedClarities.isEmpty
        ? 0.0
        : voicedClarities.reduce((a, b) => a + b) / voicedClarities.length;
    double iqr = 0.0;
    if (voiced.length >= 4) {
      final cents = [for (final f in voiced) 1200.0 * math.log(f / 440.0) / math.ln2]..sort();
      final q1 = cents[(cents.length * 0.25).floor().clamp(0, cents.length - 1)];
      final q3 = cents[(cents.length * 0.75).floor().clamp(0, cents.length - 1)];
      iqr = q3 - q1;
    }
    return LocalPitchResult(
      duration,
      sr,
      fixed,
      quality: LocalPitchQuality(
        clipRatio: clipRatio,
        rmsDb: rmsDb,
        voicedRatio: vr,
        meanClarity: meanClarity,
        f0IqrCents: iqr,
      ),
    );
  }

  static double? estimateLiveF0(Uint8List rawPcm16Bytes, {int sampleRate = 16000}) {
    if (sampleRate <= 0) return null;
    final lmin = math.max(1, (sampleRate / fMax).floor());
    final lmax = (sampleRate / fMin).floor();
    if (lmax <= lmin) return null;
    final frame = _frameFor(sampleRate, lmax);
    final usable = frame * 2;
    if (rawPcm16Bytes.length < usable) return null;
    final start = rawPcm16Bytes.length - usable;
    final bd = ByteData.sublistView(rawPcm16Bytes, start, start + usable);
    final samples = Float64List(frame);
    var energy = 0.0;
    for (int i = 0; i < frame; i++) {
      final v = bd.getInt16(i * 2, Endian.little) / 32768.0;
      samples[i] = v;
      energy += v * v;
    }
    energy /= frame;
    if (energy < 0.000001) return 0.0;
    final wLen = math.max(16, frame - lmax);
    final buf = Float64List(lmax + 1);
    final minVal = _computeCmndf(samples, 0, lmin, lmax, wLen, buf);
    if (minVal > 0.45) return 0.0;
    final sub = Float64List.fromList(buf.sublist(lmin, lmax + 1));
    final cands = _extractCandidates(sub, lmin, sampleRate, 0.45);
    return cands.isEmpty ? 0.0 : cands.first.f0;
  }

  static String? noteLabel(double hz) {
    if (!hz.isFinite || hz <= 0) return null;
    const names = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];
    final midi = (69.0 + 12.0 * math.log(hz / 440.0) / math.ln2).round();
    final oct = (midi ~/ 12) - 1;
    final idx = ((midi % 12) + 12) % 12;
    return '${names[idx]}$oct';
  }

  static double? foldOctaveDiffCents(double userHz, double refHz) {
    if (!userHz.isFinite || !refHz.isFinite || userHz <= 0 || refHz <= 0) return null;
    var cents = 1200.0 * math.log(userHz / refHz) / math.ln2;
    while (cents > 600.0) {
      cents -= 1200.0;
    }
    while (cents < -600.0) {
      cents += 1200.0;
    }
    return cents;
  }

  static List<LocalPitchPoint> _spikeFix(List<LocalPitchPoint> points, {int window = 2, int passes = 2}) {
    var out = List<LocalPitchPoint>.from(points);
    for (var pass = 0; pass < passes; pass++) {
      final next = List<LocalPitchPoint>.from(out);
      for (int i = 0; i < out.length; i++) {
        final f = out[i].f0;
        if (f <= 0) continue;
        final neighbors = <double>[];
        for (int k = math.max(0, i - window); k <= math.min(out.length - 1, i + window); k++) {
          if (k == i) continue;
          if (out[k].f0 > 0) neighbors.add(out[k].f0);
        }
        if (neighbors.length < 2) continue;
        neighbors.sort();
        final median = neighbors[neighbors.length ~/ 2];
        final cents = 1200 * math.log(f / median) / math.ln2;
        if (cents.abs() > 700) {
          next[i] = LocalPitchPoint(out[i].t, median);
        }
      }
      out = next;
    }
    return out;
  }

  static (Float64List, int)? _parsePcm16(Uint8List bytes) {
    if (bytes.length < 44) return null;
    final bd = ByteData.sublistView(bytes);
    if (bytes[0] != 0x52 || bytes[1] != 0x49 || bytes[2] != 0x46 || bytes[3] != 0x46) return null;
    if (bytes[8] != 0x57 || bytes[9] != 0x41 || bytes[10] != 0x56 || bytes[11] != 0x45) return null;
    int offset = 12;
    int format = 1;
    int channels = 1;
    int rate = 16000;
    int bits = 16;
    int? dataStart;
    int? dataLen;
    while (offset + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      final size = bd.getUint32(offset + 4, Endian.little);
      if (id == 'fmt ') {
        if (offset + 8 + size > bytes.length || size < 16) return null;
        format = bd.getUint16(offset + 8, Endian.little);
        channels = bd.getUint16(offset + 10, Endian.little);
        rate = bd.getUint32(offset + 12, Endian.little);
        bits = bd.getUint16(offset + 22, Endian.little);
      } else if (id == 'data') {
        dataStart = offset + 8;
        dataLen = size;
        break;
      }
      offset += 8 + size + (size % 2);
    }
    if (dataStart == null || dataLen == null || format != 1 || bits != 16) return null;
    if (rate <= 0 || channels <= 0) return null;
    final maxLen = bytes.length - dataStart;
    if (maxLen <= 0) return null;
    if (dataLen <= 0 || dataLen > maxLen) dataLen = maxLen;
    final frames = dataLen ~/ (2 * channels);
    final out = Float64List(frames);
    for (int i = 0; i < frames; i++) {
      var sum = 0.0;
      for (int c = 0; c < channels; c++) {
        sum += bd.getInt16(dataStart + (i * channels + c) * 2, Endian.little);
      }
      out[i] = sum / channels / 32768.0;
    }
    return (out, rate);
  }
}
