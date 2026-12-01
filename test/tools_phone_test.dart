import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:printer_hub/mesh.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/settings.dart';
import 'package:printer_hub/slicer.dart';
import 'package:printer_hub/tools_calc_page.dart';
import 'package:printer_hub/tools_reference_page.dart';
import 'package:printer_hub/tools_shapes.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('slice editor fits a small phone (no overflow in the 3D toolbar)', (t) async {
    SharedPreferences.setMockInitialValues({'slice.autoOrient': false});
    await settings.load();
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = SlicerApi(MockClient((req) async => req.url.path == '/slicer/presets'
        ? http.Response(
            jsonEncode({
              'printers': [
                {'id': 'k2plus', 'name': 'K2', 'tools': 1, 'process': 'p', 'bed': [350, 350, 350],
                 'processes': ['p'], 'filaments': ['Generic PLA']},
              ]
            }),
            200)
        : http.Response('{}', 404)));
    await t.pumpWidget(MaterialApp(
      home: SliceEditor(
          client: MoonrakerClient(host: '127.0.0.1', port: 1), name: 'c.stl', model: toStl(boxSoup(20, 20, 20)), api: api),
    ));
    for (var i = 0; i < 40 && find.byType(MeshView).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    expect(find.byType(MeshView), findsOneWidget);
    expect(t.takeException(), isNull);
    // The last toolbar button can be scrolled to and used.
    final last = find.byTooltip('Section view: cut the model at a height');
    await t.scrollUntilVisible(last, 60, scrollable: find.descendant(of: find.byType(Stack).first, matching: find.byType(Scrollable)).first);
    await t.tap(last);
    await t.pump();
    expect(find.byType(RotatedBox), findsOneWidget);
  });

  testWidgets('a big model draws lighter while the view turns, full again after', (t) async {
    // A finely cut sphere-ish cylinder: about 30 000 triangles.
    final big = cylinderSoup(80, 40, n: 7600);
    expect(big.length ~/ 9, greaterThan(lightTriangles));
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SizedBox(width: 600, height: 500, child: MeshView(mesh: big, bed: const [350, 350, 350], color: Colors.green)))));
    int drawn() => (t.widget<CustomPaint>(find.descendant(of: find.byType(MeshView), matching: find.byType(CustomPaint)).first).painter!
            as MeshPainter)
        .v
        .length ~/
        9;
    expect(drawn(), big.length ~/ 9);
    final g = await t.startGesture(const Offset(20, 20)); // beside the model: turns the view
    await g.moveBy(const Offset(40, 0));
    await t.pump();
    expect(drawn(), lessThanOrEqualTo(lightTriangles));
    await g.up();
    await t.pump();
    expect(drawn(), big.length ~/ 9);
  });

  testWidgets('3D view describes the model to screen readers', (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SizedBox(width: 600, height: 500, child: MeshView(mesh: boxSoup(20, 30, 40), bed: const [350, 350, 350], color: Colors.green)))));
    expect(find.bySemanticsLabel(RegExp(r'3D view: model 20 by 30 by 40 millimetres')), findsOneWidget);
  });

  testWidgets('⌘F finds in the calculator catalogue and in the inspector', (t) async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: CalculatorsView())));
    await t.tap(find.byType(ListView).first); // focus somewhere inside
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.pump();
    final field = t.widget<TextField>(find.byType(TextField).first);
    expect(field.focusNode!.hasFocus, isTrue);
  });

  testWidgets('Ctrl+F jumps to find in the inspector', (t) async {
    await t.pumpWidget(MaterialApp(
        home: GcodeInspectorPage(key: UniqueKey(), file: ('a.gcode', utf8.encode('G28\nM104 S200\nM83\nG1 Z0.2\nG1 X10 E1\nG1 Z0.4\nG1 X20 E1\n')))));
    await t.pumpAndSettle();
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyF);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pumpAndSettle();
    final find2 = t.widget<TextField>(find.widgetWithText(TextField, 'M600, SET_PRESSURE_ADVANCE, ;TYPE:Support…'));
    expect(find2.focusNode!.hasFocus, isTrue);
  });
}
