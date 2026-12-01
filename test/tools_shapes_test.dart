import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/mesh.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/tools_mesh.dart';
import 'package:printer_hub/tools_shapes.dart';

void main() {
  test('shapes are closed, the right way out and the right size', () {
    for (final (name, size) in [
      ('Cube', [20.0]),
      ('Cylinder', [40.0, 30.0]),
      ('Disc', [100.0, 0.6]),
    ]) {
      final (file, stl) = makeShape(name, size);
      final s = meshStats(parseStl(stl));
      expect(s.watertight, isTrue, reason: name);
      expect(s.insideOut, isFalse, reason: name);
      expect(file, endsWith('.stl'));
    }
    // Overhang wedges: closed, right way out, overhang faces found by the model check.
    final over = meshStats(parseStl(makeShape('Overhangs', []).$2));
    expect(over.insideOut, isFalse);
    expect(over.overhangArea, greaterThan(0));
    expect(over.size[2], closeTo(20, 1e-6));
    final bridge = meshStats(parseStl(makeShape('Bridge', [40]).$2));
    expect(bridge.size, [closeTo(60, 1e-6), closeTo(10, 1e-6), closeTo(16, 1e-6)]);
    final cube = meshStats(parseStl(makeShape('Cube', [20]).$2));
    expect(cube.volume, closeTo(8000, 1e-3));
    final cyl = meshStats(parseStl(makeShape('Cylinder', [40, 30]).$2));
    expect(cyl.size, [closeTo(40, 0.01), closeTo(40, 0.1), closeTo(30, 1e-6)]);
    expect(cyl.volume, closeTo(3.14159 * 400 * 30, 3.14159 * 400 * 30 * 0.002)); // 96 sides: within 0.2%
  });

  testWidgets('shape dialog: switch shape, refuse bad sizes, open in the slice editor', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => openTestShape(context, MoonrakerClient(host: '127.0.0.1', port: 1)),
          child: const Text('go'),
        ),
      ),
    ));
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cylinder'));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Height'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Height'), '0');
    await t.pump();
    expect(find.text('Sizes must be 0–1000 mm.'), findsOneWidget);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Open in the slice editor')).onPressed, isNull);
    await t.enterText(find.widgetWithText(TextField, 'Height'), '30');
    await t.pump();
    await t.tap(find.text('Open in the slice editor'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    expect(find.text('cylinder-40x30mm.stl'), findsOneWidget); // the editor's title
  });
}
