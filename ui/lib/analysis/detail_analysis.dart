import 'dart:math' as math;
import 'dart:typed_data';

import 'package:geneweb/analysis/analysis_result.dart';

/// A histogram: [counts] per bin with a human readable label for each bin.
class Histogram {
  final List<String> labels;
  final List<int> counts;

  const Histogram(this.labels, this.counts);

  int get total => counts.fold(0, (a, b) => a + b);

  int get maxCount => counts.isEmpty ? 0 : counts.reduce(math.max);

  bool get isEmpty => total == 0;
}

/// Positions of the matches, grouped by gene.
Map<String, List<int>> _positionsByGene(List<AnalysisResult> results) {
  final byGene = <String, List<int>>{};
  for (final result in results) {
    byGene
        .putIfAbsent(result.gene.geneId, () => <int>[])
        .add(result.position.toInt());
  }
  return byGene;
}

/// Number of motifs per gene, over all genes of the series.
///
/// Bins are `0, 1, 2, ..., maxBin-1` and a last open bin `maxBin+`; genes
/// without any match are counted into the first bin, so the histogram always
/// sums up to [totalGenes].
Histogram motifsPerGeneHistogram(List<AnalysisResult> results, int totalGenes,
    {int maxBin = 10}) {
  final perGene = <String, int>{};
  for (final result in results) {
    perGene.update(result.gene.geneId, (c) => c + 1, ifAbsent: () => 1);
  }
  return _motifsPerGene(perGene.values, perGene.length, totalGenes, maxBin);
}

Histogram _motifsPerGene(
    Iterable<int> countsPerGene, int genesWithMotif, int totalGenes, int maxBin) {
  assert(maxBin >= 2);
  final counts = List<int>.filled(maxBin + 1, 0);
  for (final count in countsPerGene) {
    counts[math.min(count, maxBin)]++;
  }
  counts[0] = math.max(0, totalGenes - genesWithMotif);
  return Histogram([
    for (var i = 0; i < maxBin; i++) '$i',
    '$maxBin+',
  ], counts);
}

/// Distances between neighbouring motifs of the same gene (midpoint to
/// midpoint, in bp).
///
/// The distances are grouped into at most `maxBins` bins (the bin size is
/// enlarged when needed); the last bin also collects everything farther than
/// the maximum distance.
class DistanceAnalysis {
  final Histogram histogram;

  /// Number of measured distances (= motifs - genes with a motif)
  final int pairs;

  /// Median distance, `null` when there are no pairs
  final double? median;

  const DistanceAnalysis(this.histogram, this.pairs, this.median);
}

/// Collects the distances gene by gene.
///
/// Distances are whole numbers that cannot exceed the analysed interval, so
/// the median is found by counting - no need to sort millions of numbers.
class _DistanceCollector {
  final int maxDistance;
  final int size;
  late final int binCount;
  late final List<int> bins;
  late final Int32List exact;
  final List<int> overflow = [];
  int pairs = 0;

  _DistanceCollector(
      {required int binSize, required this.maxDistance, int maxBins = 60})
      : size = maxDistance / binSize > maxBins
            ? (maxDistance / maxBins).ceil()
            : binSize {
    assert(binSize >= 1 && maxDistance >= 1);
    binCount = (maxDistance / size).ceil();
    bins = List<int>.filled(binCount, 0);
    exact = Int32List(maxDistance + 1);
  }

  /// Adds the distances between the (unsorted) [positions] of one gene.
  void addGene(List<int> positions) {
    if (positions.length < 2) return;
    var sorted = true;
    for (var i = 1; i < positions.length; i++) {
      if (positions[i] < positions[i - 1]) {
        sorted = false;
        break;
      }
    }
    if (!sorted) positions.sort();
    for (var i = 1; i < positions.length; i++) {
      final distance = positions[i] - positions[i - 1];
      bins[math.min(distance ~/ size, binCount - 1)]++;
      if (distance <= maxDistance) {
        exact[distance]++;
      } else {
        overflow.add(distance);
      }
      pairs++;
    }
  }

  /// The [k]-th smallest distance (0-based)
  int _kth(int k) {
    var seen = 0;
    for (var d = 0; d <= maxDistance; d++) {
      seen += exact[d];
      if (seen > k) return d;
    }
    overflow.sort();
    return overflow[k - seen];
  }

  DistanceAnalysis finish() {
    final median =
        pairs == 0 ? null : (_kth((pairs - 1) ~/ 2) + _kth(pairs ~/ 2)) / 2;
    return DistanceAnalysis(
      Histogram([
        for (var i = 0; i < binCount; i++)
          i == binCount - 1
              ? '≥${i * size}'
              : '<${i * size}; ${(i + 1) * size})',
      ], bins),
      pairs,
      median,
    );
  }
}

DistanceAnalysis motifDistances(List<AnalysisResult> results,
    {required int binSize, required int maxDistance, int maxBins = 60}) {
  final collector = _DistanceCollector(
      binSize: binSize, maxDistance: maxDistance, maxBins: maxBins);
  for (final positions in _positionsByGene(results).values) {
    collector.addGene(positions);
  }
  return collector.finish();
}

/// Everything the detailed analysis of one series produces.
class DetailAnalysis {
  final List<Peak> peaks;
  final Histogram motifsPerGene;
  final DistanceAnalysis distances;

  const DetailAnalysis(this.peaks, this.motifsPerGene, this.distances);
}

/// Runs the detailed analysis without blocking the browser.
///
/// On the web there are no background threads, so a long calculation would
/// freeze the page (no spinner, no clicks). This version works in slices of
/// about [sliceMillis] ms and hands control back to the event loop between
/// them, reporting [onProgress] (0 - 1 and a description of the step).
///
/// * [results] - the matches of the series,
/// * [totalGenes] - genes the percentages refer to,
/// * [curve] - share of genes with the motif per bucket, in percent (for
///   the peaks),
/// * [binSize], [maxDistance] - bin size and the largest possible distance
///   (the width of the analysed interval) for the distance histogram.
///
/// Returns `null` when [isCancelled] became true.
Future<DetailAnalysis?> analyseDetails({
  required List<AnalysisResult> results,
  required int totalGenes,
  required List<double> curve,
  required int binSize,
  required int maxDistance,
  int maxMotifsPerGene = 10,
  int sliceMillis = 12,
  void Function(double progress, String step)? onProgress,
  bool Function()? isCancelled,
}) async {
  final clock = Stopwatch()..start();
  var cancelled = false;

  /// Gives the event loop a turn when the current slice is used up.
  /// Returns `true` when the analysis should stop.
  Future<bool> checkpoint(double progress, String step) async {
    if (clock.elapsedMilliseconds >= sliceMillis) {
      onProgress?.call(progress, step);
      await Future<void>.delayed(Duration.zero);
      clock.reset();
      if (isCancelled?.call() ?? false) cancelled = true;
    }
    return cancelled;
  }

  onProgress?.call(0, 'Grouping the matches by gene');

  // 1. group the matches by gene (the bulk of the work)
  final byGene = <String, List<int>>{};
  for (var i = 0; i < results.length; i++) {
    final result = results[i];
    byGene
        .putIfAbsent(result.gene.geneId, () => <int>[])
        .add(result.position.toInt());
    if (i % 2048 == 0 &&
        await checkpoint(0.6 * i / results.length, 'Grouping the matches by gene')) {
      return null;
    }
  }

  // 2. motifs per gene
  final perGene = _motifsPerGene(
      byGene.values.map((positions) => positions.length),
      byGene.length,
      totalGenes,
      maxMotifsPerGene);
  if (await checkpoint(0.65, 'Counting motifs per gene')) return null;

  // 3. distances between neighbouring motifs
  onProgress?.call(0.65, 'Measuring distances between motifs');
  final collector = _DistanceCollector(binSize: binSize, maxDistance: maxDistance);
  var done = 0;
  for (final positions in byGene.values) {
    collector.addGene(positions);
    done++;
    if (done % 64 == 0 &&
        await checkpoint(0.65 + 0.3 * done / byGene.length,
            'Measuring distances between motifs')) {
      return null;
    }
  }

  // 4. peaks (works on a few hundred values)
  onProgress?.call(0.97, 'Looking for peaks');
  final peaks = detectPeaks(curve);
  onProgress?.call(1, 'Done');
  return DetailAnalysis(peaks, perGene, collector.finish());
}

/// A detected peak of the distribution.
class Peak {
  /// Index of the bucket with the highest value
  final int apexIndex;

  /// First and last bucket (inclusive) where the peak is above half of its
  /// prominence (full width at half maximum)
  final int startIndex;
  final int endIndex;

  /// Value at the apex (same unit as the analysed values)
  final double height;

  /// Level the peak rises from: the higher of the two valleys next to it
  final double baseline;

  /// How far the apex stands above [baseline]
  final double prominence;

  /// [prominence] in units of the point-to-point noise of the curve
  final double score;

  const Peak({
    required this.apexIndex,
    required this.startIndex,
    required this.endIndex,
    required this.height,
    required this.baseline,
    required this.prominence,
    required this.score,
  });

  /// Height relative to the baseline (`null` when the baseline is zero)
  double? get foldOverBaseline => baseline > 0 ? height / baseline : null;
}

class _Candidate {
  final int apex;
  final double prominence;
  final double baseline;

  const _Candidate(this.apex, this.prominence, this.baseline);
}

/// Finds peaks in a distribution ([values] = one value per bucket).
///
/// A simple, robust heuristic - good for telling "there is a clear peak
/// around the TSS" from "this is flat noise", not a statistical test:
///
/// 1. the values are smoothed with a moving average of [smoothing] buckets,
/// 2. every local maximum gets its *prominence*: the height above the higher
///    of the two valleys that separate it from a higher point (or from the
///    edge). Unlike a global baseline this works for curves that step from a
///    high to a low plateau,
/// 3. the noise level is estimated from the differences of neighbouring
///    buckets (a step or a peak affects only a few of them),
/// 4. a local maximum is a peak when its prominence is at least [minScore]
///    noise levels *and* at least [minRangeFraction] of the range of the
///    curve, and when it reaches [minRelativeProminence] of the most
///    prominent peak (so ripples next to a dominant peak are not listed),
/// 5. the strongest peaks are taken first; the buckets of a peak's width at
///    half prominence are blocked for the others.
List<Peak> detectPeaks(List<double> values,
    {int smoothing = 3,
    double minScore = 4,
    double minRangeFraction = 0.1,
    double minRelativeProminence = 0.2,
    int maxPeaks = 5}) {
  final n = values.length;
  if (n < 3) return const [];

  final low = values.reduce(math.min);
  final high = values.reduce(math.max);
  final range = high - low;
  if (range <= 0) return const [];

  final smoothed = _movingAverage(values, smoothing);

  final diffs = [for (var i = 1; i < n; i++) values[i] - values[i - 1]];
  final diffMedian = _median(diffs);
  final noise =
      1.4826 * _median([for (final d in diffs) (d - diffMedian).abs()]) / math.sqrt2;
  final threshold = math.max(minScore * noise, minRangeFraction * range);

  final candidates = <_Candidate>[];
  for (var i = 0; i < n; i++) {
    final isMaximum = (i == 0 || smoothed[i] >= smoothed[i - 1]) &&
        (i == n - 1 || smoothed[i] > smoothed[i + 1]);
    if (!isMaximum) continue;

    var leftBase = smoothed[i];
    for (var j = i - 1; j >= 0 && smoothed[j] <= smoothed[i]; j--) {
      leftBase = math.min(leftBase, smoothed[j]);
    }
    var rightBase = smoothed[i];
    for (var j = i + 1; j < n && smoothed[j] <= smoothed[i]; j++) {
      rightBase = math.min(rightBase, smoothed[j]);
    }
    final baseline = math.max(leftBase, rightBase);
    final prominence = smoothed[i] - baseline;
    if (prominence >= threshold) {
      candidates.add(_Candidate(i, prominence, baseline));
    }
  }
  if (candidates.isEmpty) return const [];

  candidates.sort((a, b) => b.prominence.compareTo(a.prominence));
  final strongest = candidates.first.prominence;
  final scoreUnit = math.max(noise, 0.005 * range);

  final blocked = List<bool>.filled(n, false);
  final peaks = <Peak>[];
  for (final candidate in candidates) {
    if (peaks.length >= maxPeaks) break;
    if (candidate.prominence < minRelativeProminence * strongest) break;
    if (blocked[candidate.apex]) continue;

    final level = smoothed[candidate.apex] - candidate.prominence / 2;
    var start = candidate.apex;
    while (start > 0 && smoothed[start - 1] >= level && !blocked[start - 1]) {
      start--;
    }
    var end = candidate.apex;
    while (end < n - 1 && smoothed[end + 1] >= level && !blocked[end + 1]) {
      end++;
    }
    for (var i = start; i <= end; i++) {
      blocked[i] = true;
    }

    // smoothing flattens narrow peaks: report the real top next to the apex
    final reach = smoothing ~/ 2;
    var apex = candidate.apex;
    for (var i = math.max(0, candidate.apex - reach);
        i <= math.min(n - 1, candidate.apex + reach);
        i++) {
      if (values[i] > values[apex]) apex = i;
    }

    peaks.add(Peak(
      apexIndex: apex,
      startIndex: start,
      endIndex: end,
      height: values[apex],
      baseline: candidate.baseline,
      prominence: values[apex] - candidate.baseline,
      score: candidate.prominence / scoreUnit,
    ));
  }
  peaks.sort((a, b) => a.apexIndex.compareTo(b.apexIndex));
  return peaks;
}

List<double> _movingAverage(List<double> values, int window) {
  if (window <= 1) return List.of(values);
  final half = window ~/ 2;
  return [
    for (var i = 0; i < values.length; i++)
      () {
        final from = math.max(0, i - half);
        final to = math.min(values.length - 1, i + half);
        var sum = 0.0;
        for (var j = from; j <= to; j++) {
          sum += values[j];
        }
        return sum / (to - from + 1);
      }(),
  ];
}

double _median(List<double> values) {
  final sorted = List.of(values)..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
}
