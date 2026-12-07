import 'package:flutter/material.dart';
import 'package:geneweb/analysis/analysis_series.dart';
import 'package:geneweb/output/sequence_export.dart';
import 'package:geneweb/output/series_sequence_export.dart';

/// Asks what should be in the colored sequence export.
///
/// Returns the chosen options, or `null` when the user cancelled.
Future<SequenceExportOptions?> showSequenceExportDialog(
    BuildContext context, AnalysisSeries series) {
  return showDialog<SequenceExportOptions>(
    context: context,
    builder: (context) => _SequenceExportDialog(series: series),
  );
}

class _SequenceExportDialog extends StatefulWidget {
  const _SequenceExportDialog({required this.series});

  final AnalysisSeries series;

  @override
  State<_SequenceExportDialog> createState() => _SequenceExportDialogState();
}

class _SequenceExportDialogState extends State<_SequenceExportDialog> {
  late final _export = SeriesSequenceExport(widget.series);
  bool _onlyWithMotif = true;
  bool _intervalOnly = false;
  SequenceFormat _format = SequenceFormat.docx;

  SequenceExportOptions get _options => SequenceExportOptions(
      onlyGenesWithMotif: _onlyWithMotif,
      intervalOnly: _intervalOnly,
      format: _format);

  @override
  Widget build(BuildContext context) {
    final distribution = widget.series.distribution!;
    final bases = _export.estimateBases(_options);
    final tooBig = bases > SeriesSequenceExport.maxBases;
    final big = bases > 5000000;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final interval =
        '<${distribution.min}; ${distribution.max}> bp relative to ${distribution.alignMarker?.toUpperCase() ?? 'sequence start'}';

    return AlertDialog(
      title: const Text('Export sequences with highlighted motifs'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  'Sequences of the genes of "${widget.series.name}". Colors: '
                  'black = upstream of TSS (of ATG if the organism has no TSS data), '
                  "red = 5'UTR, orange = protein coding part. Motif matches are "
                  'bold, underlined and shaded - the same matches that make up the graph '
                  '(inside $interval).',
                  style: textTheme.bodySmall),
              const SizedBox(height: 12),
              Text('Genes', style: textTheme.titleSmall),
              const SizedBox(height: 4),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                      value: true,
                      label: Text('With the motif (${_export.genesWithMotif})')),
                  ButtonSegment(
                      value: false,
                      label: Text('All genes (${_export.totalGenes})')),
                ],
                selected: {_onlyWithMotif},
                onSelectionChanged: (value) =>
                    setState(() => _onlyWithMotif = value.first),
              ),
              const SizedBox(height: 12),
              Text('Sequence', style: textTheme.titleSmall),
              const SizedBox(height: 4),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Whole sequence')),
                  ButtonSegment(value: true, label: Text('Analysed interval only')),
                ],
                selected: {_intervalOnly},
                onSelectionChanged: (value) =>
                    setState(() => _intervalOnly = value.first),
              ),
              const SizedBox(height: 12),
              Text('Format', style: textTheme.titleSmall),
              const SizedBox(height: 4),
              SegmentedButton<SequenceFormat>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                      value: SequenceFormat.docx,
                      label: Text('Word (.docx)')),
                  ButtonSegment(
                      value: SequenceFormat.html,
                      label: Text('Web page (.html)')),
                ],
                selected: {_format},
                onSelectionChanged: (value) =>
                    setState(() => _format = value.first),
              ),
              const SizedBox(height: 8),
              Text(
                  'About ${(bases / 1000000).toStringAsFixed(bases < 1000000 ? 2 : 1)} million nucleotides.',
                  style: textTheme.bodySmall),
              if (tooBig)
                Text(
                    'That is too much for one document (limit ${SeriesSequenceExport.maxBases ~/ 1000000} million). '
                    'Export only genes with the motif or only the analysed interval, or pick a series with fewer genes.',
                    style: TextStyle(color: colorScheme.error))
              else if (big)
                Text(
                    'This is a big export - preparing it may take a while and the document will be slow to open.',
                    style: TextStyle(color: colorScheme.error)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: tooBig ? null : () => Navigator.of(context).pop(_options),
            child: const Text('Export')),
      ],
    );
  }
}
