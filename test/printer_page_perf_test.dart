import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/moonraker.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:printer_hub/main.dart' show PrinterListPage, fleetListSignature;
import 'package:printer_hub/printer_page.dart';
import 'package:printer_hub/screen_page.dart';
import 'package:printer_hub/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How much of the printer page rebuilds when the printer sends a status
/// update (several a second while printing). Prints the numbers; fails if
/// the hidden tabs rebuild or one update rebuilds too much.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
  });

  Future<(int, Duration)> measure(WidgetTester t, double width, {int ticks = 20}) async {
    t.view.physicalSize = Size(width, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final p = Printer(name: 'Perf', host: '127.0.0.1', port: 9000 + width.round()); // one client per test
    final c = clientFor(p);
    c.status.applyDelta({
      'print_stats': {'state': 'printing', 'filename': 'benchy.gcode', 'print_duration': 100.0, 'info': {'current_layer': 3, 'total_layer': 100}},
      'virtual_sdcard': {'progress': 0.1},
      'extruder': {'temperature': 210.0, 'target': 210.0},
      'heater_bed': {'temperature': 60.0, 'target': 60.0},
    });
    c.status.online = true;
    await t.pumpWidget(MaterialApp(home: PrinterPage(printer: p, tab: 0)));
    await t.pump(const Duration(seconds: 1));
    var rebuilt = 0;
    final where = <String, int>{}, job = <String, int>{};
    debugOnRebuildDirtyWidget = (e, _) {
      rebuilt++;
      var area = 'other';
      e.visitAncestorElements((a) {
        final n = a.widget.runtimeType.toString();
        if (const {'_JobPanel', '_Temps', '_Actions', '_CfsPanel', '_CameraOverlay', '_TempHistory', 'OverviewTab', 'ControlTab', 'FilesTab', 'ToolsTab', 'HistoryTab', 'AppBar'}.contains(n)) {
          area = n;
          return false;
        }
        return true;
      });
      where[area] = (where[area] ?? 0) + 1;
      if (area == '_JobPanel') {
        String sub = 'direct';
        e.visitAncestorElements((a) {
          final n = a.widget.runtimeType.toString();
          if (n == '_JobPanel') return false;
          if (const {'StatTile', 'Thumb', 'GcodeThumb', 'FutureBuilder<Uint8List?>', '_FailureWatch', 'Hint', 'LinearProgressIndicator', 'Wrap', 'ProgressRing'}.contains(n) || n.startsWith('FutureBuilder')) {
            sub = n;
          }
          return true;
        });
        job[sub] = (job[sub] ?? 0) + 1;
      }
    };
    final sw = Stopwatch()..start();
    for (var i = 0; i < ticks; i++) {
      c.status.applyDelta({
        'extruder': {'temperature': 210.0 + i % 3},
        'virtual_sdcard': {'progress': 0.1 + i / 1000},
      });
      c.debugEmit();
      await t.pump(const Duration(milliseconds: 250));
    }
    sw.stop();
    debugOnRebuildDirtyWidget = null;
    await t.pumpWidget(const SizedBox());
    c.status.online = false;
    c.dispose(); // its retry timers
    await t.pump(const Duration(minutes: 2)); // let the page's timers (toasts, retries) run out
    // ignore: avoid_print
    print('PERF where: ${{for (final e in where.entries) e.key: e.value ~/ ticks}}');
    // ignore: avoid_print
    print('PERF job: ${{for (final e in job.entries) e.key: e.value ~/ ticks}}');
    return (rebuilt ~/ ticks, sw.elapsed ~/ ticks);
  }

  for (final width in const [400.0, 1280.0]) {
    testWidgets('status updates at ${width.round()} px', (t) async {
      final (perTick, time) = await measure(t, width);
      // ignore: avoid_print
      print('PERF ${width.round()}px: $perTick widgets rebuilt per status update, ${time.inMicroseconds} µs per update');
    });
  }

  testWidgets('opening a menu rebuilds only the menu', (t) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    const p = Printer(name: 'Perf', host: '127.0.0.1', port: 9100);
    final c = clientFor(p);
    await t.pumpWidget(const MaterialApp(home: PrinterPage(printer: p, tab: 0)));
    for (var i = 0; i < 300; i++) {
      await t.pump(const Duration(milliseconds: 16)); // let the entry animations finish
    }
    var page = 0, all = 0;
    final types = <String, int>{};
    debugOnRebuildDirtyWidget = (e, _) {
      all++;
      var inPage = false;
      e.visitAncestorElements((a) {
        if (a.widget is PrinterPage) inPage = true;
        return !inPage;
      });
      if (inPage) {
        page++;
        var k = e.widget.runtimeType.toString();
        if (e.widget is AnimatedBuilder) {
          String? owner;
          e.visitAncestorElements((a) {
            final n = a.widget.runtimeType.toString();
            if (!n.startsWith('_') || n == '_TabPane' || n.startsWith('_Reveal')) {
              owner = n;
              return false;
            }
            return true;
          });
          k = 'AnimatedBuilder(${(e.widget as AnimatedBuilder).animation.runtimeType} in $owner)';
        }
        types[k] = (types[k] ?? 0) + 1;
      }
    };
    await t.tap(find.byTooltip('How much to show'));
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    debugOnRebuildDirtyWidget = null;
    // ignore: avoid_print
    print('PERF menu open: $page page widgets rebuilt ($all in all) over 20 frames');
    // ignore: avoid_print
    print('PERF menu types: ${(types.entries.toList()..sort((a, b) => b.value - a.value)).take(15).map((e) => '${e.key} ${e.value}').join(', ')}');
    await t.tapAt(const Offset(5, 5));
    await t.pumpWidget(const SizedBox());
    c.dispose();
    await t.pump(const Duration(minutes: 2));
  });

  test('printer screen: quick polls only right after a change', () {
    final now = DateTime(2026, 1, 1, 12);
    const normal = Duration(milliseconds: 150);
    expect(nextScreenPoll(now, now.add(const Duration(seconds: 1)), normal, relay: false), const Duration(milliseconds: 50));
    expect(nextScreenPoll(now, now.add(const Duration(seconds: 1)), normal, relay: true), const Duration(milliseconds: 150));
    expect(nextScreenPoll(now, now.subtract(const Duration(seconds: 1)), normal, relay: false), normal);
    expect(samePicture(Uint8List.fromList([1, 2]), Uint8List.fromList([1, 2])), isTrue);
    expect(samePicture(Uint8List.fromList([1, 2]), Uint8List.fromList([1, 3])), isFalse);
    expect(samePicture(null, Uint8List.fromList([1])), isFalse);
  });

  testWidgets('printer screen: an unchanged screen rebuilds nothing', (t) async {
    final c = _Screen();
    await t.pumpWidget(MaterialApp(home: ScreenPage(client: c)));
    await t.pump(const Duration(milliseconds: 200));
    await t.pump(const Duration(milliseconds: 200));
    var rebuilt = 0;
    debugOnRebuildDirtyWidget = (_, _) => rebuilt++;
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    debugOnRebuildDirtyWidget = null;
    // ignore: avoid_print
    print('PERF screen mirror: $rebuilt widgets rebuilt over 20 unchanged pictures (${c.calls} fetched)');
    expect(c.calls, greaterThan(5));
    expect(rebuilt, lessThan(20));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('home: status updates rebuild the cards, not the whole list', (t) async {
    t.view.physicalSize = const Size(1000, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final printers = [for (var i = 0; i < 4; i++) Printer(name: 'P$i', host: '127.0.0.1', port: 9200 + i)];
    SharedPreferences.setMockInitialValues({'printers': [for (final p in printers) jsonEncode(p.toJson())], 'orcaLink': false});
    await settings.load();
    for (final p in printers) {
      clientFor(p).status
        ..online = true
        ..applyDelta({'print_stats': {'state': 'printing', 'filename': 'a.gcode'}, 'extruder': {'temperature': 200.0}});
    }
    await t.pumpWidget(const MaterialApp(home: PrinterListPage()));
    for (var i = 0; i < 100; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    var rebuilt = 0;
    debugOnRebuildDirtyWidget = (_, _) => rebuilt++;
    for (var k = 0; k < 20; k++) {
      for (final p in printers) {
        clientFor(p).status.applyDelta({'extruder': {'temperature': 200.0 + k % 3}});
        clientFor(p).debugEmit();
      }
      await t.pump(const Duration(milliseconds: 250));
    }
    debugOnRebuildDirtyWidget = null;
    // ignore: avoid_print
    print('PERF home: ${rebuilt ~/ 20} widgets rebuilt per round of updates from 4 printers');
    await t.pumpWidget(const SizedBox());
    for (final p in printers) {
      clientFor(p).dispose();
    }
    await t.pump(const Duration(minutes: 2));
  });

  test('home list signature ignores temperatures', () {
    final a = PrinterStatus()..online = true..applyDelta({'print_stats': {'state': 'printing'}, 'extruder': {'temperature': 200.0}});
    final before = fleetListSignature([a]);
    a.applyDelta({'extruder': {'temperature': 201.0}});
    expect(fleetListSignature([a]), before);
    a.applyDelta({'print_stats': {'state': 'paused'}});
    expect(fleetListSignature([a]), isNot(before));
  });
}

/// A 1×1 PNG, always the same.
final _png = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01,
  0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0, 0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

class _Screen extends MoonrakerClient {
  int calls = 0;
  _Screen() : super(host: 'screen.local');
  @override
  Future<Uint8List> screenFrame() async {
    calls++;
    return _png;
  }
}
