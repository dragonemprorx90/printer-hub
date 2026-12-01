import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'console_page.dart' show showCommandReference;
import 'core_config_options.dart';
import 'core_config_ref.dart';
import 'core_errors.dart';
import 'core_glossary.dart';
import 'core_guides.dart';
import 'core_tips.dart';
import 'moonraker.dart';
import 'tools_reference_page.dart' show TroubleshootView, MaterialsView;
import 'settings.dart';
import 'ui.dart';

/// The Help page's tabs, in order; [HelpPage.initialTab] takes one of these.
enum HelpTab { problems, guides, materials, glossary, errors, config, tips }

/// Searchable help: print problems, a filament guide, a glossary, error
/// explanations, config sections and tips. Opened from Settings, the
/// console and History.
class HelpPage extends StatefulWidget {
  final HelpTab? initialTab; // null: the tab used last time
  final String initialQuery;
  final MoonrakerClient? client; // for the command reference's "on this printer" marks
  const HelpPage({super.key, this.initialTab, this.initialQuery = '', this.client});

  static Future<void> open(BuildContext context, {HelpTab? tab, String query = '', MoonrakerClient? client}) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => HelpPage(initialTab: tab, initialQuery: query, client: client)));

  @override
  State<HelpPage> createState() => _HelpPageState();
}

class _HelpPageState extends State<HelpPage> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
      length: HelpTab.values.length,
      vsync: this,
      initialIndex: widget.initialTab?.index ?? settings.number('helpTab', 0).round().clamp(0, HelpTab.values.length - 1))
    ..addListener(() {
      settings.setNumber('helpTab', _tabs.index.toDouble());
      if (mounted) setState(() {}); // the search hint follows the tab
    });
  late final _q = TextEditingController(text: widget.initialQuery);
  final _done = <String>{}; // guide steps ticked off

  @override
  void dispose() {
    _tabs.dispose();
    _q.dispose();
    super.dispose();
  }

  String get q => _q.text;

  @override
  Widget build(BuildContext context) {
    // Worked out here, so each tab can show how many matches it has.
    final glossary = [for (final t in searchGlossary(q)) (t.term, t.meaning)];
    final best = explainError(q.trim().length > 6 ? q : '');
    final errors = [
      // A pasted error message: the explanation that fits it, first (and not again below).
      if (best != null) ('Best match: ${best.title}', best.fix),
      for (final h in errorHints)
        if (h != best && _has(q, [h.title, h.fix, h.pattern])) (h.title, h.fix),
    ];
    final config = [
      for (final s in configSections)
        if (_has(q, [s.name, s.summary, s.file])) ('[${s.name}]  ·  ${s.file}', s.summary),
      // Then single settings, shown as section: option.
      for (final o in searchConfigOptions(q)) ('[${o.section}] ${o.option}', o.meaning),
    ];
    final tipRows = [
      // Today's tip first.
      if (_has(q, [tipOfTheDay()])) ('Today', tipOfTheDay()),
      for (final t in tips)
        if (t != tipOfTheDay() && _has(q, [t])) ('', t),
    ];
    String label(String name, List<Object> rows) => q.trim().isEmpty ? name : '$name (${rows.length})';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Help'),
        actions: [
          IconButton(
            tooltip: 'G-code and Klipper commands',
            icon: const Icon(Icons.terminal_rounded),
            onPressed: () => showCommandReference(context, client: widget.client),
          ),
          IconButton(
            tooltip: 'Keyboard shortcuts',
            icon: const Icon(Icons.keyboard_rounded),
            onPressed: () => showShortcuts(context, mac: Theme.of(context).platform == TargetPlatform.macOS),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: 'Print problems'),
            Tab(text: 'Guides'),
            Tab(text: 'Materials'),
            Tab(text: label('Glossary', glossary)),
            Tab(text: label('Errors', errors)),
            Tab(text: label('Config', config)),
            Tab(text: label('Tips', tipRows)),
          ],
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(
                controller: _q,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: _tabs.index == HelpTab.errors.index ? 'Search, or paste an error message' : 'Search help',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: q.isEmpty
                      ? null
                      : IconButton(tooltip: 'Clear search', icon: const Icon(Icons.close_rounded, size: 18), onPressed: () => setState(_q.clear)),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            Expanded(
              child: TabBarView(controller: _tabs, children: [
                // One home for print problems and materials: the Tools screens'
                // fuller versions (tickable fixes, compare, help me choose).
                TroubleshootView(query: q),
                _guides(),
                MaterialsView(query: q),
                _list(glossary, Icons.menu_book_outlined),
                _list(errors, Icons.error_outline_rounded),
                _list(config, Icons.settings_suggest_outlined, monoTitle: true),
                _list(tipRows, Icons.lightbulb_outline_rounded),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  static bool _has(String q, List<String> fields) {
    final s = q.trim().toLowerCase();
    return s.isEmpty || fields.any((f) => f.toLowerCase().contains(s));
  }

  Widget _empty() => ListView(children: [
        StateView.empty(Icons.search_off_rounded, 'Nothing matches "${q.trim()}"',
            action: TextButton(onPressed: () => setState(_q.clear), child: const Text('Clear search'))),
      ]);

  Widget _list(List<(String, String)> rows, IconData icon, {bool monoTitle = false}) {
    if (rows.isEmpty) return _empty();
    // Searching: rows whose title matches come before ones that match only in
    // the text (the "Best match" and "Today" rows stay first).
    final s = q.trim().toLowerCase();
    if (s.isNotEmpty) {
      int rank((String, String) r) =>
          r.$1.startsWith('Best match') || r.$1 == 'Today' ? 0 : r.$1.toLowerCase().contains(s) ? 1 : 2;
      final ordered = [for (final (i, r) in rows.indexed) (i, r)]
        ..sort((a, b) => rank(a.$2) != rank(b.$2) ? rank(a.$2) - rank(b.$2) : a.$1 - b.$1);
      rows = [for (final e in ordered) e.$2];
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
      itemCount: rows.length + 1,
      separatorBuilder: (_, i) => i == 0 ? const SizedBox.shrink() : Divider(height: 1, color: C.border),
      itemBuilder: (_, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
            child: Text('${rows.length} ${rows.length == 1 ? 'entry' : 'entries'}', style: T.caption.copyWith(color: C.muted)),
          );
        }
        final (title, body) = rows[i - 1];
        return ListTile(
          leading: Icon(icon, size: 20, color: C.muted),
          title: title.isEmpty ? Text(body) : Text(title, style: monoTitle ? mono : null),
          subtitle: title.isEmpty ? null : Text(body),
          onLongPress: () {
            Clipboard.setData(ClipboardData(text: title.isEmpty ? body : '$title\n$body'));
            toast(context, 'Copied');
          },
        );
      },
    );
  }

  Widget _guides() {
    final rows = searchHowTos(q);
    if (rows.isEmpty) return _empty();
    return ListView(padding: const EdgeInsets.fromLTRB(8, 4, 8, 24), children: [
      for (final h in rows)
        ExpansionTile(
          leading: Icon(Icons.checklist_rounded, color: C.muted),
          title: Text(h.title),
          subtitle: Text('${h.area} · ${h.steps.length} steps', style: T.caption.copyWith(color: C.muted)),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Tick steps off as you go (kept while Help is open).
            for (final (i, step) in h.steps.indexed)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _done.contains('${h.title}#$i'),
                onChanged: (v) => setState(() => v == true ? _done.add('${h.title}#$i') : _done.remove('${h.title}#$i')),
                title: Text('${i + 1}. $step',
                    style: _done.contains('${h.title}#$i') ? TextStyle(color: C.muted, decoration: TextDecoration.lineThrough) : null),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: [h.title, for (final (i, x) in h.steps.indexed) '${i + 1}. $x'].join('\n')));
                  toast(context, 'Steps copied');
                },
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy steps'),
              ),
            ),
          ],
        ),
    ]);
  }

}
