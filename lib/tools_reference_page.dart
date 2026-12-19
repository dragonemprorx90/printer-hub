// Reference screens on the Tools tab: materials, a print problem guide,
// the G-code dictionary and the G-code inspector. Read-only: nothing here
// sends anything to a printer.
import 'dart:async';
import 'dart:convert';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'charts.dart';
import 'core_help_page.dart' show HelpPage, HelpTab;
import 'gcode.dart';
import 'moonraker.dart';
import 'settings.dart';
import 'tools_calc.dart';
import 'tools_calc_page.dart';
import 'tools_gcode.dart';
import 'tools_materials.dart';
import 'tools_reference.dart';
import 'tools_shapes.dart';
import 'tools_slice_tools.dart' show ToolSection;
import 'ui.dart';

void _copy(BuildContext context, String text, [String? what]) {
  Clipboard.setData(ClipboardData(text: text));
  toast(context, what ?? 'Copied');
}

Widget _search(TextEditingController c, String hint, VoidCallback changed, [FocusNode? focus]) => TextField(
  controller: c,
  focusNode: focus,
  onChanged: (_) => changed(),
  decoration: InputDecoration(
    prefixIcon: const Icon(Icons.search_rounded),
    hintText: hint,
    suffixIcon: c.text.isEmpty
        ? null
        : IconButton(
            tooltip: 'Clear',
            icon: const Icon(Icons.close_rounded),
            onPressed: () {
              c.clear();
              changed();
            },
          ),
  ),
);

/// ⌘F / Ctrl+F jumps to [focus]; Esc clears the search, then leaves the field.
Widget _findKeys(FocusNode focus, TextEditingController c, VoidCallback changed, Widget child) => Focus(
  autofocus: true,
  onKeyEvent: (_, e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    if (e.logicalKey == LogicalKeyboardKey.keyF && (hw.isMetaPressed || hw.isControlPressed)) {
      focus.requestFocus();
      c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape && focus.hasFocus) {
      if (c.text.isNotEmpty) {
        c.clear();
        changed();
      } else {
        focus.unfocus();
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  },
  child: child,
);

/// Entry panel for the Tools tab.
class ReferencePanel extends StatelessWidget {
  final MoonrakerClient? client;
  const ReferencePanel({super.key, this.client});

  @override
  Widget build(BuildContext context) {
    Widget row(IconData icon, String title, String sub, Widget Function()? page, {VoidCallback? open}) => ListTile(
      contentPadding: EdgeInsets.zero,
      minTileHeight: 60,
      leading: RowIcon(icon),
      title: Text(title),
      subtitle: Text(sub, style: T.small.copyWith(color: C.muted)),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: open ?? () => Navigator.push(context, MaterialPageRoute(builder: (_) => page!())),
    );
    return Panel(
      title: 'Reference and calculators',
      icon: Icons.menu_book_outlined,
      child: Column(
        children: [
          row(
            Icons.calculate_outlined,
            'Calculators',
            '${calculators.length} for calibration, filament, fit, cost and wiring',
            () => const CalculatorsView(embedded: false, footer: [PrinterFitPanel()]),
          ),
          row(
            Icons.science_outlined,
            'Materials',
            '${materials.length} filaments: temperatures, drying, what they need',
            null,
            // One home: Help's Materials tab shows this screen.
            open: () => HelpPage.open(context, tab: HelpTab.materials, client: client),
          ),
          row(
            Icons.healing_outlined,
            'Fix a print problem',
            '${problems.length} common problems, causes and fixes',
            null,
            // One home: Help's Print problems tab shows this screen.
            open: () => HelpPage.open(context, tab: HelpTab.problems, client: client),
          ),
          row(
            Icons.code_rounded,
            'G-code reference',
            '${gcodeRefs.length} Klipper and Marlin commands explained',
            () => const GcodeRefPage(),
          ),
          row(
            Icons.manage_search_rounded,
            'Inspect a G-code file',
            'Time, filament, temperatures and warnings, without printing',
            () => GcodeInspectorPage(client: client),
          ),
          if (client case final c?)
            ListTile(
              contentPadding: EdgeInsets.zero,
              minTileHeight: 60,
              leading: const RowIcon(Icons.category_outlined),
              title: const Text('Test shapes'),
              subtitle: Text(
                'A cube, cylinder or disc at any size, straight into the slice editor',
                style: T.small.copyWith(color: C.muted),
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => openTestShape(context, c),
            ),
        ],
      ),
    );
  }
}

/// The Materials screen as a tab (Help's "Materials"): no app bar, and
/// [query] from the host's search box, re-filtering live.
class MaterialsView extends StatelessWidget {
  final String query;
  const MaterialsView({super.key, this.query = ''});
  @override
  Widget build(BuildContext context) => MaterialsPage(query: query, embedded: true);
}

/// The print-problem screen as a tab (Help's "Print problems"): no app
/// bar, and [query] from the host's search box, re-filtering live.
class TroubleshootView extends StatelessWidget {
  final String query;
  const TroubleshootView({super.key, this.query = ''});
  @override
  Widget build(BuildContext context) => TroubleshootPage(query: query, embedded: true);
}

// ------------------------------------------------------------------ materials

class MaterialsPage extends StatefulWidget {
  /// A search from outside (Help's one search box), re-applied on every
  /// change; this screen's own search field is hidden while it is set.
  final String? query;

  /// Without the Scaffold and app bar, for a tab inside another page.
  final bool embedded;
  const MaterialsPage({super.key, this.query, this.embedded = false});
  @override
  State<MaterialsPage> createState() => _MaterialsPageState();
}

class _MaterialsPageState extends State<MaterialsPage> {
  final _q = TextEditingController();
  final _qFocus = FocusNode();
  bool? _enclosure, _abrasive, _flexible;
  bool _easy = false;
  // Remembered between visits.
  String _sort = materialSorts.any((x) => x.$1 == settings.text('materials.sort'))
      ? settings.text('materials.sort')
      : '';
  Filament? _compare;

  @override
  void dispose() {
    _q.dispose();
    _qFocus.dispose();
    super.dispose();
  }

  Widget _filter(String label, bool? value, ValueChanged<bool?> set) => FilterChip(
    label: Text(value == false ? 'No ${label.toLowerCase()}' : label),
    selected: value != null,
    onSelected: (_) => setState(() => set(value == null ? true : (value ? false : null))),
    tooltip: 'Tap to cycle: needs it → doesn\'t → any',
  );

  String get _text => widget.query ?? _q.text;

  @override
  Widget build(BuildContext context) {
    final found = searchMaterials(
      _text,
      enclosure: _enclosure,
      abrasive: _abrasive,
      flexible: _flexible,
      maxDifficulty: _easy ? 2 : null,
    );
    // Starred materials first, each part in the chosen order.
    final sorted = sortMaterials(found, _sort);
    final list = [
      ...sorted.where((m) => settings.isFavourite('material', m.name)),
      ...sorted.where((m) => !settings.isFavourite('material', m.name)),
    ];
    // (index in the saved list, material): edit and delete use the saved
    // index, not the position in the filtered list.
    final mine = [
      for (final (k, j) in settings.jsonList('materials.mine').indexed)
        if (_text.trim().isEmpty || '${j['name']}'.toLowerCase().contains(_text.trim().toLowerCase()))
          (k, myFilament(j)),
    ];
    final body = ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.query == null) ...[
          _search(_q, 'Search (PETG, outdoor, flexible…)', () => setState(() {}), _qFocus),
          const SizedBox(height: 12),
        ],
        if (widget.embedded)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => showDialog(context: context, builder: (_) => const _ChooseDialog()),
              icon: const Icon(Icons.help_outline_rounded, size: 18),
              label: const Text('Help me choose'),
            ),
          ),
        ChoiceRow(
          children: [
            _filter('Enclosure', _enclosure, (v) => _enclosure = v),
            _filter('Hardened nozzle', _abrasive, (v) => _abrasive = v),
            _filter('Flexible', _flexible, (v) => _flexible = v),
            FilterChip(
              label: const Text('Easy to print'),
              selected: _easy,
              onSelected: (v) => setState(() => _easy = v),
            ),
          ],
        ),
        if (_compare != null) ...[
          const SizedBox(height: 12),
          Hint('Comparing with ${_compare!.name}: pick another material.', color: C.accent),
        ],
        const SizedBox(height: 12),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            const ToolSection('Your materials', icon: Icons.inventory_2_outlined),
            IconButton(
              tooltip: 'Copy your materials (to paste on another device)',
              icon: const Icon(Icons.copy_rounded, size: 18),
              onPressed: settings.jsonList('materials.mine').isEmpty
                  ? null
                  : () {
                      Clipboard.setData(
                        ClipboardData(text: jsonEncode({'printerHubMaterials': settings.jsonList('materials.mine')})),
                      );
                      toast(context, 'Copied your materials');
                    },
            ),
            IconButton(
              tooltip: 'Paste materials',
              icon: const Icon(Icons.paste_rounded, size: 18),
              onPressed: () async {
                final added = importMyMaterials((await Clipboard.getData('text/plain'))?.text ?? '');
                if (!context.mounted) return;
                setState(() {});
                toast(
                  context,
                  added == 0 ? 'Nothing to paste' : 'Added $added material${added == 1 ? '' : 's'}',
                  error: added == 0,
                );
              },
            ),
            TextButton.icon(
              onPressed: () async {
                await editMyMaterial(context);
                setState(() {});
              },
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Add your own'),
            ),
          ],
        ),
        for (final (i, m) in mine)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Tile(
              onTap: () => _showMaterial(context, m),
              child: ListTile(
                title: Text(m.name),
                subtitle: Text('${tempRange(m.nozzle)} · bed ${tempRange(m.bed)} · ${m.density} g/cm³'),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Edit ${m.name}',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () async {
                        await editMyMaterial(context, index: i);
                        setState(() {});
                      },
                    ),
                    IconButton(
                      tooltip: 'Delete ${m.name}',
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      onPressed: () => setState(
                        () => settings.setJsonList('materials.mine', settings.jsonList('materials.mine')..removeAt(i)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (mine.isEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text('Add the spools you use with their own temperatures.', style: T.small.copyWith(color: C.muted)),
          ),
        Row(
          children: [
            const Expanded(child: ToolSection('All materials', icon: Icons.science_outlined)),
            Flexible(
              child: PopupMenuButton<String>(
                tooltip: 'Sort the materials',
                initialValue: _sort,
                onSelected: (v) => setState(() {
                  _sort = v;
                  settings.setText('materials.sort', v);
                }),
                itemBuilder: (_) => [for (final (k, l) in materialSorts) PopupMenuItem(value: k, child: Text(l))],
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.sort_rounded, size: 16, color: C.muted),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          materialSorts.firstWhere((x) => x.$1 == _sort).$2,
                          style: T.small.copyWith(color: C.muted),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (list.isEmpty)
          StateView.empty(
            Icons.science_outlined,
            'No material matches. Clear a filter or the search.',
            action: FilledButton.tonal(
              onPressed: () => setState(() {
                _q.clear();
                _enclosure = _abrasive = _flexible = null;
                _easy = false;
              }),
              child: const Text('Show all materials'),
            ),
          ),
        for (final m in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Tile(
              onTap: () {
                if (_compare != null && _compare != m) {
                  final a = _compare!;
                  setState(() => _compare = null);
                  _showCompare(context, a, m);
                } else {
                  _showMaterial(context, m, onCompare: () => setState(() => _compare = m));
                }
              },
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(
                            m.use,
                            style: T.small.copyWith(color: C.muted),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              _tag(tempRange(m.nozzle)),
                              _tag('bed ${m.bed.$1}–${m.bed.$2}'),
                              if (m.enclosure) _tag('enclosure', C.warn),
                              if (m.abrasive) _tag('hardened nozzle', C.hot),
                              if (m.flexible) _tag('flexible', C.bed),
                              if (m.soluble) _tag('soluble', C.chamber),
                            ],
                          ),
                        ],
                      ),
                    ),
                    _Difficulty(m.difficulty),
                    IconButton(
                      tooltip: settings.isFavourite('material', m.name) ? 'Unstar ${m.name}' : 'Star ${m.name}',
                      icon: Icon(
                        settings.isFavourite('material', m.name) ? Icons.star_rounded : Icons.star_outline_rounded,
                        color: settings.isFavourite('material', m.name) ? C.accent : C.muted,
                      ),
                      onPressed: () => setState(() => settings.toggleFavourite('material', m.name)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        Text(
          'Typical values. The spool\'s label and your own tests win.',
          textAlign: TextAlign.center,
          style: T.caption.copyWith(color: C.muted),
        ),
      ],
    );
    if (widget.embedded) return body;
    return _findKeys(
      _qFocus,
      _q,
      () => setState(() {}),
      Scaffold(
        appBar: AppBar(
          title: const Text('Materials'),
          actions: [
            TextButton.icon(
              onPressed: () => showDialog(context: context, builder: (_) => const _ChooseDialog()),
              icon: const Icon(Icons.help_outline_rounded, size: 18),
              label: const Text('Help me choose'),
            ),
          ],
        ),
        body: body,
      ),
    );
  }
}

Widget _tag(String t, [Color? c]) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
  decoration: BoxDecoration(color: (c ?? C.muted).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(R.sm)),
  child: Text(t, style: T.caption.copyWith(color: c == null ? C.muted : C.ink(c))),
);

class _Difficulty extends StatelessWidget {
  final int level;
  const _Difficulty(this.level);
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Difficulty $level of 5',
    child: Column(
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 1; i <= 5; i++)
              Container(
                width: 6,
                height: 14,
                margin: const EdgeInsets.only(left: 2),
                decoration: BoxDecoration(
                  color: i <= level
                      ? (level >= 4
                            ? C.danger
                            : level == 3
                            ? C.warn
                            : C.accent)
                      : C.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(const ['', 'easy', 'easy', 'medium', 'hard', 'expert'][level], style: T.caption.copyWith(color: C.muted)),
      ],
    ),
  );
}

void _showMaterial(BuildContext context, Filament m, {VoidCallback? onCompare}) {
  String r((int, int) v, String u) => '${v.$1}–${v.$2} $u';
  final rows = [
    ('Nozzle', '${tempRange(m.nozzle)} (start at ${Units.deg(m.nozzleMid, unit: true)})'),
    ('Bed', '${tempRange(m.bed)} (start at ${Units.deg(m.bedMid, unit: true)})'),
    ('Chamber', m.chamber == 0 ? 'Not needed' : Units.deg(m.chamber, unit: true)),
    ('Part fan', r(m.fan, '%')),
    ('Dry', '${Units.deg(m.dryC, unit: true)} for ${m.dryH} h'),
    ('Density', '${m.density} g/cm³ · ${metresOf(m, 1000).round()} m per kg'),
    ('Max flow (typical)', '~${m.flow.round()} mm³/s'),
    ('Softens at', '~${Units.deg(m.hdt, unit: true)}'),
    ('Build plates', m.surfaces.join(', ')),
  ];
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Row(
              children: [
                Expanded(child: Text(m.name, style: T.heading)),
                _Difficulty(m.difficulty),
              ],
            ),
            const SizedBox(height: 4),
            Text(m.use, style: T.small.copyWith(color: C.muted)),
            const SizedBox(height: 12),
            for (final (k, v) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 140,
                      child: Text(k, style: T.small.copyWith(color: C.muted)),
                    ),
                    Expanded(child: Text(v)),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Hint(m.tips, color: C.accent),
            // Your own notes from Workshop → Filament.
            for (final n in notesAbout(m, settings.jsonList('materialNotes'))) Hint('Your note, ${n['m']}: ${n['t']}'),
            for (final w in materialChecks(m, enclosed: false, hardenedNozzle: false, cfs: false))
              Hint(w.replaceFirst(' on an open printer', ' without an enclosure')),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => _copy(ctx, materialSummary(m), 'Copied ${m.name} settings'),
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: const Text('Copy settings'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    final printer = applySliceOverrides({
                      'nozzle_temperature': '${m.nozzleMid}',
                      'bed_temperature': '${m.bedMid}',
                    });
                    Navigator.pop(ctx);
                    toast(context, 'Nozzle ${m.nozzleMid} °C, bed ${m.bedMid} °C set for your next slice on $printer');
                  },
                  icon: const Icon(Icons.layers_rounded, size: 18),
                  label: const Text('Use in the slice editor'),
                ),
                if (materials.indexOf(m) case final idx when idx >= 0)
                  OutlinedButton.icon(
                    onPressed: () {
                      settings.setText('calc.v.dry_plan', jsonEncode({'mat': idx, 'n': 1}));
                      Navigator.pop(ctx);
                      Navigator.push(context, MaterialPageRoute(builder: (_) => CalcPage(calc: calcById('dry_plan')!)));
                    },
                    icon: const Icon(Icons.local_fire_department_outlined, size: 18),
                    label: const Text('Drying plan'),
                  ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final t = await askText(
                      ctx,
                      'Note for ${m.name}',
                      hint: 'Brand, temperatures, what worked',
                      action: 'Save',
                    );
                    if (t == null || t.trim().isEmpty) return;
                    settings.setJsonList('materialNotes', [
                      ...settings.jsonList('materialNotes'),
                      {'m': m.name, 't': t.trim()},
                    ]);
                    if (ctx.mounted) {
                      Navigator.pop(ctx);
                      toast(context, 'Note saved. It\'s also in Workshop → Filament.');
                    }
                  },
                  icon: const Icon(Icons.sticky_note_2_outlined, size: 18),
                  label: const Text('Add a note'),
                ),
                if (onCompare != null)
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      onCompare();
                    },
                    icon: const Icon(Icons.compare_arrows_rounded, size: 18),
                    label: const Text('Compare with…'),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

void _showCompare(BuildContext context, Filament a, Filament b) => showModalBottomSheet(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (ctx) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        Text('${a.name} vs ${b.name}', style: T.heading),
        const SizedBox(height: 12),
        Table(
          columnWidths: const {0: FlexColumnWidth(1.1), 1: FlexColumnWidth(1), 2: FlexColumnWidth(1)},
          children: [
            TableRow(
              children: [
                const SizedBox(),
                Text(a.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(b.name, style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
            for (final (k, x, y) in compareMaterials(a, b))
              TableRow(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(k, style: T.small.copyWith(color: C.muted)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(x, style: x == y ? null : const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(y, style: x == y ? null : const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
          ],
        ),
      ],
    ),
  ),
);

// -------------------------------------------------------------- troubleshoot

class TroubleshootPage extends StatefulWidget {
  /// Search to start with (e.g. a failure reason from Workshop).
  final String initialQuery;

  /// A search from outside (Help's one search box), re-applied on every
  /// change; this screen's own search field is hidden while it is set.
  final String? query;

  /// Without the Scaffold and app bar, for a tab inside another page.
  final bool embedded;
  const TroubleshootPage({super.key, this.initialQuery = '', this.query, this.embedded = false});
  @override
  State<TroubleshootPage> createState() => _TroubleshootPageState();
}

class _TroubleshootPageState extends State<TroubleshootPage> {
  late final _q = TextEditingController(text: widget.initialQuery);
  final _qFocus = FocusNode();

  @override
  void dispose() {
    _q.dispose();
    _qFocus.dispose();
    super.dispose();
  }

  String get _text => widget.query ?? _q.text;

  @override
  Widget build(BuildContext context) {
    final found = searchProblems(_text);
    bool started(Problem p) => settings.strings('tried.${p.title}').isNotEmpty;
    // Problems you're part-way through come first.
    final list = [...found.where(started), ...found.where((p) => !started(p))];
    final body = ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (widget.query == null) ...[
          _search(_q, 'What do you see? (stringing, warping, gaps…)', () => setState(() {}), _qFocus),
          const SizedBox(height: 12),
        ],
        if (list.isEmpty)
          StateView.empty(
            Icons.healing_outlined,
            'Nothing about "$_text". Try another word for it.',
            action: widget.query != null
                ? null
                : FilledButton.tonal(onPressed: () => setState(_q.clear), child: const Text('Show all problems')),
          ),
        for (final p in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Panel(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
              child: ExpansionTile(
                key: PageStorageKey(p.title),
                shape: const Border(),
                initiallyExpanded: list.length == 1,
                title: Text(
                  '${p.title}${settings.strings('tried.${p.title}').isEmpty ? '' : ' · tried ${settings.strings('tried.${p.title}').length}/${p.fixes.length}'}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(p.looks, style: T.small.copyWith(color: C.muted)),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Likely causes', style: T.small.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  for (final c in p.causes) _bullet(c),
                  const SizedBox(height: 12),
                  Text(
                    'Try, in this order (tick what you tried)',
                    style: T.small.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  for (final (i, f) in p.fixes.indexed)
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: settings.strings('tried.${p.title}').contains('$i'),
                      title: Text('${i + 1}. $f', style: T.small),
                      onChanged: (v) => setState(() {
                        final t = settings.strings('tried.${p.title}');
                        settings.setStrings('tried.${p.title}', v == true ? [...t, '$i'] : ([...t]..remove('$i')));
                      }),
                    ),
                  if (settings.strings('tried.${p.title}').isNotEmpty)
                    TextButton(
                      onPressed: () => setState(() => settings.setStrings('tried.${p.title}', [])),
                      child: const Text('Clear the ticks'),
                    ),
                  if (p.calcs.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final id in p.calcs)
                          if (calcById(id) case final c?)
                            ActionChip(
                              avatar: const Icon(Icons.calculate_outlined, size: 16),
                              label: Text(c.title),
                              onPressed: () =>
                                  Navigator.push(context, MaterialPageRoute(builder: (_) => CalcPage(calc: c))),
                            ),
                      ],
                    ),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => _copy(
                        context,
                        [
                          p.title,
                          'Causes:',
                          ...p.causes.map((c) => '- $c'),
                          'Fixes:',
                          ...p.fixes.indexed.map(
                            (e) =>
                                '${settings.strings('tried.${p.title}').contains('${e.$1}') ? '[x]' : '[ ]'} ${e.$1 + 1}. ${e.$2}',
                          ),
                        ].join('\n'),
                        'Copied the checklist',
                      ),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Copy checklist'),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
    if (widget.embedded) return body;
    return _findKeys(
      _qFocus,
      _q,
      () => setState(() {}),
      Scaffold(
        appBar: AppBar(title: const Text('Fix a print problem')),
        body: body,
      ),
    );
  }
}

Widget _bullet(String text, [String mark = '•']) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 2),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 20,
        child: Text(mark, style: T.small.copyWith(color: C.muted)),
      ),
      Expanded(child: Text(text, style: T.small)),
    ],
  ),
);

// ---------------------------------------------------------- G-code reference

class GcodeRefPage extends StatefulWidget {
  /// Search to start with (e.g. a macro from the inspector).
  final String initialQuery;
  const GcodeRefPage({super.key, this.initialQuery = ''});
  @override
  State<GcodeRefPage> createState() => _GcodeRefPageState();
}

class _GcodeRefPageState extends State<GcodeRefPage> {
  late final _q = TextEditingController(text: widget.initialQuery);
  final _qFocus = FocusNode();
  // Remembered between visits ('' = all).
  String? _fw = settings.text('gcode.fw').isEmpty ? null : settings.text('gcode.fw');
  bool _starredOnly = false;

  @override
  void dispose() {
    _q.dispose();
    _qFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final found = searchGcode(_q.text, fw: _fw);
    bool star(GcodeRef g) => settings.isFavourite('gcode', g.code);
    final list = [...found.where(star), if (!_starredOnly) ...found.where((g) => !star(g))];
    final starred = searchGcode('').where(star).toList();
    return _findKeys(
      _qFocus,
      _q,
      () => setState(() {}),
      Scaffold(
        appBar: AppBar(
          title: const Text('G-code reference'),
          actions: [
            if (starred.isNotEmpty)
              IconButton(
                tooltip: 'Copy my starred commands as a cheat sheet',
                icon: const Icon(Icons.copy_all_rounded),
                onPressed: () => _copy(
                  context,
                  [for (final g in starred) '${g.example.padRight(28)} ; ${g.what}'].join('\n'),
                  'Copied ${starred.length} starred commands',
                ),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _search(_q, 'Search a command or what it does', () => setState(() {}), _qFocus),
            const SizedBox(height: 12),
            SegmentedButton<String?>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: null, label: Text('All')),
                ButtonSegment(value: 'klipper', label: Text('Klipper')),
                ButtonSegment(value: 'marlin', label: Text('Marlin')),
              ],
              selected: {_fw},
              onSelectionChanged: (v) => setState(() {
                _fw = v.first;
                settings.setText('gcode.fw', _fw ?? '');
              }),
            ),
            const SizedBox(height: 8),
            FilterChip(
              avatar: const Icon(Icons.star_rounded, size: 16),
              label: const Text('Starred only'),
              selected: _starredOnly,
              onSelected: (v) => setState(() => _starredOnly = v),
            ),
            const SizedBox(height: 12),
            if (list.isEmpty)
              StateView.empty(
                Icons.code_off_rounded,
                _starredOnly && starred.isEmpty
                    ? 'No starred commands yet. Tap the star on a command to keep it here.'
                    : 'No command matches "${_q.text}".',
                action: FilledButton.tonal(
                  onPressed: () => setState(() {
                    _q.clear();
                    _fw = null;
                    settings.setText('gcode.fw', '');
                    _starredOnly = false;
                  }),
                  child: const Text('Show all commands'),
                ),
              ),
            for (final g in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Tile(
                  onTap: () => _copy(context, g.example, 'Copied ${g.example}'),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(g.code, style: mono.copyWith(fontWeight: FontWeight.w700)),
                            ),
                            IconButton(
                              tooltip: settings.isFavourite('gcode', g.code) ? 'Unstar ${g.code}' : 'Star ${g.code}',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                settings.isFavourite('gcode', g.code) ? Icons.star_rounded : Icons.star_outline_rounded,
                                size: 18,
                                color: settings.isFavourite('gcode', g.code) ? C.accent : C.muted,
                              ),
                              onPressed: () => setState(() => settings.toggleFavourite('gcode', g.code)),
                            ),
                            IconButton(
                              tooltip: 'Open the ${g.fw == 'marlin' ? 'Marlin' : 'Klipper'} documentation',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.open_in_new_rounded, size: 16, color: C.muted),
                              onPressed: () => launchUrl(gcodeDocUrl(g), mode: LaunchMode.externalApplication),
                            ),
                          ],
                        ),
                        if (g.fw != 'both' || g.acts)
                          Wrap(
                            spacing: 6,
                            children: [
                              if (g.fw != 'both') _tag(g.fw == 'klipper' ? 'Klipper' : 'Marlin'),
                              if (g.acts) _tag('moves / heats', C.warn),
                            ],
                          ),
                        const SizedBox(height: 4),
                        Text(g.what, style: T.small),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: Text(g.example, style: mono.copyWith(color: C.muted, fontSize: 12)),
                            ),
                            Icon(Icons.copy_rounded, size: 14, color: C.muted),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            Text(
              'Tap a command to copy its example. Printer Hub never sends these from here.',
              textAlign: TextAlign.center,
              style: T.caption.copyWith(color: C.muted),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ G-code inspector

GcodeStats _analyze((Uint8List, List<double>?) a) => analyzeGcodeBytes(a.$1, bed: a.$2);
String _decodeText(Uint8List b) => utf8.decode(b, allowMalformed: true);

/// Runs [f] on [a]: right here for a small file, else on another core.
FutureOr<V> _offUi<A, V>(V Function(A) f, A a, int size) => size > 256 * 1024 ? compute(f, a) : f(a);

const _gcodeExt = ['gcode', 'gco', 'g', 'bgcode', 'txt', '3mf'];

class GcodeInspectorPage extends StatefulWidget {
  final MoonrakerClient? client;

  /// Inspect these bytes straight away (tests, or "Inspect" from elsewhere).
  final (String, Uint8List)? file;
  const GcodeInspectorPage({super.key, this.client, this.file});
  @override
  State<GcodeInspectorPage> createState() => _GcodeInspectorPageState();
}

class _GcodeInspectorPageState extends State<GcodeInspectorPage> {
  String? _name, _error;
  GcodeStats? _stats;
  GcodeModel? _model;
  String _text = '';
  Uint8List? _thumb;
  List<(String, String, double?)>? _spools;
  bool _busy = false;
  String _find = '';
  final _findFocus = FocusNode(debugLabel: 'find in file');
  bool _dragging = false;

  /// A G-code file dropped on the window (Mac and desktop).
  Future<void> _onDrop(DropDoneDetails d) async {
    setState(() => _dragging = false);
    if (d.files.isEmpty) return;
    final f = d.files.first;
    if (!_gcodeExt.contains(f.name.split('.').last.toLowerCase())) {
      toast(context, '${f.name} isn\'t a G-code file', error: true);
      return;
    }
    await _load(f.name, await f.readAsBytes());
  }

  final _findKey = GlobalKey();

  /// ⌘/Ctrl+F: scroll to "Find in the file" and type there.
  void _focusFind() {
    final c = _findKey.currentContext;
    if (c == null) return;
    Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 200));
    _findFocus.requestFocus();
  }

  @override
  void dispose() {
    _findFocus.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.file case final f?) _load(f.$1, f.$2);
  }

  List<double>? get _bed => widget.client?.status.buildVolume;

  int _loads = 0; // the newest load wins; older ones are dropped when they finish

  Future<void> _load(String name, Uint8List bytes) async {
    final my = ++_loads;
    _failed = null;
    if (name.toLowerCase().endsWith('.bgcode')) {
      setState(() {
        _busy = false;
        _error = 'Binary G-code (.bgcode) can\'t be read here. Export plain .gcode from the slicer.';
      });
      return;
    }
    // A sliced 3MF (.gcode.3mf): read the G-code of one of its plates.
    if (name.toLowerCase().endsWith('.3mf')) {
      Map<int, Uint8List> plates;
      try {
        plates = platesIn3mf(bytes);
      } catch (e) {
        plates = {};
      }
      if (!mounted) return;
      if (plates.isEmpty) {
        setState(() {
          _busy = false;
          _error =
              'This 3MF has no sliced G-code in it. Slice it first and export the plate sliced file '
              '(.gcode.3mf), or open the .gcode.';
        });
        return;
      }
      final keys = plates.keys.toList()..sort();
      // A file handed in at open time arrives during initState: wait for the
      // first frame before asking.
      if (keys.length > 1) await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final plate = keys.length == 1
          ? keys.single
          : await showDialog<int>(
              context: context,
              builder: (ctx) => SimpleDialog(
                title: Text('${keys.length} plates in $name'),
                children: [
                  for (final k in keys)
                    SimpleDialogOption(onPressed: () => Navigator.pop(ctx, k), child: Text('Plate $k')),
                ],
              ),
            );
      if (plate == null || !mounted) return;
      return _load('${name.substring(0, name.length - 4)} · plate $plate', plates[plate]!);
    }
    setState(() {
      _busy = true;
      _error = null;
      _name = name;
    });
    try {
      final n = bytes.length;
      // All three at the same time.
      final stats = _offUi(_analyze, (bytes, _bed), n), model = _offUi(parseGcodeBytes, bytes, n);
      final String text;
      final GcodeStats s;
      final GcodeModel m;
      if (stats is Future<GcodeStats> && model is Future<GcodeModel>) {
        (s, m, text) = await (stats, model, compute(_decodeText, bytes)).wait;
      } else {
        (s, m, text) = (stats as GcodeStats, model as GcodeModel, _decodeText(bytes));
      }
      if (!mounted || my != _loads) return;
      setState(() {
        _stats = s;
        _model = m;
        _text = text;
        _find = '';
        _thumb = parseThumbnail(text.length > 200000 ? text.substring(0, 200000) : text);
      });
      _loadSpools();
    } catch (e) {
      if (mounted && my == _loads) setState(() => _error = 'Couldn\'t read $name: ${cleanError('$e')}');
    } finally {
      if (mounted && my == _loads) setState(() => _busy = false);
    }
  }

  /// The file's warnings checked against the connected printer: macros it
  /// lacks are added, and the arc warning is dropped when it knows G2.
  List<String> _warnings(GcodeStats s) {
    final c = widget.client;
    final knows = c != null && c.commands.isNotEmpty;
    // Macros the file calls that this printer doesn't have: Klipper only
    // answers "Unknown command" and carries on, so that step never happens.
    // (EXCLUDE_OBJECT_* has its own hint below.)
    final missing = knows
        ? [
            for (final m in s.macros.keys)
              if (!c.has(m) && !m.startsWith('EXCLUDE_OBJECT')) m,
          ]
        : const <String>[];
    return [
      if (missing.isNotEmpty)
        'Calls ${missing.take(4).join(', ')}${missing.length > 4 ? '…' : ''}, which this printer doesn\'t have: '
            'Klipper skips unknown commands, so ${missing.length == 1 ? 'that step' : 'those steps'} won\'t happen.',
      for (final w in s.warnings)
        if (!(knows && c.has('G2') && w.contains('[gcode_arcs]'))) w,
    ];
  }

  Future<void> _pickLocal() async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: _gcodeExt);
    if (picked.isEmpty) return;
    final f = picked.first;
    await _load(f.name, await f.readAsBytes());
  }

  /// Spoolman spools on the printer's bridge, when it has Spoolman.
  Future<void> _loadSpools() async {
    // Without Spoolman, the spools kept on this device (Workshop → Filament).
    List<(String, String, double?)> local() => [
      for (final j in settings.jsonList('localSpools'))
        ('${j['name']}', '${j['material']}', (j['grams'] as num?)?.toDouble()),
    ];
    final c = widget.client;
    try {
      if (c == null || !await c.hasSpoolman()) {
        if (mounted && local().isNotEmpty) setState(() => _spools = local());
        return;
      }
      final l = await c.spools();
      if (mounted) setState(() => _spools = [for (final x in l) (x.name, x.material, x.remaining)]);
    } catch (_) {
      if (mounted && local().isNotEmpty) setState(() => _spools = local());
    }
  }

  void _openLayers(int? layer) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(_name!)),
        body: LayerView(_model!, _bed?[0] ?? _model!.maxX + 10, _bed?[1] ?? _model!.maxY + 10, initialLayer: layer),
      ),
    ),
  );

  /// Saves a copy of the file with a pause or temperature change before a layer.
  Future<void> _insertAtLayer() async {
    final s = _stats!;
    final r = await showDialog<(int, String)>(
      context: context,
      builder: (_) => _InsertDialog(layers: s.layers, z: s.layerZ),
    );
    if (r == null || !mounted) return;
    final out = insertBeforeLayer(_text, r.$1, r.$2);
    if (out == null) {
      toast(context, 'That layer isn\'t in the file', error: true);
      return;
    }
    try {
      final stem = (_name ?? 'print').replaceFirst(RegExp(r'\.gcode$', caseSensitive: false), '');
      final saved = await FilePicker.saveFile(
        fileName: '$stem-layer${r.$1}.gcode',
        bytes: Uint8List.fromList(utf8.encode(out)),
      );
      if (saved != null && mounted) {
        toast(context, 'Saved a copy with it before layer ${r.$1}. Upload that copy to print it.');
      }
    } catch (e) {
      if (mounted) toast(context, 'Could not save: ${cleanError('$e')}', error: true);
    }
  }

  void _saveIfLoaded() {
    if (_stats != null && !_busy) _saveReport();
  }

  Future<void> _saveReport() async {
    try {
      final saved = await FilePicker.saveFile(
        fileName: '${(_name ?? 'gcode').split('.').first}-report.txt',
        bytes: Uint8List.fromList(utf8.encode(statsText(_name!, _stats!))),
      );
      if (saved != null && mounted) toast(context, 'Report saved');
    } catch (e) {
      if (mounted) toast(context, 'Could not save: ${cleanError('$e')}', error: true);
    }
  }

  /// Opens a second file and shows both side by side.
  Future<void> _compare() async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: _gcodeExt);
    if (picked.isEmpty || !mounted) return;
    final f = picked.first;
    final bytes = await f.readAsBytes();
    final b = await _offUi(_analyze, (bytes, _bed), bytes.length);
    if (!mounted) return;
    final rows = compareStats(_stats!, b);
    await showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            Text('Compare', style: T.heading),
            Text('A: $_name\nB: ${f.name}', style: T.small.copyWith(color: C.muted)),
            const SizedBox(height: 12),
            Table(
              columnWidths: const {
                0: FlexColumnWidth(1.4),
                1: FlexColumnWidth(1),
                2: FlexColumnWidth(1),
                3: FlexColumnWidth(1),
              },
              children: [
                TableRow(
                  children: [
                    const SizedBox(),
                    for (final h in ['A', 'B', 'B − A']) Text(h, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
                for (final (k, a, bb, d) in rows)
                  TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(k, style: T.small.copyWith(color: C.muted)),
                      ),
                      Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(a)),
                      Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(bb)),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(d, style: TextStyle(fontWeight: d == 'same' || d.isEmpty ? null : FontWeight.w700)),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickPrinter() async {
    final c = widget.client!;
    try {
      final files = await c.listFiles();
      if (!mounted) return;
      if (files.isEmpty) {
        toast(context, 'No G-code files on the printer');
        return;
      }
      files.sort((a, b) => b.modified.compareTo(a.modified));
      var q = '';
      final f = await showModalBottomSheet<GcodeFile>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) => SafeArea(
            child: SizedBox(
              height: MediaQuery.sizeOf(ctx).height * 0.7,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      autofocus: true,
                      onChanged: (v) => set(() => q = v.trim().toLowerCase()),
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search_rounded),
                        hintText: 'Filter files',
                        isDense: true,
                      ),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final f in files.where((f) => q.isEmpty || f.name.toLowerCase().contains(q)).take(200))
                          ListTile(
                            title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${fmtBytes(f.size)} · ${fmtAgo(f.modified)}'),
                            onTap: () => Navigator.pop(ctx, f),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      if (f == null || !mounted) return;
      await _download(f);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = cleanError('$e');
        });
      }
    }
  }

  /// The printer file whose download failed, so Retry can fetch it again.
  GcodeFile? _failed;

  Future<void> _download(GcodeFile f) async {
    setState(() {
      _busy = true;
      _failed = null;
    });
    try {
      await _load(f.name, await widget.client!.download(f.path));
    } catch (e) {
      _failed = f;
      if (mounted) {
        setState(() {
          _busy = false;
          _error = cleanError('$e');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _stats;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _focusFind,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): _focusFind,
        const SingleActivator(LogicalKeyboardKey.keyO, meta: true): _pickLocal,
        const SingleActivator(LogicalKeyboardKey.keyO, control: true): _pickLocal,
        const SingleActivator(LogicalKeyboardKey.keyS, meta: true): _saveIfLoaded,
        const SingleActivator(LogicalKeyboardKey.keyS, control: true): _saveIfLoaded,
      },
      child: Focus(
        autofocus: true,
        child: DropTarget(
          onDragEntered: (_) => setState(() => _dragging = true),
          onDragExited: (_) => setState(() => _dragging = false),
          onDragDone: _onDrop,
          child: Scaffold(
            appBar: AppBar(
              title: Text(_name ?? 'Inspect G-code', maxLines: 1, overflow: TextOverflow.ellipsis),
              // Two everyday actions in the bar; the rest in ⋯ (studio: no crowded bars).
              actions: [
                if (_model != null && !_model!.isEmpty)
                  IconButton(
                    tooltip: 'Show the layers',
                    icon: const Icon(Icons.layers_rounded),
                    onPressed: () => _openLayers(null),
                  ),
                if (s != null) ...[
                  IconButton(
                    tooltip: 'Compare with another file',
                    icon: const Icon(Icons.compare_rounded),
                    onPressed: _compare,
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    onSelected: (v) async {
                      switch (v) {
                        case 'copy':
                          _copy(context, statsText(_name!, s), 'Report copied');
                        case 'save':
                          await _saveReport();
                        case 'csv':
                          try {
                            final saved = await FilePicker.saveFile(
                              fileName: '${(_name ?? 'gcode').split('.').first}-layers.csv',
                              bytes: Uint8List.fromList(utf8.encode(layersCsv(s))),
                            );
                            if (saved != null && context.mounted) toast(context, 'Layers saved');
                          } catch (e) {
                            if (context.mounted) toast(context, 'Could not save: ${cleanError('$e')}', error: true);
                          }
                        case 'insert':
                          await _insertAtLayer();
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'copy', child: Text('Copy the report')),
                      PopupMenuItem(value: 'save', child: Text('Save the report (⌘S)')),
                      PopupMenuItem(value: 'csv', child: Text('Save the layers as CSV (for a spreadsheet)')),
                      PopupMenuItem(value: 'insert', child: Text('Add a pause or temperature change at a layer…')),
                    ],
                  ),
                ],
              ],
            ),
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_dragging) Hint('Drop the file to inspect it.', color: C.accent),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: _busy ? null : _pickLocal,
                        icon: const Icon(Icons.folder_open_rounded, size: 18),
                        label: const Text('Open a file (⌘O)'),
                      ),
                      if (widget.client != null)
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _pickPrinter,
                          icon: const Icon(Icons.print_rounded, size: 18),
                          label: const Text('From the printer'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (_busy)
                    const Center(
                      child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
                    ),
                  if (_error != null)
                    StateView.error(_error!, onRetry: _failed == null || _busy ? null : () => _download(_failed!)),
                  if (!_busy && s == null && _error == null)
                    const StateView.empty(
                      Icons.manage_search_rounded,
                      'Open a .gcode file (or drop one here) to see its time, filament, temperatures and anything odd, before you print it.',
                    ),
                  if (!_busy && s != null) ...[
                    if (_thumb case final png?)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(R.md),
                            child: Image.memory(
                              png,
                              height: 140,
                              fit: BoxFit.contain,
                              semanticLabel: 'Preview of $_name',
                            ),
                          ),
                        ),
                      ),
                    if (widget.client case final c?)
                      if (printerMismatch(s.printerModel, snapmaker: c.isSnapmaker) case final w?)
                        Hint(w, color: C.danger),
                    for (final w in _warnings(s))
                      if (warningSearchFor(w) case final q when q.isNotEmpty)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Hint(w),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                icon: const Icon(Icons.healing_outlined, size: 16),
                                label: const Text('How to fix it'),
                                onPressed: () =>
                                    HelpPage.open(context, tab: HelpTab.problems, query: q, client: widget.client),
                              ),
                            ),
                          ],
                        )
                      else
                        Hint(w),
                    // The file can skip objects, but only if the printer has [exclude_object].
                    if (widget.client case final c?
                        when s.objects.isNotEmpty && c.commands.isNotEmpty && !c.has('EXCLUDE_OBJECT'))
                      Hint(
                        'This file has ${s.objects.length} objects you could skip mid-print, but this printer has no '
                        'EXCLUDE_OBJECT: add [exclude_object] to printer.cfg to use it.',
                      ),
                    if (_spools case final sp? when sp.isNotEmpty)
                      Panel(
                        title: 'Your spools',
                        icon: Icons.inventory_2_outlined,
                        child: Builder(
                          builder: (context) {
                            final rows = spoolCheck(s, sp);
                            if (rows.isEmpty) {
                              return Text(
                                'No spool of ${s.filamentType ?? 'this material'} in your inventory.',
                                style: T.small.copyWith(color: C.muted),
                              );
                            }
                            return Column(
                              children: [
                                for (final (name, g, ok) in rows)
                                  Row(
                                    children: [
                                      Icon(
                                        ok ? Icons.check_circle_rounded : Icons.cancel_rounded,
                                        size: 16,
                                        color: C.ink(ok ? C.accent : C.danger),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(child: Text(name, overflow: TextOverflow.ellipsis)),
                                      Text('${g.round()} g left', style: T.small.copyWith(color: C.muted)),
                                    ],
                                  ),
                                const SizedBox(height: 4),
                                Text(
                                  'Needs ${s.grams().round()} g plus 10%.',
                                  style: T.caption.copyWith(color: C.muted),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    if (_spools?.isNotEmpty ?? false) const SizedBox(height: 12),
                    if (_warnings(s).isEmpty) Hint('Nothing unusual found.', color: C.accent),
                    StatGrid(
                      columns: 2,
                      children: [
                        StatTile(
                          label: 'Done if started now',
                          value: s.accelSeconds <= 0
                              ? '—'
                              : fmtTime(
                                  DateTime.now().add(
                                    Duration(
                                      seconds: (s.accelSeconds * (widget.client?.status.etaFactor ?? 1)).round(),
                                    ),
                                  ),
                                ),
                        ),
                        StatTile(label: 'About', value: fmtLong(s.accelSeconds)),
                        StatTile(
                          label: 'Cost',
                          value:
                              '${settings.text('currency', r'$')}${fileCost(s, pricePerKg: settings.pricePerKg(s.filamentType), watts: settings.number('printerWatts', 350), kwhPrice: settings.number('kwhPrice', 0.30)).toStringAsFixed(2)}',
                        ),
                        StatTile(label: 'Takes at least', value: fmtLong(s.minSeconds)),
                        StatTile(label: 'Filament', value: '${s.grams().toStringAsFixed(1)} g'),
                        StatTile(label: 'Layers', value: '${s.layers}'),
                        StatTile(
                          label: 'Nozzle',
                          value: s.nozzleTemps.isEmpty ? '—' : '${s.nozzleTemps.reduce((a, b) => a > b ? a : b)} °C',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (s.layerSeconds.length >= 2) ...[
                      Panel(
                        title: 'Time per layer',
                        icon: Icons.timer_outlined,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Builder(
                              builder: (context) {
                                final (v, l) = groupLayers(s.layerSeconds);
                                return BarChart(
                                  values: v,
                                  labels: l,
                                  format: (x) => x >= 60 ? '${(x / 60).round()}m' : '${x.round()}s',
                                );
                              },
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Estimated seconds for each group of layers, bottom to top.',
                              style: T.caption.copyWith(color: C.muted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Panel(
                        title: 'Top printing speed per layer',
                        icon: Icons.speed_rounded,
                        child: Builder(
                          builder: (context) {
                            final (v, l) = groupLayers(s.layerTopSpeed, max: true);
                            return BarChart(values: v, labels: l, color: C.bed, format: (x) => '${x.round()}');
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (s.events.isNotEmpty) ...[
                      Panel(
                        title: 'Changes during the print',
                        icon: Icons.change_circle_outlined,
                        child: Column(
                          children: [
                            for (final (i, what) in s.events.take(60))
                              InkWell(
                                onTap: _model == null || _model!.isEmpty
                                    ? null
                                    : () => _openLayers(layerAtZ(_model!, s.layerZ[i])),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 2),
                                  child: Row(
                                    children: [
                                      SizedBox(
                                        width: 120,
                                        child: Text(
                                          'Layer ${i + 1} · ${s.layerZ[i].toStringAsFixed(2)}',
                                          style: T.small.copyWith(color: C.muted),
                                        ),
                                      ),
                                      Expanded(child: Text(what, style: T.small)),
                                      if (_model != null && !_model!.isEmpty)
                                        Icon(Icons.chevron_right_rounded, size: 16, color: C.muted),
                                    ],
                                  ),
                                ),
                              ),
                            if (s.events.length > 60)
                              Text('…and ${s.events.length - 60} more', style: T.caption.copyWith(color: C.muted)),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Panel(
                      key: _findKey,
                      title: 'Find in the file',
                      icon: Icons.search_rounded,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            focusNode: _findFocus,
                            onChanged: (v) => setState(() => _find = v),
                            decoration: const InputDecoration(
                              hintText: 'M600, SET_PRESSURE_ADVANCE, ;TYPE:Support…',
                              isDense: true,
                            ),
                          ),
                          if (_find.trim().length == 1)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text('Type at least two characters.', style: T.caption.copyWith(color: C.muted)),
                            ),
                          if (_find.trim().length >= 2) ...[
                            const SizedBox(height: 8),
                            Builder(
                              builder: (context) {
                                final hits = findLines(_text, _find);
                                if (hits.isEmpty) {
                                  return Text('Not in this file.', style: T.small.copyWith(color: C.muted));
                                }
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      '${hits.length >= 200 ? '200+' : hits.length} lines',
                                      style: T.caption.copyWith(color: C.muted),
                                    ),
                                    for (final (n, l) in hits.take(50))
                                      Text(
                                        '$n: $l',
                                        style: mono.copyWith(fontSize: 12),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                  ],
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (_model case final m? when m.layers.length >= 2) ...[
                      Panel(
                        title: 'Lines per layer',
                        icon: Icons.bar_chart_rounded,
                        child: Builder(
                          builder: (context) {
                            final (values, labels) = layerProfile(m);
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                BarChart(
                                  values: values,
                                  labels: labels,
                                  format: (v) => v >= 1000 ? '${(v / 1000).toStringAsFixed(1)}m' : '${v.round()}',
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Metres of lines from the bottom (left) to the top (right). Tall bars are slow layers.',
                                  style: T.caption.copyWith(color: C.muted),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    for (final (title, rows) in statsRows(s))
                      if (rows.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Panel(
                            title: title,
                            child: Column(
                              children: [
                                for (final (k, v) in rows)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 3),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          // Commands in the reference open it, already searched.
                                          child:
                                              (title == 'Macros and commands' || title == 'G and M codes') &&
                                                  searchGcode(k).any((g) => g.code.toUpperCase() == k.toUpperCase())
                                              ? InkWell(
                                                  onTap: () => Navigator.push(
                                                    context,
                                                    MaterialPageRoute(builder: (_) => GcodeRefPage(initialQuery: k)),
                                                  ),
                                                  child: Text(
                                                    k,
                                                    style: T.small.copyWith(
                                                      color: C.accent,
                                                      decoration: TextDecoration.underline,
                                                    ),
                                                  ),
                                                )
                                              : Text(k, style: T.small.copyWith(color: C.muted)),
                                        ),
                                        const SizedBox(width: 12),
                                        Flexible(child: SelectableText(v, textAlign: TextAlign.end)),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                    Text(
                      '"Takes at least" adds up every move at full speed; real prints take longer.',
                      textAlign: TextAlign.center,
                      style: T.caption.copyWith(color: C.muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Line length per layer for a bar chart, in at most [bars] groups of
/// layers: (mm per group, label = the group's first layer number).
(List<double>, List<String>) layerProfile(GcodeModel m, {int bars = 24}) {
  final n = m.layers.length;
  if (n == 0) return (const [], const []);
  final per = (n / bars).ceil();
  final values = <double>[], labels = <String>[];
  for (var i = 0; i < n; i += per) {
    var sum = 0.0;
    for (var k = i; k < i + per && k < n; k++) {
      sum += layerLength(m, k);
    }
    values.add(sum);
    labels.add('${i + 1}');
  }
  return (values, labels);
}

/// Per-layer [values] in at most [bars] groups: summed (or the largest with
/// [max]), labelled with each group's first layer number.
(List<double>, List<String>) groupLayers(List<double> values, {int bars = 24, bool max = false}) {
  final n = values.length;
  if (n == 0) return (const [], const []);
  final per = (n / bars).ceil();
  final out = <double>[], labels = <String>[];
  for (var i = 0; i < n; i += per) {
    final chunk = values.sublist(i, (i + per).clamp(0, n));
    out.add(max ? chunk.reduce((a, b) => a > b ? a : b) : chunk.fold(0.0, (a, b) => a + b));
    labels.add('${i + 1}');
  }
  return (out, labels);
}

/// Documentation page for a command: Marlin's per-command page, or the
/// section of Klipper's G-code reference.
Uri gcodeDocUrl(GcodeRef g) {
  final c = g.code.toUpperCase();
  if (g.fw == 'marlin' || (g.fw == 'both' && RegExp(r'^[GM]\d').hasMatch(c) && !_klipperBasics.contains(c))) {
    final m = RegExp(r'^([GM])(\d+)').firstMatch(c);
    if (m != null) return Uri.parse('https://marlinfw.org/docs/gcode/${m[1]}${m[2]!.padLeft(3, '0')}.html');
  }
  return Uri.parse('https://www.klipper3d.org/G-Codes.html#${c.toLowerCase()}');
}

// Plain G/M codes Klipper documents itself.
const _klipperBasics = {
  'G0',
  'G1',
  'G4',
  'G28',
  'G90',
  'G91',
  'G92',
  'M82',
  'M83',
  'M104',
  'M109',
  'M140',
  'M190',
  'M106',
  'M107',
  'M112',
  'M114',
  'M115',
  'M117',
  'M118',
  'M204',
  'M220',
  'M221',
  'M400',
};

/// A material the user added, from its saved JSON.
Filament myFilament(Map<String, dynamic> j) {
  // Pasted data may hold numbers as text: read either, fall back otherwise.
  double? n(String k) => j[k] is num ? (j[k] as num).toDouble() : double.tryParse('${j[k] ?? ''}');
  int i(String k, int d) => n(k)?.round() ?? d;
  return Filament(
    '${j['name'] ?? 'My material'}',
    'Mine',
    density: n('density') ?? 1.24,
    nozzle: (i('n1', 200), i('n2', 220)),
    bed: (i('b1', 55), i('b2', 65)),
    dryC: i('dryC', 50),
    dryH: i('dryH', 4),
    fan: (i('f1', 50), i('f2', 100)),
    flow: 15,
    hdt: 55,
    difficulty: 2,
    use: 'Your own material.',
    tips: '${j['notes'] ?? ''}'.isEmpty ? 'Add notes when you edit it.' : '${j['notes']}',
  );
}

/// Adds or edits (at [index]) one of the user's materials.
Future<void> editMyMaterial(BuildContext context, {int? index}) async {
  final all = settings.jsonList('materials.mine');
  final j = index == null ? <String, dynamic>{} : all[index];
  final r = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _MyMaterialDialog(j));
  if (r == null) return;
  if (index == null) {
    all.add(r);
  } else {
    all[index] = r;
  }
  settings.setJsonList('materials.mine', all);
}

class _MyMaterialDialog extends StatefulWidget {
  final Map<String, dynamic> start;
  const _MyMaterialDialog(this.start);
  @override
  State<_MyMaterialDialog> createState() => _MyMaterialDialogState();
}

class _MyMaterialDialogState extends State<_MyMaterialDialog> {
  late final _c = {
    for (final (k, d) in [
      ('name', ''),
      ('n1', '200'),
      ('n2', '220'),
      ('b1', '55'),
      ('b2', '65'),
      ('density', '1.24'),
      ('dryC', '50'),
      ('dryH', '4'),
      ('notes', ''),
    ])
      k: TextEditingController(text: '${widget.start[k] ?? d}'),
  };
  String? _err;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _f(String k, String label, {String unit = '', bool text = false}) => Expanded(
    child: TextField(
      controller: _c[k],
      keyboardType: text ? TextInputType.text : const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, suffixText: unit, isDense: true),
    ),
  );

  void _save() {
    double? n(String k) => double.tryParse(_c[k]!.text.trim().replaceAll(',', '.'));
    final name = _c['name']!.text.trim();
    final vals = {
      for (final k in ['n1', 'n2', 'b1', 'b2', 'density', 'dryC', 'dryH']) k: n(k),
    };
    final err = name.isEmpty
        ? 'Give it a name'
        : vals.values.any((v) => v == null)
        ? 'Every number must be filled in'
        : vals['n1']! > vals['n2']! || vals['b1']! > vals['b2']!
        ? 'Each range must go from low to high'
        : vals['n2']! > 350 || vals['b2']! > 130
        ? 'Higher than these printers reach'
        : vals['density']! < 0.5 || vals['density']! > 5
        ? 'Density should be 0.5–5 g/cm³'
        : null;
    if (err != null) {
      setState(() => _err = err);
      return;
    }
    Navigator.pop(context, {'name': name, ...vals, 'notes': _c['notes']!.text.trim()});
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.start.isEmpty ? 'Add a material' : 'Edit material'),
    content: SizedBox(
      width: 380,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [_f('name', 'Name (brand and type)', text: true)]),
            Row(
              children: [
                _f('n1', 'Nozzle from', unit: '°C'),
                const SizedBox(width: 8),
                _f('n2', 'to', unit: '°C'),
              ],
            ),
            Row(
              children: [
                _f('b1', 'Bed from', unit: '°C'),
                const SizedBox(width: 8),
                _f('b2', 'to', unit: '°C'),
              ],
            ),
            Row(children: [_f('density', 'Density', unit: 'g/cm³')]),
            Row(
              children: [
                _f('dryC', 'Dry at', unit: '°C'),
                const SizedBox(width: 8),
                _f('dryH', 'for', unit: 'h'),
              ],
            ),
            Row(children: [_f('notes', 'Notes', text: true)]),
            if (_err != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Hint(_err!, color: C.danger),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}

/// Adds materials from pasted text (what "Copy your materials" makes);
/// returns how many were added. Entries without a name are skipped.
int importMyMaterials(String text) {
  try {
    final d = jsonDecode(text.trim());
    final list = d is Map ? d['printerHubMaterials'] : d;
    if (list is! List) return 0;
    final add = [
      for (final m in list)
        if (m is Map && '${m['name'] ?? ''}'.trim().isNotEmpty) m.cast<String, dynamic>(),
    ];
    settings.setJsonList('materials.mine', [...settings.jsonList('materials.mine'), ...add]);
    return add.length;
  } catch (_) {
    return 0;
  }
}

/// "190–230 °C", or in °F when that's the app's setting.
String tempRange((int, int) r) => '${Units.deg(r.$1)}–${Units.deg(r.$2, unit: true)}'
    .replaceAll('°–', '–')
    .replaceFirstMapped(RegExp(r'°([CF])$'), (m) => ' °${m[1]}');

/// Asks for a layer and what to put before it: (layer, G-code line).
class _InsertDialog extends StatefulWidget {
  final int layers;
  final List<double> z;
  const _InsertDialog({required this.layers, required this.z});
  @override
  State<_InsertDialog> createState() => _InsertDialogState();
}

class _InsertDialogState extends State<_InsertDialog> {
  final _layer = TextEditingController(text: '2'), _temp = TextEditingController(text: '210');
  String _what = 'PAUSE';

  @override
  void dispose() {
    _layer.dispose();
    _temp.dispose();
    super.dispose();
  }

  int? get _n {
    final n = int.tryParse(_layer.text.trim());
    return n == null || n < 1 || n > widget.layers ? null : n;
  }

  int? get _t {
    final t = int.tryParse(_temp.text.trim());
    return t == null || t < 150 || t > 350 ? null : t;
  }

  @override
  Widget build(BuildContext context) {
    final ok = _n != null && (_what != 'M104' || _t != null);
    return AlertDialog(
      title: const Text('Add at a layer'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'PAUSE', label: Text('Pause')),
                ButtonSegment(value: 'M600', label: Text('Filament change')),
                ButtonSegment(value: 'M104', label: Text('Temperature')),
              ],
              selected: {_what},
              onSelectionChanged: (v) => setState(() => _what = v.first),
            ),
            TextField(
              controller: _layer,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Before layer (1–${widget.layers})',
                helperText: _n == null ? null : 'Starts at Z ${widget.z[_n! - 1].toStringAsFixed(2)} mm',
                errorText: _n == null ? 'A layer from 1 to ${widget.layers}' : null,
              ),
            ),
            if (_what == 'M104')
              TextField(
                controller: _temp,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'New nozzle temperature',
                  suffixText: '°C',
                  errorText: _t == null ? '150–350 °C' : null,
                ),
              ),
            const SizedBox(height: 8),
            Text(
              _what == 'M600'
                  ? 'M600 needs a filament-change macro in Klipper.'
                  : 'Saves a copy on this device; nothing is sent to the printer.',
              style: T.caption.copyWith(color: C.muted),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: !ok
              ? null
              : () => Navigator.pop(context, (
                  _n!,
                  _what == 'M104' ? 'M104 S$_t ; set by Printer Hub' : '$_what ; added by Printer Hub',
                )),
          child: const Text('Save a copy'),
        ),
      ],
    );
  }
}

/// "Help me choose": a few questions, then the materials that fit.
class _ChooseDialog extends StatefulWidget {
  const _ChooseDialog();
  @override
  State<_ChooseDialog> createState() => _ChooseDialogState();
}

class _ChooseDialogState extends State<_ChooseDialog> {
  double _heat = 40;
  bool _outdoor = false, _flexible = false, _enclosed = true, _easy = false;

  @override
  Widget build(BuildContext context) {
    final hits = chooseMaterials(
      heat: _heat,
      outdoor: _outdoor,
      flexible: _flexible,
      enclosed: _enclosed,
      maxDifficulty: _easy ? 2 : 5,
    );
    return AlertDialog(
      title: const Text('Help me choose'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Must stay firm at ${Units.deg(_heat, unit: true)}', style: T.small),
              Slider(
                value: _heat,
                min: 20,
                max: 140,
                divisions: 24,
                label: Units.deg(_heat, unit: true),
                onChanged: (v) => setState(() => _heat = v),
              ),
              Text('A car in summer can reach 70 °C; a dishwasher 65 °C.', style: T.caption.copyWith(color: C.muted)),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Used outdoors (sun and rain)'),
                value: _outdoor,
                onChanged: (v) => setState(() => _outdoor = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Flexible'),
                value: _flexible,
                onChanged: (v) => setState(() => _flexible = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('I have an enclosed printer'),
                value: _enclosed,
                onChanged: (v) => setState(() => _enclosed = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Easy to print only'),
                value: _easy,
                onChanged: (v) => setState(() => _easy = v),
              ),
              const Divider(),
              if (hits.isEmpty)
                Text(
                  'Nothing fits all of that. Try a lower temperature or allow harder materials.',
                  style: T.small.copyWith(color: C.muted),
                )
              else
                for (final m in hits.take(10))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(m.name),
                    subtitle: Text('softens ~${Units.deg(m.hdt, unit: true)} · ${tempRange(m.nozzle)}'),
                    trailing: _Difficulty(m.difficulty),
                    onTap: () => _showMaterial(context, m),
                  ),
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
    );
  }
}
