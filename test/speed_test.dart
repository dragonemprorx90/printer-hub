import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:printer_hub/file_cache.dart';
import 'package:printer_hub/gcode.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/tools_gcode.dart';
import 'package:printer_hub/ui.dart';

void main() {
  test('GcodeReader finds the same arguments as gcodeParams', () {
    for (final args in [' X10 Y-2.5 E.4 F3000', 'X1Y2', ' x 5\tY+3. Z.25', ' X1 X2', ' X Y- Z1.2.3', ' E12345678901234567890.5', ' E1e3', ' X-0']) {
      final r = GcodeReader(utf8.encode('G1$args'))..nextLine();
      r.readArgs();
      final want = gcodeParams(args);
      for (final k in 'XYZEFIJ'.split('')) {
        expect(r.has(k.codeUnitAt(0)), want.containsKey(k), reason: '$k in "$args"');
        if (want[k] case final v?) expect(r.get(k.codeUnitAt(0)), v, reason: '$k in "$args"');
      }
    }
  });

  test('line positions are bytes, also after a comment with ° in it', () {
    const a = '; 60 °C\nG92 E0\nM83\nG1 X0 Y0 Z0.2\n', b = 'G1 X5 E1\n', c = 'G1 X9 E1';
    final g = parseGcode('$a$b$c');
    final at = utf8.encode(a).length;
    expect(g.lineEnds, [at + b.length, at + b.length + c.length]);
    expect(analyzeGcode('$a$b$c').printMoves, 2);
  });

  test('the cache keeps files, and drops the oldest when full', () async {
    final tmp = await Directory.systemTemp.createTemp('cache');
    FileCache.dir = tmp;
    FileCache.maxBytes = 400;
    addTearDown(() {
      FileCache.dir = null;
      FileCache.maxBytes = 1 << 30;
      tmp.deleteSync(recursive: true);
    });
    expect(await FileCache.get('a'), isNull);
    for (final k in ['a', 'b', 'c', 'd', 'e']) {
      await FileCache.put(k, List.filled(95, k.codeUnitAt(0)));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await FileCache.put('big', Uint8List(101));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await FileCache.get('a'), isNull);
    expect(await FileCache.get('big'), isNull);
    expect((await FileCache.get('e'))!.first, 'e'.codeUnitAt(0));
  });

  test('reads go through the compressed web server, and back when it fails', () async {
    final asked = <String>[];
    var up = true, gzipped = true;
    final c = WebServerClient('p', MockClient((r) async {
      asked.add('${r.method} ${r.url.port}');
      if (r.url.port == 80 && !up) throw http.ClientException('gone');
      return http.Response('{"result": []}', 200, headers: {if (r.url.port == 80 && gzipped) 'content-encoding': 'gzip'});
    }));
    final u = Uri.parse('http://p:7125/server/files/list');
    gzipped = false;
    await c.probe({});
    expect(c.on, isFalse);
    gzipped = true;
    await c.probe({});
    expect(c.on, isTrue);
    asked.clear();
    await c.get(u);
    await c.post(u); // only reads take the other way
    up = false;
    await c.get(u);
    await c.get(u);
    expect(asked, ['GET 80', 'POST 7125', 'GET 80', 'GET 7125', 'GET 7125']);
  });

  testWidgets('Keep builds again only when its value changes', (t) async {
    var builds = 0;
    Future<void> show(int v) => t.pumpWidget(Keep(v, (_) {
      builds++;
      return Text('$v', textDirection: TextDirection.ltr);
    }));
    await show(1);
    await show(1);
    expect(builds, 1);
    await show(2);
    expect(builds, 2);
    expect(find.text('2'), findsOneWidget);
  });

  test('an unchanged folder is not asked for again', () async {
    var lists = 0;
    HttpOverrides.global = null; // the widget test below blocks real requests
    final server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((r) {
      lists++;
      r.response
        ..write('{"result": {"dirs": [], "files": [{"filename": "a.gcode", "size": 1, "modified": 1}]}}')
        ..close();
    });
    final c = MoonrakerClient(host: '127.0.0.1', port: server.port);
    expect((await c.directoryIfChanged('')).$2.single.path, 'a.gcode');
    await c.directoryIfChanged('');
    expect(lists, 1);
    await c.directory(''); // Refresh always asks
    expect(lists, 2);
    c.dispose();
    await server.close(force: true);
  });
}
