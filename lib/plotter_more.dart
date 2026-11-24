// Round-2 helpers for the plotter editor: text tools, ASCII clean-up, box
// positions, quick transforms, merge-row tools and page numbers. Pure Dart
// (plus dart:ui geometry) so all of it is unit-tested without widgets.
import 'dart:math' as math;
import 'dart:ui';

import 'plotter_more3.dart';
import 'plotter_tools.dart';

// --- Text tools -----------------------------------------------------------------

/// One action from the text box's "Text tools" menu. [n] is a number the user
/// picked when the tool asks for one ([ask] is the question).
class TextTool {
  final String id, label, group;
  final String? ask;
  final String Function(String text, int n, math.Random rng) run;
  const TextTool(this.id, this.label, this.group, this.run, {this.ask});
}

List<String> _lines(String t) => t.split('\n');
String _map(String t, String Function(String l) f) => _lines(t).map(f).join('\n');
final _listMark = RegExp(r'^\s*(?:[-*>o]\s+|\[[ xX]?\]\s*|\(?[0-9]+[.)]\s+|\(?[a-zA-Z][.)]\s+|[ivxIVX]+\.\s+)');

String _title(String l) =>
    l.replaceAllMapped(RegExp(r"[A-Za-z][A-Za-z']*"), (m) => m[0]![0].toUpperCase() + m[0]!.substring(1).toLowerCase());

String _sentence(String t) {
  var start = true;
  final out = StringBuffer();
  for (final ch in t.toLowerCase().split('')) {
    if (start && RegExp('[a-z]').hasMatch(ch)) {
      out.write(ch.toUpperCase());
      start = false;
    } else {
      out.write(ch);
      if ('.!?\n'.contains(ch)) start = true;
    }
  }
  return out.toString().replaceAllMapped(RegExp(r'\bi\b'), (_) => 'I');
}

String _letters(int i) => String.fromCharCode(97 + i % 26) * (i ~/ 26 + 1);

/// Each line broken so no line is longer than [width] letters (words kept whole).
String wrapAt(String t, int width) {
  final w = width.clamp(5, 200);
  return _lines(t)
      .map((l) {
        final out = <String>[];
        var cur = '';
        for (final word in l.split(' ')) {
          if (cur.isNotEmpty && cur.length + 1 + word.length > w) {
            out.add(cur);
            cur = word;
          } else {
            cur = cur.isEmpty ? word : '$cur $word';
          }
        }
        out.add(cur);
        return out.join('\n');
      })
      .join('\n');
}

List<String> _dedupe(List<String> l) =>
    l.fold(<String>[], (o, x) => x.trim().isNotEmpty && o.contains(x) ? o : (o..add(x)));

final kTextTools = <TextTool>[
  // Letters
  TextTool('upper', 'UPPER CASE', 'Letters', (t, _, _) => t.toUpperCase()),
  TextTool('lower', 'lower case', 'Letters', (t, _, _) => t.toLowerCase()),
  TextTool('title', 'Title Case', 'Letters', (t, _, _) => _map(t, _title)),
  TextTool('sentence', 'Sentence case', 'Letters', (t, _, _) => _sentence(t)),
  TextTool(
    'swap',
    'sWAP cASE',
    'Letters',
    (t, _, _) => t.split('').map((c) => c == c.toUpperCase() ? c.toLowerCase() : c.toUpperCase()).join(),
  ),
  // Spaces
  TextTool('trim', 'Trim spaces at line ends', 'Spaces', (t, _, _) => _map(t, (l) => l.trim())),
  TextTool(
    'squash',
    'Single spaces between words',
    'Spaces',
    (t, _, _) => _map(t, (l) => l.replaceAll(RegExp(' {2,}'), ' ')),
  ),
  TextTool(
    'noblank',
    'Remove blank lines',
    'Spaces',
    (t, _, _) => _lines(t).where((l) => l.trim().isNotEmpty).join('\n'),
  ),
  TextTool(
    'oneblank',
    'At most one blank line in a row',
    'Spaces',
    (t, _, _) => t.replaceAll(RegExp(r'\n[ \t]*\n([ \t]*\n)+'), '\n\n'),
  ),
  TextTool(
    'double',
    'Blank line between lines',
    'Spaces',
    (t, _, _) => _lines(t).where((l) => l.trim().isNotEmpty).join('\n\n'),
  ),
  TextTool(
    'indent',
    'Indent lines',
    'Spaces',
    (t, n, _) => _map(t, (l) => l.isEmpty ? l : '${' ' * n.clamp(1, 20)}$l'),
    ask: 'Indent by (spaces)',
  ),
  TextTool('unindent', 'Remove indents', 'Spaces', (t, _, _) => _map(t, (l) => l.trimLeft())),
  // Lines
  TextTool(
    'sortaz',
    'Sort lines A to Z',
    'Lines',
    (t, _, _) => (_lines(t)..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()))).join('\n'),
  ),
  TextTool(
    'sortza',
    'Sort lines Z to A',
    'Lines',
    (t, _, _) => (_lines(t)..sort((a, b) => b.toLowerCase().compareTo(a.toLowerCase()))).join('\n'),
  ),
  TextTool(
    'sortlen',
    'Sort lines shortest first',
    'Lines',
    (t, _, _) => (_lines(t)..sort((a, b) => a.length.compareTo(b.length))).join('\n'),
  ),
  TextTool('reverse', 'Reverse the line order', 'Lines', (t, _, _) => _lines(t).reversed.join('\n')),
  TextTool('shuffle', 'Shuffle the lines', 'Lines', (t, _, r) => (_lines(t)..shuffle(r)).join('\n')),
  TextTool('dedupe', 'Remove repeated lines', 'Lines', (t, _, _) => _dedupe(_lines(t)).join('\n')),
  TextTool(
    'repeat',
    'Write each line N times',
    'Lines',
    (t, n, _) => _lines(t).expand((l) => List.filled(n.clamp(1, 40), l)).join('\n'),
    ask: 'Times',
  ),
  TextTool(
    'join',
    'Join lines into one',
    'Lines',
    (t, _, _) => _lines(t).map((l) => l.trim()).where((l) => l.isNotEmpty).join(' '),
  ),
  TextTool(
    'sentences',
    'One sentence per line',
    'Lines',
    (t, _, _) => t.replaceAllMapped(RegExp(r'([.!?]) +'), (m) => '${m[1]}\n'),
  ),
  TextTool(
    'words',
    'One word per line',
    'Lines',
    (t, _, _) => t.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join('\n'),
  ),
  TextTool('wrap', 'Wrap at N letters', 'Lines', (t, n, _) => wrapAt(t, n), ask: 'Letters per line'),
  // Lists
  TextTool('num1', 'Number lines 1. 2. 3.', 'Lists', (t, _, _) => _numbered(t, (i) => '${i + 1}. ')),
  TextTool('num2', 'Number lines 1) 2) 3)', 'Lists', (t, _, _) => _numbered(t, (i) => '${i + 1}) ')),
  TextTool('abc', 'Letter lines a) b) c)', 'Lists', (t, _, _) => _numbered(t, (i) => '${_letters(i)}) ')),
  TextTool('bullet', 'Dash before each line', 'Lists', (t, _, _) => _numbered(t, (_) => '- ')),
  TextTool('check', 'Tick box before each line', 'Lists', (t, _, _) => _numbered(t, (_) => '[ ] ')),
  TextTool('unlist', 'Remove numbers and bullets', 'Lists', (t, _, _) => _map(t, (l) => l.replaceFirst(_listMark, ''))),
  TextTool(
    'blanks',
    'Answer line after each line',
    'Lists',
    (t, _, _) => _map(t, (l) => l.trim().isEmpty ? l : '$l ____________'),
  ),
  // Clean-up
  TextTool('ascii', 'Make it drawable (plain letters only)', 'Clean-up', (t, _, _) => toAscii(t)),
  ...kTextTools3, // round 3
];

String _numbered(String t, String Function(int i) mark) {
  var i = 0;
  return _map(t, (l) => l.trim().isEmpty ? l : '${mark(i++)}${l.replaceFirst(_listMark, '')}');
}

/// Characters the plot service's fonts can't draw (anything outside ASCII).
Set<String> undrawable(String t) => {
  for (final r in t.runes)
    if ((r < 32 && r != 10) || r > 126) String.fromCharCode(r),
};

const _asciiMap = {
  '‘': "'", '’': "'", '‚': "'", '“': '"', '”': '"', '„': '"', //
  '–': '-', '—': '-', '−': '-', '…': '...', ' ': ' ', '•': '-',
  '×': 'x', '÷': '/', '°': ' deg', '©': '(c)', '®': '(R)', '™': '(TM)',
  '€': 'EUR', '£': 'GBP', '½': '1/2', '¼': '1/4', '¾': '3/4', '→': '->',
  '←': '<-', '✓': 'v', '«': '<<', '»': '>>', 'ß': 'ss', 'æ': 'ae', 'œ': 'oe',
  '\t': '    ',
};
const _accents = {
  'a': 'àáâãäåā', 'c': 'çćč', //
  'e': 'èéêëēė', 'i': 'ìíîïī',
  'n': 'ñń', 'o': 'òóôõöøō',
  'u': 'ùúûüū', 'y': 'ýÿ', 's': 'śš',
  'z': 'źżž', 'l': 'ł', 'g': 'ğ',
};

/// [t] with curly quotes, dashes, accents and the like turned into plain
/// letters the plotter can draw; anything else it can't draw is dropped.
String toAscii(String t) {
  final out = StringBuffer();
  for (final r in t.runes) {
    final c = String.fromCharCode(r);
    if (_asciiMap.containsKey(c)) {
      out.write(_asciiMap[c]);
    } else if (r == 10 || (r >= 32 && r <= 126)) {
      out.write(c);
    } else {
      final low = c.toLowerCase();
      final base = _accents.entries.where((e) => e.value.contains(low)).firstOrNull?.key;
      if (base != null) out.write(c == low ? base : base.toUpperCase());
    }
  }
  return out.toString();
}

/// Letters, words and lines in [t].
(int, int, int) textCounts(String t) =>
    (t.length, t.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length, t.isEmpty ? 0 : _lines(t).length);

/// Find and replace; returns the new text and how many were replaced.
(String, int) findReplace(String text, String find, String repl, {bool matchCase = false, bool words = false}) {
  if (find.isEmpty) return (text, 0);
  final pat = RegExp(words ? '\\b${RegExp.escape(find)}\\b' : RegExp.escape(find), caseSensitive: matchCase);
  var n = 0;
  final out = text.replaceAllMapped(pat, (_) {
    n++;
    return repl;
  });
  return (out, n);
}

// --- Positions ------------------------------------------------------------------

/// The nine spots a box can jump to, in reading order.
const kAnchors = [
  'Top left', 'Top centre', 'Top right', //
  'Middle left', 'Middle', 'Middle right',
  'Bottom left', 'Bottom centre', 'Bottom right',
];

/// Where a box of [size] goes for anchor [i] (0-8) inside [area].
Offset anchorPos(int i, Rect area, Size size) {
  double at(double start, double room, double len, int k) =>
      (start + (room - len) * k / 2).clamp(start, math.max(start, start + room - len));
  return Offset(at(area.left, area.width, size.width, i % 3), at(area.top, area.height, size.height, i ~/ 3));
}

/// [r] moved back inside [area] (as far as it fits), as the new top-left.
Offset keepInside(Rect r, Rect area) => Offset(
  r.left.clamp(area.left, math.max(area.left, area.right - r.width)),
  r.top.clamp(area.top, math.max(area.top, area.bottom - r.height)),
);

/// Pattern sizes as a share of the work area (w and h params); -1 means a
/// square as big as fits.
const kSizeShares = <(String, double, double)>[
  ('Fill the work area', 1, 1),
  ('Top half', 1, 0.5),
  ('Left half', 0.5, 1),
  ('Quarter', 0.5, 0.5),
  ('A third down', 1, 1 / 3),
  ('Biggest square', -1, -1),
  ('Two thirds down', 1, 2 / 3),
  ('Three quarters', 0.75, 0.75),
  ('A third across', 1 / 3, 1),
  ('A sixth (label size)', 0.5, 1 / 3),
];

/// Width and height for size share [s] of [area].
Size shareSize((String, double, double) s, Rect area) {
  if (s.$2 < 0) {
    final m = math.min(area.width, area.height).floorToDouble();
    return Size(m, m);
  }
  return Size((area.width * s.$2).floorToDouble(), (area.height * s.$3).floorToDouble());
}

// --- Quick transforms -------------------------------------------------------------

/// A one-tap change to a box's transform ([tf]); shown only when the plot
/// service offers [key]. Results go through the catalog's own limits.
class QuickTf {
  final String label, key;
  final dynamic Function(dynamic current) next;
  const QuickTf(this.label, this.key, this.next);
}

num _n(dynamic v, num d) => v is num ? v : d;

/// [v] turned by [d] degrees, kept in -180..179 so any service's range takes it.
num _turn(dynamic v, num d) => (_n(v, 0) + d + 180) % 360 - 180;
String _mirror(dynamic cur, bool lr) {
  final m = '${cur ?? 'none'}';
  var a = m == 'left-right' || m == 'both', b = m == 'up-down' || m == 'both';
  if (lr) {
    a = !a;
  } else {
    b = !b;
  }
  return a && b ? 'both' : (a ? 'left-right' : (b ? 'up-down' : 'none'));
}

final kQuickTf = <QuickTf>[
  QuickTf('Turn right', 'rotate', (v) => _turn(v, 90)),
  QuickTf('Turn left', 'rotate', (v) => _turn(v, -90)),
  QuickTf('Upside down', 'rotate', (v) => _turn(v, 180)),
  QuickTf('Mirror left-right', 'mirror', (v) => _mirror(v, true)),
  QuickTf('Mirror up-down', 'mirror', (v) => _mirror(v, false)),
  QuickTf('Half size', 'scale', (v) => _n(v, 1) / 2),
  QuickTf('Double size', 'scale', (v) => _n(v, 1) * 2),
  QuickTf('Lean right', 'slant', (v) => _n(v, 0) + 10),
  QuickTf('Bolder lines', 'passes', (v) => _n(v, 1) + 1),
  QuickTf('Frame on or off', 'frame', (v) => v != true),
  QuickTf('Rounded frame', 'frame_radius', (v) => _n(v, 0) > 0 ? 0 : 5),
  QuickTf('Sketchy', 'sketchy', (v) => _n(v, 0) > 0 ? 0 : 0.6),
  QuickTf('Dashed', 'dash', (v) => _n(v, 0) > 0 ? 0 : 3),
  QuickTf('Echo x3', 'echo', (v) => _n(v, 0) > 0 ? 0 : 3),
  QuickTf('2 x 2 copies', 'repeat_x', (v) => _n(v, 1) > 1 ? 1 : 2),
  QuickTf('Shortest pen path', 'order', (v) => v == 'nearest' ? 'as drawn' : 'nearest'),
  QuickTf('Smoother lines', 'simplify', (v) => _n(v, 0) > 0 ? 0 : 0.2),
  // Round 3
  QuickTf('Lean left', 'slant', (v) => _n(v, 0) - 10),
  QuickTf('Quarter size', 'scale', (v) => _n(v, 1) / 4),
  QuickTf('Thinner lines', 'passes', (v) => _n(v, 1) - 1),
  QuickTf('3 copies across', 'repeat_x', (v) => _n(v, 1) == 3 ? 1 : 3),
  QuickTf('Reverse pen order', 'order', (v) => v == 'reverse' ? 'as drawn' : 'reverse'),
];

/// [tf] after [q], cleaned by the catalog's [params]. "2 x 2 copies" sets repeat_y too.
Map<String, dynamic> applyQuickTf(Map<String, dynamic> tf, QuickTf q, List<CatalogParam> params) {
  final p = params.where((x) => x.key == q.key).firstOrNull;
  if (p == null) return tf;
  final out = {...tf, q.key: p.clean(q.next(tf[q.key] ?? p.def))};
  if (q.key == 'repeat_x' && q.label == '2 x 2 copies') {
    final y = params.where((x) => x.key == 'repeat_y').firstOrNull;
    if (y != null) out['repeat_y'] = y.clean(out['repeat_x']);
  }
  return out;
}

// --- Merge rows -----------------------------------------------------------------

/// Mail-merge row tools, on the raw text (a CSV header line stays first).
const kRowTools = <(String, String)>[
  ('sort', 'Sort A to Z'),
  ('sortza', 'Sort Z to A'),
  ('dedupe', 'Remove repeats'),
  ('blank', 'Remove blank lines'),
  ('reverse', 'Reverse'),
  ('shuffle', 'Shuffle'),
  ('trim', 'Trim spaces'),
  // Round 3
  ('title', 'Title Case'),
  ('upper', 'UPPER CASE'),
  ('nodigits', 'Remove digits'),
  ('number', 'Number the rows (1. Name)'),
  ('dropfirst', 'Remove the first row'),
];

String editRows(String text, String op, [math.Random? rng]) {
  final lines = text.split(RegExp(r'\r?\n'));
  final head = lines.isNotEmpty && lines.first.contains(',') ? [lines.removeAt(0)] : <String>[];
  var body = lines.where((l) => op != 'blank' || l.trim().isNotEmpty).toList();
  switch (op) {
    case 'sort':
      body.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    case 'sortza':
      body.sort((a, b) => b.toLowerCase().compareTo(a.toLowerCase()));
    case 'dedupe':
      body = _dedupe(body);
    case 'reverse':
      body = body.reversed.toList();
    case 'shuffle':
      body.shuffle(rng ?? math.Random());
    case 'trim':
      body = body.map((l) => l.trim()).toList();
    case 'title':
      body = body
          .map(
            (l) => l.replaceAllMapped(
              RegExp(r"[A-Za-z][A-Za-z']*"),
              (m) => m[0]![0].toUpperCase() + m[0]!.substring(1).toLowerCase(),
            ),
          )
          .toList();
    case 'upper':
      body = body.map((l) => l.toUpperCase()).toList();
    case 'nodigits':
      body = body.map((l) => l.replaceAll(RegExp('[0-9]'), '').trim()).toList();
    case 'number':
      var i = 0;
      body = body.map((l) => l.trim().isEmpty ? l : '${++i}. $l').toList();
    case 'dropfirst':
      if (body.isNotEmpty) body.removeAt(0);
  }
  return [...head, ...body].join('\n');
}

/// Rows numbered [from] to [to] (raffle tickets, seat numbers), zero-padded
/// to [pad] digits; at most 1000.
String numberRows(int from, int to, {int pad = 0, String style = 'digits'}) {
  final step = to >= from ? 1 : -1;
  final n = math.min((to - from).abs() + 1, 1000);
  return [for (var i = 0; i < n; i++) numberStyle(from + i * step, style, pad: pad)].join('\n');
}

// --- Pages ------------------------------------------------------------------------

/// Where page numbers go, and how they read.
const kPageNumberSpots = ['Bottom centre', 'Bottom right', 'Top right'];
const kPageLabelStyles = ['Page 1 of 3', '1', '- 1 -', '1 / 3', ...kPageLabelStyles3];

String pageLabel(int n, int m, int style) => switch (style) {
  1 => '$n',
  2 => '- $n -',
  3 => '$n / $m',
  >= 4 => pageLabel3(n, style - 4),
  _ => 'Page $n of $m',
};

// --- Paper colours (preview only) ----------------------------------------------------

/// Colours of paper the preview can show, for planning light pens on dark card.
const kPaperColours = <(String, int)>[
  ('White', 0xFFFFFFFF),
  ('Cream', 0xFFFFF8E1),
  ('Ivory', 0xFFFFFFF0),
  ('Kraft brown', 0xFFC8A27A),
  ('Light grey', 0xFFE0E0E0),
  ('Dark grey', 0xFF424242),
  ('Black card', 0xFF151515),
  ('Navy', 0xFF1A237E),
  ('Forest green', 0xFF1B5E20),
  ('Burgundy', 0xFF6D1B2A),
  ('Pastel pink', 0xFFFCE4EC),
  ('Pastel blue', 0xFFE3F2FD),
  ('Pastel green', 0xFFE8F5E9),
  ('Pastel yellow', 0xFFFFFDE7),
  ('Lilac', 0xFFEDE7F6),
  ('Sky blue', 0xFF81D4FA),
  ...kPaperColours3,
];

// --- History ----------------------------------------------------------------------

/// The tab a saved design belongs to, by its "kind".
String kindName(String design) => switch (RegExp(r'"kind"\s*:\s*"(\w+)"').firstMatch(design)?[1]) {
  'write' => 'Write',
  'draw' => 'Draw',
  'make' => 'Make',
  _ => 'On a page',
};

/// History as CSV (name, when, tab, files, seconds) for a spreadsheet.
String historyCsv(Iterable<PlotRecord> h) {
  String q(String s) => s.contains(RegExp('[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
  return [
    'name,when,tab,files,seconds',
    for (final r in h)
      [q(r.name), r.when.toIso8601String(), kindName(r.design), q(r.files.join(' ')), '${r.seconds}'].join(','),
  ].join('\n');
}
