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

  static List<_NoteSpan> _segmentNotes(List<double> times, List<double> f0) {
    if (times.isEmpty || f0.isEmpty) return const [];
    final smooth = _smoothSeries(f0, 17);
    final step = times.length > 1 ? (times[1] - times[0]) : 0.032;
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
        if (gap < 0.09 && delta < 120.0) {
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

  static Map<int, int> _matchNotes(List<_NoteSpan> ref, List<_NoteSpan> take, double shift) {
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
        final cost= error<=700 ? error : (error-1200).abs()<=150 ? 300.0 : double.infinity;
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

    final pairs = _matchNotes(refNotes,takeNotes,shiftOffsetCents);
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
      if (absE <= 35.0) {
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
    if (pitch.quality.clipRatio > 0.025) qualityIssues.add('clipped');
    if (pitch.quality.rmsDb < -38.0) qualityIssues.add('too_quiet');
    if (pitch.quality.voicedRatio < 0.15) qualityIssues.add('low_voiced_ratio');
    if (pitch.quality.meanClarity < 0.28) qualityIssues.add('low_clarity');
    var qualityStatus = qualityIssues.isEmpty ? 'ok' : 'retry_recording';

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
      if (freestyleScore != null) {
        totalScore = freestyleScore;
      }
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
