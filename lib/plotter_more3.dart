// Round-3 helpers for the plotter editor: more text tools (lists, puzzles and
// codes), a worksheet maker, number styles, units, label-sheet layouts, a
// multi-page SVG and a design summary. Pure Dart, unit-tested in
// test/plotter_more3_test.dart. Nothing here talks to the plotter.
import 'dart:math' as math;
import 'dart:ui';

import 'plotter_more.dart';

// --- More text tools ------------------------------------------------------------

List<String> _l(String t) => t.split('\n');
String _each(String t, String Function(String l) f) => _l(t).map(f).join('\n');
String _nonBlank(String t, String Function(String l, int i) f) {
  var i = 0;
  return _each(t, (l) => l.trim().isEmpty ? l : f(l, i++));
}

String _words(String t, String Function(String w, int i) f) {
  var i = 0;
  return t.replaceAllMapped(RegExp(r"[A-Za-z][A-Za-z']*"), (m) => f(m[0]!, i++));
}

const _small = {'a', 'an', 'and', 'the', 'of', 'in', 'on', 'at', 'to', 'for', 'or', 'by', 'with', 'but'};

const kMorse = {
  'A': '.-', 'B': '-...', 'C': '-.-.', 'D': '-..', 'E': '.', 'F': '..-.', 'G': '--.', 'H': '....', //
  'I': '..', 'J': '.---', 'K': '-.-', 'L': '.-..', 'M': '--', 'N': '-.', 'O': '---', 'P': '.--.',
  'Q': '--.-', 'R': '.-.', 'S': '...', 'T': '-', 'U': '..-', 'V': '...-', 'W': '.--', 'X': '-..-',
  'Y': '-.--', 'Z': '--..', '0': '-----', '1': '.----', '2': '..---', '3': '...--', '4': '....-',
  '5': '.....', '6': '-....', '7': '--...', '8': '---..', '9': '----.',
};
const kNato = [
  'Alfa', 'Bravo', 'Charlie', 'Delta', 'Echo', 'Foxtrot', 'Golf', 'Hotel', 'India', 'Juliett', //
  'Kilo', 'Lima', 'Mike', 'November', 'Oscar', 'Papa', 'Quebec', 'Romeo', 'Sierra', 'Tango',
  'Uniform', 'Victor', 'Whiskey', 'X-ray', 'Yankee', 'Zulu',
];

/// [n] in Roman numerals (1-3999; anything else as digits).
String roman(int n) {
  if (n < 1 || n > 3999) return '$n';
  const v = [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1];
  const s = ['M', 'CM', 'D', 'CD', 'C', 'XC', 'L', 'XL', 'X', 'IX', 'V', 'IV', 'I'];
  final out = StringBuffer();
  for (var i = 0; i < v.length; i++) {
    while (n >= v[i]) {
      out.write(s[i]);
      n -= v[i];
    }
  }
  return out.toString();
}

String _shift(String t, int k) => String.fromCharCodes(
  t.codeUnits.map((c) {
    if (c >= 65 && c <= 90) return 65 + (c - 65 + k) % 26;
    if (c >= 97 && c <= 122) return 97 + (c - 97 + k) % 26;
    return c;
  }),
);

final kTextTools3 = <TextTool>[
  // Letters
  TextTool(
    'capfirst',
    'Capital at the start of each line',
    'Letters',
    (t, _, _) => _each(t, (l) {
      final i = l.indexOf(RegExp('[A-Za-z]'));
      return i < 0 ? l : l.replaceRange(i, i + 1, l[i].toUpperCase());
    }),
  ),
  TextTool(
    'titlesmall',
    'Title Case, small words small',
    'Letters',
    (t, _, _) => _each(
      t,
      (l) => _words(
        l,
        (w, i) => i > 0 && _small.contains(w.toLowerCase())
            ? w.toLowerCase()
            : w[0].toUpperCase() + w.substring(1).toLowerCase(),
      ),
    ),
  ),
  TextTool('alternate', 'aLtErNaTiNg CaSe', 'Letters', (t, _, _) {
    var i = 0;
    return t
        .split('')
        .map((c) => RegExp('[A-Za-z]').hasMatch(c) ? ((i++).isEven ? c.toLowerCase() : c.toUpperCase()) : c)
        .join();
  }),
  TextTool('spaced', 'S p a c e d  letters', 'Letters', (t, _, _) => _each(t, (l) => l.split('').join(' '))),
  TextTool(
    'mirror',
    'Reverse the letters of each line',
    'Letters',
    (t, _, _) => _each(t, (l) => l.split('').reversed.join()),
  ),
  TextTool(
    'revwords',
    'Reverse the word order of each line',
    'Letters',
    (t, _, _) => _each(t, (l) => l.split(' ').reversed.join(' ')),
  ),
  // Clean-up
  TextTool('nodigits', 'Remove digits', 'Clean-up', (t, _, _) => t.replaceAll(RegExp('[0-9]'), '')),
  TextTool('nopunct', 'Remove punctuation', 'Clean-up', (t, _, _) => t.replaceAll(RegExp(r"[^\w\s']"), '')),
  TextTool(
    'onlyletters',
    'Letters and spaces only',
    'Clean-up',
    (t, _, _) => t.replaceAll(RegExp(r'[^A-Za-z \n]'), ''),
  ),
  TextTool(
    'nodouble',
    'Remove doubled words ("the the")',
    'Clean-up',
    (t, _, _) => t.replaceAllMapped(RegExp(r'\b(\w+)( \1\b)+', caseSensitive: false), (m) => m[1]!),
  ),
  TextTool(
    'fixspaces',
    'One space after commas and full stops',
    'Clean-up',
    (t, _, _) => _each(
      t,
      (l) => l
          .replaceAllMapped(RegExp(r'([,.;:!?])(?=[A-Za-z])'), (m) => '${m[1]} ')
          .replaceAllMapped(RegExp(r' +([,.;:!?])'), (m) => m[1]!),
    ),
  ),
  TextTool(
    'stop',
    'Full stop at the end of each line',
    'Clean-up',
    (t, _, _) => _nonBlank(t, (l, _) => RegExp(r'[.!?:]$').hasMatch(l.trimRight()) ? l : '${l.trimRight()}.'),
  ),
  TextTool(
    'nostop',
    'Remove full stops at line ends',
    'Clean-up',
    (t, _, _) => _each(t, (l) => l.replaceFirst(RegExp(r'\.+\s*$'), '')),
  ),
  // Lists
  TextTool(
    'roman',
    'Number lines i. ii. iii.',
    'Lists',
    (t, _, _) => _nonBlank(t, (l, i) => '${roman(i + 1).toLowerCase()}. $l'),
  ),
  TextTool(
    'upperabc',
    'Letter lines A. B. C.',
    'Lists',
    (t, _, _) => _nonBlank(t, (l, i) => '${String.fromCharCode(65 + i % 26)}. $l'),
  ),
  TextTool(
    'zero',
    'Number lines 01. 02. 03.',
    'Lists',
    (t, _, _) => _nonBlank(t, (l, i) => '${'${i + 1}'.padLeft(2, '0')}. $l'),
  ),
  TextTool('arrow', 'Arrow before each line', 'Lists', (t, _, _) => _nonBlank(t, (l, _) => '-> $l')),
  TextTool('star', 'Star before each line', 'Lists', (t, _, _) => _nonBlank(t, (l, _) => '* $l')),
  TextTool('circle', 'Circle before each line', 'Lists', (t, _, _) => _nonBlank(t, (l, _) => 'o $l')),
  TextTool('quote', 'Quote marks around each line', 'Lists', (t, _, _) => _nonBlank(t, (l, _) => '"$l"')),
  TextTool('brackets', 'Brackets around each line', 'Lists', (t, _, _) => _nonBlank(t, (l, _) => '($l)')),
  TextTool(
    'commas',
    'Lines into a comma list',
    'Lists',
    (t, _, _) => _l(t).map((l) => l.trim()).where((l) => l.isNotEmpty).join(', '),
  ),
  TextTool('and', 'Lines into "a, b and c"', 'Lists', (t, _, _) {
    final w = _l(t).map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
    return w.length < 2 ? w.join() : '${w.take(w.length - 1).join(', ')} and ${w.last}';
  }),
  TextTool(
    'uncomma',
    'Comma list into lines',
    'Lists',
    (t, _, _) => t.split(RegExp(r'\s*[,;]\s*|\n')).where((w) => w.trim().isNotEmpty).join('\n'),
  ),
  TextTool(
    'copyline',
    'Copy line under each line',
    'Lists',
    (t, _, _) => _nonBlank(t, (l, _) => '$l\n______________________'),
  ),
  TextTool('count', 'Count each line (1/5, 2/5...)', 'Lists', (t, _, _) {
    final n = _l(t).where((l) => l.trim().isNotEmpty).length;
    return _nonBlank(t, (l, i) => '$l (${i + 1}/$n)');
  }),
  // Lines
  TextTool('sortnum', 'Sort lines by their number', 'Lines', (t, _, _) {
    double key(String l) => double.tryParse(RegExp(r'-?\d+(\.\d+)?').firstMatch(l)?[0] ?? '') ?? double.infinity;
    return (_l(t)..sort((a, b) => key(a).compareTo(key(b)))).join('\n');
  }),
  TextTool('sortlast', 'Sort lines by their last word', 'Lines', (t, _, _) {
    String key(String l) => l.trim().split(' ').last.toLowerCase();
    return (_l(t)..sort((a, b) => key(a).compareTo(key(b)))).join('\n');
  }),
  TextTool('uniqwords', 'List of the different words', 'Lines', (t, _, _) {
    final seen = <String>{};
    return [
      for (final m in RegExp(r"[A-Za-z][A-Za-z']*").allMatches(t))
        if (seen.add(m[0]!.toLowerCase())) m[0]!,
    ].join('\n');
  }),
  TextTool(
    'firstn',
    'Keep the first N lines',
    'Lines',
    (t, n, _) => _l(t).take(n.clamp(1, 1000)).join('\n'),
    ask: 'Lines to keep',
  ),
  TextTool('lastn', 'Keep the last N lines', 'Lines', (t, n, _) {
    final l = _l(t);
    return l.skip(math.max(0, l.length - n.clamp(1, 1000))).join('\n');
  }, ask: 'Lines to keep'),
  TextTool(
    'everyother',
    'Keep every other line',
    'Lines',
    (t, _, _) => [
      for (final (i, l) in _l(t).indexed)
        if (i.isEven) l,
    ].join('\n'),
  ),
  TextTool('breakcommas', 'New line after each comma', 'Lines', (t, _, _) => t.replaceAll(RegExp(r', *'), ',\n')),
  TextTool('fill', 'Repeat the text to fill N lines', 'Lines', (t, n, _) {
    final src = _l(t).where((l) => l.trim().isNotEmpty).toList();
    return src.isEmpty ? t : [for (var i = 0; i < n.clamp(1, 100); i++) src[i % src.length]].join('\n');
  }, ask: 'Lines'),
  // Puzzles and codes
  TextTool(
    'vowels',
    'Blank out the vowels (c_t)',
    'Puzzles and codes',
    (t, _, _) => t.replaceAll(RegExp('[aeiouAEIOU]'), '_'),
  ),
  TextTool(
    'hints',
    'First letters only (c__ d__)',
    'Puzzles and codes',
    (t, _, _) => _words(t, (w, _) => w[0] + '_' * (w.length - 1)),
  ),
  TextTool(
    'cloze',
    'Blank every Nth word (cloze test)',
    'Puzzles and codes',
    (t, n, _) => _words(t, (w, i) => (i + 1) % n.clamp(2, 20) == 0 ? '_' * math.max(4, w.length) : w),
    ask: 'Every Nth word',
  ),
  TextTool(
    'hideother',
    'Hide every other word',
    'Puzzles and codes',
    (t, _, _) => _words(t, (w, i) => i.isOdd ? '_' * w.length : w),
  ),
  TextTool(
    'scramble',
    'Scramble the letters of each word',
    'Puzzles and codes',
    (t, _, r) => _words(t, (w, _) {
      if (w.length < 3) return w;
      for (var k = 0; k < 6; k++) {
        final s = (w.toLowerCase().split('')..shuffle(r)).join();
        if (s != w.toLowerCase()) return s;
      }
      return w;
    }),
  ),
  TextTool(
    'acrostic',
    'Acrostic: one letter per line',
    'Puzzles and codes',
    (t, _, _) => t.toUpperCase().replaceAll(RegExp('[^A-Z]'), '').split('').map((c) => '$c ____________').join('\n'),
  ),
  TextTool('rot13', 'ROT13 code', 'Puzzles and codes', (t, _, _) => _shift(t, 13)),
  TextTool(
    'caesar',
    'Caesar code, shift by N',
    'Puzzles and codes',
    (t, n, _) => _shift(t, n % 26 + 26),
    ask: 'Shift by',
  ),
  TextTool(
    'atbash',
    'Atbash code (A=Z, B=Y)',
    'Puzzles and codes',
    (t, _, _) => String.fromCharCodes(
      t.codeUnits.map((c) => c >= 65 && c <= 90 ? 155 - c : (c >= 97 && c <= 122 ? 219 - c : c)),
    ),
  ),
  TextTool(
    'morse',
    'Morse code',
    'Puzzles and codes',
    (t, _, _) => _each(
      t,
      (l) => l
          .toUpperCase()
          .split(' ')
          .map((w) => w.split('').map((c) => kMorse[c] ?? '').where((m) => m.isNotEmpty).join(' '))
          .join(' / '),
    ),
  ),
  TextTool(
    'nato',
    'Spell it out (Alfa Bravo Charlie)',
    'Puzzles and codes',
    (t, _, _) => _each(
      t,
      (l) => l
          .toUpperCase()
          .split('')
          .map(
            (c) => c.codeUnitAt(0) >= 65 && c.codeUnitAt(0) <= 90 ? kNato[c.codeUnitAt(0) - 65] : (c == ' ' ? '/' : c),
          )
          .join(' '),
    ),
  ),
  TextTool(
    'numbers',
    'Letters to numbers (A=1, B=2)',
    'Puzzles and codes',
    (t, _, _) => _each(
      t,
      (l) => l
          .toUpperCase()
          .split(' ')
          .map((w) => w.split('').where((c) => RegExp('[A-Z]').hasMatch(c)).map((c) => c.codeUnitAt(0) - 64).join('-'))
          .join('  '),
    ),
  ),
  TextTool(
    'pig',
    'Pig Latin',
    'Puzzles and codes',
    (t, _, _) => _words(t, (w, _) {
      final m = RegExp('^([^aeiouAEIOU]*)(.*)').firstMatch(w)!;
      return m[1]!.isEmpty ? '${w}way' : '${m[2]}${m[1]!.toLowerCase()}ay';
    }),
  ),
  TextTool('wordsearch', 'Word list for a word search (UPPER, A to Z)', 'Puzzles and codes', (t, _, _) {
    final w = {for (final m in RegExp('[A-Za-z]{3,}').allMatches(t)) m[0]!.toUpperCase()}.toList()..sort();
    return w.join('\n');
  }),
];

// --- Number styles -----------------------------------------------------------------

const _ones = [
  'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', //
  'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen',
];
const _tens = ['', '', 'twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety'];

/// [n] in words, 0-9999 (beyond that, digits).
String numberWords(int n) {
  if (n < 0 || n > 9999) return '$n';
  if (n < 20) return _ones[n];
  if (n < 100) return _tens[n ~/ 10] + (n % 10 == 0 ? '' : '-${_ones[n % 10]}');
  if (n < 1000) return '${_ones[n ~/ 100]} hundred${n % 100 == 0 ? '' : ' and ${numberWords(n % 100)}'}';
  final rest = n % 1000;
  return '${numberWords(n ~/ 1000)} thousand${rest == 0 ? '' : (rest < 100 ? ' and ' : ' ')}${rest == 0 ? '' : numberWords(rest)}';
}

/// 1st, 2nd, 3rd, 11th ...
String ordinal(int n) {
  final t = n % 100 >= 11 && n % 100 <= 13
      ? 'th'
      : switch (n % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return '$n$t';
}

/// Column letters: 1 = A, 26 = Z, 27 = AA.
String letters(int n) {
  var s = '';
  for (var k = n; k > 0; k = (k - 1) ~/ 26) {
    s = String.fromCharCode(65 + (k - 1) % 26) + s;
  }
  return s.isEmpty ? '$n' : s;
}

/// Styles numbered mail-merge rows can take.
const kNumberStyles = <(String, String)>[
  ('digits', '1, 2, 3'),
  ('roman', 'I, II, III'),
  ('letters', 'A, B, C'),
  ('words', 'one, two, three'),
  ('ordinal', '1st, 2nd, 3rd'),
];

String numberStyle(int n, String style, {int pad = 0}) => switch (style) {
  'roman' => roman(n),
  'letters' => letters(n),
  'words' => numberWords(n),
  'ordinal' => ordinal(n),
  _ => '$n'.padLeft(pad, '0'),
};

// --- Units -------------------------------------------------------------------------

const kUnits = ['mm', 'cm', 'in'];
double _per(String u) => switch (u) {
  'cm' => 10,
  'in' => 25.4,
  _ => 1,
};

/// [mm] shown in [unit] (mm with 1 decimal, cm 2, inches 3).
String fmtUnit(double mm, String unit) => (mm / _per(unit)).toStringAsFixed(switch (unit) {
  'cm' => 2,
  'in' => 3,
  _ => 1,
});

/// A typed value in [unit] back to mm (null if it isn't a number).
double? parseUnit(String s, String unit) {
  final v = double.tryParse(s.trim().replaceAll(',', '.'));
  return v == null ? null : v * _per(unit);
}

// --- Label sheets ------------------------------------------------------------------

/// A sheet of [cols] x [rows] labels of [w] x [h] mm with gaps, centred on A4.
class LabelLayout {
  final String name;
  final int cols, rows;
  final double w, h, gapX, gapY;
  const LabelLayout(this.name, this.cols, this.rows, this.w, this.h, [this.gapX = 0, this.gapY = 0]);

  /// Top-left of every label, row by row, on an A4 sheet.
  List<Offset> origins() {
    final left = (210 - cols * w - (cols - 1) * gapX) / 2, top = (297 - rows * h - (rows - 1) * gapY) / 2;
    return [
      for (var r = 0; r < rows; r++)
        for (var c = 0; c < cols; c++) Offset(left + c * (w + gapX), top + r * (h + gapY)),
    ];
  }
}

const kLabelLayouts = <LabelLayout>[
  LabelLayout('2 x 4 labels, 99.1 x 67.7 mm', 2, 4, 99.1, 67.7, 2.5),
  LabelLayout('2 x 7 labels, 99.1 x 38.1 mm', 2, 7, 99.1, 38.1, 2.5),
  LabelLayout('2 x 8 labels, 99.1 x 33.9 mm', 2, 8, 99.1, 33.9, 2.5),
  LabelLayout('2 x 2 labels, 99.1 x 139 mm', 2, 2, 99.1, 139, 2.5),
  LabelLayout('1 x 2 labels, 199.6 x 143.5 mm', 1, 2, 199.6, 143.5),
  LabelLayout('3 x 7 labels, 63.5 x 38.1 mm', 3, 7, 63.5, 38.1, 2.5),
  LabelLayout('3 x 8 labels, 63.5 x 33.9 mm', 3, 8, 63.5, 33.9, 2.5),
  LabelLayout('3 x 6 labels, 63.5 x 46.6 mm', 3, 6, 63.5, 46.6, 2.5),
  LabelLayout('3 x 4 labels, 63.5 x 72 mm', 3, 4, 63.5, 72, 2.5),
  LabelLayout('3 x 9 labels, 63.5 x 29.6 mm', 3, 9, 63.5, 29.6, 2.5),
  LabelLayout('3 x 11 labels, 64 x 24.3 mm', 3, 11, 64, 24.3),
  LabelLayout('4 x 12 labels, 45.7 x 21.2 mm', 4, 12, 45.7, 21.2, 2.5),
  LabelLayout('5 x 13 labels, 38.1 x 21.2 mm', 5, 13, 38.1, 21.2, 2.5),
  LabelLayout('4 x 10 labels, 48.5 x 25.4 mm', 4, 10, 48.5, 25.4),
  LabelLayout('2 x 5 business cards, 85 x 54 mm', 2, 5, 85, 54, 10),
  LabelLayout('2 x 4 postcards, 99 x 70 mm', 2, 4, 99, 70, 2, 2),
  LabelLayout('2 x 2 A6 cards, 105 x 148 mm', 2, 2, 105, 148),
  LabelLayout('1 x 3 DL slips, 210 x 99 mm', 1, 3, 210, 99),
  LabelLayout('2 x 3 gift tags, 90 x 50 mm', 2, 3, 90, 50, 10, 10),
  LabelLayout('3 x 5 gift tags, 60 x 40 mm', 3, 5, 60, 40, 5, 8),
  LabelLayout('2 x 4 place cards, 95 x 50 mm', 2, 4, 95, 50, 5, 10),
  LabelLayout('4 x 6 round labels, 40 mm', 4, 6, 40, 40, 6, 6),
  LabelLayout('3 x 4 round labels, 64 mm', 3, 4, 64, 64, 2, 4),
  LabelLayout('5 x 7 round labels, 32 mm', 5, 7, 32, 32, 6, 6),
  LabelLayout('3 x 3 square labels, 60 mm', 3, 3, 60, 60, 5, 5),
  LabelLayout('4 x 5 square labels, 45 mm', 4, 5, 45, 45, 5, 5),
  LabelLayout('2 x 5 name badges, 89 x 51 mm', 2, 5, 89, 51, 5, 3),
  LabelLayout('4 x 4 raffle tickets, 50 x 50 mm', 4, 4, 50, 50, 2, 2),
  LabelLayout('2 x 6 bookmark strips, 50 x 45 mm', 2, 6, 50, 45, 10, 2),
  LabelLayout('3 x 10 address labels, 66 x 25.4 mm', 3, 10, 66, 25.4, 2.5),
  LabelLayout('1 x 10 file folder strips, 190 x 25 mm', 1, 10, 190, 25, 0, 2),
  LabelLayout('2 x 8 spice jar labels, 90 x 30 mm', 2, 8, 90, 30, 6, 4),
];

// --- Worksheet maker -----------------------------------------------------------------

/// A made worksheet: title, numbered questions and the matching answers.
class Worksheet {
  final String title;
  final List<String> questions, answers;
  const Worksheet(this.title, this.questions, this.answers);
  String get questionText => [for (final (i, q) in questions.indexed) '${i + 1}. $q'].join('\n');
  String get answerText => [for (final (i, a) in answers.indexed) '${i + 1}. $a'].join('\n');
}

/// Kinds of sheet the maker can write: (id, name).
const kWorksheetTypes = <(String, String)>[
  ('add', 'Adding'),
  ('sub', 'Taking away'),
  ('mul', 'Times'),
  ('div', 'Sharing (division)'),
  ('addsub', 'Adding and taking away'),
  ('all4', 'All four operations'),
  ('bonds', 'Number bonds'),
  ('missadd', 'Missing number, adding'),
  ('misssub', 'Missing number, taking away'),
  ('doubles', 'Doubles'),
  ('halves', 'Halves'),
  ('tens', 'Times 10'),
  ('hundreds', 'Times 100'),
  ('round10', 'Round to the nearest 10'),
  ('round100', 'Round to the nearest 100'),
  ('compare', 'Greater, less or equal'),
  ('order', 'Put in order, smallest first'),
  ('place', 'Place value (hundreds, tens, ones)'),
  ('expanded', 'Expanded form (345 = 300 + 40 + 5)'),
  ('fractions', 'Fractions of a number'),
  ('squares', 'Square numbers'),
  ('sequence', 'What comes next?'),
  ('tables', 'Mixed times tables'),
  ('evenodd', 'Even or odd'),
  ('beforeafter', 'Number before and after'),
  ('money', 'Adding money'),
  ('time', 'Hours to minutes'),
  ('scramble', 'Unscramble the words'),
  ('alpha', 'Alphabetical order'),
  ('missletters', 'Missing letters'),
];

/// Levels: numbers up to 20 / 100 / 1000.
const kWorksheetLevels = ['Easy (to 20)', 'Medium (to 100)', 'Hard (to 1000)'];
const kWorksheetCounts = [10, 20, 30, 40];

Worksheet makeWorksheet(
  String type, {
  int count = 20,
  int level = 0,
  required math.Random rng,
  List<String> words = const [],
}) {
  final lv = level.clamp(0, 2);
  final top = [20, 100, 1000][lv];
  int n([int lo = 0, int? hi]) => lo + rng.nextInt((hi ?? top) - lo + 1);
  final small = [10, 12, 12][lv];
  final q = <String>[], a = <String>[];
  final name = kWorksheetTypes.firstWhere((t) => t.$1 == type, orElse: () => kWorksheetTypes.first).$2;
  final pool = words.where((w) => w.length >= 3 && !w.contains(' ')).toList();
  for (var i = 0; i < count; i++) {
    switch (type) {
      case 'add':
        final (x, y) = (n(), n());
        q.add('$x + $y = ____');
        a.add('${x + y}');
      case 'sub':
        final (x, y) = (n(), n());
        q.add('${math.max(x, y)} - ${math.min(x, y)} = ____');
        a.add('${(x - y).abs()}');
      case 'mul':
        final (x, y) = (n(1, small), n(1, lv == 2 ? 99 : small));
        q.add('$x x $y = ____');
        a.add('${x * y}');
      case 'div':
        final (x, y) = (n(1, small), n(1, small));
        q.add('${x * y} / $x = ____');
        a.add('$y');
      case 'addsub' || 'all4':
        final k = rng.nextInt(type == 'addsub' ? 2 : 4);
        final (x, y) = (n(1), n(1));
        final (fx, fy) = (x % small + 1, y % small + 1);
        final (qq, aa) = switch (k) {
          0 => ('$x + $y', x + y),
          1 => ('${math.max(x, y)} - ${math.min(x, y)}', (x - y).abs()),
          2 => ('$fx x $fy', fx * fy),
          _ => ('${fx * fy} / $fx', fy),
        };
        q.add('$qq = ____');
        a.add('$aa');
      case 'bonds':
        final t = [10, 100, 1000][lv];
        final x = n(0, t);
        q.add('$x + ____ = $t');
        a.add('${t - x}');
      case 'missadd':
        final (x, y) = (n(), n());
        q.add('$x + ____ = ${x + y}');
        a.add('$y');
      case 'misssub':
        final (x, y) = (n(), n());
        q.add('${x + y} - ____ = $x');
        a.add('$y');
      case 'doubles':
        final x = n(1);
        q.add('Double $x = ____');
        a.add('${2 * x}');
      case 'halves':
        final x = n(1) * 2;
        q.add('Half of $x = ____');
        a.add('${x ~/ 2}');
      case 'tens' || 'hundreds':
        final m = type == 'tens' ? 10 : 100;
        final x = n(1);
        q.add('$x x $m = ____');
        a.add('${x * m}');
      case 'round10' || 'round100':
        final m = type == 'round10' ? 10 : 100;
        final x = n(1, math.max(top, m * 10));
        q.add('$x rounds to ____');
        a.add('${(x + m ~/ 2) ~/ m * m}');
      case 'compare':
        final x = n();
        final y = rng.nextInt(5) == 0 ? x : n();
        q.add('$x  ___  $y');
        a.add(x > y ? '>' : (x < y ? '<' : '='));
      case 'order':
        final xs = [for (var k = 0; k < 5; k++) n()];
        q.add('${xs.join(', ')}  ->  ________________');
        a.add((xs.toList()..sort()).join(', '));
      case 'place':
        final x = n(100, 999);
        q.add('$x = ___ hundreds, ___ tens, ___ ones');
        a.add('${x ~/ 100}, ${x ~/ 10 % 10}, ${x % 10}');
      case 'expanded':
        final x = n(100, 9999);
        final s = '$x';
        q.add('$x = ____________________');
        a.add(
          [
            for (final (k, d) in s.split('').indexed)
              if (d != '0') '$d${'0' * (s.length - 1 - k)}',
          ].join(' + '),
        );
      case 'fractions':
        final d = [2, 4, 3, 5, 10][rng.nextInt(lv == 0 ? 2 : 5)];
        final x = n(1, math.max(1, top ~/ d)) * d;
        q.add('1/$d of $x = ____');
        a.add('${x ~/ d}');
      case 'squares':
        final x = n(1, [10, 15, 30][lv]);
        q.add('$x x $x = ____');
        a.add('${x * x}');
      case 'sequence':
        final s = n(1, 5 * (lv + 1)), st = n(1, 2 + 4 * lv);
        q.add('${[for (var k = 0; k < 4; k++) s + k * st].join(', ')}, ____');
        a.add('${s + 4 * st}');
      case 'tables':
        final (x, y) = (n(2, 12), n(2, 12));
        q.add('$x x $y = ____');
        a.add('${x * y}');
      case 'evenodd':
        final x = n();
        q.add('$x is even / odd');
        a.add(x.isEven ? 'even' : 'odd');
      case 'beforeafter':
        final x = n(1);
        q.add('____  $x  ____');
        a.add('${x - 1}, ${x + 1}');
      case 'money':
        final (x, y) = (n(1, top * 10), n(1, top * 10));
        String m(int c) => '${c ~/ 100}.${(c % 100).toString().padLeft(2, '0')}';
        q.add('${m(x)} + ${m(y)} = ____');
        a.add(m(x + y));
      case 'time':
        final h = n(1, [5, 12, 24][lv]);
        final half = lv > 0 && rng.nextBool();
        q.add('${half ? '$h and a half hours' : '$h hour${h == 1 ? '' : 's'}'} = ____ minutes');
        a.add('${h * 60 + (half ? 30 : 0)}');
      case 'scramble':
        if (pool.isEmpty) break;
        final w = pool[i % pool.length].toLowerCase();
        var s = w;
        for (var k = 0; k < 8 && s == w; k++) {
          s = (w.split('')..shuffle(rng)).join();
        }
        q.add('$s  ->  ____________');
        a.add(w);
      case 'alpha':
        if (pool.length < 4) break;
        final pick = (pool.toList()..shuffle(rng)).take(4).toList();
        q.add('${pick.join(', ')}  ->  ________________');
        a.add((pick.toList()..sort((x, y) => x.toLowerCase().compareTo(y.toLowerCase()))).join(', '));
      case 'missletters':
        if (pool.isEmpty) break;
        final w = pool[i % pool.length].toLowerCase();
        final k = 1 + rng.nextInt(w.length - 1);
        q.add('${w.substring(0, k)}_${w.substring(k + 1)}');
        a.add(w);
    }
  }
  return Worksheet(name, q, a);
}

// --- Summary and multi-page SVG ----------------------------------------------------

/// One box in a design summary.
typedef SummaryBox = ({String kind, String what, String pen, Offset at});

/// A plain-text outline of a design: pages, boxes, pens and where they sit.
String designSummary(List<List<SummaryBox>> pages) => [
  for (final (i, p) in pages.indexed) ...[
    'Page ${i + 1} (${p.length} box${p.length == 1 ? '' : 'es'})',
    for (final b in p)
      '  ${b.kind}: ${b.what}, ${b.pen} pen, at ${b.at.dx.toStringAsFixed(1)}, ${b.at.dy.toStringAsFixed(1)} mm',
  ],
].join('\n');

/// Every page's SVG side by side, [gap] mm apart: one file to check a whole job.
String joinSvgPages(List<String> pages, {Size page = const Size(210, 297), double gap = 10}) {
  final w = pages.length * page.width + math.max(0, pages.length - 1) * gap;
  final body = [
    for (final (i, s) in pages.indexed)
      '<g transform="translate(${(i * (page.width + gap)).toStringAsFixed(0)} 0)">'
          '${s.replaceFirst(RegExp(r'^[\s\S]*?<svg[^>]*>'), '').replaceFirst(RegExp(r'</svg>\s*$'), '')}</g>',
  ].join('\n');
  return '<svg xmlns="http://www.w3.org/2000/svg" width="${w.toStringAsFixed(0)}mm" '
      'height="${page.height.toStringAsFixed(0)}mm" viewBox="0 0 ${w.toStringAsFixed(0)} ${page.height.toStringAsFixed(0)}">'
      '\n$body\n</svg>\n';
}

// --- More options for round-2 lists ------------------------------------------------

const kPaperColours3 = <(String, int)>[
  ('Mint', 0xFFE0F2F1),
  ('Peach', 0xFFFFE0B2),
  ('Lavender', 0xFFD1C4E9),
  ('Slate', 0xFF37474F),
  ('Chocolate', 0xFF4E342E),
  ('Teal card', 0xFF004D40),
  ('Red card', 0xFFB71C1C),
  ('Gold card', 0xFFFFD54F),
];

/// Page-number styles added in round 3 (after the four from round 2).
const kPageLabelStyles3 = ['Page 1', 'p. 1', 'i, ii, iii'];

String pageLabel3(int n, int style) => switch (style) {
  0 => 'Page $n',
  1 => 'p. $n',
  _ => roman(n).toLowerCase(),
};
