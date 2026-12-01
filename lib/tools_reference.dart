// Reference content for the Tools screens: a print problem guide and a
// G-code / Klipper command dictionary. Pure data, searched by the UI.

class Problem {
  final String title, looks;
  final List<String> causes, fixes;

  /// Calculator ids (tools_calc.dart) that help with it.
  final List<String> calcs;
  final List<String> words;
  const Problem(this.title, this.looks, this.causes, this.fixes, {this.calcs = const [], this.words = const []});

  bool matches(String q) {
    final t = q.trim().toLowerCase();
    if (t.isEmpty) return true;
    return [title, looks, ...words, ...causes, ...fixes].any((s) => s.toLowerCase().contains(t));
  }
}

const problems = <Problem>[
  Problem('First layer won\'t stick', 'Lines curl up, get dragged around, or the print comes loose early.', [
    'Nozzle too far from the bed',
    'Dirty build plate (fingerprints, oil)',
    'Bed too cold for the material',
    'First layer too fast',
    'Smooth PEI with PETG / TPU (too much grip) or PLA on glass (too little)',
  ], [
    'Lower Z offset in small steps (0.02 mm) until lines squish slightly',
    'Wash the plate with dish soap and hot water; wipe with IPA between prints',
    'Raise the bed 5 °C',
    'Slow the first layer to 30–50 mm/s',
    'Add a brim for small or pointy parts',
  ], calcs: ['z_offset', 'elephant'], words: ['adhesion', 'bed adhesion', 'not sticking', 'detach']),
  Problem('Warping', 'Corners lift off the bed as the part cools.', [
    'Material shrinks as it cools (ABS, ASA, PA, PC)',
    'Drafts or an open enclosure',
    'Bed too cold',
    'Too much part cooling for the material',
  ], [
    'Print ABS/ASA/PA/PC in a closed, preheated chamber (soak 10–15 minutes)',
    'Use a brim of 5–10 mm, or mouse ears on corners',
    'Turn the part fan down or off for the first layers',
    'Raise the bed temperature to the top of the material\'s range',
    'Round sharp corners in the model',
  ], calcs: ['tall_part'], words: ['lifting', 'curling', 'corners']),
  Problem('Stringing', 'Thin hairs between parts of the print.', [
    'Wet filament',
    'Nozzle too hot',
    'Retraction too short or too slow',
    'Long, slow travel moves over open space',
  ], [
    'Dry the filament (Materials shows how long and how hot)',
    'Lower the nozzle 5 °C at a time',
    'Run a retraction tower; raise retraction in 0.2 mm steps',
    'Turn on "Avoid crossing walls" / "Only retract when crossing perimeters" off',
    'Use travel speed of 200 mm/s or more',
  ], calcs: ['retract_tower', 'temp_tower', 'dew'], words: ['hairs', 'cobwebs', 'oozing']),
  Problem('Under-extrusion', 'Gaps between lines, thin weak walls, missing layers.', [
    'Partial clog or worn nozzle',
    'Printing faster than the hotend can melt',
    'Extruder slipping or grinding the filament',
    'Wrong filament diameter or flow',
    'Tangled spool or a tight filament path',
  ], [
    'Do a cold pull or replace the nozzle',
    'Check the flow limit: slow down or print hotter',
    'Calibrate rotation_distance and check the extruder tension',
    'Run a flow test and set the flow ratio',
    'Make sure the spool turns freely',
  ], calcs: ['flow_at_speed', 'rotation_distance', 'flow_wall', 'diameter'], words: ['gaps', 'weak', 'thin walls']),
  Problem('Over-extrusion', 'Blobs, rough top surfaces, parts too big, nozzle dragging.', [
    'Flow ratio too high',
    'rotation_distance wrong',
    'Filament thicker than set',
  ], [
    'Run the flow test and lower the flow ratio',
    'Calibrate rotation_distance',
    'Measure the filament diameter and set it in the slicer',
  ], calcs: ['flow_wall', 'orca_flow', 'rotation_distance', 'diameter'], words: ['blobs', 'too much']),
  Problem('Clogged nozzle', 'Nothing comes out, or the extruder clicks.', [
    'Heat creep (PLA in a hot, closed chamber)',
    'Debris or burnt plastic in the nozzle',
    'Abrasive filament through a too-small nozzle',
    'Nozzle too close to the bed on the first layer',
  ], [
    'Open the lid for PLA and check the hotend fan spins',
    'Heat up and do a cold pull, or swap the nozzle',
    'Use 0.6 mm hardened nozzles for CF/GF/glow',
    'Raise Z offset slightly',
  ], words: ['jam', 'clicking', 'no extrusion', 'heat creep']),
  Problem('Layer shift', 'Layers suddenly move sideways.', [
    'Nozzle hit a curled-up part',
    'Belts loose or a pulley set screw loose',
    'Acceleration or speed too high for the motors',
    'Motor current too low or drivers overheating',
  ], [
    'Fix warping and turn on Z hop',
    'Check belt tension and pulley grub screws',
    'Lower acceleration; run input shaper calibration',
    'Check run_current and driver cooling',
  ], calcs: ['tmc_current', 'accel_reach'], words: ['shifted', 'offset layers', 'skipped steps']),
  Problem('Ghosting / ringing', 'Ripples after sharp corners and edges.', [
    'Frame resonance at high acceleration',
    'Loose belts or frame',
    'Input shaper not tuned',
  ], [
    'Run input shaper calibration (accelerometer) or a ringing tower',
    'Tighten belts and frame screws',
    'Lower acceleration for outer walls',
  ], calcs: ['ringing', 'accel_reach'], words: ['echo', 'ripples', 'input shaper', 'resonance']),
  Problem('Elephant foot', 'The bottom layers bulge out.', [
    'Nozzle too close on the first layer',
    'Bed too hot, so the lower layers sag',
    'Heavy part pressing down soft lower layers',
  ], [
    'Raise Z offset a little',
    'Lower the bed 5 °C after the first layers',
    'Set elephant foot compensation in the slicer',
  ], calcs: ['elephant', 'z_offset'], words: ['bulge', 'first layers wide']),
  Problem('Pillowing', 'Bumps or holes in top surfaces.', [
    'Too few top layers',
    'Not enough cooling on top layers',
    'Low infill under large flat tops',
  ], [
    'Use at least 0.8–1 mm of top skin',
    'More fan on top surfaces',
    'Raise infill or use "top surface" density settings',
  ], calcs: ['shells'], words: ['holes in top', 'top surface']),
  Problem('Gaps in top or between walls', 'Small gaps where infill meets walls.', [
    'Infill/wall overlap too low',
    'Under-extrusion at speed',
    'Pressure advance too high',
  ], [
    'Raise infill/wall overlap to 15–25%',
    'Check the flow limit at your speeds',
    'Run a pressure advance test',
  ], calcs: ['pa_tower', 'flow_at_speed']),
  Problem('Bulging corners / blobs at corners', 'Corners stick out; lines thicker where the head slows.', [
    'Pressure advance too low or off',
    'Too slow square corner velocity with high flow',
  ], [
    'Run a pressure advance tower and set it',
    'Lower outer wall speed',
  ], calcs: ['pa_tower', 'pa_lines'], words: ['corners', 'pressure advance']),
  Problem('Z seam zits', 'A line of blobs where each layer starts.', [
    'Seam placed on a visible face',
    'Pressure advance not tuned',
    'Retraction too long',
  ], [
    'Set seam position to "Back" or "Aligned" and hide it on an edge',
    'Tune pressure advance',
    'Turn on wipe on retract / scarf seam',
  ], calcs: ['pa_tower'], words: ['seam', 'zits', 'blobs']),
  Problem('Poor overhangs', 'Droopy, curly undersides on overhangs.', [
    'Not enough cooling',
    'Too hot',
    'Too fast on overhangs',
    'Angle past 50–60°',
  ], [
    'Full fan for overhangs, slower overhang speed',
    'Lower the nozzle 5–10 °C',
    'Add support for angles over 60°',
  ], calcs: ['overhang'], words: ['overhang', 'droop', 'curl']),
  Problem('Supports hard to remove', 'Supports fuse to the part.', [
    'Top Z distance too small',
    'Interface too dense',
    'Printing too hot',
  ], [
    'Use a top Z distance of one layer height (0.2 mm)',
    'Lower interface density or use a support material (PVA, "Support for PLA")',
    'Try tree supports',
  ], words: ['support', 'scars']),
  Problem('Weak layers / splitting', 'Parts snap between layers.', [
    'Too cold',
    'Too much cooling',
    'Wet filament',
    'Layer height too big for the nozzle',
  ], [
    'Print hotter (top of the range)',
    'Less fan for engineering materials',
    'Dry the filament',
    'Keep layers under 75% of the nozzle',
  ], calcs: ['nozzle_guide'], words: ['delamination', 'cracks', 'layer adhesion']),
  Problem('Cracks in tall ABS / ASA parts', 'Horizontal splits up the side.', [
    'Chamber too cold',
    'Drafts',
    'Too much fan',
  ], [
    'Preheat the chamber to 45–60 °C',
    'Keep the door shut and fan at 0–20%',
  ], words: ['split', 'abs crack']),
  Problem('Rough or wavy walls (VFA)', 'Fine vertical lines at certain speeds.', [
    'Motor or belt artefacts at certain speeds',
    'Linear rail or bearing issues',
  ], [
    'Try a different outer wall speed (e.g. 150 vs 200 mm/s)',
    'Clean and lube rails; check belts and pulleys',
  ], words: ['vfa', 'salmon skin', 'vertical lines']),
  Problem('Dimensions off', 'Parts the wrong size; holes too small.', [
    'Shrinkage of the material',
    'Over-extrusion',
    'Holes always come out small in FDM',
  ], [
    'Measure an XYZ cube and scale',
    'Calibrate flow first',
    'Use X-Y hole compensation, or design holes 0.2 mm bigger',
  ], calcs: ['xyz_cube', 'shrink', 'hole_comp', 'fit'], words: ['tolerance', 'size wrong', 'holes small']),
  Problem('Bed mesh / uneven first layer', 'First layer thick in one area, thin in another.', [
    'Bed not level or warped',
    'Mesh made on a cold bed',
    'Probe offset wrong',
  ], [
    'Level the screws using the mesh (Bed mesh screen)',
    'Heat soak the bed for 5–10 minutes before meshing',
    'Re-run the probe offset calibration',
  ], calcs: ['bed_screw', 'thermal_expansion', 'mesh_points'], words: ['level', 'tramming', 'mesh']),
  Problem('Blobs and zits on the surface', 'Random bumps all over.', [
    'Retraction settings',
    'Wet filament popping',
    'Too many seams scattered',
  ], [
    'Tune retraction and pressure advance',
    'Dry the filament',
    'Use aligned or back seams',
  ], calcs: ['retract_tower', 'pa_tower']),
  Problem('Popping or hissing sounds', 'Crackling from the nozzle; bubbly surface.', [
    'Wet filament',
  ], [
    'Dry it (Materials → your material for time and temperature)',
    'Store it with desiccant below 20% humidity',
  ], calcs: ['dew'], words: ['wet', 'moisture', 'bubbles']),
  Problem('Spaghetti', 'A mess of loose filament, print knocked over.', [
    'Print came off the bed',
    'Supports missing under an overhang',
  ], [
    'Fix adhesion; add a brim',
    'Check the slicer preview for floating parts',
  ], words: ['spaghetti', 'mess']),
  Problem('Filament runs out or tangles', 'Print stops; extruder grinds.', [
    'Not enough on the spool',
    'Crossed windings on the spool',
  ], [
    'Weigh the spool before long prints',
    'Re-spool or keep the end clipped to the rim',
  ], calcs: ['enough', 'spool_left', 'spool_od']),
  Problem('CFS / multicolour feed errors', 'The CFS fails to load or cut.', [
    'Soft filament (TPU) in the CFS',
    'Cardboard spool shedding dust',
    'Filament end bent or frayed',
  ], [
    'Load TPU from the external spool holder',
    'Use a spool adapter ring or re-spool',
    'Cut the end at an angle before loading',
  ], calcs: ['purge'], words: ['cfs', 'ams', 'feeder', 'cutter']),
  Problem('Heater or thermistor errors', 'Klipper shuts down with a heater error.', [
    'Loose thermistor or heater wire',
    'Fan blowing on the heater block without a sock',
    'Heater too weak for the target',
  ], [
    'Power off and check the connectors (don\'t touch a hot block)',
    'Fit a silicone sock',
    'Run PID tuning (Tools → Calibration)',
  ], calcs: ['heater_swap', 'ohm'], words: ['thermal runaway', 'verify_heater', 'adc out of range']),
  Problem('Stepper motors too hot', 'Motors hot to touch, skipped steps.', [
    'run_current too high',
    'No airflow around the drivers',
  ], [
    'Lower run_current to ~70% of rated',
    'Add a driver fan',
  ], calcs: ['tmc_current']),
  Problem('Print time much longer than the estimate', 'The slicer said 3 h, it took 5 h.', [
    'Printer limits lower than the slicer profile',
    'Minimum layer time slowing small layers',
  ], [
    'Use the slicer\'s printer profile from Printer Hub, or match max accel/speed',
    'Check Workshop → Stats for your real ÷ estimate ratio',
  ], calcs: ['estimate_fix', 'accel_reach', 'min_layer_time']),
  Problem('Gaps in thin walls', 'Thin parts of the model print hollow or with holes.', [
    'Wall thinner than two lines',
    'Classic wall generator can\'t fill odd widths',
  ], [
    'Switch the wall style to Arachne',
    'Turn on "Thin walls" (detect thin wall)',
    'Make the wall a multiple of the line width in the model',
  ], calcs: ['walls', 'nozzle_guide'], words: ['thin', 'hollow']),
  Problem('Banding / Z wobble', 'Regular horizontal ridges up the side.', [
    'Layer heights that aren\'t whole motor steps',
    'Bent lead screw or binding Z',
    'Bed temperature swinging (bang-bang)',
  ], [
    'Use a layer height from "Good layer heights"',
    'Check the Z screws and couplers turn smoothly',
    'PID-tune the bed',
  ], calcs: ['z_magic'], words: ['ribbing', 'z banding', 'stripes']),
  Problem('Infill shows through the walls', 'You can see the infill pattern on the outside.', [
    'Too few walls',
    'Infill/wall overlap too high',
    'Outer wall printed after inner',
  ], [
    'Use at least 3 walls',
    'Lower infill/wall overlap to 10–15%',
    'Print inner walls first (default) and slow the outer wall',
  ], calcs: ['walls'], words: ['ghost infill']),
  Problem('Brittle filament snaps', 'Filament breaks in the tube or extruder.', [
    'Wet or old PLA gets brittle',
    'Tight bends in the path',
  ], [
    'Dry the spool',
    'Shorten and straighten the PTFE path',
  ], calcs: ['dew', 'dry_plan'], words: ['snapping', 'breaks']),
  Problem('Nozzle scrapes the top', 'Scraping noises; marks on top surfaces.', [
    'Over-extrusion on top layers',
    'Curling edges sticking up',
    'No Z hop on travel',
  ], [
    'Calibrate flow',
    'More cooling on overhangs and tops',
    'Turn on Z hop for travel over printed areas',
  ], calcs: ['flow_wall', 'retract_time'], words: ['scratching', 'collision']),
  Problem('Prime tower falls over', 'The wipe tower tips or breaks mid-print.', [
    'Tower too thin or tall',
    'Poor adhesion under it',
  ], [
    'Widen the tower and add a brim to it',
    'Use the CFS flush into infill or objects to shrink it',
  ], calcs: ['purge'], words: ['wipe tower', 'multicolour']),
  Problem('Colours bleed into each other', 'The new colour is tinted by the old one.', [
    'Purge volume too small for a dark-to-light change',
  ], [
    'Raise the flush volume for light colours after dark ones',
    'Flush into infill or a sacrificial object',
  ], calcs: ['purge'], words: ['flush', 'mixing', 'colour change']),
  Problem('Print stops part way', 'The printer pauses or cancels by itself.', [
    'Filament ran out or a runout sensor tripped',
    'Klipper shutdown (heater, MCU, timer too close)',
    'Power cut',
  ], [
    'Check the console and History for the reason',
    'Weigh spools before long prints',
    'Use a UPS for long prints',
  ], calcs: ['enough', 'ups'], words: ['stopped', 'cancelled', 'paused']),
  Problem('Gaps at the start of lines', 'Each line starts thin after travel.', [
    'Pressure advance too high',
    'Oozing during travel empties the nozzle',
    'Retraction too long',
  ], [
    'Tune pressure advance',
    'Lower the nozzle temperature a little',
    'Shorter retraction, or a small extra unretract',
  ], calcs: ['pa_tower', 'retract_tower'], words: ['start of line', 'unretract']),
  Problem('Shiny and dull bands', 'Stripes of different gloss up the side.', [
    'Temperature or speed changes from layer to layer (minimum layer time slow-downs)',
  ], [
    'Print several copies so each layer takes longer',
    'Lower the minimum layer time, or keep a constant outer wall speed',
  ], calcs: ['min_layer_time'], words: ['gloss', 'stripes']),
  Problem('Rough underside on supports', 'The surface above supports is messy.', [
    'Support gap too large',
    'No support interface',
  ], [
    'Set the support gap to one layer height',
    'Turn on interface layers or use a support material',
  ], words: ['support surface']),
  Problem('Holes come out too small', 'Screws or pins don\'t fit printed holes.', [
    'FDM holes always shrink a little',
    'Low-poly circles in the STL',
  ], [
    'Use X-Y hole compensation (Size and fit in the slice editor)',
    'Export curves finer (Curve smoothness)',
    'Design holes with clearance',
  ], calcs: ['hole_comp', 'facets', 'screw', 'fit'], words: ['tight', 'screw hole']),
  Problem('PEI plate lost its grip', 'Prints that used to stick now pop off.', [
    'Oil from fingers',
    'A polished surface after many prints',
    'Residue from PETG or glue',
  ], [
    'Wash with dish soap and hot water',
    'Wipe with acetone (not on textured powder-coat if the maker says no)',
    'Lightly scuff smooth PEI with a fine (1500+) abrasive pad',
  ], words: ['pei', 'build plate', 'not sticking']),
  Problem('Visible lines on top surfaces', 'Tops show the fill pattern or tool marks.', [
    'Rectilinear top pattern',
    'Too few top layers',
    'Top surface printed too fast',
  ], [
    'Use the monotonic top pattern',
    'Turn on ironing for flat tops',
    'Slow the top surface speed',
  ], calcs: ['shells'], words: ['ironing', 'top lines']),
  Problem('Small details are blobby', 'Tiny features melt into blobs.', [
    'Each small layer prints too fast to cool',
    'Nozzle too big for the detail',
  ], [
    'Raise the minimum layer time or print two copies',
    'Use a 0.2 or 0.25 mm nozzle for miniatures',
  ], calcs: ['min_layer_time', 'nozzle_detail'], words: ['miniature', 'detail', 'melting']),
  Problem('Webbing between supports', 'Strings between support columns.', [
    'Too hot or wet filament',
    'Many travels between support islands',
  ], [
    'Dry the filament and lower the temperature',
    'Use tree supports or the support "avoid crossing walls" travel',
  ], calcs: ['dew']),
  Problem('Seam bulge on round parts', 'A ridge up one side of cylinders.', [
    'Pressure advance not tuned',
    'Seam set to aligned on a cylinder',
  ], [
    'Tune pressure advance',
    'Use a scarf seam or a random seam on round parts',
  ], calcs: ['pa_tower']),
  Problem('Bed scratched by the nozzle', 'Marks on the plate after homing or the first layer.', [
    'Z offset too low',
    'Probe offset changed after a nozzle swap',
  ], [
    'Raise Z offset and re-run the probe calibration',
    'Re-check the offset after every nozzle change',
  ], calcs: ['z_offset']),
  Problem('Lines start late after travel (ooze)', 'Thin starts and blobs from oozing during travel.', [
    'Hot nozzle oozing on long travels',
    'Wipe off',
  ], [
    'Turn on wipe on retract',
    'Lower the temperature 5 °C',
    'Combing / avoid crossing walls',
  ], calcs: ['retract_tower']),
  Problem('Uneven extrusion on long prints', 'Walls get thinner partway through.', [
    'Spool tangled or dragging',
    'Heat creep as the chamber warms',
    'Filament diameter varies',
  ], [
    'Check the spool turns freely',
    'Open the lid for PLA on long prints',
    'Measure the filament diameter',
  ], calcs: ['diameter'], words: ['inconsistent', 'thin walls later']),
  Problem('Holes or gaps in the first layer', 'Bare patches where lines didn\'t join.', [
    'Nozzle a little too high',
    'First layer too fast for the flow',
    'Bed not clean in that spot',
  ], [
    'Lower Z offset in 0.02 mm steps',
    'Slow the first layer',
    'Clean the plate',
  ], calcs: ['z_offset']),
  Problem('Wavy or rippled first layer', 'Ridges and ripples in the first layer.', [
    'Nozzle too close, plastic has nowhere to go',
    'First layer flow too high',
  ], [
    'Raise Z offset a little',
    'Check the first layer flow and line width',
  ], calcs: ['z_offset', 'elephant']),
  Problem('Bridges sag', 'Long bridges droop or break.', [
    'Too hot or too slow to cool',
    'Bridge too long',
  ], [
    'More fan and a slower bridge speed',
    'Lower the bridge flow slightly',
    'Add a support under spans over ~50 mm',
  ], words: ['bridging', 'droop']),
  Problem('Part too hot to stay square', 'Small parts deform and get rounded corners.', [
    'Layers too short to cool',
  ], [
    'Print several at once',
    'Raise the minimum layer time',
  ], calcs: ['min_layer_time', 'layer_time']),
  Problem('Infill pokes through the top', 'Top surface has bumps over the infill.', [
    'Too few top layers for the infill',
    'Lightning or very sparse infill',
  ], [
    'Add top layers',
    'Raise infill under top surfaces',
  ], calcs: ['top_for_infill', 'shells']),
  Problem('Print time estimate jumps around', 'The remaining time changes a lot during the print.', [
    'Progress-based estimates on prints with uneven layers',
  ], [
    'Use the slicer\'s M73 progress or the layer-based estimate',
    'Compare with your printer\'s real ÷ estimate ratio',
  ], calcs: ['time_left_progress', 'estimate_fix']),
  Problem('Brittle parts that snap', 'Finished parts break easily.', [
    'Printed too cold',
    'Wet filament',
    'Load pulls the layers apart',
  ], [
    'Print hotter (top of the range)',
    'Dry the filament',
    'Turn the part so the load runs along the layers',
  ], calcs: ['will_hold', 'dried_water']),
  Problem('Supports fall over', 'Supports topple or break off mid-print.', [
    'Thin, tall supports',
    'No brim under supports',
  ], [
    'Use tree supports or a support brim',
    'Lower the support speed',
  ]),
];

/// Problems matching [q], title hits first.
/// Everyday words people type, mapped to words the problems use.
// ponytail: grown from a probe of common searches that found nothing.
const _problemSynonyms = {
  'spider web': 'stringing',
  'cobweb': 'stringing',
  'skipping': 'layer shift',
  'skipped steps': 'layer shift',
  'pimples': 'zits',
  'sagging': 'sag',
  'drooping': 'overhangs',
  'cracking': 'cracks',
  'cracked': 'cracks',
  'squished': 'elephant foot',
  'jammed': 'clog',
  'jam': 'clog',
  'vibration': 'ghosting',
  'lines on walls': 'banding',
  'lines on the side': 'banding',
};

List<Problem> searchProblems(String q) {
  final raw = q.trim().toLowerCase();
  final t = _problemSynonyms[raw] ?? raw;
  final hits = [for (final p in problems) if (p.matches(t)) p];
  if (t.isEmpty) return hits;
  return hits..sort((a, b) => (a.title.toLowerCase().contains(t) ? 0 : 1).compareTo(b.title.toLowerCase().contains(t) ? 0 : 1));
}

class GcodeRef {
  final String code, what, example;

  /// 'klipper', 'marlin' or 'both'.
  final String fw;

  /// Moves or heats the printer when sent.
  final bool acts;
  const GcodeRef(this.code, this.what, this.example, {this.fw = 'both', this.acts = false});
}

const gcodeRefs = <GcodeRef>[
  GcodeRef('G0', 'Travel move (no extrusion).', 'G0 X100 Y100 F9000', acts: true),
  GcodeRef('G1', 'Move in a straight line, optionally extruding (E) at feedrate F (mm/min).', 'G1 X10 Y20 E0.5 F3000', acts: true),
  GcodeRef('G2', 'Clockwise arc around offset I, J.', 'G2 X10 Y10 I5 J0 E1', acts: true),
  GcodeRef('G3', 'Counter-clockwise arc around offset I, J.', 'G3 X10 Y10 I5 J0 E1', acts: true),
  GcodeRef('G4', 'Wait for P milliseconds (or S seconds in Marlin).', 'G4 P2000'),
  GcodeRef('G10', 'Firmware retract (uses [firmware_retraction]).', 'G10', acts: true),
  GcodeRef('G11', 'Firmware unretract.', 'G11', acts: true),
  GcodeRef('G20', 'Units: inches (Marlin; Klipper only supports mm).', 'G20', fw: 'marlin'),
  GcodeRef('G21', 'Units: millimetres.', 'G21'),
  GcodeRef('G28', 'Home axes (all, or the ones named).', 'G28 X Y', acts: true),
  GcodeRef('G29', 'Probe the bed (Marlin auto bed levelling).', 'G29', fw: 'marlin', acts: true),
  GcodeRef('G90', 'Absolute positions.', 'G90'),
  GcodeRef('G91', 'Relative positions (E too, in Klipper).', 'G91'),
  GcodeRef('G92', 'Set the current position without moving (often E0 to reset extrusion).', 'G92 E0'),
  GcodeRef('M0', 'Pause and wait for the user (Marlin).', 'M0', fw: 'marlin'),
  GcodeRef('M18', 'Turn the motors off (same as M84).', 'M18', acts: true),
  GcodeRef('M82', 'Absolute extrusion.', 'M82'),
  GcodeRef('M83', 'Relative extrusion.', 'M83'),
  GcodeRef('M84', 'Turn the motors off.', 'M84', acts: true),
  GcodeRef('M104', 'Set the nozzle temperature and carry on.', 'M104 S210', acts: true),
  GcodeRef('M105', 'Report temperatures.', 'M105'),
  GcodeRef('M106', 'Part fan speed, S0–255.', 'M106 S255', acts: true),
  GcodeRef('M107', 'Part fan off.', 'M107', acts: true),
  GcodeRef('M109', 'Set the nozzle temperature and wait for it.', 'M109 S210', acts: true),
  GcodeRef('M112', 'Emergency stop.', 'M112', acts: true),
  GcodeRef('M114', 'Report the current position.', 'M114'),
  GcodeRef('M115', 'Report the firmware version.', 'M115'),
  GcodeRef('M117', 'Show a message on the screen.', 'M117 Hello'),
  GcodeRef('M118', 'Echo a message to the console.', 'M118 Layer done'),
  GcodeRef('M140', 'Set the bed temperature and carry on.', 'M140 S60', acts: true),
  GcodeRef('M141', 'Set the chamber temperature (where supported).', 'M141 S45', acts: true),
  GcodeRef('M190', 'Set the bed temperature and wait for it.', 'M190 S60', acts: true),
  GcodeRef('M191', 'Set the chamber temperature and wait.', 'M191 S45', acts: true),
  GcodeRef('M204', 'Set acceleration.', 'M204 S5000'),
  GcodeRef('M205', 'Jerk / junction deviation (Marlin).', 'M205 J0.02', fw: 'marlin'),
  GcodeRef('M220', 'Speed factor override %.', 'M220 S100'),
  GcodeRef('M221', 'Flow (extrusion) factor override %.', 'M221 S100'),
  GcodeRef('M300', 'Beep (needs a beeper config in Klipper).', 'M300 S1000 P200'),
  GcodeRef('M400', 'Wait for moves to finish.', 'M400'),
  GcodeRef('M500', 'Save settings to EEPROM (Marlin; Klipper uses SAVE_CONFIG).', 'M500', fw: 'marlin'),
  GcodeRef('M600', 'Filament change (Marlin; Klipper needs an M600 macro).', 'M600', acts: true),
  GcodeRef('M900', 'Linear advance K factor (Marlin).', 'M900 K0.05', fw: 'marlin'),
  GcodeRef('T0', 'Select tool 0 (T1, T2… for the others).', 'T0', acts: true),
  GcodeRef('ACCELEROMETER_QUERY', 'Read the accelerometer once to check it is wired.', 'ACCELEROMETER_QUERY', fw: 'klipper'),
  GcodeRef('BED_MESH_CALIBRATE', 'Probe the bed and make a mesh.', 'BED_MESH_CALIBRATE', fw: 'klipper', acts: true),
  GcodeRef('BED_MESH_CLEAR', 'Stop using the bed mesh.', 'BED_MESH_CLEAR', fw: 'klipper'),
  GcodeRef('BED_MESH_PROFILE', 'Save, load or remove a bed mesh.', 'BED_MESH_PROFILE LOAD=default', fw: 'klipper'),
  GcodeRef('BED_SCREWS_ADJUST', 'Guided bed screw levelling.', 'BED_SCREWS_ADJUST', fw: 'klipper', acts: true),
  GcodeRef('CANCEL_PRINT', 'Cancel the running print (macro).', 'CANCEL_PRINT', fw: 'klipper', acts: true),
  GcodeRef('EXCLUDE_OBJECT', 'Skip one object of a multi-part print.', 'EXCLUDE_OBJECT NAME=part_2', fw: 'klipper'),
  GcodeRef('FIRMWARE_RESTART', 'Restart Klipper and its MCUs.', 'FIRMWARE_RESTART', fw: 'klipper'),
  GcodeRef('GET_POSITION', 'Detailed position report.', 'GET_POSITION', fw: 'klipper'),
  GcodeRef('MEASURE_AXES_NOISE', 'Accelerometer noise check.', 'MEASURE_AXES_NOISE', fw: 'klipper'),
  GcodeRef('PAUSE', 'Pause the print (macro).', 'PAUSE', fw: 'klipper', acts: true),
  GcodeRef('PID_CALIBRATE', 'Tune a heater\'s PID.', 'PID_CALIBRATE HEATER=extruder TARGET=220', fw: 'klipper', acts: true),
  GcodeRef('PROBE', 'Probe once at the current spot.', 'PROBE', fw: 'klipper', acts: true),
  GcodeRef('PROBE_ACCURACY', 'Probe several times and report the spread.', 'PROBE_ACCURACY SAMPLES=10', fw: 'klipper', acts: true),
  GcodeRef('PROBE_CALIBRATE', 'Find the probe\'s Z offset with the paper test.', 'PROBE_CALIBRATE', fw: 'klipper', acts: true),
  GcodeRef('QUERY_ENDSTOPS', 'Report the endstop states.', 'QUERY_ENDSTOPS', fw: 'klipper'),
  GcodeRef('QUERY_PROBE', 'Report whether the probe is triggered.', 'QUERY_PROBE', fw: 'klipper'),
  GcodeRef('RESTART', 'Reload printer.cfg.', 'RESTART', fw: 'klipper'),
  GcodeRef('RESUME', 'Resume a paused print.', 'RESUME', fw: 'klipper', acts: true),
  GcodeRef('SAVE_CONFIG', 'Write calibration results into printer.cfg and restart.', 'SAVE_CONFIG', fw: 'klipper'),
  GcodeRef('SCREWS_TILT_CALCULATE', 'Probe the bed screws and say how far to turn each.', 'SCREWS_TILT_CALCULATE', fw: 'klipper', acts: true),
  GcodeRef('SET_FAN_SPEED', 'Set a named fan (0–1).', 'SET_FAN_SPEED FAN=chamber SPEED=0.5', fw: 'klipper', acts: true),
  GcodeRef('SET_GCODE_OFFSET', 'Shift Z (baby-stepping) without moving the endstop.', 'SET_GCODE_OFFSET Z_ADJUST=-0.02 MOVE=1', fw: 'klipper'),
  GcodeRef('SET_HEATER_TEMPERATURE', 'Set any heater.', 'SET_HEATER_TEMPERATURE HEATER=extruder TARGET=210', fw: 'klipper', acts: true),
  GcodeRef('SET_IDLE_TIMEOUT', 'Change how long before heaters switch off when idle.', 'SET_IDLE_TIMEOUT TIMEOUT=1800', fw: 'klipper'),
  GcodeRef('SET_INPUT_SHAPER', 'Set input shaper frequencies and types.', 'SET_INPUT_SHAPER SHAPER_FREQ_X=50 SHAPER_TYPE_X=mzv', fw: 'klipper'),
  GcodeRef('SET_KINEMATIC_POSITION', 'Tell Klipper where the toolhead is (dangerous: no homing).', 'SET_KINEMATIC_POSITION Z=10', fw: 'klipper'),
  GcodeRef('SET_LED', 'Set an LED colour.', 'SET_LED LED=lights RED=1 GREEN=1 BLUE=1', fw: 'klipper'),
  GcodeRef('SET_PRESSURE_ADVANCE', 'Set pressure advance for an extruder.', 'SET_PRESSURE_ADVANCE ADVANCE=0.04', fw: 'klipper'),
  GcodeRef('SET_RETRACTION', 'Set firmware retraction.', 'SET_RETRACTION RETRACT_LENGTH=0.8 RETRACT_SPEED=40', fw: 'klipper'),
  GcodeRef('SET_SKEW', 'Set skew correction from a printed square.', 'SET_SKEW XY=141.6,141.2,100', fw: 'klipper'),
  GcodeRef('SET_STEPPER_ENABLE', 'Turn one motor on or off.', 'SET_STEPPER_ENABLE STEPPER=stepper_z ENABLE=0', fw: 'klipper'),
  GcodeRef('SET_TMC_CURRENT', 'Change a driver\'s current on the fly.', 'SET_TMC_CURRENT STEPPER=stepper_x CURRENT=1.0', fw: 'klipper'),
  GcodeRef('SET_VELOCITY_LIMIT', 'Change max velocity, accel, square corner velocity.', 'SET_VELOCITY_LIMIT ACCEL=8000', fw: 'klipper'),
  GcodeRef('SHAPER_CALIBRATE', 'Measure resonances and pick input shapers.', 'SHAPER_CALIBRATE', fw: 'klipper', acts: true),
  GcodeRef('STATUS', 'Report Klipper\'s state.', 'STATUS', fw: 'klipper'),
  GcodeRef('TEMPERATURE_WAIT', 'Wait until a sensor is in a range.', 'TEMPERATURE_WAIT SENSOR=extruder MINIMUM=200', fw: 'klipper'),
  GcodeRef('TURN_OFF_HEATERS', 'Switch every heater off.', 'TURN_OFF_HEATERS', fw: 'klipper'),
  GcodeRef('Z_TILT_ADJUST', 'Level a multi-motor Z gantry.', 'Z_TILT_ADJUST', fw: 'klipper', acts: true),
  GcodeRef('QUAD_GANTRY_LEVEL', 'Level a four-motor gantry.', 'QUAD_GANTRY_LEVEL', fw: 'klipper', acts: true),
  GcodeRef('G30', 'Probe once at a point (Marlin).', 'G30 X100 Y100', fw: 'marlin', acts: true),
  GcodeRef('G34', 'Align dual Z screws (Marlin).', 'G34', fw: 'marlin', acts: true),
  GcodeRef('G35', 'Bed tramming assistant: how far to turn each screw (Marlin).', 'G35', fw: 'marlin', acts: true),
  GcodeRef('G60', 'Save the current position to a slot (Marlin).', 'G60 S0', fw: 'marlin'),
  GcodeRef('G61', 'Return to a saved position (Marlin).', 'G61 S0', fw: 'marlin', acts: true),
  GcodeRef('M17', 'Turn the motors on (Marlin).', 'M17', fw: 'marlin', acts: true),
  GcodeRef('M42', 'Set a pin (Marlin).', 'M42 P13 S255', fw: 'marlin', acts: true),
  GcodeRef('M48', 'Probe repeatability test (Marlin).', 'M48 P10', fw: 'marlin', acts: true),
  GcodeRef('M73', 'Set the print progress shown on screen.', 'M73 P50 R30'),
  GcodeRef('M75', 'Start the print timer (Marlin).', 'M75', fw: 'marlin'),
  GcodeRef('M77', 'Stop the print timer (Marlin).', 'M77', fw: 'marlin'),
  GcodeRef('M92', 'Set steps per mm (Marlin; Klipper uses rotation_distance).', 'M92 E93', fw: 'marlin'),
  GcodeRef('M119', 'Report endstop states (Marlin).', 'M119', fw: 'marlin'),
  GcodeRef('M150', 'Set LED colour (Marlin).', 'M150 R255 U255 B255', fw: 'marlin'),
  GcodeRef('M201', 'Max acceleration per axis (Marlin).', 'M201 X5000 Y5000', fw: 'marlin'),
  GcodeRef('M203', 'Max feedrate per axis (Marlin).', 'M203 X500 Y500', fw: 'marlin'),
  GcodeRef('M206', 'Home offsets (Marlin).', 'M206 Z-0.2', fw: 'marlin'),
  GcodeRef('M211', 'Software endstops on or off (Marlin).', 'M211 S1', fw: 'marlin'),
  GcodeRef('M280', 'Move a servo (Marlin).', 'M280 P0 S90', fw: 'marlin', acts: true),
  GcodeRef('M302', 'Allow cold extrusion (Marlin, for testing only).', 'M302 S0', fw: 'marlin'),
  GcodeRef('M303', 'PID autotune (Marlin).', 'M303 E0 S220 C8', fw: 'marlin', acts: true),
  GcodeRef('M401', 'Deploy the probe (Marlin).', 'M401', fw: 'marlin', acts: true),
  GcodeRef('M402', 'Stow the probe (Marlin).', 'M402', fw: 'marlin', acts: true),
  GcodeRef('M412', 'Filament runout detection on or off (Marlin).', 'M412 S1', fw: 'marlin'),
  GcodeRef('M420', 'Turn bed levelling on and set fade height (Marlin).', 'M420 S1 Z10', fw: 'marlin'),
  GcodeRef('M501', 'Load settings from EEPROM (Marlin).', 'M501', fw: 'marlin'),
  GcodeRef('M502', 'Factory reset settings (Marlin).', 'M502', fw: 'marlin'),
  GcodeRef('M503', 'Print the current settings (Marlin).', 'M503', fw: 'marlin'),
  GcodeRef('M701', 'Load filament (Marlin).', 'M701', fw: 'marlin', acts: true),
  GcodeRef('M702', 'Unload filament (Marlin).', 'M702', fw: 'marlin', acts: true),
  GcodeRef('M851', 'Probe offset (Marlin).', 'M851 Z-1.2', fw: 'marlin'),
  GcodeRef('ABORT', 'Leave a manual probe without saving.', 'ABORT', fw: 'klipper'),
  GcodeRef('ACCEPT', 'Accept the current manual probe height.', 'ACCEPT', fw: 'klipper'),
  GcodeRef('ACCELEROMETER_MEASURE', 'Start or stop recording the accelerometer.', 'ACCELEROMETER_MEASURE', fw: 'klipper'),
  GcodeRef('ACTIVATE_EXTRUDER', 'Switch to another extruder.', 'ACTIVATE_EXTRUDER EXTRUDER=extruder1', fw: 'klipper', acts: true),
  GcodeRef('BED_MESH_MAP', 'Print the mesh as JSON for viewers.', 'BED_MESH_MAP', fw: 'klipper'),
  GcodeRef('BED_MESH_OFFSET', 'Shift the mesh by X/Y (multi-tool).', 'BED_MESH_OFFSET X=10', fw: 'klipper'),
  GcodeRef('BED_MESH_OUTPUT', 'Print the mesh as a table.', 'BED_MESH_OUTPUT', fw: 'klipper'),
  GcodeRef('BED_TILT_CALCULATE', 'Probe and work out bed tilt.', 'BED_TILT_CALCULATE', fw: 'klipper', acts: true),
  GcodeRef('CLEAR_PAUSE', 'Forget a pause without resuming.', 'CLEAR_PAUSE', fw: 'klipper'),
  GcodeRef('DUMP_TMC', 'Show a TMC driver\'s registers.', 'DUMP_TMC STEPPER=stepper_x', fw: 'klipper'),
  GcodeRef('ENDSTOP_PHASE_CALIBRATE', 'Find stepper phases for repeatable homing.', 'ENDSTOP_PHASE_CALIBRATE', fw: 'klipper'),
  GcodeRef('EXCLUDE_OBJECT_DEFINE', 'Declare an object (slicers write these).', 'EXCLUDE_OBJECT_DEFINE NAME=part_1', fw: 'klipper'),
  GcodeRef('FORCE_MOVE', 'Move one motor without homing (dangerous).', 'FORCE_MOVE STEPPER=stepper_z DISTANCE=5 VELOCITY=5', fw: 'klipper', acts: true),
  GcodeRef('GET_RETRACTION', 'Show the firmware retraction settings.', 'GET_RETRACTION', fw: 'klipper'),
  GcodeRef('HELP', 'List every command Klipper knows.', 'HELP', fw: 'klipper'),
  GcodeRef('INIT_TMC', 'Re-send the driver settings.', 'INIT_TMC STEPPER=stepper_x', fw: 'klipper'),
  GcodeRef('MANUAL_PROBE', 'Find the nozzle height with the paper test.', 'MANUAL_PROBE', fw: 'klipper', acts: true),
  GcodeRef('QUERY_ADC', 'Show a raw analogue reading.', 'QUERY_ADC NAME=extruder', fw: 'klipper'),
  GcodeRef('QUERY_FILAMENT_SENSOR', 'Is there filament at the sensor?', 'QUERY_FILAMENT_SENSOR SENSOR=runout', fw: 'klipper'),
  GcodeRef('RESPOND', 'Show a message in the console.', 'RESPOND MSG="Hello"', fw: 'klipper'),
  GcodeRef('RESTORE_GCODE_STATE', 'Go back to a saved position and modes.', 'RESTORE_GCODE_STATE NAME=p MOVE=1', fw: 'klipper'),
  GcodeRef('SAVE_GCODE_STATE', 'Remember position and modes for later.', 'SAVE_GCODE_STATE NAME=p', fw: 'klipper'),
  GcodeRef('SAVE_VARIABLE', 'Store a value that survives a restart.', 'SAVE_VARIABLE VARIABLE=nozzle VALUE=0.4', fw: 'klipper'),
  GcodeRef('SDCARD_PRINT_FILE', 'Start printing a file.', 'SDCARD_PRINT_FILE FILENAME=part.gcode', fw: 'klipper', acts: true),
  GcodeRef('SDCARD_RESET_FILE', 'Unload the current file.', 'SDCARD_RESET_FILE', fw: 'klipper'),
  GcodeRef('SET_DISPLAY_TEXT', 'Show text on the printer screen.', 'SET_DISPLAY_TEXT MSG="Printing"', fw: 'klipper'),
  GcodeRef('SET_EXTRUDER_ROTATION_DISTANCE', 'Change rotation_distance until restart.', 'SET_EXTRUDER_ROTATION_DISTANCE EXTRUDER=extruder DISTANCE=7.6', fw: 'klipper'),
  GcodeRef('SET_FILAMENT_SENSOR', 'Turn a runout sensor on or off.', 'SET_FILAMENT_SENSOR SENSOR=runout ENABLE=0', fw: 'klipper'),
  GcodeRef('SET_HEATER_PID', 'Change PID values until restart.', 'SET_HEATER_PID HEATER=extruder KP=20 KI=1 KD=100', fw: 'klipper'),
  GcodeRef('SET_PIN', 'Set an output pin.', 'SET_PIN PIN=caselight VALUE=1', fw: 'klipper'),
  GcodeRef('SET_PRINT_STATS_INFO', 'Tell Klipper the layer count and current layer.', 'SET_PRINT_STATS_INFO TOTAL_LAYER=200', fw: 'klipper'),
  GcodeRef('SET_SERVO', 'Move a servo.', 'SET_SERVO SERVO=probe ANGLE=90', fw: 'klipper', acts: true),
  GcodeRef('SET_TEMPERATURE_FAN_TARGET', 'Set a temperature-controlled fan\'s target.', 'SET_TEMPERATURE_FAN_TARGET TEMPERATURE_FAN=chamber TARGET=40', fw: 'klipper'),
  GcodeRef('SYNC_EXTRUDER_MOTION', 'Drive an extruder motor from another extruder.', 'SYNC_EXTRUDER_MOTION EXTRUDER=belted MOTION_QUEUE=extruder', fw: 'klipper'),
  GcodeRef('TEST_RESONANCES', 'Shake an axis and record resonances.', 'TEST_RESONANCES AXIS=X', fw: 'klipper', acts: true),
  GcodeRef('TESTZ', 'Nudge Z during a manual probe.', 'TESTZ Z=-0.05', fw: 'klipper', acts: true),
  GcodeRef('TUNING_TOWER', 'Change a setting with height (PA, temperature towers).', 'TUNING_TOWER COMMAND=SET_PRESSURE_ADVANCE PARAMETER=ADVANCE START=0 FACTOR=.005', fw: 'klipper'),
  GcodeRef('UPDATE_DELAYED_GCODE', 'Run a delayed macro after a time.', 'UPDATE_DELAYED_GCODE ID=off DURATION=600', fw: 'klipper'),
  GcodeRef('G12', 'Clean the nozzle with the brush routine (Marlin).', 'G12', fw: 'marlin', acts: true),
  GcodeRef('G26', 'Print a mesh validation pattern (Marlin).', 'G26', fw: 'marlin', acts: true),
  GcodeRef('G27', 'Park the nozzle (Marlin).', 'G27', fw: 'marlin', acts: true),
  GcodeRef('M108', 'Stop waiting for heaters and carry on (Marlin).', 'M108', fw: 'marlin'),
  GcodeRef('M120', 'Turn endstops on (Marlin).', 'M120', fw: 'marlin'),
  GcodeRef('M121', 'Turn endstops off (Marlin).', 'M121', fw: 'marlin'),
  GcodeRef('M125', 'Park the head (Marlin).', 'M125', fw: 'marlin', acts: true),
  GcodeRef('M155', 'Report temperatures every S seconds (Marlin).', 'M155 S2', fw: 'marlin'),
  GcodeRef('M410', 'Quick stop: halt moves now (Marlin).', 'M410', fw: 'marlin', acts: true),
  GcodeRef('M413', 'Power-loss recovery on or off (Marlin).', 'M413 S1', fw: 'marlin'),
  GcodeRef('M486', 'Cancel an object (Marlin; Klipper via a macro).', 'M486 P1'),
  GcodeRef('M569', 'StealthChop on or off per axis (Marlin).', 'M569 S1 X', fw: 'marlin'),
  GcodeRef('M593', 'Input shaping frequency (Marlin).', 'M593 X F40', fw: 'marlin'),
  GcodeRef('M808', 'Repeat marker for print loops (Marlin).', 'M808 L5', fw: 'marlin'),
  GcodeRef('M906', 'Set TMC driver current (Marlin).', 'M906 X800', fw: 'marlin'),
  GcodeRef('ANGLE_CALIBRATE', 'Calibrate a stepper angle sensor.', 'ANGLE_CALIBRATE CHIP=stepper_x', fw: 'klipper', acts: true),
  GcodeRef('CALC_MEASURED_SKEW', 'Work out skew from measured diagonals.', 'CALC_MEASURED_SKEW AC=141.6 BD=141.2 AD=100', fw: 'klipper'),
  GcodeRef('DELTA_CALIBRATE', 'Calibrate a delta printer.', 'DELTA_CALIBRATE', fw: 'klipper', acts: true),
  GcodeRef('EXCLUDE_OBJECT_START', 'Marks where an object\'s moves begin (slicers write these).', 'EXCLUDE_OBJECT_START NAME=part_1', fw: 'klipper'),
  GcodeRef('EXCLUDE_OBJECT_END', 'Marks where an object\'s moves end.', 'EXCLUDE_OBJECT_END NAME=part_1', fw: 'klipper'),
  GcodeRef('GET_CURRENT_SKEW', 'Show the skew correction in use.', 'GET_CURRENT_SKEW', fw: 'klipper'),
  GcodeRef('MANUAL_STEPPER', 'Move a stepper that isn\'t part of the printer\'s axes.', 'MANUAL_STEPPER STEPPER=feeder MOVE=10', fw: 'klipper', acts: true),
  GcodeRef('SET_DISPLAY_GROUP', 'Choose what the printer\'s screen shows.', 'SET_DISPLAY_GROUP GROUP=_default_16x4', fw: 'klipper'),
  GcodeRef('SET_DUAL_CARRIAGE', 'Switch carriages on an IDEX printer.', 'SET_DUAL_CARRIAGE CARRIAGE=1', fw: 'klipper', acts: true),
  GcodeRef('SET_GCODE_VARIABLE', 'Change a macro variable.', 'SET_GCODE_VARIABLE MACRO=PRINT_START VARIABLE=soak VALUE=10', fw: 'klipper'),
  GcodeRef('SET_LED_TEMPLATE', 'Drive an LED from a template (e.g. temperature colours).', 'SET_LED_TEMPLATE LED=lights TEMPLATE=heat', fw: 'klipper'),
  GcodeRef('SET_TMC_FIELD', 'Change one TMC driver register.', 'SET_TMC_FIELD STEPPER=stepper_x FIELD=sgthrs VALUE=80', fw: 'klipper'),
  GcodeRef('SKEW_PROFILE', 'Save, load or remove a skew profile.', 'SKEW_PROFILE LOAD=default', fw: 'klipper'),
  GcodeRef('Z_ENDSTOP_CALIBRATE', 'Find the Z endstop position with the paper test.', 'Z_ENDSTOP_CALIBRATE', fw: 'klipper', acts: true),
  GcodeRef('Z_OFFSET_APPLY_ENDSTOP', 'Fold the baby-stepped Z offset into the endstop position.', 'Z_OFFSET_APPLY_ENDSTOP', fw: 'klipper'),
  GcodeRef('Z_OFFSET_APPLY_PROBE', 'Fold the baby-stepped Z offset into the probe offset.', 'Z_OFFSET_APPLY_PROBE', fw: 'klipper'),
  GcodeRef('BOX_LOAD_MATERIAL', 'Creality CFS: load filament from the box (K2).', 'BOX_LOAD_MATERIAL', fw: 'klipper', acts: true),
  GcodeRef('BOX_QUIT_MATERIAL', 'Creality CFS: cut and unload back into the box (K2).', 'BOX_QUIT_MATERIAL', fw: 'klipper', acts: true),
];

/// Commands matching [q] by code or description; exact code first.
const _gcodeSynonyms = {
  'heat nozzle': 'm104',
  'heat the nozzle': 'm104',
  'babystep': 'set_gcode_offset',
  'babystepping': 'set_gcode_offset',
  'disable steppers': 'm84',
  'light': 'set_led',
  'lights': 'set_led',
};

List<GcodeRef> searchGcode(String q, {String? fw}) {
  final raw = q.trim().toLowerCase();
  final t = _gcodeSynonyms[raw] ?? raw;
  // "exclude object" finds EXCLUDE_OBJECT too.
  final underscored = t.replaceAll(' ', '_');
  final hits = [
    for (final g in gcodeRefs)
      if ((fw == null || g.fw == fw || g.fw == 'both') &&
          (t.isEmpty ||
              g.code.toLowerCase().contains(t) ||
              g.code.toLowerCase().contains(underscored) ||
              g.what.toLowerCase().contains(t)))
        g,
  ];
  if (t.isEmpty) return hits;
  int score(GcodeRef g) {
    final c = g.code.toLowerCase();
    return c == t || c == underscored ? 0 : c.startsWith(t) || c.startsWith(underscored) ? 1 : 2;
  }
  return hits..sort((a, b) => score(a).compareTo(score(b)));
}

/// The problem-guide search for a Workshop failure reason.
String problemSearchFor(String reason) => switch (reason) {
      'Bed adhesion' => 'stick',
      'Spaghetti' => 'spaghetti',
      'Clog / under-extrusion' => 'clog',
      'Layer shift' => 'layer shift',
      'Ran out of filament' => 'runs out',
      'Warping' => 'warping',
      'Power cut' => 'stops part way',
      _ => '',
    };

/// A troubleshooter search for an inspector warning, or '' when the
/// warning isn't a print-quality problem.
String warningSearchFor(String warning) {
  final w = warning.toLowerCase();
  if (w.contains('can\'t cool')) return 'too hot';
  if (w.contains('part fan never on')) return 'overhangs';
  if (w.contains('thick for a')) return 'weak layers';
  if (w.contains('print cold')) return 'under-extrusion';
  if (w.contains('first layer prints at')) return 'stick';
  if (w.contains('elephant foot')) return 'elephant';
  if (w.startsWith('bed') && w.contains('may not stick')) return 'stick';
  return '';
}
