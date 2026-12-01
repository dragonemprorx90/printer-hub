import 'dart:math' as math;

import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core_config_options.dart';
import 'core_config_ref.dart';
import 'moonraker.dart';
import 'ui.dart';

/// The printer's config files, read-only: printer.cfg and what it
/// includes. Tap a [section] header to see what it does.
class ConfigFilesPage extends StatefulWidget {
  final MoonrakerClient client;
  const ConfigFilesPage({super.key, required this.client});
  @override
  State<ConfigFilesPage> createState() => _ConfigFilesPageState();
}

class _ConfigFilesPageState extends State<ConfigFilesPage> {
  late var _files = widget.client.listConfigFiles();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Printer config')),
        body: FutureBuilder<List<GcodeFile>>(
          future: _files,
          builder: (context, snap) {
            if (snap.hasError) {
              return StateView.error('${snap.error}', onRetry: () => setState(() => _files = widget.client.listConfigFiles()));
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            // printer.cfg first, then .cfg files, then the rest; backups last.
            int rank(GcodeFile f) => f.name == 'printer.cfg'
                ? 0
                : f.name.contains('backup') || RegExp(r'printer-\d').hasMatch(f.name)
                    ? 3
                    : f.name.endsWith('.cfg')
                        ? 1
                        : 2;
            final files = [...snap.data!]..sort((a, b) => rank(a) != rank(b) ? rank(a) - rank(b) : a.path.compareTo(b.path));
            if (files.isEmpty) return const StateView.empty(Icons.description_outlined, 'No config files found');
            return ListView(padding: const EdgeInsets.all(16), children: [
              const Hint('Read-only: the app shows these files but never changes them. Edit them in the printer\'s web page.'),
              const SizedBox(height: 8),
              for (final f in files)
                ListTile(
                  leading: Icon(f.name.endsWith('.cfg') || f.name.endsWith('.conf') ? Icons.settings_suggest_outlined : Icons.description_outlined),
                  title: Text(f.path, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${fmtBytes(f.size)} · ${fmtAgo(f.modified)}'),
                  onTap: () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => _ConfigFile(client: widget.client, path: f.path, others: [for (final o in files) o.path]))),
                ),
            ]);
          },
        ),
      );
}

class _ConfigFile extends StatefulWidget {
  final MoonrakerClient client;
  final String path;
  final List<String> others; // every config file, for includes and Compare
  const _ConfigFile({required this.client, required this.path, this.others = const []});
  @override
  State<_ConfigFile> createState() => _ConfigFileState();
}

/// Klipper writes calibration results below this line on SAVE_CONFIG.
const saveConfigMarker = '#*# <---------------------- SAVE_CONFIG ---------------------->';

/// The file an `[include x]` header points at, relative to [from]'s folder.
/// Null for other headers and for wildcard includes.
String? includeTarget(String line, String from) {
  final m = RegExp(r'^\s*\[include\s+([^\]]+)\]').firstMatch(line);
  if (m == null || m[1]!.contains('*')) return null;
  final dir = from.contains('/') ? from.substring(0, from.lastIndexOf('/') + 1) : '';
  final parts = <String>[];
  for (final p in '$dir${m[1]!.trim()}'.split('/')) {
    if (p == '..') {
      if (parts.isNotEmpty) parts.removeLast();
    } else if (p.isNotEmpty && p != '.') {
      parts.add(p);
    }
  }
  return parts.join('/');
}

/// Klipper's warnings that belong to line [i] of [lines]: the option is set
/// on that line, inside the warned section.
List<String> warningsAt(List<String> lines, int i, List<(String, String, String)> warnings) {
  if (warnings.isEmpty) return const [];
  final l = lines[i].trimLeft();
  if (l.startsWith('#') || l.startsWith('[')) return const [];
  String? section;
  for (var k = i; k >= 0; k--) {
    final h = RegExp(r'^\s*\[([^\]]+)\]').firstMatch(lines[k]);
    if (h != null) {
      section = h[1]!.trim().toLowerCase();
      break;
    }
  }
  final opt = RegExp(r'^([A-Za-z0-9_]+)\s*[:=]').firstMatch(l)?[1]?.toLowerCase();
  return [
    for (final (sec, o, msg) in warnings)
      if ((opt != null && o.toLowerCase() == opt && (sec.isEmpty || sec.toLowerCase() == section)) ||
          (o.isEmpty && sec.isNotEmpty && sec.toLowerCase() == section && l.isNotEmpty && i > 0 && lines[i - 1].trimLeft().startsWith('[')))
        msg,
  ];
}

class _ConfigFileState extends State<_ConfigFile> {
  late var _text = widget.client.readConfigFile(widget.path);
  // Klipper's own notes (deprecated options, SAVE_CONFIG waiting). Optional.
  late final _status = widget.client.configStatus().then<({List<(String, String, String)> warnings, bool savePending, String? mcuVersion})?>(
      (s) => s, onError: (_) => null);
  String _find = '';
  final _scroll = ScrollController();
  int _hit = -1; // which match the arrows are on
  Object? _splitFrom, _hereFor, _hereLines;
  List<String> _lines = const [];
  Map<int, List<String>> _here = const {};

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _sheet(String title, List<Widget> body) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
            Text(title, style: mono.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            ...body,
          ]),
        ),
      );

  void _explain(String header) {
    final sec = sectionFor(header);
    final name = sec?.name ?? '';
    final opts = [for (final o in configOptions) if (o.section == name) o];
    _sheet(header.trim(), [
      Text(sec?.summary ?? 'Not in the app\'s reference yet. See the Klipper config reference.'),
      if (opts.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('SETTINGS', style: T.label.copyWith(color: C.muted)),
        for (final o in opts) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(o.option, style: mono), subtitle: Text(o.meaning)),
      ],
    ]);
  }

  void _open(String path) => Navigator.push(
      context, MaterialPageRoute(builder: (_) => _ConfigFile(client: widget.client, path: path, others: widget.others)));

  Future<void> _compare() async {
    final other = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(title: const Text('Compare with'), children: [
        for (final o in widget.others)
          if (o != widget.path) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, o), child: Text(o, overflow: TextOverflow.ellipsis)),
      ]),
    );
    if (other == null || !mounted) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => _ConfigDiff(client: widget.client, a: widget.path, b: other)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.path.split('/').last), actions: [
          if (widget.others.length > 1)
            IconButton(tooltip: 'Compare with another file', icon: const Icon(Icons.compare_arrows_rounded), onPressed: _compare),
          FutureBuilder<String>(
            future: _text,
            builder: (_, s) => IconButton(
              tooltip: 'Copy the whole file',
              icon: const Icon(Icons.copy_rounded),
              onPressed: !s.hasData
                  ? null
                  : () {
                      Clipboard.setData(ClipboardData(text: s.data!));
                      toast(context, 'Copied ${widget.path.split('/').last}');
                    },
            ),
          ),
        ]),
        body: FutureBuilder<String>(
          future: _text,
          builder: (context, snap) {
            if (snap.hasError) {
              return StateView.error('${snap.error}',
                  onRetry: () => setState(() => _text = widget.client.readConfigFile(widget.path)));
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            // Split once per file, not on every keystroke in the search box.
            if (!identical(_splitFrom, snap.data)) {
              _splitFrom = snap.data;
              _lines = snap.data!.split(RegExp(r'\r?\n'));
            }
            final lines = _lines;
            final sections = [for (final (i, l) in lines.indexed) if (l.trimLeft().startsWith('[')) i];
            final f = _find.trim().toLowerCase();
            // One line's height, grown with the system text size.
            final row = MediaQuery.textScalerOf(context).scale(20);
            return FutureBuilder(
              future: _status,
              builder: (context, st) {
                final status = st.data;
                final warns = status?.warnings ?? const <(String, String, String)>[];
                // Worked out once per file and status, not on every keystroke.
                if (!identical(_hereFor, status) || !identical(_hereLines, lines)) {
                  _hereFor = status;
                  _hereLines = lines;
                  _here = {for (var i = 0; i < lines.length; i++) if (warningsAt(lines, i, warns) case final w when w.isNotEmpty) i: w};
                }
                final here = _here;
                final hits = f.isEmpty ? const <int>[] : [for (final (i, l) in lines.indexed) if (l.toLowerCase().contains(f)) i];
                void go(int d) {
                  if (hits.isEmpty) return;
                  // From no match yet: Next goes to the first, Previous to the last.
                  setState(() => _hit = _hit < 0 ? (d > 0 ? 0 : hits.length - 1) : (_hit + d) % hits.length);
                  _scroll.jumpTo((hits[_hit] * row - 3 * row).clamp(0, _scroll.position.maxScrollExtent));
                }
                return Column(children: [
                  if (status?.savePending ?? false)
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Hint('Calibration results are waiting for SAVE_CONFIG. Klipper writes them at the end of printer.cfg and restarts; run it from the console when the printer is idle.'),
                    ),
                  if (here.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Hint('Klipper has ${here.length} warning${here.length == 1 ? '' : 's'} in this file (marked lines). Tap one to read it.', color: C.ink(C.warn)),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                    child: Row(children: [
                      Expanded(
                        child: TextField(
                          decoration: InputDecoration(
                              isDense: true,
                              hintText: 'Find in this file',
                              prefixIcon: const Icon(Icons.search_rounded),
                              // "3 of 12": where you are among the matches.
                              suffixText: f.isEmpty
                                  ? null
                                  : hits.isEmpty
                                      ? 'none'
                                      : _hit < 0
                                          ? '${hits.length} found'
                                          : '${_hit % hits.length + 1} of ${hits.length}'),
                          textInputAction: TextInputAction.search,
                          onChanged: (v) => setState(() {
                            _find = v;
                            _hit = -1; // Enter goes to the first
                          }),
                          onSubmitted: (_) => go(1), // Enter: next match
                        ),
                      ),
                      if (hits.isNotEmpty) ...[
                        IconButton(tooltip: 'Previous match', icon: const Icon(Icons.keyboard_arrow_up_rounded), onPressed: () => go(-1)),
                        IconButton(tooltip: 'Next match', icon: const Icon(Icons.keyboard_arrow_down_rounded), onPressed: () => go(1)),
                      ],
                      if (sections.isNotEmpty)
                        PopupMenuButton<int>(
                          tooltip: 'Go to a section',
                          icon: const Icon(Icons.list_rounded),
                          onSelected: (i) => _scroll.jumpTo((i * row).clamp(0, _scroll.position.maxScrollExtent)),
                          itemBuilder: (_) => [
                            for (final i in sections) PopupMenuItem(value: i, child: Text(lines[i].trim(), style: mono, overflow: TextOverflow.ellipsis)),
                          ],
                        ),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text('${lines.length} lines · ${sections.length} sections · tap a [section] to see what it does',
                        style: T.caption.copyWith(color: C.muted)),
                  ),
                  Expanded(
                    // Long lines scroll sideways instead of being cut off (rows
                    // keep one height, so Go to section and Find still land exactly).
                    child: LayoutBuilder(builder: (context, box) {
                      final tp = TextPainter(
                        text: TextSpan(text: 'M', style: mono.copyWith(fontSize: 12)),
                        textScaler: MediaQuery.textScalerOf(context),
                        textDirection: TextDirection.ltr,
                      )..layout();
                      final ch = tp.width;
                      tp.dispose();
                      final longest = lines.fold(0, (m, l) => l.length > m ? l.length : m);
                      // Capped: a minified one-line file shouldn't make a mile-wide row.
                      final width = math.max(box.maxWidth, math.min(longest * ch + 40, 20000.0));
                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: width,
                          height: box.maxHeight,
                          child: ListView.builder(
                      controller: _scroll,
                      itemExtent: row,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      itemCount: lines.length,
                      itemBuilder: (_, i) {
                        final l = lines[i];
                        final header = l.trimLeft().startsWith('[');
                        final include = includeTarget(l, widget.path);
                        final saved = l.startsWith('#*#');
                        final warn = here[i];
                        final hit = f.isNotEmpty && l.toLowerCase().contains(f);
                        final comment = !saved && (l.trimLeft().startsWith('#') || l.trimLeft().startsWith(';'));
                        final text = Text(l,
                            maxLines: 1,
                            overflow: TextOverflow.fade,
                            softWrap: false,
                            style: mono.copyWith(
                              fontSize: 12,
                              color: warn != null
                                  ? C.ink(C.warn)
                                  : header
                                      ? C.ink(C.accent)
                                      : saved
                                          ? C.ink(C.accent)
                                          : comment
                                              ? C.muted
                                              : C.text,
                              fontWeight: header ? FontWeight.w700 : null,
                              decoration: include != null || warn != null ? TextDecoration.underline : null,
                              backgroundColor: hit ? C.warn.withValues(alpha: 0.3) : null,
                            ));
                        VoidCallback? tap;
                        if (warn != null) {
                          tap = () => _sheet(l.trim(), [for (final w in warn) Text(w)]);
                        } else if (include != null) {
                          tap = widget.others.contains(include)
                              ? () => _open(include)
                              : () => toast(context, '$include isn\'t in the config folder');
                        } else if (header) {
                          tap = () => _explain(l);
                        } else if (l.trim() == saveConfigMarker) {
                          tap = () => _sheet('SAVE_CONFIG block', const [
                                Text('Klipper writes calibration results (PID, bed mesh, Z offset, input shaper) below this line when you run SAVE_CONFIG. '
                                    'They override the same settings above. Don\'t edit them by hand while Klipper is running.'),
                              ]);
                        }
                        return tap == null ? text : InkWell(onTap: tap, child: text);
                      },
                    ),
                        ),
                      );
                    }),
                  ),
                ]);
              },
            );
          },
        ),
      );
}

/// A line diff of [a] against [b]: (' ' | '-' | '+', line), via LCS.
/// ponytail: O(n·m) table; fine for config files (a few thousand lines).
List<(String, String)> lineDiff(List<String> a, List<String> b) {
  final n = a.length, m = b.length;
  final t = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      t[i][j] = a[i] == b[j] ? t[i + 1][j + 1] + 1 : (t[i + 1][j] > t[i][j + 1] ? t[i + 1][j] : t[i][j + 1]);
    }
  }
  final out = <(String, String)>[];
  var i = 0, j = 0;
  while (i < n && j < m) {
    if (a[i] == b[j]) {
      out.add((' ', a[i++]));
      j++;
    } else if (t[i + 1][j] >= t[i][j + 1]) {
      out.add(('-', a[i++]));
    } else {
      out.add(('+', b[j++]));
    }
  }
  while (i < n) {
    out.add(('-', a[i++]));
  }
  while (j < m) {
    out.add(('+', b[j++]));
  }
  return out;
}

class _ConfigDiff extends StatefulWidget {
  final MoonrakerClient client;
  final String a, b;
  const _ConfigDiff({required this.client, required this.a, required this.b});
  @override
  State<_ConfigDiff> createState() => _ConfigDiffState();
}

/// Both files, compared away from the screen's thread (big files take a moment).
Future<List<(String, String)>> _diffFiles(MoonrakerClient c, String a, String b) async {
  final t = await Future.wait([c.readConfigFile(a), c.readConfigFile(b)]);
  List<(String, String)> diff(List<String> t) => lineDiff(t[0].split(RegExp(r'\r?\n')), t[1].split(RegExp(r'\r?\n')));
  // ponytail: small files (most configs) right here; big ones on a background isolate.
  final lines = '\n'.allMatches(t[0]).length + '\n'.allMatches(t[1]).length;
  return lines < 2000 ? diff(t) : compute(diff, t);
}

class _ConfigDiffState extends State<_ConfigDiff> {
  // Loaded once (it was read again on every redraw).
  late var _diff = _diffFiles(widget.client, widget.a, widget.b);
  String get a => widget.a;
  String get b => widget.b;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Compare config')),
        body: FutureBuilder<List<(String, String)>>(
          future: _diff,
          builder: (context, snap) {
            if (snap.hasError) {
              return StateView.error('${snap.error}',
                  onRetry: () => setState(() => _diff = _diffFiles(widget.client, widget.a, widget.b)));
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final d = snap.data!;
            // Only changed lines, with one line of context around each run.
            final keep = <int>{};
            for (var i = 0; i < d.length; i++) {
              if (d[i].$1 != ' ') keep.addAll([i - 1, i, i + 1]);
            }
            final rows = [for (var i = 0; i < d.length; i++) if (keep.contains(i)) i];
            final removed = d.where((e) => e.$1 == '-').length, added = d.where((e) => e.$1 == '+').length;
            return ListView(padding: const EdgeInsets.all(16), children: [
              Text('− $a', style: mono.copyWith(color: C.ink(C.danger))),
              Text('+ $b', style: mono.copyWith(color: C.ink(C.accent))),
              const SizedBox(height: 8),
              Text(rows.isEmpty ? 'The files are the same.' : '$removed line${removed == 1 ? '' : 's'} only in the first, $added only in the second.',
                  style: T.caption.copyWith(color: C.muted)),
              const SizedBox(height: 8),
              for (final (k, i) in rows.indexed) ...[
                if (k > 0 && rows[k - 1] != i - 1) Text('⋯', style: mono.copyWith(color: C.muted)),
                Container(
                  color: switch (d[i].$1) { '-' => C.danger.withValues(alpha: 0.12), '+' => C.accent.withValues(alpha: 0.12), _ => null },
                  child: Text('${d[i].$1} ${d[i].$2}', style: mono.copyWith(fontSize: 12)),
                ),
              ],
            ]);
          },
        ),
      );
}
