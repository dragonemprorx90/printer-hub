// Calculator catalogue screens: a searchable list and one page per
// calculator. The maths lives in tools_calc.dart.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'insights.dart' show fits;
import 'moonraker.dart' show Printer, clientFor;
import 'settings.dart';
import 'slicer.dart' show sliceGroups, sliceOptionError, SliceOption;
import 'tools_calc.dart';
import 'tools_slice_tools.dart' show ChipRow, ToolSection;
import 'ui.dart';

const categoryIcons = <String, IconData>{
  'Calibration': Icons.tune_rounded,
  'Filament': Icons.cable_rounded,
  'Speed and flow': Icons.speed_rounded,
  'Layers and walls': Icons.layers_outlined,
  'Size and fit': Icons.straighten_rounded,
  'Cost and time': Icons.payments_outlined,
  'Electrics': Icons.bolt_rounded,
  'Klipper config': Icons.settings_suggest_outlined,
  'Mechanics': Icons.build_outlined,
  'Units': Icons.swap_horiz_rounded,
};

/// Calculator answers that are slice editor settings:
/// calculator id → [(slice option key, result label)].
const sliceLinks = <String, List<(String, String)>>{
  'flow_wall': [('filament_flow_ratio', 'As a flow ratio')],
  'orca_flow': [('filament_flow_ratio', 'New flow ratio')],
  'temp_tower': [('nozzle_temperature', 'Print at')],
  'retract_tower': [('filament_retraction_length', 'Retraction length')],
  'hole_comp': [('xy_hole_compensation', 'X-Y hole compensation')],
  'elephant': [('elefant_foot_compensation', 'Elephant foot compensation')],
  'max_flow_test': [('filament_max_volumetric_speed', 'Set in the slicer')],
  'walls': [('wall_loops', 'Walls')],
  'shells': [('top_shell_layers', 'Layers'), ('bottom_shell_layers', 'Layers')],
  'top_for_infill': [('top_shell_layers', 'Top layers')],
  'z_magic': [('layer_height', 'Nearest good height')],
  'start_settings': [('nozzle_temperature', 'Nozzle'), ('bed_temperature', 'Bed')],
  'nozzle_guide': [('line_width', 'Line width to start with')],
  'max_speed': [('outer_wall_speed', 'At 85% (safe)')],
};

/// The slice editor overrides [c]'s answers [r] would set, as key → value,
/// leaving out anything the editor wouldn't accept.
Map<String, String> sliceOverrides(Calc c, List<CalcResult> r) {
  final out = <String, String>{};
  final opts = {
    for (final g in sliceGroups)
      for (final o in g.$3) o.key: o,
  };
  for (final (key, label) in sliceLinks[c.id] ?? const <(String, String)>[]) {
    final hit = r.where((x) => x.label == label).firstOrNull;
    final n = RegExp(r'-?\d+(\.\d+)?').firstMatch(hit?.copy ?? hit?.value ?? '')?[0];
    final o = opts[key];
    if (n != null && o != null && sliceOptionError(o, n) == null) out[key] = n;
  }
  return out;
}

/// Saves [values] as overrides for the printer the slice editor used last.
/// Returns that printer's id.
String applySliceOverrides(Map<String, String> values) {
  // Never sliced yet: which printer is unknown, so set both.
  final printers = settings.text('slice.printer').isEmpty ? const ['k2plus', 'u1'] : [settings.text('slice.printer')];
  for (final printer in printers) {
    final key = 'slice.$printer.overrides';
    Map<String, dynamic> now;
    try {
      now = (jsonDecode(settings.text(key, '{}')) as Map).cast<String, dynamic>();
    } catch (_) {
      now = {};
    }
    settings.setText(key, jsonEncode({...now, ...values}));
  }
  return printers.length == 1 ? printers.first : 'every printer';
}

String _optionLabel(String key) =>
    [for (final g in sliceGroups) ...g.$3].firstWhere((o) => o.key == key, orElse: () => SliceOption(key, key)).label;

/// Values saved for [c] (only keys it still has), or its defaults.
Map<String, double> savedValues(Calc c) {
  final out = c.defaults;
  try {
    final m = jsonDecode(settings.text('calc.v.${c.id}', '{}')) as Map;
    for (final i in c.inputs) {
      final v = m[i.key];
      if (v is num && i.check(v.toDouble()) == null) out[i.key] = v.toDouble();
    }
  } catch (_) {}
  return out;
}

/// Kept answers, newest first: {id, at, inputs, answer}.
List<Map<String, dynamic>> calcHistory() => settings.jsonList('calc.history');

/// Keeps [c]'s answer for [v] in the history (at most 50).
void keepAnswer(Calc c, Map<String, double> v) {
  final (r, err) = c.solve(v);
  if (err != null || r.isEmpty) return;
  final main = r.where((x) => x.main).firstOrNull ?? r.first;
  settings.setJsonList(
    'calc.history',
    [
      {'id': c.id, 'at': DateTime.now().millisecondsSinceEpoch, 'inputs': v, 'answer': '${main.label}: ${main.value}'},
      ...calcHistory(),
    ].take(50).toList(),
  );
}

/// Every kept answer as text, newest first: "2026-12-01 Calculator: answer".
String keptAnswersText() => [
  for (final h in calcHistory())
    if (calcById('${h['id']}') case final c?)
      '${fmtDate(DateTime.fromMillisecondsSinceEpoch(h['at'] as int))} ${c.title}: ${h['answer']}',
].join('\n');

void _remember(Calc c) {
  final r = [c.id, ...settings.strings('calc.recent').where((x) => x != c.id)].take(6).toList();
  settings.setStrings('calc.recent', r);
}

/// The catalogue. [embedded] leaves out the Scaffold (Workshop tab).
class CalculatorsView extends StatefulWidget {
  final bool embedded;

  /// Shown under the list (e.g. Workshop's live "fits my printers").
  final List<Widget> footer;
  const CalculatorsView({super.key, this.embedded = true, this.footer = const []});
  @override
  State<CalculatorsView> createState() => _CalculatorsViewState();
}

class _CalculatorsViewState extends State<CalculatorsView> {
  final _q = TextEditingController();
  final _qFocus = FocusNode(debugLabel: 'calculator search');
  String? _cat;

  @override
  void dispose() {
    _q.dispose();
    _qFocus.dispose();
    super.dispose();
  }

  Future<void> _open(Calc c, {Map<String, double>? inputs}) async {
    _remember(c);
    if (inputs != null) settings.setText('calc.v.${c.id}', jsonEncode(inputs));
    await Navigator.push(context, MaterialPageRoute(builder: (_) => CalcPage(calc: c)));
    if (mounted) setState(() {}); // favourites and recents may have changed
  }

  Widget _tile(Calc c) {
    final fav = settings.strings('calc.favs').contains(c.id);
    return Tile(
      onTap: () => _open(c),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
        child: Row(
          children: [
            Icon(categoryIcons[c.category], size: 20, color: C.muted),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    c.summary,
                    style: T.small.copyWith(color: C.muted),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: fav ? 'Remove from favourites' : 'Add to favourites',
              icon: Icon(fav ? Icons.star_rounded : Icons.star_outline_rounded, color: fav ? C.accent : C.muted),
              onPressed: () => setState(() {
                final f = settings.strings('calc.favs');
                settings.setStrings('calc.favs', fav ? ([...f]..remove(c.id)) : [...f, c.id]);
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _grid(List<Calc> list) => LayoutBuilder(
    builder: (context, box) {
      final cols = (box.maxWidth / 380).floor().clamp(1, 3);
      final w = (box.maxWidth - 12 * (cols - 1)) / cols;
      return Wrap(
        spacing: 12,
        runSpacing: 8,
        children: [for (final c in list) SizedBox(width: w, child: _tile(c))],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final q = _q.text;
    final hits = searchCalcs(q, category: _cat);
    final favs = [for (final id in settings.strings('calc.favs')) ?calcById(id)];
    final recent = [for (final id in settings.strings('calc.recent')) ?calcById(id)];
    final browsing = q.isEmpty && _cat == null;
    final body = ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _q,
          focusNode: _qFocus,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          onSubmitted: (_) {
            if (hits.length == 1) _open(hits.first);
          },
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: 'Search ${calculators.length} calculators (flow, esteps, M3…) · ⌘F',
            suffixIcon: q.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(_q.clear),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final cat in [null, ...categories])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    avatar: cat == null ? null : Icon(categoryIcons[cat], size: 16),
                    label: Text(cat == null ? 'All' : '$cat · ${calculators.where((c) => c.category == cat).length}'),
                    selected: _cat == cat,
                    onSelected: (_) => setState(() => _cat = cat),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (browsing && favs.isNotEmpty) ...[
          const ToolSection('Favourites', icon: Icons.star_outline_rounded),
          const SizedBox(height: 8),
          _grid(favs),
          const SizedBox(height: 16),
        ],
        if (browsing && calcHistory().isNotEmpty) ...[
          Row(
            children: [
              Expanded(
                child: const ToolSection('Kept answers', icon: Icons.bookmark_outline_rounded),
              ),
              IconButton(
                tooltip: 'Copy all kept answers',
                icon: const Icon(Icons.copy_all_rounded, size: 18),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: keptAnswersText()));
                  toast(context, 'Copied ${calcHistory().length} answers');
                },
              ),
              TextButton(
                onPressed: () async {
                  if (await confirm(context, 'Forget all ${calcHistory().length} kept answers?', action: 'Forget all', danger: true) &&
                      mounted) {
                    setState(() => settings.setJsonList('calc.history', []));
                  }
                },
                child: const Text('Clear'),
              ),
            ],
          ),
          for (final (i, h) in calcHistory().take(5).indexed)
            if (calcById('${h['id']}') case final c?)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(categoryIcons[c.category], size: 18, color: C.muted),
                title: Text('${c.title} · ${h['answer']}', maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(fmtAgo(DateTime.fromMillisecondsSinceEpoch(h['at'] as int))),
                onTap: () => _open(
                  c,
                  inputs: {for (final e in (h['inputs'] as Map).entries) '${e.key}': (e.value as num).toDouble()},
                ),
                trailing: IconButton(
                  tooltip: 'Forget this answer',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () => setState(() => settings.setJsonList('calc.history', calcHistory()..removeAt(i))),
                ),
              ),
          const SizedBox(height: 16),
        ],
        if (browsing && recent.isNotEmpty) ...[
          Row(children: [
            const Expanded(child: ToolSection('Recent', icon: Icons.history_rounded)),
            TextButton(
              onPressed: () => setState(() => settings.setStrings('calc.recent', const [])),
              child: const Text('Clear'),
            ),
          ]),
          _grid(recent.where((c) => !favs.contains(c)).take(4).toList()),
          const SizedBox(height: 16),
        ],
        if (hits.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 32),
            child: StateView.empty(
              Icons.search_off_rounded,
              'No calculator matches "$q".',
              action: TextButton(
                onPressed: () => setState(() {
                  _q.clear();
                  _cat = null;
                }),
                child: const Text('Show all'),
              ),
            ),
          )
        else if (browsing)
          for (final cat in categories) ...[
            ToolSection(cat, icon: categoryIcons[cat]),
            _grid([
              for (final c in hits)
                if (c.category == cat) c,
            ]),
            const SizedBox(height: 16),
          ]
        else ...[
          Text(
            '${hits.length} ${hits.length == 1 ? 'calculator' : 'calculators'}',
            style: T.small.copyWith(color: C.muted),
          ),
          const SizedBox(height: 8),
          _grid(hits),
        ],
        for (final w in widget.footer) ...[w, const SizedBox(height: 12)],
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Nothing here talks to a printer: type what you measured, copy the answer.',
            textAlign: TextAlign.center,
            style: T.caption.copyWith(color: C.muted),
          ),
        ),
      ],
    );
    final keyed = CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _qFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): _qFocus.requestFocus,
      },
      child: Focus(autofocus: true, child: body),
    );
    if (widget.embedded) return keyed;
    return Scaffold(
      appBar: AppBar(title: const Text('Calculators')),
      body: keyed,
    );
  }
}

/// One calculator: fields on the left (top on a phone), answers on the
/// right, updated as you type.
class CalcPage extends StatefulWidget {
  final Calc calc;
  const CalcPage({super.key, required this.calc});
  @override
  State<CalcPage> createState() => _CalcPageState();
}

class _CalcPageState extends State<CalcPage> {
  late Map<String, double> _v = savedValues(widget.calc);

  /// Answers kept to compare with ("A"), by label.
  Map<String, String>? _a;
  final _bad = <String, String>{};
  int _gen = 0; // bumps to rebuild the fields after a reset
  final _ctl = <String, TextEditingController>{}; // number fields, by key

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// ↑ / ↓ in a number field: one step of its last shown decimal place
  /// (7.5 steps by 0.1, 100 by 1); ⇧ for ten steps.
  KeyEventResult _stepKey(CalcInput i, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final up = e.logicalKey == LogicalKeyboardKey.arrowUp;
    if (!up && e.logicalKey != LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
    final c = _ctl[i.key]!;
    final n = stepNumber(c.text, up ? 1 : -1, integer: i.integer, big: HardwareKeyboard.instance.isShiftPressed);
    if (n == null) return KeyEventResult.handled;
    final v = n.clamp(i.min ?? -double.infinity, i.max ?? double.infinity).toDouble();
    final text = fmtNum(v, 6);
    c.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    _set(i.key, v, text);
    return KeyEventResult.handled;
  }
  String? _whatIf; // the input the "What if" table moves

  Calc get c => widget.calc;

  void _set(String k, double? n, String raw) {
    setState(() {
      final input = c.inputs.firstWhere((i) => i.key == k);
      if (n == null) {
        _bad[k] = raw.trim().isEmpty ? 'Enter a number' : 'Not a number';
        return;
      }
      final p = input.check(n);
      if (p != null) {
        _bad[k] = p;
        return;
      }
      _bad.remove(k);
      _v[k] = n;
      settings.setText('calc.v.${c.id}', jsonEncode(_v));
    });
  }

  void _reset() => setState(() {
    _v = c.defaults;
    _bad.clear();
    _gen++;
    for (final c in _ctl.values) {
      c.dispose();
    }
    _ctl.clear();
    settings.setText('calc.v.${c.id}', '{}');
  });

  void _copy(String text, [String what = 'Copied']) {
    Clipboard.setData(ClipboardData(text: text));
    toast(context, what);
  }

  Widget _field(CalcInput i, bool last) {
    if (i.choices != null) {
      return DropdownButtonFormField<int>(
        key: ValueKey('${i.key}/$_gen'),
        initialValue: _v[i.key]!.round().clamp(0, i.choices!.length - 1),
        isExpanded: true,
        decoration: InputDecoration(labelText: i.label, helperText: i.help, helperMaxLines: 2),
        items: [
          for (final (n, l) in i.choices!.indexed)
            DropdownMenuItem(
              value: n,
              child: Text(l, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (n) => n == null ? null : _set(i.key, n.toDouble(), '$n'),
      );
    }
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, e) => _stepKey(i, e),
      child: _numberField(i, last),
    );
  }

  Widget _numberField(CalcInput i, bool last) {
    return TextFormField(
      key: ValueKey('${i.key}/$_gen'),
      controller: _ctl.putIfAbsent(i.key, () => TextEditingController(text: fmtNum(_v[i.key]!, 6))),
      keyboardType: TextInputType.numberWithOptions(decimal: !i.integer, signed: (i.min ?? -1) < 0),
      textInputAction: last ? TextInputAction.done : TextInputAction.next,
      inputFormatters: [
        FilteringTextInputFormatter.allow(
            i.unit == 'mm' ? RegExp(r'[0-9.,\-+ incm"/h]') : i.unit == '°C' ? RegExp(r'[0-9.,\-+ °fFcC]') : RegExp(r'[0-9.,\-+ ]')),
      ],
      decoration: InputDecoration(
        labelText: i.label,
        suffixText: i.unit,
        helperText: _bad[i.key] == null
            ? (i.help ?? (i.unit == 'mm' ? 'Inches work too: 2 in, 1/2"' : i.unit == '°C' ? '°F works too: 450F' : null))
            : null,
        helperMaxLines: 2,
        errorText: _bad[i.key],
      ),
      onChanged: (t) => _set(i.key, parseWithUnit(t, i.unit), t),
    );
  }

  Widget _results() {
    final (r, err) = _bad.isEmpty ? c.solve(_v) : (const <CalcResult>[], 'Fix the highlighted fields.');
    if (err != null) {
      return Hint(err, color: C.danger);
    }
    final main = r.where((x) => x.main).firstOrNull ?? r.firstWhere((x) => !x.warn, orElse: () => r.first);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!main.warn)
          Semantics(
            liveRegion: true,
            label: '${main.label}: ${main.value}',
            child: InkWell(
              borderRadius: BorderRadius.circular(R.md),
              onTap: () => _copy(main.copy ?? main.value, 'Copied ${main.copy ?? main.value}'),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(main.label, style: T.small.copyWith(color: C.muted)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(child: heroValue(main.value)),
                        Icon(Icons.copy_rounded, size: 18, color: C.muted),
                      ],
                    ),
                    if (_a?[main.label] case final was? when was != main.value)
                      Text('A: $was', style: T.small.copyWith(color: C.muted)),
                  ],
                ),
              ),
            ),
          ),
        for (final x in r)
          if (x.warn)
            Padding(padding: const EdgeInsets.only(top: 8), child: Hint(x.value))
          else if (x != main)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(x.label, style: T.small.copyWith(color: C.muted)),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        SelectableText(x.value, textAlign: TextAlign.end, style: T.value.copyWith(fontSize: 14)),
                        if (_a?[x.label] case final was? when was != x.value)
                          Text('A: $was', style: T.caption.copyWith(color: C.muted)),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy ${x.label}',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    onPressed: () => _copy(x.copy ?? x.value, 'Copied ${x.copy ?? x.value}'),
                  ),
                ],
              ),
            ),
        if ([for (final i in c.inputs) if (i.choices == null) i] case final ins when ins.isNotEmpty && !main.warn)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: const EdgeInsets.only(bottom: 8),
              title: Text('What if…', style: T.small.copyWith(fontWeight: FontWeight.w600)),
              subtitle: Text('How ${main.label.toLowerCase()} moves when one input changes',
                  style: T.caption.copyWith(color: C.muted)),
              children: [
                ChipRow(spacing: 6, children: [
                  for (final i in ins)
                    ChoiceChip(
                      label: Text(i.label),
                      selected: (_whatIf ?? ins.first.key) == i.key,
                      onSelected: (_) => setState(() => _whatIf = i.key),
                    ),
                ]),
                const SizedBox(height: 8),
                for (final (step, input, answer) in whatIf(c, _v, _whatIf ?? ins.first.key))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(children: [
                      SizedBox(
                        width: 56,
                        child: Text('${step > 0 ? '+' : '−'}${(step.abs() * 100).round()}%',
                            style: T.small.copyWith(color: C.muted)),
                      ),
                      Expanded(
                        child: Text(
                          '$input ${ins.firstWhere((i) => i.key == (_whatIf ?? ins.first.key)).unit}'.trim(),
                          style: T.small,
                        ),
                      ),
                      Flexible(
                        flex: 2,
                        child: Text(answer, textAlign: TextAlign.end, style: T.value.copyWith(fontSize: 14)),
                      ),
                    ]),
                  ),
              ],
            ),
          ),
        if (sliceOverrides(c, r) case final o when o.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.layers_rounded, size: 18),
              label: Text(
                'Use in the slice editor: ${o.entries.map((e) => '${_optionLabel(e.key)} ${e.value}').join(', ')}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onPressed: () {
                final printer = applySliceOverrides(o);
                toast(context, 'Set for your next slice on $printer. Change it any time in the slice editor.');
              },
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final fav = settings.strings('calc.favs').contains(c.id);
    final fields = Panel(
      title: 'What you have',
      icon: Icons.edit_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (n, i) in c.inputs.indexed)
            Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: _field(i, n == c.inputs.length - 1)),
        ],
      ),
    );
    final answers = Panel(
      title: 'Answer',
      icon: Icons.calculate_outlined,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: _a == null ? 'Compare: keep these answers as A' : 'Stop comparing',
            isSelected: _a != null,
            onPressed: _bad.isNotEmpty && _a == null
                ? null
                : () => setState(
                    () => _a = _a != null
                        ? null
                        : {
                            for (final x in c.solve(_v).$1)
                              if (!x.warn) x.label: x.value,
                          },
                  ),
            icon: const Icon(Icons.compare_arrows_rounded, size: 20),
          ),
          IconButton(
            tooltip: 'Keep this answer',
            onPressed: _bad.isNotEmpty
                ? null
                : () {
                    keepAnswer(c, _v);
                    toast(context, 'Kept. It\'s under Kept answers in Calculators.');
                  },
            icon: const Icon(Icons.bookmark_add_outlined, size: 20),
          ),
          IconButton(
            tooltip: 'Copy all (inputs and answers)',
            onPressed: () => _copy(c.share(_v), 'Copied all'),
            icon: const Icon(Icons.copy_all_rounded, size: 20),
          ),
        ],
      ),
      child: _results(),
    );
    final how = Panel(
      title: 'How it works',
      icon: Icons.lightbulb_outline_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(c.how, style: T.small),
          const SizedBox(height: 12),
          if (relatedCalcs(c) case final rel when rel.isNotEmpty) ...[
            const ToolSection('See also', icon: Icons.link_rounded),
            const SizedBox(height: 4),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final r in rel)
                ActionChip(
                  avatar: Icon(categoryIcons[r.category], size: 16),
                  label: Text(r.title),
                  onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => CalcPage(calc: r))),
                ),
            ]),
            const SizedBox(height: 12),
          ],
          TextFormField(
            initialValue: settings.text('calc.note.${c.id}'),
            maxLines: null,
            decoration: const InputDecoration(
              labelText: 'Your notes',
              hintText: 'e.g. what worked for your spool',
              isDense: true,
            ),
            onChanged: (t) => settings.setText('calc.note.${c.id}', t),
          ),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(c.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: fav ? 'Remove from favourites' : 'Add to favourites',
            icon: Icon(fav ? Icons.star_rounded : Icons.star_outline_rounded),
            onPressed: () => setState(() {
              final f = settings.strings('calc.favs');
              settings.setStrings('calc.favs', fav ? ([...f]..remove(c.id)) : [...f, c.id]);
            }),
          ),
          IconButton(
            tooltip: 'Back to the starting numbers',
            icon: const Icon(Icons.restart_alt_rounded),
            onPressed: _reset,
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, box) {
          if (box.maxWidth >= 760) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: fields),
                  const SizedBox(width: 16),
                  Expanded(child: Column(children: [answers, const SizedBox(height: 12), how])),
                ],
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(c.summary, style: T.small.copyWith(color: C.muted)),
              const SizedBox(height: 12),
              answers,
              const SizedBox(height: 12),
              fields,
              const SizedBox(height: 12),
              how,
            ],
          );
        },
      ),
    );
  }
}

/// "Will it fit my printers?": a part size against every saved printer's
/// build volume (moved here from Workshop's old Calculators tab).
class PrinterFitPanel extends StatefulWidget {
  const PrinterFitPanel({super.key});
  @override
  State<PrinterFitPanel> createState() => _PrinterFitPanelState();
}

class _PrinterFitPanelState extends State<PrinterFitPanel> {
  final _v = [200.0, 200.0, 100.0];

  @override
  Widget build(BuildContext context) {
    final printers = [for (final s in settings.strings('printers')) Printer.fromJson(jsonDecode(s))];
    return Panel(
      title: 'Will it fit my printers?',
      icon: Icons.aspect_ratio_rounded,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          for (final (i, l) in ['X', 'Y', 'Z'].indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: TextFormField(
                initialValue: _v[i].toStringAsFixed(0),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: l, suffixText: 'mm', isDense: true),
                onChanged: (t) {
                  final n = double.tryParse(t.replaceAll(',', '.'));
                  if (n != null && n > 0) setState(() => _v[i] = n);
                },
              ),
            ),
          ],
        ]),
        const SizedBox(height: 8),
        if (printers.isEmpty) Text('Add a printer to check against it.', style: T.small.copyWith(color: C.muted)),
        for (final p in printers)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(children: [
              Expanded(child: Text(p.name, overflow: TextOverflow.ellipsis)),
              if (clientFor(p).status.buildVolume case final vol?) ...[
                Text('${vol.map((x) => x.round()).join('×')}  ', style: T.caption.copyWith(color: C.muted)),
                Text(fits(_v, vol) ? 'Fits' : 'Too big',
                    style: TextStyle(fontWeight: FontWeight.w700, color: C.ink(fits(_v, vol) ? C.accent : C.danger))),
              ] else
                Text('size unknown (offline?)', style: T.small.copyWith(color: C.muted)),
            ]),
          ),
      ]),
    );
  }
}

/// A big answer in the studio style: the number in [T.hero] with tabular
/// figures, a trailing unit ("25.4 mm", "150 g") muted at 60% size.
Widget heroValue(String value) {
  final hero = T.hero.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
  final m = RegExp(r'^([-+]?[\d.,:]+)\s+(\S.*)$').firstMatch(value);
  if (m == null) return SelectableText(value, style: hero);
  return SelectableText.rich(TextSpan(children: [
    TextSpan(text: m[1], style: hero),
    TextSpan(text: ' ${m[2]}', style: hero.copyWith(fontSize: (hero.fontSize ?? 28) * 0.6, color: C.muted)),
  ]));
}

