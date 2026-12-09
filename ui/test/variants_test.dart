import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geneweb/analysis/analysis_series.dart';
import 'package:geneweb/genes/gene.dart';
import 'package:geneweb/genes/gene_list.dart';
import 'package:geneweb/models/motif.dart';

/// A gene whose sequence is `ATG` followed by [body]; the ATG marker is at 1.
Gene gene(String id, String body) =>
    Gene.fromFastaWithComments(['>$id', ';MARKERS {"atg": 1}', 'ATG$body']);

AnalysisSeries run(List<Gene> genes,
    {int min = -1000, int max = 1000, int bucket = 10}) {
  return AnalysisSeries.run(
    geneList:
        GeneList.fromList(genes: genes, errors: const [], organism: null, colors: const {}),
    min: min,
    max: max,
    bucketSize: bucket,
    alignMarker: 'atg',
    motif: Motif(name: 'tgggcy', definitions: ['TGGGCY']),
    name: 'series',
    color: const Color(0xFF123456),
  );
}

void main() {
  // forward matches: TGGGCT x3, TGGGCC x1; reverse complement: AGCCCA x1
  final genes = [
    gene('g1', 'CCTGGGCTCCTGGGCCCCAGCCCACC'),
    gene('g2', 'CCTGGGCTCCTGGGCTCC'),
  ];

  group('observedVariants', () {
    test('resolves degenerate definitions to the variants that occur', () {
      final series = run(genes);
      final variants = series.observedVariants();
      expect({for (final v in variants) v.pattern: v.count},
          equals({'TGGGCT': 3, 'TGGGCC': 1, 'AGCCCA': 1}));
      // most frequent first, ties alphabetically
      expect(variants.map((v) => v.pattern).toList(),
          equals(['TGGGCT', 'AGCCCA', 'TGGGCC']));
      expect(variants.first.share, closeTo(3 / 5, 1e-9));
      expect(variants.first.shareOfAll, closeTo(3 / 5, 1e-9));
    });

    test('is empty when nothing matched', () {
      final series = run([gene('g', 'CCCCCCCC')]);
      expect(series.observedVariants(), isEmpty);
    });
  });

  group('drillDown', () {
    test('top level lists the definitions and their reverse complements', () {
      final top = run(genes).drillDown(null);
      expect({for (final r in top) r.pattern: r.count},
          equals({'TGGGCY': 4, 'RGCCCA': 1}));
    });

    test('expands one degenerate position', () {
      final down = run(genes).drillDown('TGGGCY');
      expect({for (final r in down) r.pattern: r.count},
          equals({'TGGGCT': 3, 'TGGGCC': 1}));
      expect(down.first.share, closeTo(3 / 4, 1e-9));
    });

    test('N drills down to proper sub-codes, never to itself or U', () {
      final codes = Motif.drillDownCodes('N');
      expect(codes.contains('N'), isFalse);
      expect(codes.contains('U'), isFalse);
      expect(codes.containsAll({'A', 'C', 'G', 'T', 'R', 'Y', 'B', 'V'}), isTrue);
    });
  });

  group('variantSeries', () {
    test('contains only the variant and keeps the parent link', () {
      final parent = run(genes);
      final variant =
          parent.variantSeries('TGGGCT', color: const Color(0xFFAA0000));
      expect(variant.isVariant, isTrue);
      expect(variant.variantOf, equals('series'));
      expect(variant.variantPattern, equals('TGGGCT'));
      expect(variant.name, equals('series › TGGGCT'));
      expect(variant.result, hasLength(3));
      expect(variant.distribution!.totalCount, equals(3));
      expect(variant.distribution!.totalGenesWithMotifCount, equals(2));
      // same denominator of genes as the parent
      expect(variant.distribution!.totalGenesCount,
          equals(parent.distribution!.totalGenesCount));
    });

    test('percentages of all variants add up to the parent curve', () {
      final parent = run(genes);
      final variants = [
        for (final p in ['TGGGCT', 'TGGGCC', 'AGCCCA'])
          parent.variantSeries(p, color: const Color(0xFF000000))
      ];
      final parentPoints = parent.distribution!.dataPoints!;
      for (var i = 0; i < parentPoints.length; i++) {
        final sum = variants
            .map((v) => v.distribution!.dataPoints![i].percent)
            .fold<double>(0, (a, b) => a + b);
        expect(sum, closeTo(parentPoints[i].percent, 1e-9),
            reason: 'bucket $i');
      }
    });

    test('copyWith keeps variant information', () {
      final variant = run(genes)
          .variantSeries('TGGGCT', color: const Color(0xFFAA0000))
          .copyWith(visible: false);
      expect(variant.isVariant, isTrue);
      expect(variant.variantPattern, equals('TGGGCT'));
    });
  });

  group('analysed interval', () {
    test('matches outside the interval are not counted', () {
      // matches sit at 5 - 11 bp behind the ATG marker; the interval ends at 8
      final all = run(genes, min: 0, max: 1000);
      final narrow = run(genes, min: 0, max: 8);
      expect(narrow.result!.length, lessThan(all.result!.length));
      expect(narrow.distribution!.totalCount, equals(narrow.result!.length));
      expect(narrow.distribution!.totalGenesWithMotifCount,
          lessThan(all.distribution!.totalGenesWithMotifCount + 1));
    });
  });
}
