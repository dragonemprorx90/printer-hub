import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/core_help_page.dart';
import 'package:printer_hub/console_page.dart';
import 'package:printer_hub/core_config_options.dart';
import 'package:printer_hub/core_config_ref.dart';
import 'package:printer_hub/core_errors.dart';
import 'package:printer_hub/core_glossary.dart';
import 'package:printer_hub/core_guides.dart';
import 'package:printer_hub/core_materials.dart';
import 'package:printer_hub/core_tips.dart';
import 'package:printer_hub/core_troubleshoot.dart';
import 'package:printer_hub/core_util.dart' show loadPrinters;
import 'package:printer_hub/settings_page.dart' show rangeError, presetError, parsePresets;
import 'package:printer_hub/core_gcode_ref.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/settings.dart';
import 'package:printer_hub/ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  contentTests();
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
      expect(explainError('SocketException: Operation not permitted')!.title, contains('Local network'));
      expect(explainError('!! SD busy')!.title, contains('print'));
      expect(explainError('HTTP 404 from printer')!.title, 'Not found');
      expect(explainError('Move out of range: 400.000 10.000 5.000')!.title, contains('build volume'),
          reason: 'a 400 in a position is not an HTTP 400');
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
      expect(h.search('m1'), ['M105']);
      h.remove('M105');
      expect(h.items, ['G28']);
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

    test('find matches are highlighted, any case', () {
      const base = TextStyle(), hit = TextStyle(fontWeight: FontWeight.bold);
      final s = highlightSpans('Probe hit, probe done', 'PROBE', base, hit);
      expect([for (final c in s.children!) (c as TextSpan).text], ['Probe', ' hit, ', 'probe', ' done']);
      expect(highlightSpans('x', '', base, hit).text, 'x');
      // Lowercasing İ changes its length; matching must not shift or throw.
      final t = highlightSpans('İİ probe', 'probe', base, hit);
      expect([for (final c in t.children!) (c as TextSpan).text], ['İİ ', 'probe']);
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

void contentTests() {
  testWidgets('Help page: every tab renders at phone width and search narrows it', (t) async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    t.view.physicalSize = const Size(360 * 3, 740 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: HelpPage()));
    await t.pumpAndSettle();
    for (final tab in ['Guides', 'Materials', 'Glossary', 'Errors', 'Config', 'Tips', 'Print problems']) {
      await t.ensureVisible(find.text(tab));
      await t.pumpAndSettle();
      await t.tap(find.text(tab));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: tab);
    }
    await t.enterText(find.byType(TextField), 'warping');
    await t.pumpAndSettle();
    expect(find.textContaining('Corners lift'), findsWidgets);
    // While searching, tabs show their count ("Errors (2)").
    final errorsTab = find.descendant(of: find.byType(Tab), matching: find.textContaining('Errors'));
    await t.ensureVisible(errorsTab);
    await t.tap(errorsTab);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), '!! Must home axis first: 10.000 10.000 5.000');
    await t.pumpAndSettle();
    expect(find.text('Best match: Not homed'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'zzzzqqq');
    await t.pumpAndSettle();
    expect(find.text('Clear search'), findsWidgets);
  });

  group('help content', () {
    test('materials: unique, sane ranges, lookups', () {
      final names = [for (final m in materials) m.name.toUpperCase()];
      expect(names.toSet().length, names.length);
      expect(materials.length, greaterThanOrEqualTo(100));
      for (final m in materials) {
        expect(m.nozzleMin, lessThan(m.nozzleMax), reason: m.name);
        expect(m.bedMin, lessThanOrEqualTo(m.bedMax), reason: m.name);
        expect(m.nozzleMax, lessThanOrEqualTo(420), reason: m.name);
        expect(m.nozzle, inInclusiveRange(m.nozzleMin, m.nozzleMax), reason: m.name);
        expect(m.dryH, greaterThan(0));
        expect(m.note, isNotEmpty);
      }
      expect(materialFor('PETG')!.name, 'PETG');
      expect(materialFor('Generic PETG-CF')!.name, 'PETG-CF');
      expect(materialFor('pla basic')!.name, 'PLA');
      expect(materialFor('PLA+')!.name, 'PLA+');
      expect(materialFor('Hyper PLA-CF')!.name, 'PLA-CF');
      expect(materialFor(''), isNull);
      expect(materialFor('Unobtainium'), isNull);
      expect(searchMaterials('nylon').length, greaterThan(5));
    });

    test('glossary, problems, config sections and tips', () {
      final terms = [for (final t in glossary) t.term.toLowerCase()];
      expect(terms.toSet().length, terms.length);
      expect(glossary.length, greaterThanOrEqualTo(220));
      expect(searchGlossary('pressure').first.term, 'Pressure advance');
      final syms = [for (final p in problems) p.symptom];
      expect(syms.toSet().length, syms.length);
      expect(problems.length, greaterThanOrEqualTo(80));
      for (final p in problems) {
        expect(problemAreas, contains(p.area), reason: p.symptom);
      }
      expect(searchProblems('', area: 'First layer').every((p) => p.area == 'First layer'), isTrue);
      expect(searchProblems('stringing'), isNotEmpty);
      final secs = [for (final c in configSections) c.name];
      expect(secs.toSet().length, secs.length);
      expect(configSections.length, greaterThanOrEqualTo(120));
      expect(sectionFor('[stepper_z1]')!.name, 'stepper_z');
      expect(sectionFor('[gcode_macro PRINT_START]')!.name, 'gcode_macro');
      expect(sectionFor('[extruder1]')!.name, 'extruder');
      expect(sectionFor('# comment'), isNull);
      final opts = [for (final o in configOptions) '${o.section}.${o.option}'];
      expect(opts.toSet().length, opts.length);
      expect(configOptions.length, greaterThanOrEqualTo(150));
      for (final o in configOptions) {
        expect(secs, contains(o.section), reason: o.option);
        expect(o.option, o.option.toLowerCase());
      }
      expect(searchConfigOptions('rotation').length, greaterThanOrEqualTo(2));
      final titles = [for (final h in howTos) h.title];
      expect(titles.toSet().length, titles.length);
      expect(howTos.length, greaterThanOrEqualTo(30));
      for (final h in howTos) {
        expect(h.steps.length, greaterThanOrEqualTo(3), reason: h.title);
      }
      expect(searchHowTos('PID').length, 2);
      expect(tips.toSet().length, tips.length);
      expect(tips.length, greaterThanOrEqualTo(90));
      for (final t in tips) {
        expect(t.length, lessThanOrEqualTo(140), reason: t);
      }
      expect(tipOfTheDay(DateTime(2026, 5, 1, 8)), tipOfTheDay(DateTime(2026, 5, 1, 23)));
      expect(tipOfTheDay(DateTime(2026, 5, 1)), isNot(tipOfTheDay(DateTime(2026, 5, 2))));
    });
  });

  group('settings fields', () {
    test('range and preset validation', () {
      expect(rangeError('1,75', min: 1, max: 3), isNull);
      expect(rangeError('0', min: 1, max: 3), 'At least 1');
      expect(rangeError('1e9', max: 3000), 'At most 3000');
      expect(rangeError('', optional: true), isNull);
      expect(rangeError(''), isNotNull);
      expect(rangeError('Infinity'), 'Not a number');
      expect(presetError('0, 200, 220', 350), isNull);
      expect(presetError('200, 900', 350), contains('outside'));
      expect(presetError('2x0', 350), contains('whole number'));
      expect(presetError(' , ', 350), isNotNull);
      expect(parsePresets('190, ,210'), [190, 210]);
    });

    test('a damaged saved printer is skipped and keys move with the address', () async {
      SharedPreferences.setMockInitialValues({
        'printers': ['{"name":"K2","host":"10.0.0.2","port":7125}', 'not json', '[1,2]'],
        'printerColor.10.0.0.2:7125': 42,
        'cam.turns.10.0.0.2': 1,
        'group.10.0.0.9:7125': 'keep',
      });
      await settings.load();
      expect(loadPrinters().single.name, 'K2');
      await settings.movePrinterSettings('10.0.0.2:7125', '10.0.0.9:7125', oldHost: '10.0.0.2', newHost: '10.0.0.9');
      expect(settings.printerColor('10.0.0.9:7125'), 42);
      expect(settings.printerColor('10.0.0.2:7125'), isNull);
      expect(settings.has('cam.turns.10.0.0.9'), isTrue);
      expect(settings.text('group.10.0.0.9:7125'), 'keep');
    });
  });
}

extension on Matcher {
  Matcher or(Matcher other) => anyOf(this, other);
}
