// Texts shown behind the "i" buttons of the table export dialog.
// Same style as jaspar/jaspar_info_texts.dart.

// TODO: working drafts, written from what the options do today - the wording
// should be checked by a biologist.

const String infoExportTitle = 'Export table';
const String infoExportText =
    'Saves the table of motif variants, or copies it, so you can work with it '
    'in Excel, Google Sheets or R.\n\n'
    'The usual workflow needs no settings: choose a format and press Export. '
    'You get the table you are looking at. Open "Advanced settings" to export '
    'something else (the whole tree of variants, every single match), to '
    'choose the columns or to change how numbers are written.';

const String infoFormatTitle = 'Format';
const String infoFormatText =
    '• Excel (.xlsx): recommended for looking at the data. Numbers stay '
    'numbers, the header is highlighted and the columns have the right width. '
    'Works in every region.\n'
    '• CSV (.csv): a plain text file for other programs (R, Python, Galaxy). '
    'Open it in Excel only if the separators below match your region.\n'
    '• Copy: puts the table on the clipboard; paste it straight into a '
    'spreadsheet. Nothing is saved.';

const String infoScopeTitle = 'What to export';
const String infoScopeText =
    '• The table I see: exactly the rows on the screen - one level of the '
    'drill-down. Recommended.\n'
    '• Whole tree: the selected pattern (or the whole motif) and everything '
    'below it in one table. A degenerate letter is resolved from the left, '
    'one position at a time: TGGGCY becomes TGGGCC and TGGGCT. Every row has '
    'a level and a parent, so you can see how a group splits up. Variants '
    'that never occurred are left out. Good for a complete overview.\n'
    '• All observed variants: a flat list of every exact sequence that '
    'occurred, without the hierarchy. Good for sorting and plotting.\n'
    '• Every match: one row per found motif - gene, position, sequence. Use '
    'it to follow up on individual genes. It can be very long; prefer CSV for '
    'more than ~50 000 rows.';

const String infoColumnsTitle = 'Columns';
const String infoColumnsText =
    'Tick the columns you want.\n\n'
    '• Series: name of the curve (stage, motif, percentile). Useful when you '
    'combine several exports in one sheet.\n'
    '• Level: depth in the tree (0 = top). Mostly for "Whole tree".\n'
    '• Parent pattern: the pattern the row was drilled down from.\n'
    '• Pattern, Count: the variant and how many times it was found.\n'
    '• Genes with the pattern: in how many different genes it was found - '
    'a gene with three copies counts once.\n'
    '• Share of selection: the part of the parent that this variant makes up.\n'
    '• Share of all results: the part of all matches of the series.\n\n'
    'For "Every match" only the Series column can be switched on or off.';

const String infoSharesTitle = 'Shares as percent or fraction';
const String infoSharesText =
    'Percent writes 75 for three quarters (columns are named [%]); fraction '
    'writes 0.75.\n\n'
    'Use percent to read the table, fraction when you calculate with it '
    '(for example to format as a percentage in Excel yourself).';

const String infoDecimalsTitle = 'Decimals';
const String infoDecimalsText =
    'How many decimal places the shares are rounded to. Two is enough for '
    'reading; use more only for small shares. The counts are always exact.';

const String infoMinCountTitle = 'Minimum count';
const String infoMinCountText =
    'Leaves out variants that were found fewer times than this. Use it to '
    'hide rare variants that you do not want to look at (for example 5). '
    '0 keeps every row, also variants with no match.\n\n'
    'In the tree, variants with no match are never listed.';

const String infoSortTitle = 'Sort rows by';
const String infoSortText =
    'Count puts the most frequent variants first (the same as on the '
    'screen). Pattern sorts alphabetically, which keeps similar sequences '
    'together. In the tree this orders the variants within each group.';

const String infoCsvFlavourTitle = 'Separators (CSV and Copy)';
const String infoCsvFlavourText =
    'Excel reads text files with the separators of your computer\'s region. '
    'If they do not match, the whole table lands in the first column or '
    'numbers like 12.35 become text or dates.\n\n'
    '• "; and decimal comma": for Czech, Slovak, German, French and most '
    'European settings. Recommended there.\n'
    '• ", and decimal point": for English settings, R, Python.\n\n'
    'The default follows the language of your browser. It applies to CSV and '
    'to Copy; the Excel format is not affected.';

const String infoHeaderTitle = 'Header row';
const String infoHeaderText =
    'Writes the column names in the first row. Switch it off if you want to '
    'append the rows to a table that already has a header.';

const String infoBomTitle = 'UTF-8 marker (BOM)';
const String infoBomText =
    'A few invisible bytes at the start of a CSV file that tell Excel the '
    'file is UTF-8, so characters like ′ or é are shown correctly. Keep it on '
    'for Excel. Switch it off for programs that do not expect it (some '
    'command-line tools, R with default settings).';

const String infoFileNameTitle = 'File name';
const String infoFileNameText =
    'Name of the file without the extension (.xlsx or .csv is added). Unsafe '
    'characters are removed. Not used for Copy.';
