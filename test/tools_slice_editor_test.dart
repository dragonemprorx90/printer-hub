import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:printer_hub/mesh.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/settings.dart';
import 'package:printer_hub/slicer.dart';
import 'package:printer_hub/tools_slice_tools.dart';
import 'package:shared_preferences/shared_preferences.dart';

Float32List box(double w, double d, double h) {
  final c = [
    [0.0, 0.0, 0.0], [w, 0.0, 0.0], [w, d, 0.0], [0.0, d, 0.0],
    [0.0, 0.0, h], [w, 0.0, h], [w, d, h], [0.0, d, h],
  ];
  const f = [
    [0, 2, 1], [0, 3, 2], [4, 5, 6], [4, 6, 7], [0, 1, 5], [0, 5, 4],
    [1, 2, 6], [1, 6, 5], [2, 3, 7], [2, 7, 6], [3, 0, 4], [3, 4, 7],
  ];
  return Float32List.fromList([for (final t in f) for (final i in t) ...c[i]]);
}

void main() {
  group('logic', () {
    test('quick profiles are valid settings and are recognised', () {
      for (final e in quickProfiles.entries) {
        final (ok, skipped) = importSettings(jsonEncode(e.value.$2));
        expect(skipped, isEmpty, reason: e.key);
        expect(ok, e.value.$2);
        expect(matchingProfile({...e.value.$2}), e.key);
      }
      expect(matchingProfile({'layer_height': '0.2'}), isNull);
    });

    test('every slice setting has help', () {
      for (final g in sliceGroups) {
        for (final o in g.$3) {
          expect(sliceOptionHelp[o.key], isNotNull, reason: o.key);
        }
      }
    });

    test('fit scale, unit fixes', () {
      expect(fitScale([20, 20, 60], [350, 350, 350]), closeTo(350 / 60, 1e-9));
      expect(fitScale([400, 100, 10], [350, 350, 350]), closeTo(340 / 400, 1e-9));
      expect(fitScale([100, 400, 10], [350, 200, 350]), closeTo(340 / 400, 1e-9)); // turned
      expect(unitFixes([2, 1, 1]).map((e) => e.$2), [25.4, 10]);
      expect(unitFixes([0.05, 0.02, 0.01]).map((e) => e.$2), contains(1000));
      expect(unitFixes([50, 50, 50]), isEmpty);
    });

    test('slice delta', () {
      expect(sliceDelta(null, {'time': 600}), isNull);
      expect(sliceDelta({'time': 3600, 'weight': 20}, {'time': 2700, 'weight': 25.5}),
          'Than the last slice: 15 min faster · 5.5 g more');
      expect(sliceDelta({'time': 600, 'weight': 20}, {'time': 610, 'weight': 20.1}),
          'Than the last slice: same time · same filament');
    });

    test('settings import and export', () {
      final (ok, skipped) = importSettings(exportSettings({'layer_height': '0.24', 'brim_type': 'no_brim'}));
      expect(ok, {'layer_height': '0.24', 'brim_type': 'no_brim'});
      expect(skipped, isEmpty);
      final (ok2, skipped2) =
          importSettings('{"layer_height":"9","machine_start_gcode":"G28","brim_type":"huge","wall_loops":3}');
      expect(ok2, {'wall_loops': '3'});
      expect(skipped2, unorderedEquals(['layer_height', 'machine_start_gcode', 'brim_type']));
      expect(importSettings('nope').$1, isEmpty);
    });

    test('setting search', () {
      final hits = searchSliceOptions('brim');
      expect(hits, containsAll(['brim_type', 'brim_width']));
      expect(hits, isNot(contains('layer_height')));
      expect(searchSliceOptions('cooling'), contains('fan_max_speed')); // by group
      expect(searchSliceOptions('stringing'), contains('travel_speed')); // by help
    });

    test('placed shape and advice', () {
      final cube = box(20, 20, 20);
      final (base, over, x, y, h) = placedShape(cube);
      expect([base, over, x, y, h], [400, 0, 20, 20, 20]);
      expect(placementAdvice(placedShape(cube), {}), isEmpty);
      final tall = placedShape(box(10, 10, 60));
      expect(placementAdvice(tall, {}).single, contains('Tall and thin'));
      expect(placementAdvice(tall, {'brim_type': 'outer_only'}), isEmpty);
      // A raised cube (bottom face 10 mm up) floating above a tiny pin: lots of overhang, little contact.
      final pin = box(1, 1, 10);
      final top = Float32List.fromList([for (var i = 0; i < cube.length; i++) i % 3 == 2 ? cube[i] + 10 : cube[i]]);
      final shape = placedShape(Float32List.fromList([...pin, ...top]));
      expect(shape.$2, closeTo(400, 1e-6));
      final advice = placementAdvice(shape, {});
      expect(advice.join(), contains('overhangs past 45°'));
      expect(advice.join(), contains('touches the plate'));
      expect(placementAdvice(shape, {'support': 'tree(auto)'}).join(), isNot(contains('overhangs')));
    });

    test('volume, area and rough grams', () {
      final (v, a) = volumeAndArea(box(10, 10, 10));
      expect([v, a], [closeTo(1000, 1e-6), closeTo(600, 1e-6)]);
      expect(roughGrams(1000, 600, 1.24), closeTo((720 > 1000 ? 1000 : 720 + (1000 - 720) * 0.15) / 1000 * 1.24, 1e-9));
    });

    test('largest flat face', () {
      // A wide flat slab: its biggest faces point up and down.
      final n = largestFlatNormal(box(50, 50, 2))!;
      expect(n.$3.abs(), closeTo(1, 1e-9));
      expect(largestFlatNormal([]), isNull);
    });

    test('rough print time before slicing', () {
      expect(roughPrintSeconds(12.4, 1.24, flow: 10), 1000);
      expect(roughPrintSeconds(10, 0), 0);
    });

    test('a screen tap finds the 3D point on the model', () {
      final cube = box(20, 20, 20);
      final cam = Camera.forBed([100, 100, 100]);
      fitCamera(cam, cube);
      final view = Projection(cam, const Size(800, 600));
      // Aim at the middle of triangle 2 (the top face) and get it back.
      final o = Float32List(2);
      final cx = (cube[18] + cube[21] + cube[24]) / 3, cy = (cube[19] + cube[22] + cube[25]) / 3;
      view.project(cx, cy, 20, o, 0);
      final hit = hitPoint(cube, view, Offset(o[0], o[1]), 2)!;
      expect(hit.$1, closeTo(cx, 1e-3));
      expect(hit.$2, closeTo(cy, 1e-3));
      expect(hit.$3, closeTo(20, 1e-3));
      expect(hitPoint(cube, view, const Offset(0, 0), 2), isNull); // misses
    });

    testWidgets('measure two points on the model', (t) async {
      final key = GlobalKey<MeshViewState>();
      await t.pumpWidget(MaterialApp(
          home: Scaffold(body: SizedBox(width: 800, height: 600, child: MeshView(key: key, mesh: box(40, 40, 40), bed: const [100, 100, 100], color: Colors.green)))));
      key.currentState!.fit();
      key.currentState!.toggleMeasure();
      await t.pump();
      expect(find.text('Tap a point on the model'), findsOneWidget);
      final c = t.getCenter(find.byType(MeshView));
      await t.tapAt(c);
      await t.pump();
      expect(find.text('Tap a second point'), findsOneWidget);
      await t.tapAt(c + const Offset(30, 0));
      await t.pump();
      expect(find.textContaining(' mm (ΔX '), findsOneWidget);
    });

    test('height colours run blue to red', () {
      expect(heightColor(0), const Color(0xFF2F6BFF));
      expect(heightColor(1), const Color(0xFFFF5470));
      expect(heightColor(0.5), const Color(0xFF3DDC97));
      expect(heightColor(-3), heightColor(0));
    });

    test('different parts packed in rows, centred, order kept', () {
      final p = packParts([(40, 40), (20, 10), (30, 20)], [100, 100, 100], gap: 5, margin: 5)!;
      // One row of 40 + 5 + 30 + 5 + 20 = 100 is too wide for 90: 20×10 wraps to row 2.
      expect(p.length, 3);
      expect(p[0].$2, lessThan(p[1].$2)); // the big part is in the first row
      expect(packParts([(200, 10)], [100, 100, 100]), isNull);
      expect(packParts([(80, 50), (80, 50)], [100, 100, 100]), isNull); // two rows of 50 don't fit 90
      expect(packParts(const [], [100, 100, 100]), isNull);
      expect(joinSoups([Float32List.fromList([1, 2]), Float32List.fromList([3])]).toList(), [1, 2, 3]);
    });

    test('copies arranged in the squarest grid that fits', () {
      final four = arrangeCopies(4, 20, 20, [100, 100, 100])!;
      expect(four, [(37.5, 37.5), (62.5, 37.5), (37.5, 62.5), (62.5, 62.5)]);
      expect(arrangeCopies(1, 20, 20, [100, 100, 100]), [(50.0, 50.0)]);
      expect(arrangeCopies(3, 80, 20, [100, 100, 100])!.length, 3); // one column
      expect(arrangeCopies(30, 20, 20, [100, 100, 100]), isNull);
      expect(arrangeCopies(0, 20, 20, [100, 100, 100]), isNull);
      // A bigger gap pushes copies apart.
      expect(arrangeCopies(2, 20, 20, [100, 100, 100], gap: 20)!.map((c) => c.$2), [30, 70]);
    });

    test('view presets and fit', () {
      final c = Camera.forBed([350, 350, 350]);
      viewFrom(c, 'top');
      expect(c.pitch, closeTo(1.55, 1e-9));
      fitCamera(c, box(20, 20, 20));
      expect([c.tx, c.ty, c.tz], [10, 10, 10]);
      expect(c.dist, lessThan(200));
      final (lo, hi) = meshBounds(box(5, 6, 7));
      expect([lo, hi], [
        [0, 0, 0],
        [5, 6, 7]
      ]);
    });
  });

  testWidgets('editor: undo/redo, exact size, fill the bed, profiles, search, section, slice delta', (t) async {
    SharedPreferences.setMockInitialValues({'slice.autoOrient': false});
    await settings.load();
    t.view.physicalSize = const Size(1400, 2200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = SlicerApi(MockClient((req) async => switch (req.url.path) {
          '/slicer/presets' => http.Response(
              jsonEncode({
                'printers': [
                  {'id': 'k2plus', 'name': 'K2', 'tools': 1, 'process': 'p', 'bed': [350, 350, 350],
                   'processes': ['p'], 'filaments': ['Generic PLA']},
                ]
              }),
              200),
          '/slicer/jobs' => http.Response('{"id":"j1"}', 200),
          _ => http.Response('{"state":"done","files":["tall.gcode"],"time":600,"weight":12.3}', 200),
        }));
    await t.pumpWidget(MaterialApp(
      home: SliceEditor(
          client: MoonrakerClient(host: '127.0.0.1', port: 1), name: 'tall.stl', model: toStl(box(20, 20, 60)), api: api),
    ));
    for (var i = 0; i < 40 && find.textContaining('About').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    expect(find.textContaining('20.0 × 20.0 × 60.0 mm'), findsOneWidget);
    expect(find.textContaining('at 15% infill'), findsOneWidget); // weight estimate

    // ⌘R turns the model 90° on the plate (20 × 20 footprint stays, so check by undo count).
    await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyR);
    await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await t.pump();
    expect(t.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.undo_rounded)).onPressed, isNotNull);
    await t.tap(find.byTooltip('Undo (⌘Z)'));
    await t.pump();

    // Undo / redo a turn.
    await t.tap(find.widgetWithText(TextButton, '90°').first);
    await t.pump();
    expect(find.textContaining('20.0 × 60.0 × 20.0 mm'), findsOneWidget);
    await t.tap(find.byTooltip('Undo (⌘Z)'));
    await t.pump();
    expect(find.textContaining('20.0 × 20.0 × 60.0 mm'), findsOneWidget);
    await t.tap(find.byTooltip('Redo (⇧⌘Z)'));
    await t.pump();
    expect(find.textContaining('20.0 × 60.0 × 20.0 mm'), findsOneWidget);
    await t.tap(find.byTooltip('Undo (⌘Z)'));
    await t.pump();

    // Exact size: type a height, the rest follows.
    await t.ensureVisible(find.text('Exact size…'));
    await t.pump();
    await t.tap(find.text('Exact size…'));
    await t.pumpAndSettle();
    await t.enterText(find.widgetWithText(TextField, 'Height'), '12 cm'); // other units work here too
    await t.tap(find.text('Apply'));
    await t.pumpAndSettle();
    expect(find.textContaining('40.0 × 40.0 × 120.0 mm'), findsOneWidget);

    // Fill the bed: as tall as the printer.
    await t.ensureVisible(find.text('Fill the bed'));
    await t.pump();
    await t.tap(find.text('Fill the bed'));
    await t.pump();
    expect(find.textContaining('× 350.0 mm'), findsOneWidget);

    // Quick profile and search.
    await t.ensureVisible(find.widgetWithText(ChoiceChip, 'Draft'));
    await t.pump();
    await t.tap(find.widgetWithText(ChoiceChip, 'Draft'));
    await t.pump();
    expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Draft')).selected, isTrue);
    expect(find.text('0.28'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Find a setting (seam, brim, fan…)'), 'brim');
    await t.pump();
    expect(find.widgetWithText(TextFormField, 'Layer height'), findsNothing);
    expect(find.widgetWithText(TextFormField, 'Brim width'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Find a setting (seam, brim, fan…)'), '');
    await t.pump();

    // Clear one setting back to the preset.
    await t.tap(find.descendant(
        of: find.widgetWithText(TextFormField, 'Layer height'), matching: find.byTooltip('Back to the preset')));
    await t.pump();
    expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Draft')).selected, isFalse);

    // Copy settings.
    String? copied;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await t.tap(find.byTooltip('Copy these settings'));
    await t.pump();
    expect(jsonDecode(copied!)['values']['wall_loops'], '2');

    // Section view shows its slider.
    await t.tap(find.byTooltip('Section view: cut the model at a height'));
    await t.pump();
    expect(find.byType(RotatedBox), findsOneWidget);

    // Slice twice: the second result compares with the first.
    for (var round = 0; round < 2; round++) {
      await t.tap(find.widgetWithText(FilledButton, 'Slice'));
      for (var i = 0; i < 40 && find.text('Continue to print').evaluate().isEmpty; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
        await t.pump();
      }
      if (round == 0) {
        expect(find.textContaining('Than the last slice'), findsNothing);
        await t.tap(find.text('Back to editing'));
        await t.pump();
      }
    }
    expect(find.text('Than the last slice: same time · same filament'), findsOneWidget);
    expect(recentSlices('tall.stl').length, 2);
    expect(recentSlices('tall.stl').first['weight'], 12.3);
    expect(recentSlices('other.stl'), isEmpty);
  });

  testWidgets('copies are sliced as one placed mesh', (t) async {
    SharedPreferences.setMockInitialValues({'slice.autoOrient': false});
    await settings.load();
    t.view.physicalSize = const Size(1400, 2200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final jobs = <http.Request>[];
    final api = SlicerApi(MockClient((req) async => switch (req.url.path) {
          '/slicer/presets' => http.Response(
              jsonEncode({
                'printers': [
                  {'id': 'k2plus', 'name': 'K2', 'tools': 1, 'process': 'p', 'bed': [350, 350, 350],
                   'processes': ['p'], 'filaments': ['Generic PLA']},
                ]
              }),
              200),
          '/slicer/jobs' => (jobs..add(req), http.Response('{"id":"j1"}', 200)).$2,
          _ => http.Response('{"state":"done","files":["c.gcode"],"time":60,"weight":1}', 200),
        }));
    await t.pumpWidget(MaterialApp(
      home: SliceEditor(client: MoonrakerClient(host: '127.0.0.1', port: 1), name: 'c.stl', model: toStl(box(20, 20, 20)), api: api),
    ));
    for (var i = 0; i < 40 && find.byTooltip('One copy more').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await t.tap(find.byTooltip('One copy more'));
    await t.tap(find.byTooltip('One copy more'));
    await t.pump();
    expect(find.text('arranged on the plate'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Slice'));
    for (var i = 0; i < 40 && jobs.isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    expect(parseStl(jobs.single.bodyBytes).triangles, 36); // three 12-triangle cubes
  });

  testWidgets('another model on the plate is packed beside it and sliced with it', (t) async {
    SharedPreferences.setMockInitialValues({'slice.autoOrient': false});
    await settings.load();
    t.view.physicalSize = const Size(1400, 2200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final jobs = <http.Request>[];
    final api = SlicerApi(MockClient((req) async => switch (req.url.path) {
          '/slicer/presets' => http.Response(
              jsonEncode({
                'printers': [
                  {'id': 'k2plus', 'name': 'K2', 'tools': 1, 'process': 'p', 'bed': [350, 350, 350],
                   'processes': ['p'], 'filaments': ['Generic PLA']},
                ]
              }),
              200),
          '/slicer/jobs' => (jobs..add(req), http.Response('{"id":"j1"}', 200)).$2,
          _ => http.Response('{"state":"done","files":["c.gcode"],"time":60,"weight":1}', 200),
        }));
    await t.pumpWidget(MaterialApp(
      home: SliceEditor(client: MoonrakerClient(host: '127.0.0.1', port: 1), name: 'c.stl', model: toStl(box(20, 20, 20)), api: api),
    ));
    for (var i = 0; i < 40 && find.text('Add a model…').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    final state = t.state(find.byType(SliceEditor)) as dynamic;
    await t.runAsync(() => state.addModelBytes('peg.stl', toStl(box(10, 10, 30))) as Future<void>);
    await t.pump();
    expect(find.textContaining('peg.stl · 10 × 10 × 30 mm'), findsOneWidget);
    expect(find.text('Models are arranged on the plate automatically.'), findsOneWidget);
    expect(find.text('Copies'), findsNothing);
    expect(find.textContaining('Main model: About'), findsOneWidget);
    expect(find.textContaining('All models on the plate: about'), findsOneWidget);
    // Turn the peg (10 × 10 footprint stays) and add another one.
    await t.tap(find.byTooltip('Turn peg.stl 90°'));
    await t.pump();
    await t.tap(find.byTooltip('Another peg.stl'));
    await t.pump();
    expect(find.textContaining('peg.stl · 10 × 10 × 30 mm'), findsNWidgets(2));
    await t.tap(find.byTooltip('Take peg.stl off the plate').first);
    await t.pump();
    await t.runAsync(() => state.addModelBytes('bar.stl', toStl(box(10, 20, 5))) as Future<void>);
    await t.pump();
    expect(find.textContaining('bar.stl · 10 × 20 × 5 mm'), findsOneWidget);
    await t.tap(find.byTooltip('Turn bar.stl 90°'));
    await t.pump();
    expect(find.textContaining('bar.stl · 20 × 10 × 5 mm'), findsOneWidget);
    await t.tap(find.byTooltip('Take bar.stl off the plate'));
    await t.pump();
    await t.tap(find.widgetWithText(FilledButton, 'Slice'));
    for (var i = 0; i < 40 && jobs.isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    final sent = parseStl(jobs.single.bodyBytes).v;
    expect(sent.length ~/ 9, 24);
    final (lo, hi) = meshBounds(sent);
    expect(lo[2], closeTo(0, 1e-3)); // both on the plate
    expect(hi[2], closeTo(30, 1e-3));
    expect(hi[0] - lo[0], closeTo(35, 1e-3)); // 20 + 5 gap + 10, side by side
  });

  test('slicing errors get a plain next step', () {
    expect(sliceErrorHint('SocketException: Connection refused'), contains('isn\'t answering'));
    expect(sliceErrorHint('Object is outside the print area'), contains('Fill the bed'));
    expect(sliceErrorHint('Invalid value for wall_loops'), contains('setting'));
    expect(sliceErrorHint('Something odd happened'), isNull);
  });

  test('layer count for the model height', () {
    expect(layerCountText(20, {}), 'about 100 layers of 0.2 mm (the usual height)');
    expect(layerCountText(20, {'layer_height': '0.12', 'initial_layer_print_height': '0.2'}), 'about 166 layers of 0.12 mm');
    expect(layerCountText(0.1, {}), 'about 1 layer of 0.2 mm (the usual height)');
    expect(layerCountText(0, {}), '');
    expect(fmtLayer(0.125), '0.125');
    expect(fmtLayer(1), '1');
  });

  test('slice settings in words', () {
    expect(settingsInWords({'layer_height': '0.12', 'support': 'tree(auto)'}), 'Layer height 0.12 mm, Supports Tree');
    expect(settingsInWords({'mystery': '1'}), 'mystery 1');
    expect(settingsInWords({}), '');
  });

  testWidgets('sliced before shows the settings each slice used', (t) async {
    SharedPreferences.setMockInitialValues({'slice.autoOrient': false});
    await settings.load();
    rememberSlice('c.stl', 'K2', {'time': 600, 'weight': 12}, settings: {'layer_height': '0.12', 'support': 'tree(auto)'});
    t.view.physicalSize = const Size(1400, 2200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = SlicerApi(MockClient((req) async => switch (req.url.path) {
          '/slicer/presets' => http.Response(
              jsonEncode({
                'printers': [
                  {'id': 'k2plus', 'name': 'K2', 'tools': 1, 'process': 'p', 'bed': [350, 350, 350],
                   'processes': ['p'], 'filaments': ['Generic PLA']},
                ]
              }),
              200),
          _ => http.Response('{}', 200),
        }));
    await t.pumpWidget(MaterialApp(
      home: SliceEditor(client: MoonrakerClient(host: '127.0.0.1', port: 1), name: 'c.stl', model: toStl(box(20, 20, 20)), api: api),
    ));
    for (var i = 0; i < 40 && find.text('Sliced before').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    expect(find.text('Layer height 0.12 mm, Supports Tree'), findsOneWidget);
  });

  test('settings search knows other slicers\' words', () {
    expect(searchSliceOptions('perimeters'), contains('wall_loops'));
    expect(searchSliceOptions('shells'), contains('wall_loops'));
    expect(searchSliceOptions('adhesion'), contains('brim_width'));
    expect(searchSliceOptions('part cooling'), contains('fan_min_speed'));
  });

  testWidgets('slice editor fits a small phone with large text', (t) async {
    SharedPreferences.setMockInitialValues({'slice.autoOrient': false});
    await settings.load();
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = SlicerApi(MockClient((req) async => switch (req.url.path) {
          '/slicer/presets' => http.Response(
              jsonEncode({
                'printers': [
                  {'id': 'k2plus', 'name': 'K2', 'tools': 1, 'process': 'p', 'bed': [350, 350, 350],
                   'processes': ['p'], 'filaments': ['Generic PLA']},
                ]
              }),
              200),
          _ => http.Response('{}', 200),
        }));
    final errs = <FlutterErrorDetails>[];
    final old = FlutterError.onError;
    FlutterError.onError = errs.add;
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.3)),
        child: SliceEditor(client: MoonrakerClient(host: '127.0.0.1', port: 1), name: 'a-long-model-name.stl', model: toStl(box(20, 20, 20)), api: api),
      ),
    ));
    for (var i = 0; i < 40 && find.byType(MeshView).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    // Scroll through the whole editor so every panel lays out.
    for (var i = 0; i < 15; i++) {
      await t.drag(find.byType(Scrollable).first, const Offset(0, -300), warnIfMissed: false);
      await t.pump();
    }
    FlutterError.onError = old;
    expect([for (final d in errs) d.exceptionAsString().split('\n').first], isEmpty);
  });

  testWidgets('after slicing, says when the printer is busy with another print', (t) async {
    SharedPreferences.setMockInitialValues({'slice.autoOrient': false});
    await settings.load();
    t.view.physicalSize = const Size(1400, 2200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final api = SlicerApi(MockClient((req) async => switch (req.url.path) {
          '/slicer/presets' => http.Response(
              jsonEncode({
                'printers': [
                  {'id': 'k2plus', 'name': 'K2', 'tools': 1, 'process': 'p', 'bed': [350, 350, 350],
                   'processes': ['p'], 'filaments': ['Generic PLA']},
                ]
              }),
              200),
          '/slicer/jobs' => http.Response('{"id":"j1"}', 200),
          _ => http.Response('{"state":"done","files":["c.gcode"],"time":60,"weight":1}', 200),
        }));
    final busy = MoonrakerClient(host: '127.0.0.1', port: 1)
      ..status.applyDelta({
        'print_stats': {'state': 'printing'},
      });
    await t.pumpWidget(MaterialApp(
      home: SliceEditor(client: busy, name: 'c.stl', model: toStl(box(20, 20, 20)), api: api),
    ));
    for (var i = 0; i < 40 && find.byType(MeshView).evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    await t.tap(find.widgetWithText(FilledButton, 'Slice'));
    for (var i = 0; i < 60 && find.text('Continue to print').evaluate().isEmpty; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 50)));
      await t.pump();
    }
    expect(find.textContaining('busy with another print'), findsOneWidget);
  });
}
