import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'dart:convert';

import 'package:printer_hub/settings.dart';
import 'package:printer_hub/tools_calc.dart';
import 'package:printer_hub/tools_calc_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A panel title, whichever case the current Panel style draws it in.
Finder panelTitle(String title, {bool skipOffstage = true}) => find.byWidgetPredicate(
    (w) => w is Text && w.data?.toLowerCase() == title.toLowerCase(),
    skipOffstage: skipOffstage);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
  });

  Future<void> phone(WidgetTester t) async {
    t.view.physicalSize = const Size(400, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  testWidgets('catalogue: search narrows, Enter opens the only hit', (t) async {
    await phone(t);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: CalculatorsView())));
    expect(find.textContaining('Search ${calculators.length} calculators'), findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'ringing freq');
    await t.pump();
    expect(find.text('1 calculator'), findsOneWidget);
    await t.testTextInput.receiveAction(TextInputAction.search);
    await t.pumpAndSettle();
    expect(find.text('Ringing frequency'), findsOneWidget); // the page title
    expect(settings.strings('calc.recent'), ['ringing']);
  });

  testWidgets('catalogue: recent calculators can be cleared', (t) async {
    await phone(t);
    settings.setStrings('calc.recent', ['ringing', 'screw']);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: CalculatorsView())));
    expect(find.text('Recent'), findsOneWidget);
    await t.tap(find.widgetWithText(TextButton, 'Clear'));
    await t.pump();
    expect(find.text('Recent'), findsNothing);
    expect(settings.strings('calc.recent'), isEmpty);
  });

  testWidgets('kept answers: Clear asks first', (t) async {
    await phone(t);
    settings.setJsonList('calc.history', [
      {'id': 'screw', 'answer': 'x', 'inputs': {}, 'at': 0},
    ]);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: CalculatorsView())));
    await t.tap(find.widgetWithText(TextButton, 'Clear').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(calcHistory(), hasLength(1));
    await t.tap(find.widgetWithText(TextButton, 'Clear').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Forget all'));
    await t.pumpAndSettle();
    expect(calcHistory(), isEmpty);
  });

  testWidgets('catalogue: no match offers to show all', (t) async {
    await phone(t);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: CalculatorsView())));
    await t.enterText(find.byType(TextField).first, 'qqqq');
    await t.pump();
    expect(find.textContaining('No calculator matches'), findsOneWidget);
    await t.tap(find.text('Show all'));
    await t.pump();
    expect(find.textContaining('No calculator matches'), findsNothing);
  });

  testWidgets('calculator page: answers as you type, validates, remembers, resets', (t) async {
    await phone(t);
    final c = calcById('rotation_distance')!;
    await t.pumpWidget(MaterialApp(home: CalcPage(calc: c)));
    expect(find.text('7.5000'), findsOneWidget);
    // Actually extruded: 95 → 7.125.
    await t.enterText(find.widgetWithText(TextFormField, 'Actually extruded'), '95');
    await t.pump();
    expect(find.text('7.1250'), findsOneWidget);
    // Decimal comma works.
    await t.enterText(find.widgetWithText(TextFormField, 'Actually extruded'), '95,0');
    await t.pump();
    expect(find.text('7.1250'), findsOneWidget);
    // Out of range shows the field's message and no answer.
    await t.enterText(find.widgetWithText(TextFormField, 'Asked to extrude'), '0');
    await t.pump();
    expect(find.text('At least 1'), findsOneWidget);
    expect(find.text('Fix the highlighted fields.'), findsOneWidget);
    expect(savedValues(c)['act'], 95);
    await t.tap(find.byTooltip('Back to the starting numbers'));
    await t.pump();
    expect(find.text('7.5000'), findsOneWidget);
    expect(savedValues(c)['act'], 100);
  });

  testWidgets('calculator page: favourite toggles and pickers work', (t) async {
    await phone(t);
    await t.pumpWidget(MaterialApp(home: CalcPage(calc: calcById('screw')!)));
    expect(find.text('3.4 mm'), findsOneWidget); // M3
    await t.tap(find.byTooltip('Add to favourites'));
    await t.pump();
    expect(settings.strings('calc.favs'), ['screw']);
    final dd = find.byType(DropdownButtonFormField<int>);
    await t.ensureVisible(dd);
    await t.pumpAndSettle();
    await t.tap(dd);
    await t.pumpAndSettle();
    await t.tap(find.text('M4').last);
    await t.pumpAndSettle();
    expect(find.text('4.5 mm'), findsOneWidget);
  });

  testWidgets('calculator page: wide layout puts answers beside the fields', (t) async {
    t.view.physicalSize = const Size(1200, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: CalcPage(calc: calcById('flow_wall')!)));
    final fields = t.getTopLeft(panelTitle('What you have'));
    final answer = t.getTopLeft(panelTitle('Answer'));
    expect(answer.dx, greaterThan(fields.dx + 300));
  });

  test('every slice link points at a real calculator answer and setting', () {
    for (final e in sliceLinks.entries) {
      final c = calcById(e.key)!;
      final (r, _) = c.solve(c.defaults);
      final o = sliceOverrides(c, r);
      expect(o.keys.toSet(), {for (final l in e.value) l.$1}, reason: e.key);
    }
  });

  test('applying overrides merges into the last slice printer', () {
    settings.setText('slice.printer', 'u1');
    settings.setText('slice.u1.overrides', jsonEncode({'wall_loops': '3'}));
    final c = calcById('flow_wall')!;
    final o = sliceOverrides(c, c.solve({...c.defaults, 'meas': 0.5}).$1);
    expect(o, {'filament_flow_ratio': '0.900'});
    expect(applySliceOverrides(o), 'u1');
    expect(jsonDecode(settings.text('slice.u1.overrides')), {'wall_loops': '3', 'filament_flow_ratio': '0.900'});
  });

  testWidgets('calculator page offers "Use in the slice editor"', (t) async {
    await phone(t);
    await t.pumpWidget(MaterialApp(home: CalcPage(calc: calcById('temp_tower')!)));
    await t.tap(find.textContaining('Use in the slice editor'));
    await t.pump();
    expect(jsonDecode(settings.text('slice.k2plus.overrides')), {'nozzle_temperature': '225'});
  });

  testWidgets('keep an answer, find it in the catalogue, reopen it with its numbers', (t) async {
    await phone(t);
    final c = calcById('rotation_distance')!;
    await t.pumpWidget(MaterialApp(home: CalcPage(calc: c)));
    await t.enterText(find.widgetWithText(TextFormField, 'Actually extruded'), '95');
    await t.pump();
    await t.tap(find.byTooltip('Keep this answer'));
    await t.pump();
    expect(calcHistory().single['answer'], 'New rotation_distance: 7.1250');
    expect(keptAnswersText(), endsWith('Extruder rotation distance: New rotation_distance: 7.1250'));
    settings.setText('calc.v.rotation_distance', '{}'); // forget the typed numbers
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: CalculatorsView())));
    expect(find.text('Kept answers'), findsOneWidget);
    await t.tap(find.textContaining('7.1250'));
    await t.pumpAndSettle();
    expect(find.text('7.1250'), findsOneWidget); // reopened with 95 mm
    await t.enterText(find.widgetWithText(TextFormField, 'Your notes'), 'Sunlu PLA');
    expect(settings.text('calc.note.rotation_distance'), 'Sunlu PLA');
  });

  testWidgets('compare: keep answers as A, change a number, see A beside the new answer', (t) async {
    await phone(t);
    await t.pumpWidget(MaterialApp(home: CalcPage(calc: calcById('rotation_distance')!)));
    await t.tap(find.byTooltip('Compare: keep these answers as A'));
    await t.pump();
    await t.enterText(find.widgetWithText(TextFormField, 'Actually extruded'), '95');
    await t.pump();
    expect(find.text('7.1250'), findsOneWidget);
    expect(find.text('A: 7.5000'), findsOneWidget);
    await t.tap(find.byTooltip('Stop comparing'));
    await t.pump();
    expect(find.text('A: 7.5000'), findsNothing);
  });

  testWidgets('a mm field takes inches', (t) async {
    await phone(t);
    await t.pumpWidget(MaterialApp(home: CalcPage(calc: calcById('scale_to')!)));
    expect(find.text('Inches work too: 2 in, 1/2"'), findsWidgets);
    await t.enterText(find.widgetWithText(TextFormField, 'Size now'), '2 in');
    await t.pump();
    expect(find.text('98.43%'), findsOneWidget); // 50 mm ÷ 50.8 mm
  });

  test('what if: the main answer as one input moves', () {
    final c = calcById('rotation_distance')!;
    final rows = whatIf(c, c.defaults, 'rd');
    expect([for (final r in rows) r.$2], ['6', '6.75', '8.25', '9']);
    expect(rows[2].$3, fx(8.25, 4)); // asked = actual, so the answer follows rd
    expect(whatIf(c, {...c.defaults, 'rd': 0}, 'rd'), isEmpty);
  });

  testWidgets('what if table opens under the answer', (t) async {
    await phone(t);
    await t.pumpWidget(MaterialApp(home: CalcPage(calc: calcById('rotation_distance')!)));
    await t.scrollUntilVisible(find.text('What if…'), 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.text('What if…'));
    await t.pumpAndSettle();
    expect(find.text('+10%'), findsOneWidget);
    expect(find.text('8.25 mm'), findsOneWidget);
    await t.ensureVisible(find.widgetWithText(ChoiceChip, 'Actually extruded'));
    await t.pump();
    await t.tap(find.widgetWithText(ChoiceChip, 'Actually extruded'));
    await t.pumpAndSettle();
    expect(find.text('110 mm'), findsOneWidget);
  });

  test('stepping a number by its last decimal place', () {
    expect(stepNumber('7.5', 1), 7.6);
    expect(stepNumber('0.25', -1), 0.24);
    expect(stepNumber('100', 1), 101);
    expect(stepNumber('100', 1, big: true), 110);
    expect(stepNumber('0.2', 1), 0.3); // no 0.30000000000000004
    expect(stepNumber('3', -1, integer: true), 2);
    expect(stepNumber('abc', 1), isNull);
  });

  testWidgets('arrow keys step a calculator input and the answer follows', (t) async {
    await t.pumpWidget(MaterialApp(home: CalcPage(calc: calcById('rotation_distance')!)));
    await t.tap(find.widgetWithText(TextFormField, 'rotation_distance now'));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(find.widgetWithText(TextFormField, '7.6'), findsOneWidget);
    expect(find.text(fx(7.6, 4)), findsWidgets);
    await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump();
    expect(find.widgetWithText(TextFormField, '6.6'), findsOneWidget);
  });

  test('common searches find the right calculator', () {
    for (final (word, title) in [
      ('pa', 'Pressure advance tower'),
      ('heat insert', 'Heat-set insert temperature'),
      ('meters', 'Filament weight and length'),
    ]) {
      expect(searchCalcs(word).first.title, title, reason: word);
    }
    expect(searchCalcs('nozzle size'), isNotEmpty);
  });

  testWidgets('a big answer shows its unit muted and smaller', (t) async {
    await t.pumpWidget(MaterialApp(home: CalcPage(calc: calcById('length_units')!)));
    final hero = t.widget<Text>(find.byWidgetPredicate(
        (w) => w is Text && w.textSpan is TextSpan && ((w.textSpan as TextSpan).children?.length ?? 0) == 2));
    final parts = (hero.textSpan as TextSpan).children!.cast<TextSpan>();
    expect(parts.map((p) => p.text), [fx(1000 / 25.4, 4), ' in']);
    expect(parts[1].style!.fontSize, lessThan(parts[0].style!.fontSize!));
  });
}

