// Step-by-step how-tos for the Help page's Guides tab: calibration,
// maintenance and everyday jobs. Text only: nothing here sends anything to
// a printer. Checked by test/core_content_test.dart.

class HowTo {
  final String title, area;
  final List<String> steps;
  const HowTo(this.title, this.area, this.steps);
}

/// How-tos whose title, area or steps mention [q].
List<HowTo> searchHowTos(String q) {
  final s = q.trim().toLowerCase();
  return [
    for (final h in howTos)
      if (s.isEmpty || h.title.toLowerCase().contains(s) || h.area.toLowerCase().contains(s) || h.steps.any((x) => x.toLowerCase().contains(s))) h,
  ];
}

const howTos = <HowTo>[
  // Calibration
  HowTo('Set the Z offset with the paper test', 'Calibration', [
    'Heat the bed (and nozzle) to printing temperature: things grow when hot.',
    'Home the printer (G28).',
    'Run PROBE_CALIBRATE (with a probe) or Z_ENDSTOP_CALIBRATE (with a Z endstop).',
    'Slide a sheet of paper under the nozzle and lower it with TESTZ Z=-0.1 until the paper just drags.',
    'Fine-tune with TESTZ Z=-0.01 / Z=+0.01, then ACCEPT.',
    'Run SAVE_CONFIG to keep it (Klipper restarts).',
    'Print a first-layer test and babystep if needed.',
  ]),
  HowTo('Fine-tune the first layer live', 'Calibration', [
    'Start a print with a big flat first layer (a first-layer test square).',
    'Watch the lines as they go down.',
    'Gaps between lines: Control, Fine tuning, "Closer 0.01" a few times.',
    'Rough or scraped lines: "Higher 0.01".',
    'When it looks right, keep it: Z_OFFSET_APPLY_PROBE (or Z_OFFSET_APPLY_ENDSTOP), then SAVE_CONFIG after the print.',
  ]),
  HowTo('Make a bed mesh', 'Calibration', [
    'Clean the plate and heat the bed to your usual temperature.',
    'Home the printer.',
    'Run BED_MESH_CALIBRATE (add ADAPTIVE=1 to probe only the print area).',
    'Check the result with BED_MESH_OUTPUT, or the mesh view in the app.',
    'Save it: BED_MESH_PROFILE SAVE=default, then SAVE_CONFIG.',
    'Make sure your start macro loads or probes a mesh before printing.',
  ]),
  HowTo('Level the bed screws', 'Calibration', [
    'Heat the bed and home the printer.',
    'Run SCREWS_TILT_CALCULATE (needs [screws_tilt_adjust] in printer.cfg).',
    'Turn each screw as the console says, e.g. "CW 00:15" is a quarter turn clockwise.',
    'Run it again until every screw shows 00:00 to 00:05.',
    'Make a new bed mesh afterwards.',
  ]),
  HowTo('Tune the nozzle heater (PID)', 'Calibration', [
    'Let the printer cool to room temperature.',
    'Turn the part cooling fan to your usual printing speed (it affects the result).',
    'Run PID_CALIBRATE HEATER=extruder TARGET=220 (use your usual temperature).',
    'Wait for "PID parameters" in the console (a few minutes).',
    'Run SAVE_CONFIG to keep them.',
  ]),
  HowTo('Tune the bed heater (PID)', 'Calibration', [
    'Start with the bed cool.',
    'Run PID_CALIBRATE HEATER=heater_bed TARGET=60 (your usual bed temperature).',
    'Wait for it to finish; it heats and cools several times.',
    'Run SAVE_CONFIG.',
  ]),
  HowTo('Calibrate input shaping', 'Calibration', [
    'Fit an accelerometer (ADXL345 or similar) and check it with ACCELEROMETER_QUERY.',
    'Home the printer.',
    'Run SHAPER_CALIBRATE; the printer shakes for a few minutes.',
    'Read the suggested shaper and max_accel in the console.',
    'Run SAVE_CONFIG to keep it.',
  ]),
  HowTo('Tune pressure advance', 'Calibration', [
    'Slice a pressure advance test (Orca has one under Calibration).',
    'Print it and look for the sharpest corners and most even lines.',
    'Set the value from the best section: Control, Fine tuning, "Set exact".',
    'Put it in the filament profile in the slicer, or in [extruder] pressure_advance.',
  ]),
  HowTo('Calibrate the extruder (rotation distance)', 'Calibration', [
    'Heat the nozzle to printing temperature.',
    'Mark the filament 120 mm above the extruder.',
    'Extrude 100 mm slowly (Control, Extruder, 50 mm twice).',
    'Measure what\'s left to the mark: 20 mm means it\'s right.',
    'New rotation_distance = old × (actual extruded ÷ 100).',
    'Put it in [extruder] rotation_distance and RESTART.',
  ]),
  HowTo('Calibrate flow', 'Calibration', [
    'Slice the slicer\'s flow calibration test.',
    'Print it and pick the smoothest top surface.',
    'Put that flow ratio in the filament profile in the slicer.',
  ]),
  HowTo('Find the best temperature for a filament', 'Calibration', [
    'Slice a temperature tower (Orca: Calibration, Temperature).',
    'Print it; each section is printed hotter or cooler.',
    'Pick the section with the best surface, bridges and least stringing.',
    'Use that temperature in the filament profile.',
  ]),
  HowTo('Tune retraction', 'Calibration', [
    'Dry the filament first: wet filament strings whatever you do.',
    'Slice a retraction test (Orca: Calibration, Retraction).',
    'Print it and pick the height with the fewest strings.',
    'Use that length in the filament or printer profile.',
  ]),
  HowTo('Check the probe is reliable', 'Calibration', [
    'Home the printer and heat it as for printing.',
    'Run PROBE_ACCURACY (10 samples by default).',
    'A range under about 0.01 mm is great; much more means a loose probe or dirty nozzle.',
  ]),
  // Maintenance
  HowTo('Clear a clog with a cold pull', 'Maintenance', [
    'Heat the nozzle to printing temperature and push some filament through.',
    'Set the nozzle to about 90 °C for PLA (130 °C for PETG, 160 °C for ABS) and let it cool to that.',
    'Pull the filament out firmly in one go.',
    'Cut off the tip (it should show the nozzle\'s shape and any dirt) and repeat until it comes out clean.',
  ]),
  HowTo('Change the nozzle', 'Maintenance', [
    'Heat the hotend to about 250 °C (the nozzle must be hot to loosen).',
    'Hold the heat block with a spanner and unscrew the nozzle carefully; it\'s very hot.',
    'Screw in the new nozzle and tighten it gently while hot.',
    'Set nozzle_diameter if the size changed, then recalibrate the Z offset.',
  ]),
  HowTo('Load filament', 'Maintenance', [
    'Heat the nozzle for the material (Control, "Heat for a material").',
    'Cut the filament tip at an angle.',
    'Push it into the extruder until it grips, or run LOAD_FILAMENT if your printer has it.',
    'Extrude until the new colour comes out clean.',
  ]),
  HowTo('Unload filament', 'Maintenance', [
    'Heat the nozzle for the material that\'s loaded.',
    'Retract 10 mm, wait a moment, then pull the filament out (or run UNLOAD_FILAMENT).',
    'Clip the loose end to the spool so it doesn\'t tangle.',
  ]),
  HowTo('Dry filament', 'Maintenance', [
    'Look up the drying temperature in Help, Materials.',
    'Dry in a filament dryer (or a printer\'s drying box) for the hours shown.',
    'Store it sealed with desiccant afterwards.',
  ]),
  HowTo('Clean the build plate', 'Maintenance', [
    'Let the plate cool and take it off.',
    'Wash it with warm water and dish soap; rinse well.',
    'Dry it with a clean paper towel and don\'t touch the surface after.',
    'Between washes, wipe with isopropyl alcohol.',
  ]),
  HowTo('Check the belts', 'Maintenance', [
    'Turn the motors off (M84) so the toolhead moves freely.',
    'Pluck each belt: both should sound about the same.',
    'Tighten loose belts as the printer\'s manual describes.',
    'Run SHAPER_CALIBRATE again after a big change.',
  ]),
  HowTo('Clean and lubricate the rails', 'Maintenance', [
    'Turn the printer off.',
    'Wipe the rails and lead screws with a clean cloth.',
    'Put a thin film of light oil on linear rails, and a little grease on lead screws.',
    'Move each axis by hand to spread it.',
  ]),
  HowTo('Clean the extruder gears', 'Maintenance', [
    'Unload the filament and turn the printer off.',
    'Open the extruder and brush the plastic dust off the gears.',
    'Close it, reload the filament and test-extrude.',
  ]),
  // Recovering
  HowTo('Recover from a Klipper shutdown', 'Recovering', [
    'Read the error in the console; tap Explain for what it means.',
    'Fix the cause (a loose thermistor, a cable, a config typo).',
    'Run FIRMWARE_RESTART (Control, System, Firmware restart).',
    'If it shuts down again with the same error, the cause is still there.',
  ]),
  HowTo('Fix a config error after editing printer.cfg', 'Recovering', [
    'Read the error: it names the section and option.',
    'Fix the typo in printer.cfg (Mainsail or Fluidd\'s editor).',
    'RESTART Klipper.',
    'Look up any setting in Help, Config.',
  ]),
  HowTo('Rescue a print with a bad first layer', 'Recovering', [
    'If a corner lifts early, babystep closer (Control, Fine tuning).',
    'If one object fails, cancel just that object (Objects on the Overview).',
    'If everything is loose, cancel, clean the plate and start again.',
  ]),
  // App
  HowTo('Add a printer', 'App', [
    'On the home screen tap Find printers to scan your network, or Add by IP.',
    'Moonraker usually listens on port 7125 (4408 on some Creality printers).',
    'Tap Test to check the address before saving.',
  ]),
  HowTo('Reach your printers away from home', 'App', [
    'Set up the home bridge on a computer that stays on at home.',
    'Copy its remote access code into each printer\'s settings.',
    'Away from home the app connects through it automatically.',
  ]),
  HowTo('Back up the app\'s settings', 'App', [
    'Settings, Printers: Back up settings.',
    'Keep the file private: it holds your remote access codes.',
    'Restore it on a new device with Restore.',
  ]),
  HowTo('Get alerts when a print ends', 'App', [
    'Settings, Notifications: pick which alerts you want.',
    'Allow notifications for Printer Hub when asked.',
    'Set quiet hours if you don\'t want alerts at night (failures still come).',
  ]),
  HowTo('Print several files in a row', 'App', [
    'In Files, open each file and tap Queue (or select several and tap Queue).',
    'Reorder them in the queue panel.',
    'Start the queue; clear the plate before each one starts.',
  ]),
  HowTo('Print ABS or ASA without warping', 'Printing', [
    'Close the enclosure and heat the bed (100 °C) for 10–15 minutes first.',
    'Use a brim and a clean plate (glue helps on smooth PEI).',
    'Turn the part fan down (0–30%) except for bridges.',
    'Let the part cool in the closed printer before opening the door.',
  ]),
  HowTo('Print TPU (flexible)', 'Printing', [
    'Dry the filament.',
    'Print slowly: about 20–30 mm/s.',
    'Use little or no retraction.',
    'A direct-drive extruder works best; feed the filament without kinks.',
  ]),
  HowTo('Print PETG cleanly', 'Printing', [
    'Use a textured plate or glue stick: PETG bonds hard to smooth PEI.',
    'Raise the Z offset a little compared to PLA (less squish).',
    'Use moderate fan (30–60%).',
    'Dry it if it strings a lot.',
  ]),
  HowTo('Use carbon or glass fibre filament', 'Printing', [
    'Fit a hardened steel nozzle (0.4 or bigger, 0.6 is easier).',
    'Dry the filament.',
    'Expect a matte, stiff part; slow down a little for overhangs.',
  ]),
  HowTo('Anneal PLA for heat resistance', 'Printing', [
    'Print with plenty of walls and infill.',
    'Put the part in an oven at about 80 °C (check your filament\'s instructions).',
    'Hold for 30–60 minutes, then let it cool slowly in the oven.',
    'Expect a little shrinking: test with a small part first.',
  ]),
  HowTo('Embed nuts or magnets mid-print', 'Printing', [
    'In the slicer, find the layer where the pocket closes.',
    'Start the print and set Pause at layer for that layer (printer page, Quick actions).',
    'When it pauses, drop the parts in, keeping fingers clear of the nozzle.',
    'Resume.',
  ]),
  HowTo('Change filament mid-print', 'Printing', [
    'Pause the print (or use Pause at layer).',
    'Unload the filament, load the new one and extrude until clean.',
    'Remove the purged plastic from the nozzle.',
    'Resume.',
  ]),
  HowTo('Cancel one failed object', 'Printing', [
    'Turn on "label objects" in the slicer so objects can be cancelled.',
    'During the print, open Objects on the printer page.',
    'Pick the failed object and cancel it; the rest keep printing.',
  ]),
  HowTo('Find why a print failed', 'Recovering', [
    'Open the print in History and look at its pictures if it has them.',
    'Read the console around the time it failed; tap Explain on errors.',
    'Search Help, Print problems for what you saw.',
    'Note what you changed in History, so you can compare next time.',
  ]),
  HowTo('Update Klipper and Moonraker', 'Maintenance', [
    'Wait until no print is running.',
    'Update from the printer\'s web interface (Mainsail or Fluidd, update manager).',
    'If Klipper says the firmware is out of date, reflash the boards.',
    'Run FIRMWARE_RESTART and check the printer is ready.',
  ]),
  HowTo('Back up printer.cfg', 'Maintenance', [
    'Download printer.cfg (and included files) from the web interface\'s config editor.',
    'Keep a dated copy before big changes.',
    'Many setups can also commit the config folder to git automatically.',
  ]),
  HowTo('Check a printer\'s camera', 'App', [
    'Open the camera on the printer page; tap Adjust to rotate or mirror it.',
    'If it says no camera, check the webcam in the printer\'s web interface.',
    'Some cameras allow one viewer: close other apps using it.',
  ]),
  HowTo('Use the console safely', 'App', [
    'Type a command; the line under the field says what it does and what it risks.',
    'During a print, commands that move, heat or stop ask first.',
    'Tap ? for the full command reference, and Explain on any error.',
  ]),
  HowTo('Share printers with another device', 'App', [
    'Settings, Printers: Share printers shows a QR code.',
    'On the other device use Scan to import (or paste the code).',
    'API keys are included: share it only with your own devices.',
  ]),
  HowTo('Keep the screen on while watching a print', 'App', [
    'On the printer page tap "Keep screen on".',
    'Or turn it on for every print in Settings, Appearance.',
    'The Wall has its own switch for a spare tablet or TV.',
  ]),
  HowTo('Replace a PTFE tube', 'Maintenance', [
    'Heat the nozzle and unload the filament.',
    'Press the coupling collar and pull the old tube out.',
    'Cut the new tube square and to the same length.',
    'Push it fully home, hold the collar clip in place, and reload.',
  ]),
  HowTo('Read a bed mesh', 'Calibration', [
    'Open the mesh view (or run BED_MESH_OUTPUT).',
    'The range (highest minus lowest point) is what matters; under about 0.2 mm is fine for a mesh to correct.',
    'One corner much higher or lower: level the screws first.',
    'A bowl or dome shape is normal for heated beds.',
  ]),
  HowTo('Move a printer to a new address', 'App', [
    'Find its new IP (router, or Find printers).',
    'On the home screen open the printer\'s ⋯ menu, Edit, and change the address.',
    'Its colour, notes, groups and camera settings move with it.',
  ]),
  HowTo('Organise files with stars and tags', 'App', [
    'Open a file and tap the star to make it a favourite.',
    'Tap Tags to add words like gifts or spare parts.',
    'Search #gifts, or tap a tag on a file, to list every file with it.',
  ]),
  HowTo('Clean a dirty probe', 'Maintenance', [
    'Turn the printer off and let the toolhead cool.',
    'Wipe the probe tip and the nozzle with a soft cloth.',
    'Check the probe is tight in its mount.',
    'Test with PROBE_ACCURACY afterwards.',
  ]),
];
