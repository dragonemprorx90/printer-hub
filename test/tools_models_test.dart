import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:printer_hub/models_page.dart';
import 'package:printer_hub/moonraker.dart' show MoonrakerClient;
import 'package:printer_hub/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The model sites are made once per test file and keep the first client, so
// every test talks to this one mock and swaps [respond].
late http.Response Function(http.Request) respond;
final mock = MockClient((req) async => respond(req));

void main() {
  testWidgets('a failed next page shows Retry and stops retrying on every scroll', (t) async {
    SharedPreferences.setMockInitialValues({'models.source': 'Printables'});
    await settings.load();
    var calls = 0;
    var failPage2 = true;
    respond = (req) {
      calls++;
      final offset = int.parse(RegExp(r'offset: (\d+)').firstMatch(req.body)!.group(1)!);
      if (offset > 0 && failPage2) return http.Response('{"errors":["busy"]}', 500);
      final items = [
        for (var i = 0; i < 24; i++) {'id': offset + i, 'name': 'Part ${offset + i}', 'likesCount': i, 'image': null, 'user': null},
      ];
      return http.Response(jsonEncode({'data': {'searchPrints2': {'items': items}}}), 200);
    };
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(home: ModelsPage(client: MoonrakerClient(host: '127.0.0.1', port: 1))));
      await t.pumpAndSettle();
      expect(find.text('Part 0'), findsOneWidget);
      await t.drag(find.byType(GridView), const Offset(0, -3000));
      await t.pumpAndSettle();
      expect(find.textContaining('Couldn\'t load more'), findsOneWidget);
      final after = calls;
      await t.drag(find.byType(GridView), const Offset(0, -200));
      await t.drag(find.byType(GridView), const Offset(0, 200));
      await t.pumpAndSettle();
      expect(calls, after); // no automatic retries
      failPage2 = false;
      await t.tap(find.text('Retry'));
      await t.pumpAndSettle();
      expect(find.textContaining('Couldn\'t load more'), findsNothing);
      expect(calls, after + 1);
    }, () => mock);
  });

  testWidgets('no models found offers a search on every site', (t) async {
    SharedPreferences.setMockInitialValues({'models.source': 'Printables'});
    await settings.load();
    respond = (req) => http.Response(jsonEncode({'data': {'searchPrints2': {'items': []}}}), 200);
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(home: ModelsPage(client: MoonrakerClient(host: '127.0.0.1', port: 1))));
      await t.pumpAndSettle();
      expect(find.text('No models found'), findsOneWidget);
      await t.tap(find.text('Search every site'));
      await t.pumpAndSettle();
      expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'All sites')).selected, isTrue);
      expect(find.text('Search every site'), findsNothing);
    }, () => mock);
  });

  testWidgets('a saved model can be removed straight from the saved list', (t) async {
    SharedPreferences.setMockInitialValues({'models.source': 'Printables'});
    await settings.load();
    settings.setJsonList('models.bookmarks', [
      {'src': 'Printables', 'id': '1', 'title': 'Clip', 'image': '', 'author': ''},
      {'src': 'Printables', 'id': '2', 'title': 'Hook', 'image': '', 'author': ''},
    ]);
    respond = (req) => http.Response(jsonEncode({'data': {'searchPrints2': {'items': []}}}), 200);
    await http.runWithClient(() async {
      await t.pumpWidget(MaterialApp(home: ModelsPage(client: MoonrakerClient(host: '127.0.0.1', port: 1))));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Saved and downloaded'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Remove Clip from saved'));
      await t.pump();
      expect(find.text('Clip'), findsNothing);
      expect(find.text('Hook'), findsOneWidget);
      expect([for (final m in settings.jsonList('models.bookmarks')) m['id']], ['2']);
    }, () => mock);
  });
}
