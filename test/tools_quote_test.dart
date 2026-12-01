import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/settings.dart';
import 'package:printer_hub/workshop_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Fake extends MoonrakerClient {
  _Fake() : super(host: 'fake.local');
  @override
  Future<List<PrintJob>> allHistory() async => const [];
  @override
  Future<bool> hasSpoolman() async => false;
  @override
  Future<List<String>> snapshotFiles() async => const [];
}

class _WithSpools extends _Fake {
  @override
  Future<bool> hasSpoolman() async => true;
  @override
  Future<List<Spool>> spools() async => [Spool(1, 'Red', 'PLA', 0xFFE53935, 150, 20)];
}

void main() {
  testWidgets('quote: discount before rounding, VAT on top, per-gram line', (t) async {
    SharedPreferences.setMockInitialValues({
      'quote.markup': 0.0, 'quote.wear': 0.0, 'quote.labour': 0.0,
      'quote.discount': 10.0, 'quote.vat': 5.0,
      'filamentPrice': 20.0, 'printerWatts': 0.0,
    });
    await settings.load();
    t.view.physicalSize = const Size(500, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: WorkshopPage(client: _Fake(), printer: const Printer(name: 'K2 Plus', host: 'fake.local'))));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Quote'));
    await t.tap(find.text('Quote'));
    await t.pumpAndSettle();
    // 50 g at 20/kg = 1.00, 10% off = 0.90, +5% VAT = 0.945 → $0.94/0.95.
    expect(find.text('Discount 10%'), findsOneWidget);
    expect(find.text('With 5% VAT'), findsOneWidget);
    expect(find.textContaining(RegExp(r'\$0\.9[45]$')), findsWidgets);
    expect(find.textContaining('per gram'), findsOneWidget);
  });

  testWidgets('quote: a minimum order lifts a small order', (t) async {
    SharedPreferences.setMockInitialValues({
      'quote.markup': 0.0, 'quote.wear': 0.0, 'quote.labour': 0.0,
      'quote.min': 5.0, 'quote.copies': 2.0,
      'filamentPrice': 20.0, 'printerWatts': 0.0,
    });
    await settings.load();
    t.view.physicalSize = const Size(500, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        home: WorkshopPage(client: _Fake(), printer: const Printer(name: 'K2 Plus', host: 'fake.local'))));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Quote'));
    await t.tap(find.text('Quote'));
    await t.pumpAndSettle();
    // 2 × \$1.00 = \$2.00, under the \$5.00 minimum.
    expect(find.text('Minimum order applies'), findsOneWidget);
    expect(find.text('\$5.00'), findsOneWidget);
  });


  testWidgets('device-kept spools show metres left; with Spoolman they live in its panel', (t) async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    settings.setJsonList('localSpools', [
      {'name': 'Red', 'material': 'PLA', 'grams': 150.0},
    ]);
    t.view.physicalSize = const Size(500, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Future<void> open(MoonrakerClient c) async {
      await t.pumpWidget(MaterialApp(
          home: WorkshopPage(key: UniqueKey(), client: c, printer: const Printer(name: 'K2 Plus', host: 'fake.local'))));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Filament'));
      await t.tap(find.text('Filament'));
      await t.pumpAndSettle();
    }
    await open(_Fake()); // no Spoolman: the device's own spools
    expect(find.textContaining('≈ 50 m'), findsOneWidget); // 150 g of 1.75 mm PLA
    await open(_WithSpools());
    expect(find.textContaining('≈ 50 m'), findsNothing);
    expect(find.text('Each spool is in Tools → Spoolman.'), findsOneWidget);
  });
}
