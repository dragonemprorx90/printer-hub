import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'moonraker.dart';
import 'settings.dart';

/// Port the Mac app listens on for OrcaSlicer (127.0.0.1 only).
const kOrcaPort = 7126;

/// One upload from the slicer.
typedef OrcaUpload = ({String name, Uint8List bytes, bool print, String? printer});

/// Parts of a multipart/form-data body: field name -> (filename, bytes).
Map<String, (String?, Uint8List)> parseMultipart(Uint8List body, String boundary) {
  final out = <String, (String?, Uint8List)>{};
  final delim = ascii.encode('--$boundary');
  int find(List<int> pat, int from) {
    outer:
    for (var i = from; i <= body.length - pat.length; i++) {
      for (var j = 0; j < pat.length; j++) {
        if (body[i + j] != pat[j]) continue outer;
      }
      return i;
    }
    return -1;
  }

  var at = find(delim, 0);
  while (at >= 0) {
    final start = at + delim.length;
    if (start + 2 <= body.length && body[start] == 45 && body[start + 1] == 45) break; // "--" = end
    final headEnd = find(const [13, 10, 13, 10], start);
    if (headEnd < 0) break;
    final head = latin1.decode(body.sublist(start, headEnd));
    final next = find(delim, headEnd + 4);
    if (next < 0) break;
    final data = body.sublist(headEnd + 4, next - 2); // drop the CRLF before the delimiter
    final name = RegExp(r'name="([^"]*)"').firstMatch(head)?[1];
    final file = RegExp(r'filename="([^"]*)"').firstMatch(head)?[1];
    if (name != null) out[name] = (file, Uint8List.fromList(data));
    at = next;
  }
  return out;
}

/// Keeps every printer's existing port; gives new ones the lowest free port
/// from [base]. Ports of removed printers stay reserved so they are never
/// handed to a different printer that Orca might still have saved.
Map<String, int> assignProxyPorts(Map<String, int> saved, List<String> keys, int base) {
  final out = {...saved};
  for (final k in keys) {
    if (out.containsKey(k)) continue;
    var p = base;
    while (out.containsValue(p)) {
      p++;
    }
    out[k] = p;
  }
  return out;
}

/// [preset] (an Orca printer preset's JSON) pointed at Printer Hub: when its
/// `print_host` is one of your printers' own address (key `host:port`, as
/// [proxies] lists them), it becomes that printer's local Printer Hub address,
/// so Orca reaches the printer through the app (at home or over the relay).
/// Null when the preset is not one of your printers or already goes through
/// Printer Hub.
Map<String, dynamic>? orcaPresetViaHub(Map<String, dynamic> preset, Map<String, int> proxies) {
  final raw = '${preset['print_host'] ?? ''}'.trim();
  if (raw.isEmpty) return null;
  // host[:port], without a scheme or path. Read by hand: Uri drops a port that is the scheme's default (:80).
  final m = RegExp(r'^(?:[a-z]+://)?([^/:]+)(?::(\d+))?', caseSensitive: false).firstMatch(raw);
  if (m == null) return null;
  final port = int.tryParse(m[2] ?? '') ?? int.tryParse('${preset['printhost_port'] ?? ''}') ?? 7125;
  final proxy = proxies['${m[1]}:$port'];
  if (proxy == null) return null;
  return {...preset, 'print_host': '127.0.0.1:$proxy', 'printhost_port': '$proxy'};
}

/// Points OrcaSlicer's saved printer presets (in [dir], its user machine
/// folder) at Printer Hub's per-printer addresses. Returns the preset files it
/// changed. Orca reads them when it starts.
Future<List<String>> pointOrcaAtHub(Directory dir, Map<String, int> proxies) async {
  final changed = <String>[];
  if (!await dir.exists()) return changed;
  await for (final f in dir.list()) {
    if (f is! File || !f.path.endsWith('.json')) continue;
    try {
      final preset = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final next = orcaPresetViaHub(preset, proxies);
      if (next == null) continue;
      await f.writeAsString(const JsonEncoder.withIndent('    ').convert(next));
      changed.add(f.path);
    } catch (_) {} // not a preset we can read: leave it as it is
  }
  return changed;
}

/// OrcaSlicer's own printer presets on this Mac.
Directory? orcaMachineDir() {
  final home = Platform.environment['HOME'];
  // Never the real Orca under `flutter test`.
  if (!Platform.isMacOS || home == null || Platform.environment.containsKey('FLUTTER_TEST')) return null;
  return Directory('$home/Library/Application Support/OrcaSlicer/user/default/machine');
}

/// What Orca calls this printer: preset model words and its printer agent.
Map<String, String> orcaModel(MoonrakerClient c) {
  final s = c.status;
  if (c.isSnapmaker) return {'model': 'Snapmaker U1', 'agent': 'snapmaker', 'host_type': 'moonraker'};
  if (s.raw.containsKey('box') || s.raw.containsKey(PrinterStatus.chamberHeaters.first)) {
    final x = s.axisMax.first;
    final model = x >= 340 ? 'K2 Plus' : x >= 290 ? 'K2 Pro' : 'K2';
    // Through the Printer Hub proxy only Moonraker is reachable (not Creality's
    // port 9999), and Orca's Moonraker agent reads the CFS from Moonraker itself.
    return {'model': 'Creality $model', 'agent': 'moonraker', 'host_type': 'moonraker'};
  }
  return {'model': '', 'agent': 'moonraker', 'host_type': 'moonraker'};
}

/// "K2 Plus" -> "k2-plus", so Orca can target one printer with
/// http://127.0.0.1:7126/k2-plus
String printerSlug(String name) =>
    name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');

/// A tiny OctoPrint-compatible server, so OrcaSlicer's "physical printer"
/// (host type Octo/Klipper) can send to Printer Hub, which then picks the
/// printer, uploads (at home or through the relay) and opens print setup.
class OrcaLink {
  final void Function(OrcaUpload) onUpload;
  final List<Printer> Function() printers;
  final int port;
  HttpServer? _server;
  final _proxies = <String, HttpServer>{}; // printer key -> its local Moonraker

  /// Saved printer -> port map. Orca stores the port in its printer preset, so
  /// a printer must keep its port for good (never by list position: a port
  /// that moved to another printer would send prints to the wrong machine).
  final Map<String, int> Function() loadPorts;
  final void Function(Map<String, int>) savePorts;

  OrcaLink({
    required this.onUpload,
    required this.printers,
    this.port = kOrcaPort,
    Map<String, int> Function()? loadPorts,
    void Function(Map<String, int>)? savePorts,
  })  : loadPorts = loadPorts ??
            (() => Map<String, int>.from(jsonDecode(settings.text('orcaProxyPorts', '{}')) as Map)),
        savePorts = savePorts ?? ((m) => settings.setText('orcaProxyPorts', jsonEncode(m)));

  bool get running => _server != null;

  Future<void> start() async {
    if (_server != null) return;
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _server!.listen(_handle, onError: (_) {});
    await _ensureProxies();
    // Orca's printers go through Printer Hub, not straight to the printers' IPs.
    final dir = orcaMachineDir();
    if (dir != null) {
      await pointOrcaAtHub(dir, {for (final e in _proxies.entries) e.key: e.value.port});
    }
  }

  /// One local Moonraker per printer, so OrcaSlicer's own printer agents
  /// (device page, filament sync, printing) reach it through Printer Hub, at
  /// home or through the relay from anywhere. New printers get one on demand.
  Future<void> _ensureProxies() async {
    final ports = assignProxyPorts(loadPorts(), [for (final p in printers()) p.key], port + 4);
    savePorts(ports);
    for (final p in printers()) {
      if (_proxies.containsKey(p.key)) continue;
      try {
        final key = p.key;
        final s = await HttpServer.bind(InternetAddress.loopbackIPv4, ports[key]!);
        // Look the printer up per request, so an edited printer is followed.
        s.listen((r) {
          final now = printers().where((x) => x.key == key).firstOrNull;
          now == null ? (r.response..statusCode = 404).close() : _proxy(now, r);
        }, onError: (_) {});
        _proxies[key] = s;
      } catch (_) {} // port taken: that printer just has no Orca proxy
    }
  }

  int? proxyPort(Printer p) => _proxies[p.key]?.port;

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
    for (final s in _proxies.values) {
      await s.close(force: true);
    }
    _proxies.clear();
  }

  Future<void> _proxy(Printer p, HttpRequest req) async {
    final res = req.response;
    try {
      if (req.headers.value('origin') != null) {
        res.statusCode = 403;
        return await res.close();
      }
      final c = clientFor(p);
      if (req.uri.path == '/websocket' && WebSocketTransformer.isUpgradeRequest(req)) {
        final ws = await WebSocketTransformer.upgrade(req);
        final (stream, send, close) = await c.openSocket();
        final sub = stream.listen(ws.add, onDone: () => ws.close());
        ws.listen((m) => send('$m'), onDone: () {
          sub.cancel();
          close();
        });
        return;
      }
      final body = await req
          .fold<BytesBuilder>(BytesBuilder(copy: false), (a, c) => a..add(c))
          .then((x) => x.takeBytes());
      final headers = <String, String>{};
      req.headers.forEach((k, v) => headers[k] = v.join(','));
      final r = await c.forward(req.method, req.uri.toString(), headers, body);
      res.statusCode = r.statusCode;
      final ct = r.headers['content-type'];
      if (ct != null) res.headers.set('content-type', ct);
      await res.addStream(r.stream);
      await res.close();
    } catch (e) {
      try {
        res.statusCode = 502;
        res.write('$e');
        await res.close();
      } catch (_) {}
    }
  }

  Future<void> _handle(HttpRequest req) async {
    final res = req.response;
    void json(int code, Object body) {
      res
        ..statusCode = code
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(body));
    }

    try {
      // Browsers send Origin on cross-site requests; Orca doesn't.
      // Refusing those stops a web page from poking 127.0.0.1.
      if (req.headers.value('origin') != null) return json(403, {'error': 'browser requests not allowed'});
      // Optional printer slug before /api: /k2-plus/api/files/local
      final seg = req.uri.pathSegments;
      final api = seg.indexOf('api');
      final slug = api > 0 ? seg[api - 1] : null;
      final path = api >= 0 ? '/${seg.sublist(api).join('/')}' : req.uri.path;

      if (path == '/api/version' || path == '/api/server') {
        json(200, {'api': '0.1', 'server': '1.9.0', 'text': 'OctoPrint 1.9.0 (Printer Hub)'});
      } else if (path == '/api/files/local' && req.method == 'POST') {
        final b = RegExp(r'boundary=("?)([^";]+)\1').firstMatch(req.headers.value('content-type') ?? '')?[2];
        if (b == null) return json(400, {'error': 'expected multipart/form-data'});
        final body = await req
            .fold<BytesBuilder>(BytesBuilder(copy: false), (a, c) => a..add(c))
            .then((x) => x.takeBytes());
        final parts = parseMultipart(body, b);
        final file = parts['file'];
        if (file == null || file.$1 == null) return json(400, {'error': 'no file'});
        final print = utf8.decode(parts['print']?.$2 ?? const []).trim() == 'true';
        final name = file.$1!.split(RegExp(r'[\\/]')).last;
        onUpload((name: name, bytes: file.$2, print: print, printer: slug));
        json(201, {
          'done': true,
          'files': {
            'local': {'name': name, 'origin': 'local'},
          },
        });
      } else {
        json(404, {'error': 'not found'});
      }
    } catch (e) {
      json(500, {'error': '$e'});
    } finally {
      await res.close();
    }
  }
}
