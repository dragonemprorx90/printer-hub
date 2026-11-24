import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/plotter_data.dart';
import 'package:printer_hub/plotter_page.dart';
import 'package:printer_hub/plotter_tools.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A catalog shaped like the contract's GET /plot/catalog.
final catalogJson = {
  'generators': [
    {
      'id': 'spiral',
      'name': 'Spiral',
      'category': 'Geometry',
      'description': 'An Archimedean spiral',
      'params': [
        {'key': 'w', 'label': 'Width', 'type': 'number', 'default': 80, 'min': 10, 'max': 200, 'step': 1},
        {'key': 'h', 'label': 'Height', 'type': 'number', 'default': 80, 'min': 10, 'max': 280, 'step': 1},
        {'key': 'turns', 'label': 'Turns', 'type': 'int', 'default': 8, 'min': 1, 'max': 50},
        {
          'key': 'style',
          'label': 'Style',
          'type': 'choice',
          'default': 'round',
          'choices': ['round', 'square'],
        },
        {'key': 'seed', 'label': 'Seed', 'type': 'int', 'default': 1},
      ],
      'presets': [
        {
          'name': 'Tight',
          'params': {'turns': 30},
        },
      ],
    },
    {'id': 'maze', 'name': 'Maze', 'category': 'Puzzles', 'params': []},
    {'name': 'no id is skipped'},
  ],
  'transforms': [
    {'key': 'rotate', 'label': 'Rotate', 'type': 'number', 'default': 0, 'min': -180, 'max': 180},
    {'key': 'mirror', 'label': 'Mirror', 'type': 'bool', 'default': false},
  ],
  'text_options': [
    {
      'key': 'align',
      'label': 'Align',
      'type': 'choice',
      'default': 'left',
      'choices': ['left', 'centre', 'right'],
    },
  ],
  'plot_options': [
    {'key': 'speed', 'label': 'Speed', 'type': 'int', 'default': 100, 'min': 25, 'max': 200},
    {'key': 'trace_frame', 'label': 'Trace the frame first', 'type': 'bool', 'default': false},
  ],
};

PlotBox _boxWith(List<List<Offset>> paths, {Offset pos = Offset.zero, String colour = 'blue'}) =>
    PlotBox(text: 'x', pos: pos, colour: colour)..paths = paths;

void main() {
  group('catalog', () {
    final c = PlotCatalog.fromJson(catalogJson);

    test('parses generators, skipping ones without an id', () {
      expect(c.generators.map((g) => g.id), ['spiral', 'maze']);
      expect(c.categories, ['Geometry', 'Puzzles']);
      expect(c.byId('spiral')!.presets.single.params, {'turns': 30});
      expect(c.byId('nope'), isNull);
      expect(c.transforms.length, 2);
      expect(c.textOptions.single.choices, ['left', 'centre', 'right']);
      expect(c.plotOptions.map((p) => p.key), ['speed', 'trace_frame']);
      expect(PlotCatalog.fromJson({}).isEmpty, isTrue);
    });

    test('params clean values: clamp, round ints, valid choices, bools', () {
      final g = c.byId('spiral')!;
      final turns = g.params.firstWhere((p) => p.key == 'turns');
      expect(turns.clean(7.6), 8);
      expect(turns.clean(999), 50);
      expect(turns.clean('abc'), 8);
      final style = g.params.firstWhere((p) => p.key == 'style');
      expect(style.clean('square'), 'square');
      expect(style.clean('zigzag'), 'round');
      expect(c.transforms[1].clean(null), false);
      expect(g.defaults(), {'w': 80.0, 'h': 80.0, 'turns': 8, 'style': 'round', 'seed': 1});
    });

    test('search matches name, category and description', () {
      final g = c.byId('spiral')!;
      expect(g.matches('archim'), isTrue);
      expect(g.matches('geo'), isTrue);
      expect(g.matches('maze'), isFalse);
      expect(g.matches(''), isTrue);
    });
  });

  group('boxes', () {
    test('a generator box sends gen, params, position and transforms', () {
      final b = PlotBox(pos: const Offset(20, 30))
        ..gen = 'spiral'
        ..params = {'w': 80, 'h': 60}
        ..tf = {'rotate': 45};
      expect(b.hasContent, isTrue);
      expect(b.toJson(), {
        'gen': 'spiral',
        'params': {'w': 80, 'h': 60},
        'x_mm': 20,
        'y_mm': 30,
        'tf': {'rotate': 45},
      });
      expect(boxRect(b), const Rect.fromLTWH(20, 30, 80, 60));
    });

    test('a text box sends options and a wrap width only when set', () {
      final b = PlotBox(text: 'Hi', seed: 3);
      expect(b.toJson().containsKey('opts'), isFalse);
      expect(b.toJson().containsKey('width'), isFalse);
      b
        ..opts = {'align': 'centre'}
        ..wrap = 90;
      expect(b.toJson()['opts'], {'align': 'centre'});
      expect(b.toJson()['width'], 90);
    });

    test('store round trip keeps everything, and copies get a new seed', () {
      final b = PlotBox(text: 'Hello', style: 'neat', em: 9, colour: 'red', seed: 42, pos: const Offset(11, 12))
        ..locked = true
        ..hidden = true
        ..label = 'Title'
        ..wrap = 100
        ..tf = {'rotate': 90}
        ..opts = {'align': 'right'};
      final r = PlotBox.fromStore(b.toStore());
      expect(r.toStore(), b.toStore());
      expect(b.copy().seed, isNot(42));
      expect(b.copy(sameSeed: true).seed, 42);

      final p = PlotBox(isPicture: true)
        ..picture = 'AAAA'
        ..mode = 'shade';
      final light = p.toStore(images: false);
      expect(light.containsKey('image'), isFalse);
      expect(PlotBox.fromStore(light).picture, 'AAAA'); // through the image cache
    });
  });

  group('layout', () {
    test('align moves unlocked boxes to the area edges and centre', () {
      const area = Rect.fromLTRB(5, 5, 205, 297);
      final b = PlotBox(pos: const Offset(50, 50))..size = const Size(40, 20);
      alignBoxes([b], Align2.left, area);
      expect(b.pos, const Offset(5, 50));
      alignBoxes([b], Align2.right, area);
      expect(b.pos, const Offset(165, 50));
      alignBoxes([b], Align2.hcentre, area);
      expect(b.pos.dx, 85);
      alignBoxes([b], Align2.bottom, area);
      expect(b.pos.dy, 277);
      final locked = PlotBox(pos: const Offset(50, 50))..locked = true;
      alignBoxes([locked], Align2.top, area);
      expect(locked.pos, const Offset(50, 50));
    });

    test('distribute gives equal gaps between the first and last', () {
      final bs = [
        for (final y in [10.0, 15.0, 100.0]) PlotBox(pos: Offset(20, y))..size = const Size(10, 10),
      ];
      distribute(bs, vertical: true);
      expect(bs.map((b) => b.pos.dy), [10, 55, 100]);
    });

    test('snap, grid copies, paper fit and work area', () {
      expect(snap(const Offset(12.4, 17.6), 5), const Offset(10, 20));
      expect(snap(const Offset(12.4, 17.6), 0), const Offset(12.4, 17.6));
      expect(gridPositions(const Offset(10, 10), const Size(20, 10), 2, 2, gap: 5), const [
        Offset(10, 10),
        Offset(35, 10),
        Offset(10, 25),
        Offset(35, 25),
      ]);
      final a5 = kPapers.firstWhere((p) => p.name == 'A5');
      expect(paperFits(a5), isTrue);
      expect(paperFits(a5, landscape: true), isTrue); // 210 x 148 fits A4 portrait
      expect(paperFits(kPapers.firstWhere((p) => p.name == '#10 envelope'), landscape: true), isFalse);
      expect(workArea(paperRect(a5)), const Rect.fromLTRB(5, 5, 148, 210));
    });
  });

  test('stats count strokes, ink, pen moves and time', () {
    final s = PlotStats.of([
      _boxWith([
        [const Offset(0, 0), const Offset(30, 40)], // 50 mm of ink
        [const Offset(30, 40), const Offset(30, 50)], // 10 mm, no move
      ], pos: const Offset(30, 40)), // starts 50 mm from the origin
    ]);
    expect(s.strokes, 2);
    expect(s.down, 60);
    expect(s.travel, 50);
    expect(s.perColour, {'blue': 60});
    expect(s.seconds, (60 / 50 + 50 / 100 + 2 * 0.3).round());
    expect(s.bounds, const Rect.fromLTRB(30, 40, 60, 90));
    expect(
      PlotStats.of([
        _boxWith([
          [const Offset(0, 0), const Offset(1, 1)],
        ])..hidden = true,
      ]).strokes,
      0,
    );
  });

  test('SVG export: one group per pen, lines in mm', () {
    final svg = designSvg(
      [
        _boxWith(
          [
            [const Offset(0, 0), const Offset(10, 5)],
          ],
          pos: const Offset(10, 10),
          colour: 'red',
        ),
      ],
      colours: {'red': 0xFFD32F2F},
    );
    expect(svg, contains('viewBox="0 0 210 297"'));
    expect(svg, contains('<g id="red"'));
    expect(svg, contains('stroke="#d32f2f"'));
    expect(svg, contains('<polyline points="10,10 20,15"/>'));
  });

  test('mail merge: fields, rows from names or CSV, and filling', () {
    expect(mergeFields(['Dear {name},', 'From {Sender} on {date} to {name}']), ['name', 'sender', 'date']);
    expect(parseMergeRows('Omar\n\n Sara \n'), [
      {'name': 'Omar'},
      {'name': 'Sara'},
    ]);
    expect(parseMergeRows('Name,Class\n"Smith, Ann",7B\nBob,8C'), [
      {'name': 'Smith, Ann', 'class': '7B'},
      {'name': 'Bob', 'class': '8C'},
    ]);
    expect(parseMergeRows(''), isEmpty);
    final now = DateTime(2026, 11, 24);
    expect(
      applyMerge('Dear {name}, {date} {missing}', {'name': 'Omar'}, now: now),
      'Dear Omar, 24 November 2026 {missing}',
    );
    expect(slug('Happy Birthday, Omar!'), 'Happy_Birthday_Omar');
    expect(slug('!!!'), 'plot');
  });

  test('undo and redo walk the snapshots', () {
    final u = UndoStack(limit: 3);
    expect(u.canUndo, isFalse);
    u.push('a');
    u.push('b');
    expect(u.undo('c'), 'b');
    expect(u.undo('b'), 'a');
    expect(u.undo('a'), isNull);
    expect(u.redo('a'), 'b');
    u.push('x'); // a new change drops the redo steps
    expect(u.canRedo, isFalse);
    for (final s in ['1', '2', '3', '4']) {
      u.push(s);
    }
    expect(u.undo('5'), '4');
    expect(u.undo('4'), '3');
    expect(u.undo('3'), '2');
    expect(u.undo('2'), isNull); // capped at 3
  });

  test('date formats', () {
    final t = DateTime(2026, 3, 5, 14, 7);
    expect(formatDate(t, 'd MMMM yyyy'), '5 March 2026');
    expect(formatDate(t, 'dd/MM/yyyy'), '05/03/2026');
    expect(formatDate(t, 'EEEE, MMMM d'), 'Thursday, March 5');
    expect(formatDate(t, 'h:mm a'), '2:07 pm');
    expect(formatDate(t, 'Week w'), 'Week 10');
    for (final f in kDateFormats) {
      expect(formatDate(t, f), isNot(contains(RegExp(r'\b(MMMM|yyyy|EEEE|dd|HH)\b'))), reason: f);
    }
  });

  group('content', () {
    bool ascii(String s) => s.codeUnits.every((c) => c == 10 || (c >= 32 && c < 127));

    test('is ASCII (the plot fonts are), with unique names', () {
      for (final t in kTemplates) {
        for (final b in t.boxes) {
          expect(ascii(b.text), isTrue, reason: t.name);
          expect(plotStyles.containsKey(b.style), isTrue, reason: '${t.name}: ${b.style}');
        }
      }
      for (final s in kSnippets) {
        expect(ascii(s.text), isTrue, reason: s.text);
      }
      expect({for (final t in kTemplates) t.name}.length, kTemplates.length);
      expect({for (final p in kPapers) p.name}.length, kPapers.length);
      expect({for (final p in kPenPresets) p.name}.length, kPenPresets.length);
      expect({for (final g in kGuides) g.name}.length, kGuides.length);
      expect({for (final s in kSnippets) '${s.group}/${s.text}'}.length, kSnippets.length);
    });

    test('templates start inside the tray, papers fit it', () {
      for (final t in kTemplates) {
        for (final b in t.boxes) {
          expect(
            b.x >= kLips.left && b.y >= kLips.top && b.x < kPage.width && b.y < kPage.height,
            isTrue,
            reason: t.name,
          );
        }
      }
      for (final p in kPapers) {
        expect(paperFits(p) || paperFits(p, landscape: true), isTrue, reason: p.name);
      }
    });

    test('sizes of the lists counted in docs/plotter-features.md', () {
      // Update the doc when these change.
      expect(
        [kTemplates.length, kSnippets.length, kPenPresets.length, kPapers.length, kGuides.length, kDateFormats.length],
        [875, 1076, 178, 133, 141, 47],
      );
      // Round 2 alone: 302 templates, 348 phrases, 53 pens, 42 papers, 49 guides, 15 formats, 40 merge lists.
      expect(kMergeSamples.length, 40 + 32);
      // Round 3 alone: 293 templates, 418 phrases, 46 pens, 37 papers, 52 guides, 12 formats, 32 merge lists.
    });
  });

  test('store: designs, history (capped), pens, favourites and recent', () async {
    SharedPreferences.setMockInitialValues({});
    await PlotStore.saveDesign('card', '{"pages":[]}');
    expect(await PlotStore.designs(), {'card': '{"pages":[]}'});
    await PlotStore.deleteDesign('card');
    expect(await PlotStore.designs(), isEmpty);

    for (var i = 0; i < PlotStore.historyLimit + 5; i++) {
      await PlotStore.addHistory(PlotRecord('job$i', DateTime(2026, 1, 1), ['f$i.gcode'], 60, '{}'));
    }
    final h = await PlotStore.history();
    expect(h.length, PlotStore.historyLimit);
    expect(h.first.name, 'job${PlotStore.historyLimit + 4}');

    expect((await PlotStore.pens()).map((p) => p.name), plotColours.keys);
    await PlotStore.setPens([UserPen.of(kPenPresets.first)]);
    expect((await PlotStore.pens()).single.tip, kPenPresets.first.tip);

    await PlotStore.used('a');
    await PlotStore.used('b');
    await PlotStore.used('a');
    expect(await PlotStore.recent(), ['a', 'b']);
    await PlotStore.setFavourites(['spiral']);
    expect(await PlotStore.favourites(), ['spiral']);
  });
}
