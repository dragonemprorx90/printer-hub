import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/printer_parts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  PrinterStatus status() => PrinterStatus()
    ..applyDelta({
      'temperature_sensor mcu_temp': {'temperature': 41.0},
      'temperature_sensor chamber_temp': {'temperature': 30.0},
      'heater_generic my_box': {'temperature': 45.0, 'target': 50.0},
      'fan_generic exhaust_fan': {'speed': 0.5},
      'fan': {'speed': 1.0},
    });

  test('setup survives a save and load as JSON', () {
    const p = PartsSetup(
      names: {'temperature_sensor mcu_temp': 'Board'},
      hidden: {'fan'},
      chamberHeater: 'heater_generic my_box',
      chamberSensor: '',
      extra: ['temperature_sensor x'],
    );
    final q = PartsSetup.fromJson(p.toJson());
    expect(q.names, p.names);
    expect(q.hidden, p.hidden);
    expect(q.chamberHeater, 'heater_generic my_box');
    expect(q.chamberSensor, ''); // "none" is kept apart from "automatic" (null)
    expect(q.extra, p.extra);
    expect(const PartsSetup().isEmpty, isTrue);
  });

  test('extra temperatures follow your names and removals', () {
    final s = status();
    expect(s.otherTemps.map((t) => t.$1), ['my box', 'mcu temp']); // chamber_temp is the chamber gauge
    s.parts = const PartsSetup(names: {'temperature_sensor mcu_temp': 'Board'}, hidden: {'heater_generic my_box'});
    expect(s.otherTemps.map((t) => t.$1), ['Board']);
  });

  test('your chamber heater and sensor win over the guess, and none hides them', () {
    final s = status();
    expect(s.chamberSensor, 'temperature_sensor chamber_temp');
    expect(s.chamberHeatable, isFalse);
    s.parts = const PartsSetup(chamberHeater: 'heater_generic my_box', chamberSensor: '');
    expect(s.chamberHeatable, isTrue);
    expect(s.chamber, 45); // the heater's own temperature
    expect(s.chamberTarget, 50);
    // The chosen heater leaves the extra list; the old guess (chamber_temp) joins it.
    expect(s.otherTemps.map((t) => t.$1), ['chamber temp', 'mcu temp']);
    s.parts = const PartsSetup(chamberHeater: '', chamberSensor: '');
    expect(s.hasChamber, isFalse);
  });

  test('fans can be renamed and removed', () {
    final s = status()..parts = const PartsSetup(names: {'fan_generic exhaust_fan': 'Back fan'}, hidden: {'fan'});
    expect(s.fans.map((f) => f.label), ['Back fan']);
  });

  testWidgets('the page lists parts, renames and removes them, and saves', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final c = MoonrakerClient(host: '127.0.0.1', port: 1)
      ..objects = ['fan', 'fan_generic exhaust_fan', 'temperature_sensor mcu_temp', 'heater_generic my_box'];
    c.status.applyDelta({
      'temperature_sensor mcu_temp': {'temperature': 41.0},
    });
    await tester.pumpWidget(
      MaterialApp(
        home: PrinterPartsPage(client: c, printerKey: 'p:1'),
      ),
    );
    expect(find.text('mcu temp'), findsOneWidget);
    expect(find.text('Part cooling'), findsOneWidget);
    await tester.tap(find.text('mcu temp'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Board');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Board'), findsOneWidget);
    expect(c.status.parts.names['temperature_sensor mcu_temp'], 'Board');
    // Remove the part cooling fan from the printer page.
    final fanRow = find.ancestor(of: find.text('Part cooling'), matching: find.byType(ListTile));
    // (The Add button floats over the bottom row, so flip the switch directly.)
    tester.widget<Switch>(find.descendant(of: fanRow, matching: find.byType(Switch))).onChanged!(false);
    await tester.pumpAndSettle();
    expect(c.status.parts.hidden, contains('fan'));
    final saved = await PartsSetup.load('p:1');
    expect(saved.names['temperature_sensor mcu_temp'], 'Board');
    expect(saved.hidden, contains('fan'));
  });
}
