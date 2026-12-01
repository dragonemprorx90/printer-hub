import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

class FoundPrinter {
  final String host, name;
  final String? klippy, version; // Klipper's state and Moonraker's version, when it said
  final int port; // 7125, or 80 when only the web UI's proxy answers
  FoundPrinter(this.host, this.name, {this.klippy, this.version, this.port = 7125});
}

/// Private IPv4 /24 prefixes ("192.168.68") this device is on.
List<String> lanPrefixes(Iterable<String> addresses) {
  final out = <String>{};
  for (final ip in addresses) {
    final p = ip.split('.');
    if (p.length != 4) continue;
    final a = int.tryParse(p[0]) ?? 0, b = int.tryParse(p[1]) ?? 0;
    final private =
        a == 10 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31);
    if (private) out.add('${p[0]}.${p[1]}.${p[2]}');
  }
  return out.toList();
}

/// Scans the local networks for Moonraker on port 7125, and on port 80
/// where Mainsail/Fluidd's web server passes the API through.
/// ponytail: plain /24 sweep, 48 hosts at a time (both ports at once). mDNS
/// would be quicker but most Klipper images don't advertise Moonraker over it.
/// The /24 networks a scan sweeps ("192.168.68"): this device's private
/// networks plus [extra]. Empty when it's on none (mobile data only).
Future<List<String>> networksToScan({Iterable<String> extra = const []}) async {
  final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
  return {...lanPrefixes([for (final i in ifaces) for (final a in i.addresses) a.address]), ...extra}.toList();
}

Stream<FoundPrinter> discoverPrinters({void Function(double)? onProgress, Iterable<String> extra = const []}) async* {
  final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
  final own = {for (final i in ifaces) for (final a in i.addresses) a.address};
  final hosts = [
    for (final pre in {...lanPrefixes(own), ...extra})
      for (var n = 1; n < 255; n++)
        if (!own.contains('$pre.$n')) '$pre.$n',
  ];
  final client = http.Client();
  try {
    var done = 0;
    for (var i = 0; i < hosts.length; i += 48) {
      final batch = hosts.sublist(i, math.min(i + 48, hosts.length));
      final found = await Future.wait(batch.map((h) async {
        final (direct, web) = await (probeMoonraker(client, h, 7125), probeMoonraker(client, h, 80)).wait;
        return direct ?? web; // Moonraker's own port first
      }));
      done += batch.length;
      onProgress?.call(done / hosts.length);
      for (final f in found) {
        if (f != null) yield f;
      }
    }
  } finally {
    client.close();
  }
}

/// Whether Moonraker answers at [host]:[port], and what it calls itself.
Future<FoundPrinter?> probeMoonraker(http.Client c, String host, int port) async {
  try {
    final r = await c
        .get(Uri.parse('http://$host:$port/server/info'))
        .timeout(const Duration(milliseconds: 900));
    if (r.statusCode != 200 || !r.body.contains('klippy')) return null;
    String? klippy, version;
    try {
      final res = jsonDecode(r.body)['result'];
      klippy = res?['klippy_state']?.toString();
      version = res?['moonraker_version']?.toString().split('-').first;
    } catch (_) {}
    var name = host;
    try {
      final info = await c
          .get(Uri.parse('http://$host:$port/printer/info'))
          .timeout(const Duration(seconds: 2));
      name = '${jsonDecode(info.body)['result']?['hostname'] ?? host}';
    } catch (_) {}
    return FoundPrinter(host, name, klippy: klippy, version: version, port: port);
  } catch (_) {
    return null;
  }
}
