class FreestyleAnchorScore {
  final int refIndex;
  final double errCents;
  final double? intervalErrCents;
  final String verdictCode;

  const FreestyleAnchorScore({
    required this.refIndex,
    required this.errCents,
    this.intervalErrCents,
    required this.verdictCode,
  });
}

class FreestyleScoreResult {
  final double? score;
  final String qualityStatus;
  final double? keyShiftCents;
  final double? eMean;
  final double? iMean;
  final double coverage;
  final int matched;
  final int requiredRef;
  final int principalUser;
  final List<FreestyleAnchorScore> anchors;

  const FreestyleScoreResult({
    required this.score,
    required this.qualityStatus,
    required this.keyShiftCents,
    required this.eMean,
    required this.iMean,
    required this.coverage,
    required this.matched,
    required this.requiredRef,
    required this.principalUser,
    required this.anchors,
  });
}

double freestyleAnchorLoss(double errCents) {
  final v = (errCents.abs() - 35.0) / 165.0;
  if (v <= 0.0) return 0.0;
  if (v >= 1.0) return 1.0;
  return v;
}

double _freestyleMedian(List<double> values) {
  final sorted = List<double>.from(values)..sort();
  final n = sorted.length;
  final mid = n ~/ 2;
  if (n.isOdd) return sorted[mid];
  return (sorted[mid - 1] + sorted[mid]) / 2.0;
}

String _freestyleVerdict(double errCents) {
  final a = errCents.abs();
  if (a <= 35.0) return 'ok';
  if (a <= 65.0) return 'minor';
  return 'off';
}

double _roundTo(double value, int places) {
  var mod = 1.0;
  for (var i = 0; i < places; i++) {
    mod *= 10.0;
  }
  return (value * mod).roundToDouble() / mod;
}

FreestyleScoreResult scoreFreestyleAnchors(
  List<double> refCents,
  List<double?> takeCents, {
  int? principalUserCount,
}) {
  if (refCents.length != takeCents.length) {
    throw ArgumentError('refCents and takeCents length mismatch');
  }
  final matched = <(int, double, double)>[];
  for (var i = 0; i < refCents.length; i++) {
    final u = takeCents[i];
    if (u != null && u.isFinite && refCents[i].isFinite) {
      matched.add((i, refCents[i], u));
    }
  }
  final adjacent = <(int, int, double, double, double, double)>[];
  for (var p = 1; p < matched.length; p++) {
    final prev = matched[p - 1];
    final cur = matched[p];
    if (cur.$1 == prev.$1 + 1) {
      adjacent.add((prev.$1, cur.$1, prev.$2, prev.$3, cur.$2, cur.$3));
    }
  }
  final nRef = refCents.length;
  final nMatched = matched.length;
  final principalUser = principalUserCount == null
      ? nMatched
      : (principalUserCount < nMatched ? nMatched : principalUserCount);
  final denom = nRef + principalUser;
  final coverage = denom > 0 ? (2.0 * nMatched / denom) : 0.0;

  if (nMatched < 3 || adjacent.isEmpty) {
    return FreestyleScoreResult(
      score: null,
      qualityStatus: 'insufficient_evidence',
      keyShiftCents: null,
      eMean: null,
      iMean: null,
      coverage: _roundTo(coverage, 6),
      matched: nMatched,
      requiredRef: nRef,
      principalUser: principalUser,
      anchors: const [],
    );
  }

  final diffs = [for (final m in matched) m.$3 - m.$2];
  final shift = _freestyleMedian(diffs);
  var eSum = 0.0;
  for (final m in matched) {
    eSum += freestyleAnchorLoss(m.$3 - m.$2 - shift);
  }
  var iSum = 0.0;
  final intervalErrByIdx = <int, double>{};
  for (final a in adjacent) {
    final diff = (a.$6 - a.$4) - (a.$5 - a.$3);
    iSum += freestyleAnchorLoss(diff);
    intervalErrByIdx[a.$2] = _roundTo(diff, 2);
  }
  final eMean = eSum / matched.length;
  final iMean = iSum / adjacent.length;
  final raw = 100.0 * coverage * (1.0 - 0.60 * eMean - 0.40 * iMean);
  final clamped = raw.clamp(0.0, 100.0).toDouble();

  final anchors = <FreestyleAnchorScore>[
    for (final m in matched)
      FreestyleAnchorScore(
        refIndex: m.$1,
        errCents: _roundTo(m.$3 - m.$2 - shift, 2),
        intervalErrCents: intervalErrByIdx[m.$1],
        verdictCode: _freestyleVerdict(m.$3 - m.$2 - shift),
      ),
  ];

  return FreestyleScoreResult(
    score: _roundTo(clamped, 2),
    qualityStatus: 'ok',
    keyShiftCents: _roundTo(shift, 2),
    eMean: _roundTo(eMean, 6),
    iMean: _roundTo(iMean, 6),
    coverage: _roundTo(coverage, 6),
    matched: nMatched,
    requiredRef: nRef,
    principalUser: principalUser,
    anchors: anchors,
  );
}
