import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/camera.dart' show cameraBackoff, savedZoom;
import 'package:printer_hub/core_util.dart';
import 'package:printer_hub/settings_page.dart' show guidePresets;
import 'package:printer_hub/main.dart' show fleetResult, eachPrinter;
import 'package:printer_hub/update.dart' show isNewer;
import 'package:printer_hub/wall_page.dart' show wallTileAspect;
import 'package:printer_hub/screen_page.dart' show pngSize;
import 'dart:convert';
import 'dart:typed_data';
import 'package:printer_hub/history_page.dart' show historyCsv, historyJson, busiestDay, mostPrinted, endedBadly, sortJobs, historySorts;
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

PrintJob _job(String f, String status, DateTime start) => PrintJob(f, status, start, 60, 100, true);

void main() {
  test('keep-awake stays on while any screen holds it', () {
    final calls = <bool>[];
    Awake.apply = calls.add;
    Awake.hold('wall');
    Awake.hold('printer.a');
    Awake.hold('wall'); // twice is still once
    Awake.release('wall');
    expect(Awake.on, isTrue, reason: 'the printer page still holds it');
    Awake.release('printer.a');
    Awake.release('printer.a');
    expect(calls, [true, false]);
    expect(Awake.on, isFalse);
  });

  test('the running print matches by file and start, not an older print of the same file', () {
    final now = DateTime(2026, 6, 1, 12);
    final jobs = [
      _job('cube.gcode', 'in_progress', now.subtract(const Duration(minutes: 20))),
      _job('cube.gcode', 'completed', now.subtract(const Duration(days: 1))),
    ];
    final since = now.subtract(const Duration(hours: 1));
    expect(matchRunning(jobs, 'cube.gcode', since), same(jobs[0]));
    expect(matchRunning(jobs.sublist(1), 'cube.gcode', since), isNull, reason: 'stale history');
    expect(matchRunning(jobs, 'other.gcode', since), isNull);
    expect(matchRunning(jobs, null, since), isNull);
    expect(matchFinished([_job('cube.gcode', 'completed', now.subtract(const Duration(days: 1)))], 'cube.gcode', since), isNull,
        reason: 'yesterday\'s print of the same file gets no rating from today');
  });

  test('pause at layer refuses layers already printed or past the end', () {
    expect(pauseLayerError(0, 40, 100), isNull);
    expect(pauseLayerError(41, 40, 100), isNull);
    expect(pauseLayerError(40, 40, 100), contains('already started'));
    expect(pauseLayerError(3, 40, null), contains('already started'));
    expect(pauseLayerError(120, 40, 100), contains('100 layers'));
  });

  testWidgets('one reminder per printer, cancellable', (t) async {
    {
      var fired = 0;
      Reminders.set('k2', const Duration(minutes: 10), () => fired++);
      Reminders.set('k2', const Duration(minutes: 30), () => fired++); // replaces
      expect(Reminders.at('k2'), isNotNull);
      await t.pump(const Duration(minutes: 15));
      expect(fired, 0);
      await t.pump(const Duration(minutes: 20));
      expect(fired, 1);
      expect(Reminders.at('k2'), isNull);
      Reminders.set('u1', const Duration(minutes: 5), () => fired++);
      Reminders.cancel('u1');
      await t.pump(const Duration(minutes: 10));
      expect(fired, 1);
    }
  });

  test('file and folder names are checked before sending', () {
    expect(nameError('cube.gcode'), isNull);
    expect(nameError('  '), isNotNull);
    expect(nameError('..'), isNotNull);
    expect(nameError('a/b'), contains('/'));
    expect(nameError('x' * 300), contains('long'));
  });

  test('tags match whole words, any case', () {
    expect(hasTag('gifts, parts', 'Parts'), isTrue);
    expect(hasTag('gifts, parts', 'art'), isFalse, reason: '#art used to match parts');
    expect(hasTag('gifts', ''), isFalse, reason: 'a bare # matched every file');
    expect(tagsOf(' a, ,b ,'), ['a', 'b']);
  });

  test('tags and the star follow a moved file', () async {
    SharedPreferences.setMockInitialValues({'tags.s./a.gcode': 'x, y', 'fav.s': ['/a.gcode']});
    await settings.load();
    carryOverFileMeta('s', '/a.gcode', 'dir/a.gcode');
    expect(settings.text('tags.s.dir/a.gcode'), 'x, y');
    expect(settings.text('tags.s./a.gcode'), '');
    expect(settings.favourites('s'), {'dir/a.gcode'});
  });

  test('history CSV is spreadsheet-safe and "failed" covers every bad ending', () async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    final csv = historyCsv([PrintJob('=HYPERLINK("x").gcode', 'completed', DateTime(2026), 60, 100, true),
      PrintJob('a\rb.gcode', 'error', DateTime(2026), 60, 100, true)]);
    expect(csv, contains('"\'=HYPERLINK(""x"").gcode"'));
    expect(csv, contains('"a\rb.gcode"'));
    expect(csv.split('\n').first, endsWith('rating,note,estimate_s,reason,printer'));
    final withNotes = historyCsv([PrintJob('n.gcode', 'completed', DateTime(2026), 1, 1, true)], notes: (_) => (4, 'warped'));
    expect(withNotes, contains(',4,warped'));
    for (final s in ['error', 'klippy_shutdown', 'klippy_disconnected', 'interrupted', 'server_exit']) {
      expect(endedBadly(PrintJob('f', s, DateTime(2026), 1, 1, true)), isTrue, reason: s);
    }
    for (final s in ['completed', 'cancelled', 'in_progress']) {
      expect(endedBadly(PrintJob('f', s, DateTime(2026), 1, 1, true)), isFalse, reason: s);
    }
  });

  test('camera: reconnect backoff grows and caps; damaged zoom is ignored', () {
    expect([for (var i = 0; i < 6; i++) cameraBackoff(i).inSeconds], [2, 5, 15, 30, 30, 30]);
    expect(savedZoom(['1', 'x']).isIdentity(), isTrue);
    expect(savedZoom([for (var i = 0; i < 16; i++) i == 3 ? 'Infinity' : '0']).isIdentity(), isTrue);
    final z = savedZoom([for (var i = 0; i < 16; i++) i % 5 == 0 ? '2' : '0']);
    expect(z.getMaxScaleOnAxis(), 2);
  });

  test('printer addresses pasted from a browser are cleaned', () {
    expect(parseAddress('http://192.168.1.50:7125/', ''), (host: '192.168.1.50', port: 7125, error: null));
    expect(parseAddress(' 10.0.0.2 ', ' 4408 '), (host: '10.0.0.2', port: 4408, error: null));
    expect(parseAddress('k2.local:80', '7125').port, 80, reason: 'the address port wins');
    expect(parseAddress('', '7125').error, isNotNull);
    expect(parseAddress('1.2.3.4', '70000').error, contains('65535'));
    expect(parseAddress('1.2.3.4', 'abc').error, isNotNull);
    expect(parseAddress('fe80::1', '7125').host, 'fe80::1', reason: 'IPv6 stays whole');
  });

  test('update versions: suffixes and prefixes compare properly', () {
    expect(isNewer('v1.30.1-rc1', '1.30.0'), isTrue);
    expect(isNewer('1.31.0-beta', '1.31.0'), isFalse, reason: 'a beta is before the release');
    expect(isNewer('1.31.0', '1.31.0-beta'), isTrue);
    expect(isNewer('release-1.32', '1.31.9'), isTrue);
    expect(isNewer('v1.10.0', '1.9.0'), isTrue);
    expect(isNewer('1.2.0+5', '1.2.0'), isFalse);
  });

  test('wall tiles leave room for the status lines; bad PNG sizes are ignored', () {
    // A 328 px phone tile: picture 184 px + 165 px of text.
    expect(328 / wallTileAspect(328), closeTo(328 * 9 / 16 + 165, 0.01));
    expect(wallTileAspect(0), 1);
    expect(328 / wallTileAspect(328, text: 1.5), closeTo(328 * 9 / 16 + 165 * 1.5, 0.01), reason: 'large text needs more room');
    final png = Uint8List(24)..setAll(0, [0x89, 0x50, 0x4E, 0x47]);
    expect(pngSize(png), isNull, reason: 'a 0x0 header used to crash the layout');
    ByteData.sublistView(png)
      ..setUint32(16, 480)
      ..setUint32(20, 320);
    expect(pngSize(png), (480, 320));
  });

  test('history sorts', () async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    final a = PrintJob('b.gcode', 'completed', DateTime(2026, 1, 1), 100, 50, true);
    final b = PrintJob('A.gcode', 'completed', DateTime(2026, 1, 3), 300, 10, true);
    final c = PrintJob('c.gcode', 'completed', DateTime(2026, 1, 2), 200, 900, true);
    List<String> by(String k) => [for (final j in ([a, b, c]..let((l) => sortJobs(l, k)))) j.filename];
    expect(by('newest'), ['A.gcode', 'c.gcode', 'b.gcode']);
    expect(by('oldest'), ['b.gcode', 'c.gcode', 'A.gcode']);
    expect(by('longest').first, 'A.gcode');
    expect(by('shortest').first, 'b.gcode');
    expect(by('filament').first, 'c.gcode');
    expect(by('name'), ['A.gcode', 'b.gcode', 'c.gcode'], reason: 'case-insensitive');
    expect(historySorts.length, 7);
  });

  test('history JSON export has the same fields as the CSV', () async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    final out = jsonDecode(historyJson([PrintJob('a.gcode', 'completed', DateTime(2026, 2, 3), 61.6, 12.4, true, material: 'PLA')])) as List;
    expect(out.single, containsPair('file', 'a.gcode'));
    expect(out.single['duration_s'], 62);
    expect(out.single['material'], 'PLA');
    expect(out.single['started'], startsWith('2026-02-03'));
  });

  test('busiest weekday needs five prints', () {
    PrintJob on(int day) => PrintJob('f', 'completed', DateTime(2026, 6, day), 1, 1, true); // June 2026: the 1st is a Monday
    expect(busiestDay([on(1), on(2)]), isNull);
    expect(busiestDay([on(1), on(2), on(9), on(16), on(3)]), 'Tuesday');
  });

  test('tags and stars of deleted files are found and forgotten', () async {
    SharedPreferences.setMockInitialValues({'tags.s.a.gcode': 'x', 'tags.s.gone.gcode': 'y', 'tags.s.empty.gcode': '', 'fav.s': ['a.gcode', 'old.gcode']});
    await settings.load();
    settings.setText('tags.s..hidden/x.gcode', 'z');
    final o = orphanFileMeta('s', {'a.gcode'});
    expect(o, {'gone.gcode', 'old.gcode'}, reason: 'files in dot folders are not listed, so not "deleted"');
    forgetFileMeta('s', o);
    expect(settings.has('tags.s.gone.gcode'), isFalse);
    expect(settings.favourites('s'), {'a.gcode'});
    expect(settings.text('tags.s.a.gcode'), 'x');
  });

  test('fleet actions carry on past a failing printer and say which', () async {
    final a = MoonrakerClient(host: '10.0.0.1', port: 7125), b = MoonrakerClient(host: '10.0.0.2', port: 7125);
    final failed = await eachPrinter([a, b], (c) async {
      if (c == a) throw Exception('offline');
    });
    expect(failed, [a]);
    expect(fleetResult('Paused', 2, failed), 'Paused 1 of 2; failed: 10.0.0.1');
    expect(fleetResult('Lights off', 1, []), 'Lights off (1 printer)');
    a.dispose();
    b.dispose();
  });

  test('"tell me at" alerts fire on reaching the percentage or on an early end', () {
    expect(progressAlertDue('printing', 0.49, 50), isNull);
    expect(progressAlertDue('printing', 0.50, 50), isFalse);
    expect(progressAlertDue('paused', 0.80, 50), isNull, reason: 'paused: wait');
    expect(progressAlertDue('cancelled', 0.30, 50), isTrue);
    expect(progressAlertDue('complete', 1.0, 90), isFalse);
    expect(progressAlertDue('standby', 0.4, 90), isTrue, reason: 'a firmware restart ends it too');
  });

  test('presets from the material guide start with off and are sorted', () {
    final (nozzle, bed) = guidePresets();
    expect(nozzle.first, 0);
    expect(bed.first, 0);
    expect(nozzle, [...nozzle]..sort());
    expect(nozzle.toSet().length, nozzle.length);
    expect(nozzle.length, greaterThanOrEqualTo(4));
  });

  test('most printed file', () {
    PrintJob j(String f) => PrintJob(f, 'completed', DateTime(2026), 1, 1, true);
    expect(mostPrinted([]), isNull);
    expect(mostPrinted([j('a'), j('b'), j('b')]), ('b', 2));
  });
}

extension<T> on List<T> {
  List<T> let(void Function(List<T>) f) {
    f(this);
    return this;
  }
}
