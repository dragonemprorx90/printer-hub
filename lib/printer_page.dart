import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'camera.dart';
import 'charts.dart';
import 'console_page.dart';
import 'control_page.dart';
import 'files_page.dart';
import 'history_page.dart';
import 'core_errors.dart';
import 'core_help_page.dart';
import 'core_materials.dart';
import 'core_util.dart';
import 'moonraker.dart';
import 'notify.dart';
import 'plotter_page.dart';
import 'printer_parts.dart';
import 'printer_twin.dart';
import 'screen_page.dart';
import 'settings.dart';
import 'tools_page.dart';
import 'u1_panels.dart';
import 'ui.dart';
import 'workshop_page.dart';
import 'insights.dart';

/// One printer: five tabs, bottom bar on phones, side rail on wide screens.
class PrinterPage extends StatefulWidget {
  final Printer printer;
  final int? tab; // open on this tab (0 Overview … 4 History), e.g. from a link
  final String? openFile; // open this file's sheet on the Files tab, e.g. from a link
  const PrinterPage({super.key, required this.printer, this.tab, this.openFile});
  @override
  State<PrinterPage> createState() => _PrinterPageState();
}

/// Whether to show the plotter page now. Decided only while Klipper is ready:
/// with a config error Klipper lists no macros, so a plotter would look like a
/// printer and swap pages (dropping the unsent design) until it is fixed.
bool plotterNow(PrinterStatus s, {required bool was}) => s.online && s.klippy == 'ready' ? s.plotter : was;

class _PrinterPageState extends State<PrinterPage> {
  /// The printer page on screen (for the keep-awake chip), and whether its
  /// chip was switched off by hand this visit.
  static String? open;
  static bool awakeOff = false;
  // Opens on the tab you last used for this printer (Settings → "Open printers on").
  late int _tab = widget.tab ??
      (widget.openFile != null ? 2 : null) ??
      (settings.text('openTab', 'last') == 'last'
      ? settings.number('lastTab.${widget.printer.key}', 0).round().clamp(0, 4)
      : (int.tryParse(settings.text('openTab')) ?? 0).clamp(0, 4));
  late final MoonrakerClient _client = clientFor(widget.printer);
  late final _openFile = ValueNotifier<String?>(widget.openFile); // for the Files tab

  // A pen plotter gets its own page (no temps, filament or slicing). Known
  // once connected; remembered so it opens straight there next time.
  late bool _plotter = _client.status.plotter || settings.flag('plotter.${widget.printer.key}', false);
  StreamSubscription<PrinterStatus>? _kind;

  // On top (not under Settings, the console or a fullscreen camera): alerts
  // for this printer needn't pop up.
  bool _shown() => mounted && (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  void initState() {
    super.initState();
    open = widget.printer.key;
    (printerPages[widget.printer.key] ??= []).add(_shown);
    awakeOff = false;
    if (_tab == 4) _markHistorySeen(); // opened straight on History
    _kind = _client.stream.listen((s) {
      // A new print in the history (e.g. one just failed): redraw the tab dot.
      final last = _client.lastHistory?.$1.firstOrNull;
      final key = last == null ? null : jobKey(last);
      if (key != _lastJob) {
        _lastJob = key;
        if (_tab == 4) _markHistorySeen();
        if (mounted) setState(() {});
      }
      final now = plotterNow(s, was: _plotter);
      if (now == _plotter) return;
      settings.setFlag('plotter.${widget.printer.key}', now);
      setState(() => _plotter = now);
    });
  }

  @override
  void dispose() {
    _kind?.cancel();
    _openFile.dispose();
    Awake.release('printer.${widget.printer.key}');
    if (open == widget.printer.key) open = null;
    printerPages[widget.printer.key]?.remove(_shown);
    super.dispose();
  }

  static const _dest = [
    (Icons.dashboard_outlined, Icons.dashboard_rounded, 'Overview'),
    (Icons.open_with_outlined, Icons.open_with_rounded, 'Control'),
    (Icons.folder_outlined, Icons.folder_rounded, 'Files'),
    (Icons.handyman_outlined, Icons.handyman_rounded, 'Tools'),
    (Icons.history, Icons.history, 'History'),
  ];

  /// A dot on History after a print failed, until History is opened.
  Widget _badge(int tab, Widget icon) {
    if (tab != 4) return icon;
    final last = _client.lastHistory?.$1.firstOrNull;
    final unseen = last != null && endedBadly(last) && settings.text('failSeen.${widget.printer.key}') != jobKey(last);
    return Badge(isLabelVisible: unseen, smallSize: 8, backgroundColor: C.dangerFill, child: icon);
  }

  String? _lastJob;

  // Tools mounts on first visit: its panels rebuild on every status update.
  late final _visited = <int>{_tab};

  void _markHistorySeen() {
    final last = _client.lastHistory?.$1.firstOrNull;
    if (last != null) settings.setText('failSeen.${widget.printer.key}', jobKey(last));
  }

  /// Mute this printer's alerts for a while (or turn them back on).
  Future<void> _mute() async {
    final k = 'mute.${widget.printer.key}';
    if (alertsMuted(widget.printer.key)) {
      settings.setNumber(k, 0);
      settings.setFlag('muteAlways.${widget.printer.key}', false);
      setState(() {});
      return toast(context, 'Alerts on');
    }
    final pick = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('Mute alerts on this device'), subtitle: Text('Home bridge alerts: Tools → Rules → snooze.')),
          ListTile(title: const Text('For 1 hour'), onTap: () => Navigator.pop(ctx, 'hour')),
          ListTile(title: const Text('Until 08:00 tomorrow'), onTap: () => Navigator.pop(ctx, 'tomorrow')),
          ListTile(title: const Text('Always (until I turn it back on)'), onTap: () => Navigator.pop(ctx, 'always')),
        ]),
      ),
    );
    if (pick == null || !mounted) return;
    if (pick == 'always') {
      settings.setFlag('muteAlways.${widget.printer.key}', true);
      return setState(() {});
    }
    settings.setNumber(k, snoozeUntil(pick).millisecondsSinceEpoch.toDouble());
    setState(() {});
  }

  void _go(int i) {
    _visited.add(i);
    if (i == 4) _markHistorySeen();
    settings.setNumber('lastTab.${widget.printer.key}', i.toDouble());
    setState(() => _tab = i);
  }

  @override
  Widget build(BuildContext context) {
    if (_plotter) return PlotterPage(printer: widget.printer, client: _client);
    final tabs = [
      OverviewTab(
          printer: widget.printer, client: _client, onBrowseFiles: () => _go(2), onHistory: () => _go(4), onControl: () => _go(1),
          onOpenFile: (path) {
            _openFile.value = path;
            _go(2);
          }),
      ControlTab(client: _client, printer: widget.printer),
      FilesTab(client: _client, printer: widget.printer, open: _openFile),
      ToolsTab(client: _client, printer: widget.printer),
      HistoryTab(client: _client),
    ];
    // All tabs stay mounted (they load in the background); the shown one
    // fades in and replays its content stagger.
    final body = IndexedStack(index: _tab, children: [
      for (final (i, t) in tabs.indexed) _TabPane(active: i == _tab, child: i == 3 && !_visited.contains(3) ? const SizedBox.shrink() : t),
    ]);
    // Keyboard: Ctrl+Tab / Ctrl+Shift+Tab switch tabs, Ctrl+1…5 jump, Esc goes back.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.tab, control: true): () => _go((_tab + 1) % 5),
        const SingleActivator(LogicalKeyboardKey.tab, control: true, shift: true): () => _go((_tab + 4) % 5),
        const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context),
        const SingleActivator(LogicalKeyboardKey.slash, control: true): () => showShortcuts(context, mac: Theme.of(context).platform == TargetPlatform.macOS),
        const SingleActivator(LogicalKeyboardKey.slash, meta: true): () => showShortcuts(context, mac: Theme.of(context).platform == TargetPlatform.macOS),
        // Ctrl+1…5 (Cmd on a Mac) jump straight to a tab.
        for (final (i, k) in const [
          LogicalKeyboardKey.digit1,
          LogicalKeyboardKey.digit2,
          LogicalKeyboardKey.digit3,
          LogicalKeyboardKey.digit4,
          LogicalKeyboardKey.digit5,
        ].indexed) ...{
          SingleActivator(k, control: true): () => _go(i),
          SingleActivator(k, meta: true): () => _go(i),
        },
      },
      child: Focus(autofocus: true, child: _layout(body)),
    );
  }

  Widget _layout(Widget body) {
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 1000;
      return Scaffold(
        appBar: AppBar(
          title: StreamBuilder<PrinterStatus>(
            stream: _client.stream,
            initialData: _client.status,
            builder: (_, snap) {
              final st = snap.data!;
              final busy = st.online && (st.state == 'printing' || st.state == 'paused');
              // Long-press the title to copy the printer's address.
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onLongPress: () {
                  Clipboard.setData(ClipboardData(text: '${widget.printer.host}:${widget.printer.port}'));
                  toast(context, 'Address copied');
                },
                // At least 48 px tall to press.
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  // The colour you gave this printer, so you know which one you're on.
                  Container(
                    width: 4,
                    height: 18,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        color: Color(settings.printerColor(widget.printer.key) ?? C.accent.toARGB32())),
                  ),
                  Flexible(
                    child: Text(widget.printer.name, overflow: TextOverflow.ellipsis, style: T.title),
                  ),
                ]),
                Text(
                    busy
                        ? '${(st.progress * 100).round()}%${st.eta == null ? '' : ' · done ${fmtTime(DateTime.now().add(Duration(seconds: st.eta!.round())))}'}'
                        : !st.online
                            ? '${widget.printer.host} · offline'
                            // Idle: how long since the last print ended.
                            : switch (lastPrintEnd(_client.lastHistory?.$1 ?? const [])) {
                                final t? when DateTime.now().difference(t).inMinutes >= 5 =>
                                  '${widget.printer.host} · idle ${fmtDuration(DateTime.now().difference(t).inSeconds)}',
                                _ => widget.printer.host,
                              },
                    style: T.caption.copyWith(color: C.muted, fontWeight: FontWeight.w400)),
              ])));
            },
          ),
          actions: [
            // One ⋯ menu for this printer's other screens and its alert mute
            // (the app-wide bell lives on the home screen only).
            PopupMenuButton<String>(
              tooltip: 'More for this printer',
              icon: const Icon(Icons.more_vert_rounded),
              onSelected: (v) {
                switch (v) {
                  case 'console':
                    Navigator.push(context, MaterialPageRoute(builder: (_) => ConsolePage(client: _client)));
                  case 'screen':
                    Navigator.push(context, MaterialPageRoute(builder: (_) => ScreenPage(client: _client)));
                  case 'help':
                    HelpPage.open(context, client: _client);
                  case 'parts':
                    openPrinterParts(context, _client, widget.printer.key);
                  case 'workshop':
                    Navigator.push(context, MaterialPageRoute(builder: (_) => WorkshopPage(client: _client, printer: widget.printer)));
                  case 'mute':
                    _mute();
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'console', child: ListTile(leading: Icon(Icons.terminal), title: Text('Console'))),
                if (_client.hasScreen)
                  const PopupMenuItem(value: 'screen', child: ListTile(leading: Icon(Icons.touch_app_rounded), title: Text('Printer screen'))),
                // Workshop's one home (notes, maintenance, spare parts).
                const PopupMenuItem(value: 'workshop', child: ListTile(leading: Icon(Icons.handyman_outlined), title: Text('Workshop'))),
                const PopupMenuItem(value: 'parts', child: ListTile(leading: Icon(Icons.tune_rounded), title: Text('Printer parts'))),
                const PopupMenuItem(value: 'help', child: ListTile(leading: Icon(Icons.help_outline_rounded), title: Text('Help'))),
                PopupMenuItem(
                  value: 'mute',
                  child: ListTile(
                    leading: Icon(alertsMuted(widget.printer.key) ? Icons.notifications_active_outlined : Icons.notifications_off_outlined),
                    title: Text(alertsMuted(widget.printer.key) ? 'Turn alerts back on' : 'Mute this printer\'s alerts…'),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 4),
            StreamBuilder<PrinterStatus>(
              stream: _client.stream,
              initialData: _client.status,
              builder: (_, s) => Row(mainAxisSize: MainAxisSize.min, children: [
                // Status only: alerts for this printer are muted (⋯ turns them back on).
                if (alertsMuted(widget.printer.key))
                  Tooltip(
                    message: 'Alerts muted for this printer',
                    child: Padding(padding: const EdgeInsets.only(right: 8), child: Icon(Icons.notifications_off_rounded, color: C.muted, size: 20)),
                  ),
                if (_client.viaRelay && s.data!.online)
                  Tooltip(
                    message: 'Connected from away, through your home bridge'
                        '${_client.relayDelay == null ? '' : ' · ${_client.relayDelay!.inMilliseconds} ms'}',
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Icon(Icons.public_rounded, color: C.ink(C.accent), size: 20),
                    ),
                  ),
                StatusPill(state: s.data!.state, online: s.data!.online, gaveUp: _client.connectionFailures >= 3, klippy: _client.klippy?.$1),
              ]),
            ),
            const SizedBox(width: 16),
          ],
        ),
        body: wide
            ? Row(children: [
                NavigationRail(
                  selectedIndex: _tab,
                  onDestinationSelected: _go,
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (final (i, d) in _dest.indexed)
                      NavigationRailDestination(
                        icon: _badge(i, Icon(d.$1)),
                        selectedIcon: Icon(d.$2),
                        label: Text(d.$3),
                      ),
                  ],
                ),
                VerticalDivider(width: 1, color: C.border),
                Expanded(child: body),
              ])
            : body,
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: _go,
                destinations: [
                  for (final (i, d) in _dest.indexed)
                    NavigationDestination(
                      icon: _badge(i, Icon(d.$1)),
                      selectedIcon: Icon(d.$2),
                      label: d.$3,
                    ),
                ],
              ),
      );
    });
  }
}

class _TabPane extends StatefulWidget {
  final bool active;
  final Widget child;
  const _TabPane({required this.active, required this.child});
  @override
  State<_TabPane> createState() => _TabPaneState();
}

class _TabPaneState extends State<_TabPane> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: M.base, value: 1);
  late final _a = CurvedAnimation(parent: _c, curve: M.curve);
  int _epoch = 0;

  @override
  void didUpdateWidget(_TabPane old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) {
      _epoch++;
      if (!M.reduced(context)) _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  // A hidden tab stops its animations and skips status updates
  // (StatusBuilder), so only the tab on screen rebuilds as the printer reports.
  Widget build(BuildContext context) => TickerMode(
        enabled: widget.active,
        child: RevealScope(
        epoch: _epoch,
        child: AnimatedBuilder(
          animation: _a,
          builder: (_, child) => Opacity(
            opacity: _a.value,
            child: Transform.translate(offset: Offset(0, 8 * (1 - _a.value)), child: child),
          ),
          child: widget.child,
        ),
        ),
      );
}

class OverviewTab extends StatefulWidget {
  final Printer printer;
  final MoonrakerClient client;
  final VoidCallback onBrowseFiles;
  final VoidCallback? onHistory, onControl;
  final void Function(String path)? onOpenFile; // a file's sheet on the Files tab
  const OverviewTab({
    super.key,
    this.onHistory,
    this.onControl,
    this.onOpenFile,
    required this.printer,
    required this.client,
    required this.onBrowseFiles,
  });

  @override
  State<OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<OverviewTab> {
  final _cam = GlobalKey<PrinterCameraState>();
  final _camMissing = ValueNotifier(false);
  MoonrakerClient get c => widget.client;

  @override
  void dispose() {
    _camMissing.dispose();
    super.dispose();
  }

  Future<void> _fullscreen() async {
    // At home both views share one WebRTC session (RtcCamera), so the
    // preview keeps running. Away, don't pull relay frames twice.
    final away = c.viaRelay;
    if (away) await _cam.currentState?.stop();
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CameraFullscreen(
            client: c,
            cameraUrl: widget.printer.cameraUrl,
            title: widget.printer.name),
      ),
    );
    if (away) _cam.currentState?.restart();
  }

  Future<void> _snapshot() async {
    final cam = _cam.currentState;
    final bytes = await cam?.snapshot();
    if (!mounted) return;
    if (cam == null || bytes == null) {
      return toast(context, 'No camera image yet', error: true);
    }
    final now = DateTime.now();
    final safe = widget.printer.name.replaceAll(RegExp(r'[^\w-]+'), '_');
    final stamp = now.toIso8601String().substring(11, 19).replaceAll(':', ''); // file names: always 24 h
    var out = bytes, ext = cam.snapshotExtension;
    if (settings.flag('cam.stamp', true)) {
      final s = c.status;
      final busy = s.state == 'printing' || s.state == 'paused';
      try {
        out = await stampImage(bytes, [
          widget.printer.name,
          if (busy) '${(s.progress * 100).round()}%',
          if (busy && s.eta != null) '${fmtDuration(s.eta)} left',
          '${fmtDate(now)} ${fmtClock(now)}',
        ].join('  ·  '));
        ext = 'png';
      } catch (_) {} // keep the plain picture
    }
    try {
      final saved = await FilePicker.saveFile(
        fileName: '$safe-${fmtDate(now)}-$stamp.$ext',
        bytes: out,
      );
      if (saved != null && mounted) toast(context, 'Snapshot saved');
    } catch (e) {
      if (mounted) toast(context, 'Could not save the snapshot: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Built outside the status stream so the video never restarts; its own
    // layer, so a new frame doesn't repaint the panels around it.
    final camera = RepaintBoundary(child: Stack(children: [
      GestureDetector(
        onDoubleTap: _fullscreen, // double-tap the picture for fullscreen
        child: PrinterCamera(key: _cam, client: c, cameraUrl: widget.printer.cameraUrl, missing: _camMissing),
      ),
      Positioned.fill(
        child: ValueListenableBuilder(
          valueListenable: _camMissing,
          builder: (context, missing, _) => missing ? const SizedBox.shrink() : StatusBuilder(
          client: c,
          builder: (context, s) => _CameraOverlay(
            s: s,
            onFullscreen: _fullscreen,
            onSnapshot: _snapshot,
            onLight: (on) => run(context, () => c.setLed(on)),
            onAdjust: () => _cam.currentState?.adjust(context),
          ),
          ),
        ),
      ),
    ]));
    final view = _CameraOr3d(camera: camera, client: c, prefKey: 'live3d.${widget.printer.key}', missing: _camMissing);
    // One Temperatures panel: the gauges and preheat (following the status
    // themselves) above the 1-second chart.
    final chart = RepaintBoundary(
      child: _TempHistory(client: c, top: StatusBuilder(client: c, builder: (context, s) => _Temps(s: s, client: c))),
    );
    return StatusBuilder(
      client: c,
      builder: (context, s) {
        final job = _JobPanel(
            name: widget.printer.name,
            s: s, client: c, onBrowseFiles: widget.onBrowseFiles, onHistory: widget.onHistory, onControl: widget.onControl);
        final cfs = Column(children: [
          _CfsPanel(boxes: s.cfs, client: c),
          if (s.dragon != null) HeaterPanel(s: s, client: c),
        ]);
        // The buttons change only with these; their taps read the live status.
        final actions = _Memo(
          (
            s.state, s.online, s.led, s.homedAxes.isNotEmpty, s.filename, s.jobMeta['layer_height'] != null,
            s.hotendTarget > 0 || s.bedTarget > 0 || (s.chamberHeatable && s.chamberTarget > 0),
            c.canPauseAtLayer, settings.favourites('macros.${widget.printer.key}').join('|'),
            C.dark, C.accent, // its colours come from the theme
          ),
          (_) => _Actions(s: s, client: c, printer: widget.printer),
        );
        const gap = SizedBox(height: 16, width: 16);
        // A note you pinned to this printer (Workshop → Notes), e.g. "0.6 mm nozzle fitted".
        final pin = settings.text('pinNote.${widget.printer.key}');
        final pinned = pin.isEmpty
            ? const SizedBox.shrink()
            : Padding(
                padding: const EdgeInsets.only(bottom: 12),
                // Tap to change the note, long-press to copy it.
                child: InkWell(
                  onTap: () async {
                    final t = await askText(context, 'Pinned note', initial: pin, hint: 'Empty removes it', action: 'Save');
                    if (t != null && mounted) setState(() => settings.setText('pinNote.${widget.printer.key}', t));
                  },
                  onLongPress: () {
                    Clipboard.setData(ClipboardData(text: pin));
                    toast(context, 'Note copied');
                  },
                  child: Hint('📌 $pin'),
                ),
              );
        // What your AI sliced for you on the home bridge, waiting to be checked.
        final prepared = widget.onOpenFile == null
            ? const SizedBox.shrink()
            : PreparedForYou(client: c, onOpen: widget.onOpenFile!);
        return LayoutBuilder(builder: (context, box) {
          if (box.maxWidth >= 860) {
            // Capped on very wide windows, so the camera doesn't push the job panel off screen.
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1400),
                  child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(children: staggered([pinned, prepared, view, gap, job])),
                  ),
                  gap,
                  Expanded(
                    flex: 2,
                    child: Column(children: staggered([chart, gap, cfs, actions])),
                  ),
                ],
              ),
              ),
            ),
            );
          }
          return ListView(padding: const EdgeInsets.all(16), children: staggered([
            pinned,
            prepared,
            view,
            gap,
            job,
            gap,
            chart,
            gap,
            cfs,
            actions,
          ]));
        });
      },
    );
  }
}

/// The camera, or the live 3D view of the printer (built from its data, not video).
class _CameraOr3d extends StatefulWidget {
  final Widget camera;
  final MoonrakerClient client;
  final String prefKey; // remembers Camera or Live 3D per printer

  /// True once the camera view found no camera at all.
  final ValueListenable<bool>? missing;
  const _CameraOr3d({required this.camera, required this.client, required this.prefKey, this.missing});
  @override
  State<_CameraOr3d> createState() => _CameraOr3dState();
}

class _CameraOr3dState extends State<_CameraOr3d> {
  late bool _live = _saved();

  bool _saved() {
    try {
      return settings.flag(widget.prefKey, false);
    } catch (_) {
      return false; // settings not loaded (tests)
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, icon: Icon(Icons.videocam_outlined), label: Text('Camera')),
            ButtonSegment(value: true, icon: Icon(Icons.view_in_ar_outlined), label: Text('Live 3D')),
          ],
          selected: {_live},
          onSelectionChanged: (v) {
            setState(() => _live = v.first);
            try {
              settings.setFlag(widget.prefKey, _live);
            } catch (_) {}
          },
        ),
      ),
      if (_live)
        Panel(
          padding: EdgeInsets.zero,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(aspectRatio: 4 / 3, child: PrinterTwin(client: widget.client)),
          ),
        )
      else if (widget.missing == null)
        widget.camera // already on its own layer
      else
        // No camera at all: never an empty black area. Offer the Live 3D view;
        // the camera view stays (hidden) so a camera added later still shows up.
        ValueListenableBuilder<bool>(
          valueListenable: widget.missing!,
          builder: (context, none, cam) => none
              ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Panel(
                    child: StateView.empty(
                      Icons.videocam_off_outlined,
                      'No camera',
                      action: TextButton.icon(
                        icon: const Icon(Icons.view_in_ar_outlined),
                        label: const Text('Show Live 3D'),
                        onPressed: () {
                          setState(() => _live = true);
                          try {
                            settings.setFlag(widget.prefKey, true);
                          } catch (_) {}
                        },
                      ),
                    ),
                  ),
                  Offstage(child: cam),
                ])
              : cam!,
          child: widget.camera,
        ),
    ]);
  }
}

/// Builds its child again only when [value] changes (records compare by
/// their fields); otherwise reuses the last one.
class _Memo extends StatefulWidget {
  final Object? value;
  final WidgetBuilder builder;
  const _Memo(this.value, this.builder);
  @override
  State<_Memo> createState() => _MemoState();
}

class _MemoState extends State<_Memo> {
  Object? _value;
  Widget? _child;

  @override
  Widget build(BuildContext context) {
    if (_child == null || _value != widget.value) {
      _value = widget.value;
      _child = widget.builder(context);
    }
    return _child!;
  }
}

class _CameraOverlay extends StatelessWidget {
  final PrinterStatus s;
  final VoidCallback onFullscreen, onSnapshot;
  final ValueChanged<bool> onLight;
  final VoidCallback onAdjust;
  const _CameraOverlay({
    required this.s,
    required this.onFullscreen,
    required this.onSnapshot,
    required this.onLight,
    required this.onAdjust,
  });

  @override
  Widget build(BuildContext context) {
    final active = s.state == 'printing' || s.state == 'paused';
    final eta = s.eta;
    return Stack(children: [
      Positioned(
        top: 6,
        right: 6,
        child: Row(children: [
          if (s.led != null)
            OverlayButton(
              icon: s.led! ? Icons.lightbulb_rounded : Icons.lightbulb_outline_rounded,
              tooltip: s.led! ? 'Light off' : 'Light on',
              active: s.led!,
              onPressed: () => onLight(!s.led!),
            ),
          OverlayButton(
              icon: Icons.screen_rotation_alt_rounded,
              tooltip: 'Rotate or mirror',
              onPressed: onAdjust),
          OverlayButton(
              icon: Icons.photo_camera_rounded,
              tooltip: 'Save snapshot',
              onPressed: onSnapshot),
          OverlayButton(
              icon: Icons.fullscreen_rounded,
              tooltip: 'Fullscreen',
              onPressed: onFullscreen),
        ]),
      ),
      if (active)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(R.lg)),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 32, 14, 12),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xC0000000)],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(s.filename ?? '',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white, fontWeight: FontWeight.w700)),
                    ),
                    Text('${(s.progress * 100).toStringAsFixed(0)}%',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800)),
                  ]),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(
                      value: s.progress,
                      minHeight: 5,
                      backgroundColor: Colors.white24,
                      color: s.state == 'paused' ? C.warn : C.accent,
                    ),
                  ),
                  if (eta != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      '${fmtDuration(eta)} left · done '
                      '${fmtTime(DateTime.now().add(Duration(seconds: eta.round())))}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
    ]);
  }
}

class _JobPanel extends StatelessWidget {
  final PrinterStatus s;
  final MoonrakerClient client;
  final VoidCallback onBrowseFiles;
  final VoidCallback? onHistory, onControl;
  final String name;
  const _JobPanel(
      {required this.s, required this.client, required this.onBrowseFiles, required this.name, this.onHistory, this.onControl});

  /// Filament (at this job's material price) plus electricity.
  double _cost(double grams, double secs) =>
      grams / 1000 * settings.pricePerKg('${s.jobMeta['filament_type'] ?? ''}') +
      secs / 3600 * settings.number('printerWatts', 350) / 1000 * settings.number('kwhPrice', 0.30);

  void _objects(BuildContext context) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => _ObjectsSheet(client: client),
      );

  @override
  Widget build(BuildContext context) {
    final active = s.state == 'printing' || s.state == 'paused';
    final scheduled = client.scheduled;
    final banner = scheduled == null
        ? const SizedBox.shrink()
        : Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
            decoration: BoxDecoration(
              color: C.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(R.md),
            ),
            child: Row(children: [
              Icon(Icons.schedule_rounded, color: C.accent, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${scheduled.$1.split('/').last} starts at ${fmtTime(scheduled.$2)}'
                  ' (keep the app open)',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
              TextButton(
                  onPressed: client.cancelScheduled, child: const Text('Cancel')),
            ]),
          );

    if (s.filename == null || !(active || s.state == 'complete')) {
      return Panel(
        title: 'Job',
        main: true, // the screen's main panel: a soft accent line on top
        icon: Icons.layers_outlined,
        child: Column(children: [
          banner,
          _QueueHint(client: client, printing: false),
          Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: (s.online ? C.accent : C.muted).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(R.md),
              ),
              child: Icon(
                s.online ? Icons.check_circle_rounded : Icons.wifi_off_rounded,
                color: s.online ? C.accent : C.muted,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.online ? 'Ready to print' : client.klippy != null ? klippyLabel(client.klippy!.$1) : 'Connecting to printer…',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700)),
                Text(
                  s.online
                      ? (s.message ?? 'Pick a file to start a print')
                      : '${client.lastSeen == null ? '' : 'Last seen ${fmtAgo(client.lastSeen!)}. '}'
                          '${client.offlineReason ?? (client.relay == null && client.connectionFailures >= 3 ? 'Check the printer is on and on the same network. Away from home? Edit the printer on the home screen and add its remote access code.' : 'Check the printer is on and on the same network')}',
                  style: TextStyle(color: C.muted, fontSize: 13),
                ),
                // A Klipper error or a failed connection: say what it means and what to do.
                if ((s.online ? (s.message ?? '') : (client.offlineReason ?? '')) case final raw
                    when explainError(raw) != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                      onPressed: () => showKlipperHint(context, explainError(raw)!, raw),
                      icon: const Icon(Icons.lightbulb_outline_rounded, size: 16),
                      label: const Text('What does this mean?'),
                    ),
                  ),
                if (s.online)
                  if (client.lastHistory?.$1 case final jobs? when jobs.isNotEmpty)
                    // Tap for the History tab.
                    InkWell(
                      onTap: onHistory,
                      child: Text(
                        'Last print: ${jobs.first.filename.split('/').last} · ${jobs.first.status}'
                        '${lastPrintEnd(jobs) == null ? '' : ' · idle for ${fmtDuration(DateTime.now().difference(lastPrintEnd(jobs)!).inSeconds)}'}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: T.caption.copyWith(color: C.muted, decoration: onHistory == null ? null : TextDecoration.underline),
                      ),
                    ),
              ]),
            ),
            // Offline: try now instead of waiting for the next automatic attempt.
            if (!s.online)
              FilledButton.tonalIcon(
                onPressed: () {
                  client.reconnect();
                  toast(context, 'Trying to reach the printer…');
                },
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry now'),
              ),
            // (Files is in the tab bar: no second Files button here.)
          ]),
        ]),
      );
    }
    final layers = s.currentLayer != null && (s.totalLayers ?? 0) > 0
        ? '${s.currentLayer} / ${s.totalLayers}'
        : '—';
    final eta = s.eta;
    final objects = s.objects;
    return Panel(
      title: s.state == 'complete' ? 'Last job' : 'Printing',
      icon: Icons.layers_outlined,
      trailing: active && objects.isNotEmpty
          ? TextButton.icon(
              onPressed: () => _objects(context),
              icon: const Icon(Icons.layers_clear_rounded, size: 18),
              label: Text(
                  'Objects ${objects.length - s.excludedObjects.length}/${objects.length}'),
            )
          : null,
      child: Column(children: [
        banner,
        LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 520;
          final ring = ProgressRing(
            value: s.progress,
            size: wide ? 112 : 80,
            stroke: wide ? 8 : 7,
            color: s.state == 'paused' ? C.warn : null,
          );
          final head = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // Let long names wrap at _ - . rather than mid-word.
            // Long-press to copy the file name.
            GestureDetector(
              onLongPress: () {
                Clipboard.setData(ClipboardData(text: s.filename!.split('/').last));
                toast(context, 'File name copied');
              },
              child: Text(s.filename!.replaceAllMapped(RegExp(r'[_.\-]'), (m) => '${m[0]}\u200B'),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: T.title.copyWith(fontSize: 16)),
            ),
            if (active && eta != null) ...[
              const SizedBox(height: 4),
              Text('${fmtDuration(eta)} left · done ${fmtTime(DateTime.now().add(Duration(seconds: eta.round())))}',
                  style: T.small.copyWith(color: C.muted)),
            ],
          ]);
          final rest = <Widget>[
              const SizedBox(height: 16),
              StatGrid(columns: wide ? 4 : 3, children: [
                StatTile(label: 'Elapsed', value: fmtDuration(s.printDuration)),
                if (active)
                  StatTile(
                      label: 'Started',
                      value: fmtTime(DateTime.now().subtract(Duration(seconds: ((s.raw['print_stats']?['total_duration'] as num?) ?? s.printDuration).round())))),
                StatTile(label: 'Remaining', value: fmtDuration(eta)),
                StatTile(
                  label: 'Done at',
                  value: eta == null
                      ? '—'
                      : fmtTime(DateTime.now().add(Duration(seconds: eta.round()))),
                ),
                StatTile(label: 'Layer', value: layers),
                if (active && s.currentLayer != null && (s.totalLayers ?? 0) > 0)
                  StatTile(label: 'Layers done', value: '${(s.currentLayer! * 100 / s.totalLayers!).clamp(0, 100).round()}%'),
                if (active && s.currentLayer != null && (s.totalLayers ?? 0) > s.currentLayer!)
                  StatTile(label: 'Layers left', value: '${s.totalLayers! - s.currentLayer!}'),
                // What the file still needs, from the slicer's total.
                if (active && s.jobMeta['filament_total'] is num && (s.jobMeta['filament_total'] as num) > s.filamentUsed)
                  StatTile(label: 'Filament to go', value: fmtFilament((s.jobMeta['filament_total'] as num) - s.filamentUsed)),
                StatTile(label: 'Filament', value: '${fmtFilament(s.filamentUsed)} · ${gramsUsed(s.filamentUsed).round()} g'),
                if (paceVsSlicer(s.printDuration, s.fileProgress, (s.jobMeta['estimated_time'] as num?)?.toDouble())
                    case final p? when active)
                  StatTile(label: 'Vs slicer', value: paceText(p)),
                if (active)
                  StatTile(
                      label: 'Cost so far',
                      value: '${settings.text('currency', r'$')}${_cost(gramsUsed(s.filamentUsed), s.printDuration).toStringAsFixed(2)}'
                          '${s.jobMeta['filament_weight_total'] is num && s.jobMeta['estimated_time'] is num ? ' of ${settings.text('currency', r'$')}${_cost((s.jobMeta['filament_weight_total'] as num).toDouble(), (s.jobMeta['estimated_time'] as num).toDouble()).toStringAsFixed(2)}' : ''}'),
                if (s.fans.where((f) => f.label.startsWith('Part')).firstOrNull case final f? when active)
                  StatTile(label: 'Part fan', value: '${(f.value * 100).round()}%'),
                if (active && s.liveSpeed != null)
                  StatTile(label: 'Speed now', value: '${s.liveSpeed!.round()} mm/s'),
                if (s.flowFor(settings.number('filamentDiameter', 1.75)) case final flow? when active && flow > 0.1)
                  StatTile(label: 'Flow now', value: '${flow.toStringAsFixed(1)} mm³/s'),
                if (active && s.position.length > 2)
                  StatTile(label: 'Height', value: '${s.position[2].toStringAsFixed(2)} mm'),
                if (active && (s.currentLayer ?? 0) > 1)
                  StatTile(label: 'Per layer', value: fmtDuration(s.printDuration / s.currentLayer!)),
                if (active && ((s.speedFactor - 1).abs() > 0.01 || (s.flowFactor - 1).abs() > 0.01))
                  // Tap to change them on the Control tab.
                  InkWell(
                    onTap: onControl,
                    child: StatTile(label: 'Speed / flow', value: '${(s.speedFactor * 100).round()}% / ${(s.flowFactor * 100).round()}%'),
                  ),
              ]),
              if (active && (s.etaFactor - 1).abs() > 0.03 && (s.jobMeta['estimated_time'] as num? ?? 0) > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                      'Time left allows for this printer usually running ${((s.etaFactor - 1).abs() * 100).round()}% '
                      '${s.etaFactor < 1 ? 'faster' : 'slower'} than the slicer says.',
                      style: T.caption.copyWith(color: C.muted)),
                ),
              if (active && [s.jobMeta['filament_type'], s.jobMeta['layer_height'], s.jobMeta['slicer']].any((x) => x != null))
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                      [
                        if (s.jobMeta['filament_type'] != null) '${s.jobMeta['filament_type']}'.split(';').toSet().join(' + '),
                        if (s.jobMeta['layer_height'] != null) '${s.jobMeta['layer_height']} mm layers',
                        if (s.jobMeta['slicer'] != null) 'sliced in ${s.jobMeta['slicer']}',
                      ].join(' · '),
                      style: T.caption.copyWith(color: C.muted)),
                ),
              if (active) ...[
                const SizedBox(height: 10),
                Keep((
                  name, s.progress < 0.99, client, s, C.accent, C.muted,
                  // Both go away by themselves when they fire.
                  ProgressAlerts.at('${client.host}:${client.port}'), Reminders.at('${client.host}:${client.port}'),
                ), (_) => Wrap(spacing: 8, runSpacing: 8, children: [
                  ActionChip(
                    avatar: const Icon(Icons.edit_note_rounded, size: 16),
                    label: const Text('Note'),
                    onPressed: () async {
                      // Saved on this print's History entry (Workshop → Notes).
                      final job = await currentJob(client);
                      if (!context.mounted) return;
                      if (job == null) return toast(context, 'This print isn\'t in the printer\'s history yet. Try again in a moment.', error: true);
                      final key = 'jobNote.${client.host}:${client.port}.${jobKey(job)}';
                      final t = await askText(context, 'Note on this print', initial: settings.text(key), action: 'Save');
                      if (t != null) {
                        settings.setText(key, t);
                        if (context.mounted) toast(context, t.isEmpty ? 'Note removed' : 'Note saved');
                      }
                    },
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy status'),
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: statusShare(name, s.filename ?? '', s.progress, s.eta)));
                      toast(context, 'Status copied');
                    },
                  ),
                  _AwakeChip(),
                  // One-off: an alert when the print reaches a percentage.
                  if (s.progress < 0.99)
                  StatefulBuilder(builder: (context, set) {
                    final key = '${client.host}:${client.port}';
                    final at = ProgressAlerts.at(key);
                    if (at != null) {
                      return InputChip(
                        avatar: const Icon(Icons.notifications_active_outlined, size: 16),
                        label: Text('Alert at $at%'),
                        onDeleted: () => set(() => ProgressAlerts.cancel(key)),
                        deleteButtonTooltipMessage: 'Cancel the alert',
                      );
                    }
                    return ActionChip(
                      avatar: const Icon(Icons.percent_rounded, size: 16),
                      label: const Text('Tell me at…'),
                      tooltip: 'An alert when the print reaches a percentage',
                      onPressed: () async {
                        final now = (client.status.progress * 100).floor();
                        final p = await askNumber(context, 'Tell me when it reaches',
                            presets: [for (final x in const [50, 75, 90, 95]) if (x > now) x], unit: '%', min: now + 1, max: 99);
                        if (p == null || !context.mounted) return;
                        ProgressAlerts.set(key, client, p, (st, ended) {
                          notify(ended ? '$name: print ended before $p%' : '$name: $p% done',
                              ended ? 'It ${st.state == 'complete' ? 'finished' : 'stopped'}.' : (st.filename ?? '').split('/').last,
                              printerKey: key);
                        });
                        set(() {});
                      },
                    );
                  }),
                  StatefulBuilder(builder: (context, set) {
                    final key = '${client.host}:${client.port}';
                    final at = Reminders.at(key);
                    if (at != null) {
                      return InputChip(
                        avatar: const Icon(Icons.alarm_on_rounded, size: 16),
                        label: Text('Reminder ${fmtTime(at)}'),
                        tooltip: 'Tap × to cancel the reminder',
                        onDeleted: () => set(() => Reminders.cancel(key)),
                        deleteButtonTooltipMessage: 'Cancel the reminder',
                      );
                    }
                    return ActionChip(
                      avatar: const Icon(Icons.alarm_add_rounded, size: 16),
                      label: const Text('Remind me'),
                      onPressed: () async {
                        final m = await askNumber(context, 'Remind me to check it in',
                            presets: const [10, 30, 60, 120], unit: ' min', min: 1, max: 24 * 60);
                        if (m == null || m <= 0 || !context.mounted) return;
                        // While the app is open or in the background; one per printer.
                        Reminders.set(key, Duration(minutes: m), () {
                          final st = client.status;
                          notify('$name: time to check', '${(st.progress * 100).round()}% done · ${st.state}', printerKey: key);
                        });
                        set(() {});
                        toast(context, 'Reminder at ${fmtTime(Reminders.at(key)!)}');
                      },
                    );
                  }),
                ])),
              ],
          ];
          return wide
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  ring,
                  const SizedBox(width: 20),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [head, ...rest])),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [ring, const SizedBox(width: 16), Expanded(child: head)]),
                  ...rest,
                ]);
        }),
        // The first layer decides most prints: a nudge to look now.
        if (s.state == 'printing' && s.currentLayer == 1)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Hint('First layer: check the lines touch without being scraped. Control → Fine tuning babysteps the height.'),
          ),
        if (active && s.failureWatch != null) _FailureWatch(watch: s.failureWatch!, client: client),
        _QueueHint(client: client, printing: active),
        // Just finished: rate it here (also in History).
        if (s.state == 'complete')
          if (matchFinished(client.lastHistory?.$1 ?? const [], s.filename, printStartedAround(s)) case final j?)
            StatefulBuilder(builder: (context, set) {
              final k = 'rating.${client.host}:${client.port}.${jobKey(j)}';
              final r = settings.number(k, 0).round();
              return Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text('How did it turn out?  ', style: T.small.copyWith(color: C.muted)),
                for (var i = 1; i <= 5; i++)
                  IconButton(
                    tooltip: '$i of 5',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(i <= r ? Icons.star_rounded : Icons.star_outline_rounded, color: i <= r ? C.warn : C.muted),
                    onPressed: () => set(() => settings.setNumber(k, i == r ? 0 : i.toDouble())),
                  ),
              ]);
            }),
      ]),
    );
  }
}

/// The home bridge's failure detector on this print, and whether it pauses.
class _FailureWatch extends StatefulWidget {
  final Map<String, dynamic> watch;
  final MoonrakerClient client;
  const _FailureWatch({required this.watch, required this.client});
  @override
  State<_FailureWatch> createState() => _FailureWatchState();
}

class _FailureWatchState extends State<_FailureWatch> {
  bool? _pause;

  @override
  void initState() {
    super.initState();
    widget.client.dbGet('failure').then((v) {
      if (mounted) setState(() => _pause = v is Map && v['pause'] == true);
    }).catchError((_) {
      if (mounted) setState(() => _pause = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final failing = widget.watch['failing'] == true;
    final color = C.ink(failing ? C.danger : C.accent);
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(R.md),
      ),
      child: Row(children: [
        Icon(failing ? Icons.report_rounded : Icons.verified_user_outlined, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(
          child: Text(failing ? 'Possible failure seen. Check the camera.' : 'Failure watch: looks fine',
              style: T.small),
        ),
        Text('Pause if seen', style: T.caption.copyWith(color: C.muted)),
        Switch(
          value: _pause ?? false,
          onChanged: _pause == null
              ? null
              : (v) async {
                  setState(() => _pause = v);
                  final ok = await run(context, () => widget.client.dbSet('failure', {'pause': v}),
                      done: v ? 'Will pause on a failure' : 'Alert only');
                  if (!ok && mounted) setState(() => _pause = !v); // show what the printer really has
                },
        ),
      ]),
    );
  }
}

class _ObjectsSheet extends StatelessWidget {
  final MoonrakerClient client;
  const _ObjectsSheet({required this.client});

  Future<void> _skip(BuildContext context, PrintObject o) async {
    // Already skipped (e.g. tapped on the map): nothing to ask.
    if (client.status.excludedObjects.contains(o.name)) return toast(context, '${o.name} is already skipped');
    if (await confirm(context, 'Skip ${o.name}?',
            message:
                'The printer stops printing this object for the rest of the job. This cannot be undone.',
            action: 'Skip object',
            danger: true) &&
        context.mounted) {
      run(context, () => client.excludeObject(o.name), done: 'Skipped ${o.name}');
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<PrinterStatus>(
        stream: client.stream,
        initialData: client.status,
        builder: (context, snap) {
          final s = snap.data!;
          final bed = s.axisMax;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('Objects on the plate',
                    style: T.title),
                const SizedBox(height: 4),
                Text('Tap an object to stop printing it (for example a part that came loose).',
                    style: TextStyle(color: C.muted)),
                const SizedBox(height: 4),
                Text(
                    '${s.objects.length - s.excludedObjects.length} printing'
                    '${s.excludedObjects.isEmpty ? '' : ' · ${s.excludedObjects.length} skipped'}'
                    '${s.currentObject == null ? '' : ' · now: ${s.currentObject}'}',
                    style: T.caption.copyWith(color: C.muted)),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: ObjectMap(
                    objects: s.objects,
                    excluded: s.excludedObjects,
                    current: s.currentObject,
                    bedW: bed[0],
                    bedH: bed[1],
                    onTap: (o) => _skip(context, o),
                  ),
                ),
                const SizedBox(height: 12),
                for (final o in s.objects)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      s.excludedObjects.contains(o.name)
                          ? Icons.block_rounded
                          : o.name == s.currentObject
                              ? Icons.print_rounded
                              : Icons.check_box_outline_blank_rounded,
                      color: s.excludedObjects.contains(o.name) ? C.muted : C.accent,
                    ),
                    title: Text(o.name, overflow: TextOverflow.ellipsis),
                    subtitle: o.name == s.currentObject ? Text('Printing now', style: T.caption.copyWith(color: C.ink(C.accent))) : null,
                    trailing: s.excludedObjects.contains(o.name)
                        ? Text('Skipped', style: TextStyle(color: C.muted))
                        : TextButton(
                            onPressed: () => _skip(context, o),
                            child: const Text('Skip')),
                  ),
              ]),
            ),
          );
        },
      );
}

class _Temps extends StatelessWidget {
  final PrinterStatus s;
  final MoonrakerClient client;
  const _Temps({required this.s, required this.client});

  Future<void> _set(BuildContext context, String label, String presetKey,
      Future<void> Function(int) setter) async {
    final v = await askNumber(context, 'Set $label temperature',
        presets: settings.presets(presetKey), max: AppSettings.presetMax(presetKey));
    if (v != null && context.mounted) await run(context, () => setter(v));
  }

  @override
  Widget build(BuildContext context) {
    final tools = s.extruders.isEmpty ? ['extruder'] : s.extruders;
    final gauges = <Widget>[
      for (var i = 0; i < tools.length; i++)
        TempGauge(
          label: tools.length == 1 ? 'Nozzle' : 'T$i',
          icon: Icons.local_fire_department_rounded,
          temp: s.toolTemp(tools[i]),
          target: s.toolTarget(tools[i]),
          max: 320,
          color: C.tools[i % C.tools.length],
          onTap: () => _set(context, tools.length == 1 ? 'nozzle' : 'T$i',
              'nozzle', (t) => client.setToolTemp(tools[i], t)),
          onLongPress: s.toolTarget(tools[i]) > 0 && s.state != 'printing' && s.state != 'paused'
              ? () => run(context, () => client.setToolTemp(tools[i], 0), done: '${tools.length == 1 ? 'Nozzle' : 'T$i'} off')
              : null,
        ),
      TempGauge(
        label: 'Bed',
        icon: Icons.grid_view_rounded,
        temp: s.bed,
        target: s.bedTarget,
        max: 120,
        color: C.bed,
        onTap: () => _set(context, 'bed', 'bed', client.setBed),
        onLongPress: s.bedTarget > 0 && s.state != 'printing' && s.state != 'paused'
            ? () => run(context, () => client.setBed(0), done: 'Bed off')
            : null,
      ),
      if (s.hasChamber)
        TempGauge(
          label: 'Chamber',
          icon: Icons.thermostat_rounded,
          temp: s.chamber,
          target: s.chamberTarget,
          max: 70,
          color: C.chamber,
          onTap: s.chamberHeatable
              ? () => _set(context, 'chamber', 'chamber', client.setChamber)
              : null,
          onLongPress: s.chamberHeatable && s.chamberTarget > 0 && s.state != 'printing' && s.state != 'paused'
              ? () => run(context, () => client.setChamber(0), done: 'Chamber heater off')
              : null,
        ),
    ];
    return LayoutBuilder(builder: (context, c) {
      const gap = 12.0;
      final cols = gauges.length <= 3
          ? gauges.length
          : (c.maxWidth / 130).floor().clamp(2, gauges.length);
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      final busy = s.state == 'printing' || s.state == 'paused';
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: gap, runSpacing: gap, children: [
          for (final g in gauges) SizedBox(width: w, child: g),
        ]),
        // Read-only: other temperature sensors and filament run-out sensors.
        if (s.otherTemps.isNotEmpty || s.filamentSensors.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(spacing: 14, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              for (final (name, t, target) in s.otherTemps)
                Text('$name ${Units.deg(t, unit: true)}${target != null && target > 0 ? ' → ${Units.deg(target, unit: true)}' : ''}',
                    style: T.small.copyWith(color: C.muted)),
              for (final (name, has, on) in s.filamentSensors)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(!on ? Icons.sensors_off_rounded : has ? Icons.check_circle_outline_rounded : Icons.warning_amber_rounded,
                      size: 14, color: !on ? C.muted : has ? C.ink(C.accent) : C.ink(C.warn)),
                  const SizedBox(width: 4),
                  Text('${name.replaceAll('_', ' ')}: ${!on ? 'sensor off' : has ? 'filament in' : 'no filament'}',
                      style: T.small.copyWith(color: !on || has ? C.muted : C.ink(C.warn))),
                ]),
              // Rename, hide or add these (heaters, sensors, fans).
              IconButton(
                tooltip: 'Printer parts',
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.tune_rounded, size: 18, color: C.muted),
                onPressed: () => openPrinterParts(context, client, '${client.host}:${client.port}'),
              ),
            ]),
          ),
        // Printing: the nozzle far outside the material guide's range for the file's filament.
        if (busy && s.hotendTarget > 0)
          if (materialFor('${s.jobMeta['filament_type'] ?? ''}'.split(';').first) case final m?
              when s.hotendTarget < m.nozzleMin - 10 || s.hotendTarget > m.nozzleMax + 10)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Hint(
                  'The nozzle is set to ${Units.deg(s.hotendTarget, unit: true)}; ${m.name} usually prints at '
                  '${Units.deg(m.nozzleMin)}–${Units.deg(m.nozzleMax, unit: true)}.',
                  color: C.ink(C.warn)),
            ),
        if (!busy && s.online) ...[
          const SizedBox(height: 10),
          // One row that scrolls sideways (no lonely second line of chips).
          ChoiceRow(lead: Text('Preheat', style: T.small.copyWith(color: C.muted)), children: [
            for (final (m, n, b, ch) in preheatPresets)
              ActionChip(
                label: Text(m),
                tooltip: 'Nozzle ${Units.deg(n, unit: true)}, bed ${Units.deg(b, unit: true)}${ch > 0 && s.chamberHeatable ? ', chamber ${Units.deg(ch, unit: true)}' : ''}',
                onPressed: () async {
                  if (!await confirm(context, 'Preheat for $m?',
                          message: 'Nozzle ${Units.deg(n, unit: true)}, bed ${Units.deg(b, unit: true)}'
                              '${ch > 0 && s.chamberHeatable ? ', chamber ${Units.deg(ch, unit: true)}' : ''}.',
                          action: 'Heat') ||
                      !context.mounted) {
                    return;
                  }
                  await run(context, () async {
                    await client.setHotend(n);
                    await client.setBed(b);
                    if (ch > 0 && s.chamberHeatable) await client.setChamber(ch);
                  }, done: 'Heating for $m');
                },
              ),
          ]),
        ],
      ]);
    });
  }
}

/// Last 10 minutes of temperatures: Moonraker's store, then live samples.
class _TempHistory extends StatefulWidget {
  final MoonrakerClient client;

  /// Shown above the chart (the gauges and preheat): one Temperatures panel.
  final Widget? top;
  const _TempHistory({required this.client, this.top});
  @override
  State<_TempHistory> createState() => _TempHistoryState();
}

class _TempHistoryState extends State<_TempHistory> {
  static const _window = 600;
  final _data = <String, List<double>>{};
  bool _loaded = false;
  Timer? _timer;

  PrinterStatus get s => widget.client.status;

  String get _chamberKey => s.chamberHeatable
      ? s.chamberHeater
      : s.chamberSensor;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final store = await widget.client.temperatureStore();
      for (final e in store.entries) {
        final v = e.value;
        _data[e.key] = v.length > _window ? v.sublist(v.length - _window) : v;
      }
    } catch (_) {
      // Older Moonraker or no store: the chart just starts empty and fills.
    }
    if (mounted) setState(() => _loaded = true);
  }

  void _add(String key, double v) {
    final l = _data.putIfAbsent(key, () => []);
    l.add(v);
    if (l.length > _window) l.removeAt(0);
  }

  void _tick() {
    if (!_loaded || !s.online) return;
    _add('extruder', s.hotend);
    _add('extruder#target', s.hotendTarget);
    // The other toolheads on multi-tool printers (U1: extruder1..3).
    for (final t in s.extruders.skip(1)) {
      _add(t, s.toolTemp(t));
      _add('$t#target', s.toolTarget(t));
    }
    _add('heater_bed', s.bed);
    _add('heater_bed#target', s.bedTarget);
    if (s.hasChamber) {
      _add(_chamberKey, s.chamber);
      _add('$_chamberKey#target', s.chamberTarget);
    }
    // Samples keep coming in, but only a visible chart repaints (the page's
    // other tabs stay mounted behind this one).
    if (mounted && TickerMode.getValuesNotifier(context).value.enabled) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // How much to show: the last 2, 5 or 10 minutes (samples are kept for 10).
    final mins = const [2, 5, 10].contains(settings.number('chartMins', 10).round()) ? settings.number('chartMins', 10).round() : 10;
    List<double>? tail(List<double>? l) => l == null || l.length <= mins * 60 ? l : l.sublist(l.length - mins * 60);
    Series series(String label, Color color, String key) =>
        Series(label, color, tail(_data[key]) ?? const [], tail(_data['$key#target']));
    return Panel(
      title: 'Temperatures',
      icon: Icons.thermostat_rounded,
      trailing: PopupMenuButton<int>(
        tooltip: 'How much to show',
        icon: const Icon(Icons.schedule_rounded, size: 20),
        initialValue: mins,
        onSelected: (v) => setState(() => settings.setNumber('chartMins', v.toDouble())),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 2, child: Text('Last 2 minutes')),
          PopupMenuItem(value: 5, child: Text('Last 5 minutes')),
          PopupMenuItem(value: 10, child: Text('Last 10 minutes')),
        ],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.top != null) ...[widget.top!, const SizedBox(height: 16)],
        Text('Last $mins min', style: T.caption.copyWith(color: C.muted)),
        const SizedBox(height: 6),
        // The chart redraws every second: its own layer.
        RepaintBoundary(
          child: !_loaded
          ? const SizedBox(
              height: 170, child: Center(child: CircularProgressIndicator()))
          : TempChart(series: [
              series(s.extruders.length > 1 ? 'T0' : 'Nozzle', C.hot, 'extruder'),
              for (final (i, t) in s.extruders.skip(1).indexed)
                series('T${i + 1}', C.tools[(i + 1) % C.tools.length], t),
              series('Bed', C.bed, 'heater_bed'),
              if (s.hasChamber) series('Chamber', C.chamber, _chamberKey),
            ]),
        ),
      ]),
    );
  }
}

class _CfsPanel extends StatelessWidget {
  final List<CfsBox> boxes;
  final MoonrakerClient client;
  const _CfsPanel({required this.boxes, required this.client});

  @override
  Widget build(BuildContext context) {
    if (boxes.isEmpty) return const SizedBox.shrink();
    final limit = settings.number('humidityLimit', 45);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Panel(
        title: 'Filament system',
        icon: Icons.palette_outlined,
        child: Column(children: [
          if ([for (final b in boxes) for (final sl in b.slots) if (!sl.empty && sl.remain != null) sl.remain!]
              case final left when left.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Text('Loaded: ${left.length} spool${left.length == 1 ? '' : 's'}, ${left.fold(0.0, (a, b) => a + b).round()} left in all',
                  style: T.caption.copyWith(color: C.muted)),
            ),
          for (final b in boxes)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                SizedBox(
                  width: 54,
                  child: Text(b.name,
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                for (final slot in b.slots)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: slot.lane == null
                        ? _SlotDot(slot: slot)
                        : InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () => editLane(context, client, slot),
                            child: _SlotDot(slot: slot),
                          ),
                  ),
                const Spacer(),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (b.temperature != null)
                    Text(Units.deg(b.temperature!, unit: true),
                        style: TextStyle(fontSize: 12, color: C.muted)),
                  if (b.humidity != null) ...[
                    Builder(builder: (_) {
                      final k = '${client.host} ${b.name}';
                      _sampleHumidity(k, b.humidity!);
                      return Semantics(
                        label: '${b.name} humidity over the last hours',
                        child: _Sparkline([for (final x in _humidity[k]!) x.$2], b.humidity! >= limit ? C.warn : C.muted),
                      );
                    }),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      if (b.humidity! >= limit)
                        const Icon(Icons.water_drop_rounded,
                            size: 13, color: C.warn),
                      Text('${b.humidity!.toStringAsFixed(0)}% RH',
                          style: TextStyle(
                              fontSize: 12,
                              color: b.humidity! >= limit ? C.warn : C.muted,
                              fontWeight: b.humidity! >= limit
                                  ? FontWeight.w700
                                  : null)),
                    ]),
                  ],
                ]),
              ]),
            ),
        ]),
      ),
    );
  }
}

class _SlotDot extends StatelessWidget {
  final CfsSlot slot;
  const _SlotDot({required this.slot});

  @override
  Widget build(BuildContext context) {
    final tip = slot.empty
        ? 'Slot ${slot.label} · empty'
        : 'Slot ${slot.label} · ${colorName(slot.color!)} ${slot.material}'
            '${slot.remain == null ? '' : ' · ${slot.remain!.toStringAsFixed(0)} left'}';
    return Tooltip(
      message: tip,
      excludeFromSemantics: true,
      child: Semantics(
      label: tip,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: slot.empty ? Colors.transparent : Color(slot.color!),
            border: Border.all(
                color: slot.empty ? C.border : C.text.withValues(alpha: 0.2),
                width: 2),
          ),
          child: slot.empty
              ? Icon(Icons.close_rounded, size: 14, color: C.muted)
              : null,
        ),
        const SizedBox(height: 4),
        Text(slot.label, style: T.caption.copyWith(color: C.muted)),
      ]),
    ));
  }
}

/// Humidity samples per CFS box (one a minute, last 6 hours), while the app runs.
final _humidity = <String, List<(DateTime, double)>>{};

void _sampleHumidity(String key, double h) {
  final l = _humidity.putIfAbsent(key, () => []);
  final now = DateTime.now();
  if (l.isNotEmpty && now.difference(l.last.$1).inSeconds < 60) return;
  l.add((now, h));
  l.removeWhere((x) => now.difference(x.$1).inHours >= 6);
}

/// A small line of recent values.
class _Sparkline extends StatelessWidget {
  final List<double> values;
  final Color color;
  const _Sparkline(this.values, this.color);
  @override
  Widget build(BuildContext context) => values.length < 2
      ? const SizedBox.shrink()
      : SizedBox(width: 60, height: 18, child: CustomPaint(painter: _SparkPainter(values, color)));
}

class _SparkPainter extends CustomPainter {
  final List<double> v;
  final Color color;
  _SparkPainter(this.v, this.color);
  @override
  void paint(Canvas canvas, Size s) {
    final lo = v.reduce((a, b) => a < b ? a : b), hi = v.reduce((a, b) => a > b ? a : b);
    final span = (hi - lo).abs() < 1 ? 1 : hi - lo;
    final path = Path();
    for (var i = 0; i < v.length; i++) {
      final p = Offset(s.width * i / (v.length - 1), s.height - (v[i] - lo) / span * s.height);
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.v.length != v.length || old.v.last != v.last;
}

class _Actions extends StatelessWidget {
  final PrinterStatus s;
  final MoonrakerClient client;
  final Printer printer;
  const _Actions({required this.s, required this.client, required this.printer});

  @override
  Widget build(BuildContext context) {
    final printing = s.state == 'printing', paused = s.state == 'paused';
    final busy = printing || paused;
    final favs = settings.favourites('macros.${printer.key}').toList()..sort();
    return Panel(
      title: 'Quick actions',
      icon: Icons.bolt_rounded,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 10, runSpacing: 10, children: [
          if (busy && client.canPauseAtLayer)
            OutlinedButton.icon(
              onPressed: () async {
                final now = s.currentLayer ?? 0;
                final l = await askNumber(context, 'Pause at layer',
                    presets: [0, now + 1, now + 5, now + 10], unit: '', hint: 'Now on layer $now${(s.totalLayers ?? 0) > 0 ? ' of ${s.totalLayers}' : ''}. 0 turns it off.');
                if (l == null || !context.mounted) return;
                if (pauseLayerError(l, now, s.totalLayers) case final e?) return toast(context, e, error: true);
                await run(context, () => client.pauseAtLayer(l == 0 ? null : l),
                    done: l == 0 ? 'Layer pause off' : 'Pauses at layer $l');
              },
              icon: const Icon(Icons.layers_clear_outlined),
              label: const Text('Pause at layer'),
            ),
          if (busy && client.canPauseAtLayer && (s.jobMeta['layer_height'] as num?) != null)
            OutlinedButton.icon(
              onPressed: () async {
                final mm = await askNumber(context, 'Pause at height', presets: const [5, 10, 20, 50], unit: ' mm');
                if (mm == null || mm <= 0 || !context.mounted) return;
                final l = layerForHeight(mm.toDouble(),
                    layer: (s.jobMeta['layer_height'] as num).toDouble(),
                    first: (s.jobMeta['first_layer_height'] as num?)?.toDouble());
                if (pauseLayerError(l, s.currentLayer ?? 0, s.totalLayers) case final e?) {
                  return toast(context, '$mm mm: $e', error: true);
                }
                await run(context, () => client.pauseAtLayer(l), done: 'Pauses at $mm mm (layer $l)');
              },
              icon: const Icon(Icons.height_rounded),
              label: const Text('Pause at height'),
            ),
          if (!busy && (s.state == 'complete' || s.state == 'cancelled') && (s.filename ?? '').isNotEmpty)
            FilledButton.tonalIcon(
              onPressed: () async {
                final f = s.filename!;
                if (await confirmPrint(context, client, f, title: 'Print ${f.split('/').last} again?') && context.mounted) {
                  run(context, () => client.startPrint(f), done: 'Print started');
                }
              },
              icon: const Icon(Icons.replay_rounded),
              label: const Text('Print again'),
            ),
          if (printing)
            FilledButton.icon(
              onPressed: () => run(context, client.pause),
              icon: const Icon(Icons.pause_rounded),
              label: const Text('Pause'),
            ),
          if (paused)
            FilledButton.icon(
              onPressed: () => run(context, client.resume),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Resume'),
            ),
          if (busy)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: C.danger),
              onPressed: () async {
                if (await confirm(context, 'Cancel this print?',
                        message: 'This cannot be undone. ${fmtDuration(s.printDuration)} of printing and '
                            '${gramsUsed(s.filamentUsed).round()} g of filament so far will be lost.',
                        action: 'Cancel print',
                        danger: true) &&
                    context.mounted &&
                    await confirmAway(context, client.viaRelay, 'cancel the print') &&
                    context.mounted) {
                  final job = await currentJob(client);
                  if (!context.mounted) return;
                  final ok = await run(context, client.cancel);
                  if (!ok || job == null || !context.mounted) return;
                  // Optional: why, for Workshop → Why prints failed.
                  final why = await showModalBottomSheet<String>(
                    context: context,
                    builder: (ctx) => SafeArea(
                      child: ListView(shrinkWrap: true, children: [
                        const ListTile(title: Text('Why did you cancel it?'), subtitle: Text('Optional: it shows in Workshop')),
                        for (final r in failureReasons) ListTile(title: Text(r), onTap: () => Navigator.pop(ctx, r)),
                      ]),
                    ),
                  );
                  if (why == null) return;
                  final k = 'failReasons.${client.host}:${client.port}';
                  final m = Map<String, dynamic>.from(jsonDecode(settings.text(k, '{}')) as Map)..[jobKey(job)] = why;
                  settings.setText(k, jsonEncode(m));
                }
              },
              icon: const Icon(Icons.stop_rounded),
              label: const Text('Cancel'),
            ),
          // (Light, Home all and Motors off live on Control; Workshop on the Tools tab.)
          if (!busy && (s.hotendTarget > 0 || s.bedTarget > 0 || (s.chamberHeatable && s.chamberTarget > 0)))
            OutlinedButton.icon(
              onPressed: () => run(context, () => client.gcode('TURN_OFF_HEATERS'), done: 'Heaters off'),
              icon: const Icon(Icons.ac_unit_rounded),
              label: const Text('Heaters off'),
            ),
          FilledButton.icon(
            style: FilledButton.styleFrom(
                backgroundColor: C.dangerFill, foregroundColor: Colors.white),
            onPressed: () async {
              if (await confirm(context, 'Emergency stop?',
                      message:
                          'Klipper halts immediately and needs a firmware restart.',
                      action: 'E-STOP',
                      danger: true) &&
                  context.mounted) {
                run(context, client.emergencyStop);
              }
            },
            icon: const Icon(Icons.emergency),
            label: const Text('E-STOP'),
          ),
        ]),
        if (favs.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Favourite macros', style: TextStyle(color: C.muted, fontSize: 12)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final m in favs)
              ActionChip(
                avatar: const Icon(Icons.star_rounded, size: 16, color: C.warn),
                label: Text(m),
                onPressed: () async {
                  if (await confirm(context, 'Run $m?', action: 'Run') &&
                      context.mounted) {
                    run(context, () => client.gcode(m), done: '$m finished');
                  }
                },
              ),
          ]),
        ],
      ]),
    );
  }
}

/// Keeps the screen on while this printer is open (off when you leave).
class _AwakeChip extends StatefulWidget {
  @override
  State<_AwakeChip> createState() => _AwakeChipState();
}

class _AwakeChipState extends State<_AwakeChip> {
  // Held under the printer page's name, so rotating the screen (which
  // rebuilds this chip elsewhere) keeps it on; the page lets go on close.
  String get _who => 'printer.${_PrinterPageState.open ?? ''}';

  @override
  void initState() {
    super.initState();
    // Settings → Appearance can turn it on for every print you open.
    if (settings.flag('awakePrinting', false) && !_PrinterPageState.awakeOff) Awake.hold(_who);
  }

  @override
  Widget build(BuildContext context) => FilterChip(
        avatar: Icon(Awake.holds(_who) ? Icons.light_mode_rounded : Icons.light_mode_outlined, size: 16),
        label: const Text('Keep screen on'),
        tooltip: 'Stop the screen dimming while this printer is open',
        selected: Awake.holds(_who),
        onSelected: (v) {
          _PrinterPageState.awakeOff = !v;
          setState(() => Awake.set(_who, v));
        },
      );
}

/// "Next in the queue: …", and on an idle printer a button to start it.
class _QueueHint extends StatefulWidget {
  final MoonrakerClient client;
  final bool printing;
  const _QueueHint({required this.client, required this.printing});
  @override
  State<_QueueHint> createState() => _QueueHintState();
}

class _QueueHintState extends State<_QueueHint> {
  late var _q = widget.client.queue().catchError((_) => (<QueuedJob>[], ''));

  @override
  Widget build(BuildContext context) => FutureBuilder<(List<QueuedJob>, String)>(
        future: _q,
        builder: (context, snap) {
          final jobs = snap.data?.$1 ?? const <QueuedJob>[];
          if (jobs.isEmpty) return const SizedBox.shrink();
          final next = jobs.first.filename.split('/').last;
          return Padding(
            padding: const EdgeInsets.only(top: 10, bottom: 4),
            child: Row(children: [
              Icon(Icons.queue_rounded, size: 18, color: C.muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Next in the queue: $next${jobs.length > 1 ? ' (+${jobs.length - 1} more)' : ''}',
                    style: T.small.copyWith(color: C.muted), overflow: TextOverflow.ellipsis),
              ),
              if (!widget.printing && snap.data?.$2 != 'ready')
                TextButton(
                  onPressed: () async {
                    if (!await confirm(context, 'Start the queue?', message: '$next starts printing now. Is the plate clear?', action: 'Start') ||
                        !context.mounted ||
                        !await preflight(context) ||
                        !context.mounted) {
                      return;
                    }
                    await run(context, widget.client.startQueue, done: 'Queue started');
                    if (mounted) setState(() => _q = widget.client.queue().catchError((_) => (<QueuedJob>[], '')));
                  },
                  child: const Text('Start'),
                ),
            ]),
          );
        },
      );
}


/// Files your AI sliced for you on the home bridge ([kPreparedFolder]),
/// newest first, from the last week: tap one to check its preview and print
/// it yourself. Nothing shows when there are none.
class PreparedForYou extends StatefulWidget {
  final MoonrakerClient client;
  final void Function(String path) onOpen;
  const PreparedForYou({super.key, required this.client, required this.onOpen});
  @override
  State<PreparedForYou> createState() => _PreparedForYouState();
}

class _PreparedForYouState extends State<PreparedForYou> {
  List<GcodeFile> _files = const [];
  StreamSubscription<void>? _changes;

  @override
  void initState() {
    super.initState();
    _load();
    _changes = widget.client.fileChanges.listen((_) => _load());
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final (_, files) = await widget.client.directory(kPreparedFolder);
      if (mounted) setState(() => _files = preparedRecent(files, DateTime.now()));
    } catch (_) {
      if (mounted && _files.isNotEmpty) setState(() => _files = const []); // no such folder yet
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_files.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        title: 'Prepared for you',
        icon: Icons.auto_awesome_outlined,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Sliced by your AI. Check the preview, then print it yourself.',
              style: TextStyle(color: C.muted, fontSize: 13)),
          const SizedBox(height: 4),
          for (final f in _files)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.insert_drive_file_outlined),
              title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text([
                fmtAgo(f.modified),
                if (f.estimate != null) fmtDuration(f.estimate),
                if (f.grams != null) '${f.grams!.round()} g',
              ].join(' · ')),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => widget.onOpen(f.path),
            ),
        ]),
      ),
    );
  }
}

/// The prepared files worth showing: the last 7 days, newest first, at most 3.
@visibleForTesting
List<GcodeFile> preparedRecent(List<GcodeFile> files, DateTime now) =>
    (files.where((f) => now.difference(f.modified) < const Duration(days: 7)).toList()
          ..sort((a, b) => b.modified.compareTo(a.modified)))
        .take(3)
        .toList();
