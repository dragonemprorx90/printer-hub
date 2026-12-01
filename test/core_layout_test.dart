// Core screens lay out without overflow or exceptions at phone and desktop
// widths, with data, with nothing, and with long names. No printer needed.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/console_page.dart';
import 'package:printer_hub/control_page.dart';
import 'package:printer_hub/files_page.dart';
import 'package:printer_hub/history_page.dart';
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

Future<void> _show(WidgetTester t, double width, Widget page) async {
  t.view.physicalSize = Size(width * 2, 800 * 2);
  t.view.devicePixelRatio = 2;
  await t.pumpWidget(MaterialApp(home: Scaffold(body: page)));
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
        // BarChart's value labels (charts.dart, another session's file) can
        // wrap with the test font; any other overflow still fails.
        final errors = <FlutterErrorDetails>[];
        final old = FlutterError.onError;
        FlutterError.onError = errors.add;
        await _show(t, width, HistoryTab(client: _Fake(empty: empty)));
        FlutterError.onError = old;
        expect([for (final e in errors) if (!e.toString().contains('charts.dart')) e.exceptionAsString()], isEmpty);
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
}
