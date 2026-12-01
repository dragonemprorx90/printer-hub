import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/gcode.dart';
import 'package:printer_hub/settings.dart';
import 'package:printer_hub/tools_calc.dart';
import 'package:printer_hub/tools_calc_page.dart';
import 'package:printer_hub/tools_reference_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Every tools screen at a small phone size with large text: no overflow.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
  });


  Future<void> small(WidgetTester t, Widget page) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.3)), child: page),
    ));
    await t.pumpAndSettle();
  }

  for (final (name, page) in [
    ('catalogue', const CalculatorsView(embedded: false)),
    ('materials', const MaterialsPage()),
    ('troubleshoot', const TroubleshootPage()),
    ('gcode reference', const GcodeRefPage()),
  ]) {
    testWidgets('$name fits a small phone', (t) async {
      final errs = <FlutterErrorDetails>[];
      final old = FlutterError.onError;
      FlutterError.onError = errs.add;
      await small(t, page);
      FlutterError.onError = old;
      expect([
        for (final d in errs)
          '${d.exceptionAsString()} @ ${d.toString().split('\n').where((l) => l.contains('lib/')).take(1).join()}'
      ], isEmpty);
    });
  }

  testWidgets('inspector with a file fits a small phone', (t) async {
    await small(
        t,
        GcodeInspectorPage(
            file: ('a.gcode', utf8.encode('; filament_type = PLA\nG28\nM104 S200\nM83\nG1 Z0.2\nG1 X10 E1\nT1\nG1 Z0.4\nG1 X20 E1\n'))));
    expect(t.takeException(), isNull);
  });

  testWidgets('every calculator page fits a small phone', (t) async {
    for (final c in calculators) {
      await small(t, CalcPage(key: ValueKey(c.id), calc: c));
      final errs = <FlutterErrorDetails>[];
      final old = FlutterError.onError;
      FlutterError.onError = errs.add;
      await small(t, CalcPage(key: ValueKey('${c.id}-again'), calc: c));
      FlutterError.onError = old;
      t.takeException();
      expect([
        for (final d in errs)
          '${d.exceptionAsString()} @ ${d.toString().split('\n').where((l) => l.contains('lib/')).take(1).join()}'
      ], isEmpty, reason: c.id);
    }
  });

  for (final w in [320.0, 900.0]) {
    testWidgets('layer viewer with every button fits ${w.round()} px', (t) async {
      final m = parseGcode('; filament_colour = #FF0000;#00FF00\nM83\nG1 Z0.2\n;TYPE:Outer wall\nT0\nG1 X10 E1\nT1\nG1 X20 E1\nG1 Z0.4\nG1 X30 E1\n');
      t.view.physicalSize = Size(w, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: LayerView(m, 100, 100))));
      await t.pump();
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('calculator with "What if" open fits a small phone', (t) async {
    final errs = <FlutterErrorDetails>[];
    final old = FlutterError.onError;
    FlutterError.onError = errs.add;
    await small(t, CalcPage(calc: calcById('rotation_distance')!));
    await t.scrollUntilVisible(find.text('What if…'), 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('What if…'));
    await t.pumpAndSettle();
    FlutterError.onError = old;
    expect([for (final d in errs) d.exceptionAsString()], isEmpty);
  });
}
