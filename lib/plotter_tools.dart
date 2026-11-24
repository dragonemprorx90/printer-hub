// Plotter editor logic that needs no widgets: the plot service's catalog,
// layout tools (align, distribute, snap), plot stats, SVG export, mail merge,
// undo, and what the editor keeps on this device.
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:shared_preferences/shared_preferences.dart';

import 'plotter_data.dart';
import 'plotter_page.dart';

// --- Catalog (GET /plot/catalog) -------------------------------------------------

/// One form field the service describes: number, int, choice, text or bool.
class CatalogParam {
  final String key, label, type;
  final dynamic def;
  final num? min, max, step;
  final List<String> choices;
  const CatalogParam(
    this.key,
    this.label,
    this.type,
    this.def, {
    this.min,
    this.max,
    this.step,
    this.choices = const [],
  });

  factory CatalogParam.fromJson(Map j) => CatalogParam(
    '${j['key']}',
    '${j['label'] ?? j['key']}',
    '${j['type'] ?? 'text'}',
    j['default'],
    min: j['min'] as num?,
    max: j['max'] as num?,
    step: j['step'] as num?,
    choices: [for (final c in (j['choices'] as List?) ?? const []) '$c'],
  );

  /// [v] made valid for this field (falls back to the default).
  dynamic clean(dynamic v) {
    switch (type) {
      case 'number':
      case 'int':
        final n = (v is num ? v : num.tryParse('$v')) ?? (def is num ? def as num : (min ?? 0));
        var x = n.toDouble();
        if (min != null) x = math.max(x, min!.toDouble());
        if (max != null) x = math.min(x, max!.toDouble());
        return type == 'int' ? x.round() : x;
      case 'bool':
        return v is bool ? v : (def == true);
      case 'choice':
        return choices.contains('$v')
            ? '$v'
            : (choices.contains('$def') ? '$def' : (choices.isEmpty ? null : choices.first));
      default:
        return v == null ? (def == null ? '' : '$def') : '$v';
    }
  }
}

class CatalogPreset {
  final String name;
  final Map<String, dynamic> params;
  const CatalogPreset(this.name, this.params);
}

class CatalogGen {
  final String id, name, category, description;
  final List<CatalogParam> params;
  final List<CatalogPreset> presets;
  const CatalogGen(this.id, this.name, this.category, this.description, this.params, this.presets);

  factory CatalogGen.fromJson(Map j) => CatalogGen(
    '${j['id']}',
    '${j['name'] ?? j['id']}',
    '${j['category'] ?? 'Other'}',
    '${j['description'] ?? ''}',
    parseParams(j['params']),
    [
      for (final p in (j['presets'] as List?) ?? const [])
        if (p is Map) CatalogPreset('${p['name']}', ((p['params'] as Map?) ?? const {}).cast<String, dynamic>()),
    ],
  );

  /// Every parameter at its default.
  Map<String, dynamic> defaults() => {for (final p in params) p.key: p.clean(p.def)};

  bool matches(String q) {
    final s = q.trim().toLowerCase();
    return s.isEmpty || '$name $category $description $id'.toLowerCase().contains(s);
  }
}

List<CatalogParam> parseParams(dynamic l) => [
  for (final p in (l as List?) ?? const [])
    if (p is Map && p['key'] != null) CatalogParam.fromJson(p),
];

/// What the plot service can make. [PlotCatalog.empty] when it is older.
class PlotCatalog {
  final List<CatalogGen> generators;
  final List<CatalogParam> transforms, textOptions, plotOptions;
  const PlotCatalog(this.generators, this.transforms, this.textOptions, this.plotOptions);
  static const empty = PlotCatalog([], [], [], []);

  factory PlotCatalog.fromJson(Map j) => PlotCatalog(
    [
      for (final g in (j['generators'] as List?) ?? const [])
        if (g is Map && g['id'] != null) CatalogGen.fromJson(g),
    ],
    parseParams(j['transforms']),
    parseParams(j['text_options']),
    parseParams(j['plot_options']),
  );

  bool get isEmpty => generators.isEmpty && transforms.isEmpty && textOptions.isEmpty && plotOptions.isEmpty;

  List<String> get categories => {for (final g in generators) g.category}.toList()..sort();

  CatalogGen? byId(String? id) {
    for (final g in generators) {
      if (g.id == id) return g;
    }
    return null;
  }
}

// --- Layout --------------------------------------------------------------------

/// A box's footprint on the tray, mm. Generator boxes know theirs before a preview.
Rect boxRect(PlotBox b) {
  var s = b.size;
  if (s == Size.zero && b.gen != null) {
    s = Size(((b.params['w'] as num?) ?? 50).toDouble(), ((b.params['h'] as num?) ?? 50).toDouble());
  }
  return b.pos & s;
}

/// What a box really covers on the tray, mm: its frame grown to every drawn
/// point (a transform can draw past the frame), or before its first preview
/// the size it is expected to have. Edges and lips are checked against this.
Rect coverRect(PlotBox b) {
  var r = boxRect(b);
  if (r.isEmpty) {
    final scale = ((b.tf['scale'] as num?) ?? 1).toDouble();
    r =
        b.pos &
        (b.gen != null
            ? Size(r.width * scale, r.height * scale)
            : b.isPicture
            ? Size(b.width * scale, b.width * b.aspect * scale)
            : Size(math.max(r.width, 20), math.max(r.height, 8)));
  }
  for (final s in b.paths) {
    for (final p in s) {
      final q = b.pos + p;
      if (!r.contains(q)) r = r.expandToInclude(Rect.fromPoints(q, q));
    }
  }
  return r;
}

/// [r] slid back inside [area] as far as it fits (top-left wins when it is
/// bigger), as the shift to apply.
Offset shiftInside(Rect r, Rect area) => Offset(
  r.left < area.left
      ? area.left - r.left
      : (r.right > area.right ? math.max(area.left - r.left, area.right - r.right) : 0),
  r.top < area.top
      ? area.top - r.top
      : (r.bottom > area.bottom ? math.max(area.top - r.top, area.bottom - r.bottom) : 0),
);

/// The top-left to put [b] at so that, moved to [want], all it covers stays in [area].
Offset fitInside(PlotBox b, Offset want, Rect area) => want + shiftInside(coverRect(b).shift(want - b.pos), area);

/// Does all of [b] sit inside [area]?
bool fitsIn(PlotBox b, Rect area) =>
    area.inflate(0.01).contains(coverRect(b).topLeft) && area.inflate(0.01).contains(coverRect(b).bottomRight);

/// Where a paper sits in the tray (its back-left corner), mm.
Rect paperRect(PaperPreset p, {bool landscape = false}) {
  final (w, h) = landscape ? (p.h, p.w) : (p.w, p.h);
  return Rect.fromLTWH(0, 0, math.min(w, kPage.width), math.min(h, kPage.height));
}

/// Fits the tray (A4) this way round?
bool paperFits(PaperPreset p, {bool landscape = false}) =>
    (landscape ? p.h : p.w) <= kPage.width + 0.01 && (landscape ? p.w : p.h) <= kPage.height + 0.01;

/// The part of [paper] the pen can reach: inside the tray's lips.
Rect workArea(Rect paper) =>
    paper.intersect(Rect.fromLTRB(kLips.left, kLips.top, kPage.width - kLips.right, kPage.height - kLips.bottom));

enum Align2 { left, hcentre, right, top, vcentre, bottom }

/// Moves each unlocked box to an edge or the middle of [area].
void alignBoxes(Iterable<PlotBox> boxes, Align2 how, Rect area) {
  for (final b in boxes) {
    if (b.locked) continue;
    final r = coverRect(b);
    final to = switch (how) {
      Align2.left => Offset(area.left, r.top),
      Align2.hcentre => Offset(area.center.dx - r.width / 2, r.top),
      Align2.right => Offset(area.right - r.width, r.top),
      Align2.top => Offset(r.left, area.top),
      Align2.vcentre => Offset(r.left, area.center.dy - r.height / 2),
      Align2.bottom => Offset(r.left, area.bottom - r.height),
    };
    b.pos += to - r.topLeft;
  }
}

/// Spreads the unlocked boxes evenly between the first and last (by position),
/// with equal gaps.
void distribute(List<PlotBox> boxes, {required bool vertical}) {
  final bs = boxes.where((b) => !b.locked).toList()
    ..sort((a, b) => vertical ? a.pos.dy.compareTo(b.pos.dy) : a.pos.dx.compareTo(b.pos.dx));
  if (bs.length < 3) return;
  double start(PlotBox b) => vertical ? coverRect(b).top : coverRect(b).left;
  double len(PlotBox b) => vertical ? coverRect(b).height : coverRect(b).width;
  final span = start(bs.last) + len(bs.last) - start(bs.first);
  final gap = (span - bs.fold<double>(0, (t, b) => t + len(b))) / (bs.length - 1);
  var at = start(bs.first);
  for (final b in bs) {
    final d = at - start(b);
    b.pos += vertical ? Offset(0, d) : Offset(d, 0);
    at += len(b) + gap;
  }
}

/// [p] rounded to the nearest [step] mm (no change when step <= 0).
Offset snap(Offset p, double step) =>
    step <= 0 ? p : Offset((p.dx / step).roundToDouble() * step, (p.dy / step).roundToDouble() * step);

/// Lays [n] copies in a grid from [first], [gap] mm apart: for labels and cards.
List<Offset> gridPositions(Offset first, Size cell, int cols, int rows, {double gap = 5}) => [
  for (var r = 0; r < rows; r++)
    for (var c = 0; c < cols; c++) first + Offset(c * (cell.width + gap), r * (cell.height + gap)),
];

// --- Stats -----------------------------------------------------------------------

/// Pen-down and pen-up distances, and a time estimate at the plot macros'
/// speeds (draw 3000 mm/min, travel 6000 mm/min, ~0.3 s per lift).
class PlotStats {
  int boxes = 0, strokes = 0, points = 0;
  double down = 0, travel = 0, longest = 0; // mm
  Rect? bounds;

  /// Share of all pen movement done with the pen up, 0-100.
  int get upShare => down + travel == 0 ? 0 : (travel * 100 / (down + travel)).round();
  final perColour = <String, double>{};

  int get lifts => strokes;
  int get seconds => (down / 50 + travel / 100 + lifts * 0.3).round();

  /// The same estimate at the plot options' speeds (mm/s; null = the macros' defaults).
  int secondsAt(double? draw, double? travel) =>
      (down / (draw ?? drawMmPerS) + this.travel / (travel ?? travelMmPerS) + lifts * 0.3).round();

  static const drawMmPerS = 50.0, travelMmPerS = 100.0;

  factory PlotStats.of(Iterable<PlotBox> boxes) {
    final s = PlotStats._();
    var at = Offset.zero; // the pen starts at the origin
    for (final b in boxes) {
      if (!b.hasContent || b.hidden || b.paths.isEmpty) continue;
      s.boxes++;
      for (final st in b.paths) {
        if (st.isEmpty) continue;
        s.strokes++;
        s.points += st.length;
        final first = b.pos + st.first;
        s.travel += (first - at).distance;
        var len = 0.0;
        for (var i = 1; i < st.length; i++) {
          len += (st[i] - st[i - 1]).distance;
        }
        s.down += len;
        s.longest = math.max(s.longest, len);
        s.perColour[b.colour] = (s.perColour[b.colour] ?? 0) + len;
        at = b.pos + st.last;
        for (final p in st) {
          final q = b.pos + p;
          s.bounds = s.bounds == null ? Rect.fromPoints(q, q) : s.bounds!.expandToInclude(Rect.fromPoints(q, q));
        }
      }
    }
    return s;
  }
  PlotStats._();
}

// --- SVG -------------------------------------------------------------------------

/// The design as an SVG in mm, one group per pen colour (what the preview shows).
String designSvg(Iterable<PlotBox> boxes, {Size page = kPage, Map<String, int> colours = const {}}) {
  final (w, h) = (_n(page.width), _n(page.height));
  final b = StringBuffer(
    '<svg xmlns="http://www.w3.org/2000/svg" width="${w}mm" height="${h}mm" viewBox="0 0 $w $h">\n',
  );
  for (final (colour, group) in groupByColour(boxes.where((x) => x.hasContent && !x.hidden))) {
    final argb = colours[colour] ?? 0xFF000000;
    final hex = (argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0');
    b.write(
      '<g id="${_xml(colour)}" fill="none" stroke="#$hex" stroke-width="0.4" stroke-linecap="round" stroke-linejoin="round">\n',
    );
    for (final box in group) {
      for (final s in box.paths) {
        if (s.length < 2) continue;
        final pts = s.map((p) => '${_n(box.pos.dx + p.dx)},${_n(box.pos.dy + p.dy)}').join(' ');
        b.write('<polyline points="$pts"/>\n');
      }
    }
    b.write('</g>\n');
  }
  b.write('</svg>\n');
  return b.toString();
}

String _n(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(2);
String _xml(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('"', '&quot;');

// --- Mail merge ------------------------------------------------------------------

final _field = RegExp(r'\{([a-zA-Z_][a-zA-Z0-9_ ]*)\}');

/// The {fields} used in [texts], in first-use order.
List<String> mergeFields(Iterable<String> texts) => {
  for (final t in texts)
    for (final m in _field.allMatches(t)) m[1]!.trim().toLowerCase(),
}.toList();

/// Rows to merge: CSV with a header line (when the first line has a comma),
/// otherwise one name per line.
List<Map<String, String>> parseMergeRows(String text) {
  final lines = text.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  if (lines.isEmpty) return [];
  if (!lines.first.contains(',')) {
    return [
      for (final l in lines) {'name': l},
    ];
  }
  final head = _csvLine(lines.first).map((h) => h.trim().toLowerCase()).toList();
  return [
    for (final l in lines.skip(1))
      {
        for (final (i, v) in _csvLine(l).indexed)
          if (i < head.length) head[i]: v.trim(),
      },
  ];
}

List<String> _csvLine(String l) {
  final out = <String>[];
  final cur = StringBuffer();
  var quoted = false;
  for (var i = 0; i < l.length; i++) {
    final c = l[i];
    if (c == '"') {
      if (quoted && i + 1 < l.length && l[i + 1] == '"') {
        cur.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (c == ',' && !quoted) {
      out.add(cur.toString());
      cur.clear();
    } else {
      cur.write(c);
    }
  }
  out.add(cur.toString());
  return out;
}

/// [text] with each {field} filled from [row]; {date} is today unless given.
String applyMerge(String text, Map<String, String> row, {DateTime? now}) => text.replaceAllMapped(_field, (m) {
  final k = m[1]!.trim().toLowerCase();
  if (row.containsKey(k)) return row[k]!;
  if (k == 'date') return formatDate(now ?? DateTime.now(), 'd MMMM yyyy');
  return m[0]!;
});

/// A safe file-name part from [s].
String slug(String s, {int words = 3}) {
  final w = s.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).take(words).join('_');
  final clean = w.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
  return clean.isEmpty ? 'plot' : clean;
}

// --- Undo ------------------------------------------------------------------------

/// Snapshots (JSON) to step back and forward through; capped at [limit].
class UndoStack {
  final int limit;
  final _back = <String>[], _fwd = <String>[];
  UndoStack({this.limit = 60});

  bool get canUndo => _back.isNotEmpty;
  bool get canRedo => _fwd.isNotEmpty;

  /// Call with the state from before a change.
  void push(String before) {
    if (_back.isNotEmpty && _back.last == before) return;
    _back.add(before);
    if (_back.length > limit) _back.removeAt(0);
    _fwd.clear();
  }

  String? undo(String current) {
    if (_back.isEmpty) return null;
    _fwd.add(current);
    return _back.removeLast();
  }

  String? redo(String current) {
    if (_fwd.isEmpty) return null;
    _back.add(current);
    return _fwd.removeLast();
  }
}

// --- On this device --------------------------------------------------------------

/// A pen the user keeps: the colour key boxes use is its [name].
class UserPen {
  String name, notes;
  int argb;
  double tip;
  UserPen(this.name, this.argb, {this.tip = 0.5, this.notes = ''});
  Map<String, dynamic> toJson() => {'name': name, 'argb': argb, 'tip': tip, 'notes': notes};
  factory UserPen.fromJson(Map j) => UserPen(
    '${j['name']}',
    (j['argb'] as num).toInt(),
    tip: ((j['tip'] as num?) ?? 0.5).toDouble(),
    notes: '${j['notes'] ?? ''}',
  );
  factory UserPen.of(PenSpec p) => UserPen(p.name, p.argb, tip: p.tip, notes: p.notes);
}

/// One upload made from the editor, kept so it can be opened and sent again.
class PlotRecord {
  final String name;
  final DateTime when;
  final List<String> files;
  final int seconds;
  final String design; // the editor's JSON
  PlotRecord(this.name, this.when, this.files, this.seconds, this.design);
  Map<String, dynamic> toJson() => {
    'name': name,
    'when': when.toIso8601String(),
    'files': files,
    'seconds': seconds,
    'design': design,
  };
  factory PlotRecord.fromJson(Map j) => PlotRecord(
    '${j['name']}',
    DateTime.tryParse('${j['when']}') ?? DateTime(2000),
    [for (final f in (j['files'] as List?) ?? const []) '$f'],
    ((j['seconds'] as num?) ?? 0).toInt(),
    '${j['design'] ?? '{}'}',
  );
}

/// Designs, history, pens and editor preferences, in shared_preferences.
/// ponytail: one JSON string per kind; fine for hundreds of items.
class PlotStore {
  static const _designs = 'plotter.designs', _history = 'plotter.history', _pens = 'plotter.pens';
  static const _favs = 'plotter.favGens', _recent = 'plotter.recentGens', _prefs = 'plotter.prefs';
  static const historyLimit = 100;

  static Future<SharedPreferences> get _p => SharedPreferences.getInstance();

  static Future<Map<String, String>> designs() async =>
      ((jsonDecode((await _p).getString(_designs) ?? '{}') as Map)).map((k, v) => MapEntry('$k', '$v'));
  static Future<void> saveDesign(String name, String json) async {
    final d = await designs();
    d[name] = json;
    await (await _p).setString(_designs, jsonEncode(d));
  }

  static Future<void> deleteDesign(String name) async {
    final d = await designs()
      ..remove(name);
    await (await _p).setString(_designs, jsonEncode(d));
  }

  static Future<List<PlotRecord>> history() async => [
    for (final r in (jsonDecode((await _p).getString(_history) ?? '[]') as List)) PlotRecord.fromJson(r as Map),
  ];
  static Future<void> addHistory(PlotRecord r) async {
    final h = [r, ...await history()].take(historyLimit).toList();
    await (await _p).setString(_history, jsonEncode([for (final x in h) x.toJson()]));
  }

  static Future<void> setHistory(List<PlotRecord> h) async =>
      (await _p).setString(_history, jsonEncode([for (final x in h) x.toJson()]));

  static Future<List<UserPen>> pens() async {
    final s = (await _p).getString(_pens);
    if (s == null) return [for (final e in plotColours.entries) UserPen(e.key, e.value.toARGB32())];
    return [for (final p in jsonDecode(s) as List) UserPen.fromJson(p as Map)];
  }

  static Future<void> setPens(List<UserPen> pens) async =>
      (await _p).setString(_pens, jsonEncode([for (final p in pens) p.toJson()]));

  static Future<List<String>> favourites() async => (await _p).getStringList(_favs) ?? [];
  static Future<void> setFavourites(List<String> ids) async => (await _p).setStringList(_favs, ids);
  static Future<List<String>> recent() async => (await _p).getStringList(_recent) ?? [];
  static Future<void> used(String id) async {
    final r = [id, ...(await recent()).where((x) => x != id)].take(8).toList();
    await (await _p).setStringList(_recent, r);
  }

  static Future<Map<String, dynamic>> prefs() async =>
      (jsonDecode((await _p).getString(_prefs) ?? '{}') as Map).cast<String, dynamic>();
  static Future<void> setPrefs(Map<String, dynamic> m) async => (await _p).setString(_prefs, jsonEncode(m));
}
