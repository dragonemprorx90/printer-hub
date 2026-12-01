import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import 'core_materials.dart';
import 'core_util.dart';
import 'moonraker.dart';
import 'settings.dart';
import 'ui.dart';

class ControlTab extends StatefulWidget {
  final MoonrakerClient client;
  final Printer printer;
  const ControlTab({super.key, required this.client, required this.printer});
  @override
  State<ControlTab> createState() => _ControlTabState();
}

class _ControlTabState extends State<ControlTab> {
  // Small by default (a slip near the bed is a crash); remembered per printer.
  late double _step = settings.number('jogStep.${widget.printer.key}', 1).clamp(0.01, 100).toDouble();
  late int _extrude = const [1, 5, 10, 25, 50].contains(settings.number('extrudeLen.${widget.printer.key}', 10).round())
      ? settings.number('extrudeLen.${widget.printer.key}', 10).round()
      : 10;
  bool _moving = false; // a move from this pad is still running

  /// Runs one move at a time from the pad; the buttons stay locked until it
  /// finishes, so extra taps can't stack up.
  Future<void> _move(Future<void> Function() action) async {
    if (_moving) return;
    setState(() => _moving = true);
    try {
      await run(context, action);
    } finally {
      if (mounted) setState(() => _moving = false);
    }
  }

  Future<void> _jog(String axis, double mm) => _move(() async {
        final went = await c.jog(axis, mm);
        if (went != mm && mounted) {
          toast(context, 'Stopped at the bed (Z 0) after ${went.abs().toStringAsFixed(1)} mm.');
        }
      });
  final _macroCtl = TextEditingController();
  String _macroFilter = '';

  MoonrakerClient get c => widget.client;
  double? _minExtrude;
  bool _askingMin = false;

  /// Reads the printer's min_extrude_temp once it's connected.
  void _askMinExtrude() {
    if (_minExtrude != null || _askingMin || !c.status.online) return;
    _askingMin = true;
    c.minExtrudeTemp().then((v) {
      _askingMin = false;
      if (mounted && v != null) setState(() => _minExtrude = v);
    });
  }
  String get _favScope => 'macros.${widget.printer.key}';

  // Favourites and recent macros are settings (also changed from Overview):
  // redraw when they change, since the macro panel isn't rebuilt per status update.
  void _settingsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    settings.addListener(_settingsChanged);
  }

  @override
  void dispose() {
    settings.removeListener(_settingsChanged);
    _macroCtl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Macros and system don't show the status: built again when this tab
    // rebuilds or the printer's macro list changes, not on every status update.
    _macroCache = null;
    final system = _systemPanel();
    return StatusBuilder(
      client: c,
      builder: (context, s) {
        if (_macroCache == null || !identical(_macroSrc, c.allMacros) || !identical(_macroHelp, c.commandHelp)) {
          _macroSrc = c.allMacros;
          _macroHelp = c.commandHelp;
          _macroCache = _macroPanel();
        }
        final macros = _macroCache!;
        final busy = s.state == 'printing' || s.state == 'paused';
        final move = _movePanel(s, busy);
        final extruder = _extruderPanel(s, busy);
        final tune = _tunePanel(s);
        final offsets = _offsetPanel(s);
        const gap = SizedBox(height: 16, width: 16);
        return LayoutBuilder(builder: (context, cons) {
          if (cons.maxWidth >= 860) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              // Capped on very wide windows.
              child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1400), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                    child: Column(
                        children: staggered([move, gap, extruder, gap, offsets, gap, system]))),
                gap,
                Expanded(child: Column(children: staggered([tune, gap, macros]))),
              ]))),
            );
          }
          return ListView(padding: const EdgeInsets.all(16), children: staggered([
            move, gap, extruder, gap, offsets, gap, tune, gap, macros, gap, system,
          ]));
        });
      },
    );
  }

  Widget _movePanel(PrinterStatus s, bool busy) {
    final pos = s.position;
    String p(int i) => i < pos.length ? pos[i].toStringAsFixed(1) : '—';
    final locked = busy || _moving || !s.online;
    Widget jog(String axis, double dir, IconData icon) => _PadButton(
          icon: icon,
          tooltip: axis == 'Z'
              ? (dir > 0 ? 'Z+: nozzle farther from the bed' : 'Z−: nozzle closer to the bed (stops at Z 0)')
              : '$axis${dir > 0 ? '+' : '−'}',
          onPressed: locked ? null : () => _jog(axis, dir * _step),
        );
    Widget caption(String t) => Text(t, style: T.caption.copyWith(color: C.muted));
    return Panel(
      title: 'Move',
      icon: Icons.open_with_rounded,
      trailing: Tooltip(
        message: 'Copy the position',
        child: InkWell(
          // Tap to copy the position (for notes or a macro).
          onTap: () {
            Clipboard.setData(ClipboardData(text: 'X${p(0)} Y${p(1)} Z${p(2)}'));
            toast(context, 'Position copied');
          },
          child: Semantics(
            button: true,
            label: 'Position X ${p(0)}, Y ${p(1)}, Z ${p(2)}. Tap to copy.',
            excludeSemantics: true,
            child: Text('X ${p(0)}  Y ${p(1)}  Z ${p(2)}', style: mono.copyWith(color: C.muted, fontSize: 12)),
          ),
        )),
      child: Column(children: [
        if (busy)
          const Hint('Movement is locked while a print is running.')
        else if (!s.online)
          const Hint('The printer is offline. Moving comes back when it reconnects.')
        else if (s.homedAxes.length < 3)
          Hint('Axes not homed (${s.homedAxes.isEmpty ? 'none' : s.homedAxes.toUpperCase()} homed). Home before moving.'),
        // A move from the pad is still running: the buttons wait for it.
        AnimatedOpacity(
          opacity: _moving ? 1 : 0,
          duration: M.fast,
          child: const Padding(padding: EdgeInsets.only(bottom: 6), child: LinearProgressIndicator(minHeight: 2)),
        ),
        // Narrow phones: the whole pad shrinks to fit instead of overflowing.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Column(children: [
            jog('Y', 1, Icons.keyboard_arrow_up_rounded),
            Row(mainAxisSize: MainAxisSize.min, children: [
              jog('X', -1, Icons.keyboard_arrow_left_rounded),
              _PadButton(
                icon: Icons.home_rounded,
                accent: true,
                tooltip: 'Home X Y',
                onPressed: locked ? null : () => _move(() => c.home('X Y')),
              ),
              jog('X', 1, Icons.keyboard_arrow_right_rounded),
            ]),
            jog('Y', -1, Icons.keyboard_arrow_down_rounded),
          ]),
          const SizedBox(width: 28),
          Column(children: [
            caption('Farther'),
            jog('Z', 1, Icons.keyboard_double_arrow_up_rounded),
            _PadButton(
              icon: Icons.vertical_align_bottom_rounded,
              accent: true,
              tooltip: 'Home Z',
              onPressed: locked ? null : () => _move(() => c.home('Z')),
            ),
            jog('Z', -1, Icons.keyboard_double_arrow_down_rounded),
            caption('Closer'),
          ]),
        ]),
        ),
        const SizedBox(height: 16),
        SegmentedButton<double>(
          showSelectedIcon: false,
          segments: [
            for (final v in const [0.1, 1.0, 10.0, 50.0])
              ButtonSegment(
                  value: v, label: Text(v < 1 ? '$v' : v.toStringAsFixed(0))),
          ],
          // A custom step selects none of the presets.
          emptySelectionAllowed: true,
          selected: const [0.1, 1.0, 10.0, 50.0].contains(_step) ? {_step} : <double>{},
          onSelectionChanged: (v) {
            if (v.isEmpty) return;
            settings.setNumber('jogStep.${widget.printer.key}', v.first);
            setState(() => _step = v.first);
          },
        ),
        const SizedBox(height: 6),
        // Wraps under large text instead of overflowing.
        Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(const [0.1, 1.0, 10.0, 50.0].contains(_step) ? 'Step (mm)' : 'Step: $_step mm',
              style: TextStyle(color: C.muted, fontSize: 12)),
          TextButton(
            onPressed: () async {
              final t = await askText(context, 'Jog step (mm)', initial: '$_step', hint: '0.01 to 100', action: 'Set');
              final v = double.tryParse((t ?? '').trim().replaceAll(',', '.'));
              if (t == null || !mounted) return;
              if (v == null || v < 0.01 || v > 100) return toast(context, 'The step must be 0.01–100 mm', error: true);
              settings.setNumber('jogStep.${widget.printer.key}', v);
              setState(() => _step = v);
            },
            child: const Text('Other…'),
          ),
        ]),
        const SizedBox(height: 10),
        Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            onPressed: locked ? null : () => _move(() => c.home()),
            icon: const Icon(Icons.home_work_outlined, size: 18),
            label: const Text('Home all'),
          ),
          OutlinedButton.icon(
            onPressed: locked
                ? null
                : () async {
                    if (!await confirm(context, 'Turn the motors off?',
                            message: 'The axes can then be moved by hand, and need homing again before the next move.',
                            action: 'Motors off') ||
                        !mounted) {
                      return;
                    }
                    _move(c.motorsOff);
                  },
            icon: const Icon(Icons.power_off_outlined, size: 18),
            label: const Text('Motors off'),
          ),
        ]),
      ]),
    );
  }

  /// Heats the nozzle (and the bed) for a material from the guide, after
  /// showing what it will set.
  Future<void> _heatFor(bool busy) async {
    final m = await showModalBottomSheet<FilamentGuide>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const FractionallySizedBox(heightFactor: 0.75, child: _MaterialPicker()),
    );
    if (m == null || !mounted) return;
    final bed = !busy; // mid-print the bed stays as the file set it
    if (!await confirm(context, 'Heat for ${m.name}?',
            message: 'Nozzle to ${Units.deg(m.nozzle, unit: true)}'
                '${bed ? ' and bed to ${Units.deg(m.bed, unit: true)}' : ''}.\n\n${m.note}'
                '${m.hardened ? '\n\nNeeds a hardened nozzle.' : ''}',
            action: 'Heat') ||
        !mounted) {
      return;
    }
    settings.setText('lastMaterial.${widget.printer.key}', m.name);
    run(context, () async {
      await c.setHotend(m.nozzle);
      if (bed) await c.setBed(m.bed);
    }, done: 'Heating for ${m.name}');
  }

  Widget _extruderPanel(PrinterStatus s, bool busy) {
    // The printer's own limit (min_extrude_temp), 170 until it's known.
    _askMinExtrude();
    final minT = _minExtrude ?? 170;
    final cold = s.hotend < minT;
    final disabled = busy || cold || !s.online;
    final last = materials.where((m) => m.name == settings.text('lastMaterial.${widget.printer.key}')).firstOrNull;
    return Panel(
      title: 'Extruder',
      icon: Icons.water_drop_outlined,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (cold && !busy && s.online)
          Hint(s.hotendTarget >= minT
              ? 'Heating: ${Units.deg(s.hotend)} of ${Units.deg(s.hotendTarget, unit: true)}. Extruding unlocks at ${Units.deg(minT, unit: true)}.'
              : 'Nozzle is ${Units.deg(s.hotend, unit: true)}. Heat it to at least ${Units.deg(minT, unit: true)} to extrude.'),
        if (!busy && s.online)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              ActionChip(
                avatar: const Icon(Icons.local_fire_department_outlined, size: 16),
                label: const Text('Heat for a material…'),
                tooltip: 'Pick a filament; you see the temperatures before anything heats',
                onPressed: () => _heatFor(busy),
              ),
              if (last != null)
                ActionChip(
                  avatar: const Icon(Icons.history_rounded, size: 16),
                  label: Text('${last.name} ${Units.deg(last.nozzle)}'),
                  tooltip: 'Heat for ${last.name} again',
                  onPressed: () async {
                    if (await confirm(context, 'Heat for ${last.name}?',
                            message: 'Nozzle to ${Units.deg(last.nozzle, unit: true)} and bed to ${Units.deg(last.bed, unit: true)}.',
                            action: 'Heat') &&
                        mounted) {
                      run(context, () async {
                        await c.setHotend(last.nozzle);
                        await c.setBed(last.bed);
                      }, done: 'Heating for ${last.name}');
                    }
                  },
                ),
            ]),
          ),
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: [
            for (final v in const [1, 5, 10, 25, 50])
              ButtonSegment(value: v, label: Text('$v')),
          ],
          selected: {_extrude},
          onSelectionChanged: (v) {
            settings.setNumber('extrudeLen.${widget.printer.key}', v.first.toDouble());
            setState(() => _extrude = v.first);
          },
        ),
        const SizedBox(height: 4),
        Text('Length (mm)', textAlign: TextAlign.center, style: TextStyle(color: C.muted, fontSize: 12)),
        // The printer's own load/unload macros, when it has them.
        if ([for (final m in const ['LOAD_FILAMENT', 'UNLOAD_FILAMENT']) if (c.macros.contains(m)) m] case final fm
            when fm.isNotEmpty && !busy)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(spacing: 8, alignment: WrapAlignment.center, children: [
              for (final m in fm)
                ActionChip(
                  avatar: Icon(m == 'LOAD_FILAMENT' ? Icons.login_rounded : Icons.logout_rounded, size: 16),
                  label: Text(m == 'LOAD_FILAMENT' ? 'Load filament' : 'Unload filament'),
                  tooltip: 'Runs $m (asks first)',
                  onPressed: () => _runMacro(m, busy),
                ),
            ]),
          ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: disabled || _moving
                  ? null
                  : () => _move(() => c.extrude(-_extrude.toDouble())),
              icon: const Icon(Icons.arrow_upward_rounded),
              label: Text('Retract $_extrude mm'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton.icon(
              onPressed: disabled || _moving
                  ? null
                  : () => _move(() => c.extrude(_extrude.toDouble())),
              icon: const Icon(Icons.arrow_downward_rounded),
              label: Text('Extrude $_extrude mm'),
            ),
          ),
        ]),
      ]),
    );
  }

  /// Live Z baby-stepping and pressure advance.
  Widget _offsetPanel(PrinterStatus s) {
    final z = s.zOffset;
    final pa = s.pressureAdvance;
    Widget step(String label, double mm, IconData icon) => OutlinedButton.icon(
          onPressed: s.online && zOffsetAllowed(z, mm) ? () => run(context, () => c.adjustZOffset(mm)) : null,
          icon: Icon(icon, size: 16),
          label: Text(label),
        );
    return Panel(
      title: 'Fine tuning',
      icon: Icons.straighten_rounded,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const Expanded(
            child: Text('Z offset',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          // Tap to copy (for notes or printer.cfg).
          InkWell(
            onTap: () {
              Clipboard.setData(ClipboardData(text: z.toStringAsFixed(3)));
              toast(context, 'Z offset copied');
            },
            child: Text('${z >= 0 ? '+' : ''}${z.toStringAsFixed(3)} mm',
              style: mono.copyWith(fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 4),
        Text('Nudge the nozzle while the first layer goes down. Resets on restart.',
            style: TextStyle(color: C.muted, fontSize: 12)),
        // A big live offset usually means the saved Z offset needs calibrating.
        if (z.abs() >= 0.3)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Hint('That\'s a large offset (${z.toStringAsFixed(2)} mm). Consider recalibrating the Z offset (Help, Guides).',
                color: C.ink(C.warn)),
          ),
        const SizedBox(height: 10),
        ChoiceRow(children: [
          step('Closer 0.05', -0.05, Icons.keyboard_double_arrow_down_rounded),
          step('Closer 0.01', -0.01, Icons.keyboard_arrow_down_rounded),
          step('Higher 0.01', 0.01, Icons.keyboard_arrow_up_rounded),
          step('Higher 0.05', 0.05, Icons.keyboard_double_arrow_up_rounded),
          TextButton(
            onPressed: z == 0 || !s.online
                ? null
                : () => run(context, () => c.gcode('SET_GCODE_OFFSET Z=0 MOVE=1')),
            child: const Text('Reset'),
          ),
        ]),
        Divider(height: 28, color: C.border),
        Row(children: [
          const Expanded(
            child: Text('Pressure advance',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          InkWell(
            onTap: () {
              Clipboard.setData(ClipboardData(text: pa.toStringAsFixed(4)));
              toast(context, 'Pressure advance copied');
            },
            child: Text(pa == 0 ? 'off' : pa.toStringAsFixed(4), style: mono.copyWith(fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(
            // One step at a time: a second tap before the printer reports
            // back would send the same value again.
            onPressed: s.online && pa > 0 && !_paBusy ? () => _stepPa(() => c.setPressureAdvance((pa - 0.005).clamp(0, 1))) : null,
            child: const Text('− 0.005'),
          ),
          OutlinedButton(
            // Real values sit well under 1; past that is a typo, not a tune.
            onPressed: s.online && pa + 0.005 <= 1 && !_paBusy ? () => _stepPa(() => c.setPressureAdvance(pa + 0.005)) : null,
            child: const Text('+ 0.005'),
          ),
          TextButton(
            onPressed: !s.online
                ? null
                : () async {
                    final v = await askText(context, 'Pressure advance',
                        initial: pa.toStringAsFixed(4), hint: 'Usually 0.02–0.08 direct drive, 0.3–0.8 Bowden', action: 'Set');
                    if (v == null || !mounted) return;
                    final d = double.tryParse(v.trim().replaceAll(',', '.'));
                    if (d == null || !d.isFinite || d < 0 || d > 1) {
                      return toast(context, 'Pressure advance must be a number from 0 to 1', error: true);
                    }
                    run(context, () => c.setPressureAdvance(d), done: 'Pressure advance ${d.toStringAsFixed(4)}');
                  },
            child: const Text('Set exact…'),
          ),
        ]),
      ]),
    );
  }

  Widget _tunePanel(PrinterStatus s) {
    String pct(double v) => '${(v * 100).round()}%';
    return Panel(
      title: 'Tune',
      icon: Icons.tune_rounded,
      child: Column(children: [
        for (final f in s.fans)
          _SliderRow(
            key: ValueKey(f.object),
            label: f.label,
            icon: Icons.air_rounded,
            value: f.value,
            min: 0,
            max: 1,
            display: pct,
            exact: (context) async {
              final p = await askNumber(context, '${f.label} speed', presets: const [0, 25, 50, 75, 100], unit: '%', max: 100);
              return p == null ? null : p / 100;
            },
            onCommit: (v) => run(context, () => c.setFan(f, v)),
          ),
        if (s.fans.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Wrap(spacing: 8, children: [
              Text('All fans', style: T.small.copyWith(color: C.muted)),
              for (final v in const [0.0, 0.5, 1.0])
                ActionChip(
                  label: Text(v == 0 ? 'Off' : '${(v * 100).round()}%'),
                  onPressed: () => run(context, () async {
                    for (final f in s.fans) {
                      await c.setFan(f, v);
                    }
                  }),
                ),
            ]),
          ),
        // Each group of choices on one row that scrolls sideways.
        ChoiceRow(lead: Text('Speed', style: T.small.copyWith(color: C.muted)), children: [
          for (final (label, pct) in const [('Quiet 75%', 75), ('Normal', 100), ('Fast 125%', 125)])
            ActionChip(label: Text(label), onPressed: () => run(context, () => c.setSpeed(pct))),
          if ((s.speedFactor - 1).abs() > 0.01 || (s.flowFactor - 1).abs() > 0.01)
            ActionChip(
              avatar: const Icon(Icons.restart_alt_rounded, size: 16),
              label: const Text('Reset speed and flow'),
              onPressed: () => run(context, () async {
                await c.setSpeed(100);
                await c.setFlow(100);
              }),
            ),
        ]),
        const SizedBox(height: 8),
        ChoiceRow(lead: Text('Flow', style: T.small.copyWith(color: C.muted)), children: [
          for (final pct in const [95, 100, 105])
            ActionChip(label: Text('$pct%'), tooltip: 'Set flow to $pct%', onPressed: () => run(context, () => c.setFlow(pct))),
        ]),
        _SliderRow(
          key: const ValueKey('speed'),
          label: 'Speed',
          icon: Icons.speed_rounded,
          value: s.speedFactor,
          min: 0.5,
          max: 2,
          divisions: 30,
          display: pct,
          exact: (context) async {
            final p = await askNumber(context, 'Speed', presets: const [50, 75, 100, 125, 150], unit: '%', min: 10, max: 300);
            return p == null ? null : p / 100;
          },
          onCommit: (v) => run(context, () => c.setSpeed((v * 100).round())),
        ),
        _SliderRow(
          key: const ValueKey('flow'),
          label: 'Flow',
          icon: Icons.opacity_rounded,
          value: s.flowFactor,
          min: 0.75,
          max: 1.25,
          divisions: 50,
          display: pct,
          exact: (context) async {
            final p = await askNumber(context, 'Flow', presets: const [90, 95, 100, 105, 110], unit: '%', min: 50, max: 150);
            return p == null ? null : p / 100;
          },
          onCommit: (v) => run(context, () => c.setFlow((v * 100).round())),
        ),
        if (s.led != null)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: Icon(Icons.lightbulb_outline_rounded, color: C.muted),
            title: const Text('Light'),
            value: s.led!,
            onChanged: (v) => run(context, () => c.setLed(v)),
          ),
      ]),
    );
  }

  Future<void> _runMacro(String m, bool busy, {bool withParams = false}) async {
    var script = m;
    if (withParams) {
      // The macro's own parameters, filled with their defaults to edit.
      final known = await c.macroParams(m).catchError((_) => <(String, String?)>[]);
      if (!mounted) return;
      final params = await askText(context, 'Run $m with parameters',
          initial: [for (final (n, d) in known) '$n=${d ?? ''}'].join(' '),
          hint: known.isEmpty ? 'e.g. TEMP=220 SPEED=50' : 'Change the values, or remove ones to use the macro\'s default',
          action: 'Run');
      if (params == null || !mounted) return;
      // A parameter left empty (NAME=) is left out: the macro uses its default.
      script = '$m ${params.split(RegExp(r'\s+')).where((t) => !t.endsWith('=')).join(' ')}'.trim();
      if (busy &&
          (!await confirm(context, 'Run $m during the print?',
                  message: 'A print is running. Macros can move the printer or change temperatures.', action: 'Run') ||
              !mounted)) {
        return;
      }
    } else {
      final ok = await confirm(
        context,
        'Run $m?',
        message: busy
            ? 'A print is running. Macros can move the printer or change temperatures.'
            : 'Macros can move the printer or change temperatures.',
        action: 'Run',
      );
      if (!ok || !mounted) return;
    }
    // Remember what was run, and with which parameters, for "Recent".
    final recent = settings.strings('macros.recent.${widget.printer.key}').where((x) => x != script).toList()..insert(0, script);
    settings.setStrings('macros.recent.${widget.printer.key}', recent.take(6).toList());
    // A spinner on its chip until it's done (long macros say nothing for a while).
    setState(() => _runningMacros.add(m));
    await run(context, () => c.gcode(script), done: '$m finished');
    if (mounted) setState(() => _runningMacros.remove(m));
  }

  final _runningMacros = <String>{};

  Future<void> _rerunEdited(String r, bool busy) async {
                  final edited = await askText(context, 'Run again with', initial: r, action: 'Run');
                  if (edited == null || edited.trim().isEmpty || !mounted) return;
                  if (!await confirm(context, 'Run ${edited.trim()}?',
                          message: busy ? 'A print is running. Macros can move the printer or change temperatures.' : null,
                          action: 'Run') ||
                      !mounted) {
                    return;
                  }
                  final recent = settings.strings('macros.recent.${widget.printer.key}').where((x) => x != edited.trim()).toList()
                    ..insert(0, edited.trim());
                  settings.setStrings('macros.recent.${widget.printer.key}', recent.take(6).toList());
                  run(context, () => c.gcode(edited.trim()), done: '${edited.trim().split(' ').first} finished');
                }

  Future<void> _macroMenu(String m, bool busy) async {
    final fav = settings.isFavourite(_favScope, m);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            title: Text(m, style: const TextStyle(fontWeight: FontWeight.w800)),
            subtitle: c.helpFor(m) == null ? null : Text(c.helpFor(m)!),
          ),
          ListTile(
            leading: const Icon(Icons.play_arrow_rounded),
            title: const Text('Run'),
            onTap: () => Navigator.pop(ctx, 'run'),
          ),
          ListTile(
            leading: const Icon(Icons.tune_rounded),
            title: const Text('Run with parameters…'),
            onTap: () => Navigator.pop(ctx, 'params'),
          ),
          ListTile(
            leading: Icon(fav ? Icons.star_rounded : Icons.star_outline_rounded),
            title: Text(fav ? 'Remove from favourites' : 'Add to favourites'),
            subtitle: const Text('Favourites appear on the Overview'),
            onTap: () => Navigator.pop(ctx, 'fav'),
          ),
        ]),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'fav') {
      setState(() => settings.toggleFavourite(_favScope, m));
    } else {
      _runMacro(m, busy, withParams: choice == 'params');
    }
  }

  bool _paBusy = false;

  Future<void> _stepPa(Future<void> Function() set) async {
    setState(() => _paBusy = true);
    await run(context, set);
    // Until the next status shows the new value.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (mounted) setState(() => _paBusy = false);
  }

  /// Whether a print is running, read when a macro is tapped (the panel
  /// itself isn't rebuilt on every status update).
  bool get _busy => const {'printing', 'paused'}.contains(c.status.state);
  Widget? _macroCache;
  Object? _macroSrc, _macroHelp;

  Widget _macroPanel() {
    final q = _macroFilter.toLowerCase();
    final favs = settings.favourites(_favScope);
    // Klipper's convention: macros starting with _ are helpers, hidden unless asked.
    final showHidden = settings.flag('macros.hidden', false);
    final all = c.allMacros.isEmpty ? c.macros : c.allMacros;
    final list = all.where((m) => m.toLowerCase().contains(q) && (showHidden || !m.startsWith('_'))).toList()
      ..sort((a, b) {
        final fa = favs.contains(a), fb = favs.contains(b);
        return fa == fb ? a.compareTo(b) : (fa ? -1 : 1);
      });
    return Panel(
      title: 'Macros (${all.where((m) => showHidden || !m.startsWith('_')).length})',
      icon: Icons.code_rounded,
      trailing: all.any((m) => m.startsWith('_'))
          ? TextButton(
              onPressed: () => setState(() => settings.setFlag('macros.hidden', !showHidden)),
              child: Text(showHidden ? 'Hide helpers' : 'Show helpers'),
            )
          : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _macroCtl,
          decoration: InputDecoration(
            hintText: 'Search macros',
            prefixIcon: const Icon(Icons.search_rounded),
            isDense: true,
            suffixIcon: _macroFilter.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close_rounded, size: 18),
                    onPressed: () => setState(() {
                      _macroCtl.clear();
                      _macroFilter = '';
                    }),
                  ),
          ),
          onChanged: (v) => setState(() => _macroFilter = v),
        ),
        const SizedBox(height: 6),
        Text('Tap to run · long-press or right-click for parameters and favourites',
            style: T.caption.copyWith(color: C.muted)),
        const SizedBox(height: 10),
        if (settings.strings('macros.recent.${widget.printer.key}') case final recent when recent.isNotEmpty && q.isEmpty) ...[
          Text('Recent', style: T.label.copyWith(color: C.muted)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in recent)
              // Long-press: change the parameters before running it again.
              GestureDetector(
                onLongPress: () => _rerunEdited(r, _busy),
                child: ActionChip(
                avatar: Icon(Icons.history_rounded, size: 16, color: C.muted),
                label: Text(r, style: mono.copyWith(fontSize: 12)),
                onPressed: () async {
                  if (!await confirm(context, 'Run $r again?',
                          message: _busy ? 'A print is running. Macros can move the printer or change temperatures.' : null,
                          action: 'Run') ||
                      !mounted) {
                    return;
                  }
                  run(context, () => c.gcode(r), done: '${r.split(' ').first} finished');
                },
              )),
            ActionChip(
              avatar: Icon(Icons.clear_all_rounded, size: 16, color: C.muted),
              label: const Text('Clear'),
              tooltip: 'Forget the recent macros',
              onPressed: () => setState(() => settings.setStrings('macros.recent.${widget.printer.key}', const [])),
            ),
          ]),
          const SizedBox(height: 10),
        ],
        if (list.isEmpty)
          StateView.empty(Icons.code_off_rounded,
              c.macros.isEmpty ? 'This printer has no macros' : 'No macro matches "$_macroFilter"')
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 340),
            child: SingleChildScrollView(
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final m in list)
                  GestureDetector(
                    onLongPress: () => _macroMenu(m, _busy),
                    onSecondaryTap: () => _macroMenu(m, _busy),
                    child: Semantics(
                      onLongPressHint: 'Options: parameters and favourites',
                      customSemanticsActions: {
                        const CustomSemanticsAction(label: 'Options'): () => _macroMenu(m, _busy),
                      },
                      child: ActionChip(
                        avatar: _runningMacros.contains(m)
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : Icon(
                                favs.contains(m) ? Icons.star_rounded : Icons.play_arrow_rounded,
                                size: 16,
                                color: favs.contains(m) ? C.warn : C.accent,
                              ),
                        label: Text(m),
                        tooltip: _runningMacros.contains(m) ? '$m is running' : '${c.helpFor(m) ?? 'Run $m'} (long-press for options)',
                        onPressed: () => _runMacro(m, _busy),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
      ]),
    );
  }

  Widget _systemPanel() => Panel(
        title: 'System',
        icon: Icons.settings_rounded,
        child: Wrap(spacing: 10, runSpacing: 10, children: [
          OutlinedButton.icon(
            onPressed: () async {
              if (await confirm(context, 'Restart Klipper?',
                      message: 'Reloads the config. Any print will stop.',
                      action: 'Restart',
                      danger: true) &&
                  mounted &&
                  await confirmAway(context, c.viaRelay, 'restart Klipper') &&
                  mounted) {
                run(context, c.restartKlipper, done: 'Klipper is restarting');
              }
            },
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Restart Klipper'),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              if (await confirm(context, 'Firmware restart?',
                      message:
                          'Restarts Klipper and its MCUs. Any print will stop.',
                      action: 'Restart',
                      danger: true) &&
                  mounted &&
                  await confirmAway(context, c.viaRelay, 'restart the firmware') &&
                  mounted) {
                run(context, c.firmwareRestart, done: 'Firmware restarting');
              }
            },
            icon: const Icon(Icons.restart_alt_rounded),
            label: const Text('Firmware restart'),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              if (c.status.state == 'printing' || c.status.state == 'paused') {
                return toast(context, 'Wait for the print to finish first');
              }
              if (await confirm(context, 'Restart Moonraker?',
                      message: 'The app loses the printer for a few seconds, then reconnects.', action: 'Restart') &&
                  mounted) {
                run(context, c.restartMoonraker, done: 'Moonraker is restarting');
              }
            },
            icon: const Icon(Icons.dns_outlined),
            label: const Text('Restart Moonraker'),
          ),
          OutlinedButton.icon(
            onPressed: () async {
              if (c.status.state == 'printing' || c.status.state == 'paused') {
                return toast(context, 'Wait for the print to finish first');
              }
              if (await confirm(context, "Restart the printer's computer?",
                      message: 'It takes a minute or two to come back.', action: 'Restart', danger: true) &&
                  mounted &&
                  await confirmAway(context, c.viaRelay, "restart the printer's computer") &&
                  mounted) {
                run(context, c.rebootHost, done: 'Restarting');
              }
            },
            icon: const Icon(Icons.power_settings_new_rounded),
            label: const Text("Restart the printer's computer"),
          ),
        ]),
      );
}

class _PadButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final bool accent;
  final String? tooltip;
  const _PadButton(
      {required this.icon, this.onPressed, this.accent = false, this.tooltip});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(4),
        child: SizedBox(
          width: 58,
          height: 58,
          child: IconButton.filledTonal(
            tooltip: tooltip,
            onPressed: onPressed,
            icon: Icon(icon, size: 28),
            style: IconButton.styleFrom(
              backgroundColor:
                  accent ? C.accent.withValues(alpha: 0.18) : C.surfaceHi,
              foregroundColor: accent ? C.accent : C.text,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(R.lg)),
            ),
          ),
        ),
      );
}

/// Slider that follows the printer's value, except while you drag it.
class _SliderRow extends StatefulWidget {
  final String label;
  final IconData icon;
  final double value, min, max;
  final int? divisions;
  final String Function(double) display;
  final ValueChanged<double> onCommit;

  /// Asks for an exact value when the number is tapped (null: no prompt).
  final Future<double?> Function(BuildContext)? exact;

  const _SliderRow({
    this.exact,
    super.key,
    required this.label,
    required this.icon,
    required this.value,
    required this.min,
    required this.max,
    this.divisions,
    required this.display,
    required this.onCommit,
  });

  @override
  State<_SliderRow> createState() => _SliderRowState();
}

class _SliderRowState extends State<_SliderRow> {
  double? _local;
  bool _dragging = false;

  @override
  void didUpdateWidget(_SliderRow old) {
    super.didUpdateWidget(old);
    // The printer's value moving (a fan ramping) doesn't yank the thumb
    // out from under a drag.
    if (old.value != widget.value && !_dragging) _local = null;
  }

  @override
  Widget build(BuildContext context) {
    final v = (_local ?? widget.value).clamp(widget.min, widget.max).toDouble();
    // The label shows the real value, even past the slider's range (e.g.
    // flow set to 140% from the console).
    final shown = _local ?? widget.value;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Icon(widget.icon, size: 18, color: C.muted),
        const SizedBox(width: 10),
        SizedBox(
          width: 120,
          child: Text(widget.label, overflow: TextOverflow.ellipsis),
        ),
        Expanded(
          child: Slider(
            value: v,
            min: widget.min,
            max: widget.max,
            divisions: widget.divisions,
            label: widget.display(v),
            semanticFormatterCallback: widget.display,
            onChangeStart: (_) => _dragging = true,
            onChanged: (x) => setState(() => _local = x),
            onChangeEnd: (x) {
              _dragging = false;
              widget.onCommit(x);
            },
          ),
        ),
        SizedBox(
          width: 52,
          child: InkWell(
            onTap: widget.exact == null
                ? null
                : () async {
                    final x = await widget.exact!(context);
                    if (x == null || !mounted) return;
                    setState(() => _local = x);
                    widget.onCommit(x);
                  },
            child: Tooltip(
              message: widget.exact == null ? '' : 'Type an exact value',
              child: Text(widget.display(shown),
                  textAlign: TextAlign.end,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      decoration: widget.exact == null ? null : TextDecoration.underline,
                      decorationStyle: TextDecorationStyle.dotted)),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Searchable filament list for "Heat for a material".
class _MaterialPicker extends StatefulWidget {
  const _MaterialPicker();
  @override
  State<_MaterialPicker> createState() => _MaterialPickerState();
}

class _MaterialPickerState extends State<_MaterialPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final rows = searchMaterials(_q);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: TextField(
          autofocus: true,
          decoration: const InputDecoration(isDense: true, hintText: 'Find a material, e.g. PETG', prefixIcon: Icon(Icons.search_rounded)),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      Expanded(
        child: rows.isEmpty
            ? StateView.empty(Icons.search_off_rounded, 'No material matches "$_q"')
            : ListView(children: [
                for (final m in rows)
                  ListTile(
                    title: Text(m.name),
                    subtitle: Text('Nozzle ${Units.deg(m.nozzle, unit: true)} (${Units.deg(m.nozzleMin)}–${Units.deg(m.nozzleMax)}) · '
                        'bed ${Units.deg(m.bed, unit: true)}${m.enclosure ? ' · enclosure' : ''}${m.hardened ? ' · hardened nozzle' : ''}'),
                    onTap: () => Navigator.pop(context, m),
                  ),
              ]),
      ),
    ]);
  }
}
