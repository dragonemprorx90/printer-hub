import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/settings.dart';
import 'package:printer_hub/workshop_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Offline extends MoonrakerClient {
  _Offline() : super(host: 'fake.local');
  @override
  Future<List<PrintJob>> allHistory() async => throw MoonrakerError('Printer not reachable');
}

void main() {
  testWidgets('workshop: an unreachable printer still leaves Quote working', (t) async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    t.view.physicalSize = const Size(500, 1200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(home: WorkshopPage(client: _Offline(), printer: const Printer(name: 'K2', host: 'fake.local'))));
    await t.pumpAndSettle();
    expect(find.text('Printer not reachable'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Quote still works.'), findsOneWidget);
    expect(find.text('Calculators'), findsNothing); // calculators live in Tools → Reference and calculators
    await t.ensureVisible(find.text('Quote'));
    await t.tap(find.text('Quote'));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
