import 'package:flutter/material.dart';
import 'package:geneweb/analysis/analysis_result.dart';
import 'package:geneweb/analysis/distribution.dart';
import 'package:geneweb/analysis/motif_spacing.dart' show sameGeneSet;
import 'package:geneweb/models/motif.dart';
import 'package:geneweb/genes/gene.dart';
import 'package:geneweb/genes/gene_list.dart';

/// One series in the analysis
class AnalysisSeries {
  /// The [GeneList] analysis was run on
  final GeneList geneList;

  /// The genes that were actually searched: the genes of [geneList] that
  /// were allowed (match-all mode) and that can be placed relative to the
  /// marker. This is what the gene percentages are relative to.
  final List<Gene> analysedGenes;

  /// The name of the series
  final String name;

  /// The [Motif] that was searched
  final Motif motif;

  /// The color of the series
  final Color color;

  /// The stroke width of the series
  final int stroke;

  /// Whether the series is visible
  final bool visible;

  /// When `true`, analysis will filter overlapping matches
  final bool noOverlaps;

  /// The results of the analysis (i.e. the motifs found in the genes)
  final List<AnalysisResult>? result;

  /// The distribution of the analysis
  final Distribution? distribution;

  /// The stage (or `GeneModel.kAllStages`) the series was calculated for
  final String? stageKey;

  /// Position of the stage among the selected stages (used to shade the
  /// stages of one motif when coloring by motif)
  final int stageIndex;

  /// How much the base color was lightened for this percentile (0 - 1)
  final double tint;

  /// Name of the series this one is a variant of (see [variantSeries]),
  /// `null` for regular series
  final String? variantOf;

  /// The motif variant (e.g. `TGGGCC`) a variant series shows
  final String? variantPattern;

  /// Whether this series shows one variant of another series
  bool get isVariant => variantOf != null;

  AnalysisSeries._({
    required this.geneList,
    required this.analysedGenes,
    required this.noOverlaps,
    required this.motif,
    required this.name,
    required this.color,
    required this.stroke,
    this.visible = true,
    required this.result,
    required this.distribution,
    this.stageKey,
    this.stageIndex = 0,
    this.tint = 0,
    this.variantOf,
    this.variantPattern,
  });

  AnalysisSeries copyWith({
    Color? color,
    int? stroke,
    bool? visible,
    String? stageKey,
    int? stageIndex,
    double? tint,
  }) {
    return AnalysisSeries._(
      geneList: geneList,
      analysedGenes: analysedGenes,
      noOverlaps: noOverlaps,
      name: name,
      motif: motif,
      color: color ?? this.color,
      stroke: stroke ?? this.stroke,
      visible: visible ?? this.visible,
      result: result,
      distribution: distribution,
      stageKey: stageKey ?? this.stageKey,
      stageIndex: stageIndex ?? this.stageIndex,
      tint: tint ?? this.tint,
      variantOf: variantOf,
      variantPattern: variantPattern,
    );
  }

  /// A series that shows only the matches of one motif variant of this series.
  ///
  /// It is derived from [result], so the genes are not searched again and
  /// the counts always agree with the parent series. Percentages of motifs
  /// are relative to the parent series, so that the variants add up to the
  /// parent curve.
  AnalysisSeries variantSeries(String pattern, {required Color color}) {
    final regExp = Motif.toRegExp(pattern, true);
    final subset =
        result!.where((r) => regExp.hasMatch(r.matchedSequence)).toList();
    final variantName = '$name › $pattern';
    final parent = distribution!;
    final variantDistribution = Distribution(
      min: parent.min,
      max: parent.max,
      bucketSize: parent.bucketSize,
      alignMarker: parent.alignMarker,
      name: variantName,
      color: color,
    )..run(subset, parent.totalGenesCount, percentBase: result!.length);

    return AnalysisSeries._(
      geneList: geneList,
      analysedGenes: analysedGenes,
      noOverlaps: noOverlaps,
      motif: motif,
      name: variantName,
      color: color,
      stroke: stroke,
      result: subset,
      distribution: variantDistribution,
      stageKey: stageKey,
      stageIndex: stageIndex,
      variantOf: name,
      variantPattern: pattern,
    );
  }

  /// Runs the analysis on the given [geneList]
  factory AnalysisSeries.run(
      {
      /// The [GeneList] to run the analysis on
      required GeneList geneList,

      /// When `true`, analysis will filter overlapping matches
      noOverlaps = true,

      /// The minimum position to include in the distribution
      required int min,

      /// The maximum position to include in the distribution
      required int max,

      /// The bucket size to use for the distribution
      required int bucketSize,

      /// The [Motif] to search for
      required Motif motif,

      /// The name of the series
      required String name,

      /// The color of the series
      required Color color,

      /// What alignment market to use (normally ATG or TSS)
      String? alignMarker,

      /// The stroke width of the series
      int? stroke,

      /// Whether the series is visible
      bool visible = true,

      /// Whitelist of genes to include (not provided => use all)
      Set<String>? allowedGeneIds}) {
    /// find the matches
    List<AnalysisResult> results = [];
    Iterable<Gene> candidates = switch (allowedGeneIds) {
      null => geneList.genes,
      _ => geneList.genes.where((g) => allowedGeneIds.contains(g.geneId))
    };
    // genes without the marker cannot be placed in the interval, so they take
    // no part in the analysis (and not in the denominator of the percentages)
    final analysedGenes = [
      for (final gene in candidates)
        if (alignMarker == null || gene.alignOffset(alignMarker) != null) gene,
    ];
    final definitions = {
      ...motif.regExp,
      ...motif.reverseComplementRegExp,
    };

    for (var gene in analysedGenes) {
      results.addAll(_findMatches(gene, motif, definitions, noOverlaps));
    }

    /// calculate the distribution
    final distribution = Distribution(
      min: min,
      max: max,
      bucketSize: bucketSize,
      alignMarker: alignMarker,
      name: name,
      color: color,
    );

    /// keep only the matches inside the analysed interval, so that counts,
    /// drill-down and exports all describe the same interval
    results = results.where(distribution.contains).toList();
    distribution.run(results, analysedGenes.length);

    return AnalysisSeries._(
      geneList: geneList,
      analysedGenes: analysedGenes,
      noOverlaps: noOverlaps,
      motif: motif,
      name: name,
      color: color,
      stroke: stroke ?? 4,
      result: results,
      distribution: distribution,
    );
  }

  /// The series of OTHER motifs whose matches can be put next to the matches of
  /// this series (distances between motifs): the same stage, the same analysed
  /// interval and exactly the same genes - otherwise the matches would not be
  /// in the same sequences.
  ///
  /// At most one series per motif (series that differ only in the percentile
  /// of a stage may share their genes), variant curves are left out. The
  /// genes are compared, which takes a moment: call it once, not while
  /// building widgets.
  List<AnalysisSeries> comparablePartners(Iterable<AnalysisSeries> all) {
    final mine = distribution;
    if (mine == null) return const [];
    final motifs = <String>{motif.id};
    final partners = <AnalysisSeries>[];
    for (final other in all) {
      final theirs = other.distribution;
      if (theirs == null ||
          other.result == null ||
          other.name == name ||
          other.isVariant ||
          other.stageKey != stageKey ||
          theirs.min != mine.min ||
          theirs.max != mine.max ||
          theirs.alignMarker != mine.alignMarker ||
          motifs.contains(other.motif.id)) {
        continue;
      }
      if (!sameGeneSet(analysedGenes, other.analysedGenes)) continue;
      motifs.add(other.motif.id);
      partners.add(other);
    }
    return partners;
  }

  /// Get [result] as a map of geneId to list of [AnalysisResult] instead of a List.
  Map<String, List<AnalysisResult>> get resultsMap {
    Map<String, List<AnalysisResult>> map = {};
    for (final item in result!) {
      if (!map.containsKey(item.gene.geneId)) {
        map[item.gene.geneId] = [];
      }
      map[item.gene.geneId]!.add(item);
    }
    return map;
  }

  static List<AnalysisResult> _findMatches(Gene gene, Motif motif,
      Map<String, RegExp> definitions, bool noOverlaps) {
    List<AnalysisResult> result = [];
    for (final definition in definitions.keys) {
      final regexp = definitions[definition]!;
      final matches = regexp.allMatches(gene.data).map((match) {
        final midMatchDelta = (match.group(0)!.length / 2).floor();
        return AnalysisResult(
          gene: gene,
          motif: motif,
          rawPosition: match.start,
          position: match.start + midMatchDelta,
          match: definition,
          matchedSequence: match.group(0)!,
        );
      }).toList();
      result.addAll(matches);
    }
    return noOverlaps ? filterOverlappingMatches(result) : result;
  }

  /// Filter out matches that overlap each other.
  ///
  /// Matches are taken from the left; a match is dropped when it starts
  /// inside a match that was kept before (the first of overlapping matches
  /// wins). The list is sorted by position first, so one pass is enough:
  /// a match is overlapped exactly when it starts before the furthest end of
  /// the kept matches. (An earlier version compared every match with the whole
  /// list, which took quadratic time - minutes for a short motif in a gene with
  /// a long 5'UTR - and gave the same result.)
  static List<AnalysisResult> filterOverlappingMatches(
      List<AnalysisResult> list) {
    list.sort(
      (a, b) => a.rawPosition.compareTo(b.rawPosition),
    );

    final List<AnalysisResult> includedResults = [];
    // the first position that is not covered by a kept match
    num freeFrom = double.negativeInfinity;

    for (final result in list) {
      if (result.rawPosition < freeFrom) continue;
      includedResults.add(result);
      final end = result.rawPosition + result.match.length;
      if (end > freeFrom) freeFrom = end;
    }
    return includedResults;
  }

  /// Get a list of patterns that can be used drill down on the analysis
  List<DrillDownResult> drillDown(String? pattern) {
    final List<AnalysisResult> filteredResult;
    if (pattern == null) {
      filteredResult = result!;
    } else {
      final regExp = Motif.toRegExp(pattern, true);
      filteredResult =
          result!.where((e) => regExp.hasMatch(e.matchedSequence)).toList();
    }
    List<String> testPatterns;
    if (pattern != null) {
      testPatterns = [
        for (int i = 0; i < pattern.length; i++)
          for (final code in Motif.drillDownCodes(pattern[i]))
            '${pattern.substring(0, i)}$code${pattern.substring(i + 1)}',
      ];
    } else {
      testPatterns = [
        ...motif.definitions,
        ...motif.reverseDefinitions,
      ];
    }
    Map<String, int> counts = {};
    for (final testPattern in testPatterns) {
      // compiled once per pattern, not once per result
      final regExp = Motif.toRegExp(testPattern, true);
      counts[testPattern] = filteredResult
          .where((e) => regExp.hasMatch(e.matchedSequence))
          .length;
    }
    final List<DrillDownResult> drillDownResults = [
      for (final testPattern in counts.keys)
        DrillDownResult(
          testPattern,
          counts[testPattern]!,
          filteredResult.isEmpty
              ? null
              : counts[testPattern]! / filteredResult.length,
          result!.isEmpty ? null : counts[testPattern]! / result!.length,
        ),
    ];
    drillDownResults.sort((a, b) => b.count.compareTo(a.count));
    return drillDownResults;
  }

  /// Every concrete sequence that matched, with the number of matches.
  ///
  /// Unlike [drillDown] this does not stop at the (possibly degenerate)
  /// definitions of the motif: a motif such as `TGGGCY` is resolved to the
  /// variants that really occur (`TGGGCT`, `TGGGCC`, and `AGCCCA`, `GGCCCA`
  /// from the reverse complement). Variants without any match are not listed.
  List<DrillDownResult> observedVariants() {
    final all = result!;
    final counts = <String, int>{};
    for (final r in all) {
      counts.update(r.matchedSequence.toUpperCase(), (c) => c + 1,
          ifAbsent: () => 1);
    }
    final variants = [
      for (final entry in counts.entries)
        DrillDownResult(
          entry.key,
          entry.value,
          entry.value / all.length,
          entry.value / all.length,
        ),
    ];
    variants.sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      return byCount != 0 ? byCount : a.pattern.compareTo(b.pattern);
    });
    return variants;
  }
}

/// The result of a drill down
class DrillDownResult {
  final String pattern;
  final int count;
  final double? share;
  final double? shareOfAll;

  DrillDownResult(this.pattern, this.count, this.share, this.shareOfAll);
}
