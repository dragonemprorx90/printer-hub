import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/files_page.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/printer_page.dart';

/// A printer whose "From AI" folder holds [files].
class _Printer extends MoonrakerClient {
  _Printer(this.files) : super(host: 'x');
  final List<GcodeFile> files;
  final asked = <String>[];
  @override
  Future<(List<String>, List<GcodeFile>)> directory(String path) async {
    asked.add(path);
    return (const <String>[], files);
  }
}

void main() {
  final now = DateTime(2026, 12, 6, 12);
  GcodeFile f(String name, Duration ago) => GcodeFile('$kPreparedFolder/$name', 100, now.subtract(ago), estimate: 3600, grams: 12.4);

  test('prepared files: last 7 days, newest first, at most 3', () {
    final list = preparedRecent([
      f('old.gcode', const Duration(days: 8)),
      f('b.gcode', const Duration(hours: 5)),
      f('a.gcode', const Duration(hours: 1)),
      f('c.gcode', const Duration(days: 2)),
      f('d.gcode', const Duration(days: 3)),
    ], now);
    expect([for (final x in list) x.name], ['a.gcode', 'b.gcode', 'c.gcode']);
    expect(preparedRecent([f('old.gcode', const Duration(days: 9))], now), isEmpty);
  });

  testWidgets('the card lists what your AI prepared and opens it', (t) async {
    final c = _Printer([GcodeFile('$kPreparedFolder/bracket_U1.gcode', 100, DateTime.now(), estimate: 3600, grams: 12.4)]);
    String? opened;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PreparedForYou(client: c, onOpen: (p) => opened = p))));
    await t.pump();
    expect(c.asked, [kPreparedFolder]);
    expect(find.text('bracket_U1.gcode'), findsOneWidget);
    expect(find.textContaining('12 g'), findsOneWidget);
    await t.tap(find.text('bracket_U1.gcode'));
    expect(opened, '$kPreparedFolder/bracket_U1.gcode');
  });

  testWidgets('no prepared files: the card takes no room', (t) async {
    final c = _Printer(const []);
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PreparedForYou(client: c, onOpen: (_) {}))));
    await t.pump();
    expect(find.byType(ListTile), findsNothing);
    expect(find.textContaining('Prepared'), findsNothing);
  });
}
