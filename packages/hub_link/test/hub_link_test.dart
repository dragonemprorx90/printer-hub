import 'dart:convert';

import 'package:hub_link/hub_link.dart';
import 'package:test/test.dart';

void main() {
  test('a body travels beside the JSON, whatever bytes are in it', () async {
    final c = await LinkCrypto.forPair(PairInfo.create('wss://r'));
    for (final body in [<int>[], [0, 123, 0, 255], List.generate(300000, (i) => i % 7)]) {
      final m = await c.open(await c.seal({'t': 'res', 'n': 'a\u0000b'}, body));
      expect(m['n'], 'a\u0000b');
      expect(bodyOf(m), body);
    }
    expect(bodyOf(await c.open(await c.seal({'b': b64([1, 2])}))), [1, 2]);
    expect(bodyOf(await c.open(await c.seal({'t': 'cam'}))), isNull);
  });

  test('JPEG frames come out whole however the stream is cut', () {
    final frames = [
      for (var n = 0; n < 4; n++) [0xFF, 0xD8, for (var i = 0; i < 700 * n; i++) i % 251, 0xFF, 0xD9],
    ];
    final stream = [1, 2, 0xFF, ...frames.expand((f) => [...utf8.encode('--b\r\n'), ...f])];
    for (final step in [1, 2, 3, 64, 1000, 1 << 20]) {
      final s = JpegSplitter();
      final got = [
        for (var i = 0; i < stream.length; i += step) ...s.add(stream.sublist(i, (i + step).clamp(0, stream.length))),
      ];
      expect(got, frames, reason: 'cut every $step');
    }
  });

  final pair = PairInfo.create('https://relay.example.workers.dev/');

  test('pair code round-trips and normalises the relay URL', () {
    final back = PairInfo.decode(pair.encode());
    expect(back.relay, 'wss://relay.example.workers.dev');
    expect(back.room, pair.room);
    expect(back.secret, pair.secret);
    expect(pair.secret, hasLength(32));
    expect(back.alerts, isNull);
    final topic = PairInfo.newAlertTopic('https://ntfy.sh/');
    expect(topic, matches(RegExp(r'^https://ntfy\.sh/printerhub-[A-Za-z0-9_-]{20}$')));
    final withAlerts = PairInfo.create('wss://r', alerts: topic);
    expect(PairInfo.decode(withAlerts.encode()).alerts, topic);
    expect(() => PairInfo.decode('PH1:nope'), throwsFormatException);
    expect(() => PairInfo.decode('PHB1:!!!'), throwsFormatException);
  });

  test('sealed frames open with the same pair only', () async {
    final a = await LinkCrypto.forPair(pair);
    final b = await LinkCrypto.forPair(PairInfo.decode(pair.encode()));
    final frame = await a.seal({'t': 'ws', 'd': '{"method":"printer.info"}'});
    expect(frame, isNot(contains('printer.info'))); // relay sees ciphertext
    final msg = await b.open(frame);
    expect(msg['d'], '{"method":"printer.info"}');

    final other = await LinkCrypto.forPair(PairInfo.create('wss://x'));
    expect(other.open(frame), throwsA(anything));
  });

  test('tampered and stale frames are rejected', () async {
    final c = await LinkCrypto.forPair(pair);
    final frame = await c.seal({'t': 'ws'});
    final flipped = frame.substring(0, 20) +
        (frame[20] == 'A' ? 'B' : 'A') +
        frame.substring(21);
    expect(c.open(flipped), throwsA(anything));
    expect(c.open(frame, maxAge: const Duration(milliseconds: -1)),
        throwsFormatException);
  });

  test('relay token is separate from the encryption key', () async {
    final c = await LinkCrypto.forPair(pair);
    final again = await LinkCrypto.forPair(pair);
    expect(c.relayToken, again.relayToken); // deterministic
    expect(c.relayToken, isNot(b64(pair.secret)));
    expect(await tokenHash('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
  });
}
