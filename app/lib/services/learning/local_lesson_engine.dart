import 'dart:math' as math;
import 'dart:typed_data';

import '../../models/heritage_item.dart';
import '../../models/lesson.dart';
import '../audio_wav_utils.dart';
import '../local_ai/local_heritage_presets.dart';
import '../local_pitch.dart';
import 'freestyle_scorer.dart';

class _NoteSpan {
  final double start;
  final double end;
  final double medianF0;

  const _NoteSpan({
    required this.start,
    required this.end,
    required this.medianF0,
  });
}

class LocalLessonEngine {
  static final RegExp _tagLineRe = RegExp(r'^\[[^\]]+\]$');
  static final RegExp _parenNoteRe = RegExp(r'^\([^()]+\)$');
  static const List<double> _bacCents = [0.0, 154.0, 386.0, 498.0, 702.0];
  static const List<double> _namCents = [0.0, 154.0, 386.0, 631.0, 702.0];
  static const List<int> _motifs = [0, 2, 3, 4, 3, 2, 1, 0, 2, 4, 3, 1];
  static final Map<String, LessonDetail> _builtInDetails = _buildAllDetails();

  static List<String> cleanLyricLines(String raw) {
    return raw
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && !_tagLineRe.hasMatch(s) && !_parenNoteRe.hasMatch(s))
        .toList();
  }

  static List<Lesson> builtInLessons() {
    final vocalTunes =
        LocalHeritagePresets.defaultTunes.where((t) => !t.isInstrumental).toList();
    return [
      for (final tune in vocalTunes)
        Lesson(
          id: tune.id,
          title: tune.title,
          type: tune.type,
          artist: tune.artist,
          modeSystem: tune.modeSystem,
          bpm: tune.bpm ?? 64,
          hasOrnaments: tune.lyricsWithOrnaments.trim().isNotEmpty,
          sections: (_builtInDetails[tune.id]?.sections.length ?? 1),
        ),
    ];
  }

  static LessonDetail? builtInDetail(String lessonId) {
    return _builtInDetails[lessonId];
  }

  static bool isBuiltInLesson(String lessonId) {
    return _builtInDetails.containsKey(lessonId);
  }

  static Map<String, LessonDetail> _buildAllDetails() {
    final map = <String, LessonDetail>{};
    for (final tune in LocalHeritagePresets.defaultTunes) {
      if (tune.isInstrumental) continue;
      map[tune.id] = _buildDetailForTune(tune);
    }
    return map;
  }

  static LessonDetail _buildDetailForTune(HeritageItem tune) {
    final rawLyrics = tune.lyricsWithOrnaments.trim().isNotEmpty
        ? tune.lyricsWithOrnaments
        : tune.lyrics;
    final lines = cleanLyricLines(rawLyrics);
    final safeLines = lines.isEmpty ? [tune.title] : lines;

    final groups = <List<String>>[];
    for (var i = 0; i < safeLines.length; i += 2) {
      groups.add(safeLines.sublist(i, math.min(i + 2, safeLines.length)));
    }

    final isNam = tune.modeSystem.toLowerCase().contains('nam');
    final cents = isNam ? _namCents : _bacCents;
    const rootHz = 246.94;
    const dt = 0.032;

    final allTimes = <double>[];
    final allF0 = <double>[];
    final sections = <LessonSection>[];
    var cursor = 0.0;

    for (var si = 0; si < groups.length; si++) {
      final grp = groups[si];
      final secStart = double.parse(cursor.toStringAsFixed(2));
      final lineTimes = <SectionLine>[];
      for (var li = 0; li < grp.length; li++) {
        final lineText = grp[li];
        final words = lineText.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
        final lineDur = math.max(3.2, words * 0.58);
        final lineStart = cursor;
        final steps = (lineDur / dt).round();
        final syllableCount = math.max(1, words);
        for (var k = 0; k < steps; k++) {
          final relT = k * dt;
          final absT = lineStart + relT;
          allTimes.add(double.parse(absT.toStringAsFixed(2)));
          if (relT < 0.12 || relT > lineDur - 0.16) {
            allF0.add(0.0);
          } else {
            final syl = ((relT / lineDur) * syllableCount).floor().clamp(0, syllableCount - 1);
            final degree = _motifs[(si * 5 + li * 3 + syl) % _motifs.length];
            final baseFreq = rootHz * math.pow(2.0, cents[degree] / 1200.0);
            final vib = math.pow(2.0, (8.0 * math.sin(2.0 * math.pi * 5.2 * relT)) / 1200.0);
            allF0.add(double.parse((baseFreq * vib).toStringAsFixed(1)));
          }
        }
        final lineEnd = lineStart + lineDur;
        lineTimes.add(SectionLine(
          double.parse(lineStart.toStringAsFixed(3)),
          double.parse(lineEnd.toStringAsFixed(3)),
        ));
        cursor = lineEnd + 0.35;
        final gapSteps = (0.35 / dt).round();
        for (var g = 0; g < gapSteps; g++) {
          allTimes.add(double.parse((lineEnd + g * dt).toStringAsFixed(2)));
          allF0.add(0.0);
        }
      }
      final secEnd = double.parse(cursor.toStringAsFixed(2));
      sections.add(LessonSection(
        index: si,
        start: secStart,
        end: secEnd,
        duration: double.parse((secEnd - secStart).toStringAsFixed(2)),
        lyrics: grp.join('\n'),
        hasSample: false,
        sampleUrl: '',
        lineTimes: lineTimes,
      ));
    }

    return LessonDetail(
      id: tune.id,
      title: tune.title,
      lyrics: safeLines.join('\n'),
      modeSystem: tune.modeSystem,
      bpm: tune.bpm ?? 64,
      sections: sections,
      contourTimes: allTimes,
      contourF0: allF0,
    );
  }

  static Uint8List synthesizeSectionWav(LessonDetail lesson, LessonSection section) {
    final times = <double>[];
    final f0 = <double>[];
    for (var i = 0; i < lesson.contourTimes.length && i < lesson.contourF0.length; i++) {
      final t = lesson.contourTimes[i];
      if (t >= section.start - 0.05 && t <= section.end + 0.05) {
        times.add((t - section.start).clamp(0.0, math.max(0.1, section.duration)));
        f0.add(lesson.contourF0[i]);
      }
    }
    if (times.isEmpty) {
      final isNam = lesson.modeSystem.toLowerCase().contains('nam');
      final cents = isNam ? _namCents : _bacCents;
      final dur = math.max(3.0, math.min(20.0, section.duration > 0 ? section.duration : 6.0));
      const dt = 0.032;
      final n = (dur / dt).round();
      for (var k = 0; k < n; k++) {
        final t = k * dt;
        times.add(t);
        if (t < 0.15 || t > dur - 0.15) {
          f0.add(0.0);
        } else {
          final deg = _motifs[(section.index * 3 + (t * 1.4).floor()) % _motifs.length];
          f0.add(246.94 * math.pow(2.0, cents[deg] / 1200.0));
        }
      }
    }
    return AudioWavUtils.synthesizeMelodyWav(times: times, f0: f0, sampleRate: 22050);
  }

  static List<double> _smoothSeries(List<double> values, int window) {
    if (values.isEmpty || window <= 1) return List<double>.from(values);
    final half = window ~/ 2;
    final out = List<double>.filled(values.length, 0.0);
    final buf = <double>[];
    for (var i = 0; i < values.length; i++) {
      buf.clear();
      for (var k = i - half; k <= i + half; k++) {
        final idx = k < 0 ? 0 : (k >= values.length ? values.length - 1 : k);
        buf.add(values[idx]);
      }
      buf.sort();
      out[i] = buf[buf.length ~/ 2];
    }
    return out;
  }

  static double _toCents(double freq) => freq <= 0 ? 0.0 : 1200.0 * math.log(freq / 440.0) / math.ln2;

  static List<double> _smoothPreserveGaps(List<double> times, List<double> f0, int window) {
    final sm = _smoothSeries(f0, window);
    final n = f0.length;
    if (n == 0) return sm;
    final step = times.length > 1 ? (times[1] - times[0]) : 0.032;
    final safeStep = step > 0.0 ? step : 0.032;
    final minGapFrames = math.max(2, (0.048 / safeStep).round());
    final out = List<double>.from(sm);
    var i = 0;
    while (i < n) {
      if (f0[i] <= 0) {
        var j = i;
        while (j < n && f0[j] <= 0) {
          j++;
        }
        if ((j - i) >= minGapFrames) {
          for (var k = i; k < j; k++) {
            out[k] = 0.0;
          }
        }
        i = j;
      } else {
        i++;
      }
    }
    return out;
  }

  static List<_NoteSpan> _segmentNotes(List<double> times, List<double> f0) {
    if (times.isEmpty || f0.isEmpty) return const [];
    final step = times.length > 1 ? (times[1] - times[0]) : 0.032;
    final safeStep = step > 0.0 ? step : 0.032;
    final smoothWin = (((0.272 / safeStep).round()) | 1).clamp(5, 19);
    final smooth = _smoothPreserveGaps(times, f0, smoothWin);
    final raw = <_NoteSpan>[];
    var start = -1;
    var frames = <double>[];
    double? anchorCents;
    void flush(int endIdx) {
      if (frames.isEmpty || endIdx <= start) return;
      final dur = times[endIdx - 1] + step - times[start];
      if (dur < 0.119) return;
      final sorted = List<double>.from(frames)..sort();
      raw.add(_NoteSpan(
        start: times[start],
        end: times[endIdx - 1] + step,
        medianF0: sorted[sorted.length ~/ 2],
      ));
    }

    final limit = math.min(times.length, smooth.length);
    for (var i = 0; i < limit; i++) {
      final f = smooth[i];
      if (f <= 0) {
        if (start >= 0) {
          flush(i);
          start = -1;
          frames = <double>[];
          anchorCents = null;
        }
        continue;
      }
      final c = _toCents(f);
      if (start < 0) {
        start = i;
        frames = <double>[f];
        anchorCents = c;
      } else if (anchorCents != null && (c - anchorCents).abs() > 100.0) {
        flush(i);
        start = i;
        frames = <double>[f];
        anchorCents = c;
      } else {
        frames.add(f);
        if (frames.length <= 7) {
          anchorCents = _toCents(_medianVal(frames));
        }
      }
    }
    if (start >= 0) flush(limit);
    if (raw.length < 2) return raw;
    final merged = <_NoteSpan>[];
    for (final nt in raw) {
      if (merged.isNotEmpty) {
        final a = merged.last;
        final gap = nt.start - a.end;
        final delta = (_toCents(nt.medianF0) - _toCents(a.medianF0)).abs();
        final durA = a.end - a.start;
        final durB = nt.end - nt.start;
        final mergeCents = (durA >= 0.35 && durB >= 0.35) ? 80.0 : 120.0;
        if (gap < 0.09 && delta < mergeCents) {
          final w = math.max(1e-6, durA + durB);
          merged[merged.length - 1] = _NoteSpan(
            start: a.start,
            end: nt.end,
            medianF0: (a.medianF0 * durA + nt.medianF0 * durB) / w,
          );
          continue;
        }
        if (durB < 0.08 && gap < 0.09 && delta < 200.0) {
          merged[merged.length - 1] = _NoteSpan(
            start: a.start,
            end: nt.end,
            medianF0: a.medianF0,
          );
          continue;
        }
        if (durA < 0.08 && gap < 0.09 && delta < 200.0) {
          merged[merged.length - 1] = _NoteSpan(
            start: a.start,
            end: nt.end,
            medianF0: nt.medianF0,
          );
          continue;
        }
      }
      merged.add(nt);
    }
    return merged;
  }

  static ({bool vibrato, double rate, double mad})? _noteVibratoStats(
    List<double> times,
    List<double> f0,
    double start,
    double end,
    double speed,
  ) {
    final frames = <double>[];
    for (var i = 0; i < times.length && i < f0.length; i++) {
      if (times[i] >= start - 1e-6 && times[i] <= end + 1e-6 && f0[i] > 0) {
        frames.add(f0[i]);
      }
    }
    if (frames.length < 4) return null;
    final sp = speed.clamp(0.4, 1.5);
    final dur = math.max(1e-3, (end - start) / sp);
    final med = _medianVal(frames);
    if (med <= 0) return null;
    final cents = [for (final f in frames) 1200.0 * math.log(f / med) / math.ln2];
    final mean = cents.reduce((a, b) => a + b) / cents.length;
    final dev = [for (final c in cents) c - mean];
    var crossings = 0;
    for (var i = 0; i < dev.length - 1; i++) {
      if (dev[i] * dev[i + 1] < 0) crossings++;
    }
    final rate = crossings / (2.0 * dur);
    final ordered = [for (final d in dev) d.abs()]..sort();
    final extent = ordered[math.min(ordered.length - 1, (ordered.length * 0.9).floor())];
    final mov = _smoothSeries(cents, 5);
    var madSum = 0.0;
    for (var i = 0; i < cents.length; i++) {
      madSum += (cents[i] - mov[i]).abs();
    }
    final mad = madSum / cents.length;
    final vib = extent >= 20.0 && rate >= 2.5 && rate <= 10.0 && crossings >= 4;
    return (vibrato: vib, rate: rate, mad: mad);
  }

  static double _medianVal(List<double> values) {
    if (values.isEmpty) return 0.0;
    final s = List<double>.from(values)..sort();
    final mid = s.length ~/ 2;
    return s.length.isOdd ? s[mid] : 0.5 * (s[mid - 1] + s[mid]);
  }

  static List<double> _dtwWarpUserToRef(
    List<double> refTimes,
    List<double> refF0,
    List<LocalPitchPoint> userPts,
    double octaveScale,
  ) {
    final rIdx = <int>[];
    for (var i = 0; i < refF0.length; i++) {
      if (refF0[i] > 0) rIdx.add(i);
    }
    final uVoiced = <LocalPitchPoint>[];
    for (final p in userPts) {
      if (p.f0 > 0) uVoiced.add(p);
    }
    final out = List<double>.filled(refTimes.length, 0.0);
    if (rIdx.isEmpty || uVoiced.isEmpty) return out;

    const maxLen = 220;
    final rSample = <int>[];
    if (rIdx.length > maxLen) {
      final step = rIdx.length / maxLen;
      for (var k = 0; k < maxLen; k++) {
        rSample.add(rIdx[(k * step).floor().clamp(0, rIdx.length - 1)]);
      }
    } else {
      rSample.addAll(rIdx);
    }
    final uSample = <LocalPitchPoint>[];
    if (uVoiced.length > maxLen) {
      final step = uVoiced.length / maxLen;
      for (var k = 0; k < maxLen; k++) {
        uSample.add(uVoiced[(k * step).floor().clamp(0, uVoiced.length - 1)]);
      }
    } else {
      uSample.addAll(uVoiced);
    }

    final n = rSample.length;
    final m = uSample.length;
    final rCents = Float64List(n);
    final uCents = Float64List(m);
    for (var i = 0; i < n; i++) {
      rCents[i] = 1200.0 * math.log(refF0[rSample[i]] / 440.0) / math.ln2;
    }
    for (var j = 0; j < m; j++) {
      uCents[j] = 1200.0 * math.log((uSample[j].f0 * octaveScale) / 440.0) / math.ln2;
    }

    const inf = 1e18;
    final band = math.max(24, (math.max(n, m) * 0.35).ceil());
    final dp = List<Float64List>.generate(n, (_) => Float64List(m)..fillRange(0, m, inf));
    final back = List<Uint8List>.generate(n, (_) => Uint8List(m));

    for (var i = 0; i < n; i++) {
      final center = (i * m) ~/ n;
      final jLo = math.max(0, center - band);
      final jHi = math.min(m - 1, center + band);
      for (var j = jLo; j <= jHi; j++) {
        final pitchDiff = (uCents[j] - rCents[i]).abs().clamp(0.0, 600.0);
        final drift = ((i / math.max(1, n - 1)) - (j / math.max(1, m - 1))).abs() * 35.0;
        final cost = pitchDiff + drift;
        if (i == 0 && j == 0) {
          dp[0][0] = cost;
          continue;
        }
        var bestPrev = inf;
        var dir = 0;
        if (i > 0 && j > 0 && dp[i - 1][j - 1] < bestPrev) {
          bestPrev = dp[i - 1][j - 1];
          dir = 1;
        }
        if (i > 0 && dp[i - 1][j] + 18.0 < bestPrev) {
          bestPrev = dp[i - 1][j] + 18.0;
          dir = 2;
        }
        if (j > 0 && dp[i][j - 1] + 18.0 < bestPrev) {
          bestPrev = dp[i][j - 1] + 18.0;
          dir = 3;
        }
        if (bestPrev < inf) {
          dp[i][j] = cost + bestPrev;
          back[i][j] = dir;
        }
      }
    }

    final mappedJ = Int32List(n);
    var ci = n - 1;
    var cj = m - 1;
    if (dp[ci][cj] >= inf) {
      for (var i = 0; i < n; i++) {
        mappedJ[i] = ((i * m) ~/ n).clamp(0, m - 1);
      }
    } else {
      final counts = Int32List(n);
      final sums = Float64List(n);
      while (ci >= 0 && cj >= 0) {
        sums[ci] += cj;
        counts[ci]++;
        if (ci == 0 && cj == 0) break;
        final d = back[ci][cj];
        if (d == 1) {
          ci--;
          cj--;
        } else if (d == 2) {
          ci--;
        } else if (d == 3) {
          cj--;
        } else {
          if (ci > 0) ci--;
          if (cj > 0) cj--;
        }
      }
      for (var i = 0; i < n; i++) {
        mappedJ[i] = counts[i] > 0
            ? (sums[i] / counts[i]).round().clamp(0, m - 1)
            : ((i * m) ~/ n).clamp(0, m - 1);
      }
    }

    final rSpan = refTimes[rIdx.last] - refTimes[rIdx.first];
    final uSpan = uVoiced.last.t - uVoiced.first.t;
    var sPtr = 0;
    for (final ri in rIdx) {
      if (rSpan > 1.5 &&
          uSpan < rSpan * 0.65 &&
          refTimes[ri] > refTimes[rIdx.first] + uSpan * 1.25) {
        continue;
      }
      while (sPtr + 1 < n && rSample[sPtr + 1] <= ri) {
        sPtr++;
      }
      final uj = mappedJ[sPtr];
      final targetUt = uSample[uj].t;
      var bestF = 0.0;
      var bestDist = 0.25;
      for (final p in uVoiced) {
        final d = (p.t - targetUt).abs();
        if (d < bestDist) {
          bestDist = d;
          bestF = p.f0;
        }
      }
      if (bestF > 0) {
        out[ri] = double.parse(bestF.toStringAsFixed(1));
      }
    }
    return out;
  }

  static double _pearsonCorr(List<double> a, List<double> b) {
    final n = a.length;
    if (n < 2 || b.length != n) return 0.0;
    var ma = 0.0;
    var mb = 0.0;
    for (var i = 0; i < n; i++) {
      ma += a[i];
      mb += b[i];
    }
    ma /= n;
    mb /= n;
    var num = 0.0;
    var da = 0.0;
    var db = 0.0;
    for (var i = 0; i < n; i++) {
      final xa = a[i] - ma;
      final xb = b[i] - mb;
      num += xa * xb;
      da += xa * xa;
      db += xb * xb;
    }
    final den = math.sqrt(da * db);
    if (den < 1e-12) return 0.0;
    return num / den;
  }

  static double _stdDev(List<double> xs) {
    if (xs.length < 2) return 0.0;
    final mean = xs.reduce((a, b) => a + b) / xs.length;
    var s = 0.0;
    for (final x in xs) {
      final d = x - mean;
      s += d * d;
    }
    return math.sqrt(s / xs.length);
  }

  static List<double> _resampleLinear(List<double> src, int outLen) {
    final out = List<double>.filled(outLen, 0.0);
    if (src.isEmpty) return out;
    if (src.length == 1) {
      out.fillRange(0, outLen, src.first);
      return out;
    }
    final scale = (src.length - 1) / (outLen - 1);
    for (var i = 0; i < outLen; i++) {
      final pos = i * scale;
      final lo = pos.floor();
      final hi = math.min(src.length - 1, lo + 1);
      final frac = pos - lo;
      out[i] = src[lo] * (1.0 - frac) + src[hi] * frac;
    }
    return out;
  }

  static bool _isReversedMelody(List<double> refF0, List<double> userF0) {
    final rc = [for (final f in refF0) if (f > 0) _toCents(f)];
    final uc = [for (final f in userF0) if (f > 0) _toCents(f)];
    if (rc.length < 12 || uc.length < 12) return false;
    if (_stdDev(rc) < 80.0 || _stdDev(uc) < 80.0) return false;
    final r64 = _resampleLinear(rc, 64);
    final u64 = _resampleLinear(uc, 64);
    if (_stdDev(r64) < 1e-6 || _stdDev(u64) < 1e-6) return false;
    final corrFwd = _pearsonCorr(r64, u64);
    final corrRev = _pearsonCorr(r64, u64.reversed.toList());
    return corrRev >= 0.65 && (corrRev - corrFwd) >= 0.45 && corrFwd <= 0.25;
  }

  static Float64List? _decodeWavMono4k(Uint8List wav) {
    if (wav.length < 44) return null;
    final bd = ByteData.sublistView(wav);
    if (wav[0] != 0x52 || wav[1] != 0x49 || wav[2] != 0x46 || wav[3] != 0x46) return null;
    if (wav[8] != 0x57 || wav[9] != 0x41 || wav[10] != 0x56 || wav[11] != 0x45) return null;
    var offset = 12;
    var channels = 1;
    var sr = 16000;
    var bits = 16;
    var format = 1;
    int? dataStart;
    int? dataLen;
    while (offset + 8 <= wav.length) {
      final id = String.fromCharCodes(wav.sublist(offset, offset + 4));
      final size = bd.getUint32(offset + 4, Endian.little);
      if (id == 'fmt ') {
        if (offset + 8 + size > wav.length || size < 16) return null;
        format = bd.getUint16(offset + 8, Endian.little);
        channels = bd.getUint16(offset + 10, Endian.little);
        sr = bd.getUint32(offset + 12, Endian.little);
        bits = bd.getUint16(offset + 22, Endian.little);
      } else if (id == 'data') {
        dataStart = offset + 8;
        dataLen = size;
        break;
      }
      offset += 8 + size + (size % 2);
    }
    if (dataStart == null || dataLen == null || format != 1 || bits != 16 || sr <= 0 || channels <= 0) {
      return null;
    }
    final maxLen = wav.length - dataStart;
    if (maxLen <= 0) return null;
    final actualLen = (dataLen <= 0 || dataLen > maxLen) ? maxLen : dataLen;
    final totalFrames = actualLen ~/ (2 * channels);
    final maxFrames = math.min(totalFrames, sr * 16);
    if (maxFrames <= 0) return null;
    final bin = math.max(1, (sr / 4000.0).round());
    final outLen = maxFrames ~/ bin;
    if (outLen <= 1) return null;
    final raw = Float64List(outLen);
    for (var i = 0; i < outLen; i++) {
      var chSum = 0.0;
      final frameOff = dataStart + (i * bin) * channels * 2;
      for (var c = 0; c < channels; c++) {
        chSum += bd.getInt16(frameOff + c * 2, Endian.little);
      }
      raw[i] = chSum / channels / 32768.0;
    }
    final diff = Float64List(outLen - 1);
    for (var i = 0; i < diff.length; i++) {
      diff[i] = raw[i + 1] - raw[i];
    }
    return diff;
  }

  static bool _bytesEqual(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static double _lagCorr(Float64List r, Float64List u, int start, int winLen, int lag, double mr, double mu) {
    final aLo = lag < 0 ? -lag : 0;
    final bLo = lag > 0 ? lag : 0;
    final len = winLen - lag.abs();
    if (len < 1500) return 0.0;
    var num = 0.0;
    var ea = 0.0;
    var eb = 0.0;
    for (var i = 0; i < len; i++) {
      final xa = r[start + aLo + i] - mr;
      final xb = u[start + bLo + i] - mu;
      num += xa * xb;
      ea += xa * xa;
      eb += xb * xb;
    }
    final den = math.sqrt(ea * eb);
    if (den <= 1e-9) return 0.0;
    return (num / den).abs();
  }

  static bool _detectReferenceBleed(Uint8List refWav, Uint8List userWav) {
    if (_bytesEqual(refWav, userWav)) return false;
    final r = _decodeWavMono4k(refWav);
    final u = _decodeWavMono4k(userWav);
    if (r == null || u == null) return false;
    final n = math.min(r.length, u.length);
    if (n < 6000) return false;
    final winLen = math.min(n, 8000);
    final start = (n - winLen) ~/ 2;
    var mr = 0.0;
    var mu = 0.0;
    for (var i = 0; i < winLen; i++) {
      mr += r[start + i];
      mu += u[start + i];
    }
    mr /= winLen;
    mu /= winLen;
    final maxLag = math.min(2000, winLen ~/ 4);
    final lags = <double>[];
    var bestLag = 0;
    var bestVal = 0.0;
    for (var lag = -maxLag; lag <= maxLag; lag += 2) {
      final v = _lagCorr(r, u, start, winLen, lag, mr, mu);
      lags.add(v);
      if (v > bestVal) {
        bestVal = v;
        bestLag = lag;
      }
    }
    for (var lag = bestLag - 3; lag <= bestLag + 3; lag++) {
      if (lag < -maxLag || lag > maxLag) continue;
      final v = _lagCorr(r, u, start, winLen, lag, mr, mu);
      if (v > bestVal) bestVal = v;
    }
    if (lags.isEmpty) return false;
    lags.sort();
    final p95 = lags[(lags.length * 0.95).floor().clamp(0, lags.length - 1)];
    return bestVal >= 0.45 && (bestVal / math.max(p95, 0.02)) >= 4.5;
  }

  static Map<int, int> _matchNotes(
    List<_NoteSpan> ref,
    List<_NoteSpan> take,
    double shift, {
    bool isFreestyle = false,
  }) {
    final n = ref.length;
    final m = take.length;
    if(n == 0 || m == 0) return {};
    final choices = List.generate(n+1, (_) => Uint8List(m+1));
    var last = List<double>.generate(m+1,(j)=>j*800.0);
    for(int i=1;i<=n;i++) {
      final row=List.filled(m+1,0.0);
      final r = _toCents(ref[i-1].medianF0);
      for(int j=1;j<=m;j++){
        row[j]=last[j];
        if(row[j-1]+800 < row[j]){
          row[j]=row[j-1]+800;
          choices[i][j]=1;
        }
        final error=(_toCents(take[j-1].medianF0)+shift-r).abs();
        final cost = isFreestyle
            ? (error <= 900.0 ? error : double.infinity)
            : (error <= 700.0 ? error : ((error - 1200.0).abs() <= 150.0 ? 300.0 : double.infinity));
        if(last[j-1]+cost < row[j]){
          row[j]=last[j-1]+cost;
          choices[i][j]=2;
        }
      }
      last=row;
    }
    final pairs=<int,int>{};
    int i=n,j=m;
    while(i>0 && j>0) {
      final choice=choices[i][j];
      if(choice==2) pairs[i-1]=j-1;
      if(choice!=0) j--;
      if(choice!=1) i--;
    }
    return pairs;
  }

  static Future<PracticeResult> gradeSection({
    required LessonDetail lesson,
    required LessonSection section,
    required Uint8List rawBytes,
    double speed = 1.0,
    String mode = 'standard',
    Uint8List? referenceWavBytes,
  }) async {
    final sp = speed.isFinite ? speed.clamp(0.4, 1.5) : 1.0;
    final isFreestyle = mode.trim().toLowerCase() == 'freestyle';
    final secLimit = (35.0 / sp).ceil().clamp(20, 90);
    final wav = AudioWavUtils.ensureWavBytes(rawBytes);
    final pitch = await LocalPitch.analyzeAsync(wav, secondsLimit: secLimit);
    if (pitch == null) {
      throw const FormatException('wav decode failed');
    }
    final userPts = (sp - 1.0).abs() > 0.01
        ? [for (final p in pitch.points) LocalPitchPoint(p.t * sp, p.f0)]
        : pitch.points;
    final userVoiced = userPts.where((p) => p.f0 > 0).toList();
    if (userVoiced.isEmpty) {
      throw const FormatException('empty pitch contour (silence or unvoiced audio)');
    }
    if (pitch.duration < 0.4 || userVoiced.length < 4) {
      throw const FormatException('too_short');
    }

    final refTimes = <double>[];
    final refF0 = <double>[];
    final maxSpan = math.max(60.0, section.duration + 1.0);
    for (var i = 0; i < lesson.contourTimes.length && i < lesson.contourF0.length; i++) {
      final t = lesson.contourTimes[i];
      if (t >= section.start - 0.05 && t <= section.end + 0.05) {
        refTimes.add(double.parse((t - section.start).clamp(0.0, maxSpan).toStringAsFixed(3)));
        final f = lesson.contourF0[i];
        refF0.add(f.isFinite && f > 0 ? f : 0);
      }
    }
    final refVoiced = refF0.where((f) => f > 0).toList();
    if (refVoiced.length < 4 || refTimes.last <= refTimes.first) {
      throw const FormatException('reference_invalid');
    }
    final refMedCents = _medianVal([for (final f in refVoiced) _toCents(f)]);
    final userMedCents = _medianVal([for (final p in userVoiced) _toCents(p.f0)]);
    double keyShiftCents = 0.0;
    int octaveExp = 0;
    double octaveScale = 1.0;
    if (isFreestyle) {
      keyShiftCents = userMedCents - refMedCents;
      octaveScale = math.pow(2.0, -keyShiftCents / 1200.0).toDouble();
      octaveExp = (keyShiftCents / 1200.0).round();
    } else {
      var bestK = 0;
      var bestErr = (refMedCents - userMedCents).abs();
      for (final k in const [-2, -1, 0, 1, 2]) {
        final e = (refMedCents - (userMedCents + k * 1200.0)).abs();
        if (e < bestErr - 1e-6) {
          bestErr = e;
          bestK = k;
        }
      }
      octaveExp = bestK;
      octaveScale = bestK == 0 ? 1.0 : math.pow(2.0, bestK).toDouble();
    }

    final userWarped = _dtwWarpUserToRef(refTimes, refF0, userPts, octaveScale);

    final refNotes = _segmentNotes(refTimes, refF0);
    if(refNotes.isEmpty) throw const FormatException('reference_invalid');
    final userTimes = [for(final p in userPts) p.t];
    final userF0 = [for(final p in userPts) p.f0];
    final takeNotes = _segmentNotes(userTimes,userF0);
    if(takeNotes.isEmpty) throw const FormatException('empty pitch contour');
    final notes = <PracticeNote>[];
    final absErrors = <double>[];
    final madVals = <double>[];
    final vibRates = <double>[];
    var vibCount = 0;
    final onsetDiffs = <double>[];
    final counts = <String, int>{'ok': 0, 'minor': 0, 'off': 0, 'unclear': 0};
    var matched = 0;
    var missing = 0;
    final refAnchorCents = <double>[];
    final takeAnchorCents = <double?>[];
    final shiftOffsetCents = isFreestyle ? -keyShiftCents : (octaveExp * 1200.0);

    final pairs = _matchNotes(refNotes, takeNotes, shiftOffsetCents, isFreestyle: isFreestyle);
    for (final (index,rn) in refNotes.indexed) {
      refAnchorCents.add(_toCents(rn.medianF0));
      final takeIndex = pairs[index];
      if(takeIndex == null) {
        takeAnchorCents.add(null);
        missing++;
        counts['unclear'] = (counts['unclear'] ?? 0) + 1;
        notes.add(PracticeNote(
          start: rn.start,
          end: rn.end,
          errCents: null,
          verdict: 'Thiếu',
          verdictCode: 'unclear',
          hintCodes: const ['unclear_voice'],
          refStart: rn.start,
          refEnd: rn.end,
        ));
        continue;
      }
      matched++;
      final take = takeNotes[takeIndex];
      takeAnchorCents.add(_toCents(take.medianF0));
      final medErr = _toCents(take.medianF0) - _toCents(rn.medianF0) + shiftOffsetCents;
      final absE = medErr.abs();
      absErrors.add(absE);

      final vStats = _noteVibratoStats(userTimes,userF0,take.start,take.end,sp);
      if (vStats != null) {
        madVals.add(vStats.mad * (vStats.vibrato ? 0.4 : 1.0));
        if (vStats.vibrato) {
          vibCount++;
          vibRates.add(vStats.rate);
        }
      }

      final onsetMs = (take.start - rn.start) * 1000.0;
      onsetDiffs.add(onsetMs.abs());

      final octDiff = !isFreestyle && octaveExp != 0;
      String vCode;
      String verdict;
      final hints = <String>[];
      if (absE >= 1050.0 && absE <= 1350.0 && !isFreestyle) {
        vCode = 'octave';
        verdict = 'Sai quãng tám';
      } else if (absE <= 35.0) {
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
      if (octDiff) hints.add('octave_diff');
      if (onsetMs > 120.0) hints.add('onset_late');
      if (onsetMs < -120.0) hints.add('onset_early');
      if (vStats != null && vStats.vibrato && absE <= 65.0) hints.add('vibrato_good');
      counts[vCode] = (counts[vCode] ?? 0) + 1;
      notes.add(PracticeNote(
        start: rn.start,
        end: rn.end,
        errCents: double.parse(medErr.toStringAsFixed(1)),
        octaveDiff: octDiff,
        verdict: verdict,
        verdictCode: vCode,
        hintCodes: hints,
        onsetErrMs: double.parse(onsetMs.toStringAsFixed(0)),
        refStart: rn.start,
        refEnd: rn.end,
        vibrato: vStats?.vibrato ?? false,
      ));
    }

    final qualityIssues = <String>[];
    var qualityStatus = 'ok';
    if (pitch.quality.clipRatio > 0.025) {
      qualityIssues.add('clipped');
      qualityStatus = 'retry_recording';
    }
    if (pitch.quality.rmsDb < -38.0) {
      qualityIssues.add('too_quiet');
      qualityStatus = 'retry_recording';
    }
    if (pitch.quality.voicedRatio < 0.15) {
      qualityIssues.add('low_voiced_ratio');
      qualityStatus = 'retry_recording';
    }
    if (pitch.quality.meanClarity < 0.28) {
      qualityIssues.add('low_clarity');
      qualityStatus = 'retry_recording';
    }
    double refIqrCents = 0.0;
    if (refVoiced.length >= 4) {
      final rcSorted = [for (final f in refVoiced) _toCents(f)]..sort();
      final q1 = rcSorted[(rcSorted.length * 0.25).floor().clamp(0, rcSorted.length - 1)];
      final q3 = rcSorted[(rcSorted.length * 0.75).floor().clamp(0, rcSorted.length - 1)];
      refIqrCents = q3 - q1;
    }
    if (refIqrCents >= 150.0 && pitch.quality.f0IqrCents < 25.0) {
      if (pitch.quality.meanClarity < 0.4) {
        qualityIssues.add('flat_contour_low_clarity');
        qualityStatus = 'retry_recording';
      } else {
        qualityIssues.add('flat_pitch');
        if (qualityStatus == 'ok') qualityStatus = 'insufficient_evidence';
      }
    }
    if (_isReversedMelody(refF0, userF0)) {
      qualityIssues.add('reversed_phrase');
      qualityStatus = 'retry_recording';
    }
    if (referenceWavBytes != null && _detectReferenceBleed(referenceWavBytes, wav)) {
      qualityIssues.add('reference_bleed');
      qualityStatus = 'retry_recording';
    }

    final meanAbsCents = absErrors.isEmpty
        ? 120.0
        : absErrors.reduce((a, b) => a + b) / absErrors.length;
    final meanOnsetMs = onsetDiffs.isEmpty
        ? 250.0
        : onsetDiffs.reduce((a, b) => a + b) / onsetDiffs.length;
    final meanMad = madVals.isEmpty
        ? 0.0
        : madVals.reduce((a, b) => a + b) / madVals.length;
    final denom = math.max(takeNotes.length, refNotes.length);
    final unmatched = takeNotes.length - matched;
    final gapRatio = (missing + unmatched) / denom;
    final pitchScore = (100.0 - meanAbsCents * 0.75).clamp(0.0, 100.0);
    final timingBase = matched > 0 && matched / denom < 0.6 ? 75.0 : 100.0 - meanOnsetMs / 8.0;
    final rhythmScore = (timingBase - 50.0 * gapRatio).clamp(0.0, 100.0);
    final stabilityScore = (100.0 - meanMad).clamp(0.0, 100.0);
    final ornament = refNotes.isEmpty ? 0.0 : (100.0 * vibCount / refNotes.length);
    final vibRate = vibRates.isEmpty ? 0.0 : vibRates.reduce((a, b) => a + b) / vibRates.length;
    final ornamentBonus = math.min(5.0, ornament * 0.1);
    double totalScore = (0.50 * pitchScore + 0.30 * rhythmScore + 0.20 * stabilityScore - 25.0 * gapRatio + ornamentBonus).clamp(0.0, 100.0);

    double? freestyleScore;
    if (isFreestyle && refAnchorCents.isNotEmpty) {
      final fs = scoreFreestyleAnchors(refAnchorCents, takeAnchorCents, principalUserCount:takeNotes.length);
      freestyleScore = fs.score;
      if (fs.keyShiftCents != null) {
        keyShiftCents = fs.keyShiftCents!;
      }
      if (fs.qualityStatus != 'ok' && qualityStatus == 'ok') {
        qualityStatus = fs.qualityStatus;
      }
    }
    if (qualityStatus != 'ok') {
      freestyleScore = null;
    }
    if (isFreestyle) {
      totalScore = (qualityStatus == 'ok' && freestyleScore != null) ? freestyleScore : 0.0;
    }

    final lines = section.lyrics
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final words = <PracticeWord>[];
    for (var li = 0; li < lines.length; li++) {
      double lineA;
      double lineB;
      if (section.lineTimes.length == lines.length) {
        lineA = section.lineTimes[li].start - section.start;
        lineB = section.lineTimes[li].end - section.start;
      } else {
        final d = section.duration / math.max(1, lines.length);
        lineA = li * d;
        lineB = (li + 1) * d;
      }
      if (lineB <= lineA) continue;
      final tokens = lines[li].split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
      final span = lineB - lineA;
      for (var ti = 0; ti < tokens.length; ti++) {
        final wa = lineA + span * (ti / tokens.length);
        final wb = lineA + span * ((ti + 1) / tokens.length);
        final wNotes = notes.where((n) => (n.start + n.end) / 2 >= wa && (n.start + n.end) / 2 < wb).toList();
        var voicedHits = 0;
        var totalFrames = 0;
        for (var i = 0; i < refTimes.length; i++) {
          if (refTimes[i] >= wa && refTimes[i] <= wb) {
            totalFrames++;
            if (userWarped[i] > 0) voicedHits++;
          }
        }
        final vr = totalFrames == 0 ? 0.0 : voicedHits / totalFrames;
        final best = wNotes.isNotEmpty ? wNotes.first : null;
        double? wErr = best?.errCents;
        bool wOct = best?.octaveDiff ?? false;
        String wCode = best?.verdictCode ?? '';
        String wVerdict = best?.verdict ?? '';
        if (best == null) {
          if (vr > 0.2) {
            final wErrs = <double>[];
            for (var i = 0; i < refTimes.length; i++) {
              if (refTimes[i] >= wa &&
                  refTimes[i] <= wb &&
                  userWarped[i] > 0 &&
                  refF0[i] > 0) {
                wErrs.add(
                  1200.0 * (math.log((userWarped[i] * octaveScale) / refF0[i]) / math.ln2),
                );
              }
            }
            if (wErrs.isNotEmpty) {
              final wMed = _medianVal(wErrs);
              final wAbs = wMed.abs();
              wErr = double.parse(wMed.toStringAsFixed(1));
              wOct = octaveExp != 0;
              if (wAbs <= 35.0) {
                wCode = 'ok';
                wVerdict = 'Chuẩn';
              } else if (wAbs <= 65.0) {
                wCode = 'minor';
                wVerdict = 'Lệch nhẹ';
              } else {
                wCode = 'off';
                wVerdict = 'Lệch';
              }
            } else {
              wCode = 'unclear';
              wVerdict = 'Thiếu';
            }
          } else {
            wCode = 'unclear';
            wVerdict = 'Thiếu';
          }
        }
        words.add(PracticeWord(
          line: li,
          index: ti,
          text: tokens[ti],
          start: double.parse((section.start + wa).toStringAsFixed(3)),
          end: double.parse((section.start + wb).toStringAsFixed(3)),
          voicedRatio: double.parse(vr.toStringAsFixed(2)),
          errCents: wErr,
          octaveDiff: wOct,
          verdictCode: wCode,
          verdict: wVerdict,
        ));
      }
    }

    final summaryCodes = <String>[
      if ((counts['ok'] ?? 0) > 0) 'ok_count',
      if ((counts['minor'] ?? 0) > 0) 'minor_count',
      if ((counts['off'] ?? 0) > 0) 'off_count',
      if ((counts['unclear'] ?? 0) > 0) 'unclear_count',
      if (missing > 0) 'missing_count',
    ];

    return PracticeResult(
      metrics: PracticeMetrics(
        score: double.parse(totalScore.toStringAsFixed(1)),
        pitchScore: double.parse(pitchScore.toStringAsFixed(1)),
        timeScore: double.parse(rhythmScore.toStringAsFixed(1)),
        meanAbsCents: double.parse(meanAbsCents.toStringAsFixed(1)),
        rhythmScore: double.parse(rhythmScore.toStringAsFixed(1)),
        stabilityScore: double.parse(stabilityScore.toStringAsFixed(1)),
        ornament: double.parse(ornament.toStringAsFixed(1)),
        vibratoRate: double.parse(vibRate.toStringAsFixed(2)),
        octaveShift: octaveScale,
        matchedNotes: matched,
        unmatchedNotes: unmatched,
        missingNotes: missing,
        referenceQuality: refVoiced.length >= 6 ? 'good' : 'fair',
        verdictCounts: counts,
        summaryCodes: summaryCodes,
        mode: isFreestyle ? 'freestyle' : 'standard',
        keyShiftCents: double.parse(keyShiftCents.toStringAsFixed(1)),
        freestyleScore: freestyleScore,
        qualityStatus: qualityStatus,
        qualityIssues: qualityIssues,
        scoreValid: qualityStatus == 'ok',
        scoringVersion: 'dsp_v2',
      ),
      refTimes: refTimes,
      refF0: refF0,
      userF0: userWarped,
      notes: notes,
      words: words,
      wordsAlignment: 'local_dsp',
      sectionIndex: section.index,
      lessonTitle: lesson.title,
      reference: 'local_offline',
    );
  }
}
