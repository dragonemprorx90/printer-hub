// Model check: size, volume, weight and mesh problems of an STL, worked out
// on the device before slicing. The sheet is shown from the slice editor.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'mesh.dart';
import 'tools_materials.dart';
import 'tools_slice_tools.dart' show roughPrintSeconds;
import 'ui.dart';

class MeshStats {
  final int triangles, degenerate, openEdges, overusedEdges;
  final List<double> min, max;

  /// mm³ (signed sum: negative means the normals point inwards).
  final double volume;

  /// mm².
  final double area;

  /// mm² of downward-facing surface steeper than 45° off vertical, above
  /// the bottom: a rough "needs support" area.
  final double overhangArea;
  const MeshStats(
    this.triangles,
    this.degenerate,
    this.openEdges,
    this.overusedEdges,
    this.min,
    this.max,
    this.volume,
    this.area,
    this.overhangArea,
  );

  List<double> get size => [for (var i = 0; i < 3; i++) max[i] - min[i]];
  bool get watertight => openEdges == 0 && overusedEdges == 0;
  bool get insideOut => volume < 0;

  /// Grams if printed solid in [m].
  double solidGrams(Filament m) => volume.abs() / 1000 * m.density;

  /// Rough grams for a normal print: walls and skins plus [infill] (0..1).
  /// ponytail: shell ≈ area × 1.2 mm; good to ±25% for everyday parts.
  double printGrams(Filament m, {double infill = 0.15, double shell = 1.2}) {
    final v = volume.abs();
    final shellV = math.min(v, area * shell);
    return (shellV + (v - shellV) * infill) / 1000 * m.density;
  }
}

/// Works out [MeshStats] for a triangle soup (9 floats per triangle).
MeshStats meshStats(Mesh m) {
  final v = m.v;
  final lo = [double.infinity, double.infinity, double.infinity];
  final hi = [-double.infinity, -double.infinity, -double.infinity];
  var vol = 0.0, area = 0.0, over = 0.0;
  var degenerate = 0;
  final edges = <(int, int, int, int, int, int), int>{};
  // ponytail: vertices welded on a 1 µm grid; exact-duplicate exporters
  // (all STL writers) line up, near-misses count as open edges.
  int q(double x) => (x * 1000).round();
  for (var i = 0; i < v.length; i++) {
    lo[i % 3] = math.min(lo[i % 3], v[i]);
    hi[i % 3] = math.max(hi[i % 3], v[i]);
  }
  for (var t = 0; t + 8 < v.length; t += 9) {
    final ax = v[t], ay = v[t + 1], az = v[t + 2];
    final bx = v[t + 3], by = v[t + 4], bz = v[t + 5];
    final cx = v[t + 6], cy = v[t + 7], cz = v[t + 8];
    // Signed volume of the tetrahedron with the origin.
    vol += (ax * (by * cz - bz * cy) - ay * (bx * cz - bz * cx) + az * (bx * cy - by * cx)) / 6;
    final ux = bx - ax, uy = by - ay, uz = bz - az, wx = cx - ax, wy = cy - ay, wz = cz - az;
    final nx = uy * wz - uz * wy, ny = uz * wx - ux * wz, nz = ux * wy - uy * wx;
    final a2 = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (a2 < 1e-9) {
      degenerate++;
      continue;
    }
    area += a2 / 2;
    final maxZ = math.max(az, math.max(bz, cz));
    // Facing down by more than 45° from vertical, and not lying flat on the
    // plate (a ramp that starts at the plate still overhangs).
    if (nz / a2 < -math.sqrt1_2 && maxZ > lo[2] + 0.2) over += a2 / 2;
    final p = [(q(ax), q(ay), q(az)), (q(bx), q(by), q(bz)), (q(cx), q(cy), q(cz))];
    for (var k = 0; k < 3; k++) {
      final a = p[k], b = p[(k + 1) % 3];
      // Undirected edge key, smaller point first.
      final first = a.$1 < b.$1 || (a.$1 == b.$1 && (a.$2 < b.$2 || (a.$2 == b.$2 && a.$3 <= b.$3)));
      final e = first ? (a.$1, a.$2, a.$3, b.$1, b.$2, b.$3) : (b.$1, b.$2, b.$3, a.$1, a.$2, a.$3);
      edges[e] = (edges[e] ?? 0) + 1;
    }
  }
  var open = 0, overused = 0;
  for (final n in edges.values) {
    if (n == 1) open++;
    if (n > 2) overused++;
  }
  if (v.isEmpty) {
    return const MeshStats(0, 0, 0, 0, [0, 0, 0], [0, 0, 0], 0, 0, 0);
  }
  return MeshStats(m.triangles, degenerate, open, overused, lo, hi, vol, area, over);
}

/// Plain-language findings for [s] on a bed of [bed] (x, y, z).
List<String> meshAdvice(MeshStats s, {List<double>? bed}) {
  final size = s.size;
  return [
    if (s.triangles == 0) 'The file has no triangles.',
    if (s.insideOut) 'The surface points inwards (inside out). Most slicers fix it; if not, flip the normals.',
    if (s.openEdges > 0) '${s.openEdges} open edges: the model has holes. Orca usually repairs small ones.',
    if (s.overusedEdges > 0) '${s.overusedEdges} edges shared by more than two faces: overlapping parts.',
    if (s.degenerate > 0) '${s.degenerate} zero-area triangles (harmless, just untidy).',
    if (size.every((x) => x < 2) && s.triangles > 0)
      'Under 2 mm in every direction: it was probably exported in metres or inches. Scale it up.',
    if (bed != null && bed.length >= 3 && (size[2] > bed[2] || math.min(size[0], size[1]) > math.min(bed[0], bed[1])))
      'Bigger than the printer: scale it down or split it.',
    if (s.triangles > 500000)
      '${(s.triangles / 1000).round()}k triangles: a heavy file. It slices fine, but the 3D view draws a lighter copy while you turn it.',
    if (needsSupports(s))
      'About ${(s.overhangArea / 100).round()} cm² overhangs past 45°: it will likely need supports.',
  ];
}

/// Enough overhang past 45° that it will likely need supports.
bool needsSupports(MeshStats s) => s.overhangArea > s.area * 0.05 && s.overhangArea > 100;

/// The model check as a bottom sheet. [onSupports], when given, adds a
/// button to turn supports on when the model needs them.
Future<void> showModelCheck(
  BuildContext context,
  String name,
  Mesh mesh, {
  List<double>? bed,
  VoidCallback? onSupports,
}) {
  final s = meshStats(mesh);
  final advice = meshAdvice(s, bed: bed);
  // Weights and time in the material you pick (PLA to start).
  const choices = ['PLA', 'PETG', 'ABS', 'ASA', 'TPU', 'PA12', 'PC'];
  var mat = findMaterial('PLA')!;
  String n(double v, [int dp = 1]) => v.toStringAsFixed(dp);
  List<(String, String)> rowsFor(Filament pla) => [
    ('Size', '${n(s.size[0])} × ${n(s.size[1])} × ${n(s.size[2])} mm'),
    ('Triangles', '${s.triangles}'),
    ('Volume', '${n(s.volume.abs() / 1000, 2)} cm³'),
    ('Surface', '${n(s.area / 100, 1)} cm²'),
    ('Solid ${pla.name}', '${n(s.solidGrams(pla), 0)} g'),
    ('Typical print (15% infill)', '~${n(s.printGrams(pla), 0)} g ${pla.name}'),
    // ponytail: same rough flow-based guess as the slice editor; slicing gives the real time.
    ('Rough print time', '~${fmtDuration(roughPrintSeconds(s.printGrams(pla), pla.density))}'),
    (
      'Overhangs past 45°',
      '${n(s.overhangArea / 100, 1)} cm² (${n(s.area > 0 ? s.overhangArea / s.area * 100 : 0, 0)}% of the surface)',
    ),
    ('Watertight', s.watertight ? 'Yes' : 'No'),
  ];
  return showModalBottomSheet(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) {
        final rows = rowsFor(mat);
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text('Model check', style: T.heading),
              Text(
                name,
                style: T.small.copyWith(color: C.muted),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 12),
              if (advice.isEmpty) Hint('Looks clean: closed, the right way out, and a sensible size.', color: C.accent),
              for (final a in advice) Hint(a),
              if (onSupports != null && needsSupports(s))
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.tonalIcon(
                    onPressed: () {
                      onSupports();
                      Navigator.pop(ctx);
                      toast(context, 'Tree supports on for this slice');
                    },
                    icon: const Icon(Icons.park_outlined, size: 18),
                    label: const Text('Turn on tree supports'),
                  ),
                ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final c in choices)
                    if (findMaterial(c) case final f?)
                      ChoiceChip(
                        label: Text(c),
                        selected: mat.name == f.name,
                        onSelected: (_) => setSheet(() => mat = f),
                      ),
                ],
              ),
              const SizedBox(height: 8),
              for (final (k, v) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(k, style: T.small.copyWith(color: C.muted)),
                      ),
                      SelectableText(v),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(text: [name, for (final (k, v) in rows) '$k: $v', ...advice].join('\n')),
                    );
                    toast(ctx, 'Copied');
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy'),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}
