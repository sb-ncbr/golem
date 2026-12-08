import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geneweb/analysis/analysis_series.dart';
import 'package:geneweb/genes/gene_model.dart';
import 'package:geneweb/output/drill_down_export.dart';
import 'package:geneweb/output/drill_down_table.dart';
import 'package:geneweb/utilities/download.dart';
import 'package:geneweb/widgets/drill_down_export_dialog.dart';
import 'package:collection/collection.dart';
import 'package:provider/provider.dart';
import 'package:sanitize_filename/sanitize_filename.dart';

/// How many of the most frequent variants "Plot top" adds to the graph
const int kPlotTopVariants = 5;

/// Height of one row of the table
const double _rowHeight = 40;

/// Widget that builds the drill down view
class DrillDownView extends StatefulWidget {
  const DrillDownView({super.key, required this.name});

  final String? name;

  @override
  State<DrillDownView> createState() => _DrillDownViewState();
}

class _DrillDownViewState extends State<DrillDownView> {
  List<String> patterns = [];
  List<DrillDownResult>? _results;
  bool _running = false;
  bool _exporting = false;

  /// Top level shows every concrete variant that occurs instead of the
  /// definitions of the motif
  bool _observed = false;

  /// Incremented for every calculation, so a slow, outdated one can not
  /// overwrite the result of a newer click
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(covariant DrillDownView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.name != widget.name) {
      patterns = [];
      _results = null;
      _update();
    }
  }

  AnalysisSeries? _analysis(GeneModel model) =>
      model.analyses.firstWhereOrNull((a) => a.name == widget.name);

  Future<void> _update([String? pattern]) async {
    final requestId = ++_requestId;
    setState(() => _running = true);
    final analysis = _analysis(GeneModel.of(context));
    final results = analysis == null
        ? <DrillDownResult>[]
        : await compute(runDrillDown, {
            'analysis': analysis,
            'pattern': pattern,
            'observed': _observed && pattern == null,
          });
    // the widget is gone or a newer request was started in the meantime
    if (!mounted || requestId != _requestId) return;
    setState(() {
      _results = results;
      _running = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<GeneModel>();
    final analysis = _analysis(model);
    final plotted = model.variantPatterns(widget.name);
    // variants of a variant would only be confusing
    final canPlot = analysis != null && !analysis.isVariant;

    if (_results == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final hasRows = (_results?.isNotEmpty ?? false) && !_running;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(
                    onPressed: _running || patterns.isEmpty
                        ? null
                        : () => _handleBreadCrumb(null),
                    child: const Text('Motif drill down'),
                  ),
                  for (final pattern in patterns) ...[
                    const Text('>'),
                    TextButton(
                      onPressed:
                          _running ? null : () => _handleBreadCrumb(pattern),
                      child: Text(pattern),
                    ),
                  ]
                ],
              ),
            ),
            if (hasRows && analysis != null) ..._buildExportButtons(analysis),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (patterns.isEmpty)
              SegmentedButton<bool>(
                showSelectedIcon: false,
                style:
                    const ButtonStyle(visualDensity: VisualDensity.compact),
                segments: const [
                  ButtonSegment(
                      value: false,
                      label: Text('Motif definitions'),
                      tooltip:
                          'Variants as written in the motif, click one to drill down'),
                  ButtonSegment(
                      value: true,
                      label: Text('All observed variants'),
                      tooltip:
                          'Every concrete sequence that matched, with degenerate positions resolved'),
                ],
                selected: {_observed},
                onSelectionChanged:
                    _running ? null : (value) => _handleModeChanged(value.first),
              ),
            if (hasRows && canPlot)
              TextButton.icon(
                onPressed: _running ? null : _handlePlotTop,
                icon: const Icon(Icons.show_chart, size: 18),
                label: const Text('Plot top $kPlotTopVariants'),
              ),
          ],
        ),
        Expanded(
            child: _running
                ? const Center(child: CircularProgressIndicator())
                : (_results?.length ?? 0) > 0
                    ? _buildTable(canPlot: canPlot, plotted: plotted)
                    : Text(_observed && patterns.isEmpty
                        ? 'No matches in the analysed interval'
                        : 'Selected pattern cannot be drilled down any further')),
      ],
    );
  }

  // ------------------------------------------------------------------ table

  /// Number as shown in the table: one decimal, decimal comma where the
  /// language of the browser uses it (so a copied column pastes into Excel).
  String _share(double? fraction, bool decimalComma) {
    if (fraction == null) return '';
    final text = (fraction * 100).toStringAsFixed(1);
    return decimalComma ? text.replaceAll('.', ',') : text;
  }

  /// A table where every column is a selection area of its own: dragging
  /// selects within one column only, so one column can be copied without the
  /// others. The copy icon in the header copies the whole column.
  Widget _buildTable({required bool canPlot, required Set<String> plotted}) {
    final rows = _results!;
    final comma = browserCsvFlavour().decimalComma;
    final theme = Theme.of(context);
    final lineColor = theme.dividerColor.withValues(alpha: 0.4);
    final canDrill = !_running && !(_observed && patterns.isEmpty);

    final patternValues = [for (final r in rows) r.pattern];
    final countValues = [for (final r in rows) '${r.count}'];
    final selectionValues = [for (final r in rows) _share(r.share, comma)];
    final allValues = [for (final r in rows) _share(r.shareOfAll, comma)];

    Widget cell(Widget child, {AlignmentGeometry alignment = Alignment.centerLeft}) =>
        DecoratedBox(
          decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: lineColor))),
          child: SizedBox(
              height: _rowHeight,
              child: Align(alignment: alignment, child: child)),
        );

    Widget textColumn(List<String> values,
            {AlignmentGeometry alignment = Alignment.centerRight}) =>
        SelectionArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final value in values)
                cell(
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(value, maxLines: 1),
                    ),
                    alignment: alignment),
            ],
          ),
        );

    Widget header(String label, List<String> values,
            {AlignmentGeometry alignment = Alignment.centerRight}) =>
        Row(
          mainAxisAlignment: alignment == Alignment.centerRight
              ? MainAxisAlignment.end
              : MainAxisAlignment.start,
          children: [
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge),
              ),
            ),
            IconButton(
              tooltip: 'Copy the column "$label"',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 28, height: 28),
              icon: const Icon(Icons.copy, size: 14),
              onPressed: () => _copyColumn(label, values),
            ),
          ],
        );

    return Column(
      children: [
        Row(
          children: [
            Expanded(
                child: header('Pattern', patternValues,
                    alignment: Alignment.centerLeft)),
            SizedBox(width: 90, child: header('Count', countValues)),
            SizedBox(
                width: 140,
                child: header('% of selection', selectionValues)),
            SizedBox(width: 130, child: header('% of all', allValues)),
            if (canPlot) const SizedBox(width: 48),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: SingleChildScrollView(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  // the pattern column: select text, or click to drill down
                  child: SelectionArea(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final r in rows)
                          cell(
                            InkWell(
                              onTap: canDrill
                                  ? () => _handleDrillDownDeeper(r.pattern)
                                  : null,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 8),
                                child: Text(r.pattern, maxLines: 1),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                SizedBox(width: 90, child: textColumn(countValues)),
                SizedBox(width: 140, child: textColumn(selectionValues)),
                SizedBox(width: 130, child: textColumn(allValues)),
                if (canPlot)
                  SizedBox(
                    width: 48,
                    child: Column(
                      children: [
                        for (final r in rows)
                          cell(
                            IconButton(
                              tooltip: plotted.contains(r.pattern)
                                  ? 'Remove the curve of this variant'
                                  : 'Plot the curve of this variant',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.show_chart,
                                  size: 20,
                                  color: plotted.contains(r.pattern)
                                      ? theme.colorScheme.primary
                                      : null),
                              onPressed: _running || r.count == 0
                                  ? null
                                  : () => _handleToggleCurve(r.pattern),
                            ),
                            alignment: Alignment.center,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _copyColumn(String label, List<String> values) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: values.join('\n')));
    messenger.showSnackBar(SnackBar(
        content: Text('Copied the column "$label" (${values.length} values).')));
  }

  // ----------------------------------------------------------------- export

  String _exportBaseName() {
    final series = widget.name ?? 'series';
    final suffix = patterns.isNotEmpty
        ? '_${patterns.last}'
        : (_observed ? '_variants' : '');
    return sanitizeFilename('${series}_drilldown$suffix');
  }

  List<Widget> _buildExportButtons(AnalysisSeries analysis) {
    return [
      IconButton(
        tooltip: 'Copy the table (paste into a spreadsheet)',
        icon: const Icon(Icons.copy, size: 18),
        onPressed: _exporting ? null : () => _handleQuickCopy(analysis),
      ),
      TextButton.icon(
        onPressed: _exporting ? null : () => _handleExport(analysis),
        icon: _exporting
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.download, size: 18),
        label: const Text('Export…'),
      ),
    ];
  }

  /// Copies the table as it is on the screen, with the separators of the
  /// language of the browser.
  Future<void> _handleQuickCopy(AnalysisSeries analysis) async {
    final messenger = ScaffoldMessenger.of(context);
    final table = buildDrillDownTable(
      series: analysis,
      path: patterns,
      shown: _results ?? [],
      options: const DrillDownTableOptions(),
    );
    await Clipboard.setData(ClipboardData(
        text: DrillDownExport(table)
            .toTsv(decimalComma: browserCsvFlavour().decimalComma)));
    messenger.showSnackBar(
        SnackBar(content: Text('Copied ${table.rows.length} rows.')));
  }

  Future<void> _handleExport(AnalysisSeries analysis) async {
    final request = await showDrillDownExportDialog(
      context,
      defaultFileName: _exportBaseName(),
      shownRows: _results?.length ?? 0,
      matchCount: analysis.result?.length ?? 0,
    );
    if (request == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    setState(() => _exporting = true);
    try {
      final table = await compute(buildExportTable, {
        'series': analysis,
        'path': List<String>.of(patterns),
        'shown': _results ?? <DrillDownResult>[],
        'options': request.table,
      });
      final export = DrillDownExport(table);
      final fileName = sanitizeFilename(request.fileName);
      switch (request.format) {
        case DrillDownExportFormat.copy:
          await Clipboard.setData(ClipboardData(
              text: export.toTsv(
                  decimalComma: request.flavour.decimalComma,
                  includeHeader: request.header)));
          messenger.showSnackBar(
              SnackBar(content: Text('Copied ${table.rows.length} rows.')));
        case DrillDownExportFormat.csv:
          downloadFile(
              export.toCsvBytes(
                  flavour: request.flavour,
                  bom: request.bom,
                  includeHeader: request.header),
              'text/csv;charset=utf-8',
              '$fileName.csv');
        case DrillDownExportFormat.excel:
          // `save` starts the download itself and returns the bytes at once
          export
              .toExcel(includeHeader: request.header)
              .save(fileName: '$fileName.xlsx');
      }
    } catch (error) {
      messenger.showSnackBar(SnackBar(
          content: Text('Unable to export the table: $error'),
          backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  // ---------------------------------------------------------------- actions

  void _handleModeChanged(bool observed) {
    setState(() => _observed = observed);
    _update();
  }

  void _handleToggleCurve(String pattern) {
    final model = GeneModel.of(context);
    final analysis = _analysis(model);
    if (analysis == null) return;
    if (!model.toggleVariantSeries(analysis, pattern)) _showLimitMessage();
  }

  void _handlePlotTop() {
    final model = GeneModel.of(context);
    final analysis = _analysis(model);
    if (analysis == null) return;
    var limitReached = false;
    for (final result in (_results ?? [])
        .where((r) => r.count > 0)
        .take(kPlotTopVariants)) {
      if (!model.addVariantSeries(analysis, result.pattern)) {
        limitReached = true;
      }
    }
    if (limitReached) _showLimitMessage();
  }

  void _showLimitMessage() {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'At most ${GeneModel.maxVariantsPerSeries} variants can be plotted at once. Remove one first.')));
  }

  void _handleDrillDownDeeper(String pattern) {
    setState(() {
      patterns.add(pattern);
      _update(pattern);
    });
  }

  void _handleBreadCrumb(String? pattern) {
    if (pattern == null) {
      setState(() {
        patterns = [];
        _update();
      });
    } else {
      setState(() {
        patterns = [...patterns.takeWhile((e) => e != pattern), pattern];
        _update(pattern);
      });
    }
  }
}

List<DrillDownResult> runDrillDown(Map<String, dynamic> params) {
  final analysis = params['analysis'] as AnalysisSeries;
  final pattern = params['pattern'] as String?;
  final observed = params['observed'] as bool? ?? false;
  return observed ? analysis.observedVariants() : analysis.drillDown(pattern);
}

/// Builds the table to export (isolate friendly: one argument, plain result).
ExportTable buildExportTable(Map<String, dynamic> params) {
  return buildDrillDownTable(
    series: params['series'] as AnalysisSeries,
    path: params['path'] as List<String>,
    shown: params['shown'] as List<DrillDownResult>,
    options: params['options'] as DrillDownTableOptions,
  );
}
