import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/mesh.dart';
import 'package:printer_hub/tools_materials.dart';
import 'package:printer_hub/tools_mesh.dart';
import 'package:printer_hub/tools_shapes.dart';

/// An s-sized cube, outward normals (counter-clockwise from outside).
Mesh cube(double s, {bool flip = false, int drop = 0}) {
  final p = [
    [0, 0, 0], [s, 0, 0], [s, s, 0], [0, s, 0],
    [0, 0, s], [s, 0, s], [s, s, s], [0, s, s],
  ];
  const f = [
    [0, 2, 1], [0, 3, 2], // bottom (facing down)
    [4, 5, 6], [4, 6, 7], // top
    [0, 1, 5], [0, 5, 4], // front
    [1, 2, 6], [1, 6, 5], // right
    [2, 3, 7], [2, 7, 6], // back
    [3, 0, 4], [3, 4, 7], // left
  ];
  final out = <double>[];
  for (final t in f.skip(drop)) {
    for (final i in flip ? t.reversed : t) {
      out.addAll(p[i].map((x) => x.toDouble()));
    }
  }
  return Mesh(Float32List.fromList(out));
}

void main() {
  test('a closed cube', () {
    final s = meshStats(cube(10));
    expect(s.triangles, 12);
    expect(s.volume, closeTo(1000, 1e-6));
    expect(s.area, closeTo(600, 1e-6));
    expect(s.watertight, isTrue);
    expect(s.insideOut, isFalse);
    expect(s.size, [10, 10, 10]);
    expect(s.overhangArea, 0); // the bottom sits on the plate
    expect(s.solidGrams(findMaterial('PLA')!), closeTo(1.24, 1e-6));
    expect(meshAdvice(s), isEmpty);
  });

  test('problems are found', () {
    expect(meshStats(cube(10, flip: true)).insideOut, isTrue);
    final open = meshStats(cube(10, drop: 1));
    expect(open.openEdges, 3);
    expect(meshAdvice(open).join(), contains('open edges'));
    expect(meshAdvice(meshStats(cube(1))).join(), contains('metres or inches'));
    expect(meshAdvice(meshStats(cube(400)), bed: const [350, 350, 350]).join(), contains('Bigger than the printer'));
    final degenerate = Mesh(Float32List.fromList([...cube(10).v, 0, 0, 0, 1, 1, 1, 2, 2, 2]));
    expect(meshStats(degenerate).degenerate, 1);
    expect(meshStats(Mesh(Float32List(0))).triangles, 0);
  });

  test('print weight estimate sits between shell and solid', () {
    final s = meshStats(cube(40));
    final pla = findMaterial('PLA')!;
    expect(s.printGrams(pla), lessThan(s.solidGrams(pla)));
    expect(s.printGrams(pla, infill: 1), closeTo(s.solidGrams(pla), 1e-6));
  });

  testWidgets('model check sheet opens and lists findings', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showModelCheck(context, 'cube.stl', cube(10, drop: 1)),
          child: const Text('go'),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Model check'), findsOneWidget);
    expect(find.textContaining('open edges'), findsOneWidget);
    expect(find.text('No'), findsOneWidget); // not watertight
    expect(find.text('Overhangs past 45°'), findsOneWidget);
    expect(find.text('Rough print time'), findsOneWidget);
    expect(find.text('Solid PLA'), findsOneWidget);
    await t.ensureVisible(find.widgetWithText(ChoiceChip, 'PETG'));
    await t.pump();
    await t.tap(find.widgetWithText(ChoiceChip, 'PETG'));
    await t.pump();
    expect(find.text('Solid PETG'), findsOneWidget);
    expect(find.textContaining('g PETG'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNWidgets(7)); // every listed material exists
  });

  test('a very heavy mesh gets a note', () {
    const s = MeshStats(600000, 0, 0, 0, [0, 0, 0], [10, 10, 10], 1000, 600, 0);
    expect(meshAdvice(s).join(), contains('600k triangles'));
    expect(meshAdvice(meshStats(cube(10))).join(), isNot(contains('triangles:')));
  });

  test('regression: an overhang that starts at the plate still counts', () {
    // A wedge whose sloped underside runs from the plate up and out.
    final v = Float32List.fromList([
      0, 0, 0, 10, 0, 0, 10, 30, 20, // one steep downward-facing triangle from z 0 to z 20
    ]);
    // Facing down? The winding above faces up-ish; flip it so the normal points down.
    final down = Float32List.fromList([v[0], v[1], v[2], v[6], v[7], v[8], v[3], v[4], v[5]]);
    expect(meshStats(Mesh(down)).overhangArea, greaterThan(0));
  });

  testWidgets('model check offers supports when the model needs them', (t) async {
    final bridge = Mesh(bridgeTestSoup(60));
    expect(needsSupports(meshStats(bridge)), isTrue);
    var turnedOn = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: Builder(
        builder: (context) => Column(children: [
          TextButton(
            onPressed: () => showModelCheck(context, 'bridge.stl', bridge, onSupports: () => turnedOn++),
            child: const Text('bridge'),
          ),
          TextButton(
            onPressed: () => showModelCheck(context, 'cube.stl', cube(20), onSupports: () => turnedOn++),
            child: const Text('cube'),
          ),
        ]),
      )),
    ));
    await t.tap(find.text('cube'));
    await t.pumpAndSettle();
    expect(find.text('Turn on tree supports'), findsNothing);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    await t.tap(find.text('bridge'));
    await t.pumpAndSettle();
    await t.tap(find.text('Turn on tree supports'));
    await t.pumpAndSettle();
    expect(turnedOn, 1);
    expect(find.text('Model check'), findsNothing);
  });

  testWidgets('letter keys toggle the 3D view options', (t) async {
    final view = GlobalKey<MeshViewState>();
    var toggled = 0;
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 600,
          height: 400,
          child: MeshView(
            key: view,
            mesh: cube(20).v,
            bed: const [200, 200, 200],
            color: Colors.blue,
            onToggled: () => toggled++,
          ),
        ),
      ),
    ));
    await t.tap(find.byType(MeshView));
    await t.pump();
    for (final k in [LogicalKeyboardKey.keyM, LogicalKeyboardKey.keyW, LogicalKeyboardKey.keyO, LogicalKeyboardKey.keyH, LogicalKeyboardKey.keyB]) {
      await t.sendKeyEvent(k);
    }
    await t.pump();
    final s = view.currentState!;
    expect([s.measuring, s.wireframe, s.overhangs, s.byHeight, s.box], everyElement(isTrue));
    expect(toggled, 5);
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyW); // ⌘W is not a toggle
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    expect(s.wireframe, isTrue);
  });
}
