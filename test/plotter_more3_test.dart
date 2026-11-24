// Round 3: every new helper and list, checked directly.
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/plotter_data.dart';
import 'package:printer_hub/plotter_more.dart';
import 'package:printer_hub/plotter_more3.dart';
import 'package:printer_hub/plotter_page.dart';
import 'package:printer_hub/plotter_tools.dart';

String _t(String id, String text, [int n = 0]) =>
    kTextTools3.firstWhere((t) => t.id == id).run(text, n, math.Random(3));

bool _ascii(String s) => s.codeUnits.every((c) => c == 10 || (c >= 32 && c < 127));

void main() {
  group('round-3 text tools', () {
    test('48 new tools, unique ids, all reachable from the Text tools menu', () {
      expect(kTextTools3.length, 48);
      final ids = [for (final t in kTextTools) t.id];
      expect(ids.toSet().length, ids.length);
      for (final t in kTextTools3) {
        expect(kTextTools, contains(t));
        expect(_ascii(t.run('Hello there, world.\nSecond line 42', 3, math.Random(1))), isTrue, reason: t.id);
      }
    });

    test('letters and clean-up', () {
      expect(_t('capfirst', 'hello\n  world'), 'Hello\n  World');
      expect(_t('titlesmall', 'the lord of the rings'), 'The Lord of the Rings');
      expect(_t('alternate', 'abcd'), 'aBcD');
      expect(_t('spaced', 'abc'), 'a b c');
      expect(_t('mirror', 'abc\nxy'), 'cba\nyx');
      expect(_t('revwords', 'one two three'), 'three two one');
      expect(_t('nodigits', 'a1b22'), 'ab');
      expect(_t('nopunct', "Hi, it's me!"), "Hi it's me");
      expect(_t('onlyletters', 'a-b 3c'), 'ab c');
      expect(_t('nodouble', 'the the cat sat sat'), 'the cat sat');
      expect(_t('fixspaces', 'a,b .c'), 'a, b. c');
      expect(_t('stop', 'one\ntwo!\n'), 'one.\ntwo!\n');
      expect(_t('nostop', 'one.\ntwo...'), 'one\ntwo');
    });

    test('lists', () {
      expect(_t('roman', 'a\nb\n\nc\nd'), 'i. a\nii. b\n\niii. c\niv. d');
      expect(_t('upperabc', 'a\nb'), 'A. a\nB. b');
      expect(_t('zero', 'a\nb'), '01. a\n02. b');
      expect(_t('arrow', 'a'), '-> a');
      expect(_t('star', 'a'), '* a');
      expect(_t('circle', 'a'), 'o a');
      expect(_t('quote', 'a'), '"a"');
      expect(_t('brackets', 'a'), '(a)');
      expect(_t('commas', 'a\n\nb\nc'), 'a, b, c');
      expect(_t('and', 'a\nb\nc'), 'a, b and c');
      expect(_t('and', 'a'), 'a');
      expect(_t('uncomma', 'a, b;c'), 'a\nb\nc');
      expect(_t('copyline', 'a'), 'a\n______________________');
      expect(_t('count', 'a\nb'), 'a (1/2)\nb (2/2)');
    });

    test('lines', () {
      expect(_t('sortnum', 'item 10\nitem 2\nnone\nitem 1'), 'item 1\nitem 2\nitem 10\nnone');
      expect(_t('sortlast', 'Sara Ali\nOmar Zaid\nMona Badr'), 'Sara Ali\nMona Badr\nOmar Zaid');
      expect(_t('uniqwords', 'The cat and the dog'), 'The\ncat\nand\ndog');
      expect(_t('firstn', '1\n2\n3', 2), '1\n2');
      expect(_t('lastn', '1\n2\n3', 2), '2\n3');
      expect(_t('everyother', '1\n2\n3\n4\n5'), '1\n3\n5');
      expect(_t('breakcommas', 'a, b,c'), 'a,\nb,\nc');
      expect(_t('fill', 'a\nb', 5), 'a\nb\na\nb\na');
    });

    test('puzzles and codes', () {
      expect(_t('vowels', 'Cat'), 'C_t');
      expect(_t('hints', 'big cat'), 'b__ c__');
      expect(_t('cloze', 'one two three four', 2), 'one ____ three ____');
      expect(_t('hideother', 'a bb ccc'), 'a __ ccc');
      final s = _t('scramble', 'planet');
      expect(s, isNot('planet'));
      expect(s.split('')..sort(), 'planet'.split('')..sort());
      expect(_t('acrostic', 'Hi'), 'H ____________\nI ____________');
      expect(_t('rot13', 'Hello'), 'Uryyb');
      expect(_t('rot13', _t('rot13', 'Hello')), 'Hello');
      expect(_t('caesar', 'abz', 1), 'bca');
      expect(_t('caesar', 'abc', -1), 'zab');
      expect(_t('atbash', 'Abz'), 'Zya');
      expect(_t('morse', 'SOS hi'), '... --- ... / .... ..');
      expect(_t('nato', 'Hi a'), 'Hotel India / Alfa');
      expect(_t('numbers', 'Cab ok'), '3-1-2  15-11');
      expect(_t('pig', 'hello apple'), 'ellohay appleway');
      expect(_t('wordsearch', 'cat dog cat ox'), 'CAT\nDOG');
    });
  });

  group('number styles and units', () {
    test('roman, words, ordinals, letters', () {
      expect([1, 4, 9, 14, 40, 90, 400, 1994, 3999].map(roman), [
        'I',
        'IV',
        'IX',
        'XIV',
        'XL',
        'XC',
        'CD',
        'MCMXCIV',
        'MMMCMXCIX',
      ]);
      expect(roman(0), '0');
      expect(numberWords(0), 'zero');
      expect(numberWords(21), 'twenty-one');
      expect(numberWords(305), 'three hundred and five');
      expect(numberWords(2024), 'two thousand and twenty-four');
      expect(numberWords(1500), 'one thousand five hundred');
      expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 101, 111].map(ordinal), [
        '1st', '2nd', '3rd', '4th', '11th', '12th', '13th', '21st', '22nd', '101st', '111th', //
      ]);
      expect([1, 26, 27, 52, 703].map(letters), ['A', 'Z', 'AA', 'AZ', 'AAA']);
      expect(kNumberStyles.length, 5);
      expect(numberRows(1, 3, style: 'roman'), 'I\nII\nIII');
      expect(numberRows(1, 3, style: 'words'), 'one\ntwo\nthree');
      expect(numberRows(1, 2, style: 'ordinal'), '1st\n2nd');
      expect(numberRows(26, 27, style: 'letters'), 'Z\nAA');
      expect(numberRows(1, 2, pad: 3), '001\n002');
    });

    test('units: mm, cm and inches both ways', () {
      expect(kUnits, ['mm', 'cm', 'in']);
      expect(fmtUnit(25.4, 'mm'), '25.4');
      expect(fmtUnit(25.4, 'cm'), '2.54');
      expect(fmtUnit(25.4, 'in'), '1.000');
      expect(parseUnit('2', 'in'), 50.8);
      expect(parseUnit('3,5', 'cm'), 35);
      expect(parseUnit('x', 'mm'), isNull);
    });
  });

  test('label layouts: 32 sheets, every label on the A4 sheet, unique names', () {
    expect(kLabelLayouts.length, 32);
    expect({for (final l in kLabelLayouts) l.name}.length, kLabelLayouts.length);
    for (final l in kLabelLayouts) {
      final o = l.origins();
      expect(o.length, l.cols * l.rows, reason: l.name);
      for (final p in o) {
        expect(p.dx >= -0.01 && p.dy >= -0.01, isTrue, reason: l.name);
        expect(p.dx + l.w <= 210.01 && p.dy + l.h <= 297.01, isTrue, reason: l.name);
      }
    }
  });

  group('worksheet maker', () {
    final words = [for (final l in kWordLists.values) ...l];
    test('every kind makes the asked number of questions, with answers, in plain ASCII', () {
      expect(kWorksheetTypes.length, 30);
      for (final (id, _) in kWorksheetTypes) {
        for (var level = 0; level < 3; level++) {
          final w = makeWorksheet(id, count: 12, level: level, rng: math.Random(level), words: words);
          expect(w.questions.length, 12, reason: '$id $level');
          expect(w.answers.length, 12, reason: '$id $level');
          expect(_ascii(w.questionText) && _ascii(w.answerText), isTrue, reason: id);
        }
      }
      expect(kWorksheetLevels.length, 3);
      expect(kWorksheetCounts, [10, 20, 30, 40]);
    });

    test('the sums are right', () {
      int ev(String e) {
        final m = RegExp(r'^(\d+) ([-+x/]) (\d+)$').firstMatch(e.trim())!;
        final (a, b) = (int.parse(m[1]!), int.parse(m[3]!));
        return switch (m[2]) {
          '+' => a + b,
          '-' => a - b,
          'x' => a * b,
          _ => a ~/ b,
        };
      }

      for (final id in ['add', 'sub', 'mul', 'div', 'addsub', 'all4', 'tables', 'tens', 'hundreds', 'squares']) {
        final w = makeWorksheet(id, count: 40, level: 1, rng: math.Random(7));
        for (final (i, q) in w.questions.indexed) {
          expect(ev(q.replaceAll(' = ____', '')), int.parse(w.answers[i]), reason: '$id: $q');
        }
      }
      final b = makeWorksheet('bonds', count: 10, rng: math.Random(1));
      for (final (i, q) in b.questions.indexed) {
        expect(int.parse(q.split(' ').first) + int.parse(b.answers[i]), 10);
      }
      final r = makeWorksheet('round10', count: 10, level: 1, rng: math.Random(1));
      for (final (i, q) in r.questions.indexed) {
        final x = int.parse(q.split(' ').first);
        expect(int.parse(r.answers[i]), (x / 10).round() * 10);
      }
      expect(
        makeWorksheet('expanded', count: 1, rng: math.Random(1)).answers.single,
        matches(RegExp(r'^\d+( \+ \d+)*$')),
      );
      expect(makeWorksheet('scramble', count: 3, rng: math.Random(1)).questions, isEmpty); // needs words
      expect(makeWorksheet('add', count: 3, rng: math.Random(1)).questionText.split('\n').first, startsWith('1. '));
    });
  });

  test('summary and all pages as one SVG', () {
    final s = designSummary([
      [(kind: 'Text', what: 'Hello', pen: 'blue', at: const Offset(20, 30))],
      [],
    ]);
    expect(s, 'Page 1 (1 box)\n  Text: Hello, blue pen, at 20.0, 30.0 mm\nPage 2 (0 boxes)');
    final b = PlotBox(text: 'x', pos: const Offset(10, 10))
      ..paths = [
        [Offset.zero, const Offset(5, 5)],
      ];
    final one = designSvg([b]);
    final both = joinSvgPages([one, one]);
    expect(both, contains('viewBox="0 0 430 297"'));
    expect(both, contains('translate(220 0)'));
    expect(RegExp('<svg').allMatches(both).length, 1);
  });

  test('more options for round-2 lists', () {
    expect(kPaperColours.length, 16 + 8);
    expect({for (final c in kPaperColours) c.$2}.length, kPaperColours.length);
    expect([for (var s = 4; s < 7; s++) pageLabel(3, 9, s)], ['Page 3', 'p. 3', 'iii']);
    expect(kSizeShares.length, 6 + 4);
    const area = Rect.fromLTRB(5, 5, 205, 297);
    expect(shareSize(kSizeShares.firstWhere((s) => s.$1 == 'Three quarters'), area), const Size(150, 219));
    final params = [
      const CatalogParam('slant', 'Slant', 'number', 0, min: -45, max: 45),
      const CatalogParam('scale', 'Scale', 'number', 1, min: 0.1, max: 4),
      const CatalogParam('passes', 'Passes', 'int', 1, min: 1, max: 6),
      const CatalogParam('repeat_x', 'Across', 'int', 1, min: 1, max: 12),
      const CatalogParam('order', 'Order', 'choice', 'as drawn', choices: ['as drawn', 'nearest', 'reverse']),
    ];
    Map<String, dynamic> q(String label, [Map<String, dynamic> tf = const {}]) =>
        applyQuickTf(tf, kQuickTf.firstWhere((x) => x.label == label), params);
    expect(q('Lean left')['slant'], -10);
    expect(q('Quarter size')['scale'], 0.25);
    expect(q('Thinner lines', {'passes': 1})['passes'], 1); // can't go below the catalog's minimum
    expect(q('3 copies across'), {'repeat_x': 3});
    expect(q('Reverse pen order')['order'], 'reverse');
    expect(kQuickTf.length, 17 + 5);
    expect(editRows('omar ali\nSARA', 'title'), 'Omar Ali\nSara');
    expect(editRows('a', 'upper'), 'A');
    expect(editRows('Room 12', 'nodigits'), 'Room');
    expect(editRows('a\n\nb', 'number'), '1. a\n\n2. b');
    expect(editRows('name\nOmar', 'dropfirst'), 'Omar');
    expect(editRows('name,age\nOmar,9', 'dropfirst'), 'name,age'); // the CSV header stays
    expect(kRowTools.length, 7 + 5);
  });

  test('speed-aware estimate follows the plot options', () {
    final b = PlotBox(text: 'x', pos: Offset.zero)
      ..paths = [
        [Offset.zero, const Offset(100, 0)],
      ];
    final s = PlotStats.of([b]);
    expect(s.secondsAt(null, null), s.seconds);
    expect(s.secondsAt(10, null), (100 / 10 + 0.3).round());
  });

  group('round-3 content', () {
    test('guides: every kind is one the page can draw', () {
      for (final g in kGuides) {
        expect(kGuideKinds, contains(g.kind), reason: g.name);
      }
    });

    test('calendars have the real dates', () {
      final nov = monthGrid(2026, 11).split('\n');
      expect(nov.first, 'Mo  Tu  We  Th  Fr  Sa  Su');
      expect(nov[1].trimRight(), endsWith(' 1')); // 1 November 2026 is a Sunday
      expect(nov.last.trim(), startsWith('30'));
      expect(monthGrid(2028, 2).contains('29'), isTrue); // leap year
      expect(monthGrid(2027, 2).contains('29'), isFalse);
      expect(kTemplates.where((t) => t.name.startsWith('Calendar: ')).length, 36);
    });

    test('merge lists and word lists are plain ASCII', () {
      for (final e in [...kMergeSamples.entries, ...kWordLists3.entries]) {
        expect(e.value, isNotEmpty, reason: e.key);
        expect(_ascii(e.value.join('\n')), isTrue, reason: e.key);
      }
      expect(kWordLists3.length, 30);
    });

    test('practice sheets: one per worksheet kind', () {
      expect(kTemplates.where((t) => t.name.startsWith('Practice sheet: ')).length, kWorksheetTypes.length);
    });
  });
}
