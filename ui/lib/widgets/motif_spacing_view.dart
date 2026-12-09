import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:geneweb/analysis/motif_spacing.dart';

/// Distances between motifs (see `motif_spacing.dart`) as a curve with one line
/// per motif, or as a heatmap with one row per match of the reference motif.
///
/// Bin size and window can be changed without calculating anything again.
class MotifSpacingSection extends StatefulWidget {
  const MotifSpacingSection({
    super.key,
    required this.spacing,
    required this.colors,
  });

  final SpacingAnalysis spacing;

  /// Color of every series, by series key
  final Map<String, Color> colors;

  @override
  State<MotifSpacingSection> createState() => _MotifSpacingSectionState();
}

enum _SpacingView { curve, heatmap }

const _binOptions = [1, 2, 5, 10, 20, 50];

/// Bin sizes that leave at least 4 bins per side
List<int> _binChoices(int window) {
  final choices = [
    for (final size in _binOptions)
      if (size * 4 <= window) size,
  ];
  return choices.isEmpty ? const [1] : choices;
}

/// About 50 bins on each side
int _defaultBin(int window) {
  var best = 1;
  for (final size in _binOptions) {
    if (size * 50 <= window) best = size;
  }
  return best;
}

List<int> _windowChoices(int max) => {
  for (final window in const [50, 100, 200, 500, 1000, 2000])
    if (window < max) window,
  max,
}.toList()..sort();

class _MotifSpacingSectionState extends State<MotifSpacingSection> {
  late final Set<String> _enabled = {
    for (final profile in widget.spacing.profiles) profile.key,
  };
  _SpacingView _view = _SpacingView.curve;

  /// A profile of one motif against itself is symmetric - show the distance only
  late bool _absolute =
      widget.spacing.profiles.length == 1 &&
      widget.spacing.profiles.single.isSelf;
  bool _enrichment = false;
  late bool _showExpected = widget.spacing.profiles.length <= 3;
  late int _window = math.min(500, widget.spacing.window);
  late int _binSize = _defaultBin(_window);

  Color _colorOf(String key) => widget.colors[key] ?? Colors.blueGrey;

  String _name(SpacingProfile profile) =>
      profile.isSelf ? '${profile.label} (same motif)' : profile.label;

  @override
  Widget build(BuildContext context) {
    final spacing = widget.spacing;
    if (spacing.referenceHits == 0) {
      return const Text('This series has no matches in the analysed interval.');
    }
    final profiles = [
      for (final profile in spacing.profiles)
        if (_enabled.contains(profile.key)) profile,
    ];
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (spacing.profiles.length > 1)
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Around ${spacing.referenceLabel} matches, showing:',
                style: textTheme.labelLarge,
              ),
              for (final profile in spacing.profiles)
                FilterChip(
                  showCheckmark: false,
                  avatar: CircleAvatar(
                    radius: 6,
                    backgroundColor: _colorOf(profile.key),
                  ),
                  selectedColor: _colorOf(profile.key).withAlpha(50),
                  label: Text(_name(profile)),
                  selected: _enabled.contains(profile.key),
                  onSelected: (selected) => setState(() {
                    if (selected) {
                      _enabled.add(profile.key);
                    } else if (_enabled.length > 1) {
                      _enabled.remove(profile.key);
                    }
                  }),
                ),
            ],
          )
        else
          Text(
            'Only one motif is analysed, so this is the spacing between its own matches. '
            'Analyse several motifs together to see how they sit around each other.',
            style: textTheme.bodySmall,
          ),
        const SizedBox(height: 12),
        _buildControls(context),
        const SizedBox(height: 12),
        if (_view == _SpacingView.curve)
          _buildCurve(context, profiles)
        else
          _HeatmapView(
            spacing: spacing,
            keys: [for (final profile in profiles) profile.key],
            colors: widget.colors,
            binSize: _binSize,
            window: _window,
          ),
      ],
    );
  }

  Widget _buildControls(BuildContext context) {
    final curve = _view == _SpacingView.curve;
    final windows = _windowChoices(widget.spacing.window);
    final bins = _binChoices(_window);
    return Wrap(
      spacing: 20,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _Labeled(
          'View',
          SegmentedButton<_SpacingView>(
            showSelectedIcon: false,
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
            segments: const [
              ButtonSegment(value: _SpacingView.curve, label: Text('Curve')),
              ButtonSegment(
                value: _SpacingView.heatmap,
                label: Text('Heatmap'),
              ),
            ],
            selected: {_view},
            onSelectionChanged: (selection) =>
                setState(() => _view = selection.first),
          ),
        ),
        if (curve)
          _Labeled(
            'Sides',
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: false, label: Text('Up / downstream')),
                ButtonSegment(value: true, label: Text('Distance only')),
              ],
              selected: {_absolute},
              onSelectionChanged: (selection) =>
                  setState(() => _absolute = selection.first),
            ),
          ),
        if (curve)
          _Labeled(
            'Height',
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              segments: const [
                ButtonSegment(value: false, label: Text('Matches')),
                ButtonSegment(value: true, label: Text('Enrichment')),
              ],
              selected: {_enrichment},
              onSelectionChanged: (selection) =>
                  setState(() => _enrichment = selection.first),
            ),
          ),
        _Labeled(
          'Window',
          DropdownButton<int>(
            value: _window,
            items: [
              for (final window in windows)
                DropdownMenuItem(value: window, child: Text('±$window bp')),
            ],
            onChanged: (value) => setState(() {
              if (value == null) return;
              _window = value;
              if (!_binChoices(value).contains(_binSize)) {
                _binSize = _defaultBin(value);
              }
            }),
          ),
        ),
        _Labeled(
          'Bin',
          DropdownButton<int>(
            value: bins.contains(_binSize) ? _binSize : bins.last,
            items: [
              for (final size in bins)
                DropdownMenuItem(value: size, child: Text('$size bp')),
            ],
            onChanged: (value) => setState(() => _binSize = value ?? _binSize),
          ),
        ),
        if (curve && !_enrichment)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(
                value: _showExpected,
                onChanged: (value) =>
                    setState(() => _showExpected = value ?? true),
              ),
              const Text('Expected by chance'),
            ],
          ),
      ],
    );
  }

  String _distanceText(SpacingCurve curve, int i) {
    final half = (curve.binSize - 1) / 2;
    final first = (curve.centers[i] - half).round();
    final last = (curve.centers[i] + half).round();
    String sign(int v) => curve.absolute || v <= 0 ? '$v' : '+$v';
    return first == last
        ? '${sign(first)} bp'
        : '${sign(first)} … ${sign(last)} bp';
  }

  Widget _buildCurve(BuildContext context, List<SpacingProfile> profiles) {
    final reference = widget.spacing.referenceLabel;
    final curves = [
      for (final profile in profiles)
        profile.curve(binSize: _binSize, window: _window, absolute: _absolute),
    ];
    final first = curves.first;
    final half = first.binSize / 2;

    var yMax = 0.0;
    final plotted = <_PlotCurve>[];
    for (var c = 0; c < curves.length; c++) {
      final curve = curves[c];
      final values = <double?>[
        for (var i = 0; i < curve.length; i++)
          _enrichment ? curve.enrichment(i) : curve.density(i),
      ];
      final expected = _enrichment || !_showExpected
          ? null
          : [for (var i = 0; i < curve.length; i++) curve.expectedDensity(i)];
      for (final value in [...values, ...?expected]) {
        if (value != null && value > yMax) yMax = value;
      }
      plotted.add(
        _PlotCurve(
          label: profiles[c].label,
          color: _colorOf(profiles[c].key),
          x: curve.centers,
          y: values,
          expected: expected,
        ),
      );
    }
    yMax = _enrichment
        ? math.max(2.0, yMax * 1.1)
        : (yMax <= 0 ? 1.0 : yMax * 1.1);

    _Tooltip tooltipAt(int i) {
      return _Tooltip(
        '${first.absolute ? 'Distance' : 'Position'} ${_distanceText(first, i)}',
        [
          for (var c = 0; c < curves.length; c++)
            _TooltipRow(
              _colorOf(profiles[c].key),
              _enrichment
                  ? '${profiles[c].label}: '
                        '${curves[c].enrichment(i) == null ? '-' : '×${curves[c].enrichment(i)!.toStringAsFixed(2)}'}'
                        ' (${curves[c].observed[i].round()} pairs, '
                        '${curves[c].expected[i].toStringAsFixed(1)} expected)'
                  : '${profiles[c].label}: ${curves[c].density(i).toStringAsFixed(2)}'
                        ' (${curves[c].observed[i].round()} pairs'
                        '${_showExpected ? ', expected ${curves[c].expectedDensity(i).toStringAsFixed(2)}' : ''})',
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LinePlot(
          curves: plotted,
          xMin: first.centers.first - half,
          xMax: first.centers.last + half,
          yMax: yMax,
          baseline: _enrichment ? 1.0 : null,
          xTitle: first.absolute
              ? 'distance from a $reference match [bp]'
              : '← upstream        distance from a $reference match [bp]        downstream →',
          yTitle: _enrichment
              ? 'enrichment (× expected by chance)'
              : 'matches per $reference match and 100 bp',
          tooltipAt: tooltipAt,
        ),
        const SizedBox(height: 8),
        _SummaryTable(
          reference: reference,
          profiles: profiles,
          curves: curves,
          window: _window,
          colorOf: _colorOf,
          name: _name,
          distanceText: _distanceText,
        ),
      ],
    );
  }
}

class _Labeled extends StatelessWidget {
  const _Labeled(this.label, this.child);

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(width: 8),
        child,
      ],
    );
  }
}

/// Numbers per motif next to the curve
class _SummaryTable extends StatelessWidget {
  const _SummaryTable({
    required this.reference,
    required this.profiles,
    required this.curves,
    required this.window,
    required this.colorOf,
    required this.name,
    required this.distanceText,
  });

  final String reference;
  final List<SpacingProfile> profiles;
  final List<SpacingCurve> curves;
  final int window;
  final Color Function(String key) colorOf;
  final String Function(SpacingProfile profile) name;
  final String Function(SpacingCurve curve, int index) distanceText;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 44,
        dataRowMinHeight: 36,
        dataRowMaxHeight: 44,
        columnSpacing: 28,
        columns: [
          const DataColumn(label: Text('Motif')),
          const DataColumn(label: Text('Pairs in window'), numeric: true),
          DataColumn(
            label: Text('$reference matches with one within ±$window bp'),
            numeric: true,
          ),
          const DataColumn(label: Text('Preferred spacing')),
        ],
        rows: [
          for (var i = 0; i < profiles.length; i++)
            DataRow(
              cells: [
                DataCell(
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 6,
                        backgroundColor: colorOf(profiles[i].key),
                      ),
                      const SizedBox(width: 8),
                      Text(name(profiles[i])),
                    ],
                  ),
                ),
                DataCell(Text('${curves[i].pairs.round()}')),
                DataCell(Text(_share(profiles[i]))),
                DataCell(Text(_peak(curves[i]))),
              ],
            ),
        ],
      ),
    );
  }

  String _share(SpacingProfile profile) {
    final within = profile.referenceHitsWithin(window);
    final percent = profile.referenceHits == 0
        ? 0.0
        : 100 * within / profile.referenceHits;
    return '$within (${percent.toStringAsFixed(percent < 10 ? 1 : 0)} %)';
  }

  String _peak(SpacingCurve curve) {
    final peak = curve.strongestPeak();
    if (peak == null) return '-';
    final i = curve.centers.indexOf(peak.distance);
    return '${distanceText(curve, i)}  ×${peak.enrichment.toStringAsFixed(1)}';
  }
}

// ---------------------------------------------------------------------------
// the curve

class _PlotCurve {
  const _PlotCurve({
    required this.label,
    required this.color,
    required this.x,
    required this.y,
    this.expected,
  });

  final String label;
  final Color color;
  final List<double> x;

  /// `null` leaves a gap
  final List<double?> y;
  final List<double>? expected;
}

class _TooltipRow {
  const _TooltipRow(this.color, this.text);

  final Color color;
  final String text;
}

class _Tooltip {
  const _Tooltip(this.header, this.rows);

  final String header;
  final List<_TooltipRow> rows;
}

class _LinePlot extends StatefulWidget {
  const _LinePlot({
    required this.curves,
    required this.xMin,
    required this.xMax,
    required this.yMax,
    required this.baseline,
    required this.xTitle,
    required this.yTitle,
    required this.tooltipAt,
  });

  final List<_PlotCurve> curves;
  final double xMin;
  final double xMax;
  final double yMax;

  /// Draws a dashed line at this height (enrichment 1 = as expected)
  final double? baseline;
  final String xTitle;
  final String yTitle;
  final _Tooltip Function(int index) tooltipAt;

  @override
  State<_LinePlot> createState() => _LinePlotState();
}

class _LinePlotState extends State<_LinePlot> {
  static const double height = 320;
  int? _hover;

  void _onHover(Offset position, Size size) {
    final plot = _LinePlotPainter.plotRect(size);
    int? index;
    if (plot.inflate(2).contains(position) && widget.curves.isNotEmpty) {
      final xs = widget.curves.first.x;
      final value =
          widget.xMin +
          (position.dx - plot.left) / plot.width * (widget.xMax - widget.xMin);
      var best = double.infinity;
      for (var i = 0; i < xs.length; i++) {
        final distance = (xs[i] - value).abs();
        if (distance < best) {
          best = distance;
          index = i;
        }
      }
    }
    if (index != _hover) setState(() => _hover = index);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final base = Theme.of(context).textTheme.bodySmall ?? const TextStyle();
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, height);
          final hover = _hover;
          return MouseRegion(
            onHover: (event) => _onHover(event.localPosition, size),
            onExit: (_) => setState(() => _hover = null),
            child: CustomPaint(
              size: size,
              painter: _LinePlotPainter(
                curves: widget.curves,
                xMin: widget.xMin,
                xMax: widget.xMax,
                yMax: widget.yMax,
                baseline: widget.baseline,
                xTitle: widget.xTitle,
                yTitle: widget.yTitle,
                tooltip: hover == null || hover >= widget.curves.first.x.length
                    ? null
                    : widget.tooltipAt(hover),
                hoverIndex: hover,
                textStyle: base,
                textColor: scheme.onSurfaceVariant,
                gridColor: scheme.outlineVariant,
                axisColor: scheme.outline,
                surfaceColor: scheme.surface,
              ),
            ),
          );
        },
      ),
    );
  }
}

/// "Nice" tick values between [min] and [max] (1, 2 or 5 times a power of 10)
List<double> niceTicks(double min, double max, {int target = 5}) {
  if (!(max > min)) return [min];
  final rough = (max - min) / target;
  final magnitude = math
      .pow(10, (math.log(rough) / math.ln10).floorToDouble())
      .toDouble();
  final residual = rough / magnitude;
  final step =
      (residual < 1.5
          ? 1
          : residual < 3
          ? 2
          : residual < 7
          ? 5
          : 10) *
      magnitude;
  final first = (min / step).ceil();
  final last = (max / step + 1e-9).floor();
  return [for (var i = first; i <= last; i++) i * step];
}

String _formatTick(double value, double step) {
  final decimals = step >= 1 ? 0 : (-math.log(step) / math.ln10).ceil();
  final text = value.toStringAsFixed(decimals);
  return text == '-0' ? '0' : text;
}

class _LinePlotPainter extends CustomPainter {
  _LinePlotPainter({
    required this.curves,
    required this.xMin,
    required this.xMax,
    required this.yMax,
    required this.baseline,
    required this.xTitle,
    required this.yTitle,
    required this.tooltip,
    required this.hoverIndex,
    required this.textStyle,
    required this.textColor,
    required this.gridColor,
    required this.axisColor,
    required this.surfaceColor,
  });

  final List<_PlotCurve> curves;
  final double xMin;
  final double xMax;
  final double yMax;
  final double? baseline;
  final String xTitle;
  final String yTitle;
  final _Tooltip? tooltip;
  final int? hoverIndex;
  final TextStyle textStyle;
  final Color textColor;
  final Color gridColor;
  final Color axisColor;
  final Color surfaceColor;

  static Rect plotRect(Size size) =>
      Rect.fromLTRB(58, 8, math.max(60, size.width - 14), size.height - 50);

  TextPainter _text(
    String text, {
    Color? color,
    FontWeight? weight,
    double? maxWidth,
    double size = 11,
  }) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: textStyle.copyWith(
          color: color ?? textColor,
          fontSize: size,
          fontWeight: weight,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth ?? double.infinity);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plot = plotRect(size);
    if (plot.width <= 0 || plot.height <= 0 || xMax <= xMin || yMax <= 0) {
      return;
    }
    double sx(double x) => plot.left + (x - xMin) / (xMax - xMin) * plot.width;
    double sy(double y) => plot.bottom - y / yMax * plot.height;

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;

    // grid and tick labels
    final yTicks = niceTicks(0, yMax);
    final yStep = yTicks.length > 1 ? yTicks[1] - yTicks[0] : 1.0;
    for (final tick in yTicks) {
      final y = sy(tick);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
      final label = _text(_formatTick(tick, yStep));
      label.paint(
        canvas,
        Offset(plot.left - 6 - label.width, y - label.height / 2),
      );
    }
    final xTicks = niceTicks(xMin, xMax, target: 8);
    final xStep = xTicks.length > 1 ? xTicks[1] - xTicks[0] : 1.0;
    for (final tick in xTicks) {
      final x = sx(tick);
      canvas.drawLine(Offset(x, plot.bottom), Offset(x, plot.bottom + 4), grid);
      final label = _text(_formatTick(tick, xStep));
      label.paint(canvas, Offset(x - label.width / 2, plot.bottom + 6));
    }
    canvas.drawRect(
      plot,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = axisColor
        ..strokeWidth = 1,
    );

    // the reference match itself
    if (xMin < 0 && xMax > 0) {
      canvas.drawLine(
        Offset(sx(0), plot.top),
        Offset(sx(0), plot.bottom),
        Paint()
          ..color = axisColor
          ..strokeWidth = 1,
      );
    }

    canvas.save();
    canvas.clipRect(plot.inflate(1));
    if (baseline != null) {
      _dashed(
        canvas,
        Path()
          ..moveTo(plot.left, sy(baseline!))
          ..lineTo(plot.right, sy(baseline!)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = axisColor,
      );
    }
    for (final curve in curves) {
      final expected = curve.expected;
      if (expected != null) {
        _dashed(
          canvas,
          _path(curve.x, expected, sx, sy),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = curve.color.withAlpha(150),
        );
      }
    }
    for (final curve in curves) {
      final line = _path(curve.x, curve.y, sx, sy);
      if (curves.length == 1 && baseline == null) {
        // a single curve gets a light fill
        final fill = Path.from(line)
          ..lineTo(sx(curve.x.last), plot.bottom)
          ..lineTo(sx(curve.x.first), plot.bottom)
          ..close();
        canvas.drawPath(fill, Paint()..color = curve.color.withAlpha(30));
      }
      canvas.drawPath(
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round
          ..color = curve.color,
      );
    }
    canvas.restore();

    // titles
    final xTitleText = _text(xTitle, maxWidth: plot.width);
    xTitleText.paint(
      canvas,
      Offset(
        plot.left + (plot.width - xTitleText.width) / 2,
        size.height - xTitleText.height - 2,
      ),
    );
    final yTitleText = _text(yTitle, maxWidth: plot.height);
    canvas.save();
    canvas.translate(2, plot.top + plot.height / 2);
    canvas.rotate(-math.pi / 2);
    yTitleText.paint(canvas, Offset(-yTitleText.width / 2, 0));
    canvas.restore();

    // what is under the mouse
    final index = hoverIndex;
    final tip = tooltip;
    if (index != null && tip != null && curves.isNotEmpty) {
      final x = sx(curves.first.x[index]);
      canvas.drawLine(
        Offset(x, plot.top),
        Offset(x, plot.bottom),
        Paint()
          ..color = axisColor
          ..strokeWidth = 1,
      );
      for (final curve in curves) {
        final y = curve.y[index];
        if (y == null) continue;
        canvas.drawCircle(Offset(x, sy(y)), 4, Paint()..color = curve.color);
        canvas.drawCircle(
          Offset(x, sy(y)),
          4,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = surfaceColor
            ..strokeWidth = 1.5,
        );
      }
      _paintTooltip(canvas, plot, x, tip);
    }
  }

  Path _path(
    List<double> xs,
    List<double?> ys,
    double Function(double) sx,
    double Function(double) sy,
  ) {
    final path = Path();
    var drawing = false;
    for (var i = 0; i < xs.length; i++) {
      final y = ys[i];
      if (y == null) {
        drawing = false;
        continue;
      }
      if (drawing) {
        path.lineTo(sx(xs[i]), sy(y));
      } else {
        path.moveTo(sx(xs[i]), sy(y));
        drawing = true;
      }
    }
    return path;
  }

  void _dashed(
    Canvas canvas,
    Path path,
    Paint paint, {
    double dash = 6,
    double gap = 4,
  }) {
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dash + gap;
      }
    }
  }

  void _paintTooltip(Canvas canvas, Rect plot, double x, _Tooltip tip) {
    final header = _text(tip.header, weight: FontWeight.bold, size: 12);
    final rows = [for (final row in tip.rows) _text(row.text, size: 12)];
    var width = header.width;
    var height = header.height + 4;
    for (final row in rows) {
      width = math.max(width, row.width + 16);
      height += row.height + 2;
    }
    const pad = 8.0;
    final boxWidth = width + 2 * pad;
    final boxHeight = height + 2 * pad;
    var left = x + 12;
    if (left + boxWidth > plot.right) left = x - 12 - boxWidth;
    left = math.max(plot.left + 2, left);
    final box = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, plot.top + 6, boxWidth, boxHeight),
      const Radius.circular(6),
    );
    canvas.drawRRect(box, Paint()..color = surfaceColor);
    canvas.drawRRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = axisColor,
    );
    var y = box.top + pad;
    header.paint(canvas, Offset(box.left + pad, y));
    y += header.height + 4;
    for (var i = 0; i < rows.length; i++) {
      canvas.drawCircle(
        Offset(box.left + pad + 4, y + rows[i].height / 2),
        4,
        Paint()..color = tip.rows[i].color,
      );
      rows[i].paint(canvas, Offset(box.left + pad + 16, y));
      y += rows[i].height + 2;
    }
  }

  @override
  bool shouldRepaint(_LinePlotPainter old) =>
      old.curves != curves ||
      old.hoverIndex != hoverIndex ||
      old.tooltip != tooltip ||
      old.yMax != yMax ||
      old.xMin != xMin ||
      old.xMax != xMax ||
      old.baseline != baseline ||
      old.xTitle != xTitle ||
      old.yTitle != yTitle ||
      old.textColor != textColor;
}

// ---------------------------------------------------------------------------
// the heatmap

class _HeatmapView extends StatefulWidget {
  const _HeatmapView({
    required this.spacing,
    required this.keys,
    required this.colors,
    required this.binSize,
    required this.window,
  });

  final SpacingAnalysis spacing;
  final List<String> keys;
  final Map<String, Color> colors;
  final int binSize;
  final int window;

  @override
  State<_HeatmapView> createState() => _HeatmapViewState();
}

class _HeatmapViewState extends State<_HeatmapView> {
  SpacingHeatmap? _heatmap;
  Object? _error;

  /// Identifies the calculation that is wanted now; older ones stop
  int _token = 0;

  @override
  void initState() {
    super.initState();
    _compute();
  }

  @override
  void didUpdateWidget(_HeatmapView old) {
    super.didUpdateWidget(old);
    if (!identical(old.spacing, widget.spacing) ||
        !listEquals(old.keys, widget.keys) ||
        old.binSize != widget.binSize ||
        old.window != widget.window) {
      _compute();
    }
  }

  @override
  void dispose() {
    _token++; // stops a calculation that is still going on
    super.dispose();
  }

  Future<void> _compute() async {
    final token = ++_token;
    _heatmap = null;
    _error = null;
    try {
      final heatmap = await buildSpacingHeatmap(
        widget.spacing,
        keys: widget.keys,
        binSize: widget.binSize,
        window: widget.window,
        isCancelled: () => token != _token,
      );
      if (!mounted || token != _token) return;
      setState(() => _heatmap = heatmap);
    } catch (error) {
      if (!mounted || token != _token) return;
      setState(() => _error = error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    if (_error != null) {
      return Text(
        'Unable to draw the heatmap: $_error',
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      );
    }
    final heatmap = _heatmap;
    if (heatmap == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: LinearProgressIndicator(),
      );
    }
    final reference = widget.spacing.referenceLabel;
    if (heatmap.rows == 0) {
      return Text(
        'No $reference match has a ${heatmap.sortedBy} match within ±${heatmap.reach} bp.',
        style: textTheme.bodyMedium,
      );
    }
    final merged = heatmap.shownHits > heatmap.rows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Every row is one $reference match, with the other motifs around it. '
          'Rows are sorted by the distance to the nearest ${heatmap.sortedBy} match, '
          'the closest on top. ${heatmap.shownHits} of ${heatmap.referenceHits} '
          '$reference matches have one within ±${heatmap.reach} bp and are shown'
          '${merged ? ' (neighbouring rows are merged into ${heatmap.rows} rows)' : ''}. '
          'Darker means more matches; every panel has its own scale.',
          style: textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 12.0;
            final count = heatmap.keys.length;
            final width = math.max(
              170.0,
              (constraints.maxWidth - gap * (count - 1)) / count,
            );
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var p = 0; p < count; p++) ...[
                    if (p > 0) const SizedBox(width: gap),
                    _HeatmapPanel(
                      heatmap: heatmap,
                      panel: p,
                      color: widget.colors[heatmap.keys[p]] ?? Colors.blueGrey,
                      width: width,
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _HeatmapPanel extends StatelessWidget {
  const _HeatmapPanel({
    required this.heatmap,
    required this.panel,
    required this.color,
    required this.width,
  });

  final SpacingHeatmap heatmap;
  final int panel;
  final Color color;
  final double width;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final maxValue = heatmap.maxOf(panel);
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(radius: 6, backgroundColor: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  heatmap.labels[panel],
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelLarge,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: 300,
            width: width,
            child: ClipRect(
              child: CustomPaint(
                painter: _HeatmapPainter(
                  values: heatmap.values[panel],
                  rows: heatmap.rows,
                  bins: heatmap.bins,
                  maxValue: maxValue,
                  color: color,
                  background: scheme.surfaceContainerHighest.withAlpha(120),
                  lineColor: scheme.outline,
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('-${heatmap.reach}', style: textTheme.labelSmall),
              Text('0 bp', style: textTheme.labelSmall),
              Text('+${heatmap.reach}', style: textTheme.labelSmall),
            ],
          ),
          Text(
            maxValue == 0
                ? 'no matches'
                : 'darkest: ${maxValue.toStringAsFixed(2)} per row and bin',
            style: textTheme.labelSmall,
          ),
        ],
      ),
    );
  }
}

class _HeatmapPainter extends CustomPainter {
  _HeatmapPainter({
    required this.values,
    required this.rows,
    required this.bins,
    required this.maxValue,
    required this.color,
    required this.background,
    required this.lineColor,
  });

  final List<double> values;
  final int rows;
  final int bins;
  final double maxValue;
  final Color color;
  final Color background;
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    if (rows == 0 || bins == 0) return;
    final cellWidth = size.width / bins;
    final cellHeight = size.height / rows;
    final paint = Paint();
    if (maxValue > 0) {
      for (var r = 0; r < rows; r++) {
        for (var c = 0; c < bins; c++) {
          final value = values[r * bins + c];
          if (value <= 0) continue;
          final strength = math.pow(math.min(1.0, value / maxValue), 0.7);
          paint.color =
              Color.lerp(
                background.withAlpha(255),
                color,
                strength.toDouble(),
              ) ??
              color;
          // a little too large, so that no hairlines show between the cells
          canvas.drawRect(
            Rect.fromLTWH(
              c * cellWidth,
              r * cellHeight,
              cellWidth + 0.6,
              cellHeight + 0.6,
            ),
            paint,
          );
        }
      }
    }
    // the reference match
    canvas.drawLine(
      Offset(size.width / 2, 0),
      Offset(size.width / 2, size.height),
      Paint()
        ..color = lineColor
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_HeatmapPainter old) =>
      !identical(old.values, values) ||
      old.maxValue != maxValue ||
      old.color != color ||
      old.background != background;
}
