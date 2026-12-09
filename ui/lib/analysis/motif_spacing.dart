import 'dart:math' as math;
import 'dart:typed_data';

import 'package:geneweb/analysis/analysis_result.dart';
import 'package:geneweb/analysis/detail_analysis.dart';
import 'package:geneweb/genes/gene.dart';

/// Distances between motifs: where do the matches of other motifs lie around
/// the matches of one *reference* motif?
///
/// For every match of the reference motif (A) the matches of a motif B in the
/// same gene are measured from the middle of A to the middle of B (in bp,
/// positive = B lies further along the sequence, towards the ATG/TSS). Adding
/// them up gives the spacing profile of the pair A - B: a peak at +21 bp means
/// that B likes to sit 21 bp behind A.
///
/// The reference motif itself can be one of the targets (spacing within one
/// motif); a match is then never paired with itself.
///
/// Everything here is plain Dart without Flutter, so that it can be tested
/// without a widget tree.

/// Whether [a] and [b] hold the very same genes (in any order).
bool sameGeneSet(List<Gene> a, List<Gene> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  final ids = {for (final gene in a) gene.geneId};
  return b.every((gene) => ids.contains(gene.geneId));
}

/// The matches of one motif that take part in the spacing analysis.
class SpacingSeries {
  const SpacingSeries({
    required this.key,
    required this.label,
    required this.results,
  });

  /// Identifies the series (the name of the analysis series)
  final String key;

  /// What the reader sees (the name of the motif)
  final String label;

  /// The matches, already limited to the analysed interval
  final List<AnalysisResult> results;
}

/// Hands control back to the event loop now and then, so that the browser
/// stays responsive (there are no background threads on the web).
class _Slicer {
  _Slicer(this.sliceMillis, this.isCancelled, this.onProgress);

  final int sliceMillis;
  final bool Function()? isCancelled;
  final void Function(double progress, String step)? onProgress;
  final Stopwatch _clock = Stopwatch()..start();
  bool cancelled = false;

  /// Yields when the current slice is used up. Returns `true` when the
  /// calculation should stop.
  Future<bool> checkpoint(double progress, String step) async {
    if (_clock.elapsedMilliseconds >= sliceMillis) {
      onProgress?.call(progress, step);
      await Future<void>.delayed(Duration.zero);
      _clock.reset();
      if (isCancelled?.call() ?? false) cancelled = true;
    }
    return cancelled;
  }
}

/// Sorted positions of the matches of every series, gene by gene. The genes are
/// the ones with a match of the reference motif.
class _Hits {
  const _Hits(this.geneIds, this.bySeries);

  final List<String> geneIds;

  /// series key -> positions per gene (same order as [geneIds]), `null` when the
  /// series has no match in that gene
  final Map<String, List<Int32List?>> bySeries;
}

/// The spacing between the reference motif and ONE target motif, counted at the
/// resolution of 1 bp. The plot re-bins it (see [curve]), so changing the bin
/// size or the window needs no new calculation.
class SpacingProfile {
  SpacingProfile._({
    required this.key,
    required this.label,
    required this.isSelf,
    required this.window,
    required this.counts,
    required this.expected,
    required this.nearest,
    required this.referenceHits,
  }) : pairs = _sum(counts);

  /// Key of the target series
  final String key;

  /// Name of the target motif
  final String label;

  /// Whether the target is the reference motif itself
  final bool isSelf;

  /// Largest distance that was measured (bp)
  final int window;

  /// Number of measured pairs per distance: `counts[d + window]` pairs lie `d`
  /// bp apart (`d` = middle of the target - middle of the reference match).
  final Int32List counts;

  /// The same for matches of the target spread evenly over the analysed
  /// interval of the same genes (a baseline, see [analyseSpacing])
  final Float64List expected;

  /// `nearest[a]` = reference matches whose closest target match is `a` bp away
  final Int32List nearest;

  /// All matches of the reference motif
  final int referenceHits;

  /// Pairs measured within the [window]
  final int pairs;

  static int _sum(Int32List values) {
    var total = 0;
    for (final value in values) {
      total += value;
    }
    return total;
  }

  /// Reference matches that have a match of the target within [distance] bp
  int referenceHitsWithin(int distance) {
    final last = math.min(distance, window);
    var total = 0;
    for (var a = 0; a <= last; a++) {
      total += nearest[a];
    }
    return total;
  }

  /// The profile in bins of [binSize] bp, up to [window] bp from the reference
  /// (at most the window that was measured).
  ///
  /// Both sizes are made to fit: the bin is not larger than the window and the
  /// plot covers a whole number of bins. With [absolute] the two sides are
  /// folded onto each other, so that the bins are `|d|` = 0.., otherwise the
  /// bins run from `-window` to `+window`.
  SpacingCurve curve({
    required int binSize,
    int? window,
    bool absolute = false,
  }) {
    final w = this.window;
    final limit = math.max(1, math.min(window ?? w, w));
    final size = math.max(1, math.min(binSize, limit));
    final reach = (limit ~/ size) * size;
    final binCount = absolute ? reach ~/ size : 2 * reach ~/ size;

    final centers = <double>[];
    final observed = <double>[];
    final expectedCounts = <double>[];
    final slots = <int>[];
    for (var k = 0; k < binCount; k++) {
      // the first distance of the bin
      final first = absolute ? k * size : -reach + k * size;
      var seen = 0;
      var chance = 0.0;
      var positions = 0;
      for (var a = first; a < first + size; a++) {
        seen += counts[w + a];
        chance += expected[w + a];
        positions++;
        if (absolute && a > 0) {
          // the same distance on the other side
          seen += counts[w - a];
          chance += expected[w - a];
          positions++;
        }
      }
      centers.add(first + (size - 1) / 2);
      observed.add(seen.toDouble());
      expectedCounts.add(chance);
      slots.add(positions);
    }
    return SpacingCurve(
      centers: centers,
      observed: observed,
      expected: expectedCounts,
      slots: slots,
      referenceHits: referenceHits,
      binSize: size,
      absolute: absolute,
    );
  }
}

/// A [SpacingProfile] in bins - what is drawn.
class SpacingCurve {
  const SpacingCurve({
    required this.centers,
    required this.observed,
    required this.expected,
    required this.slots,
    required this.referenceHits,
    required this.binSize,
    required this.absolute,
  });

  /// Middle of every bin (bp)
  final List<double> centers;

  /// Measured pairs per bin
  final List<double> observed;

  /// Pairs per bin expected for matches spread evenly
  final List<double> expected;

  /// How many distances (1 bp positions) the bin covers - the two sides of an
  /// [absolute] bin count both
  final List<int> slots;

  final int referenceHits;
  final int binSize;
  final bool absolute;

  int get length => centers.length;

  /// Pairs in all bins
  double get pairs => observed.fold(0.0, (a, b) => a + b);

  /// Matches of the target per reference match and 100 bp. Independent of the
  /// bin size, so the scale does not change when the bins do.
  double density(int i) =>
      referenceHits == 0 ? 0 : observed[i] / (referenceHits * slots[i]) * 100;

  /// [density] for evenly spread matches
  double expectedDensity(int i) =>
      referenceHits == 0 ? 0 : expected[i] / (referenceHits * slots[i]) * 100;

  /// How many times more pairs than expected (`null` where none are expected)
  double? enrichment(int i) =>
      expected[i] > 1e-12 ? observed[i] / expected[i] : null;

  /// The clearest preferred spacing: the highest peak of the enrichment, or
  /// `null` when there is none worth mentioning.
  ///
  /// A rule of thumb (it uses [detectPeaks]), not a statistical test. Peaks
  /// that rest on fewer than [minObserved] pairs or that are less than
  /// [minEnrichment] times the expectation are ignored.
  SpacingPeak? strongestPeak({
    double minObserved = 5,
    double minEnrichment = 1.3,
  }) {
    if (length < 3) return null;
    final values = [for (var i = 0; i < length; i++) enrichment(i) ?? 1.0];
    SpacingPeak? best;
    for (final peak in detectPeaks(values)) {
      final i = peak.apexIndex;
      if (observed[i] < minObserved || values[i] < minEnrichment) continue;
      final candidate = SpacingPeak(
        distance: centers[i],
        enrichment: values[i],
        observed: observed[i],
        expected: expected[i],
      );
      if (best == null ||
          candidate.enrichment > best.enrichment + 1e-9 ||
          // the two sides of a symmetric profile: report the positive one
          ((candidate.enrichment - best.enrichment).abs() <= 1e-9 &&
              candidate.distance > best.distance)) {
        best = candidate;
      }
    }
    return best;
  }
}

/// A preferred spacing found by [SpacingCurve.strongestPeak]
class SpacingPeak {
  const SpacingPeak({
    required this.distance,
    required this.enrichment,
    required this.observed,
    required this.expected,
  });

  /// Middle of the bin (bp)
  final double distance;

  /// Observed pairs / expected pairs in the bin
  final double enrichment;
  final double observed;
  final double expected;
}

/// Result of [analyseSpacing]
class SpacingAnalysis {
  SpacingAnalysis._({
    required this.referenceKey,
    required this.referenceLabel,
    required this.profiles,
    required this.window,
    required this.referenceHits,
    required _Hits hits,
  }) : _hits = hits;

  final String referenceKey;
  final String referenceLabel;

  /// One profile per target, in the order they were given
  final List<SpacingProfile> profiles;

  /// Largest distance that was measured (bp)
  final int window;

  /// Matches of the reference motif
  final int referenceHits;

  final _Hits _hits;

  SpacingProfile? profile(String key) {
    for (final profile in profiles) {
      if (profile.key == key) return profile;
    }
    return null;
  }
}

/// Measures the spacing between the [reference] motif and every motif of
/// [targets] (the reference itself may be one of them).
///
/// * [min], [max], [alignMarker] - the analysed interval of the series. It
///   decides where matches could have been found, which is needed for the
///   expected profile.
/// * [window] - the largest distance to measure (bp); never more than the
///   width of the interval.
///
/// The expected profile answers "how many pairs would there be if the matches
/// of the target were spread evenly over the analysed part of the same genes?"
/// A gene with 8 matches of B and 900 analysed positions puts 8/900 matches
/// of B on every position, which is counted wherever a match of A allows it.
/// It is a rough baseline - it ignores sequence composition and that matches
/// of one motif cannot overlap - to tell a real preference from a number of
/// pairs that follows from the density of the motif.
///
/// Works in slices (see `analyseDetails`) and returns `null` when
/// [isCancelled] became true.
Future<SpacingAnalysis?> analyseSpacing({
  required SpacingSeries reference,
  required List<SpacingSeries> targets,
  required int min,
  required int max,
  String? alignMarker,
  int window = 1000,
  int sliceMillis = 12,
  void Function(double progress, String step)? onProgress,
  bool Function()? isCancelled,
}) async {
  final slicer = _Slicer(sliceMillis, isCancelled, onProgress);
  final w = math.max(1, math.min(window, max - min));

  // every series once, the reference itself first
  final series = <SpacingSeries>[];
  final seen = <String>{};
  for (final target in targets) {
    if (seen.add(target.key)) series.add(target);
  }
  if (seen.add(reference.key)) series.add(reference);
  final reads = series.length;

  onProgress?.call(0, 'Grouping the matches by gene');

  // 1. the genes with a match of the reference motif
  final geneIndex = <String, int>{};
  final genes = <Gene>[];
  for (final result in reference.results) {
    if (geneIndex.putIfAbsent(result.gene.geneId, () => genes.length) ==
        genes.length) {
      genes.add(result.gene);
    }
  }

  // 2. the matches of every series, grouped by those genes (about half of
  // the work)
  final bySeries = <String, List<Int32List?>>{};
  for (var s = 0; s < reads; s++) {
    final grouped = await _group(
      series[s].results,
      geneIndex,
      genes.length,
      slicer,
      (done) => 0.5 * (s + done) / reads,
    );
    if (grouped == null) return null;
    bySeries[series[s].key] = grouped;
  }

  // 3. the pairs
  final referenceHits = bySeries[reference.key]!;
  final counts = [for (final _ in targets) Int32List(2 * w + 1)];
  final chance = [for (final _ in targets) Float64List(2 * w + 2)];
  final nearest = [for (final _ in targets) Int32List(w + 1)];
  final targetHits = [for (final target in targets) bySeries[target.key]!];
  final isSelf = [for (final target in targets) target.key == reference.key];

  for (var g = 0; g < genes.length; g++) {
    final starts = referenceHits[g]!;
    final gene = genes[g];

    // the part of the gene that was analysed: where a match could be
    final offset = gene.alignOffset(alignMarker) ?? 0;
    final low = math.max(0, offset + min);
    final high = math.min(gene.data.length - 1, offset + max);
    final length = high - low + 1;

    for (var t = 0; t < targets.length; t++) {
      final others = targetHits[t][g];
      if (others == null) continue;
      final self = isSelf[t];
      final observed = counts[t];
      final closest = nearest[t];

      var first = 0;
      for (final p in starts) {
        while (first < others.length && others[first] < p - w) {
          first++;
        }
        var minimum = w + 1;
        for (var j = first; j < others.length && others[j] <= p + w; j++) {
          final d = others[j] - p;
          if (self && d == 0) continue;
          observed[d + w]++;
          final distance = d < 0 ? -d : d;
          if (distance < minimum) minimum = distance;
        }
        if (minimum <= w) closest[minimum]++;
      }

      // expected: matches of the target on every possible position
      final n = others.length;
      final weight = self
          ? (length > 1 && n > 1 ? (n - 1) / (length - 1) : 0.0)
          : (length > 0 ? n / length : 0.0);
      if (weight > 0) {
        final diff = chance[t];
        for (final p in starts) {
          final from = math.max(-w, low - p);
          final to = math.min(w, high - p);
          if (from <= to) {
            diff[from + w] += weight;
            diff[to + w + 1] -= weight;
          }
        }
      }
    }

    if (g % 32 == 0 &&
        await slicer.checkpoint(
          0.5 + 0.5 * g / genes.length,
          'Measuring distances between motifs',
        )) {
      return null;
    }
  }

  final profiles = <SpacingProfile>[];
  for (var t = 0; t < targets.length; t++) {
    // the differences add up to the expected number of pairs per distance
    final expected = Float64List(2 * w + 1);
    var running = 0.0;
    for (var i = 0; i < expected.length; i++) {
      running += chance[t][i];
      expected[i] = running > 0 ? running : 0.0;
    }
    if (isSelf[t]) expected[w] = 0; // a match is not paired with itself
    profiles.add(
      SpacingProfile._(
        key: targets[t].key,
        label: targets[t].label,
        isSelf: isSelf[t],
        window: w,
        counts: counts[t],
        expected: expected,
        nearest: nearest[t],
        referenceHits: reference.results.length,
      ),
    );
  }

  onProgress?.call(1, 'Done');
  return SpacingAnalysis._(
    referenceKey: reference.key,
    referenceLabel: reference.label,
    profiles: profiles,
    window: w,
    referenceHits: reference.results.length,
    hits: _Hits([for (final gene in genes) gene.geneId], bySeries),
  );
}

/// The sorted positions of [results] in the genes of [geneIndex]; matches in
/// other genes are of no use and left out. `null` when cancelled.
Future<List<Int32List?>?> _group(
  List<AnalysisResult> results,
  Map<String, int> geneIndex,
  int geneCount,
  _Slicer slicer,
  double Function(double done) progress,
) async {
  final lists = List<List<int>?>.filled(geneCount, null);
  for (var i = 0; i < results.length; i++) {
    final result = results[i];
    final index = geneIndex[result.gene.geneId];
    if (index != null) {
      (lists[index] ??= <int>[]).add(result.position.toInt());
    }
    if (i % 4096 == 0 &&
        await slicer.checkpoint(
          progress(i / results.length),
          'Grouping the matches by gene',
        )) {
      return null;
    }
  }
  return [
    for (final list in lists)
      list == null ? null : (Int32List.fromList(list)..sort()),
  ];
}

/// Index of the first element of [list] that is not less than [value]
int _lowerBound(Int32List list, int value) {
  var low = 0;
  var high = list.length;
  while (low < high) {
    final mid = (low + high) >> 1;
    if (list[mid] < value) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low;
}

/// The spacing as a heatmap: one row per match of the reference motif, aligned
/// on that match (x = distance to it), one panel per target motif.
///
/// The rows are the same in every panel, so that reading across the panels
/// shows which motifs sit around the same matches. They are sorted by the
/// distance to the nearest match of the first target (closest first), and only
/// reference matches that have one within the window are listed - the others
/// would be an empty block.
///
/// When there are more rows than [maxRows] neighbouring rows are merged (their
/// values averaged), so that the picture stays readable and fast.
class SpacingHeatmap {
  const SpacingHeatmap({
    required this.keys,
    required this.labels,
    required this.values,
    required this.rows,
    required this.bins,
    required this.binSize,
    required this.reach,
    required this.referenceHits,
    required this.shownHits,
    required this.sortedBy,
  });

  /// Series keys of the panels
  final List<String> keys;
  final List<String> labels;

  /// Per panel `rows * bins` values: matches of the target per row and bin
  final List<Float32List> values;

  /// Rows drawn (after merging)
  final int rows;

  /// Columns: bins from `-reach` to `+reach`
  final int bins;
  final int binSize;
  final int reach;

  /// All matches of the reference motif
  final int referenceHits;

  /// Reference matches that make up the rows (they have a match of the first
  /// target within the window)
  final int shownHits;

  /// Name of the motif the rows are sorted by
  final String sortedBy;

  /// The largest value of a panel
  double maxOf(int panel) {
    var best = 0.0;
    for (final value in values[panel]) {
      if (value > best) best = value;
    }
    return best;
  }
}

/// Builds the [SpacingHeatmap] of the targets [keys] (the first one decides the
/// order of the rows). Returns `null` when cancelled.
Future<SpacingHeatmap?> buildSpacingHeatmap(
  SpacingAnalysis analysis, {
  required List<String> keys,
  required int binSize,
  int? window,
  int maxRows = 200,
  int sliceMillis = 12,
  bool Function()? isCancelled,
}) async {
  final slicer = _Slicer(sliceMillis, isCancelled, null);
  final limit = math.max(
    1,
    math.min(window ?? analysis.window, analysis.window),
  );
  final size = math.max(1, math.min(binSize, limit));
  final reach = (limit ~/ size) * size;
  final bins = 2 * reach ~/ size;
  final hits = analysis._hits;
  final labels = [for (final key in keys) analysis.profile(key)?.label ?? key];

  SpacingHeatmap empty() => SpacingHeatmap(
    keys: keys,
    labels: labels,
    values: [for (final _ in keys) Float32List(0)],
    rows: 0,
    bins: bins,
    binSize: size,
    reach: reach,
    referenceHits: analysis.referenceHits,
    shownHits: 0,
    sortedBy: labels.isEmpty ? '' : labels.first,
  );
  if (keys.isEmpty) return empty();

  final reference = hits.bySeries[analysis.referenceKey]!;
  final sortBy = hits.bySeries[keys.first]!;
  final sortBySelf = keys.first == analysis.referenceKey;

  // 1. the reference matches with a match of the first target in the window,
  // and how far the nearest one is
  final rowGene = <int>[];
  final rowStart = <int>[];
  final rowKey = <int>[];
  var maxKey = 0;
  for (var g = 0; g < hits.geneIds.length; g++) {
    final others = sortBy[g];
    if (others == null) continue;
    for (final p in reference[g]!) {
      var best = -1;
      for (
        var j = _lowerBound(others, p - reach);
        j < others.length && others[j] < p + reach;
        j++
      ) {
        final d = others[j] - p;
        if (sortBySelf && d == 0) continue;
        // closest first, on a tie the one further along the sequence
        final key = 2 * (d < 0 ? -d : d) + (d < 0 ? 1 : 0);
        if (best < 0 || key < best) best = key;
      }
      if (best >= 0) {
        rowGene.add(g);
        rowStart.add(p);
        rowKey.add(best);
        if (best > maxKey) maxKey = best;
      }
    }
    if (g % 64 == 0 && await slicer.checkpoint(0, '')) return null;
  }
  final rowCount = rowGene.length;
  if (rowCount == 0) return empty();

  // 2. counting sort by the distance (the keys are small whole numbers)
  final start = List<int>.filled(maxKey + 2, 0);
  for (final key in rowKey) {
    start[key + 1]++;
  }
  for (var k = 1; k < start.length; k++) {
    start[k] += start[k - 1];
  }
  final order = Int32List(rowCount);
  for (var r = 0; r < rowCount; r++) {
    order[start[rowKey[r]]++] = r;
  }

  // 3. the values: every sorted row goes to one of at most `maxRows` rows
  final rows = math.min(rowCount, math.max(1, maxRows));
  final members = Int32List(rows);
  final values = [for (final _ in keys) Float32List(rows * bins)];
  final targetHits = [for (final key in keys) hits.bySeries[key]!];
  final isSelf = [for (final key in keys) key == analysis.referenceKey];

  for (var s = 0; s < rowCount; s++) {
    final r = order[s];
    final row = s * rows ~/ rowCount;
    members[row]++;
    final g = rowGene[r];
    final p = rowStart[r];
    for (var t = 0; t < keys.length; t++) {
      final others = targetHits[t][g];
      if (others == null) continue;
      final cells = values[t];
      for (
        var j = _lowerBound(others, p - reach);
        j < others.length && others[j] < p + reach;
        j++
      ) {
        final d = others[j] - p;
        if (isSelf[t] && d == 0) continue;
        cells[row * bins + (d + reach) ~/ size] += 1;
      }
    }
    if (s % 512 == 0 && await slicer.checkpoint(0, '')) return null;
  }
  for (final cells in values) {
    for (var row = 0; row < rows; row++) {
      final count = members[row];
      if (count <= 1) continue;
      for (var c = 0; c < bins; c++) {
        cells[row * bins + c] /= count;
      }
    }
  }

  return SpacingHeatmap(
    keys: keys,
    labels: labels,
    values: values,
    rows: rows,
    bins: bins,
    binSize: size,
    reach: reach,
    referenceHits: analysis.referenceHits,
    shownHits: rowCount,
    sortedBy: labels.first,
  );
}
