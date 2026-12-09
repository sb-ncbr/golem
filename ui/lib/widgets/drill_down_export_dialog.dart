import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geneweb/jaspar/widgets/section_card.dart' show InfoButton;
import 'package:geneweb/output/drill_down_export.dart';
import 'package:geneweb/output/drill_down_table.dart';
import 'package:geneweb/output/export_info_texts.dart';

/// Everything the user chose in the export dialog.
class DrillDownExportRequest {
  final DrillDownTableOptions table;
  final DrillDownExportFormat format;

  /// Separators for CSV and Copy
  final CsvFlavour flavour;

  final bool header;

  /// UTF-8 marker at the start of a CSV file
  final bool bom;

  /// File name without extension
  final String fileName;

  const DrillDownExportRequest({
    required this.table,
    required this.format,
    required this.flavour,
    required this.header,
    required this.bom,
    required this.fileName,
  });
}

/// The settings of the last export are offered again next time.
DrillDownExportRequest? _lastRequest;

/// The CSV flavour that suits the language of the browser.
CsvFlavour browserCsvFlavour() => defaultCsvFlavour(
    WidgetsBinding.instance.platformDispatcher.locale.languageCode);

/// Asks how the table should be exported.
///
/// * [defaultFileName] - suggested file name (without extension),
/// * [shownRows] - rows of the table on the screen,
/// * [matchCount] - matches of the series (rows of the "every match" scope).
///
/// Returns `null` when the user cancels.
Future<DrillDownExportRequest?> showDrillDownExportDialog(
  BuildContext context, {
  required String defaultFileName,
  required int shownRows,
  required int matchCount,
}) {
  return showDialog<DrillDownExportRequest>(
    context: context,
    builder: (context) => _ExportDialog(
      defaultFileName: defaultFileName,
      shownRows: shownRows,
      matchCount: matchCount,
    ),
  );
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({
    required this.defaultFileName,
    required this.shownRows,
    required this.matchCount,
  });

  final String defaultFileName;
  final int shownRows;
  final int matchCount;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  late DrillDownTableOptions _table;
  late DrillDownExportFormat _format;
  late CsvFlavour _flavour;
  late bool _header;
  late bool _bom;
  late final TextEditingController _fileName;
  late final TextEditingController _minCount;

  @override
  void initState() {
    super.initState();
    final last = _lastRequest;
    _table = last?.table ?? const DrillDownTableOptions();
    _format = last?.format ?? DrillDownExportFormat.excel;
    _flavour = last?.flavour ?? browserCsvFlavour();
    _header = last?.header ?? true;
    _bom = last?.bom ?? true;
    _fileName = TextEditingController(text: widget.defaultFileName);
    _minCount = TextEditingController(text: '${_table.minCount}');
  }

  @override
  void dispose() {
    _fileName.dispose();
    _minCount.dispose();
    super.dispose();
  }

  static const _scopeLabels = {
    DrillDownScope.currentLevel: 'The table I see (current level)',
    DrillDownScope.tree: 'Whole tree (selected pattern and everything below)',
    DrillDownScope.observedVariants: 'All observed variants (flat list)',
    DrillDownScope.matches: 'Every match (one row per match)',
  };

  static const _columnLabels = {
    ExportColumn.series: 'Series',
    ExportColumn.level: 'Level',
    ExportColumn.parent: 'Parent pattern',
    ExportColumn.pattern: 'Pattern',
    ExportColumn.count: 'Count',
    ExportColumn.genes: 'Genes with the pattern',
    ExportColumn.shareOfParent: 'Share of selection',
    ExportColumn.shareOfAll: 'Share of all results',
  };

  bool get _matches => _table.scope == DrillDownScope.matches;

  String get _summary => switch (_table.scope) {
        DrillDownScope.currentLevel =>
          'You get the table you are looking at (${widget.shownRows} rows).',
        DrillDownScope.tree =>
          'You get the selected pattern (or the whole motif) with all its variants below it.',
        DrillDownScope.observedVariants =>
          'You get a flat list of every exact sequence that was found.',
        DrillDownScope.matches =>
          'You get one row per match (${widget.matchCount} matches in this series).',
      };

  void _setScope(DrillDownScope scope) {
    final columns = {..._table.columns};
    // the level only makes sense in a tree
    if (scope == DrillDownScope.tree) {
      columns.add(ExportColumn.level);
    } else {
      columns.remove(ExportColumn.level);
    }
    setState(() => _table = _table.copyWith(scope: scope, columns: columns));
  }

  void _toggleColumn(ExportColumn column, bool selected) {
    final columns = {..._table.columns};
    selected ? columns.add(column) : columns.remove(column);
    setState(() => _table = _table.copyWith(columns: columns));
  }

  void _setMinCount(String text) {
    final value = int.tryParse(text.trim()) ?? 0;
    _table = _table.copyWith(minCount: value < 0 ? 0 : value);
  }

  void _confirm() {
    _setMinCount(_minCount.text);
    final request = DrillDownExportRequest(
      table: _table,
      format: _format,
      flavour: _flavour,
      header: _header,
      bom: _bom,
      fileName: _fileName.text.trim().isEmpty
          ? widget.defaultFileName
          : _fileName.text.trim(),
    );
    _lastRequest = request;
    Navigator.of(context).pop(request);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final errorColor = Theme.of(context).colorScheme.error;
    final bigMatches = _matches &&
        widget.matchCount > 50000 &&
        _format == DrillDownExportFormat.excel;

    return AlertDialog(
      title: const Row(
        children: [
          Text('Export table'),
          InfoButton(title: infoExportTitle, text: infoExportText),
        ],
      ),
      content: SizedBox(
        width: 580,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_summary, style: textTheme.bodyMedium),
              const SizedBox(height: 16),
              _Setting(
                label: 'Format',
                infoTitle: infoFormatTitle,
                infoText: infoFormatText,
                child: SegmentedButton<DrillDownExportFormat>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                        value: DrillDownExportFormat.excel,
                        icon: Icon(Icons.table_chart_outlined),
                        label: Text('Excel (.xlsx)')),
                    ButtonSegment(
                        value: DrillDownExportFormat.csv,
                        icon: Icon(Icons.description_outlined),
                        label: Text('CSV (.csv)')),
                    ButtonSegment(
                        value: DrillDownExportFormat.copy,
                        icon: Icon(Icons.copy),
                        label: Text('Copy')),
                  ],
                  selected: {_format},
                  onSelectionChanged: (value) =>
                      setState(() => _format = value.first),
                ),
              ),
              if (bigMatches)
                Text(
                    'This many rows make Excel slow to prepare - CSV is much faster.',
                    style: TextStyle(color: errorColor)),
              const SizedBox(height: 8),
              Theme(
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  childrenPadding: const EdgeInsets.only(bottom: 8),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  title: Text('Advanced settings',
                      style: textTheme.titleSmall),
                  subtitle: const Text(
                      'What to export, columns, number format, separators'),
                  children: _buildAdvanced(textTheme),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: _confirm,
            child: Text(_format == DrillDownExportFormat.copy
                ? 'Copy'
                : 'Export')),
      ],
    );
  }

  List<Widget> _buildAdvanced(TextTheme textTheme) {
    final csvRelevant = _format != DrillDownExportFormat.excel;
    final fileRelevant = _format != DrillDownExportFormat.copy;
    return [
      _Setting(
        label: 'What to export',
        infoTitle: infoScopeTitle,
        infoText: infoScopeText,
        child: DropdownMenu<DrillDownScope>(
          width: 440,
          initialSelection: _table.scope,
          dropdownMenuEntries: [
            for (final scope in DrillDownScope.values)
              DropdownMenuEntry(value: scope, label: _scopeLabels[scope]!),
          ],
          onSelected: (scope) {
            if (scope != null) _setScope(scope);
          },
        ),
      ),
      _Setting(
        label: 'Columns',
        infoTitle: infoColumnsTitle,
        infoText: infoColumnsText,
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final column in ExportColumn.values)
              FilterChip(
                label: Text(_columnLabels[column]!),
                selected: _table.columns.contains(column),
                // "every match" has its own fixed columns
                onSelected: _matches && column != ExportColumn.series
                    ? null
                    : (selected) => _toggleColumn(column, selected),
              ),
          ],
        ),
      ),
      _Setting(
        label: 'Shares as',
        infoTitle: infoSharesTitle,
        infoText: infoSharesText,
        child: SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: true, label: Text('Percent (0 - 100)')),
            ButtonSegment(value: false, label: Text('Fraction (0 - 1)')),
          ],
          selected: {_table.sharesAsPercent},
          onSelectionChanged: _matches
              ? null
              : (value) => setState(
                  () => _table = _table.copyWith(sharesAsPercent: value.first)),
        ),
      ),
      _Setting(
        label: 'Decimals',
        infoTitle: infoDecimalsTitle,
        infoText: infoDecimalsText,
        child: DropdownMenu<int>(
          width: 120,
          enabled: !_matches,
          initialSelection: _table.decimals,
          dropdownMenuEntries: [
            for (var i = 0; i <= 6; i++) DropdownMenuEntry(value: i, label: '$i'),
          ],
          onSelected: (value) {
            if (value != null) {
              setState(() => _table = _table.copyWith(decimals: value));
            }
          },
        ),
      ),
      _Setting(
        label: 'Minimum count',
        infoTitle: infoMinCountTitle,
        infoText: infoMinCountText,
        child: SizedBox(
          width: 120,
          child: TextField(
            controller: _minCount,
            enabled: !_matches,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(isDense: true),
            onChanged: _setMinCount,
          ),
        ),
      ),
      _Setting(
        label: 'Sort rows by',
        infoTitle: infoSortTitle,
        infoText: infoSortText,
        child: SegmentedButton<ExportSort>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: ExportSort.count, label: Text('Count')),
            ButtonSegment(value: ExportSort.pattern, label: Text('Pattern')),
          ],
          selected: {_table.sort},
          onSelectionChanged: _matches
              ? null
              : (value) => setState(
                  () => _table = _table.copyWith(sort: value.first)),
        ),
      ),
      _Setting(
        label: 'Separators (CSV and Copy)',
        infoTitle: infoCsvFlavourTitle,
        infoText: infoCsvFlavourText,
        child: SegmentedButton<CsvFlavour>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(
                value: CsvFlavour.european,
                label: Text('; and decimal comma')),
            ButtonSegment(
                value: CsvFlavour.international,
                label: Text(', and decimal point')),
          ],
          selected: {_flavour},
          onSelectionChanged: csvRelevant
              ? (value) => setState(() => _flavour = value.first)
              : null,
        ),
      ),
      _Setting(
        label: 'Header row',
        infoTitle: infoHeaderTitle,
        infoText: infoHeaderText,
        child: Switch(
            value: _header, onChanged: (v) => setState(() => _header = v)),
      ),
      _Setting(
        label: 'UTF-8 marker (CSV only)',
        infoTitle: infoBomTitle,
        infoText: infoBomText,
        child: Switch(
            value: _bom,
            onChanged: _format == DrillDownExportFormat.csv
                ? (v) => setState(() => _bom = v)
                : null),
      ),
      _Setting(
        label: 'File name',
        infoTitle: infoFileNameTitle,
        infoText: infoFileNameText,
        child: SizedBox(
          width: 440,
          child: TextField(
            controller: _fileName,
            enabled: fileRelevant,
            decoration: const InputDecoration(isDense: true),
          ),
        ),
      ),
    ];
  }
}

/// A labelled setting with an "i" button that explains it.
class _Setting extends StatelessWidget {
  const _Setting({
    required this.label,
    required this.infoTitle,
    required this.infoText,
    required this.child,
  });

  final String label;
  final String infoTitle;
  final String infoText;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: Theme.of(context).textTheme.titleSmall),
              InfoButton(title: infoTitle, text: infoText),
            ],
          ),
          child,
        ],
      ),
    );
  }
}
