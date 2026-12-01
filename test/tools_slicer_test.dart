import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:printer_hub/slicer.dart';

SliceOption opt(String key) => [for (final g in sliceGroups) ...g.$3].firstWhere((o) => o.key == key);

void main() {
  test('every slice option is one the bridge slicer accepts', () {
    // Keys of SETTINGS in slicer/server.py (plus the app's two shorthands).
    const server = {
      'layer_height', 'initial_layer_print_height', 'wall_loops', 'top_shell_layers', 'bottom_shell_layers',
      'sparse_infill_density', 'sparse_infill_pattern', 'support_threshold_angle', 'support_on_build_plate_only',
      'brim_type', 'brim_width', 'outer_wall_speed', 'top_surface_speed', 'seam_position', 'ironing_type',
      'nozzle_temperature', 'bed_temperature', 'filament_flow_ratio', 'fan_max_speed', 'fan_min_speed',
      'support', 'inner_speed',
      'line_width', 'wall_generator', 'only_one_wall_top', 'detect_thin_wall', 'top_surface_pattern', 'spiral_mode',
      'fuzzy_skin', 'fuzzy_skin_thickness', 'support_top_z_distance', 'raft_layers', 'skirt_loops',
      'enable_prime_tower', 'initial_layer_speed', 'travel_speed', 'bridge_speed', 'gap_infill_speed',
      'ironing_speed', 'default_acceleration', 'enable_overhang_speed', 'enable_arc_fitting',
      'elefant_foot_compensation', 'xy_hole_compensation', 'xy_contour_compensation', 'infill_wall_overlap',
      'slow_down_layer_time', 'close_fan_the_first_x_layers', 'overhang_fan_speed', 'filament_retraction_length',
      'filament_max_volumetric_speed',
    };
    for (final g in sliceGroups) {
      for (final o in g.$3) {
        expect(server, contains(o.key), reason: o.key);
      }
    }
  });

  test('range checks with units, whole numbers, decimal comma', () {
    expect(sliceOptionError(opt('layer_height'), ''), isNull);
    expect(sliceOptionError(opt('layer_height'), '0,2'), isNull);
    expect(sliceOptionError(opt('layer_height'), '2'), 'Between 0.04 and 0.6 mm');
    expect(sliceOptionError(opt('layer_height'), 'abc'), 'A number');
    expect(sliceOptionError(opt('wall_loops'), '2.5'), 'Whole number');
    expect(sliceOptionError(opt('wall_loops'), '3'), isNull);
    expect(sliceOptionError(opt('sparse_infill_density'), '150'), 'Between 0 and 100 %');
    expect(sliceOptionError(opt('nozzle_temperature'), '400'), 'Between 150 and 350 °C');
  });

  test('negative compensation is allowed only where the range allows it', () {
    expect(sliceOptionError(opt('xy_hole_compensation'), '-0,1'), isNull);
    expect(sliceOptionError(opt('brim_width'), '-1'), 'Between 0 and 50 mm');
    final j = jsonDecode(settingsJson({'infill_wall_overlap': '20'}, tool: 0, tools: 1)!) as Map;
    expect(j['process'], {'infill_wall_overlap': '20%'});
  });

  test('settings that clash are pointed out', () {
    expect(sliceWarnings({'spiral_mode': '1', 'wall_loops': '3'}).join(), contains('Vase mode'));
    expect(sliceWarnings({'enable_arc_fitting': '1'}).join(), contains('gcode_arcs'));
    expect(sliceWarnings({'travel_speed': '100', 'outer_wall_speed': '200'}).join(), contains('stringing'));
    expect(sliceWarnings({}), isEmpty);
    expect(sliceWarnings({'fan_min_speed': '80', 'fan_max_speed': '50'}).single, contains('above max'));
    expect(sliceWarnings({'support': 'off', 'support_threshold_angle': '40'}).single, contains('supports are off'));
    expect(sliceWarnings({'sparse_infill_density': '5'}).single, contains('Lightning'));
    expect(sliceWarnings({'sparse_infill_density': '5', 'sparse_infill_pattern': 'lightning'}), isEmpty);
  });

  test('new options go to the right preset', () {
    final j = jsonDecode(settingsJson({'fan_max_speed': '60', 'top_shell_layers': '5', 'seam_position': 'back'},
        tool: 0, tools: 1)!) as Map;
    expect(j['process'], {'top_shell_layers': '5', 'seam_position': 'back'});
    expect(j['filaments'], [
      {'fan_max_speed': '60'}
    ]);
  });
}
