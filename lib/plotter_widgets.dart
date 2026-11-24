// Widgets the plotter editor shares: forms built from the plot service's
// catalog, the Make browser, a searchable picker, the pen library, job
// history, keyboard-shortcut help and plot stats. None of them talks to the
// plotter itself; uploads and motion stay in plotter_page.dart.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'plotter_data.dart';
import 'plotter_more.dart';
import 'plotter_page.dart';
import 'plotter_tools.dart';
import 'ui.dart';

// --- Shared state ------------------------------------------------------------------

/// The pens on this device (the library); boxes name their pen.
final penBook = ValueNotifier<List<UserPen>>([]);

Future<void> loadPens() async => penBook.value = await PlotStore.pens();

/// The preview colour of a pen by name.
Color penColor(String name) {
  for (final p in penBook.value) {
    if (p.name == name) return Color(p.argb);
  }
  return plotColours[name] ?? const Color(0xFF808080);
}

/// Tip width (mm) of a pen by name, for the preview stroke.
double penTip(String name) {
  for (final p in penBook.value) {
    if (p.name == name) return p.tip;
  }
  return 0.45;
}

Map<String, int> penArgb() => {
  for (final e in plotColours.entries) e.key: e.value.toARGB32(),
  for (final p in penBook.value) p.name: p.argb,
};

/// The plot service's catalog, once loaded (empty when the service is older).
final plotCatalog = ValueNotifier<PlotCatalog?>(null);
final plotCatalogError = ValueNotifier<String?>(null);
bool _catalogLoading = false;

Future<void> loadCatalog(Future<PlotCatalog> Function() fetch, {bool force = false}) async {
  if (_catalogLoading || (plotCatalog.value != null && !force)) return;
  _catalogLoading = true;
  try {
    plotCatalog.value = await fetch();
    plotCatalogError.value = null;
  } catch (e) {
    plotCatalogError.value = cleanError('$e');
  } finally {
    _catalogLoading = false;
  }
}

/// For tests.
void resetPlotterState() {
  plotCatalog.value = null;
  plotCatalogError.value = null;
  _catalogLoading = false;
  penBook.value = [];
}

// --- Panels ------------------------------------------------------------------------

/// A panel whose body folds away; the title row toggles it.
class FoldPanel extends StatefulWidget {
  final String title;
  final IconData icon;
  final Widget child;
  final bool open;
  final Widget? trailing;
  const FoldPanel({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.open = false,
    this.trailing,
  });
  @override
  State<FoldPanel> createState() => _FoldPanelState();
}

class _FoldPanelState extends State<FoldPanel> {
  late bool _open = widget.open;
  @override
  Widget build(BuildContext context) => Panel(
    title: widget.title,
    icon: widget.icon,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_open && widget.trailing != null) widget.trailing!,
        IconButton(
          tooltip: _open ? 'Hide ${widget.title.toLowerCase()}' : 'Show ${widget.title.toLowerCase()}',
          onPressed: () => setState(() => _open = !_open),
          icon: Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded),
        ),
      ],
    ),
    child: _open ? widget.child : const SizedBox.shrink(),
  );
}

// --- Catalog forms -----------------------------------------------------------------

/// One control per catalog parameter: slider (number/int with a range),
/// number field, chips or a menu (choice), text field or switch.
class CatalogForm extends StatelessWidget {
  final List<CatalogParam> params;
  final Map<String, dynamic> values;
  final void Function(String key, dynamic value) onChanged;

  /// Called when a slider is let go (to preview once, not on every step).
  final VoidCallback? onDone;
  const CatalogForm({super.key, required this.params, required this.values, required this.onChanged, this.onDone});

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final p in params) _field(context, p)]);

  Widget _field(BuildContext context, CatalogParam p) {
    final v = p.clean(values[p.key] ?? p.def);
    switch (p.type) {
      case 'bool':
        return SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(p.label),
          value: v as bool,
          onChanged: (x) {
            onChanged(p.key, x);
            onDone?.call();
          },
        );
      case 'choice':
        if (p.choices.length <= 6) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.label, style: T.small),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final c in p.choices)
                      ChoiceChip(
                        label: Text(c),
                        selected: v == c,
                        onSelected: (_) {
                          onChanged(p.key, c);
                          onDone?.call();
                        },
                      ),
                  ],
                ),
              ],
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: DropdownButtonFormField<String>(
            initialValue: v as String?,
            decoration: InputDecoration(labelText: p.label),
            items: [for (final c in p.choices) DropdownMenuItem(value: c, child: Text(c))],
            onChanged: (x) {
              onChanged(p.key, x);
              onDone?.call();
            },
          ),
        );
      case 'number':
      case 'int':
        final n = (v as num).toDouble();
        if (p.min != null && p.max != null && p.max! > p.min!) {
          final step = (p.step ?? (p.type == 'int' ? 1 : 0)).toDouble();
          final span = (p.max! - p.min!).toDouble();
          final divisions = step > 0 ? (span / step).round().clamp(1, 1000) : null;
          final shown = p.type == 'int' ? '${n.round()}' : _num(n);
          return Row(
            children: [
              SizedBox(
                width: 96,
                child: Text(p.label, style: T.small, overflow: TextOverflow.ellipsis),
              ),
              Expanded(
                child: Slider(
                  value: n.clamp(p.min!.toDouble(), p.max!.toDouble()),
                  min: p.min!.toDouble(),
                  max: p.max!.toDouble(),
                  divisions: divisions,
                  label: shown,
                  semanticFormatterCallback: (x) => '${p.label} ${p.type == 'int' ? x.round() : _num(x)}',
                  onChanged: (x) => onChanged(p.key, p.clean(x)),
                  onChangeEnd: (_) => onDone?.call(),
                ),
              ),
              SizedBox(
                width: 48,
                child: Text(shown, style: T.small, textAlign: TextAlign.end),
              ),
            ],
          );
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextFormField(
            key: ValueKey('${p.key}:$n'),
            initialValue: p.type == 'int' ? '${n.round()}' : _num(n),
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            decoration: InputDecoration(labelText: p.label),
            onFieldSubmitted: (x) {
              onChanged(p.key, p.clean(x));
              onDone?.call();
            },
          ),
        );
      default:
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _TextParam(
            key: ValueKey('${p.key}:text'),
            label: p.label,
            value: '$v',
            onChanged: (x) => onChanged(p.key, x),
            onDone: onDone,
          ),
        );
    }
  }
}

/// A text setting that follows its value when it changes from outside (undo,
/// Defaults, a preset, another box) but never while it is being typed in.
class _TextParam extends StatefulWidget {
  final String label, value;
  final void Function(String) onChanged;
  final VoidCallback? onDone;
  const _TextParam({super.key, required this.label, required this.value, required this.onChanged, this.onDone});
  @override
  State<_TextParam> createState() => _TextParamState();
}

class _TextParamState extends State<_TextParam> {
  late final _c = TextEditingController(text: widget.value);
  final _f = FocusNode();

  @override
  void didUpdateWidget(_TextParam old) {
    super.didUpdateWidget(old);
    if (!_f.hasFocus && _c.text != widget.value) _c.text = widget.value;
  }

  @override
  void dispose() {
    _c.dispose();
    _f.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _c,
    focusNode: _f,
    decoration: InputDecoration(labelText: widget.label),
    onChanged: widget.onChanged,
    onSubmitted: (_) => widget.onDone?.call(),
  );
}

String _num(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(v.abs() < 10 ? 2 : 1);

// --- Make (catalog browser) ---------------------------------------------------------

/// Search, categories, favourites and recent generators; a tap adds one.
class MakeBrowser extends StatefulWidget {
  final PlotCatalog catalog;
  final void Function(CatalogGen gen) onAdd;
  const MakeBrowser({super.key, required this.catalog, required this.onAdd});
  @override
  State<MakeBrowser> createState() => _MakeBrowserState();
}

class _MakeBrowserState extends State<MakeBrowser> {
  String _q = '';
  String _cat = 'All';
  bool _az = false;
  List<String> _favs = [], _recent = [];

  @override
  void initState() {
    super.initState();
    PlotStore.favourites().then((f) => mounted ? setState(() => _favs = f) : null);
    PlotStore.recent().then((r) => mounted ? setState(() => _recent = r) : null);
  }

  Future<void> _star(String id) async {
    setState(() => _favs.contains(id) ? _favs.remove(id) : _favs.add(id));
    await PlotStore.setFavourites(_favs);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.catalog;
    final gens = c.generators.where((g) {
      if (!g.matches(_q)) return false;
      return switch (_cat) {
        'All' => true,
        'Favourites' => _favs.contains(g.id),
        'Recent' => _recent.contains(g.id),
        _ => g.category == _cat,
      };
    }).toList();
    if (_cat == 'Recent') gens.sort((a, b) => _recent.indexOf(a.id).compareTo(_recent.indexOf(b.id)));
    if (_az) gens.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    int count(String k) => switch (k) {
      'All' => c.generators.length,
      'Favourites' => c.generators.where((g) => _favs.contains(g.id)).length,
      'Recent' => c.generators.where((g) => _recent.contains(g.id)).length,
      _ => c.generators.where((g) => g.category == k).length,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search patterns'),
          onChanged: (v) => setState(() => _q = v),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final k in ['All', 'Favourites', 'Recent', ...c.categories])
              ChoiceChip(
                label: Text('$k ${count(k)}'),
                selected: _cat == k,
                onSelected: (_) => setState(() => _cat = k),
              ),
          ],
        ),
        Wrap(
          spacing: 4,
          children: [
            TextButton.icon(
              onPressed: gens.isEmpty
                  ? null
                  : () {
                      final g = gens[math.Random().nextInt(gens.length)];
                      PlotStore.used(g.id);
                      widget.onAdd(g);
                    },
              icon: const Icon(Icons.casino_outlined),
              label: Text(_cat == 'All' ? 'Random pattern' : 'Random from $_cat'),
            ),
            FilterChip(label: const Text('A to Z'), selected: _az, onSelected: (v) => setState(() => _az = v)),
          ],
        ),
        const SizedBox(height: 8),
        if (gens.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              _cat == 'Favourites' ? 'Star a pattern to keep it here.' : 'Nothing matches.',
              style: T.small.copyWith(color: C.muted),
            ),
          ),
        for (final g in gens)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(g.name),
            subtitle: Text(
              [g.category, if (g.description.isNotEmpty) g.description].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () {
              PlotStore.used(g.id);
              widget.onAdd(g);
            },
            trailing: IconButton(
              tooltip: _favs.contains(g.id) ? 'Unstar ${g.name}' : 'Star ${g.name}',
              onPressed: () => _star(g.id),
              icon: Icon(_favs.contains(g.id) ? Icons.star_rounded : Icons.star_outline_rounded),
            ),
          ),
      ],
    );
  }
}

// --- Searchable picker ----------------------------------------------------------------

class PickItem<V> {
  final String title, group;
  final String? subtitle;
  final V value;
  final Widget? leading;
  const PickItem(this.title, this.value, {this.group = '', this.subtitle, this.leading});
}

/// A bottom sheet with a search field, group chips and a list; returns the pick.
Future<V?> pickFromList<V>(BuildContext context, String title, List<PickItem<V>> items) => showModalBottomSheet<V>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (ctx) => FractionallySizedBox(
    heightFactor: 0.85,
    child: _PickSheet<V>(title: title, items: items),
  ),
);

class _PickSheet<V> extends StatefulWidget {
  final String title;
  final List<PickItem<V>> items;
  const _PickSheet({super.key, required this.title, required this.items});
  @override
  State<_PickSheet<V>> createState() => _PickSheetState<V>();
}

class _PickSheetState<V> extends State<_PickSheet<V>> {
  String _q = '', _group = '';

  @override
  Widget build(BuildContext context) {
    final groups = {for (final i in widget.items) i.group}.where((g) => g.isNotEmpty).toList();
    final q = _q.toLowerCase();
    final shown = widget.items
        .where(
          (i) =>
              (_group.isEmpty || i.group == _group) &&
              '${i.title} ${i.subtitle ?? ''} ${i.group}'.toLowerCase().contains(q),
        )
        .toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.title, style: T.title),
          const SizedBox(height: 12),
          TextField(
            autofocus: false,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search'),
            onChanged: (v) => setState(() => _q = v),
          ),
          if (groups.length > 1) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final g in ['', ...groups])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(g.isEmpty ? 'All' : g),
                        selected: _group == g,
                        onSelected: (_) => setState(() => _group = g),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Text('${shown.length} of ${widget.items.length}', style: T.caption.copyWith(color: C.muted)),
          Expanded(
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (_, i) {
                final it = shown[i];
                return ListTile(
                  leading: it.leading,
                  title: Text(it.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: it.subtitle == null
                      ? null
                      : Text(it.subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis),
                  onTap: () => Navigator.pop(context, it.value),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// --- Pen library -----------------------------------------------------------------------

/// Colours offered when editing a pen (plus a hex field).
const kPenSwatches = [
  0xFF1B1B1F, 0xFF5F6368, 0xFF1E50D8, 0xFF29B6F6, 0xFF00ACC1, 0xFF2E7D32, 0xFF9CCC65, 0xFFFDD835, //
  0xFFEF6C00, 0xFFD32F2F, 0xFFEC407A, 0xFF7B1FA2, 0xFF795548, 0xFFC9A227, 0xFFB0B4BA, 0xFFF5F5F5,
];

/// Manage named pens: add from the preset list, edit, remove, reset.
Future<void> showPenLibrary(BuildContext context) => showDialog(context: context, builder: (_) => const _PenLibrary());

class _PenLibrary extends StatefulWidget {
  const _PenLibrary();
  @override
  State<_PenLibrary> createState() => _PenLibraryState();
}

class _PenLibraryState extends State<_PenLibrary> {
  List<UserPen> get _pens => penBook.value;
  String _q = '';

  Future<void> _copyPens() async {
    await Clipboard.setData(ClipboardData(text: jsonEncode([for (final p in _pens) p.toJson()])));
    if (mounted) toast(context, 'Pens copied');
  }

  Future<void> _pastePens() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    try {
      final add = [for (final j in jsonDecode(t) as List) UserPen.fromJson(j as Map)];
      if (add.isEmpty) throw const FormatException();
      final names = {for (final p in add) p.name};
      await _save([..._pens.where((p) => !names.contains(p.name)), ...add]);
      if (mounted) toast(context, 'Added ${add.length} pen${add.length == 1 ? '' : 's'}');
    } catch (_) {
      if (mounted) toast(context, 'The clipboard doesn\'t hold a pen list');
    }
  }

  Future<void> _save(List<UserPen> pens) async {
    penBook.value = [...pens];
    await PlotStore.setPens(penBook.value);
    if (mounted) setState(() {});
  }

  Future<void> _edit(UserPen? pen) async {
    final p = pen ?? UserPen('New pen', 0xFF1B1B1F);
    final name = TextEditingController(text: p.name);
    final notes = TextEditingController(text: p.notes);
    final hex = TextEditingController(text: (p.argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase());
    var argb = p.argb;
    var tip = p.tip;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: Text(pen == null ? 'Add a pen' : 'Edit pen'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Name'),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final s in kPenSwatches)
                      Semantics(
                        label: 'Colour #${(s & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}',
                        button: true,
                        selected: argb == s,
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => set(() {
                            argb = s;
                            hex.text = (s & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase();
                          }),
                          child: Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: Color(s),
                              shape: BoxShape.circle,
                              border: Border.all(color: argb == s ? C.text : C.border, width: argb == s ? 3 : 1),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: hex,
                  decoration: const InputDecoration(labelText: 'Colour (hex)', prefixText: '#'),
                  onChanged: (v) {
                    final n = int.tryParse(v, radix: 16);
                    if (v.length == 6 && n != null) set(() => argb = 0xFF000000 | n);
                  },
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('Tip', style: T.small),
                    Expanded(
                      child: Slider(
                        value: tip.clamp(0.1, 4),
                        min: 0.1,
                        max: 4,
                        divisions: 39,
                        label: '${tip.toStringAsFixed(1)} mm',
                        onChanged: (v) => set(() => tip = v),
                      ),
                    ),
                    Text('${tip.toStringAsFixed(1)} mm', style: T.small),
                  ],
                ),
                TextField(
                  controller: notes,
                  decoration: const InputDecoration(labelText: 'Notes'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final n = name.text.trim();
    if (n.isEmpty) return;
    final list = [..._pens];
    final edited = UserPen(n, argb, tip: tip, notes: notes.text.trim());
    final i = pen == null ? -1 : list.indexOf(pen);
    if (i >= 0) {
      list[i] = edited;
      // Renamed to another pen's name: one pen per name, or boxes can't tell them apart.
      for (var j = list.length - 1; j >= 0; j--) {
        if (j != i && list[j].name == n) list.removeAt(j);
      }
    } else {
      list.removeWhere((x) => x.name == n);
      list.add(edited);
    }
    await _save(list);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Pens'),
    content: SizedBox(
      width: 420,
      child: ListView(
        shrinkWrap: true,
        children: [
          if (_pens.length > 8)
            TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search pens'),
              onChanged: (v) => setState(() => _q = v.toLowerCase()),
            ),
          Wrap(
            spacing: 4,
            children: [
              TextButton(
                onPressed: () =>
                    _save([..._pens]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()))),
                child: const Text('Sort A to Z'),
              ),
              TextButton(onPressed: _copyPens, child: const Text('Copy list')),
              TextButton(onPressed: _pastePens, child: const Text('Paste list')),
            ],
          ),
          for (final p in _pens.where((p) => '${p.name} ${p.notes}'.toLowerCase().contains(_q)))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(radius: 12, backgroundColor: Color(p.argb)),
              title: Text(p.name),
              subtitle: Text(
                ['${p.tip.toStringAsFixed(p.tip < 1 ? 2 : 1)} mm', if (p.notes.isNotEmpty) p.notes].join(' · '),
              ),
              onTap: () => _edit(p),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Duplicate ${p.name}',
                    onPressed: () {
                      var n = '${p.name} copy';
                      for (var i = 2; _pens.any((x) => x.name == n); i++) {
                        n = '${p.name} copy $i';
                      }
                      _save([..._pens, UserPen(n, p.argb, tip: p.tip, notes: p.notes)]);
                    },
                    icon: const Icon(Icons.copy_rounded),
                  ),
                  IconButton(
                    tooltip: 'Remove ${p.name}',
                    onPressed: _pens.length <= 1 ? null : () => _save([..._pens]..remove(p)),
                    icon: const Icon(Icons.delete_outline_rounded),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () async {
          if (await confirm(context, 'Reset the pens?', message: 'Back to the six basic colours.', action: 'Reset')) {
            await _save([for (final e in plotColours.entries) UserPen(e.key, e.value.toARGB32())]);
          }
        },
        child: const Text('Reset'),
      ),
      TextButton(
        onPressed: () async {
          final p = await pickFromList<PenSpec>(context, 'Add a known pen', [
            for (final s in kPenPresets)
              PickItem(
                s.name,
                s,
                group: s.name.split(' ').first,
                subtitle: '${s.tip} mm · ${s.notes}',
                leading: CircleAvatar(radius: 10, backgroundColor: Color(s.argb)),
              ),
          ]);
          if (p != null) await _save([..._pens.where((x) => x.name != p.name), UserPen.of(p)]);
        },
        child: const Text('Add known pen'),
      ),
      TextButton(onPressed: () => _edit(null), child: const Text('New pen')),
      FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
    ],
  );
}

// --- History -----------------------------------------------------------------------------

/// Uploads made from the editors: open one again, delete, search.
class PlotHistoryPanel extends StatefulWidget {
  final void Function(PlotRecord r) onOpen;
  const PlotHistoryPanel({super.key, required this.onOpen});
  @override
  State<PlotHistoryPanel> createState() => _PlotHistoryPanelState();
}

class _PlotHistoryPanelState extends State<PlotHistoryPanel> {
  late Future<List<PlotRecord>> _h = PlotStore.history();
  String _q = '', _tab = 'All', _sort = 'new';

  Future<void> _set(List<PlotRecord> h) async {
    await PlotStore.setHistory(h);
    if (mounted) setState(() => _h = PlotStore.history());
  }

  @override
  Widget build(BuildContext context) => FoldPanel(
    title: 'History',
    icon: Icons.history_rounded,
    trailing: IconButton(
      tooltip: 'Refresh history',
      onPressed: () => setState(() => _h = PlotStore.history()),
      icon: const Icon(Icons.refresh_rounded),
    ),
    child: FutureBuilder<List<PlotRecord>>(
      future: _h,
      builder: (context, snap) {
        if (!snap.hasData) return const SizedBox(height: 48, child: Center(child: CircularProgressIndicator()));
        final all = snap.data!;
        if (all.isEmpty) return Text('Nothing sent from this device yet.', style: T.small.copyWith(color: C.muted));
        final q = _q.toLowerCase();
        final shown =
            all
                .where((r) => '${r.name} ${r.files.join(' ')}'.toLowerCase().contains(q))
                .where((r) => _tab == 'All' || kindName(r.design) == _tab)
                .toList()
              ..sort(
                (a, b) => switch (_sort) {
                  'old' => a.when.compareTo(b.when),
                  'long' => b.seconds.compareTo(a.seconds),
                  'az' => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
                  _ => b.when.compareTo(a.when),
                },
              );
        final total = all.fold<int>(0, (t, r) => t + r.seconds);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${all.length} sent · about ${fmtDuration(total)} of plotting in all',
              style: T.caption.copyWith(color: C.muted),
            ),
            const SizedBox(height: 8),
            if (all.length > 5)
              TextField(
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search history'),
                onChanged: (v) => setState(() => _q = v),
              ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in const ['All', 'Write', 'On a page', 'Draw', 'Make'])
                  ChoiceChip(label: Text(t), selected: _tab == t, onSelected: (_) => setState(() => _tab = t)),
                PopupMenuButton<String>(
                  tooltip: 'Sort history',
                  initialValue: _sort,
                  onSelected: (v) => setState(() => _sort = v),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'new', child: Text('Newest first')),
                    PopupMenuItem(value: 'old', child: Text('Oldest first')),
                    PopupMenuItem(value: 'long', child: Text('Longest plot first')),
                    PopupMenuItem(value: 'az', child: Text('Name A to Z')),
                  ],
                  child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.sort_rounded, size: 20)),
                ),
              ],
            ),
            for (final r in shown.take(30))
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(r.name, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${fmtAgo(r.when)} · ${r.files.length} file${r.files.length == 1 ? '' : 's'} · about ${fmtDuration(r.seconds)}',
                ),
                onTap: () => widget.onOpen(r),
                trailing: IconButton(
                  tooltip: 'Forget ${r.name}',
                  onPressed: () => _set([...all]..remove(r)),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () async {
                  if (await confirm(
                    context,
                    'Clear the history?',
                    message: 'The files stay on the plotter; only this list goes.',
                    action: 'Clear',
                    danger: true,
                  )) {
                    await _set([]);
                  }
                },
                child: const Text('Clear history'),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: historyCsv(shown)));
                  if (context.mounted) {
                    toast(context, 'Copied ${shown.length} row${shown.length == 1 ? '' : 's'} as CSV');
                  }
                },
                child: const Text('Copy as CSV'),
              ),
            ),
          ],
        );
      },
    ),
  );
}

// --- Shortcuts help ------------------------------------------------------------------------

/// What the editor's keyboard shortcuts do (Cmd on a Mac, Ctrl elsewhere).
const kShortcutHelp = <(String, String)>[
  ('Cmd Z', 'Undo'),
  ('Cmd Shift Z / Cmd Y', 'Redo'),
  ('Cmd D', 'Duplicate the box'),
  ('Delete / Backspace', 'Delete the box'),
  ('Arrow keys', 'Nudge by the nudge step'),
  ('Shift + arrows', 'Nudge 10 steps'),
  ('Alt + arrows', 'Nudge 0.1 mm'),
  ('Tab / Shift Tab', 'Next / previous box'),
  ('Cmd L', 'Lock or unlock the box'),
  ('Cmd Shift H', 'Hide or show the box'),
  ('Cmd ] / Cmd [', 'Bring forward / send backward'),
  ('Cmd Shift ] / [', 'Bring to front / send to back'),
  ('Cmd Shift L / R', 'Align left / right'),
  ('Cmd Shift T / B', 'Align top / bottom'),
  ('Cmd Shift C / M', 'Centre across / down'),
  ('Cmd N', 'New text box'),
  ('Cmd Shift N', 'New page'),
  ('Page Up / Page Down', 'Previous / next page'),
  ('Cmd S', 'Save the design'),
  ('Cmd O', 'Open a saved design'),
  ('Cmd T', 'Templates'),
  ('Cmd E', 'Export SVG'),
  ('Cmd = / Cmd -', 'Zoom in / out'),
  ('Cmd 0', 'Zoom to fit'),
  ('G', 'Grid on or off'),
  ('R', 'Rulers on or off'),
  ('S', 'Snap to grid on or off'),
  ('F', 'Box frames on or off'),
  ('M', 'Show pen moves'),
  ('Cmd Enter', 'Send to the plotter (upload only)'),
  ('Cmd /', 'This list'),
  ('Home / End', 'First / last page'),
  ('Cmd F', 'Find and replace'),
  ('Cmd Shift D', 'Copy this page'),
  ('Cmd Shift E', 'Copy SVG'),
  ('Cmd P', 'Check first: list the files a send would upload'),
  ('Cmd Shift P', 'Add page numbers'),
  ('Cmd J', 'Centre on the paper'),
  ('Cmd U / Cmd Shift U', 'UPPER / lower case'),
  ('Cmd K / Cmd Shift K', 'Copy / paste pattern settings'),
  ('Cmd Shift F', 'Pattern fills the work area'),
  ('Cmd R', 'Random pattern (Make)'),
  ('Alt 1 - Alt 9', 'Move to a spot: 1 top left ... 9 bottom right'),
  ('B', 'Box numbers on or off'),
  ('D', 'Dim other boxes'),
  ('P', 'Stroke starts on or off'),
  ('Cmd Shift W', 'Worksheet maker'),
  ('Cmd Shift G', 'Fill a label sheet'),
  ('Cmd Shift Y', 'Copy a summary of the design'),
];

Future<void> showShortcutHelp(BuildContext context) => showDialog(
  context: context,
  builder: (ctx) => AlertDialog(
    title: const Text('Keyboard shortcuts'),
    content: SizedBox(
      width: 420,
      child: ListView(
        shrinkWrap: true,
        children: [
          for (final (k, v) in kShortcutHelp)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  SizedBox(
                    width: 170,
                    child: Text(k, style: T.small.copyWith(fontWeight: FontWeight.w600)),
                  ),
                  Expanded(child: Text(v, style: T.small)),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Text(
            'Click the page first so the keys go to it, not a text field.',
            style: T.caption.copyWith(color: C.muted),
          ),
        ],
      ),
    ),
    actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
  ),
);

// --- Stats ---------------------------------------------------------------------------------

/// Strokes, ink and time for what is on the page.
class PlotStatsView extends StatelessWidget {
  final PlotStats stats;
  final int serviceSeconds;
  final double? drawSpeed, travelSpeed; // from the plot options, mm/s
  const PlotStatsView({super.key, required this.stats, required this.serviceSeconds, this.drawSpeed, this.travelSpeed});

  @override
  Widget build(BuildContext context) {
    final s = stats;
    String m(double mm) => mm >= 1000 ? '${(mm / 1000).toStringAsFixed(2)} m' : '${mm.round()} mm';
    final b = s.bounds;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StatGrid(
          columns: 3,
          children: [
            StatTile(label: 'Strokes', value: '${s.strokes}'),
            StatTile(label: 'Ink line', value: m(s.down)),
            StatTile(label: 'Pen moves', value: m(s.travel)),
            StatTile(label: 'Pen lifts', value: '${s.lifts}'),
            StatTile(label: 'Points', value: '${s.points}'),
            StatTile(label: 'Boxes', value: '${s.boxes}'),
            StatTile(label: 'Service time', value: serviceSeconds > 0 ? fmtDuration(serviceSeconds) : '—'),
            StatTile(
              label: 'Our estimate',
              value: s.strokes > 0 ? fmtDuration(s.secondsAt(drawSpeed, travelSpeed)) : '—',
            ),
            StatTile(label: 'Drawn area', value: b == null ? '—' : '${b.width.round()} x ${b.height.round()} mm'),
            StatTile(label: 'Longest stroke', value: s.strokes > 0 ? m(s.longest) : '—'),
            StatTile(label: 'Pen up', value: s.strokes > 0 ? '${s.upShare}% of moves' : '—'),
            StatTile(label: 'Per stroke', value: s.strokes > 0 ? m(s.down / s.strokes) : '—'),
          ],
        ),
        if (s.perColour.length > 1) ...[
          const SizedBox(height: 8),
          for (final e in s.perColour.entries)
            Row(
              children: [
                CircleAvatar(radius: 6, backgroundColor: penColor(e.key)),
                const SizedBox(width: 8),
                Expanded(child: Text(e.key, style: T.small)),
                Text(m(e.value), style: T.small),
              ],
            ),
        ],
        if (b != null) ...[
          const SizedBox(height: 8),
          Text(
            'Drawing spans X ${b.left.toStringAsFixed(1)}-${b.right.toStringAsFixed(1)}, '
            'Y ${b.top.toStringAsFixed(1)}-${b.bottom.toStringAsFixed(1)} mm from the top-left of the tray.',
            style: T.caption.copyWith(color: C.muted),
          ),
        ],
      ],
    );
  }
}
