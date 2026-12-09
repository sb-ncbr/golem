import 'dart:typed_data';

import 'package:geneweb/analysis/analysis_result.dart';
import 'package:geneweb/genes/gene.dart';

/// Parts of a gene sequence that are drawn in different colors.
enum SeqRegion {
  /// Before the TSS (or before the ATG when the organism has no TSS data)
  upstream,

  /// Between the TSS and the ATG (5'UTR)
  utr5,

  /// From the ATG on (protein coding part)
  coding,
}

/// Output format of the colored sequences.
enum SequenceFormat { docx, html }

/// What to export.
class SequenceExportOptions {
  /// Export only the genes that contain at least one match of the series
  final bool onlyGenesWithMotif;

  /// Export only the analysed interval instead of the whole sequence
  final bool intervalOnly;

  final SequenceFormat format;

  const SequenceExportOptions({
    this.onlyGenesWithMotif = true,
    this.intervalOnly = false,
    this.format = SequenceFormat.docx,
  });
}

/// Colors (RRGGBB) of the regions. Same scheme as in the GOLEM mock-up:
/// black before TSS, red 5'UTR, orange protein coding part.
const Map<SeqRegion, int> kRegionColors = {
  SeqRegion.upstream: 0x000000,
  SeqRegion.utr5: 0xD00000,
  SeqRegion.coding: 0xE69500,
};

/// Describes the colors for the user (used in the legend of the document).
const Map<SeqRegion, String> kRegionLabels = {
  SeqRegion.upstream: 'upstream of TSS (of ATG if there is no TSS)',
  SeqRegion.utr5: "5'UTR (between TSS and ATG)",
  SeqRegion.coding: 'protein coding part (from ATG)',
};

/// A run of nucleotides with the same formatting.
class SeqSegment {
  final String text;
  final SeqRegion region;

  /// Part of a motif match
  final bool motif;

  /// TSS nucleotide or the ATG codon
  final bool marker;

  const SeqSegment(this.text, this.region,
      {this.motif = false, this.marker = false});

  @override
  String toString() =>
      'SeqSegment($text, ${region.name}${motif ? ', motif' : ''}${marker ? ', marker' : ''})';
}

/// Splits the sequence of [gene] into formatted segments.
///
/// * regions are derived from the `tss` / `atg` markers (1-based positions),
/// * [hits] are the motif matches to highlight (`rawPosition` is 0-based),
/// * [from] / [to] optionally crop the sequence to `[from; to)` (0-based).
///
/// Nucleotides outside the coding part are written in lower case, the coding
/// part in upper case, so the structure survives copying as plain text.
List<SeqSegment> buildSegments(Gene gene, Iterable<AnalysisResult> hits,
    {int? from, int? to}) {
  final data = gene.data;
  final length = data.length;
  final start = (from ?? 0).clamp(0, length);
  final end = (to ?? length).clamp(start, length);
  if (start == end) return const [];

  final atg = gene.markers['atg'];
  final tss = gene.markers['tss'];
  final atgIndex = atg == null ? null : atg - 1;
  final tssIndex = tss == null ? null : tss - 1;

  final motifMask = Uint8List(end - start);
  for (final hit in hits) {
    final hitStart = hit.rawPosition.toInt();
    final hitEnd = hitStart + hit.matchedSequence.length;
    for (var i = hitStart < start ? start : hitStart;
        i < (hitEnd > end ? end : hitEnd);
        i++) {
      motifMask[i - start] = 1;
    }
  }

  SeqRegion regionAt(int i) {
    if (atgIndex != null && i >= atgIndex) return SeqRegion.coding;
    if (tssIndex != null && i >= tssIndex) return SeqRegion.utr5;
    return SeqRegion.upstream;
  }

  bool markerAt(int i) =>
      i == tssIndex || (atgIndex != null && i >= atgIndex && i < atgIndex + 3);

  int keyAt(int i) =>
      regionAt(i).index | (motifMask[i - start] << 2) | ((markerAt(i) ? 1 : 0) << 3);

  final segments = <SeqSegment>[];
  void flush(int segmentStart, int segmentEnd, int key) {
    final region = SeqRegion.values[key & 3];
    final text = data.substring(segmentStart, segmentEnd);
    segments.add(SeqSegment(
      region == SeqRegion.coding ? text.toUpperCase() : text.toLowerCase(),
      region,
      motif: key & 4 != 0,
      marker: key & 8 != 0,
    ));
  }

  var segmentStart = start;
  var segmentKey = keyAt(start);
  for (var i = start + 1; i < end; i++) {
    final key = keyAt(i);
    if (key != segmentKey) {
      flush(segmentStart, i, segmentKey);
      segmentStart = i;
      segmentKey = key;
    }
  }
  flush(segmentStart, end, segmentKey);
  return segments;
}

/// The part `[from; to)` of a sequence of [length] nucleotides that lies in
/// the interval <[min]; [max]> (both ends included) of positions counted from
/// the nucleotide at index [offset] (see `Gene.alignOffset`), cropped to the
/// sequence.
(int, int) intervalWindow(int length, int min, int max, int offset) =>
    ((min + offset).clamp(0, length), (max + offset + 1).clamp(0, length));

/// One gene in the exported document.
class GeneSequence {
  /// Heading line, e.g. `>AT1G01010.1  (TSS 1001, ATG 2567; 3 matches)`
  final String header;
  final List<SeqSegment> segments;

  const GeneSequence(this.header, this.segments);
}

/// Everything that is written to the document.
class SequenceDocument {
  final String title;

  /// Lines describing what the document contains (organism, interval, ...)
  final List<String> info;

  /// Background (RRGGBB) of the highlighted motif matches
  final int highlightRgb;

  /// Genes are produced lazily, so big exports do not hold everything twice
  final Iterable<GeneSequence> genes;
  final int geneCount;

  const SequenceDocument({
    required this.title,
    required this.info,
    required this.highlightRgb,
    required this.genes,
    required this.geneCount,
  });
}

/// Mixes [rgb] with white; [amount] 0 = unchanged, 1 = white.
int lighten(int rgb, double amount) {
  int channel(int shift) {
    final value = (rgb >> shift) & 0xFF;
    return (value + (255 - value) * amount).round().clamp(0, 255);
  }

  return (channel(16) << 16) | (channel(8) << 8) | channel(0);
}

String _hex(int rgb) => (rgb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();

String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

const _progressEvery = 50;

/// Writes [SequenceDocument] as a Word document (`.docx`).
///
/// Returns the parts of the OOXML package (file name -> XML), it is up to the
/// caller to zip them. Kept free of any dependency on purpose.
class DocxSequenceWriter {
  Future<Map<String, String>> build(SequenceDocument doc,
      {void Function(double progress)? onProgress}) async {
    final body = StringBuffer();

    body.write(_paragraph(
        [_run(doc.title, bold: true, sizeHalfPoints: 32)],
        after: 80));
    for (final line in doc.info) {
      body.write(_paragraph([_run(line, sizeHalfPoints: 20)], after: 20));
    }
    body.write(_legend(doc));

    var done = 0;
    for (final gene in doc.genes) {
      body.write(_paragraph([
        _run(gene.header, bold: true, mono: true, sizeHalfPoints: 18),
      ], before: 200, after: 40, keepNext: true));
      body.write(_paragraph([
        for (final s in gene.segments)
          _run(s.text,
              color: kRegionColors[s.region],
              bold: s.marker || s.motif,
              underline: s.motif,
              fill: s.motif ? doc.highlightRgb : null,
              mono: true,
              sizeHalfPoints: 18),
      ], after: 120));
      done++;
      if (done % _progressEvery == 0) {
        onProgress?.call(done / (doc.geneCount == 0 ? 1 : doc.geneCount));
        await Future<void>.delayed(Duration.zero);
      }
    }
    onProgress?.call(1);

    return {
      '[Content_Types].xml': _contentTypes,
      '_rels/.rels': _rootRels,
      'word/document.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
          '<w:body>$body'
          '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
          '<w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="708" w:footer="708" w:gutter="0"/>'
          '</w:sectPr></w:body></w:document>',
    };
  }

  String _legend(SequenceDocument doc) {
    final runs = <String>[
      _run('Legend: ', bold: true, sizeHalfPoints: 20),
      for (final region in SeqRegion.values) ...[
        _run('${region == SeqRegion.upstream ? '' : ' | '}${kRegionLabels[region]}',
            color: kRegionColors[region], bold: true, sizeHalfPoints: 20),
      ],
      _run(' | ', sizeHalfPoints: 20),
      _run('motif match',
          bold: true, underline: true, fill: doc.highlightRgb, sizeHalfPoints: 20),
      _run(' | bold = TSS nucleotide / ATG codon', sizeHalfPoints: 20),
    ];
    return _paragraph(runs, before: 80, after: 80);
  }

  String _paragraph(List<String> runs,
      {int before = 0, int after = 0, bool keepNext = false}) {
    return '<w:p><w:pPr>${keepNext ? '<w:keepNext/>' : ''}'
        '<w:spacing w:before="$before" w:after="$after"/></w:pPr>${runs.join()}</w:p>';
  }

  String _run(String text,
      {int? color,
      bool bold = false,
      bool underline = false,
      int? fill,
      bool mono = false,
      int sizeHalfPoints = 22}) {
    // element order follows the CT_RPr schema (Word is picky about it)
    return '<w:r><w:rPr>'
        '${mono ? '<w:rFonts w:ascii="Courier New" w:hAnsi="Courier New" w:cs="Courier New"/>' : ''}'
        '${bold ? '<w:b/>' : ''}'
        '${color != null ? '<w:color w:val="${_hex(color)}"/>' : ''}'
        '<w:sz w:val="$sizeHalfPoints"/><w:szCs w:val="$sizeHalfPoints"/>'
        '${underline ? '<w:u w:val="single"/>' : ''}'
        '${fill != null ? '<w:shd w:val="clear" w:color="auto" w:fill="${_hex(fill)}"/>' : ''}'
        '</w:rPr><w:t xml:space="preserve">${_escape(text)}</w:t></w:r>';
  }

  static const _contentTypes =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '</Types>';

  static const _rootRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '</Relationships>';
}

/// Writes [SequenceDocument] as a self-contained HTML page.
class HtmlSequenceWriter {
  Future<String> build(SequenceDocument doc,
      {void Function(double progress)? onProgress}) async {
    final out = StringBuffer()
      ..write('<!DOCTYPE html><html><head><meta charset="utf-8">')
      ..write('<title>${_escape(doc.title)}</title><style>'
          'body{font-family:sans-serif;margin:24px}'
          '.seq{font-family:"Courier New",monospace;font-size:12px;'
          'white-space:pre-wrap;word-break:break-all;margin:0 0 14px 0}'
          '.hdr{font-family:"Courier New",monospace;font-size:12px;font-weight:bold;margin:18px 0 4px 0}'
          '.m{font-weight:bold;text-decoration:underline;background:#${_hex(doc.highlightRgb)}}'
          '.k{font-weight:bold}'
          '</style></head><body>')
      ..write('<h2>${_escape(doc.title)}</h2>');
    for (final line in doc.info) {
      out.write('<div>${_escape(line)}</div>');
    }
    out.write('<p><b>Legend:</b> ');
    for (final region in SeqRegion.values) {
      out.write('<b style="color:#${_hex(kRegionColors[region]!)}">'
          '${_escape(kRegionLabels[region]!)}</b> | ');
    }
    out.write('<span class="m">motif match</span> | '
        '<span class="k">bold = TSS nucleotide / ATG codon</span></p>');

    var done = 0;
    for (final gene in doc.genes) {
      out.write('<div class="hdr">${_escape(gene.header)}</div><p class="seq">');
      for (final s in gene.segments) {
        final classes = [if (s.motif) 'm', if (s.marker) 'k'].join(' ');
        out.write('<span${classes.isEmpty ? '' : ' class="$classes"'} '
            'style="color:#${_hex(kRegionColors[s.region]!)}">'
            '${_escape(s.text)}</span>');
      }
      out.write('</p>');
      done++;
      if (done % _progressEvery == 0) {
        onProgress?.call(done / (doc.geneCount == 0 ? 1 : doc.geneCount));
        await Future<void>.delayed(Duration.zero);
      }
    }
    out.write('</body></html>');
    onProgress?.call(1);
    return out.toString();
  }
}
