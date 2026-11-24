import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/plotter_data.dart';
import 'package:printer_hub/plotter_more.dart';
import 'package:printer_hub/plotter_page.dart';
import 'package:printer_hub/plotter_tools.dart';

String _tool(String id, String text, [int n = 0]) =>
    kTextTools.firstWhere((t) => t.id == id).run(text, n, math.Random(1));

void main() {
  group('text tools', () {
    test('ids are unique and every tool keeps plain text plain', () {
      expect({for (final t in kTextTools) t.id}.length, kTextTools.length);
      expect(kTextTools.length, 31 + 48); // round 2 + round 3
      for (final t in kTextTools) {
        expect(undrawable(t.run('Hello world.\nsecond line', 3, math.Random(1))), isEmpty, reason: t.id);
      }
    });

    test('letters', () {
      expect(_tool('upper', 'Abc'), 'ABC');
      expect(_tool('lower', 'AbC'), 'abc');
      expect(_tool('title', "the cat's HAT"), "The Cat's Hat");
      expect(_tool('sentence', 'HELLO THERE. how are you? i am fine'), 'Hello there. How are you? I am fine');
      expect(_tool('swap', 'aB'), 'Ab');
    });

    test('spaces and lines', () {
      expect(_tool('trim', '  a  \n b '), 'a\nb');
      expect(_tool('squash', 'a   b'), 'a b');
      expect(_tool('noblank', 'a\n\n \nb'), 'a\nb');
      expect(_tool('oneblank', 'a\n\n\n\nb'), 'a\n\nb');
      expect(_tool('double', 'a\nb'), 'a\n\nb');
      expect(_tool('indent', 'a\n\nb', 2), '  a\n\n  b');
      expect(_tool('unindent', '  a\n\tb'), 'a\nb');
      expect(_tool('sortaz', 'pear\nApple\nfig'), 'Apple\nfig\npear');
      expect(_tool('sortza', 'pear\nApple\nfig'), 'pear\nfig\nApple');
      expect(_tool('sortlen', 'ccc\na\nbb'), 'a\nbb\nccc');
      expect(_tool('reverse', '1\n2\n3'), '3\n2\n1');
      expect(_tool('shuffle', '1\n2\n3\n4').split('\n')..sort(), ['1', '2', '3', '4']);
      expect(_tool('dedupe', 'a\nb\na\n\n\nb'), 'a\nb\n\n');
      expect(_tool('repeat', 'a\nb', 2), 'a\na\nb\nb');
      expect(_tool('join', 'a\n b \n\nc'), 'a b c');
      expect(_tool('sentences', 'One. Two! Three?'), 'One.\nTwo!\nThree?');
      expect(_tool('words', 'a b\nc'), 'a\nb\nc');
      expect(_tool('wrap', 'the quick brown fox', 9), 'the quick\nbrown fox');
    });

    test('lists', () {
      expect(_tool('num1', 'a\n\nb'), '1. a\n\n2. b');
      expect(_tool('num2', 'a\nb'), '1) a\n2) b');
      expect(_tool('abc', 'a\nb'), 'a) a\nb) b');
      expect(_tool('bullet', '1. a'), '- a');
      expect(_tool('check', 'milk'), '[ ] milk');
      expect(_tool('unlist', '1. a\n- b\n[ ] c\nb) d'), 'a\nb\nc\nd');
      expect(_tool('blanks', 'Name\n\nAge'), 'Name ____________\n\nAge ____________');
    });

    test('ASCII clean-up turns what the fonts can\'t draw into plain letters', () {
      const fancy = '“Café” – naïve × 2… Été';
      expect(undrawable(fancy), isNotEmpty);
      expect(toAscii(fancy), '"Cafe" - naive x 2... Ete');
      expect(undrawable(toAscii(fancy)), isEmpty);
      expect(toAscii('你好 ok'), ' ok'); // nothing to map to: dropped
    });

    test('counts, and find and replace', () {
      expect(textCounts(''), (0, 0, 0));
      expect(textCounts('one two\nthree'), (13, 3, 2));
      expect(findReplace('Cat cat catalog', 'cat', 'dog'), ('dog dog dogalog', 3));
      expect(findReplace('Cat cat catalog', 'cat', 'dog', matchCase: true), ('Cat dog dogalog', 2));
      expect(findReplace('Cat cat catalog', 'cat', 'dog', words: true), ('dog dog catalog', 2));
      expect(findReplace('a.b', '.', '!'), ('a!b', 1)); // not a pattern
      expect(findReplace('abc', '', 'x'), ('abc', 0));
    });
  });

  group('positions', () {
    const area = Rect.fromLTRB(5, 5, 205, 297);
    const size = Size(40, 20);
    test('nine anchors inside the work area', () {
      expect(kAnchors.length, 9);
      expect(anchorPos(0, area, size), const Offset(5, 5));
      expect(anchorPos(4, area, size), const Offset(85, 141));
      expect(anchorPos(8, area, size), const Offset(165, 277));
      // Too big to fit: pinned to the top-left.
      expect(anchorPos(8, area, const Size(300, 400)), const Offset(5, 5));
    });

    test('keep inside, and sizes as a share of the area', () {
      expect(keepInside(const Rect.fromLTWH(190, -3, 40, 20), area), const Offset(165, 5));
      expect(shareSize(kSizeShares.first, area), const Size(200, 292));
      expect(shareSize(kSizeShares[3], area), const Size(100, 146));
      expect(shareSize(kSizeShares.firstWhere((s) => s.$1 == 'Biggest square'), area), const Size(200, 200));
    });
  });

  group('quick transforms', () {
    final params = [
      const CatalogParam('rotate', 'Rotate', 'number', 0, min: -360, max: 360),
      const CatalogParam('mirror', 'Mirror', 'choice', 'none', choices: ['none', 'left-right', 'up-down', 'both']),
      const CatalogParam('scale', 'Scale', 'number', 1, min: 0.1, max: 4),
      const CatalogParam('repeat_x', 'Across', 'int', 1, min: 1, max: 12),
      const CatalogParam('repeat_y', 'Down', 'int', 1, min: 1, max: 12),
      const CatalogParam('frame', 'Frame', 'bool', false),
    ];
    Map<String, dynamic> q(Map<String, dynamic> tf, String label) =>
        applyQuickTf(tf, kQuickTf.firstWhere((x) => x.label == label), params);

    test('turns, mirrors and sizes go through the catalog\'s limits', () {
      expect(q({}, 'Turn right')['rotate'], 90);
      expect(q({'rotate': 90}, 'Turn right')['rotate'], -180);
      expect(q({}, 'Turn left')['rotate'], -90);
      expect(q({}, 'Mirror left-right')['mirror'], 'left-right');
      expect(q({'mirror': 'left-right'}, 'Mirror up-down')['mirror'], 'both');
      expect(q({'mirror': 'both'}, 'Mirror left-right')['mirror'], 'up-down');
      expect(q({'scale': 3}, 'Double size')['scale'], 4); // clamped
      expect(q({}, 'Frame on or off')['frame'], true);
      expect(q({}, '2 x 2 copies'), {'repeat_x': 2, 'repeat_y': 2});
      // A transform this service doesn't offer changes nothing.
      expect(q({'a': 1}, 'Sketchy'), {'a': 1});
    });
  });

  group('merge rows and pages', () {
    test('row tools keep a CSV header first', () {
      expect(editRows('b\na\nb', 'sort'), 'a\nb\nb');
      expect(editRows('name,age\nb,2\na,1', 'sort'), 'name,age\na,1\nb,2');
      expect(editRows('a\nb\na', 'dedupe'), 'a\nb');
      expect(editRows('a\n\nb', 'blank'), 'a\nb');
      expect(editRows('a\nb', 'reverse'), 'b\na');
      expect(editRows(' a \nb', 'trim'), 'a\nb');
      expect(editRows('1\n2\n3', 'shuffle', math.Random(2)).split('\n')..sort(), ['1', '2', '3']);
      expect(editRows('b\na', 'sortza'), 'b\na');
    });

    test('numbered rows', () {
      expect(numberRows(1, 3), '1\n2\n3');
      expect(numberRows(8, 10, pad: 3), '008\n009\n010');
      expect(numberRows(3, 1), '3\n2\n1');
      expect(numberRows(1, 5000).split('\n').length, 1000);
      expect(parseMergeRows(numberRows(1, 3)).map((r) => r['name']), ['1', '2', '3']);
    });

    test('page labels and merge samples', () {
      expect([for (var s = 0; s < 4; s++) pageLabel(2, 5, s)], ['Page 2 of 5', '2', '- 2 -', '2 / 5']);
      expect(kPageLabelStyles.length, 4 + 3);
      for (final e in kMergeSamples.entries) {
        expect(e.value, isNotEmpty, reason: e.key);
        expect(undrawable(e.value.join('\n')), isEmpty, reason: e.key);
      }
    });
  });

  test('history: tab names and CSV', () {
    expect(kindName('{"kind":"make"}'), 'Make');
    expect(kindName('{"kind": "write"}'), 'Write');
    expect(kindName('{"kind":"page"}'), 'On a page');
    expect(kindName('{}'), 'On a page');
    final csv = historyCsv([
      PlotRecord('a, "b"', DateTime(2026, 1, 2, 3, 4), ['x.gcode', 'y.gcode'], 90, '{"kind":"draw"}'),
    ]);
    expect(csv.split('\n'), [
      'name,when,tab,files,seconds',
      '"a, ""b""",2026-01-02T03:04:00.000,Draw,x.gcode y.gcode,90',
    ]);
  });

  test('stats: longest stroke and pen-up share', () {
    final b = PlotBox(text: 'x', pos: Offset.zero)
      ..paths = [
        [const Offset(0, 0), const Offset(30, 0)],
        [const Offset(30, 40), const Offset(30, 50)],
      ];
    final s = PlotStats.of([b]);
    expect(s.longest, 30);
    expect(s.upShare, 50); // 40 mm up (30,0 to 30,40) against 40 mm down
  });

  test('paper colours are distinct and opaque', () {
    expect({for (final c in kPaperColours) c.$2}.length, kPaperColours.length);
    expect(kPaperColours.every((c) => c.$2 >> 24 == 0xFF), isTrue);
  });
}
