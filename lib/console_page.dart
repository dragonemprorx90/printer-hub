import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import 'core_errors.dart';
import 'core_help_page.dart';
import 'core_gcode_ref.dart';
import 'moonraker.dart';
import 'core_util.dart';
import 'settings.dart';
import 'ui.dart';

/// Commands sent from the console, newest last, kept between launches.
/// [back]/[forward] walk through them like a shell's ↑/↓, keeping what was
/// being typed before the walk started.
class CommandHistory {
  final List<String> items;
  int _at;
  String _draft = '';
  CommandHistory(List<String> items) : items = [...items], _at = items.length;

  /// Remembers [cmd] (moving a repeat to the end), at most [cap] kept.
  void add(String cmd, {int cap = 30}) {
    items
      ..remove(cmd)
      ..add(cmd);
    if (items.length > cap) items.removeRange(0, items.length - cap);
    _at = items.length;
    _draft = '';
  }

  void clear() {
    items.clear();
    _at = 0;
  }

  void remove(String cmd) {
    items.remove(cmd);
    _at = items.length;
  }

  /// Commands containing [q] (any case), newest first.
  List<String> search(String q) =>
      [for (final c in items.reversed) if (c.toLowerCase().contains(q.trim().toLowerCase())) c];

  /// The next older command. [typing] is the field's text, kept as the
  /// draft when the walk starts.
  String? back([String typing = '']) {
    if (items.isEmpty) return null;
    if (_at >= items.length) _draft = typing;
    return items[_at = (_at - 1).clamp(0, items.length - 1)];
  }

  /// The next newer command, the draft past the newest, or null when not
  /// walking the history (so ↓ never wipes what's being typed).
  String? forward() {
    if (_at >= items.length) return null;
    _at++;
    return _at < items.length ? items[_at] : _draft;
  }
}

/// Console on its own screen (opened from the app bar or Tools).
/// This printer's name in your list, or null.
String? consolePrinterName(MoonrakerClient c) =>
    loadPrinters().where((p) => p.host == c.host && p.port == c.port).firstOrNull?.name;

class ConsolePage extends StatelessWidget {
  final MoonrakerClient client;
  const ConsolePage({super.key, required this.client});

  @override
  Widget build(BuildContext context) => Scaffold(
        // Which printer: the console opens from several places.
        appBar: AppBar(title: Text(switch (consolePrinterName(client)) { null => 'Console', final n => 'Console · $n' }, overflow: TextOverflow.ellipsis), actions: [
          IconButton(
            tooltip: 'What errors mean',
            icon: const Icon(Icons.help_outline_rounded),
            onPressed: () => HelpPage.open(context, tab: HelpTab.errors, client: client),
          ),
        ]),
        body: ConsoleTab(client: client),
      );
}

class ConsoleTab extends StatefulWidget {
  final MoonrakerClient client;
  const ConsoleTab({super.key, required this.client});
  @override
  State<ConsoleTab> createState() => _ConsoleTabState();
}

class _ConsoleTabState extends State<ConsoleTab> {
  final _ctl = TextEditingController();
  final _findCtl = TextEditingController();
  final _focus = FocusNode();
  final _findFocus = FocusNode();
  final _scroll = ScrollController();
  bool _awayFromLatest = false;
  // The newest line when you scrolled up, for the "N new" count (counted by
  // position: history lines carry the printer's clock, live ones this device's).
  ConsoleLine? _lastSeen;
  static const defaultQuick = ['M114', 'M105', 'G28', 'QUERY_ENDSTOPS', 'M84'];
  List<String> get _quick => settings.strings('console.quick').isEmpty ? defaultQuick : settings.strings('console.quick');

  Future<void> _editQuick() async {
    final t = await askText(context, 'Quick commands',
        initial: _quick.join(', '), hint: 'Comma-separated, e.g. M114, QUERY_ENDSTOPS. Empty = defaults', action: 'Save');
    if (t == null || !mounted) return;
    final list = <String>[
      for (final x in t.split(','))
        if (x.trim().isNotEmpty) x.trim(),
    ];
    settings.setStrings('console.quick', list.toSet().toList()); // no repeats
    if (list.isEmpty) toast(context, 'Quick commands back to the defaults');
    setState(() {});
  }

  // Per printer (one's macros aren't another's); the old shared list seeds it the first time.
  String get _histKey => 'console.history.${widget.client.host}:${widget.client.port}';
  // The old shared list only seeds a printer that never had its own (an
  // emptied list stays empty).
  late final _history = CommandHistory(
      settings.has(_histKey) ? settings.strings(_histKey) : settings.strings('console.history'));
  bool _errorsOnly = false, _hideTemps = true, _sentOnly = false;
  int _running = 0; // commands sent and not answered yet (homing can take a while)
  DateTime? _clearedAt; // "Clear" hides what came before, it doesn't delete it

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      final away = _scroll.hasClients && _scroll.offset > 200;
      if (away != _awayFromLatest) {
        setState(() {
          _awayFromLatest = away;
          _lastSeen = away ? widget.client.console.lastOrNull : null;
        });
      }
    });
  }

  /// Lines shown with the search box, "errors only" and the "hide
  /// temperature reports" switches applied.
  List<ConsoleLine> _filter(List<ConsoleLine> all) => filterConsole(all,
          clearedAt: _clearedAt, errorsOnly: _errorsOnly, hideTemps: _hideTemps, find: _findCtl.text)
      .where((l) => !_sentOnly || l.kind == ConsoleKind.sent)
      .toList();

  /// Commands that start with what's typed (first word only): the printer's
  /// macros and commands, then the reference.
  List<String> _suggestions() => suggestCommands(_ctl.text, [...widget.client.macros, ...widget.client.commands]);

  Future<void> _save({bool onlyShown = false}) async {
    final lines = onlyShown ? _filter(widget.client.console) : widget.client.console;
    final text = lines.map((l) => '${fmtClock(l.time)}  ${l.kind == ConsoleKind.sent ? '> ' : ''}${l.text}').join('\n');
    try {
      final saved = await FilePicker.saveFile(
          fileName: 'console-${(consolePrinterName(widget.client) ?? widget.client.host).replaceAll(RegExp(r'[^\w.-]+'), '_')}-${fmtDate(DateTime.now())}-${DateTime.now().toIso8601String().substring(11, 16).replaceAll(':', '')}.txt', bytes: Uint8List.fromList(utf8.encode(text)));
      if (saved != null && mounted) toast(context, 'Console saved');
    } catch (e) {
      if (mounted) toast(context, 'Could not save: $e', error: true);
    }
  }

  void _setField(String text) {
    _ctl.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
    setState(() {});
  }

  /// ↑/↓ recall earlier commands, Tab completes, Esc clears the field.
  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.tab) {
      final s = _suggestions();
      if (s.isEmpty) return KeyEventResult.ignored;
      _setField('${s.first} ');
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.escape && _ctl.text.isNotEmpty) {
      _setField('');
      return KeyEventResult.handled;
    }
    final String? text = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowUp => _history.back(_ctl.text),
      LogicalKeyboardKey.arrowDown => _history.forward(),
      _ => null,
    };
    if (text == null) return KeyEventResult.ignored;
    _setField(text);
    return KeyEventResult.handled;
  }

  /// Copies what's on screen (the filters apply), oldest first.
  void _copy() {
    final lines = _filter(widget.client.console);
    if (lines.isEmpty) return toast(context, 'Nothing to copy');
    // Like the screen and the saved file: what you typed keeps its "> ".
    Clipboard.setData(ClipboardData(text: lines.map((l) => '${l.kind == ConsoleKind.sent ? '> ' : ''}${l.text}').join('\n')));
    toast(context, 'Copied ${lines.length} line${lines.length == 1 ? '' : 's'}');
  }

  /// Search the recent commands; tap one to use it, × to forget it.
  Future<void> _findInHistory() async {
    final pick = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => StatefulBuilder(builder: (ctx, set) {
        var q = '';
        return StatefulBuilder(builder: (ctx, set2) {
          final hits = _history.search(q);
          return Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                autofocus: true,
                decoration: const InputDecoration(isDense: true, hintText: 'Search recent commands', prefixIcon: Icon(Icons.search_rounded)),
                onChanged: (v) => set2(() => q = v),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.5),
                child: ListView(shrinkWrap: true, children: [
                  for (final c in hits)
                    ListTile(
                      dense: true,
                      title: Text(c, style: mono, overflow: TextOverflow.ellipsis),
                      onTap: () => Navigator.pop(ctx, c),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          tooltip: _quick.contains(c) ? 'Already a quick command' : 'Add to the quick commands',
                          icon: Icon(_quick.contains(c) ? Icons.push_pin_rounded : Icons.push_pin_outlined, size: 18),
                          onPressed: _quick.contains(c)
                              ? null
                              : () {
                                  settings.setStrings('console.quick', [..._quick, c]);
                                  set2(() {});
                                },
                        ),
                        IconButton(
                          tooltip: 'Forget this command',
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () {
                            set2(() => _history.remove(c));
                            settings.setStrings(_histKey, _history.items);
                          },
                        ),
                      ]),
                    ),
                  if (hits.isEmpty) const ListTile(title: Text('No recent command matches')),
                ]),
              ),
            ]),
          );
        });
      }),
    );
    if (mounted) setState(() {});
    if (pick != null && mounted) {
      _setField(pick);
      _focus.requestFocus();
    }
  }

  Future<void> _reference() async {
    final pick = await showCommandReference(context, client: widget.client);
    if (pick != null && mounted) {
      _setField('$pick ');
      _focus.requestFocus();
    }
  }

  @override
  void dispose() {
    _ctl.dispose();
    _findCtl.dispose();
    _focus.dispose();
    _findFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _busy => const {'printing', 'paused'}.contains(widget.client.status.state);

  final _chipBusy = <String>{}; // quick commands still being sent

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _ctl.text).trim();
    if (text.isEmpty) return;
    final ref = lookupGcode(text);
    // Anything that moves, heats, stops or changes settings asks first while a print is on.
    if (_busy && ref != null && ref.risk != Risk.none) {
      final ok = await confirm(context, 'Send ${commandWord(text)} during the print?',
          message: '${ref.summary}. ${ref.risk.label}, which can spoil the print.', action: 'Send anyway', danger: true);
      if (!ok || !mounted) return;
    }
    if (preset == null) {
      _ctl.clear();
      _focus.requestFocus();
      _history.add(text);
      settings.setStrings(_histKey, _history.items);
    }
    setState(() => _running++); // the Recent chip and the suggestions follow the field
    if (_scroll.hasClients) _scroll.jumpTo(0);
    try {
      // G28 and M84 go through the client so its print lock applies (G28
      // also lifts the nozzle clear first).
      final w = text.toUpperCase();
      await (w == 'G28'
          ? widget.client.home()
          : w == 'M84' || w == 'M18'
              ? widget.client.motorsOff()
              : widget.client.gcode(text));
      final hint = marlinHint(text);
      if (hint != null && mounted) toast(context, '${commandWord(text)} is a Marlin command. $hint');
    } on MoonrakerError catch (e) {
      // Refusals (locked while printing) never reach the console: say so.
      if (mounted && !widget.client.console.any((l) => l.text.contains(e.message))) toast(context, e.message, error: true);
    } catch (_) {
      // The error is already printed in the console.
    } finally {
      if (mounted) setState(() => _running--);
    }
  }

  void _clearView() => setState(() => _clearedAt = _clearedAt == null ? DateTime.now() : null);

  Widget _filters(int errors) {
    final times = settings.flag('console.times', true);
    return Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
      FilterChip(
        label: Text(errors > 0 ? 'Errors ($errors)' : 'Errors'),
        tooltip: 'Show only errors',
        selected: _errorsOnly,
        onSelected: (v) => setState(() => _errorsOnly = v),
      ),
      FilterChip(
        label: const Text('Mine'),
        tooltip: 'Show only the commands you sent',
        selected: _sentOnly,
        onSelected: (v) => setState(() => _sentOnly = v),
      ),
      FilterChip(
        label: const Text('Hide temps'),
        tooltip: 'Hide the periodic temperature reports',
        selected: _hideTemps,
        onSelected: (v) => setState(() => _hideTemps = v),
      ),
      PopupMenuButton<bool>(
        tooltip: 'Save to a file',
        icon: const Icon(Icons.save_alt_rounded),
        onSelected: (shown) => _save(onlyShown: shown),
        itemBuilder: (_) => const [
          PopupMenuItem(value: false, child: Text('Save everything')),
          PopupMenuItem(value: true, child: Text('Save the lines shown')),
        ],
      ),
      IconButton(
        tooltip: _clearedAt == null ? 'Clear the view (Ctrl+L)' : 'Show cleared lines again',
        icon: Icon(_clearedAt == null ? Icons.clear_all_rounded : Icons.restore_rounded),
        onPressed: _clearView,
      ),
      PopupMenuButton<double>(
        tooltip: 'Text size',
        icon: const Icon(Icons.format_size_rounded),
        initialValue: settings.number('console.size', 13),
        onSelected: (v) => setState(() => settings.setNumber('console.size', v)),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 11.0, child: Text('Small text')),
          PopupMenuItem(value: 13.0, child: Text('Normal text')),
          PopupMenuItem(value: 15.0, child: Text('Large text')),
          PopupMenuItem(value: 18.0, child: Text('Extra large text')),
        ],
      ),
      IconButton(
        tooltip: times ? 'Hide times' : 'Show times',
        icon: Icon(times ? Icons.schedule_rounded : Icons.schedule_outlined),
        onPressed: () => setState(() => settings.setFlag('console.times', !times)),
      ),
    ]);
  }

  /// The line under the field: what the typed command does, a Marlin hint,
  /// or a warning that the printer doesn't know it.
  Widget? _help(String typed) {
    if (typed.isEmpty) return null;
    final ref = lookupGcode(typed);
    final marlin = marlinHint(typed);
    final word = commandWord(typed);
    final own = widget.client.commands;
    final unknown = ref == null && marlin == null && word.isNotEmpty && own.isNotEmpty && !own.contains(word) && _suggestions().isEmpty;
    if (ref == null && marlin == null && !unknown) return null;
    final warn = marlin != null || unknown;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
      child: Row(children: [
        Icon(warn ? Icons.warning_amber_rounded : ref!.risk == Risk.none ? Icons.info_outline_rounded : Icons.bolt_rounded,
            size: 16, color: warn ? C.ink(C.warn) : C.muted),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            marlin != null
                ? 'Not a Klipper command. $marlin'
                : unknown
                    ? '$word isn\'t a command on this printer.'
                    : '${ref!.usage}  ·  ${ref.summary}${ref.risk == Risk.none ? '' : '  ·  ${ref.risk.label}'}',
            style: T.caption.copyWith(color: C.muted),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final typed = _ctl.text.trim();
    final help = _help(typed);
    final suggestions = _suggestions();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyL, control: true): _clearView,
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): _findFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _findFocus.requestFocus,
      },
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: StreamBuilder<List<ConsoleLine>>(
            stream: widget.client.consoleStream,
            initialData: widget.client.console,
            builder: (context, snap) {
              final all = snap.data!;
              final lines = _filter(all);
              // Errors still in view (not the ones cleared away).
              final errors = all.where((l) => l.kind == ConsoleKind.error && (_clearedAt == null || l.time.isAfter(_clearedAt!))).length;
              return LayoutBuilder(builder: (context, box) {
                final narrow = box.maxWidth < 640;
                return Column(children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(
                        child: TextField(
                          controller: _findCtl,
                          focusNode: _findFocus,
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: 'Find in output',
                            prefixIcon: const Icon(Icons.search_rounded),
                            suffixIcon: _findCtl.text.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Clear search',
                                    icon: const Icon(Icons.close_rounded, size: 18),
                                    onPressed: () => setState(_findCtl.clear),
                                  ),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      if (!narrow) ...[const SizedBox(width: 8), _filters(errors)],
                    ]),
                  ),
                  if (narrow) Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: _filters(errors)),
                  Expanded(
                    child: Stack(children: [
                      Container(
                        margin: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        decoration: BoxDecoration(
                          color: C.surface,
                          borderRadius: BorderRadius.circular(R.lg),
                          border: Border.all(color: C.border),
                        ),
                        child: lines.isEmpty
                            ? StateView.empty(
                                Icons.terminal_rounded,
                                all.isEmpty
                                    ? 'No console output yet. Type a command below, or tap ? for the command reference.'
                                    : 'No lines match the filters',
                                action: all.isEmpty
                                    ? null
                                    : TextButton(
                                        onPressed: () => setState(() {
                                          _findCtl.clear();
                                          _errorsOnly = false;
                                          _sentOnly = false; // "Mine" too, or the button would do nothing
                                          _clearedAt = null;
                                        }),
                                        child: const Text('Show everything'),
                                      ),
                              )
                            : SelectionArea(
                                child: ListView.builder(
                                  controller: _scroll,
                                  reverse: true,
                                  padding: const EdgeInsets.all(12),
                                  itemCount: lines.length,
                                  itemBuilder: (_, i) => _Line(line: lines[lines.length - 1 - i], find: _findCtl.text.trim()),
                                ),
                              ),
                      ),
                      if (_awayFromLatest && lines.isNotEmpty)
                        Positioned(
                          right: 28,
                          bottom: 20,
                          // How many lines came in since you scrolled up.
                          child: switch (switch (lines.indexWhere((l) => identical(l, _lastSeen))) {
                            -1 => 0, // reloaded or cleared since: no count
                            final at => lines.length - 1 - at,
                          }) {
                            0 => FloatingActionButton.small(
                                heroTag: null,
                                tooltip: 'Jump to the latest line',
                                onPressed: () => _scroll.animateTo(0, duration: M.base, curve: M.curve),
                                child: const Icon(Icons.arrow_downward_rounded),
                              ),
                            final n => FloatingActionButton.extended(
                                heroTag: null,
                                tooltip: 'Jump to the latest line',
                                onPressed: () => _scroll.animateTo(0, duration: M.base, curve: M.curve),
                                icon: const Icon(Icons.arrow_downward_rounded),
                                label: Text('$n new'),
                              ),
                          },
                        ),
                    ]),
                  ),
                  if (all.length != lines.length && lines.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Text('${lines.length} of ${all.length} lines shown', style: T.caption.copyWith(color: C.muted)),
                    ),
                  SizedBox(
                    height: 40,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        if (_history.items.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: PopupMenuButton<String>(
                              tooltip: 'Recent commands',
                              onSelected: (c) {
                                if (c == '\u0000find') {
                                  _findInHistory();
                                  return;
                                }
                                if (c == '\u0000clear') {
                                  setState(_history.clear);
                                  settings.setStrings(_histKey, const []);
                                  return;
                                }
                                _setField(c);
                                _focus.requestFocus();
                              },
                              itemBuilder: (_) => [
                                for (final c in _history.items.reversed)
                                  PopupMenuItem(value: c, child: Text(c, style: mono, overflow: TextOverflow.ellipsis)),
                                const PopupMenuDivider(),
                                const PopupMenuItem(value: '\u0000find', child: Text('Search recent commands…')),
                                const PopupMenuItem(value: '\u0000clear', child: Text('Clear recent commands')),
                              ],
                              child: Chip(
                                  avatar: const Icon(Icons.history_rounded, size: 18),
                                  label: Text('Recent (${_history.items.length})')),
                            ),
                          ),
                        for (final q in _quick)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ActionChip(
                              label: Text(q, style: mono),
                              tooltip: lookupGcode(q)?.summary ?? 'Send $q',
                              // A double tap sends it once (G28 twice would home twice).
                              onPressed: _chipBusy.contains(q)
                                  ? null
                                  : () async {
                                      setState(() => _chipBusy.add(q));
                                      try {
                                        await _send(q);
                                      } finally {
                                        if (mounted) setState(() => _chipBusy.remove(q));
                                      }
                                    },
                            ),
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.edit_outlined, size: 16),
                          label: const Text('Edit'),
                          tooltip: 'Change the quick commands',
                          onPressed: _editQuick,
                        ),
                      ],
                    ),
                  ),
                  if (suggestions.isNotEmpty)
                    SizedBox(
                      height: 40,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        children: [
                          for (final m in suggestions)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: InputChip(
                                label: Text(m, style: mono.copyWith(fontSize: 12)),
                                tooltip: widget.client.helpFor(m) ?? lookupGcode(m)?.summary ?? 'Macro or command on this printer',
                                onPressed: () {
                                  _setField('$m ');
                                  _focus.requestFocus();
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ?help,
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(children: [
                      IconButton(tooltip: 'Copy the lines shown', onPressed: _copy, icon: const Icon(Icons.copy_rounded)),
                      IconButton(tooltip: 'Command reference', onPressed: _reference, icon: const Icon(Icons.help_outline_rounded)),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Focus(
                          onKeyEvent: _key,
                          skipTraversal: true,
                          child: TextField(
                            controller: _ctl,
                            focusNode: _focus,
                            style: mono,
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: InputDecoration(
                              hintText: 'Send G-code…',
                              prefixIcon: const Icon(Icons.chevron_right_rounded),
                              suffixIcon: typed.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Clear',
                                      icon: const Icon(Icons.close_rounded, size: 18),
                                      onPressed: () => _setField(''),
                                    ),
                            ),
                            onSubmitted: (_) => _send(),
                            onChanged: (_) => setState(() {}), // refresh the suggestions
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      IconButton.filled(
                        tooltip: _running > 0 ? 'Send (a command is still running)' : 'Send',
                        onPressed: typed.isEmpty ? null : _send,
                        // A ring while a command is still running (G28, probing…).
                        icon: _running > 0
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.send_rounded),
                      ),
                    ]),
                  ),
                ]);
              });
            },
          ),
        ),
      ),
    );
  }
}

/// [text] as spans with every case-insensitive match of [find] in [hit] style.
TextSpan highlightSpans(String text, String find, TextStyle base, TextStyle hit) {
  if (find.isEmpty) return TextSpan(text: text, style: base);
  // Matched on the text itself (lowercasing can change lengths and shift indices).
  final spans = <TextSpan>[];
  var at = 0;
  for (final m in RegExp(RegExp.escape(find), caseSensitive: false).allMatches(text)) {
    if (m.start > at) spans.add(TextSpan(text: text.substring(at, m.start), style: base));
    spans.add(TextSpan(text: m[0], style: hit));
    at = m.end;
  }
  if (at < text.length) spans.add(TextSpan(text: text.substring(at), style: base));
  return TextSpan(children: spans, style: base);
}

/// [all] with the console's filters applied. Clearing hides lines up to
/// [clearedAt]; [find] matches case-insensitively.
List<ConsoleLine> filterConsole(List<ConsoleLine> all,
    {DateTime? clearedAt, bool errorsOnly = false, bool hideTemps = false, String find = ''}) {
  final f = find.trim().toLowerCase();
  return [
    for (final l in all)
      if ((clearedAt == null || l.time.isAfter(clearedAt)) &&
          (!errorsOnly || l.kind == ConsoleKind.error) &&
          (!hideTemps || !isTempReport(l.text)) &&
          (f.isEmpty || l.text.toLowerCase().contains(f)))
        l,
  ];
}

/// Up to 8 commands starting with the first word of [typed]: the printer's
/// own ([own], macros first) then the reference. None once a space is typed.
List<String> suggestCommands(String typed, Iterable<String> own) {
  final t = typed.trim().toUpperCase();
  if (t.isEmpty || typed.trimLeft().contains(' ')) return const [];
  final seen = <String>{};
  return [
    for (final m in [...own, for (final r in gcodeRef) r.cmd])
      if (m.toUpperCase().startsWith(t) && m.toUpperCase() != t && seen.add(m.toUpperCase())) m,
  ].take(8).toList();
}

class _Line extends StatelessWidget {
  final ConsoleLine line;
  final String find; // highlighted where it appears
  const _Line({required this.line, this.find = ''});

  @override
  Widget build(BuildContext context) {
    final info = line.kind == ConsoleKind.response && line.text.startsWith('// ');
    final color = switch (line.kind) {
      ConsoleKind.sent => C.ink(C.accent),
      ConsoleKind.error => C.ink(C.danger),
      ConsoleKind.response => info ? C.muted : C.text,
    };
    final hint = line.kind == ConsoleKind.error ? explainError(line.text) : null;
    void copy() {
      Clipboard.setData(ClipboardData(text: line.text));
      toast(context, 'Line copied');
    }
    // Screen readers: the long-press as a named action.
    return Semantics(
      customSemanticsActions: {const CustomSemanticsAction(label: 'Copy line'): copy},
      child: GestureDetector(
      onLongPress: copy,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (settings.flag('console.times', true)) ...[
            Text(fmtClock(line.time), style: mono.copyWith(color: C.muted, fontSize: 11)),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Text.rich(
                highlightSpans(line.kind == ConsoleKind.sent ? '> ${line.text}' : line.text, find,
                    mono.copyWith(color: color, fontSize: settings.number('console.size', 13)),
                    mono.copyWith(color: color, fontSize: settings.number('console.size', 13), backgroundColor: C.warn.withValues(alpha: 0.35)))),
          ),
          if (hint != null)
            // A full-size target (48 px), only on the error lines that have it.
            TextButton(
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8), minimumSize: const Size(48, 48)),
              onPressed: () => showKlipperHint(context, hint, line.text),
              child: const Text('Explain'),
            ),
        ]),
      ),
      ),
    );
  }
}

/// A plain-language explanation of an error, with a Copy button.
Future<void> showKlipperHint(BuildContext context, KlipperHint hint, String raw) => showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.lightbulb_outline_rounded, color: C.ink(C.warn)),
        title: Text(hint.title),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(hint.fix),
          const SizedBox(height: 12),
          Text(cleanError(raw), style: mono.copyWith(color: C.muted, fontSize: 12), maxLines: 6, overflow: TextOverflow.ellipsis),
        ]),
        actions: [
          TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: raw)), child: const Text('Copy error')),
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              HelpPage.open(context, tab: HelpTab.problems, query: '');
            },
            child: const Text('More help'),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );

/// Searchable list of G-code and Klipper commands. Returns the command
/// picked (to put in the console field), or null.
Future<String?> showCommandReference(BuildContext context, {MoonrakerClient? client}) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => FractionallySizedBox(heightFactor: 0.85, child: _Reference(client: client)),
    );

class _Reference extends StatefulWidget {
  final MoonrakerClient? client;
  const _Reference({this.client});
  @override
  State<_Reference> createState() => _ReferenceState();
}

class _ReferenceState extends State<_Reference> {
  // This printer's recent commands (the console keeps them per printer).
  List<String> get _recent {
    final c = widget.client;
    final key = c == null ? null : 'console.history.${c.host}:${c.port}';
    return key != null && settings.has(key) ? settings.strings(key) : settings.strings('console.history');
  }
  String _q = '';
  Risk? _risk;
  bool _marlin = false;

  void _pick(Risk? r, bool marlin) => setState(() {
        _risk = r;
        _marlin = marlin;
      });

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final own = widget.client?.commands ?? const <String>{};
    final macros = [
      for (final m in widget.client?.macros ?? const <String>[])
        if (lookupGcode(m) == null && m.toLowerCase().contains(q)) m,
    ];
    final hits = [
      for (final r in searchGcode(_q))
        if (_risk == null || r.risk == _risk) r,
    ];
    final marlin = [
      for (final e in marlinOnly.entries)
        if (q.isEmpty || e.key.toLowerCase().contains(q) || e.value.toLowerCase().contains(q)) e,
    ];
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: TextField(
          autofocus: true,
          decoration: const InputDecoration(
              isDense: true, hintText: 'Search commands, e.g. mesh, fan, M500', prefixIcon: Icon(Icons.search_rounded)),
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      SizedBox(
        height: 40,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(label: const Text('All'), selected: _risk == null && !_marlin, onSelected: (_) => _pick(null, false)),
          ),
          for (final r in Risk.values)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(switch (r) {
                  Risk.none => 'Safe',
                  Risk.moves => 'Moves',
                  Risk.heats => 'Heats',
                  Risk.stops => 'Stops',
                  Risk.config => 'Settings',
                }),
                tooltip: r.label,
                selected: _risk == r,
                onSelected: (_) => _pick(r, false),
              ),
            ),
          ChoiceChip(label: const Text('Marlin → Klipper'), selected: _marlin, onSelected: (_) => _pick(null, true)),
        ]),
      ),
      Expanded(
        child: _marlin
            ? ListView(children: [
                for (final e in marlin)
                  ListTile(
                    dense: true,
                    leading: SizedBox(width: 64, child: Text(e.key, style: mono)),
                    title: Text(e.value),
                  ),
                if (marlin.isEmpty) const StateView.empty(Icons.search_off_rounded, 'No Marlin command matches'),
              ])
            : ListView(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text('${hits.length + macros.length} command${hits.length + macros.length == 1 ? '' : 's'} · tap to use, long-press for the full usage',
                      style: T.caption.copyWith(color: C.muted)),
                ),
                // Commands you used lately, first.
                if (_risk == null && q.isEmpty && _recent.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Text('RECENTLY USED', style: T.label.copyWith(color: C.muted)),
                  ),
                  for (final c in _recent.reversed.take(5))
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.history_rounded, size: 20),
                      title: Text(c, style: mono, overflow: TextOverflow.ellipsis),
                      subtitle: lookupGcode(c) == null ? null : Text(lookupGcode(c)!.summary),
                      onTap: () => Navigator.pop(context, c),
                    ),
                ],
                if (macros.isNotEmpty && _risk == null) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                    child: Text('YOUR MACROS', style: T.label.copyWith(color: C.muted)),
                  ),
                  for (final m in macros)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.auto_awesome_motion_rounded, size: 20),
                      title: Text(m, style: mono),
                      subtitle: const Text('Defined in this printer\'s config'),
                      onTap: () => Navigator.pop(context, m),
                    ),
                ],
                for (final r in hits)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      switch (r.risk) {
                        Risk.none => Icons.info_outline_rounded,
                        Risk.moves => Icons.open_with_rounded,
                        Risk.heats => Icons.local_fire_department_outlined,
                        Risk.stops => Icons.stop_circle_outlined,
                        Risk.config => Icons.tune_rounded,
                      },
                      size: 20,
                      color: r.risk == Risk.none ? C.muted : C.ink(C.warn),
                      semanticLabel: r.risk.label,
                    ),
                    title: Row(children: [
                      Flexible(child: Text(r.cmd, style: mono, overflow: TextOverflow.ellipsis)),
                      if (r.macro) ...[
                        const SizedBox(width: 6),
                        Text('macro', style: T.caption.copyWith(color: C.muted)),
                      ],
                      if (own.isNotEmpty && !own.contains(r.cmd)) ...[
                        const SizedBox(width: 6),
                        Flexible(child: Text('not on this printer', style: T.caption.copyWith(color: C.ink(C.warn)))),
                      ],
                    ]),
                    subtitle: Text('${r.summary}\n${r.usage}'),
                    isThreeLine: true,
                    trailing: IconButton(
                      tooltip: 'Copy the usage',
                      icon: const Icon(Icons.copy_rounded, size: 18),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: r.usage));
                        toast(context, 'Copied ${r.cmd} usage');
                      },
                    ),
                    onTap: () => Navigator.pop(context, r.cmd),
                    // Long-press: the whole usage, to fill in the values.
                    onLongPress: () => Navigator.pop(context, r.usage),
                  ),
                if (hits.isEmpty && macros.isEmpty) StateView.empty(Icons.search_off_rounded, 'No command matches "$_q"'),
              ]),
      ),
    ]);
  }
}

/// Klipper's periodic "ok T:210.0 /210.0 B:60.0 /60.0" style reports.
bool isTempReport(String line) =>
    RegExp(r'^(ok\s+)?T\d?:\s*[\d.]+\s*/\s*[\d.]+').hasMatch(line.trim()) ||
    RegExp(r'^B:\s*[\d.]+\s*/').hasMatch(line.trim());
