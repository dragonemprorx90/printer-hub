import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/gcode.dart';

void main() {
  test('regression: G90 after M83 keeps relative extrusion (Klipper)', () {
    // A Z hop block (G91 … G90) used to switch E back to absolute, so every
    // later small relative E looked like a retraction and lines vanished.
    final m = parseGcode([
      'M83',
      'G1 Z0.2',
      'G1 X0 Y0',
      'G1 X10 Y0 E0.5',
      'G91',
      'G1 Z0.4',
      'G90',
      'G1 Z0.2',
      'G1 X10 Y10 E0.5',
      'G1 X0 Y10 E0.5',
    ].join('\n'));
    expect(m.segments, 3);
  });

  test('regression: G91 makes E relative too, and G90 restores M82', () {
    final m = parseGcode('M82\nG1 Z0.2\nG92 E0\nG91\nG1 X5 E1\nG1 X5 E1\nG90\nG1 X20 E3\n');
    // relative: two moves; back to absolute at E=2 → E3 extrudes 1.
    expect(m.segments, 3);
  });

  test('regression: zero-padded and packed commands', () {
    final m = parseGcode('G90\nM83\nG01 Z0.2\nG1X0Y0\nG1X10Y0E0.5\nG01 X10 Y10 E0.5\n');
    expect(m.segments, 2);
    expect(normalizeCommand('g01'), 'G1');
    expect(normalizeCommand('M083'), 'M83');
    expect(normalizeCommand('G29.1'), 'G29.1');
    expect(gcodeParams(' X10Y-2.5 E.4 F3000'), {'X': 10, 'Y': -2.5, 'E': 0.4, 'F': 3000});
  });

  test('regression: arcs are drawn as arcs, not chords', () {
    // Half circle from (10,0) to (-10,0) around the origin, counter-clockwise.
    final m = parseGcode('M83\nG1 Z0.2\nG1 X10 Y0\nG3 X-10 Y0 I-10 J0 E2\n');
    expect(m.segments, greaterThan(10));
    expect(m.maxY, closeTo(10, 0.1)); // goes over the top
    final pts = arcPoints(10, 0, -10, 0, -10, 0, cw: true);
    expect(pts.last, (-10.0, 0.0));
    // Clockwise from (10,0) to (-10,0) passes below.
    expect(pts.map((p) => p.$2).reduce((a, b) => a < b ? a : b), closeTo(-10, 0.1));
    // Full circle when start == end.
    expect(arcPoints(10, 0, 10, 0, -10, 0, cw: false).length, greaterThan(30));
  });

  test('feature types from ;TYPE: comments', () {
    final m = parseGcode([
      'M83', 'G1 Z0.2', 'G1 X0 Y0',
      ';TYPE:Outer wall', 'G1 X10 Y0 E1',
      ';TYPE:Sparse infill', 'G1 X10 Y10 E1',
      ';TYPE:Outer wall', 'G1 X0 Y10 E1',
    ].join('\n'));
    expect(m.typeNames, ['Outer wall', 'Sparse infill']);
    expect(m.types.single.toList(), [0, 1, 0]);
    expect(parseGcode('M83\nG1 Z0.2\nG1 X5 E1\n').types, isEmpty);
    expect(featureColor('Outer wall'), isNot(featureColor('Sparse infill')));
    expect(featureColor('Support interface'), isNot(featureColor('Support')));
  });

  test('layer helpers', () {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X0 Y0\nG1 X3 Y4 E1\nG1 Z0.4\nG1 X0 Y0 E1\nG1 Z0.6\nG1 X3 Y4 E1\n');
    expect(layerLength(m, 0), closeTo(5, 1e-6));
    expect(layerLength(m, 9), 0);
    expect(layerAtZ(m, 0.41), 1);
    expect(parseLayerJump('2', m), 1);
    expect(parseLayerJump('99', m), 2);
    expect(parseLayerJump('0.6 mm', m), 2);
    expect(parseLayerJump('0,4mm', m), 1);
    expect(parseLayerJump('abc', m), isNull);
    expect(parseLayerJump('', m), isNull);
  });

  testWidgets('regression: empty file shows a message instead of crashing', (t) async {
    await t.pumpWidget(MaterialApp(home: Scaffold(body: LayerView(parseGcode('G28\nM104 S200\n'), 200, 200))));
    expect(find.textContaining('No printing moves'), findsOneWidget);
  });

  testWidgets('layer view: keys step layers, model swap resets', (t) async {
    final a = parseGcode('M83\nG1 Z0.2\nG1 X1 E1\nG1 Z0.4\nG1 X2 E1\nG1 Z0.6\nG1 X3 E1\n');
    Widget app(m) => MaterialApp(home: Scaffold(body: SizedBox(width: 800, height: 600, child: LayerView(m, 100, 100))));
    await t.pumpWidget(app(a));
    expect(find.textContaining('Layer 3/3'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(find.textContaining('Layer 2/3'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.home);
    await t.pump();
    expect(find.textContaining('Layer 1/3'), findsOneWidget);
    final b = parseGcode('M83\nG1 Z0.2\nG1 X1 E1\n');
    await t.pumpWidget(app(b));
    expect(find.textContaining('Layer 1/1'), findsOneWidget);
  });

  test('travel moves are kept per layer', () {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X0 Y0\nG1 X10 Y0 E1\nG1 X10 Y10 F9000\nG1 X20 Y10 E1\n');
    expect(m.travels.single.toList(), [10, 0, 10, 10]);
    expect(m.segments, 2);
  });

  test('bed point and measuring', () {
    // A 200×100 view of a 200×100 bed: scale 1, no offset; Y flips.
    expect(bedPoint(const Offset(50, 100), const Size(200, 100), 200, 100), (50.0, 0.0));
    expect(bedPoint(const Offset(0, 0), const Size(200, 100), 200, 100), (0.0, 100.0));
    expect(measureText((0, 0), (3, 4)), '5.0 mm (ΔX 3.0, ΔY 4.0)');
  });

  testWidgets('layer view: measure two points, side view, travel toggle', (t) async {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X0 Y0\nG1 X100 Y0 E1\nG1 Z0.4\nG1 X0 Y0 E1\n');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 900, height: 700, child: LayerView(m, 100, 100)))));
    await t.tap(find.byTooltip('Measure: tap two points'));
    await t.pump();
    expect(find.text('Tap the first point'), findsOneWidget);
    final area = t.getRect(find.byType(RepaintBoundary).last);
    await t.tapAt(area.center);
    await t.pump();
    expect(find.text('Tap the second point'), findsOneWidget);
    await t.tapAt(area.center + const Offset(50, 0));
    await t.pump();
    expect(find.textContaining(' mm (ΔX '), findsOneWidget);
    await t.tap(find.byTooltip('Look from the side'));
    await t.pump();
    expect(find.byTooltip('Look from above'), findsOneWidget);
    await t.tap(find.byTooltip('Show travel moves and retractions'));
    await t.pump();
    expect(t.takeException(), isNull);
  });

  testWidgets('layer view opens at a chosen layer', (t) async {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X1 E1\nG1 Z0.4\nG1 X2 E1\nG1 Z0.6\nG1 X3 E1\n');
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SizedBox(width: 900, height: 700, child: LayerView(m, 100, 100, initialLayer: 1)))));
    expect(find.textContaining('Layer 2/3'), findsOneWidget);
  });

  test('layer breakdown by feature, travel last', () {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X0 Y0\n;TYPE:Outer wall\nG1 X10 Y0 E1\n;TYPE:Sparse infill\nG1 X10 Y30 E1\nG1 X0 Y30 F9000\n');
    expect(layerBreakdown(m, 0), [('Sparse infill', 30.0), ('Outer wall', 10.0), ('Travel', 10.0)]);
    expect(layerBreakdown(m, 5), isEmpty);
  });

  test('speeds per segment and the speed range', () {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X0 Y0 F600\nG1 X10 E1 F3000\nG1 X20 E1 F12000\n');
    expect(m.speeds.single.toList(), [50, 200]);
    expect(m.speedRange, (50.0, 200.0));
    expect(parseGcode('G28').speedRange, (0.0, 0.0));
    expect(speedColor(0), isNot(speedColor(1)));
  });

  testWidgets('layer view colours by speed with a legend', (t) async {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X0 Y0\nG1 X10 E1 F3000\nG1 X20 E1 F12000\n');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 900, height: 700, child: LayerView(m, 100, 100)))));
    await t.tap(find.byTooltip('Colour by speed'));
    await t.pump();
    expect(find.text('50 mm/s '), findsOneWidget);
    expect(find.text(' 200 mm/s'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('play speed can be changed', (t) async {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X1 E1\nG1 Z0.4\nG1 X2 E1\n');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 900, height: 700, child: LayerView(m, 100, 100)))));
    expect(find.text('1×'), findsOneWidget);
    await t.tap(find.byTooltip('Play speed'));
    await t.pumpAndSettle();
    await t.tap(find.text('Fast'));
    await t.pumpAndSettle();
    expect(find.text('3×'), findsOneWidget);
  });

  test('retractions per layer and rough seconds per layer', () {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X0 Y0\nG1 X100 E1 F6000\nG1 E-0.8\nG1 X0 Y10 F9000\nG1 E0.8\nG1 Z0.4\nG1 X50 E1 F3000\n');
    expect(m.retracts.first.toList(), [100, 0]);
    expect(m.retracts.last, isEmpty);
    expect(m.layerSeconds[0], closeTo(1, 1e-6)); // 100 mm at 100 mm/s
    expect(m.layerSeconds[1], closeTo(1, 1e-6)); // 50 mm at 50 mm/s
  });

  testWidgets('layer info shows retractions and the time reached', (t) async {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X0 Y0\nG1 X100 E1 F600\nG1 E-0.8\nG1 Z0.4\nG1 X50 E1 F3000\n');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 900, height: 700, child: LayerView(m, 100, 100)))));
    expect(find.textContaining('reached after about 10s'), findsOneWidget); // layer 2 starts after 100 mm at 10 mm/s
    await t.sendKeyEvent(LogicalKeyboardKey.home);
    await t.pump();
    expect(find.textContaining('1 retractions'), findsOneWidget);
  });

  test('layer groups by feature and speed are built once and kept', () {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X0 Y0\n;TYPE:Outer wall\nG1 X10 E1 F600\n;TYPE:Sparse infill\nG1 X20 E1 F6000\n;TYPE:Outer wall\nG1 X30 E1\n');
    final f = layerGroups(m, 0, bySpeed: false);
    expect(f[0]!.toList(), [0, 0, 10, 0, 20, 0, 30, 0]); // outer wall: two segments
    expect(f[1]!.toList(), [10, 0, 20, 0]);
    expect(identical(layerGroups(m, 0, bySpeed: false), f), isTrue);
    final sp = layerGroups(m, 0, bySpeed: true);
    expect(sp[0]!.length, 4); // the slow segment
    expect(sp[7]!.length, 8); // the two fast ones
  });

  test('tools per segment and filament colours from the header', () {
    final m = parseGcode('; filament_colour = #FF0000;#00FF00\nM83\nG1 Z0.2\nT0\nG1 X10 E1\nT1\nG1 X20 E1\n');
    expect(m.tools.single.toList(), [0, 1]);
    expect(m.toolColors, [0xFFFF0000, 0xFF00FF00]);
    expect(toolColor(m, 1), const Color(0xFF00FF00));
    expect(layerGroups(m, 0, bySpeed: false, byTool: true).keys.toSet(), {0, 1});
    expect(parseGcode('M83\nG1 Z0.2\nT0\nG1 X10 E1\n').tools, isEmpty); // one tool: nothing kept
    expect(parseToolColors('#12345;oops,#ABCDEF'), [0xFFABCDEF]);
  });

  testWidgets('layer view offers colour by tool for multi-tool files', (t) async {
    final m = parseGcode('M83\nG1 Z0.2\nT0\nG1 X10 E1\nT1\nG1 X20 E1\n');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 900, height: 700, child: LayerView(m, 100, 100)))));
    await t.tap(find.byTooltip('Colour by tool (filament)'));
    await t.pump();
    expect(find.byTooltip('Stop colouring by tool'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('screen readers hear what the layer shows', (t) async {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X0 Y0\n;TYPE:Outer wall\nG1 X1000 E1\n');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 900, height: 700, child: LayerView(m, 100, 100)))));
    expect(find.bySemanticsLabel('Layer 1 of 1 at 0.20 millimetres: 1.0 metres of lines, Outer wall'), findsOneWidget);
  });

  testWidgets('number keys jump through the layers', (t) async {
    final g = StringBuffer('M83\n');
    for (var i = 1; i <= 11; i++) {
      g.writeln('G1 Z${(i * 0.2).toStringAsFixed(1)}');
      g.writeln('G1 X${i * 5} E1');
    }
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 1200, height: 700, child: LayerView(parseGcode(g.toString()), 100, 100)))));
    await t.sendKeyEvent(LogicalKeyboardKey.digit5);
    await t.pump();
    expect(find.textContaining('Layer 6/11'), findsOneWidget); // 50% of 10 steps
  });

  testWidgets('the keyboard shortcuts sheet lists the layer viewer keys', (t) async {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X1 E1\n');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 1200, height: 900, child: LayerView(m, 100, 100)))));
    await t.tap(find.byTooltip('More')); // in the toolbar's ⋯ menu
    await t.pumpAndSettle();
    await t.tap(find.text('Keyboard shortcuts'));
    await t.pumpAndSettle();
    // The app's shared sheet, with the tools' keys after the app's own.
    await t.scrollUntilVisible(find.text('Jump to 10–90% of the height'), 300,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
    expect(find.text('Jump to 10–90% of the height'), findsOneWidget);
  });

  testWidgets('layer numbers open from the toolbar menu', (t) async {
    final m = parseGcode('M83\nG1 Z0.2\n;TYPE:Outer wall\nG1 X0 Y0\nG1 X10 E1\n');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 1200, height: 900, child: LayerView(m, 100, 100)))));
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('This layer in numbers'));
    await t.pumpAndSettle();
    expect(find.text('Outer wall'), findsWidgets);
    expect(t.takeException(), isNull);
  });

  testWidgets('regression: go to layer types, jumps and closes without errors', (t) async {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X1 E1\nG1 Z0.4\nG1 X2 E1\nG1 Z0.6\nG1 X3 E1\n');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 900, height: 700, child: LayerView(m, 100, 100)))));
    await t.tap(find.byTooltip('Go to a layer or height'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, '2');
    await t.tap(find.text('Go'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.textContaining('Layer 2/3'), findsOneWidget);
  });

  testWidgets('colour changes: found per layer, T jumps to the next one', (t) async {
    // Layers 1–2 in T0, layer 3 in T1, layer 4 in T1, layer 5 back to T0.
    final g = StringBuffer('M83\n');
    for (final (i, tool) in [0, 0, 1, 1, 0].indexed) {
      g.writeln('G1 Z${((i + 1) * 0.2).toStringAsFixed(1)}\nT$tool\nG1 X${i + 1} E1');
    }
    final m = parseGcode(g.toString());
    expect(toolChangeLayers(m), [2, 4]);
    expect(toolChangeLayers(parseGcode('M83\nG1 Z0.2\nG1 X1 E1\n')), isEmpty);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 1200, height: 700, child: LayerView(m, 100, 100)))));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.home);
    await t.sendKeyEvent(LogicalKeyboardKey.keyT);
    await t.pump();
    expect(find.textContaining('Layer 3/5'), findsOneWidget);
    await t.tap(find.byTooltip('Next colour change (T, ⇧T for the one before)'));
    await t.pump();
    expect(find.textContaining('Layer 5/5'), findsOneWidget);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyT);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(find.textContaining('Layer 3/5'), findsOneWidget);
  });

  testWidgets('letter keys toggle the layer view options', (t) async {
    final m = parseGcode('M83\nG1 Z0.2\n;TYPE:Outer wall\nG1 X0 Y0\nG1 X10 E1 F3000\nG1 Z0.4\nG1 X0 E1\n');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: SizedBox(width: 1200, height: 700, child: LayerView(m, 100, 100)))));
    await t.pump();
    for (final k in [LogicalKeyboardKey.keyS, LogicalKeyboardKey.keyR, LogicalKeyboardKey.keyM, LogicalKeyboardKey.keyV, LogicalKeyboardKey.keyL]) {
      await t.sendKeyEvent(k);
    }
    await t.pump();
    expect(find.byTooltip('Stop colouring by speed'), findsOneWidget);
    expect(find.byTooltip('Hide travel moves and retractions'), findsOneWidget);
    expect(find.byTooltip('Stop measuring'), findsOneWidget);
    expect(find.byTooltip('Look from above'), findsOneWidget);
    expect(find.byTooltip('Show only the layer below'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.keyF); // feature colours were on
    await t.pump();
    expect(find.byTooltip('Colour by feature (walls, infill…)'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('shift + scroll steps layers, plain scroll does not', (t) async {
    final m = parseGcode('M83\nG1 Z0.2\nG1 X1 E1\nG1 Z0.4\nG1 X2 E1\nG1 Z0.6\nG1 X3 E1\n');
    await t.pumpWidget(MaterialApp(
        home: Scaffold(body: SizedBox(width: 1200, height: 700, child: LayerView(m, 100, 100, initialLayer: 0)))));
    await t.pump();
    final at = t.getCenter(find.byType(InteractiveViewer));
    Future<void> scroll(double dy) async {
      t.binding.handlePointerEvent(PointerScrollEvent(position: at, scrollDelta: Offset(0, dy)));
      await t.pump();
    }
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await scroll(-20);
    await scroll(-20);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.textContaining('Layer 3/3'), findsOneWidget);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await scroll(20);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(find.textContaining('Layer 2/3'), findsOneWidget);
    await scroll(20); // no shift: zoom, layer stays
    expect(find.textContaining('Layer 2/3'), findsOneWidget);
  });
}
