// Round 3 audit: one regression test per fixed bug. Fakes only.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/plotter_page.dart';
import 'package:printer_hub/plotter_tools.dart';
import 'package:printer_hub/plotter_widgets.dart';
import 'package:printer_hub/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'plotter_tools_test.dart' show catalogJson;

class _Fake extends MoonrakerClient {
  final sent = <String>[];
  _Fake() : super(host: 'fake.local');
  @override
  Future<void> gcode(String script) async => sent.add(script);
  @override
  Future<void> startPrint(String filename) async => sent.add('START $filename');
}

/// Preview like the service: a turned box grows (its frame and lines get 40% bigger).
PlotApi _api() => PlotApi(
  MockClient((r) async {
    if (r.method == 'GET') return http.Response(jsonEncode(catalogJson), 200);
    final body = jsonDecode(r.body) as Map;
    final p = (body['params'] as Map?) ?? const {};
    final grow = ((body['tf'] as Map?)?['rotate'] ?? 0) == 0 ? 1.0 : 1.4;
    final w = ((p['w'] as num?) ?? 40) * grow, h = ((p['h'] as num?) ?? 10) * grow;
    return http.Response(
      jsonEncode({
        'boxes': [
          {
            'paths': [
              [
                [0, 0],
                [w, h],
              ],
            ],
            'w': w,
            'h': h,
          },
        ],
        'seconds': 20,
        'file': '${body['name']}.gcode',
      }),
      200,
    );
  }),
);

Future<GlobalKey<PlotEditorState>> _editor(WidgetTester t, {bool make = false}) async {
  t.view.physicalSize = const Size(1400, 5000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final key = GlobalKey<PlotEditorState>();
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: PlotEditor(key: key, client: _Fake(), worksheet: true, make: make, api: _api(), onSent: (_) {}),
      ),
    ),
  );
  await t.pumpAndSettle();
  return key;
}

List _page(GlobalKey<PlotEditorState> k) => (jsonDecode(k.currentState!.designJson())['pages'] as List).first;
Rect _rect(Map b, double w, double h) => Rect.fromLTWH((b['x'] as num).toDouble(), (b['y'] as num).toDouble(), w, h);
const _work = Rect.fromLTRB(5, 5, 205, 297);
final _page1 = find.byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').startsWith('Page 1 preview'));

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    resetPlotterState();
  });

  group('unit: what a box covers', () {
    test('coverRect grows to lines drawn past the frame', () {
      final b = PlotBox(pos: const Offset(100, 50))
        ..size = const Size(40, 10)
        ..paths = [
          [const Offset(-3, 0), const Offset(60, 12)],
        ];
      expect(coverRect(b), const Rect.fromLTRB(97, 50, 160, 62));
    });

    test('fitInside keeps the whole box clear of every lip, not just its corner', () {
      final b = PlotBox(pos: const Offset(100, 50))..size = const Size(80, 30);
      expect(fitInside(b, const Offset(190, 50), _work), const Offset(125, 50)); // right lip
      expect(fitInside(b, Offset.zero, _work), const Offset(5, 5)); // left and top
      expect(fitInside(b, const Offset(50, 290), _work), const Offset(50, 267)); // bottom of the sheet
      // Too big for the area: pinned top-left rather than flung off the other side.
      final big = PlotBox(pos: Offset.zero)..size = const Size(300, 30);
      expect(fitInside(big, const Offset(40, 40), _work), const Offset(5, 40));
    });

    test('before a preview: patterns are w x h, pictures width x aspect', () {
      final g = PlotBox(pos: const Offset(10, 10))
        ..gen = 'spiral'
        ..params = {'w': 50, 'h': 20};
      expect(coverRect(g).size, const Size(50, 20));
      final p = PlotBox(isPicture: true, pos: Offset.zero)
        ..width = 100
        ..aspect = 0.5;
      expect(coverRect(p).size, const Size(100, 50));
    });

    test('align right uses what the box covers', () {
      final b = PlotBox(pos: const Offset(20, 20))
        ..size = const Size(40, 10)
        ..paths = [
          [Offset.zero, const Offset(50, 0)],
        ];
      alignBoxes([b], Align2.right, _work);
      expect(coverRect(b).right, 205);
    });

    test('offPage checks the whole box against every edge', () {
      final b = PlotBox(pos: const Offset(170, 20))..size = const Size(40, 10);
      expect(b.offPage, kOffPage);
      b.pos = const Offset(165, 20);
      expect(b.offPage, isNull);
    });
  });

  testWidgets('Bug: in Make a box could be dragged under the RIGHT lip (drag, nudge, snap)', (t) async {
    final k = await _editor(t, make: true);
    await _tap(t, find.text('Spiral'));
    Rect r() => _rect(_page(k).first as Map, 80, 80);

    await t.drag(_page1, const Offset(3000, 0));
    await t.pumpAndSettle();
    expect(r().right, closeTo(205, 0.01));

    await t.tap(_page1);
    await t.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
    await t.pumpAndSettle();
    expect(r().left >= 5 && r().right <= 205.001 && r().bottom <= 297.001, isTrue);

    // Snap to the grid used to round a clamped corner back over an edge.
    await t.sendKeyEvent(LogicalKeyboardKey.keyS);
    await t.drag(_page1, const Offset(3000, 3000));
    await t.pumpAndSettle();
    expect(r().right <= 205.001 && r().bottom <= 297.001, isTrue);
    await t.drag(_page1, const Offset(-3000, -3000));
    await t.pumpAndSettle();
    expect(r().left >= 5 && r().top >= 5, isTrue);
  });

  testWidgets('Bug: tapping far right put the box\'s right side under the lip', (t) async {
    final k = await _editor(t, make: true);
    await _tap(t, find.text('Spiral'));
    final page = t.getRect(_page1);
    await t.tapAt(Offset(page.right - 2, page.top + 40)); // tap empty paper near the right edge
    await t.pumpAndSettle();
    expect(_rect(_page(k).first as Map, 80, 80).right, closeTo(205, 0.01));
  });

  testWidgets('Bug: a transform that grows the box could push it under the right lip', (t) async {
    final k = await _editor(t, make: true);
    await _tap(t, find.text('Spiral'));
    await _tap(t, find.byTooltip('Align and arrange'));
    await _tap(t, find.text('Align to the right edge'));
    expect((_page(k).first['x'] as num) + 80, closeTo(205, 0.01));
    await _tap(t, find.byTooltip('Show transform'));
    await _tap(t, find.text('Turn right')); // the preview comes back 112 mm wide
    final b = _page(k).first as Map;
    expect(b['tf'], {'rotate': 90});
    expect((b['x'] as num) + 112, closeTo(205, 0.01));
    expect(find.textContaining('runs under the paper tray'), findsNothing);
  });

  testWidgets('Bug: repeat in a grid put copies past the edge; now only copies that fit', (t) async {
    final k = await _editor(t);
    await t.enterText(find.byType(TextField).first, 'Label');
    await t.pump(const Duration(seconds: 1));
    await _tap(t, find.byTooltip('Align and arrange'));
    await _tap(t, find.text('Align to the left edge'));
    await _tap(t, find.byTooltip('Align and arrange'));
    await _tap(t, find.text('Repeat in a grid...'));
    Finder chip(String l) => find.descendant(of: find.byType(AlertDialog), matching: find.text(l));
    await _tap(t, chip('5'));
    await _tap(t, chip('1'));
    await _tap(t, chip('10 mm'));
    expect(find.textContaining('Added 3 copies; 1 didn\'t fit'), findsOneWidget);
    expect(_page(k).length, 4);
    for (final b in _page(k)) {
      expect(_rect(b as Map, 40, 10).right, lessThanOrEqualTo(205.001));
    }
  });

  testWidgets('Bug: changing the paper left stale "runs off" flags (and missed new ones)', (t) async {
    await _editor(t, make: true);
    await _tap(t, find.text('Spiral'));
    await _tap(t, find.byTooltip('Show paper and view'));
    await _tap(t, find.byType(DropdownButtonFormField<String>));
    await _tap(t, find.text('A7  74 x 105 mm').last);
    expect(find.textContaining('runs off the A7'), findsWidgets);
    await _tap(t, find.byType(DropdownButtonFormField<String>));
    await _tap(t, find.text('A4 (fills the tray)  210 x 297 mm').last);
    expect(find.textContaining('runs off'), findsNothing);
  });

  testWidgets('Bug: Tab in a text field jumped to another box', (t) async {
    await _editor(t);
    await t.enterText(find.byType(TextField).first, 'One');
    await t.pump(const Duration(seconds: 1));
    await _tap(t, find.byTooltip('Add a text box'));
    expect(find.textContaining(RegExp(r'^TEXT BOX 2 OF 2$', caseSensitive: false)) /* panel titles are sentence case now */, findsOneWidget);
    await t.tap(find.byType(TextField).first);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^TEXT BOX 2 OF 2$', caseSensitive: false)) /* panel titles are sentence case now */, findsOneWidget);
    // With the page focused, Tab still goes to the next box.
    final page = t.getRect(_page1);
    await t.tapAt(page.bottomRight - const Offset(5, 5));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^TEXT BOX 1 OF 2$', caseSensitive: false)) /* panel titles are sentence case now */, findsOneWidget);
  });

  testWidgets('Bug: Centre on the paper ignored a locked box silently; size chips moved locked boxes', (t) async {
    final k = await _editor(t, make: true);
    await _tap(t, find.text('Spiral'));
    await _tap(t, find.byTooltip('Lock in place'));
    final before = _page(k).first['x'];
    await _tap(t, find.byTooltip('Align and arrange'));
    await _tap(t, find.text('Centre on the paper'));
    expect(find.text('This box is locked'), findsOneWidget);
    await _tap(t, find.byTooltip('Show position and size'));
    await _tap(t, find.text('Fill the work area'));
    expect(_page(k).first['x'], before);
    expect((_page(k).first['params'] as Map)['w'], 80);
  });

  testWidgets('Bug: "Send only the picked box" was offered for a hidden box', (t) async {
    await _editor(t);
    await t.enterText(find.byType(TextField).first, 'One');
    await t.pump(const Duration(seconds: 1));
    await _tap(t, find.byTooltip('Add a text box'));
    await t.enterText(find.byType(TextField).first, 'Two');
    await t.pump(const Duration(seconds: 1));
    final btn = find.widgetWithText(TextButton, 'Send only the picked box');
    expect(t.widget<TextButton>(btn).onPressed, isNotNull);
    await _tap(t, find.byTooltip('Hide (don\'t plot)'));
    expect(t.widget<TextButton>(btn).onPressed, isNull);
  });

  testWidgets('Bug: two drags of the same slider were one undo step', (t) async {
    final k = await _editor(t, make: true);
    await _tap(t, find.text('Spiral'));
    double w() => ((_page(k).first['params'] as Map)['w'] as num).toDouble();
    final slider = find.byType(Slider).first; // the pattern's width
    await t.drag(slider, const Offset(-60, 0));
    await t.pumpAndSettle();
    final first = w();
    expect(first, isNot(80));
    await t.drag(slider, const Offset(-120, 0));
    await t.pumpAndSettle();
    expect(w(), isNot(first));
    await _tap(t, find.byTooltip('Undo'));
    expect(w(), first);
    await _tap(t, find.byTooltip('Undo'));
    expect(w(), 80);
  });
}
