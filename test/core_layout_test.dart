// Core screens lay out without overflow or exceptions at phone and desktop
// widths, with data, with nothing, and with long names. No printer needed.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/console_page.dart';
import 'package:printer_hub/control_page.dart';
import 'package:printer_hub/files_page.dart';
import 'package:printer_hub/history_page.dart';
import 'package:printer_hub/u1_panels.dart';
import 'package:printer_hub/charts.dart';
import 'package:printer_hub/core_help_page.dart';
import 'package:printer_hub/wall_page.dart';
import 'package:printer_hub/main.dart' show PrinterListPage, noPrintersFound, pickPrinterColor;
import 'package:printer_hub/ui.dart' show Reveal, keyboardShortcuts;
import 'package:printer_hub/printer_page.dart';
import 'dart:convert';
import 'package:printer_hub/core_config_view.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/settings.dart';
import 'package:printer_hub/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _long = 'a_really_long_file_name_that_goes_on_and_on_for_a_phone_screen_v2_final_FINAL.gcode';

/// Files, history and macros without a printer.
class _Fake extends MoonrakerClient {
  final bool empty;
  _Fake({this.empty = false}) : super(host: 'fake.local') {
    if (!empty) macros = ['PRINT_START', 'LOAD_FILAMENT', 'UNLOAD_FILAMENT', '_HELPER', 'A_VERY_LONG_MACRO_NAME_FOR_TESTING_WRAPS'];
  }

  @override
  Future<(List<String>, List<GcodeFile>)> directory(String path) async => empty
      ? (const <String>[], const <GcodeFile>[])
      : (['folder_with_a_long_name_too'], [
          for (var i = 0; i < 12; i++) GcodeFile(i == 0 ? _long : 'part_$i.gcode', 1000 * i + 10, DateTime.now().subtract(Duration(hours: i * 7))),
        ]);

  @override
  Future<List<GcodeFile>> listFiles() async => (await directory('')).$2;

  @override
  Future<List<GcodeFile>> listConfigFiles() async =>
      [GcodeFile('printer-20240101_120000.cfg', 900, DateTime(2024)), GcodeFile('printer.cfg', 1200, DateTime(2025)), GcodeFile('macros/mine.cfg', 300, DateTime(2025))];

  @override
  Future<String> readConfigFile(String path) async => path == 'printer.cfg'
      ? '# my printer\n[include macros/mine.cfg]\n[printer]\nkinematics: corexy\nmax_velocity: 300\n\n[extruder]\nmin_extrude_temp: 180\n'
      : path == 'macros/mine.cfg'
          ? '[gcode_macro HELLO]\ngcode:\n  M117 hi\n'
          : '# my printer\n[printer]\nkinematics: cartesian\nmax_velocity: 300\n';

  @override
  Future<String> logTail(String name, {int bytes = 24000}) async =>
      'Start printer at Mon\nold line\nStart printer at Tue\nStats 1\nMCU error: Lost communication with MCU \'mcu\'\nStats 2';

  @override
  Future<({List<(String, String, String)> warnings, bool savePending, String? mcuVersion})> configStatus() async =>
      (warnings: [('printer', 'max_velocity', 'Option max_velocity is deprecated (test)')], savePending: true, mcuVersion: 'v1');

  @override
  Future<List<PrintJob>> allHistory() async => empty
      ? const []
      : [
          for (var i = 0; i < 20; i++)
            PrintJob(i == 0 ? _long : 'part_$i.gcode', const ['completed', 'error', 'cancelled', 'interrupted'][i % 4],
                DateTime.now().subtract(Duration(days: i)), 3600.0 + i * 60, 5000.0 + i * 100, true,
                material: i.isEven ? 'PLA' : 'PETG', id: '$i'),
        ];

  @override
  Future<HistoryTotals> historyTotals() async => HistoryTotals(empty ? 0 : 20, 72000, 100000, 7200);

  @override
  Future<(List<QueuedJob>, String)> queue() async => (const <QueuedJob>[], 'paused');

  @override
  Future<List<String>> snapshotFiles() async => const [];
}

/// Every call fails, like a printer that went away mid-session.
class _Broken extends _Fake {
  @override
  Future<(List<String>, List<GcodeFile>)> directory(String path) async => throw Exception('Connection refused');
  @override
  Future<List<GcodeFile>> listFiles() async => throw Exception('Connection refused');
  @override
  Future<List<PrintJob>> allHistory() async => throw Exception('Connection refused');
  @override
  Future<HistoryTotals> historyTotals() async => throw Exception('Connection refused');
  @override
  Future<(List<QueuedJob>, String)> queue() async => throw Exception('Connection refused');
}

Future<void> _show(WidgetTester t, double width, Widget page, {double text = 1}) async {
  t.view.physicalSize = Size(width * 2, 800 * 2);
  t.view.devicePixelRatio = 2;
  await t.pumpWidget(MaterialApp(
      home: MediaQuery.withClampedTextScaling(
          minScaleFactor: text, maxScaleFactor: text, child: Scaffold(body: page))));
  await t.pump(const Duration(milliseconds: 500));
  await t.pump(const Duration(seconds: 1));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
  });

  for (final width in const [320.0, 360.0, 1280.0]) {
    for (final empty in const [false, true]) {
      final what = '${width.round()} px${empty ? ', empty' : ''}';

      testWidgets('console lays out at $what', (t) async {
        addTearDown(t.view.reset);
        await _show(t, width, ConsoleTab(client: _Fake(empty: empty)));
        expect(t.takeException(), isNull);
        await t.enterText(find.byType(TextField).last, 'M500');
        await t.pump();
        expect(find.textContaining('Not a Klipper command'), findsOneWidget);
        expect(t.takeException(), isNull);
      });

      testWidgets('control lays out at $what', (t) async {
        addTearDown(t.view.reset);
        await _show(t, width, ControlTab(client: _Fake(empty: empty), printer: const Printer(name: 'K2', host: 'fake.local')));
        expect(t.takeException(), isNull);
      });

      testWidgets('files lay out at $what', (t) async {
        addTearDown(t.view.reset);
        await _show(t, width, FilesTab(client: _Fake(empty: empty), printer: const Printer(name: 'K2', host: 'fake.local')));
        expect(t.takeException(), isNull);
        expect(find.text(empty ? 'No files here' : 'part_1.gcode'), findsOneWidget);
        await t.enterText(find.byType(TextField).first, empty ? 'x' : 'part_1');
        await t.pump(const Duration(seconds: 1));
        expect(t.takeException(), isNull);
      });

      testWidgets('history lays out at $what', (t) async {
        addTearDown(t.view.reset);
        // Any layout overflow fails the test.
        final errors = <FlutterErrorDetails>[];
        final old = FlutterError.onError;
        FlutterError.onError = errors.add;
        await _show(t, width, HistoryTab(client: _Fake(empty: empty)));
        FlutterError.onError = old;
        expect([for (final e in errors) e.exceptionAsString()], isEmpty);
        if (empty) {
          // Below the stats and charts: scroll down to it.
          await t.dragUntilVisible(find.textContaining('No prints yet'), find.byType(ListView).first, const Offset(0, -300));
          expect(find.textContaining('No prints yet'), findsOneWidget);
        }
      });
    }

    testWidgets('settings lay out at ${width.round()} px', (t) async {
      addTearDown(t.view.reset);
      t.view.physicalSize = Size(width * 2, 800 * 2);
      t.view.devicePixelRatio = 2;
      await t.pumpWidget(MaterialApp(home: SettingsPage(printers: const [], onImport: (_) {})));
      await t.pump(const Duration(seconds: 1));
      for (var i = 0; i < 12; i++) {
        await t.drag(find.byType(ListView).first, const Offset(0, -600));
        await t.pump(const Duration(milliseconds: 200));
        expect(t.takeException(), isNull, reason: 'scroll $i');
      }
    });
  }

  // Large system text (accessibility) on a phone.
  for (final (name, page) in [
    ('console', () => ConsoleTab(client: _Fake())),
    ('control', () => ControlTab(client: _Fake(), printer: const Printer(name: 'K2', host: 'fake.local'))),
    ('files', () => FilesTab(client: _Fake(), printer: const Printer(name: 'K2', host: 'fake.local'))),
    ('history', () => HistoryTab(client: _Fake())),
  ]) {
    testWidgets('$name lays out with 1.5x text at 360 px', (t) async {
      addTearDown(t.view.reset);
      final errors = <FlutterErrorDetails>[];
      final old = FlutterError.onError;
      FlutterError.onError = errors.add;
      await _show(t, 360, page(), text: 1.5);
      FlutterError.onError = old;
      expect([for (final e in errors) e.toString().split('\n').take(12).join('\n')], isEmpty);
    });
  }

  // The printer page (every tab) and the home screen with printers that
  // can't be reached.
  for (final width in const [320.0, 360.0, 1280.0]) {
    testWidgets('printer page tabs lay out offline at ${width.round()} px', (t) async {
      addTearDown(t.view.reset);
      const p = Printer(name: 'A printer with a long name for phones', host: '127.0.0.1', port: 3);
      final errors = <FlutterErrorDetails>[];
      final old = FlutterError.onError;
      FlutterError.onError = errors.add;
      for (var tab = 0; tab < 5; tab++) {
        await _show(t, width, const PrinterPage(printer: p, tab: 0));
        await t.pumpWidget(const SizedBox());
        t.view.physicalSize = Size(width * 2, 800 * 2);
        await t.pumpWidget(MaterialApp(home: PrinterPage(printer: p, tab: tab)));
        await t.pump(const Duration(seconds: 1));
      }
      FlutterError.onError = old;
      await t.pumpWidget(const SizedBox());
      dropClient(p);
      await t.pump(const Duration(minutes: 2));
      expect([for (final e in errors) e.toString().split('\n').take(12).join('\n')], isEmpty);
    });

    testWidgets('home screen lays out offline at ${width.round()} px', (t) async {
      addTearDown(t.view.reset);
      const ps = [
        Printer(name: 'K2 Plus in the garage', host: '127.0.0.1', port: 5),
        Printer(name: 'U1', host: '127.0.0.1', port: 6),
      ];
      SharedPreferences.setMockInitialValues({
        'printers': [for (final p in ps) jsonEncode(p.toJson())],
        'seenVersion': '99.0.0',
        'orcaLink': false, // no local Orca server (its idle timer outlives the test)
      });
      await settings.load();
      final errors = <FlutterErrorDetails>[];
      final old = FlutterError.onError;
      FlutterError.onError = errors.add;
      await _show(t, width, const PrinterListPage());
      FlutterError.onError = old;
      await t.pumpWidget(const SizedBox());
      for (final p in ps) {
        dropClient(p);
      }
      await t.pump(const Duration(minutes: 2));
      expect([for (final e in errors) e.toString().split('\n').take(12).join('\n')], isEmpty);
    });
  }

  // Error states: a clear message and Retry, no exception, no endless spinner.
  testWidgets('files and history show the error and Retry when the printer fails', (t) async {
    addTearDown(t.view.reset);
    await _show(t, 360, FilesTab(client: _Broken(), printer: const Printer(name: 'K2', host: 'fake.local')));
    expect(t.takeException(), isNull);
    expect(find.textContaining('Connection refused'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    // Searching needs the full list, which fails too: an error, not a spinner.
    await t.enterText(find.byType(TextField).first, 'cube');
    await t.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await _show(t, 360, HistoryTab(client: _Broken()));
    expect(t.takeException(), isNull);
    expect(find.textContaining('Connection refused'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  // Accessibility: every tappable thing has a label screen readers can read.
  for (final (name, page) in [
    ('console', () => ConsoleTab(client: _Fake())),
    ('control', () => ControlTab(client: _Fake(), printer: const Printer(name: 'K2', host: 'fake.local'))),
    ('files', () => FilesTab(client: _Fake(), printer: const Printer(name: 'K2', host: 'fake.local'))),
    ('history', () => HistoryTab(client: _Fake())),
  ]) {
    testWidgets('$name: tappable controls are labelled', (t) async {
      addTearDown(t.view.reset);
      final handle = t.ensureSemantics();
      final errors = <FlutterErrorDetails>[];
      final old = FlutterError.onError;
      FlutterError.onError = errors.add;
      await _show(t, 360, page());
      FlutterError.onError = old;
      expect([for (final e in errors) e.exceptionAsString()], isEmpty);
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(t, meetsGuideline(androidTapTargetGuideline)); // 48 px
      handle.dispose();
    });
  }

  testWidgets('printer page tabs and home screen: labelled controls, 48 px targets', (t) async {
    addTearDown(t.view.reset);
    final handle = t.ensureSemantics();
    const p = Printer(name: 'K2', host: '127.0.0.1', port: 7);
    SharedPreferences.setMockInitialValues({
      'printers': [jsonEncode(p.toJson())],
      'seenVersion': '99.0.0',
      'orcaLink': false, // no local Orca server (its idle timer outlives the test)
    });
    await settings.load();
    final errors = <FlutterErrorDetails>[];
    final old = FlutterError.onError;
    FlutterError.onError = errors.add;
    final problems = <String>[];
    for (var tab = -1; tab < 5; tab++) {
      await _show(t, 360, tab < 0 ? const PrinterListPage() : PrinterPage(printer: p, tab: tab));
      for (final g in [labeledTapTargetGuideline, androidTapTargetGuideline]) {
        final r = await g.evaluate(t);
        if (!r.passed) problems.add('${tab < 0 ? 'home' : 'tab $tab'}: ${r.reason}');
      }
    }
    FlutterError.onError = old;
    await t.pumpWidget(const SizedBox());
    dropClient(p);
    await t.pump(const Duration(minutes: 2));
    handle.dispose();
    expect([for (final e in errors) e.exceptionAsString()], isEmpty);
    expect(problems, isEmpty);
  });

  testWidgets('settings, help and the wall with 1.5x text at 320 px', (t) async {
    addTearDown(t.view.reset);
    const p = Printer(name: 'A printer with a long name', host: '127.0.0.1', port: 8);
    final errors = <FlutterErrorDetails>[];
    final old = FlutterError.onError;
    FlutterError.onError = errors.add;
    await _show(t, 320, SettingsPage(printers: const [], onImport: (_) {}), text: 1.5);
    for (var i = 0; i < 14; i++) {
      await t.drag(find.byType(ListView).first, const Offset(0, -500));
      await t.pump(const Duration(milliseconds: 100));
    }
    await _show(t, 320, const HelpPage(), text: 1.5);
    await _show(t, 320, const WallPage(printers: [p]), text: 1.5);
    FlutterError.onError = old;
    await t.pumpWidget(const SizedBox());
    dropClient(p);
    await t.pump(const Duration(minutes: 2));
    expect([
      for (final e in errors)
        [e.exceptionAsString().split('\n').first, ...e.toString().split('\n').where((l) => l.contains('lib/') || l.contains('creator'))].join(' | ')
    ], isEmpty);
  });

  testWidgets('config viewer: printer.cfg first, read-only text, header explains', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: ConfigFilesPage(client: _Fake())));
    await t.pumpAndSettle();
    final tiles = t.widgetList<ListTile>(find.byType(ListTile)).map((l) => (l.title as Text).data).toList();
    expect(tiles.first, 'printer.cfg');
    expect(tiles.last, 'printer-20240101_120000.cfg');
    await t.tap(find.text('printer.cfg'));
    await t.pumpAndSettle();
    expect(find.text('kinematics: corexy'), findsOneWidget);
    expect(find.byType(EditableText), findsOneWidget); // only the search box
    await t.tap(find.text('[extruder]'));
    await t.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('history: tapping a month bar shows only that month', (t) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: HistoryTab(client: _Fake()))));
    await t.pumpAndSettle();
    // The weekly filament chart comes first, then prints per month.
    final bars = find.descendant(of: find.byType(BarChart).at(1), matching: find.byType(GestureDetector));
    await t.tap(bars.last); // this month
    await t.pumpAndSettle();
    expect(find.byType(InputChip), findsOneWidget);
    expect(find.textContaining('Only '), findsOneWidget);
    t.widget<InputChip>(find.byType(InputChip)).onDeleted!();
    await t.pumpAndSettle();
    expect(find.byType(InputChip), findsNothing);
  });

  testWidgets('config viewer: warnings, SAVE_CONFIG, includes and compare', (t) async {
    t.view.physicalSize = const Size(1000, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: ConfigFilesPage(client: _Fake())));
    await t.pumpAndSettle();
    await t.tap(find.text('printer.cfg'));
    await t.pumpAndSettle();
    expect(find.textContaining('waiting for SAVE_CONFIG'), findsOneWidget);
    expect(find.textContaining('1 warning in this file'), findsOneWidget);
    await t.tap(find.text('max_velocity: 300'));
    await t.pumpAndSettle();
    expect(find.textContaining('deprecated (test)'), findsOneWidget);
    Navigator.pop(t.element(find.textContaining('deprecated (test)')));
    await t.pumpAndSettle();
    await t.tap(find.text('[include macros/mine.cfg]'));
    await t.pumpAndSettle();
    expect(find.text('[gcode_macro HELLO]'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Compare with another file'));
    await t.pumpAndSettle();
    await t.tap(find.text('printer-20240101_120000.cfg'));
    await t.pumpAndSettle();
    expect(find.text('- kinematics: corexy'), findsOneWidget);
    expect(find.text('+ kinematics: cartesian'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('config helpers', () {
    expect(includeTarget('[include macros/mine.cfg]', 'printer.cfg'), 'macros/mine.cfg');
    expect(includeTarget('[include ../x.cfg]', 'a/b.cfg'), 'x.cfg');
    expect(includeTarget('[include macros/*.cfg]', 'printer.cfg'), isNull);
    expect(includeTarget('[printer]', 'printer.cfg'), isNull);
    final lines = ['[printer]', 'max_velocity: 3', '[extruder]', 'max_velocity: 4'];
    final w = [('printer', 'max_velocity', 'old')];
    expect(warningsAt(lines, 1, w), ['old']);
    expect(warningsAt(lines, 3, w), isEmpty); // other section
    expect(lineDiff(['a', 'b', 'c'], ['a', 'x', 'c']), [(' ', 'a'), ('-', 'b'), ('+', 'x'), (' ', 'c')]);
    expect(lineDiff([], ['a']), [('+', 'a')]);
    expect(sameKlipperBuild('v0.12.0-45-gabc', 'v0.12.0-45-gabc-dirty'), isTrue);
    expect(sameKlipperBuild('v0.12.0-45-gabc', 'v0.11.0-1-gdef'), isFalse);
    expect(sameKlipperBuild('?', 'v1'), isNull);
  });

  test('filament weeks start on Monday midnight (calendar days, DST-safe)', () {
    final w = gramsPerWeek(const [], DateTime(2026, 3, 31, 15));
    for (final (d, _) in w) {
      expect((d.weekday, d.hour), (DateTime.monday, 0));
    }
    expect(w.last.$1, DateTime(2026, 3, 30));
  });

  testWidgets('log page: newest first, filters, tap explains', (t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: LogPage(client: _Fake(), name: 'klippy.log')));
    await t.pumpAndSettle();
    expect(find.text('old line'), findsOneWidget);
    await t.tap(find.text('Since last restart'));
    await t.pumpAndSettle();
    expect(find.text('old line'), findsNothing);
    await t.tap(find.text('Problems only'));
    await t.pumpAndSettle();
    expect(find.text('Stats 2'), findsNothing);
    await t.tap(find.textContaining('Lost communication'));
    await t.pumpAndSettle();
    expect(find.text('Copy line'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('find printers: says what was scanned', () {
    expect(noPrintersFound(['192.168.68']), contains('192.168.68.x'));
    expect(noPrintersFound([]), contains('isn\'t on a home network'));
    expect(noPrintersFound(null), 'No printers answered.');
  });

  testWidgets('rows scrolled into a long list show at once', (t) async {
    final ctl = ScrollController();
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView.builder(
                controller: ctl, itemCount: 200, itemBuilder: (_, i) => Reveal(index: i, child: SizedBox(height: 60, child: Text('row $i')))))));
    await t.pump(const Duration(seconds: 2));
    ctl.jumpTo(3000); // rows 50 and on are built now
    await t.pump(); // one frame: no time to fade
    final o = t.widget<Opacity>(find.ancestor(of: find.text('row 52'), matching: find.byType(Opacity)).first);
    expect(o.opacity, 1);
  });

  testWidgets('printer colours have names', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(home: Builder(builder: (c) => TextButton(onPressed: () => pickPrinterColor(c), child: const Text('pick')))));
    await t.tap(find.text('pick'));
    await t.pumpAndSettle();
    expect(find.bySemanticsLabel('Blue'), findsOneWidget);
    expect(find.bySemanticsLabel('Brown'), findsOneWidget);
    h.dispose();
  });

  testWidgets('history rows say how a print ended', (t) async {
    final h = t.ensureSemantics();
    await _show(t, 400, HistoryTab(client: _Fake()));
    // The job rows are below the stats and charts.
    await t.dragUntilVisible(find.text('part_1.gcode'), find.byType(ListView).first, const Offset(0, -300));
    await t.pump(const Duration(seconds: 1));
    expect(find.bySemanticsLabel(RegExp(r'failed, \d')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp(r'finished, \d')), findsWidgets);
    h.dispose();
  });

  testWidgets('config viewer: matches counted and stepped through', (t) async {
    t.view.physicalSize = const Size(1000, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: ConfigFilesPage(client: _Fake())));
    await t.pumpAndSettle();
    await t.tap(find.text('printer.cfg'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'velocity');
    await t.pump();
    expect(find.text('1 found'), findsOneWidget);
    await t.tap(find.byTooltip('Next match'));
    await t.pump();
    expect(find.text('1 of 1'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'nothing like this');
    await t.pump();
    expect(find.text('none'), findsOneWidget);
  });

  test('keyboard shortcuts list: Mac and other keys', () {
    final mac = keyboardShortcuts(mac: true), pc = keyboardShortcuts(mac: false);
    expect(mac.first.$2.first.$1, '⌘ 1–9');
    expect(pc.first.$2.first.$1, 'Ctrl 1–9');
    expect([for (final (s, _) in pc) s], containsAll(['Files', 'History', 'Console', 'Camera full screen']));
    final more = keyboardShortcuts(mac: false, extra: const [('Slice editor', 'Ctrl Z', 'Undo'), ('Slice editor', 'Ctrl Y', 'Redo'), ('3D view', 'R', 'Reset')]);
    expect(more.map((g) => g.$1), containsAllInOrder(['Camera wall', 'Slice editor', '3D view']));
    expect(more.firstWhere((g) => g.$1 == 'Slice editor').$2, [('Ctrl Z', 'Undo'), ('Ctrl Y', 'Redo')]);
  });

  testWidgets('history: a print\'s details open at once', (t) async {
    await _show(t, 400, HistoryTab(client: _Fake()));
    await t.dragUntilVisible(find.text('part_1.gcode'), find.byType(ListView).first, const Offset(0, -300));
    await t.pump(const Duration(seconds: 1));
    await t.tap(find.text('part_1.gcode'));
    await t.pump(); // one frame: no network wait before it shows
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Print time'), findsOneWidget);
    await t.pump(const Duration(seconds: 30)); // let the picture lookups give up
  });

  testWidgets('files: opens in the folder and filters used last time', (t) async {
    const p = Printer(name: 'P', host: 'fake.local', port: 7125);
    settings.setText('filesView.${p.key}', '{"path":"folder_with_a_long_name_too"}');
    await _show(t, 400, FilesTab(client: _Fake(), printer: p));
    expect(find.widgetWithText(TextButton, 'folder_with_a_long_name_too'), findsOneWidget); // the breadcrumb
    await t.pumpWidget(const SizedBox());
    settings.setText('filesView.${p.key}', '{"path":"","fav":true}');
    await _show(t, 400, FilesTab(client: _Fake(), printer: p));
    expect(find.textContaining('Favourites'), findsWidgets); // the filter is on again
    settings.setText('filesView.${p.key}', '');
  });
}
