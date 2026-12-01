import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'core_util.dart';

import 'camera.dart';
import 'insights.dart';
import 'moonraker.dart';
import 'printer_page.dart';
import 'settings.dart';
import 'ui.dart';

/// Every printer's camera and status on one screen, for a spare tablet or
/// monitor. Keeps the screen awake while open (toggle in the app bar).
class WallPage extends StatefulWidget {
  final List<Printer> printers;
  const WallPage({super.key, required this.printers});
  @override
  State<WallPage> createState() => _WallPageState();
}

/// Problems first (offline, error, paused), then printing, then idle.
int wallRank(PrinterStatus s) => !s.online || s.state == 'error' || s.state == 'paused'
    ? 0
    : s.state == 'printing'
        ? 1
        : 2;

class _WallPageState extends State<WallPage> {
  bool get _awake => settings.flag('wallAwake');
  bool get _sorted => settings.flag('wallSort', false);
  Timer? _resort;

  @override
  void initState() {
    super.initState();
    if (_awake) Awake.hold('wall');
    // One big printer at a time, next every 15 s (for a TV or a spare tablet).
    // Ticks every second; moves on once the chosen interval has passed.
    _cycleTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_cycle || !mounted || _held || _hover) return;
      if (++_since >= _every) {
        _since = 0;
        setState(() => _at++);
      }
    });
    _watchSummary();
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
    // ponytail: re-sort every 10 s rather than listening to every printer.
    _resort = Timer.periodic(const Duration(seconds: 10), (_) {
      if ((_sorted || _busyOnly) && mounted) setState(() {});
    });
  }

  bool _onTop = false;

  // The title's "2 printing · 1 offline": follows the printers as they change
  // (only the line, not the tiles), instead of waiting for the 30 s clock.
  final _summary = ValueNotifier('');
  final _subs = <StreamSubscription<PrinterStatus>>[];

  void _watchSummary() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    void update() => _summary.value = fleetSummary([for (final p in widget.printers) clientFor(p).status]);
    update();
    for (final p in widget.printers) {
      _subs.add(clientFor(p).stream.listen((_) => update()));
    }
  }

  @override
  void didUpdateWidget(covariant WallPage old) {
    super.didUpdateWidget(old);
    if (old.printers != widget.printers) _watchSummary();
  }

  @override
  void dispose() {
    if (_onTop) keepOnTop(false);
    _cycleTimer?.cancel();
    _clock?.cancel();
    _resort?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _summary.dispose();
    Awake.release('wall'); // other screens may still hold it
    super.dispose();
  }

  bool get _busyOnly => settings.flag('wallBusyOnly', false);
  bool get _cycle => settings.flag('wallCycle', false);
  int get _every => const [5, 15, 30, 60].contains(settings.number('wallCycleSecs', 15).round())
      ? settings.number('wallCycleSecs', 15).round()
      : 15;
  int _since = 0; // seconds since the cycle last moved on
  bool _held = false; // Space pauses the cycle
  bool _hover = false; // the pointer is over the shown printer

  void _step(int by) => setState(() {
        _since = 0;
        _at += by;
      });
  int _at = 0; // which printer the cycle shows
  Timer? _cycleTimer, _clock;
  int get _cols => settings.number('wallCols', 0).round(); // 0 = fit the screen

  List<Printer> get _order {
    final list = [
      for (final p in widget.printers)
        if ((!_busyOnly || const {'printing', 'paused', 'error'}.contains(clientFor(p).status.state)) &&
            // "Hide offline printers" on the printer list applies here too.
            (!settings.flag('hideOffline', false) || clientFor(p).status.online) &&
            // The group picked on the printer list, if any.
            (settings.text('listGroup').isEmpty ||
                !widget.printers.any((x) => settings.text('group.${x.key}') == settings.text('listGroup')) ||
                settings.text('group.${p.key}') == settings.text('listGroup')))
          p,
    ];
    if (_sorted) {
      // List.sort isn't stable; keep the saved order within a rank.
      final idx = {for (final (i, p) in list.indexed) p: i};
      list.sort((a, b) {
        final r = wallRank(clientFor(a).status).compareTo(wallRank(clientFor(b).status));
        return r != 0 ? r : idx[a]!.compareTo(idx[b]!);
      });
    }
    return list;
  }

  void _toggleAwake() {
    settings.setFlag('wallAwake', !_awake);
    Awake.set('wall', _awake);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // Cycle mode: ← → step through printers, Space holds the current one.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _step(-1),
        const SingleActivator(LogicalKeyboardKey.space): () => setState(() => _held = !_held),
      },
      child: Focus(autofocus: true, child: _scaffold(context)),
    );
  }

  Widget _scaffold(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // Two lines in the title bar: shrink rather than overflow with large text.
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Wall · ${fmtTime(DateTime.now())}', maxLines: 1, overflow: TextOverflow.ellipsis),
          ValueListenableBuilder<String>(
            valueListenable: _summary,
            builder: (_, line, _) =>
                Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.caption.copyWith(color: C.muted)),
          ),
        ])),
        actions: [
          IconButton(
            tooltip: _sorted ? 'Sorted: problems first' : 'Saved order',
            isSelected: _sorted,
            icon: const Icon(Icons.sort_rounded),
            selectedIcon: Icon(Icons.sort_rounded, color: C.accent),
            onPressed: () => setState(() => settings.setFlag('wallSort', !_sorted)),
          ),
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
            tooltip: _busyOnly ? 'Showing busy printers only' : 'Showing every printer',
            isSelected: _busyOnly,
            icon: const Icon(Icons.filter_alt_outlined),
            selectedIcon: Icon(Icons.filter_alt_rounded, color: C.accent),
            onPressed: () => setState(() => settings.setFlag('wallBusyOnly', !_busyOnly)),
          ),
          IconButton(
            tooltip: _cycle ? 'Cycling: one printer at a time' : 'Show one printer at a time, in turn',
            isSelected: _cycle,
            icon: const Icon(Icons.slideshow_outlined),
            selectedIcon: Icon(Icons.slideshow_rounded, color: C.accent),
            onPressed: () => setState(() {
              settings.setFlag('wallCycle', !_cycle);
              _hover = false; // the hovered tile may be gone
            }),
          ),
          if (_cycle)
            PopupMenuButton<int>(
              tooltip: 'How long each printer shows',
              icon: const Icon(Icons.timer_outlined),
              initialValue: _every,
              onSelected: (v) => setState(() => settings.setNumber('wallCycleSecs', v.toDouble())),
              itemBuilder: (_) => [
                for (final n in const [5, 15, 30, 60]) PopupMenuItem(value: n, child: Text('Every $n s')),
              ],
            ),
          PopupMenuButton<int>(
            tooltip: 'Columns',
            icon: const Icon(Icons.view_column_outlined),
            initialValue: _cols,
            onSelected: (v) => setState(() => settings.setNumber('wallCols', v.toDouble())),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 0, child: Text('Fit the screen')),
              for (final n in const [1, 2, 3, 4]) PopupMenuItem(value: n, child: Text('$n column${n == 1 ? '' : 's'}')),
            ],
          ),
          IconButton(
            tooltip: _awake ? 'Screen stays on' : 'Screen may sleep',
            isSelected: _awake,
            icon: const Icon(Icons.light_mode_outlined),
            selectedIcon: Icon(Icons.light_mode_rounded, color: C.warn),
            onPressed: _toggleAwake,
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: LayoutBuilder(builder: (context, c) {
        final cols = _cols > 0 ? _cols : (c.maxWidth / 520).floor().clamp(1, 4);
        final order = _order;
        if (order.isEmpty) {
          _hover = false; // the hovered tile is gone
          // Say which filter emptied the wall, and offer to turn it off.
          return StateView.empty(
            Icons.filter_alt_off_outlined,
            widget.printers.isEmpty
                ? 'No printers yet. Add one on the home screen.'
                : _busyOnly
                    ? 'No printer is busy right now.'
                    : 'Every printer is hidden by a filter (offline or group).',
            action: _busyOnly
                ? TextButton(onPressed: () => setState(() => settings.setFlag('wallBusyOnly', false)), child: const Text('Show every printer'))
                : null,
          );
        }
        if (_cycle) {
          final p = order[_at % order.length];
          // Shown under the picture: where you are, and if Space paused it.
          final where = '${_at % order.length + 1} of ${order.length}${_held ? ' · paused (Space)' : ''}';
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Flexible(
                  // The pointer over the tile holds the cycle (desktop).
                  child: MouseRegion(
                    onEnter: (_) => setState(() => _hover = true),
                    onExit: (_) => setState(() => _hover = false),
                    child: AspectRatio(aspectRatio: 16 / 12.5, child: _WallTile(key: ValueKey('cycle ${p.key}'), printer: p)),
                  ),
                ),
                const SizedBox(height: 8),
                Text(where, style: T.caption.copyWith(color: C.muted)),
              ]),
            ),
          );
        }
        // Room for a 16:9 picture plus the status lines below it, at any width.
        final tileW = (c.maxWidth - 32 - (cols - 1) * 16) / cols;
        return GridView.count(
          padding: const EdgeInsets.all(16),
          crossAxisCount: cols,
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
          childAspectRatio: wallTileAspect(tileW, text: MediaQuery.textScalerOf(context).scale(10) / 10),
          children: [
            for (final p in order) _WallTile(key: ValueKey(p.key), printer: p),
          ],
        );
      }),
    );
  }
}

/// Width / height of a wall tile [width] wide: a 16:9 picture plus about
/// 165 px of name, temperatures, note, file and progress (the old fixed
/// 16:12.5 left too little room on phones and overflowed).
/// [text] is the system text size (the status lines grow with it).
double wallTileAspect(double width, {double text = 1}) => width <= 0 ? 1 : width / (width * 9 / 16 + 165 * text);

class _WallTile extends StatelessWidget {
  final Printer printer;
  const _WallTile({super.key, required this.printer});

  // Rebuilt when a setting changes (hiding the camera answers at once).
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: settings, builder: (context, _) => _tile(context));

  Widget _tile(BuildContext context) {
    final client = clientFor(printer);
    void open() => Navigator.push(context, MaterialPageRoute(builder: (_) => PrinterPage(printer: printer)));
    void camera() => Navigator.push(context,
        MaterialPageRoute(builder: (_) => CameraFullscreen(client: client, cameraUrl: printer.cameraUrl, title: printer.name)));
    // Screen readers: the double-tap and long-press gestures as named actions.
    return Semantics(
      container: true,
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Open printer'): open,
        const CustomSemanticsAction(label: 'Camera full screen'): camera,
      },
      child: GestureDetector(
      onDoubleTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PrinterPage(printer: printer))),
      onLongPress: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => CameraFullscreen(client: client, cameraUrl: printer.cameraUrl, title: printer.name))),
      // Desktop: right-click opens the camera full screen too.
      onSecondaryTap: () => Navigator.push(context,
          MaterialPageRoute(builder: (_) => CameraFullscreen(client: client, cameraUrl: printer.cameraUrl, title: printer.name))),
      child: Panel(
      padding: const EdgeInsets.all(8),
      child: Column(children: [
        // A tile's camera can be turned off (saves data on a busy network).
        if (settings.flag('wallCamOff.${printer.key}', false))
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              color: C.surfaceHi,
              alignment: Alignment.center,
              child: TextButton.icon(
                onPressed: () => settings.setFlag('wallCamOff.${printer.key}', false),
                icon: const Icon(Icons.videocam_outlined),
                label: const Text('Show camera'),
              ),
            ),
          )
        else
          Stack(children: [
            // From away, one picture every 5 s per tile (full screen stays live).
            PrinterCamera(client: client, cameraUrl: printer.cameraUrl, relayEvery: const Duration(seconds: 5)),
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                tooltip: 'Hide this camera on the wall',
                visualDensity: VisualDensity.compact,
                // A dark circle behind it, so it shows on a bright picture too.
                style: IconButton.styleFrom(backgroundColor: Colors.black.withValues(alpha: 0.45)),
                icon: const Icon(Icons.videocam_off_outlined, size: 18, color: Colors.white),
                onPressed: () => settings.setFlag('wallCamOff.${printer.key}', true),
              ),
            ),
          ]),
        const SizedBox(height: 8),
        StreamBuilder<PrinterStatus>(
          stream: client.stream,
          initialData: client.status,
          builder: (context, snap) {
            final s = snap.data!;
            final active = s.state == 'printing' || s.state == 'paused';
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Column(children: [
                Row(children: [
                  // The colour you gave the printer.
                  if (settings.printerColor(printer.key) case final col?)
                    Container(
                      width: 4,
                      height: 16,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(color: Color(col), borderRadius: BorderRadius.circular(2)),
                    ),
                  Expanded(
                    // Tap the name to open the printer (double-tap anywhere works too).
                    child: GestureDetector(
                      onTap: open,
                      child: Semantics(button: true, onTapHint: 'Open printer', child: Text(printer.name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
                    ),
                  ),
                  if (client.viaRelay && s.online)
                    Tooltip(
                      message: 'Connected from away, through your home bridge',
                      child: Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.public_rounded, size: 16, color: C.ink(C.accent))),
                    ),
                  StatusPill(state: s.state, online: s.online, gaveUp: client.connectionFailures >= 3, klippy: client.klippy?.$1),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  Icon(Icons.local_fire_department_rounded, size: 15, color: C.hot),
                  // Target after the slash while heating.
                  Text(' ${Units.deg(s.hotend)}${s.hotendTarget > 0 ? '/${Units.deg(s.hotendTarget)}' : ''}  '),
                  Icon(Icons.grid_view_rounded, size: 15, color: C.bed),
                  Text(' ${Units.deg(s.bed)}${s.bedTarget > 0 ? '/${Units.deg(s.bedTarget)}' : ''}'),
                  if (s.led != null)
                    IconButton(
                      tooltip: s.led! ? 'Light off' : 'Light on',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(s.led! ? Icons.lightbulb_rounded : Icons.lightbulb_outline_rounded,
                          size: 18, color: s.led! ? C.warn : C.muted),
                      onPressed: () => run(context, () => client.setLed(!s.led!)),
                    ),
                  const SizedBox(width: 8),
                  if (active)
                    Expanded(
                      child: Text(
                        '${(s.progress * 100).toStringAsFixed(0)}% · ${fmtDuration(s.eta)} left'
                        '${s.eta == null ? '' : ' · done ${fmtTime(DateTime.now().add(Duration(seconds: s.eta!.round())))}'}',
                        textAlign: TextAlign.end,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    )
                  else
                    const Spacer(),
                ]),
                if (!s.online && (client.offlineReason ?? '').isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(cleanError(client.offlineReason!), maxLines: 1, overflow: TextOverflow.ellipsis, style: T.caption.copyWith(color: C.muted)),
                  ),
                if (settings.text('pinNote.${printer.key}') case final pin when pin.isNotEmpty)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text('📌 $pin', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.caption.copyWith(color: C.ink(C.warn))),
                  ),
                if (active) ...[
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                        '${(s.filename ?? '').split('/').last}'
                        '${s.currentLayer != null && (s.totalLayers ?? 0) > 0 ? ' · layer ${s.currentLayer}/${s.totalLayers}' : ''}',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: T.caption.copyWith(color: C.muted)),
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: s.progress,
                      minHeight: 6,
                      backgroundColor: C.surfaceHi,
                      color: s.state == 'paused' ? C.warn : C.accent,
                    ),
                  ),
                ],
              ]),
            );
          },
        ),
      ]),
    )));
  }
}
