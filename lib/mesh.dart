import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The model in the slice editor as a triangle soup: 9 floats per triangle
/// (three x, y, z corners), in mm.
///
/// ponytail: drawn with Canvas.drawVertices, sorted back to front, flat
/// shaded. No WebGL view, no 3D package: nothing to bridge multi-MB meshes
/// into, it works offline, and it runs in widget tests. Big meshes are
/// thinned for display ([decimate]); slicing always uses the full mesh.
class Mesh {
  final Float32List v;
  const Mesh(this.v);
  int get triangles => v.length ~/ 9;
}

/// Reads a binary or ASCII STL.
Mesh parseStl(Uint8List b) {
  final d = ByteData.sublistView(b);
  final n = b.length >= 84 ? d.getUint32(80, Endian.little) : -1;
  final ascii = latin1.decode(b.sublist(0, math.min(5, b.length))).toLowerCase() == 'solid';
  if (n > 0 && (84 + n * 50 == b.length || (!ascii && 84 + n * 50 <= b.length))) {
    final v = Float32List(n * 9);
    for (var i = 0; i < n; i++) {
      for (var k = 0; k < 9; k++) {
        v[i * 9 + k] = d.getFloat32(84 + i * 50 + 12 + k * 4, Endian.little);
      }
    }
    return Mesh(v);
  }
  final out = <double>[];
  for (final m in RegExp(r'vertex\s+(\S+)\s+(\S+)\s+(\S+)').allMatches(latin1.decode(b, allowInvalid: true))) {
    for (var k = 1; k <= 3; k++) {
      out.add(double.tryParse(m.group(k)!) ?? 0);
    }
  }
  if (out.length < 9) throw const FormatException('No triangles in this STL');
  return Mesh(Float32List.fromList(out.sublist(0, out.length - out.length % 9)));
}

/// Binary STL of [v] (9 floats per triangle). Orca works out the normals.
Uint8List toStl(Float32List v) {
  final n = v.length ~/ 9;
  final b = Uint8List(84 + n * 50);
  final d = ByteData.sublistView(b);
  b.setAll(0, ascii.encode('Printer Hub'));
  d.setUint32(80, n, Endian.little);
  for (var i = 0; i < n; i++) {
    for (var k = 0; k < 9; k++) {
      d.setFloat32(84 + i * 50 + 12 + k * 4, v[i * 9 + k], Endian.little);
    }
  }
  return b;
}

/// At most [max] triangles for drawing, by vertex clustering: corners in the
/// same grid cell merge, and triangles that collapse are dropped.
Mesh decimate(Mesh m, [int max = 60000]) {
  if (m.triangles <= max) return m;
  final v = m.v;
  final lo = [double.infinity, double.infinity, double.infinity];
  final hi = [-double.infinity, -double.infinity, -double.infinity];
  for (var i = 0; i < v.length; i++) {
    lo[i % 3] = math.min(lo[i % 3], v[i]);
    hi[i % 3] = math.max(hi[i % 3], v[i]);
  }
  final size = math.max(hi[0] - lo[0], math.max(hi[1] - lo[1], hi[2] - lo[2]));
  // An open-addressing table (cell key -> its first corner): far quicker than a
  // Map for the millions of corners in a big model.
  final slots = _tableSize(m.triangles), mask = slots - 1;
  final keys = Int32List(slots), firsts = Int32List(slots);
  var out = Float32List(max * 9);
  for (var cells = 400; ; cells = (cells * 0.75).floor()) {
    final cell = size / cells;
    keys.fillRange(0, slots, -1);
    var n = 0;
    int key(int i) =>
        ((v[i] - lo[0]) / cell).floor() |
        ((v[i + 1] - lo[1]) / cell).floor() << 10 |
        ((v[i + 2] - lo[2]) / cell).floor() << 20;
    void corner(int k, int i) {
      var h = (k * 0x9E3779B1 >> 12) & mask;
      while (keys[h] != k) {
        if (keys[h] == -1) {
          keys[h] = k;
          firsts[h] = i;
          break;
        }
        h = (h + 1) & mask;
      }
      final j = firsts[h];
      out[n] = v[j];
      out[n + 1] = v[j + 1];
      out[n + 2] = v[j + 2];
      n += 3;
    }

    final last = cells < 16; // no coarser than this: keep them all
    for (var t = 0; t < v.length; t += 9) {
      final a = key(t), b = key(t + 3), c = key(t + 6);
      if (a == b || b == c || a == c) continue;
      if (n == out.length) {
        if (!last) {
          n++; // too many: try a coarser grid
          break;
        }
        out = Float32List(n * 2)..setAll(0, out);
      }
      corner(a, t);
      corner(b, t + 3);
      corner(c, t + 6);
    }
    if (n <= out.length && (last || n <= max * 9)) return Mesh(out.sublist(0, n));
  }
}

/// Slots for a hash table of the corners of [triangles]: a power of two, at
/// most half full.
int _tableSize(int triangles) {
  var n = 1024;
  while (n < triangles * 6) {
    n *= 2;
  }
  return n;
}

/// Numbers the corners of [v] so equal points (on a 1 µm grid) share a number.
Int32List weldCorners(Float32List v) {
  final count = v.length ~/ 3, slots = _tableSize(v.length ~/ 9), mask = slots - 1;
  final table = Int32List(slots)..fillRange(0, slots, -1);
  final ids = Int32List(count), px = Int64List(count), py = Int64List(count), pz = Int64List(count);
  var points = 0;
  for (var i = 0; i < count; i++) {
    final x = (v[i * 3] * 1000).round(), y = (v[i * 3 + 1] * 1000).round(), z = (v[i * 3 + 2] * 1000).round();
    var h = x * 73856093 ^ y * 19349663 ^ z * 83492791;
    h = (h ^ h >> 17) & mask;
    for (;;) {
      final p = table[h];
      if (p == -1) {
        px[points] = x;
        py[points] = y;
        pz[points] = z;
        table[h] = ids[i] = points++;
        break;
      }
      if (px[p] == x && py[p] == y && pz[p] == z) {
        ids[i] = p;
        break;
      }
      h = (h + 1) & mask;
    }
  }
  return ids;
}

/// How many edges of the triangles in [ids] (see [weldCorners]) belong to one
/// triangle only, and to more than two. [skip] leaves triangle t out.
(int open, int overused) countEdges(Int32List ids, bool Function(int t) skip) {
  final slots = _tableSize(ids.length ~/ 3), mask = slots - 1;
  final keys = Int64List(slots)..fillRange(0, slots, -1), counts = Int32List(slots);
  for (var t = 0; t + 2 < ids.length; t += 3) {
    if (skip(t ~/ 3)) continue;
    for (var k = 0; k < 3; k++) {
      final a = ids[t + k], b = ids[t + (k + 1) % 3];
      final key = a < b ? a << 32 | b : b << 32 | a;
      var h = (key * 0x9E3779B97F4A7C15 >>> 24) & mask;
      while (keys[h] != key && keys[h] != -1) {
        h = (h + 1) & mask;
      }
      keys[h] = key;
      counts[h]++;
    }
  }
  var open = 0, overused = 0;
  for (final n in counts) {
    if (n == 1) open++;
    if (n > 2) overused++;
  }
  return (open, overused);
}

// --- Placement --------------------------------------------------------------

/// 3×3 rotation, row major.
typedef Rot = List<double>;
const Rot identity = [1, 0, 0, 0, 1, 0, 0, 0, 1];

Rot mulRot(Rot a, Rot b) => [
  for (var r = 0; r < 3; r++)
    for (var c = 0; c < 3; c++) a[r * 3] * b[c] + a[r * 3 + 1] * b[3 + c] + a[r * 3 + 2] * b[6 + c],
];

/// Rotation by [deg] about plate axis 0 (X), 1 (Y) or 2 (Z).
Rot axisRot(int axis, double deg) {
  final a = deg * math.pi / 180, c = math.cos(a), s = math.sin(a);
  return switch (axis) {
    0 => [1, 0, 0, 0, c, -s, 0, s, c],
    1 => [c, 0, s, 0, 1, 0, -s, 0, c],
    _ => [c, -s, 0, s, c, 0, 0, 0, 1],
  };
}

/// The rotation that turns direction [n] straight down (lay flat on a face).
Rot downRot(double nx, double ny, double nz) {
  final l = math.sqrt(nx * nx + ny * ny + nz * nz);
  if (l == 0) return identity;
  nx /= l;
  ny /= l;
  nz /= l;
  // Axis n × (0,0,-1), angle acos(-nz); Rodrigues.
  final ax = -ny, ay = nx, s = math.sqrt(ax * ax + ay * ay), c = -nz;
  if (s < 1e-9) return c > 0 ? identity : axisRot(0, 180);
  final x = ax / s, y = ay / s, t = 1 - c;
  return [t * x * x + c, t * x * y, s * y, t * x * y, t * y * y + c, -s * x, -s * y, s * x, c];
}

/// Where the model sits: rotated and scaled about its own origin, then moved
/// so its footprint is centred on ([x], [y]) and it rests on the plate.
class Placement {
  final Rot rot;
  final double scale, x, y;
  const Placement({this.rot = identity, this.scale = 1, required this.x, required this.y});
  Placement copyWith({Rot? rot, double? scale, double? x, double? y}) =>
      Placement(rot: rot ?? this.rot, scale: scale ?? this.scale, x: x ?? this.x, y: y ?? this.y);
}

/// Min and max corner of [v] after [rot] and [scale].
(List<double>, List<double>) turnedBounds(Float32List v, Rot rot, double scale) {
  final lo = [double.infinity, double.infinity, double.infinity];
  final hi = [-double.infinity, -double.infinity, -double.infinity];
  for (var i = 0; i < v.length; i += 3) {
    for (var r = 0; r < 3; r++) {
      final p = scale * (rot[r * 3] * v[i] + rot[r * 3 + 1] * v[i + 1] + rot[r * 3 + 2] * v[i + 2]);
      if (p < lo[r]) lo[r] = p;
      if (p > hi[r]) hi[r] = p;
    }
  }
  return (lo, hi);
}

/// [v] placed on the plate. [bounds] comes from [turnedBounds] of the full
/// mesh, so a thinned display mesh lands exactly where the sliced one does.
Float32List place(Float32List v, Placement p, (List<double>, List<double>) bounds) {
  final (lo, hi) = bounds;
  final off = [p.x - (lo[0] + hi[0]) / 2, p.y - (lo[1] + hi[1]) / 2, -lo[2]];
  final r = p.rot, s = p.scale;
  final out = Float32List(v.length);
  // A mirror turns triangles inside out: swap two corners to keep them facing out.
  final flip =
      r[0] * (r[4] * r[8] - r[5] * r[7]) - r[1] * (r[3] * r[8] - r[5] * r[6]) + r[2] * (r[3] * r[7] - r[4] * r[6]) < 0;
  for (var i = 0; i < v.length; i += 3) {
    final j = flip && i % 9 == 3
        ? i + 3
        : flip && i % 9 == 6
        ? i - 3
        : i;
    for (var k = 0; k < 3; k++) {
      out[j + k] = s * (r[k * 3] * v[i] + r[k * 3 + 1] * v[i + 1] + r[k * 3 + 2] * v[i + 2]) + off[k];
    }
  }
  return out;
}

/// Mirror left to right (plate X).
const Rot mirrorX = [-1, 0, 0, 0, 1, 0, 0, 0, 1];

// --- Camera -----------------------------------------------------------------

/// Orbit camera around [tx], [ty], [tz] (plate coordinates, Z up).
class Camera {
  double yaw, pitch, dist, tx, ty, tz;
  Camera(this.yaw, this.pitch, this.dist, this.tx, this.ty, this.tz);
  factory Camera.forBed(List<double> bed) =>
      Camera(-math.pi / 2 - 0.55, 0.55, bed.reduce(math.max) * 2.6, bed[0] / 2, bed[1] / 2, bed[2] * 0.25);
}

/// Lowest and highest corner of a triangle soup: ([x, y, z], [x, y, z]).
(List<double>, List<double>) meshBounds(Float32List v) {
  final lo = [double.infinity, double.infinity, double.infinity];
  final hi = [-double.infinity, -double.infinity, -double.infinity];
  for (var i = 0; i < v.length; i++) {
    if (v[i] < lo[i % 3]) lo[i % 3] = v[i];
    if (v[i] > hi[i % 3]) hi[i % 3] = v[i];
  }
  return (lo, hi);
}

/// 0 → blue, 0.5 → green, 1 → red, for colouring by height.
Color heightColor(double t) {
  final x = t.clamp(0.0, 1.0);
  return x < 0.5
      ? Color.lerp(const Color(0xFF2F6BFF), const Color(0xFF3DDC97), x * 2)!
      : Color.lerp(const Color(0xFF3DDC97), const Color(0xFFFF5470), (x - 0.5) * 2)!;
}

/// Triangles drawn while the view is being turned (see MeshViewState).
const lightTriangles = 15000;

/// Standard views: 'top', 'front', 'right', 'left', 'back', 'iso'.
/// Keeps the camera's target and distance.
void viewFrom(Camera c, String view) {
  final (yaw, pitch) = switch (view) {
    'top' => (-math.pi / 2, 1.55),
    'front' => (-math.pi / 2, 0.02),
    'back' => (math.pi / 2, 0.02),
    'right' => (0.0, 0.02),
    'left' => (math.pi, 0.02),
    _ => (-math.pi / 2 - 0.55, 0.55),
  };
  c
    ..yaw = yaw
    ..pitch = pitch;
}

/// Aims [c] at the model in [v] from far enough to see all of it.
void fitCamera(Camera c, Float32List v, {double margin = 1.4}) {
  if (v.length < 9) return;
  final (lo, hi) = meshBounds(v);
  final size = math.sqrt(math.pow(hi[0] - lo[0], 2) + math.pow(hi[1] - lo[1], 2) + math.pow(hi[2] - lo[2], 2));
  c
    ..tx = (lo[0] + hi[0]) / 2
    ..ty = (lo[1] + hi[1]) / 2
    ..tz = (lo[2] + hi[2]) / 2
    // Half the size over tan(0.4) (the half field of view) fits it, plus margin.
    ..dist = (size / 2 / math.tan(0.4) * margin).clamp(30.0, 3000.0);
}

/// One frame's projection: plate point -> screen point and depth.
class Projection {
  late final double ex, ey, ez, fx, fy, fz, rx, ry, ux, uy, uz, focal, cx, cy;
  static const near = 1.0;

  /// [halfFov]: half the vertical field of view (radians). The live 3D view uses a
  /// narrower lens than the slicer, so printers don't bend like a wide-angle photo.
  Projection(Camera c, Size s, {double halfFov = 0.4}) {
    final cp = math.cos(c.pitch);
    ex = c.tx + c.dist * cp * math.cos(c.yaw);
    ey = c.ty + c.dist * cp * math.sin(c.yaw);
    ez = c.tz + c.dist * math.sin(c.pitch);
    final fl = c.dist;
    fx = (c.tx - ex) / fl;
    fy = (c.ty - ey) / fl;
    fz = (c.tz - ez) / fl;
    // right = f × up(0,0,1); up = right × f
    final rl = math.sqrt(fy * fy + fx * fx);
    rx = fy / rl;
    ry = -fx / rl;
    ux = ry * fz;
    uy = -rx * fz;
    uz = rx * fy - ry * fx;
    focal = s.height / (2 * math.tan(halfFov)); // 0.4: ~46° vertical field of view
    cx = s.width / 2;
    cy = s.height / 2;
  }

  /// Depth of (x, y, z); writes its screen position to out[o], out[o + 1].
  double project(double x, double y, double z, Float32List out, int o) {
    final dx = x - ex, dy = y - ey, dz = z - ez;
    final d = dx * fx + dy * fy + dz * fz;
    final k = focal / math.max(d, near);
    out[o] = cx + (dx * rx + dy * ry) * k;
    out[o + 1] = cy - (dx * ux + dy * uy + dz * uz) * k;
    return d;
  }

  /// The plate point (z = 0) under screen point [p], if it faces the plate.
  Offset? onPlate(Offset p) {
    final sx = (p.dx - cx) / focal, sy = -(p.dy - cy) / focal;
    final dx = fx + rx * sx + ux * sy, dy = fy + ry * sx + uy * sy, dz = fz + uz * sy;
    if (dz > -1e-6) return null;
    final t = -ez / dz;
    return Offset(ex + dx * t, ey + dy * t);
  }

  /// How far the orbit target moves for a two-finger drag of [delta].
  (double, double, double) pan(Offset delta, double dist) {
    final k = dist / focal;
    return (-(rx * delta.dx - ux * delta.dy) * k, -(ry * delta.dx - uy * delta.dy) * k, uz * delta.dy * k);
  }
}

/// Index of the front-most triangle of [v] under [p], or null.
int? pick(Float32List v, Projection view, Offset p) {
  final s = Float32List(6);
  int? best;
  var bestD = double.infinity;
  for (var t = 0; t < v.length; t += 9) {
    var d = 0.0, behind = false;
    for (var k = 0; k < 3; k++) {
      final z = view.project(v[t + k * 3], v[t + k * 3 + 1], v[t + k * 3 + 2], s, k * 2);
      behind |= z < Projection.near;
      d += z;
    }
    if (behind || d >= bestD) continue;
    double side(int a, int b) => (s[b] - s[a]) * (p.dy - s[a + 1]) - (s[b + 1] - s[a + 1]) * (p.dx - s[a]);
    final e0 = side(0, 2), e1 = side(2, 4), e2 = side(4, 0);
    if ((e0 >= 0 && e1 >= 0 && e2 >= 0) || (e0 <= 0 && e1 <= 0 && e2 <= 0)) {
      best = t ~/ 9;
      bestD = d;
    }
  }
  return best;
}

/// The 3D point (plate mm) where the ray through screen point [p] meets
/// triangle [t] of [v], or null when it misses (Möller–Trumbore).
(double, double, double)? hitPoint(Float32List v, Projection view, Offset p, int t) {
  final sx = (p.dx - view.cx) / view.focal, sy = -(p.dy - view.cy) / view.focal;
  final dx = view.fx + view.rx * sx + view.ux * sy,
      dy = view.fy + view.ry * sx + view.uy * sy,
      dz = view.fz + view.uz * sy;
  final o = t * 9;
  final e1x = v[o + 3] - v[o], e1y = v[o + 4] - v[o + 1], e1z = v[o + 5] - v[o + 2];
  final e2x = v[o + 6] - v[o], e2y = v[o + 7] - v[o + 1], e2z = v[o + 8] - v[o + 2];
  final px = dy * e2z - dz * e2y, py = dz * e2x - dx * e2z, pz = dx * e2y - dy * e2x;
  final det = e1x * px + e1y * py + e1z * pz;
  if (det.abs() < 1e-12) return null;
  final tx = view.ex - v[o], ty = view.ey - v[o + 1], tz = view.ez - v[o + 2];
  final u = (tx * px + ty * py + tz * pz) / det;
  final qx = ty * e1z - tz * e1y, qy = tz * e1x - tx * e1z, qz = tx * e1y - ty * e1x;
  final w = (dx * qx + dy * qy + dz * qz) / det;
  if (u < -1e-6 || w < -1e-6 || u + w > 1 + 1e-6) return null;
  final k = (e2x * qx + e2y * qy + e2z * qz) / det;
  if (k <= 0) return null;
  return (view.ex + dx * k, view.ey + dy * k, view.ez + dz * k);
}

/// Normal of triangle [t] from its winding (not normalised).
(double, double, double) normalOf(Float32List v, int t) {
  final o = t * 9;
  final ax = v[o + 3] - v[o], ay = v[o + 4] - v[o + 1], az = v[o + 5] - v[o + 2];
  final bx = v[o + 6] - v[o], by = v[o + 7] - v[o + 1], bz = v[o + 8] - v[o + 2];
  return (ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx);
}

// --- Drawing ----------------------------------------------------------------

class MeshPainter extends CustomPainter {
  final Float32List v;
  final Camera cam;
  final List<double> bed;
  final Color color, plate, grid;
  final int? highlight;

  /// Colour faces that overhang more than 45° (and aren't on the plate).
  final bool overhangs;

  /// Draw the model's bounding box with its size.
  final bool box;

  /// Only draw triangles that start below this height (a section view).
  final double? clipZ;

  /// Colour the model by height: blue at the bottom to red at the top.
  final bool byHeight;

  /// Draw the triangle edges (up to 30 000 triangles).
  final bool wireframe;

  /// Measuring points (plate mm), joined by a line.
  final List<(double, double, double)> marks;

  MeshPainter(
    this.v,
    this.cam,
    this.bed, {
    required this.color,
    required this.plate,
    required this.grid,
    this.highlight,
    this.overhangs = false,
    this.box = false,
    this.clipZ,
    this.byHeight = false,
    this.wireframe = false,
    this.marks = const [],
  });

  @override
  void paint(Canvas canvas, Size size) {
    final view = Projection(cam, size);
    final s = Float32List(2);
    Offset at(double x, double y, double z) {
      view.project(x, y, z, s, 0);
      return Offset(s[0], s[1]);
    }

    final (w, d, h) = (bed[0], bed[1], bed[2]);
    final bottom = [at(0, 0, 0), at(w, 0, 0), at(w, d, 0), at(0, d, 0)];
    canvas.drawPath(Path()..addPolygon(bottom, true), Paint()..color = plate);
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var x = 0.0; x <= w + 0.1; x += 50) {
      canvas.drawLine(at(x, 0, 0), at(x, d, 0), line);
    }
    for (var y = 0.0; y <= d + 0.1; y += 50) {
      canvas.drawLine(at(0, y, 0), at(w, y, 0), line);
    }

    // Model: project, shade, sort back to front.
    final n = v.length ~/ 9;
    final pos = Float32List(n * 6), depth = Float32List(n), shade = Float32List(n);
    final order = <int>[];
    // Light from over the viewer's shoulder.
    final lx = -view.fx + view.ux * 0.6, ly = -view.fy + view.uy * 0.6, lz = -view.fz + view.uz * 0.6;
    final ll = math.sqrt(lx * lx + ly * ly + lz * lz);
    var minZ = double.infinity;
    if (overhangs) {
      for (var i = 2; i < v.length; i += 3) {
        if (v[i] < minZ) minZ = v[i];
      }
    }
    final over = overhangs ? Uint8List(n) : null;
    var zLo = double.infinity, zHi = -double.infinity;
    if (byHeight) {
      for (var i = 2; i < v.length; i += 3) {
        zLo = math.min(zLo, v[i]);
        zHi = math.max(zHi, v[i]);
      }
    }
    for (var t = 0; t < n; t++) {
      if (clipZ != null && math.min(v[t * 9 + 2], math.min(v[t * 9 + 5], v[t * 9 + 8])) > clipZ!) continue;
      var dd = 0.0, behind = false;
      for (var k = 0; k < 3; k++) {
        final z = view.project(v[t * 9 + k * 3], v[t * 9 + k * 3 + 1], v[t * 9 + k * 3 + 2], pos, t * 6 + k * 2);
        behind |= z < Projection.near;
        dd += z;
      }
      if (behind) continue;
      final (nx, ny, nz) = normalOf(v, t);
      final nl = math.sqrt(nx * nx + ny * ny + nz * nz);
      shade[t] = nl == 0 ? 0.5 : ((nx * lx + ny * ly + nz * lz) / (nl * ll)).abs();
      if (over != null &&
          nl > 0 &&
          nz / nl < -math.sqrt1_2 &&
          // Not lying flat on the plate; a ramp from the plate still counts.
          math.max(v[t * 9 + 2], math.max(v[t * 9 + 5], v[t * 9 + 8])) > minZ + 0.2) {
        over[t] = 1;
      }
      depth[t] = dd;
      order.add(t);
    }
    order.sort((a, b) => depth[b].compareTo(depth[a]));
    final out = Float32List(order.length * 6);
    final cols = Int32List(order.length * 3);
    for (var i = 0; i < order.length; i++) {
      final t = order[i];
      out.setRange(i * 6, i * 6 + 6, pos, t * 6);
      final base = t == highlight
          ? Colors.white
          : (over != null && over[t] == 1
                ? const Color(0xFFFF5470)
                : byHeight
                ? heightColor(((v[t * 9 + 2] + v[t * 9 + 5] + v[t * 9 + 8]) / 3 - zLo) / math.max(1e-6, zHi - zLo))
                : color);
      final k = 0.35 + 0.65 * shade[t];
      final c = Color.from(alpha: 1, red: base.r * k, green: base.g * k, blue: base.b * k);
      cols.fillRange(i * 3, i * 3 + 3, c.toARGB32());
    }
    if (order.isNotEmpty) {
      canvas.drawVertices(ui.Vertices.raw(ui.VertexMode.triangles, out, colors: cols), BlendMode.dst, Paint());
      if (wireframe && order.length <= 30000) {
        final e = Float32List(order.length * 12);
        for (var i = 0; i < order.length; i++) {
          final o = i * 6;
          // a-b, b-c, c-a as line pairs.
          e.setAll(i * 12, [
            out[o],
            out[o + 1],
            out[o + 2],
            out[o + 3],
            out[o + 2],
            out[o + 3],
            out[o + 4],
            out[o + 5],
            out[o + 4],
            out[o + 5],
            out[o],
            out[o + 1],
          ]);
        }
        canvas.drawRawPoints(
          ui.PointMode.lines,
          e,
          Paint()
            ..color = Colors.black.withValues(alpha: 0.35)
            ..strokeWidth = 0.6,
        );
      }
    }

    // Build volume outline.
    final outline = Paint()
      ..color = grid
      ..style = PaintingStyle.stroke;
    final top = [at(0, 0, h), at(w, 0, h), at(w, d, h), at(0, d, h)];
    canvas.drawPath(Path()..addPolygon(top, true), outline);
    for (var i = 0; i < 4; i++) {
      canvas.drawLine(bottom[i], top[i], outline);
    }

    if (marks.isNotEmpty) {
      final mp = Paint()
        ..color = const Color(0xFFFF5470)
        ..strokeWidth = 2;
      final pts = [for (final m in marks) at(m.$1, m.$2, m.$3)];
      if (pts.length == 2) canvas.drawLine(pts[0], pts[1], mp);
      for (final q in pts) {
        canvas.drawCircle(q, 4, mp);
      }
    }

    if (box && v.length >= 9) {
      final (lo, hi) = meshBounds(v);
      final c = [
        for (final z in [lo[2], hi[2]])
          for (final (x, y) in [(lo[0], lo[1]), (hi[0], lo[1]), (hi[0], hi[1]), (lo[0], hi[1])]) at(x, y, z),
      ];
      final p = Paint()
        ..color = color
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke;
      for (var i = 0; i < 4; i++) {
        canvas.drawLine(c[i], c[(i + 1) % 4], p);
        canvas.drawLine(c[4 + i], c[4 + (i + 1) % 4], p);
        canvas.drawLine(c[i], c[4 + i], p);
      }
      void label(Offset a, Offset b, double mm) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${mm.toStringAsFixed(1)} mm',
            style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700, backgroundColor: plate),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, (a + b) / 2 - Offset(tp.width / 2, tp.height / 2));
      }

      label(c[0], c[1], hi[0] - lo[0]);
      label(c[1], c[2], hi[1] - lo[1]);
      label(c[1], c[5], hi[2] - lo[2]);
    }
  }

  @override
  bool shouldRepaint(MeshPainter o) => true; // the camera is mutable
}

/// The plate and model: drag to orbit, pinch or scroll to zoom, two fingers
/// to pan. Dragging on the model moves it on the plate instead ([onMove]);
/// in [layFlat] mode a tap picks the face to lay it on ([onFace]).
class MeshView extends StatefulWidget {
  final Float32List mesh;
  final List<double> bed;
  final Color color;
  final bool layFlat;
  final void Function(double dx, double dy)? onMove;
  final void Function(int triangle)? onFace;

  /// Called after a key toggled a view option (measure, wireframe…), so
  /// the parent's buttons can show it.
  final VoidCallback? onToggled;
  const MeshView({
    super.key,
    required this.mesh,
    required this.bed,
    required this.color,
    this.layFlat = false,
    this.onMove,
    this.onFace,
    this.onToggled,
  });
  @override
  State<MeshView> createState() => MeshViewState();
}

class MeshViewState extends State<MeshView> {
  late Camera cam = Camera.forBed(widget.bed);
  Size _size = Size.zero;
  Offset? _grab; // plate point under the finger while moving the model
  double _scale = 1;
  int? _hover;

  /// Overhangs in red, the size box, and a section height (null = whole model).
  bool overhangs = false, box = false, byHeight = false, wireframe = false;

  /// Measuring: tap two points on the model.
  bool measuring = false;
  (double, double, double)? _m1, _m2;

  void toggleMeasure() => setState(() {
    measuring = !measuring;
    _m1 = _m2 = null;
  });

  /// "23.4 mm (ΔX … ΔY … ΔZ …)" between the two picked points, or a prompt.
  String get measureLabel {
    if (_m1 == null) return 'Tap a point on the model';
    if (_m2 == null) return 'Tap a second point';
    final (a, b) = (_m1!, _m2!);
    final dx = b.$1 - a.$1, dy = b.$2 - a.$2, dz = b.$3 - a.$3;
    return '${math.sqrt(dx * dx + dy * dy + dz * dz).toStringAsFixed(2)} mm '
        '(ΔX ${dx.abs().toStringAsFixed(1)}, ΔY ${dy.abs().toStringAsFixed(1)}, ΔZ ${dz.abs().toStringAsFixed(1)})';
  }

  void _measureTap(Offset at) {
    final t = pick(widget.mesh, _view, at);
    if (t == null) return;
    final pt = hitPoint(widget.mesh, _view, at, t);
    if (pt == null) return;
    setState(() {
      if (_m1 == null || _m2 != null) {
        _m1 = pt;
        _m2 = null;
      } else {
        _m2 = pt;
      }
    });
  }

  double? clipZ;
  final _focus = FocusNode(debugLabel: 'model view');

  void reset() => setState(() => cam = Camera.forBed(widget.bed));

  /// Look from a standard direction (see [viewFrom]).
  void look(String view) => setState(() => viewFrom(cam, view));

  /// Zoom to the model.
  void fit() => setState(() => fitCamera(cam, widget.mesh));

  void toggleOverhangs() => setState(() => overhangs = !overhangs);
  void toggleBox() => setState(() => box = !box);
  void toggleHeight() => setState(() => byHeight = !byHeight);
  void toggleWireframe() => setState(() => wireframe = !wireframe);
  void setClip(double? z) => setState(() => clipZ = z);

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  /// The view toggle for a plain letter key (no ⌘/Ctrl), or null.
  VoidCallback? _toggleFor(KeyEvent e) {
    final hw = HardwareKeyboard.instance;
    if (e is! KeyDownEvent || hw.isMetaPressed || hw.isControlPressed) return null;
    return {
      LogicalKeyboardKey.keyM: toggleMeasure,
      LogicalKeyboardKey.keyW: toggleWireframe,
      LogicalKeyboardKey.keyO: toggleOverhangs,
      LogicalKeyboardKey.keyH: toggleHeight,
      LogicalKeyboardKey.keyB: toggleBox,
    }[e.logicalKey];
  }

  /// Arrows orbit, +/− zoom, 0 resets, F fits, 1–5 pick a view;
  /// M measure, W wireframe, O overhangs, H colour by height, B size box.
  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    void orbit(double dy, double dp) => setState(() {
      cam.yaw += dy;
      cam.pitch = (cam.pitch + dp).clamp(-0.2, 1.55);
    });
    if (k == LogicalKeyboardKey.arrowLeft) {
      orbit(0.1, 0);
    } else if (k == LogicalKeyboardKey.arrowRight) {
      orbit(-0.1, 0);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      orbit(0, 0.08);
    } else if (k == LogicalKeyboardKey.arrowDown) {
      orbit(0, -0.08);
    } else if (k == LogicalKeyboardKey.equal || k == LogicalKeyboardKey.add || k == LogicalKeyboardKey.numpadAdd) {
      setState(() => cam.dist = (cam.dist * 0.85).clamp(30.0, 3000.0));
    } else if (k == LogicalKeyboardKey.minus || k == LogicalKeyboardKey.numpadSubtract) {
      setState(() => cam.dist = (cam.dist / 0.85).clamp(30.0, 3000.0));
    } else if (k == LogicalKeyboardKey.digit0) {
      reset();
    } else if (k == LogicalKeyboardKey.keyF) {
      fit();
    } else if (const {'1': 'top', '2': 'front', '3': 'right', '4': 'left', '5': 'iso'}[k.keyLabel] case final v?) {
      look(v);
    } else if (_toggleFor(e) case final toggle?) {
      toggle();
      widget.onToggled?.call();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  void didUpdateWidget(MeshView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bed[0] != widget.bed[0]) cam = Camera.forBed(widget.bed);
    if (!widget.layFlat) _hover = null;
    if (!identical(oldWidget.mesh, widget.mesh)) {
      _coarse = null;
      _bounds = null;
      // Measured points belong to the old placement.
      _m1 = _m2 = null;
    }
  }

  /// True while a finger or the mouse turns or zooms the view.
  bool _turning = false;
  Float32List? _coarse;
  (List<double>, List<double>)? _bounds; // for the screen-reader label, per mesh

  /// What to draw: while turning a big model, a lighter copy keeps it smooth.
  Float32List get _drawMesh {
    if (!_turning || widget.mesh.length ~/ 9 <= lightTriangles) return widget.mesh;
    return _coarse ??= decimate(Mesh(widget.mesh), lightTriangles).v;
  }

  Projection get _view => Projection(cam, _size);

  void _start(ScaleStartDetails d) {
    _scale = 1;
    _grab = null;
    if (d.pointerCount == 1 &&
        !widget.layFlat &&
        !measuring &&
        widget.onMove != null &&
        pick(widget.mesh, _view, d.localFocalPoint) != null) {
      _grab = _view.onPlate(d.localFocalPoint);
    }
    _turning = _grab == null;
  }

  int _pointers = 0;

  void _update(ScaleUpdateDetails d) {
    // A finger lifted or added mid-pinch restarts d.scale at 1: rebase so
    // the view doesn't jump.
    if (d.pointerCount != _pointers) {
      _pointers = d.pointerCount;
      _scale = d.scale;
    }
    setState(() {
      if (d.pointerCount >= 2) {
        cam.dist = (cam.dist * _scale / d.scale).clamp(30.0, 3000.0);
        _scale = d.scale;
        final (x, y, z) = _view.pan(d.focalPointDelta, cam.dist);
        cam
          ..tx += x
          ..ty += y
          ..tz = (cam.tz + z).clamp(0.0, widget.bed[2]);
      } else if (_grab != null) {
        final p = _view.onPlate(d.localFocalPoint);
        if (p == null) return;
        widget.onMove!(p.dx - _grab!.dx, p.dy - _grab!.dy);
        _grab = p;
      } else {
        cam.yaw -= d.focalPointDelta.dx * 0.01;
        cam.pitch = (cam.pitch + d.focalPointDelta.dy * 0.01).clamp(-0.2, 1.55);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        _size = box.biggest;
        final (lo, hi) = _bounds ??= meshBounds(widget.mesh);
        return Semantics(
          label: widget.mesh.length < 9
              ? '3D view of the plate'
              : '3D view: model ${(hi[0] - lo[0]).toStringAsFixed(0)} by ${(hi[1] - lo[1]).toStringAsFixed(0)} by '
                    '${(hi[2] - lo[2]).toStringAsFixed(0)} millimetres. Arrow keys turn the view, plus and minus zoom, F fits.',
          child: Focus(
            focusNode: _focus,
            onKeyEvent: _key,
            child: Listener(
              onPointerDown: (_) => _focus.requestFocus(),
              onPointerSignal: (e) {
                if (e is PointerScrollEvent) {
                  setState(() => cam.dist = (cam.dist * math.exp(e.scrollDelta.dy * 0.002)).clamp(30.0, 3000.0));
                }
              },
              child: MouseRegion(
                cursor: widget.layFlat ? SystemMouseCursors.precise : SystemMouseCursors.grab,
                onHover: widget.layFlat
                    ? (e) => setState(() => _hover = pick(widget.mesh, _view, e.localPosition))
                    : null,
                child: GestureDetector(
                  onScaleStart: _start,
                  onScaleUpdate: _update,
                  onScaleEnd: (_) => setState(() {
                    _grab = null;
                    _turning = false;
                  }),
                  onTapUp: measuring
                      ? (d) => _measureTap(d.localPosition)
                      : widget.layFlat
                      ? (d) {
                          final t = pick(widget.mesh, _view, d.localPosition);
                          if (t != null) widget.onFace?.call(t);
                        }
                      : null,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          size: Size.infinite,
                          painter: MeshPainter(
                            _drawMesh,
                            cam,
                            widget.bed,
                            color: widget.color,
                            plate: scheme.surfaceContainerHighest,
                            grid: scheme.outlineVariant,
                            highlight: _hover,
                            overhangs: overhangs,
                            box: this.box,
                            clipZ: clipZ,
                            byHeight: byHeight,
                            wireframe: wireframe,
                            marks: [?_m1, ?_m2],
                          ),
                        ),
                      ),
                      if (measuring)
                        Positioned(
                          left: 8,
                          bottom: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(measureLabel, style: const TextStyle(fontSize: 13)),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
