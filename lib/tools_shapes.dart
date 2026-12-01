// Simple test shapes made in the app (no download), to open in the slice
// editor: a cube, a cylinder and a flat disc.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'mesh.dart' show toStl;
import 'moonraker.dart';
import 'slicer.dart' show showSliceDialog;
import 'ui.dart';

/// A w × d × h box from the origin, outward-facing triangles.
Float32List boxSoup(double w, double d, double h) {
  final c = [
    [0.0, 0.0, 0.0], [w, 0.0, 0.0], [w, d, 0.0], [0.0, d, 0.0],
    [0.0, 0.0, h], [w, 0.0, h], [w, d, h], [0.0, d, h],
  ];
  const f = [
    [0, 2, 1], [0, 3, 2], [4, 5, 6], [4, 6, 7], [0, 1, 5], [0, 5, 4],
    [1, 2, 6], [1, 6, 5], [2, 3, 7], [2, 7, 6], [3, 0, 4], [3, 4, 7],
  ];
  return Float32List.fromList([for (final t in f) for (final i in t) ...c[i]]);
}

/// A closed cylinder of diameter [d] and height [h] with [n] sides.
Float32List cylinderSoup(double d, double h, {int n = 96}) {
  final r = d / 2;
  final out = <double>[];
  for (var i = 0; i < n; i++) {
    final a0 = 2 * math.pi * i / n, a1 = 2 * math.pi * (i + 1) / n;
    final x0 = r + r * math.cos(a0), y0 = r + r * math.sin(a0), x1 = r + r * math.cos(a1), y1 = r + r * math.sin(a1);
    out
      ..addAll([r, r, 0, x1, y1, 0, x0, y0, 0]) // bottom, facing down
      ..addAll([r, r, h, x0, y0, h, x1, y1, h]) // top, facing up
      ..addAll([x0, y0, 0, x1, y1, 0, x1, y1, h]) // side
      ..addAll([x0, y0, 0, x1, y1, h, x0, y0, h]);
  }
  return Float32List.fromList(out);
}

/// A box moved by (x, y, z).
Float32List _at(Float32List soup, double x, double y, double z) =>
    Float32List.fromList([for (var i = 0; i < soup.length; i++) soup[i] + (i % 3 == 0 ? x : i % 3 == 1 ? y : z)]);

/// A wedge: [w] wide (X), rising to [h] over its base, overhanging [o] mm
/// beyond its [d]-deep base (Y), so its sloped underside is the overhang.
Float32List wedgeSoup(double w, double d, double h, double o) {
  // Corners: base (y 0..d at z 0), top edge out at y d+o, z h.
  final p = [
    [0.0, 0.0, 0.0], [w, 0.0, 0.0], [w, d, 0.0], [0.0, d, 0.0], // base
    [0.0, 0.0, h], [w, 0.0, h], [w, d + o, h], [0.0, d + o, h], // top
  ];
  const f = [
    [0, 2, 1], [0, 3, 2], // bottom
    [4, 5, 6], [4, 6, 7], // top
    [0, 1, 5], [0, 5, 4], // back wall (y = 0)
    [3, 7, 6], [3, 6, 2], // sloped overhang face
    [0, 4, 7], [0, 7, 3], // left
    [1, 2, 6], [1, 6, 5], // right
  ];
  return Float32List.fromList([for (final t in f) for (final i in t) ...p[i]]);
}

/// Overhang test: four wedges at 30°, 45°, 60° and 70° from vertical, 20 mm tall.
Float32List overhangTestSoup() {
  const h = 20.0;
  final parts = <Float32List>[];
  for (final (i, deg) in [30.0, 45.0, 60.0, 70.0].indexed) {
    parts.add(_at(wedgeSoup(10, 10, h, h * math.tan(deg * math.pi / 180)), i * 14.0, 0, 0));
  }
  return Float32List.fromList([for (final p in parts) ...p]);
}

/// Bridge test: two 10 × 10 × 15 mm pillars [span] apart with a 1 mm slab on top.
Float32List bridgeTestSoup(double span) => Float32List.fromList([
      ...boxSoup(10, 10, 15),
      ..._at(boxSoup(10, 10, 15), 10 + span, 0, 0),
      ..._at(boxSoup(20 + span, 10, 1), 0, 0, 15),
    ]);

/// The shapes on offer: (name, what it's for, sizes asked (label, default)).
const testShapes = [
  ('Cube', 'Dimension checks (XYZ cube) and quick test prints.', [('Size', 20.0)]),
  ('Cylinder', 'Single-wall flow test in vase mode, round-hole checks.', [('Diameter', 40.0), ('Height', 40.0)]),
  ('Disc', 'First-layer and bed adhesion test.', [('Diameter', 100.0), ('Thickness', 0.6)]),
  ('Overhangs', 'Ramps at 30°, 45°, 60° and 70° to see where yours start to droop.', <(String, double)>[]),
  ('Bridge', 'Two pillars with a slab across: how far you can bridge.', [('Span', 40.0)]),
];

/// The STL for a test shape and its sizes, and a file name for it.
(String, Uint8List) makeShape(String shape, List<double> size) => switch (shape) {
      'Cube' => ('cube-${size[0].round()}mm.stl', toStl(boxSoup(size[0], size[0], size[0]))),
      'Cylinder' => ('cylinder-${size[0].round()}x${size[1].round()}mm.stl', toStl(cylinderSoup(size[0], size[1]))),
      'Overhangs' => ('overhang-test.stl', toStl(overhangTestSoup())),
      'Bridge' => ('bridge-${size[0].round()}mm.stl', toStl(bridgeTestSoup(size[0]))),
      _ => ('disc-${size[0].round()}mm.stl', toStl(cylinderSoup(size[0], size[1]))),
    };

/// Asks which shape and how big, then opens it in the slice editor.
Future<void> openTestShape(BuildContext context, MoonrakerClient client) async {
  final r = await showDialog<(String, List<double>)>(context: context, builder: (_) => const _ShapeDialog());
  if (r == null || !context.mounted) return;
  final (name, stl) = makeShape(r.$1, r.$2);
  await showSliceDialog(context, client, name, stl);
}

class _ShapeDialog extends StatefulWidget {
  const _ShapeDialog();
  @override
  State<_ShapeDialog> createState() => _ShapeDialogState();
}

class _ShapeDialogState extends State<_ShapeDialog> {
  int _i = 0;
  late List<TextEditingController> _c = _make();

  List<TextEditingController> _make() => [
        for (final (_, v) in testShapes[_i].$3) TextEditingController(text: v.toString().replaceFirst(RegExp(r'\.0$'), '')),
      ];

  @override
  void dispose() {
    for (final c in _c) {
      c.dispose();
    }
    super.dispose();
  }

  List<double>? get _sizes {
    final v = [for (final c in _c) double.tryParse(c.text.trim().replaceAll(',', '.'))];
    return v.any((x) => x == null || x <= 0 || x > 1000) ? null : [for (final x in v) x!];
  }

  @override
  Widget build(BuildContext context) {
    final (name, use, sizes) = testShapes[_i];
    return AlertDialog(
      title: const Text('Test shape'),
      content: SizedBox(
        width: 360,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [for (final (i, s) in testShapes.indexed) ButtonSegment(value: i, label: Text(s.$1))],
            selected: {_i},
            onSelectionChanged: (v) => setState(() {
              final old = _c;
              _i = v.first;
              _c = _make();
              WidgetsBinding.instance.addPostFrameCallback((_) {
                for (final c in old) {
                  c.dispose();
                }
              });
            }),
          ),
          const SizedBox(height: 8),
          Text(use, style: T.small.copyWith(color: C.muted)),
          for (final (k, (label, _)) in sizes.indexed)
            TextField(
              key: ValueKey('$name/$k'),
              controller: _c[k],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: label, suffixText: 'mm'),
              onChanged: (_) => setState(() {}),
            ),
          if (_sizes == null) Padding(padding: const EdgeInsets.only(top: 8), child: Hint('Sizes must be 0–1000 mm.', color: C.danger)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _sizes == null ? null : () => Navigator.pop(context, (name, _sizes!)),
          child: const Text('Open in the slice editor'),
        ),
      ],
    );
  }
}
