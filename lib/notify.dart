import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding, AppLifecycleState;
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;

import 'core_util.dart';
import 'insights.dart';
import 'moonraker.dart';
import 'settings.dart';

final _plugin = FlutterLocalNotificationsPlugin();
bool _ready = false;
int _nextId = 1;
/// One status subscription per watched printer, with the client it listens to.
final _watched = <String, (MoonrakerClient, StreamSubscription<PrinterStatus>)>{};

/// Native menu-bar item on macOS (see MainFlutterWindow.swift).
const _statusBar = MethodChannel('printerhub/statusbar');
final _barText = <String, String>{};
String? _lastBar;

/// iPhone: quick actions, Siri status text (see SceneDelegate.swift).
const _launch = MethodChannel('printerhub/launch');
final _menu = <String, ({String name, String line, bool attention})>{};
String? _lastMenu;

/// One line per printer for the Mac menu and Siri ("Printing 42% · 1h03 left").
@visibleForTesting
String statusLine(PrinterStatus s) {
  if (!s.online) return 'offline';
  final busy = s.state == 'printing' || s.state == 'paused';
  if (!busy) return s.state;
  final eta = s.eta;
  return '${s.state == 'paused' ? 'Paused' : 'Printing'} ${(s.progress * 100).round()}%'
      '${eta == null ? '' : ' · ${_short(eta)} left'}';
}

/// What a printer was doing, kept for when it goes offline: "printing
/// benchy.gcode at 63%". Empty when it wasn't printing.
String wasLine(PrinterStatus s) {
  if (s.state != 'printing' && s.state != 'paused') return '';
  return '${s.state} ${(s.filename ?? '').split('/').last} at ${(s.progress * 100).round()}%';
}

/// "K2 Plus finishes at 18:40 (1h 12m)", for Siri's Time left.
String nextLine = '';
final _next = <String, (String, double)>{};

void _publishMenu() {
  final best = _next.values.fold<(String, double)?>(null, (a, b) => a == null || b.$2 < a.$2 ? b : a);
  nextLine = best == null
      ? ''
      : '${best.$1} finishes at ${fmtHm(DateTime.now().add(Duration(seconds: best.$2.round())), twelve: settings.flag('twelveHour', false))} (${_short(best.$2)})';
  final json = '${_menu.entries.map((e) => '${e.key}|${e.value.name}|${e.value.line}|${e.value.attention}').join(';')}|$nextLine';
  if (json == _lastMenu) return;
  _lastMenu = json;
  final attention = _menu.values.where((m) => m.attention).length;
  if (Platform.isMacOS) {
    _statusBar.invokeMethod('setMenu', {
      'printers': [for (final e in _menu.entries) {'key': e.key, 'name': e.value.name, 'line': e.value.line}],
      'attention': attention,
    }).catchError((_) => null);
  }
  if (Platform.isIOS) {
    _launch.invokeMethod('setNext', nextLine).catchError((_) => null);
    _launch.invokeMethod('setShortcuts', [for (final m in _menu.values) m.name]).catchError((_) => null);
    _launch
        .invokeMethod('setStatus', [for (final m in _menu.values) '${m.name}: ${m.line}'].join('. '))
        .catchError((_) => null);
  }
}

/// Clears the app's delivered alerts (Settings: "Clear alerts when I open the app").
Future<void> clearAlerts() async {
  if (_ready) await _plugin.cancelAll();
}

/// Set by the printer list: opens a printer from a tapped notification.
void Function(String printerKey)? onOpenFromNotification;

Future<void> initNotifications() async {
  try {
    const darwin = DarwinInitializationSettings();
    await _plugin.initialize(
      settings: const InitializationSettings(
        macOS: darwin,
        iOS: darwin,
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: (r) {
        final key = r.payload;
        if (key != null && key.isNotEmpty) onOpenFromNotification?.call(key);
      },
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    _ready = true;
  } catch (_) {
    // Notifications are a nice-to-have; the app works without them.
  }
  _setBar('');
}

/// Android channel per kind of alert, so each can have its own sound in the
/// system settings: (id, name, importance).
(String, String, Importance) alertChannel({bool urgent = false, bool progress = false}) => urgent
    ? ('problems', 'Print problems', Importance.max)
    : progress
        ? ('progress', 'Print progress', Importance.low)
        : ('prints', 'Print alerts', Importance.high);

Future<void> notify(String title, String body,
    {String? printerKey, int? replace, bool urgent = false, int? progress, String? imagePath}) async {
  if (!_ready) return;
  final id = replace ?? _nextId++; // [replace]: the same id updates one alert instead of stacking (progress)
  NotificationDetails details(String? image) => NotificationDetails(
        // "Silent alerts" in Settings: a banner without the sound.
        // threadIdentifier groups each printer's alerts together in Notification Center.
        macOS: DarwinNotificationDetails(
            presentSound: !settings.flag('notifySilent', false),
            threadIdentifier: printerKey,
            attachments: image == null ? null : [DarwinNotificationAttachment(image)]),
        iOS: DarwinNotificationDetails(
            presentSound: !settings.flag('notifySilent', false),
            threadIdentifier: printerKey,
            attachments: image == null ? null : [DarwinNotificationAttachment(image)]),
        android: switch (alertChannel(urgent: urgent, progress: progress != null)) {
          (final ch, final name, final imp) => AndroidNotificationDetails(ch, name,
              importance: imp,
              priority: imp == Importance.low ? Priority.low : Priority.high,
              // Progress alerts show a bar and update quietly.
              showProgress: progress != null,
              maxProgress: 100,
              progress: progress ?? 0,
              onlyAlertOnce: progress != null,
              styleInformation: image == null ? null : BigPictureStyleInformation(FilePathAndroidBitmap(image))),
        },
      );
  try {
    await _plugin.show(id: id, title: title, body: body, payload: printerKey, notificationDetails: details(imagePath));
  } catch (_) {
    // A picture the system won't take must not cost the alert: send it without.
    if (imagePath == null) rethrow;
    await _plugin.show(id: id, title: title, body: body, payload: printerKey, notificationDetails: details(null));
  }
}

/// Whether the system lets this app show alerts: false when they were
/// turned off in the phone's or Mac's settings, null when it can't tell.
Future<bool?> alertsAllowed() async {
  try {
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) return await android.areNotificationsEnabled();
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) return (await ios.checkPermissions())?.isEnabled;
    final mac = _plugin.resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>();
    if (mac != null) return (await mac.checkPermissions())?.isEnabled;
  } catch (_) {}
  return null;
}

/// Asks the system again (it only shows a prompt if it hasn't been refused).
Future<bool?> askForAlerts() async {
  try {
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    if (android != null) return await android.requestNotificationsPermission();
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) return await ios.requestPermissions(alert: true, sound: true, badge: true);
    final mac = _plugin.resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>();
    if (mac != null) return await mac.requestPermissions(alert: true, sound: true, badge: true);
  } catch (_) {}
  return null;
}

/// Mid-print alerts not yet sent for this print: 'first' once the second
/// layer starts, 'almost' once about 10 minutes are left. [sent] carries
/// what was already sent for the same file.
@visibleForTesting
Set<String> milestones({required String state, int? layer, double? eta, required Set<String> sent}) {
  if (state != 'printing') return const {};
  return {
    if (layer != null && layer >= 2 && !sent.contains('first')) 'first',
    if (eta != null && eta > 0 && eta <= 600 && !sent.contains('almost')) 'almost',
  };
}

/// Which offline alert is due for a print that was running: 'shutdown' when
/// Klipper itself stopped, 'lost' after 10 minutes without an answer.
@visibleForTesting
String? offlineAlert(String? klippy, DateTime since, DateTime now, {required bool shutdownAlerted, required bool lostAlerted}) {
  if ((klippy == 'shutdown' || klippy == 'error') && !shutdownAlerted) return 'shutdown';
  // Unreachable, or Klipper itself not running (crashed, restarting): after 10 minutes.
  if (!lostAlerted && !shutdownAlerted && now.difference(since) >= const Duration(minutes: 10)) return 'lost';
  return null;
}

/// Turns printer state changes into notifications and keeps the macOS
/// menu-bar status current. Safe to call repeatedly for the same printer.
///
/// ponytail: alerts fire while the app is running (or suspended in the
/// background on desktop). Push alerts with the app fully closed need a
/// server-side relay; add one only if that becomes a real need.
void watchPrinter(Printer p, MoonrakerClient c) {
  final had = _watched[p.key];
  // Same client: already watching. A new client (the printer was edited):
  // listen to that one instead, or alerts would stop.
  if (had != null && identical(had.$1, c)) return;
  had?.$2.cancel();
  String? last, milestoneFile;
  var failureAlerted = '', driftAlerted = '';
  String? lastDry; // DragonBreath mode, for "filament is dry"
  var waitCool = false; // a print finished: tell when the bed is cool enough to take it off
  String? coolPrev;
  DateTime? driftSince;
  var sent = <String>{};
  final humidityAlerted = <String, DateTime>{};
  String? remindersDay; // reminders run once a day, also in a long-running app
  DateTime? lostSince; // offline while a print was running
  var lastProgress = 0.0; // the print's progress as last seen while it ran
  // Last seen survives restarts: an offline card can still say when, and what it was doing.
  c.lastSeen ??= DateTime.tryParse(settings.text('lastSeen.${p.key}'));
  DateTime? seenSaved;
  String? seenState; // save at once when the state changes (a print just ended)
  var lostAlerted = false, shutdownAlerted = false;
  final sub = c.stream.listen((s) {
    flushQuietAlerts(); // quiet hours over: say what happened
    final today = DateTime.now().toIso8601String().substring(0, 10);
    if (s.online && remindersDay != today) {
      remindersDay = today;
      _dailyReminders(p, c);
    }
    if (s.online && s.state == 'printing' && s.eta != null) {
      _next[p.key] = (p.name, s.eta!);
    } else {
      _next.remove(p.key);
    }
    _menu[p.key] = (
      name: p.name,
      line: statusLine(s),
      attention: !s.online || s.state == 'paused' || s.state == 'error' || s.failureWatch?['failing'] == true,
    );
    _publishMenu();
    if (!s.online) {
      // Offline mid-print: Klipper stopping is urgent; a lost link only after a while.
      if (last == 'printing' || last == 'paused') {
        // The file's own name, and how far it got.
        final job = [
          if ((milestoneFile ?? '').isNotEmpty) milestoneFile!.split('/').last,
          if (lastProgress > 0) '${(lastProgress * 100).round()}%',
        ].join(' · ');
        if (offlineAlert(c.klippy?.$1, lostSince ??= DateTime.now(), DateTime.now(),
                shutdownAlerted: shutdownAlerted, lostAlerted: lostAlerted)
            case final kind? when settings.flag('notifyError')) {
          if (kind == 'shutdown') {
            shutdownAlerted = true;
            _say(p.key, urgent: true, '${p.name}: Klipper stopped during the print',
                [?c.offlineReason, if (job.isNotEmpty) job].join(' · '));
          } else {
            lostAlerted = true;
            _say(p.key, '${p.name}: lost contact during the print',
                '${c.offlineReason ?? 'No answer'} for 10 minutes. The print may still be running${job.isEmpty ? '.' : ': $job'}');
          }
        }
      }
      return;
    }
    lostSince = null;
    lostAlerted = shutdownAlerted = false;
    final now = DateTime.now();
    // Each settings write notifies every listener: every 5 minutes, or at once
    // when the state changes (a print just ended).
    if (seenSaved == null || now.difference(seenSaved!) > const Duration(minutes: 5) || seenState != s.state) {
      seenSaved = now;
      seenState = s.state;
      settings.setText('lastSeen.${p.key}', now.toIso8601String());
      if (settings.text('lastWas.${p.key}') != wasLine(s)) settings.setText('lastWas.${p.key}', wasLine(s));
    }
    final state = s.state, file = s.filename ?? '';
    // In alert text: the file's own name, not its folder path.
    final name = file.split('/').last;
    // Progress as last seen while printing: a cancel resets the file position to 0.
    if (s.state == 'printing' || s.state == 'paused') lastProgress = s.progress;
    String withProgress() => [
          name,
          if (lastProgress > 0) '${(lastProgress * 100).round()}%',
          if (s.printDuration > 0) '${_short(s.printDuration)} in',
        ].join(' · ');
    if (file != milestoneFile) {
      milestoneFile = file;
      lastProgress = 0; // a new print's alerts don't quote the last one's progress
      // Joining a print already past these points shouldn't alert.
      sent = {
        if ((s.currentLayer ?? 0) >= 2) 'first',
        if (s.eta != null && s.eta! <= 600) 'almost',
        for (final q in const [25, 50, 75]) if (s.progress * 100 >= q) 'q$q',
      };
    }
    final voiceOver = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.accessibleNavigation;
    if (state == 'printing') {
      for (final q in const [25, 50, 75]) {
        // Quarters passed are marked even with the option off, so turning it
        // on mid-print doesn't send the old ones at once.
        if (s.progress * 100 >= q && sent.add('q$q') && (settings.flag('notifyQuarters', false) || voiceOver)) {
          // VoiceOver users hear it while the app is open, even without the alert.
          // ignore: deprecated_member_use
          if (voiceOver) SemanticsService.announce('${p.name}: $q percent done', TextDirection.ltr);
          // One progress alert per printer that updates, not three stacked ones.
          // Not twice: "Tell me at" for this very percent sends its own alert.
          if (settings.flag('notifyQuarters', false) && ProgressAlerts.at(p.key) != q) {
            _say(p.key, '${p.name}: $q% done', name, replace: 100000 + p.key.hashCode.abs() % 100000, progress: q);
          }
        }
      }
    }
    for (final m in milestones(state: state, layer: s.currentLayer, eta: s.eta, sent: sent)) {
      sent.add(m);
      if (m == 'first' && settings.flag('notifyFirstLayer')) {
        _say(p.key, '${p.name}: first layer done', 'Have a look before it goes on: $name');
      } else if (m == 'almost' && settings.flag('notifyAlmost')) {
        _say(p.key, '${p.name}: almost done', 'About 10 minutes left on $name');
      }
    }
    if (last != null && state != last) {
      // VoiceOver / TalkBack users hear state changes while the app is open.
      if (const {'complete', 'error', 'paused', 'printing', 'cancelled'}.contains(state)) {
        // ignore: deprecated_member_use
        SemanticsService.announce('${p.name}: ${state == 'complete' ? 'print finished' : state}', TextDirection.ltr);
      }
      if ((state == 'complete' || state == 'error' || state == 'paused') &&
          settings.flag('feedback')) {
        HapticFeedback.heavyImpact();
        SystemSound.play(SystemSoundType.alert);
      }
      if (state == 'printing' && last != 'paused') {
        // A new print (maybe the same file again): its alerts start fresh.
        sent = {};
        failureAlerted = '';
        driftAlerted = '';
        if (settings.flag('notifyStart', false)) _say(p.key, '${p.name}: print started', name);
      }
      // No Spoolman: take this print's filament off the on-device spool in use.
      if (state == 'complete' || state == 'cancelled' || state == 'error') _useLocalSpool(p.key, s.filamentUsed);
      if (state == 'complete' && settings.flag('notifyDone')) {
        final r = settings.number('filamentDiameter', 1.75) / 2;
        final grams = math.pi * r * r * s.filamentUsed / 1000 * settings.number('filamentDensity', 1.24);
        final cost = grams / 1000 * settings.pricePerKg('${s.jobMeta['filament_type'] ?? ''}') +
            s.printDuration / 3600 * settings.number('printerWatts', 350) / 1000 * settings.number('kwhPrice', 0.30);
        _sayWithPhoto(p.key, c, '${p.name}: print finished',
            '$name · ${_short(s.printDuration)} · about ${settings.text('currency', r'$')}${cost.toStringAsFixed(2)}');
      } else if (state == 'error' && settings.flag('notifyError')) {
        _sayWithPhoto(p.key, c, urgent: true, '${p.name}: print failed', [?s.message, withProgress()].join(' · '));
      } else if (state == 'cancelled' && settings.flag('notifyError')) {
        _say(p.key, '${p.name}: print cancelled', withProgress());
      } else if (state == 'paused' &&
          last == 'printing' &&
          settings.flag('notifyPause')) {
        final out = [for (final (n, has, on) in s.filamentSensors) if (on && !has) n].firstOrNull;
        _say(p.key, '${p.name}: print paused',
            '${out != null ? 'Filament ran out (${out.replaceAll('_', ' ')} sensor)' : s.message ?? 'Check the printer (filament run-out?)'}'
            '${s.currentLayer == null ? '' : ' · layer ${s.currentLayer}'} · $name');
      }
    }
    last = state;

    if (state == 'complete' && coolPrev != null && coolPrev != 'complete') waitCool = true;
    if (state == 'printing') waitCool = false;
    coolPrev = state;
    if (waitCool && s.bed < settings.number('bedCool', 35) && s.bed > 0) {
      waitCool = false;
      if (settings.flag('notifyBedCool', false)) {
        _say(p.key, '${p.name}: bed has cooled', 'Down to ${fmtTemp(s.bed, fahrenheit: settings.flag('fahrenheit', false))}. Prints usually come off easily now.');
      }
    }

    final dry = s.dragon?['mode'] as String?;
    if (lastDry == 'drying' && dry != null && dry != 'drying' && s.dragon?['fault'] != true && settings.flag('notifyDry')) {
      _say(p.key, '${p.name}: filament is dry', 'The DragonBreath finished drying.');
    }
    if (dry != null) lastDry = dry;

    // Hotend far from its target for a minute mid-print: a heater, fan or
    // thermistor problem worth a look.
    final off = settings.flag('notifyDrift') && state == 'printing' && s.hotendTarget > 0 && (s.hotend - s.hotendTarget).abs() > 15;
    if (!off) {
      driftSince = null;
    } else if ((driftSince ??= DateTime.now()) case final t
        when DateTime.now().difference(t).inSeconds >= 60 && driftAlerted != file) {
      driftAlerted = file;
      _say(p.key, urgent: true, '${p.name}: nozzle temperature off',
          'It is ${fmtTemp(s.hotend, fahrenheit: settings.flag('fahrenheit', false))} but should be ${fmtTemp(s.hotendTarget, fahrenheit: settings.flag('fahrenheit', false))}. Check the printer.');
    }

    final fw = s.failureWatch;
    if (fw?['failing'] == true && failureAlerted != file) {
      failureAlerted = file;
      if (settings.flag('notifyFailure')) {
        _say(p.key, urgent: true, '${p.name}: possible print failure', 'Looks like spaghetti. Check the camera: $name');
      }
    }

    if (settings.flag('notifyHumidity')) {
      final limit = settings.number('humidityLimit', 45);
      for (final b in s.cfs) {
        final h = b.humidity, prev = humidityAlerted[b.name];
        if (h == null || h < limit) continue;
        if (prev != null && DateTime.now().difference(prev).inHours < 6) continue;
        humidityAlerted[b.name] = DateTime.now();
        _say(p.key, '${p.name} ${b.name}: humidity ${h.toStringAsFixed(0)}%',
            'Above your ${limit.toStringAsFixed(0)}% limit. Dry the filament.');
      }
    }

    final active = state == 'printing' || state == 'paused';
    if (active) {
      final eta = s.eta;
      _barText[p.key] =
          '${(s.progress * 100).round()}%${eta == null ? '' : ' · ${_short(eta)}'}';
    } else {
      _barText.remove(p.key);
    }
    _setBar(_barText.values.join('   '));
  });
  _watched[p.key] = (c, sub);
}

/// Stops alerts for a removed printer and drops it from the Mac menu, the
/// menu-bar text and Siri's "next to finish".
void unwatchPrinter(String key) {
  _watched.remove(key)?.$2.cancel();
  final m = _menu.remove(key), n = _next.remove(key), b = _barText.remove(key);
  if (m != null || n != null || b != null) {
    _publishMenu();
    _setBar(_barText.values.join('   '));
  }
}

/// Local alerts, unless this printer is muted or it's quiet hours
/// (Settings → Notifications). [urgent] ones still come in quiet hours.
/// Open printer pages, per printer: each says whether it's the page on top.
/// No banner for a printer whose page you're looking at with the app in front.
final printerPages = <String, List<bool Function()>>{};

bool _onScreen(String key) => printerPages[key]?.any((shown) => shown()) ?? false;

bool _quietNow() {
  final from = settings.text('quietFrom'), to = settings.text('quietTo');
  return from.isNotEmpty && to.isNotEmpty && inWindow(DateTime.now(), from: from, to: to);
}

/// Alerts held during quiet hours go out as one summary once they end.
void flushQuietAlerts() {
  final held = settings.strings('quietHeld');
  if (held.isEmpty || _quietNow() || !_ready) return; // kept until alerts can be shown
  settings.setStrings('quietHeld', const []);
  notify('While it was quiet: ${held.length} alert${held.length == 1 ? '' : 's'}',
      held.length <= 3 ? held.join('\n') : '${held.take(3).join('\n')}\n…and ${held.length - 3} more');
}

void _say(String key, String title, String body, {bool urgent = false, int? replace, int? progress, String? imagePath}) {
  if (alertsMuted(key)) return;
  if (!urgent && _quietNow()) {
    // Kept for the summary (not progress updates, which are out of date by morning).
    if (replace == null) {
      final held = [...settings.strings('quietHeld'), title];
      settings.setStrings('quietHeld', held.sublist(math.max(0, held.length - 20))); // the newest 20
    }
    return;
  }
  // Looking at that printer right now: the page already shows it.
  if (!urgent && _onScreen(key) && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) return;
  notify(title, body, printerKey: key, replace: replace, urgent: urgent, progress: progress, imagePath: imagePath);
}

/// [_say] with a camera picture of the printer, when "Camera picture" is on
/// and one comes within a few seconds; else without.
Future<void> _sayWithPhoto(String key, MoonrakerClient c, String title, String body, {bool urgent = false}) async {
  // At most 3 seconds for the picture: the alert matters more.
  final photo = settings.flag('notifyPhoto', false) && !alertsMuted(key)
      ? await alertPhoto(c, key).timeout(const Duration(seconds: 3), onTimeout: () => null)
      : null;
  _say(key, title, body, urgent: urgent, imagePath: photo);
}

/// 'jpg', 'png' or 'gif' from an image's first bytes; null for anything else.
String? imageExtension(List<int> b) => switch (b) {
      [0xFF, 0xD8, ...] => 'jpg',
      [0x89, 0x50, 0x4E, 0x47, ...] => 'png',
      [0x47, 0x49, 0x46, ...] => 'gif',
      _ => null,
    };

/// A still from the printer's camera saved to a temporary file, or null.
/// Read-only: Moonraker's snapshot URL at home, the bridge's frame from away.
@visibleForTesting
Future<String?> alertPhoto(MoonrakerClient c, String key) async {
  try {
    Uint8List? bytes;
    if (c.viaRelay) {
      bytes = await c.relayFrame().timeout(const Duration(seconds: 8));
    } else {
      final cams = await c.webcamList().timeout(const Duration(seconds: 4));
      final chosen = settings.text('cam.pick.${c.host}');
      final cam = cams.where((w) => w.url == chosen).firstOrNull ?? cams.firstOrNull;
      final url = cam?.snapshotUrl;
      if (url == null) return null;
      final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 5));
      if (r.statusCode == 200 && (r.headers['content-type'] ?? '').startsWith('image/')) bytes = r.bodyBytes;
    }
    if (bytes == null || bytes.isEmpty) return null;
    // Pictures from alerts more than a day old aren't on screen any more.
    for (final old in Directory.systemTemp.listSync().whereType<File>()) {
      if (old.path.contains('printer-hub-alert-') && DateTime.now().difference(old.statSync().modified).inDays >= 1) {
        try {
          old.deleteSync();
        } catch (_) {}
      }
    }
    // The extension tells iOS and macOS what the picture is.
    final ext = imageExtension(bytes);
    if (ext == null) return null;
    final f = File('${Directory.systemTemp.path}/printer-hub-alert-${key.hashCode.abs()}-${DateTime.now().millisecondsSinceEpoch}.$ext');
    await f.writeAsBytes(bytes);
    return f.path;
  } catch (_) {
    return null;
  }
}

/// Muted with "Mute alerts" on the printer page, until a time.
bool alertsMuted(String key) =>
    settings.flag('muteAlways.$key', false) || snoozed(settings.number('mute.$key', 0).toInt());

void _useLocalSpool(String key, double mm) {
  final i = settings.number('localSpool.$key', -1).round();
  final l = settings.jsonList('localSpools');
  if (i < 0 || i >= l.length || mm <= 0) return;
  // Your filament diameter and density, like the rest of the app.
  final r = settings.number('filamentDiameter', 1.75) / 2;
  final used = math.pi * r * r * mm / 1000 * settings.number('filamentDensity', 1.24);
  final left = (((l[i]['grams'] as num?)?.toDouble() ?? 0) - used).clamp(0, 1e9);
  l[i] = {...l[i], 'grams': left.round()};
  settings.setJsonList('localSpools', l);
}

/// Once a day per printer: maintenance that's due and spare parts running low.
Future<void> _dailyReminders(Printer p, MoonrakerClient c) async {
  if (!settings.flag('notifyMaintenance')) return;
  final today = DateTime.now().toIso8601String().substring(0, 10);
  final key = 'reminded.${p.key}';
  if (settings.text(key) == today) return;
  try {
    final hours = (await c.historyTotals()).printTime / 3600;
    final due = dueTasks(settings.jsonList('maint.${p.key}'), hours);
    final low = [
      for (final part in settings.jsonList('parts.${p.key}'))
        if (((part['n'] as num?)?.toInt() ?? 0) <= ((part['low'] as num?)?.toInt() ?? 1)) '${part['name']}',
    ];
    settings.setText(key, today);
    // Through _say: muted printers and quiet hours apply to reminders too.
    if (due.isNotEmpty) _say(p.key, '${p.name}: maintenance due', due.join(', '));
    if (low.isNotEmpty) _say(p.key, '${p.name}: spare parts low', low.join(', '));
    // Spools under the shopping-list limit (Workshop → Filament).
    if (await c.hasSpoolman().catchError((_) => false)) {
      final limit = settings.number('shopLimit', 200);
      final few = [for (final sp in await c.spools()) if ((sp.remaining ?? 1e9) < limit) '${sp.material} ${sp.name}'.trim()];
      if (few.isNotEmpty) _say(p.key, '${p.name}: ${few.length} spool${few.length == 1 ? '' : 's'} running low', few.join(', '));
    }
  } catch (_) {}
}

/// "1h 5m" or "12m": the same way the app writes durations.
String _short(double secs) {
  final d = Duration(seconds: secs.round());
  return d.inHours > 0 ? '${d.inHours}h ${d.inMinutes % 60}m' : '${d.inMinutes}m';
}

void _setBar(String text) {
  if (!Platform.isMacOS || text == _lastBar) return;
  _lastBar = text;
  _statusBar.invokeMethod('setTitle', text).catchError((_) => null);
}
