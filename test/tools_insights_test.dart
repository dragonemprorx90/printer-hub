import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/insights.dart';
import 'package:printer_hub/moonraker.dart';

void main() {
  test('regression: a rule with a bad day number no longer throws', () {
    expect(ruleText({'on': 'progress', 'at': 50, 'do': '@picture', 'days': [0, 1, 8, 'x']}, const {}),
        'At 50% → @picture (Mon)');
  });

  test('regression: malformed rule times mean "any time" instead of a crash', () {
    final t = DateTime(2026, 12, 1, 23, 30);
    expect(inWindow(t, from: '7', to: 'ab:cd'), isTrue);
    expect(inWindow(t, from: '22:00', to: '07:00'), isTrue);
    expect(inWindow(DateTime(2026, 12, 1, 12), from: '22:00', to: '07:00'), isFalse);
    expect(inWindow(t, from: '22', to: '23'), isFalse); // "22" reads as 22:00
  });

  test('regression: layerForHeight on an exact layer line', () {
    expect(layerForHeight(2.0, layer: 0.2, first: 0.2), 10);
    expect(layerForHeight(4.0, layer: 0.2, first: 0.2), 20);
    expect(layerForHeight(2.05, layer: 0.2, first: 0.2), 11);
  });

  PrintJob j(String status, DateTime start, double hours, {String name = 'a.gcode', double mm = 1000}) =>
      PrintJob(name, status, start, hours * 3600, mm, true);

  test('more stats', () {
    final jobs = [
      j('completed', DateTime(2026, 11, 2, 9), 0.4),
      j('completed', DateTime(2026, 11, 3, 10), 0.3),
      j('error', DateTime(2026, 11, 4, 22), 9, name: 'big.gcode'),
      j('cancelled', DateTime(2026, 11, 20, 23), 10, name: 'big.gcode'),
      j('completed', DateTime(2026, 10, 1, 9), 3),
      j('in_progress', DateTime(2026, 12, 1, 9), 1),
    ];
    final b = durationBuckets(jobs);
    expect(b.first, ('< 30 min', 2, 1.0));
    expect(b.last, ('8 h +', 2, 0.0));
    expect(rateByStartTime(jobs).map((r) => r.$1), ['08–12', '20–24']);
    expect(rateByWeekday(jobs).length, greaterThanOrEqualTo(3));
    expect(medianDuration(jobs), 0.4 * 3600);
    expect(changeText(12, 10), '+20%');
    expect(changeText(5, 10), '−50%');
    expect(changeText(3, 0), 'new');
    expect(changeText(0, 0), 'same');
    expect(busiestMonth(jobs), ('2026-11', 4));
    final (h, g) = failureWaste(jobs);
    expect(h, 19);
    expect(g, closeTo(2 * gramsFromMm(1000), 1e-9));
    expect(utilisation([j('completed', DateTime(2026, 11, 30), 24)], days: 2, now: DateTime(2026, 12, 1, 0)), 0.5);
    expect(longestGap(jobs)!.$2.inDays, greaterThanOrEqualTo(30)); // October to November
    expect(mostFailed(jobs), ('big.gcode', 2, 2));
    final (p, _, _) = yearPace([j('completed', DateTime(2026, 1, 10), 1)], now: DateTime(2026, 7, 2));
    expect(p, 2); // one print by July → about two a year
  });

  test('stats summary', () {
    expect(statsSummary('K2', const []), 'K2: no prints yet.');
    final s = statsSummary('K2', [j('completed', DateTime(2026, 11, 1), 2), j('error', DateTime(2026, 11, 2), 1)]);
    expect(s, startsWith('K2: 2 prints, 3 h,'));
    expect(s, contains('50% successful, a typical print takes 120 min.'));
  });

  test('monthly series, oldest first, empty months kept', () {
    final m = monthlySeries([j('completed', DateTime(2026, 11, 5), 2, mm: 1000), j('completed', DateTime(2026, 9, 1), 1)],
        months: 3, now: DateTime(2026, 11, 30));
    expect(m.map((x) => (x.$1, x.$2)), [('Sep', 1), ('Oct', 0), ('Nov', 1)]);
    expect(m.last.$3, 2);
    expect(monthlySeries(const [], months: 2, now: DateTime(2026, 1, 15)).map((x) => x.$1), ['Dec', 'Jan']);
  });

  test('fleet leaders and recent hours', () {
    final now = DateTime(2026, 12, 1);
    final a = [for (var i = 0; i < 5; i++) j('completed', DateTime(2026, 11, 20 + i), 2)];
    final b = [for (var i = 0; i < 6; i++) j(i == 0 ? 'error' : 'completed', DateTime(2026, 11, 10 + i), 5)];
    expect(recentHours(a, now: now), 10);
    expect(recentHours([j('completed', DateTime(2026, 9, 1), 3)], now: now), 0);
    final (rel, busy) = fleetLeaders([('K2', a), ('U1', b)], now: now);
    expect(rel, ('K2', 1.0));
    expect(busy, ('U1', 30.0));
    expect(fleetLeaders([('K2', const [])], now: now), (null, null));
  });

  test('flatness verdict', () {
    expect(flatnessVerdict(0.08), 'Excellent (0.08 mm)');
    expect(flatnessVerdict(0.25), 'Fine: the mesh handles it');
    expect(flatnessVerdict(0.5), 'Level the screws');
    expect(flatnessVerdict(0.9), 'Warped: level, then shim');
  });

  test('estimate accuracy by material', () {
    PrintJob e(String m, double h, double est) =>
        PrintJob('a', 'completed', DateTime(2026, 11, 1), h * 3600, 1000, true, material: m, estimate: est * 3600);
    final r = estimateRatioByMaterial([
      for (var i = 0; i < 3; i++) e('PETG', 1.1, 1),
      for (var i = 0; i < 4; i++) e('PLA', 1, 1),
      e('ABS', 2, 1), // only one: left out
    ]);
    expect(r.map((x) => x.$1), ['PLA', 'PETG']);
    expect(r[1].$2, closeTo(1.1, 1e-9));
  });

  test('year to date and average cost', () {
    final jobs = [
      j('completed', DateTime(2026, 2, 1), 2),
      j('completed', DateTime(2026, 11, 1), 1),
      j('completed', DateTime(2025, 3, 1), 4),
      j('completed', DateTime(2025, 12, 20), 9), // after the same date last year: not counted
    ];
    final (now, last) = yearToDate(jobs, now: DateTime(2026, 12, 1));
    expect(now, (2, 3.0));
    expect(last, (1, 4.0));
    expect(averageCost(const [], pricePerKg: 20, watts: 0, pricePerKwh: 0), isNull);
    expect(averageCost([j('completed', DateTime(2026, 1, 1), 1)], pricePerKg: 0, watts: 1000, pricePerKwh: 1), 1);
  });

  test('where failed prints stopped, from the slicer estimate', () {
    PrintJob f(String st, double h, double? est) => PrintJob('a.gcode', st, DateTime(2026, 11, 1), h * 3600, 10, true, estimate: est);
    final jobs = [
      f('error', 0.1, 36000), // 1% in
      f('cancelled', 0.5, 36000), // 5%
      f('error', 5, 36000), // 50%
      f('error', 9.5, 36000), // 95%
      f('completed', 10, 36000), // finished: ignored
      f('error', 1, null), // no estimate: ignored
    ];
    expect(failurePoints(jobs), (2, 1, 1));
    expect(failurePoints([]), (0, 0, 0));
  });

  test('prints as CSV, oldest first, quoting awkward names', () {
    final csv = jobsCsv([
      PrintJob('b, "big".gcode', 'error', DateTime(2026, 11, 2, 9), 1800, 0, true),
      PrintJob('a.gcode', 'completed', DateTime(2026, 11, 1, 8, 30), 7200, 1000, true, material: 'PLA', estimate: 6840),
    ]).split('\n');
    expect(csv[0], 'file,status,start,hours,grams,material,estimate_hours');
    expect(csv[1], 'a.gcode,completed,2026-11-01T08:30:00,2.00,${gramsFromMm(1000).toStringAsFixed(1)},PLA,1.90');
    expect(csv[2], '"b, ""big"".gcode",error,2026-11-02T09:00:00,0.50,0.0,,');
  });

  test('shopping list ends with a rough cost of a spool of each', () {
    final spools = [Spool(1, 'Red', 'PLA', null, 50), Spool(2, 'Black', 'PETG', null, 90, 25), Spool(3, 'Full', 'PLA', null, 900)];
    final list = shoppingList(spools, pricePerKg: (s) => s.pricePerKg ?? 20, currency: 'AED ');
    expect(list.split('\n').last, 'About AED 45.00 for a 1 kg spool of each.');
    expect(shoppingList(spools, pricePerKg: (s) => s.pricePerKg).split('\n').last, contains('some prices unknown'));
    expect(shoppingList(spools).split('\n').last, startsWith('- PETG'));
  });
}
