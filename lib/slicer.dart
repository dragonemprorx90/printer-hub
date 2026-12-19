import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import 'gcode.dart';
import 'mesh.dart';
import 'moonraker.dart';
import 'relay.dart';
import 'settings.dart';
import 'tools_calc.dart' show parseWithUnit;
import 'tools_materials.dart' show findMaterial;
import 'tools_mesh.dart';
import 'tools_reference_page.dart' show GcodeInspectorPage;
import 'tools_slice_tools.dart';
import 'ui.dart';

/// Files the app slices on the home bridge (3MF too, when it isn't sliced yet).
const modelExt = ['stl', 'step', 'stp', 'obj'];

class SlicePrinter {
  final String id, name, process;
  final int tools;
  final List<String> processes, filaments;

  /// Build volume in mm. Null from a slicer older than the editor, which
  /// can't take placement or print settings.
  final List<double>? bed;
  SlicePrinter.fromJson(Map<String, dynamic> j)
    : id = '${j['id']}',
      name = '${j['name']}',
      process = '${j['process']}',
      tools = (j['tools'] as num?)?.toInt() ?? 1,
      bed = j['bed'] is List ? [for (final v in j['bed'] as List) (v as num).toDouble()] : null,
      processes = [for (final p in j['processes'] as List) '$p'],
      filaments = [for (final f in j['filaments'] as List) '$f'];
}

/// The slicer container next to the home bridge (slicer/server.py), reached
/// through the relay. Only the path and query matter; the bridge forwards
/// /slicer/* to 127.0.0.1 on its own machine.
class SlicerApi {
  final http.Client h;
  SlicerApi(this.h);

  Uri _u(String path, [Map<String, String>? q]) =>
      Uri(scheme: 'http', host: 'bridge', path: '/slicer/$path', queryParameters: q);

  static dynamic _decode(http.Response r) {
    if (r.statusCode == 200) return jsonDecode(r.body);
    throw MoonrakerError(slicerError(r.statusCode, r.body));
  }

  Future<List<SlicePrinter>> presets() async => [
    for (final p in (_decode(await h.get(_u('presets'))) as Map)['printers'] as List)
      SlicePrinter.fromJson(p as Map<String, dynamic>),
  ];

  Future<String> start(
    Uint8List model, {
    required String name,
    required String printer,
    required String process,
    required List<String> filaments,
    int tool = 0,
    String folder = '',
    String? settings,
    bool placed = false,
  }) async {
    final r = await h.post(
      _u('jobs', {
        'printer': printer,
        'process': process,
        'filaments': filaments.join(';'),
        'tool': '$tool',
        'name': name,
        'folder': folder,
        'settings': ?settings,
        if (placed) 'arrange': '0',
      }),
      headers: {'content-type': 'application/octet-stream'},
      body: model,
    );
    return '${(_decode(r) as Map)['id']}';
  }

  /// [model] as a binary STL on [printer]'s plate (STEP and 3MF converted;
  /// [orient] lets Orca choose the orientation).
  Future<Uint8List> mesh(Uint8List model, {required String name, required String printer, bool orient = false}) async {
    final r = await h.post(
      _u('mesh', {'printer': printer, 'name': name, if (orient) 'orient': '1'}),
      headers: {'content-type': 'application/octet-stream'},
      body: model,
    );
    if (r.statusCode == 200) return r.bodyBytes;
    if (r.statusCode == 404 && r.body.contains('Not found')) {
      throw MoonrakerError('Update the slicer on your home bridge to view this model (setup guide, "Slicing").');
    }
    throw MoonrakerError(slicerError(r.statusCode, r.body));
  }

  Future<Map<String, dynamic>> job(String id) async =>
      (_decode(await h.get(_u('jobs/$id'))) as Map).cast<String, dynamic>();

  /// The first plate's G-code straight from the slicer, or null when it's no
  /// longer there (or the slicer is older than this).
  Future<Uint8List?> gcode(String id) async {
    final r = await h.get(_u('jobs/$id/gcode'));
    return r.statusCode == 200 ? r.bodyBytes : null;
  }
}

/// What to tell the user when the slicer answers [status] with [body].
@visibleForTesting
String slicerError(int status, String body) {
  // 502: the bridge couldn't reach the container. 404 without our JSON: a
  // bridge from before slicing, which sends /slicer/ on to the printer.
  if (status == 502 || (status == 404 && !body.contains('"error"'))) {
    return 'The slicer isn\'t running on your home bridge. Update it and add slicer to '
        'COMPOSE_PROFILES (setup guide, "Slicing").';
  }
  try {
    return '${(jsonDecode(body) as Map)['error']}';
  } catch (_) {
    return 'Slicer error (HTTP $status)';
  }
}

/// Build volumes when the slicer doesn't say (it always does since 1.24).
const _beds = {
  'k2plus': [350.0, 350.0, 350.0],
  'u1': [270.0, 270.0, 270.0],
};

/// One print setting the editor can change. Unset means "as in the preset".
class SliceOption {
  final String key, label, unit;
  final List<(String, String)>? choices; // (value, label)
  final bool filament;

  /// Allowed range and whole numbers only, checked as you type.
  final double? min, max;
  final bool integer;
  const SliceOption(
    this.key,
    this.label, {
    this.unit = '',
    this.choices,
    this.filament = false,
    this.min,
    this.max,
    this.integer = false,
  });
}

const sliceGroups = <(String, IconData, List<SliceOption>)>[
  (
    'Quality',
    Icons.layers_rounded,
    [
      SliceOption('layer_height', 'Layer height', unit: 'mm', min: 0.04, max: 0.6),
      SliceOption('initial_layer_print_height', 'First layer', unit: 'mm', min: 0.08, max: 0.6),
      SliceOption('wall_loops', 'Walls', min: 1, max: 20, integer: true),
      SliceOption('top_shell_layers', 'Top layers', min: 0, max: 50, integer: true),
      SliceOption('bottom_shell_layers', 'Bottom layers', min: 0, max: 50, integer: true),
      SliceOption('sparse_infill_density', 'Infill', unit: '%', min: 0, max: 100),
      SliceOption(
        'sparse_infill_pattern',
        'Infill pattern',
        choices: [
          ('grid', 'Grid'),
          ('gyroid', 'Gyroid'),
          ('cubic', 'Cubic'),
          ('crosshatch', 'Cross hatch'),
          ('honeycomb', 'Honeycomb'),
          ('triangles', 'Triangles'),
          ('line', 'Line'),
          ('zig-zag', 'Rectilinear'),
          ('adaptivecubic', 'Adaptive cubic'),
          ('lightning', 'Lightning'),
        ],
      ),
      SliceOption(
        'seam_position',
        'Seam',
        choices: [('aligned', 'Aligned'), ('nearest', 'Nearest'), ('back', 'Back'), ('random', 'Random')],
      ),
      SliceOption(
        'ironing_type',
        'Ironing',
        choices: [
          ('no ironing', 'Off'),
          ('top', 'Top surfaces'),
          ('topmost', 'Topmost surface'),
          ('solid', 'All solid'),
        ],
      ),
      SliceOption('line_width', 'Line width', unit: 'mm', min: 0.1, max: 2),
      SliceOption(
        'wall_generator',
        'Wall style',
        choices: [('classic', 'Classic'), ('arachne', 'Arachne (varies width)')],
      ),
      SliceOption('only_one_wall_top', 'One wall on top', choices: [('1', 'On'), ('0', 'Off')]),
      SliceOption('detect_thin_wall', 'Thin walls', choices: [('1', 'Print them'), ('0', 'Skip them')]),
      SliceOption(
        'top_surface_pattern',
        'Top pattern',
        choices: [
          ('monotonic', 'Monotonic'),
          ('monotonicline', 'Monotonic line'),
          ('zig-zag', 'Rectilinear'),
          ('alignedrectilinear', 'Aligned rectilinear'),
          ('concentric', 'Concentric'),
          ('hilbertcurve', 'Hilbert curve'),
          ('archimedeanchords', 'Archimedean chords'),
          ('octagramspiral', 'Octagram spiral'),
        ],
      ),
      SliceOption('spiral_mode', 'Vase mode', choices: [('0', 'Off'), ('1', 'On (one wall, no top)')]),
      SliceOption(
        'fuzzy_skin',
        'Fuzzy skin',
        choices: [('none', 'Off'), ('external', 'Outside'), ('all', 'All walls')],
      ),
      SliceOption('fuzzy_skin_thickness', 'Fuzzy skin depth', unit: 'mm', min: 0.05, max: 1),
    ],
  ),
  (
    'Supports',
    Icons.foundation_rounded,
    [
      SliceOption('support', 'Supports', choices: [('off', 'Off'), ('normal(auto)', 'Normal'), ('tree(auto)', 'Tree')]),
      SliceOption('support_threshold_angle', 'Overhang angle', unit: '°', min: 0, max: 90),
      SliceOption('support_on_build_plate_only', 'Supports from', choices: [('1', 'Plate only'), ('0', 'Everywhere')]),
      SliceOption(
        'brim_type',
        'Brim',
        choices: [('auto_brim', 'Auto'), ('no_brim', 'Off'), ('outer_only', 'Outer'), ('brim_ears', 'Ears')],
      ),
      SliceOption('brim_width', 'Brim width', unit: 'mm', min: 0, max: 50),
      SliceOption('support_top_z_distance', 'Support gap', unit: 'mm', min: 0, max: 1),
      SliceOption('raft_layers', 'Raft layers', min: 0, max: 10, integer: true),
      SliceOption('skirt_loops', 'Skirt loops', min: 0, max: 10, integer: true),
      SliceOption('enable_prime_tower', 'Prime tower', choices: [('1', 'On'), ('0', 'Off')]),
    ],
  ),
  (
    'Speed and flow',
    Icons.speed_rounded,
    [
      SliceOption('outer_wall_speed', 'Outer wall', unit: 'mm/s', min: 5, max: 1000),
      SliceOption('inner_speed', 'Inner + infill', unit: 'mm/s', min: 5, max: 1000),
      SliceOption('top_surface_speed', 'Top surface', unit: 'mm/s', min: 5, max: 1000),
      SliceOption('initial_layer_speed', 'First layer', unit: 'mm/s', min: 5, max: 500),
      SliceOption('travel_speed', 'Travel', unit: 'mm/s', min: 20, max: 1000),
      SliceOption('bridge_speed', 'Bridges', unit: 'mm/s', min: 5, max: 500),
      SliceOption('gap_infill_speed', 'Gap fill', unit: 'mm/s', min: 5, max: 500),
      SliceOption('ironing_speed', 'Ironing', unit: 'mm/s', min: 5, max: 200),
      SliceOption('default_acceleration', 'Acceleration', unit: 'mm/s²', min: 100, max: 50000),
      SliceOption('enable_overhang_speed', 'Slow down overhangs', choices: [('1', 'On'), ('0', 'Off')]),
      SliceOption('enable_arc_fitting', 'Arc fitting (G2/G3)', choices: [('0', 'Off'), ('1', 'On')]),
      SliceOption('filament_flow_ratio', 'Flow ratio', filament: true, min: 0.5, max: 1.5),
      SliceOption('filament_max_volumetric_speed', 'Max flow', unit: 'mm³/s', filament: true, min: 1, max: 100),
      SliceOption('filament_retraction_length', 'Retraction', unit: 'mm', filament: true, min: 0, max: 10),
    ],
  ),
  (
    'Size and fit',
    Icons.straighten_rounded,
    [
      SliceOption('elefant_foot_compensation', 'Elephant foot', unit: 'mm', min: 0, max: 1),
      SliceOption('xy_hole_compensation', 'Hole size', unit: 'mm', min: -1, max: 1),
      SliceOption('xy_contour_compensation', 'Outer size', unit: 'mm', min: -1, max: 1),
      SliceOption('infill_wall_overlap', 'Infill/wall overlap', unit: '%', min: 0, max: 100),
    ],
  ),
  (
    'Temperature',
    Icons.thermostat_rounded,
    [
      SliceOption('nozzle_temperature', 'Nozzle', unit: '°C', filament: true, min: 150, max: 350),
      SliceOption('bed_temperature', 'Bed', unit: '°C', filament: true, min: 0, max: 120),
    ],
  ),
  (
    'Cooling',
    Icons.air_rounded,
    [
      SliceOption('fan_min_speed', 'Part fan min', unit: '%', filament: true, min: 0, max: 100),
      SliceOption('fan_max_speed', 'Part fan max', unit: '%', filament: true, min: 0, max: 100),
      SliceOption('overhang_fan_speed', 'Fan on overhangs', unit: '%', filament: true, min: 0, max: 100),
      SliceOption(
        'close_fan_the_first_x_layers',
        'No fan for the first',
        unit: 'layers',
        filament: true,
        min: 0,
        max: 20,
        integer: true,
      ),
      SliceOption('slow_down_layer_time', 'Min layer time', unit: 's', filament: true, min: 0, max: 60),
    ],
  ),
];

/// What's wrong with [text] for [o] ("Between 0.04 and 0.6 mm"), or null
/// when it's fine or empty (empty = use the preset). Accepts a decimal comma.
String? sliceOptionError(SliceOption o, String text) {
  final t = text.trim().replaceAll(',', '.');
  if (t.isEmpty) return null;
  if (!_number.hasMatch(t)) return 'A number';
  final v = double.parse(t);
  if (o.integer && v != v.roundToDouble()) return 'Whole number';
  String n(double x) => x == x.roundToDouble() ? x.toStringAsFixed(0) : '$x';
  if ((o.min != null && v < o.min!) || (o.max != null && v > o.max!)) {
    return 'Between ${n(o.min ?? 0)} and ${n(o.max ?? double.infinity)}${o.unit.isEmpty ? '' : ' ${o.unit}'}';
  }
  return null;
}

/// Settings in [values] that don't go together, in words (empty: none).
@visibleForTesting
List<String> sliceWarnings(Map<String, String> values) {
  double? v(String k) => double.tryParse(values[k] ?? '');
  final lh = v('layer_height'), first = v('initial_layer_print_height');
  final fmin = v('fan_min_speed'), fmax = v('fan_max_speed');
  return [
    if (fmin != null && fmax != null && fmin > fmax) 'Part fan min is above max.',
    if (lh != null && lh > 0.32) 'Layers over 0.32 mm need a 0.6 mm nozzle or bigger.',
    if (first != null && lh != null && first < lh * 0.75) 'A first layer thinner than the others sticks less well.',
    if (values['support'] == 'off' && values.containsKey('support_threshold_angle'))
      'Overhang angle does nothing while supports are off.',
    if (values['brim_type'] == 'no_brim' && values.containsKey('brim_width'))
      'Brim width does nothing with the brim off.',
    if ((v('sparse_infill_density') ?? 50) < 10 && values['sparse_infill_pattern'] != 'lightning')
      'Under 10% infill: tops may sag. Lightning infill is made for this.',
    if (values['spiral_mode'] == '1' && (v('wall_loops') ?? 1) > 1)
      'Vase mode prints one wall: the Walls setting is ignored.',
    if (values['spiral_mode'] == '1' && (v('sparse_infill_density') ?? 0) > 0) 'Vase mode has no infill or top.',
    if (values['fuzzy_skin'] == 'none' && values.containsKey('fuzzy_skin_thickness'))
      'Fuzzy skin depth does nothing with fuzzy skin off.',
    if (values['enable_arc_fitting'] == '1') 'Arc fitting needs [gcode_arcs] in the printer\'s Klipper config.',
    if ((v('raft_layers') ?? 0) > 0 && values['brim_type'] != null && values['brim_type'] != 'no_brim')
      'A raft and a brim together: the brim goes around the raft.',
    if ((v('travel_speed') ?? 1e9) < (v('outer_wall_speed') ?? 0)) 'Travel is slower than printing: more stringing.',
    if ((v('initial_layer_speed') ?? 0) > 100) 'A first layer over 100 mm/s often doesn\'t stick.',
  ];
}

/// The `settings` JSON for POST /slicer/jobs from the editor's [values]
/// (option key -> value; missing keys keep the preset), or null if none.
/// Filament settings go to toolhead [tool], or to every toolhead when
/// [allTools] (a painted 3MF).
@visibleForTesting
String? settingsJson(Map<String, String> values, {required int tool, required int tools, bool allTools = false}) {
  final process = <String, String>{}, filament = <String, String>{};
  final filamentKeys = {
    for (final g in sliceGroups)
      for (final o in g.$3)
        if (o.filament) o.key,
  };
  values.forEach((k, v) {
    switch (k) {
      case 'support':
        process['enable_support'] = v == 'off' ? '0' : '1';
        if (v != 'off') process['support_type'] = v;
      case 'sparse_infill_density' || 'infill_wall_overlap':
        process[k] = '$v%';
      case 'inner_speed':
        for (final key in ['inner_wall_speed', 'sparse_infill_speed', 'internal_solid_infill_speed']) {
          process[key] = v;
        }
      default:
        (filamentKeys.contains(k) ? filament : process)[k] = v;
    }
  });
  if (process.isEmpty && filament.isEmpty) return null;
  return jsonEncode({
    'process': process,
    'filaments': [for (var i = 0; i < tools; i++) (allTools || i == tool) && filament.isNotEmpty ? filament : null],
  });
}

final _number = RegExp(r'^-?\d+(\.\d+)?$');

(Mesh, Mesh) _readStl(Uint8List b) {
  final m = parseStl(b);
  return (m, decimate(m));
}

/// Opens the slice editor for [model]: see it on the plate, move, turn and
/// scale it, change print settings, slice on the home bridge and look at the
/// layers. Returns the G-code files it put on the printer when the user goes
/// on to print (null if closed first).
Future<List<String>?> showSliceDialog(
  BuildContext context,
  MoonrakerClient client,
  String name,
  Uint8List model, {
  String folder = '',
}) => Navigator.push<List<String>>(
  context,
  MaterialPageRoute(
    builder: (_) => SliceEditor(client: client, name: name, model: model, folder: folder),
  ),
);

class SliceEditor extends StatefulWidget {
  final MoonrakerClient client;
  final String name, folder;
  final Uint8List model;

  /// The slicer to use instead of the one on the client's home bridge (tests).
  final SlicerApi? api;
  const SliceEditor({
    super.key,
    required this.client,
    required this.name,
    required this.model,
    this.folder = '',
    this.api,
  });
  @override
  State<SliceEditor> createState() => _SliceEditorState();
}

class _SliceEditorState extends State<SliceEditor> {
  SlicerApi? _api;
  void Function() _release = () {};
  List<SlicePrinter>? _printers;
  String? _error, _state;
  late SlicePrinter _p;
  late String _process;
  late List<String> _fils;
  int _tool = 0;
  bool _closed = false;
  Map<String, String> _values = {};

  // The model: full mesh for slicing, thinned one for drawing.
  (Mesh, Mesh)? _mesh, _original;
  String? _meshError;
  bool _meshBusy = false;

  // Placement history for undo / redo.
  final _undo = <Placement>[], _redo = <Placement>[];

  // Unscaled model volume (mm³) and surface (mm²), for the weight estimate.
  MeshStats? _stats;

  // The last two slicer results, to say what changed; the sliced G-code.
  Map<String, dynamic>? _last, _prev;
  Uint8List? _gcode;
  String _optQuery = '';

  // Copies of the model, arranged in a grid on the plate.
  int _copies = 1;
  double _gap = 5;

  /// Other models on the plate: (name, full mesh, thinned mesh, bounds).
  /// They are placed automatically next to the main model.
  final _extras = <(String, Mesh, Mesh, (List<double>, List<double>))>[];

  /// How each added model is turned (same order as [_extras]).
  final _extraRot = <Rot>[];

  /// Volume and surface of each added model, measured once when added.
  final _extraVA = <(double, double)>[];

  /// Rough grams of every model on the plate together, or null.
  double? get _allGrams {
    final g = _estimateGrams;
    if (g == null || _extras.isEmpty) return null;
    return g + _extraVA.fold(0.0, (a, x) => a + roughGrams(x.$1, x.$2, _density));
  }

  void _turnExtra(int k) => setState(() {
    final e = _extras[k];
    final rot = mulRot(axisRot(2, 90), _extraRot[k]);
    _extraRot[k] = rot;
    _extras[k] = (e.$1, e.$2, e.$3, turnedBounds(e.$2.v, rot, 1));
    _refresh();
  });

  void _duplicateExtra(int k) => setState(() {
    _extras.insert(k + 1, _extras[k]);
    _extraRot.insert(k + 1, _extraRot[k]);
    _extraVA.insert(k + 1, _extraVA[k]);
    _refresh();
  });

  /// Centres for the main model and each extra, or null if they don't fit.
  List<(double, double)>? get _packed {
    if (_extras.isEmpty) return null;
    final s = _size;
    return packParts(
      [(s[0], s[1]), for (final e in _extras) (e.$4.$2[0] - e.$4.$1[0], e.$4.$2[1] - e.$4.$1[1])],
      _bed,
      gap: _gap,
    );
  }

  /// The extras placed at their packed spots ([full] meshes or thinned ones).
  List<Float32List> _extraSoups(List<(double, double)> at, {required bool full}) => [
    for (final (i, e) in _extras.indexed)
      place(full ? e.$2.v : e.$3.v, Placement(rot: _extraRot[i], x: at[i + 1].$1, y: at[i + 1].$2), e.$4),
  ];

  /// Everything on the plate as one full-detail mesh, as it will be sliced.
  Float32List _sliceSoup() {
    final pk = _packed;
    if (pk == null) return _allCopies(_mesh!.$1.v);
    return joinSoups([
      place(_mesh!.$1.v, _place.copyWith(x: pk[0].$1, y: pk[0].$2), _scaled),
      ..._extraSoups(pk, full: true),
    ]);
  }

  Future<void> _addModel() async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['stl']);
    if (picked.isEmpty || !mounted) return;
    await addModelBytes(picked.first.name, await picked.first.readAsBytes());
  }

  bool _dragging = false;

  /// STL files dropped on the window go on the plate as more models.
  Future<void> _onDrop(DropDoneDetails d) async {
    setState(() => _dragging = false);
    if (_mesh == null || !_editor || _running || _done != null) {
      toast(context, 'Open the editor\'s plate first, then drop models on it', error: true);
      return;
    }
    for (final f in d.files) {
      if (!f.name.toLowerCase().endsWith('.stl')) {
        toast(context, '${f.name}: only STL files can be added here', error: true);
        continue;
      }
      await addModelBytes(f.name, await f.readAsBytes());
      if (!mounted) return;
    }
  }

  /// Puts the STL [bytes] on the plate as another model.
  @visibleForTesting
  Future<void> addModelBytes(String name, Uint8List bytes) async {
    try {
      final m = await compute(_readStl, bytes);
      if (!mounted) return;
      setState(() {
        _extras.add((name, m.$1, m.$2, turnedBounds(m.$1.v, identity, 1)));
        _extraRot.add(identity);
        _extraVA.add(volumeAndArea(m.$1.v));
        _copies = 1;
        _moved = true;
        _refresh();
      });
    } catch (e) {
      if (mounted) toast(context, 'Couldn\'t read $name: ${cleanError('$e')}', error: true);
    }
  }

  /// Where each copy goes; empty when they don't fit.
  List<Placement> get _placements {
    if (_copies <= 1) return [_place];
    final s = _size;
    final a = arrangeCopies(_copies, s[0], s[1], _bed, gap: _gap);
    return a == null ? const [] : [for (final (x, y) in a) _place.copyWith(x: x, y: y)];
  }

  /// [v] placed once per copy, as one triangle soup.
  Float32List _allCopies(Float32List v) {
    final ps = _placements.isEmpty ? [_place] : _placements;
    if (ps.length == 1) return place(v, ps.first, _scaled);
    final parts = [for (final p in ps) place(v, p, _scaled)];
    final out = Float32List(parts.fold(0, (n, x) => n + x.length));
    var o = 0;
    for (final x in parts) {
      out.setAll(o, x);
      o += x.length;
    }
    return out;
  }

  // Plate contact, overhangs and size of the placed (thinned) model.
  (double, double, double, double, double) _shape = (0, 0, 0, 0, 0);
  late Placement _place;
  (List<double>, List<double>) _bounds1 = (const [0, 0, 0], const [0, 0, 0]); // turned, scale 1
  Float32List _drawn = Float32List(0);
  bool _moved = false, _layFlat = false;
  final _view = GlobalKey<MeshViewState>();

  // After slicing.
  Map<String, dynamic>? _done;
  GcodeModel? _layers;
  String? _layersError;

  bool get _is3mf => widget.name.toLowerCase().endsWith('.3mf');
  bool get _running => _state != null && _error == null;
  bool get _editor => _p.bed != null; // the slicer takes placement and settings
  List<double> get _bed => _p.bed ?? _beds[_p.id] ?? const [256, 256, 256];

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void dispose() {
    _closed = true;
    _release();
    super.dispose();
  }

  Future<void> _open() async {
    try {
      if (widget.api != null) {
        _api = widget.api;
      } else {
        final (h, release) = await widget.client.bridgeClient();
        if (_closed) return release();
        _release = release;
        _api = SlicerApi(h);
      }
      final printers = await _api!.presets();
      if (!mounted) return;
      final want = settings.text('slice.printer', widget.client.isSnapmaker ? 'u1' : 'k2plus');
      setState(() {
        _printers = printers;
        _pick(printers.firstWhere((p) => p.id == want, orElse: () => printers.first));
      });
      await _loadMesh();
    } catch (e) {
      if (mounted) setState(() => _error = cleanError('$e'));
    }
  }

  /// [f] on the slicer; once more on a fresh link if the relay link dropped
  /// while the page was open (the relay closes idle links now and then).
  Future<V> _call<V>(Future<V> Function(SlicerApi) f) async {
    try {
      return await f(_api!);
    } on RelayError {
      if (widget.api != null || _closed) rethrow;
      _release();
      _release = () {};
      final (h, release) = await widget.client.bridgeClient();
      if (_closed) {
        release(); // the page closed while reconnecting: don't leave the link open
        rethrow;
      }
      _release = release;
      _api = SlicerApi(h);
      return f(_api!);
    }
  }

  /// Selects printer [p] with the choices remembered for it.
  void _pick(SlicePrinter p) {
    _p = p;
    final process = settings.text('slice.${p.id}.process', p.process);
    _process = p.processes.contains(process) ? process : p.process;
    final saved = settings.strings('slice.${p.id}.filaments');
    _fils = [
      for (var i = 0; i < p.tools; i++)
        i < saved.length && p.filaments.contains(saved[i]) ? saved[i] : p.filaments.first,
    ];
    _tool = settings.number('slice.${p.id}.tool', 0).toInt().clamp(0, p.tools - 1);
    try {
      _values = (jsonDecode(settings.text('slice.${p.id}.overrides', '{}')) as Map).cast<String, String>();
    } catch (_) {
      _values = {};
    }
    _place = Placement(
      x: _bed[0] / 2,
      y: _bed[1] / 2,
      rot: _mesh == null ? identity : _place.rot,
      scale: _mesh == null ? 1 : _place.scale,
    );
    if (_mesh != null) _refresh();
  }

  Future<void> _loadMesh() async {
    setState(() {
      _meshBusy = true;
      _meshError = null;
    });
    try {
      final stl = widget.name.toLowerCase().endsWith('.stl')
          ? widget.model
          : await _call((a) => a.mesh(widget.model, name: widget.name, printer: _p.id));
      final m = await compute(_readStl, stl);
      if (!mounted) return;
      setState(() {
        _mesh = _original = m;
        _place = Placement(x: _bed[0] / 2, y: _bed[1] / 2);
        _undo.clear();
        _redo.clear();
        _refresh(turned: true);
      });
      compute(meshStats, m.$1).then((st) {
        if (mounted) setState(() => _stats = st);
      }).ignore();
      // A 3MF keeps the designer's orientation; anything else gets Orca's best.
      if (_editor && !_is3mf && settings.flag('slice.autoOrient', true)) {
        _meshBusy = false;
        await _autoOrient(quiet: true);
      }
    } catch (e) {
      if (mounted) setState(() => _meshError = cleanError('$e'));
    } finally {
      if (mounted) setState(() => _meshBusy = false);
    }
  }

  /// Re-places the drawn mesh; [turned] after rotating or a new mesh.
  void _refresh({bool turned = false}) {
    final m = _mesh;
    if (m == null) return;
    if (turned) _bounds1 = turnedBounds(m.$1.v, _place.rot, 1);
    final packed = _packed;
    _drawn = packed == null
        ? _allCopies(m.$2.v)
        : joinSoups([
            place(m.$2.v, _place.copyWith(x: packed[0].$1, y: packed[0].$2), _scaled),
            ..._extraSoups(packed, full: false),
          ]);
    _shape = placedShape(_drawn);
  }

  (List<double>, List<double>) get _scaled =>
      ([for (final v in _bounds1.$1) v * _place.scale], [for (final v in _bounds1.$2) v * _place.scale]);

  /// Size of the placed model in mm.
  List<double> get _size => [for (var i = 0; i < 3; i++) (_bounds1.$2[i] - _bounds1.$1[i]) * _place.scale];

  bool get _fits {
    final s = _size, b = _bed;
    if (_copies > 1) return _placements.isNotEmpty && s[2] <= b[2] + 0.01;
    if (_extras.isNotEmpty) {
      return _packed != null && s[2] <= b[2] + 0.01 && _extras.every((e) => e.$4.$2[2] - e.$4.$1[2] <= b[2] + 0.01);
    }
    return _place.x - s[0] / 2 >= -0.01 &&
        _place.x + s[0] / 2 <= b[0] + 0.01 &&
        _place.y - s[1] / 2 >= -0.01 &&
        _place.y + s[1] / 2 <= b[1] + 0.01 &&
        s[2] <= b[2] + 0.01;
  }

  DateTime _lastEdit = DateTime(0);

  void _edit(Placement p, {bool turned = false}) => setState(() {
    // A drag or slider calls this many times a second: one history step
    // per gesture (edits less than 400 ms apart belong together).
    final now = DateTime.now();
    if (now.difference(_lastEdit) > const Duration(milliseconds: 400) || _undo.isEmpty) {
      _undo.add(_place);
      if (_undo.length > 50) _undo.removeAt(0);
    }
    _lastEdit = now;
    _redo.clear();
    _place = p;
    _moved = true;
    _refresh(turned: turned);
  });

  bool get _placeLocked => _mesh == null || _running || _meshBusy || _done != null;

  void _undoPlace() {
    if (_undo.isEmpty || _placeLocked) return;
    setState(() {
      _redo.add(_place);
      _place = _undo.removeLast();
      _refresh(turned: true);
    });
  }

  void _redoPlace() {
    if (_redo.isEmpty || _placeLocked) return;
    setState(() {
      _undo.add(_place);
      _place = _redo.removeLast();
      _refresh(turned: true);
    });
  }

  /// Filament density for the tool's chosen filament (PLA if unknown).
  double get _density => findMaterial(_fils.isEmpty ? null : _fils[_tool.clamp(0, _fils.length - 1)])?.density ?? 1.24;

  /// Rough grams at 15% infill for the model at its current scale.
  double? get _estimateGrams {
    final st = _stats;
    if (st == null) return null;
    final k = _place.scale;
    final v = st.volume.abs() * k * k * k, a = st.area * k * k;
    final shell = math.min(v, a * 1.2);
    return (shell + (v - shell) * 0.15) / 1000 * _density;
  }

  /// Type exact numbers: scale, a target size for one axis, position, turn.
  Future<void> _exactDialog() async {
    final s = _size;
    final r = await showDialog<Map<String, double?>>(
      context: context,
      builder: (_) => _ExactDialog(size: s, scale: _place.scale, x: _place.x, y: _place.y),
    );
    if (r == null || !mounted) return;
    var scale = (r['scale'] ?? _place.scale * 100) / 100;
    // A changed size wins over the scale field.
    for (final (i, k) in ['x', 'y', 'z'].indexed) {
      final v = r[k];
      if (v != null && v > 0 && (v - s[i]).abs() > 0.005 && s[i] > 0) scale = _place.scale * v / s[i];
    }
    var p = _place.copyWith(scale: scale.clamp(0.01, 100).toDouble(), x: r['px'] ?? _place.x, y: r['py'] ?? _place.y);
    final turn = r['turn'] ?? 0;
    if (turn != 0) p = p.copyWith(rot: mulRot(axisRot(2, turn), p.rot));
    _edit(p, turned: turn != 0);
  }

  void _rotate(int axis, double deg) =>
      _edit(_place.copyWith(rot: mulRot(axisRot(axis, deg), _place.rot)), turned: true);

  /// The main model as placed (no copies or added models), for picking faces.
  Float32List get _mainDrawn => place(_mesh!.$2.v, _place, _scaled);

  void _onFace(int t) {
    final mainTris = _mesh!.$2.v.length ~/ 9;
    // Copies share the main model's turn; added models have their own.
    if (_extras.isNotEmpty && t >= mainTris) {
      toast(context, 'Lay on face turns the main model: tap a face on it');
      return;
    }
    final (x, y, z) = normalOf(_mainDrawn, t % mainTris);
    _layFlat = false;
    _edit(_place.copyWith(rot: mulRot(downRot(x, y, z), _place.rot)), turned: true);
  }

  void _reset() => setState(() {
    _undo.clear();
    _redo.clear();
    _mesh = _original;
    _moved = false;
    _place = Placement(x: _bed[0] / 2, y: _bed[1] / 2);
    _refresh(turned: true);
  });

  /// Orca's auto-orient on the model as it is now.
  Future<void> _autoOrient({bool quiet = false}) async {
    setState(() => _meshBusy = true);
    try {
      final stl = await _call(
        (a) => a.mesh(toStl(place(_mesh!.$1.v, _place, _scaled)), name: 'model.stl', printer: _p.id, orient: true),
      );
      final m = await compute(_readStl, stl);
      if (!mounted) return;
      // The new mesh has the turn and scale baked in: older history would
      // apply to the wrong shape, and the volume must be measured again.
      _undo.clear();
      _redo.clear();
      compute(meshStats, m.$1).then((st) {
        if (mounted) setState(() => _stats = st);
      }).ignore();
      setState(() {
        _mesh = m;
        _moved = true;
        _place = Placement(x: _place.x, y: _place.y);
        _refresh(turned: true);
      });
    } catch (e) {
      if (mounted) {
        toast(context, quiet ? 'Auto-orient didn\'t work: ${cleanError('$e')}' : cleanError('$e'), error: true);
      }
    } finally {
      if (mounted) setState(() => _meshBusy = false);
    }
  }

  Future<void> _slice() async {
    settings
      ..setText('slice.printer', _p.id)
      ..setText('slice.${_p.id}.process', _process)
      ..setStrings('slice.${_p.id}.filaments', _fils)
      ..setNumber('slice.${_p.id}.tool', _tool.toDouble())
      ..setText('slice.${_p.id}.overrides', jsonEncode(_values));
    setState(() {
      _error = null;
      _state = 'Sending the model…';
    });
    try {
      // A 3MF nobody moved goes as it is (painted colours, plates); anything
      // else as the placed mesh, sliced where it stands.
      final asIs = _mesh == null || !_editor || (_is3mf && !_moved && _copies == 1 && _extras.isEmpty);
      final stem = widget.name.contains('.') ? widget.name.substring(0, widget.name.lastIndexOf('.')) : widget.name;
      final id = await _call(
        (a) => a.start(
          asIs ? widget.model : toStl(_sliceSoup()),
          name: asIs ? widget.name : '$stem.stl',
          printer: _p.id,
          process: _process,
          filaments: _fils,
          tool: _tool,
          folder: widget.folder,
          placed: !asIs,
          settings: _editor ? settingsJson(_values, tool: _tool, tools: _p.tools, allTools: _is3mf && asIs) : null,
        ),
      );
      Future<(Uint8List, GcodeModel)?>? layers;
      while (!_closed) {
        final j = await _call((a) => a.job(id));
        // Read here while the slicer sends it to the printer, which can take minutes.
        if (const {'uploading', 'done'}.contains(j['state'])) layers ??= _fromSlicer(id);
        switch (j['state']) {
          case 'done':
            if (mounted) {
              setState(() {
                _state = null;
                _done = j;
                _prev = _last;
                _last = j;
                rememberSlice(widget.name, _p.name, j, settings: _values);
              });
              _loadLayers('${(j['files'] as List).first}', layers);
            }
            return;
          case 'error':
            throw MoonrakerError('${j['error']}');
        }
        if (mounted) {
          setState(
            () => _state = switch (j['state']) {
              'converting' => 'Reading the STEP file…',
              'slicing' => 'Slicing…',
              'uploading' => 'Sending the G-code to the printer…',
              _ => 'Waiting for the slicer…',
            },
          );
        }
        await Future.delayed(const Duration(milliseconds: 500));
      }
    } catch (e) {
      if (mounted) setState(() => _error = cleanError('$e'));
    }
  }

  /// The sliced file straight from the slicer: much quicker than asking the
  /// printer for it back over its Wi-Fi. Null from an older slicer.
  Future<(Uint8List, GcodeModel)?> _fromSlicer(String job) async {
    try {
      final b = await _call((a) => a.gcode(job));
      return b == null ? null : (b, await compute(parseGcodeBytes, b));
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadLayers(String path, [Future<(Uint8List, GcodeModel)?>? slicer]) async {
    setState(() {
      _layers = null;
      _layersError = null;
    });
    try {
      final own = await slicer;
      if (own != null) {
        // Kept, so the live 3D view opens at once too.
        widget.client.fileKey(path).then((k) {
          if (k != null) widget.client.keepFile(k, own.$1);
        });
      }
      final bytes = own?.$1 ?? await widget.client.download(path);
      final m = own?.$2 ?? await compute(parseGcodeBytes, bytes);
      if (mounted) {
        setState(() {
          _layers = m;
          _gcode = bytes;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _layersError = cleanError('$e'));
    }
  }

  // --- Building blocks ------------------------------------------------------

  Widget _dropdown(String label, String value, List<(String, String)> items, ValueChanged<String> onChanged) =>
      DropdownButtonFormField<String>(
        key: ValueKey('$label/$value/${_p.id}'),
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final (v, l) in items)
            DropdownMenuItem(
              value: v,
              child: Text(l, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: _running ? null : (v) => v == null ? null : setState(() => onChanged(v)),
      );

  Widget _names(String label, String value, List<String> items, ValueChanged<String> onChanged) =>
      _dropdown(label, value, [for (final i in items) (i, i)], onChanged);

  Widget _option(SliceOption o) {
    final help = sliceOptionHelp[o.key];
    final field = _optionField(o);
    return help == null ? field : Tooltip(message: help, waitDuration: const Duration(milliseconds: 500), child: field);
  }

  Widget _optionField(SliceOption o) {
    final value = _values[o.key];
    if (o.choices != null) {
      return _dropdown(o.label, value ?? '', [('', 'Preset'), ...o.choices!], (v) {
        v.isEmpty ? _values.remove(o.key) : _values[o.key] = v;
      });
    }
    return TextFormField(
      // The map is only replaced wholesale (preset, saved setup, printer):
      // then the fields start again. Typing keeps the same field and focus.
      key: ValueKey('${o.key}/${_p.id}/${identityHashCode(_values)}'),
      initialValue: value,
      enabled: !_running,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      autovalidateMode: AutovalidateMode.onUserInteraction,
      decoration: InputDecoration(
        labelText: o.label,
        hintText: 'Preset',
        suffixText: o.unit,
        suffixIcon: value == null || _running
            ? null
            : IconButton(
                tooltip: 'Back to the preset',
                icon: const Icon(Icons.close_rounded, size: 16),
                onPressed: () => setState(() => _values = {..._values}..remove(o.key)),
              ),
        floatingLabelBehavior: FloatingLabelBehavior.always,
      ),
      validator: (v) => sliceOptionError(o, v ?? ''),
      onChanged: (v) {
        v = v.trim().replaceAll(',', '.');
        setState(() {
          if (v.isEmpty) {
            _values.remove(o.key);
          } else if (sliceOptionError(o, v) == null) {
            _values[o.key] = v;
          }
        });
      },
    );
  }

  /// Fields two to a row.
  Widget _grid(List<Widget> fields) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth >= 320 ? (box.maxWidth - 12) / 2 : box.maxWidth;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [for (final f in fields) SizedBox(width: w, child: f)],
      );
    },
  );

  Widget _printerPanel() {
    final p = _p;
    return Panel(
      title: 'Printer',
      icon: Icons.print_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _grid([
            if (_printers!.length > 1)
              _names('Printer', p.name, [
                for (final x in _printers!) x.name,
              ], (v) => _pick(_printers!.firstWhere((x) => x.name == v))),
            _names('Quality preset', _process, p.processes, (v) => _process = v),
            for (var i = 0; i < p.tools; i++)
              _names(p.tools == 1 ? 'Filament' : 'Toolhead ${i + 1}', _fils[i], p.filaments, (v) => _fils[i] = v),
          ]),
          if (p.tools > 1 && !(_is3mf && !_moved)) ...[
            const SizedBox(height: 12),
            Text('Print with', style: T.small.copyWith(color: C.muted)),
            const SizedBox(height: 8),
            SegmentedButton<int>(
              segments: [for (var i = 0; i < p.tools; i++) ButtonSegment(value: i, label: Text('T${i + 1}'))],
              selected: {_tool},
              showSelectedIcon: false,
              onSelectionChanged: _running ? null : (s) => setState(() => _tool = s.first),
            ),
          ],
          if (p.tools > 1 && _is3mf && !_moved) ...[
            const SizedBox(height: 12),
            const Hint('Uses the colours painted in the 3MF, in toolhead order.'),
          ],
          if (_values.isNotEmpty) ...[
            const SizedBox(height: 12),
            // What you changed on top of the preset, at a glance.
            Text(
              '${_values.length} change${_values.length == 1 ? '' : 's'} from the preset: '
              '${[for (final e in _values.entries) '${e.key.replaceAll('_', ' ')} ${e.value}'].join(', ')}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: T.caption.copyWith(color: C.muted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _placePanel() {
    final s = _size;
    final busy = _running || _meshBusy || _mesh == null;
    Widget axis(String name, int i) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 18,
          child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
        IconButton(
          tooltip: 'Turn $name −15°',
          onPressed: busy ? null : () => _rotate(i, -15),
          icon: const Icon(Icons.rotate_left_rounded),
        ),
        IconButton(
          tooltip: 'Turn $name +15°',
          onPressed: busy ? null : () => _rotate(i, 15),
          icon: const Icon(Icons.rotate_right_rounded),
        ),
        TextButton(onPressed: busy ? null : () => _rotate(i, 90), child: const Text('90°')),
      ],
    );
    return Panel(
      title: 'Place',
      icon: Icons.open_with_rounded,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Undo (⌘Z)',
            onPressed: busy || _undo.isEmpty ? null : _undoPlace,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: 'Redo (⇧⌘Z)',
            onPressed: busy || _redo.isEmpty ? null : _redoPlace,
            icon: const Icon(Icons.redo_rounded),
          ),
          TextButton(onPressed: busy || !_moved ? null : _reset, child: const Text('Reset')),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _mesh == null
                ? '—'
                : '${s[0].toStringAsFixed(1)} × ${s[1].toStringAsFixed(1)} × ${s[2].toStringAsFixed(1)} mm'
                      ' · at ${_place.x.toStringAsFixed(0)}, ${_place.y.toStringAsFixed(0)}'
                      ' · ${layerCountText(s[2], _values)}',
            style: T.small.copyWith(color: C.muted, fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          if (_estimateGrams case final g?)
            Text(
              '${_extras.isEmpty ? '' : 'Main model: '}About ${(g * _copies).round()} g at 15% infill${_copies > 1 ? ' for $_copies copies' : ''} · ${(_stats!.volume.abs() * math.pow(_place.scale, 3) / 1000).toStringAsFixed(1)} cm³ solid each'
              ' · roughly ${settings.text('currency', r'$')}${(g * _copies / 1000 * settings.pricePerKg(_fils.isEmpty ? null : _fils[_tool.clamp(0, _fils.length - 1)])).toStringAsFixed(2)}'
              ' and ${fmtDuration(roughPrintSeconds(g * _copies, _density))}',
              style: T.caption.copyWith(color: C.muted),
            ),
          if (_allGrams case final all?)
            Text('All models on the plate: about ${all.round()} g', style: T.caption.copyWith(color: C.muted)),
          const SizedBox(height: 8),
          Wrap(spacing: 4, runSpacing: 0, children: [axis('X', 0), axis('Y', 1), axis('Z', 2)]),
          for (final (k, e) in _extras.indexed)
            Row(
              children: [
                const Icon(Icons.add_box_outlined, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${e.$1} · ${(e.$4.$2[0] - e.$4.$1[0]).toStringAsFixed(0)} × ${(e.$4.$2[1] - e.$4.$1[1]).toStringAsFixed(0)} × ${(e.$4.$2[2] - e.$4.$1[2]).toStringAsFixed(0)} mm',
                    overflow: TextOverflow.ellipsis,
                    style: T.small,
                  ),
                ),
                IconButton(
                  tooltip: 'Turn ${e.$1} 90°',
                  onPressed: busy ? null : () => _turnExtra(k),
                  icon: const Icon(Icons.rotate_90_degrees_ccw_rounded, size: 18),
                ),
                IconButton(
                  tooltip: 'Another ${e.$1}',
                  onPressed: busy ? null : () => _duplicateExtra(k),
                  icon: const Icon(Icons.copy_rounded, size: 18),
                ),
                IconButton(
                  tooltip: 'Take ${e.$1} off the plate',
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          _extras.removeAt(k);
                          _extraRot.removeAt(k);
                          _extraVA.removeAt(k);
                          _refresh();
                        }),
                  icon: const Icon(Icons.close_rounded, size: 18),
                ),
              ],
            ),
          if (_extras.isNotEmpty)
            Text(
              _packed == null
                  ? 'The models don\'t all fit on the plate.'
                  : 'Models are arranged on the plate automatically.',
              style: T.caption.copyWith(color: _packed == null ? C.ink(C.danger) : C.muted),
            ),
          if (_extras.isEmpty)
            Row(
              children: [
                Text('Copies', style: T.small.copyWith(color: C.muted)),
                IconButton(
                  tooltip: 'One copy fewer',
                  onPressed: busy || _copies <= 1
                      ? null
                      : () => setState(() {
                          _copies--;
                          _refresh();
                        }),
                  icon: const Icon(Icons.remove_rounded),
                ),
                Text('$_copies', style: const TextStyle(fontWeight: FontWeight.w700)),
                IconButton(
                  tooltip: 'One copy more',
                  onPressed: busy || _copies >= 100
                      ? null
                      : () => setState(() {
                          _copies++;
                          _moved = true;
                          _refresh();
                        }),
                  icon: const Icon(Icons.add_rounded),
                ),
                if (_copies > 1)
                  PopupMenuButton<double>(
                    tooltip: 'Gap between copies',
                    initialValue: _gap,
                    onSelected: (v) => setState(() {
                      _gap = v;
                      _refresh();
                    }),
                    itemBuilder: (_) => [
                      for (final g in const [2.0, 5.0, 10.0, 20.0])
                        PopupMenuItem(value: g, child: Text('${g.round()} mm apart')),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text('${_gap.round()} mm gap', style: T.caption.copyWith(color: C.accent)),
                    ),
                  ),
                if (_copies > 1)
                  Expanded(
                    child: Text(
                      _placements.isEmpty ? 'don\'t fit on the plate' : 'arranged on the plate',
                      style: T.caption.copyWith(color: _placements.isEmpty ? C.ink(C.danger) : C.muted),
                    ),
                  ),
              ],
            ),
          Row(
            children: [
              Text('Scale', style: T.small.copyWith(color: C.muted)),
              Expanded(
                child: Slider(
                  // The range grows to take in scales typed or filled past it.
                  value: math.log(_place.scale) / math.ln2,
                  min: math.min(-3.33, math.log(_place.scale) / math.ln2),
                  max: math.max(2, math.log(_place.scale) / math.ln2),
                  onChanged: busy ? null : (v) => _edit(_place.copyWith(scale: math.pow(2, v).toDouble())),
                ),
              ),
              SizedBox(
                width: 52,
                child: Text(
                  '${(_place.scale * 100).round()}%',
                  textAlign: TextAlign.end,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]),
                ),
              ),
            ],
          ),
          ChoiceRow(
            children: [
              FilterChip(
                avatar: const Icon(Icons.touch_app_rounded, size: 16),
                label: const Text('Lay on face'),
                selected: _layFlat,
                onSelected: busy ? null : (v) => setState(() => _layFlat = v),
              ),
              ActionChip(
                avatar: const Icon(Icons.auto_fix_high_rounded, size: 16),
                label: const Text('Auto-orient'),
                onPressed: busy ? null : _autoOrient,
              ),
              ActionChip(
                avatar: const Icon(Icons.flip_rounded, size: 16),
                label: const Text('Flip over'),
                onPressed: busy ? null : () => _rotate(0, 180),
              ),
              ActionChip(
                avatar: const Icon(Icons.flip_rounded, size: 16),
                label: const Text('Mirror'),
                onPressed: busy ? null : () => _edit(_place.copyWith(rot: mulRot(mirrorX, _place.rot)), turned: true),
              ),
              FilterChip(
                label: const Text('Auto-orient on open'),
                selected: settings.flag('slice.autoOrient', true),
                onSelected: (v) => setState(() => settings.setFlag('slice.autoOrient', v)),
              ),
              ActionChip(
                avatar: const Icon(Icons.center_focus_strong_rounded, size: 16),
                label: const Text('Centre'),
                onPressed: busy ? null : () => _edit(_place.copyWith(x: _bed[0] / 2, y: _bed[1] / 2)),
              ),
              ActionChip(
                avatar: const Icon(Icons.vertical_align_bottom_rounded, size: 16),
                label: const Text('Largest face down'),
                tooltip: 'Lays the biggest flat area on the plate (works offline)',
                onPressed: busy
                    ? null
                    : () {
                        final n = largestFlatNormal(_mainDrawn);
                        if (n != null) {
                          _edit(_place.copyWith(rot: mulRot(downRot(n.$1, n.$2, n.$3), _place.rot)), turned: true);
                        }
                      },
              ),
              ActionChip(
                avatar: const Icon(Icons.library_add_outlined, size: 16),
                label: const Text('Add a model…'),
                tooltip: 'Put another STL on the same plate',
                onPressed: busy || !_editor ? null : _addModel,
              ),
              ActionChip(
                avatar: const Icon(Icons.edit_note_rounded, size: 16),
                label: const Text('Exact size…'),
                onPressed: busy ? null : _exactDialog,
              ),
              ActionChip(
                avatar: const Icon(Icons.fit_screen_rounded, size: 16),
                label: const Text('Fill the bed'),
                tooltip: 'Largest size that fits, 5 mm from the edges',
                onPressed: busy
                    ? null
                    : () => _edit(
                        _place.copyWith(x: _bed[0] / 2, y: _bed[1] / 2, scale: _place.scale * fitScale(_size, _bed)),
                      ),
              ),
              if (_mesh != null)
                for (final (label, k) in unitFixes(_size))
                  ActionChip(
                    avatar: const Icon(Icons.straighten_rounded, size: 16),
                    label: Text(label),
                    onPressed: busy ? null : () => _edit(_place.copyWith(scale: _place.scale * k)),
                  ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _layFlat ? 'Tap the face that should rest on the plate.' : 'Drag the model to move it. Drag elsewhere to turn the view; pinch or scroll to zoom, two fingers to pan.',
            style: T.caption.copyWith(color: C.muted),
          ),
          if (_is3mf && _moved) ...[
            const SizedBox(height: 12),
            const Hint('Slices the mesh as placed here: colours painted in the 3MF and its other plates are not kept.'),
          ],
          if (_mesh != null)
            for (final a in placementAdvice(_shape, _values)) ...[const SizedBox(height: 12), Hint(a)],
          if (_mesh != null && !_fits) ...[
            const SizedBox(height: 12),
            Hint(
              'The model doesn\'t fit the ${_bed[0].round()} × ${_bed[1].round()} × ${_bed[2].round()} mm build volume.',
              color: C.danger,
            ),
          ],
        ],
      ),
    );
  }

  /// Your own named sets of setting changes ("Strong PETG"), per printer.
  Future<void> _savedSetups() async {
    final key = 'slice.${_p.id}.saved';
    final saved = settings.jsonList(key);
    final pick = await showModalBottomSheet<Object>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Saved settings')),
            for (final (i, m) in saved.indexed)
              ListTile(
                title: Text('${m['name']}'),
                subtitle: Text('${(m['values'] as Map).length} changes'),
                onTap: () => Navigator.pop(ctx, i),
                trailing: IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => Navigator.pop(ctx, -1 - i),
                ),
              ),
            if (_values.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.bookmark_add_outlined),
                title: const Text('Save the current changes…'),
                onTap: () => Navigator.pop(ctx, 'save'),
              ),
            if (saved.isEmpty && _values.isEmpty)
              const ListTile(title: Text('Change some settings, then save them here.')),
          ],
        ),
      ),
    );
    if (pick == null || !mounted) return;
    if (pick == 'save') {
      final name = await askText(context, 'Name these settings', hint: 'e.g. Strong PETG', action: 'Save');
      if (name == null || name.trim().isEmpty) return;
      settings.setJsonList(key, [
        ...saved,
        {'name': name.trim(), 'values': _values},
      ]);
      if (mounted) toast(context, 'Saved "${name.trim()}"');
    } else if (pick is int && pick >= 0) {
      setState(() => _values = (saved[pick]['values'] as Map).cast<String, String>());
      toast(context, 'Using "${saved[pick]['name']}"');
    } else if (pick is int) {
      settings.setJsonList(key, [...saved]..removeAt(-1 - pick));
    }
  }

  /// Settings groups that are open. Quality starts open; the rest fold
  /// away (they hold 50 settings) and open by themselves when one is set.
  Set<String> get _openGroups => {
    ...settings.strings('slice.openGroups'),
    if (settings.strings('slice.openGroups').isEmpty) 'Quality',
  };

  Future<void> _pasteSettings() async {
    final text = (await Clipboard.getData('text/plain'))?.text ?? '';
    final (ok, skipped) = importSettings(text);
    if (!mounted) return;
    if (ok.isEmpty) {
      toast(context, skipped.isEmpty ? 'Nothing to paste' : skipped.first, error: true);
      return;
    }
    setState(() => _values = {..._values, ...ok});
    toast(
      context,
      'Pasted ${ok.length} setting${ok.length == 1 ? '' : 's'}${skipped.isEmpty ? '' : ', skipped ${skipped.join(', ')}'}',
    );
  }

  Widget _settingsTools() {
    final current = matchingProfile(_values);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceRow(
          children: [
            for (final e in quickProfiles.entries)
              ChoiceChip(
                label: Text(e.key),
                tooltip: e.value.$1,
                selected: current == e.key,
                onSelected: _running ? null : (_) => setState(() => _values = {...e.value.$2}),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                onChanged: (v) => setState(() => _optQuery = v),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search_rounded),
                  hintText: 'Find a setting (seam, brim, fan…)',
                  isDense: true,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Copy these settings',
              onPressed: _values.isEmpty
                  ? null
                  : () {
                      Clipboard.setData(ClipboardData(text: exportSettings(_values)));
                      toast(context, 'Copied ${_values.length} settings');
                    },
              icon: const Icon(Icons.copy_rounded),
            ),
            IconButton(
              tooltip: 'Paste settings',
              onPressed: _running ? null : _pasteSettings,
              icon: const Icon(Icons.paste_rounded),
            ),
          ],
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _settingsPanels() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _settingsTools(),
      if (searchSliceOptions(_optQuery).isEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            'No setting here matches "${_optQuery.trim()}". Only the common settings can be changed here; '
            'everything else comes from the process preset you picked (change it in OrcaSlicer).',
            style: T.small.copyWith(color: C.muted),
          ),
        ),
      for (final (title, icon, all) in sliceGroups)
        if ([
              for (final o in all)
                if (searchSliceOptions(_optQuery).contains(o.key)) o,
            ]
            case final opts when opts.isNotEmpty) ...[
          Builder(
            builder: (context) {
              final changed = opts.where((o) => _values.containsKey(o.key)).length;
              final open = _openGroups.contains(title) || changed > 0 || _optQuery.trim().isNotEmpty;
              final name = title == 'Temperature' && _p.tools > 1 && !(_is3mf && !_moved)
                  ? 'Temperature · T${_tool + 1}'
                  : title;
              return Panel(
                title: changed == 0 ? name : '$name · $changed changed',
                icon: icon,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (title == 'Quality' && !_running) ...[
                      IconButton(
                        tooltip: 'Saved settings',
                        icon: const Icon(Icons.bookmarks_outlined),
                        onPressed: _savedSetups,
                      ),
                      if (_values.isNotEmpty)
                        TextButton(onPressed: () => setState(() => _values = {}), child: const Text('Use preset')),
                    ],
                    if (changed > 0 && !_running)
                      IconButton(
                        tooltip: 'Back to the preset for $title',
                        icon: const Icon(Icons.undo_rounded, size: 18),
                        onPressed: () => setState(() {
                          _values = {..._values}..removeWhere((k, _) => opts.any((o) => o.key == k));
                        }),
                      ),
                    IconButton(
                      tooltip: open ? 'Fold $title away' : 'Show $title (${opts.length} settings)',
                      icon: Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded),
                      onPressed: changed > 0
                          ? null
                          : () => setState(() {
                              final g = _openGroups;
                              settings.setStrings('slice.openGroups', [
                                ...(open ? (g..remove(title)) : (g..add(title))),
                                '_',
                              ]);
                            }),
                    ),
                  ],
                ),
                child: open
                    ? _grid([for (final o in opts) _option(o)])
                    : Text(
                        '${opts.length} settings from the preset: ${opts.take(4).map((o) => o.label.toLowerCase()).join(', ')}…',
                        style: T.small.copyWith(color: C.muted),
                      ),
              );
            },
          ),
          const SizedBox(height: 12),
        ],
      for (final w in sliceWarnings(_values)) Hint(w),
    ],
  );

  /// A tool in the 3D view's strip: a plain 20 px icon, accent when on.
  Widget _viewTool(String? tooltip, IconData icon, VoidCallback onPressed, {bool selected = false}) => IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        iconSize: 20,
        isSelected: selected,
        icon: Icon(icon, color: C.muted),
        selectedIcon: Icon(icon, color: C.accent),
        style: IconButton.styleFrom(
          backgroundColor: selected ? C.accent.withValues(alpha: 0.14) : null,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(R.md)),
        ),
      );

  Widget _toolGap() => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: SizedBox(width: 24, child: Divider(height: 1, color: C.border)),
      );

  Widget _viewer() {
    if (_done != null) {
      if (_layersError != null) return StateView.error(_layersError!);
      if (_layers == null) return const Center(child: CircularProgressIndicator());
      if (_layers!.layers.isEmpty) return StateView.empty(Icons.layers_clear_rounded, 'No extrusion moves found');
      return LayerView(_layers!, _bed[0], _bed[1]);
    }
    if (_meshError != null) {
      return StateView.error(_meshError!, onRetry: _api == null ? null : _loadMesh);
    }
    if (_mesh == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(
              _printers == null ? 'Connecting to your home bridge…' : 'Loading the model…',
              style: T.small.copyWith(color: C.muted),
            ),
          ],
        ),
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: MeshView(
            key: _view,
            mesh: _drawn,
            bed: _bed,
            color: _fits ? C.accent : C.danger,
            layFlat: _layFlat,
            // Not while auto-orient runs: its result would undo the move or turn.
            onMove: _editor && !_running && !_meshBusy && _copies == 1 && _extras.isEmpty
                ? (dx, dy) => _edit(_place.copyWith(x: _place.x + dx, y: _place.y + dy))
                : null,
            onFace: _running || _meshBusy ? null : _onFace,
            onToggled: () => setState(() {}),
          ),
        ),
        // One quiet strip of view tools (studio style: no stack of filled
        // buttons), grouped: view, check, then what the model shows.
        Positioned(
          top: 8,
          right: 8,
          bottom: 8,
          child: SingleChildScrollView(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: C.surface.withValues(alpha: 0.92),
                border: Border.all(color: C.border),
                borderRadius: BorderRadius.circular(R.lg),
              ),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Column(
                  children: [
                    _viewTool('Reset view', Icons.threed_rotation_rounded, () => _view.currentState?.reset()),
                    _viewTool('Zoom to the model (F)', Icons.zoom_in_map_rounded, () => _view.currentState?.fit()),
                    PopupMenuButton<String>(
                      tooltip: 'Look from…',
                      onSelected: (v) => _view.currentState?.look(v),
                      itemBuilder: (_) => [
                        for (final (v, l) in [
                          ('top', 'Top (1)'),
                          ('front', 'Front (2)'),
                          ('right', 'Right (3)'),
                          ('left', 'Left (4)'),
                          ('back', 'Back'),
                          ('iso', 'Angled (5)'),
                        ])
                          PopupMenuItem(value: v, child: Text(l)),
                      ],
                      child: IgnorePointer(child: _viewTool(null, Icons.videocam_outlined, () {})),
                    ),
                    _toolGap(),
                    _viewTool(
                      'Model check: size, weight, holes',
                      Icons.fact_check_outlined,
                      () => showModelCheck(
                        context,
                        widget.name,
                        _mesh!.$1,
                        bed: _bed,
                        onSupports: _running || const ['normal(auto)', 'tree(auto)'].contains(_values['support'])
                            ? null
                            : () => setState(() => _values = {..._values, 'support': 'tree(auto)'}),
                      ),
                    ),
                    _toolGap(),
                    _viewTool('Show overhangs that need support', Icons.warning_amber_rounded,
                        () => setState(() => _view.currentState?.toggleOverhangs()),
                        selected: _view.currentState?.overhangs ?? false),
                    _viewTool('Measure between two points on the model', Icons.straighten_rounded,
                        () => setState(() => _view.currentState?.toggleMeasure()),
                        selected: _view.currentState?.measuring ?? false),
                    _viewTool('Show the triangles (wireframe)', Icons.grid_3x3_rounded,
                        () => setState(() => _view.currentState?.toggleWireframe()),
                        selected: _view.currentState?.wireframe ?? false),
                    _viewTool('Colour by height', Icons.gradient_rounded,
                        () => setState(() => _view.currentState?.toggleHeight()),
                        selected: _view.currentState?.byHeight ?? false),
                    _viewTool('Show the size box', Icons.view_in_ar_outlined,
                        () => setState(() => _view.currentState?.toggleBox()),
                        selected: _view.currentState?.box ?? false),
                    _viewTool(
                      'Section view: cut the model at a height',
                      Icons.content_cut_rounded,
                      () => setState(
                        () => _view.currentState?.setClip(_view.currentState?.clipZ == null ? _size[2] / 2 : null),
                      ),
                      selected: _view.currentState?.clipZ != null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (_view.currentState?.clipZ case final z?)
          Positioned(
            left: 8,
            top: 8,
            bottom: 8,
            child: Column(
              children: [
                Text('${z.toStringAsFixed(1)} mm', style: T.caption),
                Expanded(
                  child: RotatedBox(
                    quarterTurns: 3,
                    child: Slider(
                      value: z.clamp(0, math.max(0.1, _size[2])).toDouble(),
                      min: 0,
                      max: math.max(0.1, _size[2]),
                      onChanged: (v) => setState(() => _view.currentState?.setClip(v)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (_meshBusy) const Positioned(top: 0, left: 0, right: 0, child: LinearProgressIndicator()),
        if (_dragging)
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: C.accent.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(R.xl),
                  border: Border.all(color: C.accent, width: 2),
                ),
                alignment: Alignment.center,
                child: Text('Drop STL files to add them to the plate', style: T.title),
              ),
            ),
          ),
      ],
    );
  }

  Widget _resultPanel() {
    final j = _done!;
    final files = [for (final f in j['files'] as List) '$f'];
    Widget stat(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label.toUpperCase(), style: T.label.copyWith(color: C.muted, letterSpacing: 1.1)),
          const SizedBox(height: 4),
          Text(value, style: T.value.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        ],
      ),
    );
    return Panel(
      title: 'Sliced',
      icon: Icons.check_circle_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              stat(
                'Print time',
                '${fmtDuration(j['time'] as num?)}'
                    '${(widget.client.status.etaFactor - 1).abs() > 0.03 && (j['time'] as num? ?? 0) > 0 ? ' (about ${fmtDuration((j['time'] as num) * widget.client.status.etaFactor)} here)' : ''}',
              ),
              stat('Filament', (j['weight'] as num? ?? 0) > 0 ? '${j['weight']} g' : '—'),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              stat(
                'Cost',
                (j['weight'] as num? ?? 0) > 0 || (j['time'] as num? ?? 0) > 0
                    ? '${settings.text('currency', r'$')}${((j['weight'] as num? ?? 0) / 1000 * settings.pricePerKg(_fils.isEmpty ? null : _fils[_tool.clamp(0, _fils.length - 1)]) + (j['time'] as num? ?? 0) / 3600 * settings.number('printerWatts', 350) / 1000 * settings.number('kwhPrice', 0.30)).toStringAsFixed(2)}'
                    : '—',
              ),
              stat(
                'Done if started now',
                (j['time'] as num? ?? 0) > 0
                    ? fmtTime(
                        DateTime.now().add(
                          Duration(seconds: ((j['time'] as num) * widget.client.status.etaFactor).round()),
                        ),
                      )
                    : '—',
              ),
            ],
          ),
          if (sliceDelta(_prev, j) case final d?) ...[const SizedBox(height: 12), Text(d, style: T.small)],
          const SizedBox(height: 12),
          Text(files.join('\n'), style: T.small.copyWith(color: C.muted)),
          if (_gcode case final g?) ...[
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => GcodeInspectorPage(client: widget.client, file: (files.first.split('/').last, g)),
                ),
              ),
              icon: const Icon(Icons.manage_search_rounded, size: 18),
              label: const Text('Inspect the G-code'),
            ),
          ],
          const SizedBox(height: 16),
          if (const {'printing', 'paused'}.contains(widget.client.status.state))
            const Hint(
              'The printer is busy with another print. The file is already in its list; '
              'start it when that print is done.',
            ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, files),
            icon: const Icon(Icons.print_rounded),
            label: const Text('Continue to print'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => setState(() => _done = null),
            icon: const Icon(Icons.edit_rounded),
            label: const Text('Back to editing'),
          ),
        ],
      ),
    );
  }

  bool get _canSlice =>
      _printers != null && !_running && !_meshBusy && _done == null && !(_mesh != null && _editor && !_fits);

  /// Editor shortcuts. While a text field has focus they step aside, so ⌘Z
  /// undoes typing and ⌘R does nothing to the model.
  KeyEventResult _editorKeys(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (!hw.isMetaPressed && !hw.isControlPressed) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final typing = FocusManager.instance.primaryFocus?.context?.findAncestorStateOfType<EditableTextState>() != null;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      _slicePressed();
    } else if (typing) {
      return KeyEventResult.ignored;
    } else if (k == LogicalKeyboardKey.keyZ) {
      hw.isShiftPressed ? _redoPlace() : _undoPlace();
    } else if (k == LogicalKeyboardKey.keyR) {
      _turnPressed();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// ⌘/Ctrl+R: turn the model 90° on the plate.
  void _turnPressed() {
    if (_mesh != null && _editor && !_running && !_meshBusy && _done == null) _rotate(2, 90);
  }

  /// ⌘/Ctrl+Enter.
  void _slicePressed() {
    if (_canSlice) _slice();
  }

  Widget _panel() {
    if (_done != null) {
      return ListView(padding: const EdgeInsets.all(16), children: [_resultPanel()]);
    }
    final ready = _printers != null;
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('OrcaSlicer on your home bridge', style: T.small.copyWith(color: C.muted)),
              const SizedBox(height: 12),
              if (!ready && _error == null) const Center(child: CircularProgressIndicator()),
              if (ready) ...[
                _printerPanel(),
                const SizedBox(height: 12),
                if (recentSlices(widget.name) case final r when r.isNotEmpty) ...[
                  Panel(
                    title: 'Sliced before',
                    icon: Icons.history_rounded,
                    child: Column(
                      children: [
                        for (final x in r.take(5))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${fmtAgo(DateTime.fromMillisecondsSinceEpoch(x['at'] as int))} · ${x['printer']}',
                                    style: T.small.copyWith(color: C.muted),
                                  ),
                                ),
                                Text('${fmtDuration(x['time'] as num?)} · ${x['weight'] ?? '—'} g', style: T.small),
                                if ((x['settings'] as Map?)?.isNotEmpty ?? false)
                                  IconButton(
                                    tooltip: 'Use the settings from that slice',
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(Icons.settings_backup_restore_rounded, size: 18),
                                    onPressed: _running
                                        ? null
                                        : () => setState(() => _values = (x['settings'] as Map).cast<String, String>()),
                                  ),
                              ],
                            ),
                            if ((x['settings'] as Map?)?.isNotEmpty ?? false)
                              Text(
                                settingsInWords((x['settings'] as Map).cast<String, String>()),
                                style: T.caption.copyWith(color: C.muted),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ]),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (_editor) ...[
                  _placePanel(),
                  const SizedBox(height: 12),
                  _settingsPanels(),
                ] else
                  const Hint(
                    'Update the slicer on your home bridge to place the model and change print settings '
                    '(setup guide, "Slicing").',
                  ),
              ],
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: C.border)),
            ),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null) ...[
                  Hint(_error!, color: C.danger),
                  if (sliceErrorHint(_error!) case final hint?) Hint(hint),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _error!));
                        toast(context, 'Copied the error');
                      },
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Copy error'),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                if (_running) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  Text(_state!, style: T.small.copyWith(color: C.muted)),
                  const SizedBox(height: 8),
                ],
                FilledButton.icon(
                  onPressed: _canSlice ? _slice : null,
                  icon: const Icon(Icons.layers_rounded),
                  label: Text(_error == null ? 'Slice' : 'Try again'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _running) toast(context, 'Still slicing. The file shows up in Files when it\'s done.');
      },
      child: Focus(
        onKeyEvent: _editorKeys,
        child: Focus(
          autofocus: true,
          child: Scaffold(
            appBar: AppBar(
              title: Text(widget.name, overflow: TextOverflow.ellipsis),
              actions: [
                IconButton(
                  tooltip: 'Keyboard shortcuts',
                  icon: const Icon(Icons.keyboard_outlined),
                  onPressed: () => showShortcuts(context, mac: Theme.of(context).platform == TargetPlatform.macOS, extra: toolShortcuts),
                ),
              ],
            ),
            body: DropTarget(
              onDragEntered: (_) => setState(() => _dragging = true),
              onDragExited: (_) => setState(() => _dragging = false),
              onDragDone: _onDrop,
              child: LayoutBuilder(
                builder: (context, box) {
                  final view = ClipRect(child: _viewer());
                  if (box.maxWidth >= 840) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: view),
                        Container(
                          width: 400,
                          decoration: BoxDecoration(
                            border: Border(left: BorderSide(color: C.border)),
                          ),
                          child: _panel(),
                        ),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      SizedBox(height: box.maxHeight * 0.42, child: view),
                      Divider(height: 1, color: C.border),
                      Expanded(child: _panel()),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// "Exact size and position": returns the typed numbers (null = left blank).
class _ExactDialog extends StatefulWidget {
  final List<double> size;
  final double scale, x, y;
  const _ExactDialog({required this.size, required this.scale, required this.x, required this.y});
  @override
  State<_ExactDialog> createState() => _ExactDialogState();
}

class _ExactDialogState extends State<_ExactDialog> {
  late final _startScale = (widget.scale * 100).toStringAsFixed(1);
  late final _c = {
    'scale': TextEditingController(text: _startScale),
    'x': TextEditingController(text: widget.size[0].toStringAsFixed(2)),
    'y': TextEditingController(text: widget.size[1].toStringAsFixed(2)),
    'z': TextEditingController(text: widget.size[2].toStringAsFixed(2)),
    'px': TextEditingController(text: widget.x.toStringAsFixed(1)),
    'py': TextEditingController(text: widget.y.toStringAsFixed(1)),
    'turn': TextEditingController(text: '0'),
  };

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _f(String k, String label, String unit) => Expanded(
    child: TextField(
      controller: _c[k],
      keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
      decoration: InputDecoration(labelText: label, suffixText: unit, isDense: true),
      onSubmitted: (_) => _apply(),
    ),
  );

  // Sizes and positions also take other units ("2 in", "5 cm").
  void _apply() => Navigator.pop(context, {
    for (final e in _c.entries)
      // The scale only counts if it was edited: its rounded text would
      // otherwise nudge the size on every Apply.
      if (e.key != 'scale' || e.value.text != _startScale)
        e.key: const {'x', 'y', 'z', 'px', 'py'}.contains(e.key)
            ? parseWithUnit(e.value.text, 'mm')
            : double.tryParse(e.value.text.trim().replaceAll(',', '.')),
  });

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Exact size and position'),
    content: SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(children: [_f('scale', 'Scale', '%')]),
          const SizedBox(height: 8),
          Text('Or type one size: the others follow (uniform scale).', style: T.caption.copyWith(color: C.muted)),
          Row(
            children: [
              _f('x', 'Width', 'mm'),
              const SizedBox(width: 8),
              _f('y', 'Depth', 'mm'),
              const SizedBox(width: 8),
              _f('z', 'Height', 'mm'),
            ],
          ),
          const SizedBox(height: 8),
          Row(children: [_f('px', 'Centre X', 'mm'), const SizedBox(width: 8), _f('py', 'Centre Y', 'mm')]),
          const SizedBox(height: 8),
          Row(children: [_f('turn', 'Turn on the plate', '°')]),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _apply, child: const Text('Apply')),
    ],
  );
}
