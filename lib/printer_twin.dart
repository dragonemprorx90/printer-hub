import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:io' show Platform;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show KeyDownEvent, KeyRepeatEvent, LogicalKeyboardKey, rootBundle;

import 'gcode.dart';
import 'mesh.dart';
import 'moonraker.dart';
import 'orca_link.dart' show orcaModel;

import 'package:twin3d/twin3d.dart';

import 'twin_raster.dart';
import 'ui.dart';

/// Half the vertical field of view of the live 3D view: a narrow lens (~30°)
/// from further back, like the approved renders, so printers don't bend like a
/// wide-angle photo.
const twinHalfFov = 0.26;

/// Live 3D view of a printer: its model with the toolhead, gantry and bed placed
/// from the live status, and the job drawn on the bed up to the current height.
/// Built from the printer's data, not the camera.
///
/// The models (`assets/printers/ID/`) come in moving groups, bed centre origin,
/// bed top z 0: static (frame), bed (moves in Z), gantry (follows the head's Y)
/// and head (nozzle tip at its origin). Made by work/twin/export.py.
class TwinModel {
  final Float32List frame, bed, gantry, head;
  final List<double> size; // printable x, y, z (mm)
  final double tipZ; // nozzle tip height in the model, above the bed at rest

  /// Per-triangle colour of each group (ARGB; 0 = the group's own colour, which
  /// glows with heat). The alpha byte marks the material: [shellA] covers that go
  /// see-through in the cutaway view, [glassA] glass that is always see-through,
  /// [insideA] inner parts drawn only in the cutaway view.
  final Uint32List? frameTint, bedTint, gantryTint, headTint;

  /// Smooth-shading normals per triangle corner (int8 x 9, scaled by 127), from
  /// the export's `.nrm` files. Null: flat shading.
  final Int8List? frameNormals, bedNormals, gantryNormals, headNormals;

  /// Size of the whole printer (largest side of its frame, mm); 0 if unknown.
  final double span;

  /// How big the camera has to frame: the whole printer body, or (plain models)
  /// the bed and nozzle height.
  double get viewSize => math.max(span, [size[0], size[1], tipZ + 200].reduce(math.max));
  // Same codes as twin_raster.dart. darkGlassA: dark smoked glass (the U1 door).
  static const shellA = rasterShell, glassA = rasterGlass, insideA = rasterInside, decalA = rasterDecal;
  static const darkGlassA = rasterDarkGlass; // insideA: only drawn in the cutaway view
  TwinModel(
    this.frame,
    this.bed,
    this.gantry,
    this.head,
    this.size,
    this.tipZ, {
    this.frameTint,
    this.bedTint,
    this.gantryTint,
    this.headTint,
    this.frameNormals,
    this.bedNormals,
    this.gantryNormals,
    this.headNormals,
    this.span = 0,
    Float32List? door,
    this.doorTint,
    this.doorNormals,
    this.doorHinge,
    this.filamentRuns = const [],
    this.parkedRuns = const [],
    this.headBodyRuns = const [],
  }) : door = door ?? _noDoor;

  /// Spools on the frame: (first triangle, count, filament slot). Painted with
  /// the colour loaded in that slot by [withLive].
  final List<(int, int, int)> filamentRuns;

  /// Toolheads parked in their docks on the frame: (first triangle, count, tool).
  final List<(int, int, int)> parkedRuns;

  /// The toolhead body on the carriage (head group): hidden when all are parked.
  final List<(int, int, int)> headBodyRuns;

  /// Whether the live state changes anything on this model.
  bool get hasLiveParts => filamentRuns.isNotEmpty || parkedRuns.isNotEmpty || headBodyRuns.isNotEmpty;

  /// This model as the printer is now: each spool painted the colour of its slot
  /// ([colors][slot], 0xRRGGBB; null keeps the model's own colour), and toolhead
  /// [picked] on the carriage (its dock empty), or none: all four docked and the
  /// carriage bare.
  TwinModel withLive(List<int?> colors, int? picked) {
    if (!hasLiveParts) return this;
    var t = frameTint;
    if (t != null && filamentRuns.isNotEmpty) {
      t = Uint32List.fromList(t);
      for (final (start, n, slot) in filamentRuns) {
        final c = slot < colors.length ? colors[slot] : null;
        if (c != null) t.fillRange(start, start + n, 0xFF000000 | (c & 0xFFFFFF));
      }
    }
    // Hidden parts: their triangles collapse to a point, which draws nothing.
    Float32List hide(Float32List v, Iterable<(int, int, int)> runs) {
      final out = Float32List.fromList(v);
      for (final (start, n, _) in runs) {
        out.fillRange(start * 9, (start + n) * 9, 0);
      }
      return out;
    }

    final docked = [for (final r in parkedRuns) if (r.$3 == picked) r];
    return TwinModel(docked.isEmpty ? frame : hide(frame, docked), bed, gantry,
        picked == null && headBodyRuns.isNotEmpty ? hide(head, headBodyRuns) : head, size, tipZ,
        frameTint: t, bedTint: bedTint, gantryTint: gantryTint, headTint: headTint,
        frameNormals: frameNormals, bedNormals: bedNormals, gantryNormals: gantryNormals, headNormals: headNormals,
        span: span, door: door, doorTint: doorTint, doorNormals: doorNormals, doorHinge: doorHinge,
        filamentRuns: filamentRuns, parkedRuns: parkedRuns, headBodyRuns: headBodyRuns);
  }

  static final _noDoor = Float32List(0);

  /// The door (glass, frame, handle or the user's knob), swung about [doorHinge]
  /// (x, y of its vertical hinge line) by the door button. Empty if none.
  final Float32List door;
  final Uint32List? doorTint;
  final Int8List? doorNormals;
  final List<double>? doorHinge;
  bool get hasDoor => door.isNotEmpty && doorHinge != null;

  /// The groups for the depth-buffered renderer, in the painter's order.
  List<RasterGroup> get rasterGroups => [
    RasterGroup(frame, frameNormals, frameTint),
    RasterGroup(bed, bedNormals, bedTint),
    RasterGroup(gantry, gantryNormals, gantryTint),
    RasterGroup(head, headNormals, headTint),
    RasterGroup(door, doorNormals, doorTint),
  ];

  /// A plain plate and a nozzle cone for printers without a model (plotter, others).
  factory TwinModel.plain(List<double> size) =>
      TwinModel(Float32List(0), _plate(size), Float32List(0), _cone(), size, math.max(60, size[2] * 0.6));

  static final _cache = <String, Future<TwinModel?>>{};

  /// Which bundled model fits this printer, if any.
  static String? idFor(MoonrakerClient c) {
    if (c.isSnapmaker) return 'u1';
    return (orcaModel(c)['model'] ?? '').contains('K2 Plus') ? 'k2plus' : null;
  }

  static Future<TwinModel?> load(String id) => _cache.putIfAbsent(id, () async {
    try {
      // Parsed off the UI thread, so opening the printer page doesn't freeze.
      Future<Float32List> part(String p) async =>
          compute(_stlTriangles, (await rootBundle.load('assets/printers/$id/$p.stl')).buffer.asUint8List());
      final meta = jsonDecode(await rootBundle.loadString('assets/printers/$id/meta.json')) as Map;
      final parts = (meta['parts'] as Map?) ?? const {};
      final (st, bd, ga, hd) = (await part('static'), await part('bed'), await part('gantry'), await part('head'));
      final bed = meta['bed'] as List;
      bedTopToZero(bd, (bed[0] as num).toDouble(), (bed[1] as num).toDouble());
      Float32List? dr;
      try {
        dr = parts.containsKey('door') ? await part('door') : null;
      } catch (_) {} // an older asset without a door
      Future<Int8List?> normals(String p, Float32List v) async {
        try {
          final b = (await rootBundle.load('assets/printers/$id/$p.nrm')).buffer.asInt8List();
          return b.length == v.length ? b : null; // 9 per triangle, else an older asset
        } catch (_) {
          return null;
        }
      }

      return TwinModel(
        st,
        bd,
        ga,
        hd,
        [for (final v in meta['bed'] as List) (v as num).toDouble()],
        (meta['tipZ'] as num).toDouble(),
        frameTint: partTints(parts['static'] as List?, st.length ~/ 9),
        bedTint: partTints(parts['bed'] as List?, bd.length ~/ 9),
        gantryTint: partTints(parts['gantry'] as List?, ga.length ~/ 9),
        headTint: partTints(parts['head'] as List?, hd.length ~/ 9),
        frameNormals: await normals('static', st),
        bedNormals: await normals('bed', bd),
        gantryNormals: await normals('gantry', ga),
        headNormals: await normals('head', hd),
        door: dr,
        doorTint: dr == null ? null : partTints(parts['door'] as List?, dr.length ~/ 9),
        doorNormals: dr == null ? null : await normals('door', dr),
        doorHinge: (meta['doorHinge'] as List?)?.map((v) => (v as num).toDouble()).toList(),
        filamentRuns: parseFlagRuns(parts['static'] as List?, 'f'),
        parkedRuns: parseFlagRuns(parts['static'] as List?, 'p'),
        headBodyRuns: parseFlagRuns(parts['head'] as List?, 'h'),
        span: () {
          final (lo, hi) = meshBounds(st);
          return [for (var k = 0; k < 3; k++) hi[k] - lo[k]].reduce(math.max);
        }(),
      );
    } catch (_) {
      return null;
    }
  });
}

Float32List _stlTriangles(Uint8List b) => parseStl(b).v;

/// Per-triangle colours from meta.json runs `[faces, "RRGGBB" | null, flags]`
/// (flags: s = shell, g = glass). Null when there are no runs or they don't
/// match the triangle count (an older asset): the group keeps one colour.
@visibleForTesting
Uint32List? partTints(List? runs, int tris) {
  if (runs == null || runs.isEmpty) return null;
  final out = Uint32List(tris);
  var i = 0;
  for (final r in runs.cast<List>()) {
    final n = (r[0] as num).toInt();
    final hex = r[1] as String?;
    final f = r.length > 2 ? r[2] as String : '';
    final a = f.contains('d')
        ? TwinModel.decalA
        : f.contains('G')
        ? TwinModel.darkGlassA
        : f.contains('g')
        ? TwinModel.glassA
        : f.contains('s')
        ? TwinModel.shellA
        : f.contains('i')
        ? TwinModel.insideA
        : 0xFF;
    final v = hex == null ? 0 : (a << 24) | (int.parse(hex, radix: 16) & 0xFFFFFF);
    if (i + n > tris) return null;
    out.fillRange(i, i + n, v);
    i += n;
  }
  return i == tris ? out : null;
}

/// Runs in meta.json whose flags have [letter] (fN: spool fed into toolhead N,
/// pN: toolhead N in its dock, h: the toolhead body on the carriage) as (first
/// triangle, count, N; -1 without a number).
@visibleForTesting
List<(int, int, int)> parseFlagRuns(List? runs, String letter) {
  final out = <(int, int, int)>[];
  final re = RegExp('$letter(\\d?)');
  var i = 0;
  for (final r in (runs ?? const []).cast<List>()) {
    final n = (r[0] as num).toInt();
    final m = re.firstMatch(r.length > 2 ? r[2] as String : '');
    if (m != null) out.add((i, n, int.tryParse(m.group(1)!) ?? -1));
    i += n;
  }
  return out;
}

Float32List _plate(List<double> s) {
  final (w, d) = (s[0] / 2, s[1] / 2);
  return Float32List.fromList([-w, -d, 0, w, -d, 0, w, d, 0, -w, -d, 0, w, d, 0, -w, d, 0]);
}

Float32List _cone() {
  final out = <double>[];
  for (var i = 0; i < 12; i++) {
    final a = i * math.pi / 6, b = (i + 1) * math.pi / 6;
    out.addAll([0, 0, 0, 8 * math.cos(a), 8 * math.sin(a), 20, 8 * math.cos(b), 8 * math.sin(b), 20]);
  }
  return Float32List.fromList(out);
}

/// Moves the bed model down so its printing surface (highest point of the middle
/// of the plate, [w] x [h] mm) is at z 0, where the part is drawn. The U1's
/// export has its plate top at 1.1 mm, which hid the first layers inside it.
void bedTopToZero(Float32List bed, double w, double h) {
  var top = -double.infinity;
  for (var i = 0; i + 2 < bed.length; i += 3) {
    if (bed[i].abs() < w / 4 && bed[i + 1].abs() < h / 4) top = math.max(top, bed[i + 2]);
  }
  if (!top.isFinite || top == 0) return;
  for (var i = 2; i < bed.length; i += 3) {
    bed[i] -= top;
  }
}

/// Where the moving groups go for a toolhead position [pos] (x, y, z in printer
/// coordinates, origin at the bed's front-left corner).
class TwinPose {
  final double hx, hy, bedZ;
  const TwinPose(this.hx, this.hy, this.bedZ);

  factory TwinPose.of(TwinModel m, List<double> pos) {
    final (w, d) = (m.size[0], m.size[1]);
    final x = pos.isNotEmpty ? pos[0].clamp(0.0, w) : w / 2;
    final y = pos.length > 1 ? pos[1].clamp(0.0, d) : d / 2;
    final z = pos.length > 2 ? pos[2].clamp(0.0, m.size[2]) : 0.0;
    // The head stays at its height; the bed comes up to it: bed top = tip - Z.
    return TwinPose(x - w / 2, y - d / 2, m.tipZ - z);
  }
}

/// The whole toolpath for the GPU, once per file: every extrusion segment in
/// print order (every [step]-th when there are more than [cap]), laid out as
/// [printedSoFar]'s.
// Big jobs (650k moves for a 26 MB file) are drawn whole: thinning to every n-th
// move left gaps, so the finished layers looked see-through.
({Float32List segs, int step}) gpuPath(GcodeModel g, List<double> size, {int cap = 1000000}) =>
    (segs: printedSoFar(g, double.infinity, size, cap: cap), step: math.max(1, (g.segments / cap).ceil()));

/// How many of [gpuPath]'s [len] segments are printed at height [z] and
/// [progress] (0..1 through the file's moves; null: everything up to [z]).
int gpuPathCount(GcodeModel g, int step, int len, double z, double? progress) {
  var below = 0;
  for (var i = 0; i < g.layers.length && g.z[i] <= z + 1e-3; i++) {
    below += g.layers[i].length ~/ 4;
  }
  final up = progress == null ? below : math.min(below, (g.segments * progress.clamp(0.0, 1.0)).round());
  return math.min(len, (up / step).ceil());
}

/// The printed part so far: extrusion segments of every layer at or below [z],
/// thinned to at most [cap] (every n-th one) so drawing stays fast.
/// x1, y1, layer z, x2, y2 per segment, in model coordinates (bed centred).
Float32List printedSoFar(GcodeModel g, double z, List<double> size, {int cap = 40000, double? progress}) {
  var n = 0;
  // With [progress] (0..1 through the file's moves) the part grows move by move
  // inside the current layer, not a whole layer at a time.
  final upTo = progress == null ? null : (g.segments * progress.clamp(0.0, 1.0)).round();
  for (var i = 0; i < g.layers.length && g.z[i] <= z + 1e-3; i++) {
    n += g.layers[i].length ~/ 4;
  }
  if (upTo != null) n = math.min(n, upTo);
  final step = math.max(1, (n / cap).ceil());
  final out = <double>[];
  final (cx, cy) = (size[0] / 2, size[1] / 2);
  var k = 0;
  for (var i = 0; i < g.layers.length && g.z[i] <= z + 1e-3; i++) {
    final l = g.layers[i];
    for (var j = 0; j < l.length; j += 4, k++) {
      if (upTo != null && k >= upTo) return Float32List.fromList(out);
      if (k % step != 0) continue;
      out.addAll([l[j] - cx, l[j + 1] - cy, g.z[i], l[j + 2] - cx, l[j + 3] - cy]);
    }
  }
  return Float32List.fromList(out);
}

/// The next [count] moves after [progress] (same layout as [printedSoFar]),
/// drawn faintly so you can see where the nozzle is heading.
Float32List nextMoves(GcodeModel g, double progress, List<double> size, {int count = 150}) {
  final from = (g.segments * progress.clamp(0.0, 1.0)).round();
  final out = <double>[];
  final (cx, cy) = (size[0] / 2, size[1] / 2);
  var k = 0;
  for (var i = 0; i < g.layers.length && out.length < count * 5; i++) {
    final l = g.layers[i];
    if (k + l.length ~/ 4 <= from) {
      k += l.length ~/ 4;
      continue;
    }
    for (var j = 0; j < l.length && out.length < count * 5; j += 4, k++) {
      if (k < from) continue;
      out.addAll([l[j] - cx, l[j + 1] - cy, g.z[i], l[j + 2] - cx, l[j + 3] - cy]);
    }
  }
  return Float32List.fromList(out);
}

class TwinPainter extends CustomPainter {
  final TwinModel m;
  final TwinPose pose;
  final Camera cam;
  final Float32List printed; // x1, y1, z, x2, y2 per segment
  final double layerZ; // the layer printing now (drawn brighter)
  final Color frame, bed, metal, head, print, now;
  final bool cutaway; // leave out the frame's near half so you see into the chamber
  final Float32List upcoming; // the next moves, drawn faintly

  /// The printer drawn with depth testing (twin_raster.dart); null until the
  /// first frame is ready, then the triangles below are only the fallback.
  final ui.Image? image;

  /// [image]'s depth buffer (1/depth per pixel, 0 empty): part lines behind a
  /// solid surface are left out, so they don't show through covers.
  final Float32List? depth;

  /// The camera [image] was drawn with. Lines on top (the part, the next moves)
  /// use it too, so they stay on the printer while a newer frame is drawn.
  final Camera? imageCamera;
  final List<double> _camAt; // the camera when made: it is changed in place
  static final _none = Float32List(0);

  TwinPainter(
    this.m,
    this.pose,
    this.cam,
    this.printed,
    this.layerZ, {
    this.cutaway = false,
    Float32List? upcoming,
    this.image,
    this.depth,
    this.imageCamera,
    required this.frame,
    required this.bed,
    required this.metal,
    required this.head,
    required this.print,
    required this.now,
  }) : upcoming = upcoming ?? _none,
       _camAt = [cam.yaw, cam.pitch, cam.dist, cam.tx, cam.ty, cam.tz];

  /// Fallback before the depth-tested frame is ready: triangles back to front.
  void _paintTriangles(Canvas canvas, Projection view) {
    // Every triangle of every group, moved into place, with its group's colour.
    final groups = [
      (m.frame, 0.0, 0.0, 0.0, frame, m.frameTint, m.frameNormals),
      (m.bed, 0.0, 0.0, pose.bedZ, bed, m.bedTint, m.bedNormals),
      (m.gantry, 0.0, pose.hy, 0.0, metal, m.gantryTint, m.gantryNormals),
      (m.head, pose.hx, pose.hy, m.tipZ, head, m.headTint, m.headNormals),
      (m.door, 0.0, 0.0, 0.0, frame, m.doorTint, m.doorNormals),
    ];
    final total = groups.fold(0, (n, g) => n + g.$1.length ~/ 9);
    final pos = Float32List(total * 6), depth = Float32List(total), shade = Float32List(total * 3);
    final color = Int32List(total), alpha = Float32List(total);
    final kept = Int32List(total);
    var nk = 0;
    // Key light from over your shoulder.
    var lx = -view.fx + view.ux * 0.6, ly = -view.fy + view.uy * 0.6, lz = -view.fz + view.uz * 0.6;
    final ll = math.sqrt(lx * lx + ly * ly + lz * lz);
    lx /= ll;
    ly /= ll;
    lz /= ll;
    // Depth of the orbit centre: on models without part colours, frame triangles
    // nearer than this are the cutaway. Coloured models fade their covers instead.
    final cut = cutaway && m.frameTint == null ? view.project(cam.tx, cam.ty, cam.tz, Float32List(2), 0) * 3 : -1.0;
    const cullSign = 1.0; // screen y points down
    var t = 0, dMin = double.infinity, dMax = -double.infinity;
    for (final (v, dx, dy, dz, c, tint, nrm) in groups) {
      final isFrame = identical(v, m.frame);
      for (var i = 0; i < v.length; i += 9, t++) {
        final tv = tint == null ? 0 : tint[i ~/ 9];
        final mat = tv >>> 24;
        if (!cutaway && mat == TwinModel.insideA) continue;
        var dd = 0.0, behind = false;
        for (var k = 0; k < 3; k++) {
          final z = view.project(v[i + k * 3] + dx, v[i + k * 3 + 1] + dy, v[i + k * 3 + 2] + dz, pos, t * 6 + k * 2);
          behind |= z < Projection.near;
          dd += z;
        }
        if (behind || (isFrame && dd < cut)) continue;
        // Coloured models (all but glass): skip faces turned away (CAD winding is
        // outward), so a cover's inner wall never sorts over its outer wall.
        if (tint != null && mat != TwinModel.glassA) {
          final o = t * 6;
          final area =
              (pos[o + 2] - pos[o]) * (pos[o + 5] - pos[o + 1]) - (pos[o + 4] - pos[o]) * (pos[o + 3] - pos[o + 1]);
          if (area * cullSign > 0) continue;
        }
        if (nrm != null) {
          // Smooth shading: each corner lit from its own normal (one-sided).
          for (var k = 0; k < 3; k++) {
            final q = i + k * 3;
            final d = (nrm[q] * lx + nrm[q + 1] * ly + nrm[q + 2] * lz) / 127;
            shade[t * 3 + k] = d > 0 ? d : 0;
          }
        } else {
          final ax = v[i + 3] - v[i], ay = v[i + 4] - v[i + 1], az = v[i + 5] - v[i + 2];
          final bx = v[i + 6] - v[i], by = v[i + 7] - v[i + 1], bz = v[i + 8] - v[i + 2];
          final nx = ay * bz - az * by, ny = az * bx - ax * bz, nz = ax * by - ay * bx;
          final nl = math.sqrt(nx * nx + ny * ny + nz * nz);
          final f = nl == 0 ? 0.5 : ((nx * lx + ny * ly + nz * lz) / nl).abs();
          shade.fillRange(t * 3, t * 3 + 3, f);
        }
        // Flat parts sit flush on the covers (logo, screen, door frame): sorting by
        // triangle centre alone flips them in and out. Covers sort a little behind,
        // decals a little in front, so what's mounted on a cover always shows.
        // (dd is the sum of 3 depths, in mm: 45 = 15 mm.)
        if (mat == TwinModel.shellA) dd += 45;
        if (mat == TwinModel.decalA) dd -= 30;
        depth[t] = dd;
        if (dd < dMin) dMin = dd;
        if (dd > dMax) dMax = dd;
        if (tv == 0) {
          color[t] = c.toARGB32();
          alpha[t] = 1;
        } else {
          color[t] = 0xFF000000 | (tv & 0xFFFFFF);
          alpha[t] = mat == TwinModel.glassA
              ? 0.22
              : mat == TwinModel.shellA && cutaway
              ? 0.06
              : 1;
        }
        kept[nk++] = t;
      }
    }
    // Back to front by a counting sort on quantised depth: linear time, so the
    // full-detail models orbit smoothly (a comparison sort was the slow part).
    const buckets = 1 << 14;
    final counts = Int32List(buckets + 1);
    final span = dMax > dMin ? (buckets - 1) / (dMax - dMin) : 0.0;
    final key = Int32List(nk);
    for (var i = 0; i < nk; i++) {
      final b = buckets - 1 - ((depth[kept[i]] - dMin) * span).toInt(); // far first
      key[i] = b;
      counts[b + 1]++;
    }
    for (var b = 0; b < buckets; b++) {
      counts[b + 1] += counts[b];
    }
    final order = Int32List(nk);
    for (var i = 0; i < nk; i++) {
      order[counts[key[i]]++] = kept[i];
    }
    final out = Float32List(nk * 6);
    final cols = Int32List(nk * 3);
    for (var i = 0; i < nk; i++) {
      final j = order[i];
      out.setRange(i * 6, i * 6 + 6, pos, j * 6);
      final c = color[j];
      final r = (c >> 16) & 0xFF, g = (c >> 8) & 0xFF, bl = c & 0xFF, a = (alpha[j] * 255).round() << 24;
      for (var k = 0; k < 3; k++) {
        // Bright ambient plus the key light, so real colours read as colours, not greys.
        final f = 0.45 + 0.6 * shade[j * 3 + k];
        cols[i * 3 + k] =
            a |
            (math.min(255, (r * f).round()) << 16) |
            (math.min(255, (g * f).round()) << 8) |
            math.min(255, (bl * f).round());
      }
    }
    if (nk > 0) {
      canvas.drawVertices(ui.Vertices.raw(ui.VertexMode.triangles, out, colors: cols), BlendMode.dst, Paint());
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final view = Projection(image != null && imageCamera != null ? imageCamera! : cam, size, halfFov: twinHalfFov);
    final img = image;
    if (img != null) {
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Offset.zero & size,
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else {
      _paintTriangles(canvas, view);
    }

    // Lines have no depth test of their own: with a depth-tested picture, a
    // segment whose middle is behind a solid surface is skipped.
    final dep = img == null ? null : depth;
    final ds = img == null ? 1.0 : img.width / size.width;
    final mid = Float32List(2);
    bool hidden(double x1, double y1, double x2, double y2, double z) {
      if (dep == null) return false;
      final d = view.project((x1 + x2) / 2, (y1 + y2) / 2, z, mid, 0);
      final px = (mid[0] * ds).floor(), py = (mid[1] * ds).floor();
      if (px < 0 || py < 0 || px >= img!.width || py >= img.height) return false;
      return dep[py * img.width + px] > 1.003 / d;
    }

    // Where it is heading: the next moves, faint.
    final ahead = Paint()
      ..color = now.withValues(alpha: 0.35)
      ..strokeWidth = 1;
    final a = Float32List(4);
    for (var i = 0; i + 4 < upcoming.length; i += 5) {
      final z = upcoming[i + 2] + pose.bedZ;
      if (hidden(upcoming[i], upcoming[i + 1], upcoming[i + 3], upcoming[i + 4], z)) continue;
      view.project(upcoming[i], upcoming[i + 1], z, a, 0);
      view.project(upcoming[i + 3], upcoming[i + 4], z, a, 2);
      canvas.drawLine(Offset(a[0], a[1]), Offset(a[2], a[3]), ahead);
    }

    // Where the nozzle is over the bed: a thin drop line and a dot (depth cue).
    // Not over a printer drawn with depth testing: lines have no depth, so it
    // would show through the covers; the toolhead is visible in place anyway.
    if (img == null || m.frameTint == null) {
      final tip = Float32List(4);
      view.project(pose.hx, pose.hy, m.tipZ, tip, 0);
      view.project(pose.hx, pose.hy, pose.bedZ + 0.5, tip, 2);
      canvas.drawLine(
        Offset(tip[0], tip[1]),
        Offset(tip[2], tip[3]),
        Paint()
          ..color = now.withValues(alpha: 0.5)
          ..strokeWidth = 1,
      );
      canvas.drawCircle(Offset(tip[2], tip[3]), 3.5, Paint()..color = now);
    }

    // ponytail: the part is drawn over the printer (no depth test for lines), so it
    // shows through the frame like an x-ray. Fine for watching a job.
    final s = Float32List(4);
    final live = Paint()
      ..color = now
      ..strokeWidth = 1.8;
    // Older (lower) layers a little darker than the top so the part's shape reads.
    final top = layerZ > 0 ? layerZ : 1.0;
    final shades = [
      for (var k = 0; k < 6; k++)
        Paint()
          ..color = Color.lerp(print, const Color(0xFF7A4A1E), (5 - k) / 8)!
          ..strokeWidth = 1.2,
    ];
    for (var i = 0; i + 4 < printed.length; i += 5) {
      final z = printed[i + 2] + pose.bedZ;
      if (hidden(printed[i], printed[i + 1], printed[i + 3], printed[i + 4], z)) continue;
      final shade = shades[((printed[i + 2] / top) * 5).clamp(0, 5).round()];
      view.project(printed[i], printed[i + 1], z, s, 0);
      view.project(printed[i + 3], printed[i + 4], z, s, 2);
      canvas.drawLine(Offset(s[0], s[1]), Offset(s[2], s[3]), (printed[i + 2] - layerZ).abs() < 1e-3 ? live : shade);
    }
  }

  @override
  // Repaint only when something drawn changed: rebuilds of the page around the
  // view (a menu opening, a clock ticking) no longer re-sort the whole printer.
  bool shouldRepaint(TwinPainter o) =>
      !identical(o.m, m) ||
      !identical(o.image, image) ||
      !identical(o.depth, depth) ||
      !identical(o.imageCamera, imageCamera) ||
      o.pose.hx != pose.hx ||
      o.pose.hy != pose.hy ||
      o.pose.bedZ != pose.bedZ ||
      !listEquals(o._camAt, _camAt) ||
      !identical(o.printed, printed) ||
      !identical(o.upcoming, upcoming) ||
      o.layerZ != layerZ ||
      o.cutaway != cutaway ||
      o.frame != frame ||
      o.bed != bed ||
      o.metal != metal ||
      o.head != head ||
      o.print != print ||
      o.now != now;
}

/// The live 3D view: drag to orbit, pinch or scroll to zoom.
class PrinterTwin extends StatefulWidget {
  final MoonrakerClient client;
  final bool fullscreen; // already full screen: no full-screen button
  const PrinterTwin({super.key, required this.client, this.fullscreen = false});
  @override
  State<PrinterTwin> createState() => _PrinterTwinState();
}

/// The part is drawn in the loaded filament's colour where the printer reports it
/// (U1 lanes: the lane of the active toolhead), else warm orange. Very dark or
/// very light filament is pulled towards mid-grey so it still shows on the bed.
Color partColor(PrinterStatus s) {
  const fallback = Color(0xFFFFB25C);
  final ext = s.activeExtruder;
  final tool = int.tryParse(ext.replaceFirst('extruder', '')) ?? 0;
  for (final box in s.cfs) {
    if (box.name != 'Lanes') continue;
    for (final slot in box.slots) {
      if (slot.label == 'T$tool' && slot.color != null) {
        final c = Color(slot.color! | 0xFF000000);
        final l = c.computeLuminance();
        return l < 0.05
            ? Color.lerp(c, const Color(0xFF9AA3AE), 0.55)!
            : l > 0.85
            ? Color.lerp(c, const Color(0xFF9AA3AE), 0.35)!
            : c;
      }
    }
  }
  return fallback;
}

/// Pen plotter: down when Z is at (or below) the saved pen-down height, else up.
/// Null for printers, or before the plotter has a saved height.
bool? penDown(PrinterStatus s) {
  final zd = (s.plotVars['plot_zdown'] as num?)?.toDouble();
  final pos = s.headPosition;
  if (!s.plotter || zd == null || pos.length < 3) return null;
  return pos[2] <= zd + 0.05;
}

/// "1 h 05 left" / "12 min left" for the readout.
@visibleForTesting
String timeLeftText(double secs) {
  final m = (secs / 60).ceil();
  return m >= 60 ? '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')} left' : '$m min left';
}

GcodeModel _parsePenBytes(Uint8List b) => parsePenGcode(utf8.decode(b, allowMalformed: true));

/// A pen plotter's job: the moves made with the pen down (between PEN_DOWN and
/// PEN_UP), as one layer at z 0, so the live view draws the picture as it plots.
GcodeModel parsePenGcode(String text) {
  double x = 0, y = 0;
  var down = false, abs = true;
  final seg = <double>[];
  double minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
  for (final raw in const LineSplitter().convert(text)) {
    final semi = raw.indexOf(';');
    final line = (semi >= 0 ? raw.substring(0, semi) : raw).trim().toUpperCase();
    if (line.isEmpty) continue;
    if (line.startsWith('PEN_DOWN')) {
      down = true;
      continue;
    }
    if (line.startsWith('PEN_UP')) {
      down = false;
      continue;
    }
    final parts = line.split(RegExp(r'\s+'));
    if (parts[0] == 'G90') abs = true;
    if (parts[0] == 'G91') abs = false;
    if (parts[0] != 'G0' && parts[0] != 'G1') continue;
    double nx = x, ny = y;
    for (final p in parts.skip(1)) {
      final v = p.length > 1 ? double.tryParse(p.substring(1)) : null;
      if (v == null) continue;
      if (p[0] == 'X') nx = abs ? v : x + v;
      if (p[0] == 'Y') ny = abs ? v : y + v;
    }
    if (down && (nx != x || ny != y)) {
      seg.addAll([x, y, nx, ny]);
      minX = math.min(minX, math.min(x, nx));
      maxX = math.max(maxX, math.max(x, nx));
      minY = math.min(minY, math.min(y, ny));
      maxY = math.max(maxY, math.max(y, ny));
    }
    x = nx;
    y = ny;
  }
  if (seg.isEmpty) return GcodeModel(const [], const [], 0, 0, 1, 1);
  return GcodeModel([Float32List.fromList(seg)], const [0], minX, minY, maxX, maxY);
}

class _PrinterTwinState extends State<PrinterTwin> with SingleTickerProviderStateMixin {
  TwinModel? _m;
  TwinModel? _base; // _m before its spools are painted with the loaded filament
  String? _liveKey; // the filament colours and picked toolhead _m shows
  Camera _cam = Camera(0, 0, 1, 0, 0, 0);
  StreamSubscription<PrinterStatus>? _sub;
  String? _file; // the job whose toolpath is loaded (or loading)
  GcodeModel? _g;
  String? _note;
  double _scale = 1;
  bool _follow = false; // keep the nozzle in the middle of the view
  bool _cutaway = false; // x-ray: covers go see-through (the glass door already shows the part)
  // Depth-tested frames from a background isolate (twin_raster.dart). Not under
  // `flutter test`, where the triangle fallback is drawn.
  // Workers draw strips of each frame at the same time (a frame is ~4x faster),
  // each keeping its strip of the still parts, so dragging and the door swing
  // stay smooth and sharp.
  List<TwinRasterWorker> _raster = const [];
  int _sent = 0, _shown = 0; // frame numbers: an older frame never replaces a newer one

  // The door button: swings the door open (about 100°) and shut, animated.
  late final AnimationController _door = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
    ..addListener(() => setState(() {}))
    // When the swing ends, draw again at full sharpness (the swing used quick frames).
    ..addStatusListener((st) {
      if (st == AnimationStatus.completed || st == AnimationStatus.dismissed) setState(() {});
    });
  bool get _doorOpen => _door.status == AnimationStatus.forward || _door.status == AnimationStatus.completed;
  double get _doorAngle => -Curves.easeInOut.transform(_door.value) * 1.75;

  // While you drag or the door swings, frames are drawn at a lower resolution so
  // they keep up; at rest the view is redrawn at full sharpness.
  bool _interacting = false;
  ui.Image? _img;

  // The GPU renderer (SceneKit on Metal, iPhone and Mac): every frame drawn at
  // once, so dragging and the door follow your hand. Null: the CPU renderer.
  Twin3D? _gpu;
  Object? _gpuLinesKey; // what the lines sent to the GPU show (part, next moves, colours)
  Object? _gpuPathKey; // the toolpath the GPU holds (file, colour)
  Float32List _gpuPathSegs = Float32List(0);
  int _gpuPathStep = 1;
  int? _gpuPathShown; // how many of its segments it shows
  Float32List? _depth;
  Camera? _imgCam; // the camera [_img] was drawn with: lines on top use it too
  String? _wantKey;
  // The drawn part is rebuilt only when the job, Z or progress changes, not on
  // every status tick (temperatures, fans…).
  String? _sig; // what the view showed at the last rebuild
  Object? _printedKey;
  Float32List _printed = Float32List(0);

  Object? _upcomingKey;
  Float32List? _upcoming;
  Float32List? _upcomingFor(GcodeModel? g, double progress, List<double> size) {
    final key = (g, (progress * 1e4).round());
    if (key != _upcomingKey) {
      _upcomingKey = key;
      _upcoming = g == null ? null : nextMoves(g, progress, size);
    }
    return _upcoming;
  }

  Float32List _printedFor(GcodeModel? g, double z, double? progress, List<double> size) {
    final key = (g, z, progress == null ? null : (progress * 1e4).round());
    if (key != _printedKey) {
      _printedKey = key;
      _printed = g == null ? Float32List(0) : printedSoFar(g, z, size, progress: progress);
    }
    return _printed;
  }

  MoonrakerClient get c => widget.client;

  /// Front, top, or the default three-quarter view (also the reset).
  void _preset(String v) {
    final m = _m;
    if (m == null) return;
    final big = m.viewSize;
    setState(() {
      _follow = false;
      _cam = switch (v) {
        'front' => Camera(-math.pi / 2, 0.12, big * 2.45, 0, 0, m.tipZ * 0.5),
        'top' => Camera(-math.pi / 2, 1.5, big * 2.3, 0, 0, 0),
        _ => Camera(-math.pi / 2 - 0.5, 0.42, big * 2.55, 0, 0, m.tipZ * 0.45),
      };
    });
  }

  @override
  void initState() {
    super.initState();
    _load();
    _sub = c.stream.listen((_) => _onStatus());
  }

  String? _modelId; // the model shown ('k2plus', 'u1'), null for the plain plate

  bool _clearing = false;

  /// "Removed from bed": clears the printer's finished state (Klipper
  /// SDCARD_RESET_FILE unloads the finished file), so it goes back to Ready and
  /// the part leaves the 3D bed. Nothing moves or heats; History keeps the job.
  Future<void> _clearFinished() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Clear the finished print?'),
        content: const Text(
          'Do this once you have taken the print off the bed. The printer goes back to Ready; '
          'nothing moves or heats, and the job stays in History.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Clear')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _clearing = true);
    try {
      await c.gcode('SDCARD_RESET_FILE');
    } catch (e) {
      if (mounted) toast(context, 'Could not clear the finished print: $e', error: true);
    } finally {
      if (mounted) setState(() => _clearing = false);
    }
  }

  Future<void> _load() async {
    final id = TwinModel.idFor(c);
    _modelId = id;
    final base = (id == null ? null : await TwinModel.load(id)) ?? TwinModel.plain(c.status.axisMax);
    if (!mounted || id != _modelId) return;
    _base = base;
    final (colors, picked) = (_filamentColors(), _pickedTool());
    _liveKey = '$colors|$picked';
    final m = base.withLive(colors, picked);
    final gpu = Platform.environment.containsKey('FLUTTER_TEST') ? null : await Twin3D.create();
    if (gpu != null) {
      if (!mounted || id != _modelId) {
        gpu.dispose();
        return;
      }
      await _gpuModel(gpu, m);
      final old = _gpu;
      _gpuLinesKey = null;
      _gpuPathKey = null;
      _gpu = gpu;
      old?.dispose();
    } else {
      _startRaster(m, id);
    }
    setState(() {
      _m = m;
      final big = m.viewSize;
      _cam = Camera(-math.pi / 2 - 0.5, 0.42, big * 2.55, 0, 0, m.tipZ * 0.45);
    });
    _onStatus();
  }

  Future<void> _gpuModel(Twin3D gpu, TwinModel m) async {
    await gpu.setModel([
      (m.frame, m.frameNormals, m.frameTint),
      (m.bed, m.bedNormals, m.bedTint),
      (m.gantry, m.gantryNormals, m.gantryTint),
      (m.head, m.headNormals, m.headTint),
      (m.door, m.doorNormals, m.doorTint),
    ], hinge: m.doorHinge);
    _wantKey = null; // redraw with the new model
  }

  /// Colour loaded in each filament slot (0xRRGGBB, null when empty or unknown):
  /// the U1's lanes E0..E3 feed toolheads T0..T3.
  List<int?> _filamentColors() {
    final out = <int?>[null, null, null, null];
    for (final b in c.status.cfs) {
      for (final s in b.slots) {
        final n = int.tryParse((s.lane ?? '').replaceAll(RegExp(r'\D'), ''));
        if (n != null && n < out.length) out[n] = s.color;
      }
    }
    return out;
  }

  /// The toolhead on the carriage, or null when all are parked. The U1 reports
  /// each extruder's state (PARKED in its dock); without it, the active extruder.
  int? _pickedTool() {
    final raw = c.status.raw;
    String? state(int i) => raw[i == 0 ? 'extruder' : 'extruder$i']?['state'] as String?;
    if ([for (var i = 0; i < 4; i++) state(i)].every((s) => s == null)) {
      final e = '${raw['toolhead']?['extruder'] ?? 'extruder'}';
      return int.tryParse(e.substring('extruder'.length)) ?? 0;
    }
    for (var i = 0; i < 4; i++) {
      final s = state(i);
      if (s != null && s != 'PARKED') return i;
    }
    return null;
  }

  /// The model follows the printer: the spools show the filament loaded in each
  /// toolhead and the heads sit where they are (docked or on the carriage).
  /// Repainted and resent only when that changes (a filament or tool change).
  void _syncLive() {
    final b = _base;
    if (b == null || !b.hasLiveParts) return;
    final (colors, picked) = (_filamentColors(), _pickedTool());
    final key = '$colors|$picked';
    if (key == _liveKey) return;
    _liveKey = key;
    final m = b.withLive(colors, picked);
    setState(() => _m = m);
    final gpu = _gpu;
    if (gpu != null) {
      _gpuModel(gpu, m);
    } else {
      _startRaster(m, _modelId);
    }
  }

  void _startRaster(TwinModel m, String? id) {
    if (!Platform.environment.containsKey('FLUTTER_TEST')) {
      // One strip of each frame per worker; each keeps its strip of the still parts
      // drawn, so the door swing only redraws the door.
      final n = (Platform.numberOfProcessors - 2).clamp(2, 4);
      Future.wait([for (var i = 0; i < n; i++) TwinRasterWorker.start(m.rasterGroups)]).then((ws) {
        if (!mounted || id != _modelId) {
          for (final w in ws) {
            w.dispose();
          }
          return;
        }
        final old = _raster;
        _wantKey = null;
        setState(() => _raster = ws);
        for (final w in old) {
          w.dispose();
        }
      });
    }
  }

  void _onStatus() {
    if (!mounted) return;
    // Opened before the printer said what it is: switch to its model once it does.
    if (_m != null && _modelId == null && TwinModel.idFor(c) != null) _load();
    _syncLive();
    final s = c.status;
    final f = s.filename;
    // Also load a just-finished job, so opening the view after it ends still shows the part.
    final busy = s.state == 'printing' || s.state == 'paused' || s.state == 'complete';
    if (busy && f != null && f != _file) {
      _file = f;
      _g = null;
      _note = null;
      _loadToolpath(f);
    }
    // Rebuild only when something the view shows changed (not for every fan or
    // sensor update the printer streams).
    final pos = s.headPosition;
    final sig = [
      s.online,
      s.state,
      f,
      for (final v in pos.take(3)) (v * 100).round(),
      (s.progress * 100).round(),
      (s.hotend / 2).round(),
      (s.bed / 2).round(),
      (s.fileProgress * 1e4).round(),
      s.currentLayer,
      s.totalLayers,
      s.eta == null ? null : s.eta! ~/ 60,
      partColor(s).toARGB32(),
      s.message,
    ].join('|');
    if (sig == _sig) return;
    _sig = sig;
    setState(() {});
  }

  /// Downloads and parses the job once. Huge files, or files while away from
  /// home, are skipped: the printer still moves, the part just isn't drawn.
  Future<void> _loadToolpath(String f) async {
    final size = (c.status.jobMeta['size'] as num?)?.toInt() ?? 0;
    if (c.viaRelay || size > 60 * 1024 * 1024) {
      setState(() => _note = c.viaRelay ? 'The part is drawn at home only' : 'File too big to draw');
      return;
    }
    // Shared by every view of the job: full screen opened on a 26 MB file sat on
    // "Loading the part" for a minute while it downloaded and parsed it again.
    try {
      final g = await loadGcode(c, f, parse: c.status.plotter ? _parsePenBytes : null);
      if (mounted && _file == f) setState(() => _g = g);
    } catch (_) {
      if (mounted && _file == f) setState(() => _note = 'Could not read the file');
    }
  }

  @override
  void dispose() {
    _gpu?.dispose();
    _sub?.cancel();
    for (final w in _raster) {
      w.dispose();
    }
    _door.dispose();
    _img?.dispose();
    super.dispose();
  }

  /// GPU: sends the frame this view needs (nothing if it hasn't changed). Drawn
  /// at 2x the screen's pixels and scaled down, for smooth edges.
  void _gpuFrame(Twin3D gpu, TwinPose pose, Size size, List<Color> colors) {
    if (size.isEmpty || !size.isFinite) return;
    final scale = MediaQuery.devicePixelRatioOf(context) * 2;
    final pw = (size.width * scale).round(), ph = (size.height * scale).round();
    final m = _m!;
    final v = Projection(_cam, Size(pw.toDouble(), ph.toDouble()), halfFov: twinHalfFov);
    final offsets = [0.0, 0.0, 0.0, 0.0, 0.0, pose.bedZ, 0.0, pose.hy, 0.0, pose.hx, pose.hy, m.tipZ, 0.0, 0.0, 0.0];
    final argb = [for (final c in colors) c.toARGB32(), colors.first.toARGB32()];
    final key = [
      pw,
      ph,
      v.ex,
      v.ey,
      v.ez,
      _cam.tx,
      _cam.ty,
      _cam.tz,
      ...offsets,
      ...argb,
      _doorAngle,
      _cutaway,
    ].join(',');
    if (key == _wantKey) return;
    _wantKey = key;
    gpu.frame(
      w: math.min(pw, 8192),
      h: math.min(ph, 8192),
      eye: [v.ex, v.ey, v.ez],
      target: [_cam.tx, _cam.ty, _cam.tz],
      fovDegrees: twinHalfFov * 2 * 180 / math.pi,
      offsets: offsets,
      colors: argb,
      door: _doorAngle,
      cutaway: _cutaway,
    );
  }

  /// GPU: the printed part (shaded by height, the current layer brighter) and the
  /// next moves (faint), as depth-tested lines on the bed; sent when they change.
  /// Sends the whole toolpath to the GPU when the file (or the part's colour) changes:
  /// lower layers a little darker, as the line view shades them.
  void _gpuPath(Twin3D gpu, GcodeModel? g, List<double> size, Color ink) {
    final key = (g, ink);
    if (key == _gpuPathKey) return;
    _gpuPathKey = key;
    _gpuPathShown = 0;
    if (g == null) {
      _gpuPathSegs = Float32List(0);
      gpu.setPathCount(0);
      return;
    }
    final (:segs, :step) = gpuPath(g, size);
    _gpuPathSegs = segs;
    _gpuPathStep = step;
    final n = segs.length ~/ 5;
    final top = g.z.isEmpty ? 1.0 : math.max(g.z.last, 0.2);
    final rgba = Uint8List(n * 4);
    for (var i = 0; i < n; i++) {
      final c = Color.lerp(ink, const Color(0xFF7A4A1E), (1 - (segs[i * 5 + 2] / top).clamp(0.0, 1.0)) * 0.35)!;
      rgba.setAll(i * 4, [(c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round(), 255]);
    }
    final layerH = g.z.length > 1 ? (g.z[1] - g.z[0]).clamp(0.08, 0.6).toDouble() : 0.2;
    gpu.setPath(segs, rgba, height: layerH);
  }

  /// The printed segments of the layer printing now (among the first [n] of the path), to
  /// draw brighter over the strands.
  Float32List _layerAt(int n, double layerZ) {
    if (layerZ < 0 || n <= 0) return Float32List(0);
    var i = n;
    while (i > 0 && (_gpuPathSegs[(i - 1) * 5 + 2] - layerZ).abs() < 1e-3) {
      i--;
    }
    return Float32List.sublistView(_gpuPathSegs, i * 5, n * 5);
  }

  void _gpuLines(Twin3D gpu, Float32List printed, Float32List? upcoming, double layerZ, Color ink) {
    final key = (printed, upcoming, layerZ, ink);
    if (key == _gpuLinesKey) return;
    _gpuLinesKey = key;
    final now = Color.lerp(ink, Colors.white, 0.45)!;
    final top = layerZ > 0 ? layerZ : 1.0;
    final up = upcoming ?? Float32List(0);
    final n = printed.length ~/ 5 + up.length ~/ 5;
    final xyz = Float32List(n * 6), rgba = Uint8List(n * 4);
    var k = 0;
    void seg(Float32List l, int i, Color c) {
      xyz.setAll(k * 6, [l[i], l[i + 1], l[i + 2], l[i + 3], l[i + 4], l[i + 2]]);
      rgba.setAll(k * 4, [(c.r * 255).round(), (c.g * 255).round(), (c.b * 255).round(), (c.a * 255).round()]);
      k++;
    }

    for (var i = 0; i + 4 < printed.length; i += 5) {
      final c = (printed[i + 2] - layerZ).abs() < 1e-3
          ? now
          : Color.lerp(ink, const Color(0xFF7A4A1E), (5 - ((printed[i + 2] / top) * 5).clamp(0, 5).round()) / 8)!;
      seg(printed, i, c);
    }
    for (var i = 0; i + 4 < up.length; i += 5) {
      seg(up, i, now.withValues(alpha: 0.35));
    }
    gpu.setLines(xyz, rgba);
  }

  /// Asks the worker for the frame this view needs (if it differs from the last
  /// request); shows it when it comes back. While orbiting, frames that are
  /// overtaken by newer ones are skipped.
  void _requestFrame(TwinPose pose, Size size, List<Color> colors) {
    if (_raster.isEmpty || size.isEmpty || !size.isFinite) return;
    // Full quality: 1.5x the screen's pixels, scaled down when drawn (smooth edges,
    // readable small details), also while the door swings. While you drag, the
    // screen's own pixels, so the view follows your hand.
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final scale = _interacting ? dpr : math.min(dpr * 1.5, 3.0);
    final pw = (size.width * scale).round(), ph = (size.height * scale).round();
    final v = Projection(_cam, Size(pw.toDouble(), ph.toDouble()), halfFov: twinHalfFov);
    final view = [v.ex, v.ey, v.ez, v.fx, v.fy, v.fz, v.rx, v.ry, v.ux, v.uy, v.uz, v.focal, v.cx, v.cy];
    final m = _m!;
    final offsets = [0.0, 0.0, 0.0, 0.0, 0.0, pose.bedZ, 0.0, pose.hy, 0.0, pose.hx, pose.hy, m.tipZ, 0.0, 0.0, 0.0];
    final argb = [for (final c in colors) c.toARGB32(), colors.first.toARGB32()];
    final hinge = m.doorHinge;
    final turns = [
      for (var i = 0; i < 12; i++) 0.0,
      if (hinge != null) ...[_doorAngle, hinge[0], hinge[1]] else ...[0.0, 0.0, 0.0],
    ];
    final key = [pw, ph, ...view, ...offsets, ...argb, ...turns, _cutaway].join(',');
    if (key == _wantKey) return;
    // The frame is cut into one strip of rows per worker, drawn at the same time
    // and joined. If a frame is still being drawn, the finished one rebuilds the
    // view and this asks again with whatever is newest then.
    if (_raster.any((w) => w.busy)) return;
    _wantKey = key;
    final seq = ++_sent;
    final camAt = Camera(_cam.yaw, _cam.pitch, _cam.dist, _cam.tx, _cam.ty, _cam.tz);
    final frame = RasterFrame(pw, ph, view, offsets, argb, _cutaway, turns, m.hasDoor ? 4 : -1);
    final n = _raster.length;
    final cuts = [for (var i = 0; i <= n; i++) ph * i ~/ n];
    Future.wait([for (var i = 0; i < n; i++) _raster[i].render(frame.strip(cuts[i], cuts[i + 1]))]).then((rs) {
      if (!mounted || seq < _shown || rs.any((r) => r == null)) return;
      _shown = seq;
      final px = Uint8List(pw * ph * 4), depth = Float32List(pw * ph);
      for (var i = 0; i < n; i++) {
        final (p, d) = rs[i]!;
        px.setAll(cuts[i] * pw * 4, p);
        depth.setAll(cuts[i] * pw, d);
      }
      ui.decodeImageFromPixels(px, pw, ph, ui.PixelFormat.rgba8888, (img) {
        if (!mounted || seq < _shown) return img.dispose(); // a newer frame got here first
        final old = _img;
        setState(() {
          _img = img;
          _depth = depth;
          _imgCam = camAt;
        });
        old?.dispose();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final m = _m;
    if (m == null) return const Center(child: CircularProgressIndicator());
    final s = c.status;
    final pos = s.headPosition;
    // Layers are picked by the file's own Z: the real head sits a Z offset / mesh
    // away from it (0.24 for a 0.25 layer), which hid the layer printing now.
    final gz = s.position;
    final z = gz.length > 2 ? gz[2] : (pos.length > 2 ? pos[2] : 0.0);
    final busy = s.state == 'printing' || s.state == 'paused';
    // A finished job keeps its whole part on the bed until the next one starts.
    final done = s.state == 'complete' && _file != null && s.filename == _file;
    final g = busy || done ? _g : null;
    // A finished (or cancelled) job can be cleared: the "Removed from bed" button.
    final finished = s.online && (s.state == 'complete' || s.state == 'cancelled');
    // How far through the moves: exact from the byte the printer has read; the
    // byte share alone ran 2-3 layers behind, so the layer printing now never showed.
    final at = s.filePosition == null ? null : g?.segmentsAt(s.filePosition!);
    final progress = at == null || g!.segments == 0 ? s.fileProgress : at / g.segments;
    // Only the CPU and painter views draw from this; the GPU holds the whole path.
    late final printed = done ? _printedFor(g, double.infinity, null, m.size) : _printedFor(g, z, progress, m.size);
    final layerZ = g == null || done ? -1.0 : g.z.lastWhere((v) => v <= z + 1e-3, orElse: () => -1);
    final pose = TwinPose.of(m, pos);
    if (_follow) {
      _cam
        ..tx = pose.hx
        ..ty = pose.hy
        ..tz = m.tipZ;
    }
    final ink = partColor(s);
    // Hot parts glow: the head towards orange with the nozzle, the bed towards red.
    final head = Color.lerp(C.accent, const Color(0xFFFF7A2F), (s.hotend - 40).clamp(0, 220) / 220)!;
    final bed = Color.lerp(const Color(0xFF3A3F47), const Color(0xFF8A3A2E), (s.bed - 35).clamp(0, 75) / 75)!;
    Widget chip(IconData icon, String tip, VoidCallback onTap, {bool on = false}) => IconButton(
      tooltip: tip,
      isSelected: on,
      visualDensity: VisualDensity.compact,
      color: on ? C.accent : C.muted,
      onPressed: onTap,
      icon: Icon(icon, size: 20),
    );
    // One translucent bar for the overlay controls and the readout, so they read over the model.
    BoxDecoration glass() => BoxDecoration(
      color: C.surface.withValues(alpha: 0.86),
      border: Border.all(color: C.border),
      borderRadius: BorderRadius.circular(99),
    );
    final label = !s.online
        ? 'Live 3D view: the printer is offline'
        : busy
        ? 'Live 3D view: printing, ${(s.progress * 100).round()} percent, nozzle at '
              '${pos.length > 2 ? 'X ${pos[0].round()}, Y ${pos[1].round()}, Z ${z.toStringAsFixed(1)}' : 'an unknown position'}'
        : done
        ? 'Live 3D view: print finished, the whole part is shown'
        : 'Live 3D view: ${s.state}';
    return Focus(
      onKeyEvent: (node, e) {
        if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
        final k = e.logicalKey;
        void orbit(double yaw, double pitch) => setState(() {
          _cam.yaw += yaw;
          _cam.pitch = (_cam.pitch + pitch).clamp(-0.05, 1.5);
        });
        if (k == LogicalKeyboardKey.arrowLeft) {
          orbit(0.08, 0);
        } else if (k == LogicalKeyboardKey.arrowRight) {
          orbit(-0.08, 0);
        } else if (k == LogicalKeyboardKey.arrowUp) {
          orbit(0, 0.06);
        } else if (k == LogicalKeyboardKey.arrowDown) {
          orbit(0, -0.06);
        } else if (k == LogicalKeyboardKey.equal || k == LogicalKeyboardKey.add || k == LogicalKeyboardKey.numpadAdd) {
          setState(() => _cam.dist = (_cam.dist * 0.9).clamp(240.0, 8000.0));
        } else if (k == LogicalKeyboardKey.minus || k == LogicalKeyboardKey.numpadSubtract) {
          setState(() => _cam.dist = (_cam.dist / 0.9).clamp(240.0, 8000.0));
        } else if (k == LogicalKeyboardKey.keyR) {
          _preset('iso');
        } else {
          return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      child: Stack(
        children: [
          Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) {
                setState(() => _cam.dist = (_cam.dist * math.exp(e.scrollDelta.dy * 0.002)).clamp(240.0, 8000.0));
              }
            },
            child: GestureDetector(
              onDoubleTap: () => _preset('iso'),
              onScaleStart: (_) {
                _scale = 1;
                _interacting = true;
              },
              onScaleEnd: (_) => setState(() => _interacting = false), // redraw sharp
              onScaleUpdate: (d) => setState(() {
                if (d.pointerCount >= 2) {
                  _cam.dist = (_cam.dist * _scale / d.scale).clamp(240.0, 8000.0);
                  _scale = d.scale;
                } else {
                  _cam.yaw -= d.focalPointDelta.dx * 0.01;
                  _cam.pitch = (_cam.pitch + d.focalPointDelta.dy * 0.01).clamp(-0.05, 1.5);
                }
              }),
              child: Semantics(
                label: label,
                child: RepaintBoundary(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final colors = [const Color(0xFF9AA3AE), bed, const Color(0xFFC9CED6), head];
                      final gpu = _gpu;
                      if (gpu != null) {
                        _gpuFrame(gpu, pose, box.biggest, colors);
                        _gpuPath(gpu, g, m.size, ink);
                        final n = g == null
                            ? 0
                            : done
                                ? _gpuPathSegs.length ~/ 5
                                : gpuPathCount(g, _gpuPathStep, _gpuPathSegs.length ~/ 5, z, progress);
                        if (n != _gpuPathShown) {
                          _gpuPathShown = n;
                          gpu.setPathCount(n);
                        }
                        _gpuLines(gpu, _layerAt(n, layerZ), done ? null : _upcomingFor(g, progress, m.size), layerZ, ink);
                        return SizedBox.expand(
                          child: Texture(textureId: gpu.textureId, filterQuality: FilterQuality.medium),
                        );
                      }
                      _requestFrame(pose, box.biggest, colors);
                      return CustomPaint(
                        size: Size.infinite,
                        painter: TwinPainter(
                          m,
                          pose,
                          _cam,
                          printed,
                          layerZ,
                          cutaway: _cutaway,
                          upcoming: done ? null : _upcomingFor(g, progress, m.size),
                          frame: const Color(0xFF9AA3AE),
                          bed: bed,
                          metal: const Color(0xFFC9CED6),
                          head: head,
                          print: ink,
                          now: Color.lerp(ink, Colors.white, 0.45)!,
                          image: _img,
                          depth: _depth,
                          imageCamera: _imgCam,
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          if (!s.online)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  color: Colors.black.withValues(alpha: 0.35),
                  alignment: Alignment.center,
                  child: const Text(
                    'Offline: showing the last known position',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),
          Positioned(
            top: 8,
            left: 8,
            right: 8,
            // Narrow phones: the buttons shrink to fit instead of overflowing.
            child: Align(
              alignment: Alignment.topRight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Container(
                  decoration: glass(),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // ponytail: three view buttons folded into one menu; double-tap still resets.
                      PopupMenuButton<String>(
                        tooltip: 'Views',
                        icon: Icon(Icons.threed_rotation_rounded, size: 20, color: C.muted),
                        onSelected: _preset,
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'iso', child: Text('Three-quarter view')),
                          PopupMenuItem(value: 'front', child: Text('Front view')),
                          PopupMenuItem(value: 'top', child: Text('Top view')),
                        ],
                      ),
                      if (m.hasDoor)
                        chip(
                          _doorOpen ? Icons.meeting_room_outlined : Icons.door_front_door_outlined,
                          _doorOpen ? 'Close the door' : 'Open the door',
                          () => _doorOpen ? _door.reverse() : _door.forward(),
                          on: _doorOpen,
                        ),
                      chip(
                        Icons.flip_to_back_rounded,
                        _cutaway ? 'Show the covers' : 'See through the covers',
                        () => setState(() => _cutaway = !_cutaway),
                        on: _cutaway,
                      ),
                      chip(
                        Icons.my_location_rounded,
                        _follow ? 'Stop following the nozzle' : 'Follow the nozzle',
                        () => setState(() {
                          _follow = !_follow;
                          if (_follow) _cam.dist = math.min(_cam.dist, 1100);
                        }),
                        on: _follow,
                      ),
                      if (!widget.fullscreen)
                        chip(Icons.fullscreen_rounded, 'Full screen', () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => Scaffold(
                                appBar: AppBar(title: const Text('Live 3D')),
                                body: SafeArea(child: PrinterTwin(client: c, fullscreen: true)),
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 10,
            right: finished ? 190 : 10, // room for "Removed from bed"
            bottom: 10,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: Container(
                decoration: glass(),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Text(
                  [
                    if (pos.length > 2)
                      'X ${pos[0].toStringAsFixed(0)}  Y ${pos[1].toStringAsFixed(0)}  Z ${z.toStringAsFixed(2)}',
                    if (busy && s.currentLayer != null)
                      'Layer ${s.currentLayer}${s.totalLayers != null ? '/${s.totalLayers}' : ''}',
                    if (busy) '${(s.progress * 100).round()}%',
                    if (s.state == 'printing' && s.eta != null) timeLeftText(s.eta!),
                    if (s.state == 'paused') 'Paused',
                    if (penDown(s) case final down?) down ? 'Pen down' : 'Pen up',
                    if (s.state == 'error') 'Error${s.message != null ? ': ${s.message}' : ''}',
                    if (done) 'Finished',
                    if (busy && _g == null && _note == null) 'Loading the part…',
                    ?_note,
                  ].join('  ·  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: T.caption.copyWith(
                    color: C.text,
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ),
          if (finished)
            Positioned(
              right: 10,
              bottom: 10,
              child: Container(
                decoration: glass(),
                child: Tooltip(
                  message: 'Clear the finished print: the printer goes back to Ready',
                  child: TextButton.icon(
                    onPressed: _clearing ? null : _clearFinished,
                    icon: _clearing
                        ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.back_hand_outlined, size: 18),
                    label: const Text('Removed from bed'),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
