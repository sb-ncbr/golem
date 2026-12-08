import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geneweb/analysis/analysis_options.dart';
import 'package:geneweb/analysis/analysis_series.dart';
import 'package:geneweb/genes/gene.dart';
import 'package:geneweb/genes/gene_list.dart';
import 'package:geneweb/models/motif.dart';

/// Series over the given genes; motif `N` = every nucleotide is a match.
AnalysisSeries series(List<Gene> genes,
    {required int min,
    required int max,
    int bucket = 1,
    String? alignMarker,
    String motif = 'N'}) {
  return AnalysisSeries.run(
    geneList:
        GeneList.fromList(genes: genes, errors: const [], organism: null, colors: const {}),
    min: min,
    max: max,
    bucketSize: bucket,
    alignMarker: alignMarker,
    motif: Motif(name: motif, definitions: [motif]),
    name: 's',
    color: const Color(0xFF000000),
  );
}

Gene plain(String id, String sequence) =>
    Gene.fromFastaWithComments(['>$id', sequence]);

List<num> positions(AnalysisSeries s) =>
    [for (final r in s.result!) s.distribution!.relativePosition(r)!]..sort();

void main() {
  group('interval (changes.patch: search only in the given interval)', () {
    final genes = [plain('g1', 'ACGTACGTAC'), plain('g2', 'CCCCCCCCCC')];

    test('the interval includes both ends: <min; max>', () {
      final s = series(genes, min: 2, max: 5);
      expect(positions(s), equals([2, 2, 3, 3, 4, 4, 5, 5])); // two genes
    });

    test('a match exactly at max is counted and is in the last bucket', () {
      // interval <0; 9> and bucket 3: buckets <0;3) <3;6) <6;9> - 10 positions
      final s = series([plain('g', 'ACGTACGTAC')], min: 0, max: 9, bucket: 3);
      final points = s.distribution!.dataPoints!;
      expect(points.map((p) => p.count).toList(), equals([3, 3, 4]));
      expect(points.last.label, equals('<6; 9>'));
      expect(points.first.label, equals('<0; 3)'));
      expect(s.distribution!.totalCount, equals(10));
    });

    test('totals describe the interval, not the whole sequence', () {
      final wide = series(genes, min: 0, max: 10);
      final narrow = series(genes, min: 2, max: 5);
      expect(wide.distribution!.totalCount, equals(20));
      expect(narrow.distribution!.totalCount, equals(8)); // 4 positions x 2
      expect(narrow.distribution!.totalGenesWithMotifCount, equals(2));
      // results (used by drill-down and exports) agree with the distribution
      expect(narrow.result!.length, equals(narrow.distribution!.totalCount));
    });

    test('narrowing the interval changes the genes-with-motif total', () {
      final onlyFirst = [plain('g1', 'AAAAACCCCC'), plain('g2', 'CCCCCCCCCC')];
      final s = series(onlyFirst, min: 0, max: 5, motif: 'A');
      expect(s.distribution!.totalGenesWithMotifCount, equals(1));
      // the same motif, but the interval does not cover the A's
      final none = series(onlyFirst, min: 5, max: 10, motif: 'A');
      expect(none.distribution!.totalGenesWithMotifCount, equals(0));
      expect(none.distribution!.totalCount, equals(0));
    });

    test('genes without the marker are skipped instead of crashing', () {
      final noMarker = plain('g', 'ACGTACGT');
      final s = series([noMarker], min: -10, max: 10, alignMarker: 'atg');
      expect(s.result, isEmpty);
      expect(s.distribution!.totalCount, equals(0));
    });
  });

  group('buckets', () {
    final genes = [plain('g', 'ACGTACGTAC')];

    test('a partial last bucket is kept and clipped to max', () {
      final s = series(genes, min: 0, max: 10, bucket: 4);
      final points = s.distribution!.dataPoints!;
      expect(points.map((p) => (p.min, p.max)).toList(),
          equals([(0, 4), (4, 8), (8, 10)]));
      expect(points.map((p) => p.count).toList(), equals([4, 4, 2]));
      expect(points.map((p) => p.label).last, equals('<8; 10>'));
    });

    test('an interval that is a multiple of the bucket has equal buckets', () {
      final s = series(genes, min: 0, max: 10, bucket: 5);
      expect(s.distribution!.dataPoints!.map((p) => p.count).toList(),
          equals([5, 5]));
    });

    test('percentages add up to 1 and nothing is lost between buckets', () {
      final s = series(genes, min: 0, max: 10, bucket: 3);
      final points = s.distribution!.dataPoints!;
      expect(points.fold<int>(0, (n, p) => n + p.count), equals(10));
      expect(points.fold<double>(0, (n, p) => n + p.percent), closeTo(1, 1e-9));
    });

    test('no matches gives zeros, not NaN', () {
      final s = series(genes, min: 0, max: 10, bucket: 5, motif: 'W')
          .distribution!;
      // `W` = A or T; use a sequence without any
      final empty = series([plain('x', 'CCCCCCCCCC')], min: 0, max: 10, bucket: 5, motif: 'W')
          .distribution!;
      expect(s.totalCount, greaterThan(0));
      for (final p in empty.dataPoints!) {
        expect(p.count, equals(0));
        expect(p.percent, equals(0.0));
        expect(p.genesPercent, equals(0.0));
        expect(p.percent.isNaN, isFalse);
      }
    });
  });

  group('gene percentages are relative to the genes actually analysed', () {
    final withMarker = Gene.fromFastaWithComments(
        ['>a', ';MARKERS {"atg": 1}', 'ATGCCCCCCC']);
    final withMarker2 = Gene.fromFastaWithComments(
        ['>b', ';MARKERS {"atg": 1}', 'ATGAAAAAAA']);
    final withoutMarker = plain('c', 'ATGAAAAAAA');

    AnalysisSeries run({Set<String>? allowed, String? marker = 'atg'}) =>
        AnalysisSeries.run(
          geneList: GeneList.fromList(
              genes: [withMarker, withMarker2, withoutMarker],
              errors: const [],
              organism: null,
              colors: const {}),
          min: 0,
          max: 9,
          bucketSize: 10,
          alignMarker: marker,
          motif: Motif(name: 'A', definitions: ['A']),
          name: 's',
          color: const Color(0xFF000000),
          allowedGeneIds: allowed,
        );

    test('genes without the marker are not in the denominator', () {
      final s = run();
      expect(s.analysedGenes.map((g) => g.geneId).toList(), equals(['a', 'b']));
      expect(s.distribution!.totalGenesCount, equals(2));
      // gene b has A's, gene a has the A of the ATG: both in the only bucket
      expect(s.distribution!.dataPoints!.single.genesPercent, equals(1.0));
    });

    test('mapping to the sequence start keeps every gene', () {
      final s = run(marker: null);
      expect(s.distribution!.totalGenesCount, equals(3));
    });

    test('match-all mode: only the allowed genes are in the denominator', () {
      final s = run(allowed: {'b'});
      expect(s.analysedGenes.map((g) => g.geneId).toList(), equals(['b']));
      expect(s.distribution!.totalGenesCount, equals(1));
      expect(s.distribution!.dataPoints!.single.genesPercent, equals(1.0));
    });

    test('variant series use the same denominator as their parent', () {
      final parent = run(allowed: {'a', 'b'});
      final variant = parent.variantSeries('A', color: const Color(0xFFFF0000));
      expect(variant.distribution!.totalGenesCount,
          equals(parent.distribution!.totalGenesCount));
      expect(variant.analysedGenes, hasLength(2));
    });
  });

  test('the marker limit is 1000 bp', () {
    expect(AnalysisOptions.maxMarkerDistance, equals(1000));
  });
}
