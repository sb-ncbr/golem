import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:geneweb/analysis/analysis_result.dart';
import 'package:geneweb/analysis/analysis_series.dart';
import 'package:geneweb/genes/gene.dart';
import 'package:geneweb/models/motif.dart';

/// The previous implementation, kept as a reference: every kept match is
/// compared with the whole list (quadratic).
List<AnalysisResult> referenceFilter(List<AnalysisResult> list) {
  list.sort((a, b) => a.rawPosition.compareTo(b.rawPosition));
  final excluded = <AnalysisResult>[];
  final included = <AnalysisResult>[];
  for (final result in list) {
    if (excluded.contains(result)) continue;
    included.add(result);
    excluded.addAll(list.where((e) =>
        result != e &&
        e.rawPosition >= result.rawPosition &&
        e.rawPosition < result.rawPosition + result.match.length));
  }
  return included;
}

final gene = Gene.fromFastaWithComments(['>g', 'ACGTACGTAC']);
final motif = Motif(name: 'm', definitions: ['N']);

AnalysisResult at(int start, int length) => AnalysisResult(
      gene: gene,
      motif: motif,
      rawPosition: start,
      position: start + length ~/ 2,
      match: 'N' * length,
      matchedSequence: 'A' * length,
    );

void main() {
  group('filterOverlappingMatches', () {
    test('the first of overlapping matches wins', () {
      final a = at(0, 5), b = at(3, 5), c = at(5, 5), d = at(20, 3);
      final kept = AnalysisSeries.filterOverlappingMatches([d, b, c, a]);
      // a covers 0..4: b (3) is dropped; c (5) starts after a and is kept
      expect(kept, equals([a, c, d]));
    });

    test('touching matches do not overlap', () {
      final a = at(0, 4), b = at(4, 4);
      expect(AnalysisSeries.filterOverlappingMatches([b, a]), equals([a, b]));
    });

    test('matches that start at the same position keep one', () {
      final kept = AnalysisSeries.filterOverlappingMatches(
          [at(7, 6), at(7, 6), at(7, 6)]);
      expect(kept, hasLength(1));
    });

    test('a long match hides a short one that is after a medium one', () {
      // kept: long 0..9; the medium one starts inside it, the short one too
      final long = at(0, 10), medium = at(2, 3), short = at(8, 2);
      expect(AnalysisSeries.filterOverlappingMatches([short, medium, long]),
          equals([long]));
    });

    test('empty list and single match', () {
      expect(AnalysisSeries.filterOverlappingMatches([]), isEmpty);
      final one = at(3, 4);
      expect(AnalysisSeries.filterOverlappingMatches([one]), equals([one]));
    });

    test('same matches, in the same order, as the previous implementation', () {
      final random = Random(7);
      for (var round = 0; round < 3000; round++) {
        final count = random.nextInt(60);
        // few positions and mixed lengths: many overlaps and many ties
        final original = [
          for (var i = 0; i < count; i++)
            at(random.nextInt(40), [3, 5, 7, 10][random.nextInt(4)])
        ];
        final expected = referenceFilter(List.of(original));
        final actual = AnalysisSeries.filterOverlappingMatches(List.of(original));
        expect(actual.length, equals(expected.length), reason: 'round $round');
        for (var i = 0; i < actual.length; i++) {
          expect(identical(actual[i], expected[i]), isTrue,
              reason: 'round $round, position $i');
        }
      }
    });

    test('a gene with tens of thousands of matches is filtered quickly', () {
      // the old implementation needs many minutes for this
      final many = [for (var i = 0; i < 200000; i++) at(i * 2, 4)];
      final watch = Stopwatch()..start();
      final kept = AnalysisSeries.filterOverlappingMatches(many);
      watch.stop();
      expect(kept.length, equals(100000)); // every second one survives
      expect(watch.elapsedMilliseconds, lessThan(2000));
    });
  });
}
