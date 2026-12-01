import 'package:flutter/material.dart';

import 'moonraker.dart';
import 'ui.dart';

/// Printer parts: set up a printer's extra temperatures, fans and chamber in
/// the app, without code changes. Show or remove each one, give it your own
/// name, pick which Klipper objects are the chamber heater and sensor, and add
/// an object by name. Saved per printer; nothing is sent to the printer.
Future<void> openPrinterParts(BuildContext context, MoonrakerClient c, String printerKey) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => PrinterPartsPage(client: c, printerKey: printerKey),
  ),
);

/// The kinds the page lists, in order: (title, icon, test on a Klipper object).
final partKinds = <(String, IconData, bool Function(String))>[
  ('Temperatures and heaters', Icons.thermostat_rounded, PrinterStatus.isExtraTemp),
  (
    'Fans',
    Icons.mode_fan_off_rounded,
    (o) => o == 'fan' || o.startsWith('fan_generic ') || o.startsWith('output_pin fan'),
  ),
];

/// A readable default name for a Klipper object ("temperature_sensor mcu_temp" -> "mcu temp").
String partDefaultName(String o) => o == 'fan' ? 'Part cooling' : o.substring(o.indexOf(' ') + 1).replaceAll('_', ' ');

class PrinterPartsPage extends StatefulWidget {
  final MoonrakerClient client;
  final String printerKey;
  const PrinterPartsPage({super.key, required this.client, required this.printerKey});
  @override
  State<PrinterPartsPage> createState() => _PrinterPartsPageState();
}

class _PrinterPartsPageState extends State<PrinterPartsPage> {
  MoonrakerClient get c => widget.client;
  PartsSetup get p => c.status.parts;

  Future<void> _set(PartsSetup n) async {
    c.applyParts(n);
    setState(() {});
    await n.save(widget.printerKey);
  }

  List<String> get _known => {...c.objects, ...p.extra}.toList()..sort();

  Future<void> _rename(String o) async {
    final v = await askText(
      context,
      'Name for ${partDefaultName(o)}',
      initial: p.names[o] ?? '',
      hint: partDefaultName(o),
      action: 'Save',
      maxLength: 40,
    );
    if (v == null) return;
    await _set(p.copyWith(names: {...p.names, o: v.trim()}..removeWhere((_, n) => n.isEmpty)));
  }

  Future<void> _add() async {
    final v = (await askText(
      context,
      'Add a Klipper object',
      hint: 'e.g. temperature_sensor mcu_temp',
      action: 'Add',
      maxLength: 80,
    ))?.trim();
    if (v == null || v.isEmpty || !mounted) return;
    if (!partKinds.any((k) => k.$3(v))) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Use a temperature_sensor, temperature_fan, heater_generic, fan_generic or output_pin fan name.',
          ),
        ),
      );
      return;
    }
    if (c.objects.isNotEmpty && !c.objects.contains(v)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('The printer has no "$v" right now. Added anyway; it shows once Klipper has it.')),
      );
    }
    await _set(p.copyWith(extra: {...p.extra, v}.toList(), hidden: {...p.hidden}..remove(v)));
  }

  String _value(String o) {
    final r = c.status.raw[o];
    final t = r?['temperature'], tg = r?['target'];
    if (t is num) return '${Units.deg(t)}${tg is num && tg > 0 ? ' → ${Units.deg(tg)}' : ''}';
    final f = r?['speed'] ?? r?['value'];
    if (f is num) return '${(f * 100).round()}%';
    return '';
  }

  Widget _row(String o) {
    final shown = !p.hidden.contains(o);
    final mine = p.extra.contains(o);
    final v = _value(o);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minTileHeight: 56,
      // What kind of part it is, at a glance (studio list rows).
      leading: RowIcon(
        o.startsWith('heater') || o == 'extruder' || o.startsWith('extruder')
            ? Icons.local_fire_department_outlined
            : o.contains('fan')
                ? Icons.mode_fan_off_outlined
                : Icons.thermostat_outlined,
        color: shown ? null : C.muted.withValues(alpha: 0.5),
      ),
      title: Text(p.label(o, partDefaultName(o))),
      subtitle: Text([o, if (v.isNotEmpty) v].join(' · '), style: T.caption.copyWith(color: C.muted)),
      onTap: () => _rename(o),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (mine)
            IconButton(
              tooltip: 'Remove from the list',
              icon: Icon(Icons.delete_outline_rounded, color: C.muted),
              onPressed: () => _set(p.copyWith(extra: [...p.extra]..remove(o), names: {...p.names}..remove(o))),
            ),
          Switch(
            value: shown,
            onChanged: (on) => _set(p.copyWith(hidden: on ? ({...p.hidden}..remove(o)) : {...p.hidden, o})),
          ),
        ],
      ),
    );
  }

  Widget _chamber(
    String title,
    String? value,
    List<String> options,
    String? Function() guess,
    void Function(String?) set,
  ) {
    // null = let the app guess; '' = none.
    final g = guess();
    final items = <(String?, String)>[
      (null, 'Automatic${g != null ? ' (${partDefaultName(g)})' : ''}'),
      ('', 'None'),
      for (final o in options) (o, p.label(o, partDefaultName(o))),
    ];
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      trailing: DropdownButton<String?>(
        value: items.any((i) => i.$1 == value) ? value : null,
        underline: const SizedBox.shrink(),
        items: [for (final (v, l) in items) DropdownMenuItem(value: v, child: Text(l))],
        onChanged: set,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final known = _known;
    final heaters = known.where((o) => o.startsWith('heater_generic ')).toList();
    final sensors = known
        .where((o) => o.startsWith('temperature_sensor ') || o.startsWith('temperature_fan '))
        .toList();
    String? present(List<String> names) => names.where(c.objects.contains).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Printer parts'),
        actions: [
          if (!p.isEmpty)
            TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: const Text('Reset printer parts?'),
                    content: const Text(
                      "Your names, removed parts, chamber choices and added objects go back to the app's defaults.",
                    ),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                      FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Reset')),
                    ],
                  ),
                );
                if (ok == true) await _set(const PartsSetup());
              },
              child: const Text('Reset'),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add by name'),
      ),
      body: StreamBuilder<PrinterStatus>(
        stream: c.stream,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            Text(
              'Choose what the printer page shows. Tap a part to rename it, use the switch to show or remove it, '
              "and add anything Klipper has that isn't listed. Saved on this device; nothing is sent to the printer.",
              style: T.small.copyWith(color: C.muted),
            ),
            if (c.objects.isEmpty && !c.status.online)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Hint('The printer is offline: the list fills in when it connects.'),
              ),
            const SizedBox(height: 12),
            Panel(
              title: 'Chamber',
              icon: Icons.sensor_door_outlined,
              child: Column(
                children: [
                  _chamber(
                    'Chamber heater',
                    p.chamberHeater,
                    heaters,
                    () => present(PrinterStatus.chamberHeaters),
                    (v) => _set(p.copyWith(chamberHeater: () => v)),
                  ),
                  _chamber(
                    'Chamber temperature',
                    p.chamberSensor,
                    [...sensors, ...heaters],
                    () => present(PrinterStatus.chamberSensors),
                    (v) => _set(p.copyWith(chamberSensor: () => v)),
                  ),
                ],
              ),
            ),
            for (final (title, icon, test) in partKinds) ...[
              const SizedBox(height: 12),
              Panel(
                title: title,
                icon: icon,
                child: Builder(
                  builder: (_) {
                    final list = known.where(test).toList();
                    if (list.isEmpty) return StateView.empty(icon, 'None on this printer');
                    return Column(children: [for (final o in list) _row(o)]);
                  },
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
