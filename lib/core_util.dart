// Small shared helpers for the core screens: a shared keep-awake lock,
// matching the running print to its history entry, and per-printer
// reminders. Tested in test/core_util_test.dart.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'moonraker.dart';
import 'settings.dart';

/// Keep-screen-on shared by every screen that asks for it: the screen stays
/// on while anyone holds it, so closing the Wall doesn't switch off the
/// printer page's lock (or the other way round).
class Awake {
  static final _holders = <String>{};
  static void Function(bool on) apply = (on) => (on ? WakelockPlus.enable() : WakelockPlus.disable()).ignore();

  static bool holds(String who) => _holders.contains(who);
  static bool get on => _holders.isNotEmpty;

  static void hold(String who) {
    if (_holders.add(who) && _holders.length == 1) apply(true);
  }

  static void release(String who) {
    if (_holders.remove(who) && _holders.isEmpty) apply(false);
  }

  static void set(String who, bool on) => on ? hold(who) : release(who);
}

/// The history entry for the print running now: [filename], in progress,
/// and started no earlier than [since] (so an older print of the same file
/// doesn't match). Newest first, like Moonraker's history.
PrintJob? matchRunning(List<PrintJob> jobs, String? filename, DateTime since) {
  if (filename == null || filename.isEmpty) return null;
  for (final j in jobs) {
    if (j.status == 'in_progress' && j.filename == filename && !j.start.isBefore(since)) return j;
  }
  return null;
}

/// The history entry for the print that just ended: the newest job of
/// [filename] that started after [since].
PrintJob? matchFinished(List<PrintJob> jobs, String? filename, DateTime since) {
  if (filename == null || filename.isEmpty) return null;
  for (final j in jobs) {
    if (j.filename == filename && !j.start.isBefore(since)) return j;
  }
  return null;
}

/// When the current print started, from Klipper's total time (pauses and
/// heating included), with ten minutes' slack for clock differences.
DateTime printStartedAround(PrinterStatus s, [DateTime? now]) {
  final total = (s.raw['print_stats']?['total_duration'] as num?)?.toDouble() ?? s.printDuration;
  return (now ?? DateTime.now()).subtract(Duration(seconds: total.round() + 600));
}

/// The running print's history entry, reloading the history once if the
/// copy the app has is from before this print started.
Future<PrintJob?> currentJob(MoonrakerClient c) async {
  final s = c.status, since = printStartedAround(s);
  final have = c.lastHistory?.$1 ?? const <PrintJob>[];
  final hit = matchRunning(have, s.filename, since);
  if (hit != null) return hit;
  try {
    return matchRunning((await c.historyAndTotals()).$1, s.filename, since);
  } catch (_) {
    return null;
  }
}

/// "Remind me" timers, one per printer, that survive leaving the page and
/// can be seen and cancelled.
class Reminders {
  static final _all = <String, (Timer, DateTime)>{};

  static DateTime? at(String key) => _all[key]?.$2;

  static void set(String key, Duration after, void Function() fire) {
    cancel(key);
    _all[key] = (
      Timer(after, () {
        _all.remove(key);
        fire();
      }),
      DateTime.now().add(after),
    );
  }

  static void cancel(String key) => _all.remove(key)?.$1.cancel();
}

/// Why a "pause at layer" value can't be used now, or null. 0 turns the
/// pause off.
String? pauseLayerError(int layer, int current, int? total) {
  if (layer == 0) return null;
  if (layer <= current) return 'Layer $layer has already started; pick one after $current.';
  if (total != null && total > 0 && layer > total) return 'This print only has $total layers.';
  return null;
}

/// The saved printers. A damaged entry (bad backup, partial write) is
/// skipped instead of stopping the app from starting.
List<Printer> loadPrinters() => [
      for (final s in settings.strings('printers')) ?_tryPrinter(s),
    ];

Printer? _tryPrinter(String json) {
  try {
    final m = jsonDecode(json);
    return m is Map ? Printer.fromJson(Map<String, dynamic>.from(m)) : null;
  } catch (_) {
    return null;
  }
}

/// Why [name] can't be a file or folder name, or null.
String? nameError(String name) {
  final n = name.trim();
  if (n.isEmpty) return 'Give it a name';
  if (n == '.' || n == '..') return 'That name is reserved';
  if (n.contains('/') || n.contains('\\')) return 'Names can\'t contain / or \\';
  if (n.length > 200) return 'That name is too long';
  return null;
}

/// The tags stored as "a, b, c" (blank ones dropped).
List<String> tagsOf(String stored) => [for (final t in stored.split(',')) if (t.trim().isNotEmpty) t.trim()];

/// Whether stored tags include [tag] exactly (any case). "#art" no longer
/// matches "parts".
bool hasTag(String stored, String tag) {
  final t = tag.trim().toLowerCase();
  return t.isNotEmpty && tagsOf(stored).any((x) => x.toLowerCase() == t);
}

/// Tags and the favourite star follow a renamed or moved file.
void carryOverFileMeta(String scope, String from, String to) {
  final tags = settings.text('tags.$scope.$from');
  if (tags.isNotEmpty) {
    settings.setText('tags.$scope.$to', tags);
    settings.setText('tags.$scope.$from', '');
  }
  if (settings.isFavourite(scope, from)) {
    settings.toggleFavourite(scope, from);
    if (!settings.isFavourite(scope, to)) settings.toggleFavourite(scope, to);
  }
}

/// A printer address as typed or pasted: scheme, path and spaces are
/// dropped and a ":port" in the address wins over the port field.
({String host, int port, String? error}) parseAddress(String address, String portField) {
  var a = address.trim().replaceFirst(RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://'), '');
  final slash = a.indexOf('/');
  if (slash >= 0) a = a.substring(0, slash);
  a = a.replaceAll(RegExp(r'\s'), '');
  var portText = portField.trim();
  final colon = a.lastIndexOf(':');
  // One colon is host:port; more than one is an IPv6 address.
  if (colon > 0 && a.indexOf(':') == colon) {
    portText = a.substring(colon + 1);
    a = a.substring(0, colon);
  }
  final port = portText.isEmpty ? 7125 : int.tryParse(portText);
  if (a.isEmpty) return (host: '', port: 7125, error: 'Enter the printer\'s IP address');
  if (port == null || port < 1 || port > 65535) return (host: a, port: 7125, error: 'The port must be a number from 1 to 65535');
  return (host: a, port: port, error: null);
}

/// Paths with tags or a star in [scope] that aren't among [existing] files.
Set<String> orphanFileMeta(String scope, Set<String> existing) => {
      // Files in hidden (dot) folders aren't listed, so they don't count as deleted.
      for (final k in settings.keysWithPrefix('tags.$scope.'))
        if (settings.text(k).isNotEmpty && !existing.contains(k.substring('tags.$scope.'.length)) && !_hidden(k.substring('tags.$scope.'.length)))
          k.substring('tags.$scope.'.length),
      for (final p in settings.favourites(scope))
        if (!existing.contains(p) && !_hidden(p)) p,
    };

bool _hidden(String path) => path.startsWith('.') || path.contains('/.');

/// Drops the tags and star of [paths] in [scope].
void forgetFileMeta(String scope, Set<String> paths) {
  for (final p in paths) {
    settings.remove('tags.$scope.$p');
  }
  final fav = settings.favourites(scope);
  if (fav.intersection(paths).isNotEmpty) settings.setStrings('fav.$scope', fav.difference(paths).toList());
}

/// Whether a "tell me at [percent]" alert fires now: null = not yet,
/// false = reached it, true = the print ended before reaching it.
bool? progressAlertDue(String state, double progress, int percent) {
  final reached = progress * 100 >= percent;
  if (state == 'printing' && reached) return false;
  if (state == 'printing' || state == 'paused') return null;
  // Anything else (complete, cancelled, error, or standby after a restart) ends it.
  return !reached;
}

/// One-off "tell me when it reaches N%" alerts, one per printer, kept while
/// the app runs.
class ProgressAlerts {
  static final _all = <String, (int, StreamSubscription<PrinterStatus>)>{};

  static int? at(String key) => _all[key]?.$1;

  /// Calls [fire] once when [c]'s print reaches [percent] (or ends first).
  static void set(String key, MoonrakerClient c, int percent, void Function(PrinterStatus s, bool ended) fire) {
    cancel(key);
    late final StreamSubscription<PrinterStatus> sub;
    sub = c.stream.listen((s) {
      if (progressAlertDue(s.state, s.progress, percent) case final early?) {
        _all.remove(key);
        sub.cancel();
        fire(s, early);
      }
    });
    _all[key] = (percent, sub);
  }

  static void cancel(String key) => _all.remove(key)?.$2.cancel();
}


/// Rebuilds [builder] when the printer sends a status update, like a
/// StreamBuilder on [MoonrakerClient.stream], but not while it's out of
/// sight (a hidden tab, a page covered by another): those updates are
/// skipped and one rebuild catches up when it shows again. Status updates
/// come several times a second while printing, so this keeps the page smooth.
class StatusBuilder extends StatefulWidget {
  final MoonrakerClient client;
  final Widget Function(BuildContext context, PrinterStatus s) builder;
  const StatusBuilder({super.key, required this.client, required this.builder});
  @override
  State<StatusBuilder> createState() => _StatusBuilderState();
}

class _StatusBuilderState extends State<StatusBuilder> {
  StreamSubscription<PrinterStatus>? _sub;
  ValueListenable<TickerModeData>? _mode;
  bool _stale = false;

  bool get _shown => _mode?.value.enabled ?? true;

  void _listen() => _sub = widget.client.stream.listen((_) {
        if (!mounted) return;
        if (_shown) {
          setState(() {});
        } else {
          _stale = true;
        }
      });

  void _modeChanged() {
    if (_shown && _stale && mounted) setState(() => _stale = false);
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final m = TickerMode.getValuesNotifier(context);
    if (!identical(m, _mode)) {
      _mode?.removeListener(_modeChanged);
      _mode = m..addListener(_modeChanged);
    }
  }

  @override
  void didUpdateWidget(StatusBuilder old) {
    super.didUpdateWidget(old);
    if (!identical(old.client, widget.client)) {
      _sub?.cancel();
      _listen();
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    _mode?.removeListener(_modeChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, widget.client.status);
}
