// Logic behind the slice editor's helpers: quick profiles, setting help,
// scale to fit, unit fixes, comparing slices and sharing settings.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'settings.dart' as app;
import 'ui.dart';
import 'slicer.dart' show sliceGroups, sliceOptionError, SliceOption;

/// One-tap starting points: name → (what it's for, overrides).
const quickProfiles = <String, (String, Map<String, String>)>{
  'Draft': ('Fast and rough: test fits and prototypes.', {
    'layer_height': '0.28', 'wall_loops': '2', 'sparse_infill_density': '10', 'sparse_infill_pattern': 'grid',
    'top_shell_layers': '3', 'bottom_shell_layers': '3',
  }),
  'Standard': ('Everyday prints.', {
    'layer_height': '0.2', 'wall_loops': '2', 'sparse_infill_density': '15', 'sparse_infill_pattern': 'grid',
  }),
  'Fine': ('Smooth surfaces and small details.', {
    'layer_height': '0.12', 'wall_loops': '3', 'sparse_infill_density': '15', 'seam_position': 'back',
    'top_surface_pattern': 'monotonic',
  }),
  'Strong': ('Functional parts that take load.', {
    'layer_height': '0.2', 'wall_loops': '5', 'sparse_infill_density': '40', 'sparse_infill_pattern': 'gyroid',
    'top_shell_layers': '6', 'bottom_shell_layers': '5',
  }),
  'Vase': ('One continuous wall, no top: vases and lamp shades.', {
    'spiral_mode': '1', 'wall_loops': '1', 'sparse_infill_density': '0', 'top_shell_layers': '0',
    'bottom_shell_layers': '4',
  }),
};

/// Which quick profile [values] are exactly, or null.
String? matchingProfile(Map<String, String> values) {
  for (final e in quickProfiles.entries) {
    if (values.length == e.value.$2.length && e.value.$2.entries.every((x) => values[x.key] == x.value)) return e.key;
  }
  return null;
}

/// A line of help per slice setting, shown as its tooltip.
const sliceOptionHelp = <String, String>{
  'layer_height': 'Thinner layers look smoother but take longer.',
  'initial_layer_print_height': 'A thicker first layer sticks better on an uneven bed.',
  'wall_loops': 'More walls make parts stronger more than more infill does.',
  'top_shell_layers': 'Solid layers on top; too few and the infill shows through.',
  'bottom_shell_layers': 'Solid layers at the bottom.',
  'sparse_infill_density': 'How full the inside is. 15% suits most prints.',
  'sparse_infill_pattern': 'Gyroid is strong in every direction; grid is fast; lightning only holds up tops.',
  'seam_position': 'Where each layer starts. Back hides it; random spreads it out.',
  'ironing_type': 'Runs the hot nozzle over top surfaces to smooth them.',
  'line_width': 'Usually 100–120% of the nozzle.',
  'wall_generator': 'Arachne varies line width to fill thin parts; classic keeps it fixed.',
  'only_one_wall_top': 'Fewer walls on the top surface, so it looks cleaner.',
  'detect_thin_wall': 'Prints walls thinner than two lines instead of skipping them.',
  'top_surface_pattern': 'Monotonic gives the most even top.',
  'spiral_mode': 'Prints one continuous wall upwards: no seam, no infill, no top.',
  'fuzzy_skin': 'Jitters the outer wall for a textured grip finish.',
  'fuzzy_skin_thickness': 'How rough fuzzy skin is.',
  'support': 'Tree supports use less plastic and come off more easily.',
  'support_threshold_angle': 'Overhangs steeper than this (from vertical) get support.',
  'support_on_build_plate_only': 'Plate only avoids supports that start on the model.',
  'brim_type': 'A brim helps small or tall parts stay on the bed.',
  'brim_width': 'Wider brims hold better; 5 mm is a good start.',
  'support_top_z_distance': 'Gap between the support and the part: bigger comes off more easily.',
  'raft_layers': 'Prints on a raft: rarely needed on a good bed.',
  'skirt_loops': 'Lines around the part that prime the nozzle.',
  'enable_prime_tower': 'Needed for clean colour changes with several filaments.',
  'outer_wall_speed': 'The visible surface: slower looks better.',
  'inner_speed': 'Inner walls and infill: can go fast.',
  'top_surface_speed': 'Slower tops are smoother.',
  'initial_layer_speed': 'A slow first layer sticks better.',
  'travel_speed': 'Faster travel means less stringing.',
  'bridge_speed': 'Bridges need slow speed and full cooling.',
  'gap_infill_speed': 'Small gaps between walls.',
  'ironing_speed': 'Slow ironing is smoother.',
  'default_acceleration': 'Lower acceleration reduces ringing but slows the print.',
  'enable_overhang_speed': 'Slows down on overhangs so they curl less.',
  'enable_arc_fitting': 'Turns curves into G2/G3 arcs; needs [gcode_arcs] in Klipper.',
  'filament_flow_ratio': 'Fine-tune extrusion; use the flow calculators to find it.',
  'filament_max_volumetric_speed': 'Caps speed to what the hotend can melt.',
  'filament_retraction_length': 'Pulls filament back on travel to stop stringing.',
  'elefant_foot_compensation': 'Shrinks the first layer to cancel the bulge.',
  'xy_hole_compensation': 'Grows holes (positive) so screws fit.',
  'xy_contour_compensation': 'Grows or shrinks the outside of the part.',
  'infill_wall_overlap': 'How far infill reaches into the walls; more bonds better.',
  'nozzle_temperature': 'Hotter flows better and bonds layers; too hot strings.',
  'bed_temperature': 'Hotter sticks better; too hot gives elephant foot.',
  'fan_min_speed': 'Part fan on layers that print slowly enough.',
  'fan_max_speed': 'Part fan on short layers that need cooling.',
  'overhang_fan_speed': 'Fan on overhangs and bridges.',
  'close_fan_the_first_x_layers': 'No fan on the first layers helps them stick.',
  'slow_down_layer_time': 'Small layers slow down so they can cool.',
};

/// Largest uniform scale (a factor) at which a model of [size] (mm at
/// scale 1, x/y/z) fits [bed], with [margin] mm spare on each side of X/Y.
/// Tries the model turned 90° on the plate too.
double fitScale(List<double> size, List<double> bed, {double margin = 5}) {
  if (size.any((x) => x <= 0)) return 1;
  final bx = bed[0] - 2 * margin, by = bed[1] - 2 * margin;
  final a = math.min(bx / size[0], by / size[1]), b = math.min(bx / size[1], by / size[0]);
  return math.min(math.max(a, b), bed[2] / size[2]);
}

/// Scale factors to offer when a model's size looks like the wrong unit:
/// (label, factor). Empty for normal sizes.
List<(String, double)> unitFixes(List<double> size) {
  final big = size.reduce(math.max);
  if (big <= 0) return const [];
  return [
    if (big < 12) ('It\'s in inches (×25.4)', 25.4),
    if (big < 12) ('It\'s in cm (×10)', 10),
    if (big < 1) ('It\'s in metres (×1000)', 1000),
    if (big > 2000) ('Too big: scale ×0.1', 0.1),
  ];
}

/// "12 min faster · 4 g less" between two slicer results (null when there
/// is nothing to compare).
String? sliceDelta(Map<String, dynamic>? before, Map<String, dynamic> now) {
  if (before == null) return null;
  final t0 = (before['time'] as num?)?.toDouble(), t1 = (now['time'] as num?)?.toDouble();
  final g0 = (before['weight'] as num?)?.toDouble(), g1 = (now['weight'] as num?)?.toDouble();
  final parts = <String>[];
  if (t0 != null && t1 != null && t0 > 0) {
    final d = (t1 - t0) / 60;
    parts.add(d.abs() < 1 ? 'same time' : '${_mins(d.abs())} ${d < 0 ? 'faster' : 'slower'}');
  }
  if (g0 != null && g1 != null && g0 > 0) {
    final d = g1 - g0;
    parts.add(d.abs() < 0.5 ? 'same filament' : '${d.abs().toStringAsFixed(d.abs() < 10 ? 1 : 0)} g ${d < 0 ? 'less' : 'more'}');
  }
  return parts.isEmpty ? null : 'Than the last slice: ${parts.join(' · ')}';
}

String _mins(double m) => m >= 60 ? '${m ~/ 60} h ${(m % 60).round()} min' : '${m.round()} min';

/// Changed settings as JSON to share or keep.
String exportSettings(Map<String, String> values) => jsonEncode({'printerHubSlice': 1, 'values': values});

/// Settings from pasted text: the valid ones, and the keys skipped
/// (unknown setting or a value the editor wouldn't accept).
(Map<String, String>, List<String>) importSettings(String text) {
  Map<String, dynamic> raw;
  try {
    final d = jsonDecode(text.trim());
    raw = d is Map && d['values'] is Map ? (d['values'] as Map).cast<String, dynamic>() : (d as Map).cast<String, dynamic>();
  } catch (_) {
    return (const {}, const ['That isn\'t settings JSON']);
  }
  final opts = {for (final g in sliceGroups) for (final o in g.$3) o.key: o};
  final ok = <String, String>{}, skipped = <String>[];
  raw.forEach((k, v) {
    final o = opts[k];
    final s = '$v'.trim().replaceAll(',', '.');
    if (o == null || !_valid(o, s)) {
      skipped.add(k);
    } else {
      ok[k] = s;
    }
  });
  return (ok, skipped);
}

bool _valid(SliceOption o, String v) =>
    o.choices != null ? o.choices!.any((c) => c.$1 == v) : (v.isNotEmpty && sliceOptionError(o, v) == null);

/// Slice option keys whose label, key, group or help mention [q].
// Words from other slicers (Cura, Prusa) for the same settings.
const _sliceSynonyms = {
  'perimeters': 'wall',
  'perimeter': 'wall',
  'shells': 'wall',
  'shell': 'wall',
  'adhesion': 'brim',
  'bed adhesion': 'brim',
  'mouse ears': 'brim',
  'cooling fan': 'fan',
  'part cooling': 'fan',
};

Set<String> searchSliceOptions(String q) {
  final raw = q.trim().toLowerCase();
  final t = _sliceSynonyms[raw] ?? raw;
  return {
    for (final g in sliceGroups)
      for (final o in g.$3)
        if (t.isEmpty ||
            o.label.toLowerCase().contains(t) ||
            o.key.replaceAll('_', ' ').contains(t) ||
            (sliceOptionHelp[o.key] ?? '').toLowerCase().contains(t) ||
            g.$1.toLowerCase().contains(t))
          o.key,
  };
}

/// What the placed model looks like to the plate: (area touching the plate
/// mm², area of overhangs past 45° mm², footprint x, footprint y, height).
/// O(triangles), no edge map, so it can run on every placement change.
(double, double, double, double, double) placedShape(List<double> v) {
  if (v.length < 9) return (0, 0, 0, 0, 0);
  var lo = [double.infinity, double.infinity, double.infinity], hi = [-double.infinity, -double.infinity, -double.infinity];
  for (var i = 0; i < v.length; i++) {
    lo[i % 3] = math.min(lo[i % 3], v[i]);
    hi[i % 3] = math.max(hi[i % 3], v[i]);
  }
  var base = 0.0, over = 0.0;
  for (var t = 0; t + 8 < v.length; t += 9) {
    final ux = v[t + 3] - v[t], uy = v[t + 4] - v[t + 1], uz = v[t + 5] - v[t + 2];
    final wx = v[t + 6] - v[t], wy = v[t + 7] - v[t + 1], wz = v[t + 8] - v[t + 2];
    final nx = uy * wz - uz * wy, ny = uz * wx - ux * wz, nz = ux * wy - uy * wx;
    final a2 = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (a2 < 1e-9) continue;
    final maxZ = math.max(v[t + 2], math.max(v[t + 5], v[t + 8]));
    if (nz / a2 < -0.99 && maxZ < lo[2] + 0.05) {
      base += a2 / 2;
    } else if (nz / a2 < -math.sqrt1_2 && maxZ > lo[2] + 0.2) {
      over += a2 / 2;
    }
  }
  return (base, over, hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]);
}

/// Advice before slicing, from the placed shape and the chosen settings.
List<String> placementAdvice((double, double, double, double, double) shape, Map<String, String> values) {
  final (base, over, x, y, h) = shape;
  final supportsOn = values['support'] != null && values['support'] != 'off';
  final brim = values['brim_type'];
  return [
    if (over > 100 && !supportsOn)
      'About ${(over / 100).round()} cm² overhangs past 45°: turn on supports (Supports group), or turn the model.',
    if (h > 0 && math.min(x, y) > 0 && h / math.min(x, y) > 4 && brim != 'outer_only' && brim != 'brim_ears')
      'Tall and thin (${(h / math.min(x, y)).toStringAsFixed(1)}:1): add a brim so it doesn\'t wobble loose.',
    if (x * y > 0 && base < 50 && base < x * y * 0.05)
      'Only ${base.round()} mm² touches the plate: lay it on a flat face, or add a brim or supports.',
  ];
}

/// The outward normal of the biggest flat area of [v] (triangles grouped
/// by direction, to about 2°), to lay that face on the plate; null if none.
(double, double, double)? largestFlatNormal(List<double> v) {
  final area = <(int, int, int), double>{};
  final sum = <(int, int, int), (double, double, double)>{};
  for (var t = 0; t + 8 < v.length; t += 9) {
    final ux = v[t + 3] - v[t], uy = v[t + 4] - v[t + 1], uz = v[t + 5] - v[t + 2];
    final wx = v[t + 6] - v[t], wy = v[t + 7] - v[t + 1], wz = v[t + 8] - v[t + 2];
    final nx = uy * wz - uz * wy, ny = uz * wx - ux * wz, nz = ux * wy - uy * wx;
    final a2 = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (a2 < 1e-9) continue;
    final k = ((nx / a2 * 30).round(), (ny / a2 * 30).round(), (nz / a2 * 30).round());
    area[k] = (area[k] ?? 0) + a2 / 2;
    final s = sum[k] ?? (0, 0, 0);
    sum[k] = (s.$1 + nx, s.$2 + ny, s.$3 + nz);
  }
  if (area.isEmpty) return null;
  final best = area.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  final (x, y, z) = sum[best]!;
  final l = math.sqrt(x * x + y * y + z * z);
  return l == 0 ? null : (x / l, y / l, z / l);
}

/// Centres for [n] copies of a [w] × [d] mm part in a grid on [bed], [gap]
/// apart and [margin] from the edges, grid centred on the bed; the squarest
/// grid that fits, or null when none does.
List<(double, double)>? arrangeCopies(int n, double w, double d, List<double> bed, {double gap = 5, double margin = 5}) {
  if (n < 1 || w <= 0 || d <= 0) return null;
  final roomX = bed[0] - 2 * margin, roomY = bed[1] - 2 * margin;
  (int, int)? best;
  for (var cols = 1; cols <= n; cols++) {
    final rows = (n / cols).ceil();
    if (cols * w + (cols - 1) * gap > roomX + 1e-9 || rows * d + (rows - 1) * gap > roomY + 1e-9) continue;
    if (best == null || (cols - rows).abs() < (best.$1 - best.$2).abs()) best = (cols, rows);
  }
  if (best == null) return null;
  final (cols, rows) = best;
  final x0 = bed[0] / 2 - (cols * w + (cols - 1) * gap) / 2 + w / 2;
  final y0 = bed[1] / 2 - (rows * d + (rows - 1) * gap) / 2 + d / 2;
  return [for (var i = 0; i < n; i++) (x0 + (i % cols) * (w + gap), y0 + (i ~/ cols) * (d + gap))];
}

/// A rough print time before slicing: [grams] at an average flow of
/// [flow] mm³/s (everyday prints average about 6–10). Seconds.
double roughPrintSeconds(double grams, double density, {double flow = 8}) =>
    density <= 0 || flow <= 0 ? 0 : grams / density * 1000 / flow;

/// Centres for parts of sizes [sizes] (w, d) packed in rows on [bed],
/// [gap] apart and [margin] from the edges, the whole layout centred.
/// Order kept. Null when they don't fit.
/// ponytail: shelf packing (rows of parts, tallest first in each row's
/// height); fine for a handful of parts, not an optimal nest.
List<(double, double)>? packParts(List<(double, double)> sizes, List<double> bed, {double gap = 5, double margin = 5}) {
  if (sizes.isEmpty || sizes.any((s) => s.$1 <= 0 || s.$2 <= 0)) return null;
  final roomX = bed[0] - 2 * margin, roomY = bed[1] - 2 * margin;
  final order = [for (var i = 0; i < sizes.length; i++) i]..sort((a, b) => sizes[b].$2.compareTo(sizes[a].$2));
  final pos = List<(double, double)?>.filled(sizes.length, null);
  var x = 0.0, y = 0.0, rowD = 0.0, widest = 0.0;
  for (final i in order) {
    final (w, d) = sizes[i];
    if (w > roomX + 1e-9) return null;
    if (x > 0 && x + w > roomX + 1e-9) {
      y += rowD + gap;
      x = 0;
      rowD = 0;
    }
    pos[i] = (x + w / 2, y + d / 2);
    x += w + gap;
    widest = math.max(widest, x - gap);
    rowD = math.max(rowD, d);
  }
  final total = y + rowD;
  if (total > roomY + 1e-9) return null;
  final ox = bed[0] / 2 - widest / 2, oy = bed[1] / 2 - total / 2;
  return [for (final p in pos) (ox + p!.$1, oy + p.$2)];
}

/// Triangle soups joined into one.
Float32List joinSoups(List<Float32List> parts) {
  final out = Float32List(parts.fold(0, (n, p) => n + p.length));
  var o = 0;
  for (final p in parts) {
    out.setAll(o, p);
    o += p.length;
  }
  return out;
}

/// Remembers a finished slice of [model] (newest first, 30 kept in all).
void rememberSlice(String model, String printer, Map<String, dynamic> result, {Map<String, String> settings = const {}}) {
  app.settings.setJsonList('slice.recent', [
    {
      'model': model,
      'printer': printer,
      'at': DateTime.now().millisecondsSinceEpoch,
      'time': result['time'],
      'weight': result['weight'],
      'settings': settings,
    },
    ...app.settings.jsonList('slice.recent'),
  ].take(30).toList());
}

/// Earlier slices of [model], newest first.
List<Map<String, dynamic>> recentSlices(String model) =>
    [for (final x in app.settings.jsonList('slice.recent')) if (x['model'] == model) x];

/// Every keyboard shortcut in the slicing and G-code screens: (where, keys, what).
const toolShortcuts = [
  ('Slice editor', '⌘/Ctrl + Enter', 'Slice'),
  ('Slice editor', '⌘/Ctrl + Z, ⇧ + ⌘/Ctrl + Z', 'Undo, redo placement'),
  ('Slice editor', '⌘/Ctrl + R', 'Turn the model 90°'),
  ('3D view', '← → ↑ ↓', 'Turn the view'),
  ('3D view', '+ / −', 'Zoom'),
  ('3D view', 'F, 0', 'Zoom to the model, reset the view'),
  ('3D view', '1–5', 'Top, front, right, left, angled'),
  ('3D view', 'M, W, O, H, B', 'Measure, wireframe, overhangs, colour by height, size box'),
  ('Layer viewer', '↑ ↓ (⇧ for 10), Page Up / Down', 'Next or previous layer'),
  ('Layer viewer', 'Home / End', 'First or last layer'),
  ('Layer viewer', '1–9', 'Jump to 10–90% of the height'),
  ('Layer viewer', '⇧ + scroll', 'Step through layers (plain scroll zooms)'),
  ('Layer viewer', 'Space', 'Play or stop'),
  ('Layer viewer', 'T, ⇧ + T', 'Next or previous colour change'),
  ('Layer viewer', 'F, S, R, L, M, V', 'Feature colours, speed colours, travel, layers below, measure, side view'),
  ('G-code inspector', '⌘/Ctrl + O, ⌘/Ctrl + S', 'Open a file, save the report'),
  ('G-code inspector', '⌘/Ctrl + F', 'Find in the file'),
  ('Calculators', '⌘/Ctrl + F', 'Search'),
  ('Calculators', '↑ ↓ (⇧ for ten steps)', 'Step the number in a field'),
  ('Materials, problems, G-code reference', '⌘/Ctrl + F, Esc', 'Search; Esc clears, then leaves the field'),
];

/// The shortcuts sheet.
Future<void> showSlicerShortcuts(BuildContext context) => showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
          Text('Keyboard shortcuts', style: T.heading),
          for (final (i, (where, keys, what)) in toolShortcuts.indexed) ...[
            if (i == 0 || toolShortcuts[i - 1].$1 != where)
              Padding(padding: const EdgeInsets.only(top: 12), child: ToolSection(where)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(child: Text(what)),
                Text(keys, style: mono.copyWith(fontSize: 12)),
              ]),
            ),
          ],
        ]),
      ),
    );

/// Volume (mm³, absolute) and surface (mm²) of a triangle soup, in one pass.
(double, double) volumeAndArea(List<double> v) {
  var vol = 0.0, area = 0.0;
  for (var t = 0; t + 8 < v.length; t += 9) {
    final ax = v[t], ay = v[t + 1], az = v[t + 2], bx = v[t + 3], by = v[t + 4], bz = v[t + 5];
    final cx = v[t + 6], cy = v[t + 7], cz = v[t + 8];
    vol += (ax * (by * cz - bz * cy) - ay * (bx * cz - bz * cx) + az * (bx * cy - by * cx)) / 6;
    final ux = bx - ax, uy = by - ay, uz = bz - az, wx = cx - ax, wy = cy - ay, wz = cz - az;
    final nx = uy * wz - uz * wy, ny = uz * wx - ux * wz, nz = ux * wy - uy * wx;
    area += math.sqrt(nx * nx + ny * ny + nz * nz) / 2;
  }
  return (vol.abs(), area);
}

/// Rough grams of a print at 15% infill from its volume and surface.
double roughGrams(double volume, double area, double density) {
  final shell = math.min(volume, area * 1.2);
  return (shell + (volume - shell) * 0.15) / 1000 * density;
}

/// A plain next step for a slicing error, or null when there's nothing
/// better to say than the error itself.
// ponytail: keyword match on the message; add cases as real errors show up.
String? sliceErrorHint(String error) {
  final e = error.toLowerCase();
  if (e.contains('connection refused') ||
      e.contains('failed host lookup') ||
      e.contains('timed out') ||
      e.contains('socketexception') ||
      e.contains('network is unreachable')) {
    return 'The slicer on the hub isn\'t answering. Check the hub is on and on this network, then try again.';
  }
  if (e.contains('empty') && e.contains('layer') || e.contains('nothing to print') || e.contains('no object')) {
    return 'Nothing ended up on the plate. Check the model sits on the plate and inside the bed, then slice again.';
  }
  if (e.contains('outside') || e.contains('out of bed') || e.contains('exceed')) {
    return 'Part of the model is outside the printable area. Try "Fill the bed" (it also scales a model down to fit), or scale it down.';
  }
  if (e.contains('invalid') || e.contains('out of range') || e.contains('setting')) {
    return 'A setting may be the cause. Undo recent changes, or go back to the profile values, and slice again.';
  }
  if (e.contains('non-manifold') || e.contains('manifold') || e.contains('repair')) {
    return 'The mesh has problems. Open the Model check and repair the file in your CAD tool or slicer.';
  }
  return null;
}

/// "about 120 layers of 0.2 mm" for a model [height] mm tall, using the
/// layer height override in [values] (else the usual 0.2 mm).
String layerCountText(double height, Map<String, String> values) {
  final lh = double.tryParse(values['layer_height'] ?? '');
  final first = double.tryParse(values['initial_layer_print_height'] ?? '') ?? lh ?? 0.2;
  final h = lh != null && lh > 0 ? lh : 0.2;
  if (height <= 0) return '';
  final n = height <= first ? 1 : 1 + ((height - first) / h).ceil();
  return 'about $n ${n == 1 ? 'layer' : 'layers'} of ${fmtLayer(h)} mm${lh == null ? ' (the usual height)' : ''}';
}

String fmtLayer(double v) => v.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+$'), '');

/// Slice settings in words: "Layer height 0.12 mm, Supports Tree".
String settingsInWords(Map<String, String> values) {
  final all = {for (final g in sliceGroups) for (final o in g.$3) o.key: o};
  return [
    for (final MapEntry(:key, :value) in values.entries)
      if (all[key] case final o?)
        '${o.label} ${o.choices?.where((c) => c.$1 == value).firstOrNull?.$2 ?? '$value${o.unit.isEmpty ? '' : ' ${o.unit}'}'}'
      else
        '$key $value',
  ].join(', ');
}

/// A section title inside a tools screen, in the studio style: sentence
/// case, title weight, with a small muted icon.
// ponytail: local until ui.dart grows a shared one; then swap the body.
class ToolSection extends StatelessWidget {
  final String text;
  final IconData? icon;
  final Widget? trailing;
  const ToolSection(this.text, {super.key, this.icon, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          if (icon != null) ...[Icon(icon, size: 18, color: C.muted), const SizedBox(width: 8)],
          Expanded(child: Text(text, style: T.title.copyWith(fontSize: 16, fontWeight: FontWeight.w600))),
          ?trailing,
        ]),
      );
}

/// A group of chips on one row that scrolls sideways (the studio rule:
/// choice groups never wrap into a lonely second line).
// ponytail: local until ui.dart's one-row chip helper lands; then swap.
class ChipRow extends StatelessWidget {
  final List<Widget> children;
  final double spacing;
  const ChipRow({super.key, required this.children, this.spacing = 8});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final (i, c) in children.indexed) ...[if (i > 0) SizedBox(width: spacing), c],
        ]),
      );
}

/// A leading icon in the studio list style: a 36 px rounded square on
/// surfaceHi with a muted 20 px icon.
// ponytail: local until ui.dart's list row lands; then swap.
class IconSquare extends StatelessWidget {
  final IconData icon;
  const IconSquare(this.icon, {super.key});

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: C.surfaceHi, borderRadius: BorderRadius.circular(R.md)),
        child: Icon(icon, size: 20, color: C.muted),
      );
}

