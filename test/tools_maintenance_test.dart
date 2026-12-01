import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/insights.dart' show maintenanceTemplate;
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/settings.dart';
import 'package:printer_hub/tools_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Read-only fake: 120 print hours, no power devices.
class _Fake extends MoonrakerClient {
  _Fake() : super(host: 'fake.local');
  @override
  Future<HistoryTotals> historyTotals() async => HistoryTotals(10, 120 * 3600, 0, 0);
  @override
  Future<List<PowerDevice>> powerDevices() async => const [];
}

void main() {
  testWidgets('tap a maintenance reminder to change how often it is due', (t) async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    const printer = Printer(name: 'K2 Plus', host: 'fake.local');
    settings.setJsonList('maint.${printer.key}', [
      {'name': 'Lubricate the rods', 'hours': 100.0, 'since': 100.0},
    ]);
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ToolsTab(client: _Fake(), printer: printer))));
    await t.pumpAndSettle();
    expect(find.text('20 / 100 h'), findsOneWidget);
    await t.tap(find.text('Lubricate the rods'));
    await t.pumpAndSettle();
    await t.tap(find.text('50 h'));
    await t.pumpAndSettle();
    expect(find.text('20 / 50 h'), findsOneWidget);
    expect(settings.jsonList('maint.${printer.key}').single['hours'], 50);
  });

  testWidgets('reminders are seeded once; an emptied list offers the usual ones back', (t) async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    const printer = Printer(name: 'K2 Plus', host: 'fake.local');
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ToolsTab(client: _Fake(), printer: printer))));
    await t.pumpAndSettle();
    final seeded = settings.jsonList('maint.${printer.key}').length;
    expect(seeded, greaterThan(0));
    settings.setJsonList('maint.${printer.key}', const []);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ToolsTab(client: _Fake(), printer: printer))));
    await t.pumpAndSettle();
    expect(settings.jsonList('maint.${printer.key}'), isEmpty); // not seeded again
    await t.tap(find.text('Add the usual reminders'));
    await t.pump();
    expect(settings.jsonList('maint.${printer.key}').length, seeded);
  });

  testWidgets('removing a reminder asks first', (t) async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    const printer = Printer(name: 'K2 Plus', host: 'fake.local');
    settings.setJsonList('maint.${printer.key}', [
      {'name': 'Lubricate the rods', 'hours': 100.0, 'since': 100.0},
    ]);
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ToolsTab(client: _Fake(), printer: printer))));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Remove').first);
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(settings.jsonList('maint.${printer.key}'), hasLength(1));
    await t.tap(find.byTooltip('Remove').first);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Remove'));
    await t.pumpAndSettle();
    expect(settings.jsonList('maint.${printer.key}'), isEmpty);
  });

  testWidgets('the Maintenance menu adds the usual reminders for this printer', (t) async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    const printer = Printer(name: 'K2 Plus', host: 'fake.local');
    settings.setText('maint.${printer.key}.seeded', '1');
    settings.setJsonList('maint.${printer.key}', [
      {'name': 'My own task', 'hours': 10.0, 'since': 100.0},
    ]);
    t.view.physicalSize = const Size(900, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: ToolsTab(client: _Fake(), printer: printer))));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('More reminder actions'));
    await t.pumpAndSettle();
    await t.tap(find.text('Add the usual reminders for this printer'));
    await t.pumpAndSettle();
    final names = [for (final m in settings.jsonList('maint.${printer.key}')) m['name']];
    expect(names.first, 'My own task');
    expect(names.length, 1 + maintenanceTemplate(printer.name).length);
  });
}
