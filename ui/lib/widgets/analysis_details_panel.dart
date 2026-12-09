import 'package:flutter/material.dart';
import 'package:geneweb/analysis/analysis_series.dart';
import 'package:geneweb/analysis/detail_analysis.dart';
import 'package:geneweb/analysis/distribution.dart';
import 'package:geneweb/analysis/motif_spacing.dart';
import 'package:geneweb/models/motif.dart';
import 'package:geneweb/widgets/motif_spacing_view.dart';

/// Runs the detailed analysis of one series and tells about its progress.
///
/// The calculation works in short slices (see `analyseDetails`), so the page
/// stays usable and the progress can be shown.
class _DetailsController extends ChangeNotifier {
  _DetailsController(this.series, this.partners);

  final AnalysisSeries series;

  /// Series of other motifs on the same genes - the distances between motifs
  /// are measured against them (see `AnalysisSeries.comparablePartners`)
  final List<AnalysisSeries> partners;

  /// 0 - 1
  double progress = 0;

  /// What is being calculated now
  String step = 'Starting';

  DetailAnalysis? details;
  SpacingAnalysis? spacing;
  Object? error;
  bool _cancelled = false;

  bool get running => (details == null || spacing == null) && error == null;

  Future<void> start() async {
    final distribution = series.distribution!;
    try {
      final points = distribution.dataPoints ?? const <DistributionDataPoint>[];
      final result = await analyseDetails(
        results: series.result!,
        totalGenes: distribution.totalGenesCount,
        curve: [for (final p in points) p.genesPercent * 100],
        binSize: distribution.bucketSize,
        maxDistance: distribution.max - distribution.min,
        onProgress: (value, description) {
          if (_cancelled) return;
          progress = 0.4 * value;
          step = description;
          notifyListeners();
        },
        isCancelled: () => _cancelled,
      );
      if (_cancelled) return;

      // distances between motifs: this series against itself and the others
      SpacingSeries spacingSeries(AnalysisSeries s) => SpacingSeries(
            key: s.name,
            label: s.isVariant ? s.variantPattern! : s.motif.name,
            results: s.result!,
          );
      final self = spacingSeries(series);
      final spaced = await analyseSpacing(
        reference: self,
        targets: [self, for (final partner in partners) spacingSeries(partner)],
        min: distribution.min,
        max: distribution.max,
        alignMarker: distribution.alignMarker,
        onProgress: (value, description) {
          if (_cancelled) return;
          progress = 0.4 + 0.6 * value;
          step = description;
          notifyListeners();
        },
        isCancelled: () => _cancelled,
      );
      if (_cancelled) return;
      details = result;
      spacing = spaced;
    } catch (e) {
      if (_cancelled) return;
      error = e;
    }
    notifyListeners();
  }

  void cancel() => _cancelled = true;

  @override
  void dispose() {
    cancel();
    super.dispose();
  }
}

/// Entry of the "Detailed analysis" of a series: peaks of the curve, number
/// of motifs per gene and distances between motifs (also to the other motifs
/// of the analysis, when there are any).
///
/// Nothing is calculated until it is opened for the first time; the result
/// opens in a wide dialog.
class AnalysisDetailsPanel extends StatefulWidget {
  const AnalysisDetailsPanel({
    super.key,
    required this.analysis,
    this.allSeries = const [],
    this.motifColor,
  });

  final AnalysisSeries analysis;

  /// All series of the analysis: the other motifs the distances are measured to
  final List<AnalysisSeries> allSeries;

  /// Color of a motif (to tell the motifs apart in the plots)
  final Color Function(Motif motif)? motifColor;

  @override
  State<AnalysisDetailsPanel> createState() => _AnalysisDetailsPanelState();
}

class _AnalysisDetailsPanelState extends State<AnalysisDetailsPanel> {
  _DetailsController? _controller;

  /// The matches the result was calculated from (by identity): changing a color
  /// or hiding a series keeps them, running the analysis again replaces them
  List<Object?> _signature = const [];

  List<Object?> _signatureNow() => [
        widget.analysis.result,
        for (final series in widget.allSeries) series.result,
      ];

  @override
  void didUpdateWidget(AnalysisDetailsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controller = _controller;
    if (controller == null) return;
    final now = _signatureNow();
    var same = now.length == _signature.length;
    for (var i = 0; same && i < now.length; i++) {
      same = identical(now[i], _signature[i]);
    }
    if (!same) {
      // the series changed: the result is out of date, calculate it again
      controller.cancel();
      _controller = null;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _open() {
    var controller = _controller;
    if (controller == null) {
      controller = _DetailsController(widget.analysis,
          widget.analysis.comparablePartners(widget.allSeries))
        ..start();
      _controller = controller;
      _signature = _signatureNow();
    }
    final opened = controller;
    showDialog<void>(
      context: context,
      builder: (context) => _DetailsDialog(
        controller: opened,
        analysis: widget.analysis,
        motifColor: widget.motifColor,
      ),
    );
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return ListTile(
      leading: const Icon(Icons.insights),
      title: const Text('Detailed analysis'),
      subtitle: controller == null
          ? const Text('Peaks, motifs per gene, distances between motifs')
          : ListenableBuilder(
              listenable: controller,
              builder: (context, _) => Text(controller.running
                  ? 'Calculating… ${(controller.progress * 100).round()} %'
                  : 'Ready - click to open'),
            ),
      trailing: controller == null
          ? const Icon(Icons.open_in_new)
          : ListenableBuilder(
              listenable: controller,
              builder: (context, _) => controller.running
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          value: controller.progress, strokeWidth: 3))
                  : const Icon(Icons.open_in_new),
            ),
      onTap: _open,
    );
  }
}

class _DetailsDialog extends StatelessWidget {
  const _DetailsDialog(
      {required this.controller, required this.analysis, this.motifColor});

  final _DetailsController controller;
  final AnalysisSeries analysis;
  final Color Function(Motif motif)? motifColor;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1000, maxHeight: 760),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Detailed analysis', style: textTheme.titleLarge),
                        Text(analysis.name, style: textTheme.bodySmall),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const Divider(),
              Expanded(
                child: ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) {
                    if (controller.error != null) {
                      return Text('Unable to calculate: ${controller.error}',
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error));
                    }
                    final details = controller.details;
                    final spacing = controller.spacing;
                    if (details == null || spacing == null) {
                      return _Progress(controller: controller, analysis: analysis);
                    }
                    return SingleChildScrollView(
                      padding: const EdgeInsets.only(right: 8),
                      child: _DetailsContent(
                        analysis: analysis,
                        details: details,
                        spacing: spacing,
                        // lines are told apart by motif, not by stage
                        colors: {
                          for (final series in [analysis, ...controller.partners])
                            series.name:
                                motifColor?.call(series.motif) ?? series.color,
                        },
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Progress bar with the percentage and the current step.
class _Progress extends StatelessWidget {
  const _Progress({required this.controller, required this.analysis});

  final _DetailsController controller;
  final AnalysisSeries analysis;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final percent = (controller.progress * 100).round();
    return Center(
      child: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$percent %', style: textTheme.displaySmall),
            const SizedBox(height: 12),
            LinearProgressIndicator(value: controller.progress, minHeight: 10),
            const SizedBox(height: 12),
            Text('${controller.step}…', style: textTheme.titleSmall),
            const SizedBox(height: 4),
            Text('${analysis.result?.length ?? 0} matches to process',
                style: textTheme.bodySmall),
            const SizedBox(height: 16),
            Text(
                'You can close this window. The calculation goes on and the result is ready when you open it again.',
                textAlign: TextAlign.center,
                style: textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _DetailsContent extends StatelessWidget {
  const _DetailsContent({
    required this.analysis,
    required this.details,
    required this.spacing,
    required this.colors,
  });

  final AnalysisSeries analysis;
  final DetailAnalysis details;
  final SpacingAnalysis spacing;
  final Map<String, Color> colors;

  @override
  Widget build(BuildContext context) {
    final distribution = analysis.distribution!;
    final points = distribution.dataPoints ?? const <DistributionDataPoint>[];
    final median = details.distances.median;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            _Stat('Matches', '${distribution.totalCount}'),
            _Stat('Genes with the motif',
                '${distribution.totalGenesWithMotifCount} of ${distribution.totalGenesCount}'),
            _Stat('Median distance between neighbouring motifs',
                median == null ? '-' : '${median.round()} bp'),
            _Stat('Peaks found', '${details.peaks.length}'),
          ],
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'Peaks',
          help:
              'Places where the share of genes with the motif clearly stands out of its '
              'surroundings. A rule of thumb to spot the peak around the TSS or ATG, not a statistical test.',
          child: details.peaks.isEmpty
              ? const Text('No clear peak - the curve is flat or noisy.')
              : _PeaksTable(
                  peaks: details.peaks,
                  points: points,
                  marker:
                      distribution.alignMarker?.toUpperCase() ?? 'sequence start'),
        ),
        _Section(
          title: 'Motifs per gene',
          help:
              'How many genes (height of the bar) have the given number of motifs (x axis).',
          child: _BarHistogram(
              histogram: details.motifsPerGene,
              color: analysis.color,
              xTitle: 'motifs in a gene',
              yTitle: 'genes'),
        ),
        _Section(
          title: 'Distance between motifs',
          help: 'For every ${spacing.referenceLabel} match: where do the matches of the '
              'motifs below lie in the same gene, measured from the middle of one match to '
              'the middle of the other? Positive distances are further along the sequence'
              '${distribution.alignMarker == null ? '' : ', towards the ${distribution.alignMarker!.toUpperCase()}'}. '
              'A peak means a preferred spacing. Dashed lines show what to expect if those '
              'matches were spread evenly over the same genes - a rough baseline, not a '
              'statistical test.',
          child: MotifSpacingSection(
              key: ObjectKey(spacing), spacing: spacing, colors: colors),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: textTheme.titleMedium),
          Text(label, style: textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(
      {required this.title, required this.help, required this.child});

  final String title;
  final String help;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(help, style: textTheme.bodySmall),
              const SizedBox(height: 12),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class _PeaksTable extends StatelessWidget {
  const _PeaksTable(
      {required this.peaks, required this.points, required this.marker});

  final List<Peak> peaks;
  final List<DistributionDataPoint> points;
  final String marker;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 44,
        dataRowMinHeight: 40,
        dataRowMaxHeight: 48,
        columnSpacing: 28,
        columns: [
          DataColumn(label: Text('Position [bp from $marker]')),
          const DataColumn(label: Text('Height [% of genes]'), numeric: true),
          const DataColumn(label: Text('Surroundings [%]'), numeric: true),
          const DataColumn(label: Text('Above surroundings'), numeric: true),
          const DataColumn(label: Text('Fold'), numeric: true),
          const DataColumn(label: Text('Width at half height')),
        ],
        rows: [
          for (final peak in peaks)
            DataRow(cells: [
              DataCell(Text(points[peak.apexIndex].label)),
              DataCell(Text(peak.height.toStringAsFixed(1))),
              DataCell(Text(peak.baseline.toStringAsFixed(1))),
              DataCell(Text('+${peak.prominence.toStringAsFixed(1)}')),
              DataCell(Text(peak.foldOverBaseline == null
                  ? '-'
                  : '×${peak.foldOverBaseline!.toStringAsFixed(1)}')),
              DataCell(Text(
                  '<${points[peak.startIndex].min}; ${points[peak.endIndex].max}'
                  '${points[peak.endIndex].closedEnd ? '>' : ')'}')),
            ]),
        ],
      ),
    );
  }
}

/// A bar chart of a [Histogram] with axis titles. With few bars every bar is
/// labelled and shows its value; with many only the first, middle and last
/// label are written (hover a bar to see its exact value).
class _BarHistogram extends StatelessWidget {
  const _BarHistogram({
    required this.histogram,
    required this.color,
    required this.xTitle,
    required this.yTitle,
  });

  final Histogram histogram;
  final Color color;
  final String xTitle;
  final String yTitle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final counts = histogram.counts;
    final maxCount = histogram.maxCount;
    final few = counts.length <= 14;
    const chartHeight = 190.0;
    const valueRow = 16.0;
    final labels = histogram.labels;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$yTitle (max $maxCount)', style: textTheme.labelSmall),
        const SizedBox(height: 4),
        SizedBox(
          height: chartHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < counts.length; i++)
                Expanded(
                  child: Tooltip(
                    message: '${labels[i]}: ${counts[i]}',
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: few ? 4 : 0.5),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (few)
                            SizedBox(
                              height: valueRow,
                              child: Text('${counts[i]}',
                                  style: textTheme.labelSmall),
                            ),
                          SizedBox(
                            height: maxCount == 0
                                ? 0
                                : (chartHeight - (few ? valueRow : 0)) *
                                    counts[i] /
                                    maxCount,
                            child: SizedBox.expand(child: ColoredBox(color: color)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        const SizedBox(height: 4),
        if (few)
          Row(
            children: [
              for (final label in labels)
                Expanded(
                  child: Text(label,
                      textAlign: TextAlign.center,
                      style: textTheme.labelSmall),
                ),
            ],
          )
        else
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(labels.first, style: textTheme.labelSmall),
              Text(labels[labels.length ~/ 2], style: textTheme.labelSmall),
              Text(labels.last, style: textTheme.labelSmall),
            ],
          ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.center,
          child: Text(xTitle, style: textTheme.labelMedium),
        ),
      ],
    );
  }
}
