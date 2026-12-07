import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:geneweb/output/drill_down_table.dart';

/// Where the table goes.
enum DrillDownExportFormat {
  /// Excel workbook (.xlsx) - numbers stay numbers, columns are sized
  excel,

  /// Text file (.csv)
  csv,

  /// Tab separated text on the clipboard, pastes straight into a spreadsheet
  copy,
}

/// How a CSV file (and the copied table) writes separators and numbers.
///
/// Spreadsheet programs read a CSV with the separators of the computer's
/// region: with Czech settings Excel expects `;` between cells and a decimal
/// comma, and shows a comma separated file in one column.
enum CsvFlavour {
  /// `;` between cells, decimal comma (Czech, Slovak, German, French, ...)
  european,

  /// `,` between cells, decimal point (English, ...)
  international,
}

extension CsvFlavourSettings on CsvFlavour {
  String get separator => this == CsvFlavour.european ? ';' : ',';

  bool get decimalComma => this == CsvFlavour.european;
}

/// Languages that write the decimal comma (and so use `;` in CSV files).
const _decimalCommaLanguages = {
  'bg', 'cs', 'da', 'de', 'el', 'es', 'et', 'fi', 'fr', 'hr', 'hu', 'it', 'lt', //
  'lv', 'nb', 'nl', 'no', 'pl', 'pt', 'ro', 'ru', 'sk', 'sl', 'sr', 'sv', 'tr',
  'uk',
};

/// The CSV flavour that suits a user whose language is [languageCode].
CsvFlavour defaultCsvFlavour(String languageCode) =>
    _decimalCommaLanguages.contains(languageCode.toLowerCase())
        ? CsvFlavour.european
        : CsvFlavour.international;

/// Writes an [ExportTable] as text (copy / CSV) or as an Excel workbook.
class DrillDownExport {
  final ExportTable table;

  const DrillDownExport(this.table);

  String _text(Object? value, {required bool decimalComma}) {
    if (value == null) return '';
    if (value is double) {
      final text = value.toStringAsFixed(table.decimals);
      return decimalComma ? text.replaceAll('.', ',') : text;
    }
    return value.toString();
  }

  /// Tab separated text - pastes straight into a spreadsheet. Pass
  /// [decimalComma] when the spreadsheet uses the decimal comma, otherwise it
  /// takes `12.35` for text.
  String toTsv({bool decimalComma = false, bool includeHeader = true}) {
    String cell(Object? v) => _text(v, decimalComma: decimalComma)
        .replaceAll(RegExp(r'[\t\r\n]+'), ' ');
    return [
      if (includeHeader) table.header.map(cell).join('\t'),
      for (final row in table.rows) row.map(cell).join('\t'),
    ].join('\n');
  }

  /// CSV as UTF-8 bytes. The BOM ([bom]) makes Excel read the file as UTF-8.
  Uint8List toCsvBytes({
    CsvFlavour flavour = CsvFlavour.international,
    bool bom = true,
    bool includeHeader = true,
  }) {
    final separator = flavour.separator;
    String cell(Object? v) {
      final s = _text(v, decimalComma: flavour.decimalComma);
      final needsQuotes = s.contains(separator) || s.contains(RegExp(r'["\n\r]'));
      return needsQuotes ? '"${s.replaceAll('"', '""')}"' : s;
    }

    final text = [
      if (includeHeader) table.header.map(cell).join(separator),
      for (final row in table.rows) row.map(cell).join(separator),
    ].join('\r\n');
    return Uint8List.fromList([if (bom) ...[0xEF, 0xBB, 0xBF], ...utf8.encode(text)]);
  }

  /// Builds the Excel workbook (a single sheet, [sheetName]).
  Excel toExcel({String sheetName = 'drill_down', bool includeHeader = true}) {
    final excel = Excel.createExcel();
    final originalSheets = excel.sheets.keys.toList();
    final sheet = excel[sheetName];
    final headerStyle = CellStyle(
        backgroundColorHex: ExcelColor.fromHexString('FFDDFFDD'), bold: true);

    if (includeHeader) {
      sheet.appendRow([for (final h in table.header) TextCellValue(h)]);
      for (var c = 0; c < table.header.length; c++) {
        sheet
            .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
            .cellStyle = headerStyle;
      }
    }
    for (final row in table.rows) {
      sheet.appendRow([
        for (final value in row)
          switch (value) {
            int() => IntCellValue(value),
            double() => DoubleCellValue(value),
            _ => TextCellValue(value?.toString() ?? ''),
          },
      ]);
    }

    // wide enough for the longest value (looked at in the first 500 rows)
    for (var c = 0; c < table.header.length; c++) {
      var longest = includeHeader ? table.header[c].length : 0;
      for (final row in table.rows.take(500)) {
        longest = math.max(longest, _text(row[c], decimalComma: false).length);
      }
      sheet.setColumnWidth(c, (longest + 3).clamp(8, 60).toDouble());
    }

    for (final name in originalSheets) {
      if (name != sheetName) excel.delete(name);
    }
    return excel;
  }
}
