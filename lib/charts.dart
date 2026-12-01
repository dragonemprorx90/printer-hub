import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'moonraker.dart';
import 'ui.dart';

class Series {
  final String label;
  final Color color;
  final List<double> values;
  final List<double>? targets;
  Series(this.label, this.color, this.values, [this.targets]);
}

/// Line chart of recent temperatures, newest on the right. Touch, drag or
/// hover to read the values at that point; [secondsPerSample] labels how
/// long ago it was.
class TempChart extends StatefulWidget {
  final List<Series> series;
  final double height;
  final double? secondsPerSample;
  const TempChart({super.key, required this.series, this.height = 170, this.secondsPerSample});

  @override
  State<TempChart> createState() => _TempChartState();
}

/// The sample index under [x] (0..width) on a chart of [n] samples drawn
/// from [left] to [width].
int sampleAt(double x, double width, int n, {double left = 34}) {
  if (n < 2 || width <= left) return n - 1;
  return (((x - left) / (width - left)) * (n - 1)).round().clamp(0, n - 1);
}

class _TempChartState extends State<TempChart> {
  double? _x;

  @override
  Widget build(BuildContext context) {
    final series = widget.series;
    final n = series.fold(0, (m, s) => s.values.length > m ? s.values.length : m);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: widget.height,
          width: double.infinity,
          child: Semantics(
            label:
                'Temperature chart: ${[for (final s in series)
                  if (s.values.isNotEmpty) '${s.label} ${s.values.last.toStringAsFixed(0)} degrees'].join(', ')}',
            child: LayoutBuilder(
              builder: (context, box) {
                final i = _x == null ? null : sampleAt(_x!, box.maxWidth, n);
                void at(Offset p) => setState(() => _x = p.dx);
                return MouseRegion(
                  onHover: (e) => at(e.localPosition),
                  onExit: (_) => setState(() => _x = null),
                  child: GestureDetector(
                    onPanDown: (d) => at(d.localPosition),
                    onPanUpdate: (d) => at(d.localPosition),
                    onPanEnd: (_) => setState(() => _x = null),
                    onPanCancel: () => setState(() => _x = null),
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: CustomPaint(painter: _TempPainter(series, C.border, C.muted, cursor: i)),
                        ),
                        if (series.every((s) => s.values.length < 2))
                          Center(
                            child: Text('Waiting for readings…', style: T.small.copyWith(color: C.muted)),
                          ),
                        if (i != null && n >= 2)
                          Positioned(
                            top: 0,
                            left: (_x! + 8).clamp(34, box.maxWidth - 130).toDouble(),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: C.surfaceHi,
                                borderRadius: BorderRadius.circular(R.sm),
                                border: Border.all(color: C.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (widget.secondsPerSample case final sps?)
                                    Text(
                                      i == n - 1 ? 'now' : '${_ago((n - 1 - i) * sps)} ago',
                                      style: T.caption.copyWith(color: C.muted),
                                    ),
                                  for (final s in series)
                                    if (s.values.length == n)
                                      Text(
                                        '${s.label} ${s.values[i].toStringAsFixed(1)}°'
                                        '${s.targets != null && s.targets!.length == n && s.targets![i] > 0 ? ' → ${s.targets![i].round()}°' : ''}',
                                        style: T.caption.copyWith(color: s.color, fontWeight: FontWeight.w700),
                                      ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            for (final s in series)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(color: s.color, borderRadius: BorderRadius.circular(3)),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '${s.label} ${s.values.isEmpty ? '' : '${s.values.last.toStringAsFixed(0)}°'}',
                    style: TextStyle(fontSize: 12, color: C.muted),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

String _ago(double secs) => secs >= 3600
    ? '${(secs / 3600).toStringAsFixed(1)} h'
    : secs >= 60
    ? '${(secs / 60).round()} min'
    : '${secs.round()} s';

class _TempPainter extends CustomPainter {
  final List<Series> series;
  final Color grid, label;
  final int? cursor;
  _TempPainter(this.series, this.grid, this.label, {this.cursor});

  @override
  void paint(Canvas canvas, Size size) {
    var top = 50.0;
    for (final s in series) {
      for (final v in [...s.values, ...?s.targets]) {
        top = math.max(top, v);
      }
    }
    top = (top / 50).ceil() * 50.0;
    const left = 34.0;
    final w = size.width - left, h = size.height - 4;
    final gp = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = h - h * i / 4;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), gp);
      final tp = TextPainter(
        text: TextSpan(
          text: (top * i / 4).toStringAsFixed(0),
          style: TextStyle(color: label, fontSize: 11),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }
    for (final s in series) {
      void line(List<double> v, Paint p) {
        if (v.length < 2) return;
        final path = Path();
        for (var i = 0; i < v.length; i++) {
          final pt = Offset(left + w * i / (v.length - 1), h - h * (v[i] / top));
          i == 0 ? path.moveTo(pt.dx, pt.dy) : path.lineTo(pt.dx, pt.dy);
        }
        canvas.drawPath(path, p);
      }

      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..color = s.color;
      line(s.values, p);
      final t = s.targets;
      if (t != null && t.any((v) => v > 0)) {
        line(
          t,
          p
            ..strokeWidth = 1
            ..color = s.color.withValues(alpha: 0.45),
        );
      }
    }
    // Where the finger or pointer is: a line and a dot on each series.
    final n = series.fold(0, (m, s) => s.values.length > m ? s.values.length : m);
    if (cursor != null && n >= 2) {
      final x = left + w * cursor! / (n - 1);
      canvas.drawLine(Offset(x, 0), Offset(x, h), Paint()..color = label.withValues(alpha: 0.6));
      for (final s in series) {
        if (s.values.length != n) continue;
        canvas.drawCircle(Offset(x, h - h * (s.values[cursor!] / top)), 4, Paint()..color = s.color);
      }
    }
  }

  @override
  bool shouldRepaint(_TempPainter o) => true;
}

/// Simple labelled bar chart. Tap a bar to pick it out.
class BarChart extends StatefulWidget {
  final List<double> values;
  final List<String> labels;
  final Color? color;
  final String Function(double)? format;

  /// Called with the bar's index when it's tapped (as well as picking it out).
  final void Function(int index)? onTap;
  const BarChart({super.key, required this.values, required this.labels, this.color, this.format, this.onTap});

  @override
  State<BarChart> createState() => _BarChartState();
}

class _BarChartState extends State<BarChart> {
  int? _sel;

  @override
  void didUpdateWidget(BarChart old) {
    super.didUpdateWidget(old);
    if (_sel != null && _sel! >= widget.values.length) _sel = null;
  }

  @override
  Widget build(BuildContext context) {
    final values = widget.values, labels = widget.labels, color = widget.color, format = widget.format;
    final top = values.fold<double>(0, math.max);
    // Bars without a label (or labels without a value) are left out.
    final n = math.min(values.length, labels.length);
    if (n == 0) {
      return SizedBox(
        height: 160,
        child: Center(
          child: Text('Nothing yet', style: T.small.copyWith(color: C.muted)),
        ),
      );
    }
    return SizedBox(
      height: 160,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < n; i++)
            Expanded(
              child: Semantics(
                label: '${labels[i]}: ${format?.call(values[i]) ?? values[i].toStringAsFixed(0)}',
                excludeSemantics: true,
                selected: _sel == i,
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    setState(() => _sel = _sel == i ? null : i);
                    widget.onTap?.call(i);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        // A fixed 14 px line that shrinks its text to fit, so narrow
                        // phones and large system text never push the column past 160.
                        if (values[i] > 0 || _sel == i)
                          SizedBox(
                            height: 14,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                format?.call(values[i]) ?? values[i].toStringAsFixed(0),
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: _sel == i ? C.text : C.muted,
                                  fontWeight: _sel == i ? FontWeight.w700 : null,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 4),
                        TweenAnimationBuilder<double>(
                          tween: Tween(end: top == 0 ? 0 : values[i] / top),
                          duration: const Duration(milliseconds: 700),
                          curve: Curves.easeOutCubic,
                          builder: (_, f, _) => Container(
                            height: math.max(2, 110 * f),
                            decoration: BoxDecoration(
                              color: (color ?? C.accent).withValues(
                                alpha: _sel == i ? 1 : (_sel != null ? 0.45 : (values[i] > 0 ? 0.85 : 0.2)),
                              ),
                              borderRadius: BorderRadius.circular(R.sm),
                              border: _sel == i ? Border.all(color: C.text, width: 1.5) : null,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 14,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              labels[i],
                              style: TextStyle(fontSize: 11, color: _sel == i ? C.text : C.muted),
                              maxLines: 1,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Bed mesh as a colour grid: blue = low, accent = flat, red = high.
/// Rows are drawn back-to-front so it reads like looking down at the bed.
class MeshView extends StatefulWidget {
  final List<List<double>> mesh;
  const MeshView({super.key, required this.mesh});

  @override
  State<MeshView> createState() => _MeshViewState();
}

class _MeshViewState extends State<MeshView> {
  (int, int)? _sel; // (row front to back, column left to right)

  @override
  Widget build(BuildContext context) {
    final mesh = widget.mesh;
    final flat = [for (final r in mesh) ...r];
    if (flat.isEmpty) {
      return AspectRatio(
        aspectRatio: 1,
        child: Center(
          child: Text('No bed mesh yet', style: T.small.copyWith(color: C.muted)),
        ),
      );
    }
    final span = flat.map((v) => v.abs()).fold<double>(0.0001, math.max);
    final lo = flat.reduce(math.min), hi = flat.reduce(math.max);
    final grid = Semantics(
      label:
          'Bed mesh, ${mesh.length} by ${mesh.first.length} points, '
          'from ${lo.toStringAsFixed(2)} to ${hi.toStringAsFixed(2)} millimetres',
      child: AspectRatio(
        aspectRatio: 1,
        child: LayoutBuilder(
          builder: (context, c) {
            // Rows of different lengths (a half-written mesh) use the longest.
            final cols = mesh.map((r) => r.length).reduce(math.max);
            final cell = c.maxWidth / cols;
            return Column(
              children: [
                for (final (ri, row) in mesh.indexed.toList().reversed)
                  Row(
                    children: [
                      for (final (ci, v) in row.indexed)
                        GestureDetector(
                          onTap: () => setState(() => _sel = _sel == (ri, ci) ? null : (ri, ci)),
                          child: Container(
                            width: cell,
                            height: c.maxHeight / mesh.length,
                            margin: EdgeInsets.zero,
                            decoration: BoxDecoration(
                              color: meshColor(v / span),
                              border: Border.all(
                                color: _sel == (ri, ci) ? C.text : C.surface,
                                width: _sel == (ri, ci) ? 2 : 1,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: cell > 34
                                ? Text(
                                    '${v == hi
                                        ? '▲ '
                                        : v == lo
                                        ? '▼ '
                                        : ''}${v.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.black87,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  )
                                : (v == hi || v == lo)
                                ? Text(v == hi ? '▲' : '▼', style: const TextStyle(fontSize: 9, color: Colors.black87))
                                : null,
                          ),
                        ),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
    final sel = _sel;
    if (sel == null || sel.$1 >= mesh.length || sel.$2 >= mesh[sel.$1].length) return grid;
    final v = mesh[sel.$1][sel.$2];
    final avg = flat.reduce((a, b) => a + b) / flat.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        grid,
        const SizedBox(height: 6),
        Text(
          'Row ${sel.$1 + 1} from the front, column ${sel.$2 + 1}: ${v >= 0 ? '+' : ''}${v.toStringAsFixed(3)} mm '
          '(${(v - avg) >= 0 ? '+' : ''}${(v - avg).toStringAsFixed(3)} from the average)',
          style: T.caption.copyWith(color: C.muted),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}

/// -1 → blue, 0 → accent, 1 → red.
Color meshColor(double t) =>
    t < 0 ? Color.lerp(C.accent, C.bed, -t.clamp(-1.0, 0.0))! : Color.lerp(C.accent, C.danger, t.clamp(0.0, 1.0))!;

/// Plate map of the objects in the current print; tap one to exclude it.
class ObjectMap extends StatelessWidget {
  final List<PrintObject> objects;
  final Set<String> excluded;
  final String? current;
  final double bedW, bedH;
  final ValueChanged<PrintObject> onTap;

  const ObjectMap({
    super.key,
    required this.objects,
    required this.excluded,
    required this.current,
    required this.bedW,
    required this.bedH,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => bedW <= 0 || bedH <= 0
      ? const SizedBox.shrink()
      : AspectRatio(
          aspectRatio: bedW / bedH,
          child: LayoutBuilder(
            builder: (context, c) {
              final s = c.maxWidth / bedW;
              Offset toScreen((double, double) p) => Offset(p.$1 * s, c.maxHeight - p.$2 * s);
              return GestureDetector(
                onTapUp: (d) {
                  for (final o in objects) {
                    if (excluded.contains(o.name)) continue;
                    final path = _path(o, toScreen);
                    if (path != null && path.contains(d.localPosition)) {
                      return onTap(o);
                    }
                  }
                },
                child: CustomPaint(painter: _ObjectPainter(objects, excluded, current, toScreen)),
              );
            },
          ),
        );
}

Path? _path(PrintObject o, Offset Function((double, double)) toScreen) {
  if (o.polygon.length >= 3) {
    return Path()..addPolygon([for (final p in o.polygon) toScreen(p)], true);
  }
  if (o.center != null) {
    return Path()..addOval(Rect.fromCircle(center: toScreen(o.center!), radius: 14));
  }
  return null;
}

class _ObjectPainter extends CustomPainter {
  final List<PrintObject> objects;
  final Set<String> excluded;
  final String? current;
  final Offset Function((double, double)) toScreen;
  _ObjectPainter(this.objects, this.excluded, this.current, this.toScreen);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(R.md)),
      Paint()..color = C.surfaceHi,
    );
    for (final o in objects) {
      final path = _path(o, toScreen);
      if (path == null) continue;
      final out = excluded.contains(o.name);
      final color = out
          ? C.muted
          : o.name == current
          ? C.accent
          : C.bed;
      canvas.drawPath(path, Paint()..color = color.withValues(alpha: out ? 0.15 : 0.35));
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(_ObjectPainter o) => true;
}
