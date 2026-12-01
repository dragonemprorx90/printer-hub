// What each printer.cfg and moonraker.conf section is for, shown on the
// Help page's Config tab and when reading a config file in Files.
// Checked by test/core_content_test.dart.

class ConfigSection {
  final String name, file, summary;
  const ConfigSection(this.name, this.file, this.summary);
}

/// The reference entry for a section header line like "[stepper_z1]" or
/// "[gcode_macro PRINT_START]" (matched on its first word, trailing digits
/// dropped), or null.
ConfigSection? sectionFor(String header) {
  final m = RegExp(r'^\s*\[([a-z0-9_]+)').firstMatch(header.toLowerCase());
  if (m == null) return null;
  final word = m[1]!;
  for (final w in [word, word.replaceFirst(RegExp(r'\d+$'), '')]) {
    for (final s in configSections) {
      if (s.name == w) return s;
    }
  }
  return null;
}

const configSections = <ConfigSection>[
  // printer.cfg: core
  ConfigSection('mcu', 'printer.cfg', 'The main printer board: its serial port or CAN id.'),
  ConfigSection('printer', 'printer.cfg', 'Kinematics (cartesian, corexy, delta) and the speed and acceleration limits.'),
  ConfigSection('stepper_x', 'printer.cfg', 'The X motor: pins, rotation_distance, endstop and travel limits.'),
  ConfigSection('stepper_y', 'printer.cfg', 'The Y motor: pins, rotation_distance, endstop and travel limits.'),
  ConfigSection('stepper_z', 'printer.cfg', 'The Z motor (extra ones are stepper_z1, z2...): pins, endstop and limits.'),
  ConfigSection('stepper_a', 'printer.cfg', 'A delta tower motor (also stepper_b, stepper_c).'),
  ConfigSection('extruder', 'printer.cfg', 'The hotend and extruder: heater and sensor pins, nozzle size, rotation_distance, temperature limits, pressure advance.'),
  ConfigSection('extruder_stepper', 'printer.cfg', 'An extra extruder motor that can be synced to an extruder.'),
  ConfigSection('heater_bed', 'printer.cfg', 'The heated bed: heater and sensor pins, temperature limits and control.'),
  ConfigSection('heater_generic', 'printer.cfg', 'Any other heater, e.g. a chamber heater.'),
  ConfigSection('verify_heater', 'printer.cfg', 'The safety check that a heater actually heats; tune it if you get false alarms.'),
  ConfigSection('homing_heaters', 'printer.cfg', 'Turns heaters off while homing or probing (for noise-sensitive probes).'),
  ConfigSection('thermistor', 'printer.cfg', 'A custom thermistor curve.'),
  ConfigSection('adc_temperature', 'printer.cfg', 'A custom temperature sensor made from voltage or resistance readings.'),
  ConfigSection('temperature_sensor', 'printer.cfg', 'A read-only temperature sensor (board, host, chamber).'),
  ConfigSection('temperature_probe', 'printer.cfg', 'A probe temperature sensor used for drift compensation.'),
  ConfigSection('temperature_fan', 'printer.cfg', 'A fan that runs to hold a temperature (e.g. electronics or chamber exhaust).'),
  ConfigSection('include', 'printer.cfg', 'Pulls another config file in (macros.cfg, mainsail.cfg...).'),
  ConfigSection('board_pins', 'printer.cfg', 'Friendly aliases for board pins.'),
  ConfigSection('duplicate_pin_override', 'printer.cfg', 'Allows the same pin in several sections on purpose.'),
  ConfigSection('multi_pin', 'printer.cfg', 'Drives several pins as one.'),
  // Homing and levelling
  ConfigSection('safe_z_home', 'printer.cfg', 'Homes Z at a set XY spot (the bed centre) and lifts Z first.'),
  ConfigSection('homing_override', 'printer.cfg', 'Replaces G28 with your own homing steps.'),
  ConfigSection('endstop_phase', 'printer.cfg', 'More precise homing using the stepper driver\'s phase.'),
  ConfigSection('probe', 'printer.cfg', 'A generic Z probe: pin, offsets from the nozzle, speed and samples.'),
  ConfigSection('bltouch', 'printer.cfg', 'A BLTouch probe: sensor and control pins, offsets.'),
  ConfigSection('smart_effector', 'printer.cfg', 'The Duet Smart Effector probe for deltas.'),
  ConfigSection('probe_eddy_current', 'printer.cfg', 'An eddy-current probe (LDC1612) for fast bed scans.'),
  ConfigSection('load_cell', 'printer.cfg', 'A load cell sensor.'),
  ConfigSection('load_cell_probe', 'printer.cfg', 'Probing by feeling the nozzle touch the bed with a load cell.'),
  ConfigSection('bed_mesh', 'printer.cfg', 'Bed mesh probing: area, number of points, fade height, algorithm.'),
  ConfigSection('bed_tilt', 'printer.cfg', 'Simple tilt compensation from three or more probe points.'),
  ConfigSection('bed_screws', 'printer.cfg', 'Positions of the bed screws for the BED_SCREWS_ADJUST paper test.'),
  ConfigSection('screws_tilt_adjust', 'printer.cfg', 'Bed screw positions and thread type for SCREWS_TILT_CALCULATE.'),
  ConfigSection('z_tilt', 'printer.cfg', 'Z motor positions and probe points for Z_TILT_ADJUST.'),
  ConfigSection('quad_gantry_level', 'printer.cfg', 'Gantry corners and probe points for QUAD_GANTRY_LEVEL.'),
  ConfigSection('skew_correction', 'printer.cfg', 'Enables SET_SKEW to correct a frame that isn\'t square.'),
  ConfigSection('z_thermal_adjust', 'printer.cfg', 'Corrects Z for frame expansion as the printer warms up.'),
  ConfigSection('axis_twist_compensation', 'printer.cfg', 'Corrects probe readings for a twisted X axis.'),
  ConfigSection('delta_calibrate', 'printer.cfg', 'Probe settings for DELTA_CALIBRATE.'),
  ConfigSection('manual_stepper', 'printer.cfg', 'A stepper you move with MANUAL_STEPPER (e.g. a filament cutter).'),
  ConfigSection('dual_carriage', 'printer.cfg', 'The second X carriage of an IDEX printer.'),
  // Motion helpers
  ConfigSection('input_shaper', 'printer.cfg', 'Vibration cancelling: shaper type and frequency per axis.'),
  ConfigSection('resonance_tester', 'printer.cfg', 'Which accelerometer and points SHAPER_CALIBRATE uses.'),
  ConfigSection('adxl345', 'printer.cfg', 'An ADXL345 accelerometer for input shaping.'),
  ConfigSection('lis2dw', 'printer.cfg', 'A LIS2DW accelerometer for input shaping.'),
  ConfigSection('mpu9250', 'printer.cfg', 'An MPU-9250/6050 accelerometer.'),
  ConfigSection('angle', 'printer.cfg', 'A magnetic angle sensor on a stepper.'),
  ConfigSection('firmware_retraction', 'printer.cfg', 'Retraction done by the printer (G10/G11) instead of the slicer.'),
  ConfigSection('gcode_arcs', 'printer.cfg', 'Enables G2/G3 arc moves.'),
  ConfigSection('force_move', 'printer.cfg', 'Allows moving steppers without homing (FORCE_MOVE).'),
  ConfigSection('exclude_object', 'printer.cfg', 'Lets you cancel single objects during a print.'),
  // Steppers drivers
  ConfigSection('tmc2209', 'printer.cfg', 'TMC2209 driver settings: uart pin, run current, stealthChop.'),
  ConfigSection('tmc2208', 'printer.cfg', 'TMC2208 driver settings: uart pin, run current.'),
  ConfigSection('tmc2130', 'printer.cfg', 'TMC2130 driver settings: SPI pin, run current.'),
  ConfigSection('tmc2240', 'printer.cfg', 'TMC2240 driver settings.'),
  ConfigSection('tmc2660', 'printer.cfg', 'TMC2660 driver settings.'),
  ConfigSection('tmc5160', 'printer.cfg', 'TMC5160 driver settings: SPI pin, run current (high-current drivers).'),
  ConfigSection('ad5206', 'printer.cfg', 'A digital potentiometer that sets driver current on older boards.'),
  ConfigSection('mcp4451', 'printer.cfg', 'A digital potentiometer for driver current.'),
  ConfigSection('mcp4728', 'printer.cfg', 'A DAC that sets driver current.'),
  ConfigSection('mcp4018', 'printer.cfg', 'A digital potentiometer for driver current.'),
  // Fans, lights, pins
  ConfigSection('fan', 'printer.cfg', 'The part cooling fan (M106/M107).'),
  ConfigSection('heater_fan', 'printer.cfg', 'A fan that runs while a heater is hot (the hotend fan).'),
  ConfigSection('controller_fan', 'printer.cfg', 'A fan that runs while motors or heaters are on (electronics).'),
  ConfigSection('fan_generic', 'printer.cfg', 'A fan you set with SET_FAN_SPEED (chamber, auxiliary).'),
  ConfigSection('output_pin', 'printer.cfg', 'A pin you switch with SET_PIN (lights, buzzer).'),
  ConfigSection('pwm_tool', 'printer.cfg', 'A pin driven in sync with moves (lasers, spindles).'),
  ConfigSection('pwm_cycle_time', 'printer.cfg', 'A PWM pin with a changeable cycle time.'),
  ConfigSection('static_digital_output', 'printer.cfg', 'Pins set once at start-up.'),
  ConfigSection('led', 'printer.cfg', 'Plain LEDs on PWM pins.'),
  ConfigSection('neopixel', 'printer.cfg', 'Addressable RGB LEDs (WS2812).'),
  ConfigSection('dotstar', 'printer.cfg', 'Addressable LEDs (APA102).'),
  ConfigSection('pca9533', 'printer.cfg', 'An I2C LED driver.'),
  ConfigSection('pca9632', 'printer.cfg', 'An I2C LED driver.'),
  ConfigSection('servo', 'printer.cfg', 'A servo you move with SET_SERVO.'),
  ConfigSection('gcode_button', 'printer.cfg', 'A button that runs G-code when pressed or released.'),
  ConfigSection('sx1509', 'printer.cfg', 'An I2C pin expander.'),
  // Filament
  ConfigSection('filament_switch_sensor', 'printer.cfg', 'A runout switch: pauses when filament runs out.'),
  ConfigSection('filament_motion_sensor', 'printer.cfg', 'A sensor that notices filament stopped moving (jam or runout).'),
  ConfigSection('hall_filament_width_sensor', 'printer.cfg', 'Measures filament width with hall sensors.'),
  ConfigSection('tsl1401cl_filament_width_sensor', 'printer.cfg', 'Measures filament width with a light sensor.'),
  ConfigSection('palette2', 'printer.cfg', 'Mosaic Palette 2 multi-material support.'),
  // Macros and state
  ConfigSection('gcode_macro', 'printer.cfg', 'A macro: a named list of G-code (PRINT_START, PAUSE, M600...).'),
  ConfigSection('delayed_gcode', 'printer.cfg', 'G-code that runs after a delay or at start-up.'),
  ConfigSection('save_variables', 'printer.cfg', 'A file where SAVE_VARIABLE keeps values across restarts.'),
  ConfigSection('idle_timeout', 'printer.cfg', 'What happens (and when) if the printer sits idle: motors and heaters off.'),
  ConfigSection('virtual_sdcard', 'printer.cfg', 'The folder of print files; needed to print from the app.'),
  ConfigSection('sdcard_loop', 'printer.cfg', 'Repeating parts of a file (belt printers).'),
  ConfigSection('pause_resume', 'printer.cfg', 'Enables PAUSE and RESUME.'),
  ConfigSection('respond', 'printer.cfg', 'Enables M118 and RESPOND messages in the console.'),
  ConfigSection('display_status', 'printer.cfg', 'Tracks M73 progress and M117 messages for apps.'),
  ConfigSection('print_stats', 'printer.cfg', 'Tracks the current print (always present).'),
  ConfigSection('gcode_move', 'printer.cfg', 'G-code position and offsets (always present).'),
  // Display
  ConfigSection('display', 'printer.cfg', 'An LCD on the printer: type and pins.'),
  ConfigSection('display_data', 'printer.cfg', 'What the LCD shows in each spot.'),
  ConfigSection('display_template', 'printer.cfg', 'A reusable display or LED template.'),
  ConfigSection('display_glyph', 'printer.cfg', 'A custom icon for the LCD.'),
  ConfigSection('menu', 'printer.cfg', 'Custom LCD menu entries.'),
  // Extras on hosts and boards
  ConfigSection('samd_sercom', 'printer.cfg', 'Serial bus pins on SAMD boards.'),
  ConfigSection('adc_scaled', 'printer.cfg', 'Scaled analog readings on boards that need it.'),
  ConfigSection('replicape', 'printer.cfg', 'The Replicape board for the BeagleBone.'),
  ConfigSection('gcode_shell_command', 'printer.cfg', 'Runs a shell command from G-code (a third-party add-on).'),
  // moonraker.conf
  ConfigSection('server', 'moonraker.conf', 'Moonraker\'s address, port and Klipper socket.'),
  ConfigSection('file_manager', 'moonraker.conf', 'File handling: object processing for cancel-object, upload checks.'),
  ConfigSection('authorization', 'moonraker.conf', 'Who may connect: trusted_clients, CORS domains, API keys.'),
  ConfigSection('database', 'moonraker.conf', 'Where Moonraker keeps its database.'),
  ConfigSection('data_store', 'moonraker.conf', 'How many temperature readings and console lines Moonraker keeps.'),
  ConfigSection('job_queue', 'moonraker.conf', 'The print queue: auto-start and the delay between jobs.'),
  ConfigSection('job_state', 'moonraker.conf', 'Hooks that react to print state changes.'),
  ConfigSection('history', 'moonraker.conf', 'Print history (enabled by default).'),
  ConfigSection('octoprint_compat', 'moonraker.conf', 'Lets slicers upload as if this were OctoPrint.'),
  ConfigSection('update_manager', 'moonraker.conf', 'What the updater manages: Klipper, Moonraker, web UIs, add-ons.'),
  ConfigSection('power', 'moonraker.conf', 'Smart plugs and relays the app can switch (one section per device).'),
  ConfigSection('webcam', 'moonraker.conf', 'Camera stream and snapshot addresses.'),
  ConfigSection('spoolman', 'moonraker.conf', 'The Spoolman server for spool tracking.'),
  ConfigSection('notifier', 'moonraker.conf', 'Push notifications through Apprise.'),
  ConfigSection('mqtt', 'moonraker.conf', 'Publishes printer state to an MQTT broker (Home Assistant).'),
  ConfigSection('timelapse', 'moonraker.conf', 'moonraker-timelapse settings: frames, output folder.'),
  ConfigSection('announcements', 'moonraker.conf', 'News feeds shown in web interfaces.'),
  ConfigSection('machine', 'moonraker.conf', 'Host system settings (service provider, validation).'),
  ConfigSection('secrets', 'moonraker.conf', 'A file with passwords referenced by other sections.'),
  ConfigSection('zeroconf', 'moonraker.conf', 'Announces the printer on the network (mDNS).'),
  ConfigSection('sensor', 'moonraker.conf', 'Extra sensors read over MQTT (one section per sensor).'),
  ConfigSection('simplyprint', 'moonraker.conf', 'The SimplyPrint cloud connection.'),
  ConfigSection('ldap', 'moonraker.conf', 'Sign-in through an LDAP server.'),
  ConfigSection('button', 'moonraker.conf', 'A GPIO button on the host that runs a command.'),
  ConfigSection('wled', 'moonraker.conf', 'WLED light strips controlled from Moonraker.'),
  ConfigSection('preprocessor', 'moonraker.conf', 'Processing run on uploaded files.'),
  ConfigSection('crowsnest', 'crowsnest.conf', 'The camera streaming service: resolution, frame rate, mode.'),
];
