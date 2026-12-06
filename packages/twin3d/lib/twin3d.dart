import 'dart:typed_data';

import 'package:flutter/services.dart';

/// One GPU-drawn 3D view (SceneKit on Metal, iPhone and Mac), shown with
/// `Texture(textureId: view.textureId)`.
class Twin3D {
  static const _ch = MethodChannel('printerhub/twin3d');
  final int textureId;
  Twin3D._(this.textureId);

  /// A new view, or null where the GPU renderer isn't available (tests, other
  /// platforms, no Metal): the caller keeps its own renderer.
  static Future<Twin3D?> create() async {
    try {
      final id = await _ch.invokeMethod<int>('create');
      return id == null ? null : Twin3D._(id);
    } catch (_) {
      return null;
    }
  }

  /// The model, once: per group its triangles (9 floats each), optional corner
  /// normals (int8 x 9) and per-triangle ARGB colours (alpha byte = material;
  /// 0 = the group's colour); [hinge] is the door's (group 4) hinge line x, y.
  Future<void> setModel(List<(Float32List, Int8List?, Uint32List?)> groups, {List<double>? hinge}) =>
      _ch.invokeMethod('setModel', {
        'id': textureId,
        'groups': [
          for (final (v, n, c) in groups)
            {'v': v, 'n': ?n, 'c': ?c?.buffer.asUint8List(c.offsetInBytes, c.lengthInBytes)},
        ],
        'hinge': ?hinge,
      });

  /// Line segments drawn with depth testing on the bed: x, y, z pairs (6 floats
  /// per segment, z above the bed) and an RGBA colour per segment.
  /// The whole toolpath, once per file: x1, y1, z, x2, y2 per segment and RGBA per segment,
  /// drawn as filament strands [width] wide and [height] tall. Hidden until [setPathCount].
  Future<void> setPath(Float32List segs, Uint8List rgba, {double width = 0.45, double height = 0.2}) =>
      _ch.invokeMethod('setPath', {'id': textureId, 'v': segs, 'c': rgba, 'w': width, 'h': height});

  /// Shows the first [n] segments of the path (how far the print has got). Cheap: nothing is rebuilt.
  Future<void> setPathCount(int n) => _ch.invokeMethod('setPathCount', {'id': textureId, 'n': n});

  Future<void> setLines(Float32List xyz, Uint8List rgba) =>
      _ch.invokeMethod('setLines', {'id': textureId, 'v': xyz, 'c': rgba});

  /// Draws a frame [w] x [h] pixels: the camera at [eye] looking at [target]
  /// with a vertical field of view [fovDegrees]; [offsets] is dx, dy, dz per group,
  /// [colors] the groups' own ARGB colours, [door] the door's angle (radians).
  Future<void> frame({
    required int w,
    required int h,
    required List<double> eye,
    required List<double> target,
    required double fovDegrees,
    required List<double> offsets,
    required List<int> colors,
    double door = 0,
    bool cutaway = false,
  }) => _ch.invokeMethod('frame', {
    'id': textureId,
    'w': w,
    'h': h,
    'eye': eye,
    'target': target,
    'fov': fovDegrees,
    'offsets': offsets,
    'colors': colors,
    'door': door,
    'cutaway': cutaway,
  });

  Future<void> dispose() => _ch.invokeMethod('dispose', {'id': textureId}).catchError((_) => null);
}
