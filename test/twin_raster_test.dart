import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/twin_raster.dart';

// A camera at (0, -100, 0) looking along +y; focal 50, image 100 x 100.
const view = [0.0, -100.0, 0.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0, 50.0, 50.0, 50.0];

// A big triangle facing the camera at depth y (winding seen as front-facing).
Float32List tri(double y) => Float32List.fromList([-60, y, -60, 60, y, -60, 0, y, 80]);

RasterFrame frame(int n, {bool cutaway = false}) =>
    RasterFrame(100, 100, view, List.filled(n * 3, 0.0), List.filled(n, 0xFF000000), cutaway);

int px(Uint8List img, int x, int y, int c) => img[(y * 100 + x) * 4 + c];

void main() {
  test('the nearer surface wins whatever order it is drawn in', () {
    final near = RasterGroup(tri(0), null, Uint32List.fromList([0xFFFF0000])); // red, 100 mm away
    final far = RasterGroup(tri(50), null, Uint32List.fromList([0xFF0000FF])); // blue, 150 mm away
    for (final order in [
      [near, far],
      [far, near],
    ]) {
      final img = rasterize(order, frame(2)).$1;
      expect(px(img, 50, 55, 0), greaterThan(100)); // red
      expect(px(img, 50, 55, 2), 0);
      expect(px(img, 50, 55, 3), 255);
    }
    expect(px(rasterize([near], frame(1)).$1, 2, 2, 3), 0); // nothing drawn there: transparent
  });

  test('a decal flush on a cover always shows', () {
    final cover = RasterGroup(tri(0), null, Uint32List.fromList([0xFFEEEEEE]));
    final decal = RasterGroup(tri(0), null, Uint32List.fromList([(rasterDecal << 24) | 0x000000]));
    for (final order in [
      [cover, decal],
      [decal, cover],
    ]) {
      expect(px(rasterize(order, frame(2)).$1, 50, 55, 0), 0); // the black logo, not the white cover
    }
  });

  test('glass tints what is behind it and never covers what is in front', () {
    final back = RasterGroup(tri(50), null, Uint32List.fromList([0xFFFFFFFF]));
    final glass = RasterGroup(tri(0), null, Uint32List.fromList([(rasterDarkGlass << 24) | 0x000000]));
    final r = px(rasterize([back, glass], frame(2)).$1, 50, 55, 0);
    expect(r, greaterThan(20)); // the white behind still shows through
    expect(r, lessThan(200)); // darkened by the smoked glass
    final front = RasterGroup(tri(-50), null, Uint32List.fromList([0xFFFF0000]));
    final img = rasterize([back, glass, front], frame(3)).$1;
    expect(px(img, 50, 55, 2), 0); // the red part in front of the glass is untouched
    expect(px(img, 50, 55, 0), greaterThan(100));
  });

  test('inside parts are only drawn in the see-through view', () {
    final inner = RasterGroup(tri(0), null, Uint32List.fromList([(rasterInside << 24) | 0x00FF00]));
    expect(px(rasterize([inner], frame(1)).$1, 50, 55, 3), 0);
    expect(px(rasterize([inner], frame(1, cutaway: true)).$1, 50, 55, 1), greaterThan(100));
  });

  test('the depth buffer marks solid parts, not glass', () {
    final solid = RasterGroup(tri(0), null, Uint32List.fromList([0xFFFF0000]));
    final glass = RasterGroup(tri(-50), null, Uint32List.fromList([(rasterGlass << 24) | 0xFFFFFF]));
    final (_, depth) = rasterize([solid, glass], frame(2));
    expect(depth[55 * 100 + 50], closeTo(1 / 100, 1e-4)); // the solid part 100 mm away, not the glass at 50
    expect(depth[2 * 100 + 2], 0); // empty
  });

  test('a group turns about its hinge line (the door opening)', () {
    final door = RasterGroup(tri(0), null, Uint32List.fromList([0xFFFF0000]));
    final f = frame(1);
    // Shut: the door covers the middle of the picture.
    expect(px(rasterize([door], f).$1, 50, 55, 3), 255);
    // Turned 90° about a vertical line at x = -60 (its left edge): it now points
    // straight at the camera, so the middle of the picture is empty.
    final open = RasterFrame(100, 100, view, f.offsets, f.groupColors, false, [-math.pi / 2, -60, 0]);
    expect(px(rasterize([door], open).$1, 50, 55, 3), 0);
  });

  test('strips drawn apart join into the same picture', () {
    final g = [
      RasterGroup(tri(0), null, Uint32List.fromList([0xFFFF0000])),
      RasterGroup(tri(50), null, Uint32List.fromList([0xFF0000FF])),
    ];
    final f = frame(2);
    final whole = rasterize(g, f).$1;
    final top = rasterize(g, f.strip(0, 37)).$1, rest = rasterize(g, f.strip(37, 100)).$1;
    expect(top.length, 100 * 37 * 4);
    // Equal away from the cut (edge smoothing looks one row across it).
    expect(top.sublist(0, 100 * 35 * 4), whole.sublist(0, 100 * 35 * 4));
    expect(rest.sublist(100 * 2 * 4), whole.sublist(100 * 39 * 4));
  });

  test('the background worker returns the same picture', () async {
    final g = [
      RasterGroup(tri(0), null, Uint32List.fromList([0xFFFF0000])),
    ];
    final w = await TwinRasterWorker.start(g);
    addTearDown(w.dispose);
    expect((await w.render(frame(1)))!.$1, rasterize(g, frame(1)).$1);
  });
}
