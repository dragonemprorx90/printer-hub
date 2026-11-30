// Print problems: what you see, why it happens and what to try, for the
// Help page's "Print problems" tab and History's "What went wrong?".
// Checked by test/core_content_test.dart.

class Problem {
  final String symptom, area, cause, fix;
  const Problem(this.symptom, this.area, this.cause, this.fix);
}

/// Problem areas in the order the Help page shows them.
const problemAreas = ['First layer', 'Surface', 'Extrusion', 'Strength', 'Shape', 'Supports', 'Machine', 'Temperature', 'Multi-colour', 'Camera and app'];

/// Problems whose symptom, cause or fix mentions [q].
List<Problem> searchProblems(String q, {String? area}) {
  final s = q.trim().toLowerCase();
  return [
    for (final p in problems)
      if ((area == null || p.area == area) &&
          (s.isEmpty || p.symptom.toLowerCase().contains(s) || p.cause.toLowerCase().contains(s) || p.fix.toLowerCase().contains(s)))
        p,
  ];
}

const problems = <Problem>[
  // First layer
  Problem('Print doesn\'t stick to the bed', 'First layer', 'Nozzle too high, dirty plate, bed too cold, or the wrong plate for the material.',
      'Wash the plate with dish soap and water, check the bed temperature for the material, and lower the Z offset a little (babystep).'),
  Problem('First layer has gaps between lines', 'First layer', 'Nozzle too high or under-extrusion.', 'Lower the Z offset in small steps (0.02 mm) until the lines just touch.'),
  Problem('First layer is rough or scraped', 'First layer', 'Nozzle too low: it ploughs through the plastic.', 'Raise the Z offset in small steps (0.02 mm).'),
  Problem('First layer good on one side, bad on the other', 'First layer', 'The bed isn\'t level or the mesh is stale.', 'Run a new bed mesh, or level the bed screws (SCREWS_TILT_CALCULATE).'),
  Problem('First layer uneven across the bed', 'First layer', 'Bed mesh not loaded, or a warped plate.', 'Make sure PRINT_START loads or probes a mesh; check the plate sits flat.'),
  Problem('Corners lift (warping)', 'First layer', 'Plastic shrinks as it cools; draughts and a cold chamber make it worse.', 'Use a brim, raise the bed temperature, close the enclosure for ABS/ASA/PC, and cut drafts.'),
  Problem('Print pops off mid-print', 'First layer', 'Weak adhesion plus warping forces.', 'Clean the plate, add a brim, slow the first layer, and check the material\'s bed temperature.'),
  Problem('Bottom bulges outward (elephant foot)', 'First layer', 'First layer squished too much or the bed too hot.', 'Raise the Z offset slightly, lower the bed temperature 5 °C, or use the slicer\'s elephant foot compensation.'),
  Problem('PETG rips chunks out of the plate', 'First layer', 'PETG bonds too well to smooth PEI.', 'Use glue stick as a release layer, or a textured plate, and raise Z a little.'),
  Problem('Nozzle drags through the first layer', 'First layer', 'Z offset too low after a nozzle change.', 'Recalibrate the Z offset after changing nozzles.'),
  Problem('Skirt prints but the part doesn\'t', 'First layer', 'Thin features need more squish or a brim.', 'Add a brim and slow down the first layer.'),
  Problem('First layer fine cold, wrong when hot', 'First layer', 'Thermal expansion changes the nozzle height.', 'Probe and set the Z offset with the bed and nozzle at printing temperature.'),
  // Surface
  Problem('Thin hairs between parts (stringing)', 'Surface', 'Oozing during travel: too hot, wet filament, or too little retraction.',
      'Dry the filament, lower the temperature 5-10 °C, and raise retraction a little.'),
  Problem('Blobs or zits on the surface', 'Surface', 'Pressure at the start/end of lines, or a visible seam.', 'Tune pressure advance, use "aligned" or "rear" seams, and check retraction.'),
  Problem('Visible seam line', 'Surface', 'Every layer starts at the same place.', 'Put the seam at the back or in a corner; tune pressure advance and wipe.'),
  Problem('Ripples after corners (ringing)', 'Surface', 'Vibration at speed.', 'Run input shaper calibration (SHAPER_CALIBRATE) and tighten belts and frame screws.'),
  Problem('Horizontal lines every few layers (Z banding)', 'Surface', 'Z wobble, a binding lead screw, or temperature swings.', 'Check the Z screws and couplers, clean and grease them, and PID tune the heaters.'),
  Problem('Wavy pattern on walls (VFA)', 'Surface', 'Motor or belt vibration at certain speeds.', 'Change the outer wall speed; check belt tension and pulleys.'),
  Problem('Rough top surface', 'Surface', 'Too few top layers, over-extrusion, or a too-high flow.', 'Add top layers, calibrate flow, or turn on ironing.'),
  Problem('Holes or bumps on top (pillowing)', 'Surface', 'Too few top layers over sparse infill, or weak cooling.', 'Add top layers (at least 5 for 0.2 mm), raise top infill density, and more fan.'),
  Problem('Fuzzy or hairy surface', 'Surface', 'Wet filament or too hot.', 'Dry the filament and lower the temperature.'),
  Problem('Dull silk PLA', 'Surface', 'Printed too cool or too fast.', 'Print silk PLA hotter and slower, with fewer walls.'),
  Problem('Scars on top from travel', 'Surface', 'The nozzle drags over printed parts.', 'Turn on Z hop or "avoid crossing walls".'),
  Problem('Zebra stripes on multi-colour or silk', 'Surface', 'Inconsistent extrusion.', 'Check the extruder tension and dry the filament.'),
  Problem('Bumpy curves look faceted', 'Surface', 'Low-resolution model or arc segments.', 'Export the model at higher resolution, or turn on arc fitting.'),
  // Extrusion
  Problem('Gaps in walls, weak thin lines (under-extrusion)', 'Extrusion', 'Partial clog, too fast for the hotend, wet filament or wrong flow.',
      'Slow down or lower the volumetric speed, clean or replace the nozzle, dry the filament, calibrate flow.'),
  Problem('Too much plastic, blobby (over-extrusion)', 'Extrusion', 'Flow or extrusion multiplier too high, or the wrong filament diameter.', 'Calibrate flow and check the filament diameter in the slicer.'),
  Problem('Nothing comes out of the nozzle', 'Extrusion', 'Clogged nozzle, empty spool, or a filament break in the path.', 'Heat up and push by hand; try a cold pull; check the filament path.'),
  Problem('Extruder clicks', 'Extrusion', 'The extruder can\'t push: clog, too fast, or too cold.', 'Raise the temperature, slow down, and check for a partial clog.'),
  Problem('Filament ground down by the gears', 'Extrusion', 'The extruder kept pushing against a blockage.', 'Clear the clog, cut off the chewed part, and reload.'),
  Problem('Extrusion stops partway (heat creep)', 'Extrusion', 'The heat break gets too warm and filament jams.', 'Check the hotend fan runs; lower the chamber temperature for PLA; open the door.'),
  Problem('Under-extrusion only at high speed', 'Extrusion', 'The hotend can\'t melt plastic fast enough.', 'Lower the maximum volumetric speed or print hotter (within the material\'s range).'),
  Problem('Popping or hissing while printing', 'Extrusion', 'Water in the filament boiling.', 'Dry the filament.'),
  Problem('Filament tangled on the spool', 'Extrusion', 'The end slipped under other loops.', 'Unwind and rewind the tangled loops; always clip the loose end.'),
  Problem('Flexible filament buckles in the extruder', 'Extrusion', 'Soft filament bends instead of feeding.', 'Slow down a lot, lower retraction, and use a direct drive extruder.'),
  Problem('Nozzle leaks around the threads', 'Extrusion', 'The nozzle wasn\'t tightened hot.', 'Hot-tighten the nozzle at printing temperature (with care).'),
  // Strength
  Problem('Layers split apart', 'Strength', 'Poor layer bonding: too cold, too much fan, or draughts.', 'Raise the temperature, lower the fan (especially for ABS/ASA), and enclose the printer.'),
  Problem('Parts are brittle', 'Strength', 'Wet filament, old PLA, or printed too cold.', 'Dry the filament and print a little hotter.'),
  Problem('Parts crack while cooling', 'Strength', 'Shrinkage stress in big ABS/ASA/PC parts.', 'Warm chamber, lower fan, and let the part cool slowly in the closed printer.'),
  Problem('Parts too weak in one direction', 'Strength', 'Layers are the weakest direction.', 'Rotate the part so loads run along the layers; add walls rather than infill.'),
  Problem('Screw holes strip easily', 'Strength', 'Too few walls around holes.', 'Add walls (4+) or use heat-set inserts.'),
  // Shape and size
  Problem('Layers shifted sideways', 'Shape', 'Skipped motor steps: crash into the print, loose belt or pulley, too fast.',
      'Check belts and pulley grub screws, lower acceleration, and turn on Z hop if the nozzle hits curled edges.'),
  Problem('Holes come out too small', 'Shape', 'Plastic squeezes inwards on small circles.', 'Use the slicer\'s hole compensation or scale holes up slightly.'),
  Problem('Parts slightly too big or small', 'Shape', 'Flow, shrinkage or steps.', 'Calibrate flow first, then use the material\'s shrinkage setting.'),
  Problem('Overhangs curl up or droop', 'Shape', 'Not enough cooling or too steep.', 'More fan, slower overhangs, or add supports beyond about 50°.'),
  Problem('Bridges sag', 'Shape', 'Too slow or too hot for the span.', 'Raise the bridge fan and speed; shorter bridges sag less.'),
  Problem('Small details melt together', 'Shape', 'Layers too short to cool.', 'Set a minimum layer time, print several copies at once, or slow down.'),
  Problem('Tall thin parts wobble or snap', 'Shape', 'The nozzle knocks a flexible column.', 'Add a brim, mouse ears or a support wall; print slower near the top.'),
  Problem('Corners bulge', 'Shape', 'Pressure builds up when slowing into corners.', 'Tune pressure advance.'),
  Problem('Circles look like polygons', 'Shape', 'Low resolution in the model export.', 'Export the model with finer facets.'),
  Problem('Part leans or is skewed', 'Shape', 'The frame isn\'t square.', 'Measure a skew test print and set skew correction.'),
  Problem('Spaghetti mid-print', 'Shape', 'The part came loose or a section had nothing to sit on.', 'Improve adhesion, add supports, and use the camera failure watch.'),
  // Supports
  Problem('Supports won\'t come off', 'Supports', 'Interface gap too small.', 'Raise the support Z distance or use a different interface material.'),
  Problem('Surface under supports is rough', 'Supports', 'Interface too sparse or gap too big.', 'Add support interface layers and tune the top Z distance.'),
  Problem('Supports fall over', 'Supports', 'Tall, thin supports with poor adhesion.', 'Use tree supports or add a support brim.'),
  Problem('Supports in places that don\'t need them', 'Supports', 'Automatic supports with a low threshold.', 'Raise the overhang angle threshold or paint supports by hand.'),
  // Machine
  Problem('Grinding or clicking noise from an axis', 'Machine', 'A belt skipping, a dry rail or a loose pulley.', 'Check belts and pulleys, and clean and lubricate the rails.'),
  Problem('Printer shakes badly at speed', 'Machine', 'Loose frame or feet on a wobbly surface.', 'Tighten the frame and put the printer on a solid surface; rerun input shaping.'),
  Problem('Homing fails', 'Machine', 'Endstop or sensorless homing not triggering.', 'Check QUERY_ENDSTOPS; clean the endstop; check its cable.'),
  Problem('Probe readings vary', 'Machine', 'Dirty nozzle, loose probe or toolhead.', 'Clean the nozzle, tighten the probe, and test with PROBE_ACCURACY.'),
  Problem('Nozzle crashes into the bed', 'Machine', 'Wrong Z offset or the probe didn\'t trigger.', 'Stop the printer, check the probe with QUERY_PROBE, then recalibrate the Z offset.'),
  Problem('Fan noisy or slow', 'Machine', 'Dust, a bad bearing or plastic in the blades.', 'Clean or replace the fan.'),
  Problem('Belts slip', 'Machine', 'Loose belt tension.', 'Tension the belts as the printer\'s manual says.'),
  Problem('Bed doesn\'t heat', 'Machine', 'Heater, wiring, fuse, or the thermistor.', 'Check the temperature graph; if it never rises, check the heater wiring and power.'),
  Problem('Printer turns off by itself', 'Machine', 'Idle timeout, a power problem, or a shutdown error.', 'Check the console for errors; the idle timeout turns motors and heaters off when nothing happens.'),
  Problem('Motors get very hot', 'Machine', 'Driver current set high.', 'Lower run_current in printer.cfg and improve cooling.'),
  Problem('Printer keeps losing Wi-Fi', 'Machine', 'Weak signal or power-saving Wi-Fi.', 'Move the router or printer, use an extender, or a cable if the printer has one.'),
  // Temperature
  Problem('Temperature swings up and down', 'Temperature', 'Heater not tuned, or a fan blowing on the block.', 'Run PID_CALIBRATE at printing temperature and use a silicone sock.'),
  Problem('Heater error: not heating at expected rate', 'Temperature', 'Loose thermistor or heater, sock missing, or a fan on the block.', 'Check the hotend wiring and sock, then FIRMWARE_RESTART.'),
  Problem('Bed takes ages to heat', 'Temperature', 'Big bed or a cold room.', 'Preheat early and use an enclosure; the app can preheat from your phone.'),
  Problem('Temperature reads wrong', 'Temperature', 'Wrong sensor type in printer.cfg or a damaged thermistor.', 'Check sensor_type and the thermistor wiring.'),
  Problem('Chamber gets too hot for PLA', 'Temperature', 'Enclosure closed with PLA.', 'Open the door or lid for PLA and PETG; keep it closed for ABS/ASA.'),
  // Multi-colour
  Problem('Colours bleed into each other', 'Multi-colour', 'Not enough purge after a change.', 'Raise the purge volume, especially going from dark to light.'),
  Problem('Filament change fails', 'Multi-colour', 'A bad tip on the filament or a sticky path.', 'Check the tip shape (cooling moves) and that the path is clear.'),
  Problem('Lots of waste', 'Multi-colour', 'Purge per change times many changes.', 'Purge into infill or objects, and group colours to cut the number of changes.'),
  Problem('Prime tower falls over', 'Multi-colour', 'Tall thin tower or poor adhesion.', 'Widen the tower, add a brim, and slow it down.'),
  // App
  Problem('Camera shows nothing', 'Camera and app', 'Camera service off, or another app is using it.', 'Check the camera on the printer\'s web page; some cameras allow one viewer.'),
  Problem('Camera is laggy', 'Camera and app', 'Weak Wi-Fi or a large picture.', 'Lower the camera resolution or frame rate, or use WebRTC when available.'),
  Problem('App says Connecting forever', 'Camera and app', 'Printer off, different network, or the wrong address/port.', 'Check the printer is on, you\'re on the same Wi-Fi, and the address and port.'),
  Problem('Upload fails', 'Camera and app', 'Disk full or a too-large file.', 'Free space on the printer (Files, Tidy up) and try again.'),
  Problem('Thumbnails don\'t show', 'Camera and app', 'The slicer didn\'t add them.', 'Turn on G-code thumbnails in the slicer\'s printer settings (e.g. 300x300 PNG).'),
  Problem('Print time estimate is way off', 'Camera and app', 'The slicer\'s acceleration doesn\'t match the printer.', 'Match the slicer\'s machine limits to printer.cfg; the app also learns from finished prints.'),
  Problem('No notifications arrive', 'Camera and app', 'Notifications blocked or quiet hours on.', 'Allow notifications for the app and check Settings, Notifications.'),
// More problems
  Problem('First layer lines are round, not flat', 'First layer', 'Nozzle a bit too high.', 'Lower the Z offset until the lines are slightly flattened.'),
  Problem('Brim won\'t come off cleanly', 'First layer', 'Brim gap too small or nozzle too low.', 'Use a small brim gap (0.1 mm) or "brim ears" only at corners.'),
  Problem('Print sticks too well and damages the plate', 'First layer', 'Too much squish or a too-hot bed for the material.', 'Lower the bed temperature, use a release layer (glue), and let it cool before removing.'),
  Problem('Small parts get knocked over', 'First layer', 'Tiny contact area.', 'Add a brim and lower the travel speed, or print them with a raft.'),
  Problem('Lines in the first layer have a wavy edge', 'First layer', 'Too much squish pushes plastic sideways.', 'Raise the Z offset a little.'),
  Problem('Bottom surface shows the plate texture unevenly', 'First layer', 'Uneven first-layer height.', 'Re-probe the bed mesh and check the plate is clean and flat.'),
  Problem('Lines on the wall at every layer start', 'Surface', 'Layer changes at the same spot.', 'Set the seam to random or hide it in a corner.'),
  Problem('Diagonal ridges on walls', 'Surface', 'Z or belt issues, or a loose part.', 'Check pulleys, belts and the toolhead for play.'),
  Problem('Moire pattern on walls', 'Surface', 'Motor or driver noise at certain speeds.', 'Try a different outer wall speed; check the driver settings.'),
  Problem('Gaps between walls and top surface', 'Surface', 'Too little overlap or under-extrusion.', 'Raise infill/wall overlap and calibrate flow.'),
  Problem('Holes in thin walls', 'Surface', 'Walls thinner than two lines.', 'Turn on thin wall detection or thicken the model\'s walls.'),
  Problem('Shiny and matte stripes', 'Surface', 'Speed or temperature changes between features.', 'Keep speeds steadier; set a minimum layer time.'),
  Problem('Ghost image of the infill on the walls', 'Surface', 'Infill showing through thin walls.', 'Add a wall or print infill after walls.'),
  Problem('Fine details look blobby', 'Surface', 'Too hot or too little cooling.', 'Lower the temperature and add fan for that section.'),
  Problem('Top layers have gaps along the edges', 'Surface', 'Pressure lag at the start of lines.', 'Tune pressure advance and turn on gap fill.'),
  Problem('Extrusion gets thinner as the print goes on', 'Extrusion', 'Heat creep or the spool snagging.', 'Check the hotend fan and that the spool turns freely.'),
  Problem('Filament snaps in the tube', 'Extrusion', 'Brittle, old or wet filament (common with PLA).', 'Dry the filament, or replace a very old spool.'),
  Problem('Extruder skips at retractions', 'Extrusion', 'Retraction too fast or too long.', 'Lower retraction speed and length.'),
  Problem('Lines start late after travel', 'Extrusion', 'Ooze during travel empties the nozzle.', 'Lower the temperature a little and tune retraction and wipe.'),
  Problem('Big blob at the start of the print', 'Extrusion', 'Ooze while heating.', 'Use a purge line and a wipe before the first layer.'),
  Problem('Under-extrusion only on one side', 'Extrusion', 'Partial clog or a nozzle not tightened square.', 'Clean or replace the nozzle.'),
  Problem('Infill is weak or stringy', 'Strength', 'Infill printed too fast.', 'Lower the infill speed or the volumetric limit.'),
  Problem('PLA part sags in a hot car', 'Strength', 'PLA softens around 55-60 °C.', 'Use PETG or ASA, or anneal heat-resistant PLA.'),
  Problem('Clips and hinges snap', 'Strength', 'Brittle material or wrong orientation.', 'Use PETG or nylon and print with layers along the bend.'),
  Problem('Threads don\'t fit', 'Shape', 'Too tight a tolerance for printing.', 'Scale the hole, or tap the thread after printing.'),
  Problem('Parts don\'t fit together', 'Shape', 'No clearance between parts.', 'Leave 0.2-0.4 mm clearance in the model.'),
  Problem('First few layers wider than the rest', 'Shape', 'Elephant foot.', 'Use elephant foot compensation or a chamfer on the bottom edge.'),
  Problem('Model is smaller in Z than expected', 'Shape', 'Z steps or rotation distance off.', 'Check the Z rotation_distance in printer.cfg.'),
  Problem('Circles come out oval', 'Shape', 'Loose belt or uneven belt tension.', 'Tension both belts evenly; check the frame is square.'),
  Problem('Tall print leans to one side', 'Shape', 'Small layer shifts building up.', 'Lower acceleration and check belts and pulleys.'),
  Problem('Support marks on the part', 'Supports', 'Interface too close or too dense.', 'Raise the Z distance a little; try a breakaway material.'),
  Problem('Tree supports collapse', 'Supports', 'Branches too thin or too steep.', 'Raise branch diameter and lower the branch angle.'),
  Problem('Bed mesh looks very wavy', 'Machine', 'A warped plate, a loose probe or a dirty bed.', 'Clean the plate, check the probe mount, and compare a few meshes.'),
  Problem('Z offset keeps changing', 'Machine', 'Thermal expansion or a loose part.', 'Heat soak before probing; tighten the nozzle and probe.'),
  Problem('Printer is very loud', 'Machine', 'StealthChop off, dry rails, or fans.', 'Lubricate rails; check fans; consider StealthChop for slow moves.'),
  Problem('Toolhead wobbles', 'Machine', 'Loose eccentric nuts or a worn carriage.', 'Adjust the wheels or the carriage so there\'s no play.'),
  Problem('Hotend fan always on', 'Machine', 'Normal: it runs while the hotend is above 50 °C.', 'Nothing to fix; it protects the hotend.'),
  Problem('Printer shuts down with "ADC out of range"', 'Temperature', 'A thermistor is unplugged, broken or over its limit.', 'Check the sensor wiring; see the console\'s Explain for details.'),
  Problem('Chamber never gets warm', 'Temperature', 'Open enclosure or a small heater.', 'Close gaps and doors; heat-soak longer with the bed on.'),
  Problem('Nozzle temperature drops when the fan starts', 'Temperature', 'The part fan blows on the block.', 'Use a silicone sock and PID tune with the fan on.'),
  Problem('Colours on the wrong parts', 'Multi-colour', 'Filament mapping doesn\'t match the slots.', 'Check which slot holds which filament before starting.'),
  Problem('Multi-colour print takes forever', 'Multi-colour', 'Many colour changes per layer.', 'Combine colours, use fewer layers with many colours, or a bigger purge into infill.'),
  Problem('Timelapse is jumpy', 'Camera and app', 'Frames at different places or a moving camera.', 'Park for each frame (hyperlapse off) and fix the camera firmly.'),
  Problem('Camera picture is upside down', 'Camera and app', 'The camera is mounted rotated.', 'Use the camera\'s Adjust menu to rotate or mirror the picture.'),
  Problem('Can\'t reach the printer away from home', 'Camera and app', 'No remote access set up.', 'Pair the home bridge (relay) in the printer\'s settings.'),
];
