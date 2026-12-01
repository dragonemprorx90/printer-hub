import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/notify.dart';
import 'package:printer_hub/u1_panels.dart';
import 'package:printer_hub/ui.dart';

/// A fake Moonraker on localhost that records every request path.
Future<(HttpServer, List<String>)> _server(int Function(String path) status, [String Function(String path)? body]) async {
  final seen = <String>[];
  final s = await HttpServer.bind('127.0.0.1', 0);
  s.listen((r) async {
    seen.add('${r.method} ${r.uri}');
    await r.drain<void>();
    r.response.statusCode = status(r.uri.path);
    r.response.write(body?.call(r.uri.path) ?? '{"result": null}');
    await r.response.close();
  });
  return (s, seen);
}

void main() {
  test('rules() and dbGet(): 404 means none, other errors throw', () async {
    var code = 404;
    final (s, _) = await _server((_) => code);
    final c = MoonrakerClient(host: '127.0.0.1', port: s.port);
    expect(await c.rules(), isEmpty);
    expect(await c.dbGet('x'), isNull);
    code = 500;
    await expectLater(c.rules(), throwsA(anything));
    await expectLater(c.dbGet('x'), throwsA(anything));
    await s.close(force: true);
  });

  test('config files are listed and read with GET only', () async {
    final (s, seen) = await _server((_) => 200, (p) => p.endsWith('/list')
        ? jsonEncode({'result': [{'path': 'printer.cfg', 'size': 12, 'modified': 1700000000}]})
        : '[printer]\nkinematics: corexy\n');
    final c = MoonrakerClient(host: '127.0.0.1', port: s.port);
    final files = await c.listConfigFiles();
    expect(files.single.path, 'printer.cfg');
    expect(await c.readConfigFile('printer.cfg'), contains('[printer]'));
    expect(seen.every((r) => r.startsWith('GET ')), isTrue, reason: '$seen');
    expect(seen.last, contains('/server/files/config/printer.cfg'));
    await s.close(force: true);
  });

  test('reconnect() reopens the link and never sends G-code', () async {
    final (s, seen) = await _server((_) => 404);
    final c = MoonrakerClient(host: '127.0.0.1', port: s.port);
    c.reconnect(); // closed client: nothing
    c.connect();
    c.reconnect();
    expect(c.connectionFailures, 0);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(seen.where((r) => r.contains('gcode/script') || r.contains('print/')), isEmpty);
    c.dispose();
    await s.close(force: true);
  });

  test('upload reports progress and can be cancelled', () async {
    final (s, _) = await _server((_) => 201);
    final c = MoonrakerClient(host: '127.0.0.1', port: s.port);
    final bytes = Uint8List(300 * 1024);
    final seen = <double>[];
    await c.upload('a.gcode', bytes, onProgress: seen.add);
    expect(seen.last, 1.0);
    expect(seen, orderedEquals([...seen]..sort()));

    final cancel = UploadCancel()..cancel();
    await expectLater(c.upload('b.gcode', bytes, cancel: cancel),
        throwsA(isA<MoonrakerError>().having((e) => '$e', 'msg', contains('cancelled'))));
    await s.close(force: true);
  });

  // No testWidgets in this file: the widget binding fakes all HTTP as 400.
  test('statusStyle says Offline once reconnecting gave up', () {
    expect(statusStyle('ready', false, gaveUp: true).$2, 'Offline');
    expect(statusStyle('ready', false).$2, isNot('Offline'));
  });

  test('a failed connect counts before the UI hears of it', () async {
    final s = await ServerSocket.bind('127.0.0.1', 0);
    final port = s.port;
    await s.close(); // nothing listens: connecting fails
    final c = MoonrakerClient(host: '127.0.0.1', port: port);
    final first = c.stream.firstWhere((st) => !st.online);
    c.connect();
    await first;
    expect(c.connectionFailures, greaterThanOrEqualTo(1));
    c.dispose();
  });

  test('a folder read keeps the free space', () async {
    final (s, _) = await _server((_) => 200, (_) => jsonEncode({
          'result': {'dirs': [], 'files': [], 'disk_usage': {'free': 5e9, 'total': 3.2e10, 'used': 1}}
        }));
    final c = MoonrakerClient(host: '127.0.0.1', port: s.port);
    expect(c.diskFree, isNull);
    await c.directory('');
    expect((c.diskFree, c.diskTotal), (5000000000, 32000000000));
    await s.close(force: true);
  });

  test('log helpers: problems and the last restart', () {
    final log = ['Start printer at Mon', 'ok', 'MCU error: Lost communication', 'Start printer at Tue', 'Stats 1'];
    expect(lastStart(log), 3);
    expect(lastStart(['x']), isNull);
    expect(log.where(logProblem.hasMatch).toList(), ['MCU error: Lost communication']);
  });

  test('Klipper down while Moonraker answers is not "offline"', () {
    expect(statusStyle('ready', false, klippy: 'shutdown').$2, 'Shut down');
    expect(statusStyle('ready', false, klippy: 'startup').$2, 'Starting');
    expect(statusStyle('ready', false, klippy: 'weird').$2, 'Not ready');
    expect(klippyLabel('weird'), 'Klipper: weird');
    expect(statusStyle('ready', false, gaveUp: true).$2, 'Offline');
    final c = MoonrakerClient(host: 'x');
    c.linkError = 'refused';
    expect(c.offlineReason, 'refused');
    c.klippy = ('shutdown', 'MCU shutdown: Thermal runaway');
    expect(c.offlineReason, 'MCU shutdown: Thermal runaway');
    c.klippy = ('error', '');
    expect(c.offlineReason, 'Klipper error');
  });

  test('offline alerts during a print', () {
    final t0 = DateTime(2026, 1, 1, 12);
    expect(offlineAlert('shutdown', t0, t0, shutdownAlerted: false, lostAlerted: false), 'shutdown');
    expect(offlineAlert('shutdown', t0, t0, shutdownAlerted: true, lostAlerted: false), isNull);
    expect(offlineAlert(null, t0, t0.add(const Duration(minutes: 9)), shutdownAlerted: false, lostAlerted: false), isNull);
    expect(offlineAlert(null, t0, t0.add(const Duration(minutes: 10)), shutdownAlerted: false, lostAlerted: false), 'lost');
    expect(offlineAlert(null, t0, t0.add(const Duration(minutes: 30)), shutdownAlerted: false, lostAlerted: true), isNull);
    // Klipper crashed (not shut down): the 10-minute path still alerts.
    expect(offlineAlert('disconnected', t0, t0.add(const Duration(minutes: 10)), shutdownAlerted: false, lostAlerted: false), 'lost');
  });

  test('sensors and what it was doing', () {
    final s = PrinterStatus()..online = true;
    s.applyDelta({
      'print_stats': {'state': 'printing', 'filename': 'dir/benchy.gcode'},
      'virtual_sdcard': {'progress': 0.63},
      'filament_switch_sensor runout': {'filament_detected': false, 'enabled': true},
      'temperature_sensor raspberry_pi': {'temperature': 52.4},
      'temperature_sensor chamber_temp': {'temperature': 30.0},
      'heater_generic dryer': {'temperature': 45.0, 'target': 50.0},
    });
    expect(s.filamentSensors, [('runout', false, true)]);
    expect(s.otherTemps.map((t) => t.$1), ['dryer', 'raspberry pi']); // chamber shows as a gauge
    expect(s.otherTemps.first.$3, 50.0);
    expect(wasLine(s), startsWith('printing benchy.gcode at '));
  });

  test('flow, MCU load, camera aspect and alert channels', () {
    final s = PrinterStatus()..applyDelta({'motion_report': {'live_extruder_velocity': 2.0}});
    expect(s.flowFor(1.75)!, closeTo(4.81, 0.01));
    expect(s.flowFor(2.85)!, closeTo(12.76, 0.01));
    expect(mcuLoad({'mcu_task_avg': 0.0005, 'mcu_task_stddev': 0.0005}), closeTo(0.8, 1e-9));
    expect(mcuLoad({'mcu_awake': 0.1}), isNull);
    expect(WebcamInfo.parseAspect('4:3'), closeTo(1.333, 0.001));
    expect(WebcamInfo.parseAspect('16x9'), closeTo(1.778, 0.001));
    expect(WebcamInfo.parseAspect('wide'), isNull);
    expect(alertChannel(urgent: true).$1, 'problems');
    expect(alertChannel(progress: true).$1, 'progress');
    expect(alertChannel().$1, 'prints');
  });

  test('webcam list keeps flip, rotation and aspect', () async {
    final (s, _) = await _server((_) => 200, (_) => jsonEncode({
          'result': {
            'webcams': [
              {'name': 'cam', 'stream_url': '/webcam/?action=stream', 'flip_horizontal': true, 'flip_vertical': false, 'rotation': 180, 'aspect_ratio': '4:3'},
              {'name': 'off', 'stream_url': '/x', 'enabled': false},
            ]
          }
        }));
    final c = MoonrakerClient(host: '127.0.0.1', port: s.port);
    final cams = await c.webcamList();
    expect(cams.single.url, 'http://127.0.0.1/webcam/?action=stream');
    expect((cams.single.flipX, cams.single.quarterTurns), (true, 2));
    expect(await c.webcams(), ['http://127.0.0.1/webcam/?action=stream']);
    await s.close(force: true);
  });

  test('macro parameters and their defaults', () {
    const g = '''
{% set bed = params.BED|default(60)|float %}
{% set ext = params['EXTRUDER'] | default("200") %}
{% if params.CHAMBER %}M141 S{params.CHAMBER}{% endif %}
{% set b2 = params.BED %}
''';
    expect(macroParamsIn(g), [('BED', '60'), ('EXTRUDER', '200'), ('CHAMBER', null)]);
    expect(macroParamsIn('G28'), isEmpty);
  });

  test('file list carries slicer details, and works on an older Moonraker', () async {
    var old = false;
    final seen = <String>[];
    final srv = await HttpServer.bind('127.0.0.1', 0);
    srv.listen((r) async {
      seen.add('${r.uri}');
      r.response.statusCode = old && r.uri.queryParameters.containsKey('extended') ? 400 : 200;
      r.response.write(jsonEncode({
        'result': {
          'dirs': [],
          'files': [
            {'filename': 'a.gcode', 'size': 10, 'modified': 1, 'estimated_time': 3600, 'filament_type': 'PLA;PLA', 'filament_weight_total': 12.4},
          ]
        }
      }));
      await r.response.close();
    });
    final c = MoonrakerClient(host: '127.0.0.1', port: srv.port);
    final f = (await c.directory('')).$2.single;
    expect((f.estimate, f.material, f.grams), (3600.0, 'PLA', 12.4));
    old = true;
    expect((await c.directory('')).$2.single.name, 'a.gcode');
    expect(seen.last, isNot(contains('extended')));
    final n = seen.length;
    await c.directory('');
    expect(seen.length, n + 1); // not asked with extended again
    await srv.close(force: true);
  });
}
