import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geneweb/analysis/analysis_series.dart';
import 'package:geneweb/analysis/detail_analysis.dart';
import 'package:geneweb/analysis/distribution.dart';

/// Everything the detailed analysis of one series produced.
class AnalysisDetails {
  final List<Peak> peaks;
  final Histogram motifsPerGene;
  final DistanceAnalysis distances;

  const AnalysisDetails(this.peaks, this.motifsPerGene, this.distances);
}

/// Runs the detailed analysis (isolate friendly: one argument, plain result).
AnalysisDetails runDetailAnalysis(AnalysisSeries series) {
  final distribution = series.distribution!;
  final results = series.result!;
  final points = distribution.dataPoints ?? const [];
  return AnalysisDetails(
    detectPeaks([for (final p in points) p.genesPercent * 100]),
    motifsPerGeneHistogram(results, distribution.totalGenesCount),
    motifDistances(results,
        binSize: distribution.bucketSize,
        maxDistance: distribution.max - distribution.min),
  );
}

/// Collapsible "Detailed analysis" of a series: peaks of the curve, number of
/// motifs per gene and distances between motifs.
///
/// Nothing is calculated until the panel is opened for the first time.
class AnalysisDetailsPanel extends StatefulWidget {
  const AnalysisDetailsPanel({super.key, required this.analysis});

  final AnalysisSeries analysis;

  @override
  State<AnalysisDetailsPanel> createState() => _AnalysisDetailsPanelState();
}

class _AnalysisDetailsPanelState extends State<AnalysisDetailsPanel> {
  Future<AnalysisDetails>? _details;

  void _handleExpansionChanged(bool expanded) {
    if (expanded && _details == null) {
      setState(() => _details = compute(runDetailAnalysis, widget.analysis));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      title: const Text('Detailed analysis'),
      subtitle: const Text(
          'Peaks of the curve, motifs per gene, distances between motifs'),
      onExpansionChanged: _handleExpansionChanged,
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        FutureBuilder<AnalysisDetails>(
          future: _details,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text('Unable to calculate: ${snapshot.error}',
                  style: TextStyle(color: Theme.of(context).colorScheme.error));
            }
            if (!snapshot.hasData) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              );
            }
            return _DetailsContent(
                analysis: widget.analysis, details: snapshot.data!);
          },
        ),
      ],
    );
  }
}

class _DetailsContent extends StatelessWidget {
  const _DetailsContent({required this.analysis, required this.details});

  final AnalysisSeries analysis;
  final AnalysisDetails details;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final distribution = analysis.distribution!;
    final points = distribution.dataPoints ?? const <DistributionDataPoint>[];
    final color = analysis.color;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Peaks', style: textTheme.titleSmall),
        Text(
            'Local maxima of the share of genes with the motif per bucket that clearly '
            'stand out of their surroundings. A rule of thumb, not a statistical test.',
            style: textTheme.bodySmall),
        const SizedBox(height: 4),
        if (details.peaks.isEmpty)
          const Text('No clear peak - the curve is flat or noisy.')
        else
          for (final peak in details.peaks)
            _PeakTile(peak: peak, points: points, distribution: distribution),
        const SizedBox(height: 16),
        Text('Motifs per gene', style: textTheme.titleSmall),
        Text('Number of genes (y) with the given number of motifs (x).',
            style: textTheme.bodySmall),
        const SizedBox(height: 4),
        _BarHistogram(histogram: details.motifsPerGene, color: color),
        const SizedBox(height: 16),
        Text('Distance between neighbouring motifs',
            style: textTheme.titleSmall),
        Text(
            details.distances.pairs == 0
                ? 'No gene has more than one motif.'
                : '${details.distances.pairs} distances within genes, median '
                    '${details.distances.median!.round()} bp (x: distance, y: number of pairs).',
            style: textTheme.bodySmall),
        const SizedBox(height: 4),
        if (details.distances.pairs > 0)
          _BarHistogram(histogram: details.distances.histogram, color: color),
      ],
    );
  }
}

class _PeakTile extends StatelessWidget {
  const _PeakTile(
      {required this.peak, required this.points, required this.distribution});

  final Peak peak;
  final List<DistributionDataPoint> points;
  final Distribution distribution;

  @override
  Widget build(BuildContext context) {
    final apex = points[peak.apexIndex];
    final start = points[peak.startIndex];
    final end = points[peak.endIndex];
    final marker = distribution.alignMarker?.toUpperCase() ?? 'sequence start';
    final fold = peak.foldOverBaseline;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.show_chart, size: 20),
      title: Text('Peak at ${apex.label} bp from $marker'),
      subtitle: Text(
          'reaches ${peak.height.toStringAsFixed(1)}% of genes, '
          '${peak.prominence.toStringAsFixed(1)} points above its surroundings'
          '${fold == null ? '' : ' (×${fold.toStringAsFixed(1)})'}; '
          'wider than half its height over <${start.min}; ${end.max}${end.closedEnd ? '>' : ')'}'),
    );
  }
}

/// A small bar chart of a [Histogram].
class _BarHistogram extends StatelessWidget {
  const _BarHistogram({required this.histogram, required this.color});

  final Histogram histogram;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final maxCount = histogram.maxCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 110,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < histogram.counts.length; i++)
                Expanded(
                  child: Tooltip(
                    message: '${histogram.labels[i]}: ${histogram.counts[i]}',
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionallySizedBox(
                        heightFactor: maxCount == 0
                            ? 0
                            : (histogram.counts[i] / maxCount).clamp(0.0, 1.0),
                        widthFactor: 0.9,
                        child: ColoredBox(color: color),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(histogram.labels.first, style: textTheme.labelSmall),
            Text('max $maxCount', style: textTheme.labelSmall),
            Text(histogram.labels.last, style: textTheme.labelSmall),
          ],
        ),
      ],
    );
  }
}
