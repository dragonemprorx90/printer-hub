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

/// A plotter that never connects; it records anything that would reach it.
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

/// The plot service, faked: preview draws one line the size of the box,
/// send echoes the file name. [catalog] null answers 404 (an older service).
PlotApi _api(List<(String, Map)> calls, {Map? catalog = const {}}) => PlotApi(
  MockClient((r) async {
    if (r.method == 'GET') {
      if (catalog == null) return http.Response('{"error": "Not found"}', 404);
      return http.Response(jsonEncode(catalog.isEmpty ? catalogJson : catalog), 200);
    }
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
          'fits': true,
        }),
        200,
      );
    }
    return http.Response(jsonEncode({'file': '${body['name']}.gcode', 'seconds': 20}), 200);
  }),
);

Future<void> _wide(WidgetTester t) async {
  t.view.physicalSize = const Size(1400, 4000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

List<Map> _sends(List<(String, Map)> calls) => [
  for (final c in calls)
    if (c.$1.endsWith('/send')) c.$2,
];

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    resetPlotterState();
  });

  testWidgets('Make: the catalog drives the list, form, presets and plot options; send never starts', (t) async {
    await _wide(t);
    final calls = <(String, Map)>[];
    final c = _Fake();
    List<PlotStep>? steps;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlotEditor(client: c, worksheet: true, make: true, api: _api(calls), onSent: (s) => steps = s),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Spiral'), findsOneWidget);
    expect(find.text('Maze'), findsOneWidget);

    await t.enterText(find.widgetWithText(TextField, 'Search patterns'), 'maze');
    await t.pump();
    expect(find.text('Spiral'), findsNothing);
    await t.enterText(find.widgetWithText(TextField, 'Search patterns'), '');
    await t.pump();

    await t.tap(find.text('Spiral'));
    await t.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^PATTERN 1 OF 1$', caseSensitive: false)) /* panel titles are sentence case now */, findsOneWidget);
    expect(find.text('Turns'), findsOneWidget); // the form, from the catalog
    expect(find.text('Another one'), findsOneWidget); // it has a seed
    await t.tap(find.text('Tight'));
    await t.pumpAndSettle();

    await t.tap(find.byTooltip('Show plot options'));
    await t.pumpAndSettle();
    await t.tap(find.text('Trace the frame first'));
    await t.pumpAndSettle();

    await t.tap(find.text('Send to the plotter'));
    await t.pumpAndSettle();
    final send = _sends(calls).single;
    expect(send['start'], false);
    final box = (send['boxes'] as List).single as Map;
    expect(box['gen'], 'spiral');
    expect((box['params'] as Map)['turns'], 30);
    expect(send['plot'], {'trace_frame': true});
    expect(steps!.single.file, startsWith('Spiral_'));
    expect(c.sent, isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('An older service without a catalog: Make says so, and the other tabs still work', (t) async {
    await _wide(t);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlotEditor(client: _Fake(), worksheet: true, make: true, api: _api([], catalog: null), onSent: (_) {}),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('doesn\'t offer patterns yet'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^TRANSFORM$', caseSensitive: false)), findsNothing);
    expect(find.textContaining(RegExp(r'^PLOT OPTIONS$', caseSensitive: false)), findsNothing);
    await t.tap(find.text('Text'));
    await t.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^TEXT BOX 1 OF 1$', caseSensitive: false)) /* panel titles are sentence case now */, findsOneWidget);
  });

  testWidgets('Duplicate, undo and redo; keyboard nudge; nothing reaches the plotter', (t) async {
    await _wide(t);
    final key = GlobalKey<PlotEditorState>();
    final c = _Fake();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlotEditor(key: key, client: c, worksheet: true, api: _api([]), onSent: (_) {}),
        ),
      ),
    );
    await t.enterText(find.byType(TextField).first, 'Hello');
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byTooltip('Duplicate'));
    await t.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^TEXT BOX 2 OF 2$', caseSensitive: false)) /* panel titles are sentence case now */, findsOneWidget);
    await t.tap(find.byTooltip('Undo'));
    await t.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^TEXT BOX 1 OF 1$', caseSensitive: false)) /* panel titles are sentence case now */, findsOneWidget);
    await t.tap(find.byTooltip('Redo'));
    await t.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^TEXT BOX 2 OF 2$', caseSensitive: false)) /* panel titles are sentence case now */, findsOneWidget);

    double x() => ((jsonDecode(key.currentState!.designJson())['pages'][0] as List).last as Map)['x'] as double;
    await t.tap(find.bySemanticsLabel(RegExp('Page 1 preview')));
    await t.pumpAndSettle();
    final before = x();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(x(), closeTo(before + 1, 1e-9));
    expect(c.sent, isEmpty);
    expect(t.takeException(), isNull);
  });

  testWidgets('Mail merge: one copy per name, each with its own text', (t) async {
    await _wide(t);
    final calls = <(String, Map)>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlotEditor(client: _Fake(), worksheet: false, api: _api(calls), onSent: (_) {}),
        ),
      ),
    );
    await t.enterText(find.byType(TextField).first, 'Dear {name}');
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byTooltip('Show mail merge'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Omar\nSara\nYousef'), 'Omar\nSara');
    await t.pump();
    expect(find.textContaining('2 copies: Omar, Sara'), findsOneWidget);
    await t.tap(find.text('Send to the plotter'));
    await t.pumpAndSettle();
    final sends = _sends(calls);
    expect(sends.map((s) => ((s['boxes'] as List).single as Map)['text']), ['Dear Omar', 'Dear Sara']);
    expect(sends.every((s) => s['start'] == false), isTrue);
    expect('${sends.first['name']}', contains('Omar'));
  });

  testWidgets('Pages: each page is its own file', (t) async {
    await _wide(t);
    final calls = <(String, Map)>[];
    List<PlotStep>? steps;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlotEditor(client: _Fake(), worksheet: true, api: _api(calls), onSent: (s) => steps = s),
        ),
      ),
    );
    await t.enterText(find.byType(TextField).first, 'Page one');
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.byTooltip('Show pages (1)'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('New page'));
    await t.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^PAGES \(2\)$', caseSensitive: false)) /* panel titles are sentence case now */, findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'Page two');
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('Send to the plotter'));
    await t.pumpAndSettle();
    expect(steps!.map((s) => s.file).toList(), [contains('_p1_'), contains('_p2_')]);
    expect(_sends(calls).map((s) => ((s['boxes'] as List).single as Map)['text']), ['Page one', 'Page two']);
  });

  testWidgets('Templates fill the page; designs save and open', (t) async {
    await _wide(t);
    final key = GlobalKey<PlotEditorState>();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlotEditor(key: key, client: _Fake(), worksheet: true, api: _api([]), onSent: (_) {}),
        ),
      ),
    );
    await t.tap(find.byTooltip('Show design'));
    await t.pumpAndSettle();
    await t.tap(find.text('Templates'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Search'), 'birthday card for');
    await t.pumpAndSettle();
    await t.tap(find.text('Birthday card for a child'));
    await t.pumpAndSettle();
    final pages = jsonDecode(key.currentState!.designJson())['pages'] as List;
    expect((pages.single as List).map((b) => (b as Map)['text']), ['Happy Birthday!', contains('whole year older')]);

    await PlotStore.saveDesign('kid card', key.currentState!.designJson());
    key.currentState!.loadDesign('not json');
    await t.pumpAndSettle();
    expect(find.text('That isn\'t a plotter design'), findsOneWidget);
    key.currentState!.loadDesign((await PlotStore.designs())['kid card']!);
    await t.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^TEXT BOX 1 OF 2$', caseSensitive: false)) /* panel titles are sentence case now */, findsOneWidget);
  });

  testWidgets('History reopens a design in its tab; the Make tab is there', (t) async {
    await PlotStore.addHistory(
      PlotRecord(
        'note_1200',
        DateTime.now(),
        ['note_1200_blue.gcode'],
        90,
        jsonEncode({
          'v': 1,
          'kind': 'write',
          'pages': [
            [
              {'text': 'From history', 'x': 20, 'y': 30},
            ],
          ],
        }),
      ),
    );
    final c = _Fake();
    c.status
      ..online = true
      ..plotter = true
      ..applyDelta({
        'webhooks': {'state': 'ready'},
        'print_stats': {'state': 'standby'},
        'toolhead': {
          'homed_axes': '',
          'position': [0, 0, 0, 0],
        },
      });
    await _wide(t);
    await t.pumpWidget(
      MaterialApp(
        home: PlotterPage(
          printer: const Printer(name: 'Neptune Plotter', host: 'fake.local'),
          client: c,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Make'), findsOneWidget);
    await t.tap(find.byTooltip('Show history'));
    await t.pumpAndSettle();
    expect(find.text('note_1200'), findsOneWidget);
    await t.tap(find.text('note_1200'));
    await t.pumpAndSettle();
    expect(find.text('From history'), findsOneWidget);
    expect(c.sent, isEmpty);
  });

  test('pen colours come from the library, then the basic six', () {
    penBook.value = [UserPen('Micron 05', 0xFF111111)];
    expect(penColor('Micron 05'), const Color(0xFF111111));
    expect(penColor('red'), plotColours['red']);
    expect(penColor('unknown'), const Color(0xFF808080));
  });
}
