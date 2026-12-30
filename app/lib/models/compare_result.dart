class CompareMetrics {
  final double meanAbsCents;
  final double medianCents;
  final double meanOffsetMs;
  final double startOffsetMs;
  final int pairs;
  final double dtwDistance;
  final double pitchScore;
  final double timeScore;
  final double score;
  final String mode;
  final double keyShiftCents;
  final double? freestyleScore;
  final String qualityStatus;
  final List<String> qualityIssues;
  final bool scoreValid;

  CompareMetrics({
    required this.meanAbsCents,
    required this.medianCents,
    required this.meanOffsetMs,
    required this.startOffsetMs,
    required this.pairs,
    required this.dtwDistance,
    required this.pitchScore,
    required this.timeScore,
    required this.score,
    this.mode = 'standard',
    this.keyShiftCents = 0.0,
    this.freestyleScore,
    this.qualityStatus = 'ok',
    this.qualityIssues = const [],
    this.scoreValid = true,
  });

  factory CompareMetrics.fromJson(Map<String, dynamic> json) {
    final rawIssues = json['quality_issues'];
    return CompareMetrics(
      meanAbsCents: (json['mean_abs_cents'] as num?)?.toDouble() ?? 0,
      medianCents: (json['median_cents'] as num?)?.toDouble() ?? 0,
      meanOffsetMs: (json['mean_offset_ms'] as num?)?.toDouble() ?? 0,
      startOffsetMs: (json['start_offset_ms'] as num?)?.toDouble() ?? 0,
      pairs: (json['pairs'] as num?)?.toInt() ?? 0,
      dtwDistance: (json['dtw_distance'] as num?)?.toDouble() ?? 0,
      pitchScore: (json['pitch_score'] as num?)?.toDouble() ?? 0,
      timeScore: (json['time_score'] as num?)?.toDouble() ?? 0,
      score: (json['score'] as num?)?.toDouble() ?? 0,
      mode: json['mode']?.toString() ?? 'standard',
      keyShiftCents: (json['key_shift_cents'] as num?)?.toDouble() ?? 0.0,
      freestyleScore: (json['freestyle_score'] as num?)?.toDouble(),
      qualityStatus: json['quality_status']?.toString() ?? 'ok',
      qualityIssues: rawIssues is List ? [for (final x in rawIssues) x.toString()] : const [],
      scoreValid: json['score_valid'] != false,
    );
  }
}

class CompareNote {
  final int midi;
  final String name;
  final double start;
  final double end;
  final double errCents;
  final String verdict;

  CompareNote({
    required this.midi,
    required this.name,
    required this.start,
    required this.end,
    required this.errCents,
    required this.verdict,
  });

  factory CompareNote.fromJson(Map<String, dynamic> json) {
    final rawM = (json['midi'] as num?)?.toInt() ?? 60;
    final m = rawM < 0 ? 0 : (rawM > 127 ? 127 : rawM);
    final noteName = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'][m % 12];
    final octave = m ~/ 12 - 1;
    return CompareNote(
      midi: m,
      name: '$noteName$octave',
      start: (json['start'] as num?)?.toDouble() ?? 0,
      end: (json['end'] as num?)?.toDouble() ?? 0,
      errCents: (json['err_cents'] as num?)?.toDouble() ?? 0,
      verdict: json['verdict']?.toString() ?? '',
    );
  }
}

class CompareResult {
  final CompareMetrics metrics;
  final List<double> times;
  final List<double> sampleF0;
  final List<double> warpedF0;
  final List<CompareNote> notes;

  CompareResult({
    required this.metrics,
    required this.times,
    required this.sampleF0,
    required this.warpedF0,
    required this.notes,
  });

  static List<double> _doubles(dynamic v) {
    if (v is List) {
      final out = <double>[];
      for (final e in v) {
        if (e is num) {
          out.add(e.toDouble());
        } else if (e is String) {
          final p = double.tryParse(e);
          if (p != null) out.add(p);
        }
      }
      return out;
    }
    return <double>[];
  }

  factory CompareResult.fromJson(Map<String, dynamic> json) {
    final m = json['metrics'] is Map ? Map<String, dynamic>.from(json['metrics'] as Map) : <String, dynamic>{};
    final s = json['sample'] is Map ? Map<String, dynamic>.from(json['sample'] as Map) : <String, dynamic>{};
    final w = json['user_warped'] is Map ? Map<String, dynamic>.from(json['user_warped'] as Map) : <String, dynamic>{};
    final raw = json['notes'];
    final list = <CompareNote>[];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) {
          list.add(CompareNote.fromJson(Map<String, dynamic>.from(e)));
        }
      }
    }
    return CompareResult(
      metrics: CompareMetrics.fromJson(m),
      times: _doubles(s['times']),
      sampleF0: _doubles(s['f0']),
      warpedF0: _doubles(w['f0']),
      notes: list,
    );
  }
}
