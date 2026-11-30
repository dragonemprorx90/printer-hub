import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/console_page.dart';
import 'package:printer_hub/core_errors.dart';
import 'package:printer_hub/core_gcode_ref.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/settings.dart';
import 'package:printer_hub/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('command reference', () {
    test('entries are unique, filled in and not also Marlin-only', () {
      final cmds = [for (final r in gcodeRef) r.cmd];
      expect(cmds.toSet().length, cmds.length);
      for (final r in gcodeRef) {
        expect(r.summary, isNotEmpty, reason: r.cmd);
        expect(r.usage.toUpperCase(), startsWith(r.cmd.split('_ADAPTIVE').first), reason: r.cmd);
        expect(marlinOnly.containsKey(r.cmd), isFalse, reason: r.cmd);
      }
      expect(gcodeRef.length, greaterThanOrEqualTo(200));
      expect(marlinOnly.length, greaterThanOrEqualTo(170));
    });

    test('command word handles case, glued arguments and junk', () {
      expect(commandWord('g1 x10'), 'G1');
      expect(commandWord('G1X10Y5'), 'G1');
      expect(commandWord('  set_fan_speed FAN=x SPEED=1'), 'SET_FAN_SPEED');
      expect(commandWord('G38.2 Z-5'), 'G38.2');
      expect(commandWord(''), '');
      expect(commandWord('; comment'), '');
    });

    test('lookups and Marlin hints', () {
      expect(lookupGcode('g28 x')!.risk, Risk.moves);
      expect(lookupGcode('M104 S200')!.risk, Risk.heats);
      expect(lookupGcode('M105')!.risk, Risk.none);
      expect(lookupGcode('NOPE'), isNull);
      expect(marlinHint('M500'), contains('SAVE_CONFIG'));
      expect(marlinHint('m851 z-1'), contains('PROBE_CALIBRATE'));
      expect(marlinHint('G28'), isNull);
    });

    test('search puts commands starting with the query first, keeping order', () {
      final r = searchGcode('mesh');
      expect(r.first.cmd, startsWith('MESH').or(startsWith('BED_MESH')));
      final g = searchGcode('g1');
      expect(g.first.cmd, 'G1');
      expect(searchGcode('').length, gcodeRef.length);
      expect(searchGcode('zzzzzz'), isEmpty);
    });
  });

  group('error explainer', () {
    test('patterns compile and are unique', () {
      final pats = [for (final h in errorHints) h.pattern];
      expect(pats.toSet().length, pats.length);
      for (final p in pats) {
        expect(() => RegExp(p), returnsNormally, reason: p);
      }
      expect(errorHints.length, greaterThanOrEqualTo(80));
    });

    test('real Klipper messages get the right explanation', () {
      expect(explainError('!! Must home axis first: 10.000 10.000 5.000 [0.000]')!.title, 'Not homed');
      expect(explainError('!! Move out of range: 300.000 10.000 5.000 [0.000]')!.title, contains('build volume'));
      expect(explainError('Extrude below minimum temp')!.title, contains('cold'));
      expect(explainError('Heater extruder not heating at expected rate')!.title, contains('Heater'));
      expect(explainError("MCU 'mcu' shutdown: ADC out of range")!.title, contains('out of range'));
      expect(explainError('No trigger on probe after full movement')!.title, 'Probe never triggered');
      expect(explainError('No trigger on x after full movement')!.title, 'Endstop never triggered');
      expect(explainError('Unknown command:"M500"')!.title, 'Unknown command');
      expect(explainError("Can't home while a print is running or paused")!.title, 'Locked during a print');
      expect(explainError('Connection refused')!.title, 'Connection refused');
      expect(explainError('Request timed out'), isNotNull);
      expect(explainError('all good'), isNull);
      expect(explainError(''), isNull);
    });
  });

  group('console', () {
    test('down arrow keeps a draft and never wipes what is typed', () {
      final h = CommandHistory(['G28', 'M105']);
      expect(h.forward(), isNull, reason: 'not walking the history yet');
      expect(h.back('SET_VEL'), 'M105');
      expect(h.back(), 'G28');
      expect(h.forward(), 'M105');
      expect(h.forward(), 'SET_VEL', reason: 'the draft comes back');
      expect(h.forward(), isNull);
      h.clear();
      expect(h.back(), isNull);
    });

    test('suggestions: own commands first, no repeats, none after a space', () {
      final s = suggestCommands('bed_m', ['BED_MESH_CALIBRATE', 'BED_MESH_MY']);
      expect(s.first, 'BED_MESH_CALIBRATE');
      expect(s.where((x) => x == 'BED_MESH_CALIBRATE').length, 1);
      expect(s, contains('BED_MESH_MY'));
      expect(suggestCommands('G1 X', []), isEmpty);
      expect(suggestCommands('', []), isEmpty);
      expect(suggestCommands('M10', []).length, lessThanOrEqualTo(8));
    });

    test('filters: cleared, errors only, temps, find', () {
      final t0 = DateTime(2026, 1, 1, 10);
      final all = [
        ConsoleLine('old', ConsoleKind.response, t0),
        ConsoleLine('ok T:210.0 /210.0 B:60.0 /60.0', ConsoleKind.response, t0.add(const Duration(minutes: 2))),
        ConsoleLine('!! Move out of range', ConsoleKind.error, t0.add(const Duration(minutes: 3))),
        ConsoleLine('Probe Hit', ConsoleKind.response, t0.add(const Duration(minutes: 4))),
      ];
      expect(filterConsole(all).length, 4);
      expect(filterConsole(all, clearedAt: t0.add(const Duration(minutes: 1))).length, 3);
      expect(filterConsole(all, errorsOnly: true).single.text, contains('range'));
      expect(filterConsole(all, hideTemps: true).length, 3);
      expect(filterConsole(all, find: ' PROBE ').single.text, 'Probe Hit');
    });
  });

  group('shared formatting and prompts', () {
    test('sizes, durations and times', () {
      expect(fmtBytes(-1), '—');
      expect(fmtBytes(512), '512 B');
      expect(fmtBytes(3 * 1024 * 1024 * 1024), '3.00 GB');
      expect(fmtDuration(double.infinity), '—');
      expect(fmtDuration(3 * 86400 + 7200), '3d 2h');
      expect(fmtDuration(26 * 3600), '26h 0m');
      expect(fmtAgo(DateTime.now().add(const Duration(hours: 2))), startsWith('in '));
      final far = DateTime.now().subtract(const Duration(days: 9));
      expect(fmtTime(far), startsWith(fmtDate(far)));
    });

    test('number prompt validation', () {
      expect(numberError(''), isNotNull);
      expect(numberError('abc'), 'Not a number');
      expect(numberError('-5'), 'At least 0');
      expect(numberError('400', max: 350), 'At most 350');
      expect(numberError('2,5', max: 10), isNull);
      expect(numberError(' 210 ', max: 350), isNull);
    });
  });

  group('settings survive bad stored data', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({
        'humidityLimit': 45, // a whole number from a backup file
        'bad': 'not json',
        'mixed': '[{"a":1}, 3, "x"]',
        'presets.bed': ['60', '-5', 'junk', '60', '999', '70'],
        'theme': 'purple',
      });
      await settings.load();
    });

    test('ints read as numbers, junk JSON reads empty, presets cleaned', () {
      expect(settings.number('humidityLimit', 50), 45);
      expect(settings.jsonList('bad'), isEmpty);
      expect(settings.jsonList('mixed'), [
        {'a': 1}
      ]);
      expect(settings.presets('bed'), [60, 70]);
      expect(settings.theme, 'dark');
      expect(settings.flag('theme', false), isFalse, reason: 'a string read as a flag falls back');
      expect(settings.strings('humidityLimit'), isEmpty);
      settings.remove('humidityLimit');
      expect(settings.has('humidityLimit'), isFalse);
    });
  });
}

extension on Matcher {
  Matcher or(Matcher other) => anyOf(this, other);
}
