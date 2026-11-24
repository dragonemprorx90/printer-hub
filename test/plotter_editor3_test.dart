// Round-3 editor tools through the widgets. Fakes only; nothing reaches a plotter.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/plotter_data.dart';
import 'package:printer_hub/plotter_page.dart';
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

PlotApi _api() => PlotApi(
  MockClient((r) async {
    if (r.method == 'GET') return http.Response(jsonEncode(catalogJson), 200);
    final body = jsonDecode(r.body) as Map;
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
        'file': '${body['name']}.gcode',
      }),
      200,
    );
  }),
);

late _Fake _client;

Future<GlobalKey<PlotEditorState>> _editor(WidgetTester t) async {
  t.view.physicalSize = const Size(1400, 5000);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
  _client = _Fake();
  final key = GlobalKey<PlotEditorState>();
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: PlotEditor(key: key, client: _client, worksheet: true, api: _api(), onSent: (_) {}),
      ),
    ),
  );
  await t.pumpAndSettle();
  return key;
}

List _pages(GlobalKey<PlotEditorState> k) => jsonDecode(k.currentState!.designJson())['pages'] as List;

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

Future<void> _clearToasts(WidgetTester t) async {
  t.state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger)).clearSnackBars();
  await t.pumpAndSettle();
}

Future<void> _ctrlShift(WidgetTester t, LogicalKeyboardKey k) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyEvent(k);
  await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await t.pumpAndSettle();
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    resetPlotterState();
  });

  testWidgets('Worksheet maker: questions on this page, answers on the next', (t) async {
    final k = await _editor(t);
    await _tap(t, find.byTooltip('Show design'));
    await _tap(t, find.text('Worksheet maker...'));
    await _tap(t, find.text('10 questions'));
    await _tap(t, find.text('Make it'));
    final pages = _pages(k);
    expect(pages.length, 2);
    expect((pages[0] as List).first['text'], startsWith('Adding'));
    expect(('${(pages[0] as List).last['text']}').split('\n').length, 10);
    expect((pages[1] as List).first['text'], 'Answers: Adding');
    expect(_client.sent, isEmpty);

    // The shortcut opens the same dialog.
    await t.tap(
      find.byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').startsWith('Page 1 preview')),
    );
    await t.pumpAndSettle();
    await _ctrlShift(t, LogicalKeyboardKey.keyW);
    expect(find.text('Make it'), findsOneWidget);
    await _tap(t, find.text('Cancel'));
  });

  testWidgets('Fill a label sheet: one copy per label, never under the lips', (t) async {
    final k = await _editor(t);
    await t.enterText(find.byType(TextField).first, 'Jam');
    await t.pump(const Duration(seconds: 1));
    await _tap(t, find.byTooltip('Align and arrange'));
    await _tap(t, find.text('Fill a label sheet...'));
    await _tap(t, find.text('3 x 7 labels, 63.5 x 38.1 mm'));
    expect(find.textContaining('Filled 21 labels'), findsOneWidget);
    expect((_pages(k).first as List).length, 21);

    // DL slips start at the sheet's left edge, under the lip: nothing is placed there.
    await _clearToasts(t);
    await _tap(t, find.byTooltip('Align and arrange'));
    await _tap(t, find.text('Fill a label sheet...'));
    await _tap(t, find.text('1 x 3 DL slips, 210 x 99 mm'));
    expect(find.textContaining('clear of the tray\'s lips'), findsOneWidget);
    expect((_pages(k).first as List).length, 21);
  });

  testWidgets('Units: the position fields show and take inches', (t) async {
    final k = await _editor(t);
    await t.enterText(find.byType(TextField).first, 'Hi');
    await t.pump(const Duration(seconds: 1));
    await _tap(t, find.byTooltip('Show position and size'));
    await _tap(t, find.widgetWithText(ChoiceChip, 'in'));
    expect(k.currentState!.view.units, 'in');
    final x = find.widgetWithText(TextFormField, 'X (from the left)');
    await t.enterText(x, '1');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(((_pages(k).first as List).first['x'] as num).toDouble(), closeTo(25.4, 0.001));
  });

  testWidgets('Copy a summary, all pages as one SVG, and a new text tool from the menu', (t) async {
    final k = await _editor(t);
    await t.enterText(find.byType(TextField).first, 'sos');
    await t.pump(const Duration(seconds: 1));
    await _tap(t, find.text('Text tools'));
    await _tap(t, find.text('Morse code'));
    expect((_pages(k).first as List).first['text'], '... --- ...');
    await _tap(t, find.byTooltip('Show design'));
    await _tap(t, find.text('Copy a summary'));
    expect(find.text('Summary copied'), findsOneWidget);
    await _clearToasts(t);
    await _tap(t, find.text('All pages as one SVG'));
    expect(find.text('All 1 pages copied as one SVG'), findsOneWidget);
  });

  testWidgets('Every guide (all rounds) draws without an error', (t) async {
    final k = await _editor(t);
    for (final g in kGuides) {
      k.currentState!.setGuide(g);
      await t.pump();
      expect(t.takeException(), isNull, reason: g.name);
    }
  });
}
