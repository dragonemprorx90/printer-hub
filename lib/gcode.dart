import 'dart:async';
import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute, setEquals;
import 'package:flutter/gestures.dart' show GestureBinding, PointerScrollEvent;
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'file_cache.dart';
import 'moonraker.dart';
import 'tools_slice_tools.dart' show toolShortcuts;
import 'ui.dart';

/// Largest thumbnail embedded in a G-code header ("; thumbnail begin WxH N").
/// Orca, PrusaSlicer and Creality Print all write this block.
Uint8List? parseThumbnail(String head) {
  final re = RegExp(
    r'^; thumbnail(?:_(?:PNG|JPG))? begin (\d+)x(\d+) \d+\r?\n([\s\S]*?)^; thumbnail(?:_(?:PNG|JPG))? end',
    multiLine: true,
  );
  Uint8List? best;
  var bestWidth = 0;
  for (final m in re.allMatches(head)) {
    final w = int.parse(m[1]!);
    if (w <= bestWidth) continue;
    final b64 = m[3]!.split('\n').map((l) => l.replaceFirst(RegExp(r'^;\s?'), '').trim()).join();
    try {
      best = base64.decode(b64);
      bestWidth = w;
    } catch (_) {}
  }
  return best;
}

/// File thumbnails, fetched from the first bytes of each file and cached.
class Thumbs {
  static final _cache = <String, Future<Uint8List?>>{};
  static int _active = 0;
  static final _waiting = <Completer<void>>[];

  static Future<Uint8List?> of(MoonrakerClient c, String path) =>
      lruPut(_cache, '${c.host}|$path', () => _load(c, path), cap: 300);

  @visibleForTesting
  static int get cached => _cache.length;

  static Future<Uint8List?> _load(MoonrakerClient c, String path) async {
    // ponytail: at most 4 downloads in flight so a long list doesn't flood
    // the printer's little web server.
    while (_active >= 4) {
      final w = Completer<void>();
      _waiting.add(w);
      await w.future;
    }
    _active++;
    try {
      final key = await c.fileKey(path);
      final known = key == null ? null : await FileCache.get('thumb|$key');
      if (known != null) return known.isEmpty ? null : known;
      final bytes = await c.downloadRange(path, 0, 196607);
      final img = parseThumbnail(latin1.decode(bytes, allowInvalid: true));
      if (key != null) FileCache.put('thumb|$key', img ?? const []).ignore();
      return img;
    } catch (_) {
      return null;
    } finally {
      _active--;
      if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
    }
  }
}

/// Extruding moves of a G-code file, split into layers.
class GcodeModel {
  /// Per layer: x1, y1, x2, y2 for every extruding segment.
  final List<Float32List> layers;
  final List<double> z;
  final double minX, minY, maxX, maxY;

  /// Per layer, the feature of each segment as an index into [typeNames]
  /// (from the slicer's `;TYPE:` comments). Empty when the file has none.
  final List<Uint8List> types;
  final List<String> typeNames;

  /// Per layer: x1, y1, x2, y2 of the travel (non-printing) moves made
  /// while at that layer's height. Empty when not collected.
  final List<Float32List> travels;

  /// Per layer, the speed (mm/s) of each printing segment.
  final List<Float32List> speeds;

  /// Per layer: x, y of each retraction made at that layer's height.
  final List<Float32List> retracts;

  /// Per layer, the tool (T0, T1…) of each printing segment; empty for
  /// single-tool files.
  final List<Uint8List> tools;

  /// Filament colours per tool from the slicer header (ARGB), if given.
  final List<int> toolColors;

  /// The file's byte offset just after the line of each segment, in print order
  /// (empty when not parsed from a file). [segmentsAt] uses it.
  final Int32List lineEnds;

  /// How many segments a printer has made once it has read [bytePos] bytes of the
  /// file (virtual_sdcard.file_position), or null without [lineEnds].
  int? segmentsAt(int bytePos) {
    if (lineEnds.isEmpty) return null;
    var lo = 0, hi = lineEnds.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (lineEnds[mid] <= bytePos) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  GcodeModel(
    this.layers,
    this.z,
    this.minX,
    this.minY,
    this.maxX,
    this.maxY, {
    this.types = const [],
    this.typeNames = const [],
    this.travels = const [],
    this.speeds = const [],
    this.retracts = const [],
    this.tools = const [],
    this.toolColors = const [],
    Int32List? lineEnds,
  }) : lineEnds = lineEnds ?? Int32List(0);

  /// Seconds to print each layer (line length ÷ speed, travel not counted):
  /// a rough guide that tracks the real time per layer.
  List<double> get layerSeconds {
    final out = List<double>.filled(layers.length, 0);
    for (var l = 0; l < layers.length && l < speeds.length; l++) {
      final p = layers[l], sp = speeds[l];
      var sum = 0.0;
      for (var i = 0; i < sp.length; i++) {
        if (sp[i] <= 0) continue;
        final dx = p[i * 4 + 2] - p[i * 4], dy = p[i * 4 + 3] - p[i * 4 + 1];
        sum += math.sqrt(dx * dx + dy * dy) / sp[i];
      }
      out[l] = sum;
    }
    return out;
  }

  /// Slowest and fastest printing speed in the file (mm/s), or (0, 0).
  (double, double) get speedRange {
    var lo = double.infinity, hi = 0.0;
    for (final l in speeds) {
      for (final v in l) {
        if (v < lo) lo = v;
        if (v > hi) hi = v;
      }
    }
    return lo.isFinite ? (lo, hi) : (0, 0);
  }

  int get segments => layers.fold(0, (n, l) => n + l.length ~/ 4);
  bool get isEmpty => layers.isEmpty;
}

/// `G01` → `G1`, `g1` → `G1`, `M083` → `M83`.
String normalizeCommand(String word) {
  final w = word.toUpperCase();
  final m = RegExp(r'^([GM])0*(\d+)(\.\d+)?$').firstMatch(w);
  return m == null ? w : '${m[1]}${m[2]}${m[3] ?? ''}';
}

// ponytail: no exponents ("1e3"): packed lines like G1X10E5 need E as an axis.
final _param = RegExp(r'([A-Z])\s*([-+]?(?:\d+\.?\d*|\.\d+))');

/// The letter → number arguments of a G-code line, spaced (`G1 X1 Y2`) or
/// packed (`G1X1Y2`). [rest] is the line after the command word.
Map<String, double> gcodeParams(String rest) => {
  for (final m in _param.allMatches(rest.toUpperCase())) m[1]!: ?double.tryParse(m[2]!),
};

/// Points along a G2 (clockwise, [cw]) or G3 arc from (x, y) to (tx, ty)
/// around (x + i, y + j), about one per mm (at least 4), ending at the
/// target.
List<(double, double)> arcPoints(double x, double y, double tx, double ty, double i, double j, {required bool cw}) {
  final cx = x + i, cy = y + j;
  final r = math.sqrt(i * i + j * j);
  if (r < 1e-6) return [(tx, ty)];
  final a0 = math.atan2(y - cy, x - cx);
  final a1 = math.atan2(ty - cy, tx - cx);
  var sweep = a1 - a0;
  if (cw && sweep >= -1e-9) sweep -= 2 * math.pi;
  if (!cw && sweep <= 1e-9) sweep += 2 * math.pi;
  final n = (sweep.abs() * r).ceil().clamp(4, 720);
  return [
    for (var k = 1; k < n; k++) (cx + r * math.cos(a0 + sweep * k / n), cy + r * math.sin(a0 + sweep * k / n)),
    (tx, ty),
  ];
}

/// Reads G-code bytes line by line without making a string per line: files run
/// to millions of lines, and strings and regexes were most of the parse time.
/// Finds the same words as [normalizeCommand] and [gcodeParams].
class GcodeReader {
  final Uint8List b;
  GcodeReader(this.b);

  int _start = 0, _end = 0, _code = 0, _args = 0;

  /// The byte offset just after the current line.
  int next = 0;

  /// The command's letter as upper-case ASCII (0: not a G-code word) and its
  /// number; -1 for a number with a decimal part (`G29.1`).
  int letter = 0, number = 0;

  final _v = Float64List(26);
  int _has = 0;

  /// Argument [axis] (an upper-case ASCII letter), after [readArgs].
  bool has(int axis) => _has & (1 << (axis - 65)) != 0;
  double get(int axis) => _v[axis - 65];
  double or(int axis, double other) => has(axis) ? get(axis) : other;

  /// Goes to the next line; false at the end.
  bool nextLine() {
    final b = this.b, n = b.length;
    var i = next;
    if (i >= n) return false;
    _start = i;
    var semi = -1;
    while (i < n) {
      final c = b[i];
      if (c == 10 || c == 13) break;
      if (c == 59 && semi < 0) semi = i;
      i++;
    }
    _end = i;
    _code = semi < 0 ? i : semi;
    next = i >= n ? n : (b[i] == 13 && i + 1 < n && b[i + 1] == 10 ? i + 2 : i + 1);
    _readWord();
    return true;
  }

  void _readWord() {
    final b = this.b;
    letter = 0;
    number = 0;
    var i = _start;
    while (i < _code && b[i] <= 32) {
      i++;
    }
    if (i + 1 >= _code) return;
    final c = b[i] & 0xDF; // upper case
    if (c < 65 || c > 90 || !_digit(b[i + 1])) return;
    i++;
    var v = 0;
    while (i < _code && _digit(b[i])) {
      if (v < 1 << 40) v = v * 10 + b[i] - 48;
      i++;
    }
    if (i + 1 < _code && b[i] == 46 && _digit(b[i + 1])) {
      v = -1;
      i++;
      while (i < _code && _digit(b[i])) {
        i++;
      }
    }
    letter = c;
    number = v;
    _args = i;
  }

  static bool _digit(int c) => c >= 48 && c <= 57;

  static final _pow10 = Float64List.fromList([for (var i = 0; i <= 15; i++) math.pow(10, i).toDouble()]);

  /// Reads the numbers after the command word.
  void readArgs() {
    final b = this.b, end = _code;
    _has = 0;
    var i = _args;
    while (i < end) {
      final c = b[i++] & 0xDF;
      if (c < 65 || c > 90 || b[i - 1] < 65) continue;
      var j = i;
      while (j < end && b[j] <= 32) {
        j++;
      }
      final from = j;
      var neg = false;
      if (j < end && (b[j] == 45 || b[j] == 43)) {
        neg = b[j] == 45;
        j++;
      }
      var mant = 0, digits = 0, places = 0;
      while (j < end && _digit(b[j])) {
        if (digits < 18) mant = mant * 10 + b[j] - 48;
        digits++;
        j++;
      }
      if (j < end && b[j] == 46 && (digits > 0 || (j + 1 < end && _digit(b[j + 1])))) {
        j++;
        while (j < end && _digit(b[j])) {
          if (digits < 18) mant = mant * 10 + b[j] - 48;
          digits++;
          places++;
          j++;
        }
      }
      if (digits == 0) continue;
      // Up to 15 digits both sides are exact, so this rounds like double.parse.
      final v = digits <= 15
          ? (neg ? -(mant / _pow10[places]) : mant / _pow10[places])
          : double.parse(String.fromCharCodes(b, from, j));
      _v[c - 65] = v;
      _has |= 1 << (c - 65);
      i = j;
    }
  }

  /// The comment after the first `;`, trimmed, or null.
  String? get comment => _code == _end ? null : utf8.decode(_cut(_code + 1, _end), allowMalformed: true).trim();

  /// The line without its comment, trimmed.
  String get line => utf8.decode(_cut(_start, _code), allowMalformed: true).trim();

  /// Whether the comment starts (after spaces) with [ascii].
  bool commentStarts(String ascii) {
    var i = _code + 1;
    while (i < _end && b[i] <= 32) {
      i++;
    }
    if (i + ascii.length > _end) return false;
    for (var k = 0; k < ascii.length; k++) {
      if (b[i + k] != ascii.codeUnitAt(k)) return false;
    }
    return true;
  }

  Uint8List _cut(int from, int to) => Uint8List.sublistView(b, from, to);
}

/// ASCII codes of the G-code letters used below.
const kE = 69, kF = 70, kG = 71, kI = 73, kJ = 74, kM = 77, kT = 84, kX = 88, kY = 89, kZ = 90;

/// A growing list of 32-bit floats (a `List<double>` boxes every number).
class _Floats {
  var _d = Float32List(1024);
  int length = 0;
  void add(double v) {
    if (length == _d.length) _d = Float32List(length * 2)..setAll(0, _d);
    _d[length++] = v;
  }

  void add4(double a, double b, double c, double d) {
    if (length + 4 > _d.length) _d = Float32List(_d.length * 2)..setAll(0, _d);
    _d[length] = a;
    _d[length + 1] = b;
    _d[length + 2] = c;
    _d[length + 3] = d;
    length += 4;
  }

  /// Cut at [starts] (one per layer), each list [per] floats per unit.
  List<Float32List> split(List<int> starts, int per) => [
    for (var i = 0; i < starts.length; i++)
      _d.sublist(starts[i] * per, i + 1 < starts.length ? starts[i + 1] * per : length),
  ];
}

class _Ints<L extends List<int>> {
  L _d;
  final L Function(int) _make;
  int length = 0;
  _Ints(this._make) : _d = _make(1024);
  void add(int v) {
    if (length == _d.length) _d = _make(length * 2)..setAll(0, _d);
    _d[length++] = v;
  }
}

/// A print file downloaded and parsed off the UI thread. The last few are kept,
/// so the layer view and the live 3D view share one.
Future<GcodeModel> loadGcode(MoonrakerClient c, String path, {GcodeModel Function(Uint8List)? parse}) async {
  final key = await c.fileKey(path);
  Future<GcodeModel> load() async => compute(parse ?? parseGcodeBytes, await c.download(path));
  if (key == null) return load();
  final id = '$key|${parse != null}';
  try {
    return await lruPut(_models, id, load, cap: 4);
  } catch (_) {
    _models.remove(id); // try again next time
    rethrow;
  }
}

final _models = <String, Future<GcodeModel>>{};

/// [parseGcodeBytes] for text.
GcodeModel parseGcode(String text) => parseGcodeBytes(utf8.encode(text));

/// Parses extrusion moves. Top-level so it can run in an isolate (compute).
///
/// Follows Klipper: G90/G91 switch every axis, and E is absolute only while
/// both G90 and M82 are in force (so a `G91 … G90` block for a Z hop keeps
/// relative extrusion from M83). G2/G3 arcs are drawn as arcs.
GcodeModel parseGcodeBytes(Uint8List bytes) {
  double x = 0, y = 0, z = 0, e = 0;
  var absXYZ = true, absExtrude = true;
  // Everything goes in flat lists, cut into layers at the end.
  final segs = _Floats(), travels = _Floats(), speeds = _Floats(), retracts = _Floats();
  final types = _Ints(Uint8List.new), toolsPerSeg = _Ints(Uint8List.new), ends = _Ints(Int32List.new);
  final segAt = <int>[], travelAt = <int>[], retractAt = <int>[];
  var tool = 0, manyTools = false;
  var toolColors = <int>[];
  var feed = 3000.0;
  final typeNames = <String>[];
  var type = -1;
  final zs = <double>[];
  var lastZ = 0.0;
  double minX = double.infinity, minY = double.infinity;
  double maxX = -double.infinity, maxY = -double.infinity;
  final r = GcodeReader(bytes);

  void add(double x1, double y1, double x2, double y2) {
    ends.add(r.next);
    segs.add4(x1, y1, x2, y2);
    types.add(type < 0 ? 0 : type);
    speeds.add(feed / 60);
    toolsPerSeg.add(tool);
    if (x1 < minX) minX = x1;
    if (x2 < minX) minX = x2;
    if (x1 > maxX) maxX = x1;
    if (x2 > maxX) maxX = x2;
    if (y1 < minY) minY = y1;
    if (y2 < minY) minY = y2;
    if (y1 > maxY) maxY = y1;
    if (y2 > maxY) maxY = y2;
  }

  while (r.nextLine()) {
    if (r.commentStarts('TYPE:') || r.commentStarts('FEATURE:')) {
      final c = r.comment!;
      final name = c.substring(c.indexOf(':') + 1).trim();
      type = typeNames.indexOf(name);
      if (type < 0 && typeNames.length < 255) {
        typeNames.add(name);
        type = typeNames.length - 1;
      }
    } else if (toolColors.isEmpty && (r.commentStarts('filament_colour') || r.commentStarts('extruder_colour'))) {
      final c = r.comment!;
      toolColors = parseToolColors(c.substring(c.indexOf('=') + 1));
    }
    final n = r.number;
    if (r.letter == kT) {
      if (n >= 0 && n < 255) {
        if (n != tool) manyTools = true;
        tool = n;
      }
    } else if (r.letter == kM) {
      if (n == 82) absExtrude = true;
      if (n == 83) absExtrude = false;
    } else if (r.letter == kG) {
      if (n == 90) {
        absXYZ = true;
      } else if (n == 91) {
        absXYZ = false;
      } else if (n == 92) {
        r.readArgs();
        x = r.or(kX, x);
        y = r.or(kY, y);
        z = r.or(kZ, z);
        e = r.or(kE, e);
      } else if (n >= 0 && n <= 3) {
        r.readArgs();
        final absE = absXYZ && absExtrude;
        final tx = !r.has(kX) ? x : (absXYZ ? r.get(kX) : x + r.get(kX));
        final ty = !r.has(kY) ? y : (absXYZ ? r.get(kY) : y + r.get(kY));
        if (r.has(kZ)) z = absXYZ ? r.get(kZ) : z + r.get(kZ);
        if (r.has(kF) && r.get(kF) > 0) feed = r.get(kF);
        final hasE = r.has(kE);
        final de = !hasE ? 0.0 : (absE ? r.get(kE) - e : r.get(kE));
        final arc = n >= 2 && (r.has(kI) || r.has(kJ));
        final extruding = de > 1e-5;
        final moved = tx != x || ty != y;
        if (de < -1e-5 && !moved && zs.isNotEmpty) {
          retracts.add(x);
          retracts.add(y);
        }
        if (extruding && (moved || arc)) {
          if (zs.isEmpty || (z - lastZ).abs() > 1e-4) {
            segAt.add(speeds.length);
            travelAt.add(travels.length);
            retractAt.add(retracts.length);
            zs.add(z);
            lastZ = z;
          }
          if (arc) {
            var (px, py) = (x, y);
            for (final (ax, ay) in arcPoints(x, y, tx, ty, r.or(kI, 0), r.or(kJ, 0), cw: n == 2)) {
              add(px, py, ax, ay);
              (px, py) = (ax, ay);
            }
          } else {
            add(x, y, tx, ty);
          }
        } else if (!extruding && zs.isNotEmpty && moved && (z - lastZ).abs() < 1.5) {
          // ponytail: travel at (or hopping just above) the current layer.
          travels.add4(x, y, tx, ty);
        }
        x = tx;
        y = ty;
        if (hasE) e = absE ? r.get(kE) : e + r.get(kE);
      }
    }
  }
  if (zs.isEmpty) return GcodeModel(const [], const [], 0, 0, 1, 1);
  List<Uint8List> perLayer(_Ints<Uint8List> v) => [
    for (var i = 0; i < segAt.length; i++)
      v._d.sublist(segAt[i], i + 1 < segAt.length ? segAt[i + 1] : v.length),
  ];
  return GcodeModel(
    segs.split(segAt, 4),
    zs,
    minX,
    minY,
    maxX,
    maxY,
    types: typeNames.isEmpty ? const [] : perLayer(types),
    typeNames: typeNames,
    travels: travels.split(travelAt, 1),
    speeds: speeds.split(segAt, 1),
    retracts: retracts.split(retractAt, 1),
    tools: manyTools ? perLayer(toolsPerSeg) : const [],
    toolColors: toolColors,
    lineEnds: ends._d.sublist(0, ends.length),
  );
}

/// A steady colour for a slicer feature name (walls, infill, support…).
Color featureColor(String name) {
  final n = name.toLowerCase();
  if (n.contains('outer') || n.contains('external perimeter')) return const Color(0xFFFF8A3D);
  if (n.contains('overhang')) return const Color(0xFF2F6BFF);
  if (n.contains('inner') || n.contains('perimeter') || n.contains('wall')) return const Color(0xFFFFC233);
  if (n.contains('bridge')) return const Color(0xFF4DB6AC);
  if (n.contains('top')) return const Color(0xFFE0457B);
  if (n.contains('bottom')) return const Color(0xFF9C6ADE);
  if (n.contains('solid')) return const Color(0xFFC2185B);
  if (n.contains('support interface')) return const Color(0xFF26A69A);
  if (n.contains('support')) return const Color(0xFF43A047);
  if (n.contains('sparse') || n.contains('infill') || n.contains('fill')) return const Color(0xFFB04A3A);
  if (n.contains('skirt') || n.contains('brim')) return const Color(0xFF00ACC1);
  if (n.contains('ironing')) return const Color(0xFFFF7043);
  if (n.contains('prime') || n.contains('wipe') || n.contains('purge')) return const Color(0xFF8D99AE);
  if (n.contains('gap')) return const Color(0xFFFFEB3B);
  return const Color(0xFF90A4AE);
}

/// Draws one layer (and the one below it, faded) on the bed.
class LayerPainter extends CustomPainter {
  final GcodeModel model;
  final int layer;
  final double bedW, bedH;
  final Color color, below, border;

  /// Draw every layer below faded, not just the one under it.
  final bool stack;

  /// Colour each line by its slicer feature (walls, infill…) when the file
  /// says ([GcodeModel.typeNames]).
  final bool byFeature;

  /// Features to leave out (indexes into [GcodeModel.typeNames]).
  final Set<int> hidden;

  /// Draw a light 50 mm grid on the bed.
  final bool grid;

  /// Draw this layer's travel moves, thin and faint.
  final bool travel;

  /// Colour lines by speed (blue slow → red fast) instead of one colour.
  final bool bySpeed;

  /// Colour lines by tool, in each tool's filament colour.
  final bool byTool;

  /// A measuring line in bed mm: (x1, y1, x2, y2).
  final (double, double, double, double)? measure;

  LayerPainter(
    this.model,
    this.layer,
    this.bedW,
    this.bedH, {
    required this.color,
    required this.below,
    required this.border,
    this.stack = false,
    this.byFeature = false,
    this.hidden = const {},
    this.grid = false,
    this.travel = false,
    this.bySpeed = false,
    this.byTool = false,
    this.measure,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (bedW <= 0 || bedH <= 0 || size.isEmpty) return;
    final s = math.min(size.width / bedW, size.height / bedH);
    final w = bedW * s, h = bedH * s;
    final ox = (size.width - w) / 2, oy = (size.height - h) / 2;
    if (grid) {
      final g = Paint()
        ..color = border.withValues(alpha: 0.45)
        ..strokeWidth = 0.5;
      for (var v = 50.0; v < bedW; v += 50) {
        canvas.drawLine(Offset(ox + v * s, oy), Offset(ox + v * s, oy + h), g);
      }
      for (var v = 50.0; v < bedH; v += 50) {
        canvas.drawLine(Offset(ox, oy + h - v * s), Offset(ox + w, oy + h - v * s), g);
      }
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(ox, oy, w, h), const Radius.circular(8)),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = border,
    );
    if (model.layers.isEmpty) return;
    final l = layer.clamp(0, model.layers.length - 1);
    canvas.save();
    // G-code Y grows towards the back of the bed, screen Y grows downwards.
    canvas.translate(ox, oy + h);
    canvas.scale(s, -s);
    final p = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 0.45;
    if (stack) {
      for (var i = 0; i < l; i++) {
        canvas.drawRawPoints(ui.PointMode.lines, model.layers[i], p..color = below.withValues(alpha: 0.08));
      }
    } else if (l > 0) {
      canvas.drawRawPoints(ui.PointMode.lines, model.layers[l - 1], p..color = below);
    }
    final feature = byFeature && l < model.types.length && model.typeNames.isNotEmpty;
    if (byTool && l < model.tools.length) {
      for (final e in layerGroups(model, l, bySpeed: false, byTool: true).entries) {
        canvas.drawRawPoints(ui.PointMode.lines, e.value, p..color = toolColor(model, e.key));
      }
    } else if (bySpeed && l < model.speeds.length) {
      for (final e in layerGroups(model, l, bySpeed: true).entries) {
        canvas.drawRawPoints(ui.PointMode.lines, e.value, p..color = speedColor(e.key / 7));
      }
    } else if (!feature) {
      canvas.drawRawPoints(ui.PointMode.lines, model.layers[l], p..color = color);
    } else {
      // One draw call per feature, from the cached grouping.
      for (final e in layerGroups(model, l, bySpeed: false).entries) {
        if (hidden.contains(e.key)) continue;
        canvas.drawRawPoints(ui.PointMode.lines, e.value, p..color = featureColor(model.typeNames[e.key]));
      }
    }
    if (travel && l < model.travels.length && model.travels[l].isNotEmpty) {
      canvas.drawRawPoints(
        ui.PointMode.lines,
        model.travels[l],
        Paint()
          ..strokeWidth = 0.25
          ..color = const Color(0xFF2F6BFF).withValues(alpha: 0.55),
      );
    }
    if (travel && l < model.retracts.length && model.retracts[l].isNotEmpty) {
      canvas.drawRawPoints(
        ui.PointMode.points,
        model.retracts[l],
        Paint()
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..color = const Color(0xFFFF5470),
      );
    }
    if (measure case final m?) {
      final mp = Paint()
        ..color = const Color(0xFFFF5470)
        ..strokeWidth = 1.5 / s;
      canvas.drawLine(Offset(m.$1, m.$2), Offset(m.$3, m.$4), mp);
      canvas.drawCircle(Offset(m.$1, m.$2), 3 / s, mp);
      canvas.drawCircle(Offset(m.$3, m.$4), 3 / s, mp);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(LayerPainter o) =>
      o.travel != travel ||
      o.bySpeed != bySpeed ||
      o.byTool != byTool ||
      o.measure != measure ||
      o.layer != layer ||
      o.model != model ||
      o.color != color ||
      o.stack != stack ||
      o.byFeature != byFeature ||
      o.grid != grid ||
      !setEquals(o.hidden, hidden) ||
      o.bedW != bedW ||
      o.bedH != bedH;
}

/// Length in mm of every segment in [layer] of [m].
double layerLength(GcodeModel m, int layer) {
  if (layer < 0 || layer >= m.layers.length) return 0;
  final p = m.layers[layer];
  var sum = 0.0;
  for (var i = 0; i + 3 < p.length; i += 4) {
    final dx = p[i + 2] - p[i], dy = p[i + 3] - p[i + 1];
    sum += math.sqrt(dx * dx + dy * dy);
  }
  return sum;
}

/// The layer whose Z is closest to [z] (0 when there are none).
/// Layers whose set of tools (filaments) differs from the layer below:
/// where colour changes happen. Empty for single-tool files.
List<int> toolChangeLayers(GcodeModel m) => _toolChanges[m] ??= _findToolChanges(m);
final _toolChanges = Expando<List<int>>();

List<int> _findToolChanges(GcodeModel m) {
  final out = <int>[];
  Set<int>? prev;
  for (var i = 0; i < m.tools.length; i++) {
    if (m.tools[i].isEmpty) continue;
    final set = m.tools[i].toSet();
    if (prev != null && !setEquals(set, prev)) out.add(i);
    prev = set;
  }
  return out;
}

int layerAtZ(GcodeModel m, double z) {
  var best = 0;
  for (var i = 1; i < m.z.length; i++) {
    if ((m.z[i] - z).abs() < (m.z[best] - z).abs()) best = i;
  }
  return best;
}

/// The bed with one layer drawn, and a slider to step through the layers.
/// Arrow keys step layers, Home/End jump to the ends, 1–9 jump to 10–90%,
/// Space plays.
class LayerView extends StatefulWidget {
  final GcodeModel model;
  final double bedW, bedH;

  /// The layer to open at (0-based); the top layer when null.
  final int? initialLayer;
  const LayerView(this.model, this.bedW, this.bedH, {super.key, this.initialLayer});
  @override
  State<LayerView> createState() => _LayerViewState();
}

class _LayerViewState extends State<LayerView> {
  late int _layer = (widget.initialLayer ?? widget.model.layers.length - 1).clamp(
    0,
    math.max(0, widget.model.layers.length - 1),
  );
  bool _bySpeed = false, _byTool = false;

  /// Playback: milliseconds per layer (slow 200, normal 80, fast 25).
  int _ms = 80;
  bool _stack = false, _byFeature = true, _grid = false, _travel = false, _side = false, _measuring = false;
  (double, double)? _a, _b; // measure points in bed mm
  final _zoom = TransformationController();
  final _shot = GlobalKey();
  final _hidden = <int>{};
  Timer? _play;
  final _focus = FocusNode(debugLabel: 'layers');

  int get _count => widget.model.layers.length;

  @override
  void didUpdateWidget(LayerView old) {
    super.didUpdateWidget(old);
    if (old.model != widget.model) {
      _secs = widget.model.layerSeconds;
      _play?.cancel();
      _play = null;
      _hidden.clear();
      _layer = math.max(0, _count - 1);
    }
  }

  @override
  void dispose() {
    _play?.cancel();
    _focus.dispose();
    _zoom.dispose();
    super.dispose();
  }

  late List<double> _secs = widget.model.layerSeconds;

  /// Rough seconds of printing before layer [l] starts (null without speeds).
  double? _reached(int l) {
    if (widget.model.speeds.isEmpty) return null;
    var sum = 0.0;
    for (var i = 0; i < l && i < _secs.length; i++) {
      sum += _secs[i];
    }
    return sum;
  }

  void _go(int l) => setState(() => _layer = l.clamp(0, math.max(0, _count - 1)));

  /// Steps through the layers from the bottom, about 12 a second.
  void _togglePlay() {
    if (_count < 2) return;
    if (_play != null) {
      _play!.cancel();
      setState(() => _play = null);
      return;
    }
    if (_layer >= _count - 1) _layer = 0;
    _play = Timer.periodic(Duration(milliseconds: _ms), (t) {
      if (!mounted) return t.cancel();
      if (_layer >= _count - 1) {
        t.cancel();
        setState(() => _play = null);
      } else {
        setState(() => _layer++);
      }
    });
    setState(() {});
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final big = HardwareKeyboard.instance.isShiftPressed ? 10 : 1;
    if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowRight) {
      _go(_layer + big);
    } else if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowLeft) {
      _go(_layer - big);
    } else if (k == LogicalKeyboardKey.pageUp) {
      _go(_layer + 10);
    } else if (k == LogicalKeyboardKey.pageDown) {
      _go(_layer - 10);
    } else if (k == LogicalKeyboardKey.home) {
      _go(0);
    } else if (k == LogicalKeyboardKey.end) {
      _go(_count - 1);
    } else if (k == LogicalKeyboardKey.space && e is KeyDownEvent) {
      _togglePlay();
    } else if (_viewToggle(e) case final toggle?) {
      setState(toggle);
    } else if (k == LogicalKeyboardKey.keyT && widget.model.tools.isNotEmpty) {
      _nextChange(HardwareKeyboard.instance.isShiftPressed ? -1 : 1);
    } else if (int.tryParse(k.keyLabel) case final d? when d >= 1 && d <= 9 && k.keyLabel.length == 1) {
      // 1–9: jump to 10–90% of the way up.
      _go(((_count - 1) * d / 10).round());
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Letter keys for the view options (no ⌘/Ctrl): F feature colours,
  /// S speed colours, R travel and retractions, L layers below,
  /// M measure, V side view.
  VoidCallback? _viewToggle(KeyEvent e) {
    final hw = HardwareKeyboard.instance;
    if (e is! KeyDownEvent || hw.isMetaPressed || hw.isControlPressed) return null;
    return switch (e.logicalKey) {
      LogicalKeyboardKey.keyF when widget.model.typeNames.isNotEmpty => () => _byFeature = !_byFeature,
      LogicalKeyboardKey.keyS => () => _bySpeed = !_bySpeed,
      LogicalKeyboardKey.keyR => () => _travel = !_travel,
      LogicalKeyboardKey.keyL => () => _stack = !_stack,
      LogicalKeyboardKey.keyM => () {
        _measuring = !_measuring;
        _a = _b = null;
      },
      LogicalKeyboardKey.keyV => () => _side = !_side,
      _ => null,
    };
  }

  /// Jumps to the next ([dir] 1) or previous (-1) layer where the tools change.
  void _nextChange(int dir) {
    final at = toolChangeLayers(widget.model);
    final to = dir > 0 ? at.where((l) => l > _layer).firstOrNull : at.lastWhere((l) => l < _layer, orElse: () => -1);
    if (to == null || to < 0) {
      toast(context, dir > 0 ? 'No colour change above this layer' : 'No colour change below this layer');
      return;
    }
    _go(to);
  }

  /// The current layer's lines by feature, as a sheet.
  Future<void> _layerNumbers(GcodeModel m) => showModalBottomSheet(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Text('Layer ${_layer + 1} · Z ${m.z[_layer.clamp(0, m.z.length - 1)].toStringAsFixed(2)} mm', style: T.title),
          const SizedBox(height: 8),
          for (final (name, mm) in layerBreakdown(m, _layer))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                children: [
                  if (name != 'Travel' && m.typeNames.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: CircleAvatar(radius: 5, backgroundColor: featureColor(name)),
                    ),
                  Expanded(child: Text(name)),
                  Text('${(mm / 1000).toStringAsFixed(2)} m', style: T.value.copyWith(fontSize: 14)),
                ],
              ),
            ),
        ],
      ),
    ),
  );

  /// Saves what the view shows as a PNG.
  Future<void> _savePng() async {
    try {
      final b = _shot.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (b == null) return;
      final img = await b.toImage(pixelRatio: 2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      img.dispose();
      if (png == null) return;
      final saved = await FilePicker.saveFile(
        fileName: _side ? 'side-view.png' : 'layer-${_layer + 1}.png',
        bytes: png.buffer.asUint8List(),
      );
      if (saved != null && mounted) toast(context, 'Picture saved');
    } catch (e) {
      if (mounted) toast(context, 'Could not save: ${cleanError('$e')}', error: true);
    }
  }

  void _tapBed(Offset p, Size size) {
    if (!_measuring) return;
    final pt = bedPoint(p, size, widget.bedW, widget.bedH);
    setState(() {
      if (_a == null || _b != null) {
        _a = pt;
        _b = null;
      } else {
        _b = pt;
      }
    });
  }

  /// Asks for a layer number or a height ("12.4 mm") and jumps there.
  Future<void> _jump() async {
    // No controller: the dialog's closing animation can still build the
    // field after it returns, so there is nothing to dispose here.
    var typed = '';
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Go to layer'),
        content: TextField(
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (t) => typed = t,
          decoration: InputDecoration(
            labelText: 'Layer (1–$_count) or height',
            hintText: 'e.g. 42, or 12.4 mm',
            helperText: 'Add "mm" for a height',
          ),
          onSubmitted: (t) => Navigator.pop(ctx, t),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, typed), child: const Text('Go')),
        ],
      ),
    );
    final l = parseLayerJump(v ?? '', widget.model);
    if (l != null) _go(l);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.model;
    if (m.layers.isEmpty) {
      return const StateView.empty(
        Icons.layers_clear_outlined,
        'No printing moves in this file. It may only heat, home or run macros.',
      );
    }
    final l = _layer.clamp(0, _count - 1);
    final features = m.typeNames.isNotEmpty;
    final dz = l == 0 ? m.z[0] : m.z[l] - m.z[l - 1];
    final info = 'Layer ${l + 1}/$_count\nZ ${m.z[l].toStringAsFixed(2)} mm';
    final controls = [
      IconButton(
        tooltip: _play == null ? 'Play from the bottom (Space)' : 'Stop (Space)',
        onPressed: _count < 2 ? null : _togglePlay,
        icon: Icon(_play == null ? Icons.play_arrow_rounded : Icons.stop_rounded),
      ),
      PopupMenuButton<int>(
        tooltip: 'Play speed',
        initialValue: _ms,
        onSelected: (v) => setState(() {
          _ms = v;
          if (_play != null) {
            // Restart at the new speed from where it is.
            _play!.cancel();
            _play = null;
            _togglePlay();
          }
        }),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 200, child: Text('Slow')),
          PopupMenuItem(value: 80, child: Text('Normal')),
          PopupMenuItem(value: 25, child: Text('Fast')),
        ],
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Text(
            _ms == 200
                ? '½×'
                : _ms == 25
                ? '3×'
                : '1×',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
      IconButton(
        tooltip: _stack ? 'Show only the layer below' : 'Show all layers below',
        isSelected: _stack,
        onPressed: () => setState(() => _stack = !_stack),
        icon: const Icon(Icons.layers_outlined),
        selectedIcon: Icon(Icons.layers_rounded, color: C.accent),
      ),
      if (features)
        IconButton(
          tooltip: _byFeature ? 'One colour' : 'Colour by feature (walls, infill…)',
          isSelected: _byFeature,
          onPressed: () => setState(() => _byFeature = !_byFeature),
          icon: const Icon(Icons.palette_outlined),
          selectedIcon: Icon(Icons.palette_rounded, color: C.accent),
        ),
      if (toolChangeLayers(m).isNotEmpty)
        IconButton(
          tooltip: 'Next colour change (T, ⇧T for the one before)',
          onPressed: () => _nextChange(1),
          icon: const Icon(Icons.swap_vert_rounded),
        ),
      if (m.tools.isNotEmpty)
        IconButton(
          tooltip: _byTool ? 'Stop colouring by tool' : 'Colour by tool (filament)',
          isSelected: _byTool,
          onPressed: () => setState(() => _byTool = !_byTool),
          icon: const Icon(Icons.format_color_fill_outlined),
          selectedIcon: Icon(Icons.format_color_fill_rounded, color: C.accent),
        ),
      IconButton(
        tooltip: _bySpeed ? 'Stop colouring by speed' : 'Colour by speed',
        isSelected: _bySpeed,
        onPressed: () => setState(() => _bySpeed = !_bySpeed),
        icon: const Icon(Icons.speed_outlined),
        selectedIcon: Icon(Icons.speed_rounded, color: C.accent),
      ),
      IconButton(
        tooltip: _travel ? 'Hide travel moves and retractions' : 'Show travel moves and retractions',
        isSelected: _travel,
        onPressed: () => setState(() => _travel = !_travel),
        icon: const Icon(Icons.route_outlined),
        selectedIcon: Icon(Icons.route_rounded, color: C.accent),
      ),
      IconButton(
        tooltip: _measuring ? 'Stop measuring' : 'Measure: tap two points',
        isSelected: _measuring,
        onPressed: () => setState(() {
          _measuring = !_measuring;
          _a = _b = null;
        }),
        icon: const Icon(Icons.straighten_outlined),
        selectedIcon: Icon(Icons.straighten_rounded, color: C.accent),
      ),
      IconButton(
        tooltip: _side ? 'Look from above' : 'Look from the side',
        isSelected: _side,
        onPressed: () => setState(() => _side = !_side),
        icon: const Icon(Icons.align_vertical_bottom_rounded),
        selectedIcon: Icon(Icons.align_vertical_bottom_rounded, color: C.accent),
      ),
      // Rarer view actions in ⋯ (studio: no crowded toolbar).
      PopupMenuButton<String>(
        tooltip: 'More',
        onSelected: (v) => switch (v) {
          'numbers' => _layerNumbers(m),
          'png' => _savePng(),
          _ => showShortcuts(context, mac: Theme.of(context).platform == TargetPlatform.macOS, extra: toolShortcuts),
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'numbers', child: Text('This layer in numbers')),
          PopupMenuItem(value: 'png', child: Text('Save as a picture')),
          PopupMenuItem(value: 'keys', child: Text('Keyboard shortcuts')),
        ],
      ),
      IconButton(
        tooltip: _grid ? 'Hide the 50 mm grid' : 'Show a 50 mm grid',
        isSelected: _grid,
        onPressed: () => setState(() => _grid = !_grid),
        icon: const Icon(Icons.grid_4x4_rounded),
        selectedIcon: Icon(Icons.grid_on_rounded, color: C.accent),
      ),
    ];
    final stepper = [
      IconButton(
        tooltip: 'Previous layer (↓)',
        onPressed: l > 0 ? () => _go(l - 1) : null,
        icon: const Icon(Icons.remove_rounded),
      ),
      Expanded(
        child: Semantics(
          label: 'Layer',
          value: '${l + 1} of $_count',
          child: Slider(
            value: l.toDouble(),
            min: 0,
            max: math.max(1, _count - 1).toDouble(),
            divisions: _count > 1 ? _count - 1 : null,
            label: '${l + 1} · ${m.z[l].toStringAsFixed(2)} mm',
            onChanged: _count < 2 ? null : (v) => _go(v.round()),
          ),
        ),
      ),
      IconButton(
        tooltip: 'Next layer (↑)',
        onPressed: l < _count - 1 ? () => _go(l + 1) : null,
        icon: const Icon(Icons.add_rounded),
      ),
    ];
    final label = Tooltip(
      message: 'Go to a layer or height',
      child: InkWell(
        borderRadius: BorderRadius.circular(R.sm),
        onTap: _jump,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Text(
            info,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _key,
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: InteractiveViewer(
                      maxScale: 8,
                      transformationController: _zoom,
                      onInteractionEnd: (_) => setState(() {}),
                      child: LayoutBuilder(
                        // ⇧ + scroll steps layers; plain scroll still zooms.
                        // (Inside the viewer, so this claims the scroll first.)
                        builder: (context, box) => Listener(
                          onPointerSignal: (e) {
                            if (e is PointerScrollEvent && HardwareKeyboard.instance.isShiftPressed) {
                              GestureBinding.instance.pointerSignalResolver.register(e, (e) {
                                final d = (e as PointerScrollEvent).scrollDelta;
                                // ⇧ turns a mouse wheel into horizontal scrolling on some systems.
                                final v = d.dy != 0 ? d.dy : d.dx;
                                if (v != 0) _go(_layer + (v < 0 ? 1 : -1));
                              });
                            }
                          },
                          child: GestureDetector(
                            onTap: _focus.requestFocus,
                            onTapUp: (d) => _tapBed(d.localPosition, box.biggest),
                            child: Semantics(
                              image: true,
                              label: _side
                                  ? 'Side view of the print up to layer ${l + 1}'
                                  : 'Layer ${l + 1} of $_count at ${m.z[l].toStringAsFixed(2)} millimetres: '
                                        '${(layerLength(m, l) / 1000).toStringAsFixed(1)} metres of lines'
                                        '${features && _byFeature && l < m.types.length ? ', ${[
                                                for (final t in {...m.types[l]}) m.typeNames[t],
                                              ].join(', ')}' : ''}',
                              child: RepaintBoundary(
                                key: _shot,
                                child: CustomPaint(
                                  size: Size.infinite,
                                  painter: _side
                                      ? SidePainter(
                                          m,
                                          l,
                                          widget.bedW,
                                          color: C.accent,
                                          below: C.muted.withValues(alpha: 0.35),
                                          border: C.border,
                                        )
                                      : LayerPainter(
                                          m,
                                          l,
                                          widget.bedW,
                                          widget.bedH,
                                          color: C.accent,
                                          below: C.muted.withValues(alpha: 0.25),
                                          border: C.border,
                                          stack: _stack,
                                          byFeature: _byFeature,
                                          hidden: {..._hidden}, // a copy, so hiding a feature repaints
                                          grid: _grid,
                                          travel: _travel,
                                          bySpeed: _bySpeed,
                                          byTool: _byTool,
                                          measure: _a == null ? null : (_a!.$1, _a!.$2, (_b ?? _a)!.$1, (_b ?? _a)!.$2),
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_zoom.value != Matrix4.identity())
                    Positioned(
                      top: 0,
                      right: 0,
                      child: IconButton.filledTonal(
                        tooltip: 'Back to the whole bed',
                        onPressed: () => setState(() => _zoom.value = Matrix4.identity()),
                        icon: const Icon(Icons.zoom_out_map_rounded),
                      ),
                    ),
                  if (_measuring)
                    Positioned(
                      left: 0,
                      top: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: C.surfaceHi, borderRadius: BorderRadius.circular(R.sm)),
                        child: Text(
                          _a == null
                              ? 'Tap the first point'
                              : _b == null
                              ? 'Tap the second point'
                              : measureText(_a!, _b!),
                          style: T.small,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_bySpeed && m.speeds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('${m.speedRange.$1.round()} mm/s ', style: T.caption),
                  for (var i = 0; i <= 7; i++) Container(width: 14, height: 8, color: speedColor(i / 7)),
                  Text(' ${m.speedRange.$2.round()} mm/s', style: T.caption),
                ],
              ),
            )
          else if (features && _byFeature && l < m.types.length)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: ChoiceRow(
                children: [
                  for (final t in {...m.types[l]}.toList()..sort())
                    FilterChip(
                      visualDensity: VisualDensity.compact,
                      avatar: CircleAvatar(backgroundColor: featureColor(m.typeNames[t]), radius: 6),
                      label: Text(m.typeNames[t], style: T.caption),
                      selected: !_hidden.contains(t),
                      showCheckmark: false,
                      tooltip: _hidden.contains(t) ? 'Show ${m.typeNames[t]}' : 'Hide ${m.typeNames[t]}',
                      onSelected: (on) => setState(() => on ? _hidden.remove(t) : _hidden.add(t)),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              'Layer height ${dz.toStringAsFixed(2)} mm · ${(layerLength(m, l) / 1000).toStringAsFixed(2)} m of lines'
              ' · ${m.layers[l].length ~/ 4} moves'
              '${l < m.retracts.length && m.retracts[l].isNotEmpty ? ' · ${m.retracts[l].length ~/ 2} retractions' : ''}'
              '${(_reached(l) ?? 0) > 0 ? ' · reached after about ${fmtDuration(_reached(l))}' : ''}',
              style: T.caption.copyWith(color: C.muted),
              textAlign: TextAlign.center,
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Panel(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: LayoutBuilder(
                  builder: (context, box) {
                    // A phone gets the buttons on their own row above the slider.
                    // One row when everything fits (about 48 px a button, plus a
                    // slider worth having and the label); otherwise the buttons
                    // wrap above the slider.
                    if (box.maxWidth < controls.length * 48 + 96 + 240 + 150) {
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Wrap(children: controls)),
                              label,
                            ],
                          ),
                          Row(children: stepper),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        ...controls,
                        ...stepper,
                        SizedBox(width: 150, child: label),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Layer index (0-based) for what someone typed in "Go to layer": a layer
/// number ("42") or a height ("12.4 mm" / "12.4mm"). Null when it isn't one.
int? parseLayerJump(String text, GcodeModel m) {
  final t = text.trim().toLowerCase().replaceAll(',', '.');
  if (t.isEmpty || m.layers.isEmpty) return null;
  if (t.endsWith('mm')) {
    final z = double.tryParse(t.substring(0, t.length - 2).trim());
    return z == null ? null : layerAtZ(m, z);
  }
  final n = int.tryParse(t);
  if (n != null) return (n - 1).clamp(0, m.layers.length - 1);
  final z = double.tryParse(t);
  return z == null ? null : layerAtZ(m, z);
}

/// Files inside a zip (a .3mf is one) whose names pass [want].
/// ponytail: stored and deflated entries only, no zip64. That covers what
/// slicers write; use package:archive if a 3MF ever needs more.
Map<String, Uint8List> unzip(Uint8List zip, bool Function(String name) want) {
  final d = ByteData.sublistView(zip);
  var eocd = -1;
  for (var i = zip.length - 22; i >= 0 && i >= zip.length - 65557; i--) {
    if (d.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw const FormatException('Not a zip / 3MF file');
  final count = d.getUint16(eocd + 10, Endian.little);
  var p = d.getUint32(eocd + 16, Endian.little);
  final out = <String, Uint8List>{};
  for (var n = 0; n < count; n++) {
    if (d.getUint32(p, Endian.little) != 0x02014b50) break;
    final method = d.getUint16(p + 10, Endian.little);
    final size = d.getUint32(p + 20, Endian.little);
    final nameLen = d.getUint16(p + 28, Endian.little);
    final extraLen = d.getUint16(p + 30, Endian.little);
    final commentLen = d.getUint16(p + 32, Endian.little);
    final local = d.getUint32(p + 42, Endian.little);
    final name = utf8.decode(zip.sublist(p + 46, p + 46 + nameLen));
    p += 46 + nameLen + extraLen + commentLen;
    if (!want(name)) continue;
    final start = local + 30 + d.getUint16(local + 26, Endian.little) + d.getUint16(local + 28, Endian.little);
    final raw = zip.sublist(start, start + size);
    out[name] = switch (method) {
      0 => raw,
      8 => Uint8List.fromList(ZLibDecoder(raw: true).convert(raw)),
      _ => throw FormatException('Unsupported zip compression ($method) in $name'),
    };
  }
  return out;
}

/// Sliced plates in a .gcode.3mf: plate number -> G-code.
Map<int, Uint8List> platesIn3mf(Uint8List bytes) => {
  for (final e in unzip(bytes, (n) => RegExp(r'^Metadata/plate_\d+\.gcode$').hasMatch(n)).entries)
    int.parse(RegExp(r'\d+').firstMatch(e.key.split('/').last)![0]!): e.value,
};

/// The bed point (mm, Y towards the back) under [p] in a view of [size]
/// drawn the way [LayerPainter] draws it.
(double, double) bedPoint(Offset p, Size size, double bedW, double bedH) {
  final s = math.min(size.width / bedW, size.height / bedH);
  final ox = (size.width - bedW * s) / 2, oy = (size.height - bedH * s) / 2;
  return ((p.dx - ox) / s, (oy + bedH * s - p.dy) / s);
}

/// "23.4 mm (ΔX 20.0, ΔY 12.1)".
String measureText((double, double) a, (double, double) b) {
  final dx = b.$1 - a.$1, dy = b.$2 - a.$2;
  return '${math.sqrt(dx * dx + dy * dy).toStringAsFixed(1)} mm (ΔX ${dx.abs().toStringAsFixed(1)}, ΔY ${dy.abs().toStringAsFixed(1)})';
}

/// Every layer seen from the front: X across, Z up; the current layer in
/// [color], the rest faded.
class SidePainter extends CustomPainter {
  final GcodeModel model;
  final int layer;
  final double bedW;
  final Color color, below, border;
  SidePainter(this.model, this.layer, this.bedW, {required this.color, required this.below, required this.border});

  @override
  void paint(Canvas canvas, Size size) {
    if (model.layers.isEmpty || size.isEmpty) return;
    final top = math.max(model.z.last, 1.0);
    final w = math.max(bedW, model.maxX);
    final s = math.min(size.width / w, size.height / (top * 1.05));
    final ox = (size.width - w * s) / 2, base = size.height - (size.height - top * s) / 2;
    canvas.drawLine(Offset(ox, base), Offset(ox + w * s, base), Paint()..color = border);
    final p = Paint()..strokeWidth = 1;
    // One line per layer from its leftmost to rightmost X (cheap, and reads
    // like a silhouette); up to the current layer.
    for (var i = 0; i <= layer && i < model.layers.length; i++) {
      final pts = model.layers[i];
      var lo = double.infinity, hi = -double.infinity;
      for (var k = 0; k < pts.length; k += 2) {
        lo = math.min(lo, pts[k]);
        hi = math.max(hi, pts[k]);
      }
      if (!lo.isFinite) continue;
      final y = base - model.z[i] * s;
      canvas.drawLine(Offset(ox + lo * s, y), Offset(ox + hi * s, y), p..color = i == layer ? color : below);
    }
  }

  @override
  bool shouldRepaint(SidePainter o) => o.layer != layer || o.model != model || o.color != color;
}

/// Line length per feature in [layer] of [m], longest first, with "Travel"
/// last when travel moves were collected: (name, mm).
List<(String, double)> layerBreakdown(GcodeModel m, int layer) {
  if (layer < 0 || layer >= m.layers.length) return const [];
  final pts = m.layers[layer];
  final byType = <String, double>{};
  final types = layer < m.types.length ? m.types[layer] : null;
  for (var i = 0; i * 4 + 3 < pts.length; i++) {
    final dx = pts[i * 4 + 2] - pts[i * 4], dy = pts[i * 4 + 3] - pts[i * 4 + 1];
    final name = types == null || m.typeNames.isEmpty ? 'Printed lines' : m.typeNames[types[i]];
    byType[name] = (byType[name] ?? 0) + math.sqrt(dx * dx + dy * dy);
  }
  final out = [for (final e in byType.entries) (e.key, e.value)]..sort((a, b) => b.$2.compareTo(a.$2));
  if (layer < m.travels.length && m.travels[layer].isNotEmpty) {
    final t = m.travels[layer];
    var sum = 0.0;
    for (var i = 0; i + 3 < t.length; i += 4) {
      final dx = t[i + 2] - t[i], dy = t[i + 3] - t[i + 1];
      sum += math.sqrt(dx * dx + dy * dy);
    }
    out.add(('Travel', sum));
  }
  return out;
}

/// 0 → blue (slow) … 1 → red (fast).
Color speedColor(double t) {
  final x = t.clamp(0.0, 1.0);
  return HSVColor.fromAHSV(1, 220 - 220 * x, 0.8, 0.95).toColor();
}

final _groups = Expando<Map<(int, int), Map<int, Float32List>>>('layer groups');

/// [m]'s layer [l] lines grouped by feature (or by one of 8 speed bands),
/// built once per layer and kept with the model so playback doesn't redo it.
Map<int, Float32List> layerGroups(GcodeModel m, int l, {required bool bySpeed, bool byTool = false}) {
  final cache = _groups[m] ??= {};
  return cache[(l, byTool ? 2 : (bySpeed ? 1 : 0))] ??= () {
    final pts = m.layers[l];
    final n = pts.length ~/ 4;
    final key = Uint8List(n);
    if (byTool) {
      key.setAll(0, m.tools[l].take(n));
    } else if (bySpeed) {
      final (lo, hi) = m.speedRange;
      final sp = m.speeds[l];
      for (var i = 0; i < n && i < sp.length; i++) {
        key[i] = hi <= lo ? 0 : ((sp[i] - lo) / (hi - lo) * 7).round();
      }
    } else {
      key.setAll(0, m.types[l].take(n));
    }
    final count = <int, int>{};
    for (final k in key) {
      count[k] = (count[k] ?? 0) + 1;
    }
    final out = {for (final e in count.entries) e.key: Float32List(e.value * 4)};
    final at = <int, int>{};
    for (var i = 0; i < n; i++) {
      final o = at[key[i]] ?? 0;
      out[key[i]]!.setRange(o, o + 4, pts, i * 4);
      at[key[i]] = o + 4;
    }
    return out;
  }();
}

/// "#FF0000;#00FF00" or "#FF0000,#00FF00" → ARGB colours (bad entries skipped).
List<int> parseToolColors(String text) => [
  for (final p in text.split(RegExp(r'[;,]')))
    if (int.tryParse(p.trim().replaceFirst('#', ''), radix: 16) case final v?
        when p.trim().replaceFirst('#', '').length == 6)
      0xFF000000 | v,
];

/// The colour to draw tool [t] in: its filament colour, else a steady pick.
Color toolColor(GcodeModel m, int t) => t < m.toolColors.length ? Color(m.toolColors[t]) : C.tools[t % C.tools.length];
