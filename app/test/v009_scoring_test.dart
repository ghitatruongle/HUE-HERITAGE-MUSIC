import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_heritage_music/services/learning/freestyle_scorer.dart';

void main() {
  test('Freestyle matches 24 shared synthetic Python cases', () {
    final rows =
        jsonDecode(File('test/fixtures/freestyle_009.json').readAsStringSync())
            as List;
    expect(rows.length, greaterThanOrEqualTo(24));
    for (final row in rows) {
      final result = scoreFreestyleAnchors(
          [for (final num x in row['ref']) x.toDouble()],
          [for (final num? x in row['take']) x?.toDouble()]);
      expect(result.score,
          row['score'] == null ? isNull : closeTo(row['score'], 0.011),
          reason: row['name']);
      expect(result.coverage, closeTo(row['coverage'], 0.00001));
    }
    expect(
        scoreFreestyleAnchors([0, 1, 2, 3], [0, 1, double.nan, double.infinity])
            .score,
        isNull);
    expect(
        scoreFreestyleAnchors([0, 1, 2], [0, 1, 2], principalUserCount: 0)
            .coverage,
        1);
  });
}
