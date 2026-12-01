import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App-wide preferences, persisted in shared_preferences.
/// ponytail: typed accessors over string keys; a schema class per section
/// isn't worth it for a dozen values.
class AppSettings extends ChangeNotifier {
  late SharedPreferences _p;

  Future<void> load() async => _p = await SharedPreferences.getInstance();

  /// Sign-ins to model sites: kept on this device, never in a backup file.
  static const secretKeys = {'models.creality.token', 'models.creality.uid', 'models.thingiverse'};

  /// Kept per device, not carried in a backup: when this device last saw a
  /// printer, which alerts it already sent, which tab it last showed.
  static const deviceOnlyPrefixes = ['lastSeen.', 'lastWas.', 'reminded.', 'failSeen.', 'lastTab.'];
  static bool _deviceOnly(String k) =>
      const {'lastBackup', 'quietHeld', 'orcaProxyPorts'}.contains(k) || deviceOnlyPrefixes.any(k.startsWith);

  /// Everything except [secretKeys] and device-only state, for a backup file.
  Map<String, Object?> exportAll() => {
        for (final k in _p.getKeys())
          if (!secretKeys.contains(k) && !_deviceOnly(k)) k: _p.get(k),
      };

  /// Restores a backup made by [exportAll]; unknown value types are skipped.
  /// [replace]: clear the current settings first (sign-ins and this
  /// device's own state stay), so the result is exactly the backup.
  Future<void> importAll(Map<String, dynamic> m, {bool replace = false}) async {
    if (replace) {
      for (final k in _p.getKeys().toList()) {
        if (!secretKeys.contains(k) && !_deviceOnly(k)) await _p.remove(k);
      }
    }
    for (final e in m.entries) {
      if (_deviceOnly(e.key) || secretKeys.contains(e.key)) continue; // an older backup may carry them
      final v = e.value;
      if (v is bool) await _p.setBool(e.key, v);
      if (v is int) await _p.setInt(e.key, v);
      if (v is double) await _p.setDouble(e.key, v);
      if (v is String) await _p.setString(e.key, v);
      if (v is List) await _p.setStringList(e.key, [for (final x in v) '$x']);
    }
    notifyListeners();
  }

  static const lookKeys = [
    'theme', 'accent', 'highContrast', 'fahrenheit', 'twelveHour', 'textScale', 'splitView', 'openTab', 'reduceMotion',
    'wallSort', 'wallBusyOnly', 'wallCols', 'hideOffline', 'listSort', 'filesGrid', 'wallCycle', 'bigButtons', 'boldText', 'filamentGramsUnit', 'compactCards',
    'awakePrinting', 'hideTips', 'tempTenths',
  ];

  /// Puts the look and layout back to how a new install starts. Printers,
  /// rules, notes and logs stay.
  Future<void> resetLook() async {
    for (final k in lookKeys) {
      await _p.remove(k);
    }
    notifyListeners();
  }

  static const notifyKeys = [
    'notifyDone', 'notifyError', 'notifyPause', 'notifyFailure', 'notifyFirstLayer', 'notifyAlmost', 'notifyHumidity',
    'notifyMaintenance', 'notifyDrift', 'notifyStart', 'notifyBedCool', 'notifySilent', 'clearOnOpen', 'notifyQuarters',
    'feedback', 'quietFrom', 'quietTo', 'humidityLimit', 'notifyDry', 'bedCool', 'notifyPhoto',
  ];

  /// Alerts back to how a new install starts (which ones, quiet hours,
  /// humidity limit). Per-printer mutes stay.
  Future<void> resetNotifications() async {
    for (final k in notifyKeys) {
      await _p.remove(k);
    }
    notifyListeners();
  }

  /// Per-printer colour (ARGB) to tell printers apart.
  int? printerColor(String key) => _p.getInt('printerColor.$key');
  void setPrinterColor(String key, int c) => _write(() => _p.setInt('printerColor.$key', c));

  static const _presetDefaults = {
    'nozzle': [0, 190, 210, 230, 250, 270],
    'bed': [0, 55, 60, 70, 80, 100],
    'chamber': [0, 35, 45, 55, 60],
  };

  /// 'dark', 'light' or 'system'.
  String get theme => const {'dark', 'light', 'system'}.contains(text('theme')) ? text('theme') : 'dark';
  set theme(String v) => _write(() => _p.setString('theme', v));

  String get accent => text('accent', 'Mint');
  set accent(String v) => _write(() => _p.setString('accent', v));

  List<int> presets(String heater) {
    final s = _p.getStringList('presets.$heater');
    if (s == null) return _presetDefaults[heater] ?? const [0];
    // Hand-edited or restored lists: drop junk, negatives and repeats.
    final out = <int>[];
    for (final v in s) {
      final n = int.tryParse(v.trim());
      if (n != null && n >= 0 && n <= presetMax(heater) && !out.contains(n)) out.add(n);
    }
    return out.isEmpty ? (_presetDefaults[heater] ?? const [0]) : out;
  }

  /// Highest temperature a preset may hold for [heater].
  static int presetMax(String heater) => switch (heater) { 'bed' => 150, 'chamber' => 80, _ => 350 };

  void setPresets(String heater, List<int> values) => _write(() =>
      _p.setStringList('presets.$heater', [for (final v in values) '$v']));

  /// A stored number. Whole numbers from a backup file are stored as ints,
  /// so read any num (getDouble would throw on them).
  double number(String key, double fallback) {
    final v = _p.get(key);
    return v is num && v.isFinite ? v.toDouble() : fallback;
  }

  /// A printer's address changed: settings stored under its old key
  /// (`something.host:port`) and camera settings under its old host
  /// (`cam.something.host`) move to the new ones. Values already set for
  /// the new key are kept.
  Future<void> movePrinterSettings(String oldKey, String newKey, {required String oldHost, required String newHost}) async {
    for (final k in _p.getKeys().toList()) {
      String? to;
      if (k.endsWith('.$oldKey')) to = '${k.substring(0, k.length - oldKey.length)}$newKey';
      if (to == null && oldHost != newHost && k.startsWith('cam.') && k.endsWith('.$oldHost')) {
        to = '${k.substring(0, k.length - oldHost.length)}$newHost';
      }
      if (to == null || _p.containsKey(to)) continue;
      final v = _p.get(k);
      if (v is bool) await _p.setBool(to, v);
      if (v is int) await _p.setInt(to, v);
      if (v is double) await _p.setDouble(to, v);
      if (v is String) await _p.setString(to, v);
      if (v is List) await _p.setStringList(to, [for (final x in v) '$x']);
      await _p.remove(k);
    }
    notifyListeners();
  }

  /// Stored keys that start with [prefix].
  List<String> keysWithPrefix(String prefix) => [for (final k in _p.getKeys()) if (k.startsWith(prefix)) k];

  /// Forgets a stored value, so its default applies again.
  void remove(String key) => _write(() => _p.remove(key));
  bool has(String key) => _p.containsKey(key);

  /// Filament price per kg for a material (Settings → Cost estimate), or the general one.
  double pricePerKg(String? material) {
    final m = (material ?? '').toUpperCase();
    for (final k in const ['PETG', 'PLA', 'ABS', 'ASA', 'TPU', 'PA', 'PC']) {
      if (m.contains(k) && _p.get('price.$k') is num) return number('price.$k', 20);
    }
    return number('filamentPrice', 20);
  }
  void setNumber(String key, double v) => _write(() => _p.setDouble(key, v));

  bool flag(String key, [bool fallback = true]) {
    final v = _p.get(key);
    return v is bool ? v : fallback;
  }
  void setFlag(String key, bool v) => _write(() => _p.setBool(key, v));

  String text(String key, [String fallback = '']) {
    final v = _p.get(key);
    return v is String ? v : fallback;
  }
  void setText(String key, String v) => _write(() => _p.setString(key, v));

  List<String> strings(String key) {
    try {
      return _p.getStringList(key) ?? const [];
    } catch (_) {
      return const []; // stored as another type by an old backup
    }
  }
  void setStrings(String key, List<String> v) =>
      _write(() => _p.setStringList(key, v));

  Set<String> favourites(String scope) => strings('fav.$scope').toSet();
  bool isFavourite(String scope, String name) =>
      favourites(scope).contains(name);
  void toggleFavourite(String scope, String name) {
    final f = favourites(scope);
    if (!f.remove(name)) f.add(name);
    setStrings('fav.$scope', f.toList());
  }

  /// A stored JSON list of objects; a corrupt value reads as empty (and
  /// entries that aren't objects are skipped) instead of breaking a page.
  List<Map<String, dynamic>> jsonList(String key) {
    try {
      final v = jsonDecode(text(key, '[]'));
      if (v is! List) return [];
      return [for (final e in v) if (e is Map) Map<String, dynamic>.from(e)];
    } catch (_) {
      return [];
    }
  }
  void setJsonList(String key, List<Map<String, dynamic>> v) =>
      _write(() => _p.setString(key, jsonEncode(v)));

  void _write(Future<bool> Function() write) {
    write();
    notifyListeners();
  }
}

final settings = AppSettings();
