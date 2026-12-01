import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/slice_where.dart';

void main() {
  test('regression: very long names are cut, keeping the extension', () {
    final n = safeModelName('${'a' * 300}.stl');
    expect(n.length, 120);
    expect(n, endsWith('.stl'));
    expect(safeModelName('short.3mf'), 'short.3mf');
  });

  test('regression: a different model with the same name is kept, not overwritten', () {
    final dir = Directory.systemTemp.createTempSync('ph');
    addTearDown(() => dir.deleteSync(recursive: true));
    final a = Uint8List.fromList([1, 2, 3]), b = Uint8List.fromList([4, 5, 6]);
    final p1 = keepBothPath(dir.path, 'cube.stl', a);
    File(p1).writeAsBytesSync(a);
    expect(keepBothPath(dir.path, 'cube.stl', a), p1); // same file again: reuse it
    final p2 = keepBothPath(dir.path, 'cube.stl', b);
    expect(p2, endsWith('cube (2).stl'));
    File(p2).writeAsBytesSync(b);
    expect(keepBothPath(dir.path, 'cube.stl', Uint8List.fromList([9])), endsWith('cube (3).stl'));
    expect(keepBothPath(dir.path, 'noext', a), endsWith('noext'));
  });
}
