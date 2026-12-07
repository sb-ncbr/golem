import 'package:geneweb/analysis/analysis_result.dart';
import 'package:geneweb/analysis/analysis_series.dart';
import 'package:geneweb/models/motif.dart';

/// What the exported table contains.
enum DrillDownScope {
  /// The table as it is on the screen (one level of the drill-down)
  currentLevel,

  /// The selected pattern (or the whole motif) and everything below it, one
  /// row per node of the tree
  tree,

  /// Every concrete sequence that matched, as a flat list
  observedVariants,

  /// One row per match: gene, position and sequence
  matches,
}

/// Columns of the variants table (the `matches` scope has its own columns).
enum ExportColumn {
  series,
  level,
  parent,
  pattern,
  count,
  genes,
  shareOfParent,
  shareOfAll,
}

/// Order of the rows (siblings in the tree).
enum ExportSort { count, pattern }

/// A table ready to be written as TSV / CSV / Excel.
class ExportTable {
  final List<String> header;

  /// Cells are `String`, `int`, `double` or `null` (empty cell)
  final List<List<Object?>> rows;

  /// How many decimals the `double` cells are shown with
  final int decimals;

  const ExportTable(this.header, this.rows, {this.decimals = 2});
}

/// The choices of the user for the content of the table.
class DrillDownTableOptions {
  static const defaultColumns = {
    ExportColumn.series,
    ExportColumn.parent,
    ExportColumn.pattern,
    ExportColumn.count,
    ExportColumn.shareOfParent,
    ExportColumn.shareOfAll,
  };

  final DrillDownScope scope;
  final Set<ExportColumn> columns;

  /// Shares as percent (0 - 100) when `true`, as fractions (0 - 1) otherwise
  final bool sharesAsPercent;

  /// Decimals of the shares (0 - 6)
  final int decimals;

  /// Rows with fewer matches than this are left out
  final int minCount;

  final ExportSort sort;

  const DrillDownTableOptions({
    this.scope = DrillDownScope.currentLevel,
    this.columns = defaultColumns,
    this.sharesAsPercent = true,
    this.decimals = 2,
    this.minCount = 0,
    this.sort = ExportSort.count,
  });

  DrillDownTableOptions copyWith({
    DrillDownScope? scope,
    Set<ExportColumn>? columns,
    bool? sharesAsPercent,
    int? decimals,
    int? minCount,
    ExportSort? sort,
  }) =>
      DrillDownTableOptions(
        scope: scope ?? this.scope,
        columns: columns ?? this.columns,
        sharesAsPercent: sharesAsPercent ?? this.sharesAsPercent,
        decimals: decimals ?? this.decimals,
        minCount: minCount ?? this.minCount,
        sort: sort ?? this.sort,
      );
}

/// Bases an IUPAC code stands for.
const Map<String, String> _bases = {
  'A': 'A',
  'C': 'C',
  'G': 'G',
  'T': 'T',
  'U': 'T',
  'R': 'AG',
  'Y': 'CT',
  'W': 'AT',
  'S': 'CG',
  'M': 'AC',
  'K': 'GT',
  'B': 'CGT',
  'D': 'AGT',
  'H': 'ACT',
  'V': 'ACG',
  'N': 'ACGT',
};

/// The children of [pattern] in the exported tree: the first degenerate
/// position is resolved to the bases it stands for (`TGGGCY` -> `TGGGCC`,
/// `TGGGCT`). Every concrete sequence therefore appears exactly once.
/// A pattern without degenerate positions has no children.
List<String> treeChildren(String pattern) {
  for (var i = 0; i < pattern.length; i++) {
    final bases = _bases[pattern[i].toUpperCase()];
    if (bases != null && bases.length > 1) {
      return [
        for (final base in bases.split(''))
          '${pattern.substring(0, i)}$base${pattern.substring(i + 1)}',
      ];
    }
  }
  return const [];
}

/// Counts of the concrete sequences that matched, and the genes they are in;
/// answers "how many matches / genes fit this (possibly degenerate) pattern".
class _PatternIndex {
  final Map<String, int> counts = {};
  final Map<String, Set<String>> genes = {};
  final Map<String, List<String>> _matchingCache = {};

  _PatternIndex(Iterable<AnalysisResult> results) {
    for (final result in results) {
      final sequence = result.matchedSequence.toUpperCase();
      counts.update(sequence, (c) => c + 1, ifAbsent: () => 1);
      genes.putIfAbsent(sequence, () => {}).add(result.gene.geneId);
    }
  }

  List<String> _matching(String pattern) =>
      _matchingCache.putIfAbsent(pattern, () {
        final regExp = Motif.toRegExp(pattern, true);
        return [
          for (final sequence in counts.keys)
            if (regExp.hasMatch(sequence)) sequence,
        ];
      });

  int count(String pattern) =>
      _matching(pattern).fold(0, (sum, s) => sum + counts[s]!);

  int geneCount(String pattern) {
    final matching = _matching(pattern);
    if (matching.length == 1) return genes[matching.first]!.length;
    return {for (final s in matching) ...genes[s]!}.length;
  }
}

/// Builds the table described by [options] for the drill-down of [series].
///
/// * [path] is the breadcrumb of the drill-down (empty = top level),
/// * [shown] is the table that is on the screen; the `currentLevel` scope
///   exports exactly that.
ExportTable buildDrillDownTable({
  required AnalysisSeries series,
  required List<String> path,
  required List<DrillDownResult> shown,
  required DrillDownTableOptions options,
}) {
  final builder = _TableBuilder(series, path, shown, options);
  return switch (options.scope) {
    DrillDownScope.currentLevel => builder.variants(shown, level: path.length),
    DrillDownScope.observedVariants =>
      builder.variants(series.observedVariants(), level: 0, parentless: true),
    DrillDownScope.tree => builder.tree(),
    DrillDownScope.matches => builder.matches(),
  };
}

class _TableBuilder {
  final AnalysisSeries series;
  final List<String> path;
  final List<DrillDownResult> shown;
  final DrillDownTableOptions options;

  _TableBuilder(this.series, this.path, this.shown, this.options);

  late final _PatternIndex _index = _PatternIndex(series.result!);

  String? get _selection => path.isEmpty ? null : path.last;

  String get _unit => options.sharesAsPercent ? '[%]' : '[fraction]';

  /// A share (0 - 1) as the user wants to see it
  double? _share(double? fraction) {
    if (fraction == null) return null;
    final value = options.sharesAsPercent ? fraction * 100 : fraction;
    return double.parse(value.toStringAsFixed(options.decimals));
  }

  bool _has(ExportColumn column) => options.columns.contains(column);

  List<String> _header() => [
        if (_has(ExportColumn.series)) 'Series',
        if (_has(ExportColumn.level)) 'Level',
        if (_has(ExportColumn.parent)) 'Parent pattern',
        if (_has(ExportColumn.pattern)) 'Pattern',
        if (_has(ExportColumn.count)) 'Count',
        if (_has(ExportColumn.genes)) 'Genes with the pattern',
        if (_has(ExportColumn.shareOfParent)) 'Share of selection $_unit',
        if (_has(ExportColumn.shareOfAll)) 'Share of all results $_unit',
      ];

  List<Object?> _row({
    required int level,
    required String parent,
    required String pattern,
    required int count,
    required double? shareOfParent,
    required double? shareOfAll,
  }) =>
      [
        if (_has(ExportColumn.series)) series.name,
        if (_has(ExportColumn.level)) level,
        if (_has(ExportColumn.parent)) parent,
        if (_has(ExportColumn.pattern)) pattern,
        if (_has(ExportColumn.count)) count,
        if (_has(ExportColumn.genes)) _index.geneCount(pattern),
        if (_has(ExportColumn.shareOfParent)) _share(shareOfParent),
        if (_has(ExportColumn.shareOfAll)) _share(shareOfAll),
      ];

  int _compare(String patternA, int countA, String patternB, int countB) {
    if (options.sort == ExportSort.pattern) return patternA.compareTo(patternB);
    final byCount = countB.compareTo(countA);
    return byCount != 0 ? byCount : patternA.compareTo(patternB);
  }

  /// Flat list of variants (the current level or all observed variants).
  ExportTable variants(List<DrillDownResult> source,
      {required int level, bool parentless = false}) {
    final rows = [
      for (final r in source.where((r) => r.count >= options.minCount))
        r
    ]..sort((a, b) => _compare(a.pattern, a.count, b.pattern, b.count));
    final parent = parentless ? '' : (_selection ?? '');
    return ExportTable(
      _header(),
      [
        for (final r in rows)
          _row(
            level: level,
            parent: parent,
            pattern: r.pattern,
            count: r.count,
            shareOfParent: r.share,
            shareOfAll: r.shareOfAll,
          ),
      ],
      decimals: options.decimals,
    );
  }

  /// The selected pattern (or the whole motif) with everything below it.
  ExportTable tree() {
    final total = series.result!.length;
    final rows = <List<Object?>>[];
    // zero-count nodes would only multiply the rows, they are never listed
    final minCount = options.minCount < 1 ? 1 : options.minCount;

    void visit(String pattern, String parent, int level, int parentCount) {
      final count = _index.count(pattern);
      if (count < minCount) return;
      rows.add(_row(
        level: level,
        parent: parent,
        pattern: pattern,
        count: count,
        shareOfParent: parentCount == 0 ? null : count / parentCount,
        shareOfAll: total == 0 ? null : count / total,
      ));
      final children = treeChildren(pattern)
          .map((child) => (child, _index.count(child)))
          .toList()
        ..sort((a, b) => _compare(a.$1, a.$2, b.$1, b.$2));
      for (final (child, _) in children) {
        visit(child, pattern, level + 1, count);
      }
    }

    if (path.isEmpty) {
      final roots = {
        ...series.motif.definitions,
        ...series.motif.reverseDefinitions,
      }.map((p) => (p, _index.count(p))).toList()
        ..sort((a, b) => _compare(a.$1, a.$2, b.$1, b.$2));
      for (final (root, _) in roots) {
        visit(root, '', 0, total);
      }
    } else {
      final parent = path.length > 1 ? path[path.length - 2] : '';
      final parentCount = path.length > 1 ? _index.count(parent) : total;
      visit(path.last, parent, 0, parentCount);
    }
    return ExportTable(_header(), rows, decimals: options.decimals);
  }

  /// One row per match (of the selected pattern, or of everything).
  ExportTable matches() {
    final distribution = series.distribution!;
    final marker = distribution.alignMarker?.toUpperCase() ?? 'sequence start';
    final selection = _selection;
    final regExp = selection == null ? null : Motif.toRegExp(selection, true);
    final selected = [
      for (final r in series.result!)
        if (regExp == null || regExp.hasMatch(r.matchedSequence)) r,
    ]..sort((a, b) {
        final byGene = a.gene.geneId.compareTo(b.gene.geneId);
        return byGene != 0 ? byGene : a.rawPosition.compareTo(b.rawPosition);
      });
    final withSeries = _has(ExportColumn.series);
    return ExportTable(
      [
        if (withSeries) 'Series',
        'Gene',
        'Position relative to $marker [bp]',
        'Start in the sequence (1-based)',
        'Matched sequence',
        'Matched pattern',
      ],
      [
        for (final r in selected)
          [
            if (withSeries) series.name,
            r.gene.geneId,
            distribution.relativePosition(r)!.toInt(),
            r.rawPosition.toInt() + 1,
            r.matchedSequence.toUpperCase(),
            r.match,
          ],
      ],
      decimals: options.decimals,
    );
  }
}
