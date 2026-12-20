class InstrumentCandidate {
  final String instrument;
  final double confidence;

  const InstrumentCandidate({required this.instrument, required this.confidence});

  factory InstrumentCandidate.fromJson(Map<String, dynamic> json) {
    return InstrumentCandidate(
      instrument: json['instrument']?.toString() ?? '',
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
    );
  }
}

class InstrumentSummary {
  final String instrument;
  final double duration;
  final double share;
  final double avgConfidence;

  const InstrumentSummary({
    required this.instrument,
    required this.duration,
    required this.share,
    required this.avgConfidence,
  });

  factory InstrumentSummary.fromJson(Map<String, dynamic> json) {
    return InstrumentSummary(
      instrument: json['instrument']?.toString() ?? '',
      duration: (json['duration'] as num?)?.toDouble() ?? 0,
      share: (json['share'] as num?)?.toDouble() ?? 0,
      avgConfidence: (json['avg_confidence'] as num?)?.toDouble() ?? 0,
    );
  }
}

class InstrumentSegment {
  final double start;
  final double end;
  final String instrument;
  final double confidence;
  final List<InstrumentCandidate> topK;

  InstrumentSegment({
    required this.start,
    required this.end,
    required this.instrument,
    required this.confidence,
    this.topK = const [],
  });

  factory InstrumentSegment.fromJson(Map<String, dynamic> json) {
    final rawTop = json['top_k'];
    final top = <InstrumentCandidate>[];
    if (rawTop is List) {
      for (final e in rawTop) {
        if (e is Map) {
          top.add(InstrumentCandidate.fromJson(Map<String, dynamic>.from(e)));
        }
      }
    }
    return InstrumentSegment(
      start: (json['start'] as num?)?.toDouble() ?? 0,
      end: (json['end'] as num?)?.toDouble() ?? 0,
      instrument: json['instrument'] as String? ?? '',
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      topK: top,
    );
  }
}

class InstrumentResult {
  final String label;
  final List<InstrumentSegment> segments;
  final List<InstrumentSummary> summary;
  final double duration;
  final double durationFull;
  final bool truncated;
  final int sampleRate;

  InstrumentResult({
    required this.label,
    required this.segments,
    this.summary = const [],
    this.duration = 0,
    this.durationFull = 0,
    this.truncated = false,
    this.sampleRate = 0,
  });

  factory InstrumentResult.fromJson(Map<String, dynamic> json) {
    final raw = json['segments'];
    final list = <InstrumentSegment>[];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) {
          list.add(InstrumentSegment.fromJson(Map<String, dynamic>.from(e)));
        }
      }
    }
    final rawSum = json['summary'];
    final sumList = <InstrumentSummary>[];
    if (rawSum is List) {
      for (final e in rawSum) {
        if (e is Map) {
          sumList.add(InstrumentSummary.fromJson(Map<String, dynamic>.from(e)));
        }
      }
    }
    final dur = (json['duration'] as num?)?.toDouble() ?? 0;
    return InstrumentResult(
      label: json['label']?.toString() ?? '',
      segments: list,
      summary: sumList,
      duration: dur,
      durationFull: (json['duration_full'] as num?)?.toDouble() ?? dur,
      truncated: json['truncated'] == true,
      sampleRate: (json['sample_rate'] as num?)?.toInt() ?? 0,
    );
  }
}
