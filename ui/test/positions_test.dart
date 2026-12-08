import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geneweb/analysis/analysis_series.dart';
import 'package:geneweb/genes/gene.dart';
import 'package:geneweb/genes/gene_list.dart';
import 'package:geneweb/models/motif.dart';
import 'package:geneweb/output/sequence_export.dart';

/// `CC ATG CC` - the ATG starts at the 3rd nucleotide (marker 3, 1-based).
Gene gene() => Gene.fromFastaWithComments(
    ['>g', ';MARKERS {"atg": 3, "tss": 1}', 'CCATGCC']);

AnalysisSeries run(String motif,
    {String? alignMarker = 'atg', int min = -1000, int max = 1000, int bucket = 10}) {
  return AnalysisSeries.run(
    geneList: GeneList.fromList(
        genes: [gene()], errors: const [], organism: null, colors: const {}),
    min: min,
    max: max,
    bucketSize: bucket,
    alignMarker: alignMarker,
    motif: Motif(name: motif, definitions: [motif]),
    name: motif,
    color: const Color(0xFF000000),
  );
}

/// Relative positions of the matches of [base] (every motif is searched on
/// both strands, so searching for `A` also finds the `T`s - filter them out).
List<num> positions(AnalysisSeries series, [String? base]) => [
      for (final r in series.result!)
        if (base == null || r.matchedSequence == base)
          series.distribution!.relativePosition(r)!
    ]..sort();

void main() {
  group('positions relative to a marker', () {
    test('the A of the ATG is at 0, its neighbours at -1 and +1', () {
      expect(positions(run('A'), 'A'), equals([0])); // the A of ATG
      expect(positions(run('T'), 'T'), equals([1])); // the T of ATG
      expect(positions(run('G'), 'G'), equals([2])); // the G of ATG
      // the CCs before the ATG are at -2 and -1, the ones after at +3, +4
      expect(positions(run('C'), 'C'), equals([-2, -1, 3, 4]));
    });

    test('the same holds for the TSS marker', () {
      // marker 1 = the very first nucleotide is the TSS = position 0
      expect(positions(run('C', alignMarker: 'tss'), 'C'), equals([0, 1, 5, 6]));
    });

    test('mapping to the sequence start is not shifted', () {
      expect(positions(run('A', alignMarker: null), 'A'), equals([2]));
    });

    test('the marker nucleotide falls into the bucket that starts at 0', () {
      final series = run('A', min: -10, max: 10);
      final points = series.distribution!.dataPoints!;
      // the A (0) and the T found on the other strand (+1) are both in <0; 10)
      expect(points.where((p) => p.count > 0).map((p) => p.min).toList(),
          equals([0]));
    });

    test('the nucleotide right before the marker is in the previous bucket', () {
      final series = run('C', min: -10, max: 10);
      final points = series.distribution!.dataPoints!;
      expect(points.first.count, equals(2)); // <-10; 0): the CCs at -2, -1
      expect(points.last.count, equals(3)); // <0; 10): C at 3, 4 and the G at 2
    });

    test('an interval that starts at 0 begins with the marker nucleotide', () {
      final series = run('N', min: 0, max: 3); // every nucleotide
      expect(positions(series), equals([0, 1, 2, 3])); // max is included
      expect(series.result!.map((r) => r.matchedSequence).join(), equals('ATGC'));
    });
  });

  group('Gene.alignOffset', () {
    test('markers are 1-based, the offset is the 0-based index', () {
      expect(gene().alignOffset('atg'), equals(2));
      expect(gene().alignOffset('tss'), equals(0));
    });

    test('no marker means the sequence start; unknown marker means null', () {
      expect(gene().alignOffset(null), equals(0));
      expect(gene().alignOffset('nope'), isNull);
    });
  });

  group('intervalWindow', () {
    test('cuts out exactly the analysed interval', () {
      final g = gene();
      final (from, to) = intervalWindow(g.data.length, -2, 2, g.alignOffset('atg')!);
      expect(g.data.substring(from, to), equals('CCATG')); // -2 ... +2
    });

    test('is the same part that the analysis counted', () {
      final series = run('N', min: -1, max: 2); // C, A, T
      final g = gene();
      final (from, to) = intervalWindow(g.data.length, -1, 2, g.alignOffset('atg')!);
      expect(g.data.substring(from, to),
          equals(series.result!.map((r) => r.matchedSequence).join()));
    });

    test('is cropped to the sequence', () {
      expect(intervalWindow(7, -1000, 1000, 2), equals((0, 7)));
      expect(intervalWindow(7, 50, 60, 2), equals((7, 7)));
    });
  });
}
