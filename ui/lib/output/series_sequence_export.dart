import 'dart:convert';

import 'package:archive/archive_io.dart';
import 'package:geneweb/analysis/analysis_result.dart';
import 'package:geneweb/analysis/analysis_series.dart';
import 'package:geneweb/genes/gene.dart';
import 'package:geneweb/output/sequence_export.dart';

/// A finished export, ready to be downloaded.
class SequenceFile {
  final List<int> bytes;
  final String mimeType;
  final String extension;

  const SequenceFile(this.bytes, this.mimeType, this.extension);
}

/// Exports the sequences of the genes of one series with colored regions
/// (before TSS / 5'UTR / coding) and highlighted motif matches.
///
/// The genes are those the series was calculated for - i.e. the genes
/// selected in the stage - and only their own markers are shown. Highlighted
/// are the same matches the curve is made of (inside the analysed interval).
class SeriesSequenceExport {
  /// Above this many nucleotides the export is refused: a Word document of
  /// that size is unusable and the browser may run out of memory.
  static const maxBases = 25000000;

  final AnalysisSeries series;

  SeriesSequenceExport(this.series);

  Map<String, List<AnalysisResult>> get _resultsByGene => series.resultsMap;

  /// Number of genes in the series
  int get totalGenes => series.analysedGenes.length;

  /// Number of genes with at least one match
  int get genesWithMotif => _resultsByGene.length;

  /// Number of nucleotides the export with [options] would contain
  int estimateBases(SequenceExportOptions options) {
    final byGene = _resultsByGene;
    var bases = 0;
    for (final gene in _selectedGenes(options, byGene)) {
      final (from, to) = _window(gene, options);
      bases += to - from;
    }
    return bases;
  }

  Iterable<Gene> _selectedGenes(SequenceExportOptions options,
      Map<String, List<AnalysisResult>> byGene) {
    final genes = series.analysedGenes;
    return options.onlyGenesWithMotif
        ? genes.where((g) => byGene.containsKey(g.geneId))
        : genes;
  }

  /// Part of the sequence to export: whole sequence or the analysed interval
  /// (positions are relative to the marker like in the analysis itself).
  (int, int) _window(Gene gene, SequenceExportOptions options) {
    final length = gene.data.length;
    if (!options.intervalOnly) return (0, length);
    final distribution = series.distribution!;
    final offset = gene.alignOffset(distribution.alignMarker);
    if (offset == null) return (0, 0);
    return intervalWindow(length, distribution.min, distribution.max, offset);
  }

  Future<SequenceFile> build(SequenceExportOptions options,
      {void Function(double progress)? onProgress}) async {
    final byGene = _resultsByGene;
    final genes = _selectedGenes(options, byGene).toList();
    final distribution = series.distribution!;
    final matches = genes.fold<int>(0, (n, g) => n + (byGene[g.geneId]?.length ?? 0));

    final document = SequenceDocument(
      title: series.name,
      info: [
        if (series.geneList.organism?.name case final organism?)
          'Organism: $organism',
        'Motif: ${series.motif.name} (${series.motif.definitions.join(', ')})',
        'Analysed interval <${distribution.min}; ${distribution.max}> bp relative to '
            '${distribution.alignMarker?.toUpperCase() ?? 'sequence start'}'
            '${options.intervalOnly ? ' - only this interval is exported' : ''}',
        '${genes.length} genes${options.onlyGenesWithMotif ? ' with at least one match' : ''}, '
            '$matches highlighted matches (the matches counted in the graph)',
      ],
      highlightRgb: lighten(series.color.toARGB32() & 0xFFFFFF, 0.6),
      geneCount: genes.length,
      genes: _geneSequences(genes, byGene, options),
    );

    switch (options.format) {
      case SequenceFormat.html:
        final html = await HtmlSequenceWriter().build(document, onProgress: onProgress);
        return SequenceFile(utf8.encode(html), 'text/html;charset=utf-8', 'html');
      case SequenceFormat.docx:
        final parts = await DocxSequenceWriter().build(document, onProgress: onProgress);
        final archive = Archive();
        parts.forEach((name, xml) {
          final bytes = utf8.encode(xml);
          archive.addFile(ArchiveFile(name, bytes.length, bytes));
        });
        final encoded = ZipEncoder().encode(archive);
        if (encoded == null) {
          throw StateError('Unable to create the Word document.');
        }
        return SequenceFile(
            encoded,
            'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            'docx');
    }
  }

  Iterable<GeneSequence> _geneSequences(
      List<Gene> genes,
      Map<String, List<AnalysisResult>> byGene,
      SequenceExportOptions options) sync* {
    for (final gene in genes) {
      final hits = byGene[gene.geneId] ?? const <AnalysisResult>[];
      final (from, to) = _window(gene, options);
      final markers = [
        for (final name in const ['tss', 'atg'])
          if (gene.markers[name] case final position?)
            '${name.toUpperCase()} $position',
      ];
      final details = [
        ...markers,
        '${hits.length} ${hits.length == 1 ? 'match' : 'matches'}',
      ].join(', ');
      yield GeneSequence('>${gene.geneId}  ($details)',
          buildSegments(gene, hits, from: from, to: to));
    }
  }
}
