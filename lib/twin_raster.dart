import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

/// A small software renderer with a depth buffer for the live 3D view.
///
/// Flutter's canvas has no depth test, so drawing triangles back to front
/// makes parts that sit flush on each other (a logo on a cover, a door frame
/// around glass) flicker in and out. This keeps, per pixel, the nearest
/// surface instead, with smooth shading, then draws glass on top, sorted and
/// blended. Pure Dart, so it runs in a background isolate ([TwinRasterWorker]).

/// Material codes in a tint's alpha byte (see TwinModel in printer_twin.dart).
const rasterShell = 0xFE, rasterGlass = 0x40, rasterInside = 0xFD, rasterDecal = 0xFC, rasterDarkGlass = 0x9E;

/// One moving group: triangles (9 floats each), optional per-corner normals
/// (int8 x 9, /127) and per-triangle tints (ARGB; 0 = the group's colour).
class RasterGroup {
  final Float32List v;
  final Int8List? n;
  final Uint32List? tint;
  const RasterGroup(this.v, this.n, this.tint);
}

/// Everything that changes per frame. [view] is the camera as
/// ex, ey, ez, fx, fy, fz, rx, ry, ux, uy, uz, focal, cx, cy (Projection's
/// fields, scaled to the pixel size); [offsets] is dx, dy, dz per group;
/// [turns] is angle (radians, about a vertical line), x, y of that line per
/// group, or empty for none (the door swinging on its hinge).
class RasterFrame {
  final int width, height;
  final List<double> view, offsets;
  final List<int> groupColors; // ARGB per group, for untinted triangles
  final bool cutaway;
  final List<double> turns;

  /// The one group that moves from frame to frame (the door while it swings), or
  /// -1. Everything else is drawn once and kept (see [RasterCache]), so each
  /// frame only redraws this group: the swing stays smooth at full quality.
  final int late;

  /// Only rows [y0, y1) are drawn (one strip of the picture per worker, so a frame
  /// is drawn by several workers at once); the result holds just those rows.
  final int y0;
  final int? _y1;
  int get y1 => _y1 ?? height;
  const RasterFrame(
    this.width,
    this.height,
    this.view,
    this.offsets,
    this.groupColors,
    this.cutaway, [
    this.turns = const [],
    this.late = -1,
    this.y0 = 0,
    int? y1,
  ]) : _y1 = y1;

  /// This frame, but only rows [from, to).
  RasterFrame strip(int from, int to) =>
      RasterFrame(width, height, view, offsets, groupColors, cutaway, turns, late, from, to);

  /// What the kept picture depends on: everything but the [late] group's turn.
  String get baseKey => [
    width,
    height,
    ...view,
    ...offsets,
    ...groupColors,
    cutaway,
    late,
    y0,
    y1,
    for (var i = 0; i < turns.length; i++)
      if (i ~/ 3 != late) turns[i],
  ].join(',');

  List<Object> toMessage() => [width, height, view, offsets, groupColors, cutaway, turns, late, y0, y1];
  static RasterFrame fromMessage(List m) => RasterFrame(
    m[0] as int,
    m[1] as int,
    (m[2] as List).cast<double>(),
    (m[3] as List).cast<double>(),
    (m[4] as List).cast<int>(),
    m[5] as bool,
    (m[6] as List).cast<double>(),
    m[7] as int,
    m[8] as int,
    m[9] as int,
  );
}

/// RGBA pixels (not premultiplied) of [groups] seen as [f] describes, and the
/// depth buffer (1/depth per pixel, 0 = empty; glass leaves no depth) so lines
/// drawn on top can be hidden behind solid parts. Empty pixels are transparent.
/// The picture of everything but a frame's moving group, kept between frames.
class RasterCache {
  String? key;
  Float32List? invDepth, rgb, alpha;
}

(Uint8List, Float32List) rasterize(List<RasterGroup> groups, RasterFrame f, {RasterCache? cache}) {
  final w = f.width, view = f.view;
  final ex = view[0], ey = view[1], ez = view[2], fx = view[3], fy = view[4], fz = view[5];
  final rx = view[6], ry = view[7], ux = view[8], uy = view[9], uz = view[10];
  final focal = view[11], cx = view[12], cy = view[13];
  // Lighting as the approved renders: a key light from over your shoulder, a
  // softer fill from the other side, and a little shine.
  (double, double, double) unit(double x, double y, double z) {
    final l = math.sqrt(x * x + y * y + z * z);
    return (x / l, y / l, z / l);
  }

  final (lx, ly, lz) = unit(-fx + ux * 0.6 - rx * 0.3, -fy + uy * 0.6 - ry * 0.3, -fz + uz * 0.6);
  final (mx, my, mz) = unit(-fx * 0.5 + rx * 0.8 + ux * 0.2, -fy * 0.5 + ry * 0.8 + uy * 0.2, -fz * 0.5 + uz * 0.2);

  // Buffers hold only this frame's strip of rows: [top, bottom).
  final top = f.y0, bottom = f.y1, bh = bottom - top;
  final invDepth = Float32List(w * bh); // 1/depth, 0 = nothing yet (larger is nearer)
  final rgb = Float32List(w * bh * 3);
  final alpha = Float32List(w * bh);
  final sx = Float32List(3), sy = Float32List(3), sz = Float32List(3);
  final cr = Float32List(3), cg = Float32List(3), cb = Float32List(3);
  final glass = <(double, int, int, double)>[]; // (1/depth sum, group, index, alpha)

  // The current group's turn about a vertical line (the door on its hinge).
  var tc = 1.0, ts = 0.0, tx = 0.0, ty = 0.0;
  void turnFor(int gi) {
    final t = f.turns;
    final a = t.length > gi * 3 ? t[gi * 3] : 0.0;
    tc = math.cos(a);
    ts = math.sin(a);
    tx = a == 0 ? 0 : t[gi * 3 + 1];
    ty = a == 0 ? 0 : t[gi * 3 + 2];
  }

  // Project one triangle into sx/sy/sz (sz = 1/depth); false if behind the camera.
  bool project(Float32List v, int i, double dx, double dy, double dz) {
    for (var k = 0; k < 3; k++) {
      var x = v[i + k * 3], y = v[i + k * 3 + 1];
      if (ts != 0) {
        final ax = x - tx, ay = y - ty;
        x = tx + ax * tc - ay * ts;
        y = ty + ax * ts + ay * tc;
      }
      final px = x + dx - ex, py = y + dy - ey, pz = v[i + k * 3 + 2] + dz - ez;
      final d = px * fx + py * fy + pz * fz;
      if (d < 1) return false;
      final kk = focal / d;
      sx[k] = cx + (px * rx + py * ry) * kk;
      sy[k] = cy - (px * ux + py * uy + pz * uz) * kk;
      sz[k] = 1 / d;
    }
    return true;
  }

  // Light at one corner with normal (nx, ny, nz): diffuse factor and shine.
  (double, double) light(double nx, double ny, double nz, bool twoSided) {
    if (ts != 0) {
      final ax = nx * tc - ny * ts;
      ny = nx * ts + ny * tc;
      nx = ax;
    }
    var k = nx * lx + ny * ly + nz * lz, m = nx * mx + ny * my + nz * mz;
    if (twoSided && k < 0) {
      k = -k;
      m = -m;
    }
    final d = (k > 0 ? k : 0) * 0.75 + (m > 0 ? m : 0) * 0.25;
    // Shine: the key light's reflection towards the camera (which looks along f).
    final rv = 2 * k * (-(nx * fx + ny * fy + nz * fz)) - (-(lx * fx + ly * fy + lz * fz));
    final sh = k > 0 && rv > 0 ? math.pow(rv, 32) * 0.29 * 255 : 0.0;
    return (0.5 + 0.65 * d, sh.toDouble());
  }

  // Corner colours (0..255) of the triangle at [i] into cr/cg/cb.
  void shade(RasterGroup g, int i, int argb) {
    final r = (argb >> 16) & 0xFF, gg = (argb >> 8) & 0xFF, b = argb & 0xFF;
    final n = g.n;
    if (n != null) {
      for (var k = 0; k < 3; k++) {
        final q = i + k * 3;
        final (s, sh) = light(n[q] / 127, n[q + 1] / 127, n[q + 2] / 127, false);
        cr[k] = math.min(255, r * s + sh);
        cg[k] = math.min(255, gg * s + sh);
        cb[k] = math.min(255, b * s + sh);
      }
      return;
    }
    final v = g.v;
    final ax = v[i + 3] - v[i], ay = v[i + 4] - v[i + 1], az = v[i + 5] - v[i + 2];
    final bx = v[i + 6] - v[i], by = v[i + 7] - v[i + 1], bz = v[i + 8] - v[i + 2];
    final nx = ay * bz - az * by, ny = az * bx - ax * bz, nz = ax * by - ay * bx;
    final nl = math.sqrt(nx * nx + ny * ny + nz * nz);
    final (s, sh) = nl == 0 ? (0.8, 0.0) : light(nx / nl, ny / nl, nz / nl, true);
    for (var k = 0; k < 3; k++) {
      cr[k] = math.min(255, r * s + sh);
      cg[k] = math.min(255, gg * s + sh);
      cb[k] = math.min(255, b * s + sh);
    }
  }

  // Fill the projected triangle: depth-tested, then written (opaque) or blended
  // (glass). [nudge] > 1 lets decals win ties with the cover they sit on.
  void fill(double a, {double nudge = 1}) {
    final x0 = sx[0], y0 = sy[0], x1 = sx[1], y1 = sy[1], x2 = sx[2], y2 = sy[2];
    final area = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0);
    if (area.abs() < 1e-9) return;
    final minX = math.max(0, math.min(x0, math.min(x1, x2)).floor());
    final maxX = math.min(w - 1, math.max(x0, math.max(x1, x2)).ceil());
    final minY = math.max(top, math.min(y0, math.min(y1, y2)).floor());
    final maxY = math.min(bottom - 1, math.max(y0, math.max(y1, y2)).ceil());
    if (minX > maxX || minY > maxY) return;
    final inv = 1 / area;
    for (var y = minY; y <= maxY; y++) {
      final py = y + 0.5;
      for (var x = minX; x <= maxX; x++) {
        final px = x + 0.5;
        final w0 = ((x1 - px) * (y2 - py) - (x2 - px) * (y1 - py)) * inv;
        final w1 = ((x2 - px) * (y0 - py) - (x0 - px) * (y2 - py)) * inv;
        final w2 = 1 - w0 - w1;
        if (w0 < 0 || w1 < 0 || w2 < 0) continue;
        final z = (w0 * sz[0] + w1 * sz[1] + w2 * sz[2]) * nudge;
        final p = (y - top) * w + x;
        if (z <= invDepth[p]) continue;
        final r = w0 * cr[0] + w1 * cr[1] + w2 * cr[2];
        final g = w0 * cg[0] + w1 * cg[1] + w2 * cg[2];
        final b = w0 * cb[0] + w1 * cb[1] + w2 * cb[2];
        if (a >= 1) {
          invDepth[p] = z;
          rgb[p * 3] = r;
          rgb[p * 3 + 1] = g;
          rgb[p * 3 + 2] = b;
          alpha[p] = 1;
        } else {
          // Glass: over what is behind it, never over what is in front of it.
          final da = alpha[p], oa = a + da * (1 - a);
          rgb[p * 3] = (r * a + rgb[p * 3] * da * (1 - a)) / oa;
          rgb[p * 3 + 1] = (g * a + rgb[p * 3 + 1] * da * (1 - a)) / oa;
          rgb[p * 3 + 2] = (b * a + rgb[p * 3 + 2] * da * (1 - a)) / oa;
          alpha[p] = oa;
        }
      }
    }
  }

  // Draws [which] groups: solid parts with the depth test, then their glass far to near.
  void drawGroups(Iterable<int> which) {
    glass.clear();
    for (final gi in which) {
      final g = groups[gi], v = g.v, tint = g.tint;
      final dx = f.offsets[gi * 3], dy = f.offsets[gi * 3 + 1], dz = f.offsets[gi * 3 + 2];
      turnFor(gi);
      for (var i = 0, t = 0; i < v.length; i += 9, t++) {
        final tv = tint == null ? 0 : tint[t];
        final mat = tv >>> 24;
        if (!f.cutaway && mat == rasterInside) continue;
        if (!project(v, i, dx, dy, dz)) continue;
        final see = mat == rasterGlass || mat == rasterDarkGlass || (mat == rasterShell && f.cutaway);
        // Coloured models: faces turned away are skipped (hidden anyway; faster).
        if (tint != null && !see) {
          final area = (sx[1] - sx[0]) * (sy[2] - sy[0]) - (sx[2] - sx[0]) * (sy[1] - sy[0]);
          if (area > 0) continue;
        }
        if (see) {
          glass.add((
            sz[0] + sz[1] + sz[2],
            gi,
            i,
            mat == rasterGlass
                ? 0.22
                : mat == rasterDarkGlass
                ? 0.62
                : 0.06,
          ));
          continue;
        }
        shade(g, i, tv == 0 ? f.groupColors[gi] : (0xFF000000 | (tv & 0xFFFFFF)));
        fill(1, nudge: mat == rasterDecal ? 1.004 : 1);
      }
    }
    // Glass and see-through covers: far to near.
    glass.sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, gi, i, a) in glass) {
      final g = groups[gi];
      turnFor(gi);
      project(g.v, i, f.offsets[gi * 3], f.offsets[gi * 3 + 1], f.offsets[gi * 3 + 2]);
      shade(g, i, 0xFF000000 | (g.tint![i ~/ 9] & 0xFFFFFF));
      fill(a);
    }
  }

  final late = f.late >= 0 && f.late < groups.length ? f.late : -1;
  if (late < 0 || cache == null) {
    drawGroups([for (var i = 0; i < groups.length; i++) i]);
  } else {
    final key = f.baseKey;
    if (cache.key == key) {
      invDepth.setAll(0, cache.invDepth!);
      rgb.setAll(0, cache.rgb!);
      alpha.setAll(0, cache.alpha!);
    } else {
      drawGroups([
        for (var i = 0; i < groups.length; i++)
          if (i != late) i,
      ]);
      cache
        ..key = key
        ..invDepth = Float32List.fromList(invDepth)
        ..rgb = Float32List.fromList(rgb)
        ..alpha = Float32List.fromList(alpha);
    }
    drawGroups([late]);
  }

  _smoothEdges(rgb, alpha, w, bh);

  final out = Uint8List(w * bh * 4);
  for (var p = 0; p < w * bh; p++) {
    final a = alpha[p];
    if (a <= 0) continue;
    // Colours are already 0..255 (shading clamps them); Uint8List truncates.
    out[p * 4] = (rgb[p * 3] + 0.5).toInt();
    out[p * 4 + 1] = (rgb[p * 3 + 1] + 0.5).toInt();
    out[p * 4 + 2] = (rgb[p * 3 + 2] + 0.5).toInt();
    out[p * 4 + 3] = (a * 255 + 0.5).toInt();
  }
  return (out, invDepth);
}

/// Softens jagged edges (a light FXAA-like pass): where a pixel differs a lot
/// from its neighbours (an edge, including the outline against the
/// background), it is blended with them. Flat areas are left sharp.
void _smoothEdges(Float32List rgb, Float32List alpha, int w, int h) {
  // Brightness of every pixel once (it was worked out five times per pixel).
  final luma = Float32List(w * h);
  for (var p = 0; p < w * h; p++) {
    final a = alpha[p];
    if (a > 0) luma[p] = (rgb[p * 3] * 0.3 + rgb[p * 3 + 1] * 0.59 + rgb[p * 3 + 2] * 0.11) * a / 255;
  }
  // Only edge pixels change; their neighbours are read from untouched copies.
  final r0 = Float32List.fromList(rgb), a0 = Float32List.fromList(alpha);
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1, p = y * w + 1; x < w - 1; x++, p++) {
      final l = luma[p], n = luma[p - w], s = luma[p + w], e = luma[p + 1], wv = luma[p - 1];
      final hi = math.max(math.max(l, n), math.max(math.max(s, e), wv));
      final lo = math.min(math.min(l, n), math.min(math.min(s, e), wv));
      if (hi - lo < 0.12) continue;
      // Blend along the edge: half this pixel, half its four neighbours.
      final ap = a0[p] * 0.5;
      var a = ap, r = r0[p * 3] * ap, g = r0[p * 3 + 1] * ap, b = r0[p * 3 + 2] * ap;
      for (var k = 0; k < 4; k++) {
        final q = k == 0
            ? p - w
            : k == 1
            ? p + w
            : k == 2
            ? p - 1
            : p + 1;
        final qa = a0[q] * 0.125;
        a += qa;
        r += r0[q * 3] * qa;
        g += r0[q * 3 + 1] * qa;
        b += r0[q * 3 + 2] * qa;
      }
      alpha[p] = a;
      if (a > 0) {
        rgb[p * 3] = r / a;
        rgb[p * 3 + 1] = g / a;
        rgb[p * 3 + 2] = b / a;
      }
    }
  }
}

/// Renders frames in a background isolate that keeps the model, so orbiting
/// never blocks the UI. One frame at a time; a newer request replaces one that
/// is still waiting (that one gets null).
class TwinRasterWorker {
  final SendPort _send;
  final ReceivePort _recv;
  final Isolate _iso;
  Completer<(Uint8List, Float32List)>? _busy;

  /// Drawing a frame right now (a pool sends new frames only to idle workers).
  bool get busy => _busy != null;
  (RasterFrame, Completer<(Uint8List, Float32List)?>)? _next;

  TwinRasterWorker._(this._send, this._recv, this._iso) {
    _recv.listen((m) {
      final l = m as List;
      _busy?.complete((
        (l[0] as TransferableTypedData).materialize().asUint8List(),
        (l[1] as TransferableTypedData).materialize().asFloat32List(),
      ));
    });
  }

  static Future<TwinRasterWorker> start(List<RasterGroup> groups) async {
    final hello = ReceivePort();
    final iso = await Isolate.spawn(_main, hello.sendPort);
    final send = await hello.first as SendPort;
    final data = ReceivePort();
    send.send([
      data.sendPort,
      [
        for (final g in groups) [g.v, g.n, g.tint],
      ],
    ]);
    return TwinRasterWorker._(send, data, iso);
  }

  /// The pixels and depth for [f], or null if a newer frame replaced this one first.
  Future<(Uint8List, Float32List)?> render(RasterFrame f) {
    if (_busy != null) {
      _next?.$2.complete(null);
      final c = Completer<(Uint8List, Float32List)?>();
      _next = (f, c);
      return c.future;
    }
    return _run(f);
  }

  Future<(Uint8List, Float32List)?> _run(RasterFrame f) async {
    final c = _busy = Completer<(Uint8List, Float32List)>();
    _send.send(f.toMessage());
    final px = await c.future;
    _busy = null;
    final n = _next;
    if (n != null) {
      _next = null;
      _run(n.$1).then(n.$2.complete);
    }
    return px;
  }

  void dispose() {
    _next?.$2.complete(null);
    _next = null;
    _iso.kill(priority: Isolate.immediate);
    _recv.close();
  }

  static void _main(SendPort to) {
    final inbox = ReceivePort();
    to.send(inbox.sendPort);
    SendPort? reply;
    var groups = const <RasterGroup>[];
    final cache = RasterCache();
    inbox.listen((m) {
      if (reply == null) {
        final l = m as List;
        reply = l[0] as SendPort;
        groups = [
          for (final g in (l[1] as List).cast<List>())
            RasterGroup(g[0] as Float32List, g[1] as Int8List?, g[2] as Uint32List?),
        ];
        return;
      }
      final (px, depth) = rasterize(groups, RasterFrame.fromMessage(m as List), cache: cache);
      reply!.send([
        TransferableTypedData.fromList([px]),
        TransferableTypedData.fromList([depth]),
      ]);
    });
  }
}
