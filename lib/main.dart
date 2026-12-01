import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:hub_link/hub_link.dart';
import 'package:url_launcher/url_launcher.dart';

import 'camera.dart';
import 'console_page.dart' show ConsolePage;
import 'core_help_page.dart';
import 'core_tips.dart';
import 'core_util.dart';
import 'discovery.dart';
import 'gcode.dart';
import 'insights.dart';
import 'files_page.dart' show confirmPrint;
import 'moonraker.dart';
import 'printer_parts.dart';
import 'notify.dart';
import 'orca_link.dart';
import 'printer_page.dart';
import 'settings.dart';
import 'scan.dart';
import 'settings_page.dart';
import 'slice_where.dart';
import 'u1_panels.dart';
import 'ui.dart';
import 'workshop_page.dart';
import 'update.dart';
import 'wall_page.dart';
import 'whats_new.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await migrateSandboxPrefs();
  await settings.load();
  runApp(const PrinterHubApp());
  // Not awaited: the system permission prompt must never hold up the UI.
  initNotifications();
}

class PrinterHubApp extends StatefulWidget {
  const PrinterHubApp({super.key});
  @override
  State<PrinterHubApp> createState() => _PrinterHubAppState();
}

class _PrinterHubAppState extends State<PrinterHubApp> with WidgetsBindingObserver {
  String? _lastLook;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    settings.addListener(_changed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    settings.removeListener(_changed);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    if (settings.theme == 'system') _changed();
  }

  // Back from the background (or a laptop waking): links may have died
  // quietly, and "Clear alerts when I open the app" applies again.
  // (Desktop fires "resumed" on every window focus: act only after the app
  // was really in the background for a while.)
  DateTime? _away;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _away ??= DateTime.now();
      return;
    }
    if (state != AppLifecycleState.resumed || _away == null) return;
    final gone = DateTime.now().difference(_away!);
    _away = null;
    if (gone < const Duration(seconds: 20)) return;
    reconnectQuiet();
    if (settings.flag('clearOnOpen', false)) clearAlerts();
  }

  void _changed() => setState(() {});

  Palette get _palette {
    final t = settings.theme;
    if (t == 'system') {
      return WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              Brightness.dark
          ? Palette.dark
          : Palette.light;
    }
    return t == 'light' ? Palette.light : Palette.dark;
  }

  /// Screens read colours from [C] directly, so after a theme switch every
  /// element is rebuilt once. Navigation and state are kept.
  void _rebuildAll() {
    void walk(Element e) {
      e.markNeedsBuild();
      e.visitChildren(walk);
    }

    (context as Element).visitChildren(walk);
  }

  @override
  Widget build(BuildContext context) {
    final palette = settings.flag('highContrast', false) ? _palette.contrast() : _palette;
    Units.fahrenheit = settings.flag('fahrenheit', false);
    Units.twelveHour = settings.flag('twelveHour', false);
    Units.grams = settings.flag('filamentGramsUnit', false);
    Units.tenths = settings.flag('tempTenths', false);
    final accent = accents[settings.accent] ?? accents['Mint']!;
    final look = '${palette.bg.toARGB32()}-${palette.muted.toARGB32()}-${settings.accent}-${Units.fahrenheit}-${Units.twelveHour}'
        '-${settings.flag('bigButtons', false)}-${settings.flag('boldText', false)}-${Units.grams}-${Units.tenths}';
    var theme = buildTheme(palette, accent);
    if (settings.flag('bigButtons', false)) {
      // Bigger touch targets everywhere.
      theme = theme.copyWith(visualDensity: VisualDensity.comfortable, materialTapTargetSize: MaterialTapTargetSize.padded);
    }
    if (_lastLook != null && _lastLook != look) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _rebuildAll());
    }
    _lastLook = look;
    return MaterialApp(
      title: 'Printer Hub',
      debugShowCheckedModeBanner: false,
      theme: theme,
      // In-app text size (Settings → Appearance) on top of the system's.
      builder: (context, child) {
        final scale = settings.number('textScale', 1);
        final still = settings.flag('reduceMotion', false), bold = settings.flag('boldText', false);
        if (scale == 1 && !still && !bold) return child!;
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(mq.textScaler.scale(1) * scale),
            disableAnimations: still || mq.disableAnimations,
            boldText: bold || mq.boldText,
          ),
          child: child!,
        );
      },
      home: const PrinterListPage(),
    );
  }
}

class PrinterListPage extends StatefulWidget {
  const PrinterListPage({super.key});
  @override
  State<PrinterListPage> createState() => _PrinterListPageState();
}

/// Running OrcaSlicer link (macOS), if on.
OrcaLink? orcaLink;

class _PrinterListPageState extends State<PrinterListPage> {
  late List<Printer> _printers = loadPrinters();

  /// After a settings backup is restored: read the printer list again and
  /// watch the restored printers.
  void _reloadPrinters() {
    _fleetStream = null; // new clients: listen to those, not the dropped ones
    _listStream = null;
    for (final p in _printers) {
      dropClient(p);
      unwatchPrinter(p.key);
    }
    setState(() => _printers = loadPrinters());
    for (final p in _printers) {
      watchPrinter(p, clientFor(p));
    }
  }

  static const _launch = MethodChannel('printerhub/launch');

  /// `printerhub://printer/NAME`, `printerhub://wall`, or `file:PATH` (a
  /// G-code / 3MF opened with Printer Hub). The Mac menu sends a printer key.
  Future<void> _handleLaunch(String what) async {
    if (!mounted || _printers.isEmpty) return;
    if (what.startsWith('file:')) {
      final f = File(what.substring(5));
      if (!f.existsSync()) return;
      final bytes = await f.readAsBytes();
      return _fromOrca((name: f.uri.pathSegments.last, bytes: bytes, print: false, printer: null));
    }
    final u = Uri.tryParse(what);
    if (u != null && u.scheme == 'printerhub') {
      if (u.host == 'wall') {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => WallPage(printers: _printers)));
      } else if (u.host == 'fleet') {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => FleetPage(printers: _printers)));
      } else if (u.host == 'settings') {
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsPage(printers: _printers, onImport: _import, onRestore: _reloadPrinters)));
      } else if (u.host == 'printer' && u.pathSegments.isNotEmpty) {
        final name = u.pathSegments.first.toLowerCase();
        // printerhub://printer/NAME/files (or overview, control, tools, history, workshop)
        final sub = u.pathSegments.length > 1 ? u.pathSegments[1].toLowerCase() : '';
        const tabs = ['overview', 'control', 'files', 'tools', 'history'];
        final p = _printers
            .where((p) => p.name.toLowerCase() == name || printerSlug(p.name) == name || p.host == name)
            .firstOrNull;
        if (p != null) {
          if (sub == 'workshop') {
            Navigator.of(context).push(MaterialPageRoute(builder: (_) => WorkshopPage(client: clientFor(p), printer: p)));
          } else {
            _open(p, tab: tabs.contains(sub) ? tabs.indexOf(sub) : null);
          }
        }
      }
      return;
    }
    final p = _printers.where((p) => p.key == what).firstOrNull;
    if (p != null) _open(p);
  }

  void _open(Printer p, {int? tab}) {
    Navigator.of(context).popUntil((r) => r.isFirst);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => PrinterPage(printer: p, tab: tab)));
  }

  @override
  void initState() {
    super.initState();
    for (final p in _printers) {
      watchPrinter(p, clientFor(p));
    }
    onOpenFromNotification = (key) => _handleLaunch(key);
    _whileAway();
    if (settings.flag('clearOnOpen', false)) clearAlerts();
    const MethodChannel('printerhub/statusbar').setMethodCallHandler((call) async {
      if (call.method == 'openPrinter') await _handleLaunch('${call.arguments}');
    });
    if (Platform.isIOS) {
      _launch.setMethodCallHandler((call) async {
        if (call.method == 'open') await _handleLaunch('${call.arguments}');
      });
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        final pending = await _launch.invokeListMethod<String>('pending').catchError((_) => null);
        for (final w in pending ?? const <String>[]) {
          await _handleLaunch(w);
        }
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await showWhatsNewIfUpdated(context, freshInstall: _printers.isEmpty);
      if (mounted) autoCheckForUpdate(context);
    });
    // Not under `flutter test`: a real local server there passes or fails depending on
    // whether another Printer Hub already holds the port.
    if (Platform.isMacOS && settings.flag('orcaLink') && !Platform.environment.containsKey('FLUTTER_TEST')) {
      orcaLink = OrcaLink(onUpload: _fromOrca, printers: () => _printers);
      orcaLink!.start().catchError((Object e) => debugPrint('Orca link: $e'));
    }
    // Mac: G-code saved into a watched folder goes to a printer (asks before printing).
    if (Platform.isMacOS) _watch = Timer.periodic(const Duration(seconds: 10), (_) => _checkWatched());
    // Models the phone sent to this Mac's OrcaSlicer wait in each printer's inbox.
    if (Platform.isMacOS && orcaApp() != null) {
      _inbox = Timer.periodic(const Duration(seconds: 20), (_) => _checkInbox());
    }
  }

  Timer? _inbox, _watch;
  bool _inboxBusy = false, _watchBusy = false;

  Future<void> _checkWatched() async {
    final dir = settings.text('watch.dir');
    if (dir.isEmpty || _watchBusy || !mounted) return;
    final target = _printers.where((p) => p.key == settings.text('watch.printer')).firstOrNull;
    if (target == null) return;
    _watchBusy = true;
    try {
      final since = settings.number('watch.since', DateTime.now().millisecondsSinceEpoch.toDouble());
      // Asynchronous file calls: a network or USB folder mustn't stall the screen.
      final d = Directory(dir);
      if (!await d.exists()) return;
      final fresh = <File>[];
      await for (final f in d.list().where((e) => e is File).cast<File>()) {
        if (!f.path.toLowerCase().endsWith('.gcode')) continue;
        final t = (await f.lastModified()).millisecondsSinceEpoch;
        if (t > since) fresh.add(f);
      }
      if (fresh.isEmpty) {
        if (settings.number('watch.since', -1) < 0) settings.setNumber('watch.since', since);
        return;
      }
      // Wait until each file stops growing (a big file can take a while to
      // write), checking every 2 s for up to a minute.
      for (var i = 0; i < 30; i++) {
        final sizes = [for (final f in fresh) await f.length()];
        await Future.delayed(const Duration(seconds: 2));
        if (!mounted) return;
        if ([for (final f in fresh) await f.length()].join() == sizes.join()) break;
      }
      // Next time, look past the newest file handled (not "now", which would
      // skip a file written while these were being listed).
      settings.setNumber('watch.since',
          // (Read again now they've finished writing: a growing file's time moves on.)
          [for (final f in fresh) (await f.lastModified()).millisecondsSinceEpoch].reduce((a, b) => a > b ? a : b).toDouble());
      for (final f in fresh) {
        if (!mounted) return;
        final bytes = await f.readAsBytes();
        // Still being written after the wait: not now (a half file would print).
        // Its newer time brings it back next round, whole.
        if (await f.length() != bytes.length) continue;
        await _fromOrca((name: f.uri.pathSegments.last, bytes: bytes, print: true, printer: printerSlug(target.name)));
      }
    } catch (e) {
      debugPrint('Watch folder: $e');
    } finally {
      _watchBusy = false;
    }
  }

  int _inboxRound = 0;

  Future<void> _checkInbox() async {
    if (_inboxBusy) return;
    _inboxBusy = true;
    _inboxRound++;
    try {
      for (final p in [..._printers]) {
        final c = clientFor(p);
        if (!c.status.online) continue;
        // Through the home bridge every request counts: once a minute, not every 20 s.
        if (c.viaRelay && _inboxRound % 3 != 0) continue;
        try {
          for (final name in await takeInbox(c)) {
            if (mounted) toast(context, 'Opened $name from your phone in OrcaSlicer');
          }
        } catch (e) {
          debugPrint('Inbox on ${p.name}: $e'); // one printer failing doesn't stop the others
        }
      }
    } finally {
      _inboxBusy = false;
    }
  }

  @override
  void dispose() {
    _inbox?.cancel();
    _watch?.cancel();
    super.dispose();
  }

  /// A file OrcaSlicer sent: pick the printer, upload, then print setup.
  Future<void> _fromOrca(OrcaUpload u) async {
    const MethodChannel('printerhub/statusbar').invokeMethod('activate').catchError((_) {});
    if (_printers.isEmpty || !mounted) return;
    var name = u.name;
    var bytes = u.bytes;
    if (name.toLowerCase().endsWith('.3mf')) {
      final plates = platesIn3mf(bytes);
      if (plates.isEmpty) return toast(context, 'No sliced plate in $name', error: true);
      final n = (plates.keys.toList()..sort()).first;
      name = '${name.replaceAll(RegExp(r'(\.gcode)?\.3mf$', caseSensitive: false), '')}_plate$n.gcode';
      bytes = plates[n]!;
    }
    var target = _printers.where((p) => printerSlug(p.name) == u.printer).firstOrNull;
    target ??= _printers.length == 1
        ? _printers.first
        : await showDialog<Printer>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: Text('From Orca Slicer: $name'),
              children: [
                for (final p in _printers)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, p),
                    child: ListTile(
                      leading: Icon(Icons.print_rounded,
                          color: Color(settings.printerColor(p.key) ?? C.accent.toARGB32())),
                      title: Text(p.name),
                      subtitle: Text(clientFor(p).status.online ? clientFor(p).status.state : 'offline'),
                    ),
                  ),
              ],
            ),
          );
    if (target == null || !mounted) return;
    final c = clientFor(target);
    final to = target;
    var sent = false;
    await run(context, () async {
      await c.upload(name, bytes);
      sent = true;
    }, done: u.print ? null : '$name sent to ${to.name}');
    if (!sent || !u.print || !mounted) return;
    if (c.isSnapmaker) {
      final meta = await c.metadataWhenReady(name);
      if (mounted) await snapmakerPrintSetup(context, c, name, meta);
    } else if (await confirmPrint(context, c, name, title: 'Print $name on ${to.name}?') && mounted) {
      await run(context, () => c.startPrint(name), done: 'Printing on ${to.name}');
    }
  }

  void _save() => settings.setStrings(
      'printers', [for (final p in _printers) jsonEncode(p.toJson())]);

  Future<void> _edit({Printer? existing, Printer? prefill}) async {
    final p = await showDialog<Printer>(
      context: context,
      builder: (_) => PrinterDialog(initial: existing ?? prefill, editing: existing != null),
    );
    if (p == null || !mounted) return;
    // Adding, or editing one printer onto another's address: two cards
    // would share one key (and one connection).
    if (_printers.any((x) => x.key == p.key && !identical(x, existing))) {
      toast(context, '${p.host}:${p.port} is already in your list', error: true);
      return;
    }
    if (existing != null && existing.key != p.key) {
      // New address: keep its colour, group, notes and camera settings.
      settings.movePrinterSettings(existing.key, p.key, oldHost: existing.host, newHost: p.host);
      unwatchPrinter(existing.key);
    }
    setState(() {
      if (existing == null) {
        _printers.add(p);
      } else {
        dropClient(existing);
        _printers[_printers.indexOf(existing)] = p;
      }
    });
    watchPrinter(p, clientFor(p));
    _save();
  }

  Future<void> _delete(Printer p) async {
    if (!await confirm(context, 'Remove ${p.name}?', action: 'Remove', danger: true) || !mounted) {
      return;
    }
    dropClient(p);
    unwatchPrinter(p.key);
    final at = _printers.indexOf(p);
    setState(() => _printers.remove(p));
    _save();
    // Its settings (colour, notes, rules) are still stored, so Undo brings it all back.
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Removed ${p.name}'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () {
            if (!mounted || _printers.any((x) => x.key == p.key)) return;
            setState(() => _printers.insert(at.clamp(0, _printers.length), p));
            watchPrinter(p, clientFor(p));
            _save();
          },
        ),
      )).closed.then((why) {
        // Not undone: forget its mute and this device's state, so adding it
        // again later doesn't bring it back silently muted. Notes and rules stay.
        if (why == SnackBarClosedReason.action || _printers.any((x) => x.key == p.key)) return;
        for (final k in ['mute.', 'muteAlways.', 'lastSeen.', 'lastWas.', 'failSeen.', 'lastTab.']) {
          settings.remove('$k${p.key}');
        }
      });
  }

  /// First run on a new device: paste the code from Settings on another one.
  Future<void> _importCode() async {
    final code = await askText(context, 'Import printers', hint: 'Paste a PH1:… code from Settings on another device', action: 'Import');
    if (code == null || code.trim().isEmpty || !mounted) return;
    try {
      final list = importPrinters(code.trim());
      _import(list);
      toast(context, 'Imported ${list.length} printer${list.length == 1 ? '' : 's'}');
    } catch (_) {
      toast(context, 'That isn\'t a valid Printer Hub code', error: true);
    }
  }

  void _import(List<Printer> list) {
    final known = {for (final p in _printers) p.key};
    setState(() => _printers = [..._printers, ...list.where((p) => !known.contains(p.key))]);
    for (final p in _printers) {
      watchPrinter(p, clientFor(p));
    }
    _save();
  }

  void _scan() => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        builder: (_) => _DiscoverySheet(
          known: {for (final p in _printers) p.host},
          onAddAll: (list) {
            Navigator.pop(context);
            _import([for (final f in list) Printer(name: f.name, host: f.host, port: f.port)]);
            toast(context, 'Added ${list.length} printers. Edit each to add its camera or remote access code.');
          },
          onAdd: (f) {
            Navigator.pop(context);
            _edit(prefill: Printer(name: f.name, host: f.host, port: f.port));
          },
          onManual: () {
            Navigator.pop(context);
            _edit();
          },
        ),
      );

  @override
  Widget build(BuildContext context) {
    // Keyboard: ⌘/Ctrl 1–9 open a printer, L the camera wall, N add a printer, F find a file, comma Settings.
    final mod = Platform.isMacOS;
    return CallbackShortcuts(
      bindings: {
        for (var i = 0; i < _printers.length && i < 9; i++)
          // The order on screen (filtered by group, problems first), not the saved one.
          SingleActivator(LogicalKeyboardKey(LogicalKeyboardKey.digit1.keyId + i), meta: mod, control: !mod): () {
            // Before the list is first built, the saved order; after, only what it shows.
            final order = _visible ?? _printers;
            if (i < order.length) _open(order[i]);
          },
        SingleActivator(LogicalKeyboardKey.keyL, meta: mod, control: !mod): () => _handleLaunch('printerhub://wall'),
        SingleActivator(LogicalKeyboardKey.keyN, meta: mod, control: !mod): () => _edit(),
        SingleActivator(LogicalKeyboardKey.keyF, meta: mod, control: !mod): _findFile,
        SingleActivator(LogicalKeyboardKey.slash, meta: mod, control: !mod): () => showShortcuts(context, mac: mod),
        SingleActivator(LogicalKeyboardKey.comma, meta: mod, control: !mod): () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => SettingsPage(printers: _printers, onImport: _import, onRestore: _reloadPrinters))),
      },
      child: Focus(autofocus: true, child: _scaffold()),
    );
  }

  /// "While you were away…", worked out a few seconds after opening.
  String _away = '';
  bool _awayClosed = false;
  int _tipShift = 0; // tapping the tip shows the next one

  Future<void> _whileAway() async {
    final since = DateTime.fromMillisecondsSinceEpoch(settings.number('lastOpen', 0).toInt());
    settings.setNumber('lastOpen', DateTime.now().millisecondsSinceEpoch.toDouble());
    if (since.millisecondsSinceEpoch == 0) return;
    // History loads as each printer connects (slower from away): add each
    // printer's news as it comes in, for up to 30 s.
    for (var i = 0; i < 10; i++) {
      await Future.delayed(const Duration(seconds: 3));
      if (!mounted || _awayClosed) return;
      final have = [
        for (final p in _printers)
          if (clientFor(p).lastHistory case final h?) (p.name, h.$1),
      ];
      final text = awaySummary(have, since);
      if (text != _away) setState(() => _away = text);
      if (have.length == _printers.length) return; // everyone's in
    }
  }

  Stream<void>? _fleetStream;
  String _fleetKeys = '';

  /// Fires when any printer's status changes (made again when the list changes).
  Stream<void> get _fleet {
    final keys = _printers.map((p) => p.key).join(',');
    if (_fleetStream == null || keys != _fleetKeys) {
      _fleetKeys = keys;
      _fleetStream = StreamGroupLite.merge([for (final p in _printers) clientFor(p).stream]);
    }
    return _fleetStream!;
  }

  // Status updates come several times a second per printer; each card
  // follows its own. The list itself (order, groups, "next done") and the
  // attention badge only rebuild when what they show changes.
  Stream<void>? _listStream, _badgeStream;
  String _derivedKeys = '';

  void _derive() {
    _fleet; // (re)made for the current printers
    if (_listStream != null && _derivedKeys == _fleetKeys) return;
    _derivedKeys = _fleetKeys;
    _listStream = _fleet.map((_) => fleetListSignature([for (final p in _printers) clientFor(p).status])).distinct();
    _badgeStream = _fleet.map((_) => _attention().join('\n')).distinct();
  }

  Stream<void> get _listChanges {
    _derive();
    return _listStream!;
  }

  Stream<void> get _badgeChanges {
    _derive();
    return _badgeStream!;
  }

  List<String> _attention() => attentionItems([
        for (final p in _printers)
          (
            p.name,
            clientFor(p).status,
            settings.jsonList('maint.${p.key}'),
            clientFor(p).lastHistory == null ? null : clientFor(p).lastHistory!.$2.printTime / 3600,
            settings.jsonList('parts.${p.key}'),
          ),
      ], humidityLimit: settings.number('humidityLimit', 45));

  /// Searches the files on every printer at once; tap one to open that printer's Files.
  Future<void> _findFile() async {
    final failed = <String>[]; // offline printers: say so instead of "no file"
    final all = Future.wait([
      for (final p in _printers)
        clientFor(p).listFiles().then((f) => (p, f)).catchError((_) {
          failed.add(p.name);
          return (p, <GcodeFile>[]);
        }),
    ]);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        var q = '';
        return StatefulBuilder(
          builder: (ctx, set) => Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                autofocus: true,
                decoration: const InputDecoration(hintText: 'File name on any printer', prefixIcon: Icon(Icons.search_rounded)),
                onChanged: (v) => set(() => q = v.toLowerCase()),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: FutureBuilder<List<(Printer, List<GcodeFile>)>>(
                  future: all,
                  builder: (_, snap) {
                    if (!snap.hasData) return const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator());
                    final hits = [
                      for (final (p, files) in snap.data!)
                        for (final f in files)
                          if (q.length >= 2 && f.path.toLowerCase().contains(q)) (p, f),
                    ];
                    final skipped = failed.isEmpty
                        ? null
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                            child: Text('Couldn\'t search ${failed.join(', ')} (offline?)', style: T.caption.copyWith(color: C.ink(C.warn))),
                          );
                    if (q.length < 2) {
                      return Column(mainAxisSize: MainAxisSize.min, children: [?skipped, const Padding(padding: EdgeInsets.all(16), child: Text('Type at least two letters.'))]);
                    }
                    if (hits.isEmpty) {
                      return Column(mainAxisSize: MainAxisSize.min, children: [?skipped, const Padding(padding: EdgeInsets.all(16), child: Text('No file with that name.'))]);
                    }
                    return ListView(shrinkWrap: true, children: [
                      ?skipped,
                      for (final (p, f) in hits.take(100))
                        ListTile(
                          leading: const Icon(Icons.description_outlined),
                          title: Text(f.name),
                          subtitle: Text('${p.name}${f.dir.isEmpty ? '' : ' · ${f.dir}'} · ${fmtAgo(f.modified)}'),
                          onTap: () {
                            Navigator.pop(ctx);
                            _open(p, tab: 2);
                          },
                        ),
                    ]);
                  },
                ),
              ),
            ]),
          ),
        );
      },
    );
  }

  /// The printers as the list last showed them, for ⌘/Ctrl 1–9.
  List<Printer>? _visible;

  /// Side by side on wide screens (iPad landscape, a big Mac window), when on.
  Printer? _side;

  Widget _scaffold() {
    return LayoutBuilder(builder: (context, box) {
      final split = box.maxWidth >= 1100 && _printers.isNotEmpty && settings.flag('splitView', false);
      final list = _listScaffold(split);
      if (!split) return list;
      final sel = _printers.contains(_side) ? _side! : _printers.first;
      return Row(children: [
        SizedBox(width: 380, child: list),
        VerticalDivider(width: 1, color: C.border),
        Expanded(child: PrinterPage(key: ValueKey(sel.key), printer: sel)),
      ]);
    });
  }

  void _openFleet() => Navigator.push(context, MaterialPageRoute(builder: (_) => FleetPage(printers: _printers)));
  void _openWall() => Navigator.push(context, MaterialPageRoute(builder: (_) => WallPage(printers: _printers)));

  Widget _listScaffold(bool split) {
    // A phone (or the narrow list beside a printer) keeps three icons; the rest go in ⋯.
    final narrow = split || MediaQuery.sizeOf(context).width < 600;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        title: const Text('Printer Hub', style: T.hero),
        actions: [
          if (!narrow)
            IconButton(
                tooltip: 'Find printers on this network',
                icon: const Icon(Icons.radar_rounded),
                onPressed: _scan),
          if (_printers.isNotEmpty)
            StreamBuilder<void>(
              stream: _badgeChanges,
              builder: (context, _) {
                final items = _attention();
                return IconButton(
                  tooltip: items.isEmpty ? 'Nothing needs you' : '${items.length} things need you',
                  icon: Badge(
                    isLabelVisible: items.isNotEmpty,
                    label: Text('${items.length}'),
                    child: const Icon(Icons.notifications_none_rounded),
                  ),
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    builder: (ctx) => ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), shrinkWrap: true, children: [
                      Text('Needs you', style: T.title),
                      if (items.isEmpty) const Hint('All good: nothing paused, failed, offline, damp or due.'),
                      for (final i in items)
                        ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.chevron_right_rounded), title: Text(i)),
                    ]),
                  ),
                );
              },
            ),
          if (_printers.length > 1 && !narrow)
            IconButton(
              tooltip: 'All printers: stats',
              icon: const Icon(Icons.insights_rounded),
              onPressed: _openFleet,
            ),
          if (_printers.isNotEmpty && !narrow)
            IconButton(
              tooltip: 'Wall view',
              icon: const Icon(Icons.grid_view_rounded),
              onPressed: _openWall,
            ),
          if (_printers.length > 1 || narrow)
            PopupMenuButton<String>(
              tooltip: 'More',
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: (v) async {
                final cs = [for (final p in _printers) clientFor(p)];
                if (v == 'scan') return _scan();
                if (v == 'fleet') return _openFleet();
                if (v == 'wall') return _openWall();
                if (v == 'find') return _findFile();
                if (v == 'lights') {
                  final lit = cs.where((c) => c.status.online && c.status.led == true).toList();
                  if (lit.isEmpty) return toast(context, 'No lights are on');
                  final failed = await eachPrinter(lit, (c) => c.setLed(false));
                  if (mounted) toast(context, fleetResult('Lights off', lit.length, failed), error: failed.isNotEmpty);
                } else if (v == 'pause') {
                  final busy = cs.where((c) => c.status.online && c.status.state == 'printing').toList();
                  if (busy.isEmpty) return toast(context, 'Nothing is printing');
                  if (!await confirm(context, 'Pause ${busy.length} print${busy.length == 1 ? '' : 's'}?',
                          message: 'Each printer pauses where it is. Resume them from their screens.', action: 'Pause all') ||
                      !mounted) {
                    return;
                  }
                  // One printer failing doesn't stop the others; the message says which.
                  final failed = await eachPrinter(busy, (c) => c.pause());
                  if (mounted) toast(context, fleetResult('Paused', busy.length, failed), error: failed.isNotEmpty);
                }
              },
              itemBuilder: (_) => [
                if (narrow) ...[
                  const PopupMenuItem(value: 'scan', child: Text('Find printers on this network')),
                  if (_printers.length > 1) const PopupMenuItem(value: 'fleet', child: Text('All printers: stats')),
                  if (_printers.isNotEmpty) const PopupMenuItem(value: 'wall', child: Text('Wall view')),
                  if (_printers.length > 1) const PopupMenuDivider(),
                ],
                if (_printers.length > 1) ...const [
                  PopupMenuItem(value: 'find', child: Text('Find a file on any printer…')),
                  PopupMenuItem(value: 'lights', child: Text('Turn every light off')),
                  PopupMenuItem(value: 'pause', child: Text('Pause every print…')),
                ],
              ],
            ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => SettingsPage(printers: _printers, onImport: _import, onRestore: _reloadPrinters),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: _printers.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _edit(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add printer'),
            ),
      body: _printers.isEmpty
          ? _EmptyState(onAdd: () => _edit(), onScan: _scan, onImport: _importCode)
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: StreamBuilder<void>(
                  // Rebuild the order and summary line as printers change state.
                  stream: _listChanges,
                  builder: (context, _) {
                    final hideOff = settings.flag('hideOffline', false);
                    final problemsFirst = settings.flag('listSort', false);
                    final groups = {for (final p in _printers) settings.text('group.${p.key}')}..remove('');
                    // A group that no printer has any more shows everything.
                    final group = groups.contains(settings.text('listGroup')) ? settings.text('listGroup') : '';
                    final shown = [
                      for (final p in _printers)
                        if ((!hideOff || clientFor(p).status.online) &&
                            (group.isEmpty || settings.text('group.${p.key}') == group))
                          p,
                    ];
                    if (problemsFirst) {
                      final idx = {for (final (i, p) in shown.indexed) p: i};
                      shown.sort((a, b) {
                        int rank(Printer p) {
                          final s = clientFor(p).status;
                          return !s.online || s.state == 'error' || s.state == 'paused' ? 0 : s.state == 'printing' ? 1 : 2;
                        }
                        final r = rank(a).compareTo(rank(b));
                        return r != 0 ? r : idx[a]!.compareTo(idx[b]!);
                      });
                    }
                    _visible = shown;
                    final next = nextDone([for (final p in _printers) (p.name, clientFor(p).status)]);
                    return Column(children: [
                      if (groups.isNotEmpty)
                        SizedBox(
                          height: 40,
                          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                            for (final g in ['', ...(groups.toList()..sort())])
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text(g.isEmpty ? 'All' : g),
                                  selected: group == g,
                                  onSelected: (_) => setState(() => settings.setText('listGroup', g)),
                                ),
                              ),
                          ]),
                        ),
                      // Tip of the day: one a day, hidden for the day with ×, or always in Settings.
                      if (!settings.flag('hideTips', false) && settings.text('tipHiddenOn') != fmtDate(DateTime.now()))
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: Row(children: [
                            Expanded(
                              child: InkWell(
                                onTap: () => setState(() => _tipShift++),
                                child: Hint('Tip: ${tips[(tips.indexOf(tipOfTheDay()) + _tipShift) % tips.length]}'),
                              ),
                            ),
                            IconButton(
                              tooltip: 'All tips',
                              icon: const Icon(Icons.lightbulb_outline_rounded, size: 18),
                              onPressed: () => HelpPage.open(context, tab: HelpTab.tips),
                            ),
                            IconButton(
                              tooltip: 'Hide tips for today (tap the tip for another)',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () => setState(() => settings.setText('tipHiddenOn', fmtDate(DateTime.now()))),
                            ),
                          ]),
                        ),
                      if (_away.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: Row(children: [
                            Expanded(child: Hint(_away)),
                            IconButton(
                              tooltip: 'Dismiss',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () => setState(() {
                                _away = '';
                                _awayClosed = true; // later printers' news doesn't bring it back
                              }),
                            ),
                          ]),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
                        child: Row(children: [
                          Expanded(
                            child: Text(
                                [
                                  fleetSummary([for (final p in _printers) clientFor(p).status]),
                                  if (next != null)
                                    'next done ${fmtTime(DateTime.now().add(Duration(seconds: next.$2.round())))} (${next.$1})',
                                ].where((x) => x.isNotEmpty).join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: T.small.copyWith(color: C.muted)),
                          ),
                          IconButton(
                            tooltip: problemsFirst ? 'Sorted: problems first' : 'Your order',
                            icon: Icon(Icons.sort_rounded, size: 18, color: problemsFirst ? C.accent : C.muted),
                            onPressed: () => setState(() => settings.setFlag('listSort', !problemsFirst)),
                          ),
                          IconButton(
                            tooltip: hideOff ? 'Show offline printers' : 'Hide offline printers',
                            icon: Icon(hideOff ? Icons.visibility_off_outlined : Icons.visibility_outlined, size: 18, color: C.muted),
                            onPressed: () => setState(() => settings.setFlag('hideOffline', !hideOff)),
                          ),
                        ]),
                      ),
                      Expanded(
                        child: ReorderableListView.builder(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                          buildDefaultDragHandles: false,
                          itemCount: shown.length,
                          onReorderItem: (a, b) {
                            final from = _printers.indexOf(shown[a]), to = _printers.indexOf(shown[b]);
                            setState(() => _printers.insert(to, _printers.removeAt(from)));
                            _save();
                          },
                          itemBuilder: (_, i) {
                            final p = shown[i];
                            // Drag the handle to reorder (long-press the card opens quick actions).
                            return Stack(
                              key: ValueKey(p.key),
                              children: [
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Reveal(index: i, child: _PrinterCard(
                                  printer: p,
                                  onOpen: split
                                      ? () => setState(() => _side = p)
                                      : () => Navigator.push(context, MaterialPageRoute(builder: (_) => PrinterPage(printer: p))),
                                  onEdit: () => _edit(existing: p),
                                  onDelete: () => _delete(p),
                                  onDuplicate: () => _edit(
                                      prefill: Printer.fromJson({...p.toJson(), 'name': '${p.name} copy'})),
                                )),
                              ),
                              if (shown.length > 1)
                                Positioned(
                                  left: 0,
                                  top: 0,
                                  bottom: 12,
                                  child: ReorderableDragStartListener(
                                    index: i,
                                    child: Tooltip(
                                      message: 'Drag to reorder',
                                      child: Icon(Icons.drag_indicator_rounded, size: 14, color: C.muted.withValues(alpha: 0.6)),
                                    ),
                                  ),
                                ),
                            ]);
                          },
                        ),
                      ),
                    ]);
                  },
                ),
              ),
            ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final VoidCallback onAdd, onScan;
  final VoidCallback? onImport;
  const _EmptyState({required this.onAdd, required this.onScan, this.onImport});

  @override
  // Scrolls when it doesn't fit (a phone on its side, large text).
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 96,
              height: 96,
              decoration: BoxDecoration(
                color: C.accent.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.print_rounded, size: 44, color: C.ink(C.accent)),
            ),
            const SizedBox(height: 20),
            const Text('No printers yet',
                style: T.heading),
            const SizedBox(height: 8),
            Text(
              'Add any Klipper / Moonraker printer by its IP address,\n'
              'or let Printer Hub look for them on your Wi-Fi.',
              textAlign: TextAlign.center,
              style: TextStyle(color: C.muted),
            ),
            const SizedBox(height: 24),
            Wrap(spacing: 12, runSpacing: 12, alignment: WrapAlignment.center, children: [
              FilledButton.icon(
                onPressed: onScan,
                icon: const Icon(Icons.radar_rounded),
                label: const Text('Find printers'),
              ),
              OutlinedButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add by IP'),
              ),
            ]),
            if (onImport != null) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: onImport,
                icon: const Icon(Icons.download_rounded, size: 18),
                label: const Text('Set up on another device? Import its printers'),
              ),
            ],
          ]),
        ),
      );
}

const _printerColors = [
  0xFF339CFF, 0xFF5DC977, 0xFFF3883B, 0xFFE5484D, 0xFF8E4EC6, 0xFFE93D82, 0xFF12A594, 0xFFAD7F58,
];

// Said by screen readers and shown on hover: a colour alone isn't a name.
const _printerColorNames = ['Blue', 'Green', 'Orange', 'Red', 'Purple', 'Pink', 'Teal', 'Brown'];

Future<int?> pickPrinterColor(BuildContext context) => showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Printer colour'),
        content: Wrap(spacing: 10, runSpacing: 10, children: [
          for (final (i, c) in _printerColors.indexed)
            Tooltip(
              message: _printerColorNames[i],
              child: Semantics(
                button: true,
                label: _printerColorNames[i],
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => Navigator.pop(ctx, c),
                  // 48 px to tap.
                  child: Padding(padding: const EdgeInsets.all(4), child: CircleAvatar(radius: 20, backgroundColor: Color(c))),
                ),
              ),
            ),
        ]),
      ),
    );

class _PrinterCard extends StatelessWidget {
  final Printer printer;
  final VoidCallback onOpen, onEdit, onDelete, onDuplicate;
  const _PrinterCard({
    required this.printer,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
    required this.onDuplicate,
  });

  @override
  Widget build(BuildContext context) {
    final client = clientFor(printer);
    return StreamBuilder<PrinterStatus>(
      stream: client.stream,
      initialData: client.status,
      builder: (context, snap) {
        final s = snap.data!;
        final active = s.online && (s.state == 'printing' || s.state == 'paused');
        final eta = s.eta;
        return Semantics(
          label: '${printer.name}, ${s.online ? s.state : 'offline'}'
              '${active ? ', ${(s.progress * 100).round()} percent${eta == null ? '' : ', ${fmtDuration(eta)} left'}' : ''}',
          hint: 'Opens the printer. Long-press for quick actions.',
          child: Tile(
          radius: R.xl,
          onTap: onOpen,
          onLongPress: () => _quick(context, client, s),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (active)
                ProgressRing(
                  value: s.progress,
                  size: 56,
                  stroke: 5,
                  color: s.state == 'paused' ? C.warn : null,
                  center: s.filename == null
                      ? null
                      : ClipOval(
                          child: SizedBox(
                            width: 38,
                            height: 38,
                            child: FutureBuilder<Uint8List?>(
                              future: Thumbs.of(client, s.filename!),
                              builder: (_, t) => t.data == null
                                  ? Center(
                                      child: Text(
                                          '${(s.progress * 100).toStringAsFixed(0)}%',
                                          style: const TextStyle(
                                              fontSize: 13, fontWeight: FontWeight.w700)))
                                  : Image.memory(t.data!, fit: BoxFit.cover),
                            ),
                          ),
                        ),
                )
              else
                StatefulBuilder(builder: (context, set) {
                  final tint = Color(settings.printerColor(printer.key) ?? C.accent.toARGB32());
                  return Opacity(
                    opacity: s.online ? 1 : 0.6,
                    child: Tooltip(
                    message: 'Printer colour',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(R.lg),
                      onTap: () async {
                        final c = await pickPrinterColor(context);
                        if (c != null) set(() => settings.setPrinterColor(printer.key, c));
                      },
                      child: Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: tint.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(R.lg),
                        ),
                        child: Icon(Icons.print_rounded, color: tint, size: 26),
                      ),
                    ),
                  ));
                }),
              const SizedBox(width: 12),
              Expanded(
                child: Opacity(
                  opacity: s.online ? 1 : 0.6,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(printer.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.title),
                  const SizedBox(height: 4),
                  Row(children: [
                    if (client.viaRelay && s.online)
                      Tooltip(
                        message: 'Connected from away, through your home bridge',
                        child: Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.public_rounded, size: 16, color: C.ink(C.accent))),
                      ),
                    StatusPill(state: s.state, online: s.online, dense: true, gaveUp: client.connectionFailures >= 3, klippy: client.klippy?.$1),
                    Expanded(
                      child: Text(
                        active
                            ? ' · ${(s.progress * 100).toStringAsFixed(0)}%'
                                '${s.currentLayer != null && (s.totalLayers ?? 0) > 0 ? ' · layer ${s.currentLayer}/${s.totalLayers}' : ''}'
                            : ' · ${printer.host}:${printer.port}'
                                '${settings.text('group.${printer.key}').isEmpty ? '' : ' · ${settings.text('group.${printer.key}')}'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.small.copyWith(color: C.muted),
                      ),
                    ),
                  ]),
                  if (active && s.filename != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(s.filename!.split('/').last,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: T.small.copyWith(color: C.muted)),
                    ),
                  if (s.state == 'paused' && (s.message ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(s.message!, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.caption.copyWith(color: C.ink(C.warn))),
                    ),
                  // Klipper's error, or why the app can't connect.
                  if (s.online && s.state == 'error' && (s.message ?? '').isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(cleanError(s.message!), maxLines: 2, overflow: TextOverflow.ellipsis, style: T.caption.copyWith(color: C.ink(C.danger))),
                    ),
                  if (!s.online && ((client.offlineReason ?? '').isNotEmpty || client.lastSeen != null))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                          [
                            if (client.lastSeen != null) 'Last seen ${fmtAgo(client.lastSeen!)}',
                            if (settings.text('lastWas.${printer.key}') case final was when was.isNotEmpty) 'was $was',
                            if ((client.offlineReason ?? '').isNotEmpty) cleanError(client.offlineReason!),
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: T.caption.copyWith(color: C.muted)),
                    ),
                  if (settings.text('pinNote.${printer.key}') case final pin when pin.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('📌 $pin', maxLines: 1, overflow: TextOverflow.ellipsis, style: T.caption.copyWith(color: C.ink(C.warn))),
                    ),
                  if (s.online && !settings.flag('compactCards', false)) ...[
                    const SizedBox(height: 10),
                    Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Expanded(
                        child: Wrap(spacing: 14, runSpacing: 6, children: [
                          // A pen plotter has no heaters: where the pen is instead.
                          if (s.plotter)
                            Text(
                                s.homed && s.toolPosition.length > 2
                                    ? 'X ${s.toolPosition[0].toStringAsFixed(0)}  Y ${s.toolPosition[1].toStringAsFixed(0)}  Z ${s.toolPosition[2].toStringAsFixed(1)}'
                                    : 'Not homed',
                                style: T.small.copyWith(color: C.muted))
                          else ...[
                            _mini(Icons.local_fire_department_rounded, C.hot, s.hotend, s.hotendTarget),
                            _mini(Icons.grid_view_rounded, C.bed, s.bed, s.bedTarget),
                          ],
                          if (s.hasChamber)
                            _mini(Icons.thermostat_rounded, C.chamber, s.chamber,
                                s.chamberTarget),
                        ]),
                      ),
                      if (active && eta != null)
                        Text('done ${fmtTime(DateTime.now().add(Duration(seconds: eta.round())))}', style: T.value),
                    ]),
                  ],
                ]),
              )),
              PopupMenuButton<String>(
                tooltip: 'Actions for ${printer.name}',
                icon: Icon(Icons.more_vert_rounded, color: C.muted),
                onSelected: (v) async {
                  switch (v) {
                    case 'edit':
                      onEdit();
                    case 'delete':
                      onDelete();
                    case 'copy':
                      Clipboard.setData(ClipboardData(text: '${printer.host}:${printer.port}'));
                      toast(context, 'Address copied');
                    case 'web':
                      // The printer's own web page (Mainsail, Fluidd or Creality's).
                      await launchUrl(Uri.parse('http://${printer.host}'), mode: LaunchMode.externalApplication);
                    case 'duplicate':
                      onDuplicate();
                    case 'group':
                      final g = await askText(context, 'Group', initial: settings.text('group.${printer.key}'),
                          hint: 'e.g. Garage (empty = no group)', action: 'Save');
                      if (g != null) settings.setText('group.${printer.key}', g.trim());
                    case 'link':
                      // For Shortcuts, Home Assistant or a note: opens this printer in the app.
                      Clipboard.setData(ClipboardData(text: 'printerhub://printer/${Uri.encodeComponent(printer.name)}'));
                      toast(context, 'App link copied');
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
                  PopupMenuItem(value: 'copy', child: Text('Copy address')),
                  PopupMenuItem(value: 'link', child: Text('Copy app link')),
                  PopupMenuItem(value: 'group', child: Text('Group…')),
                  PopupMenuItem(value: 'web', child: Text('Open its web page')),
                  PopupMenuItem(value: 'delete', child: Text('Remove')),
                ],
              ),
            ]),
          ),
        ));
      },
    );
  }

  /// Long-press: the things you reach for most, without opening the printer.
  void _quick(BuildContext context, MoonrakerClient client, PrinterStatus s) => showModalBottomSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
          // Scrolls on a landscape phone instead of overflowing.
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(title: Text(printer.name, style: T.title), subtitle: Text(fleetSummary([s]))),
            ListTile(
              leading: const Icon(Icons.videocam_outlined),
              title: const Text('Camera'),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.push(context, MaterialPageRoute(
                    builder: (_) => CameraFullscreen(client: client, cameraUrl: printer.cameraUrl, title: printer.name)));
              },
            ),
            if (s.led != null)
              ListTile(
                leading: Icon(s.led! ? Icons.lightbulb_rounded : Icons.lightbulb_outline_rounded),
                title: Text(s.led! ? 'Light off' : 'Light on'),
                onTap: () {
                  Navigator.pop(ctx);
                  run(context, () => client.setLed(!s.led!));
                },
              ),
            if (s.state == 'printing')
              ListTile(
                leading: const Icon(Icons.pause_rounded),
                title: const Text('Pause'),
                onTap: () {
                  Navigator.pop(ctx);
                  run(context, client.pause);
                },
              ),
            if (s.state == 'paused')
              ListTile(
                leading: const Icon(Icons.play_arrow_rounded),
                title: const Text('Resume'),
                onTap: () {
                  Navigator.pop(ctx);
                  run(context, client.resume);
                },
              ),
            if (s.online && (s.state == 'complete' || s.state == 'cancelled') && (s.filename ?? '').isNotEmpty)
              ListTile(
                leading: const Icon(Icons.replay_rounded),
                title: Text('Print ${s.filename!.split('/').last} again'),
                onTap: () async {
                  Navigator.pop(ctx);
                  if (await confirmPrint(context, client, s.filename!, title: 'Print it again?') && context.mounted) {
                    run(context, () => client.startPrint(s.filename!), done: 'Print started');
                  }
                },
              ),
            if (s.online && s.state != 'printing' && s.state != 'paused' && (s.hotendTarget > 0 || s.bedTarget > 0))
              ListTile(
                leading: const Icon(Icons.ac_unit_rounded),
                title: const Text('Heaters off'),
                onTap: () {
                  Navigator.pop(ctx);
                  run(context, () => client.gcode('TURN_OFF_HEATERS'), done: 'Heaters off');
                },
              ),
            // Straight to a tab of the printer page.
            for (final (icon, label, tab) in const [
              (Icons.folder_outlined, 'Files', 2),
              (Icons.history, 'History', 4),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.push(context, MaterialPageRoute(builder: (_) => PrinterPage(printer: printer, tab: tab)));
                },
              ),
            if (s.online)
              ListTile(
                leading: const Icon(Icons.terminal_rounded),
                title: const Text('Console'),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.push(context, MaterialPageRoute(builder: (_) => ConsolePage(client: client)));
                },
              ),
            if (s.online && (s.state == 'printing' || s.state == 'paused') && s.filename != null)
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Copy status'),
                onTap: () {
                  Navigator.pop(ctx);
                  Clipboard.setData(ClipboardData(text: statusShare(printer.name, s.filename!, s.progress, s.eta)));
                  toast(context, 'Status copied');
                },
              ),
            ListTile(
              leading: const Icon(Icons.handyman_outlined),
              title: const Text('Workshop'),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.push(context, MaterialPageRoute(builder: (_) => WorkshopPage(client: client, printer: printer)));
              },
            ),
          ])),
        ),
      );

  Widget _mini(IconData icon, Color color, double t, double target) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Text(
          '${Units.deg(t)}'
          '${target > 0 ? ' / ${Units.deg(target)}' : ''}',
          style: const TextStyle(fontSize: 13),
        ),
      ]);
}

/// What the printer list's order and summary depend on: online, state, file
/// and minutes left. The same signature means no rebuild is needed.
String fleetListSignature(List<PrinterStatus> all) => [
      for (final s in all) '${s.online}/${s.state}/${s.filename}/${s.eta == null ? '' : (s.eta! / 60).round()}',
    ].join('|');

/// What to say when a scan found nothing, given the networks it swept.
String noPrintersFound(List<String>? nets) => switch (nets) {
      null => 'No printers answered.',
      [] => 'This device isn\'t on a home network (Wi-Fi or cable), so there was nothing to scan. '
          '${Platform.isIOS ? 'On iPhone and iPad, also check Settings → Printer Hub → Local Network is on. ' : ''}'
          'You can add a printer by its address.',
      final n => 'No printers answered on ${n.map((p) => '$p.x').join(', ')}. Is the printer on, and on this network? '
          'You can also add it by its address.',
    };

class _DiscoverySheet extends StatefulWidget {
  final Set<String> known;
  final ValueChanged<FoundPrinter> onAdd;
  final ValueChanged<List<FoundPrinter>> onAddAll;
  final VoidCallback? onManual; // nothing found: type the address instead
  const _DiscoverySheet({required this.known, required this.onAdd, required this.onAddAll, this.onManual});
  @override
  State<_DiscoverySheet> createState() => _DiscoverySheetState();
}

class _DiscoverySheetState extends State<_DiscoverySheet> {
  final _found = <FoundPrinter>[];
  double _progress = 0;
  bool _done = false;
  List<String>? _nets; // what this sweep covers, to say so when nothing answers

  @override
  void initState() {
    super.initState();
    _start();
  }

  StreamSubscription<FoundPrinter>? _sub;
  final _extra = <String>{}; // networks typed in by hand

  @override
  void dispose() {
    _sub?.cancel(); // closing the sheet stops probing the network
    super.dispose();
  }

  void _scan() {
    setState(() {
      _found.clear();
      _done = false;
      _progress = 0;
    });
    _start();
  }

  void _stop() {
    _sub?.cancel();
    setState(() => _done = true);
  }

  void _start() {
    _sub?.cancel(); // never two sweeps at once
    networksToScan(extra: _extra).then((n) => mounted ? setState(() => _nets = n) : null).ignore();
    _sub = discoverPrinters(extra: _extra, onProgress: (p) {
      if (mounted) setState(() => _progress = p);
    }).listen(
      (f) => mounted ? setState(() => _found.add(f)) : null,
      onDone: () => mounted ? setState(() => _done = true) : null,
      onError: (_) => mounted ? setState(() => _done = true) : null,
    );
  }

  List<FoundPrinter> get _new => [for (final f in _found) if (!widget.known.contains(f.host)) f];

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Expanded(child: Text('Find printers', style: T.title)),
              // Printers on another network (a VLAN, a second router).
              TextButton(
                onPressed: () async {
                  final n = await askText(context, 'Scan another network', hint: 'First three numbers, e.g. 192.168.2', action: 'Scan');
                  final pre = (n ?? '').trim().replaceAll(RegExp(r'\.$'), '');
                  if (n == null || !context.mounted) return;
                  if (!RegExp(r'^\d{1,3}\.\d{1,3}\.\d{1,3}$').hasMatch(pre)) {
                    return toast(context, 'Type the first three numbers, like 192.168.2', error: true);
                  }
                  _extra.add(pre);
                  _scan();
                },
                child: const Text('Other network…'),
              ),
            ]),
            const SizedBox(height: 4),
            Text(
              _done
                  ? 'Finished. ${_found.isEmpty ? noPrintersFound(_nets) : _new.isEmpty ? 'Every printer found is already added.' : 'Tap Add to set one up.'}'
                      '${_found.isNotEmpty && _new.length < _found.length && _new.isNotEmpty ? ' (${_found.length - _new.length} already added)' : ''}'
                  : 'Looking for Klipper printers (Moonraker, port 7125) on your network…',
              style: TextStyle(color: C.muted),
            ),
            const SizedBox(height: 12),
            if (!_done)
              Row(children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: LinearProgressIndicator(value: _progress, minHeight: 6),
                  ),
                ),
                const SizedBox(width: 12),
                Text('${(_progress * 100).round()}%', style: T.caption.copyWith(color: C.muted)),
                TextButton(onPressed: _stop, child: const Text('Stop')),
              ]),
            const SizedBox(height: 8),
            // Many printers found: the list scrolls inside the sheet.
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                // In name order, not the order they answered in.
                for (final f in [..._found]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.print_rounded, color: C.accent),
                    title: Text(f.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                    // What answered: Klipper's state and Moonraker's version.
                    subtitle: Text([f.port == 7125 ? f.host : '${f.host}:${f.port}', if (f.klippy != null) 'Klipper ${f.klippy}', ?f.version].join(' · ')),
                    trailing: widget.known.contains(f.host)
                        ? Text('Added', style: TextStyle(color: C.muted))
                        : FilledButton(onPressed: () => widget.onAdd(f), child: const Text('Add')),
                  ),
              ]),
            ),
            Wrap(spacing: 8, children: [
              if (_done) OutlinedButton.icon(onPressed: _scan, icon: const Icon(Icons.refresh_rounded), label: const Text('Scan again')),
              if (_done && _found.isEmpty && widget.onManual != null)
                FilledButton.tonalIcon(onPressed: widget.onManual, icon: const Icon(Icons.add_rounded), label: const Text('Add by address')),
              // No need to wait for the sweep to end to add what's already found.
              if (_new.length > 1)
                FilledButton.tonal(onPressed: () => widget.onAddAll(_new), child: Text('Add all ${_new.length}')),
            ]),
          ]),
        ),
      );
}

class PrinterDialog extends StatefulWidget {
  final Printer? initial;
  final bool editing;
  const PrinterDialog({super.key, this.initial, this.editing = false});
  @override
  State<PrinterDialog> createState() => _PrinterDialogState();
}

class _PrinterDialogState extends State<PrinterDialog> {
  /// A throwaway client for the address typed so far (not saved, not watched).
  MoonrakerClient _probe() => MoonrakerClient(
      host: _host.text.trim(),
      port: int.tryParse(_port.text.trim()) ?? 7125,
      apiKey: _key.text.trim().isEmpty ? null : _key.text.trim());

  /// API key, camera, connection and slicer: hidden until needed.
  late bool _more = _key.text.isNotEmpty || _cam.text.isNotEmpty || _slicer.text.isNotEmpty || _connection != Connection.auto;

  /// The last Test result, shown in the dialog (a toast hides behind it on phones).
  (bool, String)? _tested;
  bool _testing = false;

  void _report(bool ok, String msg) {
    if (mounted) setState(() => _tested = (ok, msg));
  }

  /// Asks Moonraker who it is, so a typo shows before you save.
  Future<void> _test() async {
    setState(() {
      _testing = true;
      _tested = null;
    });
    try {
      await _testOnce();
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _testOnce() async {
    final a = parseAddress(_host.text, _port.text);
    if (a.error != null) return _report(false, a.error!);
    try {
      final r = await http
          .get(Uri.parse('http://${a.host}:${a.port}/server/info'),
              headers: {if (_key.text.trim().isNotEmpty) 'X-Api-Key': _key.text.trim()})
          .timeout(const Duration(seconds: 5));
      if (!mounted) return;
      if (r.statusCode == 401 || r.statusCode == 403) {
        return _report(false, 'Moonraker is there but wants an API key (or this device added to trusted_clients).');
      }
      if (r.body.trimLeft().startsWith('<')) {
        return _report(false, 'That\'s a web page, not Moonraker. Moonraker is usually on port 7125 (4408 on some Creality printers).');
      }
      final Object? body = r.statusCode == 200 ? jsonDecode(r.body) : null;
      final info = body is Map && body['result'] is Map ? body['result'] as Map : null;
      if (info == null) return _report(false, 'It answered, but not like Moonraker (HTTP ${r.statusCode})');
      _report(true, 'Found Moonraker ${info['moonraker_version'] ?? ''} · Klipper ${info['klippy_state'] ?? '?'}');
      // No name typed yet: use the printer's own host name.
      if (_name.text.trim().isEmpty) {
        try {
          final pi = await http
              .get(Uri.parse('http://${a.host}:${a.port}/printer/info'),
                  headers: {if (_key.text.trim().isNotEmpty) 'X-Api-Key': _key.text.trim()})
              .timeout(const Duration(seconds: 5));
          final hn = (jsonDecode(pi.body) as Map?)?['result']?['hostname'];
          if (mounted && hn is String && hn.isNotEmpty && _name.text.trim().isEmpty) setState(() => _name.text = hn);
        } catch (_) {}
      }
    } catch (e) {
      if (mounted) _report(false, 'No answer from ${a.host}:${a.port}: ${cleanError('$e')}');
    }
  }

  /// Fills the camera field from the printer's own webcam list.
  Future<void> _findCamera() async {
    if (_host.text.trim().isEmpty) return toast(context, 'Type the printer\'s address first', error: true);
    final cams = await _probe().webcams().catchError((_) => <String>[]);
    if (!mounted) return;
    if (cams.isEmpty) return toast(context, 'The printer lists no cameras. Leave the field empty to auto-detect.');
    final pick = cams.length == 1
        ? cams.first
        : await showDialog<String>(
            context: context,
            builder: (ctx) => SimpleDialog(title: const Text('Which camera?'), children: [
              for (final c in cams) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, c), child: Text(c)),
            ]),
          );
    if (pick != null && mounted) {
      setState(() {
        _cam.text = pick;
        _more = true; // show the field it filled
      });
    }
  }

  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _host = TextEditingController(text: widget.initial?.host ?? '');
  late final _port = TextEditingController(text: '${widget.initial?.port ?? 7125}');
  late final _key = TextEditingController(text: widget.initial?.apiKey ?? '');
  late final _cam = TextEditingController(text: widget.initial?.cameraUrl ?? '');
  late final _relay = TextEditingController(text: widget.initial?.relayCode ?? '');
  late final _slicer = TextEditingController(text: widget.initial?.slicerUrl ?? '');
  late Connection _connection = widget.initial?.connection ?? Connection.auto;
  String? _error;

  void _save() {
    // "http://192.168.1.5:7125/" pasted from a browser works too.
    final a = parseAddress(_host.text, _port.text);
    if (a.error != null) {
      setState(() => _error = a.error);
      return;
    }
    final host = a.host;
    final code = _relay.text.trim();
    if (code.isNotEmpty) {
      try {
        PairInfo.decode(code);
      } catch (_) {
        setState(() => _error = 'That remote access code is not valid. '
            'Copy it again from the home bridge.');
        return;
      }
    }
    if (_slicer.text.trim().isNotEmpty && slicerBase(_slicer.text) == null) {
      setState(() => _error = 'Enter the slicer as address:port, e.g. 100.85.247.10:7070');
      return;
    }
    String? opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    Navigator.pop(
      context,
      Printer(
        name: opt(_name) ?? host,
        host: host,
        port: a.port,
        apiKey: opt(_key),
        cameraUrl: opt(_cam),
        relayCode: opt(_relay),
        connection: _connection,
        slicerUrl: opt(_slicer),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.editing ? 'Edit printer' : 'Add printer'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            _field(_name, 'Name', hint: 'K2 Plus'),
            _field(_host, 'IP address or name', hint: '192.168.1.50 or k2.local'),
            _field(_port, 'Moonraker port', number: true),
            // A secret like the API key: hidden until asked.
            _field(_relay, 'Remote access code (optional)',
                hint: 'PHB1:… from your home bridge, for use away from home',
                obscure: !_showCode,
                suffix: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    tooltip: _showCode ? 'Hide the code' : 'Show the code',
                    icon: Icon(_showCode ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                    onPressed: () => setState(() => _showCode = !_showCode),
                  ),
                  IconButton(
                    tooltip: 'Paste',
                    icon: const Icon(Icons.content_paste_rounded),
                    onPressed: () async {
                      final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim() ?? '';
                      if (!context.mounted) return;
                      if (!t.startsWith('PHB')) return toast(context, 'The clipboard has no remote access code (it starts with PHB1:)', error: true);
                      setState(() => _relay.text = t);
                    },
                  ),
                  if (canScan)
                    IconButton(
                      tooltip: 'Scan QR code',
                      icon: const Icon(Icons.qr_code_scanner_rounded),
                      onPressed: _scanRelay,
                    ),
                ])),
            if (_more) ...[
            _field(_key, 'API key (optional)',
                obscure: !_showKey,
                suffix: IconButton(
                  tooltip: _showKey ? 'Hide the key' : 'Show the key',
                  icon: Icon(_showKey ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  onPressed: () => setState(() => _showKey = !_showKey),
                )),
            _field(_cam, 'Camera URL (optional)', hint: 'Leave empty to auto-detect'),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: DropdownButtonFormField<Connection>(
                initialValue: _connection,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Connection'),
                items: [
                  for (final c in Connection.values)
                    DropdownMenuItem(value: c, child: Text(c.label, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (c) => setState(() => _connection = c ?? Connection.auto),
              ),
            ),
            _field(_slicer, 'Slicer address (optional)',
                hint: 'e.g. 100.85.247.10:7070, to slice without the relay'),
            ] else
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _more = true),
                  icon: const Icon(Icons.expand_more_rounded, size: 18),
                  label: const Text('More options: API key, camera, connection'),
                ),
              ),
            if (widget.initial case final p? when widget.editing)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => openPrinterParts(context, clientFor(p), p.key),
                  icon: const Icon(Icons.tune_rounded, size: 18),
                  label: const Text('Printer parts: temperatures, heaters, fans'),
                ),
              ),
            if (_error != null) Text(_error!, style: TextStyle(color: C.ink(C.danger))),
            if (_testing)
              const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator())
            else if (_tested case (final ok, final msg))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(ok ? Icons.check_circle_rounded : Icons.error_outline_rounded, size: 18, color: ok ? C.ink(C.accent) : C.ink(C.danger)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(msg, style: T.small.copyWith(color: ok ? null : C.ink(C.danger)))),
                ]),
              ),
          ]),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _testing ? null : _test,
          icon: const Icon(Icons.network_check_rounded, size: 18),
          label: const Text('Test'),
        ),
        TextButton.icon(
          onPressed: _findCamera,
          icon: const Icon(Icons.videocam_outlined, size: 18),
          label: const Text('Find camera'),
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }

  Future<void> _scanRelay() async {
    final raw = await scanQr(context, 'Scan remote access code');
    if (raw == null || !mounted) return;
    final code = pairCodeFrom(raw);
    setState(() {
      if (code != null) _relay.text = code;
      _error = code == null ? 'That QR code is not a remote access code.' : null;
    });
  }

  bool _showKey = false; // the API key is hidden like a password until asked
  bool _showCode = false; // so is the remote access code

  Widget _field(TextEditingController c, String label,
          {String? hint, bool number = false, Widget? suffix, bool obscure = false}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: TextField(
          controller: c,
          obscureText: obscure,
          autocorrect: !obscure,
          enableSuggestions: !obscure,
          keyboardType: number ? TextInputType.number : null,
          decoration: InputDecoration(labelText: label, hintText: hint, suffixIcon: suffix),
          // A Test result is for the address it was run on.
          onChanged: identical(c, _host) || identical(c, _port) || identical(c, _key)
              ? (_) {
                  if (_tested != null) setState(() => _tested = null);
                }
              : null,
        ),
      );
}

/// Merges broadcast streams into one that fires when any of them does.
class StreamGroupLite {
  static Stream<void> merge(List<Stream<Object?>> streams) {
    late StreamController<void> c;
    final subs = <StreamSubscription<Object?>>[];
    // Broadcast, so the sources are let go once the last listener leaves
    // (asBroadcastStream on top never cancelled them: one more set of
    // listeners every time the printer list changed).
    c = StreamController<void>.broadcast(
      onListen: () {
        for (final s in streams) {
          subs.add(s.listen((_) => c.add(null)));
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
        subs.clear();
      },
    );
    return c.stream;
  }
}


/// Runs [action] on every client, carrying on after failures; returns the
/// ones that failed.
Future<List<MoonrakerClient>> eachPrinter(List<MoonrakerClient> cs, Future<void> Function(MoonrakerClient) action) async {
  final failed = <MoonrakerClient>[];
  for (final c in cs) {
    try {
      await action(c);
    } catch (_) {
      failed.add(c);
    }
  }
  return failed;
}

/// "Paused 3 printers" or "Paused 2 of 3; failed: 10.0.0.5".
String fleetResult(String done, int total, List<MoonrakerClient> failed) => failed.isEmpty
    ? '$done ($total printer${total == 1 ? '' : 's'})'
    : '$done ${total - failed.length} of $total; failed: ${failed.map((c) => c.host).join(', ')}';
