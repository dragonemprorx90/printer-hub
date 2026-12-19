import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/gcode.dart';
import 'package:printer_hub/mesh.dart';
import 'package:printer_hub/moonraker.dart';
import 'package:printer_hub/printer_twin.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the head follows X/Y and the bed comes up to the nozzle by Z', () {
    final m = TwinModel(Float32List(0), Float32List(0), Float32List(0), Float32List(0), const [350, 350, 350], 200);
    final p = TwinPose.of(m, const [175, 175, 0.2]);
    expect(p.hx, 0);
    expect(p.hy, 0);
    expect(p.bedZ, closeTo(199.8, 1e-9)); // bed top just under the nozzle tip
    final corner = TwinPose.of(m, const [0, 350, 100]);
    expect(corner.hx, -175); // front-left origin -> bed-centred model
    expect(corner.hy, 175);
    expect(corner.bedZ, 100);
    final wild = TwinPose.of(m, const [-20, 999, 900]); // out of range: clamped to the bed
    expect(wild.hx, -175);
    expect(wild.hy, 175);
    expect(wild.bedZ, 200 - 350);
  });

  test('only layers at or below the current Z are drawn, centred on the bed', () {
    final g = parseGcode('G90\nM82\nG1 Z0.2\nG1 X10 Y10\nG1 X20 Y10 E1\nG1 Z0.4\nG1 X20 Y20 E2\n');
    final first = printedSoFar(g, 0.2, const [100, 100, 100]);
    expect(first.length, 5); // one segment: x1, y1, z, x2, y2
    expect(first.sublist(0, 5), [-40, -40, closeTo(0.2, 1e-6), -30, -40]);
    expect(printedSoFar(g, 0.4, const [100, 100, 100]).length, 10);
    expect(printedSoFar(g, 0.1, const [100, 100, 100]), isEmpty);
  });

  test('with file progress the part grows move by move, never past the Z', () {
    final g = parseGcode(
      'G90\nM82\nG1 Z0.2\nG1 X0 Y0\nG1 X10 Y0 E1\nG1 X10 Y10 E2\nG1 X0 Y10 E3\nG1 X0 Y0 E4\nG1 Z0.4\nG1 X10 Y0 E5\n',
    );
    expect(printedSoFar(g, 0.2, const [100, 100, 100], progress: 0.4).length ~/ 5, 2); // 2 of 5 moves
    expect(printedSoFar(g, 0.2, const [100, 100, 100], progress: 1).length ~/ 5, 4); // capped by Z
    expect(printedSoFar(g, 0.4, const [100, 100, 100], progress: 1).length ~/ 5, 5);
    expect(printedSoFar(g, 0.4, const [100, 100, 100], progress: 0).length, 0);
  });

  test('a plot draws only the pen-down moves, as one flat layer', () {
    final g = parsePenGcode(
      'G90\nG0 X10 Y10\nPEN_DOWN\nG1 X20 Y10\nG1 X20 Y20\nPEN_UP\nG0 X50 Y50\nPEN_DOWN\nG1 X60 Y50 ; last\nPEN_UP\n',
    );
    expect(g.layers.length, 1);
    expect(g.z, [0]);
    expect(g.segments, 3); // the travel to 50,50 is not drawn
    expect(g.layers[0].sublist(0, 4), [10, 10, 20, 10]);
    expect(printedSoFar(g, 0, const [100, 100, 100]).length ~/ 5, 3);
    expect(parsePenGcode('G1 X5 Y5\n').segments, 0); // never put down: nothing drawn
  });

  test('the next moves start where the progress is and stop at the count', () {
    final g = parseGcode(
      'G90\nM82\nG1 Z0.2\nG1 X0 Y0\nG1 X10 Y0 E1\nG1 X10 Y10 E2\nG1 X0 Y10 E3\nG1 Z0.4\nG1 X10 Y0 E4\n',
    );
    final ahead = nextMoves(g, 0.5, const [100, 100, 100], count: 2); // 4 moves, 2 done
    expect(ahead.length ~/ 5, 2);
    expect(ahead.sublist(0, 5), [-40, -40, closeTo(0.2, 1e-6), -50, -40]); // 10,10 -> 0,10
    expect(ahead[7], closeTo(0.4, 1e-6)); // then the next layer
    expect(nextMoves(g, 1, const [100, 100, 100]), isEmpty);
  });

  test('a finished job shows every layer (no Z or progress limit)', () {
    final g = parseGcode('G90\nM82\nG1 Z0.2\nG1 X0 Y0\nG1 X10 Y0 E1\nG1 Z0.4\nG1 X10 Y10 E2\nG1 Z0.6\nG1 X0 Y10 E3\n');
    final all = printedSoFar(g, double.infinity, const [100, 100, 100]);
    expect(all.length ~/ 5, g.segments);
    expect(all[all.length - 3], closeTo(0.6, 1e-6));
  });

  test('big jobs are thinned to the cap', () {
    final lines = StringBuffer('G90\nM82\nG1 Z0.2\n');
    for (var i = 1; i <= 1000; i++) {
      lines.writeln('G1 X${i % 50} Y${i % 37} E$i');
    }
    final out = printedSoFar(parseGcode(lines.toString()), 1, const [100, 100, 100], cap: 100);
    expect(out.length ~/ 5, lessThanOrEqualTo(100));
  });

  for (final id in ['k2plus', 'u1']) {
    test('the $id model loads in its moving groups', () async {
      final m = await TwinModel.load(id);
      expect(m, isNotNull);
      expect(m!.frame.length ~/ 9, greaterThan(1000));
      expect(m.bed.length ~/ 9, greaterThan(10));
      expect(m.head.length ~/ 9, greaterThan(100));
      expect(m.tipZ, greaterThan(100));
      // The head is stored with the nozzle tip at its origin: nothing hangs below it.
      var low = double.infinity;
      for (var i = 2; i < m.head.length; i += 3) {
        if (m.head[i] < low) low = m.head[i];
      }
      expect(low, closeTo(0, 1.5));
    });
  }

  test('the painter draws a printer, a job and the live layer', () async {
    final m = (await TwinModel.load('k2plus'))!;
    final g = parseGcode('G90\nM82\nG1 Z0.2\nG1 X100 Y100 E1\nG1 X200 Y100 E2\n');
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    TwinPainter(
      m,
      TwinPose.of(m, const [150, 100, 0.2]),
      Camera(-1.6, 0.4, 1500, 0, 0, 90),
      printedSoFar(g, 0.2, m.size),
      0.2,
      frame: Colors.grey,
      bed: Colors.black,
      metal: Colors.white,
      head: Colors.teal,
      print: Colors.orange,
      now: Colors.yellow,
    ).paint(canvas, const Size(400, 300));
    final image = await recorder.endRecording().toImage(400, 300);
    final px = (await image.toByteData())!;
    var lit = 0;
    for (var i = 0; i < px.lengthInBytes; i += 4) {
      if (px.getUint8(i + 3) > 0) lit++;
    }
    expect(lit, greaterThan(400 * 300 ~/ 20)); // the printer fills a good part of the view
  });

  test('the view repaints only when something drawn changes', () {
    final m = TwinModel.plain(const [200, 200, 200]);
    final printed = Float32List(0);
    TwinPainter make(Camera cam, List<double> pos, {Color head = Colors.teal}) => TwinPainter(
      m,
      TwinPose.of(m, pos),
      cam,
      printed,
      -1,
      frame: Colors.grey,
      bed: Colors.black,
      metal: Colors.white,
      head: head,
      print: Colors.orange,
      now: Colors.yellow,
    );
    final cam = Camera(-1.6, 0.4, 900, 0, 0, 50);
    final a = make(cam, const [10, 10, 1]);
    // A rebuild around the view (menu, clock) with nothing changed: no repaint.
    expect(make(cam, const [10, 10, 1]).shouldRepaint(a), isFalse);
    expect(make(cam, const [11, 10, 1]).shouldRepaint(a), isTrue); // the head moved
    expect(make(cam, const [10, 10, 1], head: Colors.orange).shouldRepaint(a), isTrue); // it heated
    cam.yaw += 0.1; // orbiting changes the same camera in place
    expect(make(cam, const [10, 10, 1]).shouldRepaint(a), isTrue);
  });

  test('time left reads in minutes, then hours and minutes', () {
    expect(timeLeftText(30), '1 min left');
    expect(timeLeftText(12 * 60), '12 min left');
    expect(timeLeftText(65 * 60), '1 h 05 left');
  });

  test('the part takes the active U1 lane colour, kept visible on the bed', () {
    final s = PrinterStatus()
      ..applyDelta({
        'toolhead': {'extruder': 'extruder1'},
        'AFC_lane lane1': {'map': 'T0', 'load': true, 'color': '#FF0000'},
        'AFC_lane lane2': {'map': 'T1', 'load': true, 'color': '#0000FF'},
      });
    expect(partColor(s), const Color(0xFF0000FF));
    s.applyDelta({
      'AFC_lane lane2': {'color': '#000000'},
    });
    expect(partColor(s).computeLuminance(), greaterThan(0.08)); // black is lifted off the dark bed
    expect(partColor(PrinterStatus()), const Color(0xFFFFB25C)); // no lanes: warm orange
  });

  test('a plotter reads pen down at the saved height, up above it', () {
    final s = PrinterStatus()
      ..plotter = true
      ..applyDelta({
        'save_variables': {
          'variables': {'plot_zdown': 5.4},
        },
        'toolhead': {
          'position': [10, 10, 5.4, 0],
        },
      });
    expect(penDown(s), isTrue);
    s.applyDelta({
      'toolhead': {
        'position': [10, 10, 8.4, 0],
      },
    });
    expect(penDown(s), isFalse);
    expect(penDown(PrinterStatus()), isNull); // printers have no pen
  });

  testWidgets('Removed from bed clears the finished print, only after you confirm', (t) async {
    final c = MoonrakerClient(host: '127.0.0.1', port: 1); // not connected: nothing reaches a printer
    c.status
      ..online = true
      ..applyDelta({
        'print_stats': {'state': 'printing', 'filename': 'a.gcode'},
      });
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PrinterTwin(client: c)),
      ),
    );
    await t.pump();
    await t.pump();
    expect(find.text('Removed from bed'), findsNothing); // still printing
    c.status.applyDelta({
      'print_stats': {'state': 'complete'},
    });
    c.debugEmit();
    await t.pump(); // the status reaches the view
    await t.pump(); // and it rebuilds
    expect(find.text('Removed from bed'), findsOneWidget);
    sent() => c.console.where((l) => l.kind == ConsoleKind.sent).map((l) => l.text).toList();
    await t.tap(find.text('Removed from bed'));
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(sent(), isEmpty); // cancelled: nothing sent
    await t.tap(find.text('Removed from bed'));
    await t.pumpAndSettle();
    await t.tap(find.text('Clear'));
    await t.pump();
    expect(sent(), ['SDCARD_RESET_FILE']); // resets the finished file only: no motion, no heat
    await t.pumpAndSettle(const Duration(seconds: 1));
  });

  test('spools take the colour of the filament loaded in their slot', () {
    // Frame runs: 2 shell faces, a spool fed into T1 (3 faces), 1 plain face.
    final runs = [
      [2, 'EEEEEB', 's'],
      [3, '3DBE5B', 'f1'],
      [1, '6A6E75', ''],
    ];
    expect(parseFlagRuns(runs, 'f'), [(2, 3, 1)]);
    final tris = Float32List(6 * 9);
    final m = TwinModel(tris, Float32List(0), Float32List(0), Float32List(0), [100, 100, 100], 50,
        frameTint: partTints(runs, 6), filamentRuns: parseFlagRuns(runs, 'f'));
    final painted = m.withLive([null, 0xE72F1D, null, null], 0);
    expect(painted.frameTint!.sublist(2, 5), everyElement(0xFFE72F1D)); // the spool: T1's red
    expect(painted.frameTint!.sublist(0, 2), m.frameTint!.sublist(0, 2)); // shell untouched
    expect(painted.frameTint![5], m.frameTint![5]);
    expect(m.frameTint![2], 0xFF3DBE5B); // the shared model itself is not changed
    // An empty or unknown slot keeps the model's own colour.
    expect(m.withLive([null, null, null, null], 0).frameTint!.sublist(2, 5), everyElement(0xFF3DBE5B));
  });

  test('the bundled U1 marks its four spools T0..T3', () {
    final meta = File('assets/printers/u1/meta.json').readAsStringSync();
    final runs = (jsonDecode(meta) as Map)['parts']['static'] as List;
    expect([for (final r in parseFlagRuns(runs, 'f')) r.$3]..sort(), [0, 1, 2, 3]);
  });

  test('toolheads: docked when idle, the picked one on the carriage', () {
    // Frame: 1 wall face, then heads T0 and T1 in their docks (1 face each).
    final frameRuns = [
      [1, 'EEEEEB', ''],
      [1, 'DADCDF', 'p0'],
      [1, 'DADCDF', 'p1'],
    ];
    // Head group: the carriage (1 face) and the toolhead body on it (1 face).
    final headRuns = [
      [1, 'EEEEEB', ''],
      [1, 'DADCDF', 'h'],
    ];
    Float32List ones(int tris) => Float32List(tris * 9)..fillRange(0, tris * 9, 1);
    final m = TwinModel(ones(3), Float32List(0), Float32List(0), ones(2), [100, 100, 100], 50,
        parkedRuns: parseFlagRuns(frameRuns, 'p'), headBodyRuns: parseFlagRuns(headRuns, 'h'));
    expect(m.parkedRuns, [(1, 1, 0), (2, 1, 1)]);
    expect(m.headBodyRuns, [(1, 1, -1)]);
    bool shown(Float32List v, int tri) => v.sublist(tri * 9, tri * 9 + 9).any((x) => x != 0);

    // After a print: every head in its dock, nothing on the carriage but the carriage itself.
    final idle = m.withLive(const [], null);
    expect([shown(idle.frame, 1), shown(idle.frame, 2)], [true, true]);
    expect([shown(idle.head, 0), shown(idle.head, 1)], [true, false]);

    // Printing with T1: its dock is empty and it rides on the carriage.
    final t1 = m.withLive(const [], 1);
    expect([shown(t1.frame, 0), shown(t1.frame, 1), shown(t1.frame, 2)], [true, true, false]);
    expect(shown(t1.head, 1), isTrue);
    expect(shown(m.frame, 2), isTrue); // the shared model itself is not changed
  });

  test('the bundled U1 has four docked heads and a carriage head', () {
    final parts = (jsonDecode(File('assets/printers/u1/meta.json').readAsStringSync()) as Map)['parts'] as Map;
    expect([for (final r in parseFlagRuns(parts['static'] as List, 'p')) r.$3]..sort(), [0, 1, 2, 3]);
    expect(parseFlagRuns(parts['head'] as List, 'h'), hasLength(1));
  });

  test('GPU toolpath: uploaded once, the printed count matches the part so far', () {
    // 3 layers x 4 segments, a square per layer.
    final b = StringBuffer('G90\nM83\n');
    for (final z in [0.2, 0.4, 0.6]) {
      b.write('G1 Z$z\nG1 X10 Y10\nG1 X20 Y10 E1\nG1 X20 Y20 E1\nG1 X10 Y20 E1\nG1 X10 Y10 E1\n');
    }
    final g = parseGcode(b.toString());
    const size = [100.0, 100.0, 100.0];
    final (:segs, :step) = gpuPath(g, size);
    expect([segs.length ~/ 5, step], [12, 1]);
    // Every height and progress: the GPU shows exactly the segments the line view draws.
    for (final z in [0.0, 0.2, 0.3, 0.4, 0.6, 5.0]) {
      for (final p in [null, 0.0, 0.1, 0.25, 0.5, 0.74, 1.0]) {
        expect(gpuPathCount(g, step, 12, z, p), printedSoFar(g, z, size, progress: p).length ~/ 5, reason: 'z $z p $p');
      }
    }
    // A huge file is thinned the same way for both: count never runs past the path.
    final thin = gpuPath(g, size, cap: 5);
    expect(thin.step, 3);
    expect(gpuPathCount(g, thin.step, thin.segs.length ~/ 5, 5, 1), thin.segs.length ~/ 5);
  });

  test('progress: segments made at a file byte are exact, not a byte share', () {
    const text = '; header that has no moves at all, only a long comment\n'
        'G90\nM82\nG1 Z0.2\nG1 X0 Y0\nG1 X10 Y0 E1\nG1 X10 Y10 E2\nG1 Z0.4\nG1 X0 Y10 E3\n';
    final g = parseGcode(text);
    expect(g.segments, 3);
    int endOf(String line) => text.indexOf(line) + line.length + 1;
    expect(g.segmentsAt(0), 0);
    expect(g.segmentsAt(endOf('G1 X10 Y0 E1') - 1), 0); // that line not read yet
    expect(g.segmentsAt(endOf('G1 X10 Y0 E1')), 1);
    expect(g.segmentsAt(endOf('G1 X10 Y10 E2')), 2);
    expect(g.segmentsAt(text.length), 3);
  });

  test('bed model: the plate top is moved to z 0, where the part is drawn', () {
    // A plate 1.1 mm up (as the U1 export has it) and a clip far out at the edge, higher.
    final bed = Float32List.fromList([0, 0, 1.1, 10, 0, 1.1, 0, 10, -60, 130, 130, 5, 0, 0, 0, 0, 0, 0]);
    bedTopToZero(bed, 270, 270);
    expect(bed[2], closeTo(0, 1e-6));
    expect(bed[8], closeTo(-61.1, 1e-4));
    expect(bed[11], closeTo(3.9, 1e-6)); // the edge clip moves with it, not used as the top
  });
}
