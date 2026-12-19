import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_link/hub_link.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'file_cache.dart';
import 'relay.dart';

/// A saved printer. Persisted as JSON in shared_preferences.
class Printer {
  final String name, host;
  final int port;
  final String? apiKey, cameraUrl;

  /// Pairing code from the home bridge ("PHB1:…"), for access from anywhere.
  final String? relayCode;

  /// Which way to reach the printer, see [Connection].
  final Connection connection;

  /// The slicer container's own address ("100.85.247.10:7070"), reached
  /// directly (LAN, Tailscale) instead of through the relay. Optional.
  final String? slicerUrl;

  const Printer({
    required this.name,
    required this.host,
    this.port = 7125,
    this.apiKey,
    this.cameraUrl,
    this.relayCode,
    this.connection = Connection.auto,
    this.slicerUrl,
  });

  String get key => '$host:$port';

  Map<String, dynamic> toJson() => {
        'name': name,
        'host': host,
        'port': port,
        'apiKey': apiKey,
        'cameraUrl': cameraUrl,
        'relayCode': relayCode,
        'connection': connection.name,
        'slicerUrl': slicerUrl,
      };

  factory Printer.fromJson(Map<String, dynamic> j) => Printer(
        name: j['name'],
        host: j['host'],
        port: j['port'] ?? 7125,
        apiKey: j['apiKey'],
        cameraUrl: j['cameraUrl'],
        relayCode: j['relayCode'],
        connection: Connection.values.asNameMap()[j['connection']] ?? Connection.auto,
        slicerUrl: j['slicerUrl'],
      );
}

/// How the app reaches a printer (and its slicer).
enum Connection {
  /// The printer's own address first (home network, or a Tailscale route to
  /// it); the home bridge's relay when that doesn't answer.
  auto('Direct first, then remote access'),

  /// Only the printer's own address: never the relay.
  direct('Direct only (home network or Tailscale)'),

  /// Always through the home bridge's relay, even at home.
  relay('Remote access only');

  final String label;
  const Connection(this.label);
}

/// "host:port" (or a URL) of a slicer as an http base URI; null if empty.
Uri? slicerBase(String? s) {
  s = s?.trim();
  if (s == null || s.isEmpty) return null;
  final u = Uri.tryParse(s.contains('://') ? s : 'http://$s');
  if (u == null || u.host.isEmpty) return null;
  return Uri(scheme: u.scheme, host: u.host, port: u.hasPort ? u.port : 7070);
}

/// Sends the slicer API's requests (any host) to the slicer at [base].
class DirectSlicerClient extends http.BaseClient {
  final Uri base;
  final _c = http.Client();
  DirectSlicerClient(this.base);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) {
    final req = http.Request(r.method, r.url.replace(scheme: base.scheme, host: base.host, port: base.port))
      ..headers.addAll(r.headers)
      ..followRedirects = r.followRedirects;
    if (r is http.Request) req.bodyBytes = r.bodyBytes;
    return _c.send(req);
  }

  @override
  void close() => _c.close();
}

/// Sends GETs for [host]:7125 to the printer's own web server on port 80 once
/// [probe] has seen it answer compressed: the same Moonraker, about a third of
/// the bytes. On a printer with weak Wi-Fi that is most of the waiting.
class WebServerClient extends http.BaseClient {
  final String host;
  final http.Client _c;
  bool on = false;
  WebServerClient(this.host, [http.Client? inner]) : _c = inner ?? http.Client();

  Future<void> probe(Map<String, String> headers) async {
    try {
      final r = await _c
          .get(Uri(scheme: 'http', host: host, path: '/server/files/list', query: 'root=config'), headers: headers)
          .timeout(const Duration(seconds: 5));
      on = r.statusCode == 200 && r.headers['content-encoding'] == 'gzip' && r.body.startsWith('{"result"');
    } catch (_) {}
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) async {
    if (on && r is http.Request && r.method == 'GET' && r.url.host == host && r.url.port == 7125) {
      try {
        final res = await _c.send(http.Request('GET', r.url.replace(port: 80))..headers.addAll(r.headers));
        if (res.statusCode < 500) return res;
        res.stream.drain<void>().ignore();
      } catch (_) {
        on = false; // the web server is gone: straight to Moonraker from now on
      }
    }
    return _c.send(r);
  }

  @override
  void close() => _c.close();
}

/// ponytail: one long-lived client per printer, shared by the printer list
/// and the printer screen. Fine for a handful of printers on a LAN.
final _clients = <String, MoonrakerClient>{};

MoonrakerClient clientFor(Printer p) => _clients.putIfAbsent(
      p.key,
      () => MoonrakerClient(
          host: p.host,
          port: p.port,
          apiKey: p.apiKey,
          relayCode: p.relayCode,
          connection: p.connection,
          slicerUrl: p.slicerUrl)
        ..connect(),
    )..applyPartsLater(p.key);

extension on MoonrakerClient {
  /// Loads the saved Printer parts setup once and applies it if there is one.
  void applyPartsLater(String key) {
    if (_partsLoaded.add(key)) {
      PartsSetup.load(key).then((p) {
        if (!p.isEmpty) applyParts(p);
      });
    }
  }
}

final _partsLoaded = <String>{};

void dropClient(Printer p) {
  _partsLoaded.remove(p.key);
  _clients.remove(p.key)?.dispose();
}

class MoonrakerError implements Exception {
  final String message;
  MoonrakerError(this.message);
  @override
  String toString() => message;
}

/// One filament slot in a Creality CFS box.
class CfsSlot {
  final String label; // e.g. "1A"
  final int? color; // ARGB, null when the slot is empty
  final String material; // raw Creality material code
  final double? remain; // only RFID spools report this
  final String? lane; // AFC lane name (U1), editable
  final int? spoolId; // Spoolman spool linked to the lane
  CfsSlot(this.label, this.color, this.material, [this.remain, this.lane, this.spoolId]);
  bool get empty => color == null;
}

class CfsBox {
  final String name;
  final double? temperature, humidity;
  final List<CfsSlot> slots;
  CfsBox(this.name, this.temperature, this.humidity, this.slots);
}

/// CFS reports colours as "0RRGGBB"; "-1" means no filament.
int? parseCfsColor(dynamic v) {
  final s = '$v';
  if (s == '-1' || s.length < 6) return null;
  final n = int.tryParse(s.substring(s.length - 6), radix: 16);
  return n == null ? null : 0xFF000000 | n;
}

/// Bridge snapshots ("stem__epoch__kind.jpg") for a history job: same file,
/// started within 3 minutes of the job.
List<String> snapshotsFor(PrintJob job, List<String> files) {
  final stem = job.filename
      .split('/')
      .last
      .replaceAll(RegExp(r'\.gcode$', caseSensitive: false), '')
      .replaceAll(RegExp(r'[^\w.-]+'), '_');
  final t = job.start.millisecondsSinceEpoch ~/ 1000;
  return [
    for (final f in files)
      if (RegExp(r'^(.*)__(\d+)__(\w+)\.jpg$').firstMatch(f) case final m?
          when m[1] == stem && (int.parse(m[2]!) - t).abs() < 180)
        f,
  ]..sort((a, b) => _snapOrder(a).compareTo(_snapOrder(b)));
}

/// first, then timed pictures in order, then end.
num _snapOrder(String f) {
  final kind = f.split('__').last.replaceAll('.jpg', '');
  return kind == 'first' ? -1 : kind == 'end' ? double.infinity : int.tryParse(kind.substring(1)) ?? 0;
}

/// Spool IDs Moonraker's Spoolman integration put in a history job.
List<int> jobSpoolIds(Map job) => [
      for (final a in (job['auxiliary_data'] as List?) ?? const [])
        if (a is Map && a['name'] == 'spool_ids')
          for (final id in (a['value'] as List?) ?? const [])
            if (id is num) id.toInt(),
    ];

/// 93784 s -> "1 d 2 h".
String fmtUptime(num secs) {
  final d = secs ~/ 86400, h = (secs % 86400) ~/ 3600, m = (secs % 3600) ~/ 60;
  return d > 0 ? '$d d $h h' : h > 0 ? '$h h $m min' : '$m min';
}

double? _num(dynamic v) =>
    v is num ? v.toDouble() : double.tryParse('${v ?? ''}');

class FanInfo {
  final String object; // "fan", "output_pin fanN", "fan_generic X" or the filter pin
  final String label;
  final double value; // 0..1
  FanInfo(this.object, this.label, this.value);
}

/// A Spoolman spool.
class Spool {
  final int id;
  final String name, material;
  final int? color; // ARGB
  final double? remaining; // grams
  final double? pricePerKg;
  Spool(this.id, this.name, this.material, this.color, this.remaining, [this.pricePerKg]);

  factory Spool.fromJson(Map<String, dynamic> j) {
    final f = (j['filament'] as Map?) ?? const {};
    final vendor = (f['vendor'] as Map?)?['name'];
    final hex = '${f['color_hex'] ?? ''}';
    return Spool(
      (j['id'] as num).toInt(),
      [vendor, f['name']].whereType<String>().join(' ').trim(),
      '${f['material'] ?? ''}',
      hex.length >= 6 ? parseCfsColor(hex.substring(0, 6)) : null,
      (j['remaining_weight'] as num?)?.toDouble(),
      switch ((j['price'] ?? f['price'], j['initial_weight'] ?? f['weight'])) {
        (final num p, final num w) when w > 0 => p / w * 1000,
        _ => null,
      },
    );
  }
}

/// An object in the current print (Klipper exclude_object).
class PrintObject {
  final String name;
  final List<(double, double)> polygon;
  final (double, double)? center;
  PrintObject(this.name, this.polygon, this.center);
}

class QueuedJob {
  final String id, filename;
  QueuedJob(this.id, this.filename);
}

class PowerDevice {
  final String name;
  final bool on;
  PowerDevice(this.name, this.on);
}

(double, double) _pt(dynamic p) =>
    ((p[0] as num).toDouble(), (p[1] as num).toDouble());

/// Material of a past job: slicer metadata first, else the filename
/// ("Body1_PLA_1h28m.gcode" → PLA).
String? jobMaterial(Map j) {
  final meta = j['metadata'];
  final m = meta is Map ? meta['filament_type'] : null;
  if (m != null && '$m'.trim().isNotEmpty) return '$m'.split(';').first.trim();
  final r = RegExp(r'(?:^|[_\-\s])(PLA|PETG|ABS|ASA|TPU|PA|PC|PVA|HIPS|PET)(?=[_\-+.\s]|$)',
          caseSensitive: false)
      .firstMatch('${j['filename'] ?? ''}');
  return r?.group(1)?.toUpperCase();
}

/// Live snapshot of one printer, built from Moonraker status deltas.
/// How you set up a printer's parts in the app (Printer parts page): which
/// extra temperatures and fans show, what they're called, and which Klipper
/// objects are the chamber heater and sensor. Saved per printer, no code change.
class PartsSetup {
  /// Klipper object -> your name for it ("temperature_sensor mcu_temp" -> "Board").
  final Map<String, String> names;

  /// Objects you removed from the printer page.
  final Set<String> hidden;

  /// Your chamber heater / sensor (a Klipper object), '' for none, null to
  /// let the app guess (K2 chamber_heater, DragonBreath, chamber_temp, cavity).
  final String? chamberHeater, chamberSensor;

  /// Objects you added by name that the app doesn't pick up by itself.
  final List<String> extra;

  const PartsSetup(
      {this.names = const {}, this.hidden = const {}, this.chamberHeater, this.chamberSensor, this.extra = const []});

  String label(String obj, String fallback) {
    final n = names[obj]?.trim();
    return n == null || n.isEmpty ? fallback : n;
  }

  bool get isEmpty =>
      names.isEmpty && hidden.isEmpty && chamberHeater == null && chamberSensor == null && extra.isEmpty;

  PartsSetup copyWith(
          {Map<String, String>? names,
          Set<String>? hidden,
          String? Function()? chamberHeater,
          String? Function()? chamberSensor,
          List<String>? extra}) =>
      PartsSetup(
        names: names ?? this.names,
        hidden: hidden ?? this.hidden,
        chamberHeater: chamberHeater != null ? chamberHeater() : this.chamberHeater,
        chamberSensor: chamberSensor != null ? chamberSensor() : this.chamberSensor,
        extra: extra ?? this.extra,
      );

  Map<String, dynamic> toJson() => {
        if (names.isNotEmpty) 'names': names,
        if (hidden.isNotEmpty) 'hidden': hidden.toList(),
        'chamberHeater': ?chamberHeater,
        'chamberSensor': ?chamberSensor,
        if (extra.isNotEmpty) 'extra': extra,
      };

  factory PartsSetup.fromJson(Map<String, dynamic> j) => PartsSetup(
        names: {for (final e in ((j['names'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
        hidden: {for (final h in (j['hidden'] as List?) ?? const []) '$h'},
        chamberHeater: j['chamberHeater'] as String?,
        chamberSensor: j['chamberSensor'] as String?,
        extra: [for (final x in (j['extra'] as List?) ?? const []) '$x'],
      );

  static String prefKey(String printerKey) => 'parts:$printerKey';

  static Future<PartsSetup> load(String printerKey) async {
    try {
      final v = (await SharedPreferences.getInstance()).getString(prefKey(printerKey));
      return v == null ? const PartsSetup() : PartsSetup.fromJson(jsonDecode(v) as Map<String, dynamic>);
    } catch (_) {
      return const PartsSetup();
    }
  }

  Future<void> save(String printerKey) async {
    final p = await SharedPreferences.getInstance();
    isEmpty ? await p.remove(prefKey(printerKey)) : await p.setString(prefKey(printerKey), jsonEncode(toJson()));
  }
}

class PrinterStatus {
  final raw = <String, Map<String, dynamic>>{};
  bool online = false;

  /// Your setup of this printer's parts (Printer parts page).
  PartsSetup parts = const PartsSetup();

  /// A pen plotter (Neptune): no temps, filament or slicing; see plotter_page.dart.
  bool plotter = false;
  static const plotLed = 'led LED_Light';

  /// Klipper itself: ready, startup, shutdown or error.
  String get klippy => '${_f('webhooks', 'state') ?? 'ready'}';
  String? get klippyMessage => _f('webhooks', 'state_message') as String?;
  bool get homed => homedAxes.contains('x') && homedAxes.contains('y') && homedAxes.contains('z');

  /// Where the head really is (toolhead, not the G-code position with offsets).
  List<double> get toolPosition =>
      ((_f('toolhead', 'position') as List?) ?? const []).map((e) => (e as num).toDouble()).toList();

  /// Where the head really is now (motion_report, at home), else where Klipper's
  /// queued moves take it (toolhead.position runs ahead of the real head).
  List<double> get headPosition {
    final live = _f('motion_report', 'live_position') as List?;
    if (live != null && live.length >= 3) return live.map((e) => (e as num).toDouble()).toList();
    return toolPosition;
  }

  /// The pad's saved plot settings (plot_zdown, plot_ox, plot_oy, plot_lift).
  Map<String, dynamic> get plotVars =>
      Map<String, dynamic>.from((_f('save_variables', 'variables') as Map?) ?? const {});
  bool get plotLight =>
      ((_f(plotLed, 'color_data') as List?) ?? const []).any((c) => c is List && c.any((v) => (v as num) > 0));

  /// The home bridge's failure detector on this print (`printer_hub/
  /// failure_watch`): level (smoothed score), failing. Null without one.
  Map<String, dynamic>? failure;

  /// [failure] when it is current: written in the last 2 minutes for this file.
  Map<String, dynamic>? get failureWatch {
    final f = failure;
    if (f == null || (state != 'printing' && state != 'paused')) return null;
    final at = (f['at'] as num?)?.toInt() ?? 0;
    if (DateTime.now().millisecondsSinceEpoch ~/ 1000 - at > 120) return null;
    if ('${f['file']}' != '${_f('print_stats', 'filename') ?? ''}') return null;
    return f;
  }

  /// K2 chamber heater, or a DragonBreath heater added to Klipper (U1).
  static const chamberHeaters = ['heater_generic chamber_heater', 'heater_generic dragonbreath'];
  static const chamberSensors = ['temperature_sensor chamber_temp', 'temperature_sensor cavity'];
  /// Filament run-out sensors: (name, filament detected, sensor enabled).
  List<(String, bool, bool)> get filamentSensors => [
        for (final k in raw.keys.toList()..sort())
          if (k.startsWith('filament_switch_sensor ') || k.startsWith('filament_motion_sensor '))
            (k.substring(k.indexOf(' ') + 1), raw[k]?['filament_detected'] == true, raw[k]?['enabled'] != false),
      ];

  /// Temperatures not shown as gauges (host, MCU, extra fans and heaters):
  /// (name, °C, target or null).
  List<(String, double, double?)> get otherTemps => [
        for (final k in raw.keys.toList()..sort())
          if (isExtraTemp(k) &&
              k != chamberHeater &&
              k != chamberSensor &&
              !(parts.chamberHeater == null && chamberHeaters.contains(k)) &&
              !(parts.chamberSensor == null && chamberSensors.contains(k)) &&
              !parts.hidden.contains(k) &&
              raw[k]?['temperature'] is num)
            (
              parts.label(k, k.substring(k.indexOf(' ') + 1).replaceAll('_', ' ')),
              (raw[k]!['temperature'] as num).toDouble(),
              (raw[k]?['target'] as num?)?.toDouble(),
            ),
      ];

  /// A Klipper object that is an extra temperature (sensor, temperature fan, generic heater).
  static bool isExtraTemp(String k) =>
      k.startsWith('temperature_sensor ') || k.startsWith('temperature_fan ') || k.startsWith('heater_generic ');

  String _first(List<String> keys) =>
      keys.firstWhere(raw.containsKey, orElse: () => keys.first);
  // Your choice from the Printer parts page wins ('' = none); otherwise the known names.
  String get chamberHeater => parts.chamberHeater ?? _first(chamberHeaters);
  String get chamberSensor => parts.chamberSensor ?? _first(chamberSensors);
  static const dragonFilter = 'output_pin dragonbreath_filter';
  static const _fanLabels = {
    'fan0': 'Part cooling',
    'cavity_fan': 'Cavity',
    'exhaust_fan': 'Exhaust',
    'circulation_fan': 'Circulation',
    'e1_fan': 'Part cooling T1',
    'e2_fan': 'Part cooling T2',
    'e3_fan': 'Part cooling T3',
    'fan1': 'Auxiliary',
    'fan2': 'Chamber exhaust',
  };

  /// Merge a status delta (only changed fields are present).
  void applyDelta(Map<String, dynamic> status) {
    status.forEach((k, v) {
      if (v is Map) (raw[k] ??= {}).addAll(Map<String, dynamic>.from(v));
    });
  }

  dynamic _f(String o, String f) => raw[o]?[f];
  double _d(String o, String f) => (_f(o, f) as num?)?.toDouble() ?? 0;

  String get state => (_f('print_stats', 'state') ?? 'standby').toString();
  String? get message {
    final m = _f('display_status', 'message') ?? _f('print_stats', 'message');
    return (m == null || m == '') ? null : '$m';
  }

  double get hotend => _d('extruder', 'temperature');
  double get hotendTarget => _d('extruder', 'target');
  double get bed => _d('heater_bed', 'temperature');
  double get bedTarget => _d('heater_bed', 'target');

  bool get hasChamber =>
      raw.containsKey(chamberHeater) || raw.containsKey(chamberSensor);
  bool get chamberHeatable => raw.containsKey(chamberHeater);
  double get chamber => raw.containsKey(chamberHeater)
      ? _d(chamberHeater, 'temperature')
      : _d(chamberSensor, 'temperature');
  double get chamberTarget => _d(chamberHeater, 'target');

  double get progress {
    final v = _f('virtual_sdcard', 'progress') ?? _f('display_status', 'progress');
    return (v as num?)?.toDouble() ?? 0;
  }

  String? get filename {
    final f = _f('print_stats', 'filename');
    return (f == null || f == '') ? null : '$f';
  }

  double get printDuration => _d('print_stats', 'print_duration');
  double get filamentUsed => _d('print_stats', 'filament_used');
  int? get currentLayer =>
      ((_f('print_stats', 'info') as Map?)?['current_layer'] as num?)?.toInt();
  int? get totalLayers =>
      ((_f('print_stats', 'info') as Map?)?['total_layer'] as num?)?.toInt();

  /// The current job's file metadata (slicer estimate, gcode byte range),
  /// fetched by the client when the filename changes.
  String? jobFile;
  Map<String, dynamic> jobMeta = const {};

  /// Bytes of the job file the printer has read (null when not printing from a file).
  int? get filePosition => (_f('virtual_sdcard', 'file_position') as num?)?.toInt();

  /// Progress through the gcode itself, skipping the header and thumbnails.
  double get fileProgress {
    final pos = _f('virtual_sdcard', 'file_position') as num?;
    final a = jobMeta['gcode_start_byte'] as num?, b = jobMeta['gcode_end_byte'] as num?;
    if (pos == null || pos <= 0 || a == null || b == null || b <= a) return progress;
    return ((pos - a) / (b - a)).clamp(0.0, 1.0).toDouble();
  }

  /// Seconds left. Extrapolating elapsed time alone is far off early on
  /// (heat-up, slow first layer), so blend it with the slicer's estimate:
  /// trust the slicer at the start and the measured pace near the end.
  /// Real time ÷ slicer estimate on this printer's recent prints (1 until
  /// History has loaded): the slicer part of [eta] is scaled by it.
  double etaFactor = 1;

  double? get eta {
    final p = fileProgress, d = printDuration;
    final est = (jobMeta['estimated_time'] as num?)?.toDouble();
    final slicer = est != null && est > 0 ? est * etaFactor * (1 - p) : null;
    final pace = p > 0.005 && d > 0 ? d / p - d : null;
    if (slicer == null || pace == null) return pace ?? (d > 0 ? slicer : null);
    return slicer * (1 - p) + pace * p;
  }

  /// Toolhead speed (mm/s) and volumetric flow (mm³/s, 1.75 mm filament)
  /// right now; null without motion_report (or away from home).
  double? get liveSpeed => (_f('motion_report', 'live_velocity') as num?)?.toDouble();
  /// Live volumetric flow (mm³/s) for filament of [diameter] mm.
  double? flowFor(double diameter) {
    final e = (_f('motion_report', 'live_extruder_velocity') as num?)?.toDouble();
    return e == null ? null : e * math.pi * diameter * diameter / 4;
  }

  /// [flowFor] 1.75 mm filament.
  double? get liveFlow => flowFor(1.75);

  /// Print volume (x, y, z in mm) from Klipper's axis limits, or null.
  List<double>? get buildVolume {
    final hi = _f('toolhead', 'axis_maximum'), lo = _f('toolhead', 'axis_minimum');
    if (hi is! List || lo is! List || hi.length < 3 || lo.length < 3) return null;
    // Negative minimums are off the plate (wipe or purge areas): count from 0.
    return [for (var i = 0; i < 3; i++) (hi[i] as num).toDouble() - math.max(0.0, (lo[i] as num).toDouble())];
  }

  double get speedFactor =>
      (_f('gcode_move', 'speed_factor') as num?)?.toDouble() ?? 1;
  double get flowFactor =>
      (_f('gcode_move', 'extrude_factor') as num?)?.toDouble() ?? 1;
  String get homedAxes => '${_f('toolhead', 'homed_axes') ?? ''}';
  List<double> get position =>
      ((_f('gcode_move', 'gcode_position') as List?) ?? const [])
          .map((e) => (e as num).toDouble())
          .toList();

  /// "extruder", "extruder1", ... (more than one on multi-tool printers).
  List<String> get extruders =>
      raw.keys.where((k) => RegExp(r'^extruder\d*$').hasMatch(k)).toList()
        ..sort();
  double toolTemp(String e) => _d(e, 'temperature');
  double toolTarget(String e) => _d(e, 'target');
  String get activeExtruder => '${_f('toolhead', 'extruder') ?? 'extruder'}';
  double get pressureAdvance => _d(activeExtruder, 'pressure_advance');

  double get zOffset {
    final h = _f('gcode_move', 'homing_origin') as List?;
    return h != null && h.length > 2 ? (h[2] as num).toDouble() : 0;
  }

  List<double> get axisMax =>
      ((_f('toolhead', 'axis_maximum') as List?) ?? const [300, 300, 300])
          .map((e) => (e as num).toDouble())
          .toList();

  List<List<double>> get mesh => [
        for (final row in (_f('bed_mesh', 'probed_matrix') as List?) ?? const [])
          [for (final v in row as List) (v as num).toDouble()],
      ]..removeWhere((r) => r.isEmpty);
  String get meshProfile => '${_f('bed_mesh', 'profile_name') ?? ''}';

  List<PrintObject> get objects => [
        for (final o in (_f('exclude_object', 'objects') as List?) ?? const [])
          PrintObject(
            '${o['name']}',
            [for (final p in (o['polygon'] as List?) ?? const []) _pt(p)],
            o['center'] is List ? _pt(o['center']) : null,
          ),
      ];
  Set<String> get excludedObjects => {
        for (final e
            in (_f('exclude_object', 'excluded_objects') as List?) ?? const [])
          '$e',
      };
  String? get currentObject {
    final c = _f('exclude_object', 'current_object');
    return c == null ? null : '$c';
  }

  List<FanInfo> get fans {
    final out = <FanInfo>[];
    if (raw['fan'] != null && !parts.hidden.contains('fan')) {
      out.add(FanInfo('fan', parts.label('fan', 'Part cooling'), _d('fan', 'speed')));
    }
    final pins = raw.keys.where((k) => k.startsWith('output_pin fan')).toList()
      ..sort();
    for (final k in pins) {
      if (parts.hidden.contains(k)) continue;
      final pin = k.substring('output_pin '.length);
      out.add(FanInfo(k, parts.label(k, _fanLabels[pin] ?? pin), _d(k, 'value')));
    }
    final generic = raw.keys.where((k) => k.startsWith('fan_generic ')).toList()
      ..sort();
    for (final k in generic) {
      if (parts.hidden.contains(k)) continue;
      final name = k.substring('fan_generic '.length);
      out.add(FanInfo(k, parts.label(k, _fanLabels[name] ?? name), _d(k, 'speed')));
    }
    if (raw.containsKey(dragonFilter)) {
      out.add(FanInfo(dragonFilter, 'Heater filter', _d(dragonFilter, 'value')));
    }
    return out;
  }

  /// Klipper `[led]` the U1 uses for its cavity light (white channel).
  static const cavityLed = 'led cavity_led';

  /// DragonBreath heater state from its Klipper module (U1), or null.
  Map<String, dynamic>? get dragon => raw['dragonbreath'];

  bool? get led {
    final v = _f('output_pin LED', 'value');
    if (v != null) return (v as num) > 0;
    final c = _f(cavityLed, 'color_data') as List?;
    if (c == null || c.isEmpty) return null;
    return (c.first as List).any((x) => (x as num) > 0);
  }

  /// Creality Filament System boxes that are connected.
  List<CfsBox> get cfs {
    final b = raw['box'];
    final out = <CfsBox>[];
    for (var i = 1; i <= 4 && b != null; i++) {
      final t = b['T$i'];
      if (t is! Map || t['state'] != 'connect') continue;
      final colors = (t['color_value'] as List?) ?? const [];
      final mats = (t['material_type'] as List?) ?? const [];
      final rem = (t['remain_len'] as List?) ?? const [];
      double? left(int s) {
        final v = s < rem.length ? _num(rem[s]) : null;
        return v != null && v > 0 ? v : null;
      }

      out.add(CfsBox('CFS $i', _num(t['temperature']),
          _num(t['dry_and_humidity']), [
        for (var s = 0; s < colors.length; s++)
          CfsSlot('$i${String.fromCharCode(65 + s)}', parseCfsColor(colors[s]),
              s < mats.length ? '${mats[s]}' : '', left(s)),
      ]));
    }
    // Snapmaker U1 (extended firmware AFC stub): one lane per toolhead.
    final lanes = raw.keys.where((k) => k.startsWith('AFC_lane ')).toList()..sort();
    if (lanes.isNotEmpty) {
      out.add(CfsBox('Lanes', null, null, [
        for (final k in lanes)
          CfsSlot(
            '${raw[k]!['map'] ?? k.substring(9)}',
            raw[k]!['load'] == true
                ? parseCfsColor('${raw[k]!['color'] ?? ''}'.replaceAll('#', ''))
                : null,
            '${raw[k]!['material'] ?? ''}',
            null,
            k.substring('AFC_lane '.length),
            switch (raw[k]!['spool_id']) { final num n when n > 0 => n.toInt(), _ => null },
          ),
      ]));
    }
    return out;
  }
}

enum ConsoleKind { sent, response, error }

class ConsoleLine {
  final String text;
  final ConsoleKind kind;
  final DateTime time;
  ConsoleLine(this.text, this.kind, [DateTime? t]) : time = t ?? DateTime.now();
}

class GcodeFile {
  final String path;
  final int size;
  final DateTime modified;

  /// From the slicer, when Moonraker sends file details with the list.
  final double? estimate; // seconds
  final String? material;
  final double? grams;
  GcodeFile(this.path, this.size, this.modified, {this.estimate, this.material, this.grams});
  String get name => path.split('/').last;
  String get dir =>
      path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
}

class PrintJob {
  final String filename, status;
  final DateTime start;
  final double duration, filament;
  final bool exists;
  final String? material;
  final List<int> spoolIds; // recorded by Moonraker's Spoolman integration
  final String? id; // Moonraker's job id, for removing it from history
  final double? estimate; // the slicer's estimate (s), from the file's metadata
  PrintJob(this.filename, this.status, this.start, this.duration, this.filament,
      this.exists,
      {this.material, this.spoolIds = const [], this.id, this.estimate});
}

class HistoryTotals {
  final int jobs;
  final double printTime, filament, longest;
  HistoryTotals(this.jobs, this.printTime, this.filament, this.longest);
}

/// Moonraker client: JSON-RPC over WebSocket for live state and control,
/// HTTP for files and history. Works for any Klipper/Moonraker printer
/// (Creality K-series, Snapmaker U1, Voron, ...).
class MoonrakerClient {
  final String host;
  final int port;
  final String? apiKey;

  WebSocketChannel? _ch;
  int _id = 0, _gen = 0;
  final _pending = <int, Completer<dynamic>>{};
  Timer? _reconnect, _resub, _failurePoll;
  bool _closed = false;

  final status = PrinterStatus();
  final _statusCtrl = StreamController<PrinterStatus>.broadcast();
  Stream<PrinterStatus> get stream => _statusCtrl.stream;

  List<String> macros = const [];

  /// Every Klipper object the printer reported (for the Printer parts page).
  List<String> objects = const [];

  /// Use a new parts setup now: shows, hides and renames at once, and asks the
  /// printer for any newly chosen objects. Reads only; sends nothing that moves.
  void applyParts(PartsSetup p) {
    status.parts = p;
    _emit();
    if (status.online) _subscribe();
  }

  /// Every macro, including helpers whose names start with _ ([macros]
  /// leaves those out).
  List<String> allMacros = const [];

  /// Connection attempts that failed in a row (0 while connected).
  int get connectionFailures => _failures;

  /// When the printer was last heard from (null: never in this run).
  DateTime? lastSeen;

  /// Moonraker answers but Klipper isn't ready: Klipper's state ("shutdown",
  /// "error", "startup", "disconnected") and its message. Null otherwise.
  (String, String)? klippy;

  /// Why the printer can't be used right now, for the UI: Klipper's own
  /// message when Moonraker answers, else why the connection failed.
  String? get offlineReason => switch (klippy) {
        (final st, final msg) => msg.isNotEmpty ? msg : klippyLabel(st),
        null => linkError,
      };

  int _klippyGen = 0;

  Future<void> _readKlippy() async {
    final gen = ++_klippyGen; // a newer read wins; older answers are dropped
    (String, String)? got;
    try {
      final i = await _call('printer.info', null, const Duration(seconds: 5));
      got = ('${i['state']}', '${i['state_message'] ?? ''}'.trim());
    } catch (_) {
      try {
        final i = await _call('server.info', null, const Duration(seconds: 5));
        got = ('${i['klippy_state'] ?? 'disconnected'}', 'Moonraker is running, but Klipper isn\'t connected to it.');
      } catch (_) {
        got = null; // Moonraker itself doesn't answer
      }
    }
    if (gen != _klippyGen) return;
    // Klipper is fine (the subscribe failed for another reason), or it came back meanwhile.
    klippy = got?.$1 == 'ready' || status.online ? null : got;
    _emit();
  }

  /// Free and total space where G-code files live, from the last folder read.
  int? diskFree, diskTotal;

  /// Every G-code command the printer accepts (upper case).
  Set<String> commands = const {};

  /// The printer's own one-line help per command and macro (upper case),
  /// without Klipper's generic "G-Code macro" text.
  Map<String, String> commandHelp = const {};

  /// The description of [command] on this printer, or null.
  String? helpFor(String command) => commandHelp[command.toUpperCase()];

  /// A print waiting to start at a set time (kept while the app runs).
  (String, DateTime)? scheduled;
  Timer? _schedTimer;

  final console = <ConsoleLine>[];
  final _consoleCtrl = StreamController<List<ConsoleLine>>.broadcast();
  final _filesCtrl = StreamController<void>.broadcast();

  /// Fires when files change on the printer (an upload from a slicer, a
  /// delete in another app), so open file lists can reload.
  Stream<void> get fileChanges => _filesCtrl.stream;
  Stream<List<ConsoleLine>> get consoleStream => _consoleCtrl.stream;

  static const _wanted = {
    'print_stats',
    'heater_bed',
    'extruder',
    'display_status',
    'virtual_sdcard',
    'toolhead',
    'gcode_move',
    'fan',
    'box',
    'bed_mesh',
    'exclude_object',
    'output_pin LED',
    PrinterStatus.cavityLed,
    ...PrinterStatus.chamberHeaters,
    ...PrinterStatus.chamberSensors,
    PrinterStatus.dragonFilter,
    'dragonbreath',
    // Pen plotter (Neptune): Klipper state, pen settings, the light.
    'webhooks',
    'save_variables',
    PrinterStatus.plotLed,
  };

  /// Set when the printer was paired with a home bridge.
  final PairInfo? relay;
  RelayLink? _link;

  /// Raw Moonraker request for the Orca proxy: LAN at home, relay when away.
  Future<http.StreamedResponse> forward(
      String method, String pathAndQuery, Map<String, String> headers, List<int> body) {
    final req = http.Request(method, Uri.parse('http://$host:$port$pathAndQuery'))..bodyBytes = body;
    for (final k in const ['content-type', 'accept', 'range']) {
      if (headers[k] != null) req.headers[k] = headers[k]!;
    }
    req.headers.addAll(authHeaders);
    return _http.send(req);
  }

  /// An HTTP client for the home bridge's own services (the slicer), and how
  /// to let it go. Straight to [slicerUrl] when it's set and answers (unless
  /// [connection] is relay only); otherwise through the relay, since the app
  /// knows the printer's address, not the NAS's.
  Future<(http.Client, void Function())> bridgeClient() async {
    final direct = connection == Connection.relay ? null : slicerBase(slicerUrl);
    if (direct != null) {
      final c = DirectSlicerClient(direct);
      try {
        final r = await c.get(direct.replace(path: '/slicer/presets')).timeout(const Duration(seconds: 3));
        if (r.statusCode == 200) return (c as http.Client, c.close);
      } catch (_) {}
      c.close();
      if (connection == Connection.direct || relay == null) {
        throw MoonrakerError('The slicer at $slicerUrl doesn\'t answer. Check the address (Edit printer) '
            'and that the slicer listens on it (SLICER_BIND, setup guide "Slicing").');
      }
    }
    final pair = relay;
    if (pair == null || connection == Connection.direct) {
      throw MoonrakerError('Slicing runs on your home bridge. Pair one first (Edit printer → Remote access code), '
          'or set the slicer\'s address for a direct connection.');
    }
    if (viaRelay) return (_http, () {});
    final link = await RelayLink.connect(pair);
    return (RelayHttpClient(link) as http.Client, link.close);
  }

  /// Text from the home bridge itself (`/bridge/info`, `/bridge/log`),
  /// always through the relay: at home the app talks to Moonraker directly.
  Future<String> bridgeText(String path) async {
    final pair = relay;
    if (pair == null) throw MoonrakerError('No home bridge paired with this printer.');
    final RelayLink? link = viaRelay ? null : await RelayLink.connect(pair);
    try {
      final client = link == null ? _http : RelayHttpClient(link);
      final r = await client.get(Uri.parse('http://$host:$port$path')).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) throw MoonrakerError('This bridge is older and can\'t show that. Update it first.');
      return r.body;
    } finally {
      link?.close();
    }
  }

  /// A separate Moonraker websocket (for Orca): direct at home, or its own
  /// relay session when away. Returns (messages, send, close).
  Future<(Stream<String>, void Function(String), void Function())> openSocket() async {
    if (viaRelay && relay != null) {
      final link = await RelayLink.connect(relay!);
      return (link.moonraker, link.sendMoonraker, link.close);
    }
    final q = apiKey != null ? '?token=$apiKey' : '';
    final ch = WebSocketChannel.connect(Uri.parse('ws://$host:$port/websocket$q'));
    await ch.ready;
    return (ch.stream.map((e) => '$e'), (String m) => ch.sink.add(m), () => ch.sink.close());
  }

  /// Round trip to the relay when connected from away.
  Duration? get relayDelay => _link?.rtt;
  void Function(String)? _sendRaw;
  http.Client _http = http.Client();
  Timer? _homeCheck;
  int _failures = 0;

  /// True while connected through the home bridge instead of the LAN.
  bool viaRelay = false;

  /// Why the last connection attempt failed, for the UI.
  String? linkError;

  /// Which way to connect, and the slicer's direct address (see [Printer]).
  final Connection connection;
  final String? slicerUrl;

  MoonrakerClient(
      {required this.host,
      this.port = 7125,
      this.apiKey,
      String? relayCode,
      this.connection = Connection.auto,
      this.slicerUrl})
      : relay = _pairOrNull(relayCode);

  static PairInfo? _pairOrNull(String? code) {
    if (code == null || code.trim().isEmpty) return null;
    try {
      return PairInfo.decode(code);
    } catch (_) {
      return null;
    }
  }

  Map<String, String> get authHeaders =>
      apiKey != null ? {'X-Api-Key': apiKey!} : const {};

  Uri _uri(List<String> segments, [Map<String, String>? query]) => Uri(
        scheme: 'http',
        host: host,
        port: port,
        pathSegments: segments,
        queryParameters: query,
      );

  // --- Connection -----------------------------------------------------------

  void connect() {
    _closed = false;
    _open();
    // At home Moonraker sends something every second (host stats). Silence
    // for 45 s means the link died without saying so (a laptop that slept,
    // Wi-Fi that changed): reconnect. Only the connection; nothing is sent
    // to the printer.
    _stale?.cancel();
    _stale = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_closed || viaRelay || _sendRaw == null || !status.online) return;
      if (lastSeen != null && DateTime.now().difference(lastSeen!) > const Duration(seconds: 45)) reconnect();
    });
  }

  Timer? _stale;

  void _open() => _openAsync();

  /// Tries to connect again now instead of waiting for the next automatic
  /// retry. Only the connection: it sends nothing to the printer.
  void reconnect() {
    if (_closed) return;
    _reconnect?.cancel();
    _failures = 0;
    linkError = null;
    lastSeen = DateTime.now(); // the watchdog waits for this attempt instead of starting another
    _emit(); // the Offline pill goes back to Reconnecting at once
    _open();
  }

  /// Direct on the LAN when the printer answers there; otherwise (when
  /// paired) through the home bridge. While remote, checks once a minute
  /// whether we're home again and switches back.
  Future<void> _openAsync() async {
    final gen = ++_gen;
    _closeTransport();
    try {
      Future<RelayLink>? early;
      var useRelay = relay != null && connection == Connection.relay;
      _freshDirs.clear(); // files may have changed while we weren't listening
      if (relay != null && connection == Connection.auto) {
        // Away from home the direct try runs its full 1.5 s: after a short head
        // start the relay connects next to it. Direct still wins when it answers.
        final lan = _lanReachable();
        final quick = await Future.any([
          lan.then<bool?>((ok) => ok),
          Future<bool?>.delayed(const Duration(milliseconds: 300)),
        ]);
        if (quick == null && gen == _gen && !_closed) early = RelayLink.connect(relay!)..ignore();
        useRelay = !(quick ?? await lan);
      }
      if (!useRelay || gen != _gen || _closed) early?.then((l) => l.close()).ignore();
      // A newer attempt (Retry tapped twice) or close() came in meanwhile.
      if (gen != _gen || _closed) return;
      if (useRelay) {
        final link = await (early ?? RelayLink.connect(relay!));
        if (gen != _gen || _closed) {
          link.close();
          return;
        }
        _link = link;
        viaRelay = true;
        _http = RelayHttpClient(link);
        _sendRaw = link.sendMoonraker;
        link.moonraker.listen(_onMessage);
        link.done.then((why) {
          if (gen != _gen) return;
          linkError = why;
          _scheduleReconnect();
        });
        if (connection == Connection.auto) {
          _homeCheck = Timer.periodic(const Duration(minutes: 1), (_) async {
            if (gen == _gen && await _lanReachable()) _open();
          });
        }
      } else {
        viaRelay = false;
        if (port == 7125) {
          final web = WebServerClient(host);
          _http = web;
          web.probe(authHeaders);
        } else {
          _http = http.Client();
        }
        final q = apiKey != null ? '?token=$apiKey' : '';
        final ch = WebSocketChannel.connect(Uri.parse('ws://$host:$port/websocket$q'));
        _ch = ch;
        // A refused handshake fails `ready` too; keep the reason for the UI
        // (the stream's onError below schedules the retry).
        ch.ready.then((_) {}, onError: (Object e) {
          if (gen == _gen) linkError = linkReason(e);
        });
        _sendRaw = ch.sink.add;
        ch.stream.listen(
          _onMessage,
          onDone: () => gen == _gen ? _scheduleReconnect() : null,
          onError: (_) => gen == _gen ? _scheduleReconnect() : null,
          cancelOnError: true,
        );
      }
      _subscribe();
    } catch (e) {
      linkError = linkReason(e);
      if (gen == _gen) _scheduleReconnect();
    }
  }

  Future<bool> _lanReachable() async {
    try {
      final r = await http
          .get(Uri.parse('http://$host:$port/server/info'), headers: authHeaders)
          .timeout(const Duration(milliseconds: 1500));
      return r.statusCode < 500;
    } catch (_) {
      return false;
    }
  }

  void _closeTransport() {
    _homeCheck?.cancel();
    _homeCheck = null;
    _ch?.sink.close();
    _ch = null;
    _link?.close();
    _link = null;
    _sendRaw = null;
  }

  void _scheduleReconnect() {
    status.online = false;
    klippy = null; // the link itself is down
    if (!_closed) _failures++; // before _emit, so the UI sees this failure
    _emit();
    for (final c in _pending.values) {
      c.completeError(MoonrakerError('Disconnected from printer'));
    }
    _pending.clear();
    if (_closed) return;
    _reconnect?.cancel();
    // Quick retries first, then every 15 s so an offline bridge doesn't
    // burn through the relay's free-plan request allowance.
    _reconnect = Timer(reconnectDelay(_failures, math.Random().nextDouble()), _open);
  }

  Future<dynamic> _call(String method,
      [Map<String, dynamic>? params,
      Duration timeout = const Duration(seconds: 10)]) {
    final send = _sendRaw;
    if (send == null) return Future.error(MoonrakerError('Not connected'));
    final id = ++_id;
    final c = Completer<dynamic>();
    _pending[id] = c;
    send(jsonEncode({
      'jsonrpc': '2.0',
      'method': method,
      'id': id,
      'params': ?params,
    }));
    return c.future.timeout(timeout, onTimeout: () {
      _pending.remove(id);
      throw MoonrakerError('$method timed out');
    });
  }

  Future<void> _subscribe() async {
    _resub?.cancel();
    try {
      final list = await _call('printer.objects.list');
      final objs = List<String>.from(list['objects'] as List);
      objects = objs;
      final mine = {...status.parts.extra, ?status.parts.chamberHeater, ?status.parts.chamberSensor};
      hasScreen = objs.contains('machine_state_manager'); // Snapmaker U1
      // A pen plotter: the plot macros and no extruder (heaters are commented out).
      status.plotter = objs.contains('gcode_macro PLOT_START') && !objs.contains('extruder');
      allMacros = objs
          .where((o) => o.startsWith('gcode_macro '))
          .map((o) => o.substring('gcode_macro '.length))
          .toList()
        ..sort();
      macros = allMacros.where((m) => !m.startsWith('_')).toList();
      _loadCommands();
      final sub = <String, dynamic>{
        for (final o in objs)
          if (_wanted.contains(o) ||
              o.startsWith('output_pin fan') ||
              o.startsWith('fan_generic ') ||
              o.startsWith('AFC_lane ') ||
              o.startsWith('filament_switch_sensor ') ||
              o.startsWith('filament_motion_sensor ') ||
              // Extra temperatures change every second: at home only.
              (!viaRelay &&
                  (o.startsWith('temperature_sensor ') || o.startsWith('temperature_fan ') || o.startsWith('heater_generic '))) ||
              RegExp(r'^extruder\d+$').hasMatch(o) ||
              mine.contains(o))
            o: null,
      };
      // Live speed and flow change several times a second: at home only.
      if (objs.contains('motion_report') && !viaRelay) {
        sub['motion_report'] = ['live_velocity', 'live_extruder_velocity', 'live_position'];
      }
      final res = await _call('printer.objects.subscribe', {'objects': sub});
      status.raw.clear();
      status.online = true;
      klippy = null;
      _cfgSettings = null; // Klipper (re)started: its config may have changed
      _failures = 0;
      linkError = null;
      if (res is Map && res['status'] is Map) {
        status.applyDelta(Map<String, dynamic>.from(res['status']));
      }
      _watchJob();
      _emit();
      _loadConsole();
      _prefetch();
      _failurePoll?.cancel();
      _failurePoll = Timer.periodic(const Duration(seconds: 30), (_) => _pollFailure());
      _pollFailure();
    } catch (_) {
      // Klipper may still be starting. Moonraker also sends
      // notify_klippy_ready, but retry in case that was missed.
      status.online = false;
      _emit();
      if (_sendRaw != null) _readKlippy(); // Moonraker answers: say what Klipper is doing
      if (!_closed) _resub = Timer(const Duration(seconds: 5), _subscribe);
    }
  }

  /// Load the slicer estimate for a new job, for [PrinterStatus.eta].
  void _watchJob() {
    final f = status.filename;
    if (f == status.jobFile) return;
    status.jobFile = f;
    status.jobMeta = const {};
    if (f == null) return;
    metadata(f).then((m) {
      if (status.jobFile != f) return;
      status.jobMeta = m;
      _emit();
    }).catchError((_) {});
  }

  void _onMessage(dynamic raw) {
    final msg = jsonDecode(raw as String);
    if (msg is! Map) return;
    lastSeen = DateTime.now();
    final id = msg['id'];
    if (id != null && _pending.containsKey(id)) {
      final c = _pending.remove(id)!;
      final err = msg['error'];
      if (err != null) {
        c.completeError(MoonrakerError('${err['message'] ?? 'Request failed'}'));
      } else {
        c.complete(msg['result']);
      }
      return;
    }
    final params = msg['params'];
    switch (msg['method']) {
      case 'notify_status_update':
        if (params is List && params.isNotEmpty && params[0] is Map) {
          status.applyDelta(Map<String, dynamic>.from(params[0]));
          _watchJob();
          _emit();
        }
      case 'notify_gcode_response':
        if (params is List && params.isNotEmpty) {
          final t = '${params[0]}';
          _addConsole(ConsoleLine(
              t, t.startsWith('!!') ? ConsoleKind.error : ConsoleKind.response));
        }
      case 'notify_klippy_ready':
        _subscribe();
      case 'notify_filelist_changed':
        // Only G-code files: saving printer.cfg also sends this, for root "config".
        final item = params is List && params.isNotEmpty && params[0] is Map ? params[0]['item'] : null;
        final root = item is Map ? item['root'] : null;
        if (root == null || root == 'gcodes') {
          lastDir.clear();
          _freshDirs.clear();
          if (!_filesCtrl.isClosed) _filesCtrl.add(null);
        }
      case 'notify_klippy_shutdown' || 'notify_klippy_disconnected':
        status.online = false;
        _emit();
        _readKlippy();
    }
  }

  /// The detector's verdict, read only while a print runs.
  Future<void> _pollFailure() async {
    if (status.state != 'printing' && status.state != 'paused') return;
    try {
      final v = await dbGet('failure_watch');
      status.failure = v is Map ? Map<String, dynamic>.from(v) : null;
      _emit();
    } catch (_) {}
  }

  void _emit() {
    if (!_statusCtrl.isClosed) _statusCtrl.add(status);
  }

  /// Sends the current [status] to listeners again (tests and measurements).
  void debugEmit() => _emit();

  // --- Console --------------------------------------------------------------

  Future<void> _loadConsole() async {
    try {
      final res = await _call('server.gcode_store', {'count': 150});
      final items = (res['gcode_store'] as List?) ?? const [];
      console
        ..clear()
        ..addAll([
          for (final e in items)
            ConsoleLine(
              '${e['message']}',
              e['type'] == 'command'
                  ? ConsoleKind.sent
                  : '${e['message']}'.startsWith('!!')
                      ? ConsoleKind.error
                      : ConsoleKind.response,
              DateTime.fromMillisecondsSinceEpoch(
                  (((e['time'] as num?) ?? 0) * 1000).round()),
            ),
        ]);
      _consoleCtrl.add(console);
    } catch (_) {}
  }

  void _addConsole(ConsoleLine line) {
    console.add(line);
    // ponytail: keep the last 500 lines; older output is in Moonraker's store.
    if (console.length > 500) console.removeRange(0, console.length - 500);
    if (!_consoleCtrl.isClosed) _consoleCtrl.add(console);
  }

  // --- Controls -------------------------------------------------------------

  /// Runs G-code and echoes it to the console. Long moves (homing, probing)
  /// can take minutes, hence the long timeout.
  Future<void> gcode(String script) async {
    _addConsole(ConsoleLine(script, ConsoleKind.sent));
    try {
      await _call('printer.gcode.script', {'script': script},
          const Duration(minutes: 10));
    } catch (e) {
      _addConsole(ConsoleLine('!! $e', ConsoleKind.error));
      rethrow;
    }
  }

  Future<void> pause() => _call('printer.print.pause');
  Future<void> resume() => _call('printer.print.resume');
  Future<void> cancel() => _call('printer.print.cancel');
  Future<void> emergencyStop() => _call('printer.emergency_stop');
  /// Restarts the Moonraker service (the app reconnects by itself).
  Future<void> restartMoonraker() async =>
      _check(await _http.post(_uri(['machine', 'services', 'restart'], {'service': 'moonraker'}), headers: authHeaders));

  /// Reboots the printer's computer.
  Future<void> rebootHost() async => _check(await _http.post(_uri(['machine', 'reboot']), headers: authHeaders));

  Future<void> firmwareRestart() => _call('printer.firmware_restart');
  Future<void> restartKlipper() => _call('printer.restart');
  Future<void> startPrint(String filename) =>
      _call('printer.print.start', {'filename': filename});

  /// Heats the chamber, waits for it (M191) and then starts the print. Klipper
  /// runs it in order, so the app can close meanwhile.
  void startPrintAfterChamber(String filename, int temp) {
    final name = filename.replaceAll('"', '');
    // ponytail: not awaited; M191 can take longer than any request timeout.
    gcode('M141 S$temp\nM191 S$temp\nSDCARD_PRINT_FILE FILENAME="$name"').catchError((_) {});
  }

  bool get canPauseAtLayer => macros.contains('SET_PAUSE_AT_LAYER');
  Future<void> pauseAtLayer(int? layer) => gcode(
      layer == null ? 'SET_PAUSE_AT_LAYER ENABLE=0' : 'SET_PAUSE_AT_LAYER ENABLE=1 LAYER=$layer');

  // --- Motion, with crash protection ---------------------------------------

  bool _moving = false;

  /// True while a move, home or extrude from this app is still running.
  bool get moving => _moving;

  bool get _printing => status.state == 'printing' || status.state == 'paused';

  /// Runs [script] and waits for the motion to finish (M400). One at a time:
  /// a second tap while the first move runs is refused, never queued.
  Future<void> _motion(String script) async {
    if (_moving) throw MoonrakerError('Still moving. Wait for the last move to finish.');
    _moving = true;
    try {
      await gcode('$script\nM400');
    } finally {
      _moving = false;
    }
  }

  /// Z (gcode coordinates, 0 = bed surface) and whether Z is homed, read
  /// from the printer now rather than from the last status update.
  Future<(double, bool)> _zNow() async {
    final r = await _call('printer.objects.query', {
      'objects': {'gcode_move': ['gcode_position'], 'toolhead': ['homed_axes']},
    });
    final st = r['status'] as Map;
    final pos = (st['gcode_move']?['gcode_position'] as List?) ?? const [0, 0, 0];
    return ((pos.length > 2 ? pos[2] as num : 0).toDouble(), '${st['toolhead']?['homed_axes'] ?? ''}'.contains('z'));
  }

  /// Homes [axes] (all when empty). Refused during a print. If the nozzle is
  /// near the bed it is raised first, so homing X/Y can't drag it across.
  Future<void> home([String axes = '']) async {
    if (_printing) throw MoonrakerError('Can\'t home while a print is running or paused.');
    final (z, zHomed) = await _zNow();
    final lift = homeLift(z, zHomed: zHomed);
    await _motion([
      if (lift > 0) 'G91\nG1 Z${lift.toStringAsFixed(2)} F600\nG90',
      'G28 $axes'.trim(),
    ].join('\n'));
  }

  /// Moves [axis] by [mm] and returns how far it really went: a Z move toward
  /// the bed stops at Z 0 (many printers allow Z below the bed for probing).
  Future<double> jog(String axis, double mm) async {
    if (_printing) throw MoonrakerError('Movement is locked while a print is running or paused.');
    var d = mm;
    if (axis == 'Z' && mm < 0) {
      final (z, zHomed) = await _zNow();
      final safe = safeZStep(mm, z: z, zHomed: zHomed);
      if (safe == null) {
        throw MoonrakerError(zHomed
            ? 'The nozzle is already at the bed (Z 0).'
            : 'Home Z before moving the nozzle toward the bed.');
      }
      d = safe;
    }
    final feed = axis == 'Z' ? 600 : 6000;
    await _motion('G91\nG1 $axis${d.toStringAsFixed(3)} F$feed\nG90');
    return d;
  }

  Future<void> extrude(double mm) => _motion('M83\nG1 E$mm F300');

  /// Motors off. Refused during a print: the toolhead would lose its place.
  Future<void> motorsOff() async {
    if (_printing) throw MoonrakerError('Can\'t turn the motors off while a print is running or paused.');
    await gcode('M84');
  }
  // Klipper refuses targets over each heater's max_temp; below zero is ours.
  Future<void> setHotend(int t) => gcode('M104 S${t < 0 ? 0 : t}');
  Future<void> setBed(int t) => gcode('M140 S${t < 0 ? 0 : t}');
  Future<void> setChamber(int t) => gcode(
      'SET_HEATER_TEMPERATURE HEATER=${status.chamberHeater.split(' ').last} TARGET=${t < 0 ? 0 : t}');

  /// Speed and flow stay in ranges that can't wreck a print (the Orca panel
  /// passes whatever it's given).
  Future<void> setSpeed(int pct) => gcode('M220 S${pct.clamp(10, 300)}');
  Future<void> setFlow(int pct) => gcode('M221 S${pct.clamp(50, 150)}');
  Future<void> setLed(bool on) => gcode(status.raw.containsKey(PrinterStatus.cavityLed)
      ? 'SET_LED LED=cavity_led WHITE=${on ? 1 : 0}'
      : 'SET_PIN PIN=LED VALUE=${on ? 1 : 0}');

  /// Creality wires its fans as `output_pin fanN` behind an `M106 P<n>` macro;
  /// stock Klipper has a single [fan].
  Future<void> setFan(FanInfo fan, double fraction) {
    final s = (fraction * 255).round();
    if (fan.object == 'fan') return gcode('M106 S$s');
    if (fan.object.startsWith('fan_generic ')) {
      final name = fan.object.substring('fan_generic '.length);
      return gcode('SET_FAN_SPEED FAN=$name SPEED=${fraction.toStringAsFixed(2)}');
    }
    // ponytail: the DragonBreath filter pin is on/off only.
    if (fan.object == PrinterStatus.dragonFilter) {
      return gcode('SET_PIN PIN=dragonbreath_filter VALUE=${fraction > 0 ? 1 : 0}');
    }
    final n = fan.object.substring('output_pin fan'.length);
    return gcode('M106 P$n S$s');
  }

  // --- Files ----------------------------------------------------------------

  void _check(http.Response r) {
    if (r.statusCode >= 300) {
      throw MoonrakerError('HTTP ${r.statusCode} from printer');
    }
  }

  Future<List<GcodeFile>> listFiles() async {
    final r = await _http
        .get(_uri(['server', 'files', 'list'], {'root': 'gcodes'}),
            headers: authHeaders)
        .timeout(const Duration(seconds: 15));
    _check(r);
    final items = (jsonDecode(r.body)['result'] as List?) ?? const [];
    // Slicers unpack 3MF plates into hidden dot-folders; skip those.
    final files = [
      for (final e in items)
        if (!'${e['path']}'.startsWith('.') && !'${e['path']}'.contains('/.'))
          GcodeFile(
            '${e['path']}',
            (e['size'] as num?)?.toInt() ?? 0,
            DateTime.fromMillisecondsSinceEpoch(
                (((e['modified'] as num?) ?? 0) * 1000).round()),
          ),
    ]..sort((a, b) => b.modified.compareTo(a.modified));
    return files;
  }

  Future<Map<String, dynamic>> metadata(String path) async {
    final r = await _http.get(
        _uri(['server', 'files', 'metadata'], {'filename': path}),
        headers: authHeaders);
    if (r.statusCode >= 300) return const {};
    final m = Map<String, dynamic>.from(jsonDecode(r.body)['result'] ?? const {});
    // The K2's Creality Moonraker reports every file as slicer "Unknown" with
    // no details: read them from the file's own header and summary instead.
    if (m['estimated_time'] == null && m['filament_type'] == null && '${m['slicer'] ?? 'Unknown'}' == 'Unknown') {
      final key = '$path|${m['modified']}|${m['size']}';
      final known = _fileMeta[key];
      if (known != null) {
        m.addAll(lruPut(_fileMeta, key, () => known, cap: 200));
      } else {
        try {
          final head = await downloadRange(path, 0, 16383);
          final tail = await _tail(path, 131072);
          final read = gcodeMeta(latin1.decode(head, allowInvalid: true) + latin1.decode(tail, allowInvalid: true));
          m.addAll(lruPut(_fileMeta, key, () => read, cap: 200));
        } catch (_) {}
      }
    }
    return m;
  }

  /// Details read from files themselves, by path, modified time and size.
  final _fileMeta = <String, Map<String, dynamic>>{};

  /// The last [n] bytes of a file (an HTTP suffix range).
  Future<Uint8List> _tail(String path, int n) async {
    final r = await _http.get(
      _uri(['server', 'files', 'gcodes', ...path.split('/')]),
      headers: {...authHeaders, 'Range': 'bytes=-$n'},
    ).timeout(const Duration(seconds: 20));
    _check(r);
    return r.bodyBytes;
  }

  String thumbnailUrl(String filePath, String relative) {
    final dir = filePath.contains('/')
        ? filePath.substring(0, filePath.lastIndexOf('/') + 1)
        : '';
    return _uri(['server', 'files', 'gcodes', ...'$dir$relative'.split('/')])
        .toString();
  }

  Future<void> deleteFile(String path) async {
    _check(await _http.delete(
        _uri(['server', 'files', 'gcodes', ...path.split('/')]),
        headers: authHeaders));
  }

  /// Uploads a print file. [onProgress] gets 0..1 as the bytes go out (on
  /// the LAN); [cancel] stops it part-way (the upload then throws).
  Future<void> upload(String name, Uint8List bytes,
      {String folder = '', void Function(double)? onProgress, UploadCancel? cancel}) async {
    // On the LAN each upload gets its own client, so cancelling closes only it.
    final own = viaRelay ? null : http.Client();
    // Through the bridge the request is sealed whole before sending, so the
    // chunks below don't show real progress and can't be stopped mid-way.
    final report = viaRelay ? null : onProgress;
    cancel?._onCancel = own?.close;
    Stream<List<int>> chunks() async* {
      const step = 64 * 1024;
      for (var i = 0; i < bytes.length; i += step) {
        if (cancel?.cancelled ?? false) throw MoonrakerError('Upload cancelled');
        yield bytes.sublist(i, i + step > bytes.length ? bytes.length : i + step);
        report?.call((i + step).clamp(0, bytes.length) / bytes.length);
      }
    }
    final req = http.MultipartRequest('POST', _uri(['server', 'files', 'upload']))
      ..headers.addAll(authHeaders)
      ..fields['root'] = 'gcodes'
      ..fields['path'] = folder
      ..files.add(http.MultipartFile('file', chunks(), bytes.length, filename: name));
    try {
      final res = await (own ?? _http).send(req);
      if (res.statusCode >= 300) {
        throw MoonrakerError('Upload failed (HTTP ${res.statusCode})');
      }
    } catch (e) {
      if (cancel?.cancelled ?? false) throw MoonrakerError('Upload cancelled');
      rethrow;
    } finally {
      own?.close();
    }
  }

  // --- Config files (read-only) ---------------------------------------------

  /// The printer's config files (printer.cfg and the files it includes).
  Future<List<GcodeFile>> listConfigFiles() async {
    final r = await _http.get(_uri(['server', 'files', 'list'], {'root': 'config'}), headers: authHeaders);
    _check(r);
    return [
      for (final f in (jsonDecode(r.body)['result'] as List?) ?? const [])
        GcodeFile('${f['path']}', (f['size'] as num?)?.toInt() ?? 0,
            DateTime.fromMillisecondsSinceEpoch((((f['modified'] as num?) ?? 0) * 1000).round())),
    ];
  }

  /// One config file's text. Read-only: the app never writes config files.
  Future<String> readConfigFile(String path) async {
    final r = await _http
        .get(_uri(['server', 'files', 'config', ...path.split('/')]), headers: authHeaders)
        .timeout(const Duration(seconds: 30));
    _check(r);
    return utf8.decode(r.bodyBytes, allowMalformed: true);
  }

  double? _minExtrude;

  /// Klipper's notes on its config, read-only: deprecated options
  /// (section, option, message), whether calibration results wait for
  /// SAVE_CONFIG, and the main MCU's firmware version.
  Future<({List<(String, String, String)> warnings, bool savePending, String? mcuVersion})> configStatus() async {
    final res = await _call('printer.objects.query', {
      'objects': {
        'configfile': ['warnings', 'save_config_pending'],
        'mcu': ['mcu_version'],
      }
    });
    final cf = (res?['status']?['configfile'] as Map?) ?? const {};
    return (
      warnings: [
        for (final w in (cf['warnings'] as List?) ?? const [])
          if (w is Map) ('${w['section'] ?? ''}', '${w['option'] ?? ''}', '${w['message'] ?? w}'),
      ],
      savePending: cf['save_config_pending'] == true,
      mcuVersion: res?['status']?['mcu']?['mcu_version'] as String?,
    );
  }

  /// Each endstop and whether it's triggered, read from the MCU. Nothing
  /// moves, but Klipper flushes its motion queue to read them, so (like
  /// Mainsail) this refuses while a print runs.
  Future<Map<String, bool>> queryEndstops() async {
    if (!status.online || status.state == 'printing' || status.state == 'paused') {
      throw MoonrakerError('Endstops can be checked when no print is running');
    }
    final r = await _http.get(_uri(['printer', 'query_endstops', 'status']), headers: authHeaders);
    _check(r);
    final res = (jsonDecode(r.body)['result'] as Map?) ?? const {};
    return {for (final e in res.entries) '${e.key}': '${e.value}'.toUpperCase() == 'TRIGGERED'};
  }

  Map? _cfgSettings; // Klipper's parsed config, read once for macro hints

  /// The parameters a macro reads (`params.TEMP|default(200)`), from its
  /// config: (name, default or null). Read-only.
  Future<List<(String, String?)>> macroParams(String macro) async {
    _cfgSettings ??= (await _call('printer.objects.query', {
      'objects': {'configfile': ['settings']}
    }))?['status']?['configfile']?['settings'] as Map?;
    return macroParamsIn('${_cfgSettings?['gcode_macro ${macro.toLowerCase()}']?['gcode'] ?? ''}');
  }

  /// Klipper's min_extrude_temp for the extruder (default 170), read once
  /// from its config. Null when it can't be read.
  Future<double?> minExtrudeTemp() async {
    if (_minExtrude != null) return _minExtrude;
    try {
      final res = await _call('printer.objects.query', {
        'objects': {'configfile': ['settings']}
      });
      final ex = (res?['status']?['configfile']?['settings']?['extruder'] as Map?) ?? const {};
      return _minExtrude = (ex['min_extrude_temp'] as num?)?.toDouble() ?? 170;
    } catch (_) {
      return null;
    }
  }

  /// One home camera frame (JPEG) through the bridge, while away.
  Future<Uint8List> relayFrame() async {
    final link = _link;
    if (link == null) throw MoonrakerError('Not connected through the home bridge');
    final res = await link.cameraFrame();
    final body = await res.stream.toBytes();
    if (res.statusCode != 200) {
      throw MoonrakerError(utf8.decode(body, allowMalformed: true));
    }
    return body;
  }

  /// AFC lane (U1): colour as 0xRRGGBB and/or material name.
  Future<void> setLane(String lane, {int? color, String? material}) async {
    if (color != null) {
      final hex = (color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
      await gcode('SET_COLOR LANE=$lane COLOR=${hex}FF');
    }
    if (material != null) await gcode('SET_MATERIAL LANE=$lane MATERIAL=$material');
  }

  /// File metadata, waiting a few seconds for Moonraker to parse a new upload.
  Future<Map<String, dynamic>> metadataWhenReady(String path) async {
    var meta = <String, dynamic>{};
    for (var i = 0; i < 5 && meta['filament_type'] == null && meta['estimated_time'] == null; i++) {
      if (i > 0) await Future.delayed(const Duration(seconds: 1));
      meta = await metadata(path).catchError((_) => <String, dynamic>{});
    }
    return meta;
  }

  /// Snapmaker U1 print setup, the way its own app starts a print: which
  /// head prints each tool, the print preferences, then the file.
  bool get isSnapmaker => hasScreen;

  /// Tool -> head mapping the U1 will use now (print_task_config).
  Future<List<int>> extruderMap() async {
    final r = await _http.get(_uri(['printer', 'objects', 'query'], {'print_task_config': 'extruder_map_table'}),
        headers: authHeaders);
    final dynamic j = r.statusCode == 200 ? jsonDecode(r.body) : null;
    return [
      for (final v in (j?['result']?['status']?['print_task_config']?['extruder_map_table'] as List?) ?? const [])
        (v as num).toInt(),
    ];
  }

  Future<void> startSnapmakerPrint(String file, Map<int, int> toolToHead,
      {bool bedLevel = false, bool flowCalibrate = false, bool timelapse = false}) async {
    int b(bool v) => v ? 1 : 0;
    await gcode([
      for (final e in toolToHead.entries) 'SET_PRINT_EXTRUDER_MAP CONFIG_EXTRUDER=${e.key} MAP_EXTRUDER=${e.value}',
      if (toolToHead.isNotEmpty) 'SET_PRINT_USED_EXTRUDERS EXTRUDERS=${toolToHead.values.toSet().join(',')}',
      'SET_PRINT_PREFERENCES BED_LEVEL=${b(bedLevel)} FLOW_CALIBRATE=${b(flowCalibrate)} TIME_LAPSE_CAMERA=${b(timelapse)}',
    ].join('\n'));
    await startPrint(file);
  }

  /// AFC lane (U1): feed tool [tool] from [lane].
  Future<void> setLaneMap(String lane, int tool) => gcode('SET_MAP LANE=$lane MAP=T$tool');

  Future<void> resetHeaterFault() => gcode('DRAGONBREATH_RESET');

  // --- DragonBreath heater, spoken to directly (drying isn't in Klipper) ----

  (String, String)? _heater; // host, token from the printer's [dragonbreath]

  Future<Uri> _heaterUri(String path) async {
    // From away the bridge looks the heater up itself (see bridge _target).
    if (viaRelay) return Uri(scheme: 'http', host: host, port: 80, path: '/dragonbreath$path');
    if (_heater == null) {
      final r = await _http.get(_uri(['printer', 'objects', 'query'], {'configfile': 'settings'}),
          headers: authHeaders);
      final dynamic j = r.statusCode == 200 ? jsonDecode(r.body) : null;
      final db = j?['result']?['status']?['configfile']?['settings']?['dragonbreath'];
      if (db == null) throw MoonrakerError('No DragonBreath heater is set up on this printer');
      _heater = ('${db['host']}', '${db['token'] ?? 'web'}');
    }
    return Uri(scheme: 'http', host: _heater!.$1, path: path);
  }

  Map<String, String> get _heaterHeaders => {
        'Content-Type': 'application/json',
        'X-DragonBreath-Auth': _heater?.$2 ?? 'web',
      };

  Future<Map<String, dynamic>> heaterState() async {
    final r = await _http.get(await _heaterUri('/api/v2/state'), headers: _heaterHeaders);
    if (r.statusCode != 200) throw MoonrakerError('Heater not reachable (HTTP ${r.statusCode})');
    return jsonDecode(r.body) as Map<String, dynamic>;
  }

  /// Sends a heater command, e.g. drying_start {target_c, hours} or drying_stop.
  Future<Map<String, dynamic>> heaterCommand(String name, [Map<String, dynamic> fields = const {}]) async {
    final rev = (await heaterState())['state_revision'];
    final r = await _http.post(await _heaterUri('/api/v2/command'),
        headers: _heaterHeaders,
        body: jsonEncode({
          'api_version': 2,
          'request_id': 'printer-hub-${DateTime.now().microsecondsSinceEpoch}',
          'expected_revision': rev,
          'actor': {'kind': 'web', 'id': 'printer-hub'},
          'command': {'name': name, ...fields},
        }));
    final Map<String, dynamic> j;
    try {
      j = jsonDecode(r.body) as Map<String, dynamic>;
    } catch (_) {
      throw MoonrakerError('Heater did not answer (HTTP ${r.statusCode}): ${r.body.trim()}');
    }
    if (j['ok'] != true) {
      throw MoonrakerError('Heater refused: ${j['message'] ?? j['error'] ?? r.statusCode}');
    }
    // Accepted is not the same as running: say what the heater actually did.
    final st = j['state'] as Map?;
    if (name == 'drying_start' && st != null && st['mode'] != 'drying') {
      final safety = st['safety'] as Map? ?? const {};
      final why = [
        'mode ${st['mode']}',
        if (st['source'] != null) 'controlled by ${st['source']}',
        if (safety['inhibited'] == true) 'inhibited',
        if (safety['reason'] != null) '${safety['reason']}',
      ].join(', ');
      throw MoonrakerError('Heater accepted but is not drying ($why)');
    }
    return j;
  }

  /// A value in Moonraker's database under the app's own namespace.
  Future<dynamic> dbGet(String key) async {
    final r = await _http.get(_uri(['server', 'database', 'item'], {'namespace': 'printer_hub', 'key': key}),
        headers: authHeaders);
    // 404: nothing stored yet. Any other failure is an error, not "empty":
    // callers would otherwise save over data they couldn't read.
    if (r.statusCode == 404) return null;
    _check(r);
    final dynamic j = jsonDecode(r.body);
    return j['result']?['value'];
  }

  Future<void> dbSet(String key, Object value) async => _check(await _http.post(
      _uri(['server', 'database', 'item']),
      headers: {...authHeaders, 'Content-Type': 'application/json'},
      body: jsonEncode({'namespace': 'printer_hub', 'key': key, 'value': value})));

  // --- Rules (run by the home bridge, stored in Moonraker's database) -------

  Future<List<Map<String, dynamic>>> rules() async {
    final r = await _http.get(_uri(['server', 'database', 'item'], {'namespace': 'printer_hub', 'key': 'rules'}),
        headers: authHeaders);
    if (r.statusCode == 404) return []; // no rules saved yet
    _check(r); // a failed read throws, so nobody saves "[] + new rule" over them
    return [
      for (final x in (jsonDecode(r.body)['result']?['value'] as List?) ?? const [])
        Map<String, dynamic>.from(x as Map),
    ];
  }

  Future<void> setRules(List<Map<String, dynamic>> rules) async => _check(await _http.post(
      _uri(['server', 'database', 'item']),
      headers: {...authHeaders, 'Content-Type': 'application/json'},
      body: jsonEncode({'namespace': 'printer_hub', 'key': 'rules', 'value': rules})));

  // --- Print snapshots (saved by the home bridge) ---------------------------

  static const _snapDir = '.printer-hub/snapshots';

  Future<List<String>> snapshotFiles() async {
    final r = await _http.get(_uri(['server', 'files', 'directory'], {'path': 'gcodes/$_snapDir'}),
        headers: authHeaders);
    if (r.statusCode != 200) return const [];
    return [for (final f in (jsonDecode(r.body)['result']?['files'] as List?) ?? const []) '${f['filename']}'];
  }

  Future<Uint8List> snapshotBytes(String name) async {
    final r = await _http.get(_uri(['server', 'files', 'gcodes', ..._snapDir.split('/'), name]),
        headers: authHeaders);
    if (r.statusCode != 200) throw MoonrakerError('Picture not found');
    return r.bodyBytes;
  }

  // --- Health ---------------------------------------------------------------

  /// Host stats for the health panel: label -> value, plus problems found.
  Future<(List<(String, String)>, List<String>)> health() async {
    Future<dynamic> get(List<String> p, [Map<String, String>? q]) async {
      try {
        final r = await _http.get(_uri(p, q), headers: authHeaders);
        return r.statusCode == 200 ? jsonDecode(r.body)['result'] : null;
      } catch (_) {
        return null;
      }
    }

    final (proc, info, dir, pinfo) = await (
      get(['machine', 'proc_stats']),
      get(['server', 'info']),
      // For the free space: a short folder if it's there, as listing them all
      // stops the K2 answering anything for 6 s.
      get(['server', 'files', 'directory'], {'path': 'gcodes/From AI'}).then(
          (d) async => d ?? await get(['server', 'files', 'directory'], {'path': 'gcodes'})),
      get(['printer', 'info']),
    ).wait;
    final rows = <(String, String)>[];
    final problems = <String>[];
    String gb(num b) => '${(b / 1e9).toStringAsFixed(1)} GB';
    if (proc != null) {
      final t = proc['cpu_temp'] as num?;
      if (t != null) rows.add(('CPU temperature', '${t.toStringAsFixed(0)}°C'));
      if (t != null && t > 80) problems.add('CPU is hot (${t.round()}°C)');
      final cpu = proc['system_cpu_usage']?['cpu'] as num?;
      if (cpu != null) rows.add(('CPU use', '${cpu.round()}%'));
      final mem = proc['system_memory'] as Map?;
      if (mem != null && mem['total'] is num && mem['available'] is num) {
        final used = 1 - (mem['available'] as num) / (mem['total'] as num);
        rows.add(('Memory use', '${(used * 100).round()}%'));
        if (used > 0.9) problems.add('Memory almost full');
      }
      final up = proc['system_uptime'] as num?;
      if (up != null) rows.add(('Up for', fmtUptime(up)));
      if (proc['throttled_state']?['bits'] is num && proc['throttled_state']['bits'] != 0) {
        problems.add('Under-voltage or throttling: ${(proc['throttled_state']['flags'] as List?)?.join(', ')}');
      }
    }
    final disk = dir?['disk_usage'] as Map?;
    if (disk != null && disk['free'] is num && disk['total'] is num) {
      rows.add(('Storage free', '${gb(disk['free'])} of ${gb(disk['total'])}'));
      if ((disk['free'] as num) < 1e9) problems.add('Less than 1 GB of storage left');
    }
    if (pinfo != null) {
      rows.add(('Klipper', '${pinfo['software_version'] ?? '?'}'));
      if (pinfo['state'] != 'ready') problems.add('Klipper: ${pinfo['state_message'] ?? pinfo['state']}');
    }
    try {
      final cs = await configStatus();
      final host = pinfo?['software_version'] as String?;
      if (cs.mcuVersion case final mcu?) {
        rows.add(('MCU firmware', mcu));
        if (host != null && sameKlipperBuild(host, mcu) == false) {
          problems.add('MCU firmware ($mcu) is a different build from Klipper ($host). Reflash it if you see protocol errors.');
        }
      }
      if (cs.savePending) problems.add('Calibration results wait for SAVE_CONFIG (it restarts Klipper; run it when idle).');
      for (final (sec, opt, msg) in cs.warnings) {
        problems.add('Config${sec.isEmpty ? '' : ' [$sec]'}${opt.isEmpty ? '' : ' $opt'}: $msg');
      }
      // MCU load as Mainsail shows it: average task time plus spread, of the 2.5 ms budget.
      final st = await _call('printer.objects.query', {
        'objects': {'mcu': ['last_stats']}
      }, const Duration(seconds: 4));
      if (mcuLoad(st?['status']?['mcu']?['last_stats']) case final load?) {
        rows.add(('MCU load', '${(load * 100).round()}%'));
        if (load > 0.8) problems.add('The MCU is busy (${(load * 100).round()}% load): lower speeds or microsteps if you see "Timer too close"');
      }
    } catch (_) {
      // Not connected over the websocket: the rest of the panel still shows.
    }
    // Moonraker's own news (breaking changes, security notices), not dismissed.
    if (await get(['server', 'announcements', 'list']) case {'entries': final List entries}) {
      for (final e in entries) {
        if (e is Map && e['dismissed'] != true) problems.add('Moonraker news: ${e['title'] ?? ''}');
      }
    }
    if (info != null) {
      rows.add(('Moonraker', '${info['moonraker_version'] ?? '?'}'));
      for (final w in (info['warnings'] as List?) ?? const []) {
        problems.add('$w');
      }
      for (final f in (info['failed_components'] as List?) ?? const []) {
        problems.add('Moonraker component failed: $f');
      }
    }
    return (rows, problems);
  }

  // --- Spoolman (through Moonraker's proxy, so it works from away too) ------

  Future<bool> hasSpoolman() async {
    try {
      final r = await _http.get(_uri(['server', 'spoolman', 'status']), headers: authHeaders);
      return r.statusCode == 200 && jsonDecode(r.body)['result']?['spoolman_connected'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<dynamic> _spoolman(String method, String path,
      [Map<String, dynamic>? body, Map<String, String>? query]) async {
    final r = await _http.post(_uri(['server', 'spoolman', 'proxy']),
        headers: {...authHeaders, 'Content-Type': 'application/json'},
        body: jsonEncode({
          'request_method': method,
          'path': path,
          'use_v2_response': true,
          'body': ?body,
          if (query != null) 'query': Uri(queryParameters: query).query,
        }));
    final dynamic j = jsonDecode(r.body);
    final err = j['result']?['error'] ?? j['error'];
    if (r.statusCode >= 300 || err != null) {
      throw MoonrakerError('Spoolman: ${err?['message'] ?? 'HTTP ${r.statusCode}'}');
    }
    return j['result']['response'];
  }

  /// Grams left on a spool (after weighing it, say).
  Future<void> setSpoolGrams(int id, double grams) =>
      _spoolman('PATCH', '/v1/spool/$id', {'remaining_weight': grams});

  /// Hides a used-up spool in Spoolman (it isn't deleted).
  Future<void> archiveSpool(int id) => _spoolman('PATCH', '/v1/spool/$id', {'archived': true});

  Future<List<Spool>> spools() async => [
        for (final s in (await _spoolman('GET', '/v1/spool')) as List)
          if (s['archived'] != true) Spool.fromJson(s as Map<String, dynamic>),
      ];

  static const _density = {'PLA': 1.24, 'PETG': 1.27, 'ABS': 1.04, 'ASA': 1.07, 'TPU': 1.21, 'PA': 1.14, 'PC': 1.2, 'PVA': 1.23};

  /// Adds a spool, reusing the vendor and filament when Spoolman has them.
  Future<int> addSpool({required String vendor, required String material, required int color, double grams = 1000}) async {
    final hex = (color & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
    final vendors = (await _spoolman('GET', '/v1/vendor', null, {'name': vendor})) as List;
    final vendorId = vendors.isNotEmpty
        ? vendors.first['id']
        : (await _spoolman('POST', '/v1/vendor', {'name': vendor}))['id'];
    final fils = (await _spoolman('GET', '/v1/filament', null,
        {'vendor.id': '$vendorId', 'material': material, 'color_hex': hex})) as List;
    final filId = fils.isNotEmpty
        ? fils.first['id']
        : (await _spoolman('POST', '/v1/filament', {
            'name': '$material #$hex',
            'vendor_id': vendorId,
            'material': material,
            'color_hex': hex,
            'density': _density[material.toUpperCase()] ?? 1.24,
            'diameter': 1.75,
            'weight': grams,
          }))['id'];
    final spool = await _spoolman('POST', '/v1/spool', {'filament_id': filId, 'remaining_weight': grams});
    return (spool['id'] as num).toInt();
  }

  Future<int?> activeSpool() async {
    final r = await _http.get(_uri(['server', 'spoolman', 'spool_id']), headers: authHeaders);
    return r.statusCode == 200 ? (jsonDecode(r.body)['result']?['spool_id'] as num?)?.toInt() : null;
  }

  Future<void> setActiveSpool(int? id) async => _check(await _http.post(
      _uri(['server', 'spoolman', 'spool_id']),
      headers: {...authHeaders, 'Content-Type': 'application/json'},
      body: jsonEncode({'spool_id': id})));

  /// U1 extended firmware: link a spool to a lane (0 unlinks).
  Future<void> setLaneSpool(String lane, int id) => gcode('SET_SPOOL_ID LANE=$lane SPOOL_ID=$id');

  // --- Timelapse videos -----------------------------------------------------

  Future<List<(String, int, DateTime)>> timelapses() async {
    final r = await _http.get(_uri(['server', 'files', 'list'], {'root': 'timelapse'}),
        headers: authHeaders);
    // No timelapse plugin: Moonraker doesn't know the root. Anything else is a real error.
    if (r.statusCode == 400 || r.statusCode == 404) return const [];
    _check(r);
    final out = [
      for (final f in (jsonDecode(r.body)['result'] as List?) ?? const [])
        if ('${f['path']}'.endsWith('.mp4'))
          ('${f['path']}', (f['size'] as num).toInt(),
              DateTime.fromMillisecondsSinceEpoch(((f['modified'] as num) * 1000).round())),
    ]..sort((a, b) => b.$3.compareTo(a.$3));
    return out;
  }

  Uri timelapseUrl(String path) => _uri(['server', 'files', 'timelapse', ...path.split('/')]);

  double? _nozzle;

  /// The nozzle size in the printer's config (mm), asked once.
  Future<double?> nozzleDiameter() async {
    if (_nozzle != null) return _nozzle;
    final r = await _http.get(_uri(['printer', 'objects', 'query'], {'configfile': 'settings'}), headers: authHeaders);
    if (r.statusCode != 200) return null;
    final v = jsonDecode(r.body)['result']?['status']?['configfile']?['settings']?['extruder']?['nozzle_diameter'];
    return _nozzle = (v is num) ? v.toDouble() : double.tryParse('$v');
  }

  Future<void> deleteTimelapse(String path) async =>
      _check(await _http.delete(timelapseUrl(path), headers: authHeaders));

  Future<Uint8List> timelapseBytes(String path) async {
    final r = await _http.get(timelapseUrl(path), headers: authHeaders);
    if (r.statusCode != 200) throw MoonrakerError('Download failed (HTTP ${r.statusCode})');
    return r.bodyBytes;
  }

  /// Snapmaker U1: the extended firmware can mirror its touchscreen at /screen/.
  bool hasScreen = false;

  Uri _screen(String p, [Map<String, String>? q]) =>
      Uri(scheme: 'http', host: host, port: 80, path: '/screen/$p', queryParameters: q);

  Future<Uint8List> screenFrame() async {
    final r = await _http.get(_screen('snapshot'), headers: authHeaders);
    if (r.statusCode != 200 || !(r.headers['content-type'] ?? '').startsWith('image/')) {
      throw MoonrakerError(viaRelay && r.statusCode == 404
          ? 'Update the home bridge to see the screen from away.'
          : 'Remote screen is off. Turn on Remote Screen in the printer\'s firmware-config (Web).');
    }
    return r.bodyBytes;
  }

  Future<void> screenTouch(String action, int x, int y) async {
    final r = await _http.post(_screen('touch', {'a': action, 'x': '$x', 'y': '$y'}), headers: authHeaders);
    if (r.statusCode >= 300) {
      throw MoonrakerError(viaRelay && r.statusCode == 404
          ? 'Update the home bridge to touch the screen from away.'
          : 'The printer didn\'t take the touch (HTTP ${r.statusCode})');
    }
  }

  /// Camera stream URLs registered in Moonraker (standard Klipper setups).
  Future<List<String>> webcams() async => [for (final w in await webcamList()) w.url];

  /// Moonraker's cameras with how its web UI shows them.
  Future<List<WebcamInfo>> webcamList() async {
    final r = await _http.get(_uri(['server', 'webcams', 'list']),
        headers: authHeaders);
    if (r.statusCode >= 300) return const [];
    final cams = (jsonDecode(r.body)['result']?['webcams'] as List?) ?? const [];
    return [
      for (final w in cams)
        if (w['enabled'] != false && '${w['stream_url'] ?? ''}'.isNotEmpty)
          WebcamInfo(
            '${w['name'] ?? ''}',
            '${w['stream_url']}'.startsWith('http') ? '${w['stream_url']}' : 'http://$host${w['stream_url']}',
            flipX: w['flip_horizontal'] == true,
            flipY: w['flip_vertical'] == true,
            quarterTurns: (((w['rotation'] as num?) ?? 0) / 90).round() % 4,
            aspect: WebcamInfo.parseAspect('${w['aspect_ratio'] ?? ''}'),
            snapshotUrl: snapshotFor('${w['snapshot_url'] ?? ''}', host),
          ),
    ];
  }

  // --- History --------------------------------------------------------------

  Future<List<PrintJob>> history({int start = 0, int limit = 40}) async => (await _historyPage(start, limit)).$1;

  /// One page of jobs, newest first, and how many jobs Moonraker has in all.
  Future<(List<PrintJob>, int?)> _historyPage(int start, int limit) async {
    final r = await _http.get(
        _uri(['server', 'history', 'list'],
            {'start': '$start', 'limit': '$limit', 'order': 'desc'}),
        headers: authHeaders);
    _check(r);
    final res = jsonDecode(r.body)['result'];
    final jobs = (res?['jobs'] as List?) ?? const [];
    return ([
      for (final j in jobs)
        PrintJob(
          '${j['filename']}',
          '${j['status']}',
          DateTime.fromMillisecondsSinceEpoch(
              (((j['start_time'] as num?) ?? 0) * 1000).round()),
          ((j['print_duration'] as num?) ?? (j['total_duration'] as num?) ?? 0)
              .toDouble(),
          ((j['filament_used'] as num?) ?? 0).toDouble(),
          j['exists'] == true,
          material: jobMaterial(j as Map),
          spoolIds: jobSpoolIds(j),
          id: j['job_id'] == null ? null : '${j['job_id']}',
          estimate: ((j['metadata'] as Map?)?['estimated_time'] as num?)?.toDouble(),
        ),
    ], (res?['count'] as num?)?.toInt());
  }

  /// Removes one job from Moonraker's print history (not the file).
  Future<void> deleteJob(String id) async =>
      _check(await _http.delete(_uri(['server', 'history', 'job'], {'uid': id}), headers: authHeaders));

  // ponytail: last results kept in memory so a reopened Files/History tab
  // paints at once and refreshes quietly; dropped with the client.
  (List<PrintJob>, HistoryTotals)? lastHistory;
  final lastDir = <String, (List<String>, List<GcodeFile>)>{};

  /// Warm the Files and History tabs once per connection, off the UI path.
  DateTime? _prefetchedAt;

  /// The top folder and the history, loaded in the background after a
  /// connect: at most every 5 minutes (Klipper restarts and bridge
  /// reconnects come often), and a little apart for each printer so many
  /// printers don't all ask at once.
  void _prefetch() {
    final now = DateTime.now();
    // (Never skipped while there's no history yet.)
    if (lastHistory != null && _prefetchedAt != null && now.difference(_prefetchedAt!) < const Duration(minutes: 5)) return;
    final wait = prefetchSpread.inMilliseconds <= 0 ? 0 : math.Random().nextInt(prefetchSpread.inMilliseconds);
    Future.delayed(Duration(milliseconds: wait), () {
      if (_closed) return;
      // Only when there's no saved copy to show: the K2 answers nothing else,
      // not even a Pause, for the 6 s it takes to list its files.
      savedDir('').then<void>((d) async {
        if (d == null) await directory('');
      }).ignore();
      // The 5 minutes count from a refresh that worked.
      historyAndTotals().then((_) => _prefetchedAt = DateTime.now()).ignore();
    });
  }

  /// How far apart printers' background refreshes are spread (tests: zero).
  static Duration prefetchSpread = const Duration(milliseconds: 2500);

  /// Jobs and totals fetched together; also refreshes [lastHistory].
  Future<(List<PrintJob>, HistoryTotals)> historyAndTotals() async {
    final (jobs, totals) = await (allHistory(), historyTotals()).wait;
    // Learn how this printer's real times compare with the slicer's, for time left.
    final ok = [for (final j in jobs.take(30)) if (j.status == 'completed' && (j.estimate ?? 0) > 300 && j.duration > 0) j];
    if (ok.length >= 3) {
      status.etaFactor =
          (ok.fold(0.0, (a, j) => a + j.duration) / ok.fold(0.0, (a, j) => a + j.estimate!)).clamp(0.7, 1.5).toDouble();
    }
    return lastHistory = (jobs, totals);
  }

  /// Every job, newest first. With history already loaded, only the newest
  /// page is fetched and joined to what's known; Moonraker's job count
  /// tells when that isn't enough (jobs deleted elsewhere), then all again.
  Future<List<PrintJob>> allHistory() async {
    final (first, count) = await _historyPage(0, 100);
    if (first.length < 100) return first;
    final known = lastHistory?.$1;
    if (known != null && count != null && first.last.id != null) {
      final at = known.indexWhere((j) => j.id == first.last.id);
      if (at >= 0) {
        final merged = [...first, ...known.skip(at + 1)];
        if (merged.length == count) return merged;
      }
    }
    final all = [...first];
    while (true) {
      final page = await history(start: all.length, limit: 100);
      all.addAll(page);
      if (page.length < 100) return all;
    }
  }

  Future<HistoryTotals> historyTotals() async {
    final r = await _http.get(_uri(['server', 'history', 'totals']),
        headers: authHeaders);
    _check(r);
    final t = jsonDecode(r.body)['result']?['job_totals'] ?? const {};
    double d(String k) => ((t[k] as num?) ?? 0).toDouble();
    return HistoryTotals(((t['total_jobs'] as num?) ?? 0).toInt(),
        d('total_print_time'), d('total_filament_used'), d('longest_job'));
  }

  // --- Commands, tuning -----------------------------------------------------

  Future<void> _loadCommands() async {
    try {
      final r = await _http.get(_uri(['printer', 'gcode', 'help']),
          headers: authHeaders);
      final res = jsonDecode(r.body)['result'];
      if (res is Map) {
        commands = {for (final k in res.keys) '$k'.toUpperCase()};
        commandHelp = {
          for (final e in res.entries)
            if ('${e.value}'.trim() case final d when d.isNotEmpty && d != 'G-Code macro') '${e.key}'.toUpperCase(): d,
        };
      }
    } catch (_) {}
  }

  /// Whether the printer knows a command or macro.
  bool has(String command) {
    final c = command.toUpperCase();
    return commands.contains(c) || macros.any((m) => m.toUpperCase() == c);
  }

  Future<void> setToolTemp(String extruder, int t) => extruder == 'extruder'
      ? setHotend(t)
      : gcode('SET_HEATER_TEMPERATURE HEATER=$extruder TARGET=$t');
  /// Live Z offset nudge, kept within [kZOffsetMin]..[kZOffsetMax] so
  /// repeated taps can't push the nozzle into the bed mid-print.
  Future<void> adjustZOffset(double mm) async {
    if (!zOffsetAllowed(status.zOffset, mm)) {
      throw MoonrakerError(mm < 0
          ? 'Z offset is already ${status.zOffset.toStringAsFixed(2)} mm. Going closer could hit the bed; '
              'recalibrate Z instead.'
          : 'Z offset is already +${status.zOffset.toStringAsFixed(2)} mm.');
    }
    await gcode('SET_GCODE_OFFSET Z_ADJUST=${mm.toStringAsFixed(3)} MOVE=1');
  }
  Future<void> setPressureAdvance(double v) =>
      gcode('SET_PRESSURE_ADVANCE ADVANCE=${v.toStringAsFixed(4)}');
  Future<void> excludeObject(String name) =>
      gcode('EXCLUDE_OBJECT NAME=$name');

  void schedulePrint(String file, DateTime at) {
    _schedTimer?.cancel();
    scheduled = (file, at);
    _schedTimer = Timer(at.difference(DateTime.now()), () {
      scheduled = null;
      startPrint(file).catchError((_) {});
      _emit();
    });
    _emit();
  }

  void cancelScheduled() {
    _schedTimer?.cancel();
    scheduled = null;
    _emit();
  }

  /// The last ~10 minutes of temperatures Moonraker keeps (1 sample/s).
  /// Keys are sensor names; `<name>#target` holds the targets.
  Future<Map<String, List<double>>> temperatureStore() async {
    final r = await _http.get(
        _uri(['server', 'temperature_store'], {'include_monitors': 'false'}),
        headers: authHeaders);
    _check(r);
    List<double> nums(dynamic l) =>
        [for (final v in (l as List?) ?? const []) (v as num).toDouble()];
    final res = Map<String, dynamic>.from(jsonDecode(r.body)['result'] ?? {});
    return {
      for (final e in res.entries) ...{
        e.key: nums(e.value['temperatures']),
        '${e.key}#target': nums(e.value['targets']),
      },
    };
  }

  // --- Job queue ------------------------------------------------------------

  Future<(List<QueuedJob>, String)> queue() async {
    final r = await _http.get(_uri(['server', 'job_queue', 'status']),
        headers: authHeaders);
    _check(r);
    final res = jsonDecode(r.body)['result'];
    return (
      [
        for (final j in (res['queued_jobs'] as List?) ?? const [])
          QueuedJob('${j['job_id']}', '${j['filename']}'),
      ],
      '${res['queue_state']}',
    );
  }

  Future<void> enqueue(String filename) async => _check(await _http.post(
      _uri(['server', 'job_queue', 'job'], {'filenames': filename}),
      headers: authHeaders));
  Future<void> dequeue(String id) async => _check(await _http.delete(
      _uri(['server', 'job_queue', 'job'], {'job_ids': id}),
      headers: authHeaders));
  /// Puts the queue in a new order: Moonraker has no move, so it takes the
  /// jobs out and adds them back. Only call while the queue is paused, so
  /// adding them back can't start a print.
  Future<void> setQueueOrder(List<QueuedJob> jobs) async {
    if (jobs.isEmpty) return;
    _check(await _http.delete(
        _uri(['server', 'job_queue', 'job'], {'job_ids': jobs.map((j) => j.id).join(',')}),
        headers: authHeaders));
    _check(await _http.post(
        _uri(['server', 'job_queue', 'job'], {'filenames': jobs.map((j) => j.filename).join(',')}),
        headers: authHeaders));
  }

  Future<void> startQueue() async => _check(await _http
      .post(_uri(['server', 'job_queue', 'start']), headers: authHeaders));
  Future<void> pauseQueue() async => _check(await _http
      .post(_uri(['server', 'job_queue', 'pause']), headers: authHeaders));

  // --- Folders --------------------------------------------------------------

  /// Sub-folders and files of a folder under gcodes ("" = top level).
  bool _noExtended = false; // this Moonraker doesn't know directory?extended

  Future<(List<String>, List<GcodeFile>)> directory(String path) async {
    Future<http.Response> get(bool extended) => _http
        .get(
            _uri(['server', 'files', 'directory'],
                {'path': path.isEmpty ? 'gcodes' : 'gcodes/$path', if (extended) 'extended': 'true'}),
            headers: authHeaders)
        .timeout(const Duration(seconds: 15));
    // extended=true adds each file's slicer details (bigger answers: at home
    // only); an older Moonraker refuses it, so it's asked once.
    final ext = !viaRelay && !_noExtended;
    var r = await get(ext);
    if (ext && r.statusCode == 400) {
      _noExtended = true;
      r = await get(false);
    }
    _check(r);
    FileCache.put('dir|$host:$port|$path', r.bodyBytes).ignore();
    _freshDirs.add(path);
    return lastDir[path] = _parseDir(path, r.body);
  }

  /// Folders in [lastDir] nothing has changed in since: the printer tells us
  /// when a file changes.
  final _freshDirs = <String>{};

  /// [directory], without asking the printer when nothing changed.
  Future<(List<String>, List<GcodeFile>)> directoryIfChanged(String path) async => switch (lastDir[path]) {
    final d? when _freshDirs.contains(path) => d,
    _ => await directory(path),
  };

  /// A folder as it was last time, from this device: the K2 needs 5 s to list
  /// its files. Null when it was never opened.
  Future<(List<String>, List<GcodeFile>)?> savedDir(String path) async {
    final b = await FileCache.get('dir|$host:$port|$path');
    try {
      return b == null ? null : _parseDir(path, utf8.decode(b));
    } catch (_) {
      return null;
    }
  }

  (List<String>, List<GcodeFile>) _parseDir(String path, String body) {
    final res = jsonDecode(body)['result'];
    if (res['disk_usage'] case {'free': final num free, 'total': final num total}) {
      diskFree = free.toInt();
      diskTotal = total.toInt();
    }
    final prefix = path.isEmpty ? '' : '$path/';
    final dirs = [
      for (final d in (res['dirs'] as List?) ?? const [])
        if (!'${d['dirname']}'.startsWith('.')) '${d['dirname']}',
    ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    final files = [
      for (final f in (res['files'] as List?) ?? const [])
        GcodeFile(
          '$prefix${f['filename']}',
          (f['size'] as num?)?.toInt() ?? 0,
          DateTime.fromMillisecondsSinceEpoch(
              (((f['modified'] as num?) ?? 0) * 1000).round()),
          estimate: (f['estimated_time'] as num?)?.toDouble(),
          material: switch ('${f['filament_type'] ?? ''}'.split(';').first.trim()) { '' => null, final m => m },
          grams: (f['filament_weight_total'] as num?)?.toDouble(),
        ),
    ];
    return (dirs, files);
  }

  Future<void> moveFile(String from, String to) async => _check(await _http.post(
      _uri(['server', 'files', 'move'],
          {'source': 'gcodes/$from', 'dest': 'gcodes/$to'}),
      headers: authHeaders));
  Future<void> copyFile(String from, String to) async => _check(await _http.post(
      _uri(['server', 'files', 'copy'], {'source': 'gcodes/$from', 'dest': 'gcodes/$to'}),
      headers: authHeaders));
  Future<void> createDir(String path) async => _check(await _http.post(
      _uri(['server', 'files', 'directory'], {'path': 'gcodes/$path'}),
      headers: authHeaders));
  Future<void> deleteDir(String path) async => _check(await _http.delete(
      _uri(['server', 'files', 'directory'],
          {'path': 'gcodes/$path', 'force': 'true'}),
      headers: authHeaders));

  Future<Uint8List> downloadRange(String path, int start, int end) async {
    final r = await _http.get(
      _uri(['server', 'files', 'gcodes', ...path.split('/')]),
      headers: {...authHeaders, 'Range': 'bytes=$start-$end'},
    ).timeout(const Duration(seconds: 20));
    _check(r);
    return r.bodyBytes;
  }

  /// The last [bytes] of a Moonraker log ("klippy.log", "moonraker.log").
  Future<String> logTail(String name, {int bytes = 24000}) async {
    final r = await _http.get(
      _uri(['server', 'files', 'logs', name]),
      headers: {...authHeaders, 'Range': 'bytes=-$bytes'},
    ).timeout(const Duration(seconds: 20));
    _check(r);
    final text = utf8.decode(r.bodyBytes, allowMalformed: true);
    final nl = text.indexOf('\n');
    return r.statusCode == 206 && nl > 0 ? text.substring(nl + 1) : text; // drop the cut-off first line
  }

  /// Printer software with updates waiting (Moonraker's update manager): (name, now, available).
  Future<List<(String, String, String)>> updatesWaiting() async {
    final r = await _http.get(_uri(['machine', 'update', 'status']), headers: authHeaders);
    if (r.statusCode != 200) return const [];
    final info = (jsonDecode(r.body)['result']?['version_info'] as Map?) ?? const {};
    return [
      for (final e in info.entries)
        if (e.value is Map &&
            '${(e.value as Map)['remote_version'] ?? ''}'.isNotEmpty &&
            (e.value as Map)['version'] != (e.value as Map)['remote_version'] &&
            '${(e.value as Map)['remote_version']}' != '?')
          ('${e.key}', '${(e.value as Map)['version']}', '${(e.value as Map)['remote_version']}'),
    ];
  }

  Future<Uint8List> download(String path) async {
    final key = await fileKey(path);
    if (key == null) return _download(path);
    return _downloads[key] ??= () async {
      try {
        final known = await FileCache.get(key);
        if (known != null) return known;
        final bytes = await _download(path);
        keepFile(key, bytes);
        return bytes;
      } finally {
        _downloads.remove(key);
      }
    }();
  }

  /// Downloads under way, so two views of one file fetch it once.
  final _downloads = <String, Future<Uint8List>>{};

  /// Names one version of a print file (its time and size); null when the
  /// printer can't say.
  Future<String?> fileKey(String path) async {
    try {
      final m = await _call('server.files.metadata', {'filename': path}, const Duration(seconds: 4));
      if (m case {'modified': final num t, 'size': final num n}) return '$host:$port|$path|$t|$n';
    } catch (_) {}
    return null;
  }

  /// Keeps a print file's [bytes] on this device, if they're all there.
  void keepFile(String key, Uint8List bytes) {
    if (key.endsWith('|${bytes.length}')) FileCache.put(key, bytes).ignore();
  }

  Future<Uint8List> _download(String path) async {
    final req = http.Request('GET', _uri(['server', 'files', 'gcodes', ...path.split('/')]))
      ..headers.addAll(authHeaders);
    final res = await _http.send(req).timeout(const Duration(minutes: 1));
    // A slow printer may take its time; only silence ends the download.
    final out = BytesBuilder(copy: false);
    await for (final chunk in res.stream.timeout(const Duration(seconds: 30))) {
      out.add(chunk);
    }
    if (res.statusCode >= 300) throw MoonrakerError('HTTP ${res.statusCode} from printer');
    return out.takeBytes();
  }

  // --- Power devices (Moonraker [power] sections) ---------------------------

  Future<List<PowerDevice>> powerDevices() async {
    try {
      final r = await _http.get(_uri(['machine', 'device_power', 'devices']),
          headers: authHeaders);
      if (r.statusCode >= 300) return const [];
      return [
        for (final d
            in (jsonDecode(r.body)['result']?['devices'] as List?) ?? const [])
          PowerDevice('${d['device']}', d['status'] == 'on'),
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> setPower(String device, bool on) async => _check(await _http.post(
      _uri(['machine', 'device_power', 'device'],
          {'device': device, 'action': on ? 'on' : 'off'}),
      headers: authHeaders));

  void dispose() {
    _closed = true;
    _stale?.cancel();
    _schedTimer?.cancel();
    _reconnect?.cancel();
    _resub?.cancel();
    _failurePoll?.cancel();
    _closeTransport();
    _statusCtrl.close();
    _consoleCtrl.close();
    _filesCtrl.close();
  }
}

/// Live Z offset limits (mm). Wider than any normal first-layer tweak.
const kZOffsetMin = -0.5, kZOffsetMax = 1.0;

/// How far a Z move of [mm] may go: toward the bed it stops at Z 0. Null
/// when it must not move at all (Z not homed, or already at the bed).
double? safeZStep(double mm, {required double z, required bool zHomed}) {
  if (mm >= 0) return mm;
  if (!zHomed) return null;
  final allowed = -z; // the move that reaches Z 0
  if (allowed > -0.001) return null;
  return mm < allowed ? allowed : mm;
}

/// How far to raise Z before homing so the nozzle clears the bed (3 mm).
double homeLift(double z, {required bool zHomed}) => zHomed && z < 3 ? 3 - z : 0;

/// Whether a live Z offset nudge of [mm] from [current] stays in range.
/// Moves back toward zero are always allowed.
bool zOffsetAllowed(double current, double mm) {
  final next = current + mm;
  if (mm < 0) return next >= kZOffsetMin - 1e-9;
  return next <= kZOffsetMax + 1e-9;
}

/// [key]'s value in [m], made by [make] when missing; keeps only the newest
/// [cap] entries ([m] must keep insertion order, as Dart's default Map does).
V lruPut<K, V>(Map<K, V> m, K key, V Function() make, {int cap = 300}) {
  final v = m.remove(key) ?? make();
  m[key] = v;
  while (m.length > cap) {
    m.remove(m.keys.first);
  }
  return v;
}

/// Moonraker-style metadata read from a G-code's own comments (OrcaSlicer,
/// Creality Print, PrusaSlicer, Cura), for printers whose Moonraker doesn't.
Map<String, dynamic> gcodeMeta(String text) {
  final m = <String, dynamic>{};
  final gen = RegExp(r'^;\s*generated (?:by|with) (\S+?)[ _]+v?(\d[\w.+-]*)', multiLine: true, caseSensitive: false)
      .firstMatch(text);
  if (gen != null) {
    m['slicer'] = gen[1]!.replaceAll('_', ' ').replaceAll(RegExp(r' ?SteamEngine$'), '');
    m['slicer_version'] = gen[2];
  }
  final kv = <String, String>{
    for (final x in RegExp(r'^;[ \t]*([^=\n;:]+?)[ \t]*=[ \t]*(.*?)[ \t\r]*$', multiLine: true).allMatches(text)) x[1]!: x[2]!,
  };
  List<double> nums(String? s) => [for (final p in (s ?? '').split(RegExp(r'[,;]'))) ?double.tryParse(p.trim())];
  int? duration(String? s) {
    if (s == null) return null;
    const unit = {'d': 86400, 'h': 3600, 'm': 60, 's': 1};
    final parts = RegExp(r'(\d+)\s*([dhms])').allMatches(s);
    return parts.isEmpty ? null : parts.fold<int>(0, (t, p) => t + int.parse(p[1]!) * unit[p[2]]!);
  }

  final time = duration(kv['estimated printing time (normal mode)']) ??
      int.tryParse(RegExp(r'^;TIME:(\d+)', multiLine: true).firstMatch(text)?[1] ?? '');
  if (time != null) m['estimated_time'] = time;
  final mm = nums(kv['filament used [mm]']);
  final metres = double.tryParse(RegExp(r'^;Filament used: ([\d.]+)m', multiLine: true).firstMatch(text)?[1] ?? '');
  if (mm.isNotEmpty) m['filament_total'] = mm.fold<double>(0, (a, b) => a + b);
  if (metres != null) m['filament_total'] = metres * 1000;
  final grams = nums(kv['filament used [g]']);
  if (grams.isNotEmpty) m['filament_weight'] = grams;
  final total = double.tryParse(kv['total filament used [g]'] ?? '');
  if (total != null || grams.isNotEmpty) m['filament_weight_total'] = total ?? grams.fold<double>(0, (a, b) => a + b);
  if (kv['filament_type'] case final t?) m['filament_type'] = t;
  if (kv['filament_colour'] case final c?) m['filament_colour'] = c;
  final layer = double.tryParse(kv['layer_height'] ??
      RegExp(r'^;Layer height: ([\d.]+)', multiLine: true).firstMatch(text)?[1] ?? '');
  if (layer != null) m['layer_height'] = layer;
  // Orca / Prusa write "; total toolchanges = N" (or filament change) on multi-tool prints.
  final changes = int.tryParse(kv['total toolchanges'] ?? kv['total filament change'] ?? '');
  if (changes != null) m['tool_changes'] = changes;
  return m;
}

/// Stops an [MoonrakerClient.upload] part-way.
/// The parameters a macro's G-code template reads: params.X or params['X'],
/// with its |default(…) when given. Upper case, first use wins.
List<(String, String?)> macroParamsIn(String gcode) {
  final out = <String, String?>{};
  for (final m in RegExp(r'''params(?:\.(\w+)|\[\s*['"](\w+)['"]\s*\])(?:\s*\|\s*default\(\s*([^)]*?)\s*\))?''').allMatches(gcode)) {
    final name = (m[1] ?? m[2]!).toUpperCase();
    final d = m[3]?.replaceAll(RegExp('''^['"]|['"]\$'''), '');
    if (!out.containsKey(name) || (out[name] == null && d != null)) out[name] = d;
  }
  return [for (final e in out.entries) (e.key, e.value)];
}

/// The MCU's load from Klipper's mcu last_stats, 0–1+ (Mainsail's formula).
double? mcuLoad(Object? stats) {
  if (stats is! Map || stats['mcu_task_avg'] is! num || stats['mcu_task_stddev'] is! num) return null;
  return ((stats['mcu_task_avg'] as num) + 3 * (stats['mcu_task_stddev'] as num)) / 0.0025;
}

/// A webcam snapshot URL as this device must ask for it: relative paths and
/// "localhost" (as seen from the printer) point at the printer.
String? snapshotFor(String url, String host) {
  final u = url.trim();
  if (u.isEmpty) return null;
  if (!u.startsWith('http')) return 'http://$host${u.startsWith('/') ? '' : '/'}$u';
  final p = Uri.tryParse(u);
  if (p != null && (p.host == 'localhost' || p.host == '127.0.0.1')) return p.replace(host: host).toString();
  return u;
}

/// A camera from Moonraker's list and its display settings.
class WebcamInfo {
  final String name, url;
  final bool flipX, flipY;
  final int quarterTurns;
  final double? aspect; // width / height, null when not set
  final String? snapshotUrl; // one still picture, when the camera serves one
  const WebcamInfo(this.name, this.url,
      {this.flipX = false, this.flipY = false, this.quarterTurns = 0, this.aspect, this.snapshotUrl});

  /// "4:3" -> 1.33; anything else -> null.
  static double? parseAspect(String s) {
    final m = RegExp(r'^\s*(\d+(?:\.\d+)?)\s*[:/x]\s*(\d+(?:\.\d+)?)\s*$').firstMatch(s);
    if (m == null) return null;
    final w = double.parse(m[1]!), h = double.parse(m[2]!);
    return w > 0 && h > 0 ? w / h : null;
  }
}

/// How long to wait before reconnect attempt [failures]: quick at first,
/// then every 15 s, every minute after 10 tries; ±30% ([r] in 0–1) so
/// several printers don't all retry at the same moment.
Duration reconnectDelay(int failures, double r) {
  final base = failures <= 3 ? 3000 : failures <= 10 ? 15000 : 60000;
  return Duration(milliseconds: (base * (0.7 + 0.6 * r)).round());
}

/// Back in the app after a while: reconnect home-network links that look
/// online but have been quiet for over 20 s (connections only). Offline
/// printers keep their own retry timer; bridge links have their own check.
void reconnectQuiet() {
  final now = DateTime.now();
  for (final c in _clients.values) {
    if (!c.viaRelay && c.status.online && c.lastSeen != null && now.difference(c.lastSeen!) > const Duration(seconds: 20)) {
      c.reconnect();
    }
  }
}

/// Why a connection failed, in plain words, and never with the API key
/// (the websocket address carries it as ?token=…).
String linkReason(Object e) {
  final m = hideSecrets('$e');
  final l = m.toLowerCase();
  // Network problems first: their text has a port number that could look like "401".
  if (l.contains('refused')) return 'The printer refused the connection (is Moonraker running?)';
  if (l.contains('timed out') || l.contains('timeout')) return 'No answer from the printer (timed out)';
  if (l.contains('failed host lookup') || l.contains('nodename nor servname')) return 'Can\'t find that address on this network';
  if (l.contains('network is unreachable') || l.contains('no route to host')) return 'This device can\'t reach that network';
  if (RegExp(r'http status (401|403)\b|\b(401|403) (unauthorized|forbidden)').hasMatch(l)) {
    return 'Moonraker turned the connection down (wrong or missing API key?)';
  }
  if (l.contains('not upgraded')) return 'Moonraker didn\'t accept the connection (check the API key and port)';
  return m;
}

/// [s] with tokens, keys and passwords in addresses replaced by "…".
String hideSecrets(String s) => s
    .replaceAllMapped(
        RegExp(r"([?&](?:token|api_key|apikey|key|access_token|oneshot_token|pwd|pass|passwd|password|secret|auth)=)[^&\s'\x22]+",
            caseSensitive: false),
        (m) => '${m[1]}…')
    .replaceAll(RegExp(r'PHB1:[A-Za-z0-9_\-=+/]+'), 'PHB1:…')
    .replaceAllMapped(RegExp(r'(\w+://)[^/@\s]+@'), (m) => '${m[1]}…@');

/// A short name for a Klipper state when Moonraker answers but Klipper isn't ready.
String klippyLabel(String state) => switch (state) {
      'shutdown' => 'Klipper shut down',
      'error' => 'Klipper error',
      'startup' => 'Klipper is starting',
      'disconnected' => 'Klipper not running',
      _ => 'Klipper: $state',
    };

/// Whether two Klipper version strings are the same build ("v0.12.0-45-gabc"
/// vs "v0.12.0-45-gabc-dirty"). Null when either can't be read.
bool? sameKlipperBuild(String a, String b) {
  String core(String v) => v.trim().replaceAll(RegExp(r'-dirty$'), '');
  if (core(a).isEmpty || core(b).isEmpty || a == '?' || b == '?') return null;
  return core(a) == core(b);
}

class UploadCancel {
  bool cancelled = false;
  void Function()? _onCancel;
  void cancel() {
    cancelled = true;
    _onCancel?.call();
  }
}
