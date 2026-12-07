import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:geneweb/analysis/analysis_series.dart';

/// Exports one level of the motif drill-down table (copy / CSV / Excel).
class DrillDownExport {
  /// Name of the series the drill-down belongs to
  final String seriesName;

  /// Breadcrumb of the drill-down (empty = top level)
  final List<String> path;

  final List<DrillDownResult> results;

  DrillDownExport({
    required this.seriesName,
    required this.path,
    required this.results,
  });

  static const _header = [
    'Series',
    'Parent pattern',
    'Pattern',
    'Count',
    'Share of selection [%]',
    'Share of all results [%]',
  ];

  String get _parent => path.isEmpty ? '' : path.last;

  double? _percent(double? share) =>
      share == null ? null : double.parse((share * 100).toStringAsFixed(2));

  List<List<Object?>> get _rows => [
        for (final r in results)
          [
            seriesName,
            _parent,
            r.pattern,
            r.count,
            _percent(r.share),
            _percent(r.shareOfAll),
          ],
      ];

  /// Tab separated text - pastes straight into a spreadsheet.
  String toTsv() => [
        _header.join('\t'),
        for (final row in _rows) row.map((v) => v ?? '').join('\t'),
      ].join('\n');

  /// CSV as UTF-8 bytes with BOM so Excel opens it correctly.
  Uint8List toCsvBytes() {
    String cell(Object? v) {
      final s = v?.toString() ?? '';
      return s.contains(RegExp(r'[",\n\r]')) ? '"${s.replaceAll('"', '""')}"' : s;
    }

    final text = [
      _header.map(cell).join(','),
      for (final row in _rows) row.map(cell).join(','),
    ].join('\r\n');
    return Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(text)]);
  }

  /// Builds the Excel workbook (single sheet `drill_down`).
  Excel toExcel() {
    final excel = Excel.createExcel();
    final originalSheets = excel.sheets.keys.toList();
    final sheet = excel['drill_down'];
    final headerStyle = CellStyle(
        backgroundColorHex: ExcelColor.fromHexString('FFDDFFDD'), bold: true);

    sheet.appendRow([for (final h in _header) TextCellValue(h)]);
    for (var c = 0; c < _header.length; c++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
          .cellStyle = headerStyle;
    }
    for (final r in results) {
      final share = _percent(r.share);
      final shareOfAll = _percent(r.shareOfAll);
      sheet.appendRow([
        TextCellValue(seriesName),
        TextCellValue(_parent),
        TextCellValue(r.pattern),
        IntCellValue(r.count),
        share == null ? TextCellValue('') : DoubleCellValue(share),
        shareOfAll == null ? TextCellValue('') : DoubleCellValue(shareOfAll),
      ]);
    }
    for (final name in originalSheets) {
      if (name != 'drill_down') excel.delete(name);
    }
    return excel;
  }
}
