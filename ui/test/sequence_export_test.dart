import 'package:flutter_test/flutter_test.dart';
import 'package:geneweb/analysis/analysis_result.dart';
import 'package:geneweb/genes/gene.dart';
import 'package:geneweb/models/motif.dart';
import 'package:geneweb/output/sequence_export.dart';

/// 10 bp upstream | 10 bp 5'UTR (TSS = 11) | ATG + 7 bp coding (ATG = 21)
Gene tssGene() => Gene.fromFastaWithComments([
      '>G1',
      ';MARKERS {"atg": 21, "tss": 11}',
      'CCCCCCCCCCTTTTTTTTTTATGGGGGGGG',
    ]);

AnalysisResult hit(Gene gene, int start, String sequence) => AnalysisResult(
      gene: gene,
      motif: Motif(name: 'm', definitions: ['N']),
      rawPosition: start,
      position: start + sequence.length ~/ 2,
      match: 'N' * sequence.length,
      matchedSequence: sequence,
    );

String joined(List<SeqSegment> s) => s.map((e) => e.text).join();

void main() {
  group('buildSegments', () {
    test('splits regions at TSS and ATG, lower case outside the coding part',
        () {
      final segments = buildSegments(tssGene(), const []);
      expect(joined(segments), equals('cccccccccc${'t' * 10}ATGGGGGGGG'));
      expect(segments.map((s) => s.region).toSet(),
          equals(SeqRegion.values.toSet()));
      final tss = segments.firstWhere((s) => s.marker && s.region == SeqRegion.utr5);
      expect(tss.text, equals('t'));
      final atg = segments.firstWhere((s) => s.marker && s.region == SeqRegion.coding);
      expect(atg.text, equals('ATG'));
    });

    test('highlights motifs across a region boundary', () {
      final gene = tssGene();
      // covers the last 2 upstream bases and the first 2 bases of the 5'UTR
      final segments = buildSegments(gene, [hit(gene, 8, 'CCTT')]);
      expect(joined(segments), equals('cccccccccc${'t' * 10}ATGGGGGGGG'));
      final motif = segments.where((s) => s.motif).toList();
      expect(motif.map((s) => s.text).join(), equals('cctt'));
      expect(motif.first.region, equals(SeqRegion.upstream));
      expect(motif.last.region, equals(SeqRegion.utr5));
      // the TSS nucleotide is both a marker and part of the motif
      expect(motif.any((s) => s.motif && s.marker), isTrue);
    });

    test('overlapping matches are merged into one highlighted run', () {
      final gene = tssGene();
      final segments =
          buildSegments(gene, [hit(gene, 2, 'CCCC'), hit(gene, 4, 'CCCC')]);
      final motif = segments.where((s) => s.motif).toList();
      expect(motif, hasLength(1));
      expect(motif.single.text, equals('cccccc'));
    });

    test('crops to a window and clips matches to it', () {
      final gene = tssGene();
      final segments =
          buildSegments(gene, [hit(gene, 8, 'CCTT')], from: 9, to: 12);
      expect(joined(segments), equals('ctt'));
      expect(segments.where((s) => s.motif).map((s) => s.text).join(),
          equals('ctt'));
    });

    test('empty or out-of-range window gives no segments', () {
      expect(buildSegments(tssGene(), const [], from: 5, to: 5), isEmpty);
      expect(buildSegments(tssGene(), const [], from: 100, to: 200), isEmpty);
    });

    test('organisms without TSS: upstream of ATG, then coding', () {
      final gene = Gene.fromFastaWithComments(
          ['>G2', ';MARKERS {"atg": 6}', 'CCCCCATGGGG']);
      final segments = buildSegments(gene, const []);
      expect(segments.map((s) => s.region).toList(),
          equals([SeqRegion.upstream, SeqRegion.coding, SeqRegion.coding]));
      expect(joined(segments), equals('cccccATGGGG'));
    });

    test('sequences without markers are all upstream', () {
      final gene =
          Gene.fromFastaWithComments(['>G3', 'ACGTACGT']);
      final segments = buildSegments(gene, const []);
      expect(segments, hasLength(1));
      expect(segments.single.text, equals('acgtacgt'));
    });
  });

  group('writers', () {
    SequenceDocument document() {
      final gene = tssGene();
      return SequenceDocument(
        title: 'Series A & B',
        info: const ['Organism <test>'],
        highlightRgb: 0xFFE0B0,
        geneCount: 1,
        genes: [
          GeneSequence('>G1 (TSS 11, ATG 21)',
              buildSegments(gene, [hit(gene, 8, 'CCTT')])),
        ],
      );
    }

    test('docx package has the required parts and escapes text', () async {
      final progress = <double>[];
      final parts = await DocxSequenceWriter()
          .build(document(), onProgress: progress.add);
      expect(parts.keys.toSet(),
          equals({'[Content_Types].xml', '_rels/.rels', 'word/document.xml'}));
      final xml = parts['word/document.xml']!;
      expect(xml, contains('Series A &amp; B'));
      expect(xml, contains('Organism &lt;test&gt;'));
      expect(xml, contains('w:fill="FFE0B0"'));
      expect(xml, contains('<w:color w:val="D00000"/>'));
      expect(xml, contains('<w:u w:val="single"/>'));
      expect(progress.last, equals(1));
    });

    test('html page contains the sequence and the legend', () async {
      final html = await HtmlSequenceWriter().build(document());
      expect(html, contains('<!DOCTYPE html>'));
      expect(html, contains('Series A &amp; B'));
      expect(html, contains('class="m'));
      expect(html, contains('color:#E69500'));
      expect(html, contains('motif match'));
    });
  });

  test('lighten mixes with white', () {
    expect(lighten(0x000000, 0.5), equals(0x808080));
    expect(lighten(0xFF0000, 1), equals(0xFFFFFF));
    expect(lighten(0x123456, 0), equals(0x123456));
  });
}
