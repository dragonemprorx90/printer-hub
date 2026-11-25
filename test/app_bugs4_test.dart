// Round 4 bug hunt: one regression test per fixed bug (see docs/plotter-features.md,
// "Fixed in round 4"). Fakes only: nothing here can reach a plotter or printer.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:printer_hub/mesh.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/plotter_page.dart';
import 'package:printer_hub/plotter_tools.dart';
import 'package:printer_hub/plotter_widgets.dart';
import 'package:printer_hub/printer_page.dart';
import 'package:printer_hub/relay.dart';
import 'package:printer_hub/settings.dart';
import 'package:printer_hub/slicer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mesh_test.dart' show box;
import 'plotter_tools_test.dart' show catalogJson;

/// A plot service: text previews are 5 mm per letter by 10 mm; [overhang]
/// draws that far left of the frame; previews of [holdText] wait for [hold].
class _Svc {
  final previews = <Map>[];
  final sends = <String>[];
  String? holdText;
  final hold = Completer<void>();
  double overhang = 0;

  http.Client get client => MockClient((r) async {
    if (r.method == 'GET') return http.Response(jsonEncode(catalogJson), 200);
    final body = jsonDecode(r.body) as Map;
    if (r.url.path.endsWith('/send')) {
      sends.add('${body['name']}');
      return http.Response(jsonEncode({'file': '${body['name']}.gcode', 'seconds': 20}), 200);
    }
    previews.add(body);
    if (holdText != null && body['text'] == holdText) await hold.future;
    final p = (body['params'] as Map?) ?? const {};
    final w = body['text'] is String ? (body['text'] as String).length * 5.0 : ((p['w'] as num?) ?? 40).toDouble();
    final h = body['text'] is String ? 10.0 : ((p['h'] as num?) ?? 10).toDouble();
    return http.Response(
      jsonEncode({
        'boxes': [
          {
            'paths': [
              [
                [-overhang, 0],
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
  });
}

class _Fake extends MoonrakerClient {
  _Fake() : super(host: 'fake.local');
  @override
  Future<void> gcode(String script) async => throw StateError('nothing may move: $script');
  @override
  Future<void> startPrint(String filename) async => throw StateError('nothing may start: $filename');
  @override
  Future<(List<String>, List<GcodeFile>)> directory(String path) async => (const <String>[], const <GcodeFile>[]);
}

/// Counts the links it opens and closes; [gate] holds every new link back.
class _Linked extends _Fake {
  int opened = 0;
  final closed = <int>[]; // which links were closed, in order
  int free = 0; // this many links open straight away; later ones wait for [gate]
  Completer<void> gate = Completer<void>();
  final http.Client h;
  _Linked(this.h);
  @override
  Future<(http.Client, void Function())> bridgeClient() async {
    final n = ++opened;
    if (n > free) await gate.future;
    return (h, () => closed.add(n));
  }
}

Future<GlobalKey<PlotEditorState>> _editor(WidgetTester t, _Svc svc, {MoonrakerClient? client}) async {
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
          worksheet: true,
          api: client == null ? PlotApi(svc.client) : null,
          onSent: (_) {},
        ),
      ),
    ),
  );
  await t.pump();
  if (client == null) await t.pumpAndSettle();
  return key;
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.tap(f);
  await t.pumpAndSettle();
}

final _page1 = find.byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').startsWith('Page 1 preview'));
final _field = find.byType(TextField).first;
String _design(List<Map> boxes, {String? merge, String? paper}) => jsonEncode({
  'v': 1,
  'kind': 'page',
  'pages': [boxes],
  'merge': ?merge,
  'paper': ?paper,
});

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    resetPlotterState();
  });

  testWidgets('Bug: Backspace and the arrows while typing deleted or moved the box', (t) async {
    final k = await _editor(t, _Svc());
    await t.enterText(_field, 'One');
    await t.pump(const Duration(seconds: 1));
    await _tap(t, find.byTooltip('Add a text box'));
    await t.enterText(_field, 'Two');
    await t.pump(const Duration(seconds: 1));
    final boxes = k.currentState!.pageBoxes, before = boxes.last.pos;
    for (final key in [
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.backspace,
      LogicalKeyboardKey.delete,
    ]) {
      await t.sendKeyEvent(key);
      await t.pump();
    }
    expect(boxes.length, 2, reason: 'Backspace in the text deleted the whole box');
    expect(boxes.last.pos, before, reason: 'an arrow in the text moved the box');

    // With the page itself focused, the same keys still move the box.
    final r = t.getRect(_page1), px = r.width / 210;
    await t.tapAt(r.topLeft + (before + const Offset(5, 2)) * px);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pumpAndSettle();
    expect(boxes.last.pos, before + const Offset(1, 0));
  });

  testWidgets('Bug: two quick taps on Send uploaded everything twice', (t) async {
    final svc = _Svc()..holdText = 'Slow';
    await _editor(t, svc);
    await t.enterText(_field, 'Slow'); // its preview is still on its way
    final send = find.widgetWithText(FilledButton, 'Send to the plotter');
    await t.ensureVisible(send);
    await t.tap(send);
    await t.pump();
    await t.tap(send, warnIfMissed: false);
    await t.pump();
    svc.hold.complete();
    await t.pumpAndSettle();
    expect(svc.sends, hasLength(1));
  });

  testWidgets('Bug: an old preview arriving late painted over the newer one', (t) async {
    final svc = _Svc()..holdText = 'old';
    final k = await _editor(t, svc);
    await t.enterText(_field, 'old');
    await t.pump(const Duration(milliseconds: 500)); // asked for; held back
    await t.enterText(_field, 'newer one');
    await t.pump(const Duration(milliseconds: 500)); // asked for and back
    final b = k.currentState!.pageBoxes.first;
    expect(b.size.width, 45);
    svc.hold.complete();
    await t.pumpAndSettle();
    expect(b.size.width, 45, reason: 'the late "old" preview replaced the newer one');
    expect(b.busy, isFalse);
  });

  testWidgets('Bug: a pattern text setting kept its old value after undo, Defaults or another box', (t) async {
    const params = [
      CatalogParam('font', 'Font', 'choice', 'a', choices: ['a', 'b', 'c', 'd', 'e', 'f', 'g']),
      CatalogParam('label', 'Label', 'text', 'x'),
    ];
    var values = <String, dynamic>{'font': 'a', 'label': 'first'};
    late StateSetter set;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, s) {
              set = s;
              return CatalogForm(params: params, values: values, onChanged: (_, _) {});
            },
          ),
        ),
      ),
    );
    expect(find.text('first'), findsOneWidget);
    set(() => values = {'font': 'g', 'label': 'second'});
    await t.pump();
    expect(find.text('g'), findsOneWidget);
    expect(find.text('second'), findsOneWidget, reason: 'the text field still showed "first"');
  });

  testWidgets('Bug: after Remove page numbers the text field still held the removed box\'s text', (t) async {
    final k = await _editor(t, _Svc());
    k.currentState!.loadDesign(
      _design([
        {'text': 'Hi', 'x': 20, 'y': 40},
        {'text': 'Page 1 of 1', 'x': 100, 'y': 280, 'label': 'Page number'},
      ]),
    );
    await t.pumpAndSettle();
    await _tap(t, find.byTooltip('Show boxes (2)'));
    await _tap(t, find.text('Page number'));
    expect(t.widget<TextField>(_field).controller!.text, 'Page 1 of 1');
    await _tap(t, find.byTooltip('Show pages (1)'));
    await _tap(t, find.byTooltip('More page tools'));
    await _tap(t, find.text('Remove page numbers'));
    expect(k.currentState!.pageBoxes.single.text, 'Hi');
    expect(t.widget<TextField>(_field).controller!.text, 'Hi', reason: 'typing now would overwrite "Hi"');
  });

  testWidgets('Bug: the long-plot warning ignored mail-merge copies', (t) async {
    final k = await _editor(t, _Svc());
    k.currentState!.loadDesign(
      _design([
        {'text': 'Hi {name}', 'x': 20, 'y': 40},
      ], merge: [for (var i = 0; i < 200; i++) 'N$i'].join('\n')),
    );
    await t.pumpAndSettle(); // 20 s a copy x 200 copies
    expect(find.textContaining('That\'s a long plot'), findsOneWidget);
  });

  testWidgets('Bug: Move to the middle was off by lines drawn past the frame', (t) async {
    final svc = _Svc()..overhang = 3;
    final k = await _editor(t, svc);
    await t.enterText(_field, 'Label');
    await t.pumpAndSettle();
    await _tap(t, find.byTooltip('Show position and size'));
    await _tap(t, find.byTooltip('Move to the middle'));
    final c = coverRect(k.currentState!.pageBoxes.first).center;
    expect(c.dx, closeTo(105, 0.01));
    expect(c.dy, closeTo(151, 0.01));
  });

  testWidgets('Bug: Fill a label sheet moved a locked box', (t) async {
    final k = await _editor(t, _Svc());
    await t.enterText(_field, 'Label');
    await t.pumpAndSettle();
    await _tap(t, find.byTooltip('Lock in place'));
    final before = k.currentState!.pageBoxes.first.pos;
    await _tap(t, find.byTooltip('Align and arrange'));
    await _tap(t, find.text('Fill a label sheet...'));
    expect(find.text('This box is locked'), findsOneWidget);
    expect(k.currentState!.pageBoxes, hasLength(1));
    expect(k.currentState!.pageBoxes.first.pos, before);
  });

  testWidgets('Bug: repeated text copies showed the first box\'s wrapping, never their own', (t) async {
    final svc = _Svc();
    final k = await _editor(t, svc);
    await t.enterText(_field, 'Label');
    await t.pumpAndSettle();
    svc.previews.clear();
    await _tap(t, find.byTooltip('Align and arrange'));
    await _tap(t, find.text('Repeat in a grid...'));
    Finder chip(String l) => find.descendant(of: find.byType(AlertDialog), matching: find.text(l));
    await _tap(t, chip('3'));
    await _tap(t, chip('1'));
    await _tap(t, chip('Off'));
    expect(k.currentState!.pageBoxes, hasLength(3));
    expect(
      {for (final p in svc.previews) p['x_mm']},
      containsAll(<double>[45, 70]),
      reason: 'each copy gets its own preview',
    );
  });

  testWidgets('Bug: autosave kept only the first letters of a long bit of typing', (t) async {
    await _editor(t, _Svc());
    await t.enterText(_field, 'a');
    await t.pump(const Duration(seconds: 1));
    await t.enterText(_field, 'ab');
    await t.pump(const Duration(seconds: 1));
    await t.enterText(_field, 'abc');
    await t.pump(const Duration(seconds: 3));
    await t.pumpAndSettle();
    final saved = (await PlotStore.prefs())['autosave.page'] as String;
    expect(((jsonDecode(saved)['pages'] as List).first as List).first['text'], 'abc');
  });

  testWidgets('Bug: two merge rows with the same name uploaded to the same file name', (t) async {
    final svc = _Svc();
    final k = await _editor(t, svc);
    k.currentState!.loadDesign(
      _design([
        {'text': 'Hi {name}', 'x': 20, 'y': 40},
      ], merge: 'Sam\nSam'),
    );
    await t.pumpAndSettle();
    await _tap(t, find.widgetWithText(FilledButton, 'Send to the plotter'));
    expect(svc.sends, hasLength(2));
    expect(svc.sends.toSet(), hasLength(2), reason: 'the second file overwrote the first');
  });

  testWidgets('Bug: renaming a pen to another pen\'s name left two pens with one name', (t) async {
    await loadPens();
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(onPressed: () => showPenLibrary(c), child: const Text('Pens')),
        ),
      ),
    );
    await _tap(t, find.text('Pens'));
    await _tap(t, find.text('red'));
    await t.enterText(find.widgetWithText(TextField, 'Name'), 'blue');
    await _tap(t, find.text('Save'));
    expect(penBook.value.where((p) => p.name == 'blue'), hasLength(1));
    expect(penBook.value.where((p) => p.name == 'red'), isEmpty);
  });

  testWidgets('Bug: previews made at the same moment each opened (and leaked) a link', (t) async {
    final c = _Linked(_Svc().client);
    final k = await _editor(t, _Svc(), client: c); // the catalog is waiting for its link
    k.currentState!.loadDesign(
      _design([
        {'text': 'One', 'x': 20, 'y': 40},
        {'text': 'Two', 'x': 20, 'y': 60},
        {'text': 'Three', 'x': 20, 'y': 80},
      ]),
    );
    await t.pump(const Duration(milliseconds: 50)); // the previews ask while the link is still opening
    c.gate.complete();
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    expect(c.opened, 1);
    expect(k.currentState!.pageBoxes.every((b) => b.paths.isNotEmpty), isTrue);
    await t.pumpWidget(const SizedBox());
    expect(c.closed, [1], reason: 'every link is closed with the editor');
  });

  test('Bug: a plotter with a Klipper config error turned into a printer page', () {
    final s = MoonrakerClient(host: 'x').status
      ..online = true
      ..plotter =
          false // with a config error Klipper lists no macros
      ..applyDelta({
        'webhooks': {'state': 'error'},
      });
    expect(plotterNow(s, was: true), isTrue);
    s.applyDelta({
      'webhooks': {'state': 'ready'},
    });
    expect(plotterNow(s, was: true), isFalse);
    s
      ..plotter = true
      ..online = false;
    expect(plotterNow(s, was: false), isFalse);
  });

  group('slicer', () {
    SlicerApi api({required Future<http.Response> Function() mesh, String? presets}) => SlicerApi(
      MockClient(
        (r) async => r.url.path == '/slicer/presets'
            ? http.Response(
                presets ??
                    jsonEncode({
                      'printers': [
                        {
                          'id': 'k2plus',
                          'name': 'Creality K2 Plus',
                          'tools': 1,
                          'process': '0.20mm Standard',
                          'bed': [350, 350, 350],
                          'processes': ['0.20mm Standard'],
                          'filaments': ['Generic PLA'],
                        },
                      ],
                    }),
                200,
              )
            : mesh(),
      ),
    );

    Future<void> until(WidgetTester t, bool Function() ok) async {
      for (var i = 0; i < 40 && !ok(); i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await t.pump();
      }
    }

    testWidgets('Bug: the model could be dragged or laid flat while auto-orient ran, then snapped back', (t) async {
      t.view.physicalSize = const Size(1400, 1300);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final orient = Completer<http.Response>();
      final model = toStl(box(20, 20, 40));
      await t.pumpWidget(
        MaterialApp(
          home: SliceEditor(
            client: MoonrakerClient(host: '127.0.0.1', port: 1),
            name: 'cube.stl',
            model: model,
            api: api(mesh: () => orient.future),
          ),
        ),
      );
      await until(t, () => find.byType(MeshView).evaluate().isNotEmpty);
      final view = t.widget<MeshView>(find.byType(MeshView));
      expect(view.onMove, isNull);
      expect(view.onFace, isNull);
      orient.complete(http.Response.bytes(model, 200));
      await until(t, () => t.widget<MeshView>(find.byType(MeshView)).onMove != null);
      expect(t.widget<MeshView>(find.byType(MeshView)).onMove, isNotNull);
    });

    testWidgets('Bug: slicer errors showed their raw exception names', (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: SliceEditor(
            client: MoonrakerClient(host: '127.0.0.1', port: 1),
            name: 'cube.stl',
            model: Uint8List(0),
            api: SlicerApi(MockClient((_) async => throw TimeoutException('The slicer took too long'))),
          ),
        ),
      );
      await until(t, () => find.textContaining('took too long').evaluate().isNotEmpty);
      expect(find.text('The slicer took too long'), findsOneWidget);
      expect(find.textContaining('TimeoutException'), findsNothing);
    });

    testWidgets('Bug: closing the slicer while it reconnected left the new link open', (t) async {
      final c = _Linked(
        MockClient((r) async {
          if (r.url.path == '/slicer/presets') {
            return http.Response(
              '{"printers":[{"id":"k2plus","name":"K2","tools":1,"process":"p","bed":[350,350,350],'
              '"processes":["p"],"filaments":["PLA"]}]}',
              200,
            );
          }
          throw RelayError('The link dropped');
        }),
      )..free = 1; // the reconnect waits at the gate
      await t.pumpWidget(
        MaterialApp(
          home: SliceEditor(client: c, name: 'part.3mf', model: Uint8List(8)),
        ),
      );
      await until(t, () => c.opened == 2);
      expect(c.opened, 2);
      await t.pumpWidget(const SizedBox()); // closed while reconnecting
      c.gate.complete();
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
      expect(c.closed, [1, 2], reason: 'the link made after closing must be closed too (and each only once)');
    });
  });

  group('every plotter tab lays out at phone and desktop sizes', () {
    for (final (name, size, ratio, platform) in [
      ('phone', const Size(390, 844), 3.0, TargetPlatform.android),
      ('desktop', const Size(1440, 900), 1.0, TargetPlatform.macOS),
    ]) {
      testWidgets(name, (t) async {
        debugDefaultTargetPlatformOverride = platform;
        t.view.physicalSize = size * ratio;
        t.view.devicePixelRatio = ratio;
        addTearDown(t.view.reset);
        final c = _Linked(_Svc().client)..gate.complete();
        c.status
          ..online = true
          ..plotter = true
          ..applyDelta({
            'webhooks': {'state': 'ready'},
            'print_stats': {'state': 'standby'},
            'toolhead': {
              'homed_axes': 'xyz',
              'position': [10, 20, 5, 0],
            },
          });
        await t.pumpWidget(
          MaterialApp(
            home: PlotterPage(
              printer: const Printer(name: 'Neptune Plotter', host: 'fake.local'),
              client: c,
            ),
          ),
        );
        await t.pumpAndSettle();
        for (final tab in ['Write', 'On a page', 'Draw', 'Make', 'Plot']) {
          await t.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(tab)));
          await t.pumpAndSettle();
          if (tab == 'Make') await _tap(t, find.text('Spiral').first);
          // Open every folded panel on this tab.
          for (var i = 0; i < 20; i++) {
            final shut = find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith('Show '));
            final onStage = shut.hitTestable();
            if (onStage.evaluate().isEmpty) break;
            await _tap(t, onStage.first);
          }
          expect(t.takeException(), isNull, reason: '$name: $tab');
        }
        debugDefaultTargetPlatformOverride = null;
      });
    }
  });
}
