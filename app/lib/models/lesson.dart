import 'dart:math' as math;

class Lesson {
  final String id;
  final String title;
  final String type;
  final String artist;
  final String modeSystem;
  final double? bpm;
  final bool hasOrnaments;
  final int sections;
  final bool lyricsOnly;

  Lesson({
    required this.id,
    required this.title,
    required this.type,
    required this.artist,
    required this.modeSystem,
    required this.hasOrnaments,
    required this.sections,
    this.lyricsOnly = false,
    this.bpm,
  });

  static Lesson fromJson(Map<String, dynamic> j) => Lesson(
        id: j['id']?.toString() ?? '',
        title: j['title']?.toString() ?? '',
        type: j['type']?.toString() ?? '',
        artist: j['artist']?.toString() ?? '',
        modeSystem: j['mode_system']?.toString() ?? '',
        hasOrnaments: j['has_ornaments'] == true,
        lyricsOnly: j['lyrics_only'] == true,
        sections: int.tryParse(j['sections']?.toString() ?? '0') ?? 0,
        bpm: double.tryParse(j['bpm']?.toString() ?? ''),
      );
}

class SectionLine {
  final double start;
  final double end;

  const SectionLine(this.start, this.end);
}

class LessonSection {
  final int index;
  final double start;
  final double end;
  final double duration;
  final String lyrics;
  final bool hasSample;
  final int sampleRev;
  final String sampleUrl;
  final String audioUrl;
  final String practiceUrl;
  final String practiceSha256;
  final List<SectionLine> lineTimes;

  LessonSection({
    required this.index,
    required this.start,
    required this.end,
    required this.duration,
    required this.lyrics,
    this.hasSample = false,
    this.sampleRev = 0,
    this.sampleUrl = '',
    this.audioUrl = '',
    this.practiceUrl = '',
    this.practiceSha256 = '',
    this.lineTimes = const [],
  });

  static LessonSection fromJson(Map<String, dynamic> j) => LessonSection(
        index: int.tryParse(j['index']?.toString() ?? '0') ?? 0,
        start: double.tryParse(j['start']?.toString() ?? '0') ?? 0,
        end: double.tryParse(j['end']?.toString() ?? '0') ?? 0,
        duration: double.tryParse(j['duration']?.toString() ?? '0') ?? 0,
        lyrics: j['lyrics']?.toString() ?? '',
        hasSample: j['has_sample'] == true,
        sampleRev: int.tryParse(j['sample_rev']?.toString() ?? '0') ?? 0,
        sampleUrl: j['sample_url']?.toString() ?? '',
        audioUrl: j['audio_url']?.toString() ?? '',
        practiceSha256: j['practice_sha256']?.toString() ?? '',
        practiceUrl: j['practice_url']?.toString() ?? '',
        lineTimes: _lineTimes(j['line_times']),
      );

  static List<SectionLine> _lineTimes(raw) {
    if (raw is! List) return const [];
    final out = <SectionLine>[];
    for (final e in raw) {
      if (e is Map) {
        out.add(SectionLine(
          double.tryParse(e['start']?.toString() ?? '0') ?? 0,
          double.tryParse(e['end']?.toString() ?? '0') ?? 0,
        ));
      }
    }
    return out;
  }
}

class LessonDetail {
  final String practiceVideoId;
  final String referenceVideoId;
  final String plainLyrics;
  final String ornamentedLyrics;
  final String id;
  final String title;
  final String lyrics;
  final String modeSystem;
  final double? bpm;
  final List<LessonSection> sections;
  final List<double> contourTimes;
  final List<double> contourF0;
  final String alignmentMode;
  final String pitchSource;
  final bool manualAligned;
  final double audioDuration;
  final String lyricsHash;

  LessonDetail({
    this.practiceVideoId = '',
    this.referenceVideoId = '',
    this.plainLyrics = '',
    this.ornamentedLyrics = '',
    required this.id,
    required this.title,
    required this.lyrics,
    required this.modeSystem,
    required this.sections,
    required this.contourTimes,
    required this.contourF0,
    this.bpm,
    this.alignmentMode = 'auto_dsp',
    this.pitchSource = '',
    this.manualAligned = false,
    this.audioDuration = 0,
    this.lyricsHash = '',
  });

  static LessonDetail fromJson(Map<String, dynamic> j) {
    final contour = j['contour'];
    List<double> times = [];
    List<double> f0 = [];
    if (contour is Map) {
      times = _doubleList(contour['times']);
      f0 = _doubleList(contour['f0']);
    }
    final rawSections = j['sections'];
    final sections = <LessonSection>[];
    if (rawSections is List) {
      for (final s in rawSections) {
        if (s is Map) {
          sections.add(LessonSection.fromJson(Map<String, dynamic>.from(s)));
        }
      }
    }
    return LessonDetail(
      practiceVideoId: j['practice_video_id']?.toString() ?? '',
      referenceVideoId: j['reference_video_id']?.toString() ?? '',
      plainLyrics: j['lyrics_plain']?.toString() ?? '',
      ornamentedLyrics: j['lyrics_with_ornaments']?.toString() ?? '',
      id: j['id']?.toString() ?? '',
      title: j['title']?.toString() ?? '',
      lyrics: j['lyrics']?.toString() ?? '',
      modeSystem: j['mode_system']?.toString() ?? '',
      bpm: double.tryParse(j['bpm']?.toString() ?? ''),
      sections: sections,
      contourTimes: times,
      contourF0: f0,
      pitchSource: j['pitch_source']?.toString() ?? '',
      alignmentMode: j['alignment_mode']?.toString() ?? 'auto_dsp',
      manualAligned: j['manual_aligned'] == true,
      audioDuration: double.tryParse(j['audio_duration']?.toString() ?? '0') ?? 0,
      lyricsHash: j['lyrics_hash']?.toString() ?? '',
    );
  }

  static List<double> _doubleList(raw) {
    if (raw is! List) return [];
    return raw.map((v) => double.tryParse(v.toString()) ?? 0.0).toList();
  }
}

class ScaleInfo {
  final String id;
  final String name;
  final List<String> noteNames;

  ScaleInfo({required this.id, required this.name, required this.noteNames});

  static ScaleInfo fromJson(Map<String, dynamic> j) => ScaleInfo(
        id: j['id']?.toString() ?? '',
        name: j['name']?.toString() ?? '',
        noteNames: (j['note_names'] as List? ?? []).map((e) => e.toString()).toList(),
      );
}

class ScaleNoteHit {
  final String name;
  final double share;
  final bool hit;

  ScaleNoteHit({required this.name, required this.share, required this.hit});
}

class ScalePerformanceNote {
  final String name;
  final double? errCents;
  final double onsetErrMs;
  final String verdict;
  final String verdictCode;
  final String hint;
  final List<String> hintCodes;

  ScalePerformanceNote({
    required this.name,
    required this.errCents,
    required this.onsetErrMs,
    required this.verdict,
    required this.verdictCode,
    required this.hint,
    this.hintCodes = const [],
  });

  static ScalePerformanceNote fromJson(Map<String, dynamic> j) {
    final rawErr = j['err_cents'];
    return ScalePerformanceNote(
      name: j['name']?.toString() ?? '',
      errCents: rawErr == null ? null : double.tryParse(rawErr.toString()),
      onsetErrMs: double.tryParse(j['onset_err_ms']?.toString() ?? '0') ?? 0,
      verdict: j['verdict']?.toString() ?? '',
      verdictCode: j['verdict_code']?.toString() ?? '',
      hint: j['hint']?.toString() ?? '',
      hintCodes: PracticeResult._codeList(j['hint_codes']),
    );
  }
}

class ScalePractice {
  final double score;
  final double pitchScore;
  final double rhythmScore;
  final double stabilityScore;
  final String scaleName;
  final int transpose;
  final double onScaleShare;
  final List<ScaleNoteHit> notes;
  final List<ScalePerformanceNote> performance;
  final String summaryHint;
  final Map<String, int> verdictCounts;
  final List<String> summaryCodes;

  ScalePractice({
    required this.score,
    required this.scaleName,
    required this.onScaleShare,
    required this.notes,
    this.pitchScore = 0,
    this.rhythmScore = 0,
    this.stabilityScore = 0,
    this.transpose = 0,
    this.performance = const [],
    this.summaryHint = '',
    this.verdictCounts = const {},
    this.summaryCodes = const [],
  });

  static ScalePractice fromJson(Map<String, dynamic> j) {
    final raw = j['notes'];
    final notes = <ScaleNoteHit>[];
    if (raw is List) {
      for (final n in raw) {
        if (n is Map) {
          notes.add(ScaleNoteHit(
            name: n['name']?.toString() ?? '',
            share: double.tryParse(n['share']?.toString() ?? '0') ?? 0,
            hit: n['hit'] == true,
          ));
        }
      }
    }
    final rawPerf = j['performance'];
    final perf = <ScalePerformanceNote>[];
    if (rawPerf is List) {
      for (final n in rawPerf) {
        if (n is Map) {
          perf.add(ScalePerformanceNote.fromJson(Map<String, dynamic>.from(n)));
        }
      }
    }
    final counts = <String, int>{};
    final rawCounts = j['verdict_counts'];
    if (rawCounts is Map) {
      rawCounts.forEach((k, v) {
        final n = int.tryParse(v.toString());
        if (n != null) counts[k.toString()] = n;
      });
    }
    final summaryCodes = <String>[];
    final rawSummaryCodes = j['summary_codes'];
    if (rawSummaryCodes is List) {
      for (final c in rawSummaryCodes) {
        summaryCodes.add(c.toString());
      }
    }
    return ScalePractice(
      score: double.tryParse(j['score']?.toString() ?? '0') ?? 0,
      scaleName: j['scale_name']?.toString() ?? '',
      onScaleShare: double.tryParse(j['on_scale_share']?.toString() ?? '0') ?? 0,
      notes: notes,
      pitchScore: double.tryParse(j['pitch_score']?.toString() ?? '0') ?? 0,
      rhythmScore: double.tryParse(j['rhythm_score']?.toString() ?? '0') ?? 0,
      stabilityScore: double.tryParse(j['stability_score']?.toString() ?? '0') ?? 0,
      transpose: int.tryParse(j['transpose']?.toString() ?? '0') ?? 0,
      performance: perf,
      summaryHint: j['summary_hint']?.toString() ?? '',
      verdictCounts: counts,
      summaryCodes: summaryCodes,
    );
  }
}

class PracticeMetrics {
  final double score;
  final double pitchScore;
  final double timeScore;
  final double rhythmScore;
  final double stabilityScore;
  final double ornament;
  final double meanAbsCents;
  final double vibratoRate;
  final double octaveShift;
  final int matchedNotes;
  final int unmatchedNotes;
  final int missingNotes;
  final String referenceQuality;
  final String summaryHint;
  final Map<String, int> verdictCounts;
  final List<String> summaryCodes;
  final bool truncated;
  final double? uploadedSeconds;
  final double? analyzedSeconds;
  final String mode;
  final double keyShiftCents;
  final double? freestyleScore;
  final String qualityStatus;
  final List<String> qualityIssues;
  final bool scoreValid;
  final String scoringVersion;
  final String engine;
  final String engineVersion;
  final String aiStatus;
  final int? reviewQuarter;
  final double? coverage;

  bool get isAiPreview => engine == 'ghm_vocal_v1_preview';

  PracticeMetrics({
    required this.score,
    required this.pitchScore,
    required this.timeScore,
    required this.meanAbsCents,
    this.rhythmScore = 0,
    this.stabilityScore = 0,
    this.ornament = 0,
    this.vibratoRate = 0,
    this.octaveShift = 1.0,
    this.matchedNotes = 0,
    this.unmatchedNotes = 0,
    this.missingNotes = 0,
    this.referenceQuality = '',
    this.summaryHint = '',
    this.verdictCounts = const {},
    this.summaryCodes = const [],
    this.truncated = false,
    this.uploadedSeconds,
    this.analyzedSeconds,
    this.mode = 'standard',
    this.keyShiftCents = 0.0,
    this.freestyleScore,
    this.qualityStatus = 'ok',
    this.qualityIssues = const [],
    this.scoreValid = true,
    this.scoringVersion = 'dsp_v2',
    this.engine = 'classic',
    this.engineVersion = 'dsp_v2',
    this.aiStatus = '',
    this.reviewQuarter,
    this.coverage,
  });
}

class PracticeAnchor {
  final double ref;
  final double take;
  final int error;
  final String verdict;

  const PracticeAnchor({
    required this.ref,
    required this.take,
    required this.error,
    required this.verdict,
  });

  static PracticeAnchor? fromServerJson(dynamic raw) {
    if (raw is! Map) return null;
    final refVal = double.tryParse(raw['ref']?.toString() ?? '');
    final takeVal = double.tryParse(raw['take']?.toString() ?? '');
    if (refVal == null || takeVal == null) return null;
    final errNum = raw['error'] is num ? raw['error'] as num : num.tryParse(raw['error']?.toString() ?? '0');
    return PracticeAnchor(
      ref: refVal,
      take: takeVal,
      error: (errNum ?? 0).round(),
      verdict: raw['verdict']?.toString() ?? 'ok',
    );
  }
}

class PracticeNote {
  final double start;
  final double end;
  final double? errCents;
  final bool octaveDiff;
  final String verdict;
  final String verdictCode;
  final String hint;
  final List<String> hintCodes;
  final double onsetErrMs;
  final double refStart;
  final double refEnd;
  final bool vibrato;

  PracticeNote({
    required this.start,
    required this.end,
    required this.errCents,
    this.octaveDiff = false,
    required this.verdict,
    this.verdictCode = '',
    this.hint = '',
    this.hintCodes = const [],
    this.onsetErrMs = 0,
    this.refStart = 0,
    this.refEnd = 0,
    this.vibrato = false,
  });

  static PracticeNote? fromServerJson(dynamic raw) {
    if (raw is! Map) return null;
    final rawErr = raw['err_cents'];
    return PracticeNote(
      start: double.tryParse(raw['start']?.toString() ?? '0') ?? 0,
      end: double.tryParse(raw['end']?.toString() ?? '0') ?? 0,
      errCents: rawErr == null ? null : double.tryParse(rawErr.toString()),
      octaveDiff: raw['octave_diff'] == true,
      verdict: raw['verdict']?.toString() ?? '',
      verdictCode: raw['verdict_code']?.toString() ?? '',
      hint: raw['hint']?.toString() ?? '',
      hintCodes: PracticeResult._codeList(raw['hint_codes']),
      onsetErrMs: double.tryParse(raw['onset_err_ms']?.toString() ?? '0') ?? 0,
      refStart: double.tryParse(raw['ref_start']?.toString() ?? '0') ?? 0,
      refEnd: double.tryParse(raw['ref_end']?.toString() ?? '0') ?? 0,
      vibrato: raw['vibrato'] == true,
    );
  }
}

class PracticeWord {
  final int line;
  final int index;
  final String text;
  final double start;
  final double end;
  final double voicedRatio;
  final double? errCents;
  final bool octaveDiff;
  final String verdictCode;
  final String verdict;

  PracticeWord({
    required this.line,
    required this.index,
    required this.text,
    required this.start,
    required this.end,
    required this.voicedRatio,
    required this.errCents,
    this.octaveDiff = false,
    required this.verdictCode,
    required this.verdict,
  });

  static PracticeWord? fromServerJson(dynamic raw) {
    if (raw is! Map) return null;
    final rawErr = raw['err_cents'];
    return PracticeWord(
      line: int.tryParse(raw['line']?.toString() ?? '0') ?? 0,
      index: int.tryParse(raw['index']?.toString() ?? '0') ?? 0,
      text: raw['text']?.toString() ?? '',
      start: double.tryParse(raw['start']?.toString() ?? '0') ?? 0,
      end: double.tryParse(raw['end']?.toString() ?? '0') ?? 0,
      voicedRatio: double.tryParse(raw['voiced_ratio']?.toString() ?? '0') ?? 0,
      errCents: rawErr == null ? null : double.tryParse(rawErr.toString()),
      octaveDiff: raw['octave_diff'] == true,
      verdictCode: raw['verdict_code']?.toString() ?? '',
      verdict: raw['verdict']?.toString() ?? '',
    );
  }
}

class PracticeResult {
  final PracticeMetrics metrics;
  final List<double> refTimes;
  final List<double> refF0;
  final List<double> userF0;
  final List<PracticeNote> notes;
  final List<PracticeWord> words;
  final String wordsAlignment;
  final int sectionIndex;
  final String lessonTitle;
  final String userMidi;
  final String reference;
  final bool progressSaved;
  final String engine;
  final String engineVersion;
  final List<PracticeAnchor> anchors;

  PracticeResult({
    required this.metrics,
    required this.refTimes,
    required this.refF0,
    required this.userF0,
    required this.notes,
    this.words = const [],
    this.wordsAlignment = '',
    required this.sectionIndex,
    required this.lessonTitle,
    this.userMidi = '',
    this.reference = '',
    this.progressSaved = true,
    this.engine = 'classic',
    this.engineVersion = 'dsp_v2',
    this.anchors = const [],
  });

  static List<String> _codeList(raw) {
    if (raw is! List) return const [];
    return raw.map((e) => e.toString()).toList();
  }

  static PracticeResult fromJson(Map<String, dynamic> j) {    final m = j['metrics'];
    double score = 0;
    double pitch = 0;
    double time = 0;
    double cents = 0;
    double rhythm = 0;
    double stability = 0;
    double ornament = 0;
    double vibRate = 0;
    double octaveShift = 1.0;
    int matched = 0;
    int unmatched = 0;
    int missing = 0;
    String quality = '';
    String hint = '';
    final counts = <String, int>{};
    final summaryCodes = <String>[];
    if (m is Map) {
      score = double.tryParse(m['score']?.toString() ?? '0') ?? 0;
      pitch = double.tryParse(m['pitch_score']?.toString() ?? '0') ?? 0;
      time = double.tryParse(m['time_score']?.toString() ?? '0') ?? 0;
      cents = double.tryParse(m['mean_abs_cents']?.toString() ?? '0') ?? 0;
      rhythm = double.tryParse(m['rhythm_score']?.toString() ?? '0') ?? 0;
      stability = double.tryParse(m['stability_score']?.toString() ?? '0') ?? 0;
      ornament = double.tryParse(m['ornament']?.toString() ?? '0') ?? 0;
      vibRate = double.tryParse(m['vibrato_rate']?.toString() ?? '0') ?? 0;
      final rawOct = m['octave_shift'];
      final octNum = rawOct is num ? rawOct : num.tryParse(rawOct?.toString() ?? '');
      if (octNum != null) {
        octaveShift = math.pow(2.0, octNum.clamp(-2, 2)).toDouble();
      }
      matched = int.tryParse(m['matched_notes']?.toString() ?? '0') ?? 0;
      unmatched = int.tryParse(m['unmatched_notes']?.toString() ?? '0') ?? 0;
      missing = int.tryParse(m['missing_notes']?.toString() ?? '0') ?? 0;
      quality = m['reference_quality']?.toString() ?? '';
      hint = m['summary_hint']?.toString() ?? '';
      final rawCounts = m['verdict_counts'];
      if (rawCounts is Map) {
        rawCounts.forEach((k, v) {
          final n = int.tryParse(v.toString());
          if (n != null) counts[k.toString()] = n;
        });
      }
      final rawCodes = m['summary_codes'];
      if (rawCodes is List) {
        for (final c in rawCodes) {
          summaryCodes.add(c.toString());
        }
      }
    }
    final sample = j['sample'];
    final warped = j['user_warped'];
    List<double> times = [];
    List<double> ref = [];
    List<double> user = [];
    if (sample is Map) {
      times = LessonDetail._doubleList(sample['times']);
      ref = LessonDetail._doubleList(sample['f0']);
    }
    if (warped is Map) {
      user = LessonDetail._doubleList(warped['f0']);
    }
    final rawNotes = j['notes'];
    final notes = <PracticeNote>[];
    if (rawNotes is List) {
      for (final n in rawNotes) {
        final note = PracticeNote.fromServerJson(n);
        if (note != null) notes.add(note);
      }
    }
    final rawWords = j['words'];
    final words = <PracticeWord>[];
    if (rawWords is List) {
      for (final w in rawWords) {
        final word = PracticeWord.fromServerJson(w);
        if (word != null) words.add(word);
      }
    }
    final wordsAlignment = j['words_alignment']?.toString() ?? '';
    final rawAnchors = j['anchors'];
    final anchors = <PracticeAnchor>[];
    if (rawAnchors is List) {
      for (final a in rawAnchors) {
        final anchor = PracticeAnchor.fromServerJson(a);
        if (anchor != null) anchors.add(anchor);
      }
    }
    final resolvedEngine = j['engine']?.toString().isNotEmpty == true
        ? j['engine'].toString()
        : (m is Map && m['engine']?.toString().isNotEmpty == true ? m['engine'].toString() : 'classic');
    final resolvedEngineVersion = j['engine_version']?.toString().isNotEmpty == true
        ? j['engine_version'].toString()
        : (m is Map && m['engine_version']?.toString().isNotEmpty == true
            ? m['engine_version'].toString()
            : (m is Map && m['scoring_version']?.toString().isNotEmpty == true
                ? m['scoring_version'].toString()
                : 'dsp_v2'));
    final resolvedCoverage = m is Map && m['coverage'] != null ? double.tryParse(m['coverage'].toString()) : null;
    final resolvedAiStatus = m is Map ? (m['ai_status']?.toString() ?? '') : '';
    final section = j['section'];
    int sectionIndex = 0;
    if (section is Map) {
      sectionIndex = int.tryParse(section['index']?.toString() ?? '0') ?? 0;
    }
    return PracticeResult(
      metrics: PracticeMetrics(
        score: score,
        pitchScore: pitch,
        timeScore: time,
        meanAbsCents: cents,
        rhythmScore: rhythm,
        stabilityScore: stability,
        ornament: ornament,
        vibratoRate: vibRate,
        octaveShift: octaveShift,
        matchedNotes: matched,
        unmatchedNotes: unmatched,
        missingNotes: missing,
        referenceQuality: quality,
        summaryHint: hint,
        verdictCounts: counts,
        summaryCodes: summaryCodes,
        truncated: m is Map && m['truncated'] == true,
        uploadedSeconds: m is Map && m['uploaded_seconds'] != null ? double.tryParse(m['uploaded_seconds'].toString()) : null,
        analyzedSeconds: m is Map && m['analyzed_seconds'] != null ? double.tryParse(m['analyzed_seconds'].toString()) : null,
        mode: m is Map ? (m['mode']?.toString() ?? 'standard') : 'standard',
        keyShiftCents: m is Map ? (double.tryParse(m['key_shift_cents']?.toString() ?? '0') ?? 0.0) : 0.0,
        freestyleScore: m is Map && m['freestyle_score'] != null ? double.tryParse(m['freestyle_score'].toString()) : null,
        qualityStatus: m is Map ? (m['quality_status']?.toString() ?? 'ok') : 'ok',
        qualityIssues: m is Map ? PracticeResult._codeList(m['quality_issues']) : const [],
        scoreValid: m is Map ? (m['score_valid'] != false) : true,
        scoringVersion: m is Map ? (m['scoring_version']?.toString() ?? resolvedEngineVersion) : resolvedEngineVersion,
        engine: resolvedEngine,
        engineVersion: resolvedEngineVersion,
        aiStatus: resolvedAiStatus,
        reviewQuarter: m is Map ? int.tryParse(m['review_quarter'].toString()) : null,
        coverage: resolvedCoverage,
      ),
      refTimes: times,
      refF0: ref,
      userF0: user,
      notes: notes,
      words: words,
      wordsAlignment: wordsAlignment,
      sectionIndex: sectionIndex,
      lessonTitle: j['lesson_title']?.toString() ?? '',
      userMidi: j['user_midi']?.toString() ?? '',
      reference: j['reference']?.toString() ?? '',
      progressSaved: j['progress_saved'] != false,
      engine: resolvedEngine,
      engineVersion: resolvedEngineVersion,
      anchors: anchors,
    );
  }
}

class ProgressPage {
  final List<ProgressEntry> items;
  final String serverToday;
  final String serverUtcNow;

  ProgressPage({required this.items, this.serverToday = '', this.serverUtcNow = ''});
}

class ProgressEntry {
  final String takeId;
  final bool pending;
  Map<String, dynamic> toJson() => {
    'take_id':takeId, 'lesson_id':lessonId,'section':section,
    'score':score,'pitch_score':pitchScore,'rhythm_score':rhythmScore,
    'stability_score':stabilityScore,'created_at':createdAt,
  };

  Map<String, dynamic> toLocalJson() => {
    ...toJson(),
    'pending': pending,
    'engine': engine,
    'engine_version': engineVersion,
    'mode': mode,
    'score_valid': scoreValid,
    if (coverage != null) 'coverage': coverage,
    if (keyShiftCents != null) 'key_shift_cents': keyShiftCents,
  };

  final String lessonId;
  final int section;
  final double score;
  final double pitchScore;
  final double rhythmScore;
  final double stabilityScore;
  final String createdAt;
  final String engine;
  final String engineVersion;
  final String mode;
  final bool scoreValid;
  final double? coverage;
  final double? keyShiftCents;

  ProgressEntry({
    this.takeId = '',
    this.pending = false,
    required this.lessonId,
    required this.section,
    required this.score,
    required this.pitchScore,
    required this.rhythmScore,
    required this.stabilityScore,
    required this.createdAt,
    this.engine = 'classic',
    this.engineVersion = 'dsp_v2',
    this.mode = 'standard',
    this.scoreValid = true,
    this.coverage,
    this.keyShiftCents,
  });

  static ProgressEntry fromJson(Map<String, dynamic> j) {
    final metrics = j['metrics'] is Map ? j['metrics'] as Map : null;
    final rawEngine = j['engine']?.toString() ?? metrics?['engine']?.toString() ?? '';
    final rawVersion = j['engine_version']?.toString() ??
        metrics?['engine_version']?.toString() ??
        metrics?['scoring_version']?.toString() ??
        '';
    final rawMode = j['mode']?.toString() ?? metrics?['mode']?.toString() ?? '';
    final rawValid = j.containsKey('score_valid') ? j['score_valid'] : metrics?['score_valid'];
    final rawCov = j.containsKey('coverage') ? j['coverage'] : metrics?['coverage'];
    final rawShift = j.containsKey('key_shift_cents') ? j['key_shift_cents'] : metrics?['key_shift_cents'];
    return ProgressEntry(
      takeId: j['take_id']?.toString() ?? '',
      pending: j['pending'] == true,
      lessonId: j['lesson_id']?.toString() ?? '',
      section: int.tryParse(j['section']?.toString() ?? '0') ?? 0,
      score: double.tryParse(j['score']?.toString() ?? '0') ?? 0,
      pitchScore: double.tryParse(j['pitch_score']?.toString() ?? '0') ?? 0,
      rhythmScore: double.tryParse(j['rhythm_score']?.toString() ?? '0') ?? 0,
      stabilityScore: double.tryParse(j['stability_score']?.toString() ?? '0') ?? 0,
      createdAt: j['created_at']?.toString() ?? '',
      engine: rawEngine.isNotEmpty ? rawEngine : 'classic',
      engineVersion: rawVersion.isNotEmpty ? rawVersion : 'dsp_v2',
      mode: rawMode.isNotEmpty ? rawMode : 'standard',
      scoreValid: rawValid == null ? true : rawValid != false,
      coverage: rawCov == null ? null : double.tryParse(rawCov.toString()),
      keyShiftCents: rawShift == null ? null : double.tryParse(rawShift.toString()),
    );
  }
}
