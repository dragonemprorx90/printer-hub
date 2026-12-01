import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;
import 'package:hub_link/hub_link.dart';

import 'core_util.dart';
import 'moonraker.dart';
import 'settings.dart';
import 'ui.dart';

enum _Mode { probing, mjpeg, webrtc, none, error, stopped }

/// Creality cameras answer only the video section, but libwebrtc always
/// offers audio too and rejects an answer with fewer m-lines than the offer.
/// Rebuild the answer in offer order, declining (port 0) what's missing.
String completeAnswer(String offer, String answer) {
  final nl = answer.contains('\r\n') ? '\r\n' : '\n';
  List<String> sections(String sdp) => sdp.trim().split(RegExp(r'\r?\n(?=m=)'));
  String? midOf(String s) =>
      RegExp(r'^a=mid:(\S+)', multiLine: true).firstMatch(s)?.group(1);

  final ans = sections(answer);
  final byMid = {for (final s in ans.skip(1)) midOf(s): s};
  final out = [ans.first];
  for (final s in sections(offer).skip(1)) {
    final mid = midOf(s);
    final have = byMid[mid];
    if (have != null) {
      out.add(have);
      continue;
    }
    final m = RegExp(r'^m=(\S+) \S+ (\S+) (\S+)').firstMatch(s);
    if (m == null || mid == null) continue;
    out.add(
      [
        'm=${m[1]} 0 ${m[2]} ${m[3]}',
        'c=IN IP4 0.0.0.0',
        'a=mid:$mid',
        'a=inactive',
      ].join(nl),
    );
  }
  return '${out.join(nl)}$nl';
}

/// Creality K1/K2 signalling (`:8000/call/webrtc_local`). Any other URL with
/// "webrtc" in it is camera-streamer's (Snapmaker U1, many Klipper printers).
bool isCrealitySignal(String url) => url.contains('/call/webrtc');

/// Camera URL per printer host, found once per app run. Probing the K2's
/// :8000 endpoint can take seconds, so later opens skip it.
final _detected = <String, String?>{};
final _detectedAt = <String, DateTime>{};

/// Forgets what was found for [host], so the next view probes again
/// (Retry after adding a webcam).
void forgetCamera(String host) {
  _detected.remove(host);
  _detectedAt.remove(host);
  cameraDefaults.remove(host);
  cameraLists.remove(host);
}

/// The camera to use for [client]: [typed] if set, else Creality's WebRTC
/// signalling on :8000, else the first webcam Moonraker knows. Null = none.
Future<String?> detectCamera(MoonrakerClient client, String? typed) async {
  if (typed != null && typed.isNotEmpty) return typed;
  final host = client.host;
  // "No camera" is only trusted for a minute: one may have been added since.
  if (_detected.containsKey(host) &&
      (_detected[host] != null || DateTime.now().difference(_detectedAt[host] ?? DateTime(0)).inSeconds < 60)) {
    return _detected[host];
  }
  final creality = 'http://$host:8000/call/webrtc_local';
  // Both probes at once; Creality wins when it answers.
  final cams = client.webcamList().then<List<WebcamInfo>?>((v) => v).catchError((_) => null);
  try {
    final r = await http.get(Uri.parse(creality)).timeout(const Duration(seconds: 3));
    if (r.statusCode == 200) {
      cameraDefaults.remove(host);
      return _detected[host] = creality;
    }
  } catch (_) {}
  final list = await cams;
  if (list == null) return null; // Moonraker unreachable: don't cache
  _detectedAt[host] = DateTime.now();
  cameraLists[host] = list;
  if (list.isEmpty) {
    cameraDefaults.remove(host);
    return _detected[host] = null;
  }
  // The camera picked in the app, else Moonraker's first.
  final chosen = settings.text('cam.pick.$host');
  final cam = list.firstWhere((w) => w.url == chosen, orElse: () => list.first);
  cameraDefaults[host] = cam;
  return _detected[host] = cam.url;
}

/// Every camera Moonraker lists for a host, for "Switch camera".
final cameraLists = <String, List<WebcamInfo>>{};

/// How Moonraker's web UI shows each host's camera (flip, rotation, aspect),
/// used until the picture is adjusted in the app.
final cameraDefaults = <String, WebcamInfo>{};

/// One WebRTC connection per camera, shared by every view of it and by the
/// Orca panel's snapshot, and kept [linger] after the last user leaves.
/// Creality cameras serve one viewer and refuse a new one for ~30 s after a
/// session ends, so reopening a page or going fullscreen reuses this.
class RtcCamera {
  static final _all = <String, RtcCamera>{};
  static const linger = Duration(seconds: 45);

  final String url;

  /// The video stream once it arrives; back to null if the session drops.
  final stream = ValueNotifier<MediaStream?>(null);
  late final Future<void> ready;
  RTCPeerConnection? _pc;
  int _users = 0;
  Timer? _linger;
  bool _closed = false;

  RtcCamera._(this.url) {
    ready = _connect();
    ready.catchError((_) => close()); // a failed session is never reused
  }

  static RtcCamera acquire(String url) {
    final c = _all.putIfAbsent(url, () => RtcCamera._(url));
    c._users++;
    c._linger?.cancel();
    return c;
  }

  void release() {
    if (--_users > 0 || _closed) return;
    _linger = Timer(linger, close);
  }

  /// Ends the connection now; the next [acquire] starts a fresh one.
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _linger?.cancel();
    if (identical(_all[url], this)) _all.remove(url);
    stream.value = null;
    await _pc?.close();
    _pc = null;
  }

  Future<void> _connect() async {
    final pc = await createPeerConnection({'iceServers': [], 'sdpSemantics': 'unified-plan'});
    if (_closed) return pc.close();
    _pc = pc;
    pc.onTrack = (e) {
      if (e.track.kind == 'video' && e.streams.isNotEmpty && !_closed) stream.value = e.streams.first;
    };
    pc.onConnectionState = (st) {
      if (st == RTCPeerConnectionState.RTCPeerConnectionStateFailed ||
          st == RTCPeerConnectionState.RTCPeerConnectionStateClosed) {
        close();
      }
    };
    // LAN only: host candidates come at once. Send the offer/answer shortly
    // after the first one instead of waiting for gathering to "complete",
    // which can take seconds with several network interfaces.
    final gathered = Completer<void>();
    void done() => gathered.isCompleted ? null : gathered.complete();
    pc.onIceCandidate = (_) => Timer(const Duration(milliseconds: 250), done);
    pc.onIceGatheringState = (s) {
      if (s == RTCIceGatheringState.RTCIceGatheringStateComplete) done();
    };
    final g = gathered.future.timeout(const Duration(seconds: 2), onTimeout: () {});
    if (isCrealitySignal(url)) {
      await _crealitySignal(pc, url, g);
    } else {
      await _cameraStreamerSignal(pc, url, g);
    }
  }

  /// One still frame (PNG) from the live stream, waiting up to [wait] for
  /// the first decoded frame.
  Future<Uint8List> frame({Duration wait = const Duration(seconds: 8)}) async {
    await ready;
    final until = DateTime.now().add(wait);
    while (true) {
      final track = stream.value?.getVideoTracks().firstOrNull;
      if (track != null) {
        try {
          final b = (await track.captureFrame()).asUint8List();
          if (b.length > 1000) return b; // not a blank first frame
        } catch (_) {}
      }
      if (DateTime.now().isAfter(until)) throw 'The camera sent no picture';
      await Future.delayed(const Duration(milliseconds: 250));
    }
  }
}

/// Creality: POST our SDP offer as base64(JSON), receive the answer the
/// same way.
Future<void> _crealitySignal(
  RTCPeerConnection pc,
  String signalUrl,
  Future<void> gathered,
) async {
  await pc.addTransceiver(
    kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
    init: RTCRtpTransceiverInit(direction: TransceiverDirection.RecvOnly),
  );

  await pc.setLocalDescription(await pc.createOffer());
  // Host candidates arrive almost instantly on a LAN.
  await gathered.timeout(const Duration(seconds: 2), onTimeout: () {});
  final local = await pc.getLocalDescription();

  final body = base64.encode(
    utf8.encode(jsonEncode({'type': 'offer', 'sdp': local!.sdp})),
  );
  final r = await http
      .post(
        Uri.parse(signalUrl),
        headers: {'Content-Type': 'plain/text'},
        body: body,
      )
      .timeout(const Duration(seconds: 8));
  // An error page isn't an answer; say what the camera said.
  if (r.statusCode >= 300) throw 'Camera returned HTTP ${r.statusCode}';
  final txt = r.body.trim();
  final answer = jsonDecode(
    txt.startsWith('{') ? txt : utf8.decode(base64.decode(txt)),
  );
  await pc.setRemoteDescription(
    RTCSessionDescription(
      completeAnswer(local.sdp!, '${answer['sdp']}'),
      '${answer['type']}',
    ),
  );
}

/// camera-streamer: the camera offers (JSON), we answer with its session
/// id. With keepAlive it pings over a data channel and wants pongs.
Future<void> _cameraStreamerSignal(
  RTCPeerConnection pc,
  String signalUrl,
  Future<void> gathered,
) async {
  pc.onDataChannel = (ch) =>
      ch.onMessage = (_) => ch.send(RTCDataChannelMessage('pong'));
  Future<Map> post(Map body) async {
    final r = await http
        .post(
          Uri.parse(signalUrl),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 8));
    if (r.statusCode >= 300) throw 'Camera returned HTTP ${r.statusCode}';
    return r.body.trim().isEmpty ? const {} : jsonDecode(r.body) as Map;
  }

  final offer = await post({'type': 'request', 'keepAlive': true});
  await pc.setRemoteDescription(
    RTCSessionDescription('${offer['sdp']}', '${offer['type']}'),
  );
  await pc.setLocalDescription(await pc.createAnswer());
  await gathered.timeout(const Duration(seconds: 2), onTimeout: () {});
  final local = await pc.getLocalDescription();
  await post({'type': 'answer', 'id': offer['id'], 'sdp': local!.sdp});
}

/// Live camera. Picks the transport by itself:
///  * away from home: JPEG frames from the home bridge through the relay,
///  * a camera URL the user typed (MJPEG, or a WebRTC signalling URL),
///  * Creality K1/K2 WebRTC signalling on :8000,
///  * otherwise the first webcam registered in Moonraker (MJPEG or
///    camera-streamer WebRTC).
class PrinterCamera extends StatefulWidget {
  final MoonrakerClient client;
  final String? cameraUrl;
  final BoxFit fit;

  /// Set: with no camera at all, show a slim row instead of a black 16:9 box,
  /// and report it here (so the page can hide the video overlay).
  final ValueNotifier<bool>? missing;

  /// Decode frames at the camera's full size (fullscreen, where you can zoom
  /// in); otherwise at the size they're shown.
  final bool fullSize;

  /// From away, how often to fetch a picture through the home bridge (a
  /// Wall of many tiles asks less often than a printer's own page).
  final Duration relayEvery;
  const PrinterCamera({
    super.key,
    required this.client,
    this.cameraUrl,
    this.fit = BoxFit.cover,
    this.missing,
    this.fullSize = false,
    this.relayEvery = const Duration(milliseconds: 300),
  });

  @override
  State<PrinterCamera> createState() => PrinterCameraState();
}

class PrinterCameraState extends State<PrinterCamera> with WidgetsBindingObserver {
  bool _background = false;

  /// No video while the app is in the background (saves data and battery);
  /// it starts again when you come back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      if (!_background) {
        _background = true;
        _teardown();
      }
    } else if (state == AppLifecycleState.resumed && _background) {
      _background = false;
      // Still out of sight: start when it shows, not now.
      if (_tm != null && !_tm!.value.enabled) {
        _hiddenStop = true;
        return;
      }
      restart();
    }
  }

  _Mode _mode = _Mode.probing;
  String? _error;
  RTCVideoRenderer? _renderer;
  Timer? _watchdog;
  http.Client? _mjpegClient;
  Uint8List? _frame;
  final _frameTimes = <int>[]; // ms of recent frames, for the frame-rate readout
  bool _litByUs = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
    // "Light on while watching": switch it on if it's off, and back off when
    // the view closes (only if we were the ones who turned it on).
    final led = widget.client.status.led;
    if (settings.flag(_lightKey, false) && led == false) {
      _litByUs = true;
      widget.client.setLed(true).catchError((_) {});
    }
  }

  void _tick() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _frameTimes
      ..add(now)
      ..removeWhere((t) => now - t > 3000);
  }

  /// Frames per second over the last 3 s (MJPEG / relay only).
  double get fps => _frameTimes.length < 2 ? 0 : (_frameTimes.length - 1) * 1000 / (_frameTimes.last - _frameTimes.first);

  void _set(_Mode m) {
    if (!mounted) return;
    setState(() => _mode = m);
    widget.missing?.value = m == _Mode.none;
  }

  /// Whether the view is still on screen and nothing restarted it since
  /// [gen] (each teardown starts a new generation).
  bool _live(int gen) => mounted && gen == _gen;

  Future<void> _start() async {
    final gen = _gen;
    _set(_Mode.probing);
    try {
      if (widget.client.viaRelay) return await _startRelay();
      final url = await detectCamera(widget.client, widget.cameraUrl);
      // Left the page (or restarted) during the probe: start nothing.
      if (!_live(gen)) return;
      _url = url;
      if (url == null) return _set(_Mode.none);
      if (url.contains('webrtc')) {
        await _startWebRtc(url, gen);
      } else {
        await _startMjpeg(url, gen);
      }
    } catch (e) {
      if (!_live(gen)) return;
      // A reconnect that failed: wait and try again, so "Reconnecting…" stays true.
      if (_reconnects > 0) return _mjpegLost(gen, '$e');
      _error = '$e';
      _set(_Mode.error);
    }
  }

  int _gen = 0;

  /// Away from home the bridge reads the camera on the LAN and sends JPEG
  /// frames end-to-end encrypted through the relay, a few per second and
  /// only while this view is open.
  Future<void> _startRelay() async {
    final gen = ++_gen;
    var failures = 0;
    while (mounted && gen == _gen) {
      if (!widget.client.viaRelay) return restart(); // home again
      final Uint8List f;
      try {
        f = await widget.client.relayFrame();
        failures = 0;
      } catch (_) {
        // A WebRTC camera that just had a viewer can refuse the bridge for
        // ~30 s; the bridge keeps trying, so ask again a few times.
        if (++failures >= 3) rethrow;
        continue;
      }
      if (!mounted || gen != _gen) return;
      _frame = f;
      _tick();
      _set(_Mode.mjpeg);
      await Future.delayed(widget.relayEvery);
    }
  }

  StreamSubscription<List<int>>? _mjpegSub;
  Timer? _stall, _retry;
  int _reconnects = 0;


  /// The stream ended or stalled: show it, and try again after a pause.
  void _mjpegLost(int gen, String why) {
    if (!_live(gen)) return;
    _error = why;
    _set(_Mode.error);
    _retry?.cancel();
    _retry = Timer(cameraBackoff(_reconnects++), () {
      if (_live(gen)) restart(keepBackoff: true);
    });
  }

  Future<void> _startMjpeg(String url, int gen) async {
    final client = http.Client();
    _mjpegClient = client;
    final res = await client
        .send(http.Request('GET', Uri.parse(url)))
        .timeout(const Duration(seconds: 8));
    if (!_live(gen)) return client.close(); // the view went away while connecting
    if (res.statusCode >= 300) throw 'Camera returned HTTP ${res.statusCode}';
    _set(_Mode.mjpeg);
    final splitter = JpegSplitter();
    void watch() {
      _stall?.cancel();
      _stall = Timer(const Duration(seconds: 10), () => _mjpegLost(gen, 'The camera stopped sending pictures. Reconnecting…'));
    }
    watch();
    _mjpegSub = res.stream.listen(
      (chunk) {
        final frames = splitter.add(chunk);
        if (frames.isNotEmpty && _live(gen)) {
          _reconnects = 0;
          watch();
          _tick();
          // Out of sight (a hidden tab, a covered page): keep the frame, skip the rebuild.
          if (TickerMode.getValuesNotifier(context).value.enabled) {
            setState(() => _frame = frames.last);
          } else {
            _frame = frames.last;
          }
        }
      },
      onError: (Object e) => _mjpegLost(gen, '$e'),
      onDone: () => _mjpegLost(gen, 'The camera stream ended. Reconnecting…'),
      cancelOnError: true,
    );
  }

  RtcCamera? _rtc;
  VoidCallback? _onStream;

  /// Receive-only WebRTC on the LAN (no STUN/TURN), through the shared
  /// [RtcCamera] session for this camera.
  Future<void> _startWebRtc(String signalUrl, int gen) async {
    final renderer = RTCVideoRenderer();
    await renderer.initialize();
    if (!_live(gen)) return renderer.dispose(); // never took the camera: nothing to release
    _renderer = renderer;
    final cam = _rtc = RtcCamera.acquire(signalUrl);
    // A track arrives as soon as the answer is applied, before any media, so
    // only count the camera as live once a real frame has been decoded.
    renderer.onFirstFrameRendered = () {
      _watchdog?.cancel();
      _set(_Mode.webrtc);
    };
    void attach() {
      final st = cam.stream.value;
      if (st != null) {
        renderer.srcObject = st;
      } else if (_mode == _Mode.webrtc && mounted) {
        restart(); // the shared session dropped
      }
    }
    cam.stream.addListener(_onStream = attach);
    attach();
    await cam.ready;

    if (!_live(gen)) return;
    _watchdog = Timer(const Duration(seconds: 8), () async {
      if (_mode != _Mode.probing || !_live(gen)) return;
      // No frame: drop this session (it may be a refused one) and retry a
      // couple of times, the camera can hold on to a session that just closed.
      await cam.close();
      if (_attempts < 3) {
        _attempts++;
        await _teardown();
        if (mounted) _start();
        return;
      }
      _error =
          'The camera answered but sent no video. '
          'Close other camera viewers (Creality app, other devices) and retry.';
      _set(_Mode.error);
    });
  }

  int _attempts = 0;

  /// True once real video (WebRTC) or a first MJPEG frame is showing.
  bool get isLive =>
      _mode == _Mode.webrtc || (_mode == _Mode.mjpeg && _frame != null);

  String get debugState => '$_mode ${_error ?? ''}';

  Future<void> _teardown() async {
    _gen++;
    _watchdog?.cancel();
    _stall?.cancel();
    _retry?.cancel();
    // Cancel before closing the client, so its error can't land on the next session.
    _mjpegSub?.cancel();
    _mjpegSub = null;
    _mjpegClient?.close();
    _mjpegClient = null;
    _frame = null;
    if (_onStream != null) _rtc?.stream.removeListener(_onStream!);
    _onStream = null;
    _rtc?.release();
    _rtc = null;
    await _renderer?.dispose();
    _renderer = null;
  }

  // Out of sight for 5 s (another tab, a page on top, the Wall behind a
  // printer): stop the stream, so N hidden cameras don't keep downloading;
  // start again when it shows.
  ValueListenable<TickerModeData>? _tm;
  Timer? _hideTimer;
  bool _hiddenStop = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tm = TickerMode.getValuesNotifier(context);
    if (!identical(tm, _tm)) {
      _tm?.removeListener(_tickerChanged);
      _tm = tm..addListener(_tickerChanged);
      if (!tm.value.enabled) _tickerChanged(); // already out of sight (a hidden tab, a tile behind a page)
    }
  }

  void _tickerChanged() {
    if (!mounted) return;
    if (!_tm!.value.enabled) {
      _hideTimer ??= Timer(const Duration(seconds: 5), () {
        _hideTimer = null;
        if (!mounted || _tm!.value.enabled || _mode == _Mode.stopped || _mode == _Mode.none) return;
        _hiddenStop = true;
        _teardown();
        _set(_Mode.probing); // no renderer now: show the spinner, not a stale video view
      });
    } else {
      _hideTimer?.cancel();
      _hideTimer = null;
      if (_hiddenStop && _mode != _Mode.stopped) {
        _hiddenStop = false;
        restart(keepBackoff: true);
      }
    }
  }

  /// Releases the camera (e.g. while a fullscreen view has its own session).
  Future<void> stop() async {
    _hiddenStop = false; // paused on purpose: showing it again mustn't restart it
    await _teardown();
    _set(_Mode.stopped);
  }

  Future<void> restart({bool keepBackoff = false}) async {
    await _teardown();
    if (!mounted) return;
    // Retry after "no camera" or an error looks again instead of using the remembered answer.
    if (_mode == _Mode.none || _mode == _Mode.error) forgetCamera(widget.client.host);
    _error = null;
    _attempts = 0;
    if (!keepBackoff) _reconnects = 0;
    _start();
  }

  /// The current frame as image bytes (PNG for WebRTC, JPEG for MJPEG).
  Future<Uint8List?> snapshot() async {
    if (_mode == _Mode.mjpeg) return _frame;
    final track = _renderer?.srcObject?.getVideoTracks().firstOrNull;
    if (track == null) return null;
    final buf = await track.captureFrame();
    return buf.asUint8List();
  }

  String get snapshotExtension => _mode == _Mode.mjpeg ? 'jpg' : 'png';

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_litByUs) widget.client.setLed(false).catchError((_) {});
    _hideTimer?.cancel();
    _tm?.removeListener(_tickerChanged);
    _teardown();
    _shown?.evict(); // the last frame needn't stay in the image cache
    super.dispose();
  }

  Widget _msg(
    IconData icon,
    String text, {
    String? detail,
    bool retry = false,
  }) => Center(
    // Small tiles and large text: shrink the message rather than overflow.
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: Colors.white54, size: 36),
        const SizedBox(height: 8),
        Text(text, style: const TextStyle(color: Colors.white70)),
        if (detail != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 4, 24, 0),
            child: Text(
              detail,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
        // The whole error, for a bug report (it's cut to two lines above).
        if (detail != null)
          TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: Colors.white70),
            onPressed: () {
              // (No password or token from the camera address.)
              Clipboard.setData(ClipboardData(text: hideSecrets('$text\n$detail${_url == null ? '' : '\nCamera: $_url'}')));
              toast(context, 'Error copied');
            },
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: const Text('Copy error'),
          ),
        if (retry)
          TextButton.icon(
            onPressed: restart,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
      ],
    ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (_mode == _Mode.none && widget.missing != null) {
      return Container(
        height: 72,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: C.surface,
          borderRadius: BorderRadius.circular(R.lg),
          border: Border.all(color: C.border),
        ),
        child: Row(children: [
          Icon(Icons.videocam_off_rounded, color: C.muted, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('No camera', style: TextStyle(fontWeight: FontWeight.w600)),
              Text('Set a camera URL in the printer settings',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: T.caption.copyWith(color: C.muted)),
            ]),
          ),
        ]),
      );
    }
    final child = switch (_mode) {
      _Mode.probing => const Center(child: CircularProgressIndicator()),
      _Mode.mjpeg =>
        _frame == null
            ? const Center(child: CircularProgressIndicator())
            : _frameView(),
      _Mode.webrtc when _renderer == null => const Center(child: CircularProgressIndicator()),
      _Mode.webrtc => RTCVideoView(
        _renderer!,
        objectFit: widget.fit == BoxFit.contain
            ? RTCVideoViewObjectFit.RTCVideoViewObjectFitContain
            : RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
      ),
      _Mode.none => _msg(
        Icons.videocam_off_rounded,
        'No camera found',
        detail: 'Set a camera URL in the printer settings',
      ),
      _Mode.error => _msg(
        Icons.error_outline_rounded,
        // While it retries on its own, say which attempt this is.
        _retry?.isActive == true ? 'Reconnecting… (attempt $_reconnects)' : 'Camera unavailable',
        detail: _error,
        retry: true,
      ),
      _Mode.stopped => _msg(
        Icons.pause_circle_outline_rounded,
        'Camera paused',
        retry: true,
      ),
    };
    final dflt = _defaults;
    final turns = _turns, flip = _flip;
    final bright = settings.number(_brightKey, 0), contrast = settings.number(_contrastKey, 1);
    final guide = settings.text(_guideKey, '');
    Widget video = Transform.flip(flipX: flip, flipY: dflt?.flipY ?? false, child: child);
    if (bright != 0 || contrast != 1) {
      // Display only: the picture saved or sent in alerts is unchanged.
      final o = 128 * (1 - contrast) + bright * 255;
      video = ColorFiltered(
        colorFilter: ColorFilter.matrix([
          contrast, 0, 0, 0, o, //
          0, contrast, 0, 0, o,
          0, 0, contrast, 0, o,
          0, 0, 0, 1, 0,
        ]),
        child: video,
      );
    }
    // Screen readers: what the picture is, and whether it's live.
    return Semantics(
      container: true, // the overlay buttons stay their own nodes
      image: true,
      label: switch (_mode) {
        _Mode.mjpeg || _Mode.webrtc => 'Printer camera, live',
        _Mode.stopped => 'Printer camera, paused',
        _Mode.probing => 'Printer camera, connecting',
        _ => 'Printer camera, no picture',
      },
      child: ClipRRect(
      borderRadius: BorderRadius.circular(R.lg),
      child: AspectRatio(
        // Turned a quarter: the box is the other way round.
        aspectRatio: switch (dflt?.aspect ?? 16 / 9) { final a => turns.isOdd ? 1 / a : a },
        child: ColoredBox(
          color: Colors.black,
          child: Stack(fit: StackFit.expand, children: [
            RotatedBox(quarterTurns: turns, child: video),
            if (guide.isNotEmpty) IgnorePointer(child: CustomPaint(painter: _GuidePainter(guide))),
            if (settings.flag(_fpsKey, false) && _mode == _Mode.mjpeg)
              Positioned(
                left: 8,
                bottom: 8,
                child: Text('${fps.toStringAsFixed(1)} fps${widget.client.viaRelay ? ' · via relay' : ''}',
                    style: T.caption.copyWith(color: Colors.white, shadows: const [Shadow(blurRadius: 3)])),
              ),
          ]),
        ),
      ),
    ),
    );
  }

  /// The camera URL in use (null over the relay or before the probe).
  String? _url;

  ImageProvider? _shown; // the frame on screen, dropped from the image cache once replaced

  /// The latest MJPEG frame, decoded at the size it's shown (not the camera's
  /// full size) and kept out of the image cache once the next one is up:
  /// many frames a second otherwise fill the cache and make the page hitch.
  Widget _frameView() => LayoutBuilder(builder: (context, box) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        // Rounded up to 160 px steps, so resizing a window doesn't re-key every frame.
        final w = !widget.fullSize && box.maxWidth.isFinite && box.maxWidth > 0 ? (box.maxWidth * dpr / 160).ceil() * 160 : null;
        final p = ResizeImage.resizeIfNeeded(w, null, MemoryImage(_frame!));
        if (_shown != p) {
          final old = _shown;
          _shown = p;
          if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => old.evict());
        }
        return Image(image: p, gaplessPlayback: true, fit: widget.fit);
      });

  /// Moonraker's flip/rotation/aspect, only for the very camera it describes
  /// (not a typed URL or a Creality camera on the same host).
  WebcamInfo? get _defaults => switch (cameraDefaults[widget.client.host]) {
        final d? when d.url == _url => d,
        _ => null,
      };
  int get _turns => settings.number(_turnsKey, (_defaults?.quarterTurns ?? 0).toDouble()).toInt();
  bool get _flip => settings.flag(_flipKey, _defaults?.flipX ?? false);

  // A second or third camera keeps its own rotation and mirroring; the
  // first keeps the old keys, so existing settings stay.
  String get _camSuffix => switch (cameraLists[widget.client.host]) {
        final l? when l.length > 1 && _url != null && _url != l.first.url && l.any((w) => w.url == _url) =>
          '.${l.indexWhere((w) => w.url == _url)}',
        _ => '',
      };
  String get _turnsKey => 'cam.turns.${widget.client.host}$_camSuffix';
  String get _flipKey => 'cam.flip.${widget.client.host}$_camSuffix';
  String get _brightKey => 'cam.bright.${widget.client.host}';
  String get _contrastKey => 'cam.contrast.${widget.client.host}';
  String get _guideKey => 'cam.guide.${widget.client.host}';
  String get _fpsKey => 'cam.fps.${widget.client.host}';
  String get _lightKey => 'cam.light.${widget.client.host}';

  /// Rotate / flip the picture (mounted upside down or mirrored cameras).
  Future<void> adjust(BuildContext context) async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true, // eleven rows: scroll instead of overflowing short screens
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
          child: ListView(shrinkWrap: true, children: [
          for (final (k, icon, label) in [
            ('rotate', Icons.rotate_right_rounded, 'Rotate 90° right'),
            ('rotateLeft', Icons.rotate_left_rounded, 'Rotate 90° left'),
            ('flip', Icons.flip_rounded, 'Mirror'),
            ('brighter', Icons.brightness_high_rounded, 'Brighter'),
            ('darker', Icons.brightness_low_rounded, 'Darker'),
            ('contrast', Icons.contrast_rounded, 'More contrast'),
            ('less', Icons.contrast_outlined, 'Less contrast'),
            ('grid', Icons.grid_4x4_rounded, 'Grid: ${settings.text(_guideKey) == 'grid' ? 'on' : 'off'}'),
            ('cross', Icons.add_rounded, 'Crosshair: ${settings.text(_guideKey) == 'cross' ? 'on' : 'off'}'),
            ('stamp', Icons.text_fields_rounded,
                'Stamp snapshots with progress: ${settings.flag('cam.stamp', true) ? 'on' : 'off'}'),
            ('fps', Icons.speed_rounded, 'Frame rate: ${settings.flag(_fpsKey, false) ? 'shown' : 'hidden'}'),
            ('light', Icons.lightbulb_outline_rounded,
                'Light on while watching: ${settings.flag(_lightKey, false) ? 'on' : 'off'}'),
            if ((cameraLists[widget.client.host]?.length ?? 0) > 1 && (widget.cameraUrl ?? '').isEmpty)
              ('switch', Icons.switch_video_rounded, 'Camera: ${_defaults?.name.isNotEmpty == true ? _defaults!.name : 'switch'}'),
            ('reset', Icons.restart_alt_rounded, 'Reset'),
          ])
            ListTile(leading: Icon(icon), title: Text(label), onTap: () => Navigator.pop(ctx, k)),
          ]),
        ),
      ),
    );
    if (pick == null || !mounted) return; // the view may have closed while the sheet was up
    if (pick == 'switch') {
      if (!context.mounted) return;
      final cams = cameraLists[widget.client.host] ?? const <WebcamInfo>[];
      final url = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(title: const Text('Camera'), children: [
          for (final (i, w) in cams.indexed)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, w.url),
              child: Row(children: [
                Icon(w.url == _url ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, size: 18),
                const SizedBox(width: 10),
                Expanded(child: Text(w.name.isEmpty ? 'Camera ${i + 1}' : w.name, overflow: TextOverflow.ellipsis)),
              ]),
            ),
        ]),
      );
      if (url == null || url == _url || !mounted) return;
      settings.setText('cam.pick.${widget.client.host}', url);
      forgetCamera(widget.client.host);
      await restart();
      return;
    }
    setState(() {
      if (pick == 'rotate') settings.setNumber(_turnsKey, ((_turns + 1) % 4).toDouble());
      if (pick == 'rotateLeft') settings.setNumber(_turnsKey, ((_turns + 3) % 4).toDouble());
      if (pick == 'flip') settings.setFlag(_flipKey, !_flip);
      if (pick == 'brighter') settings.setNumber(_brightKey, (settings.number(_brightKey, 0) + 0.1).clamp(-0.5, 0.5));
      if (pick == 'darker') settings.setNumber(_brightKey, (settings.number(_brightKey, 0) - 0.1).clamp(-0.5, 0.5));
      if (pick == 'contrast') {
        final c = settings.number(_contrastKey, 1);
        settings.setNumber(_contrastKey, c >= 1.6 ? 1 : c + 0.2);
      }
      if (pick == 'less') settings.setNumber(_contrastKey, (settings.number(_contrastKey, 1) - 0.2).clamp(0.4, 1.6));
      if (pick == 'grid' || pick == 'cross') {
        settings.setText(_guideKey, settings.text(_guideKey) == pick ? '' : pick);
      }
      if (pick == 'stamp') settings.setFlag('cam.stamp', !settings.flag('cam.stamp', true));
      if (pick == 'fps') settings.setFlag(_fpsKey, !settings.flag(_fpsKey, false));
      if (pick == 'light') settings.setFlag(_lightKey, !settings.flag(_lightKey, false));
      if (pick == 'reset') {
        // Back to how the printer's web UI shows it.
        settings.setNumber(_turnsKey, (_defaults?.quarterTurns ?? 0).toDouble());
        settings.setFlag(_flipKey, _defaults?.flipX ?? false);
        settings.setNumber(_brightKey, 0);
        settings.setNumber(_contrastKey, 1);
        settings.setText(_guideKey, '');
      }
    });
  }
}

/// Fullscreen camera with pinch / scroll zoom. The zoom is remembered per camera.
class CameraFullscreen extends StatefulWidget {
  final MoonrakerClient client;
  final String? cameraUrl;
  final String title;
  const CameraFullscreen({
    super.key,
    required this.client,
    this.cameraUrl,
    required this.title,
  });

  @override
  State<CameraFullscreen> createState() => _CameraFullscreenState();
}

class _CameraFullscreenState extends State<CameraFullscreen> {
  String get _key => 'cam.zoom.${widget.client.host}';
  late final _t = TransformationController(savedZoom(settings.strings(_key)));

  bool _onTop = false;
  Offset _tapAt = Offset.zero;
  final _view = GlobalKey<PrinterCameraState>();

  /// Saves the picture on screen to a file.
  Future<void> _snapshot() async {
    final cam = _view.currentState;
    final bytes = await cam?.snapshot();
    if (!mounted) return;
    if (bytes == null || cam == null) return toast(context, 'No picture yet', error: true);
    try {
      final saved = await FilePicker.saveFile(
          fileName: switch (DateTime.now()) {
            final now => '${widget.title.replaceAll(RegExp(r'[^\w.-]'), '_')}-${fmtDate(now)}-${now.toIso8601String().substring(11, 19).replaceAll(':', '')}.${cam.snapshotExtension}',
          },
          bytes: bytes);
      if (saved != null && mounted) toast(context, 'Snapshot saved');
    } catch (e) {
      if (mounted) toast(context, 'Could not save: $e', error: true);
    }
  }

  /// Zooms by [f] around the middle of the view, between 1× and 6×.
  void _zoomBy(double f) {
    final now = _t.value.getMaxScaleOnAxis();
    final to = (now * f).clamp(1.0, 6.0);
    if (to == now) return;
    final size = MediaQuery.sizeOf(context);
    final c = Offset(size.width / 2, size.height / 2);
    final k = to / now;
    _t.value = Matrix4.identity()
      ..translateByDouble(c.dx, c.dy, 0, 1)
      ..scaleByDouble(k, k, 1, 1)
      ..translateByDouble(-c.dx, -c.dy, 0, 1)
      ..multiply(_t.value);
  }

  @override
  void initState() {
    super.initState();
    Awake.hold('fullscreen-camera'); // watching: don't let the screen dim
  }

  @override
  void dispose() {
    Awake.release('fullscreen-camera');
    if (_onTop) keepOnTop(false);
    settings.setStrings(_key, [for (final v in _t.value.storage) '$v']);
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: Text(widget.title),
      actions: [
        if (Platform.isMacOS)
          IconButton(
            tooltip: _onTop ? 'Stop keeping on top' : 'Keep on top of other apps',
            icon: Icon(_onTop ? Icons.push_pin_rounded : Icons.push_pin_outlined),
            onPressed: () {
              setState(() => _onTop = !_onTop);
              keepOnTop(_onTop);
            },
          ),
        IconButton(
          tooltip: 'Save a snapshot (S)',
          icon: const Icon(Icons.photo_camera_outlined),
          onPressed: _snapshot,
        ),
        IconButton(
          tooltip: 'Reset zoom (0)',
          icon: const Icon(Icons.zoom_out_map_rounded),
          onPressed: () => _t.value = Matrix4.identity(),
        ),
      ],
    ),
    // Keyboard: + / − zoom around the middle, 0 resets.
    body: CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.equal): () => _zoomBy(1.25),
        const SingleActivator(LogicalKeyboardKey.equal, shift: true): () => _zoomBy(1.25),
        const SingleActivator(LogicalKeyboardKey.add): () => _zoomBy(1.25),
        const SingleActivator(LogicalKeyboardKey.numpadAdd): () => _zoomBy(1.25),
        const SingleActivator(LogicalKeyboardKey.minus): () => _zoomBy(0.8),
        const SingleActivator(LogicalKeyboardKey.numpadSubtract): () => _zoomBy(0.8),
        const SingleActivator(LogicalKeyboardKey.digit0): () => _t.value = Matrix4.identity(),
        const SingleActivator(LogicalKeyboardKey.keyS): _snapshot,
      },
      child: Focus(
        autofocus: true,
        child: GestureDetector(
          // Double-tap: 2× there, or back to the whole picture.
          onDoubleTapDown: (d) => _tapAt = d.localPosition,
          onDoubleTap: () => _t.value = _t.value.getMaxScaleOnAxis() > 1.01
              ? Matrix4.identity()
              : (Matrix4.identity()
                ..translateByDouble(-_tapAt.dx, -_tapAt.dy, 0, 1)
                ..scaleByDouble(2, 2, 1, 1)),
          child: Stack(children: [
      InteractiveViewer(
        transformationController: _t,
        maxScale: 6,
        child: Center(
          child: PrinterCamera(
            key: _view,
            client: widget.client,
            cameraUrl: widget.cameraUrl,
            fit: BoxFit.contain,
            fullSize: true, // zoom shows real detail
          ),
        ),
      ),
      // Progress over the picture, so fullscreen still tells you how it's going.
      Positioned(
        left: 12,
        right: 12, // long lines wrap instead of running off a phone screen
        bottom: 12,
        child: StreamBuilder<PrinterStatus>(
          stream: widget.client.stream,
          initialData: widget.client.status,
          builder: (_, snap) {
            final s = snap.data!;
            if (s.state != 'printing' && s.state != 'paused') return const SizedBox.shrink();
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(R.md)),
              child: Text(
                '${(s.progress * 100).round()}%${s.eta == null ? '' : ' · ${fmtDuration(s.eta)} left'}'
                '${s.currentLayer == null ? '' : ' · layer ${s.currentLayer}'}'
                // And the temperatures, so fullscreen needs no other screen.
                ' · ${Units.deg(s.hotend)} / ${Units.deg(s.bed)}',
                style: T.small.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
              ),
            );
          },
        ),
      ),
    ]),
        ),
      ),
    ),
  );
}

/// Waits before reconnecting a dropped MJPEG stream: 2 s, 5 s, 15 s, then 30 s.
Duration cameraBackoff(int attempt) => Duration(seconds: const [2, 5, 15, 30][attempt.clamp(0, 3)]);

/// A remembered zoom; anything damaged (wrong length, not numbers,
/// infinities) gives no zoom instead of a crash or a blank view.
Matrix4 savedZoom(List<String> stored) {
  final v = [for (final s in stored) double.tryParse(s)];
  if (v.length != 16 || v.any((x) => x == null || !x.isFinite)) return Matrix4.identity();
  return Matrix4.fromList([for (final x in v) x!]);
}

/// Draws [text] in a dark band along the bottom of a JPEG/PNG and returns a PNG.
Future<Uint8List> stampImage(Uint8List bytes, String text) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final img = (await codec.getNextFrame()).image;
  codec.dispose();
  final w = img.width.toDouble(), h = img.height.toDouble();
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  canvas.drawImage(img, Offset.zero, Paint());
  final band = (h * 0.07).clamp(20, 80).toDouble();
  canvas.drawRect(Rect.fromLTWH(0, h - band, w, band), Paint()..color = const Color(0xAA000000));
  final tp = TextPainter(
    text: TextSpan(text: text, style: TextStyle(color: Colors.white, fontSize: band * 0.5, fontWeight: FontWeight.w600)),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: w - band);
  tp.paint(canvas, Offset(band / 2, h - band + (band - tp.height) / 2));
  final pic = rec.endRecording();
  final out = await pic.toImage(img.width, img.height);
  final data = await out.toByteData(format: ui.ImageByteFormat.png);
  // Native image memory isn't garbage collected: free it per snapshot.
  img.dispose();
  out.dispose();
  pic.dispose();
  return data!.buffer.asUint8List();
}

/// Thirds grid or centre crosshair over the camera, for lining up and
/// checking a first layer.
class _GuidePainter extends CustomPainter {
  final String kind;
  _GuidePainter(this.kind);
  @override
  void paint(Canvas canvas, Size s) {
    final p = Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    if (kind == 'grid') {
      for (var i = 1; i < 3; i++) {
        canvas.drawLine(Offset(s.width * i / 3, 0), Offset(s.width * i / 3, s.height), p);
        canvas.drawLine(Offset(0, s.height * i / 3), Offset(s.width, s.height * i / 3), p);
      }
    } else {
      final c = s.center(Offset.zero);
      canvas.drawLine(c - const Offset(24, 0), c + const Offset(24, 0), p);
      canvas.drawLine(c - const Offset(0, 24), c + const Offset(0, 24), p);
      canvas.drawCircle(c, 10, p..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) => old.kind != kind;
}

/// Small round icon button used over video.
class OverlayButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;
  const OverlayButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.active = false,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 6),
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      style: IconButton.styleFrom(
        backgroundColor: Colors.black.withValues(alpha: 0.45),
        foregroundColor: active ? C.warn : Colors.white,
      ),
    ),
  );
}
