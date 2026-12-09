import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:geneweb/analysis/analysis_result.dart';

/// Holds the result of series distribution
class Distribution {
  /// The minimum position to include in the distribution
  final int min;

  /// The maximum position to include in the distribution
  final int max;

  /// The bucket size to use for the distribution
  final int bucketSize;

  /// The marker to which data is aligned (usually ATG or TSS)
  final String? alignMarker;

  /// The name of the series
  final String name;

  /// The color of the series
  final Color? color;

  Map<int, int>? _counts;

  late int _totalCount;

  /// Total count of motifs
  int get totalCount => _totalCount;

  /// The count the motif percentages are relative to (normally [totalCount]).
  /// Variant series use the total of their parent series, so that the
  /// percentages of all variants add up to the parent curve.
  late int _percentBase;

  Map<int, Set<String>>? _genes;

  late int _totalGenesCount;

  /// Total count of genes
  int get totalGenesCount => _totalGenesCount;

  late int _totalGenesWithMotifCount;

  /// Total count of genes with motif
  int get totalGenesWithMotifCount => _totalGenesWithMotifCount;

  Distribution({
    required this.min,
    required this.max,
    required this.bucketSize,
    this.alignMarker,
    required this.name,
    required this.color,
  });

  /// Number of buckets covering the interval <[min]; [max]>. The last bucket
  /// may be shorter when the interval is not a multiple of [bucketSize].
  int get _bucketCount => ((max - min) / bucketSize).ceil();

  /// Position of the [result] relative to [alignMarker] (or to the sequence
  /// start), `null` when the gene has no such marker. The first nucleotide of
  /// the marker (e.g. the A of the ATG) is at position 0.
  num? relativePosition(AnalysisResult result) {
    final offset = result.gene.alignOffset(alignMarker);
    if (offset == null) return null;
    return result.position - offset;
  }

  /// Whether the [result] lies in the analysed interval <[min]; [max]> (both
  /// ends included).
  bool contains(AnalysisResult result) {
    final position = relativePosition(result);
    return position != null && position >= min && position <= max;
  }

  /// Returns the distribution as a list of [DistributionDataPoint]
  List<DistributionDataPoint>? get dataPoints {
    if (_counts == null || _genes == null) return null;
    return [
      for (var i = 0; i < _bucketCount; i++)
        DistributionDataPoint(
          min: min + i * bucketSize,
          max: math.min(min + (i + 1) * bucketSize, max),
          // the interval includes its maximum, so the last bucket does too
          closedEnd: i == _bucketCount - 1,
          count: _counts![i] ?? 0,
          percent: _percentBase == 0 ? 0.0 : (_counts![i] ?? 0) / _percentBase,
          genes: _genes![i] ?? {},
          genesPercent: _totalGenesCount == 0
              ? 0.0
              : (_genes![i]?.length ?? 0) / _totalGenesCount,
        ),
    ];
  }

  /// Calculates the distribution from the list of [results].
  ///
  /// Only results inside the analysed interval are counted, so the totals
  /// (motifs, genes with motif) and the percentages describe exactly the
  /// interval the user asked for.
  ///
  /// [percentBase] overrides what the motif percentages are relative to (by
  /// default the number of motifs in this distribution).
  void run(List<AnalysisResult> allResults, int totalGenesCount,
      {int? percentBase}) {
    final results = allResults.where(contains).toList();
    Map<int, int> counts = {};
    Map<int, Set<String>> geneCounts = {};
    for (final result in results) {
      final position = relativePosition(result)!;
      // a match exactly at [max] belongs to the last bucket
      final intervalIndex =
          math.min((position - min) ~/ bucketSize, _bucketCount - 1);
      counts[intervalIndex] = (counts[intervalIndex] ?? 0) + 1;
      if (geneCounts[intervalIndex] == null) {
        geneCounts[intervalIndex] = {};
      }
      geneCounts[intervalIndex]!.add(result.gene.geneId);
    }
    _counts = counts;
    _genes = {
      for (final key in geneCounts.keys) key: geneCounts[key]!,
    };
    _totalCount = results.length;
    _percentBase = percentBase ?? results.length;
    _totalGenesCount = totalGenesCount;
    _totalGenesWithMotifCount = results.map((result) => result.gene.geneId).toSet().length;
  }
}

/// Holds a datapoint of the distribution
class DistributionDataPoint {
  /// The minimum position of the interval (inclusive)
  final int min;

  /// The maximum position of the interval (exclusive, except for the last
  /// bucket of the distribution - see [closedEnd])
  final int max;

  /// Whether [max] belongs to the bucket (true for the last bucket only)
  final bool closedEnd;

  /// The number of matches in the interval
  final int count;

  /// The percentage of matches in the interval
  final double percent;

  /// The genes with the motif in the interval
  final Set<String> genes;

  /// The percentage of genes with the motif in the interval
  final double genesPercent;
  DistributionDataPoint(
      {required this.min,
      required this.max,
      this.closedEnd = false,
      required this.count,
      required this.percent,
      required this.genes,
      required this.genesPercent});

  int get genesCount => genes.length;

  String get label {
    return '<$min; $max${closedEnd ? '>' : ')'}';
  }
}
