import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/tools_calc.dart';
import 'package:printer_hub/tools_materials.dart';

/// The main answer of [id] for [v] (defaults otherwise).
String main1(String id, [Map<String, double> v = const {}]) {
  final c = calcById(id)!;
  final (r, err) = c.solve({...c.defaults, ...v});
  expect(err, isNull, reason: '$id: $err');
  return r.firstWhere((x) => x.main, orElse: () => r.first).value;
}

List<CalcResult> all(String id, [Map<String, double> v = const {}]) {
  final c = calcById(id)!;
  return c.solve({...c.defaults, ...v}).$1;
}

String? err(String id, Map<String, double> v) {
  final c = calcById(id)!;
  return c.solve({...c.defaults, ...v}).$2;
}

void main() {
  test('every calculator solves its defaults, ids unique, categories known', () {
    final ids = <String>{};
    for (final c in calculators) {
      expect(ids.add(c.id), isTrue, reason: 'duplicate ${c.id}');
      expect(categories, contains(c.category), reason: c.id);
      for (final i in c.inputs) {
        expect(i.check(i.value), isNull, reason: '${c.id}.${i.key} default fails its own check');
      }
      final (r, e) = c.solve(c.defaults);
      expect(e, isNull, reason: '${c.id}: $e');
      expect(r, isNotEmpty, reason: c.id);
      expect(r.where((x) => x.main).length, lessThanOrEqualTo(1), reason: c.id);
      expect(c.how, isNotEmpty);
      expect(c.share(c.defaults), startsWith(c.title));
    }
    expect(calculators.length, greaterThanOrEqualTo(224));
  });

  test('input checks', () {
    const i = CalcInput('k', 'K', 1, min: 0, max: 10, integer: true);
    expect(i.check(-1), 'At least 0');
    expect(i.check(11), 'At most 10');
    expect(i.check(1.5), 'Whole numbers only');
    expect(i.check(double.nan), 'Enter a number');
    const c = CalcInput('c', 'C', 0, choices: ['a', 'b']);
    expect(c.check(2), 'Pick one');
    expect(calcById('rotation_distance')!.solve({'rd': 0, 'req': 100, 'act': 100}).$2, 'Fix the highlighted fields.');
  });

  test('other units typed into mm and °C fields', () {
    expect(parseWithUnit('2 in', 'mm'), closeTo(50.8, 1e-9));
    expect(parseWithUnit('1/2"', 'mm'), closeTo(12.7, 1e-9));
    expect(parseWithUnit('1 1/4in', 'mm'), closeTo(31.75, 1e-9));
    expect(parseWithUnit('5 cm', 'mm'), 50);
    expect(parseWithUnit('0,1 m', 'mm'), closeTo(100, 1e-9));
    expect(parseWithUnit('12', 'mm'), 12);
    expect(parseWithUnit('212F', '°C'), closeTo(100, 1e-9));
    expect(parseWithUnit('200 °c', '°C'), 200);
    expect(parseWithUnit('in', 'mm'), isNull);
    expect(parseWithUnit('2 in', '%'), isNull); // other fields stay plain numbers
  });

  test('numbers: parse and format', () {
    expect(parseNumber(' 1,5 '), 1.5);
    expect(parseNumber('-'), isNull);
    expect(parseNumber(''), isNull);
    expect(parseNumber('abc'), isNull);
    expect(fmtNum(1.50), '1.5');
    expect(fmtNum(2.0), '2');
    expect(fmtNum(-0.00001), '0');
    expect(fx(-0.0001, 2), '0.00');
    expect(inchFraction(0.3125), '5/16');
    expect(inchFraction(1.25), '1 1/4');
    expect(inchFraction(2), '2');
    expect(inchFraction(-0.5), '-1/2');
  });

  test('calibration maths', () {
    expect(main1('rotation_distance', {'rd': 7.5, 'req': 100, 'act': 95}), '7.1250');
    expect(all('rotation_distance', {'act': 85}).any((r) => r.warn), isTrue);
    expect(main1('extrude_mark', {'mark': 120, 'left': 25, 'req': 100, 'rd': 8}), '7.6000');
    expect(err('extrude_mark', {'mark': 20, 'left': 30}), contains('shorter'));
    expect(main1('esteps', {'es': 93, 'req': 100, 'act': 90}), '103.33');
    expect(main1('flow_wall', {'flow': 100, 'exp': 0.45, 'meas': 0.5}), '90.0%');
    expect(main1('orca_flow', {'ratio': 0.98, 'mod': -5}), '0.931');
    expect(main1('pa_tower', {'start': 0, 'step': 0.005, 'h': 12}), '0.0600');
    expect(main1('pa_lines', {'start': 0, 'step': 0.002, 'n': 16}), '0.0300');
    expect(main1('temp_tower', {'start': 230, 'step': -5, 'every': 10, 'h': 22}), '220 °C');
    expect(main1('retract_tower', {'start': 0, 'step': 0.2, 'every': 5, 'h': 12}), '0.40 mm');
    expect(main1('shrink', {'des': 100, 'got': 99.5}), '100.50%');
    expect(main1('xyz_cube', {'size': 20, 'x': 20.2}), '99.01%');
    expect(main1('z_offset', {'target': 0.2, 'meas': 0.25}), '-0.050 mm');
    expect(main1('ringing', {'speed': 100, 'n': 6, 'dist': 12}), '50.0 Hz');
    expect(main1('max_flow_test', {'start': 5, 'step': 0.5, 'h': 30}), '17.0 mm³/s');
    expect(main1('hole_comp', {'des': 10, 'got': 9.7}), '0.150 mm');
    expect(main1('elephant', {'nom': 20, 'foot': 19.8}), '0.00 mm');
    expect(all('bed_screw', {'diff': 0.175, 'pitch': 0.7})[1].value, 'about 1/4 turn');
  });

  test('skew matches a square that is really square', () {
    expect(skewFactor(141.421356, 141.421356, 100), closeTo(0, 1e-6));
    expect(skewFactor(142, 140.8, 100), isNot(closeTo(0, 1e-4)));
    expect(err('skew', {'ac': 10, 'bd': 10, 'ad': 100}), isNotNull);
  });

  test('filament maths', () {
    // 1 kg PLA 1.75 mm ≈ 335 m.
    expect(double.parse(main1('weight_length').split(' ').first), closeTo(335, 1));
    expect(double.parse(main1('weight_length', {'n': 1, 'u': 1, 'dia': 1}).split(' ').first), closeTo(7.91, 0.05));
    expect(main1('spool_left', {'gross': 1180, 'empty': 250}), '930 g');
    expect(main1('spool_left', {'gross': 100, 'empty': 250}), '0 g');
    expect(main1('enough', {'left': 150, 'need': 150, 'margin': 10}), 'No: swap spools');
    expect(main1('enough', {'left': 200, 'need': 150, 'margin': 10}), 'Yes');
    expect(main1('diameter', {'a': 1.7, 'b': 1.8, 'c': 1.75}), '1.750 mm');
    expect(all('density', {'m': 1, 'g': 2.98, 'd': 1.75})[1].value, startsWith('PLA'));
    expect(main1('spools_buy', {'per': 45, 'n': 40, 'waste': 10, 'spool': 1000}), '2');
    expect(main1('purge', {'changes': 100, 'purge': 0.5}), '50 g');
    expect(dewPoint(25, 50), closeTo(13.9, 0.2));
    expect(err('spool_od', {'od': 90, 'hub': 100}), contains('wider'));
    expect(main1('price_gram', {'price': 25, 'kg': 1, 'ship': 5}), '30.00');
  });

  test('speed and flow', () {
    expect(main1('max_speed', {'vol': 24, 'lh': 0.2, 'lw': 0.5}), '240 mm/s');
    expect(main1('flow_at_speed', {'speed': 200, 'lh': 0.2, 'lw': 0.5}), '20.0 mm³/s');
    expect(all('flow_at_speed', {'speed': 400}).any((r) => r.warn), isTrue);
    expect(main1('accel_reach', {'speed': 300, 'accel': 10000, 'len': 4}), '200 mm/s');
    expect(main1('min_layer_time', {'len': 400, 't': 8}), '50 mm/s');
    expect(main1('step_rate', {'speed': 500, 'rd': 40, 'micro': 16, 'full': 200}), '40.0 kHz');
    expect(main1('print_time_volume', {'cm3': 36, 'flow': 10}), '1 h 0 min');
  });

  test('layers', () {
    expect(main1('layers', {'h': 50, 'lh': 0.2, 'first': 0.2}), '250');
    expect(main1('layers', {'h': 10, 'lh': 0.2, 'first': 0.3}), '50');
    expect(main1('layer_at', {'z': 12.4, 'lh': 0.2, 'first': 0.2}), '62');
    expect(main1('layer_at', {'z': 0.1}), '1');
    expect(main1('z_magic', {'rd': 8, 'full': 200, 'want': 0.2}), '0.2000 mm');
    expect(main1('z_magic', {'rd': 8, 'full': 200, 'want': 0.15}), '0.1600 mm');
    expect(main1('walls', {'want': 1.2, 'lw': 0.45}), '3');
    expect(main1('shells', {'want': 0.8, 'lh': 0.2}), '4');
  });

  test('size and fit', () {
    expect(main1('scale_to', {'now': 40, 'want': 50}), '125.00%');
    expect(main1('scale_fit', {'x': 100, 'y': 50, 'z': 50, 'bx': 300, 'by': 200, 'bz': 300}), '300%');
    expect(main1('fits_diag', {'l': 300, 'w': 30, 'bx': 350, 'by': 350}), 'Fits straight');
    expect(main1('fits_diag', {'l': 420, 'w': 30, 'bx': 350, 'by': 350}), startsWith('Fits turned'));
    expect(main1('fits_diag', {'l': 600, 'w': 30, 'bx': 350, 'by': 350}), 'Too long');
    expect(main1('fit', {'nom': 8, 'kind': 2}), '8.20 mm');
    expect(main1('screw', {'m': 2}), '3.4 mm');
    expect(all('cantilever', {'t': 2, 'y': 2, 'l': 10}).any((r) => r.warn), isTrue);
    expect(main1('gear', {'mod': 1, 'z1': 20, 'z2': 40}), '30.00 mm');
    expect(main1('overhang', {'rise': 10, 'run': 10}), '45.0°');
    expect(err('overhang', {'rise': 0, 'run': 0}), isNotNull);
    expect(main1('solid_weight', {'shape': 0, 'a': 10, 'b': 10, 'c': 10}), '1.2 g');
    expect(main1('thermal_expansion', {'len': 1000, 'dt': 100, 'kind': 0}), '2.300 mm');
  });

  test('cost, time and electrics', () {
    calcNow = () => DateTime(2026, 12, 1, 20, 0);
    addTearDown(() => calcNow = DateTime.now);
    expect(main1('finish_at', {'h': 2, 'ratio': 1}), 'today 22:00');
    expect(main1('finish_at', {'h': 6, 'ratio': 1}), 'tomorrow 02:00');
    expect(main1('start_by', {'hour': 8, 'h': 9}), 'today 23:00');
    expect(main1('start_by', {'hour': 22, 'h': 4}), 'Now (too late to finish on time)');
    expect(main1('power_cost', {'w': 350, 'h': 5, 'price': 0.3}), '0.53');
    expect(main1('margin', {'cost': 6, 'n': 15}), '9.00');
    expect(main1('margin', {'cost': 6, 'n': 40, 'u': 1}), '10.00'); // was "Price for a margin"
    expect(calcById('price_for_margin')!.id, 'margin');
    expect(err('margin', {'cost': 6, 'n': 100, 'u': 1}), isNotNull);
    expect(main1('batch', {'need': 100, 'per': 12, 'h': 4, 'swap': 0, 'printers': 1}), '36 h 0 min');
    expect(main1('ohm', {'v': 24, 'r': 12}), '2.000 A');
    expect(main1('heater_swap', {'w': 40, 'rated': 24, 'use': 12}), '10.0 W');
    expect(main1('psu', {'bed': 300, 'hot': 60, 'motors': 5, 'extra': 30}), '550 W');
    expect(main1('wire_size', {'a': 4}), '22 AWG');
    expect(err('wire_size', {'a': 50}), contains('23 A'));
    expect(main1('ups', {'wh': 300, 'w': 150, 'eff': 100}), '120 min');
  });

  test('klipper helpers', () {
    expect(main1('rd_from_steps', {'n': 80, 'full': 200, 'micro': 16}), '40.0000');
    expect(main1('rd_belt', {'pitch': 2, 'teeth': 20}), '40.000');
    expect(main1('rd_screw', {'pitch': 2, 'starts': 4}), '8.000');
    expect(main1('mesh_area', {'bx': 350, 'by': 350, 'ox': -20, 'oy': 10, 'margin': 10}), '10, 20');
    expect(err('mesh_area', {'margin': 200}), isNotNull);
    expect(main1('mesh_points', {'w': 320, 'd': 320, 'gap': 40}), '9, 9');
    expect(main1('belt_len', {'c': 150, 'teeth': 20, 'pitch': 2}), '170 teeth (340 mm)');
  });

  test('units', () {
    expect(main1('length_units', {'n': 1, 'u': 3}), '25.400 mm');
    expect(calcById('in_mm')!.id, 'length_units'); // merged: the old id still opens it
    expect(main1('temp_units', {'n': 100}), '212.0 °F');
    expect(main1('feedrate', {'n': 150}), 'F9000');
    expect(main1('feedrate', {'n': 9000, 'u': 1}), '150.0 mm/s');
    expect(calcById('f_to_speed')!.id, 'feedrate');
    expect(main1('weight_units', {'g': 453.592}), '16.00 oz');
  });

  test('batch 2', () {
    calcNow = () => DateTime(2026, 12, 1, 10, 0);
    addTearDown(() => calcNow = DateTime.now);
    expect(main1('start_settings', {'mat': 0}), '210 °C');
    expect(main1('dry_plan', {'mat': 9}), '65 °C'); // PETG
    expect(all('dry_plan', {'mat': 9, 'n': 2})[1].value, '5 h');
    expect(main1('cold_pull', {'kind': 0}), '90 °C, then pull');
    expect(main1('spool_runtime', {'g': 124, 'flow': 10, 'mat': 0}), '2 h 47 min');
    expect(main1('stock_weeks', {'kg': 3, 'use': 1000}), '3.0 weeks');
    expect(main1('spool_compare', {'p1': 20, 'k1': 1, 'p2': 45, 'k2': 3}), 'Spool B');
    expect(main1('failure_cost', {'n': 10, 'fail': 10, 'g': 100, 'h': 0, 'price': 20}), '2.00');
    expect(main1('hourly_cost', {'flow': 0, 'w': 1000, 'kwh': 0.5, 'wear': 0.5}), '1.00');
    expect(main1('night_rate', {'day': 0.3, 'night': 0.1, 'h': 100, 'w': 500}), '10.00');
    expect(main1('yearly_energy', {'h': 0, 'idle': 10, 'kwh': 1}), '87.36');
    expect(main1('shipping_weight', {'l': 50, 'w': 40, 'h': 30, 'kg': 1, 'div': 5000}), '12.00 kg');
    expect(main1('speed_change', {'h': 4, 'share': 50, 'old': 100, 'new': 200}), '3 h 0 min');
    expect(all('retract_time', {'n': 1000, 'len': 1, 'speed': 40, 'hop': 0, 'zs': 10})[1].value, '50 ms');
    expect(main1('nozzle_swap', {'h': 10, 'lw0': 0.4, 'lh0': 0.2, 'lw1': 0.8, 'lh1': 0.2}), '5 h 0 min');
    expect(main1('cyl_capacity', {'d': 100, 'h': 100}), '785 ml');
    expect(main1('scale_weight', {'s': 200, 'g': 10}), '80 g');
    expect(main1('arc_radius', {'c': 40, 'h': 10}), '25.00 mm');
    expect(all('bolt_circle', {'pcd': 20, 'n': 4, 'start': 0})[1].value, '1: 10.00, 0.00\n2: 0.00, 10.00\n3: -10.00, 0.00\n4: 0.00, -10.00');
    expect(main1('polygon', {'af': 10, 'n': 6}), '11.547 mm');
    expect(main1('bearing', {'b': 3}), '22.10 mm');
    expect(all('magnet', {'top': 5, 'lh': 0.2, 'first': 0.2})[1].value, '26 (Z 5.00)');
    expect(main1('bolt_length', {'stack': 12, 'm': 2, 'nut': 0}), 'M3 × 16 mm');
    expect(err('bolt_length', {'stack': 200}), contains('threaded rod'));
    expect(main1('extrude_cross', {'nz': 0.4, 'w': 1.2, 'h': 0.4}), 'OK');
    expect(main1('extrude_cross', {'nz': 0.4, 'w': 2, 'h': 0.5}), 'Too thick: Klipper will stop it');
    expect(all('extrude_only', {'len': 80})[2].value, 'max_extrude_only_distance: 100');
    expect(main1('z_speed', {'rpm': 600, 'lead': 8}), '80.0 mm/s');
    expect(main1('heat_time', {'w': 100, 'g': 100, 'dt': 100, 'kind': 0}), '1.5 min');
    expect(main1('thermistor', {'r': 100000, 'r0': 100000, 'beta': 3950}), '25.0 °C');
    expect(double.parse(main1('thermistor', {'r': 1000}).split(' ').first), closeTo(184, 1));
    expect(main1('led_resistor', {'v': 24, 'vf': 2, 'ma': 10}), '2200 Ω');
    expect(err('led_resistor', {'v': 2, 'vf': 3}), isNotNull);
    expect(main1('divider', {'v': 10, 'r1': 1000, 'r2': 1000}), '5.000 V');
    expect(main1('mains', {'w': 2300, 'v': 230}), '10.00 A');
    expect(main1('torque_units', {'n': 1}), '100.0');
    expect(all('angle_units', {'deg': 90})[1].value, 'vertical');
    expect(main1('density_units', {'d': 1.24}), '1240');
    expect(main1('time_units', {'s': 3725}), '1:02:05');
    expect(main1('pct_change', {'a': 80, 'b': 100}), '25.0%');
    expect(err('pct_change', {'a': 0}), isNotNull);
  });

  test('batch 3', () {
    expect(main1('plan_temp_tower', {'hot': 240, 'cool': 200, 'step': 5, 'block': 10}), '9');
    expect(err('plan_temp_tower', {'hot': 200, 'cool': 240}), isNotNull);
    expect(main1('plan_pa_tower', {'start': 0, 'end': 0.1, 'h': 40}), '0.00250');
    expect(all('bed_flatness', {'lo': -0.3, 'hi': 0.4})[1].value, 'Warped: level, then shim or replace');
    expect(main1('cm3_length', {'cm3': 2.405, 'dia': 0}), '1.00 m');
    expect(main1('cost_cm3', {'price': 20, 'mat': 0}), '0.0248');
    expect(main1('speed_table', {'flow': 18, 'lw': 0.45}), '200 mm/s');
    expect(main1('avg_flow', {'m': 10, 'h': 1}), '6.68 mm³/s');
    expect(main1('axis_max_speed', {'rpm': 600, 'rd': 40}), '400 mm/s');
    expect(main1('jerk_jd', {'jerk': 10, 'accel': 1000}), '0.0400 mm');
    expect(main1('cruise_ratio', {'accel': 10000, 'decel': 5000}), '0.50');
    expect(main1('top_for_infill', {'infill': 5, 'lh': 0.2}), '6');
    expect(main1('width_pct', {'nz': 0.4, 'n': 112.5}), '0.450 mm');
    expect(main1('width_pct', {'nz': 0.4, 'n': 0.45}), '112.5%');
    expect(main1('raft_lift', {'n': 3, 'lh': 0.25, 'gap': 0.2}), '0.95 mm');
    expect(main1('stack', {'n': 4, 'tol': 0.1}), '± 0.200 mm');
    expect(main1('countersink', {'head': 6, 'hole': 3.4}), '1.40 mm');
    expect(main1('box', {'x': 80, 'y': 50, 'z': 30, 'wall': 2, 'gap': 0.5}), '85.0 × 55.0 × 32.5 mm');
    expect(main1('frustum', {'d1': 20, 'd2': 20, 'h': 10, 'mat': 0}), '3.14 cm³ (3 ml)');
    expect(err('tube', {'od': 10, 'id': 12}), isNotNull);
    expect(main1('aspect', {'w': 100, 'h': 50, 'nw': 200}), '100.00 mm');
    expect(main1('gridfinity', {'x': 2, 'y': 1, 'u': 6}), '83.5 × 41.5 mm');
    expect(main1('vat', {'p': 100, 'rate': 5}), '105.00');
    expect(main1('farm', {'n': 1, 'h': 10, 'up': 100, 'job': 7}), '10');
    expect(main1('setup_cost', {'setup': 60, 'rate': 20, 'each': 1, 'n': 20}), '2.00');
    expect(main1('break_even', {'fixed': 100, 'price': 15, 'cost': 5}), '10');
    expect(main1('heater_check', {'w': 60, 'v': 24, 'r': 9.4}), 'OK');
    expect(main1('heater_check', {'w': 60, 'v': 24, 'r': 0.1}), 'Shorted');
    expect(main1('heater_check', {'w': 60, 'v': 24, 'r': 5000}), 'Open (broken)');
    expect(main1('pwm_v', {'v': 24, 'd': 25}), '6.00 V');
    expect(main1('fuse', {'a': 6}), '7.5 A');
    expect(main1('fuse', {'a': 7}), '10 A');
    expect(main1('awg_info', {'awg': 3}), '0.52 mm²');
    expect(main1('length_units', {'n': 254}), '10.0000 in');
    expect(main1('area_units', {'mm2': 645.16}), '6.45');
    expect(main1('led_resistor', {'v': 5, 'vf': 2, 'ma': 20}), '150 Ω');
  });

  test('regression: heights on a layer line give the same layer whatever the float noise', () {
    // 1.8 / 0.2 = 8.999999999999998 and 3.8 / 0.2 = 19.000000000000004.
    expect(layerHolding(2.0, 0.2, 0.2), 10);
    expect(layerHolding(4.0, 0.2, 0.2), 20);
    expect(layerHolding(4.01, 0.2, 0.2), 21);
    expect(layerStartingAt(2.0, 0.2, 0.2), 11);
    expect(layerStartingAt(4.0, 0.2, 0.2), 21);
    expect(layerStartingAt(0.1, 0.2, 0.2), 2);
    expect(layerBottom(11, 0.2, 0.2), closeTo(2.0, 1e-9));
    expect(all('layer_at', {'z': 2, 'lh': 0.2, 'first': 0.2})[2].value, 'Pause before layer 11 (starts at Z 2.00)');
  });

  test('batch 4', () {
    expect(main1('axis_check', {'rd': 40, 'req': 100, 'act': 99}), '39.6000');
    expect(main1('rd_from_steps', {'n': 40, 'u': 1, 'full': 200, 'micro': 16}), '80.000');
    expect(main1('flow_weight', {'exp': 10, 'got': 10.5, 'flow': 1}), '0.952');
    expect(main1('weight_infill', {'cm3': 10, 'cm2': 10, 'wall': 10, 'infill': 0, 'mat': 0}), '12 g');
    expect(main1('colour_heights', {'lh': 0.2, 'first': 0.2, 'a': 4, 'b': 2, 'c': 0, 'd': 0}), '11, 21');
    expect(err('colour_heights', {'a': 0, 'b': 0, 'c': 0, 'd': 0}), isNotNull);
    expect(all('layer_time', {'len': 300, 'speed': 100, 'min': 6})[1].value, 'Slowed to 50 mm/s');
    expect(main1('exact_layers', {'h': 10.2, 'first': 0.2, 'lh': 0.3}), '0.3030 mm');
    expect(main1('variable_layers', {'h': 60, 'fine': 0.1, 'coarse': 0.3, 'share': 0}), '200 instead of 600');
    expect(main1('tap_drill', {'m': 2}), '2.50 mm');
    expect(main1('hollow_box', {'x': 10, 'y': 10, 'z': 10, 't': 1, 'open': 0, 'mat': 0}), '0.6 g');
    expect(err('hollow_box', {'t': 50}), isNotNull);
    expect(main1('shrink_material', {'kind': 2}), '100.70%');
    expect(all('unit_mixup', {'got': 2, 'want': 50.8})[1].value, 'The file is in inches');
    expect(all('unit_mixup', {'got': 2, 'want': 7})[1].value, 'Not a standard unit mix-up');
    expect(main1('diagonal', {'x': 3, 'y': 4, 'z': 0}), '5.0 mm');
    expect(main1('circle', {'d': 10}), '31.42 mm');
    expect(main1('deadline', {'need': 100, 'per': 10, 'h': 5, 'printers': 1, 'hours': 20, 'days': 2}), 'No');
    expect(main1('utilisation', {'h': 84}), '50%');
    expect(main1('budget', {'money': 40, 'price': 20, 'gph': 25}), '2.0 kg a month');
    expect(all('heater_current', {'w': 300, 'v': 24, 'limit': 10}).any((r) => r.warn), isTrue);
    expect(main1('ssr_heat', {'w': 690, 'v': 230}), '3.6 W');
    expect(main1('torque_accel', {'kg': 1, 'a': 10000, 'teeth': 20, 'pitch': 2, 'motor': 1}), '0.064 N·m');
  });

  test('batch 5', () {
    calcNow = () => DateTime(2026, 12, 1, 10, 0);
    addTearDown(() => calcNow = DateTime.now);
    expect(main1('copies_plate', {'x': 40, 'y': 25, 'gap': 5, 'bx': 100, 'by': 100, 'margin': 0}), '6');
    expect(main1('plate_use', {'area': 12250, 'bx': 350, 'by': 350}), '10.0%');
    expect(main1('stair_step', {'angle': 45, 'lh': 0.2}), '0.20 mm wide');
    expect(main1('nozzle_detail', {'feat': 0.3, 'nz': 0.4}), 'Too fine for this nozzle');
    expect(main1('paint', {'cm2': 10000, 'coats': 1, 'cover': 10}), '100.0 ml');
    expect(main1('epoxy_coat', {'cm2': 100, 't': 1, 'waste': 0}), '10.0 ml');
    expect(main1('insert_temp', {'kind': 0}), '200–220 °C');
    expect(all('belt_two', {'c': 60, 't1': 20, 't2': 20, 'pitch': 2})[1].value, '160.0 mm');
    expect(double.parse(main1('bracket_bend', {'kg': 1, 'l': 100, 'w': 20, 't': 6, 'kind': 0}).split(' ').first), closeTo(2.60, 0.01));
    expect(main1('will_hold', {'w': 10, 't': 4, 'kind': 0, 'dir': 0, 'sf': 1}), '203.9 kg');
    expect(main1('dried_water', {'before': 1010, 'after': 1000, 'empty': 0}), '10.0 g · 1.00%');
    expect(err('dried_water', {'before': 1000, 'after': 1010}), isNotNull);
    expect(main1('dry_cost', {'w': 100, 'h': 10, 'kwh': 0.5}), '0.50');
    expect(main1('air_changes', {'x': 1000, 'y': 1000, 'z': 1000, 'flow': 10}), '10 per hour');
    expect(main1('stl_size', {'n': 1000}), '49 KB');
    expect(main1('timelapse', {'layers': 300, 'fps': 30, 'hold': 0}), '10.0 s');
    expect(main1('upload_time', {'mb': 10, 'mbit': 8}), '10 s');
    expect(main1('time_left_progress', {'h': 2, 'p': 50}), '2 h 0 min');
    expect(main1('wear_part', {'price': 100, 'life': 100, 'h': 2}), '2.000');
    expect(main1('co2', {'kwh': 10, 'factor': 0.5}), '5.00 kg');
    expect(main1('rpm_for_speed', {'speed': 400, 'rd': 40}), '600 rpm');
    expect(main1('boss', {'m': 2, 'kind': 0}), '7.5 mm');
    expect(main1('infill_change', {'g': 100, 'a': 20, 'b': 40, 'shell': 50}), '150 g');
    expect(all('screw', {'m': 2}).any((r) => r.label == 'Hex key (socket head)' && r.value == '2.5 mm'), isTrue);
  });

  test('batch 6', () {
    expect(main1('purge_line', {'mm3': 30, 'w': 1, 'h': 0.3}), '100 mm');
    expect(all('gear_module', {'od': 22, 'z': 20})[1].value, '1');
    expect(main1('thread_id', {'d': 2.95, 'len': 5, 'n': 10}), 'M3');
    expect(all('thread_id', {'d': 2.95, 'len': 5, 'n': 10})[2].value, 'Standard coarse (0.5 mm)');
    expect(main1('sphere', {'d': 20}), '4.19 cm³');
    expect(main1('cyl_surface', {'d': 10, 'h': 10, 'ends': 0}), '3.1 cm²');
    expect(main1('kwh_price', {'bill': 90, 'kwh': 300}), '0.300');
    expect(main1('avg_power', {'wh': 1200, 'h': 4}), '300 W');
    expect(main1('fan_rpm', {'hz': 100, 'ppr': 2}), '3000 rpm');
    expect(main1('adc_volts', {'raw': 4095, 'bits': 12, 'ref': 3.3}), '3.300 V');
    expect(err('adc_volts', {'raw': 5000, 'bits': 12}), isNotNull);
    expect(all('camera_fov', {'d': 100, 'fov': 90, 'bed': 200})[1].value, '100 mm');
    expect(main1('timelapse_interval', {'h': 1, 'video': 10, 'fps': 30}), '12.0 s');
    expect(main1('storage', {'gb': 1, 'mb': 1}), '1024');
    expect(double.parse(main1('abs_humidity', {'t': 25, 'rh': 100}).split(' ').first), closeTo(23.0, 0.3));
    expect(main1('shim', {'low': 0.18, 'tape': 0.06}), '3');
    expect(main1('retract_volume', {'len': 1, 'd': 1.75}), '2.41 mm³');
    expect(main1('o_ring', {'cs': 2}), '1.50 mm');
    expect(main1('part_growth', {'len': 1000, 'dt': 10, 'kind': 0}), '0.680 mm');
    expect(main1('will_soften', {'mat': 0, 't': 70}), 'It will soften');
    expect(all('will_soften', {'mat': 0, 't': 70}).last.value, contains('ASA'));
    expect(main1('extruder_preset', {'kind': 3}), '4.637');
  });

  test('batch 7', () {
    calcNow = () => DateTime(2026, 12, 1, 10, 0);
    addTearDown(() => calcNow = DateTime.now);
    expect(main1('percent_of', {'p': 15, 'n': 200}), '30');
    expect(main1('combine_scales', {'a': 120, 'b': 90}), '108.00%');
    expect(main1('hm_decimal', {'h': 3, 'm': 45}), '3.750');
    // "Spool after this print" is merged into "Enough filament?".
    final after = all('enough', {'left': 640, 'need': 180, 'margin': 0, 'next': 60});
    expect(after.firstWhere((r) => r.label == 'Left after the print').value, '460 g');
    expect(after.firstWhere((r) => r.label == 'Typical prints after that').value, '7');
    expect(main1('enough', {'left': 100, 'need': 180}), 'No: swap spools');
    expect(calcById('spool_after')!.id, 'enough');
    expect(main1('prints_per_spool', {'spool': 1000, 'part': 50, 'waste': 0}), '20');
    expect(all('hole_grid', {'nx': 2, 'ny': 1, 'px': 20, 'py': 10})[2].value, '-10.00, 0.00\n10.00, 0.00');
    expect(main1('flow_by_weight', {'feed': 10, 'len': 100, 'g': 0.2982, 'mat': 0}), '100%');
    expect(main1('preheat_cost', {'w': 1000, 'duty': 50, 'min': 60, 'kwh': 1}), '0.500');
    expect(main1('layer_when', {'h': 10, 'layers': 100, 'n': 51}), '5 h 0 min');
    expect(main1('colour_hex', {'r': 255, 'g': 0, 'b': 0}), '#FF0000');
    expect(all('colour_hex', {'r': 0, 'g': 0, 'b': 0})[1].value, 'black');
    expect(main1('gram_cost', {'g': 500, 'price': 20}), '10.00');
    expect(main1('turns_mm', {'turns': 0.5, 'pitch': 0.7}), '0.350 mm');
  });

  test('related calculators', () {
    final rel = relatedCalcs(calcById('rotation_distance')!).map((c) => c.id);
    expect(rel, contains('extrude_mark')); // shares "extruder"
    expect(rel, isNot(contains('rotation_distance')));
    expect(relatedCalcs(calcById('rotation_distance')!).length, lessThanOrEqualTo(3));
  });

  test('search ranks title hits first and filters by category', () {
    expect(searchCalcs('flow').first.title.toLowerCase(), contains('flow'));
    expect(searchCalcs('', category: 'Units').every((c) => c.category == 'Units'), isTrue);
    expect(searchCalcs('esteps').map((c) => c.id), contains('rotation_distance'));
    expect(searchCalcs('zzzz'), isEmpty);
  });

  test('help me choose', () {
    final car = chooseMaterials(heat: 70, outdoor: true, enclosed: true).map((m) => m.name);
    expect(car, contains('ASA'));
    expect(car, isNot(contains('PLA')));
    expect(chooseMaterials(heat: 70, outdoor: true, enclosed: false).map((m) => m.name), isNot(contains('ASA')));
    expect(chooseMaterials(flexible: true).every((m) => m.flexible), isTrue);
    expect(chooseMaterials(heat: 30, maxDifficulty: 1).first.difficulty, 1);
    expect(chooseMaterials(heat: 500), isEmpty);
  });

  test('materials', () {
    expect(findMaterial('Generic PLA-CF @K2')!.name, 'PLA-CF');
    expect(findMaterial('petg')!.name, 'PETG');
    expect(findMaterial('Hyper PLA')!.name, 'PLA');
    expect(findMaterial('PA12-CF')!.family, 'PA');
    expect(findMaterial(''), isNull);
    expect(searchMaterials('', abrasive: true).every((m) => m.abrasive), isTrue);
    expect(searchMaterials('outdoor').map((m) => m.name), contains('ASA'));
    final abs = findMaterial('ABS')!;
    expect(materialChecks(abs, enclosed: false, hardenedNozzle: false, cfs: true), isNotEmpty);
    final tpu = findMaterial('TPU 95A')!;
    expect(materialChecks(tpu, enclosed: true, hardenedNozzle: true, cfs: true).join(), contains('CFS'));
    expect(compareMaterials(abs, tpu).length, 13);
    expect(metresOf(findMaterial('PLA')!, 1000), closeTo(335, 1));
    expect(materialSummary(abs), contains('chamber 50 °C'));
    for (final m in materials) {
      expect(m.nozzle.$1, lessThan(m.nozzle.$2), reason: m.name);
      expect(m.bed.$1, lessThanOrEqualTo(m.bed.$2), reason: m.name);
      expect(m.density, inInclusiveRange(0.8, 4), reason: m.name);
    }
  });
}
