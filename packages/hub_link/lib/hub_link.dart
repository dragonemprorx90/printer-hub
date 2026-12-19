/// Pairing codes and end-to-end encryption shared by Printer Hub (the app)
/// and its home bridge. The cloud relay in between only ever sees sealed
/// frames, so it can neither read nor forge printer commands.
library;

import 'dart:convert';
import 'dart:io' show GZipCodec;
import 'dart:math';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Raw bytes per relayed HTTP chunk. Sealed and base64'd twice this stays
/// well under Cloudflare's 1 MiB WebSocket message limit.
const kChunkBytes = 256 * 1024;

/// The bytes a message carries: [LinkCrypto.seal]'s body, or 'b'.
List<int>? bodyOf(Map<String, dynamic> m) => switch (m) {
      {'body': final List<int> b} => b,
      {'b': final String b} => unb64(b),
      _ => null,
    };

String b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
List<int> unb64(String s) =>
    base64Url.decode(s.padRight((s.length + 3) ~/ 4 * 4, '='));

/// What a phone needs to reach a printer through the relay. The bridge shows
/// it once as a code / QR at home. Whoever holds it controls the printer, so
/// it is treated like a password (and can be revoked by re-pairing).
class PairInfo {
  final String relay; // wss://… of the relay
  final String room; // random id
  final List<int> secret; // 32 random bytes, never sent to the relay

  /// ntfy topic URL the bridge pushes alerts to (null = alerts off).
  final String? alerts;

  const PairInfo(this.relay, this.room, this.secret, {this.alerts});

  static const _tag = 'PHB1:';

  factory PairInfo.create(String relay, {Random? rng, String? alerts}) {
    final r = rng ?? Random.secure();
    List<int> bytes(int n) => List.generate(n, (_) => r.nextInt(256));
    return PairInfo(normalizeRelay(relay), b64(bytes(16)), bytes(32), alerts: alerts);
  }

  /// A fresh private ntfy topic URL on [server]. The topic name is random,
  /// so only people holding the pairing code know where alerts go.
  static String newAlertTopic(String server, [Random? rng]) {
    final r = rng ?? Random.secure();
    final id = b64(List.generate(15, (_) => r.nextInt(256)));
    return '${server.trim().replaceAll(RegExp(r'/+$'), '')}/printerhub-$id';
  }

  /// https:// → wss://, trailing slash removed.
  static String normalizeRelay(String url) {
    var u = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (u.startsWith('https://')) u = 'wss://${u.substring(8)}';
    if (u.startsWith('http://')) u = 'ws://${u.substring(7)}';
    if (!u.startsWith('ws://') && !u.startsWith('wss://')) u = 'wss://$u';
    return u;
  }

  String encode() => _tag +
      b64(utf8.encode(jsonEncode(
          {'r': relay, 'o': room, 's': b64(secret), 'n': ?alerts})));

  static PairInfo decode(String code) {
    final c = code.trim();
    if (!c.startsWith(_tag)) {
      throw const FormatException('Not a Printer Hub remote code');
    }
    final Map j;
    try {
      j = jsonDecode(utf8.decode(unb64(c.substring(_tag.length)))) as Map;
    } catch (_) {
      throw const FormatException('Damaged remote code');
    }
    final secret = unb64('${j['s']}');
    if (secret.length != 32 || '${j['o']}'.isEmpty) {
      throw const FormatException('Damaged remote code');
    }
    final n = j['n'];
    return PairInfo('${j['r']}', '${j['o']}', secret,
        alerts: n is String && n.startsWith('http') ? n : null);
  }

  Uri socketUri(String role, String token) => Uri.parse('$relay/v1/room/$room')
      .replace(queryParameters: {'role': role, 'token': token});
}

/// Keys derived from a [PairInfo]: one for sealing frames, one (unrelated)
/// token that proves room membership to the relay.
class LinkCrypto {
  final SecretKey _key;

  /// Sent to the relay; it stores only the SHA-256 ([tokenHash]).
  final String relayToken;

  LinkCrypto._(this._key, this.relayToken);

  static final _aead = Chacha20.poly1305Aead();
  static final _zip = GZipCodec(level: 6);

  static Future<LinkCrypto> forPair(PairInfo p) async {
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final master = SecretKey(p.secret);
    final salt = utf8.encode(p.room);
    final enc = await hkdf.deriveKey(
        secretKey: master, nonce: salt, info: utf8.encode('printerhub/e2e/v1'));
    final tok = await hkdf.deriveKey(
        secretKey: master, nonce: salt, info: utf8.encode('printerhub/relay/v1'));
    return LinkCrypto._(enc, b64(await tok.extractBytes()));
  }

  /// Encrypts [msg]. Result: base64url(nonce ‖ ciphertext ‖ tag).
  ///
  /// [body] goes along compressed, as plain bytes after the JSON and a zero
  /// byte: 'b' would base64 it inside a frame that is base64'd already. Only
  /// for a peer that said it reads these ('z').
  Future<String> seal(Map<String, dynamic> msg, [List<int>? body]) async {
    var clear = utf8.encode(
        jsonEncode({...msg, 'ts': DateTime.now().millisecondsSinceEpoch}));
    if (body != null) {
      clear = (BytesBuilder(copy: false)
            ..add(clear)
            ..addByte(0)
            ..add(_zip.encode(body)))
          .takeBytes();
    }
    final box = await _aead.encrypt(clear, secretKey: _key);
    return b64(box.concatenation());
  }

  /// Decrypts a frame. Throws if it was tampered with, sealed with another
  /// key, or is older than [maxAge] (a replayed command).
  Future<Map<String, dynamic>> open(String frame,
      {Duration maxAge = const Duration(minutes: 10)}) async {
    final box = SecretBox.fromConcatenation(unb64(frame),
        nonceLength: 12, macLength: 16);
    final clear = await _aead.decrypt(box, secretKey: _key);
    final cut = clear.indexOf(0); // never in JSON
    final msg = Map<String, dynamic>.from(
        jsonDecode(utf8.decode(cut < 0 ? clear : clear.sublist(0, cut))) as Map);
    final ts = msg['ts'];
    final age = ts is int ? (DateTime.now().millisecondsSinceEpoch - ts).abs() : -1;
    if (age < 0 || age > maxAge.inMilliseconds) {
      throw const FormatException('Stale or replayed frame');
    }
    if (cut >= 0) msg['body'] = _zip.decode(clear.sublist(cut + 1));
    return msg;
  }
}

/// SHA-256 (hex) of a relay token, as the relay stores it.
Future<String> tokenHash(String token) async {
  final h = await Sha256().hash(utf8.encode(token));
  return h.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// Splits an MJPEG byte stream into JPEG frames (SOI 0xFFD8 … EOI 0xFFD9).
/// Feed chunks with [add]; complete frames come back from it.
class JpegSplitter {
  // ponytail: a corrupt stream without EOI is capped at 4 MB, not unbounded.
  static const _cap = 4 << 20;
  var _d = Uint8List(256 << 10);
  int _len = 0, _scan = 0, _start = -1; // bytes held, where to look on, the frame's start

  List<Uint8List> add(List<int> chunk) {
    if (_len + chunk.length > _d.length) {
      _d = Uint8List(math.max(_d.length * 2, _len + chunk.length))..setRange(0, _len, _d);
    }
    _d.setRange(_len, _len + chunk.length, chunk);
    _len += chunk.length;
    final frames = <Uint8List>[];
    var consumed = 0, i = _scan;
    for (; i + 1 < _len; i++) {
      if (_d[i] != 0xFF) continue;
      if (_d[i + 1] == 0xD8 && _start < 0) {
        _start = i;
      } else if (_d[i + 1] == 0xD9 && _start >= 0) {
        frames.add(_d.sublist(_start, i + 2));
        consumed = i + 2;
        _start = -1;
      }
    }
    // Keep only the unfinished tail; drop garbage before it.
    final from = _start >= 0 ? _start : math.max(consumed, i);
    _d.setRange(0, _len - from, _d, from);
    _len -= from;
    _scan = math.max(0, i - from);
    if (_start >= 0) _start = 0;
    if (_len > _cap) {
      _len = _scan = 0;
      _start = -1;
    }
    return frames;
  }
}
