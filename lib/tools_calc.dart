// Calculator catalogue for the Tools screens. Pure Dart (no Flutter) so
// every formula is unit tested. Nothing here talks to a printer: you type
// what you measured and copy the answer into your slicer or config.
import 'dart:math' as math;

import 'insights.dart' show colorName, turnsText;
import 'tools_materials.dart';

/// One number the user types. [choices] makes it a picker whose value is
/// the index of the chosen label.
class CalcInput {
  final String key, label, unit;
  final double value;
  final double? min, max;
  final bool integer;
  final List<String>? choices;
  final String? help;
  const CalcInput(this.key, this.label, this.value,
      {this.unit = '', this.min, this.max, this.integer = false, this.choices, this.help});

  /// Why [v] isn't allowed, or null when it is.
  String? check(double v) {
    if (!v.isFinite) return 'Enter a number';
    if (integer && v != v.roundToDouble()) return 'Whole numbers only';
    if (choices != null && (v < 0 || v >= choices!.length)) return 'Pick one';
    if (min != null && v < min!) return 'At least ${fmtNum(min!)}';
    if (max != null && v > max!) return 'At most ${fmtNum(max!)}';
    return null;
  }
}

/// One answer line. [copy] is what the copy button puts on the clipboard
/// (defaults to [value]); [warn] marks advice to read before using it.
class CalcResult {
  final String label, value;
  final String? copy;
  final bool warn, main;
  const CalcResult(this.label, this.value, {this.copy, this.warn = false, this.main = false});
  const CalcResult.warn(this.value)
      : label = '',
        copy = null,
        warn = true,
        main = false;
}

/// The inputs don't make sense together ("measured can't be 0").
class CalcProblem implements Exception {
  final String message;
  const CalcProblem(this.message);
  @override
  String toString() => message;
}

void need(bool ok, String why) {
  if (!ok) throw CalcProblem(why);
}

class Calc {
  final String id, title, category, summary;
  final List<CalcInput> inputs;
  final List<CalcResult> Function(Map<String, double> v) run;

  /// How it works, in a sentence or two (and the formula).
  final String how;
  final List<String> tags;
  const Calc(this.id, this.title, this.category, this.summary, this.inputs, this.run,
      {required this.how, this.tags = const []});

  Map<String, double> get defaults => {for (final i in inputs) i.key: i.value};

  /// Field problems (key → message) for [v].
  Map<String, String> problems(Map<String, double> v) => {
        for (final i in inputs)
          i.key: ?i.check(v[i.key] ?? double.nan),
      };

  /// The answers, or a problem: (results, null) or (const [], message).
  (List<CalcResult>, String?) solve(Map<String, double> v) {
    final p = problems(v);
    if (p.isNotEmpty) return (const [], 'Fix the highlighted fields.');
    try {
      final r = run({...defaults, ...v});
      for (final x in r) {
        if (!x.warn && (x.value.contains('NaN') || x.value.contains('Infinity'))) {
          return (const [], 'These numbers don\'t give an answer. Check them.');
        }
      }
      return (r, null);
    } on CalcProblem catch (e) {
      return (const [], e.message);
    }
  }

  /// Plain text of the answers, to paste anywhere.
  String share(Map<String, double> v) {
    final (r, err) = solve(v);
    final ins = [
      for (final i in inputs)
        '${i.label}: ${i.choices != null ? i.choices![(v[i.key] ?? i.value).round().clamp(0, i.choices!.length - 1)] : '${fmtNum(v[i.key] ?? i.value)}${i.unit.isEmpty ? '' : ' ${i.unit}'}'}',
    ];
    return [
      title,
      ...ins,
      '—',
      if (err != null) err else ...[for (final x in r) x.warn ? '⚠ ${x.value}' : '${x.label}: ${x.value}'],
    ].join('\n');
  }

  bool matches(String q) {
    final t = q.trim().toLowerCase();
    if (t.isEmpty) return true;
    return [title, summary, category, ...tags].any((s) => s.toLowerCase().contains(t));
  }
}

/// A number without trailing zeros: 1.50 → "1.5", 2.0 → "2", -0.0 → "0".
String fmtNum(double v, [int dp = 4]) {
  if (!v.isFinite) return v.isNaN ? 'NaN' : (v > 0 ? 'Infinity' : '-Infinity');
  var s = v.toStringAsFixed(dp);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'\.?0+$'), '');
  return s == '-0' ? '0' : s;
}

/// Fixed decimals ("0.450"), for values you paste into a config.
String fx(double v, int dp) {
  final s = v.toStringAsFixed(dp);
  return RegExp(r'^-0\.?0*$').hasMatch(s) ? s.substring(1) : s;
}

String _pct(double v, [int dp = 1]) => '${fx(v, dp)}%';

String _signed(double v, int dp) => '${v >= 0 ? '+' : ''}${fx(v, dp)}';

String _hm(double hours) {
  if (!hours.isFinite || hours < 0) return '—';
  final m = (hours * 60).round();
  return m >= 60 ? '${m ~/ 60} h ${m % 60} min' : '$m min';
}

/// "1.2 MB" style sizes for calculator answers.
String fmtBytesCalc(double b) => b < 1024
    ? '${b.round()} B'
    : b < 1024 * 1024
        ? '${fx(b / 1024, 0)} KB'
        : b < 1024 * 1024 * 1024
            ? '${fx(b / 1024 / 1024, 1)} MB'
            : '${fx(b / 1024 / 1024 / 1024, 2)} GB';

/// The clock, overridable in tests.
DateTime Function() calcNow = DateTime.now;

String _clock(DateTime t) {
  final now = calcNow();
  final hm = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  final days = DateTime(t.year, t.month, t.day).difference(DateTime(now.year, now.month, now.day)).inDays;
  return switch (days) {
    0 => 'today $hm',
    1 => 'tomorrow $hm',
    -1 => 'yesterday $hm',
    _ => '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')} $hm',
  };
}

/// The layer that holds height [z] (its top counts as inside), 1-based.
/// The small epsilon stops float noise (1.8 ÷ 0.2 = 8.999…) moving a
/// height that sits exactly on a layer line into the next layer.
int layerHolding(double z, double lh, double first) =>
    z <= first ? 1 : ((z - first) / lh - 1e-6).ceil() + 1;

/// The first layer that starts at or above [z]: pause before it to change
/// colour (or drop magnets in) at that height. Never below 2.
int layerStartingAt(double z, double lh, double first) =>
    z <= first ? 2 : ((z - first) / lh + 1e-6).floor() + 2;

/// Where layer [n] starts.
double layerBottom(int n, double lh, double first) => n <= 1 ? 0 : first + (n - 2) * lh;

final _materialNames = [for (final m in materials) m.name];
Filament _mat(Map<String, double> v, [String k = 'mat']) => materials[v[k]!.round().clamp(0, materials.length - 1)];

CalcInput _matInput([String key = 'mat']) =>
    CalcInput(key, 'Filament', 0, choices: _materialNames, help: 'Sets the density.');

const _diameters = ['1.75 mm', '2.85 mm'];
double _dia(Map<String, double> v) => v['dia']!.round() == 1 ? 2.85 : 1.75;
const _diaInput = CalcInput('dia', 'Filament diameter', 0, choices: _diameters);

/// mm² cross-section of filament of diameter [d].
double filamentArea(double d) => math.pi * d * d / 4;

/// Klipper's skew factor from the diagonals AC, BD and side AD of a
/// printed square (same maths as klippy/extras/skew_correction.py).
double skewFactor(double ac, double bd, double ad) {
  final side = math.sqrt(2 * ac * ac + 2 * bd * bd - 4 * ad * ad) / 2;
  return math.tan(math.pi / 2 - math.acos((ac * ac - side * side - ad * ad) / (2 * side * ad)));
}

/// Dew point (°C) from air temperature and relative humidity (Magnus).
double dewPoint(double c, double rh) {
  const b = 17.62, k = 243.12;
  final g = math.log(rh / 100) + b * c / (k + c);
  return k * g / (b - g);
}

/// Nearest 1/[den] inch fraction of [inches]: "3/8", "1 1/4".
String inchFraction(double inches, {int den = 64}) {
  final neg = inches < 0;
  var n = (inches.abs() * den).round();
  final whole = n ~/ den;
  n %= den;
  var d = den;
  while (n > 0 && n % 2 == 0 && d % 2 == 0) {
    n ~/= 2;
    d ~/= 2;
  }
  final s = n == 0 ? '$whole' : (whole == 0 ? '$n/$d' : '$whole $n/$d');
  return neg && s != '0' ? '-$s' : s;
}

const _metric = [2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0];
const _metricNames = ['M2', 'M2.5', 'M3', 'M4', 'M5', 'M6', 'M8'];
// ISO 273 normal clearance holes, socket head diameters, hex nut across
// flats and thickness, typical heat-set insert holes.
const _clearance = [2.4, 2.9, 3.4, 4.5, 5.5, 6.6, 9.0];
const _headD = [3.8, 4.5, 5.5, 7.0, 8.5, 10.0, 13.0];
const _nutAf = [4.0, 5.0, 5.5, 7.0, 8.0, 10.0, 13.0];
const _nutH = [1.6, 2.0, 2.4, 3.2, 4.0, 5.0, 6.5];
const _insert = [3.2, 3.6, 4.0, 5.6, 6.4, 8.0, 9.7];

const _awg = ['26 AWG', '24 AWG', '22 AWG', '20 AWG', '18 AWG', '16 AWG', '14 AWG', '12 AWG'];
const _awgOhmPerM = [0.1339, 0.0842, 0.0530, 0.0333, 0.0210, 0.0132, 0.00829, 0.00521];
// ponytail: rough chassis-wiring limits for short runs in a printer.
const _awgAmps = [2.0, 3.5, 5.0, 7.5, 10.0, 13.0, 17.0, 23.0];
const _awgMm2 = [0.13, 0.21, 0.33, 0.52, 0.82, 1.31, 2.08, 3.31];

const categories = [
  'Calibration',
  'Filament',
  'Speed and flow',
  'Layers and walls',
  'Size and fit',
  'Cost and time',
  'Electrics',
  'Klipper config',
  'Mechanics',
  'Units',
];

final List<Calc> calculators = [
  // ------------------------------------------------------------ Calibration
  Calc('rotation_distance', 'Extruder rotation distance', 'Calibration',
      'Fix under- or over-extrusion at the extruder (Klipper).', const [
    CalcInput('rd', 'rotation_distance now', 7.5, unit: 'mm', min: 0.1, max: 100),
    CalcInput('req', 'Asked to extrude', 100, unit: 'mm', min: 1, max: 1000),
    CalcInput('act', 'Actually extruded', 100, unit: 'mm', min: 1, max: 2000),
  ], (v) {
    final n = v['rd']! * v['act']! / v['req']!;
    final ch = (v['act']! / v['req']! - 1) * 100;
    return [
      CalcResult('New rotation_distance', fx(n, 4), main: true, copy: 'rotation_distance: ${fx(n, 4)}'),
      CalcResult('Change', _pct(ch)),
      if (ch.abs() > 10)
        const CalcResult.warn('More than 10% off: check the extruder gears grip and nothing slips before saving this.'),
      if (ch.abs() < 0.5) const CalcResult.warn('Within 0.5%: leave it as it is.'),
    ];
  }, how: 'new = old × actual ÷ requested. Extrude slowly (about 5 mm/s) with the nozzle hot, and measure from a mark.',
      tags: ['esteps', 'extruder', 'calibrate']),
  Calc('extrude_mark', 'Extruder mark method', 'Calibration',
      'Work out how much really went in, from a mark on the filament.', const [
    CalcInput('mark', 'Mark above the extruder', 120, unit: 'mm', min: 1, max: 1000),
    CalcInput('left', 'Mark left after extruding', 20, unit: 'mm', min: 0, max: 1000),
    CalcInput('req', 'Asked to extrude', 100, unit: 'mm', min: 1, max: 1000),
    CalcInput('rd', 'rotation_distance now', 7.5, unit: 'mm', min: 0.1, max: 100),
  ], (v) {
    final act = v['mark']! - v['left']!;
    need(act > 0, 'The mark left must be shorter than the mark you started with.');
    final n = v['rd']! * act / v['req']!;
    return [
      CalcResult('Actually extruded', '${fx(act, 1)} mm'),
      CalcResult('New rotation_distance', fx(n, 4), main: true, copy: 'rotation_distance: ${fx(n, 4)}'),
      CalcResult('Error', _pct((act / v['req']! - 1) * 100)),
    ];
  }, how: 'Extruded = mark − what is left. Then new rotation_distance = old × extruded ÷ requested.',
      tags: ['extruder', 'esteps']),
  Calc('esteps', 'E-steps (Marlin)', 'Calibration', 'The Marlin version of the extruder fix: steps per mm.', const [
    CalcInput('es', 'E-steps now', 93, unit: 'steps/mm', min: 1, max: 5000),
    CalcInput('req', 'Asked to extrude', 100, unit: 'mm', min: 1, max: 1000),
    CalcInput('act', 'Actually extruded', 100, unit: 'mm', min: 1, max: 2000),
  ], (v) {
    final n = v['es']! * v['req']! / v['act']!;
    return [
      CalcResult('New E-steps', fx(n, 2), main: true, copy: 'M92 E${fx(n, 2)}'),
      CalcResult('Command', 'M92 E${fx(n, 2)} then M500'),
    ];
  }, how: 'new = old × requested ÷ actual (the inverse of rotation_distance).', tags: ['marlin', 'm92']),
  Calc('flow_wall', 'Flow from a single wall', 'Calibration',
      'Measure a one-wall cube with calipers and correct the flow.', const [
    CalcInput('flow', 'Flow now', 100, unit: '%', min: 50, max: 150),
    CalcInput('exp', 'Wall should be', 0.45, unit: 'mm', min: 0.1, max: 3),
    CalcInput('meas', 'Wall measures', 0.47, unit: 'mm', min: 0.05, max: 5),
  ], (v) {
    final n = v['flow']! * v['exp']! / v['meas']!;
    return [
      CalcResult('New flow', _pct(n), main: true, copy: fx(n, 1)),
      CalcResult('As a flow ratio', fx(n / 100, 3), copy: fx(n / 100, 3)),
      if ((n - v['flow']!).abs() > 10)
        const CalcResult.warn('A big jump: measure several walls and check the filament diameter first.'),
    ];
  }, how: 'new = flow × expected ÷ measured. Measure the middle of each wall, not near seams.',
      tags: ['extrusion multiplier', 'flow ratio']),
  Calc('orca_flow', 'OrcaSlicer flow test', 'Calibration',
      'Turn the best block of Orca\'s flow rate test into a flow ratio.', const [
    CalcInput('ratio', 'Flow ratio now', 0.98, min: 0.5, max: 1.5),
    CalcInput('mod', 'Best block\'s number', 0, min: -20, max: 20,
        help: 'Pass 1 blocks run −20…+20, pass 2 −9…0.'),
  ], (v) {
    final n = v['ratio']! * (100 + v['mod']!) / 100;
    return [
      CalcResult('New flow ratio', fx(n, 3), main: true),
      if (v['mod']!.abs() >= 15) const CalcResult.warn('At the edge of the test: run pass 1 again from the new ratio.'),
    ];
  }, how: 'new = old × (100 + modifier) ÷ 100, as OrcaSlicer works it out.', tags: ['orca', 'flow ratio']),
  Calc('pa_tower', 'Pressure advance tower', 'Calibration', 'Read the best height off a PA tower.', const [
    CalcInput('start', 'Start value', 0, min: 0, max: 2),
    CalcInput('step', 'Added per mm', 0.005, min: 0, max: 0.1),
    CalcInput('h', 'Best-looking height', 10, unit: 'mm', min: 0, max: 500),
  ], (v) {
    final pa = v['start']! + v['h']! * v['step']!;
    return [
      CalcResult('Pressure advance', fx(pa, 4), main: true),
      CalcResult('Klipper', 'SET_PRESSURE_ADVANCE ADVANCE=${fx(pa, 4)}'),
      CalcResult('Config', 'pressure_advance: ${fx(pa, 4)}'),
      CalcResult('Marlin', 'M900 K${fx(pa, 4)}'),
      if (pa > 0.12) const CalcResult.warn('High for direct drive (usually 0.02–0.08). Check the tower again.'),
    ];
  }, how: 'PA = start + height × step. Pick the height where corners are sharpest without gaps.',
      tags: ['linear advance', 'pa', 'k factor']),
  Calc('pa_lines', 'Pressure advance lines', 'Calibration', 'Read the best line of a PA pattern or line test.', const [
    CalcInput('start', 'First line value', 0, min: 0, max: 2),
    CalcInput('step', 'Step per line', 0.002, min: 0.0001, max: 0.1),
    CalcInput('n', 'Best line (1 = first)', 15, min: 1, max: 500, integer: true),
  ], (v) {
    final pa = v['start']! + (v['n']! - 1) * v['step']!;
    return [
      CalcResult('Pressure advance', fx(pa, 4), main: true),
      CalcResult('Klipper', 'SET_PRESSURE_ADVANCE ADVANCE=${fx(pa, 4)}'),
    ];
  }, how: 'PA = first + (line − 1) × step.', tags: ['pa', 'pattern']),
  Calc('temp_tower', 'Temperature tower', 'Calibration', 'Find the temperature of the best block.', const [
    CalcInput('start', 'Bottom temperature', 230, unit: '°C', min: 150, max: 350),
    CalcInput('step', 'Change per block', -5, unit: '°C', min: -50, max: 50),
    CalcInput('every', 'Block height', 10, unit: 'mm', min: 0.5, max: 100),
    CalcInput('h', 'Best-looking height', 15, unit: 'mm', min: 0, max: 500),
  ], (v) {
    final block = (v['h']! / v['every']!).floor();
    final t = v['start']! + block * v['step']!;
    return [
      CalcResult('Print at', '${fx(t, 0)} °C', main: true, copy: fx(t, 0)),
      CalcResult('Block', '${block + 1} from the bottom'),
      if (t < 170 || t > 320) const CalcResult.warn('That is outside what most hotends and filaments use.'),
    ];
  }, how: 'temperature = bottom + floor(height ÷ block) × change.', tags: ['temp']),
  Calc('retract_tower', 'Retraction tower', 'Calibration', 'Read the retraction length off a tower.', const [
    CalcInput('start', 'Bottom retraction', 0, unit: 'mm', min: 0, max: 10),
    CalcInput('step', 'Added per block', 0.2, unit: 'mm', min: 0, max: 5),
    CalcInput('every', 'Block height', 5, unit: 'mm', min: 0.5, max: 100),
    CalcInput('h', 'Height with no strings', 12, unit: 'mm', min: 0, max: 500),
  ], (v) {
    final r = v['start']! + (v['h']! / v['every']!).floor() * v['step']!;
    return [
      CalcResult('Retraction length', '${fx(r, 2)} mm', main: true, copy: fx(r, 2)),
      if (r > 2) const CalcResult.warn('Over 2 mm is a lot for direct drive. Dry the filament first; it strings when wet.'),
    ];
  }, how: 'length = bottom + floor(height ÷ block) × step.', tags: ['stringing', 'retraction']),
  Calc('shrink', 'Shrinkage', 'Calibration', 'Scale a part so it comes out at its designed size.', const [
    CalcInput('des', 'Designed size', 100, unit: 'mm', min: 0.1, max: 2000),
    CalcInput('got', 'Printed size', 99.5, unit: 'mm', min: 0.1, max: 2000),
  ], (v) {
    final s = v['des']! / v['got']! * 100;
    return [
      CalcResult('Scale the model to', _pct(s, 2), main: true, copy: fx(s, 2)),
      CalcResult('Shrinkage', _pct((1 - v['got']! / v['des']!) * 100, 2)),
      if ((s - 100).abs() > 3) const CalcResult.warn('Over 3% off: check the steps or belts rather than scaling.'),
    ];
  }, how: 'scale = designed ÷ printed × 100%.', tags: ['scale', 'shrink']),
  Calc('xyz_cube', 'XYZ cube per axis', 'Calibration', 'Compare a calibration cube on each axis.', const [
    CalcInput('size', 'Cube size', 20, unit: 'mm', min: 1, max: 500),
    CalcInput('x', 'Measured X', 20.05, unit: 'mm', min: 0.1, max: 600),
    CalcInput('y', 'Measured Y', 19.95, unit: 'mm', min: 0.1, max: 600),
    CalcInput('z', 'Measured Z', 20.0, unit: 'mm', min: 0.1, max: 600),
  ], (v) {
    String s(double m) => _pct(v['size']! / m * 100, 2);
    String e(double m) => '${_signed(m - v['size']!, 2)} mm';
    return [
      CalcResult('X scale', s(v['x']!), main: true),
      CalcResult('Y scale', s(v['y']!)),
      CalcResult('Z scale', s(v['z']!)),
      CalcResult('Errors X / Y / Z', '${e(v['x']!)} · ${e(v['y']!)} · ${e(v['z']!)}'),
      if ((v['x']! - v['y']!).abs() > 0.2)
        const CalcResult.warn('X and Y differ a lot: check belt tension and the cube for skew.'),
    ];
  }, how: 'Per axis: scale = size ÷ measured × 100%. Small X/Y errors are usually flow or elephant foot, not steps.',
      tags: ['cube', 'dimension']),
  Calc('skew', 'Skew correction', 'Calibration', 'Klipper SET_SKEW from a printed skew square.', const [
    CalcInput('ac', 'Diagonal A–C', 141.6, unit: 'mm', min: 1, max: 2000),
    CalcInput('bd', 'Diagonal B–D', 141.2, unit: 'mm', min: 1, max: 2000),
    CalcInput('ad', 'Side A–D', 100, unit: 'mm', min: 1, max: 2000),
  ], (v) {
    final f = skewFactor(v['ac']!, v['bd']!, v['ad']!);
    need(f.isFinite, 'Those lengths can\'t come from one square. Measure again.');
    final deg = math.atan(f) * 180 / math.pi;
    return [
      CalcResult('Skew factor', fx(f, 6), main: true),
      CalcResult('Angle off square', '${fx(deg, 3)}°'),
      CalcResult('Command', 'SET_SKEW XY=${fx(v['ac']!, 2)},${fx(v['bd']!, 2)},${fx(v['ad']!, 2)}'),
      CalcResult('Over 100 mm', '${fx(f * 100, 3)} mm'),
    ];
  }, how: 'Klipper\'s formula from skew_correction: works out the frame angle from both diagonals and one side.',
      tags: ['square', 'frame']),
  Calc('z_offset', 'First layer thickness', 'Calibration', 'Nudge Z offset from a measured first layer.', const [
    CalcInput('target', 'First layer height', 0.2, unit: 'mm', min: 0.05, max: 1),
    CalcInput('meas', 'Measured thickness', 0.25, unit: 'mm', min: 0, max: 2),
  ], (v) {
    final d = v['target']! - v['meas']!;
    return [
      CalcResult('Adjust by', '${_signed(d, 3)} mm', main: true, copy: 'SET_GCODE_OFFSET Z_ADJUST=${fx(d, 3)} MOVE=1'),
      CalcResult('Command', 'SET_GCODE_OFFSET Z_ADJUST=${fx(d, 3)} MOVE=1'),
      CalcResult('Meaning', d < 0 ? 'Nozzle down (closer to the bed)' : d > 0 ? 'Nozzle up (further from the bed)' : 'Spot on'),
      if (d.abs() > 0.15) const CalcResult.warn('More than 0.15 mm: re-level or re-probe instead of nudging.'),
    ];
  }, how: 'A first layer thicker than asked means the nozzle sits too high: lower it by the difference.',
      tags: ['z offset', 'baby step', 'first layer']),
  Calc('ringing', 'Ringing frequency', 'Calibration', 'Resonance frequency from ripples on a ringing tower.', const [
    CalcInput('speed', 'Print speed', 100, unit: 'mm/s', min: 1, max: 1000),
    CalcInput('n', 'Ripples counted', 6, min: 1, max: 100, integer: true),
    CalcInput('dist', 'Over a distance of', 12, unit: 'mm', min: 0.1, max: 200),
  ], (v) {
    final f = v['speed']! * v['n']! / v['dist']!;
    return [
      CalcResult('Frequency', '${fx(f, 1)} Hz', main: true, copy: fx(f, 1)),
      CalcResult('Config', 'shaper_freq_x: ${fx(f, 1)} (or _y for that axis)'),
      if (f < 20 || f > 150) const CalcResult.warn('Outside the usual 20–150 Hz: count the ripples again.'),
    ];
  }, how: 'frequency = speed × ripples ÷ distance (Klipper\'s manual tuning method).',
      tags: ['input shaper', 'resonance', 'ghosting']),
  Calc('max_flow_test', 'Max flow test', 'Calibration', 'Read the volumetric flow limit off a flow tower.', const [
    CalcInput('start', 'Flow at the bottom', 5, unit: 'mm³/s', min: 0, max: 100),
    CalcInput('step', 'Added per mm', 0.5, unit: 'mm³/s', min: 0, max: 20),
    CalcInput('h', 'Height where it fails', 30, unit: 'mm', min: 0, max: 500),
  ], (v) {
    final f = v['start']! + v['h']! * v['step']!;
    return [
      CalcResult('Max flow', '${fx(f, 1)} mm³/s'),
      CalcResult('Set in the slicer', '${fx(f * 0.85, 1)} mm³/s', main: true, copy: fx(f * 0.85, 1)),
    ];
  }, how: 'flow = start + height × step; use about 85% of it so prints don\'t sit on the edge.',
      tags: ['volumetric', 'flow']),
  Calc('hole_comp', 'Hole size compensation', 'Calibration', 'Make printed holes come out the right size.', const [
    CalcInput('des', 'Hole designed', 10, unit: 'mm', min: 0.5, max: 500),
    CalcInput('got', 'Hole measures', 9.7, unit: 'mm', min: 0.1, max: 500),
  ], (v) {
    final c = (v['des']! - v['got']!) / 2;
    return [
      CalcResult('X-Y hole compensation', '${fx(c, 3)} mm', main: true, copy: fx(c, 3)),
      CalcResult('Or draw the hole', '${fx(v['des']! + 2 * c, 2)} mm'),
    ];
  }, how: 'Orca\'s "X-Y hole compensation" grows each hole by this much per side: (designed − measured) ÷ 2.',
      tags: ['hole', 'tolerance']),
  Calc('elephant', 'Elephant foot', 'Calibration', 'Size the elephant foot compensation.', const [
    CalcInput('nom', 'Width above the bulge', 20, unit: 'mm', min: 0.5, max: 500),
    CalcInput('foot', 'Width at the first layer', 20.3, unit: 'mm', min: 0.5, max: 500),
  ], (v) {
    final c = (v['foot']! - v['nom']!) / 2;
    return [
      CalcResult('Elephant foot compensation', '${fx(math.max(0, c), 2)} mm', main: true, copy: fx(math.max(0, c), 2)),
      if (c > 0.4) const CalcResult.warn('A lot of squish: raise Z offset a little or lower the bed temperature first.'),
    ];
  }, how: 'Per side: (first layer width − width above) ÷ 2.', tags: ['first layer']),
  Calc('bed_screw', 'Bed screw turns', 'Calibration', 'Turn a height difference into screw turns.', const [
    CalcInput('diff', 'Corner is higher by', 0.15, unit: 'mm', min: -5, max: 5),
    CalcInput('pitch', 'Screw pitch', 0.7, unit: 'mm/turn', min: 0.1, max: 3, help: 'M3 0.5, M4 0.7, M5 0.8'),
  ], (v) {
    final t = v['diff']! / v['pitch']!;
    return [
      CalcResult('Turns', fx(t.abs(), 2), main: true),
      CalcResult('In words', turnsText(t)),
      CalcResult('Which way', t.abs() < 0.06 ? 'Leave it' : t > 0 ? 'Lower that corner' : 'Raise that corner'),
    ];
  }, how: 'turns = difference ÷ pitch. Which way the screw turns depends on your bed: try a little first.',
      tags: ['level', 'tramming']),

  // --------------------------------------------------------------- Filament
  // One filament weight/length converter (was also "Filament length to weight").
  Calc('weight_length', 'Filament weight and length', 'Filament', 'Metres in some grams, or grams in some metres.', [
    const CalcInput('n', 'Amount', 1000, min: 0, max: 100000),
    const CalcInput('u', 'From', 0, choices: ['grams', 'metres']),
    _matInput(),
    _diaInput,
  ], (v) {
    final m = _mat(v);
    final gPerM = m.density * filamentArea(_dia(v)); // mm² × 1 m = that many cm³
    final fromG = v['u']!.round() == 0;
    final g = fromG ? v['n']! : v['n']! * gPerM;
    final metres = fromG ? v['n']! / gPerM : v['n']!;
    return [
      if (fromG)
        CalcResult('Length', '${fx(metres, 1)} m', main: true)
      else
        CalcResult('Weight', '${fx(g, 1)} g', main: true),
      CalcResult('Volume', '${fx(g / m.density, 1)} cm³'),
      CalcResult('Per metre', '${fx(gPerM, 2)} g'),
    ];
  }, how: 'weight = length × cross-section × density.', tags: ['metres', 'spool', 'grams']),
  Calc('spool_left', 'Weigh a spool', 'Filament', 'What is left on a spool you put on the scale.', [
    const CalcInput('gross', 'On the scale', 1180, unit: 'g', min: 0, max: 20000),
    const CalcInput('empty', 'Empty spool', 250, unit: 'g', min: 0, max: 5000,
        help: 'Cardboard ~150 g, plastic 200–300 g.'),
    _matInput(),
  ], (v) {
    final g = math.max(0.0, v['gross']! - v['empty']!);
    final m = metresOf(_mat(v), g);
    return [
      CalcResult('Filament left', '${fx(g, 0)} g', main: true),
      CalcResult('Length', '${fx(m, 0)} m'),
      if (g < 100) const CalcResult.warn('Under 100 g: enough for small prints only.'),
    ];
  }, how: 'left = scale − empty spool; length from the material density.', tags: ['spool', 'remaining']),
  // One spool check (was also "Spool after this print").
  Calc('enough', 'Enough filament?', 'Filament', 'Will this spool finish the print, and what is left after?', const [
    CalcInput('left', 'On the spool', 180, unit: 'g', min: 0, max: 20000),
    CalcInput('need', 'The print needs', 150, unit: 'g', min: 0, max: 20000),
    CalcInput('margin', 'Safety margin', 10, unit: '%', min: 0, max: 100),
    CalcInput('next', 'A typical print of yours', 60, unit: 'g', min: 0.1, max: 20000),
  ], (v) {
    final need2 = v['need']! * (1 + v['margin']! / 100);
    final ok = v['left']! >= need2;
    final after = v['left']! - v['need']!;
    return [
      CalcResult('Answer', ok ? 'Yes' : 'No: swap spools', main: true),
      CalcResult('Left after the print', '${fx(after, 0)} g'),
      if (after > 0) CalcResult('Typical prints after that', '${(after / v['next']!).floor()}'),
      CalcResult('Needed with margin', '${fx(need2, 0)} g'),
      if (!ok && v['left']! >= v['need']!)
        const CalcResult.warn('Only just: the purge, skirt and estimate error can eat the rest.'),
    ];
  }, how: 'Compare what is left with the slicer\'s weight plus a margin; then how many typical prints still fit.',
      tags: ['run out', 'remaining']),
  Calc('diameter', 'Filament diameter check', 'Filament', 'Average three caliper readings and fix flow.', const [
    CalcInput('a', 'Reading 1', 1.74, unit: 'mm', min: 1, max: 4),
    CalcInput('b', 'Reading 2', 1.76, unit: 'mm', min: 1, max: 4),
    CalcInput('c', 'Reading 3', 1.75, unit: 'mm', min: 1, max: 4),
    CalcInput('nom', 'Nominal', 1.75, unit: 'mm', min: 1, max: 4),
  ], (v) {
    final avg = (v['a']! + v['b']! + v['c']!) / 3;
    final spread = [v['a']!, v['b']!, v['c']!].reduce(math.max) - [v['a']!, v['b']!, v['c']!].reduce(math.min);
    final flow = math.pow(v['nom']! / avg, 2) * 100;
    return [
      CalcResult('Average', '${fx(avg, 3)} mm', main: true, copy: fx(avg, 3)),
      CalcResult('Spread', '${fx(spread, 3)} mm'),
      CalcResult('Flow to compensate', _pct(flow.toDouble())),
      if (spread > 0.05) const CalcResult.warn('Varies over 0.05 mm: expect uneven walls with this spool.'),
    ];
  }, how: 'Flow scales with the square of the diameter: (nominal ÷ average)².', tags: ['calipers']),
  Calc('density', 'Filament density', 'Filament', 'Work out density from a weighed length.', const [
    CalcInput('m', 'Length cut', 1, unit: 'm', min: 0.01, max: 100),
    CalcInput('g', 'It weighs', 2.98, unit: 'g', min: 0.01, max: 10000),
    CalcInput('d', 'Diameter', 1.75, unit: 'mm', min: 1, max: 4),
  ], (v) {
    final cm3 = filamentArea(v['d']!) * v['m']! * 1000 / 1000;
    final rho = v['g']! / cm3;
    final near = materials.reduce((a, b) => (a.density - rho).abs() <= (b.density - rho).abs() ? a : b);
    return [
      CalcResult('Density', '${fx(rho, 3)} g/cm³', main: true, copy: fx(rho, 3)),
      CalcResult('Closest material', '${near.name} (${near.density})'),
    ];
  }, how: 'density = weight ÷ (cross-section × length). Weigh at least 1 m on a 0.01 g scale.', tags: ['identify']),
  Calc('spools_buy', 'Spools to buy', 'Filament', 'How many spools a job needs.', const [
    CalcInput('per', 'Per part', 45, unit: 'g', min: 0, max: 100000),
    CalcInput('n', 'Parts', 40, min: 1, max: 100000, integer: true),
    CalcInput('waste', 'Waste and failures', 10, unit: '%', min: 0, max: 200),
    CalcInput('spool', 'Spool size', 1000, unit: 'g', min: 1, max: 20000),
  ], (v) {
    final total = v['per']! * v['n']! * (1 + v['waste']! / 100);
    final spools = (total / v['spool']!).ceil();
    return [
      CalcResult('Spools', '$spools', main: true),
      CalcResult('Filament', '${fx(total / 1000, 2)} kg'),
      CalcResult('Left over', '${fx(spools * v['spool']! - total, 0)} g'),
    ];
  }, how: 'total = per part × parts × (1 + waste); spools rounded up.', tags: ['batch', 'order']),
  Calc('purge', 'Colour change waste', 'Filament', 'Purge filament on a multicolour print.', const [
    CalcInput('changes', 'Colour changes', 120, min: 0, max: 100000, integer: true),
    CalcInput('purge', 'Purge per change', 0.6, unit: 'g', min: 0, max: 20, help: 'CFS default ~0.5–1 g'),
    CalcInput('model', 'Model weight', 80, unit: 'g', min: 0.1, max: 100000),
    CalcInput('price', 'Filament price', 20, unit: '/kg', min: 0, max: 1000),
  ], (v) {
    final w = v['changes']! * v['purge']!;
    return [
      CalcResult('Purged', '${fx(w, 0)} g', main: true),
      CalcResult('Share of the print', _pct(w / (w + v['model']!) * 100, 0)),
      CalcResult('Purge cost', fx(w / 1000 * v['price']!, 2)),
      if (w > v['model']!) const CalcResult.warn('More waste than model: purge into infill or a prime tower, or use fewer colours per layer.'),
    ];
  }, how: 'waste = changes × purge per change.', tags: ['multicolour', 'cfs', 'prime tower']),
  Calc('dew', 'Dew point and storage', 'Filament', 'How damp the air is for your filament.', const [
    CalcInput('t', 'Room temperature', 25, unit: '°C', min: -20, max: 60),
    CalcInput('rh', 'Humidity', 55, unit: '%', min: 1, max: 100),
  ], (v) {
    final d = dewPoint(v['t']!, v['rh']!);
    return [
      CalcResult('Dew point', '${fx(d, 1)} °C', main: true),
      CalcResult('Storage', v['rh']! <= 20 ? 'Dry: fine for everything' : v['rh']! <= 40 ? 'OK for PLA and PETG' : 'Too damp: seal spools with desiccant'),
      if (v['rh']! > 40) const CalcResult.warn('Nylon, PVA and TPU go bad in hours at this humidity.'),
    ];
  }, how: 'Magnus formula for the dew point. Keep filament under 20–30% RH, nylon under 15%.',
      tags: ['humidity', 'dry box']),
  Calc('spool_od', 'Filament left from spool size', 'Filament', 'Estimate what is left by measuring the wound filament.',
      [
    const CalcInput('od', 'Filament outer diameter', 150, unit: 'mm', min: 1, max: 500),
    const CalcInput('hub', 'Hub diameter', 100, unit: 'mm', min: 1, max: 500),
    const CalcInput('w', 'Spool inside width', 65, unit: 'mm', min: 1, max: 300),
    _matInput(),
  ], (v) {
    need(v['od']! > v['hub']!, 'The filament must be wider than the hub.');
    // ponytail: 0.85 packing for round strands wound in layers.
    final cm3 = math.pi / 4 * (v['od']! * v['od']! - v['hub']! * v['hub']!) * v['w']! * 0.85 / 1000;
    final g = cm3 * _mat(v).density;
    return [
      CalcResult('About', '${fx(g, 0)} g', main: true),
      CalcResult('Length', '${fx(metresOf(_mat(v), g), 0)} m'),
      const CalcResult.warn('An estimate (±15%): weigh the spool when it matters.'),
    ];
  }, how: 'volume of the ring × 0.85 packing × density.', tags: ['remaining']),
  Calc('filament_cost', 'Cost of a print by length', 'Filament', 'Turn the slicer\'s metres into money.', [
    const CalcInput('m', 'Filament used', 12.5, unit: 'm', min: 0, max: 100000),
    const CalcInput('price', 'Spool price', 20, min: 0, max: 1000),
    const CalcInput('kg', 'Spool weight', 1, unit: 'kg', min: 0.05, max: 20),
    _matInput(),
  ], (v) {
    final g = v['m']! * filamentArea(1.75) * _mat(v).density;
    return [
      CalcResult('Cost', fx(g / 1000 / v['kg']! * v['price']!, 2), main: true),
      CalcResult('Weight', '${fx(g, 1)} g'),
    ];
  }, how: 'grams from length and density, then the spool price per gram.', tags: ['price']),
  Calc('price_gram', 'Price per gram', 'Filament', 'Compare spools of different sizes.', const [
    CalcInput('price', 'Spool price', 20, min: 0, max: 10000),
    CalcInput('kg', 'Spool weight', 1, unit: 'kg', min: 0.05, max: 50),
    CalcInput('ship', 'Shipping', 0, min: 0, max: 1000),
  ], (v) {
    final perKg = (v['price']! + v['ship']!) / v['kg']!;
    return [
      CalcResult('Per kg', fx(perKg, 2), main: true),
      CalcResult('Per gram', fx(perKg / 1000, 4)),
      CalcResult('Per 100 g', fx(perKg / 10, 2)),
    ];
  }, how: '(price + shipping) ÷ weight.', tags: ['cost', 'compare']),

  // --------------------------------------------------------- Speed and flow
  Calc('max_speed', 'Fastest speed for your hotend', 'Speed and flow', 'Speed limit from the hotend\'s flow.', const [
    CalcInput('vol', 'Max volumetric flow', 24, unit: 'mm³/s', min: 0.5, max: 200),
    CalcInput('lh', 'Layer height', 0.2, unit: 'mm', min: 0.02, max: 2),
    CalcInput('lw', 'Line width', 0.45, unit: 'mm', min: 0.1, max: 3),
  ], (v) {
    final s = v['vol']! / (v['lh']! * v['lw']!);
    return [
      CalcResult('Up to', '${fx(s, 0)} mm/s', main: true, copy: fx(s, 0)),
      CalcResult('At 85% (safe)', '${fx(s * 0.85, 0)} mm/s'),
    ];
  }, how: 'speed = flow ÷ (layer height × line width).', tags: ['volumetric']),
  Calc('flow_at_speed', 'Flow at a speed', 'Speed and flow', 'How hard a speed pushes the hotend.', [
    const CalcInput('speed', 'Speed', 200, unit: 'mm/s', min: 1, max: 2000),
    const CalcInput('lh', 'Layer height', 0.2, unit: 'mm', min: 0.02, max: 2),
    const CalcInput('lw', 'Line width', 0.45, unit: 'mm', min: 0.1, max: 3),
    _matInput(),
  ], (v) {
    final f = v['speed']! * v['lh']! * v['lw']!;
    final lim = _mat(v).flow;
    return [
      CalcResult('Flow', '${fx(f, 1)} mm³/s', main: true),
      CalcResult('Filament feed', '${fx(f / filamentArea(1.75), 1)} mm/s'),
      CalcResult('${_mat(v).name} limit (typical)', '~${fx(lim, 0)} mm³/s'),
      if (f > lim) CalcResult.warn('Above what ${_mat(v).name} usually melts: slow down or print hotter.'),
    ];
  }, how: 'flow = speed × layer height × line width.', tags: ['volumetric']),
  Calc('accel_reach', 'Can it reach full speed?', 'Speed and flow',
      'Whether a line is long enough to reach the set speed.', const [
    CalcInput('speed', 'Set speed', 300, unit: 'mm/s', min: 1, max: 2000),
    CalcInput('accel', 'Acceleration', 10000, unit: 'mm/s²', min: 10, max: 100000),
    CalcInput('len', 'Line length', 20, unit: 'mm', min: 0.1, max: 2000),
  ], (v) {
    final peak = math.sqrt(v['accel']! * v['len']!);
    final full = v['speed']! * v['speed']! / v['accel']!;
    return [
      CalcResult('Top speed on this line', '${fx(math.min(peak, v['speed']!), 0)} mm/s', main: true),
      CalcResult('Line needed for full speed', '${fx(full, 1)} mm'),
      CalcResult('Time to reach speed', '${fx(v['speed']! / v['accel']! * 1000, 0)} ms'),
      if (peak < v['speed']!) const CalcResult.warn('Never reaches the set speed: raising speed won\'t help here, acceleration will.'),
    ];
  }, how: 'Speeding up then slowing down over L at acceleration a peaks at √(a·L); full speed needs v²÷a.',
      tags: ['acceleration']),
  Calc('min_layer_time', 'Minimum layer time', 'Speed and flow', 'How fast a small layer can print and still cool.', const [
    CalcInput('len', 'Path length of a layer', 400, unit: 'mm', min: 1, max: 100000),
    CalcInput('t', 'Minimum layer time', 8, unit: 's', min: 1, max: 120),
  ], (v) {
    final s = v['len']! / v['t']!;
    return [
      CalcResult('Max speed', '${fx(s, 0)} mm/s', main: true),
      CalcResult('At 100 mm/s it takes', '${fx(v['len']! / 100, 1)} s'),
    ];
  }, how: 'speed = layer path length ÷ minimum time.', tags: ['cooling', 'small parts']),
  Calc('step_rate', 'Stepper step rate', 'Speed and flow', 'Check the MCU keeps up at a speed.', const [
    CalcInput('speed', 'Speed', 500, unit: 'mm/s', min: 1, max: 5000),
    CalcInput('rd', 'rotation_distance', 40, unit: 'mm', min: 0.1, max: 200),
    CalcInput('micro', 'Microsteps', 16, min: 1, max: 256, integer: true),
    CalcInput('full', 'Full steps per turn', 200, min: 1, max: 1000, integer: true),
  ], (v) {
    final perMm = v['full']! * v['micro']! / v['rd']!;
    final khz = perMm * v['speed']! / 1000;
    return [
      CalcResult('Steps per mm', fx(perMm, 2)),
      CalcResult('Step rate', '${fx(khz, 1)} kHz', main: true),
      CalcResult('Motor speed', '${fx(v['speed']! / v['rd']! * 60, 0)} rpm'),
      if (khz > 200) const CalcResult.warn('Above ~200 kHz many boards struggle: fewer microsteps or a faster MCU.'),
    ];
  }, how: 'step rate = full steps × microsteps ÷ rotation_distance × speed.', tags: ['microsteps', 'mcu']),
  Calc('extruder_rpm', 'Extruder motor speed', 'Speed and flow', 'How fast the extruder motor turns at a flow.', const [
    CalcInput('flow', 'Flow', 20, unit: 'mm³/s', min: 0.1, max: 200),
    CalcInput('rd', 'rotation_distance', 7.5, unit: 'mm', min: 0.1, max: 100),
    CalcInput('d', 'Filament', 1.75, unit: 'mm', min: 1, max: 3),
  ], (v) {
    final feed = v['flow']! / filamentArea(v['d']!);
    return [
      CalcResult('Filament feed', '${fx(feed, 1)} mm/s'),
      CalcResult('Motor', '${fx(feed / v['rd']! * 60, 0)} rpm', main: true),
    ];
  }, how: 'feed = flow ÷ cross-section; rpm = feed ÷ rotation_distance × 60.', tags: ['extruder']),
  Calc('print_time_volume', 'Rough print time', 'Speed and flow', 'A lower bound for print time from part volume.', const [
    CalcInput('cm3', 'Plastic in the part', 40, unit: 'cm³', min: 0.01, max: 100000),
    CalcInput('flow', 'Average flow', 10, unit: 'mm³/s', min: 0.1, max: 200,
        help: 'Real prints average 30–60% of the hotend\'s max.'),
  ], (v) {
    final h = v['cm3']! * 1000 / v['flow']! / 3600;
    return [
      CalcResult('At least', _hm(h), main: true),
      CalcResult('Hours', fx(h, 2)),
    ];
  }, how: 'time = volume ÷ average flow. Travel, cooling and slow walls add to it.', tags: ['estimate']),

  // ------------------------------------------------------ Layers and walls
  Calc('layers', 'Layers in a part', 'Layers and walls', 'Layer count and heights.', const [
    CalcInput('h', 'Part height', 50, unit: 'mm', min: 0.01, max: 2000),
    CalcInput('lh', 'Layer height', 0.2, unit: 'mm', min: 0.02, max: 2),
    CalcInput('first', 'First layer', 0.2, unit: 'mm', min: 0.02, max: 2),
  ], (v) {
    final n = layerHolding(v['h']!, v['lh']!, v['first']!);
    final top = v['first']! + (n - 1) * v['lh']!;
    return [
      CalcResult('Layers', '$n', main: true),
      CalcResult('Top layer ends at', '${fx(top, 2)} mm'),
      if ((top - v['h']!).abs() > 0.01) CalcResult('Height error', '${_signed(top - v['h']!, 2)} mm'),
    ];
  }, how: 'layers = 1 + ⌈(height − first layer) ÷ layer height⌉.', tags: ['count']),
  Calc('layer_at', 'Layer at a height', 'Layers and walls', 'Which layer to pause or change colour at.', const [
    CalcInput('z', 'Height', 12.4, unit: 'mm', min: 0, max: 2000),
    CalcInput('lh', 'Layer height', 0.2, unit: 'mm', min: 0.02, max: 2),
    CalcInput('first', 'First layer', 0.2, unit: 'mm', min: 0.02, max: 2),
  ], (v) {
    final n = layerHolding(v['z']!, v['lh']!, v['first']!);
    final starts = layerBottom(n, v['lh']!, v['first']!);
    final c = layerStartingAt(v['z']!, v['lh']!, v['first']!);
    return [
      CalcResult('Layer', '$n', main: true),
      CalcResult('That layer prints from', '${fx(starts, 2)} to ${fx(starts + (n == 1 ? v['first']! : v['lh']!), 2)} mm'),
      CalcResult('To change colour from this height', 'Pause before layer $c (starts at Z ${fx(layerBottom(c, v['lh']!, v['first']!), 2)})'),
    ];
  }, how: 'layer = ⌈(height − first) ÷ layer height⌉ + 1; a height on a layer line belongs to the layer below it.',
      tags: ['pause', 'colour change', 'm600']),
  Calc('z_magic', 'Good layer heights', 'Layers and walls', 'Layer heights that land on whole motor steps.', const [
    CalcInput('rd', 'Z rotation_distance', 8, unit: 'mm', min: 0.1, max: 100, help: 'T8 lead screw: 8, T8x2: 2'),
    CalcInput('full', 'Full steps per turn', 200, min: 1, max: 1000, integer: true),
    CalcInput('want', 'Layer height you want', 0.2, unit: 'mm', min: 0.01, max: 2),
  ], (v) {
    final step = v['rd']! / v['full']!;
    final k = math.max(1, (v['want']! / step).round());
    return [
      CalcResult('One full step', '${fx(step, 4)} mm'),
      CalcResult('Nearest good height', '${fx(k * step, 4)} mm', main: true, copy: fx(k * step, 4)),
      CalcResult('Neighbours', '${fx(math.max(1, k - 1) * step, 4)} · ${fx((k + 1) * step, 4)} mm'),
    ];
  }, how: 'Multiples of rotation_distance ÷ full steps keep every layer on a full step (most even layers).',
      tags: ['magic numbers', 'z']),
  Calc('walls', 'Wall thickness', 'Layers and walls', 'How many walls for a thickness.', const [
    CalcInput('want', 'Wall thickness wanted', 1.2, unit: 'mm', min: 0.1, max: 50),
    CalcInput('lw', 'Line width', 0.45, unit: 'mm', min: 0.1, max: 3),
  ], (v) {
    final n = math.max(1, (v['want']! / v['lw']!).ceil());
    return [
      CalcResult('Walls', '$n', main: true),
      CalcResult('Actual thickness', '${fx(n * v['lw']!, 2)} mm'),
      CalcResult('Exact fit width', '${fx(v['want']! / n, 3)} mm per line'),
    ];
  }, how: 'walls = ⌈thickness ÷ line width⌉.', tags: ['perimeters', 'shells']),
  Calc('shells', 'Top and bottom layers', 'Layers and walls', 'Solid layers for a skin thickness.', const [
    CalcInput('want', 'Skin thickness', 0.8, unit: 'mm', min: 0.05, max: 20),
    CalcInput('lh', 'Layer height', 0.2, unit: 'mm', min: 0.02, max: 2),
  ], (v) {
    final n = math.max(1, (v['want']! / v['lh']! - 1e-9).ceil());
    return [
      CalcResult('Layers', '$n', main: true),
      CalcResult('Actual thickness', '${fx(n * v['lh']!, 2)} mm'),
      if (n * v['lh']! < 0.6) const CalcResult.warn('Under 0.6 mm tops can show infill through them.'),
    ];
  }, how: 'layers = ⌈thickness ÷ layer height⌉.', tags: ['top shell', 'bottom shell']),
  Calc('nozzle_guide', 'Nozzle guide', 'Layers and walls', 'Line widths and layer heights that suit a nozzle.', const [
    CalcInput('nz', 'Nozzle', 0.4, unit: 'mm', min: 0.1, max: 2),
  ], (v) {
    final n = v['nz']!;
    return [
      CalcResult('Line width to start with', '${fx(n * 1.125, 2)} mm', main: true),
      CalcResult('Line width range', '${fx(n * 0.9, 2)}–${fx(n * 1.5, 2)} mm'),
      CalcResult('Layer height range', '${fx(n * 0.25, 2)}–${fx(n * 0.75, 2)} mm'),
      CalcResult('Thinnest wall', '${fx(n * 1.1, 2)} mm'),
    ];
  }, how: 'Rules of thumb: width 0.9–1.5× nozzle, layers 25–75% of it.', tags: ['line width']),
  Calc('vase', 'Vase mode wall', 'Layers and walls', 'Wall thickness of a spiral vase.', const [
    CalcInput('nz', 'Nozzle', 0.4, unit: 'mm', min: 0.1, max: 2),
    CalcInput('lw', 'Line width', 0.6, unit: 'mm', min: 0.1, max: 4),
  ], (v) => [
        CalcResult('Wall', '${fx(v['lw']!, 2)} mm', main: true),
        CalcResult('Widest that holds up', '${fx(v['nz']! * 2, 2)} mm'),
        if (v['lw']! > v['nz']! * 2) const CalcResult.warn('Wider than twice the nozzle: lines won\'t bond well.'),
      ], how: 'A vase is one line thick; up to about 2× the nozzle works with slower speed.', tags: ['spiral']),

  // ------------------------------------------------------------ Size and fit
  Calc('scale_to', 'Scale to a size', 'Size and fit', 'The scale % that makes one dimension a given size.', const [
    CalcInput('now', 'Size now', 37.5, unit: 'mm', min: 0.001, max: 100000),
    CalcInput('want', 'Size you want', 50, unit: 'mm', min: 0.001, max: 100000),
  ], (v) => [
        CalcResult('Scale', _pct(v['want']! / v['now']! * 100, 2), main: true, copy: fx(v['want']! / v['now']! * 100, 2)),
        CalcResult('Factor', fx(v['want']! / v['now']!, 4)),
      ], how: 'scale = wanted ÷ now × 100%.', tags: ['resize']),
  Calc('scale_fit', 'Largest scale that fits', 'Size and fit', 'Scale a part up as far as the bed allows.', const [
    CalcInput('x', 'Part X', 120, unit: 'mm', min: 0.01, max: 10000),
    CalcInput('y', 'Part Y', 80, unit: 'mm', min: 0.01, max: 10000),
    CalcInput('z', 'Part Z', 60, unit: 'mm', min: 0.01, max: 10000),
    CalcInput('bx', 'Bed X', 350, unit: 'mm', min: 1, max: 2000),
    CalcInput('by', 'Bed Y', 350, unit: 'mm', min: 1, max: 2000),
    CalcInput('bz', 'Bed Z', 350, unit: 'mm', min: 1, max: 2000),
  ], (v) {
    double s(double a, double b) => math.min(v['bx']! / a, v['by']! / b);
    final xy = math.max(s(v['x']!, v['y']!), s(v['y']!, v['x']!));
    final f = math.min(xy, v['bz']! / v['z']!);
    return [
      CalcResult('Up to', _pct(f * 100, 0), main: true),
      CalcResult('Size then', '${fx(v['x']! * f, 0)} × ${fx(v['y']! * f, 0)} × ${fx(v['z']! * f, 0)} mm'),
      CalcResult('Limited by', f == v['bz']! / v['z']! ? 'Height' : 'Bed size'),
    ];
  }, how: 'The smallest of bed ÷ part on each axis (trying the part turned 90° too).', tags: ['bed']),
  Calc('fits_diag', 'Fits on the diagonal?', 'Size and fit', 'Whether a long part fits turned on the bed.', const [
    CalcInput('l', 'Part length', 420, unit: 'mm', min: 0.1, max: 5000),
    CalcInput('w', 'Part width', 30, unit: 'mm', min: 0.1, max: 5000),
    CalcInput('bx', 'Bed X', 350, unit: 'mm', min: 1, max: 2000),
    CalcInput('by', 'Bed Y', 350, unit: 'mm', min: 1, max: 2000),
  ], (v) {
    final l = v['l']!, w = v['w']!, bx = v['bx']!, by = v['by']!;
    final straight = (l <= bx && w <= by) || (l <= by && w <= bx);
    // A l×w rectangle at angle t needs l·cos t + w·sin t ≤ bx and l·sin t + w·cos t ≤ by.
    var diag = false;
    var best = 0.0;
    for (var d = 0; d <= 90 * 4; d++) {
      final t = d / 4 * math.pi / 180;
      if (l * math.cos(t) + w * math.sin(t) <= bx && l * math.sin(t) + w * math.cos(t) <= by) {
        diag = true;
        best = d / 4;
        break;
      }
    }
    return [
      CalcResult('Answer', straight ? 'Fits straight' : diag ? 'Fits turned ${fx(best, 1)}°' : 'Too long', main: true),
      CalcResult('Bed diagonal', '${fx(math.sqrt(bx * bx + by * by), 0)} mm'),
      if (!straight && diag) const CalcResult.warn('Rotate it in the slicer by that angle; leave room for a brim.'),
    ];
  }, how: 'Tries every angle in ¼° steps until the rotated rectangle fits inside the bed.', tags: ['rotate', 'long']),
  Calc('fit', 'Fit clearance', 'Size and fit', 'Hole and pin sizes for parts that fit together.', const [
    CalcInput('nom', 'Nominal size', 8, unit: 'mm', min: 0.1, max: 1000),
    CalcInput('kind', 'Fit', 2, choices: ['Press (tight)', 'Snug', 'Sliding', 'Loose', 'Print in place']),
  ], (v) {
    const gap = [0.0, 0.1, 0.2, 0.3, 0.4];
    final g = gap[v['kind']!.round()];
    return [
      CalcResult('Hole', '${fx(v['nom']! + g, 2)} mm', main: true),
      CalcResult('Or pin', '${fx(v['nom']! - g, 2)} mm'),
      CalcResult('Gap (diameter)', '${fx(g, 2)} mm'),
      const CalcResult.warn('Printers differ: print a small test of the fit before the real part.'),
    ];
  }, how: 'Typical diametral gaps for FDM: press 0, snug 0.1, sliding 0.2, loose 0.3, print-in-place 0.4 mm.',
      tags: ['tolerance', 'clearance']),
  Calc('screw', 'Screw holes and nuts', 'Size and fit', 'Hole sizes for metric screws, nuts and inserts.', const [
    CalcInput('m', 'Screw', 2, choices: _metricNames),
  ], (v) {
    final i = v['m']!.round();
    final af = _nutAf[i];
    return [
      CalcResult('Clearance hole', '${fx(_clearance[i], 1)} mm', main: true),
      CalcResult('Screw into plastic', '${fx(_metric[i] * 0.85, 2)} mm'),
      CalcResult('Heat-set insert (typical)', '${fx(_insert[i], 1)} mm'),
      CalcResult('Head counterbore', '${fx(_headD[i] + 0.5, 1)} Ø × ${fx(_metric[i] + 0.2, 1)} mm deep'),
      CalcResult('Nut trap across flats', '${fx(af + 0.2, 1)} mm'),
      CalcResult('Nut trap across corners', '${fx((af + 0.2) / math.cos(math.pi / 6), 2)} mm'),
      CalcResult('Nut thickness', '${fx(_nutH[i], 1)} mm'),
      CalcResult('Hex key (socket head)', '${const ['1.5', '2', '2.5', '3', '4', '5', '6'][i]} mm'),
      const CalcResult.warn('Insert sizes vary by brand: check its data sheet.'),
    ];
  }, how: 'ISO 273 normal clearance, socket-head and hex-nut sizes, plus a little for printing.',
      tags: ['bolt', 'nut', 'insert', 'm3']),
  Calc('cantilever', 'Snap-fit strain', 'Size and fit', 'Will a snap-fit arm bend without breaking?', const [
    CalcInput('t', 'Arm thickness', 1.5, unit: 'mm', min: 0.1, max: 50),
    CalcInput('y', 'How far it bends', 1, unit: 'mm', min: 0.01, max: 50),
    CalcInput('l', 'Arm length', 15, unit: 'mm', min: 0.5, max: 500),
    CalcInput('limit', 'Allowed strain', 2.5, unit: '%', min: 0.1, max: 30, help: 'PLA ~2%, PETG ~4%, nylon ~6%'),
  ], (v) {
    final e = 1.5 * v['t']! * v['y']! / (v['l']! * v['l']!) * 100;
    final maxY = v['limit']! / 100 * v['l']! * v['l']! / (1.5 * v['t']!);
    return [
      CalcResult('Strain', _pct(e, 2), main: true),
      CalcResult('Max bend', '${fx(maxY, 2)} mm'),
      CalcResult('Verdict', e <= v['limit']! ? 'OK' : 'Too stiff: it will crack'),
      if (e > v['limit']!) const CalcResult.warn('Make the arm longer or thinner, or bend it less.'),
    ];
  }, how: 'Cantilever beam: strain = 1.5 × thickness × deflection ÷ length².', tags: ['clip', 'snap']),
  Calc('gear', 'Spur gear sizes', 'Size and fit', 'Pitch and outside diameters and centre distance.', const [
    CalcInput('mod', 'Module', 1, min: 0.1, max: 20),
    CalcInput('z1', 'Teeth (gear 1)', 20, min: 4, max: 1000, integer: true),
    CalcInput('z2', 'Teeth (gear 2)', 40, min: 4, max: 1000, integer: true),
  ], (v) {
    final m = v['mod']!;
    return [
      CalcResult('Pitch diameters', '${fx(m * v['z1']!, 2)} / ${fx(m * v['z2']!, 2)} mm'),
      CalcResult('Outside diameters', '${fx(m * (v['z1']! + 2), 2)} / ${fx(m * (v['z2']! + 2), 2)} mm'),
      CalcResult('Centre distance', '${fx(m * (v['z1']! + v['z2']!) / 2, 2)} mm', main: true),
      CalcResult('Ratio', '1 : ${fx(v['z2']! / v['z1']!, 3)}'),
      if (m < 0.8) const CalcResult.warn('Teeth under module 0.8 are hard to print with a 0.4 mm nozzle.'),
    ];
  }, how: 'pitch Ø = module × teeth; outside Ø = module × (teeth + 2); centre = module × (z1 + z2) ÷ 2.',
      tags: ['gears']),
  Calc('facets', 'Curve smoothness', 'Size and fit', 'How many facets a round part needs in the STL.', const [
    CalcInput('d', 'Diameter', 50, unit: 'mm', min: 0.1, max: 5000),
    CalcInput('n', 'Facets now', 64, min: 3, max: 100000, integer: true),
    CalcInput('tol', 'Allowed error', 0.01, unit: 'mm', min: 0.0001, max: 5),
  ], (v) {
    final r = v['d']! / 2;
    final err = r * (1 - math.cos(math.pi / v['n']!));
    final need = (math.pi / math.acos(math.max(-1, 1 - v['tol']! / r))).ceil();
    return [
      CalcResult('Error now', '${fx(err, 4)} mm', main: true),
      CalcResult('Facets for that error', '$need'),
      if (err > 0.05) const CalcResult.warn('Flat spots will show: export the model finer.'),
    ];
  }, how: 'Chord error = r × (1 − cos(π ÷ facets)).', tags: ['stl', 'resolution', 'polygon']),
  Calc('overhang', 'Overhang angle', 'Size and fit', 'Angle of a slope and whether it needs support.', const [
    CalcInput('rise', 'Height', 10, unit: 'mm', min: 0, max: 10000),
    CalcInput('run', 'Sticks out by', 10, unit: 'mm', min: 0, max: 10000),
  ], (v) {
    need(v['rise']! > 0 || v['run']! > 0, 'Enter a height or an overhang.');
    final fromVertical = math.atan2(v['run']!, v['rise']!) * 180 / math.pi;
    return [
      CalcResult('From vertical', '${fx(fromVertical, 1)}°', main: true),
      CalcResult('Support', fromVertical <= 45 ? 'Not needed' : fromVertical <= 60 ? 'Maybe (good cooling helps)' : 'Needed'),
    ];
  }, how: 'angle = atan(overhang ÷ height). Up to 45° prints fine; past 60° needs support.', tags: ['support']),
  Calc('tall_part', 'Tall, thin parts', 'Size and fit', 'Will it wobble or tip over while printing?', const [
    CalcInput('h', 'Height', 150, unit: 'mm', min: 0.1, max: 2000),
    CalcInput('base', 'Narrowest base side', 20, unit: 'mm', min: 0.1, max: 2000),
  ], (v) {
    final r = v['h']! / v['base']!;
    return [
      CalcResult('Height ÷ base', fx(r, 1), main: true),
      CalcResult('Advice', r < 3 ? 'Fine as it is' : r < 6 ? 'Add a brim' : 'Brim, slower outer walls, or print it lying down'),
    ];
  }, how: 'Over 3:1 starts to wobble; over 6:1 often tips or shakes loose.', tags: ['brim', 'stability']),
  Calc('solid_weight', 'Weight of a solid shape', 'Size and fit', 'Weight of a block or cylinder printed solid.', [
    const CalcInput('shape', 'Shape', 0, choices: ['Block', 'Cylinder', 'Sphere']),
    const CalcInput('a', 'Width or diameter', 40, unit: 'mm', min: 0.01, max: 5000),
    const CalcInput('b', 'Depth (block only)', 40, unit: 'mm', min: 0.01, max: 5000),
    const CalcInput('c', 'Height', 40, unit: 'mm', min: 0.01, max: 5000),
    _matInput(),
  ], (v) {
    final a = v['a']!, b = v['b']!, c = v['c']!;
    final mm3 = switch (v['shape']!.round()) {
      0 => a * b * c,
      1 => math.pi * a * a / 4 * c,
      _ => math.pi * a * a * a / 6,
    };
    final g = mm3 / 1000 * _mat(v).density;
    return [
      CalcResult('Solid', '${fx(g, 1)} g', main: true),
      CalcResult('Volume', '${fx(mm3 / 1000, 2)} cm³'),
      CalcResult('At ~20% infill (rough)', '${fx(g * 0.35, 0)} g'),
    ];
  }, how: 'Volume × density; a 20% infill print with walls is roughly a third of solid.', tags: ['grams', 'volume']),
  Calc('thermal_expansion', 'Bed growth when hot', 'Size and fit', 'How much a bed plate grows when it heats.', const [
    CalcInput('len', 'Plate length', 350, unit: 'mm', min: 1, max: 3000),
    CalcInput('dt', 'Heated by', 80, unit: '°C', min: 0, max: 300),
    CalcInput('kind', 'Plate', 0, choices: ['Aluminium', 'Spring steel', 'Glass']),
  ], (v) {
    const coef = [23e-6, 12e-6, 9e-6];
    final g = v['len']! * v['dt']! * coef[v['kind']!.round()];
    return [
      CalcResult('Grows by', '${fx(g, 3)} mm', main: true),
      if (g > 0.3) const CalcResult.warn('Let the bed soak 10 minutes before a mesh so it has finished growing.'),
    ];
  }, how: 'growth = length × temperature rise × expansion coefficient.', tags: ['heat soak', 'bed']),

  // ------------------------------------------------------------ Cost and time
  Calc('power_cost', 'Electricity for a print', 'Cost and time', 'Energy and cost of a print.', const [
    CalcInput('w', 'Average power', 350, unit: 'W', min: 1, max: 10000),
    CalcInput('h', 'Print time', 5, unit: 'h', min: 0, max: 10000),
    CalcInput('price', 'Price per kWh', 0.3, min: 0, max: 10),
  ], (v) {
    final kwh = v['w']! * v['h']! / 1000;
    return [
      CalcResult('Energy', '${fx(kwh, 2)} kWh'),
      CalcResult('Cost', fx(kwh * v['price']!, 2), main: true),
      CalcResult('Per hour', fx(v['w']! / 1000 * v['price']!, 3)),
    ];
  }, how: 'kWh = watts × hours ÷ 1000.', tags: ['energy', 'kwh']),
  Calc('finish_at', 'When will it finish?', 'Cost and time', 'Finish time for a print you start now.', const [
    CalcInput('h', 'Print time', 6.5, unit: 'h', min: 0, max: 1000),
    CalcInput('ratio', 'Your printer vs the slicer', 1.0, min: 0.3, max: 3,
        help: '1.1 = prints take 10% longer than estimated (see Stats).'),
  ], (v) {
    final h = v['h']! * v['ratio']!;
    final end = calcNow().add(Duration(minutes: (h * 60).round()));
    return [
      CalcResult('Done', _clock(end), main: true),
      CalcResult('Takes', _hm(h)),
      if (end.hour >= 23 || end.hour < 7) const CalcResult.warn('Finishes overnight: make sure someone can take it off.'),
    ];
  }, how: 'now + print time × your printer\'s ratio.', tags: ['eta', 'clock']),
  Calc('start_by', 'Start by, to finish at', 'Cost and time', 'When to start so a print is done by a time.', const [
    CalcInput('hour', 'Done by (hour)', 8, min: 0, max: 23.99, help: '8.5 = 08:30'),
    CalcInput('h', 'Print time', 9, unit: 'h', min: 0.01, max: 1000),
  ], (v) {
    final now = calcNow();
    var done = DateTime(now.year, now.month, now.day, v['hour']!.floor(), ((v['hour']! % 1) * 60).round());
    if (!done.isAfter(now)) done = done.add(const Duration(days: 1));
    final start = done.subtract(Duration(minutes: (v['h']! * 60).round()));
    return [
      CalcResult('Start', start.isBefore(now) ? 'Now (too late to finish on time)' : _clock(start), main: true),
      CalcResult('Finishes', _clock(done)),
    ];
  }, how: 'start = deadline − print time (tomorrow if the time has passed today).', tags: ['schedule']),
  Calc('batch', 'Batch time', 'Cost and time', 'How long a run of parts takes plate by plate.', const [
    CalcInput('need', 'Parts needed', 100, min: 1, max: 100000, integer: true),
    CalcInput('per', 'Parts per plate', 12, min: 1, max: 10000, integer: true),
    CalcInput('h', 'Time per plate', 4, unit: 'h', min: 0.01, max: 1000),
    CalcInput('swap', 'Plate change', 10, unit: 'min', min: 0, max: 600),
    CalcInput('printers', 'Printers', 1, min: 1, max: 100, integer: true),
  ], (v) {
    final plates = (v['need']! / v['per']!).ceil();
    final perPrinter = (plates / v['printers']!).ceil();
    final h = perPrinter * v['h']! + (perPrinter - 1) * v['swap']! / 60;
    return [
      CalcResult('Plates', '$plates'),
      CalcResult('Total time', _hm(h), main: true),
      CalcResult('Days at 24 h', fx(h / 24, 1)),
      CalcResult('Spare parts', '${plates * v['per']!.round() - v['need']!.round()}'),
    ];
  }, how: 'plates = ⌈parts ÷ per plate⌉, shared between printers, plus plate changes.', tags: ['production']),
  // One margin calculator (was also "Price for a margin").
  Calc('margin', 'Profit margin', 'Cost and time', 'Margin from a price, or the price for a margin.', const [
    CalcInput('cost', 'Cost', 6, min: 0, max: 1000000),
    CalcInput('n', 'Value', 15, min: 0.01, max: 1000000),
    CalcInput('u', 'The value is', 0, choices: ['the price you charge', 'the margin you want (%)']),
  ], (v) {
    final cost = v['cost']!;
    final wantMargin = v['u']!.round() == 1;
    need(!wantMargin || v['n']! < 100, 'A margin has to be under 100%.');
    final price = wantMargin ? cost / (1 - v['n']! / 100) : v['n']!;
    return [
      if (wantMargin) CalcResult('Price', fx(price, 2), main: true),
      CalcResult('Profit', fx(price - cost, 2), main: !wantMargin),
      if (!wantMargin) CalcResult('Margin', _pct((price - cost) / price * 100)),
      if (cost > 0) CalcResult('Markup', _pct((price - cost) / cost * 100)),
      if (price < cost) const CalcResult.warn('Selling below cost.'),
    ];
  }, how: 'margin = profit ÷ price; markup = profit ÷ cost; price = cost ÷ (1 − margin).', tags: ['sell', 'price']),
  Calc('machine_rate', 'Machine cost per hour', 'Cost and time', 'What each print hour costs in wear.', const [
    CalcInput('price', 'Printer price', 1200, min: 0, max: 1000000),
    CalcInput('life', 'Expected life', 5000, unit: 'h', min: 1, max: 1000000),
    CalcInput('parts', 'Parts and repairs per year', 100, min: 0, max: 100000),
    CalcInput('hours', 'Print hours per year', 1500, unit: 'h', min: 1, max: 8760),
  ], (v) {
    final r = v['price']! / v['life']! + v['parts']! / v['hours']!;
    return [
      CalcResult('Per print hour', fx(r, 3), main: true),
      CalcResult('Wear of a 5 h print', fx(r * 5, 2)),
    ];
  }, how: 'price ÷ life hours + yearly parts ÷ yearly hours. Use it as "Machine wear" in Quote.',
      tags: ['depreciation', 'wear']),
  Calc('payback', 'Payback time', 'Cost and time', 'How long until the printer pays for itself.', const [
    CalcInput('price', 'Printer price', 1200, min: 0, max: 1000000),
    CalcInput('save', 'Saved or earned per print', 8, min: 0.01, max: 100000),
    CalcInput('n', 'Prints per month', 20, min: 0.1, max: 10000),
  ], (v) {
    final months = v['price']! / (v['save']! * v['n']!);
    return [
      CalcResult('Pays back in', months < 1 ? 'under a month' : '${fx(months, 1)} months', main: true),
      CalcResult('Prints needed', '${(v['price']! / v['save']!).ceil()}'),
    ];
  }, how: 'months = price ÷ (per print × prints per month).', tags: ['roi']),
  Calc('estimate_fix', 'Real print time', 'Cost and time', 'Correct the slicer\'s estimate with your history.', const [
    CalcInput('h', 'Slicer says', 4, unit: 'h', min: 0.01, max: 1000),
    CalcInput('ratio', 'Real ÷ estimate', 1.1, min: 0.3, max: 3, help: 'Workshop → Stats shows yours.'),
  ], (v) => [
        CalcResult('Expect', _hm(v['h']! * v['ratio']!), main: true),
        CalcResult('Difference', '${_signed((v['ratio']! - 1) * v['h']! * 60, 0)} min'),
      ], how: 'real = estimate × your printer\'s ratio.', tags: ['estimate']),

  // --------------------------------------------------------------- Electrics
  Calc('ohm', 'Ohm\'s law', 'Electrics', 'Current and power from voltage and resistance.', const [
    CalcInput('v', 'Voltage', 24, unit: 'V', min: 0, max: 1000),
    CalcInput('r', 'Resistance', 14.4, unit: 'Ω', min: 0.001, max: 1e7),
  ], (v) {
    final i = v['v']! / v['r']!;
    return [
      CalcResult('Current', '${fx(i, 3)} A', main: true),
      CalcResult('Power', '${fx(i * v['v']!, 1)} W'),
    ];
  }, how: 'I = V ÷ R, P = V × I.', tags: ['current', 'resistance']),
  Calc('heater_swap', 'Heater on another voltage', 'Electrics', 'What a heater does on a different supply.', const [
    CalcInput('w', 'Rated power', 40, unit: 'W', min: 0.1, max: 5000),
    CalcInput('rated', 'Rated voltage', 24, unit: 'V', min: 1, max: 400),
    CalcInput('use', 'Your supply', 12, unit: 'V', min: 1, max: 400),
  ], (v) {
    final p = v['w']! * math.pow(v['use']! / v['rated']!, 2);
    final r = v['rated']! * v['rated']! / v['w']!;
    return [
      CalcResult('Power there', '${fx(p.toDouble(), 1)} W', main: true),
      CalcResult('Resistance', '${fx(r, 2)} Ω'),
      CalcResult('Current', '${fx(v['use']! / r, 2)} A'),
      if (p > v['w']! * 1.2) const CalcResult.warn('Much more than rated: the heater or wiring can burn. Don\'t.'),
      if (p < v['w']! * 0.6) const CalcResult.warn('Much weaker: it will heat slowly or not reach temperature.'),
    ];
  }, how: 'Same resistance, so power scales with the voltage squared.', tags: ['cartridge', '12v', '24v']),
  Calc('psu', 'Power supply size', 'Electrics', 'Watts a printer\'s supply should give.', const [
    CalcInput('bed', 'Bed heater (DC)', 300, unit: 'W', min: 0, max: 5000, help: '0 for a mains bed'),
    CalcInput('hot', 'Hotend heater', 60, unit: 'W', min: 0, max: 1000),
    CalcInput('motors', 'Stepper motors', 5, min: 0, max: 20, integer: true),
    CalcInput('extra', 'Board, fans, lights', 30, unit: 'W', min: 0, max: 1000),
  ], (v) {
    final w = v['bed']! + v['hot']! + v['motors']! * 10 + v['extra']!;
    return [
      CalcResult('Peak load', '${fx(w, 0)} W'),
      CalcResult('Supply at least', '${(w * 1.25 / 50).ceil() * 50} W', main: true),
      CalcResult('At 24 V', '${fx(w / 24, 1)} A'),
    ];
  }, how: 'Sum the heaters, ~10 W per motor and the rest, plus 25% headroom.', tags: ['psu']),
  Calc('voltage_drop', 'Wire voltage drop', 'Electrics', 'Voltage lost along a wire.', const [
    CalcInput('a', 'Current', 5, unit: 'A', min: 0, max: 100),
    CalcInput('len', 'Wire length (one way)', 1.5, unit: 'm', min: 0, max: 100),
    CalcInput('awg', 'Wire size', 3, choices: _awg),
    CalcInput('v', 'Supply', 24, unit: 'V', min: 1, max: 400),
  ], (v) {
    final i = v['awg']!.round();
    final drop = v['a']! * v['len']! * 2 * _awgOhmPerM[i];
    return [
      CalcResult('Drop', '${fx(drop, 2)} V', main: true),
      CalcResult('Share of supply', _pct(drop / v['v']! * 100)),
      CalcResult('Heat in the wire', '${fx(drop * v['a']!, 1)} W'),
      if (drop / v['v']! > 0.03) const CalcResult.warn('Over 3%: use a thicker wire.'),
      if (v['a']! > _awgAmps[i]) CalcResult.warn('${_awg[i]} is thin for ${fx(v['a']!, 1)} A.'),
    ];
  }, how: 'drop = current × 2 × length × copper resistance per metre.', tags: ['awg', 'cable']),
  Calc('wire_size', 'Wire size for a current', 'Electrics', 'The thinnest wire for a current (short runs).', const [
    CalcInput('a', 'Current', 5, unit: 'A', min: 0.01, max: 100),
  ], (v) {
    final i = _awgAmps.indexWhere((max) => max >= v['a']!);
    need(i >= 0, 'Over 23 A: ask an electrician, that is beyond printer wiring.');
    return [
      CalcResult('At least', _awg[i], main: true),
      CalcResult('Metric', '${_awgMm2[i]} mm²'),
      const CalcResult.warn('A rough guide for short, open runs inside a printer.'),
    ];
  }, how: 'Smallest gauge whose rough chassis rating covers the current.', tags: ['awg', 'cable']),
  Calc('tmc_current', 'Stepper run_current', 'Electrics', 'A starting run_current for a motor.', const [
    CalcInput('rated', 'Motor rated current', 2.0, unit: 'A', min: 0.1, max: 10),
  ], (v) => [
        CalcResult('run_current', fx(v['rated']! * 0.7, 2), main: true, copy: 'run_current: ${fx(v['rated']! * 0.7, 2)}'),
        CalcResult('Upper limit', fx(v['rated']! * 0.85, 2)),
        const CalcResult.warn('Motors over ~70 °C are too hot to hold: lower it.'),
      ], how: 'About 70% of the rated (RMS) current; up to 85% if it skips and stays cool.', tags: ['tmc', 'driver']),
  Calc('leds', 'LED strip power', 'Electrics', 'Current for addressable LEDs.', const [
    CalcInput('n', 'LEDs', 30, min: 1, max: 10000, integer: true),
    CalcInput('ma', 'Per LED at full white', 60, unit: 'mA', min: 1, max: 200),
    CalcInput('v', 'Strip voltage', 5, unit: 'V', min: 1, max: 48),
  ], (v) {
    final a = v['n']! * v['ma']! / 1000;
    return [
      CalcResult('Current', '${fx(a, 2)} A', main: true),
      CalcResult('Power', '${fx(a * v['v']!, 1)} W'),
      if (a > 2) const CalcResult.warn('Over 2 A: power the strip from the supply, not the board.'),
    ];
  }, how: 'current = LEDs × mA each.', tags: ['neopixel', 'ws2812']),
  Calc('ups', 'UPS runtime', 'Electrics', 'How long a UPS keeps the printer going.', const [
    CalcInput('wh', 'Battery', 300, unit: 'Wh', min: 1, max: 100000),
    CalcInput('w', 'Load', 150, unit: 'W', min: 1, max: 10000),
    CalcInput('eff', 'Efficiency', 85, unit: '%', min: 10, max: 100),
  ], (v) {
    final min = v['wh']! * v['eff']! / 100 / v['w']! * 60;
    return [
      CalcResult('Runtime', '${fx(min, 0)} min', main: true),
      if (min < 10) const CalcResult.warn('Under 10 minutes: enough to pause and park, not to finish.'),
    ];
  }, how: 'minutes = Wh × efficiency ÷ load × 60.', tags: ['power cut', 'battery']),

  // ------------------------------------------------------- Klipper config
  // One Marlin/Klipper converter (was also "Steps per mm from rotation_distance").
  Calc('rd_from_steps', 'rotation_distance and steps/mm', 'Klipper config',
      'Marlin steps/mm to Klipper rotation_distance, or back.', const [
    CalcInput('n', 'Value', 80, min: 0.01, max: 100000),
    CalcInput('u', 'From', 0, choices: ['steps/mm (Marlin)', 'rotation_distance (Klipper)']),
    CalcInput('full', 'Full steps per turn', 200, min: 1, max: 1000, integer: true),
    CalcInput('micro', 'Microsteps', 16, min: 1, max: 256, integer: true),
  ], (v) {
    // The same formula both ways: one = full steps × microsteps ÷ the other.
    final other = v['full']! * v['micro']! / v['n']!;
    return v['u']!.round() == 0
        ? [CalcResult('rotation_distance', fx(other, 4), main: true, copy: 'rotation_distance: ${fx(other, 4)}')]
        : [CalcResult('Steps per mm', fx(other, 3), main: true)];
  }, how: 'rotation_distance = full steps × microsteps ÷ steps per mm (and the other way round).',
      tags: ['marlin', 'migrate']),
  Calc('rd_belt', 'rotation_distance for a belt', 'Klipper config', 'Belt-driven X/Y axes.', const [
    CalcInput('pitch', 'Belt pitch', 2, unit: 'mm', min: 0.5, max: 20, help: 'GT2: 2 mm'),
    CalcInput('teeth', 'Pulley teeth', 20, min: 5, max: 200, integer: true),
  ], (v) => [
        CalcResult('rotation_distance', fx(v['pitch']! * v['teeth']!, 3), main: true,
            copy: 'rotation_distance: ${fx(v['pitch']! * v['teeth']!, 3)}'),
      ], how: 'rotation_distance = belt pitch × pulley teeth.', tags: ['gt2', 'pulley']),
  Calc('rd_screw', 'rotation_distance for a lead screw', 'Klipper config', 'Lead-screw Z axes.', const [
    CalcInput('pitch', 'Thread pitch', 2, unit: 'mm', min: 0.1, max: 20),
    CalcInput('starts', 'Thread starts', 4, min: 1, max: 8, integer: true, help: 'T8x8 has 4 starts × 2 mm'),
  ], (v) => [
        CalcResult('rotation_distance', fx(v['pitch']! * v['starts']!, 3), main: true,
            copy: 'rotation_distance: ${fx(v['pitch']! * v['starts']!, 3)}'),
      ], how: 'rotation_distance = pitch × starts (the screw\'s lead).', tags: ['z', 'lead']),
  Calc('gear_ratio', 'Extruder gear ratio', 'Klipper config', 'gear_ratio and the full-step resolution.', const [
    CalcInput('big', 'Big gear teeth', 50, min: 1, max: 1000, integer: true),
    CalcInput('small', 'Motor gear teeth', 10, min: 1, max: 1000, integer: true),
    CalcInput('rd', 'Drive gear rotation_distance', 22.6789, unit: 'mm', min: 0.1, max: 200),
  ], (v) => [
        CalcResult('gear_ratio', '${fx(v['big']!, 0)}:${fx(v['small']!, 0)}', main: true,
            copy: 'gear_ratio: ${fx(v['big']!, 0)}:${fx(v['small']!, 0)}'),
        CalcResult('Filament per motor turn', '${fx(v['rd']! * v['small']! / v['big']!, 4)} mm'),
      ], how: 'Klipper takes gear_ratio as driven:driving teeth; one motor turn moves rotation_distance × small ÷ big.',
      tags: ['bmg', 'reduction']),
  Calc('microstep', 'Movement resolution', 'Klipper config', 'Distance per full step and microstep.', const [
    CalcInput('rd', 'rotation_distance', 40, unit: 'mm', min: 0.01, max: 200),
    CalcInput('full', 'Full steps per turn', 200, min: 1, max: 1000, integer: true),
    CalcInput('micro', 'Microsteps', 16, min: 1, max: 256, integer: true),
  ], (v) {
    final full = v['rd']! / v['full']!;
    return [
      CalcResult('Full step', '${fx(full * 1000, 2)} µm', main: true),
      CalcResult('Microstep', '${fx(full / v['micro']! * 1000, 3)} µm'),
    ];
  }, how: 'full step = rotation_distance ÷ steps per turn; microstep = that ÷ microsteps.', tags: ['resolution']),
  Calc('mesh_area', 'Bed mesh area', 'Klipper config', 'mesh_min and mesh_max the probe can reach.', const [
    CalcInput('bx', 'Bed X', 350, unit: 'mm', min: 10, max: 2000),
    CalcInput('by', 'Bed Y', 350, unit: 'mm', min: 10, max: 2000),
    CalcInput('ox', 'Probe X offset', -20, unit: 'mm', min: -200, max: 200),
    CalcInput('oy', 'Probe Y offset', 10, unit: 'mm', min: -200, max: 200),
    CalcInput('margin', 'Margin', 10, unit: 'mm', min: 0, max: 200),
  ], (v) {
    final x0 = math.max(0.0, v['ox']!) + v['margin']!, x1 = math.min(v['bx']!, v['bx']! + v['ox']!) - v['margin']!;
    final y0 = math.max(0.0, v['oy']!) + v['margin']!, y1 = math.min(v['by']!, v['by']! + v['oy']!) - v['margin']!;
    need(x1 > x0 && y1 > y0, 'The margin and offsets leave no room to probe.');
    return [
      CalcResult('mesh_min', '${fx(x0, 0)}, ${fx(y0, 0)}', main: true, copy: 'mesh_min: ${fx(x0, 0)}, ${fx(y0, 0)}'),
      CalcResult('mesh_max', '${fx(x1, 0)}, ${fx(y1, 0)}', copy: 'mesh_max: ${fx(x1, 0)}, ${fx(y1, 0)}'),
      CalcResult('Probed area', '${fx(x1 - x0, 0)} × ${fx(y1 - y0, 0)} mm'),
    ];
  }, how: 'Klipper\'s mesh coordinates are where the probe goes, so they shift by its offset.',
      tags: ['bed_mesh', 'probe']),
  Calc('mesh_points', 'Bed mesh points', 'Klipper config', 'probe_count for a spacing.', const [
    CalcInput('w', 'Mesh width', 330, unit: 'mm', min: 1, max: 2000),
    CalcInput('d', 'Mesh depth', 330, unit: 'mm', min: 1, max: 2000),
    CalcInput('gap', 'Spacing', 40, unit: 'mm', min: 1, max: 1000),
    CalcInput('sec', 'Seconds per point', 3, unit: 's', min: 0.1, max: 60),
  ], (v) {
    final nx = math.max(3, (v['w']! / v['gap']!).round() + 1), ny = math.max(3, (v['d']! / v['gap']!).round() + 1);
    return [
      CalcResult('probe_count', '$nx, $ny', main: true, copy: 'probe_count: $nx, $ny'),
      CalcResult('Points', '${nx * ny}'),
      CalcResult('Takes about', _hm(nx * ny * v['sec']! / 3600)),
      if (nx > 6 || ny > 6) const CalcResult.warn('Over 6 per side: Klipper needs algorithm: bicubic.'),
    ];
  }, how: 'points per side = width ÷ spacing + 1 (at least 3).', tags: ['bed_mesh']),

  // ---------------------------------------------------------------- Mechanics
  Calc('belt_len', 'Closed belt length', 'Mechanics', 'Belt for two equal pulleys.', const [
    CalcInput('c', 'Centre distance', 150, unit: 'mm', min: 1, max: 5000),
    CalcInput('teeth', 'Pulley teeth', 20, min: 5, max: 200, integer: true),
    CalcInput('pitch', 'Belt pitch', 2, unit: 'mm', min: 0.5, max: 20),
  ], (v) {
    final l = 2 * v['c']! + v['pitch']! * v['teeth']!;
    final t = (l / v['pitch']!).ceil();
    return [
      CalcResult('Belt length', '${fx(l, 1)} mm'),
      CalcResult('Buy a belt of', '$t teeth (${fx(t * v['pitch']!, 0)} mm)', main: true),
    ];
  }, how: 'length = 2 × centre distance + pitch × teeth (half of each pulley is wrapped).', tags: ['gt2', 'loop']),
  Calc('nozzle_life', 'Nozzle wear', 'Mechanics', 'How worn a brass nozzle is from what you printed.', const [
    CalcInput('plain', 'Hours of PLA / PETG', 300, unit: 'h', min: 0, max: 100000),
    CalcInput('eng', 'Hours of PA / PC', 0, unit: 'h', min: 0, max: 100000),
    CalcInput('fill', 'Hours of CF / GF / glow', 20, unit: 'h', min: 0, max: 100000),
    CalcInput('life', 'Brass nozzle life', 500, unit: 'h', min: 10, max: 100000),
  ], (v) {
    final used = v['plain']! + v['eng']! * 1.5 + v['fill']! * 3;
    return [
      CalcResult('Wear hours', fx(used, 0)),
      CalcResult('Used up', _pct(used / v['life']! * 100, 0), main: true),
      if (v['fill']! > 0) const CalcResult.warn('Filled filaments wear brass fast: a hardened nozzle lasts far longer.'),
      if (used >= v['life']!) const CalcResult.warn('Time for a new nozzle.'),
    ];
  }, how: 'Same weighting the Maintenance tab uses: PA/PC ×1.5, filled ×3.', tags: ['brass', 'maintenance']),
  Calc('resin_mix', 'Two-part mix', 'Mechanics', 'Split epoxy or resin by a mixing ratio.', const [
    CalcInput('total', 'Total needed', 50, unit: 'g', min: 0.1, max: 100000),
    CalcInput('a', 'Part A ratio', 2, min: 0.01, max: 1000),
    CalcInput('b', 'Part B ratio', 1, min: 0.01, max: 1000),
  ], (v) {
    final a = v['total']! * v['a']! / (v['a']! + v['b']!);
    return [
      CalcResult('Part A', '${fx(a, 1)} g', main: true),
      CalcResult('Part B', '${fx(v['total']! - a, 1)} g'),
    ];
  }, how: 'Split the total in the ratio A : B (by weight if the label gives weight).', tags: ['epoxy', 'post-processing']),

  // -------------------------------------------------------------------- Units
  Calc('fraction', 'Inch fractions', 'Units', 'Decimal inches to the nearest 1/64".', const [
    CalcInput('n', 'Inches', 0.3125, min: -1e5, max: 1e5),
  ], (v) => [
        CalcResult('Fraction', '${inchFraction(v['n']!)}"', main: true),
        CalcResult('In mm', '${fx(v['n']! * 25.4, 3)} mm'),
      ], how: 'Rounded to the nearest 1/64 and reduced.', tags: ['imperial']),
  Calc('temp_units', 'Temperature', 'Units', '°C and °F both ways.', const [
    CalcInput('n', 'Value', 215, min: -273, max: 5000),
  ], (v) => [
        CalcResult('°C → °F', '${fx(v['n']! * 9 / 5 + 32, 1)} °F', main: true),
        CalcResult('°F → °C', '${fx((v['n']! - 32) * 5 / 9, 1)} °C'),
      ], how: '°F = °C × 9/5 + 32.', tags: ['fahrenheit']),
  // One speed converter (was also "Feedrate to speed").
  Calc('feedrate', 'Speed and feedrate', 'Units', 'mm/s and the F value in G-code, either way.', const [
    CalcInput('n', 'Value', 150, min: 0, max: 1e7),
    CalcInput('u', 'From', 0, choices: ['mm/s', 'F value (mm/min)']),
  ], (v) {
    final mms = v['u']!.round() == 1 ? v['n']! / 60 : v['n']!;
    return [
      if (v['u']!.round() == 1)
        CalcResult('Speed', '${fx(mms, 1)} mm/s', main: true)
      else
        CalcResult('F value', 'F${fx(mms * 60, 0)}', main: true),
      CalcResult('mm/min', fx(mms * 60, 0)),
      CalcResult('Inches/min', fx(mms * 60 / 25.4, 1)),
    ];
  }, how: 'G-code feedrates are mm per minute: F = mm/s × 60, mm/s = F ÷ 60.', tags: ['f', 'mm/min']),
  Calc('weight_units', 'Weight', 'Units', 'Grams, ounces and pounds.', const [
    CalcInput('g', 'Grams', 1000, min: 0, max: 1e7),
  ], (v) => [
        CalcResult('Ounces', '${fx(v['g']! / 28.3495, 2)} oz', main: true),
        CalcResult('Pounds', '${fx(v['g']! / 453.592, 3)} lb'),
        CalcResult('Kilograms', '${fx(v['g']! / 1000, 3)} kg'),
      ], how: '1 oz = 28.35 g, 1 lb = 453.6 g.', tags: ['oz', 'lb']),
  Calc('volume_units', 'Volume', 'Units', 'cm³, ml, cubic inches and litres.', const [
    CalcInput('cm3', 'cm³ (= ml)', 100, min: 0, max: 1e9),
  ], (v) => [
        CalcResult('Cubic inches', '${fx(v['cm3']! / 16.3871, 2)} in³', main: true),
        CalcResult('Litres', '${fx(v['cm3']! / 1000, 3)} l'),
        CalcResult('mm³', fx(v['cm3']! * 1000, 0)),
      ], how: '1 in³ = 16.387 cm³.', tags: ['ml']),
  Calc('accel_units', 'Acceleration', 'Units', 'mm/s² and g.', const [
    CalcInput('a', 'Acceleration', 10000, unit: 'mm/s²', min: 0, max: 1e6),
  ], (v) => [CalcResult('In g', '${fx(v['a']! / 9806.65, 2)} g', main: true)],
      how: '1 g = 9806.65 mm/s².', tags: ['gravity']),

  // ------------------------------------------------------------ batch 2
  Calc('start_settings', 'Starting settings for a material', 'Filament',
      'Nozzle, bed, fan and chamber to start a new spool with.', [_matInput()], (v) {
    final m = _mat(v);
    return [
      CalcResult('Nozzle', '${m.nozzleMid} °C', main: true, copy: '${m.nozzleMid}'),
      CalcResult('Bed', '${m.bedMid} °C', copy: '${m.bedMid}'),
      CalcResult('Part fan', '${m.fan.$1}–${m.fan.$2}%'),
      CalcResult('Chamber', m.chamber == 0 ? 'Not needed' : '${m.chamber} °C'),
      CalcResult('All of it', materialSummary(m)),
      if (m.abrasive) const CalcResult.warn('Abrasive: hardened nozzle only.'),
    ];
  }, how: 'The middle of the typical range from the Materials list, rounded to 5 °C. Tune with a temperature tower.',
      tags: ['temperature', 'new spool']),
  Calc('dry_plan', 'Drying plan', 'Filament', 'How hot and how long to dry a spool.', [
    _matInput(),
    const CalcInput('n', 'Spools at once', 1, min: 1, max: 10, integer: true),
  ], (v) {
    final m = _mat(v);
    final h = m.dryH + (v['n']! - 1) * 1;
    return [
      CalcResult('Dry at', '${m.dryC} °C', main: true),
      CalcResult('For', '${fmtNum(h)} h'),
      CalcResult('Done', _clock(calcNow().add(Duration(hours: h.round())))),
      if (m.dryC > 60) const CalcResult.warn('Above 60 °C: cardboard spools can warp; plastic spools can soften.'),
    ];
  }, how: 'Typical maker drying settings; add about an hour for each extra spool in the same dryer.',
      tags: ['dry', 'moisture']),
  Calc('cold_pull', 'Cold pull temperatures', 'Filament', 'Temperatures for clearing a clog with a cold pull.', const [
    CalcInput('kind', 'Filament in the nozzle', 0, choices: ['PLA', 'PETG', 'ABS / ASA', 'Nylon / PC']),
  ], (v) {
    const heat = [210, 240, 250, 260], pull = [90, 120, 140, 150];
    final i = v['kind']!.round();
    return [
      CalcResult('Heat to', '${heat[i]} °C'),
      CalcResult('Let it cool to', '${pull[i]} °C, then pull', main: true),
      const CalcResult.warn('Pull firmly and steadily; repeat until the tip comes out clean.'),
    ];
  }, how: 'Melt it, let it cool until it is soft but solid, then pull the filament out with the dirt.',
      tags: ['clog', 'atomic pull']),
  Calc('spool_runtime', 'Print hours left on a spool', 'Filament', 'How long the spool lasts at a flow.', [
    const CalcInput('g', 'Filament left', 600, unit: 'g', min: 0, max: 20000),
    const CalcInput('flow', 'Average flow', 8, unit: 'mm³/s', min: 0.1, max: 100),
    _matInput(),
  ], (v) {
    final h = v['g']! / _mat(v).density * 1000 / v['flow']! / 3600;
    return [CalcResult('Lasts about', _hm(h), main: true), CalcResult('Hours', fx(h, 1))];
  }, how: 'volume = grams ÷ density; hours = volume ÷ flow.', tags: ['run out']),
  Calc('stock_weeks', 'How long your stock lasts', 'Filament', 'Weeks of filament on the shelf at your pace.', const [
    CalcInput('kg', 'Filament on hand', 5, unit: 'kg', min: 0, max: 1000),
    CalcInput('use', 'Used per week', 600, unit: 'g', min: 1, max: 100000),
  ], (v) {
    final w = v['kg']! * 1000 / v['use']!;
    return [
      CalcResult('Lasts', '${fx(w, 1)} weeks', main: true),
      CalcResult('Order by', _clock(calcNow().add(Duration(days: math.max(0, (w - 2) * 7).round()))).split(' ').first),
      if (w < 2) const CalcResult.warn('Under two weeks left: order now.'),
    ];
  }, how: 'weeks = stock ÷ weekly use; order two weeks before it runs out.', tags: ['inventory', 'order']),
  Calc('spool_compare', 'Which spool is cheaper?', 'Filament', 'Compare two spools by price per kg.', const [
    CalcInput('p1', 'Spool A price', 20, min: 0, max: 10000),
    CalcInput('k1', 'Spool A weight', 1, unit: 'kg', min: 0.05, max: 50),
    CalcInput('p2', 'Spool B price', 45, min: 0, max: 10000),
    CalcInput('k2', 'Spool B weight', 3, unit: 'kg', min: 0.05, max: 50),
  ], (v) {
    final a = v['p1']! / v['k1']!, b = v['p2']! / v['k2']!;
    final cheaper = a <= b ? 'A' : 'B';
    return [
      CalcResult('Cheaper', 'Spool $cheaper', main: true),
      CalcResult('A per kg', fx(a, 2)),
      CalcResult('B per kg', fx(b, 2)),
      CalcResult('Saving', _pct((a - b).abs() / math.max(a, b) * 100)),
    ];
  }, how: 'Compare price ÷ weight.', tags: ['bulk', 'price']),
  Calc('failure_cost', 'Cost of failed prints', 'Cost and time', 'What failures cost you each month.', const [
    CalcInput('n', 'Prints per month', 40, min: 0, max: 10000),
    CalcInput('fail', 'Failure rate', 10, unit: '%', min: 0, max: 100, help: 'Workshop → Stats shows yours.'),
    CalcInput('g', 'Grams wasted per failure', 40, unit: 'g', min: 0, max: 10000),
    CalcInput('h', 'Hours lost per failure', 2, unit: 'h', min: 0, max: 1000),
    CalcInput('price', 'Filament per kg', 20, min: 0, max: 1000),
    CalcInput('kwh', 'Price per kWh', 0.3, min: 0, max: 10),
    CalcInput('w', 'Printer power', 350, unit: 'W', min: 0, max: 10000),
  ], (v) {
    final f = v['n']! * v['fail']! / 100;
    final money = f * (v['g']! / 1000 * v['price']! + v['h']! * v['w']! / 1000 * v['kwh']!);
    return [
      CalcResult('Per month', fx(money, 2), main: true),
      CalcResult('Per year', fx(money * 12, 2)),
      CalcResult('Failed prints', '${fx(f, 1)} a month'),
      CalcResult('Print hours lost', '${fx(f * v['h']!, 1)} h a month'),
    ];
  }, how: 'failures × (filament + electricity per failure).', tags: ['waste']),
  Calc('hourly_cost', 'Running cost per hour', 'Cost and time', 'Filament, power and wear for each print hour.', [
    const CalcInput('flow', 'Average flow', 8, unit: 'mm³/s', min: 0, max: 100),
    const CalcInput('price', 'Filament per kg', 20, min: 0, max: 1000),
    const CalcInput('w', 'Printer power', 350, unit: 'W', min: 0, max: 10000),
    const CalcInput('kwh', 'Price per kWh', 0.3, min: 0, max: 10),
    const CalcInput('wear', 'Wear per hour', 0.2, min: 0, max: 100),
    _matInput(),
  ], (v) {
    final gph = v['flow']! * 3600 / 1000 * _mat(v).density;
    final fil = gph / 1000 * v['price']!, pow = v['w']! / 1000 * v['kwh']!;
    return [
      CalcResult('Per hour', fx(fil + pow + v['wear']!, 2), main: true),
      CalcResult('Filament', '${fx(fil, 2)} (${fx(gph, 0)} g/h)'),
      CalcResult('Power', fx(pow, 3)),
      CalcResult('Wear', fx(v['wear']!, 2)),
    ];
  }, how: 'grams per hour = flow × 3600 ÷ 1000 × density, plus power and wear.', tags: ['rate']),
  Calc('night_rate', 'Cheaper at night?', 'Cost and time', 'Savings from printing on a night tariff.', const [
    CalcInput('day', 'Day price per kWh', 0.35, min: 0, max: 10),
    CalcInput('night', 'Night price per kWh', 0.15, min: 0, max: 10),
    CalcInput('h', 'Print hours per month', 60, unit: 'h', min: 0, max: 744),
    CalcInput('w', 'Printer power', 350, unit: 'W', min: 0, max: 10000),
  ], (v) {
    final kwh = v['h']! * v['w']! / 1000;
    return [
      CalcResult('Saving per month', fx(kwh * (v['day']! - v['night']!), 2), main: true),
      CalcResult('Energy', '${fx(kwh, 1)} kWh a month'),
      CalcResult('Per year', fx(kwh * (v['day']! - v['night']!) * 12, 2)),
    ];
  }, how: 'kWh × (day price − night price).', tags: ['tariff', 'electricity']),
  Calc('yearly_energy', 'Energy over a year', 'Cost and time', 'Printing plus standby, per year.', const [
    CalcInput('h', 'Print hours per week', 20, unit: 'h', min: 0, max: 168),
    CalcInput('w', 'Power while printing', 350, unit: 'W', min: 0, max: 10000),
    CalcInput('idle', 'Power on standby', 8, unit: 'W', min: 0, max: 1000),
    CalcInput('kwh', 'Price per kWh', 0.3, min: 0, max: 10),
  ], (v) {
    final print = v['h']! * 52 * v['w']! / 1000;
    final idle = (168 - v['h']!) * 52 * v['idle']! / 1000;
    return [
      CalcResult('Per year', fx((print + idle) * v['kwh']!, 2), main: true),
      CalcResult('Energy', '${fx(print + idle, 0)} kWh'),
      CalcResult('Standby share', _pct(idle / math.max(1e-9, print + idle) * 100, 0)),
      if (idle > print * 0.3) const CalcResult.warn('Standby is a big share: a smart plug that switches off when idle pays back.'),
    ];
  }, how: 'print hours × print power + the rest of the week × standby power.', tags: ['standby', 'kwh']),
  Calc('shipping_weight', 'Shipping weight', 'Cost and time', 'Volumetric vs real weight for a parcel.', const [
    CalcInput('l', 'Length', 30, unit: 'cm', min: 1, max: 500),
    CalcInput('w', 'Width', 20, unit: 'cm', min: 1, max: 500),
    CalcInput('h', 'Height', 15, unit: 'cm', min: 1, max: 500),
    CalcInput('kg', 'Real weight', 0.8, unit: 'kg', min: 0, max: 1000),
    CalcInput('div', 'Courier divisor', 5000, min: 1000, max: 10000, integer: true, help: 'Most use 5000; some 4000 or 6000.'),
  ], (v) {
    final vol = v['l']! * v['w']! * v['h']! / v['div']!;
    return [
      CalcResult('You pay for', '${fx(math.max(vol, v['kg']!), 2)} kg', main: true),
      CalcResult('Volumetric', '${fx(vol, 2)} kg'),
      if (vol > v['kg']! * 1.5) const CalcResult.warn('Mostly air: a smaller box saves money.'),
    ];
  }, how: 'Volumetric weight = L × W × H (cm) ÷ divisor; couriers charge the bigger of the two.', tags: ['parcel', 'post']),
  Calc('speed_change', 'Faster print, how much time?', 'Cost and time', 'Time saved by raising print speed.', const [
    CalcInput('h', 'Print time now', 5, unit: 'h', min: 0.01, max: 1000),
    CalcInput('share', 'Time spent printing (not travel, heating)', 80, unit: '%', min: 1, max: 100),
    CalcInput('old', 'Speed now', 150, unit: 'mm/s', min: 1, max: 2000),
    CalcInput('new', 'New speed', 250, unit: 'mm/s', min: 1, max: 2000),
  ], (v) {
    final p = v['h']! * v['share']! / 100;
    final t = p * v['old']! / v['new']! + (v['h']! - p);
    return [
      CalcResult('New time', _hm(t), main: true),
      CalcResult('Saved', _hm(v['h']! - t)),
      const CalcResult.warn('An upper bound: acceleration, cooling and the hotend\'s flow limit eat into it.'),
    ];
  }, how: 'Only the printing share speeds up: printing × old ÷ new + the rest.', tags: ['speed']),
  Calc('retract_time', 'Time lost to retractions', 'Cost and time', 'How much a print spends retracting and hopping.', const [
    CalcInput('n', 'Retractions', 3000, min: 0, max: 1e7, integer: true, help: 'Inspect a G-code file to count them.'),
    CalcInput('len', 'Retraction length', 0.8, unit: 'mm', min: 0, max: 20),
    CalcInput('speed', 'Retraction speed', 40, unit: 'mm/s', min: 1, max: 500),
    CalcInput('hop', 'Z hop', 0.4, unit: 'mm', min: 0, max: 10),
    CalcInput('zs', 'Z speed', 12, unit: 'mm/s', min: 0.1, max: 200),
  ], (v) {
    final each = 2 * v['len']! / v['speed']! + 2 * v['hop']! / v['zs']!;
    final s = each * v['n']!;
    return [
      CalcResult('Total', _hm(s / 3600), main: true),
      CalcResult('Each', '${fx(each * 1000, 0)} ms'),
      if (v['hop']! > 0 && 2 * v['hop']! / v['zs']! > 2 * v['len']! / v['speed']!)
        const CalcResult.warn('Z hop costs more than the retraction: only hop when crossing walls.'),
    ];
  }, how: 'Each retraction pulls and pushes; each hop goes up and down.', tags: ['z hop']),
  Calc('nozzle_swap', 'Bigger nozzle, faster print', 'Cost and time', 'Rough time with a bigger nozzle and thicker layers.',
      const [
    CalcInput('h', 'Time with the small nozzle', 10, unit: 'h', min: 0.01, max: 1000),
    CalcInput('lw0', 'Line width now', 0.45, unit: 'mm', min: 0.1, max: 3),
    CalcInput('lh0', 'Layer height now', 0.2, unit: 'mm', min: 0.02, max: 2),
    CalcInput('lw1', 'New line width', 0.65, unit: 'mm', min: 0.1, max: 3),
    CalcInput('lh1', 'New layer height', 0.3, unit: 'mm', min: 0.02, max: 2),
  ], (v) {
    final f = (v['lw0']! * v['lh0']!) / (v['lw1']! * v['lh1']!);
    return [
      CalcResult('About', _hm(v['h']! * f), main: true),
      CalcResult('Speed-up', '${fx(1 / f, 2)}×'),
      const CalcResult.warn('Holds when the hotend\'s flow is the limit; small parts gain less.'),
    ];
  }, how: 'At the same flow, time scales with line width × layer height.', tags: ['0.6 nozzle']),
  Calc('cyl_capacity', 'Container capacity', 'Size and fit', 'How much a printed cup or jar holds.', const [
    CalcInput('d', 'Inside diameter', 70, unit: 'mm', min: 1, max: 2000),
    CalcInput('h', 'Inside height', 90, unit: 'mm', min: 1, max: 2000),
  ], (v) {
    final ml = math.pi * v['d']! * v['d']! / 4 * v['h']! / 1000;
    return [
      CalcResult('Holds', '${fx(ml, 0)} ml', main: true),
      CalcResult('US fl oz', fx(ml / 29.5735, 1)),
      const CalcResult.warn('FDM prints are rarely watertight without extra walls or a coating.'),
    ];
  }, how: 'π × d² ÷ 4 × height.', tags: ['volume', 'cup']),
  Calc('scale_weight', 'Scaling and weight', 'Size and fit', 'What a scale change does to area, weight and time.', const [
    CalcInput('s', 'Scale', 150, unit: '%', min: 1, max: 10000),
    CalcInput('g', 'Weight at 100%', 50, unit: 'g', min: 0, max: 100000),
  ], (v) {
    final f = v['s']! / 100;
    return [
      CalcResult('Weight', '${fx(v['g']! * f * f * f, 0)} g', main: true),
      CalcResult('Area', '${fx(f * f, 2)}×'),
      CalcResult('Volume and weight', '${fx(f * f * f, 2)}×'),
      const CalcResult.warn('Walls don\'t scale, so real weight grows a little less than this.'),
    ];
  }, how: 'Length × s, area × s², volume × s³.', tags: ['scale']),
  Calc('arc_radius', 'Radius from a chord', 'Size and fit', 'Measure a curved part: radius from width and rise.', const [
    CalcInput('c', 'Chord (straight width)', 50, unit: 'mm', min: 0.01, max: 10000),
    CalcInput('h', 'Rise in the middle', 5, unit: 'mm', min: 0.01, max: 10000),
  ], (v) {
    final r = v['c']! * v['c']! / (8 * v['h']!) + v['h']! / 2;
    return [
      CalcResult('Radius', '${fx(r, 2)} mm', main: true),
      CalcResult('Diameter', '${fx(2 * r, 2)} mm'),
    ];
  }, how: 'r = c² ÷ 8h + h ÷ 2 (the sagitta formula).', tags: ['curve', 'measure']),
  Calc('bolt_circle', 'Holes on a circle', 'Size and fit', 'X/Y of holes spaced around a circle.', const [
    CalcInput('pcd', 'Circle diameter', 40, unit: 'mm', min: 0.1, max: 5000),
    CalcInput('n', 'Holes', 6, min: 2, max: 72, integer: true),
    CalcInput('start', 'First hole angle', 0, unit: '°', min: -360, max: 360),
  ], (v) {
    final r = v['pcd']! / 2, n = v['n']!.round();
    final pts = [
      for (var i = 0; i < n; i++)
        (r * math.cos((v['start']! + 360 * i / n) * math.pi / 180), r * math.sin((v['start']! + 360 * i / n) * math.pi / 180)),
    ];
    final text = [for (final (i, p) in pts.indexed) '${i + 1}: ${fx(p.$1, 2)}, ${fx(p.$2, 2)}'].join('\n');
    return [
      CalcResult('Spacing', '${fx(360 / n, 2)}° · ${fx(2 * r * math.sin(math.pi / n), 2)} mm apart', main: true),
      CalcResult('Positions (X, Y from centre)', text),
    ];
  }, how: 'x = r cos θ, y = r sin θ for θ = start + 360° × i ÷ n.', tags: ['pcd', 'flange']),
  Calc('polygon', 'Hexagon and polygon sizes', 'Size and fit', 'Across flats, across corners and side length.', const [
    CalcInput('af', 'Across flats', 10, unit: 'mm', min: 0.01, max: 10000),
    CalcInput('n', 'Sides', 6, min: 3, max: 100, integer: true),
  ], (v) {
    final n = v['n']!;
    return [
      CalcResult('Across corners', '${fx(v['af']! / math.cos(math.pi / n), 3)} mm', main: true),
      CalcResult('Side', '${fx(v['af']! * math.tan(math.pi / n), 3)} mm'),
      CalcResult('Circumscribed radius', '${fx(v['af']! / math.cos(math.pi / n) / 2, 3)} mm'),
    ];
  }, how: 'corners = flats ÷ cos(π ÷ n); side = flats × tan(π ÷ n).', tags: ['hex', 'nut']),
  Calc('bearing', 'Bearing pocket', 'Size and fit', 'Hole and shaft sizes for common ball bearings.', const [
    CalcInput('b', 'Bearing', 3, choices: ['603', '604', '605', '608', '623', '624', '625', '626', '688', '6001']),
  ], (v) {
    const od = <double>[9, 12, 14, 22, 10, 13, 16, 19, 16, 28], id = <double>[3, 4, 5, 8, 3, 4, 5, 6, 8, 12];
    const w = <double>[5, 4, 5, 7, 4, 5, 5, 6, 5, 8];
    final i = v['b']!.round();
    return [
      CalcResult('Pocket (press fit)', '${fx(od[i] + 0.1, 2)} mm', main: true),
      CalcResult('Bearing', '${fx(od[i], 0)} × ${fx(id[i], 0)} × ${fx(w[i], 0)} mm (OD × ID × width)'),
      CalcResult('Pocket depth', '${fx(w[i] + 0.2, 1)} mm'),
      CalcResult('Printed shaft', '${fx(id[i] - 0.1, 2)} mm'),
      const CalcResult.warn('Holes print small: test the pocket on a thin ring first.'),
    ];
  }, how: 'Standard bearing sizes plus about 0.1 mm for a press fit.', tags: ['608', 'skate']),
  Calc('magnet', 'Magnet pocket', 'Size and fit', 'Pocket size and the layer to pause at to drop magnets in.', const [
    CalcInput('d', 'Magnet diameter', 6, unit: 'mm', min: 0.5, max: 100),
    CalcInput('h', 'Magnet height', 3, unit: 'mm', min: 0.2, max: 100),
    CalcInput('top', 'Pocket top (closed over) at', 5, unit: 'mm', min: 0.4, max: 1000),
    CalcInput('lh', 'Layer height', 0.2, unit: 'mm', min: 0.02, max: 2),
    CalcInput('first', 'First layer', 0.2, unit: 'mm', min: 0.02, max: 2),
  ], (v) {
    final n = layerStartingAt(v['top']!, v['lh']!, v['first']!);
    return [
      CalcResult('Pocket', '${fx(v['d']! + 0.2, 1)} Ø × ${fx(v['h']! + 0.1, 1)} mm deep', main: true),
      CalcResult('Pause before layer', '$n (Z ${fx(layerBottom(n, v['lh']!, v['first']!), 2)})'),
      const CalcResult.warn('Check the magnets all face the same way before you resume.'),
    ];
  }, how: 'Pocket = magnet + 0.2 mm across, + 0.1 mm deep; pause before the first layer that covers it.',
      tags: ['embed', 'pause']),
  Calc('bolt_length', 'Bolt length', 'Size and fit', 'Shortest standard screw that goes through and grips.', const [
    CalcInput('stack', 'Parts it goes through', 12, unit: 'mm', min: 0.1, max: 500),
    CalcInput('m', 'Screw', 2, choices: _metricNames),
    CalcInput('nut', 'Into', 0, choices: ['A nut', 'Plastic (self-tapping)', 'Heat-set insert']),
  ], (v) {
    final i = v['m']!.round(), d = _metric[i];
    final grip = switch (v['nut']!.round()) { 0 => _nutH[i] + d * 0.5, 1 => d * 2.5, _ => d * 1.5 };
    final minLen = v['stack']! + grip;
    const std = [4, 5, 6, 8, 10, 12, 14, 16, 18, 20, 25, 30, 35, 40, 45, 50, 55, 60, 65, 70, 80, 90, 100];
    final pick = std.firstWhere((l) => l >= minLen, orElse: () => 0);
    need(pick > 0, 'Longer than 100 mm: use threaded rod.');
    return [
      CalcResult('Use', '${_metricNames[i]} × $pick mm', main: true),
      CalcResult('Needs at least', '${fx(minLen, 1)} mm'),
      CalcResult('Thread engagement', '${fx(grip, 1)} mm'),
    ];
  }, how: 'Length = parts + engagement (nut + half a diameter, 2.5 d into plastic, 1.5 d into an insert), rounded up to a stock length.',
      tags: ['screw', 'fastener']),
  Calc('extrude_cross', 'Klipper "extrude exceeds" check', 'Klipper config',
      'Whether a purge line trips max_extrude_cross_section.', const [
    CalcInput('nz', 'Nozzle', 0.4, unit: 'mm', min: 0.1, max: 2),
    CalcInput('w', 'Purge line width', 1.2, unit: 'mm', min: 0.1, max: 20),
    CalcInput('h', 'Purge line height', 0.4, unit: 'mm', min: 0.02, max: 5),
  ], (v) {
    final limit = 4 * v['nz']! * v['nz']!;
    final need = v['w']! * v['h']!;
    return [
      CalcResult('Default limit', '${fx(limit, 3)} mm²'),
      CalcResult('Purge line', '${fx(need, 3)} mm²'),
      CalcResult('Verdict', need <= limit ? 'OK' : 'Too thick: Klipper will stop it', main: true),
      if (need > limit) CalcResult('Set in [extruder]', 'max_extrude_cross_section: ${fx(need * 1.2, 2)}',
          copy: 'max_extrude_cross_section: ${fx(need * 1.2, 2)}'),
    ];
  }, how: 'Klipper\'s default max_extrude_cross_section is 4 × nozzle²; a wide, tall purge line can exceed it.',
      tags: ['purge', 'error']),
  Calc('extrude_only', 'Klipper extrude-only limit', 'Klipper config', 'max_extrude_only_distance for a long load or purge.',
      const [
    CalcInput('len', 'Longest extrude-only move', 80, unit: 'mm', min: 0.1, max: 2000),
  ], (v) => [
        CalcResult('Default limit', '50 mm'),
        CalcResult('Verdict', v['len']! <= 50 ? 'Fine with the default' : 'Raise the limit', main: true),
        if (v['len']! > 50)
          CalcResult('Set in [extruder]', 'max_extrude_only_distance: ${(v['len']! * 1.25 / 10).ceil() * 10}',
              copy: 'max_extrude_only_distance: ${(v['len']! * 1.25 / 10).ceil() * 10}'),
      ], how: 'Klipper refuses filament-only moves longer than 50 mm unless you raise it.', tags: ['load', 'error']),
  Calc('z_speed', 'Lead screw Z speed', 'Mechanics', 'Fastest Z for a motor speed.', const [
    CalcInput('rpm', 'Motor speed', 600, unit: 'rpm', min: 1, max: 10000),
    CalcInput('lead', 'Screw lead', 8, unit: 'mm', min: 0.1, max: 100),
  ], (v) => [
        CalcResult('Z speed', '${fx(v['rpm']! * v['lead']! / 60, 1)} mm/s', main: true),
        CalcResult('max_z_velocity', fx(v['rpm']! * v['lead']! / 60 * 0.8, 0),
            copy: 'max_z_velocity: ${fx(v['rpm']! * v['lead']! / 60 * 0.8, 0)}'),
      ], how: 'speed = rpm × lead ÷ 60; leave 20% headroom.', tags: ['z']),
  Calc('heat_time', 'Heat-up time', 'Electrics', 'Fastest a heater can warm a block or plate (no losses).', const [
    CalcInput('w', 'Heater power', 300, unit: 'W', min: 1, max: 10000),
    CalcInput('g', 'Mass heated', 1200, unit: 'g', min: 1, max: 100000),
    CalcInput('dt', 'Temperature rise', 80, unit: '°C', min: 1, max: 500),
    CalcInput('kind', 'Material', 0, choices: ['Aluminium', 'Brass', 'Copper', 'Steel', 'Glass']),
  ], (v) {
    const c = [0.90, 0.38, 0.385, 0.49, 0.84];
    final s = v['g']! * c[v['kind']!.round()] * v['dt']! / v['w']!;
    return [
      CalcResult('At least', fmtNum(s / 60, 1) == '0' ? '${fx(s, 0)} s' : '${fx(s / 60, 1)} min', main: true),
      const CalcResult.warn('Real heaters lose heat to the air: expect 1.5–2× longer.'),
    ];
  }, how: 'time = mass × specific heat × rise ÷ power.', tags: ['bed', 'hotend', 'warm up']),
  Calc('thermistor', 'Thermistor reading', 'Electrics', 'Temperature from a measured NTC resistance (or back).', const [
    CalcInput('r', 'Measured resistance', 100000, unit: 'Ω', min: 1, max: 1e8),
    CalcInput('r0', 'Resistance at 25 °C', 100000, unit: 'Ω', min: 1, max: 1e8),
    CalcInput('beta', 'Beta', 3950, min: 1000, max: 10000),
    CalcInput('t', 'Temperature to check', 200, unit: '°C', min: -50, max: 500),
  ], (v) {
    final t = 1 / (1 / 298.15 + math.log(v['r']! / v['r0']!) / v['beta']!) - 273.15;
    final r = v['r0']! * math.exp(v['beta']! * (1 / (v['t']! + 273.15) - 1 / 298.15));
    return [
      CalcResult('Reads as', '${fx(t, 1)} °C', main: true),
      CalcResult('At ${fx(v['t']!, 0)} °C it should read', '${fx(r, 0)} Ω'),
      if (v['r']! < 30) const CalcResult.warn('Near 0 Ω: a short (Klipper says ADC out of range).'),
    ];
  }, how: 'The beta model: 1/T = 1/T₀ + ln(R/R₀)/β.', tags: ['ntc', '100k', 'adc']),
  Calc('led_resistor', 'LED resistor', 'Electrics', 'Series resistor for a plain LED.', const [
    CalcInput('v', 'Supply', 24, unit: 'V', min: 1, max: 400),
    CalcInput('vf', 'LED forward voltage', 2.0, unit: 'V', min: 0.5, max: 50),
    CalcInput('ma', 'LED current', 10, unit: 'mA', min: 0.1, max: 2000),
  ], (v) {
    need(v['v']! > v['vf']!, 'The supply must be above the LED\'s forward voltage.');
    final r = (v['v']! - v['vf']!) / (v['ma']! / 1000);
    const e12 = [10, 12, 15, 18, 22, 27, 33, 39, 47, 56, 68, 82];
    // Decade of r (2200 → 1000), then the first E12 value at or above it.
    final dec = math.pow(10, (math.log(r) / math.ln10).floor()).toDouble();
    final next = [...e12.map((x) => x * dec / 10), 10 * dec].firstWhere((x) => x >= r - 1e-9);
    final p = (v['v']! - v['vf']!) * v['ma']! / 1000;
    return [
      CalcResult('Resistor', '${fx(r, 0)} Ω'),
      CalcResult('Nearest stock value up', '${fmtNum(next, 0)} Ω', main: true),
      CalcResult('Resistor power', '${fx(p, 3)} W'),
      if (p > 0.25) const CalcResult.warn('Over 0.25 W: use a 0.5 W or bigger resistor.'),
    ];
  }, how: 'R = (supply − LED voltage) ÷ current, rounded up to the E12 series.', tags: ['led']),
  Calc('divider', 'Voltage divider', 'Electrics', 'Output voltage of two resistors.', const [
    CalcInput('v', 'Input', 24, unit: 'V', min: 0, max: 1000),
    CalcInput('r1', 'Top resistor', 100000, unit: 'Ω', min: 0.001, max: 1e9),
    CalcInput('r2', 'Bottom resistor', 15000, unit: 'Ω', min: 0.001, max: 1e9),
  ], (v) => [
        CalcResult('Output', '${fx(v['v']! * v['r2']! / (v['r1']! + v['r2']!), 3)} V', main: true),
        CalcResult('Current', '${fx(v['v']! / (v['r1']! + v['r2']!) * 1000, 3)} mA'),
      ], how: 'Vout = Vin × R2 ÷ (R1 + R2).', tags: ['adc', 'sense']),
  Calc('mains', 'Mains current', 'Electrics', 'Amps a printer draws from the wall.', const [
    CalcInput('w', 'Power', 1000, unit: 'W', min: 1, max: 20000),
    CalcInput('v', 'Mains voltage', 230, unit: 'V', min: 90, max: 400),
  ], (v) {
    final a = v['w']! / v['v']!;
    return [
      CalcResult('Current', '${fx(a, 2)} A', main: true),
      CalcResult('Printers on a 10 A circuit', '${(10 / a).floor()}'),
      if (a > 8) const CalcResult.warn('Close to a 10 A circuit: don\'t share it with a heater or kettle.'),
    ];
  }, how: 'A = W ÷ V.', tags: ['fuse', 'socket']),
  Calc('torque_units', 'Motor torque', 'Units', 'N·m, N·cm, kgf·cm and oz·in.', const [
    CalcInput('n', 'Torque', 0.45, unit: 'N·m', min: 0, max: 1000),
  ], (v) => [
        CalcResult('N·cm', fx(v['n']! * 100, 1), main: true),
        CalcResult('kgf·cm', fx(v['n']! * 10.1972, 2)),
        CalcResult('oz·in', fx(v['n']! * 141.612, 1)),
      ], how: '1 N·m = 100 N·cm = 10.197 kgf·cm = 141.6 oz·in.', tags: ['stepper', 'nema17']),
  Calc('angle_units', 'Angle and slope', 'Units', 'Degrees, radians and slope %.', const [
    CalcInput('deg', 'Angle', 45, unit: '°', min: -360, max: 360),
  ], (v) => [
        CalcResult('Radians', fx(v['deg']! * math.pi / 180, 4), main: true),
        CalcResult('Slope', v['deg']!.abs() % 180 == 90 ? 'vertical' : _pct(math.tan(v['deg']! * math.pi / 180) * 100)),
        CalcResult('Rise per 100 mm', v['deg']!.abs() % 180 == 90 ? '—' : '${fx(math.tan(v['deg']! * math.pi / 180) * 100, 1)} mm'),
      ], how: 'rad = ° × π ÷ 180; slope = tan(angle).', tags: ['radians']),
  Calc('density_units', 'Density', 'Units', 'g/cm³, kg/m³ and lb/in³.', const [
    CalcInput('d', 'Density', 1.24, unit: 'g/cm³', min: 0, max: 30),
  ], (v) => [
        CalcResult('kg/m³', fx(v['d']! * 1000, 0), main: true),
        CalcResult('lb/in³', fx(v['d']! * 0.0361273, 4)),
      ], how: '1 g/cm³ = 1000 kg/m³ = 0.0361 lb/in³.', tags: ['material']),
  Calc('time_units', 'Seconds to hours', 'Units', 'Read a time in seconds (Cura\'s ;TIME:) as h:m:s.', const [
    CalcInput('s', 'Seconds', 12345, min: 0, max: 1e9),
  ], (v) {
    final t = v['s']!.round();
    return [
      CalcResult('Time', '${t ~/ 3600}:${(t % 3600 ~/ 60).toString().padLeft(2, '0')}:${(t % 60).toString().padLeft(2, '0')}',
          main: true),
      CalcResult('Hours', fx(v['s']! / 3600, 2)),
      CalcResult('Days', fx(v['s']! / 86400, 2)),
    ];
  }, how: 'h = s ÷ 3600, and the rest in minutes and seconds.', tags: ['duration']),
  Calc('pct_change', 'Percent change', 'Units', 'How much bigger or smaller one number is.', const [
    CalcInput('a', 'From', 80, min: -1e9, max: 1e9),
    CalcInput('b', 'To', 100, min: -1e9, max: 1e9),
  ], (v) {
    need(v['a']! != 0, '"From" can\'t be 0.');
    return [
      CalcResult('Change', _pct((v['b']! - v['a']!) / v['a']!.abs() * 100), main: true),
      CalcResult('Ratio', '${fx(v['b']! / v['a']!, 4)}×'),
    ];
  }, how: '(to − from) ÷ from × 100%.', tags: ['percent']),

  // ------------------------------------------------------------ batch 3
  Calc('plan_temp_tower', 'Plan a temperature tower', 'Calibration', 'Blocks and height for a tower from hot to cool.', const [
    CalcInput('hot', 'Hottest', 240, unit: '°C', min: 150, max: 350),
    CalcInput('cool', 'Coolest', 200, unit: '°C', min: 150, max: 350),
    CalcInput('step', 'Step', 5, unit: '°C', min: 1, max: 50),
    CalcInput('block', 'Block height', 10, unit: 'mm', min: 2, max: 50),
  ], (v) {
    need(v['hot']! > v['cool']!, 'Hottest must be above coolest.');
    final n = ((v['hot']! - v['cool']!) / v['step']!).floor() + 1;
    return [
      CalcResult('Blocks', '$n', main: true),
      CalcResult('Tower height', '${fx(n * v['block']!, 0)} mm'),
      CalcResult('Klipper', 'TUNING_TOWER COMMAND=M104 PARAMETER=S START=${fx(v['hot']!, 0)} STEP_DELTA=-${fx(v['step']!, 0)} STEP_HEIGHT=${fx(v['block']!, 1)}'),
    ];
  }, how: 'blocks = (hottest − coolest) ÷ step + 1. Print hottest at the bottom so the tower stays strong.',
      tags: ['tuning tower', 'temperature']),
  Calc('plan_pa_tower', 'Plan a pressure advance tower', 'Calibration', 'The TUNING_TOWER factor for a PA range over a height.', const [
    CalcInput('start', 'PA at the bottom', 0, min: 0, max: 2),
    CalcInput('end', 'PA at the top', 0.1, min: 0, max: 2),
    CalcInput('h', 'Tower height', 40, unit: 'mm', min: 5, max: 500),
  ], (v) {
    need(v['end']! > v['start']!, 'The top value must be above the bottom value.');
    final f = (v['end']! - v['start']!) / v['h']!;
    return [
      CalcResult('Factor (per mm)', fx(f, 5), main: true),
      CalcResult('Klipper', 'TUNING_TOWER COMMAND=SET_PRESSURE_ADVANCE PARAMETER=ADVANCE START=${fmtNum(v['start']!)} FACTOR=${fx(f, 5)}'),
      const CalcResult.warn('Turn off the slicer\'s own pressure advance and print at a steady speed for this test.'),
    ];
  }, how: 'factor = (top − bottom) ÷ height; read the best height afterwards with "Pressure advance tower".',
      tags: ['tuning tower', 'pa']),
  Calc('bed_flatness', 'Is my bed flat enough?', 'Calibration', 'Verdict from the lowest and highest mesh points.', const [
    CalcInput('lo', 'Lowest point', -0.12, unit: 'mm', min: -10, max: 10),
    CalcInput('hi', 'Highest point', 0.15, unit: 'mm', min: -10, max: 10),
  ], (v) {
    need(v['hi']! >= v['lo']!, 'Highest must be at least the lowest.');
    final r = v['hi']! - v['lo']!;
    return [
      CalcResult('Range', '${fx(r, 3)} mm', main: true),
      CalcResult('Verdict', r <= 0.1 ? 'Excellent' : r <= 0.3 ? 'Fine: the mesh handles it' : r <= 0.6 ? 'Level the screws' : 'Warped: level, then shim or replace'),
    ];
  }, how: 'Mesh compensation copes with a few tenths; beyond ~0.3 mm level the bed first.', tags: ['mesh', 'level']),
  Calc('cm3_length', 'Volume to filament length', 'Filament', 'Metres of filament in a volume of plastic.', [
    const CalcInput('cm3', 'Volume', 50, unit: 'cm³', min: 0, max: 100000),
    _diaInput,
  ], (v) => [
        CalcResult('Length', '${fx(v['cm3']! * 1000 / filamentArea(_dia(v)) / 1000, 2)} m', main: true),
      ], how: 'length = volume ÷ filament cross-section.', tags: ['metres']),
  Calc('cost_cm3', 'Cost per cm³', 'Filament', 'Compare materials of different density by volume.', [
    const CalcInput('price', 'Price per kg', 25, min: 0, max: 10000),
    _matInput(),
  ], (v) => [
        CalcResult('Per cm³', fx(v['price']! / 1000 * _mat(v).density, 4), main: true),
        CalcResult('Per 100 cm³', fx(v['price']! / 10 * _mat(v).density, 2)),
      ], how: 'A part needs a volume, not a weight: denser filament costs more per part at the same price per kg.',
      tags: ['price', 'density']),
  Calc('speed_table', 'Speed limits by layer height', 'Speed and flow', 'Max speed at common layer heights for your flow limit.', const [
    CalcInput('flow', 'Max flow', 20, unit: 'mm³/s', min: 0.5, max: 200),
    CalcInput('lw', 'Line width', 0.45, unit: 'mm', min: 0.1, max: 3),
  ], (v) => [
        for (final (i, lh) in [0.08, 0.12, 0.16, 0.20, 0.24, 0.28, 0.32].indexed)
          CalcResult('${fx(lh, 2)} mm layers', '${fx(v['flow']! / (lh * v['lw']!), 0)} mm/s', main: i == 3),
      ], how: 'speed = flow ÷ (layer height × line width) for each height.', tags: ['volumetric']),
  Calc('avg_flow', 'Average flow of a print', 'Speed and flow', 'How hard a past print worked the hotend on average.', const [
    CalcInput('m', 'Filament used', 25, unit: 'm', min: 0, max: 100000),
    CalcInput('h', 'Print time', 3, unit: 'h', min: 0.01, max: 1000),
  ], (v) {
    final f = v['m']! * 1000 * filamentArea(1.75) / (v['h']! * 3600);
    return [
      CalcResult('Average flow', '${fx(f, 2)} mm³/s', main: true),
      CalcResult('Grams per hour (PLA)', fx(f * 3.6 * 1.24, 0)),
    ];
  }, how: 'flow = filament length × cross-section ÷ time.', tags: ['volumetric']),
  Calc('axis_max_speed', 'Top speed of a motor', 'Speed and flow', 'Fastest an axis can go at a motor speed.', const [
    CalcInput('rpm', 'Motor speed', 1500, unit: 'rpm', min: 1, max: 10000),
    CalcInput('rd', 'rotation_distance', 40, unit: 'mm', min: 0.1, max: 200),
  ], (v) => [
        CalcResult('Speed', '${fx(v['rpm']! / 60 * v['rd']!, 0)} mm/s', main: true),
        const CalcResult.warn('Torque falls off with speed: expect skipped steps well before this on a loaded axis.'),
      ], how: 'speed = rpm ÷ 60 × rotation_distance.', tags: ['stepper']),
  Calc('jerk_jd', 'Jerk to junction deviation', 'Speed and flow', 'Marlin classic jerk to junction deviation.', const [
    CalcInput('jerk', 'Jerk', 10, unit: 'mm/s', min: 0.1, max: 100),
    CalcInput('accel', 'Acceleration', 1000, unit: 'mm/s²', min: 10, max: 100000),
  ], (v) {
    final jd = 0.4 * v['jerk']! * v['jerk']! / v['accel']!;
    return [CalcResult('Junction deviation', '${fx(jd, 4)} mm', main: true, copy: 'M205 J${fx(jd, 4)}')];
  }, how: 'JD = 0.4 × jerk² ÷ acceleration (Marlin\'s conversion).', tags: ['marlin', 'm205']),
  Calc('cruise_ratio', 'minimum_cruise_ratio', 'Klipper config', 'Replace the old max_accel_to_decel setting.', const [
    CalcInput('accel', 'max_accel', 10000, unit: 'mm/s²', min: 1, max: 100000),
    CalcInput('decel', 'max_accel_to_decel (old)', 5000, unit: 'mm/s²', min: 0, max: 100000),
  ], (v) {
    final r = (1 - v['decel']! / v['accel']!).clamp(0.0, 1.0);
    return [
      CalcResult('minimum_cruise_ratio', fx(r, 2), main: true, copy: 'minimum_cruise_ratio: ${fx(r, 2)}'),
    ];
  }, how: 'Klipper replaced max_accel_to_decel with minimum_cruise_ratio = 1 − max_accel_to_decel ÷ max_accel.',
      tags: ['printer.cfg', 'deprecated']),
  Calc('top_for_infill', 'Top layers for low infill', 'Layers and walls', 'Enough top skin for the infill you chose.', const [
    CalcInput('infill', 'Infill', 15, unit: '%', min: 0, max: 100),
    CalcInput('lh', 'Layer height', 0.2, unit: 'mm', min: 0.02, max: 2),
  ], (v) {
    // ponytail: rule of thumb, thinner infill needs a thicker skin to bridge it.
    final t = v['infill']! >= 20 ? 0.8 : v['infill']! >= 10 ? 1.0 : 1.2;
    final n = (t / v['lh']! - 1e-9).ceil();
    return [
      CalcResult('Top layers', '$n', main: true),
      CalcResult('Skin', '${fx(n * v['lh']!, 2)} mm'),
    ];
  }, how: 'About 0.8 mm of top skin at 20% infill or more, 1.0 mm from 10%, 1.2 mm below that.', tags: ['top shell']),
  Calc('width_pct', 'Line width as a percentage', 'Layers and walls', 'Convert between % of the nozzle and mm.', const [
    CalcInput('nz', 'Nozzle', 0.4, unit: 'mm', min: 0.1, max: 2),
    CalcInput('n', 'Value', 112.5, min: 0.01, max: 500, help: 'Over 5 reads as %, under as mm.'),
  ], (v) {
    final pct = v['n']! > 5;
    return [
      CalcResult(pct ? 'In mm' : 'As % of nozzle',
          pct ? '${fx(v['nz']! * v['n']! / 100, 3)} mm' : _pct(v['n']! / v['nz']! * 100), main: true),
    ];
  }, how: 'mm = nozzle × % ÷ 100.', tags: ['extrusion width']),
  Calc('raft_lift', 'Raft height', 'Layers and walls', 'How far a raft lifts the part.', const [
    CalcInput('n', 'Raft layers', 3, min: 1, max: 20, integer: true),
    CalcInput('lh', 'Raft layer height', 0.25, unit: 'mm', min: 0.05, max: 1),
    CalcInput('gap', 'Raft gap', 0.2, unit: 'mm', min: 0, max: 1),
  ], (v) => [
        CalcResult('Part starts at', '${fx(v['n']! * v['lh']! + v['gap']!, 2)} mm', main: true),
      ], how: 'raft layers × height + the gap to the part.', tags: ['adhesion']),
  Calc('brim_cost', 'Brim filament', 'Layers and walls', 'How much filament a brim uses.', [
    const CalcInput('per', 'Part outline length', 300, unit: 'mm', min: 1, max: 100000),
    const CalcInput('w', 'Brim width', 5, unit: 'mm', min: 0.5, max: 50),
    const CalcInput('lh', 'First layer', 0.2, unit: 'mm', min: 0.05, max: 1),
    _matInput(),
  ], (v) {
    final mm3 = (v['per']! * v['w']! + math.pi * v['w']! * v['w']!) * v['lh']!;
    return [
      CalcResult('Brim', '${fx(mm3 / 1000 * _mat(v).density, 2)} g', main: true),
      CalcResult('Filament', '${fx(mm3 / filamentArea(1.75) / 1000, 2)} m'),
    ];
  }, how: 'An offset ring: (outline × width + π × width²) × first layer height.', tags: ['adhesion']),
  Calc('stack', 'Tolerance stack-up', 'Size and fit', 'How errors add up across parts in a row.', const [
    CalcInput('n', 'Parts in the stack', 4, min: 1, max: 100, integer: true),
    CalcInput('tol', 'Tolerance of each', 0.1, unit: '± mm', min: 0, max: 10),
  ], (v) => [
        CalcResult('Worst case', '± ${fx(v['n']! * v['tol']!, 3)} mm'),
        CalcResult('Likely (RSS)', '± ${fx(math.sqrt(v['n']!) * v['tol']!, 3)} mm', main: true),
      ], how: 'Worst case adds them; RSS (root sum of squares) is what you usually get.', tags: ['assembly']),
  Calc('countersink', 'Countersink depth', 'Size and fit', 'Depth of a 90° countersink for a flat-head screw.', const [
    CalcInput('head', 'Head diameter', 6, unit: 'mm', min: 0.5, max: 100),
    CalcInput('hole', 'Clearance hole', 3.4, unit: 'mm', min: 0.1, max: 100),
  ], (v) {
    need(v['head']! > v['hole']!, 'The head must be wider than the hole.');
    return [
      CalcResult('Depth', '${fx((v['head']! + 0.2 - v['hole']!) / 2, 2)} mm', main: true),
      CalcResult('Top diameter', '${fx(v['head']! + 0.2, 2)} mm'),
    ];
  }, how: 'A 90° cone: depth = (top − hole) ÷ 2, with 0.2 mm extra so the head sits flush.', tags: ['screw', 'flat head']),
  Calc('box', 'Box from its inside', 'Size and fit', 'Outside size and lid of a box that holds something.', const [
    CalcInput('x', 'Inside X', 80, unit: 'mm', min: 1, max: 2000),
    CalcInput('y', 'Inside Y', 50, unit: 'mm', min: 1, max: 2000),
    CalcInput('z', 'Inside Z', 30, unit: 'mm', min: 1, max: 2000),
    CalcInput('wall', 'Wall', 2, unit: 'mm', min: 0.4, max: 20),
    CalcInput('gap', 'Room around the contents', 0.5, unit: 'mm', min: 0, max: 10),
  ], (v) {
    double o(String k) => v[k]! + 2 * (v['wall']! + v['gap']!);
    return [
      CalcResult('Outside', '${fx(o('x'), 1)} × ${fx(o('y'), 1)} × ${fx(v['z']! + v['gap']! + v['wall']!, 1)} mm', main: true),
      CalcResult('Lid inside (slip fit)', '${fx(o('x') + 0.4, 1)} × ${fx(o('y') + 0.4, 1)} mm'),
    ];
  }, how: 'Add the wall and the gap on every side; the lid gets 0.2 mm per side.', tags: ['enclosure', 'case']),
  Calc('frustum', 'Cone or tapered cup', 'Size and fit', 'Volume and weight of a frustum.', [
    const CalcInput('d1', 'Bottom diameter', 40, unit: 'mm', min: 0, max: 5000),
    const CalcInput('d2', 'Top diameter', 60, unit: 'mm', min: 0, max: 5000),
    const CalcInput('h', 'Height', 50, unit: 'mm', min: 0.01, max: 5000),
    _matInput(),
  ], (v) {
    final r1 = v['d1']! / 2, r2 = v['d2']! / 2;
    final mm3 = math.pi * v['h']! / 3 * (r1 * r1 + r1 * r2 + r2 * r2);
    return [
      CalcResult('Volume', '${fx(mm3 / 1000, 2)} cm³ (${fx(mm3 / 1000, 0)} ml)', main: true),
      CalcResult('Solid weight', '${fx(mm3 / 1000 * _mat(v).density, 1)} g'),
    ];
  }, how: 'V = πh ÷ 3 × (r₁² + r₁r₂ + r₂²).', tags: ['volume']),
  Calc('tube', 'Tube weight', 'Size and fit', 'Weight of a printed tube.', [
    const CalcInput('od', 'Outside diameter', 20, unit: 'mm', min: 0.1, max: 5000),
    const CalcInput('id', 'Inside diameter', 16, unit: 'mm', min: 0, max: 5000),
    const CalcInput('l', 'Length', 100, unit: 'mm', min: 0.01, max: 5000),
    _matInput(),
  ], (v) {
    need(v['od']! > v['id']!, 'The outside must be bigger than the inside.');
    final mm3 = math.pi / 4 * (v['od']! * v['od']! - v['id']! * v['id']!) * v['l']!;
    return [
      CalcResult('Weight', '${fx(mm3 / 1000 * _mat(v).density, 1)} g', main: true),
      CalcResult('Wall', '${fx((v['od']! - v['id']!) / 2, 2)} mm'),
    ];
  }, how: 'π ÷ 4 × (OD² − ID²) × length × density.', tags: ['pipe']),
  Calc('aspect', 'Keep proportions', 'Size and fit', 'The other side when you resize one.', const [
    CalcInput('w', 'Width now', 120, unit: 'mm', min: 0.001, max: 100000),
    CalcInput('h', 'Height now', 80, unit: 'mm', min: 0.001, max: 100000),
    CalcInput('nw', 'New width', 150, unit: 'mm', min: 0.001, max: 100000),
  ], (v) => [
        CalcResult('New height', '${fx(v['h']! * v['nw']! / v['w']!, 2)} mm', main: true),
        CalcResult('Scale', _pct(v['nw']! / v['w']! * 100, 2)),
      ], how: 'new height = height × new width ÷ width.', tags: ['ratio', 'resize']),
  Calc('gridfinity', 'Gridfinity bin size', 'Size and fit', 'Outside size of a Gridfinity bin.', const [
    CalcInput('x', 'Units wide', 2, min: 1, max: 20, integer: true),
    CalcInput('y', 'Units deep', 1, min: 1, max: 20, integer: true),
    CalcInput('u', 'Height units', 6, min: 1, max: 50, integer: true),
  ], (v) => [
        CalcResult('Footprint', '${fx(v['x']! * 42 - 0.5, 1)} × ${fx(v['y']! * 42 - 0.5, 1)} mm', main: true),
        CalcResult('Height', '${fx(v['u']! * 7, 0)} mm (plus the stacking lip)'),
        CalcResult('Grid', '${fx(v['x']! * 42, 0)} × ${fx(v['y']! * 42, 0)} mm of baseplate'),
      ], how: 'Gridfinity units are 42 mm wide (bins 0.5 mm smaller) and 7 mm tall.', tags: ['storage', 'bins']),
  Calc('vat', 'Price with VAT', 'Cost and time', 'Add or take off sales tax.', const [
    CalcInput('p', 'Price', 100, min: 0, max: 1e9),
    CalcInput('rate', 'VAT rate', 5, unit: '%', min: 0, max: 100),
  ], (v) => [
        CalcResult('With VAT', fx(v['p']! * (1 + v['rate']! / 100), 2), main: true),
        CalcResult('VAT on top', fx(v['p']! * v['rate']! / 100, 2)),
        CalcResult('If the price already includes VAT', '${fx(v['p']! / (1 + v['rate']! / 100), 2)} before VAT'),
      ], how: 'with = price × (1 + rate); before = price ÷ (1 + rate).', tags: ['tax', 'gst']),
  Calc('farm', 'Print farm capacity', 'Cost and time', 'Prints a week from your printers.', const [
    CalcInput('n', 'Printers', 3, min: 1, max: 1000, integer: true),
    CalcInput('h', 'Hours a day they can run', 16, unit: 'h', min: 1, max: 24),
    CalcInput('up', 'Uptime (not failed or idle)', 80, unit: '%', min: 1, max: 100),
    CalcInput('job', 'Average print', 4, unit: 'h', min: 0.1, max: 500),
  ], (v) {
    final hours = v['n']! * v['h']! * 7 * v['up']! / 100;
    return [
      CalcResult('Prints a week', fx(hours / v['job']!, 0), main: true),
      CalcResult('Print hours a week', fx(hours, 0)),
    ];
  }, how: 'printers × hours × 7 × uptime ÷ print length.', tags: ['production']),
  Calc('setup_cost', 'Setup cost per part', 'Cost and time', 'Spread a one-off setup over a batch.', const [
    CalcInput('setup', 'Setup time', 30, unit: 'min', min: 0, max: 10000),
    CalcInput('rate', 'Your hourly rate', 20, min: 0, max: 10000),
    CalcInput('each', 'Cost per part', 1.5, min: 0, max: 100000),
    CalcInput('n', 'Parts', 20, min: 1, max: 100000, integer: true),
  ], (v) {
    final s = v['setup']! / 60 * v['rate']!;
    return [
      CalcResult('Per part', fx(v['each']! + s / v['n']!, 2), main: true),
      CalcResult('Setup', fx(s, 2)),
      CalcResult('Whole batch', fx(v['each']! * v['n']! + s, 2)),
    ];
  }, how: 'per part = part cost + setup ÷ parts.', tags: ['batch', 'quote']),
  Calc('break_even', 'Break-even', 'Cost and time', 'Parts to sell each month to cover fixed costs.', const [
    CalcInput('fixed', 'Fixed costs per month', 200, min: 0, max: 1e9),
    CalcInput('price', 'Price per part', 15, min: 0.01, max: 1e6),
    CalcInput('cost', 'Cost per part', 5, min: 0, max: 1e6),
  ], (v) {
    need(v['price']! > v['cost']!, 'The price must be above the cost per part.');
    return [
      CalcResult('Parts a month', '${(v['fixed']! / (v['price']! - v['cost']!)).ceil()}', main: true),
      CalcResult('Profit per part', fx(v['price']! - v['cost']!, 2)),
    ];
  }, how: 'parts = fixed ÷ (price − cost).', tags: ['business']),
  Calc('heater_check', 'Check a heater with a meter', 'Electrics', 'The resistance a healthy heater should read.', const [
    CalcInput('w', 'Rated power', 60, unit: 'W', min: 1, max: 5000),
    CalcInput('v', 'Rated voltage', 24, unit: 'V', min: 1, max: 400),
    CalcInput('r', 'You measured', 9.4, unit: 'Ω', min: 0, max: 1e6),
  ], (v) {
    final exp = v['v']! * v['v']! / v['w']!;
    final off = (v['r']! - exp) / exp * 100;
    return [
      CalcResult('Should read', '${fx(exp, 1)} Ω'),
      CalcResult('Verdict', v['r']! < 0.5 ? 'Shorted' : v['r']! > exp * 10 ? 'Open (broken)' : off.abs() <= 15 ? 'OK' : 'Off by ${_pct(off, 0)}', main: true),
    ];
  }, how: 'R = V² ÷ W; within ±15% is normal. Measure cold, with the heater unplugged.', tags: ['multimeter', 'cartridge']),
  Calc('pwm_v', 'PWM average voltage', 'Electrics', 'Average voltage at a duty cycle.', const [
    CalcInput('v', 'Supply', 24, unit: 'V', min: 0, max: 400),
    CalcInput('d', 'Duty', 50, unit: '%', min: 0, max: 100),
  ], (v) => [
        CalcResult('Average', '${fx(v['v']! * v['d']! / 100, 2)} V', main: true),
        CalcResult('Power share', _pct(v['d']!, 0)),
      ], how: 'Average = supply × duty. A heater\'s power scales with duty too.', tags: ['fan', 'mosfet']),
  Calc('fuse', 'Fuse size', 'Electrics', 'A standard fuse for a load.', const [
    CalcInput('a', 'Normal current', 6, unit: 'A', min: 0.01, max: 100),
  ], (v) {
    const std = [0.5, 1, 1.5, 2, 3, 4, 5, 6.3, 7.5, 8, 10, 12, 15, 20, 25, 30, 40];
    final want = v['a']! * 1.25;
    final f = std.firstWhere((x) => x >= want, orElse: () => 0);
    need(f > 0, 'Over 40 A: that needs proper electrical design.');
    return [
      CalcResult('Fuse', '${fmtNum(f.toDouble())} A', main: true),
      const CalcResult.warn('Slow-blow for heaters and motors (they draw more when starting).'),
    ];
  }, how: 'Next standard size at or above 125% of the normal current.', tags: ['protection']),
  Calc('awg_info', 'Wire gauge', 'Units', 'AWG to mm² and diameter.', const [
    CalcInput('awg', 'Gauge', 3, choices: _awg),
  ], (v) {
    const dia = [0.405, 0.511, 0.644, 0.812, 1.024, 1.291, 1.628, 2.053];
    final i = v['awg']!.round();
    return [
      CalcResult('Cross-section', '${_awgMm2[i]} mm²', main: true),
      CalcResult('Copper diameter', '${dia[i]} mm'),
      CalcResult('Resistance', '${fx(_awgOhmPerM[i] * 1000, 1)} mΩ per metre'),
      CalcResult('Rough current limit', '${fmtNum(_awgAmps[i])} A'),
    ];
  }, how: 'Standard AWG table for solid copper.', tags: ['cable']),
  // One length converter (was also "Inches and millimetres").
  Calc('length_units', 'Length', 'Units', 'mm, cm, m, inches, feet and thou, either way.', const [
    CalcInput('n', 'Value', 1000, min: -1e9, max: 1e9),
    CalcInput('u', 'From', 0, choices: ['mm', 'cm', 'm', 'inches', 'feet', 'thou']),
  ], (v) {
    const toMm = [1.0, 10.0, 1000.0, 25.4, 304.8, 0.0254];
    final from = v['u']!.round().clamp(0, 5);
    final mm = v['n']! * toMm[from];
    return [
      CalcResult(from == 3 ? 'Millimetres' : 'Inches', from == 3 ? '${fx(mm, 3)} mm' : '${fx(mm / 25.4, 4)} in',
          main: true),
      if (from != 0 && from != 3) CalcResult('Millimetres', '${fx(mm, 3)} mm'),
      if (from == 3) CalcResult('As a fraction', '${inchFraction(mm / 25.4)}"'),
      if (from != 3) CalcResult('As a fraction', '${inchFraction(mm / 25.4)}"'),
      if (from != 1) CalcResult('Centimetres', fx(mm / 10, 2)),
      if (from != 2) CalcResult('Metres', fx(mm / 1000, 4)),
      if (from != 4) CalcResult('Feet', fx(mm / 304.8, 3)),
      if (from != 5) CalcResult('Thou', fx(mm / 0.0254, 1)),
    ];
  }, how: '1 in = 25.4 mm, 1 ft = 304.8 mm, 1 thou = 0.0254 mm.', tags: ['imperial', 'inches', 'mm']),
  Calc('area_units', 'Area', 'Units', 'mm², cm² and square inches.', const [
    CalcInput('mm2', 'Square millimetres', 10000, min: 0, max: 1e12),
  ], (v) => [
        CalcResult('cm²', fx(v['mm2']! / 100, 2), main: true),
        CalcResult('in²', fx(v['mm2']! / 645.16, 3)),
        CalcResult('m²', fx(v['mm2']! / 1e6, 6)),
      ], how: '1 in² = 645.16 mm².', tags: ['surface']),

  // ------------------------------------------------------------ batch 4
  Calc('axis_check', 'Axis distance check', 'Calibration', 'Fix an X, Y or Z axis that moves too far or too short.', const [
    CalcInput('rd', 'rotation_distance now', 40, unit: 'mm', min: 0.1, max: 200),
    CalcInput('req', 'Asked to move', 100, unit: 'mm', min: 1, max: 2000),
    CalcInput('act', 'Actually moved', 99.6, unit: 'mm', min: 0.1, max: 2000),
  ], (v) {
    final n = v['rd']! * v['act']! / v['req']!;
    return [
      CalcResult('New rotation_distance', fx(n, 4), main: true, copy: 'rotation_distance: ${fx(n, 4)}'),
      if ((v['act']! / v['req']! - 1).abs() > 0.02)
        const CalcResult.warn('More than 2% off on a belt axis usually means the wrong pulley or belt in the config, not tuning.'),
    ];
  }, how: 'Same as the extruder: new = old × actual ÷ requested. Measure with a dial gauge or a long ruler.',
      tags: ['steps', 'belt']),
  Calc('flow_weight', 'Flow from weighing a print', 'Calibration', 'Correct flow by weighing a solid test print.', const [
    CalcInput('exp', 'Slicer says it weighs', 10, unit: 'g', min: 0.1, max: 10000),
    CalcInput('got', 'Scale says', 10.4, unit: 'g', min: 0.1, max: 10000),
    CalcInput('flow', 'Flow ratio now', 1, min: 0.5, max: 1.5),
  ], (v) {
    final n = v['flow']! * v['exp']! / v['got']!;
    return [
      CalcResult('New flow ratio', fx(n, 3), main: true),
      CalcResult('Over/under', _pct((v['got']! / v['exp']! - 1) * 100)),
      const CalcResult.warn('Set the right filament density in the slicer first, or the weights won\'t compare.'),
    ];
  }, how: 'new = flow × expected weight ÷ measured weight. Use a 0.01 g scale and a solid part.', tags: ['flow ratio']),
  Calc('weight_infill', 'Weight from volume and infill', 'Filament', 'Rough print weight before slicing.', [
    const CalcInput('cm3', 'Part volume', 60, unit: 'cm³', min: 0.01, max: 100000),
    const CalcInput('cm2', 'Surface area', 120, unit: 'cm²', min: 0.01, max: 100000, help: 'The model check shows both.'),
    const CalcInput('wall', 'Wall and skin thickness', 1.2, unit: 'mm', min: 0.1, max: 20),
    const CalcInput('infill', 'Infill', 15, unit: '%', min: 0, max: 100),
    _matInput(),
  ], (v) {
    final shell = math.min(v['cm3']!, v['cm2']! * v['wall']! / 10);
    final g = (shell + (v['cm3']! - shell) * v['infill']! / 100) * _mat(v).density;
    return [
      CalcResult('About', '${fx(g, 0)} g', main: true),
      CalcResult('Solid', '${fx(v['cm3']! * _mat(v).density, 0)} g'),
      CalcResult('Shell share', _pct(shell / v['cm3']! * 100, 0)),
    ];
  }, how: 'shell = area × thickness; the rest is infill. Good to ±25%.', tags: ['grams', 'estimate']),
  Calc('colour_heights', 'Several colour changes', 'Layers and walls', 'Layer numbers for up to four colour changes.', const [
    CalcInput('lh', 'Layer height', 0.2, unit: 'mm', min: 0.02, max: 2),
    CalcInput('first', 'First layer', 0.2, unit: 'mm', min: 0.02, max: 2),
    CalcInput('a', 'Change 1 at', 2, unit: 'mm', min: 0, max: 2000),
    CalcInput('b', 'Change 2 at (0 = none)', 4, unit: 'mm', min: 0, max: 2000),
    CalcInput('c', 'Change 3 at (0 = none)', 0, unit: 'mm', min: 0, max: 2000),
    CalcInput('d', 'Change 4 at (0 = none)', 0, unit: 'mm', min: 0, max: 2000),
  ], (v) {
    int layer(double z) => layerStartingAt(z, v['lh']!, v['first']!);
    final hs = [for (final k in ['a', 'b', 'c', 'd']) if (v[k]! > 0) v[k]!]..sort();
    need(hs.isNotEmpty, 'Enter at least one height.');
    return [
      CalcResult('Pause at layers', hs.map((z) => layer(z)).join(', '), main: true),
      for (final z in hs) CalcResult('At ${fmtNum(z)} mm', 'layer ${layer(z)}'),
    ];
  }, how: 'Each height → the first layer starting at or above it; add M600 or PAUSE before those layers in the slicer.',
      tags: ['m600', 'multicolour', 'pause']),
  Calc('layer_time', 'Layer time', 'Speed and flow', 'How long one layer takes, and if cooling will slow it.', const [
    CalcInput('len', 'Path per layer', 900, unit: 'mm', min: 1, max: 1e6),
    CalcInput('speed', 'Average speed', 120, unit: 'mm/s', min: 1, max: 2000),
    CalcInput('min', 'Minimum layer time', 6, unit: 's', min: 0, max: 120),
  ], (v) {
    final t = v['len']! / v['speed']!;
    return [
      CalcResult('Layer takes', '${fx(t, 1)} s', main: true),
      CalcResult('Cooling', t >= v['min']! ? 'Prints at full speed' : 'Slowed to ${fx(v['len']! / v['min']!, 0)} mm/s'),
    ];
  }, how: 'time = path length ÷ speed; under the minimum layer time the slicer slows the layer down.', tags: ['cooling']),
  Calc('exact_layers', 'Layer height that fits exactly', 'Layers and walls', 'A layer height that lands exactly on the top.', const [
    CalcInput('h', 'Part height', 25, unit: 'mm', min: 0.1, max: 2000),
    CalcInput('first', 'First layer', 0.2, unit: 'mm', min: 0.02, max: 2),
    CalcInput('lh', 'Layer height you\'d like', 0.2, unit: 'mm', min: 0.02, max: 2),
  ], (v) {
    need(v['h']! > v['first']!, 'The part must be taller than the first layer.');
    final n = math.max(1, ((v['h']! - v['first']!) / v['lh']!).round());
    final lh = (v['h']! - v['first']!) / n;
    return [
      CalcResult('Use', '${fx(lh, 4)} mm', main: true, copy: fx(lh, 4)),
      CalcResult('Layers', '${n + 1}'),
    ];
  }, how: 'Round the number of layers, then share the height between them.', tags: ['height', 'precise']),
  Calc('variable_layers', 'Variable layer height savings', 'Layers and walls', 'Layers saved by printing only some of it fine.', const [
    CalcInput('h', 'Part height', 60, unit: 'mm', min: 0.1, max: 2000),
    CalcInput('fine', 'Fine layers', 0.12, unit: 'mm', min: 0.02, max: 2),
    CalcInput('coarse', 'Coarse layers', 0.28, unit: 'mm', min: 0.02, max: 2),
    CalcInput('share', 'Height that needs fine layers', 30, unit: '%', min: 0, max: 100),
  ], (v) {
    final allFine = (v['h']! / v['fine']!).ceil();
    final mixed = (v['h']! * v['share']! / 100 / v['fine']!).ceil() + (v['h']! * (1 - v['share']! / 100) / v['coarse']!).ceil();
    return [
      CalcResult('Layers', '$mixed instead of $allFine', main: true),
      CalcResult('Saved', _pct((1 - mixed / allFine) * 100, 0)),
    ];
  }, how: 'Count layers for each part of the height. Time saved is roughly in proportion.', tags: ['adaptive']),
  Calc('tap_drill', 'Tap drill size', 'Size and fit', 'Drill size before tapping a metric thread.', const [
    CalcInput('m', 'Thread', 2, choices: _metricNames),
  ], (v) {
    const pitch = [0.4, 0.45, 0.5, 0.7, 0.8, 1.0, 1.25];
    final i = v['m']!.round();
    return [
      CalcResult('Metal', '${fx(_metric[i] - pitch[i], 2)} mm', main: true),
      CalcResult('Printed hole to tap', '${fx(_metric[i] - pitch[i] + 0.2, 2)} mm'),
      CalcResult('Pitch', '${pitch[i]} mm'),
    ];
  }, how: 'Tap drill = diameter − pitch (coarse thread). Printed holes shrink, so add ~0.2 mm.', tags: ['thread', 'tap']),
  Calc('hollow_box', 'Hollow box weight', 'Size and fit', 'Weight of a box with walls (no infill).', [
    const CalcInput('x', 'Outside X', 100, unit: 'mm', min: 0.1, max: 5000),
    const CalcInput('y', 'Outside Y', 60, unit: 'mm', min: 0.1, max: 5000),
    const CalcInput('z', 'Outside Z', 40, unit: 'mm', min: 0.1, max: 5000),
    const CalcInput('t', 'Wall', 2, unit: 'mm', min: 0.1, max: 100),
    const CalcInput('open', 'Top', 1, choices: ['Closed', 'Open']),
    _matInput(),
  ], (v) {
    final t = v['t']!;
    need(2 * t < math.min(v['x']!, v['y']!), 'Walls are thicker than the box.');
    final inner = (v['x']! - 2 * t) * (v['y']! - 2 * t) * math.max(0, v['z']! - (v['open']!.round() == 1 ? t : 2 * t));
    final mm3 = v['x']! * v['y']! * v['z']! - inner;
    return [
      CalcResult('Weight', '${fx(mm3 / 1000 * _mat(v).density, 1)} g', main: true),
      CalcResult('Plastic', '${fx(mm3 / 1000, 1)} cm³'),
    ];
  }, how: 'Outside volume minus the hollow inside.', tags: ['enclosure']),
  Calc('shrink_material', 'Shrink compensation by material', 'Size and fit', 'Typical scale-up for materials that shrink.', const [
    CalcInput('kind', 'Material', 2, choices: ['PLA', 'PETG', 'ABS', 'ASA', 'PA (nylon)', 'PC', 'PP']),
    CalcInput('size', 'Designed size', 100, unit: 'mm', min: 0.1, max: 5000),
  ], (v) {
    const pct = [0.2, 0.3, 0.7, 0.5, 1.0, 0.6, 1.5];
    final p = pct[v['kind']!.round()];
    return [
      CalcResult('Scale X/Y to', _pct(100 / (1 - p / 100), 2), main: true),
      CalcResult('Typical shrink', _pct(p, 1)),
      CalcResult('Comes out about', '${fx(v['size']! * (1 - p / 100), 2)} mm unscaled'),
      const CalcResult.warn('Brands differ: measure a test part and use "Shrinkage" for your exact spool.'),
    ];
  }, how: 'scale = 1 ÷ (1 − shrink). Many slicers have a per-filament shrinkage setting for this.', tags: ['abs', 'nylon']),
  Calc('unit_mixup', 'Model in the wrong units?', 'Size and fit', 'Find the scale when a model imports tiny or huge.', const [
    CalcInput('got', 'Size after import', 2, unit: 'mm', min: 0.0001, max: 1e7),
    CalcInput('want', 'Size it should be', 50.8, unit: 'mm', min: 0.0001, max: 1e7),
  ], (v) {
    final f = v['want']! / v['got']!;
    final guess = [(25.4, 'inches'), (10.0, 'centimetres'), (1000.0, 'metres'), (1 / 25.4, 'exported in mm, read as inches'), (0.1, 'millimetres read as cm')]
        .where((g) => (f / g.$1 - 1).abs() < 0.02)
        .firstOrNull;
    return [
      CalcResult('Scale', _pct(f * 100, 2), main: true),
      CalcResult('Likely cause', guess == null ? 'Not a standard unit mix-up' : 'The file is in ${guess.$2}'),
    ];
  }, how: 'scale = wanted ÷ imported; ×25.4 means inches, ×10 cm, ×1000 metres.', tags: ['stl', 'inches', 'scale']),
  Calc('diagonal', 'Diagonal', 'Size and fit', 'Diagonal of a rectangle or box.', const [
    CalcInput('x', 'X', 350, unit: 'mm', min: 0, max: 1e6),
    CalcInput('y', 'Y', 350, unit: 'mm', min: 0, max: 1e6),
    CalcInput('z', 'Z (0 for flat)', 0, unit: 'mm', min: 0, max: 1e6),
  ], (v) => [
        CalcResult('Diagonal', '${fx(math.sqrt(v['x']! * v['x']! + v['y']! * v['y']! + v['z']! * v['z']!), 1)} mm', main: true),
        CalcResult('Flat diagonal', '${fx(math.sqrt(v['x']! * v['x']! + v['y']! * v['y']!), 1)} mm'),
      ], how: '√(x² + y² + z²).', tags: ['longest']),
  Calc('circle', 'Circle', 'Size and fit', 'Circumference and area from a diameter.', const [
    CalcInput('d', 'Diameter', 100, unit: 'mm', min: 0, max: 1e6),
  ], (v) => [
        CalcResult('Circumference', '${fx(math.pi * v['d']!, 2)} mm', main: true),
        CalcResult('Area', '${fx(math.pi * v['d']! * v['d']! / 4, 1)} mm²'),
        CalcResult('Radius', '${fx(v['d']! / 2, 2)} mm'),
      ], how: 'C = πd, A = πd² ÷ 4.', tags: ['round']),
  Calc('deadline', 'Can I make it in time?', 'Cost and time', 'Whether a batch fits before a date.', const [
    CalcInput('need', 'Parts needed', 200, min: 1, max: 1e6, integer: true),
    CalcInput('per', 'Parts per plate', 10, min: 1, max: 10000, integer: true),
    CalcInput('h', 'Hours per plate', 5, unit: 'h', min: 0.01, max: 1000),
    CalcInput('printers', 'Printers', 2, min: 1, max: 1000, integer: true),
    CalcInput('hours', 'Printing hours a day', 18, unit: 'h', min: 1, max: 24),
    CalcInput('days', 'Days available', 7, min: 0.5, max: 1000),
  ], (v) {
    final plates = (v['need']! / v['per']!).ceil();
    final capacity = v['printers']! * (v['hours']! * v['days']! / v['h']!).floor();
    return [
      CalcResult('Answer', capacity >= plates ? 'Yes' : 'No', main: true),
      CalcResult('Plates needed', '$plates'),
      CalcResult('Plates you can run', '$capacity'),
      if (capacity < plates)
        CalcResult('Short by', '${plates - capacity} plates (${(plates - capacity) * v['per']!.round()} parts)'),
    ];
  }, how: 'Whole plates each printer can finish in the time, against the plates the batch needs.',
      tags: ['schedule', 'production']),
  Calc('utilisation', 'Printer utilisation', 'Cost and time', 'How much of the week the printer works.', const [
    CalcInput('h', 'Print hours per week', 30, unit: 'h', min: 0, max: 168),
  ], (v) => [
        CalcResult('Busy', _pct(v['h']! / 168 * 100, 0), main: true),
        CalcResult('Average per day', _hm(v['h']! / 7)),
      ], how: 'hours ÷ 168 (a week).', tags: ['usage']),
  Calc('budget', 'Filament budget', 'Cost and time', 'How much printing a monthly budget buys.', const [
    CalcInput('money', 'Budget per month', 50, min: 0, max: 1e6),
    CalcInput('price', 'Price per kg', 20, min: 0.01, max: 10000),
    CalcInput('gph', 'Grams per print hour', 25, unit: 'g/h', min: 0.1, max: 1000),
  ], (v) {
    final kg = v['money']! / v['price']!;
    return [
      CalcResult('Filament', '${fx(kg, 1)} kg a month', main: true),
      CalcResult('Print hours', '${fx(kg * 1000 / v['gph']!, 0)} h a month'),
    ];
  }, how: 'kg = budget ÷ price; hours = grams ÷ grams per hour.', tags: ['money']),
  Calc('heater_current', 'Heater current and board limit', 'Electrics', 'Whether a board output can drive a heater.', const [
    CalcInput('w', 'Heater power', 300, unit: 'W', min: 1, max: 5000),
    CalcInput('v', 'Voltage', 24, unit: 'V', min: 1, max: 400),
    CalcInput('limit', 'Board output rating', 10, unit: 'A', min: 0.1, max: 100),
  ], (v) {
    final a = v['w']! / v['v']!;
    return [
      CalcResult('Current', '${fx(a, 2)} A', main: true),
      CalcResult('Load on the output', _pct(a / v['limit']! * 100, 0)),
      if (a > v['limit']! * 0.8) const CalcResult.warn('Over 80% of the rating: use an SSR or an external MOSFET.'),
    ];
  }, how: 'A = W ÷ V, compared with the board\'s rating.', tags: ['mosfet', 'bed']),
  Calc('ssr_heat', 'SSR heat', 'Electrics', 'How hot a solid state relay runs and if it needs a heatsink.', const [
    CalcInput('w', 'Heater power', 750, unit: 'W', min: 1, max: 10000),
    CalcInput('v', 'Mains voltage', 230, unit: 'V', min: 90, max: 400),
  ], (v) {
    final a = v['w']! / v['v']!;
    final p = a * 1.2;
    return [
      CalcResult('SSR heat', '${fx(p, 1)} W', main: true),
      CalcResult('Current', '${fx(a, 2)} A'),
      CalcResult('Heatsink', p < 3 ? 'Not needed' : 'Needed'),
      const CalcResult.warn('Use an SSR rated at least twice the current, and earth the bed.'),
    ];
  }, how: 'An SSR drops about 1.2 V: heat ≈ 1.2 × current.', tags: ['ac bed', 'relay']),
  Calc('torque_accel', 'Torque for an acceleration', 'Mechanics', 'Motor torque a moving mass needs, and the most it allows.',
      const [
    CalcInput('kg', 'Moving mass', 0.8, unit: 'kg', min: 0.01, max: 100),
    CalcInput('a', 'Acceleration', 10000, unit: 'mm/s²', min: 1, max: 200000),
    CalcInput('teeth', 'Pulley teeth', 20, min: 5, max: 200, integer: true),
    CalcInput('pitch', 'Belt pitch', 2, unit: 'mm', min: 0.5, max: 20),
    CalcInput('motor', 'Motor torque (at speed)', 0.25, unit: 'N·m', min: 0.001, max: 50),
  ], (v) {
    final r = v['teeth']! * v['pitch']! / (2 * math.pi) / 1000; // m
    final need0 = v['kg']! * v['a']! / 1000 * r;
    final maxA = v['motor']! / (v['kg']! * r) * 1000;
    return [
      CalcResult('Torque needed', '${fx(need0, 3)} N·m', main: true),
      CalcResult('Most acceleration', '${fx(maxA, 0)} mm/s²'),
      if (need0 > v['motor']! * 0.5) const CalcResult.warn('Over half the motor\'s torque: friction and belts take the rest.'),
    ];
  }, how: 'force = mass × acceleration; torque = force × pulley radius (teeth × pitch ÷ 2π).', tags: ['stepper', 'nema17']),

  // ------------------------------------------------------------ batch 5
  Calc('copies_plate', 'How many fit on the plate', 'Size and fit', 'Copies of a part in a grid on the bed.', const [
    CalcInput('x', 'Part X', 40, unit: 'mm', min: 0.1, max: 2000),
    CalcInput('y', 'Part Y', 25, unit: 'mm', min: 0.1, max: 2000),
    CalcInput('gap', 'Gap between parts', 5, unit: 'mm', min: 0, max: 100),
    CalcInput('bx', 'Bed X', 350, unit: 'mm', min: 1, max: 2000),
    CalcInput('by', 'Bed Y', 350, unit: 'mm', min: 1, max: 2000),
    CalcInput('margin', 'Edge margin', 5, unit: 'mm', min: 0, max: 100),
  ], (v) {
    int fit(double bed, double part) => ((bed - 2 * v['margin']! + v['gap']!) / (part + v['gap']!)).floor().clamp(0, 10000);
    final a = fit(v['bx']!, v['x']!) * fit(v['by']!, v['y']!);
    final b = fit(v['bx']!, v['y']!) * fit(v['by']!, v['x']!);
    return [
      CalcResult('Copies', '${math.max(a, b)}', main: true),
      CalcResult('Turned 90°', '${b > a ? 'yes' : 'no'} (${math.max(a, b)} vs ${math.min(a, b)})'),
      if (math.max(a, b) == 0) const CalcResult.warn('Doesn\'t fit even once with this margin.'),
    ];
  }, how: 'Per axis: ⌊(bed − 2 × margin + gap) ÷ (part + gap)⌋, trying the part both ways round.', tags: ['batch', 'arrange']),
  Calc('plate_use', 'Plate usage', 'Size and fit', 'How much of the bed a print covers.', const [
    CalcInput('area', 'Footprint', 6000, unit: 'mm²', min: 0, max: 1e7),
    CalcInput('bx', 'Bed X', 350, unit: 'mm', min: 1, max: 2000),
    CalcInput('by', 'Bed Y', 350, unit: 'mm', min: 1, max: 2000),
  ], (v) => [
        CalcResult('Covers', _pct(v['area']! / (v['bx']! * v['by']!) * 100), main: true),
        CalcResult('Bed area', '${fx(v['bx']! * v['by']! / 100, 0)} cm²'),
      ], how: 'footprint ÷ bed area.', tags: ['bed']),
  Calc('stair_step', 'Stair-stepping on slopes', 'Layers and walls', 'How big the steps on a shallow slope are.', const [
    CalcInput('angle', 'Slope from horizontal', 15, unit: '°', min: 0.5, max: 89.5),
    CalcInput('lh', 'Layer height', 0.2, unit: 'mm', min: 0.02, max: 2),
  ], (v) {
    final step = v['lh']! / math.tan(v['angle']! * math.pi / 180);
    return [
      CalcResult('Each step is', '${fx(step, 2)} mm wide', main: true),
      CalcResult('Layer height for 0.3 mm steps', '${fx(0.3 * math.tan(v['angle']! * math.pi / 180), 3)} mm'),
      if (step > 0.5) const CalcResult.warn('Steps will show: use variable layer height on this slope.'),
    ];
  }, how: 'step width = layer height ÷ tan(slope).', tags: ['variable layer height', 'curves']),
  Calc('nozzle_detail', 'Nozzle for small details', 'Layers and walls', 'Whether a nozzle can print a fine feature.', const [
    CalcInput('feat', 'Smallest feature', 0.6, unit: 'mm', min: 0.01, max: 50),
    CalcInput('nz', 'Nozzle', 0.4, unit: 'mm', min: 0.1, max: 2),
  ], (v) {
    final ok = v['feat']! >= v['nz']! * 1.1;
    return [
      CalcResult('Verdict', ok ? 'Prints fine' : 'Too fine for this nozzle', main: true),
      CalcResult('Largest nozzle for it', '${fx(v['feat']! / 1.1, 2)} mm'),
    ];
  }, how: 'A line is about 1.1× the nozzle wide; thinner features vanish or blob.', tags: ['0.2 nozzle', 'miniatures']),
  Calc('paint', 'Paint needed', 'Mechanics', 'Paint or primer for a printed part.', const [
    CalcInput('cm2', 'Surface area', 300, unit: 'cm²', min: 0.1, max: 1e7, help: 'The model check shows it.'),
    CalcInput('coats', 'Coats', 2, min: 1, max: 20, integer: true),
    CalcInput('cover', 'Coverage', 10, unit: 'm²/l', min: 0.1, max: 100, help: 'On the tin; spray primer ~ 2 m² per can.'),
  ], (v) {
    final ml = v['cm2']! / 10000 * v['coats']! / v['cover']! * 1000;
    return [CalcResult('Paint', '${fx(ml, 1)} ml', main: true)];
  }, how: 'ml = area × coats ÷ coverage.', tags: ['post-processing', 'primer']),
  Calc('epoxy_coat', 'Epoxy for a coat', 'Mechanics', 'Resin to seal or smooth a part.', const [
    CalcInput('cm2', 'Surface area', 300, unit: 'cm²', min: 0.1, max: 1e7),
    CalcInput('t', 'Coat thickness', 0.2, unit: 'mm', min: 0.01, max: 10),
    CalcInput('waste', 'Waste in the cup', 20, unit: '%', min: 0, max: 200),
  ], (v) {
    final ml = v['cm2']! * v['t']! / 10 * (1 + v['waste']! / 100);
    return [CalcResult('Mix', '${fx(ml, 1)} ml', main: true), CalcResult('About', '${fx(ml * 1.1, 0)} g')];
  }, how: 'volume = area × thickness, plus what stays in the cup. Epoxy weighs ~1.1 g/ml.', tags: ['xtc-3d', 'seal']),
  Calc('insert_temp', 'Heat-set insert temperature', 'Mechanics', 'Soldering iron temperature for inserts.', const [
    CalcInput('kind', 'Part material', 0, choices: ['PLA', 'PETG', 'ABS / ASA', 'PA / PC', 'TPU']),
  ], (v) {
    const t = ['200–220', '230–240', '240–250', '260–280', '200'];
    return [
      CalcResult('Iron at', '${t[v['kind']!.round()]} °C', main: true),
      const CalcResult.warn('Press gently and let the heat do it; stop just below flush and press flat with a cool tip.'),
    ];
  }, how: 'A little above the material\'s printing softening point; too hot pulls the hole out of shape.', tags: ['insert', 'soldering']),
  Calc('belt_two', 'Belt for two different pulleys', 'Mechanics', 'Closed belt for a reduction drive.', const [
    CalcInput('c', 'Centre distance', 60, unit: 'mm', min: 1, max: 5000),
    CalcInput('t1', 'Small pulley teeth', 20, min: 5, max: 500, integer: true),
    CalcInput('t2', 'Big pulley teeth', 60, min: 5, max: 500, integer: true),
    CalcInput('pitch', 'Belt pitch', 2, unit: 'mm', min: 0.5, max: 20),
  ], (v) {
    final d1 = v['t1']! * v['pitch']! / math.pi, d2 = v['t2']! * v['pitch']! / math.pi;
    final l = 2 * v['c']! + math.pi * (d1 + d2) / 2 + math.pow(d2 - d1, 2) / (4 * v['c']!);
    final teeth = (l / v['pitch']!).round();
    return [
      CalcResult('Belt', '$teeth teeth (${fx(teeth * v['pitch']!, 0)} mm)', main: true),
      CalcResult('Exact length', '${fx(l, 1)} mm'),
      CalcResult('Ratio', '${fx(v['t2']! / v['t1']!, 3)} : 1'),
    ];
  }, how: 'L = 2C + π(D + d) ÷ 2 + (D − d)² ÷ 4C, with D and d the pitch diameters.', tags: ['gt2', 'reduction']),
  Calc('bracket_bend', 'How much a bracket bends', 'Mechanics', 'Deflection of a printed arm under a load at its end.', const [
    CalcInput('kg', 'Load', 1, unit: 'kg', min: 0.001, max: 1000),
    CalcInput('l', 'Arm length', 100, unit: 'mm', min: 1, max: 5000),
    CalcInput('w', 'Arm width', 20, unit: 'mm', min: 0.5, max: 1000),
    CalcInput('t', 'Arm thickness (in the bend direction)', 6, unit: 'mm', min: 0.5, max: 500),
    CalcInput('kind', 'Material', 0, choices: ['PLA', 'PETG', 'ABS / ASA', 'PA-CF', 'TPU 95A']),
  ], (v) {
    const e = [3500.0, 2100.0, 2000.0, 6000.0, 30.0]; // MPa, printed, rough
    final f = v['kg']! * 9.81, i = v['w']! * math.pow(v['t']!, 3) / 12;
    final d = f * math.pow(v['l']!, 3) / (3 * e[v['kind']!.round()] * i);
    return [
      CalcResult('Bends', '${fx(d, 2)} mm', main: true),
      CalcResult('Thickness for 1 mm bend', '${fx(v['t']! * math.pow(d, 1 / 3), 1)} mm'),
      const CalcResult.warn('Rough: printed parts vary with infill, walls and layer direction. Print it lying flat for strength.'),
    ];
  }, how: 'Cantilever: δ = F L³ ÷ (3 E I), I = w t³ ÷ 12, with a typical printed stiffness E.', tags: ['stiffness', 'shelf']),
  Calc('will_hold', 'Will it hold?', 'Mechanics', 'Rough pull strength of a printed cross-section.', const [
    CalcInput('w', 'Width', 10, unit: 'mm', min: 0.1, max: 1000),
    CalcInput('t', 'Thickness', 4, unit: 'mm', min: 0.1, max: 1000),
    CalcInput('kind', 'Material', 0, choices: ['PLA', 'PETG', 'ABS / ASA', 'PA-CF']),
    CalcInput('dir', 'Pulled', 0, choices: ['Along the layers', 'Across the layers (Z)']),
    CalcInput('sf', 'Safety factor', 3, min: 1, max: 10),
  ], (v) {
    const mpa = [50.0, 45.0, 38.0, 70.0];
    final s = mpa[v['kind']!.round()] * (v['dir']!.round() == 1 ? 0.5 : 1);
    final n = v['w']! * v['t']! * s / v['sf']!;
    return [
      CalcResult('Safe load', '${fx(n / 9.81, 1)} kg', main: true),
      CalcResult('Breaks at about', '${fx(n * v['sf']! / 9.81, 0)} kg'),
      if (v['dir']!.round() == 1) const CalcResult.warn('Across the layers is the weak way: turn the part if you can.'),
    ];
  }, how: 'force = area × strength ÷ safety factor; layers pulled apart hold about half.', tags: ['strength', 'hook']),
  Calc('dried_water', 'Water dried out', 'Filament', 'How wet the spool was, from weighing before and after drying.', const [
    CalcInput('before', 'Before drying', 1260, unit: 'g', min: 0.1, max: 20000),
    CalcInput('after', 'After drying', 1252, unit: 'g', min: 0.1, max: 20000),
    CalcInput('empty', 'Empty spool', 250, unit: 'g', min: 0, max: 5000),
  ], (v) {
    need(v['after']! <= v['before']!, 'It can\'t weigh more after drying.');
    need(v['after']! > v['empty']!, 'After drying must be more than the empty spool.');
    final pct = (v['before']! - v['after']!) / (v['after']! - v['empty']!) * 100;
    return [
      CalcResult('Water', '${fx(v['before']! - v['after']!, 1)} g · ${_pct(pct, 2)}', main: true),
      CalcResult('Verdict', pct < 0.1 ? 'It was dry' : pct < 0.5 ? 'Damp' : 'Wet: dry the rest of your spools too'),
    ];
  }, how: 'water = before − after, as a share of the filament (after − empty spool).', tags: ['moisture', 'dryer']),
  Calc('dry_cost', 'Cost of drying', 'Filament', 'Electricity a filament dryer uses.', const [
    CalcInput('w', 'Dryer power', 50, unit: 'W', min: 1, max: 2000),
    CalcInput('h', 'Hours', 6, unit: 'h', min: 0.1, max: 200),
    CalcInput('kwh', 'Price per kWh', 0.3, min: 0, max: 10),
  ], (v) => [
        CalcResult('Cost', fx(v['w']! * v['h']! / 1000 * v['kwh']!, 2), main: true),
        CalcResult('Energy', '${fx(v['w']! * v['h']! / 1000, 2)} kWh'),
      ], how: 'kWh = W × h ÷ 1000.', tags: ['dryer']),
  Calc('air_changes', 'Enclosure air changes', 'Electrics', 'How often a filter fan clears the enclosure air.', const [
    CalcInput('x', 'Inside width', 500, unit: 'mm', min: 10, max: 5000),
    CalcInput('y', 'Inside depth', 500, unit: 'mm', min: 10, max: 5000),
    CalcInput('z', 'Inside height', 550, unit: 'mm', min: 10, max: 5000),
    CalcInput('flow', 'Fan flow', 20, unit: 'm³/h', min: 0.1, max: 10000, help: 'CFM × 1.7 = m³/h'),
  ], (v) {
    final m3 = v['x']! * v['y']! * v['z']! / 1e9;
    final ach = v['flow']! / m3;
    return [
      CalcResult('Air changes', '${fx(ach, 0)} per hour', main: true),
      CalcResult('Volume', '${fx(m3 * 1000, 0)} litres'),
      CalcResult('Once through', '${fx(60 / ach, 1)} min'),
    ];
  }, how: 'changes per hour = fan flow ÷ enclosure volume.', tags: ['abs fumes', 'filter', 'nevermore']),
  Calc('stl_size', 'STL file size', 'Units', 'How big an STL is for a triangle count.', const [
    CalcInput('n', 'Triangles', 500000, min: 1, max: 1e9, integer: true),
  ], (v) => [
        CalcResult('Binary STL', fmtBytesCalc(84 + 50 * v['n']!), main: true),
        CalcResult('ASCII STL (about)', fmtBytesCalc(250 * v['n']!)),
        if (v['n']! > 2e6) const CalcResult.warn('Over 2 million triangles slows slicing: decimate it.'),
      ], how: 'Binary STL = 84 bytes + 50 per triangle.', tags: ['mesh']),
  Calc('timelapse', 'Timelapse length', 'Units', 'Video length from one frame per layer.', const [
    CalcInput('layers', 'Layers', 600, min: 1, max: 1e6, integer: true),
    CalcInput('fps', 'Frames per second', 30, min: 1, max: 240, integer: true),
    CalcInput('hold', 'Hold the last frame', 2, unit: 's', min: 0, max: 60),
  ], (v) => [
        CalcResult('Video', '${fx(v['layers']! / v['fps']! + v['hold']!, 1)} s', main: true),
      ], how: 'seconds = frames ÷ fps + the held last frame.', tags: ['camera', 'video']),
  Calc('upload_time', 'Upload time', 'Units', 'How long a file takes to send over the network.', const [
    CalcInput('mb', 'File size', 40, unit: 'MB', min: 0.001, max: 1e6),
    CalcInput('mbit', 'Network speed', 20, unit: 'Mbit/s', min: 0.01, max: 10000, help: 'Printer Wi-Fi often manages 10–30.'),
  ], (v) => [
        CalcResult('About', '${fx(v['mb']! * 8 / v['mbit']!, 0)} s', main: true),
      ], how: 'seconds = MB × 8 ÷ Mbit/s.', tags: ['wifi', 'transfer']),
  Calc('time_left_progress', 'Time left from progress', 'Cost and time', 'Remaining time from elapsed time and progress.', const [
    CalcInput('h', 'Printing for', 2, unit: 'h', min: 0.01, max: 1000),
    CalcInput('p', 'Progress', 40, unit: '%', min: 0.1, max: 99.9),
  ], (v) {
    final left = v['h']! * (100 - v['p']!) / v['p']!;
    return [
      CalcResult('About', _hm(left), main: true),
      CalcResult('Done', _clock(calcNow().add(Duration(minutes: (left * 60).round())))),
      if (v['p']! < 10) const CalcResult.warn('Early on the first layers and heating skew this: check again later.'),
    ];
  }, how: 'left = elapsed × (100 − progress) ÷ progress.', tags: ['eta']),
  Calc('wear_part', 'Wear part cost per print', 'Cost and time', 'Spread a nozzle, plate or belt over its life.', const [
    CalcInput('price', 'Part price', 30, min: 0, max: 100000),
    CalcInput('life', 'Lasts', 800, unit: 'h', min: 1, max: 1e6),
    CalcInput('h', 'Print time', 4, unit: 'h', min: 0.01, max: 1000),
  ], (v) => [
        CalcResult('Per print', fx(v['price']! / v['life']! * v['h']!, 3), main: true),
        CalcResult('Per hour', fx(v['price']! / v['life']!, 4)),
      ], how: 'price ÷ life × print time.', tags: ['nozzle', 'plate', 'pei']),
  Calc('co2', 'Carbon from electricity', 'Cost and time', 'CO₂ from the energy a print uses.', const [
    CalcInput('kwh', 'Energy', 2, unit: 'kWh', min: 0, max: 1e6),
    CalcInput('factor', 'Grid intensity', 0.4, unit: 'kg/kWh', min: 0, max: 2, help: 'Ask your utility; 0.4 is a world average.'),
  ], (v) => [
        CalcResult('CO₂', '${fx(v['kwh']! * v['factor']!, 2)} kg', main: true),
      ], how: 'kg = kWh × grid intensity.', tags: ['emissions']),
  Calc('rpm_for_speed', 'Motor speed for an axis speed', 'Speed and flow', 'rpm a motor turns at a given axis speed.', const [
    CalcInput('speed', 'Axis speed', 500, unit: 'mm/s', min: 0.1, max: 5000),
    CalcInput('rd', 'rotation_distance', 40, unit: 'mm', min: 0.1, max: 200),
  ], (v) {
    final rpm = v['speed']! / v['rd']! * 60;
    return [
      CalcResult('Motor', '${fx(rpm, 0)} rpm', main: true),
      if (rpm > 1500) const CalcResult.warn('Over 1500 rpm most steppers lose most of their torque.'),
    ];
  }, how: 'rpm = speed ÷ rotation_distance × 60.', tags: ['stepper']),
  Calc('boss', 'Screw boss size', 'Size and fit', 'Outside diameter of a boss for a screw or insert.', const [
    CalcInput('m', 'Screw', 2, choices: _metricNames),
    CalcInput('kind', 'Into', 0, choices: ['Self-tapping', 'Heat-set insert']),
  ], (v) {
    final i = v['m']!.round();
    final hole = v['kind']!.round() == 0 ? _metric[i] * 0.85 : _insert[i];
    return [
      CalcResult('Boss outside', '${fx(math.max(hole + 2 * 1.2, _metric[i] * 2.5), 1)} mm', main: true),
      CalcResult('Hole', '${fx(hole, 2)} mm'),
      CalcResult('Depth at least', '${fx(_metric[i] * 2.5, 1)} mm'),
    ];
  }, how: 'About 2.5 × the screw diameter outside, with at least three walls round the hole.', tags: ['standoff', 'insert']),
  Calc('infill_change', 'Infill change and weight', 'Filament', 'Weight after changing the infill.', const [
    CalcInput('g', 'Weight now', 60, unit: 'g', min: 0.1, max: 100000),
    CalcInput('a', 'Infill now', 15, unit: '%', min: 0, max: 100),
    CalcInput('b', 'New infill', 40, unit: '%', min: 0, max: 100),
    CalcInput('shell', 'Walls and skins share', 60, unit: '%', min: 0, max: 100, help: 'Typical parts: 50–70%.'),
  ], (v) {
    final shell = v['g']! * v['shell']! / 100;
    final infillNow = v['g']! - shell;
    need(v['a']! > 0 || infillNow == 0, 'With 0% infill now, set the walls share to 100%.');
    final next = shell + (v['a']! == 0 ? 0 : infillNow * v['b']! / v['a']!);
    return [
      CalcResult('New weight', '${fx(next, 0)} g', main: true),
      CalcResult('Change', _pct((next / v['g']! - 1) * 100, 0)),
    ];
  }, how: 'Only the infill part scales: walls + infill × new ÷ old.', tags: ['grams', 'strength']),

  // ------------------------------------------------------------ batch 6
  Calc('purge_line', 'Purge line length', 'Klipper config', 'How long a start purge line must be for a volume.', const [
    CalcInput('mm3', 'Plastic to purge', 30, unit: 'mm³', min: 1, max: 10000),
    CalcInput('w', 'Line width', 1.0, unit: 'mm', min: 0.1, max: 10),
    CalcInput('h', 'Line height', 0.3, unit: 'mm', min: 0.05, max: 3),
  ], (v) {
    final l = v['mm3']! / (v['w']! * v['h']!);
    return [
      CalcResult('Line length', '${fx(l, 0)} mm', main: true),
      CalcResult('E to extrude', '${fx(v['mm3']! / filamentArea(1.75), 2)} mm of filament'),
    ];
  }, how: 'length = volume ÷ (width × height); E = volume ÷ filament cross-section.', tags: ['start gcode', 'prime']),
  Calc('gear_module', 'Gear module from a gear', 'Mechanics', 'Find the module of a gear you measured.', const [
    CalcInput('od', 'Outside diameter', 22, unit: 'mm', min: 0.5, max: 2000),
    CalcInput('z', 'Teeth', 20, min: 4, max: 1000, integer: true),
  ], (v) {
    final m = v['od']! / (v['z']! + 2);
    const std = [0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0];
    final near = std.reduce((a, b) => (a - m).abs() <= (b - m).abs() ? a : b);
    return [
      CalcResult('Module', fx(m, 3), main: true),
      CalcResult('Nearest standard', fmtNum(near)),
    ];
  }, how: 'module = outside diameter ÷ (teeth + 2).', tags: ['replace gear']),
  Calc('thread_id', 'Identify a screw thread', 'Mechanics', 'Metric size and pitch from calipers.', const [
    CalcInput('d', 'Outside diameter', 2.95, unit: 'mm', min: 0.5, max: 50),
    CalcInput('len', 'Length measured along the thread', 5, unit: 'mm', min: 0.1, max: 200),
    CalcInput('n', 'Threads counted in it', 10, min: 1, max: 500, integer: true),
  ], (v) {
    const sizes = [2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0, 12.0];
    const coarse = [0.4, 0.45, 0.5, 0.7, 0.8, 1.0, 1.25, 1.5, 1.75];
    final i = [for (var k = 0; k < sizes.length; k++) k].reduce((a, b) => (sizes[a] - v['d']!).abs() <= (sizes[b] - v['d']!).abs() ? a : b);
    final p = v['len']! / v['n']!;
    return [
      CalcResult('Looks like', 'M${fmtNum(sizes[i])}', main: true),
      CalcResult('Pitch measured', '${fx(p, 2)} mm'),
      CalcResult('Thread', (p - coarse[i]).abs() < 0.08 ? 'Standard coarse (${coarse[i]} mm)' : 'Fine or not metric'),
    ];
  }, how: 'Screws measure a little under their size; pitch = length ÷ threads.', tags: ['bolt', 'pitch']),
  Calc('sphere', 'Sphere', 'Size and fit', 'Volume, surface and weight of a ball.', [
    const CalcInput('d', 'Diameter', 40, unit: 'mm', min: 0.01, max: 5000),
    _matInput(),
  ], (v) {
    final r = v['d']! / 2;
    final mm3 = 4 / 3 * math.pi * r * r * r;
    return [
      CalcResult('Volume', '${fx(mm3 / 1000, 2)} cm³', main: true),
      CalcResult('Surface', '${fx(4 * math.pi * r * r / 100, 1)} cm²'),
      CalcResult('Solid weight', '${fx(mm3 / 1000 * _mat(v).density, 1)} g'),
    ];
  }, how: 'V = 4/3 π r³, A = 4 π r².', tags: ['ball']),
  Calc('cyl_surface', 'Cylinder surface', 'Size and fit', 'Outside surface of a cylinder (for paint or coating).', const [
    CalcInput('d', 'Diameter', 60, unit: 'mm', min: 0.01, max: 5000),
    CalcInput('h', 'Height', 100, unit: 'mm', min: 0.01, max: 5000),
    CalcInput('ends', 'Ends', 2, choices: ['None', 'One', 'Both']),
  ], (v) {
    final side = math.pi * v['d']! * v['h']!, end = math.pi * v['d']! * v['d']! / 4;
    return [CalcResult('Surface', '${fx((side + end * v['ends']!.round()) / 100, 1)} cm²', main: true)];
  }, how: 'side π d h, plus π d² ÷ 4 per end.', tags: ['paint']),
  Calc('kwh_price', 'Price per kWh from a bill', 'Cost and time', 'Your real electricity price for the cost settings.', const [
    CalcInput('bill', 'Energy part of the bill', 90, min: 0, max: 1e7),
    CalcInput('kwh', 'kWh used', 300, unit: 'kWh', min: 0.1, max: 1e7),
  ], (v) => [
        CalcResult('Price per kWh', fx(v['bill']! / v['kwh']!, 3), main: true, copy: fx(v['bill']! / v['kwh']!, 3)),
      ], how: 'price = energy charges ÷ kWh. Put it in Settings → Cost estimate.', tags: ['electricity', 'settings']),
  Calc('avg_power', 'Average printer power', 'Electrics', 'Average watts from a smart plug reading.', const [
    CalcInput('wh', 'Energy used', 1200, unit: 'Wh', min: 0, max: 1e7),
    CalcInput('h', 'Over', 4, unit: 'h', min: 0.01, max: 10000),
  ], (v) => [
        CalcResult('Average power', '${fx(v['wh']! / v['h']!, 0)} W', main: true, copy: fx(v['wh']! / v['h']!, 0)),
      ], how: 'W = Wh ÷ hours. Put it in Settings → Cost estimate for better cost numbers.', tags: ['smart plug', 'settings']),
  Calc('fan_rpm', 'Fan speed from a tachometer', 'Electrics', 'rpm from tach pulses.', const [
    CalcInput('hz', 'Tach frequency', 100, unit: 'Hz', min: 0, max: 10000),
    CalcInput('ppr', 'Pulses per turn', 2, min: 1, max: 10, integer: true),
  ], (v) => [
        CalcResult('Fan speed', '${fx(v['hz']! * 60 / v['ppr']!, 0)} rpm', main: true),
      ], how: 'rpm = Hz × 60 ÷ pulses per turn (most PC fans give 2).', tags: ['tachometer']),
  Calc('adc_volts', 'ADC reading to voltage', 'Electrics', 'What a raw ADC value means in volts.', const [
    CalcInput('raw', 'Reading', 2048, min: 0, max: 1e7, integer: true),
    CalcInput('bits', 'ADC bits', 12, min: 8, max: 24, integer: true),
    CalcInput('ref', 'Reference', 3.3, unit: 'V', min: 0.5, max: 10),
  ], (v) {
    final max = math.pow(2, v['bits']!) - 1;
    need(v['raw']! <= max, 'A ${fx(v['bits']!, 0)}-bit ADC reads at most ${fx(max.toDouble(), 0)}.');
    return [
      CalcResult('Voltage', '${fx(v['raw']! / max * v['ref']!, 3)} V', main: true),
      CalcResult('Share of full scale', _pct(v['raw']! / max * 100)),
    ];
  }, how: 'V = reading ÷ (2^bits − 1) × reference.', tags: ['query_adc']),
  Calc('camera_fov', 'Camera view width', 'Mechanics', 'How much of the bed a camera sees at a distance.', const [
    CalcInput('d', 'Distance to the bed', 300, unit: 'mm', min: 1, max: 10000),
    CalcInput('fov', 'Horizontal field of view', 70, unit: '°', min: 1, max: 179),
    CalcInput('bed', 'Bed width', 350, unit: 'mm', min: 1, max: 5000),
  ], (v) {
    final w = 2 * v['d']! * math.tan(v['fov']! / 2 * math.pi / 180);
    final need0 = v['bed']! / 2 / math.tan(v['fov']! / 2 * math.pi / 180);
    return [
      CalcResult('Sees', '${fx(w, 0)} mm across', main: true),
      CalcResult('Distance to see the whole bed', '${fx(need0, 0)} mm'),
    ];
  }, how: 'width = 2 × distance × tan(FOV ÷ 2).', tags: ['webcam', 'mount']),
  Calc('timelapse_interval', 'Timelapse interval', 'Units', 'Seconds between frames for a video length.', const [
    CalcInput('h', 'Print time', 6, unit: 'h', min: 0.01, max: 1000),
    CalcInput('video', 'Video length wanted', 20, unit: 's', min: 1, max: 3600),
    CalcInput('fps', 'Frames per second', 30, min: 1, max: 240, integer: true),
  ], (v) {
    final frames = v['video']! * v['fps']!;
    return [
      CalcResult('One frame every', '${fx(v['h']! * 3600 / frames, 1)} s', main: true),
      CalcResult('Frames', fx(frames, 0)),
    ];
  }, how: 'interval = print seconds ÷ (video seconds × fps).', tags: ['camera']),
  Calc('storage', 'Printer storage', 'Units', 'How many files fit in the free space.', const [
    CalcInput('gb', 'Free space', 4, unit: 'GB', min: 0, max: 100000),
    CalcInput('mb', 'Typical file', 25, unit: 'MB', min: 0.01, max: 100000),
  ], (v) => [
        CalcResult('Files', fx(v['gb']! * 1024 / v['mb']!, 0), main: true),
      ], how: 'files = free space ÷ typical file size.', tags: ['disk', 'gcode']),
  Calc('abs_humidity', 'Water in the air', 'Filament', 'Absolute humidity, to compare rooms and dry boxes.', const [
    CalcInput('t', 'Temperature', 25, unit: '°C', min: -20, max: 80),
    CalcInput('rh', 'Relative humidity', 50, unit: '%', min: 0, max: 100),
  ], (v) {
    final t = v['t']!;
    final g = 6.112 * math.exp(17.67 * t / (t + 243.5)) * v['rh']! * 2.1674 / (273.15 + t);
    return [
      CalcResult('Water', '${fx(g, 1)} g/m³', main: true),
      // Heating keeps the vapour pressure: RH₂ = RH × saturation(t) ÷ saturation(50 °C).
      CalcResult('Same air heated to 50 °C', '${fx(v['rh']! * math.exp(17.67 * t / (t + 243.5)) / math.exp(17.67 * 50 / 293.5), 0)}% RH'),
    ];
  }, how: 'Magnus saturation pressure × RH. Heating air without removing water lowers its RH, which is how dryers work.',
      tags: ['dry box', 'moisture']),
  Calc('shim', 'Shim with tape', 'Calibration', 'Layers of tape to lift a low bed corner.', const [
    CalcInput('low', 'Corner is low by', 0.15, unit: 'mm', min: 0, max: 5),
    CalcInput('tape', 'Tape thickness', 0.06, unit: 'mm', min: 0.01, max: 1, help: 'Kapton ~0.06, aluminium tape ~0.08, paper ~0.1'),
  ], (v) {
    final n = (v['low']! / v['tape']!).round();
    return [
      CalcResult('Layers of tape', '$n', main: true),
      CalcResult('Lifts by', '${fx(n * v['tape']!, 2)} mm'),
    ];
  }, how: 'layers = gap ÷ tape thickness, rounded.', tags: ['level', 'warped bed']),
  Calc('retract_volume', 'Retraction volume', 'Speed and flow', 'How much plastic a retraction pulls back.', const [
    CalcInput('len', 'Retraction', 0.8, unit: 'mm', min: 0, max: 20),
    CalcInput('d', 'Filament', 1.75, unit: 'mm', min: 1, max: 3),
  ], (v) {
    final mm3 = v['len']! * filamentArea(v['d']!);
    return [
      CalcResult('Volume', '${fx(mm3, 2)} mm³', main: true),
      CalcResult('Same on 2.85 mm filament', '${fx(mm3 / filamentArea(2.85), 2)} mm'),
    ];
  }, how: 'volume = length × cross-section; convert between filament sizes at equal volume.', tags: ['retraction']),
  Calc('o_ring', 'O-ring groove', 'Size and fit', 'Groove for a static face-seal O-ring.', const [
    CalcInput('cs', 'O-ring cross-section', 2, unit: 'mm', min: 0.5, max: 20),
  ], (v) => [
        CalcResult('Groove depth', '${fx(v['cs']! * 0.75, 2)} mm', main: true),
        CalcResult('Groove width', '${fx(v['cs']! * 1.4, 2)} mm'),
        const CalcResult.warn('Printed grooves leak through layer lines: smooth or coat them.'),
      ], how: 'Rule of thumb for static seals: depth 75% of the cross-section, width 140%.', tags: ['seal', 'gasket']),
  Calc('part_growth', 'Part growth when warm', 'Size and fit', 'How much a printed part grows with heat.', const [
    CalcInput('len', 'Length', 200, unit: 'mm', min: 0.1, max: 5000),
    CalcInput('dt', 'Warmer by', 30, unit: '°C', min: 0, max: 200),
    CalcInput('kind', 'Material', 0, choices: ['PLA', 'PETG', 'ABS / ASA', 'PA (nylon)', 'PC', 'Aluminium (for comparison)']),
  ], (v) {
    const cte = [68e-6, 60e-6, 90e-6, 100e-6, 70e-6, 23e-6];
    return [CalcResult('Grows', '${fx(v['len']! * v['dt']! * cte[v['kind']!.round()], 3)} mm', main: true)];
  }, how: 'growth = length × temperature rise × expansion coefficient.', tags: ['expansion', 'tolerance']),
  Calc('will_soften', 'Will it soften?', 'Filament', 'Is a material safe at a temperature (car, dishwasher, sun)?', [
    _matInput(),
    const CalcInput('t', 'Hottest it will get', 70, unit: '°C', min: -50, max: 400),
  ], (v) {
    final m = _mat(v);
    final margin = m.hdt - v['t']!;
    return [
      CalcResult('Verdict', margin >= 15 ? 'Fine' : margin >= 0 ? 'Borderline: it may creep under load' : 'It will soften', main: true),
      CalcResult('${m.name} softens at about', '${m.hdt} °C'),
      if (margin < 15)
        CalcResult('Better choices', [for (final x in materials) if (x.hdt >= v['t']! + 15 && x.difficulty <= 3) x.name].take(4).join(', ')),
    ];
  }, how: 'Compares with the material\'s rough heat deflection temperature; keep 15 °C in hand.', tags: ['car', 'heat', 'hdt']),
  Calc('extruder_preset', 'Extruder starting values', 'Klipper config', 'rotation_distance and gear_ratio for common extruders.', const [
    CalcInput('kind', 'Extruder', 0, choices: ['BMG / dual-drive 50:17', 'Voron Clockwork 2 / Stealthburner', 'LDO / Sherpa Mini', 'Orbiter 2.0']),
  ], (v) {
    const rd = ['22.6789511', '22.6789511', '22.6789511', '4.637'];
    const gr = ['50:17', '50:10', '50:10', ''];
    final i = v['kind']!.round();
    return [
      CalcResult('rotation_distance', rd[i], main: true, copy: 'rotation_distance: ${rd[i]}'),
      CalcResult('gear_ratio', gr[i].isEmpty ? 'none' : gr[i], copy: gr[i].isEmpty ? null : 'gear_ratio: ${gr[i]}'),
      const CalcResult.warn('A starting point only: calibrate with "Extruder rotation distance".'),
    ];
  }, how: 'Published starting values; every extruder needs its own calibration.', tags: ['bmg', 'orbiter', 'printer.cfg']),

  // ------------------------------------------------------------ batch 7
  Calc('percent_of', 'Percent of', 'Units', 'X% of a number.', const [
    CalcInput('p', 'Percent', 15, unit: '%', min: -1e6, max: 1e6),
    CalcInput('n', 'Of', 200, min: -1e9, max: 1e9),
  ], (v) => [
        CalcResult('Result', fmtNum(v['p']! / 100 * v['n']!, 4), main: true),
        CalcResult('Plus that', fmtNum(v['n']! * (1 + v['p']! / 100), 4)),
        CalcResult('Minus that', fmtNum(v['n']! * (1 - v['p']! / 100), 4)),
      ], how: 'p ÷ 100 × n.', tags: ['percentage']),
  Calc('combine_scales', 'Combine two scales', 'Size and fit', 'One scale for two scalings in a row.', const [
    CalcInput('a', 'First scale', 120, unit: '%', min: 0.01, max: 100000),
    CalcInput('b', 'Then', 90, unit: '%', min: 0.01, max: 100000),
  ], (v) => [
        CalcResult('Same as', _pct(v['a']! * v['b']! / 100, 2), main: true),
        CalcResult('To undo it', _pct(1e6 / (v['a']! * v['b']!), 2)),
      ], how: 'Scales multiply: 120% then 90% = 108%.', tags: ['resize']),
  Calc('hm_decimal', 'Hours and minutes to decimal', 'Units', 'For calculators that want hours.', const [
    CalcInput('h', 'Hours', 3, min: 0, max: 100000, integer: true),
    CalcInput('m', 'Minutes', 45, min: 0, max: 59, integer: true),
  ], (v) => [
        CalcResult('Hours', fx(v['h']! + v['m']! / 60, 3), main: true, copy: fx(v['h']! + v['m']! / 60, 3)),
        CalcResult('Minutes', fx(v['h']! * 60 + v['m']!, 0)),
      ], how: 'hours + minutes ÷ 60.', tags: ['time']),
  Calc('prints_per_spool', 'Prints per spool', 'Filament', 'How many copies one spool makes.', const [
    CalcInput('spool', 'Spool', 1000, unit: 'g', min: 1, max: 20000),
    CalcInput('part', 'Per print', 35, unit: 'g', min: 0.1, max: 20000),
    CalcInput('waste', 'Purge, skirt and failures', 8, unit: '%', min: 0, max: 200),
  ], (v) {
    final n = (v['spool']! / (v['part']! * (1 + v['waste']! / 100))).floor();
    return [CalcResult('Prints', '$n', main: true), CalcResult('Spare', '${fx(v['spool']! - n * v['part']! * (1 + v['waste']! / 100), 0)} g')];
  }, how: 'spool ÷ (per print × (1 + waste)), rounded down.', tags: ['batch']),
  Calc('hole_grid', 'Holes on a grid', 'Size and fit', 'Size and positions of a rectangular hole pattern.', const [
    CalcInput('nx', 'Columns', 3, min: 1, max: 50, integer: true),
    CalcInput('ny', 'Rows', 2, min: 1, max: 50, integer: true),
    CalcInput('px', 'Spacing X', 20, unit: 'mm', min: 0.1, max: 2000),
    CalcInput('py', 'Spacing Y', 15, unit: 'mm', min: 0.1, max: 2000),
  ], (v) {
    final nx = v['nx']!.round(), ny = v['ny']!.round();
    final ox = (nx - 1) * v['px']! / 2, oy = (ny - 1) * v['py']! / 2;
    final pts = [
      for (var j = 0; j < ny; j++)
        for (var i = 0; i < nx; i++) '${fx(i * v['px']! - ox, 2)}, ${fx(j * v['py']! - oy, 2)}',
    ];
    return [
      CalcResult('Pattern size', '${fx((nx - 1) * v['px']!, 1)} × ${fx((ny - 1) * v['py']!, 1)} mm (centres)', main: true),
      CalcResult('Holes', '${nx * ny}'),
      CalcResult('Positions from the centre', pts.join('\n')),
    ];
  }, how: 'Centred grid: x = i × spacing − half the width, likewise y.', tags: ['pattern', 'pegboard']),
  Calc('flow_by_weight', 'Hotend flow by weighing', 'Calibration', 'Extrude into the air, weigh it, see if the hotend kept up.', [
    const CalcInput('feed', 'Feed speed asked', 10, unit: 'mm/s', min: 0.1, max: 200),
    const CalcInput('len', 'Length asked', 100, unit: 'mm', min: 1, max: 2000),
    const CalcInput('g', 'The blob weighs', 0.29, unit: 'g', min: 0.001, max: 1000),
    _matInput(),
  ], (v) {
    final wantG = v['len']! * filamentArea(1.75) / 1000 * _mat(v).density;
    final share = v['g']! / wantG;
    return [
      CalcResult('Came out', _pct(share * 100, 0), main: true),
      CalcResult('Flow asked', '${fx(v['feed']! * filamentArea(1.75), 1)} mm³/s'),
      CalcResult('Flow reached', '${fx(v['feed']! * filamentArea(1.75) * share, 1)} mm³/s'),
      if (share < 0.95) const CalcResult.warn('Under 95%: the hotend can\'t melt this fast at this temperature.'),
    ];
  }, how: 'Expected weight = length × cross-section × density; compare with the scale.', tags: ['max volumetric']),
  Calc('preheat_cost', 'Preheat cost', 'Cost and time', 'What leaving a bed heating costs.', const [
    CalcInput('w', 'Heater power', 300, unit: 'W', min: 1, max: 5000),
    CalcInput('duty', 'Average duty once hot', 40, unit: '%', min: 1, max: 100),
    CalcInput('min', 'Time', 60, unit: 'min', min: 1, max: 10000),
    CalcInput('kwh', 'Price per kWh', 0.3, min: 0, max: 10),
  ], (v) {
    final kwh = v['w']! * v['duty']! / 100 * v['min']! / 60 / 1000;
    return [CalcResult('Cost', fx(kwh * v['kwh']!, 3), main: true), CalcResult('Energy', '${fx(kwh, 3)} kWh')];
  }, how: 'Once at temperature a heater only runs part of the time: W × duty × hours.', tags: ['idle', 'heat soak']),
  Calc('layer_when', 'When will a layer print?', 'Cost and time', 'Clock time a layer is reached, for a colour change.', const [
    CalcInput('h', 'Print time', 8, unit: 'h', min: 0.01, max: 1000),
    CalcInput('layers', 'Layers', 400, min: 2, max: 1e6, integer: true),
    CalcInput('n', 'The layer', 120, min: 1, max: 1e6, integer: true),
  ], (v) {
    need(v['n']! <= v['layers']!, 'The layer must be within the print.');
    // ponytail: layers are assumed equal; lower layers are usually bigger, so this runs early.
    final h = v['h']! * (v['n']! - 1) / v['layers']!;
    return [
      CalcResult('Reached after', _hm(h), main: true),
      CalcResult('If started now', _clock(calcNow().add(Duration(minutes: (h * 60).round())))),
      const CalcResult.warn('Assumes equal layers: wide lower layers take longer, so be there a bit early.'),
    ];
  }, how: 'time × (layer − 1) ÷ layers.', tags: ['pause', 'colour change', 'm600']),
  Calc('colour_hex', 'Colour to hex', 'Units', 'RGB to the hex code Spoolman and slicers use.', const [
    CalcInput('r', 'Red', 229, min: 0, max: 255, integer: true),
    CalcInput('g', 'Green', 57, min: 0, max: 255, integer: true),
    CalcInput('b', 'Blue', 53, min: 0, max: 255, integer: true),
  ], (v) {
    String h(String k) => v[k]!.round().toRadixString(16).padLeft(2, '0').toUpperCase();
    return [
      CalcResult('Hex', '#${h('r')}${h('g')}${h('b')}', main: true, copy: '${h('r')}${h('g')}${h('b')}'),
      CalcResult('Nearest name', colorName((v['r']!.round() << 16) | (v['g']!.round() << 8) | v['b']!.round())),
    ];
  }, how: 'Each channel as two hex digits.', tags: ['spoolman', 'rgb']),
  Calc('gram_cost', 'Cost of some grams', 'Filament', 'Quick cost of a weight of filament.', const [
    CalcInput('g', 'Weight', 85, unit: 'g', min: 0, max: 100000),
    CalcInput('price', 'Price per kg', 20, min: 0, max: 10000),
  ], (v) => [CalcResult('Cost', fx(v['g']! / 1000 * v['price']!, 2), main: true)],
      how: 'grams ÷ 1000 × price per kg.', tags: ['price']),
  Calc('turns_mm', 'Screw turns to height', 'Calibration', 'How far a bed screw moves for some turns.', const [
    CalcInput('turns', 'Turns', 0.25, min: -20, max: 20),
    CalcInput('pitch', 'Screw pitch', 0.7, unit: 'mm/turn', min: 0.1, max: 3),
  ], (v) => [
        CalcResult('Moves', '${fx(v['turns']! * v['pitch']!, 3)} mm', main: true),
        CalcResult('In degrees', '${fx(v['turns']! * 360, 0)}°'),
      ], how: 'height = turns × pitch.', tags: ['level']),
];

/// A calculator by id, or null.
/// Ids of calculators merged into another, so favourites, recents, kept
/// answers and links still open the one that does the job now.
const _mergedCalcs = {
  'in_mm': 'length_units',
  'f_to_speed': 'feedrate',
  'length_weight': 'weight_length',
  'steps_from_rd': 'rd_from_steps',
  'spool_after': 'enough',
  'price_for_margin': 'margin',
};

Calc? calcById(String id) {
  final want = _mergedCalcs[id] ?? id;
  return calculators.where((c) => c.id == want).firstOrNull;
}

/// Calculators for a search text, best matches first: title hits before
/// summary or tag hits.
/// Common searches that missed or found the wrong calculator, mapped to
/// words the right ones use.
// ponytail: grown from a probe of common searches.
const _calcSynonyms = {
  'pa': 'pressure advance',
  'nozzle size': 'nozzle',
  'heat insert': 'heat-set',
  'heat inserts': 'heat-set',
  'meters': 'weight and length',
  'metres': 'weight and length',
  'meters of filament': 'weight and length',
};

List<Calc> searchCalcs(String q, {String? category}) {
  final raw = q.trim().toLowerCase();
  final t = _calcSynonyms[raw] ?? raw;
  final hits = [
    for (final c in calculators)
      if ((category == null || c.category == category) && c.matches(t)) c,
  ];
  if (t.isEmpty) return hits;
  int score(Calc c) => c.title.toLowerCase().startsWith(t) ? 0 : c.title.toLowerCase().contains(t) ? 1 : 2;
  return hits..sort((a, b) => score(a).compareTo(score(b)));
}

/// Parses what someone typed: "1,5" and " 1.5 " both give 1.5; empty and
/// junk give null.
double? parseNumber(String s) {
  final t = s.trim().replaceAll(',', '.').replaceAll(RegExp(r'\s'), '');
  if (t.isEmpty || t == '-' || t == '.') return null;
  return double.tryParse(t);
}

/// Up to [n] other calculators that share keywords with [c] (then its
/// category), best match first.
List<Calc> relatedCalcs(Calc c, {int n = 3}) {
  final mine = {...c.tags.map((t) => t.toLowerCase())};
  int score(Calc o) =>
      o.tags.where((t) => mine.contains(t.toLowerCase())).length * 3 + (o.category == c.category ? 1 : 0);
  final others = [for (final o in calculators) if (o.id != c.id && score(o) > 1) o]
    ..sort((a, b) => score(b).compareTo(score(a)));
  return others.take(n).toList();
}

/// Like [parseNumber], but also reads another unit typed after the number
/// and converts it to [unit]: in a "mm" field "2 in", "1/2\"", "5 cm" or
/// "0.1 m"; in a "°C" field "450F" or "450 °F". Plain numbers are [unit].
double? parseWithUnit(String s, String unit) {
  final t = s.trim().toLowerCase().replaceAll(',', '.');
  if (unit == 'mm') {
    final m = RegExp(r'^(-?\d+(?:\.\d+)?)?\s*(?:(\d+)\s*/\s*(\d+))?\s*(in|inch|inches|"|cm|m|mm)$').firstMatch(t);
    if (m != null && (m[1] != null || m[2] != null)) {
      var v = double.tryParse(m[1] ?? '0') ?? 0;
      if (m[2] != null) v += int.parse(m[2]!) / math.max(1, int.parse(m[3]!));
      return switch (m[4]) { 'in' || 'inch' || 'inches' || '"' => v * 25.4, 'cm' => v * 10, 'm' => v * 1000, _ => v };
    }
  }
  if (unit == '°C') {
    final m = RegExp(r'^(-?\d+(?:\.\d+)?)\s*°?\s*([fc])$').firstMatch(t);
    if (m != null) {
      final v = double.parse(m[1]!);
      return m[2] == 'f' ? (v - 32) * 5 / 9 : v;
    }
  }
  return parseNumber(s);
}

/// The main answer of [c] with input [key] moved by each of [steps]
/// (fractions: -0.2 is 20% less), as (step, input value, answer) rows.
/// Steps the input can't take (out of range, or the same whole number) are
/// left out.
List<(double, String, String)> whatIf(Calc c, Map<String, double> v, String key,
    {List<double> steps = const [-0.2, -0.1, 0.1, 0.2]}) {
  final input = c.inputs.firstWhere((i) => i.key == key);
  final base = v[key];
  if (base == null || base == 0 || input.choices != null) return const [];
  String? mainOf(Map<String, double> vals) {
    final (r, err) = c.solve(vals);
    if (err != null) return null;
    final m = r.where((x) => x.main).firstOrNull ?? r.where((x) => !x.warn).firstOrNull;
    return m?.value;
  }
  final rows = <(double, String, String)>[];
  final seen = <double>{base};
  for (final s in steps) {
    // Whole-number inputs round to the nearest step they can take.
    final n = input.integer ? (base * (1 + s)).roundToDouble() : base * (1 + s);
    if (!seen.add(n) || input.check(n) != null) continue;
    if (mainOf({...v, key: n}) case final ans?) rows.add((n / base - 1, fmtNum(n, 4), ans));
  }
  return rows;
}

/// [text] moved [dir] steps of its last shown decimal place ("7.5" by 0.1,
/// "100" by 1; [big] makes it ten steps). Null if it isn't a plain number.
double? stepNumber(String text, int dir, {bool integer = false, bool big = false}) {
  final t = text.trim().replaceAll(',', '.');
  final v = double.tryParse(t);
  if (v == null) return null;
  final dot = t.indexOf('.');
  final decimals = integer || dot < 0 ? 0 : t.length - dot - 1;
  final step = math.pow(10, -decimals).toDouble() * (big ? 10 : 1);
  // Round to the step so 0.1 steps don't drift (0.30000000000000004).
  return double.parse((v + dir * step).toStringAsFixed(decimals));
}
