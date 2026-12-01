import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'charts.dart';
import 'insights.dart';
import 'moonraker.dart';
import 'settings.dart';
import 'tools_reference_page.dart';
import 'u1_panels.dart';
import 'update.dart';
import 'ui.dart';

class ToolsTab extends StatefulWidget {
  final MoonrakerClient client;
  final Printer printer;
  const ToolsTab({super.key, required this.client, required this.printer});
  @override
  State<ToolsTab> createState() => _ToolsTabState();
}

/// (title, what it does, command candidates — the first one the printer has wins)
const _calibrations = [
  (
    'Nozzle PID',
    'Tunes the hotend heater so it holds temperature steadily.',
    ['NOZZLE_PID', 'PID_CALIBRATE HEATER=extruder TARGET=220'],
  ),
  (
    'Bed PID',
    'Tunes the bed heater.',
    ['BEDPID', 'PID_CALIBRATE HEATER=heater_bed TARGET=60'],
  ),
  (
    'Input shaper',
    'Measures vibrations so the printer can move faster and cleaner.',
    ['INPUTSHAPER', 'SHAPER_CALIBRATE'],
  ),
  ('Belt tension', 'Checks the X and Y belt tension.', ['BELT_TENSION']),
  ('Z tilt', 'Levels the gantry to the bed.', ['Z_TILT_ADJUST']),
  ('Quad gantry level', 'Levels a four-motor gantry.', ['QUAD_GANTRY_LEVEL']),
  // Bed mesh calibration lives on the Bed mesh panel (one home).
];

/// (title, description, command, icon)
const _filament = [
  (
    'Load from CFS',
    'Heats up and feeds filament from the CFS into the nozzle.',
    'BOX_LOAD_MATERIAL',
    Icons.download_rounded,
  ),
  (
    'Unload to CFS',
    'Heats up, cuts and pulls the filament back into the CFS.',
    'BOX_QUIT_MATERIAL',
    Icons.upload_rounded,
  ),
  (
    'Load external spool',
    'Heats up and loads filament from the spool holder.',
    'LOAD_MATERIAL',
    Icons.download_rounded,
  ),
  (
    'Unload external spool',
    'Heats up, cuts and retracts the filament for removal.',
    'QUIT_MATERIAL',
    Icons.upload_rounded,
  ),
  (
    'Refresh CFS',
    'Re-reads spool colours and RFID data from the CFS.',
    'BOX_INFO_REFRESH',
    Icons.refresh_rounded,
  ),
  // LOAD_FILAMENT / UNLOAD_FILAMENT live on Control (one home).
];

/// An alert the bridge sent, read back from ntfy (it keeps them ~12 h).
typedef SentAlert = ({DateTime at, String title, String message, String? picture});

List<SentAlert> parseNtfyPoll(String body) => [
      for (final line in const LineSplitter().convert(body))
        if (line.trim().isNotEmpty)
          if (jsonDecode(line) case {'event': 'message', 'time': final num t} && final m)
            (
              at: DateTime.fromMillisecondsSinceEpoch((t * 1000).round()),
              title: '${m['title'] ?? ''}',
              message: '${m['message'] ?? ''}',
              picture: (m['attachment'] as Map?)?['url'] as String?,
            ),
    ].reversed.toList();

Future<List<SentAlert>> recentAlerts(String topic) async {
  final r = await http.get(Uri.parse('$topic/json?poll=1&since=all'));
  if (r.statusCode >= 300) throw 'ntfy refused it (HTTP ${r.statusCode})';
  return parseNtfyPoll(utf8.decode(r.bodyBytes));
}

/// Publishes straight to the ntfy topic (the same one the bridge uses).
Future<void> sendTestAlert(String topic) async {
  final r = await http.post(Uri.parse(topic),
      headers: {'Title': 'Printer Hub test alert', 'Tags': 'white_check_mark'},
      body: 'Alerts from your printer will arrive like this.');
  if (r.statusCode >= 300) throw 'ntfy refused it (HTTP ${r.statusCode})';
}


class _ToolsTabState extends State<ToolsTab> {
  late final Future<List<PowerDevice>> _power = c.powerDevices();
  double? _printHours;

  MoonrakerClient get c => widget.client;
  String get _maintKey => 'maint.${widget.printer.key}';

  @override
  void initState() {
    super.initState();
    _loadHours();
  }

  Future<void> _loadHours() async {
    try {
      final t = await c.historyTotals();
      final hours = t.printTime / 3600;
      // First visit: start every reminder from today's hour count.
      // (Only once: removing every reminder later must stay removed.)
      if (settings.jsonList(_maintKey).isEmpty && settings.text('$_maintKey.seeded').isEmpty) {
        settings.setText('$_maintKey.seeded', '1');
        settings.setJsonList(_maintKey, [
          for (final (name, every) in maintenanceTemplate(widget.printer.name))
            {'name': name, 'hours': every, 'since': hours},
        ]);
      }
      if (mounted) setState(() => _printHours = hours);
    } catch (_) {}
  }

  Future<void> _runCommand(String title, String command, String why) async {
    final busy = c.status.state == 'printing' || c.status.state == 'paused';
    if (busy) return toast(context, 'Wait for the print to finish first');
    if (!await confirm(
          context,
          '$title?',
          message:
              '$why\n\nThe printer may heat up and move. Stay nearby.\n\nRuns: $command',
          action: 'Start',
        ) ||
        !mounted) {
      return;
    }
    settings.setNumber('calib.${widget.printer.key}.$title', DateTime.now().millisecondsSinceEpoch.toDouble());
    run(context, () => c.gcode(command), done: '$title finished');
  }

  /// "Last run 12 days ago" for a calibration, from this device.
  String? _lastRun(String title) {
    final ms = settings.number('calib.${widget.printer.key}.$title', 0);
    return ms == 0 ? null : 'Last run ${fmtAgo(DateTime.fromMillisecondsSinceEpoch(ms.toInt()))}';
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<PrinterStatus>(
      stream: c.stream,
      initialData: c.status,
      builder: (context, snap) {
        final s = snap.data!;
        final left = [ReferencePanel(client: c), _meshPanel(s), _calibrationPanel()];
        final right = [
          _filamentPanel(),
          _maintenancePanel(),
          _powerPanel(),
          TimelapsePanel(client: c),
          SpoolmanPanel(client: c),
          RulesPanel(client: c),
          HealthPanel(client: c),
          _remotePanel(),
        ];
        const gap = SizedBox(height: 16, width: 16);
        List<Widget> spaced(List<Widget> w) => [
          for (final (i, x) in w.indexed) ...[if (i > 0) gap, Reveal(index: i, child: x)],
        ];
        return LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth >= 860) {
              return SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Column(children: spaced(left))),
                    gap,
                    Expanded(child: Column(children: spaced(right))),
                  ],
                ),
              );
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: spaced([...left, ...right]),
            );
          },
        );
      },
    );
  }

  Widget _meshPanel(PrinterStatus s) {
    final mesh = s.mesh;
    final flat = [for (final r in mesh) ...r];
    final lo = flat.isEmpty ? 0.0 : flat.reduce((a, b) => a < b ? a : b);
    final hi = flat.isEmpty ? 0.0 : flat.reduce((a, b) => a > b ? a : b);
    return Panel(
      title: 'Bed mesh',
      icon: Icons.grid_on_rounded,
      trailing: c.has('BED_MESH_CALIBRATE')
          ? TextButton.icon(
              onPressed: () => _runCommand(
                'Calibrate bed mesh',
                'BED_MESH_CALIBRATE',
                'Probes the whole bed. Takes a few minutes.',
              ),
              icon: const Icon(Icons.play_arrow_rounded, size: 18),
              label: const Text('Calibrate'),
            )
          : null,
      child: mesh.isEmpty
          ? Text('No bed mesh loaded.', style: TextStyle(color: C.muted))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 360),
                  child: MeshView(mesh: mesh),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 24,
                  runSpacing: 10,
                  children: [
                    StatTile(
                      label: 'Profile',
                      value: s.meshProfile.isEmpty ? '—' : s.meshProfile,
                    ),
                    StatTile(
                      label: 'Points',
                      value: '${mesh.first.length} × ${mesh.length}',
                    ),
                    StatTile(
                      label: 'Flatness',
                      value: flatnessVerdict(hi - lo),
                    ),
                    StatTile(
                      label: 'Lowest',
                      value: '${lo.toStringAsFixed(3)} mm',
                    ),
                    StatTile(
                      label: 'Highest',
                      value: '${hi.toStringAsFixed(3)} mm',
                    ),
                    StatTile(
                      label: 'Range',
                      value: '${(hi - lo).toStringAsFixed(3)} mm',
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  (hi - lo) < 0.2
                      ? 'Flat enough: the mesh compensates for this easily.'
                      : (hi - lo) < 0.5
                      ? 'Some warp. The mesh handles it, but check the bed screws.'
                      : 'Large variation. Check the bed is clean and seated properly.',
                  style: TextStyle(color: C.muted, fontSize: 12),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(
                          text: [for (final r in mesh) r.map((v) => v.toStringAsFixed(4)).join(',')].join('\n')));
                      toast(context, 'Mesh copied as CSV (one row per line)');
                    },
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    label: const Text('Copy mesh as CSV'),
                  ),
                ),
                if (hi - lo >= 0.1)
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Bed screw helper'),
                    subtitle: Text('If your bed has adjustment screws (M4, 0.7 mm a turn)', style: T.caption.copyWith(color: C.muted)),
                    children: [
                      for (final (corner, mm, turns) in screwHelp(mesh))
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(corner),
                          trailing: Text(mm < 0.02 ? 'the lowest: leave it' : '${mm.toStringAsFixed(2)} mm high · lower it ${turnsText(turns)}'),
                        ),
                      Hint('Measured with the mesh you see. Home and re-run the mesh after turning, and check the first layer.'),
                    ],
                  ),
                MeshHistory(client: c, range: hi - lo, profile: s.meshProfile),
              ],
            ),
    );
  }

  /// Adds the reminders this kind of printer usually needs that aren't
  /// in the list yet, counted from [hours].
  void _addUsualReminders(double hours) {
    final have = settings.jsonList(_maintKey);
    final names = {for (final m in have) '${m['name']}'};
    final add = [
      for (final (name, every) in maintenanceTemplate(widget.printer.name))
        if (!names.contains(name)) {'name': name, 'hours': every, 'since': hours},
    ];
    settings.setJsonList(_maintKey, [...have, ...add]);
    toast(context, add.isEmpty ? 'You already have them all' : 'Added ${add.length} reminders');
    setState(() {});
  }

  /// Copies these reminders to the other printers (each counted from its
  /// own print hours; offline printers are skipped). Read-only queries.
  Future<void> _copyReminders() async {
    final mine = settings.jsonList(_maintKey);
    final others = [
      for (final x in settings.strings('printers')) Printer.fromJson(jsonDecode(x)),
    ].where((p) => p.key != widget.printer.key).toList();
    var n = 0;
    await run(context, () async {
      for (final p in others) {
        final double hours;
        try {
          hours = (await clientFor(p).historyTotals()).printTime / 3600;
        } catch (_) {
          continue; // offline: skip it
        }
        final have = settings.jsonList('maint.${p.key}');
        final names = {for (final m in have) '${m['name']}'};
        settings.setJsonList('maint.${p.key}', [
          ...have,
          for (final m in mine)
            if (!names.contains('${m['name']}')) {'name': m['name'], 'hours': m['hours'], 'since': hours},
        ]);
        n++;
      }
    }, done: 'Copied to $n printers (offline ones are skipped)');
  }

  Widget _calibrationPanel() {
    final items = [
      for (final (title, why, candidates) in _calibrations)
        if (candidates.firstWhere(
              (cmd) => c.has(cmd.split(' ').first),
              orElse: () => '',
            )
            case final cmd when cmd.isNotEmpty)
          (title, why, cmd),
    ];
    return Panel(
      title: 'Calibration',
      icon: Icons.tune_rounded,
      child: items.isEmpty
          ? Text(
              'No calibration commands found on this printer.',
              style: TextStyle(color: C.muted),
            )
          : Column(
              children: [
                for (final (title, why, cmd) in items)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      [why, ?_lastRun(title)].join('\n'),
                      style: TextStyle(color: C.muted, fontSize: 12),
                    ),
                    trailing: OutlinedButton(
                      onPressed: () => _runCommand(title, cmd, why),
                      child: const Text('Run'),
                    ),
                  ),
                if (c.has('SAVE_CONFIG'))
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Most results need saving, which restarts Klipper.',
                            style: TextStyle(color: C.muted, fontSize: 12),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: () async {
                            if (await confirm(
                                  context,
                                  'Save calibration results?',
                                  message:
                                      'Runs SAVE_CONFIG. Klipper restarts.',
                                  action: 'Save & restart',
                                  danger: true,
                                ) &&
                                mounted) {
                              run(context, () => c.gcode('SAVE_CONFIG'));
                            }
                          },
                          child: const Text('Save results'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _filamentPanel() {
    final items = [
      for (final item in _filament)
        if (c.has(item.$3)) item,
    ];
    return Panel(
      title: 'Filament',
      icon: Icons.cable_rounded,
      child: items.isEmpty
          ? Text(
              'No load/unload macros found on this printer.',
              style: TextStyle(color: C.muted),
            )
          : Column(
              children: [
                for (final (title, why, cmd, icon) in items)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(icon, color: C.accent),
                    title: Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      why,
                      style: TextStyle(color: C.muted, fontSize: 12),
                    ),
                    onTap: () => _runCommand(title, cmd, why),
                  ),
              ],
            ),
    );
  }

  Widget _maintenancePanel() {
    final items = settings.jsonList(_maintKey);
    final hours = _printHours;
    return Panel(
      title: 'Maintenance',
      icon: Icons.build_circle_outlined,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        PopupMenuButton<String>(
          tooltip: 'More reminder actions',
          enabled: hours != null,
          onSelected: (v) => v == 'usual' ? _addUsualReminders(hours!) : _copyReminders(),
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'usual', child: Text('Add the usual reminders for this printer')),
            if (settings.strings('printers').length > 1 && items.isNotEmpty)
              const PopupMenuItem(value: 'copy', child: Text('Copy my reminders to the other printers')),
          ],
        ),
        IconButton(
        tooltip: 'Add reminder',
        icon: const Icon(Icons.add_rounded),
        onPressed: hours == null
            ? null
            : () async {
                final name = await askText(
                  context,
                  'New reminder',
                  hint: 'e.g. Replace PTFE tube',
                  action: 'Next',
                );
                if (name == null || name.isEmpty || !mounted) return;
                final every = await askNumber(
                  context,
                  'Every how many print hours?',
                  presets: const [25, 50, 100, 200, 500],
                  unit: ' h',
                );
                if (every == null || every <= 0) return;
                settings.setJsonList(_maintKey, [
                  ...items,
                  {'name': name, 'hours': every.toDouble(), 'since': hours},
                ]);
                setState(() {});
              },
        ),
      ]),
      child: hours == null
          ? const LinearProgressIndicator()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${hours.toStringAsFixed(0)} print hours in total',
                  style: TextStyle(color: C.muted, fontSize: 12),
                ),
                const SizedBox(height: 10),
                if (items.isEmpty)
                  StateView.empty(
                    Icons.build_circle_outlined,
                    'No reminders. Add your own with +, or start from the usual ones.',
                    action: FilledButton.tonal(
                      onPressed: () {
                        settings.setJsonList(_maintKey, [
                          for (final (name, every) in maintenanceTemplate(widget.printer.name))
                            {'name': name, 'hours': every, 'since': hours},
                        ]);
                        setState(() {});
                      },
                      child: const Text('Add the usual reminders'),
                    ),
                  ),
                for (final (i, m) in items.indexed) ...[
                  () {
                    final every = (m['hours'] as num).toDouble();
                    final used = (hours - (m['since'] as num).toDouble()).clamp(
                      0,
                      1e9,
                    );
                    final f = every <= 0 ? 0.0 : used / every;
                    final color = f >= 1
                        ? C.danger
                        : (f >= 0.8 ? C.warn : C.accent);
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(R.sm),
                                  // Tap to change how often it's due.
                                  onTap: () async {
                                    final every = await askNumber(
                                      context,
                                      '${m['name']}: every how many print hours?',
                                      presets: const [25, 50, 100, 200, 500],
                                      unit: ' h',
                                    );
                                    if (every == null || every <= 0 || !mounted) return;
                                    items[i] = {...m, 'hours': every.toDouble()};
                                    settings.setJsonList(_maintKey, items);
                                    setState(() {});
                                  },
                                  child: Text(
                                    '${m['name']}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              Text(
                                '${used.toStringAsFixed(0)} / ${every.toStringAsFixed(0)} h',
                                style: TextStyle(
                                  color: f >= 1 ? C.danger : C.muted,
                                  fontSize: 12,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Mark done',
                                icon: const Icon(Icons.check_rounded, size: 18),
                                onPressed: () async {
                                  if (!await confirm(
                                        context,
                                        'Mark "${m['name']}" as done?',
                                        action: 'Done',
                                      ) ||
                                      !mounted) {
                                    return;
                                  }
                                  items[i] = {...m, 'since': hours};
                                  settings.setJsonList(_maintKey, items);
                                  // Also in Workshop → Maintenance log.
                                  settings.setJsonList('maintLog.${widget.printer.key}', [
                                    ...settings.jsonList('maintLog.${widget.printer.key}'),
                                    {'text': '${m['name']} (at ${hours.round()} print hours)', 'at': DateTime.now().millisecondsSinceEpoch},
                                  ]);
                                  setState(() {});
                                },
                              ),
                              IconButton(
                                tooltip: 'Remove',
                                icon: const Icon(Icons.close_rounded, size: 18),
                                onPressed: () async {
                                  if (!await confirm(context, 'Remove "${m['name']}"?', action: 'Remove', danger: true) ||
                                      !mounted) {
                                    return;
                                  }
                                  settings.setJsonList(
                                    _maintKey,
                                    [...items]..removeAt(i),
                                  );
                                  setState(() {});
                                },
                              ),
                            ],
                          ),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: LinearProgressIndicator(
                              value: f.clamp(0, 1).toDouble(),
                              minHeight: 6,
                              backgroundColor: C.surfaceHi,
                              color: color,
                            ),
                          ),
                        ],
                      ),
                    );
                  }(),
                ],
              ],
            ),
    );
  }

  Widget _powerPanel() => FutureBuilder<List<PowerDevice>>(
    future: _power,
    builder: (context, snap) {
      final devices = snap.data ?? const [];
      if (devices.isEmpty) return const SizedBox.shrink();
      return Panel(
        title: 'Power',
        icon: Icons.power_rounded,
        child: Column(
          children: [
            for (final d in devices)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(d.name),
                value: d.on,
                onChanged: (on) async {
                  if (!on &&
                      !await confirm(
                        context,
                        'Turn off ${d.name}?',
                        message: c.status.state == 'printing' || c.status.state == 'paused'
                            ? 'A print is running: it will stop and be lost. Anything powered by it stops immediately.'
                            : 'Anything powered by it stops immediately.',
                        action: 'Turn off',
                        danger: true,
                      )) {
                    return;
                  }
                  if (!context.mounted) return;
                  await run(context, () => c.setPower(d.name, on));
                  setState(() {});
                },
              ),
          ],
        ),
      );
    },
  );

  Future<void> _showAlerts(String topic) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Recent alerts'),
          content: SizedBox(
            width: 480,
            height: 420,
            child: FutureBuilder<List<SentAlert>>(
              future: recentAlerts(topic),
              builder: (_, s) {
                if (s.hasError) return Text('${s.error}');
                if (!s.hasData) return const Center(child: CircularProgressIndicator());
                if (s.data!.isEmpty) return const Text('No alerts in the last 12 hours.');
                var q = '';
                return StatefulBuilder(builder: (ctx, set) => Column(children: [
                  TextField(
                    decoration: InputDecoration(
                        isDense: true, hintText: 'Find in ${s.data!.length} alerts', prefixIcon: const Icon(Icons.search_rounded)),
                    onChanged: (v) => set(() => q = v.toLowerCase()),
                  ),
                  Expanded(child: ListView(children: [
                  for (final a in s.data!)
                    if (q.isEmpty || '${a.title} ${a.message}'.toLowerCase().contains(q))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(a.title),
                      subtitle: Text('${fmtAgo(a.at)} · ${a.message}'),
                      trailing: a.picture == null
                          ? null
                          : ClipRRect(
                              borderRadius: BorderRadius.circular(R.sm),
                              child: Image.network(a.picture!, width: 64, height: 48, fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => const Icon(Icons.image_not_supported_outlined)),
                            ),
                    ),
                ])),
                ]));
              },
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
        ),
      );

  Widget _remotePanel() {
    final alerts = c.relay?.alerts;
    if (c.relay != null) {
      return Panel(
        title: 'Away from home',
        icon: Icons.public_rounded,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  c.viaRelay ? Icons.public_rounded : Icons.wifi_rounded,
                  color: C.accent,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    c.viaRelay ? 'Connected through your home bridge.' : 'Paired with your home bridge. It takes over when you leave home.',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              ActionChip(
                avatar: const Icon(Icons.notifications_outlined, size: 16),
                label: const Text('Alert history'),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _AlertHistory(client: c))),
              ),
              ActionChip(
                avatar: const Icon(Icons.article_outlined, size: 16),
                label: const Text('Bridge log'),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => _BridgeLog(client: c))),
              ),
              ActionChip(
                avatar: const Icon(Icons.system_update_alt_rounded, size: 16),
                label: const Text('Check bridge version'),
                onPressed: () async {
                  try {
                    final v = '${(jsonDecode(await c.bridgeText('/bridge/info')) as Map)['version']}';
                    if (!mounted) return;
                    final behind = v != 'dev' && isNewer('v$kAppVersion', v);
                    toast(context, behind
                        ? 'Bridge $v is older than the app ($kAppVersion). On the NAS: docker compose pull && docker compose up -d'
                        : 'Bridge $v is up to date');
                  } catch (e) {
                    if (mounted) toast(context, '$e', error: true);
                  }
                },
              ),
            ]),
            if (alerts != null) ...[
              const SizedBox(height: 14),
              const Text(
                'Alerts with the app closed',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Your bridge sends finished / failed / paused / humidity alerts to a '
                'private ntfy topic. Install the free ntfy app, tap "+" and paste this topic:',
                style: TextStyle(color: C.muted, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
                decoration: BoxDecoration(
                  color: C.surfaceHi,
                  borderRadius: BorderRadius.circular(R.md),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: SelectableText(
                        alerts,
                        style: mono.copyWith(fontSize: 12),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Copy',
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: alerts));
                        toast(context, 'Topic copied');
                      },
                    ),
                  ],
                ),
              ),
              Wrap(spacing: 4, children: [
                TextButton.icon(
                  onPressed: () => launchUrl(
                    Uri.parse('https://docs.ntfy.sh/subscribe/phone/'),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: const Text('Get the ntfy app'),
                ),
                TextButton.icon(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Scan to subscribe'),
                      content: SizedBox(
                        width: 240,
                        height: 240,
                        child: QrImageView(data: alerts, backgroundColor: Colors.white),
                      ),
                      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
                    ),
                  ),
                  icon: const Icon(Icons.qr_code_rounded, size: 18),
                  label: const Text('Show as QR'),
                ),
                TextButton.icon(
                  onPressed: () => _showAlerts(alerts),
                  icon: const Icon(Icons.history_rounded, size: 18),
                  label: const Text('Recent alerts'),
                ),
                TextButton.icon(
                  onPressed: () => run(context, () => sendTestAlert(alerts), done: 'Test alert sent. Check your phone.'),
                  icon: const Icon(Icons.notifications_active_outlined, size: 18),
                  label: const Text('Send a test alert'),
                ),
              ]),
              Text(
                'Keep the topic private: anyone who has it can read your alerts.',
                style: TextStyle(color: C.muted, fontSize: 12),
              ),
            ],
          ],
        ),
      );
    }
    return Panel(
      title: 'Away from home',
      icon: Icons.public_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Printer Hub talks to the printer directly on your Wi-Fi, so nothing '
            'goes through anyone\'s cloud. To check prints from outside, put this '
            'phone and a computer on the printer\'s network on Tailscale (free), '
            'then add the printer again with its Tailscale address.',
            style: TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => launchUrl(
                Uri.parse('https://tailscale.com/download'),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('Get Tailscale'),
            ),
          ),
        ],
      ),
    );
  }

}

/// The home bridge's last 200 log lines.
class _BridgeLog extends StatefulWidget {
  final MoonrakerClient client;
  const _BridgeLog({required this.client});
  @override
  State<_BridgeLog> createState() => _BridgeLogState();
}

class _BridgeLogState extends State<_BridgeLog> {
  late Future<String> _text = widget.client.bridgeText('/bridge/log');

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Bridge log'), actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => setState(() => _text = widget.client.bridgeText('/bridge/log')),
          ),
        ]),
        body: FutureBuilder<String>(
          future: _text,
          builder: (context, snap) {
            if (snap.hasError) return StateView.error('${snap.error}', onRetry: () => setState(() => _text = widget.client.bridgeText('/bridge/log')));
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final lines = snap.data!.split('\n').reversed.toList();
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: lines.length,
              itemBuilder: (_, i) => SelectableText(lines[i], style: mono.copyWith(fontSize: 12)),
            );
          },
        ),
      );
}

/// The last 100 alerts your home bridge sent (kept in the printer's database).
class _AlertHistory extends StatelessWidget {
  final MoonrakerClient client;
  const _AlertHistory({required this.client});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Alert history')),
        body: FutureBuilder<dynamic>(
          future: client.dbGet('alerts_log'),
          builder: (context, snap) {
            if (snap.hasError) return StateView.error('${snap.error}');
            if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            final list = [for (final a in (snap.data as List?) ?? const []) if (a is Map) a].reversed.toList();
            if (list.isEmpty) {
              return const StateView.empty(Icons.notifications_none_rounded, 'No alerts yet. A home bridge from 1.29 keeps the last 100.');
            }
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: list.length,
              itemBuilder: (_, i) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${list[i]['title']}'),
                subtitle: Text('${fmtAgo(DateTime.fromMillisecondsSinceEpoch(((list[i]['at'] as num?) ?? 0).toInt() * 1000))} · ${list[i]['message']}'),
              ),
            );
          },
        ),
      );
}
