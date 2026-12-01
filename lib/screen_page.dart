import 'dart:async';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'moonraker.dart';
import 'core_util.dart';
import 'settings.dart';
import 'ui.dart';

/// Width and height from a PNG header, or null.
(int, int)? pngSize(Uint8List b) {
  if (b.length < 24 || b[1] != 0x50 || b[2] != 0x4E || b[3] != 0x47) return null;
  final d = ByteData.sublistView(b);
  final w = d.getUint32(16), h = d.getUint32(20);
  // A broken header (0 or huge) would crash the layout: ignore it.
  return w > 0 && h > 0 && w < 10000 && h < 10000 ? (w, h) : null;
}

/// Whether two pictures are the same bytes (the screen didn't change).
bool samePicture(Uint8List? a, Uint8List b) {
  if (a == null || a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// How long to wait before asking for the next picture: quick for a few
/// seconds after the screen changed or was touched (a menu opening, the
/// clock turning over), else [normal].
Duration nextScreenPoll(DateTime now, DateTime busyUntil, Duration normal, {required bool relay}) {
  if (!now.isBefore(busyUntil)) return normal;
  final fast = Duration(milliseconds: relay ? 150 : 50);
  return fast < normal ? fast : normal;
}

/// The printer's own touchscreen, mirrored and touchable (U1 extended firmware).
class ScreenPage extends StatefulWidget {
  final MoonrakerClient client;
  const ScreenPage({super.key, required this.client});
  @override
  State<ScreenPage> createState() => _ScreenPageState();
}

class _ScreenPageState extends State<ScreenPage> with WidgetsBindingObserver {
  Uint8List? _frame;
  // The picture alone rebuilds for a new frame, not the whole page.
  final _picture = ValueNotifier<Uint8List?>(null);
  DateTime? _frameAt; // when the last picture arrived
  DateTime _busyUntil = DateTime(0); // poll quickly until then
  Completer<void>? _wake; // a touch cuts the wait short
  bool _staleShown = false; // "Last picture … ago" is on screen
  DateTime _burstStart = DateTime(0);
  bool _background = false, _down = false;
  (int, int) _size = (480, 320);
  String? _error;
  bool _alive = true, _paused = false, _viewOnly = false;
  DateTime _lastMove = DateTime(0);
  DateTime _touchErrorAt = DateTime(0);
  Offset _last = Offset.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Awake.hold('printer-screen'); // using the printer's screen: keep ours on
    _loop();
  }

  @override
  void dispose() {
    _alive = false;
    _picture.dispose();
    Awake.release('printer-screen');
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// No polling while the app is in the background (data and battery).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _background = state == AppLifecycleState.paused || state == AppLifecycleState.hidden;

  Future<void> _loop() async {
    while (_alive) {
      // Refresh speed: Fast / Normal / Saver (relay is always gentler).
      final gap = Duration(milliseconds: ((widget.client.viaRelay ? 400 : 150) * switch (settings.text('screenRate')) {
            'fast' => 0.5,
            'saver' => 6,
            _ => 1, // the speed it always had
          }).round());
      if (_paused || _background) {
        await Future.delayed(const Duration(milliseconds: 300));
        continue;
      }
      try {
        final f = await widget.client.screenFrame();
        if (!_alive) return;
        _frameAt = DateTime.now();
        if (!samePicture(_frame, f)) {
          final old = _frame, size = pngSize(f) ?? _size;
          // More may follow (a menu animating): look quickly for a moment, but
          // a screen that never stops changing (a clock with seconds) gets
          // at most 6 s of it, and Saver none.
          final now = DateTime.now();
          if (settings.text('screenRate') != 'saver' && !widget.client.viaRelay) {
            if (!now.isBefore(_busyUntil)) _burstStart = now;
            if (now.difference(_burstStart) < const Duration(seconds: 6)) _busyUntil = now.add(const Duration(seconds: 2));
          }
          _frame = f;
          _picture.value = f;
          if (old != null) WidgetsBinding.instance.addPostFrameCallback((_) => MemoryImage(old).evict());
          // The page itself only when its layout or messages change.
          if (old == null || size != _size || _error != null || _staleShown) {
            setState(() {
              _size = size;
              _error = null;
            });
          }
        } else if (_error != null || _staleShown) {
          setState(() => _error = null); // clears "Last picture … ago" too
        }
      } catch (e) {
        if (!_alive) return;
        setState(() => _error = '$e');
        await Future.delayed(const Duration(seconds: 2));
      }
      final wait = nextScreenPoll(DateTime.now(), _busyUntil, gap, relay: widget.client.viaRelay);
      if (wait > Duration.zero) {
        _wake = Completer<void>();
        await Future.any([Future<void>.delayed(wait), _wake!.future]);
        _wake = null;
      }
    }
  }

  void _touch(String a, Offset p, Size box) {
    if (_viewOnly) return; // look without tapping anything by mistake
    // Exactly one down per up: a tap that turns into a drag mustn't press
    // twice, and a cancelled tap must still let go.
    if (a == 'down') {
      if (_down) return;
      _down = true;
    } else if (a == 'up') {
      if (!_down) return;
      _down = false;
    }
    _last = p;
    // Touching: the screen is about to change, so look again right away and keep looking.
    _busyUntil = DateTime.now().add(const Duration(seconds: 3));
    _burstStart = DateTime.now();
    if (a == 'up' && !(_wake?.isCompleted ?? true)) _wake!.complete();
    final x = (p.dx / box.width * _size.$1).round().clamp(0, _size.$1 - 1);
    final y = (p.dy / box.height * _size.$2).round().clamp(0, _size.$2 - 1);
    widget.client.screenTouch(a, x, y).catchError((Object e) {
      // Say so (once a few seconds, not for every move of a drag).
      final now = DateTime.now();
      if (mounted && now.difference(_touchErrorAt).inSeconds >= 5) {
        _touchErrorAt = now;
        toast(context, 'Touch didn\'t reach the printer: ${cleanError('$e')}', error: true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final f = _frame;
    // "Last picture … ago": remembered, so the next picture knows to clear it.
    final stale = _staleShown = _error != null || (_frameAt != null && !_paused && DateTime.now().difference(_frameAt!).inSeconds > 5);
    return Scaffold(
      appBar: AppBar(title: const Text('Printer screen'), actions: [
        IconButton(
          tooltip: _viewOnly ? 'Allow touches' : 'View only (no touches)',
          icon: Icon(_viewOnly ? Icons.touch_app_outlined : Icons.do_not_touch_outlined),
          onPressed: () => setState(() => _viewOnly = !_viewOnly),
        ),
        IconButton(
          tooltip: _paused ? 'Resume' : 'Freeze the picture',
          icon: Icon(_paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
          onPressed: () => setState(() => _paused = !_paused),
        ),
        PopupMenuButton<String>(
          tooltip: 'Refresh speed',
          icon: const Icon(Icons.speed_rounded),
          initialValue: settings.text('screenRate', 'normal'),
          onSelected: (v) => setState(() => settings.setText('screenRate', v)),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'fast', child: Text('Fast (more data)')),
            PopupMenuItem(value: 'normal', child: Text('Normal')),
            PopupMenuItem(value: 'saver', child: Text('Data saver')),
          ],
        ),
        IconButton(
          tooltip: 'Turn the picture',
          icon: const Icon(Icons.rotate_90_degrees_cw_outlined),
          onPressed: () => setState(() => settings.setNumber('screenTurns', (settings.number('screenTurns', 0) + 1) % 4)),
        ),
        IconButton(
          tooltip: 'Save a screenshot',
          icon: const Icon(Icons.photo_camera_outlined),
          onPressed: _frame == null
              ? null
              : () async {
                  try {
                    final saved = await FilePicker.saveFile(
                        fileName: 'printer-screen-${fmtDate(DateTime.now())}-${DateTime.now().toIso8601String().substring(11, 19).replaceAll(':', '')}.png', bytes: _frame!);
                    if (saved != null && context.mounted) toast(context, 'Screenshot saved');
                  } catch (e) {
                    if (context.mounted) toast(context, 'Could not save: $e', error: true);
                  }
                },
        ),
      ]),
      body: Center(
        child: f == null
            ? (_error == null
                ? const CircularProgressIndicator()
                : StateView.error(_error!, onRetry: () => setState(() => _error = null)))
            // Turned with the button; touches still land in the right place.
            : RotatedBox(
                quarterTurns: settings.number('screenTurns', 0).round() % 4,
                child: AspectRatio(
                aspectRatio: _size.$1 / _size.$2,
                child: LayoutBuilder(builder: (_, c) {
                  final box = c.biggest;
                  return GestureDetector(
                    onTapDown: (d) => _touch('down', d.localPosition, box),
                    onTapUp: (d) => _touch('up', d.localPosition, box),
                    onTapCancel: () => _touch('up', _last, box),
                    onPanStart: (d) => _touch('down', d.localPosition, box),
                    onPanUpdate: (d) {
                      // ponytail: ~20 moves/s is plenty for scrolling lists.
                      final now = DateTime.now();
                      if (now.difference(_lastMove).inMilliseconds < 50) return;
                      _lastMove = now;
                      _touch('move', d.localPosition, box);
                    },
                    onPanEnd: (_) => _touch('up', _last, box),
                    child: Stack(fit: StackFit.expand, children: [
                      RepaintBoundary(
                        child: ValueListenableBuilder<Uint8List?>(
                          valueListenable: _picture,
                          builder: (_, pic, _) => Image.memory(pic ?? f, gaplessPlayback: true, fit: BoxFit.fill),
                        ),
                      ),
                      // Once a picture has arrived, a later error would otherwise
                      // leave an old picture looking live.
                      // Taps do nothing in View only: say so on the picture.
                      if (_viewOnly)
                        Positioned(
                          right: 8,
                          top: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(R.sm)),
                            child: Text('View only', style: T.caption.copyWith(color: Colors.white)),
                          ),
                        ),
                      if (stale)
                        Positioned(
                          left: 8,
                          top: 8,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(R.sm)),
                            child: Text(
                                _error != null ? 'Not updating: ${cleanError(_error!)}' : 'Last picture ${fmtAgo(_frameAt!)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.caption.copyWith(color: Colors.white)),
                          ),
                        ),
                    ]),
                  );
                }),
              ),
              ),
      ),
    );
  }
}
