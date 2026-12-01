// Round-2 editor tools, driven through the widgets. Fakes only: nothing here
// can reach a plotter, and every send is checked to be upload-only.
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
  @override
  Future<(List<String>, List<GcodeFile>)> directory(String path) async => (const <String>[], <GcodeFile>[]);
}

PlotApi _api(List<(String, Map)> calls) => PlotApi(
  MockClient((r) async {
    if (r.method == 'GET') return http.Response(jsonEncode(catalogJson), 200);
    final body = jsonDecode(r.body) as Map;
    calls.add((r.url.path, body));
    if (r.url.path.endsWith('/preview')) {
      final p = (body['params'] as Map?) ?? const {};
      final w = (p['w'] as num?) ?? 40, h = (p['h'] as num?) ?? 10;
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
        }),
        200,
      );
    }
    return http.Response(jsonEncode({'file': '${body['name']}.gcode', 'seconds': 20}), 200);
  }),
);

List<Map> _sends(List<(String, Map)> calls) => [
  for (final c in calls)
    if (c.$1.endsWith('/send')) c.$2,
];

Future<GlobalKey<PlotEditorState>> _editor(
  WidgetTester t, {
  bool worksheet = true,
  bool make = false,
  List<(String, Map)>? calls,
  _Fake? client,
}) async {
  t.view.physicalSize = const Size(1400, 5000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final key = GlobalKey<PlotEditorState>();
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: PlotEditor(
          key: key,
          client: client ?? _Fake(),
          worksheet: worksheet,
          make: make,
          api: _api(calls ?? []),
          onSent: (_) {},
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return key;
}

List _page(GlobalKey<PlotEditorState> k, [int i = 0]) => (jsonDecode(k.currentState!.designJson())['pages'] as List)[i];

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

  testWidgets('Text tools, find and replace, and the can\'t-draw warning', (t) async {
    final k = await _editor(t);
    await t.enterText(find.byType(TextField).first, 'hello world');
    await t.pump(const Duration(seconds: 1));
    expect(find.text('11 letters · 2 words · 1 line'), findsOneWidget);

    await _tap(t, find.text('Text tools'));
    await _tap(t, find.text('UPPER CASE'));
    expect(_page(k).single['text'], 'HELLO WORLD');

    await _tap(t, find.text('Find'));
    await t.enterText(find.widgetWithText(TextField, 'Find'), 'WORLD');
    await t.enterText(find.widgetWithText(TextField, 'Replace with'), 'THERE');
    await _tap(t, find.text('Replace'));
    expect(_page(k).single['text'], 'HELLO THERE');

    await t.tap(find.byTooltip('Undo'));
    await t.pumpAndSettle();
    expect(_page(k).single['text'], 'HELLO WORLD');

    await t.enterText(find.byType(TextField).first, 'Café');
    await t.pump(const Duration(seconds: 1));
    expect(find.textContaining('can\'t draw é'), findsOneWidget);
    await _tap(t, find.text('Text tools'));
    await _tap(t, find.text('Make it drawable (plain letters only)'));
    expect(_page(k).single['text'], 'Cafe');
    expect(find.textContaining('can\'t draw'), findsNothing);
  });

  testWidgets('Letter shortcuts work on the page but never while typing', (t) async {
    final k = await _editor(t);
    await t.tap(find.byType(TextField).first);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.keyB);
    await t.pump();
    expect(k.currentState!.view.numbers, isFalse);

    await t.tap(find.bySemanticsLabel(RegExp('Page 1 preview')));
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.keyB);
    await t.sendKeyEvent(LogicalKeyboardKey.keyP);
    await t.pump();
    expect(k.currentState!.view.numbers, isTrue);
    expect(k.currentState!.view.starts, isTrue);
  });

  testWidgets('Position: nine spots, Alt+digit, mirror and back onto the paper', (t) async {
    final k = await _editor(t);
    await t.enterText(find.byType(TextField).first, 'Hi');
    await t.pump(const Duration(seconds: 1));
    Offset at() => Offset((_page(k).single['x'] as num).toDouble(), (_page(k).single['y'] as num).toDouble());

    await _tap(t, find.byTooltip('Show position and size'));
    await _tap(t, find.byTooltip('Move to the bottom right'));
    expect(at(), const Offset(165, 287)); // 40 x 10 box in the 5..205 x 5..297 work area

    await _tap(t, find.text('Mirror place across'));
    expect(at(), const Offset(5, 287));

    await t.tap(find.bySemanticsLabel(RegExp('Page 1 preview')));
    await t.pumpAndSettle();
    await t.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.digit5);
    await t.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await t.pumpAndSettle();
    expect(at(), const Offset(85, 146));
  });

  testWidgets('Mail merge: numbered rows, a copy-by-copy look, and Check first sends nothing', (t) async {
    final calls = <(String, Map)>[];
    final c = _Fake();
    await _editor(t, worksheet: false, calls: calls, client: c);
    await t.enterText(find.byType(TextField).first, 'Ticket {name}');
    await t.pump(const Duration(seconds: 1));
    await _tap(t, find.byTooltip('Show mail merge'));
    await _tap(t, find.text('Number rows...'));
    await _tap(t, find.text('1'));
    await _tap(t, find.text('10'));
    await _tap(t, find.text('1, 2, 3'));
    expect(find.text('Copy 1 of 10: Ticket 01'), findsOneWidget);
    await _tap(t, find.byTooltip('Next copy'));
    expect(find.text('Copy 2 of 10: Ticket 02'), findsOneWidget);

    await _tap(t, find.text('Tidy rows'));
    await _tap(t, find.text('Sort Z to A'));
    expect(find.text('Copy 1 of 10: Ticket 10'), findsOneWidget);

    await _tap(t, find.text('Check first (lists the files, sends nothing)'));
    expect(find.text('10 files would be uploaded'), findsOneWidget);
    expect(find.textContaining('Ticket_'), findsWidgets);
    await _tap(t, find.text('Close'));
    expect(_sends(calls), isEmpty);
    expect(c.sent, isEmpty);
  });

  testWidgets('Pages: page numbers on every page; each page and pen is its own upload', (t) async {
    final calls = <(String, Map)>[];
    final k = await _editor(t, calls: calls);
    await t.enterText(find.byType(TextField).first, 'Page one');
    await t.pump(const Duration(seconds: 1));
    await _tap(t, find.byTooltip('Show pages (1)'));
    await _tap(t, find.byTooltip('New page'));
    await t.enterText(find.byType(TextField).first, 'Page two');
    await t.pump(const Duration(seconds: 1));

    await _tap(t, find.byTooltip('More page tools'));
    await _tap(t, find.text('Add page numbers...'));
    await _tap(t, find.text('Bottom right'));
    await _tap(t, find.text('Page 1 of 3'));
    expect(_page(k, 0).last['text'], 'Page 1 of 2');
    expect(_page(k, 1).last['text'], 'Page 2 of 2');

    await _tap(t, find.byTooltip('First page'));
    expect(find.textContaining(RegExp(r'^TEXT BOX 1 OF 2$', caseSensitive: false)) /* panel titles are sentence case now */, findsOneWidget);

    await _tap(t, find.text('Send to the plotter (2 pens)'));
    final sends = _sends(calls);
    expect(sends.length, 4);
    expect(sends.every((s) => s['start'] == false), isTrue);

    await _tap(t, find.byTooltip('More page tools'));
    await _tap(t, find.text('Remove page numbers'));
    expect(_page(k, 0).length, 1);
  });

  testWidgets('Make: quick transforms, my presets, copy settings and variations', (t) async {
    final k = await _editor(t, make: true);
    await _tap(t, find.text('Spiral'));
    Map box([int page = 0]) => _page(k, page).first as Map;

    await _tap(t, find.byTooltip('Show transform'));
    await _tap(t, find.text('Turn right'));
    expect(box()['tf'], {'rotate': 90});

    await _tap(t, find.text('Save as my preset'));
    await t.enterText(find.byType(TextField).last, 'Mine');
    await _tap(t, find.text('Save'));
    await _tap(t, find.text('Tight'));
    expect(box()['params']['turns'], 30);
    await _tap(t, find.widgetWithText(InputChip, 'Mine'));
    expect(box()['params']['turns'], 8);

    await _tap(t, find.text('Copy settings'));
    expect(find.text('Paste settings'), findsOneWidget);

    await _tap(t, find.text('Variations...'));
    await _tap(t, find.text('4'));
    final page2 = _page(k, 1);
    expect(page2.length, 4);
    expect({for (final b in page2) (b as Map)['params']['seed']}.length, greaterThan(1));

    await _tap(t, find.text('About this pattern'));
    expect(find.textContaining('id "spiral"'), findsOneWidget);
    await _tap(t, find.text('Close'));
  });

  testWidgets('Make browser: counts on the chips and a random pattern', (t) async {
    final k = await _editor(t, make: true);
    expect(find.text('All 2'), findsOneWidget);
    await _tap(t, find.text('Random pattern'));
    expect(_page(k).length, 1);
  });

  testWidgets('History: filter by tab and copy as CSV', (t) async {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    await PlotStore.addHistory(PlotRecord('made', DateTime(2026, 1, 1), ['a.gcode'], 60, '{"kind":"make"}'));
    await PlotStore.addHistory(PlotRecord('wrote', DateTime(2026, 1, 2), ['b.gcode'], 30, '{"kind":"write"}'));
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [PlotHistoryPanel(onOpen: (_) {})]),
        ),
      ),
    );
    await t.pumpAndSettle();
    await _tap(t, find.byTooltip('Show history'));
    expect(find.text('made'), findsOneWidget);
    expect(find.text('wrote'), findsOneWidget);
    await _tap(t, find.widgetWithText(ChoiceChip, 'Make'));
    expect(find.text('wrote'), findsNothing);
    await _tap(t, find.text('Copy as CSV'));
    expect(find.text('Copied 1 row as CSV'), findsOneWidget);
  });
}
