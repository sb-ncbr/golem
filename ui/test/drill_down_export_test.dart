import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geneweb/analysis/analysis_series.dart';
import 'package:geneweb/genes/gene.dart';
import 'package:geneweb/genes/gene_list.dart';
import 'package:geneweb/models/motif.dart';
import 'package:geneweb/output/drill_down_export.dart';
import 'package:geneweb/output/drill_down_table.dart';

Gene gene(String id, String body) =>
    Gene.fromFastaWithComments(['>$id', ';MARKERS {"atg": 1}', 'ATG$body']);

AnalysisSeries series(List<String> definitions, List<Gene> genes) =>
    AnalysisSeries.run(
      geneList: GeneList.fromList(
          genes: genes, errors: const [], organism: null, colors: const {}),
      min: -1000,
      max: 1000,
      bucketSize: 10,
      alignMarker: 'atg',
      motif: Motif(name: definitions.join('/'), definitions: definitions),
      name: 'my series',
      color: const Color(0xFF000000),
    );

// forward matches: TGGGCT x3 (g1 x1, g2 x2), TGGGCC x1 (g1);
// reverse complement: AGCCCA x1 (g1)
final genes = [
  gene('g1', 'CCTGGGCTCCTGGGCCCCAGCCCACC'),
  gene('g2', 'CCTGGGCTCCTGGGCTCC'),
];
final tgggcy = series(['TGGGCY'], genes);

ExportTable build(AnalysisSeries s, DrillDownTableOptions options,
    {List<String> path = const []}) {
  final pattern = path.isEmpty ? null : path.last;
  return buildDrillDownTable(
      series: s,
      path: path,
      shown: s.drillDown(pattern),
      options: options);
}

List<Object?> column(ExportTable t, String header) {
  final i = t.header.indexWhere((h) => h.startsWith(header));
  expect(i >= 0, isTrue, reason: 'no column "$header" in ${t.header}');
  return [for (final row in t.rows) row[i]];
}

void main() {
  group('current level (what is on the screen)', () {
    test('default columns, percent with 2 decimals', () {
      final t = build(tgggcy, const DrillDownTableOptions());
      expect(
          t.header,
          equals([
            'Series',
            'Parent pattern',
            'Pattern',
            'Count',
            'Share of selection [%]',
            'Share of all results [%]'
          ]));
      expect(t.rows, hasLength(2));
      expect(t.rows[0], equals(['my series', '', 'TGGGCY', 4, 80.0, 80.0]));
      expect(t.rows[1], equals(['my series', '', 'RGCCCA', 1, 20.0, 20.0]));
    });

    test('a drilled-down level has the clicked pattern as parent', () {
      final t = build(tgggcy, const DrillDownTableOptions(), path: ['TGGGCY']);
      expect(column(t, 'Parent pattern'), equals(['TGGGCY', 'TGGGCY']));
      expect(column(t, 'Pattern'), equals(['TGGGCT', 'TGGGCC']));
      expect(column(t, 'Count'), equals([3, 1]));
      expect(column(t, 'Share of selection'), equals([75.0, 25.0]));
      expect(column(t, 'Share of all'), equals([60.0, 20.0]));
    });

    test('shares as fractions with the chosen number of decimals', () {
      final t = build(
          tgggcy,
          const DrillDownTableOptions(sharesAsPercent: false, decimals: 3),
          path: ['TGGGCY']);
      expect(t.header.last, equals('Share of all results [fraction]'));
      expect(column(t, 'Share of selection'), equals([0.75, 0.25]));
      expect(column(t, 'Share of all'), equals([0.6, 0.2]));
      expect(t.decimals, equals(3));
    });

    test('rounds shares to the decimals', () {
      final three = series(['TGGGCY'], [
        gene('a', 'CCTGGGCTCC'),
        gene('b', 'CCTGGGCTCC'),
        gene('c', 'CCTGGGCCCC'),
      ]);
      final t = build(three,
          const DrillDownTableOptions(decimals: 1), path: ['TGGGCY']);
      expect(column(t, 'Share of selection'), equals([66.7, 33.3]));
    });

    test('only the chosen columns, in the usual order', () {
      final t = build(
          tgggcy,
          const DrillDownTableOptions(
              columns: {ExportColumn.count, ExportColumn.pattern}));
      expect(t.header, equals(['Pattern', 'Count']));
      expect(t.rows.first, equals(['TGGGCY', 4]));
    });

    test('number of genes with the pattern', () {
      final t = build(
          tgggcy,
          const DrillDownTableOptions(columns: {
            ExportColumn.pattern,
            ExportColumn.count,
            ExportColumn.genes
          }),
          path: ['TGGGCY']);
      // TGGGCT: g1 once + g2 twice = 3 matches in 2 genes; TGGGCC: 1 gene
      expect(t.rows, equals([
        ['TGGGCT', 3, 2],
        ['TGGGCC', 1, 1],
      ]));
    });

    test('minimum count leaves rows out; sorting by pattern', () {
      final t = build(tgggcy,
          const DrillDownTableOptions(minCount: 2), path: ['TGGGCY']);
      expect(column(t, 'Pattern'), equals(['TGGGCT']));
      final sorted = build(tgggcy,
          const DrillDownTableOptions(sort: ExportSort.pattern),
          path: ['TGGGCY']);
      expect(column(sorted, 'Pattern'), equals(['TGGGCC', 'TGGGCT']));
    });
  });

  group('all observed variants', () {
    test('lists the concrete sequences that occurred', () {
      final t = build(tgggcy,
          const DrillDownTableOptions(scope: DrillDownScope.observedVariants));
      expect(column(t, 'Pattern'), equals(['TGGGCT', 'AGCCCA', 'TGGGCC']));
      expect(column(t, 'Count'), equals([3, 1, 1]));
      expect(column(t, 'Parent pattern'), equals(['', '', '']));
      expect(column(t, 'Share of all'), equals([60.0, 20.0, 20.0]));
    });

    test('does not depend on the level that is shown', () {
      final a = build(tgggcy,
          const DrillDownTableOptions(scope: DrillDownScope.observedVariants));
      final b = build(tgggcy,
          const DrillDownTableOptions(scope: DrillDownScope.observedVariants),
          path: ['TGGGCY']);
      expect(b.rows, equals(a.rows));
    });
  });

  group('tree', () {
    const treeOptions = DrillDownTableOptions(
      scope: DrillDownScope.tree,
      columns: {
        ExportColumn.level,
        ExportColumn.parent,
        ExportColumn.pattern,
        ExportColumn.count,
        ExportColumn.shareOfParent,
      },
    );

    test('whole motif: definitions, then their variants below them', () {
      final t = build(tgggcy, treeOptions);
      expect(t.rows, equals([
        [0, '', 'TGGGCY', 4, 80.0],
        [1, 'TGGGCY', 'TGGGCT', 3, 75.0],
        [1, 'TGGGCY', 'TGGGCC', 1, 25.0],
        [0, '', 'RGCCCA', 1, 20.0],
        [1, 'RGCCCA', 'AGCCCA', 1, 100.0], // GGCCCA never occurred: not listed
      ]));
    });

    test('below a selected pattern', () {
      final t = build(tgggcy, treeOptions, path: ['TGGGCY']);
      expect(t.rows.map((r) => r[2]).toList(),
          equals(['TGGGCY', 'TGGGCT', 'TGGGCC']));
      expect(t.rows.first.sublist(0, 2), equals([0, '']));
      expect(t.rows.first.last, equals(80.0)); // share of the whole series
    });

    test('children add up to their parent and each variant appears once', () {
      final s = series(['RY'], [
        gene('a', 'CCATCGCTAGGTCACTTGCA'),
        gene('b', 'GTCATCGCCTAGGATTCGCA'),
      ]);
      final t = build(
          s,
          const DrillDownTableOptions(scope: DrillDownScope.tree, columns: {
            ExportColumn.level,
            ExportColumn.pattern,
            ExportColumn.count,
          }));
      // sum of the counts of the direct children == count of the parent
      for (var i = 0; i < t.rows.length; i++) {
        final level = t.rows[i][0] as int;
        var childSum = 0;
        var hasChildren = false;
        for (var j = i + 1; j < t.rows.length; j++) {
          final l = t.rows[j][0] as int;
          if (l <= level) break;
          if (l == level + 1) {
            childSum += t.rows[j][2] as int;
            hasChildren = true;
          }
        }
        if (hasChildren) {
          expect(childSum, equals(t.rows[i][2]), reason: 'row $i ${t.rows[i]}');
        }
      }
      // the concrete leaves are exactly the observed variants
      final leaves = [
        for (final r in t.rows)
          if (!(r[1] as String).contains(RegExp('[^ACGT]'))) r[1] as String
      ];
      final observed = s.observedVariants().map((v) => v.pattern).toSet();
      expect(leaves.toSet(), equals(observed));
      expect(leaves.length, equals(observed.length));
    });

    test('minimum count prunes the tree', () {
      final t = build(
          tgggcy,
          treeOptions.copyWith(minCount: 2),
          path: const []);
      expect(t.rows.map((r) => r[2]).toList(), equals(['TGGGCY', 'TGGGCT']));
    });

    test('treeChildren resolves the first degenerate position into bases', () {
      expect(treeChildren('TGGGCY'), equals(['TGGGCC', 'TGGGCT']));
      expect(treeChildren('RY'), equals(['AY', 'GY']));
      expect(treeChildren('ANA'), equals(['AAA', 'ACA', 'AGA', 'ATA']));
      expect(treeChildren('ACGT'), isEmpty);
    });
  });

  group('matches', () {
    test('one row per match with gene and position', () {
      final t = build(tgggcy,
          const DrillDownTableOptions(scope: DrillDownScope.matches));
      expect(t.header, equals([
        'Series',
        'Gene',
        'Position relative to ATG [bp]',
        'Start in the sequence (1-based)',
        'Matched sequence',
        'Matched pattern',
      ]));
      expect(t.rows, hasLength(5));
      // sorted by gene, then by position
      expect(column(t, 'Gene'), equals(['g1', 'g1', 'g1', 'g2', 'g2']));
      final positions = column(t, 'Position').cast<int>();
      expect(positions.sublist(0, 3), equals([...positions.sublist(0, 3)]..sort()));
      // g1 = ATG CC TGGGCT ...: the first match starts at nucleotide 6 (1-based)
      expect(t.rows.first[3], equals(6));
      expect(t.rows.first[4], equals('TGGGCT'));
      expect(t.rows.first[5], equals('TGGGCY'));
      // position relative to the A of the ATG: index 5 - 0 + floor(6/2) = 8
      expect(t.rows.first[2], equals(8));
    });

    test('only the matches of the selected pattern', () {
      final t = build(tgggcy,
          const DrillDownTableOptions(scope: DrillDownScope.matches),
          path: ['TGGGCC']);
      expect(column(t, 'Matched sequence'), equals(['TGGGCC']));
    });

    test('the series column can be left out', () {
      final t = build(
          tgggcy,
          const DrillDownTableOptions(
              scope: DrillDownScope.matches, columns: {ExportColumn.pattern}));
      expect(t.header.first, equals('Gene'));
    });
  });

  group('writers', () {
    const table = ExportTable(
      ['Series', 'Pattern', 'Count', 'Share [%]'],
      [
        ['a; "b"', 'TGGGCT', 3, 75.0],
        ['a; "b"', 'TGGGCC', 1, null],
      ],
    );
    final export = DrillDownExport(table);

    test('TSV with decimal point or decimal comma', () {
      expect(export.toTsv().split('\n')[1], equals('a; "b"\tTGGGCT\t3\t75.00'));
      expect(export.toTsv(decimalComma: true).split('\n')[1],
          equals('a; "b"\tTGGGCT\t3\t75,00'));
      expect(export.toTsv().split('\n')[2], equals('a; "b"\tTGGGCC\t1\t'));
      expect(export.toTsv(includeHeader: false).split('\n'), hasLength(2));
    });

    test('european CSV (Czech Excel): ; separator, decimal comma, BOM, CRLF', () {
      final bytes = export.toCsvBytes(flavour: CsvFlavour.european);
      expect(bytes.take(3).toList(), equals([0xEF, 0xBB, 0xBF]));
      final lines = utf8.decode(bytes.skip(3).toList()).split('\r\n');
      expect(lines, hasLength(3));
      expect(lines[0], equals('Series;Pattern;Count;Share [%]'));
      // the cell contains the separator and quotes, so it is quoted
      expect(lines[1], equals('"a; ""b""";TGGGCT;3;75,00'));
    });

    test('international CSV: comma separator, decimal point', () {
      final lines = utf8
          .decode(export.toCsvBytes().skip(3).toList())
          .split('\r\n');
      expect(lines[0], equals('Series,Pattern,Count,Share [%]'));
      expect(lines[1], equals('"a; ""b""",TGGGCT,3,75.00'));
    });

    test('CSV without BOM and without header', () {
      final bytes = export.toCsvBytes(bom: false, includeHeader: false);
      expect(bytes.first, isNot(0xEF));
      expect(utf8.decode(bytes).split('\r\n'), hasLength(2));
    });

    test('the default CSV flavour follows the language', () {
      expect(defaultCsvFlavour('cs'), equals(CsvFlavour.european));
      expect(defaultCsvFlavour('DE'), equals(CsvFlavour.european));
      expect(defaultCsvFlavour('en'), equals(CsvFlavour.international));
      expect(CsvFlavour.european.separator, equals(';'));
      expect(CsvFlavour.international.decimalComma, isFalse);
    });
  });
}
