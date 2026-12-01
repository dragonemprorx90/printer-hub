import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/charts.dart';

Widget wrap(Widget w) => MaterialApp(home: Scaffold(body: SizedBox(width: 400, child: w)));

void main() {
  testWidgets('regression: an empty bed mesh shows a message, not a crash', (t) async {
    await t.pumpWidget(wrap(const MeshView(mesh: [])));
    expect(find.text('No bed mesh yet'), findsOneWidget);
  });

  testWidgets('regression: ragged mesh rows and screen-reader summary', (t) async {
    await t.pumpWidget(wrap(const MeshView(mesh: [
      [0.1, -0.1, 0.0],
      [0.2, 0.0],
    ])));
    expect(t.takeException(), isNull);
    expect(find.bySemanticsLabel(RegExp(r'Bed mesh, 2 by 3 points, from -0\.10 to 0\.20')), findsOneWidget);
  });

  testWidgets('regression: bar chart with fewer labels than values', (t) async {
    await t.pumpWidget(wrap(const BarChart(values: [1, 2, 3], labels: ['a', 'b'])));
    expect(t.takeException(), isNull);
    expect(find.bySemanticsLabel('b: 2'), findsOneWidget);
    await t.pumpWidget(wrap(const BarChart(values: [], labels: [])));
    expect(find.text('Nothing yet'), findsOneWidget);
  });

  testWidgets('temperature chart says when it has no readings yet', (t) async {
    await t.pumpWidget(wrap(TempChart(series: [Series('Nozzle', Colors.red, [])])));
    expect(find.text('Waiting for readings…'), findsOneWidget);
    await t.pumpWidget(wrap(TempChart(series: [Series('Nozzle', Colors.red, [20, 200])])));
    expect(find.text('Waiting for readings…'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('Nozzle 200 degrees')), findsOneWidget);
  });

  testWidgets('regression: object map with no bed size draws nothing', (t) async {
    await t.pumpWidget(wrap(ObjectMap(
        objects: const [], excluded: const {}, current: null, bedW: 0, bedH: 0, onTap: (_) {})));
    expect(t.takeException(), isNull);
  });

  test('sample under the pointer', () {
    expect(sampleAt(34, 334, 11), 0);
    expect(sampleAt(334, 334, 11), 10);
    expect(sampleAt(184, 334, 11), 5);
    expect(sampleAt(0, 334, 11), 0);
    expect(sampleAt(100, 334, 1), 0);
  });

  testWidgets('temperature chart shows values where you touch', (t) async {
    await t.pumpWidget(wrap(TempChart(
        series: [Series('Nozzle', Colors.red, [20, 100, 200], [0, 210, 210])], secondsPerSample: 60)));
    final box = t.getRect(find.byType(TempChart));
    final y = box.top + 85; // inside the 170-high plot, above the legend
    final g = await t.startGesture(Offset(box.right - 2, y));
    await t.pump();
    expect(find.text('now'), findsOneWidget);
    expect(find.text('Nozzle 200.0° → 210°'), findsOneWidget);
    await g.moveTo(Offset(box.left + 34 + 2, y));
    await t.pump();
    expect(find.text('2 min ago'), findsOneWidget);
    await g.up();
    await t.pump();
    expect(find.text('now'), findsNothing);
  });

  testWidgets('tap a bar to pick it out, again to let go', (t) async {
    await t.pumpWidget(wrap(const BarChart(values: [1, 2], labels: ['a', 'b'])));
    await t.tap(find.text('b'));
    await t.pump();
    expect(t.getSemantics(find.bySemanticsLabel('b: 2')).flagsCollection.isSelected.toString(), contains('isTrue'));
    await t.tap(find.text('b'));
    await t.pump();
    expect(t.getSemantics(find.bySemanticsLabel('b: 2')).flagsCollection.isSelected.toString(), isNot(contains('isTrue')));
  });

  testWidgets('tap a mesh point to read it; high and low are marked', (t) async {
    await t.pumpWidget(wrap(const MeshView(mesh: [
      [0.1, -0.2],
      [0.0, 0.3],
    ])));
    expect(find.text('▲ 0.30'), findsOneWidget);
    expect(find.text('▼ -0.20'), findsOneWidget);
    await t.tap(find.text('▲ 0.30'));
    await t.pump();
    expect(find.textContaining('Row 2 from the front, column 2: +0.300 mm'), findsOneWidget);
  });

  testWidgets('bar taps report their index', (t) async {
    final taps = <int>[];
    await t.pumpWidget(wrap(BarChart(values: const [1, 2, 3], labels: const ['a', 'b', 'c'], onTap: taps.add)));
    await t.tap(find.text('c'));
    await t.tap(find.text('a'));
    expect(taps, [2, 0]);
  });

  testWidgets('regression: bar values and labels never overflow a narrow phone with large text', (t) async {
    for (final scale in [1.0, 2.0, 3.0]) {
      await t.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: const Scaffold(
            body: SizedBox(
              width: 220,
              child: BarChart(
                values: [12345, 2, 38000, 7, 900, 15, 6, 4, 3, 2, 1, 50000],
                labels: ['Monday', 'Tue', 'Wednesday', 'Thu', 'Fri', 'Sat', 'Sun', 'Jan', 'Feb', 'Mar', 'Apr', 'May'],
              ),
            ),
          ),
        ),
      ));
      expect(t.takeException(), isNull, reason: 'text scale $scale');
    }
  });
}
