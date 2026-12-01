import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/moonraker.dart';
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
}
