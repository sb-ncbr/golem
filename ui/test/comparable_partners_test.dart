import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geneweb/analysis/analysis_series.dart';
import 'package:geneweb/genes/gene.dart';
import 'package:geneweb/genes/gene_list.dart';
import 'package:geneweb/models/motif.dart';

Gene gene(String id, String sequence) =>
    Gene.fromFastaWithComments(['>$id', ';MARKERS {"atg": 1}', 'ATG$sequence']);

/// One series for the motif [definition] on [genes]
AnalysisSeries run(
  String name,
  String definition,
  List<Gene> genes, {
  String? stage = 'leaf',
  int min = 0,
  int max = 30,
  String? alignMarker = 'atg',
}) {
  return AnalysisSeries.run(
    geneList: GeneList.fromList(
      genes: genes,
      errors: const [],
      organism: null,
      colors: const {},
    ),
    min: min,
    max: max,
    bucketSize: 5,
    alignMarker: alignMarker,
    motif: Motif(name: definition, definitions: [definition]),
    name: name,
    color: const Color(0xFF000000),
  ).copyWith(stageKey: stage);
}

void main() {
  final g1 = gene('g1', 'CCAAGGTT'), g2 = gene('g2', 'AACCGGTT');
  final g3 = gene('g3', 'GGGGCCCC');
  final genes = [g1, g2];

  final reference = run('leaf - CC', 'CC', genes);

  test('another motif on the very same genes is a partner', () {
    final other = run('leaf - GG', 'GG', genes);
    expect(reference.comparablePartners([reference, other]), equals([other]));
  });

  test('the series itself and series of the same motif are not', () {
    final sameMotif = run('leaf - CC (2)', 'CC', genes);
    expect(reference.comparablePartners([reference, sameMotif]), isEmpty);
  });

  test('the order of the genes does not matter, the genes themselves do', () {
    final reordered = run('leaf - GG', 'GG', [g2, g1]);
    expect(reference.comparablePartners([reordered]), equals([reordered]));

    final otherGenes = run('leaf - GG', 'GG', [g1, g3]);
    expect(reference.comparablePartners([otherGenes]), isEmpty);
    final fewer = run('leaf - GG', 'GG', [g1]);
    expect(reference.comparablePartners([fewer]), isEmpty);
  });

  test('another stage or another interval cannot be compared', () {
    expect(
      reference.comparablePartners([
        run('root - GG', 'GG', genes, stage: 'root'),
      ]),
      isEmpty,
    );
    expect(
      reference.comparablePartners([run('x - GG', 'GG', genes, max: 20)]),
      isEmpty,
    );
    expect(
      reference.comparablePartners([run('x - GG', 'GG', genes, min: 1)]),
      isEmpty,
    );
    expect(
      reference.comparablePartners([
        run('x - GG', 'GG', genes, alignMarker: null),
      ]),
      isEmpty,
    );
  });

  test('variant curves are left out', () {
    final other = run('leaf - GG', 'GG', genes);
    final variant = other.variantSeries('GG', color: const Color(0xFFFF0000));
    expect(reference.comparablePartners([reference, variant]), isEmpty);
  });

  test('one series per motif, the first one wins', () {
    final first = run('leaf - GG - 90th', 'GG', genes);
    final second = run('leaf - GG - 50th', 'GG', genes);
    final third = run('leaf - TT', 'TT', genes);
    expect(
      reference.comparablePartners([first, second, third]),
      equals([first, third]),
    );
  });
}
