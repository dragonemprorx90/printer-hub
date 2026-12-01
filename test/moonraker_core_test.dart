import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:printer_hub/camera.dart';
import 'package:printer_hub/discovery.dart';
import 'package:printer_hub/settings.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/history_page.dart' show isoWithOffset, historyCsv, historyJson, gramsUsed;
import 'package:printer_hub/settings_page.dart' show exportPrinters, importPrinters;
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

  test('endstops: read when idle, refused while printing (no request)', () async {
    final (srv, seen) = await _server((_) => 200, (_) => jsonEncode({'result': {'x': 'TRIGGERED', 'y': 'open', 'z': 'open'}}));
    final c = MoonrakerClient(host: '127.0.0.1', port: srv.port);
    await expectLater(c.queryEndstops(), throwsA(isA<MoonrakerError>())); // not connected
    c.status.online = true;
    expect(await c.queryEndstops(), {'x': true, 'y': false, 'z': false});
    expect(seen.single, startsWith('GET /printer/query_endstops/status'));
    c.status.applyDelta({'print_stats': {'state': 'printing'}});
    await expectLater(c.queryEndstops(), throwsA(isA<MoonrakerError>()));
    expect(seen, hasLength(1));
    await srv.close(force: true);
  });

  test('discovery probe: Moonraker on any port, web pages ignored', () async {
    var web = false;
    final (srv, _) = await _server((_) => 200, (p) => web
        ? '<html>router</html>'
        : p.endsWith('/server/info')
            ? jsonEncode({'result': {'klippy_state': 'ready', 'moonraker_version': 'v0.9.3-12'}})
            : jsonEncode({'result': {'hostname': 'k2'}}));
    final c = http.Client();
    final f = await probeMoonraker(c, '127.0.0.1', srv.port);
    expect((f!.name, f.port, f.klippy, f.version), ('k2', srv.port, 'ready', 'v0.9.3'));
    web = true;
    expect(await probeMoonraker(c, '127.0.0.1', srv.port), isNull);
    c.close();
    await srv.close(force: true);
  });

  test('camera: the one picked in the app, else the first', () async {
    final (srv, _) = await _server((_) => 200, (_) => jsonEncode({
          'result': {
            'webcams': [
              {'name': 'nozzle', 'stream_url': 'http://cam/a'},
              {'name': 'room', 'stream_url': 'http://cam/b', 'rotation': 90},
            ]
          }
        }));
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    final c = MoonrakerClient(host: '127.0.0.1', port: srv.port);
    expect(await detectCamera(c, null), 'http://cam/a');
    expect(cameraLists['127.0.0.1'], hasLength(2));
    settings.setText('cam.pick.127.0.0.1', 'http://cam/b');
    forgetCamera('127.0.0.1');
    expect(await detectCamera(c, null), 'http://cam/b');
    expect(cameraDefaults['127.0.0.1']!.quarterTurns, 1);
    settings.setText('cam.pick.127.0.0.1', '');
    await srv.close(force: true);
  });

  test('alert picture: the camera snapshot saved to a file', () async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    final srv = await HttpServer.bind('127.0.0.1', 0);
    srv.listen((r) async {
      if (r.uri.path == '/server/webcams/list') {
        r.response.write(jsonEncode({
          'result': {
            'webcams': [
              {'name': 'cam', 'stream_url': '/s', 'snapshot_url': 'http://127.0.0.1:${srv.port}/snap'}
            ]
          }
        }));
      } else {
        r.response.headers.contentType = ContentType('image', 'jpeg');
        r.response.add([0xFF, 0xD8, 0xFF, 0xD9]);
      }
      await r.response.close();
    });
    final c = MoonrakerClient(host: '127.0.0.1', port: srv.port);
    final path = await alertPhoto(c, 'k');
    expect(File(path!).readAsBytesSync(), [0xFF, 0xD8, 0xFF, 0xD9]);
    File(path).deleteSync();
    await srv.close(force: true);
  });

  test('history: later loads fetch only the newest page, unless jobs went missing', () async {
    var jobs = [for (var i = 250; i >= 1; i--) {'job_id': '$i', 'filename': 'f$i.gcode', 'status': 'completed', 'start_time': i * 100}];
    var listCalls = 0;
    final srv = await HttpServer.bind('127.0.0.1', 0);
    srv.listen((r) async {
      if (r.uri.path == '/server/history/list') {
        listCalls++;
        final start = int.parse(r.uri.queryParameters['start']!), limit = int.parse(r.uri.queryParameters['limit']!);
        r.response.write(jsonEncode({
          'result': {'count': jobs.length, 'jobs': jobs.skip(start).take(limit).toList()}
        }));
      } else {
        r.response.write(jsonEncode({'result': {'job_totals': {'total_jobs': jobs.length}}}));
      }
      await r.response.close();
    });
    final c = MoonrakerClient(host: '127.0.0.1', port: srv.port);
    expect((await c.historyAndTotals()).$1, hasLength(250));
    expect(listCalls, 3);
    // Two new prints.
    jobs = [{'job_id': '252', 'filename': 'n2.gcode', 'status': 'completed', 'start_time': 25200}, {'job_id': '251', 'filename': 'n1.gcode', 'status': 'completed', 'start_time': 25100}, ...jobs];
    listCalls = 0;
    final again = (await c.historyAndTotals()).$1;
    expect((again.length, again.first.id, again.last.id, listCalls), (252, '252', '1', 1));
    // An old job deleted elsewhere: the count differs, so all again.
    jobs.removeLast();
    listCalls = 0;
    expect((await c.historyAndTotals()).$1, hasLength(251));
    expect(listCalls, 3); // the first page is reused, then the rest
    await srv.close(force: true);
  });

  test('snapshot URLs and picture types', () {
    expect(snapshotFor('/webcam/?action=snapshot', 'k2'), 'http://k2/webcam/?action=snapshot');
    expect(snapshotFor('webcam/snap', 'k2'), 'http://k2/webcam/snap');
    expect(snapshotFor('http://localhost:8080/?action=snapshot', 'k2'), 'http://k2:8080/?action=snapshot');
    expect(snapshotFor('http://cam.lan/s', 'k2'), 'http://cam.lan/s');
    expect(snapshotFor(' ', 'k2'), isNull);
    expect(imageExtension([0xFF, 0xD8, 0xFF]), 'jpg');
    expect(imageExtension([0x89, 0x50, 0x4E, 0x47, 0x0D]), 'png');
    expect(imageExtension([0x3C, 0x68]), isNull); // an HTML error page
  });

  test('history export: offset times, estimate, reason and printer', () async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    final t = DateTime(2026, 2, 3, 18, 42);
    expect(isoWithOffset(t), matches(RegExp(r'^2026-02-03T18:42:00[+-]\d\d:\d\d$')));
    final j = PrintJob('a.gcode', 'error', t, 60, 100, true, estimate: 3600);
    final csv = historyCsv([j], reason: (_) => 'Warping', printer: 'K2').trim().split('\n');
    expect(csv.first, endsWith('estimate_s,reason,printer'));
    expect(csv.last, endsWith(',3600,Warping,K2'));
    final js = jsonDecode(historyJson([j], reason: (_) => 'Warping', printer: 'K2')) as List;
    expect(js.single, allOf(containsPair('estimate_s', 3600), containsPair('reason', 'Warping'), containsPair('printer', 'K2')));
    expect(js.single['filament_g'], isA<double>());
  });

  test('restore replaces settings; device state and sign-ins stay out of backups', () async {
    SharedPreferences.setMockInitialValues({'muteAlways.a:1': true, 'lastSeen.a:1': 'x', 'models.thingiverse': 'secret', 'theme': 'dark'});
    await settings.load();
    final b = settings.exportAll();
    expect(b.keys, isNot(contains('lastSeen.a:1')));
    expect(b.keys, isNot(contains('models.thingiverse')));
    await settings.importAll({'theme': 'light', 'printers': <String>[]}, replace: true);
    expect(settings.has('muteAlways.a:1'), isFalse); // not in the backup: gone
    expect(settings.text('theme'), 'light');
    expect(settings.has('lastSeen.a:1'), isTrue); // this device's own
    expect(settings.has('models.thingiverse'), isTrue);
  });

  test('quiet hours: alerts held, then one summary', () async {
    SharedPreferences.setMockInitialValues({'quietHeld': ['K2: print finished']});
    await settings.load();
    flushQuietAlerts(); // alerts aren't set up in tests: kept, not thrown away
    expect(settings.strings('quietHeld'), ['K2: print finished']);
  });

  test('connection errors never show the API key', () {
    const raw = "WebSocketException: Connection to 'http://k2:7125/websocket?token=SECRET123#' was not upgraded to websocket";
    expect(linkReason(raw), isNot(contains('SECRET123')));
    expect(linkReason(raw), contains('API key'));
    expect(hideSecrets('http://user:pw@cam/x?token=abc&y=1'), 'http://…@cam/x?token=…&y=1');
    expect(linkReason('SocketException: Connection refused'), contains('refused'));
    // A port number that happens to contain 401 is not an API key problem.
    expect(linkReason('SocketException: Connection refused (OS Error), address = k2, port = 54012'), contains('refused'));
    expect(hideSecrets('rtsp://cam/s?user=a&pwd=hunter2'), 'rtsp://cam/s?user=a&pwd=…');
    expect(hideSecrets('code PHB1:abc_DEF-123= failed'), 'code PHB1:… failed');
  });

  test('reconnect waits: quick, then slower, spread out', () {
    expect(reconnectDelay(1, 0.5), const Duration(seconds: 3));
    expect(reconnectDelay(5, 0.5), const Duration(seconds: 15));
    expect(reconnectDelay(20, 0.5), const Duration(seconds: 60));
    expect(reconnectDelay(1, 0).inMilliseconds, 2100);
    expect(reconnectDelay(1, 1).inMilliseconds, 3900);
  });

  test('sharing printers can leave the secrets out', () {
    const p = Printer(name: 'K2', host: 'k2.local', apiKey: 'key', relayCode: 'PHB1:x');
    final open = importPrinters(exportPrinters([p], secrets: false)).single;
    expect((open.name, open.apiKey, open.relayCode), ('K2', null, null));
    expect(importPrinters(exportPrinters([p])).single.apiKey, 'key');
  });

  test('grams follow the filament settings', () async {
    SharedPreferences.setMockInitialValues({'filamentDiameter': 2.85});
    await settings.load();
    expect(gramsUsed(1000), greaterThan(7.5)); // 2.85 mm: about 7.9 g per metre
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    expect(gramsUsed(1000), closeTo(2.98, 0.05));
  });
}
