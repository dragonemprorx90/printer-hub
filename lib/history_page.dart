import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'charts.dart';
import 'gcode.dart';
import 'insights.dart';
import 'core_help_page.dart';
import 'moonraker.dart';
import 'settings.dart';
import 'ui.dart';
import 'workshop_page.dart';

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Filament mass in grams for a length in mm (cylinder × density).
double filamentGrams(double mm, {double diameter = 1.75, double density = 1.24}) {
  final r = diameter / 2;
  return math.pi * r * r * mm / 1000 * density;
}

/// Grams printed in each of the last 8 weeks (Monday starts), oldest first.
List<(DateTime, double)> gramsPerWeek(List<PrintJob> jobs, DateTime now, {int weeks = 8}) {
  final today = DateTime(now.year, now.month, now.day);
  // Calendar days, not 24 h steps: right across daylight-saving changes.
  final starts = [for (var i = weeks - 1; i >= 0; i--) DateTime(today.year, today.month, today.day - (today.weekday - 1) - 7 * i)];
  final grams = List<double>.filled(weeks, 0);
  for (final j in jobs) {
    for (var i = weeks - 1; i >= 0; i--) {
      if (!j.start.isBefore(starts[i])) {
        grams[i] += filamentGrams(j.filament,
            diameter: settings.number('filamentDiameter', 1.75),
            density: settings.number('filamentDensity', 1.24));
        break;
      }
    }
  }
  return [for (var i = 0; i < weeks; i++) (starts[i], grams[i])];
}

double jobCost(PrintJob j) {
  final grams = filamentGrams(j.filament,
      diameter: settings.number('filamentDiameter', 1.75),
      density: settings.number('filamentDensity', 1.24));
  final material = grams / 1000 * settings.pricePerKg(j.material);
  final energy = j.duration / 3600 *
      settings.number('printerWatts', 350) / 1000 *
      settings.number('kwhPrice', 0.30);
  return material + energy;
}

/// Price per kg for a job printed from [spools]: their average.
/// ponytail: averaged, not weighted by how much each spool gave.
double? spoolPrice(List<Spool> spools) {
  final p = spools.map((s) => s.pricePerKg).nonNulls.toList();
  return p.isEmpty ? null : p.reduce((a, b) => a + b) / p.length;
}

String money(double v) => '${settings.text('currency', '\$')}${v.toStringAsFixed(2)}';

String _csvCell(Object? v) {
  var s = '${v ?? ''}';
  // A cell starting with = + - @ runs as a formula in spreadsheets.
  if (v is String && s.startsWith(RegExp(r'[=+\-@]'))) s = "'$s";
  return s.contains(RegExp('[",\r\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
}

/// Sort orders for the History list (key: menu label).
const historySorts = {
  'newest': 'Newest first',
  'oldest': 'Oldest first',
  'longest': 'Longest first',
  'shortest': 'Shortest first',
  'filament': 'Most filament',
  'cost': 'Most expensive',
  'name': 'By name',
};

/// Sorts [jobs] in place by one of [historySorts]' keys.
void sortJobs(List<PrintJob> jobs, String by) {
  // Each job's cost once (five settings reads each), not once per comparison.
  final cost = by == 'cost' ? {for (final j in jobs) j: jobCost(j)} : const <PrintJob, double>{};
  final c = switch (by) {
    'oldest' => (PrintJob a, PrintJob b) => a.start.compareTo(b.start),
    'longest' => (PrintJob a, PrintJob b) => b.duration.compareTo(a.duration),
    'shortest' => (PrintJob a, PrintJob b) => a.duration.compareTo(b.duration),
    'filament' => (PrintJob a, PrintJob b) => b.filament.compareTo(a.filament),
    'cost' => (PrintJob a, PrintJob b) => cost[b]!.compareTo(cost[a]!),
    'name' => (PrintJob a, PrintJob b) =>
        a.filename.split('/').last.toLowerCase().compareTo(b.filename.split('/').last.toLowerCase()),
    _ => (PrintJob a, PrintJob b) => b.start.compareTo(a.start),
  };
  jobs.sort(c);
}

/// The file printed most often and how many times, or null.
(String, int)? mostPrinted(List<PrintJob> jobs) {
  final n = <String, int>{};
  for (final j in jobs) {
    n[j.filename] = (n[j.filename] ?? 0) + 1;
  }
  if (n.isEmpty) return null;
  final best = n.entries.reduce((a, b) => b.value > a.value ? b : a);
  return (best.key, best.value);
}

/// The weekday with the most prints started, or null with fewer than 5 prints.
String? busiestDay(List<PrintJob> jobs) {
  if (jobs.length < 5) return null;
  final n = List<int>.filled(7, 0);
  for (final j in jobs) {
    n[j.start.weekday - 1]++;
  }
  var best = 0;
  for (var i = 1; i < 7; i++) {
    if (n[i] > n[best]) best = i;
  }
  return const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][best];
}

/// Ended badly: anything but completed, cancelled or still running
/// (error, klippy_shutdown, klippy_disconnected, interrupted, server_exit).
bool endedBadly(PrintJob j) => !const {'completed', 'cancelled', 'in_progress'}.contains(j.status);

/// "2026-02-03T18:42:00+04:00": local time with its offset, so a
/// spreadsheet elsewhere reads the right moment.
String isoWithOffset(DateTime t) {
  final o = t.timeZoneOffset;
  final sign = o.isNegative ? '-' : '+';
  final h = o.inHours.abs().toString().padLeft(2, '0'), m = (o.inMinutes.abs() % 60).toString().padLeft(2, '0');
  return '${t.toIso8601String().split('.').first}$sign$h:$m';
}

/// Grams for [mm] of filament with your diameter and density settings (the
/// same everywhere: printer page, History, alerts).
double gramsUsed(double mm) => filamentGrams(mm,
    diameter: settings.number('filamentDiameter', 1.75), density: settings.number('filamentDensity', 1.24));

double _grams(PrintJob j) => gramsUsed(j.filament);

/// History as JSON (a list of jobs with the same fields as the CSV).
String historyJson(List<PrintJob> jobs,
        {(int?, String) Function(PrintJob)? notes, String? Function(PrintJob)? reason, String? printer}) =>
    const JsonEncoder.withIndent('  ').convert([
      for (final j in jobs)
        {
          'file': j.filename,
          'status': j.status,
          'started': isoWithOffset(j.start),
          'duration_s': j.duration.round(),
          'filament_mm': j.filament.round(),
          'filament_g': double.parse(_grams(j).toStringAsFixed(1)),
          'material': j.material,
          'est_cost': double.parse(jobCost(j).toStringAsFixed(2)),
          if (notes != null) ...{'rating': notes(j).$1, 'note': notes(j).$2},
          'estimate_s': j.estimate?.round(),
          if (reason != null) 'reason': reason(j),
          'printer': ?printer,
        },
    ]);

/// History as CSV (one row per job).
/// [notes] gives a job's rating (1-5 or null) and note, when known.
String historyCsv(List<PrintJob> jobs,
    {(int?, String) Function(PrintJob)? notes, String? Function(PrintJob)? reason, String printer = ''}) {
  final rows = [
    ['file', 'status', 'started', 'duration_s', 'filament_mm', 'filament_g', 'material', 'est_cost', 'rating', 'note', 'estimate_s', 'reason', 'printer'],
    for (final j in jobs)
      [
        j.filename,
        j.status,
        isoWithOffset(j.start),
        j.duration.round(),
        j.filament.round(),
        _grams(j).toStringAsFixed(1),
        j.material ?? '',
        jobCost(j).toStringAsFixed(2),
        if (notes != null) ...[notes(j).$1 ?? '', notes(j).$2] else ...['', ''],
        j.estimate?.round() ?? '',
        reason?.call(j) ?? '',
        printer,
      ],
  ];
  return '${rows.map((r) => r.map(_csvCell).join(',')).join('\n')}\n';
}

class HistoryTab extends StatefulWidget {
  final MoonrakerClient client;
  const HistoryTab({super.key, required this.client});
  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  StreamSubscription<PrinterStatus>? _sub;
  String? _lastState;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  Timer? _typing;
  final _list = ScrollController();

  /// Ctrl/Cmd+F: to the top and into the search box.
  void _focusSearch() {
    if (_list.hasClients) _list.jumpTo(0);
    WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocus.requestFocus());
  }
  List<PrintJob>? _jobs;
  HistoryTotals? _totals;
  String? _error;
  // The status filter, time span and sort are remembered per printer.
  String get _pk => '${widget.client.host}:${widget.client.port}';
  late String _filter = const {'all', 'completed', 'cancelled', 'failed'}.contains(settings.text('histFilter.$_pk'))
      ? settings.text('histFilter.$_pk')
      : 'all';
  String _query = '', _material = '';
  late int _days = settings.number('histDays.$_pk', 0).round(); // 0 = all time
  late String _sort = historySorts.containsKey(settings.text('histSort.$_pk')) ? settings.text('histSort.$_pk') : 'newest';
  bool _notesOnly = false, _goodOnly = false;
  // A month or week picked by tapping a chart bar: [start, end) and its name.
  (DateTime, DateTime, String)? _span;

  void _pickSpan(DateTime a, DateTime b, String name) =>
      setState(() => _span = _span?.$1 == a && _span?.$2 == b ? null : (a, b, name));

  @override
  void initState() {
    super.initState();
    _jobs = widget.client.lastHistory?.$1;
    _totals = widget.client.lastHistory?.$2;
    _load();
    // A print starting or ending shows up here without pulling to refresh.
    _sub = widget.client.stream.listen((s) {
      final was = _lastState;
      _lastState = s.state;
      if (was != null && was != s.state && const {'printing', 'complete', 'cancelled', 'error'}.contains(s.state)) _load();
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _search.dispose();
    _searchFocus.dispose();
    _typing?.cancel();
    _list.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() => _error = null);
    try {
      final (jobs, totals) = await widget.client.historyAndTotals();
      if (!mounted) return;
      setState(() {
        _jobs = jobs;
        _totals = totals;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  List<PrintJob>? _shown;

  (int?, String) _notesOf(PrintJob j) {
    final r = settings.number('rating.$_pk.${jobKey(j)}', 0).round();
    return (r > 0 ? r : null, settings.text('jobNote.$_pk.${jobKey(j)}'));
  }

  /// The reason you picked for a failed or cancelled print, if any.
  String? _reasonOf(PrintJob j) {
    try {
      final m = jsonDecode(settings.text('failReasons.$_pk', '{}'));
      return m is Map ? m[jobKey(j)] as String? : null;
    } catch (_) {
      return null;
    }
  }

  /// This printer's name in your list, for the export.
  String? get _printerName {
    for (final x in settings.strings('printers')) {
      try {
        final p = Printer.fromJson(jsonDecode(x));
        if ('${p.host}:${p.port}' == _pk) return p.name;
      } catch (_) {}
    }
    return null;
  }

  void _clearFilters() => setState(() {
        settings.setText('histFilter.$_pk', 'all');
        settings.setNumber('histDays.$_pk', 0);
        _filter = 'all';
        _days = 0;
        _notesOnly = false;
        _goodOnly = false;
        _material = '';
        _span = null;
        _search.clear(); _typing?.cancel(); // a search still waiting mustn't come back
        _query = '';
      });

  Future<void> _export() async {
    final jobs = _shown ?? _jobs;
    if (jobs == null) return;
    // CSV for spreadsheets, JSON for scripts and other apps.
    final json = await showModalBottomSheet<bool>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text('Export ${jobs.length} print${jobs.length == 1 ? '' : 's'} as…')),
          ListTile(leading: const Icon(Icons.table_chart_outlined), title: const Text('CSV (spreadsheets)'), onTap: () => Navigator.pop(ctx, false)),
          ListTile(leading: const Icon(Icons.data_object_rounded), title: const Text('JSON'), onTap: () => Navigator.pop(ctx, true)),
        ]),
      ),
    );
    if (json == null || !mounted) return;
    try {
      final saved = await FilePicker.saveFile(
        // Which printer it came from, in the file name.
        fileName: 'print-history-${widget.client.host.replaceAll(RegExp(r'[^\w.-]'), '_')}-${fmtDate(DateTime.now())}.${json ? 'json' : 'csv'}',
        // Your ratings and notes go along.
        // CSV starts with a byte-order mark so Excel reads accented names right.
        bytes: Uint8List.fromList(json
            ? utf8.encode(historyJson(jobs, notes: _notesOf, reason: _reasonOf, printer: _printerName))
            : [0xEF, 0xBB, 0xBF, ...utf8.encode(historyCsv(jobs, notes: _notesOf, reason: _reasonOf, printer: _printerName ?? ''))]),
        mimeType: json ? 'application/json' : 'text/csv',
      );
      if (saved != null && mounted) toast(context, 'Exported ${jobs.length} jobs');
    } catch (e) {
      if (mounted) toast(context, 'Export failed: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    // With history already here, a failed refresh is a banner, not a blank page.
    if (_error != null && _jobs == null) {
      return StateView.error(_error!, onRetry: _load);
    }
    final jobs = _jobs;
    if (jobs == null) {
      return const Center(child: CircularProgressIndicator());
    }
    final shown = filterJobs([
      for (final j in jobs)
        if (_filter == 'all' ||
            (_filter == 'failed' ? endedBadly(j) : j.status == _filter))
          j,
    ], text: _query, material: _material, from: _days == 0 ? null : DateTime.now().subtract(Duration(days: _days)))
        .where((j) => !_notesOnly ||
            settings.text('jobNote.${widget.client.host}:${widget.client.port}.${jobKey(j)}').isNotEmpty)
        .toList();
    if (_goodOnly) {
      shown.retainWhere((j) => settings.number('rating.$_pk.${jobKey(j)}', 0) >= 4);
    }
    sortJobs(shown, _sort);
    // Notes match the search too ("which print did I note 'warped' on?").
    if (_query.trim().isNotEmpty) {
      final q = _query.trim().toLowerCase();
      final have = shown.toSet();
      for (final j in jobs) {
        if (!have.contains(j) &&
            settings.text('jobNote.${widget.client.host}:${widget.client.port}.${jobKey(j)}').toLowerCase().contains(q) &&
            (_filter == 'all' || (_filter == 'failed' ? endedBadly(j) : j.status == _filter))) {
          shown.add(j);
        }
      }
    }
    if (_span case (final a, final b, _)) shown.retainWhere((j) => !j.start.isBefore(a) && j.start.isBefore(b));
    final materials = {for (final j in jobs) ?j.material}.toList()..sort();
    // The chosen material is gone (jobs removed): don't keep filtering by it.
    if (_material.isNotEmpty && !materials.contains(_material)) _material = '';
    _shown = shown; // Export CSV saves what the filters show
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): _focusSearch,
        // Desktop: no pull-to-refresh with a mouse.
        const SingleActivator(LogicalKeyboardKey.keyR, control: true): _load,
        const SingleActivator(LogicalKeyboardKey.keyR, meta: true): _load,
        const SingleActivator(LogicalKeyboardKey.f5): _load,
        const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _focusSearch,
      },
      child: RefreshIndicator(
      onRefresh: _load,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 960),
          child: ListView.builder(
            controller: _list,
            padding: const EdgeInsets.all(16),
            itemCount: shown.length + (shown.isEmpty ? 2 : 1),
            itemBuilder: (context, i) {
              if (i > 0 && shown.isEmpty) {
                return jobs.isEmpty
                    ? const StateView.empty(Icons.history_rounded, 'No prints yet. Finished prints appear here.')
                    : StateView.empty(Icons.filter_alt_off_rounded, 'No prints match the filters',
                        action: TextButton(onPressed: _clearFilters, child: const Text('Clear filters')));
              }
              if (i > 0) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Reveal(index: i, child: _JobTile(job: shown[i - 1], client: widget.client, onChanged: _load)),
                );
              }
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Hint('Couldn\'t refresh: ${cleanError(_error!)}. Showing the last history loaded.', color: C.ink(C.warn)),
                  ),
                _StatsPanel(jobs: jobs, totals: _totals, onExport: _export, exportCount: shown.length,
                    onWeek: (w) => _pickSpan(w, DateTime(w.year, w.month, w.day + 7), 'week of ${w.day} ${_months[w.month - 1]}')),
                const SizedBox(height: 16),
                LayoutBuilder(builder: (context, c) {
                  final monthly = _MonthlyPanel(
                      jobs: jobs, onMonth: (m) => _pickSpan(m, DateTime(m.year, m.month + 1), '${_months[m.month - 1]} ${m.year}'));
                  final materials = _MaterialsPanel(
                      jobs: jobs,
                      selected: _material,
                      onPick: (m) => setState(() => _material = _material == m ? '' : m));
                  if (c.maxWidth < 700) {
                    return Column(children: [monthly, const SizedBox(height: 16), materials]);
                  }
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(flex: 3, child: monthly),
                    const SizedBox(width: 16),
                    Expanded(flex: 2, child: materials),
                  ]);
                }),
                const SizedBox(height: 16),
                if (_span case (_, _, final name))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InputChip(
                        avatar: const Icon(Icons.date_range_rounded, size: 16),
                        label: Text('Only $name'),
                        tooltip: 'Picked from the chart. Tap × to show all dates',
                        onDeleted: () => setState(() => _span = null),
                      ),
                    ),
                  ),
                Wrap(spacing: 8, children: [
                  for (final (key, label) in const [
                    ('all', 'All'),
                    ('completed', 'Completed'),
                    ('cancelled', 'Cancelled'),
                    ('failed', 'Failed'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _filter == key,
                      onSelected: (_) {
                        settings.setText('histFilter.$_pk', key);
                        setState(() => _filter = key);
                      },
                    ),
                ]),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  for (final (d, label) in const [(0, 'All time'), (7, '7 days'), (30, '30 days'), (90, '90 days')])
                    ChoiceChip(
                        label: Text(label),
                        selected: _days == d,
                        onSelected: (_) {
                          settings.setNumber('histDays.$_pk', d.toDouble());
                          setState(() => _days = d);
                        }),
                  FilterChip(
                    avatar: const Icon(Icons.edit_note_rounded, size: 16),
                    label: const Text('With notes'),
                    selected: _notesOnly,
                    onSelected: (v) => setState(() => _notesOnly = v),
                  ),
                  FilterChip(
                    avatar: const Icon(Icons.star_rounded, size: 16),
                    label: const Text('Rated 4+'),
                    tooltip: 'Prints you rated 4 or 5 stars',
                    selected: _goodOnly,
                    onSelected: (v) => setState(() => _goodOnly = v),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Sort prints',
                    initialValue: _sort,
                    onSelected: (v) {
                      settings.setText('histSort.$_pk', v);
                      setState(() => _sort = v);
                    },
                    itemBuilder: (_) => [
                      for (final e in historySorts.entries) PopupMenuItem(value: e.key, child: Text(e.value)),
                    ],
                    child: Chip(avatar: const Icon(Icons.sort_rounded, size: 16), label: Text(historySorts[_sort]!)),
                  ),
                  if (materials.length > 1)
                    DropdownButton<String>(
                      value: _material,
                      underline: const SizedBox(),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('Any material')),
                        for (final m in materials) DropdownMenuItem(value: m, child: Text(m)),
                      ],
                      onChanged: (v) => setState(() => _material = v ?? ''),
                    ),
                ]),
                const SizedBox(height: 8),
                CallbackShortcuts(
                  // Esc clears the search.
                  // (Only with something typed: an empty box lets Esc go back.)
                  bindings: {
                    if (_query.isNotEmpty)
                      const SingleActivator(LogicalKeyboardKey.escape): () => setState(() {
                            _search.clear(); _typing?.cancel(); // a search still waiting mustn't come back
                            _query = '';
                          }),
                  },
                  child: TextField(
                  controller: _search,
                  focusNode: _searchFocus,
                  decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Search prints, notes and materials',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close_rounded, size: 18),
                              onPressed: () => setState(() {
                                _search.clear(); _typing?.cancel(); // a search still waiting mustn't come back
                                _query = '';
                              }),
                            )),
                  // Filtering thousands of prints on every key is slow: wait for a pause in typing.
                  onChanged: (v) {
                    _typing?.cancel();
                    _typing = Timer(const Duration(milliseconds: 150), () {
                      if (mounted) setState(() => _query = v);
                    });
                  },
                ),
                ),
                // Clean out the failures in one go (the files stay).
                if (_filter == 'failed' && shown.where((j) => j.id != null).length > 1)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () async {
                        final ids = [for (final j in shown) ?j.id];
                        if (!await confirm(context, 'Remove ${ids.length} failed prints from history?',
                                message: 'Only the history entries go; the files stay. This can\'t be undone.',
                                action: 'Remove',
                                danger: true) ||
                            !context.mounted) {
                          return;
                        }
                        await run(context, () async {
                          for (final id in ids) {
                            await widget.client.deleteJob(id);
                          }
                        }, done: 'Removed ${ids.length} from history');
                        _load();
                      },
                      icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                      label: Text('Remove these ${shown.where((j) => j.id != null).length} from history'),
                    ),
                  ),
                if (shown.length != jobs.length)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                        '${shown.length} of ${jobs.length} prints · ${fmtDuration(shown.fold<double>(0, (a, j) => a + j.duration))} · '
                        '${money(shown.fold<double>(0, (a, j) => a + jobCost(j)))}',
                        style: T.small.copyWith(color: C.muted)),
                  ),
                const SizedBox(height: 12),
              ]);
            },
          ),
        ),
      ),
    ),
    );
  }
}

class _StatsPanel extends StatelessWidget {
  final List<PrintJob> jobs;
  final HistoryTotals? totals;
  final VoidCallback onExport;
  final int exportCount;
  final ValueChanged<DateTime>? onWeek; // tap a week's bar to show only that week
  const _StatsPanel({required this.jobs, required this.totals, required this.onExport, required this.exportCount, this.onWeek});

  @override
  Widget build(BuildContext context) {
    // Same rule as Workshop (interrupted prints don't count either way).
    final finished = jobs.where((j) => j.status != 'in_progress' && j.status != 'interrupted');
    final rate = finished.isEmpty ? '—' : '${(successRate(jobs) * 100).round()}%';
    final filament = jobs.fold<double>(0, (a, j) => a + j.filament);
    final grams = filamentGrams(filament,
        diameter: settings.number('filamentDiameter', 1.75),
        density: settings.number('filamentDensity', 1.24));
    final cost = jobs.fold<double>(0, (a, j) => a + jobCost(j));
    final hours = jobs.fold<double>(0, (a, j) => a + j.duration);
    return Panel(
      title: 'All time',
      icon: Icons.insights_rounded,
      trailing: TextButton.icon(
        onPressed: jobs.isEmpty ? null : onExport,
        icon: const Icon(Icons.download_rounded, size: 18),
        // Says how many: the export follows the filters below.
        label: Text(exportCount == jobs.length ? 'Export CSV' : 'Export $exportCount'),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
       Wrap(spacing: 28, runSpacing: 14, children: [
        StatTile(label: 'Prints', value: '${totals?.jobs ?? jobs.length}'),
        StatTile(label: 'Success rate', value: rate),
        StatTile(label: 'Print time', value: fmtDuration(totals?.printTime ?? hours)),
        StatTile(label: 'Filament', value: '${fmtFilament(filament)} · ${(grams / 1000).toStringAsFixed(2)} kg'),
        StatTile(label: 'Est. cost', value: money(cost)),
        if (jobs.isNotEmpty) StatTile(label: 'Per print', value: money(cost / jobs.length)),
        if (rateBy(jobs, (j) => j.material).where((r) => r.$1 != 'Unknown').firstOrNull case final top?)
          StatTile(label: 'Most used', value: '${top.$1} (${top.$3})'),
        if (mostPrinted(jobs) case (final f, final n) when n > 1)
          StatTile(label: 'Printed most', value: '${f.split('/').last} ($n×)'),
        if (jobs.where((j) => j.start.year == DateTime.now().year && j.start.month == DateTime.now().month).toList()
            case final m when m.isNotEmpty)
          StatTile(label: 'This month', value: '${m.length} · ${fmtDuration(m.fold<double>(0, (a, j) => a + j.duration))}'),
        if (hours > 0) StatTile(label: 'Per print hour', value: money(cost / (hours / 3600))),
        StatTile(label: 'Longest', value: fmtDuration(totals?.longest)),
        if (jobs.isNotEmpty) StatTile(label: 'Average print', value: fmtDuration(hours / jobs.length)),
        if (jobs.where((j) => endedBadly(j) && DateTime.now().difference(j.start).inDays < 30).length case final n when n > 0)
          StatTile(label: 'Failed (30 days)', value: '$n'),
        if (busiestDay(jobs) case final d?) StatTile(label: 'Busiest day', value: d),
       ]),
       const SizedBox(height: 18),
       Text('Filament per week (g)', style: TextStyle(color: C.muted, fontSize: 12)),
       const SizedBox(height: 6),
       LayoutBuilder(builder: (_, box) {
         final weeks = gramsPerWeek(jobs, DateTime.now());
         // Phones: just the day, so the labels fit under the bars.
         final narrow = box.maxWidth < 420;
         return BarChart(
           values: [for (final w in weeks) w.$2],
           labels: [for (final w in weeks) narrow ? '${w.$1.day}' : '${w.$1.day}/${w.$1.month}'],
           // The title already says grams; phones drop the unit so the numbers fit.
           format: (v) => narrow ? '${v.round()}' : '${v.round()} g',
           onTap: onWeek == null ? null : (i) => onWeek!(weeks[i].$1),
         );
       }),
      ]),
    );
  }
}

class _MonthlyPanel extends StatelessWidget {
  final List<PrintJob> jobs;
  final ValueChanged<DateTime>? onMonth; // tap a month's bar to show only that month
  const _MonthlyPanel({required this.jobs, this.onMonth});

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final buckets = List<double>.filled(12, 0);
    final labels = <String>[];
    final starts = <DateTime>[];
    for (var i = 11; i >= 0; i--) {
      final m = DateTime(now.year, now.month - i);
      starts.add(m);
      labels.add(_months[m.month - 1]);
    }
    for (final j in jobs) {
      final ago = (now.year - j.start.year) * 12 + now.month - j.start.month;
      if (ago >= 0 && ago < 12) buckets[11 - ago]++;
    }
    return Panel(
      title: 'Prints per month',
      icon: Icons.bar_chart_rounded,
      // Phones: one letter per month so twelve labels fit.
      child: LayoutBuilder(
        builder: (_, box) => BarChart(
            values: buckets,
            labels: [for (final l in labels) box.maxWidth < 420 ? l.substring(0, 1) : l],
            onTap: onMonth == null ? null : (i) => onMonth!(starts[i])),
      ),
    );
  }
}

class _MaterialsPanel extends StatelessWidget {
  final List<PrintJob> jobs;
  final String selected;
  final ValueChanged<String>? onPick; // tap a row to show only that material
  const _MaterialsPanel({required this.jobs, this.selected = '', this.onPick});

  @override
  Widget build(BuildContext context) {
    final byMat = <String, (int, int)>{};
    for (final j in jobs) {
      final k = j.material ?? 'Not recorded';
      final (n, ok) = byMat[k] ?? (0, 0);
      byMat[k] = (n + 1, ok + (j.status == 'completed' ? 1 : 0));
    }
    final rows = byMat.entries.toList()..sort((a, b) => b.value.$1.compareTo(a.value.$1));
    return Panel(
      title: 'By material',
      icon: Icons.category_outlined,
      child: Column(children: [
        for (final e in rows.take(8))
          InkWell(
            borderRadius: BorderRadius.circular(R.sm),
            onTap: onPick == null || e.key == 'Not recorded' ? null : () => onPick!(e.key),
            child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(children: [
              SizedBox(
                  width: 80,
                  child: Text(e.key,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w700, color: selected == e.key ? C.ink(C.accent) : null))),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: e.value.$1 / jobs.length,
                    minHeight: 8,
                    backgroundColor: C.surfaceHi,
                  ),
                ),
              ),
              SizedBox(
                width: 92,
                child: Text(
                  '${e.value.$1} · ${(e.value.$2 * 100 / e.value.$1).round()}% ok',
                  textAlign: TextAlign.end,
                  style: TextStyle(color: C.muted, fontSize: 12),
                ),
              ),
            ]),
          )),
      ]),
    );
  }
}

class _JobTile extends StatelessWidget {
  final PrintJob job;
  final MoonrakerClient client;
  final VoidCallback? onChanged;
  const _JobTile({required this.job, required this.client, this.onChanged});

  static final _opening = <String>{}; // a double tap opens one dialog, not two

  /// Pictures the home bridge took at the first layer and the end.
  Future<void> _pictures(BuildContext context) async {
    final key = jobKey(job);
    if (!_opening.add(key)) return;
    try {
    // Opens at once with what's known; the pictures and spools load inside
    // (over the network: slow from away, never when the printer is off).
    final extras = () async {
      try {
        final files = snapshotsFor(job, await client.snapshotFiles().catchError((_) => <String>[]));
        final spools = job.spoolIds.isEmpty
            ? <Spool>[]
            : (await client.spools().catchError((_) => <Spool>[])).where((s) => job.spoolIds.contains(s.id)).toList();
        return (files, spools);
      } catch (_) {
        return (<String>[], <Spool>[]); // something odd came back: show the details without them
      }
    }();
    final grams = filamentGrams(job.filament,
        diameter: settings.number('filamentDiameter', 1.75),
        density: settings.number('filamentDensity', 1.24));
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(job.filename.split('/').last, overflow: TextOverflow.ellipsis),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // The print at a glance.
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: 24, runSpacing: 12, children: [
                  StatTile(label: 'Status', value: switch (job.status) {
                    'completed' => 'Finished',
                    'cancelled' => 'Cancelled',
                    'in_progress' => 'Printing',
                    final s => s.replaceAll('_', ' '),
                  }),
                  StatTile(label: 'Started', value: fmtDateTime(job.start)),
                  if (job.status != 'in_progress' && job.duration > 0)
                    StatTile(label: 'Ended about', value: fmtTime(job.start.add(Duration(seconds: job.duration.round())))),
                  StatTile(label: 'Print time', value: fmtDuration(job.duration)),
                  if ((job.estimate ?? 0) > 0) StatTile(label: 'Slicer said', value: fmtDuration(job.estimate)),
                  StatTile(label: 'Filament', value: fmtFilament(job.filament)),
                  StatTile(label: 'Cost', value: money(jobCost(job))),
                  if (job.material != null) StatTile(label: 'Material', value: job.material!),
                  // This file's record on this printer.
                  if (fileRecord(client.lastHistory?.$1 ?? const [], job.filename) case (final n, final ok, _) when n > 1)
                    StatTile(label: 'This file', value: '$n prints, $ok finished'),
                ]),
              ),
              const SizedBox(height: 8),
              // The note on this print (also set from the printer page while printing).
              StatefulBuilder(builder: (ctx, set) {
                final k = 'jobNote.${client.host}:${client.port}.${jobKey(job)}';
                final note = settings.text(k);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.edit_note_rounded),
                  title: Text(note.isEmpty ? 'Add a note' : note),
                  subtitle: note.isEmpty ? const Text('What you changed, what went wrong…') : null,
                  onTap: () async {
                    final t = await askText(ctx, 'Note on this print', initial: note, action: 'Save');
                    if (t != null) set(() => settings.setText(k, t));
                  },
                );
              }),
              const SizedBox(height: 8),
              StatefulBuilder(builder: (ctx, set) {
                // How it came out, 1–5 (Workshop averages them).
                final k = 'rating.${client.host}:${client.port}.${jobKey(job)}';
                final r = settings.number(k, 0).round();
                return Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
                  const Text('How did it turn out?  '),
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      tooltip: '$i of 5',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(i <= r ? Icons.star_rounded : Icons.star_outline_rounded, color: i <= r ? C.warn : C.muted),
                      onPressed: () => set(() => settings.setNumber(k, i == r ? 0 : i.toDouble())),
                    ),
                ]);
              }),
              StatefulBuilder(builder: (ctx, set) {
                final k = 'jobNote.${client.host}:${client.port}.${jobKey(job)}';
                final note = settings.text(k);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.edit_note_rounded),
                  title: Text(note.isEmpty ? 'Add a note' : note),
                  onTap: () async {
                    final t = await askText(ctx, 'Note', initial: note, action: 'Save');
                    if (t != null) set(() => settings.setText(k, t));
                  },
                );
              }),
              if (jobFailed(job) || job.status == 'cancelled')
                StatefulBuilder(builder: (ctx, set) {
                  final k = 'failReasons.${client.host}:${client.port}';
                  final m = Map<String, dynamic>.from(jsonDecode(settings.text(k, '{}')) as Map);
                  // Phones: the reasons are long, so the menu takes the room it has.
                  return Row(children: [
                    const Text('Why did it stop?'),
                    const SizedBox(width: 12),
                    Expanded(
                        child: DropdownButton<String>(
                      isExpanded: true,
                      value: m[jobKey(job)] as String?,
                      hint: const Text('Pick a reason', overflow: TextOverflow.ellipsis),
                      items: [for (final r in failureReasons) DropdownMenuItem(value: r, child: Text(r, overflow: TextOverflow.ellipsis))],
                      onChanged: (v) => set(() {
                        m[jobKey(job)] = v;
                        settings.setText(k, jsonEncode(m));
                      }),
                    ),
                    ),
                  ]);
                }),
              FutureBuilder<(List<String>, List<Spool>)>(
                future: extras,
                builder: (ctx, x) {
                  if (!x.hasData) {
                    return const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator());
                  }
                  final (files, spools) = x.data!;
                  final price = spoolPrice(spools);
                  return Column(mainAxisSize: MainAxisSize.min, children: [
                    if (files.isEmpty && spools.isEmpty)
                      Text('No pictures for this print (the home bridge takes them when it has a camera).',
                          style: TextStyle(color: C.muted)),
                    for (final s in spools)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: CircleAvatar(radius: 12, backgroundColor: s.color == null ? C.border : Color(s.color!)),
                        title: Text(s.name.isEmpty ? 'Spool ${s.id}' : s.name),
                        subtitle: Text('Spool used${s.remaining == null ? '' : ' · ${s.remaining!.round()} g left now'}'),
                      ),
                    if (price != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Text('Filament cost: ${money(grams / 1000 * price)} '
                            '(spool price, about ${grams.toStringAsFixed(0)} g)'),
                      ),
                    for (final f in files)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Column(children: [
                          FutureBuilder<Uint8List>(
                            future: client.snapshotBytes(f),
                            builder: (_, s) => s.hasData
                                ? GestureDetector(
                                    onTap: () => Navigator.push(
                                        ctx,
                                        MaterialPageRoute(
                                            builder: (_) => Scaffold(
                                                  backgroundColor: Colors.black,
                                                  appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
                                                  body: InteractiveViewer(maxScale: 8, child: Center(child: Image.memory(s.data!))),
                                                ))),
                                    child: ClipRRect(borderRadius: BorderRadius.circular(R.md), child: Image.memory(s.data!)),
                                  )
                                : const SizedBox(height: 160, child: Center(child: CircularProgressIndicator())),
                          ),
                          const SizedBox(height: 4),
                          Text(
                              f.endsWith('__first.jpg')
                                  ? 'First layer'
                                  : f.endsWith('__end.jpg')
                                      ? 'End'
                                      : 'During the print',
                              style: TextStyle(color: C.muted)),
                        ]),
                      ),
                  ]);
                },
              ),
            ]),
          ),
        ),
        actions: [
          if (job.exists && settings.strings('printers').length > 1)
            TextButton.icon(
              onPressed: () async {
                final others = [
                  for (final x in settings.strings('printers')) Printer.fromJson(jsonDecode(x)),
                ].where((p) => p.host != client.host || p.port != client.port).toList();
                final to = await showDialog<Printer>(
                  context: ctx,
                  builder: (d) => SimpleDialog(title: const Text('Send this file to'), children: [
                    for (final p in others) SimpleDialogOption(onPressed: () => Navigator.pop(d, p), child: Text(p.name)),
                  ]),
                );
                if (to == null || !ctx.mounted) return;
                final name = job.filename.split('/').last;
                await run(ctx, () async => clientFor(to).upload(name, await client.download(job.filename)), done: 'Sent to ${to.name}');
              },
              icon: const Icon(Icons.send_rounded),
              label: const Text('Send to'),
            ),
          // Once the pictures are in.
          FutureBuilder<(List<String>, List<Spool>)>(
            future: extras,
            builder: (_, x) => (x.data?.$1.length ?? 0) > 2
                ? TextButton.icon(
                    onPressed: () => Navigator.push(ctx,
                        MaterialPageRoute(builder: (_) => _Slideshow(client: client, files: x.data!.$1, title: job.filename.split('/').last))),
                    icon: const Icon(Icons.slideshow_rounded),
                    label: const Text('Play'),
                  )
                : const SizedBox.shrink(),
          ),
          TextButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _summary()));
              toast(ctx, 'Copied');
            },
            icon: const Icon(Icons.copy_rounded, size: 18),
            label: const Text('Copy'),
          ),
          if (!jobOk(job) && job.status != 'in_progress')
            TextButton.icon(
              onPressed: () => HelpPage.open(ctx, tab: HelpTab.problems, client: client),
              icon: const Icon(Icons.help_outline_rounded, size: 18),
              label: const Text('What went wrong?'),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
    } finally {
      _opening.remove(key);
    }
  }

  /// One line about this print, for the clipboard.
  String _summary() => '${job.filename.split('/').last} · ${job.status} · ${fmtDateTime(job.start)} · '
      '${fmtDuration(job.duration)} · ${fmtFilament(job.filament)} · ${money(jobCost(job))}';

  String? _reason(PrintJob j) {
    try {
      final m = jsonDecode(settings.text('failReasons.${client.host}:${client.port}', '{}'));
      return m is Map ? m[jobKey(j)] as String? : null;
    } catch (_) {
      return null; // a damaged note shouldn't break the list
    }
  }

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (job.status) {
      'completed' => (Icons.check_circle_rounded, C.ink(C.bed)),
      'cancelled' => (Icons.cancel_rounded, C.muted),
      'in_progress' => (Icons.timelapse_rounded, C.ink(C.bed)),
      _ => (Icons.error_rounded, C.ink(C.danger)),
    };
    final name = job.filename.split('/').last;
    // What the icon's colour and the symbols mean, for screen readers.
    final said = switch (job.status) {
      'completed' => 'finished',
      'cancelled' => 'cancelled',
      'in_progress' => 'in progress',
      _ => 'failed',
    };
    final rating = settings.number('rating.${client.host}:${client.port}.${jobKey(job)}', 0).round();
    final note = settings.text('jobNote.${client.host}:${client.port}.${jobKey(job)}');
    return Tile(
      child: ListTile(
        onTap: () => _pictures(context),
        onLongPress: () {
          Clipboard.setData(ClipboardData(text: _summary()));
          toast(context, 'Copied');
        },
        leading: job.exists
            ? Stack(clipBehavior: Clip.none, children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(R.sm),
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: FutureBuilder<Uint8List?>(
                      future: Thumbs.of(client, job.filename),
                      builder: (_, t) => t.data == null
                          ? Icon(icon, color: color, size: 28, semanticLabel: said)
                          : Image.memory(t.data!, fit: BoxFit.cover, gaplessPlayback: true),
                    ),
                  ),
                ),
                Positioned(right: -4, bottom: -4, child: Icon(icon, color: color, size: 16, semanticLabel: said)),
              ])
            : Icon(icon, color: color, size: 28, semanticLabel: said),
        title: Text(name,
            maxLines: MediaQuery.sizeOf(context).width < 600 ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(
          [
            // The print running now: live progress.
            if (job.status == 'in_progress' && client.status.filename == job.filename && client.status.state == 'printing')
              'printing now ${(client.status.progress * 100).round()}%',
            // "3d ago, 14:20": when in the day, too.
            // (A week on, fmtAgo is the date itself: then just the time after it.)
            DateTime.now().difference(job.start).inHours < 1
                ? fmtAgo(job.start)
                : '${fmtAgo(job.start)}, ${DateTime.now().difference(job.start).inDays >= 7 ? fmtHmOnly(job.start) : fmtTime(job.start)}',
            fmtDuration(job.duration),
            fmtFilament(job.filament),
            ?job.material,
            money(jobCost(job)),
            if (jobOk(job) && (job.estimate ?? 0) > 300 && paceText(job.duration - job.estimate!) != 'on time')
              '${paceText(job.duration - job.estimate!)} than the slicer said',
            if (_reason(job) case final r?) '⚑ $r',
            if (settings.number('rating.${client.host}:${client.port}.${jobKey(job)}', 0) case final r when r > 0)
              '★' * r.round(),
            if (settings.text('jobNote.${client.host}:${client.port}.${jobKey(job)}') case final n when n.isNotEmpty) '✎ $n',
          ].join(' · '),
          semanticsLabel: [
            said,
            fmtAgo(job.start),
            'took ${fmtDuration(job.duration)}',
            if (_reason(job) case final r?) 'reason: $r',
            if (rating > 0) 'rated $rating of 5',
            if (note.isNotEmpty) 'note: $note',
          ].join(', '),
          style: TextStyle(color: C.muted, fontSize: 12),
        ),
        trailing: job.exists && MediaQuery.sizeOf(context).width < 480
            ? PopupMenuButton<String>(
                tooltip: 'Actions for $name',
                onSelected: (v) async {
                  if (v == 'queue') {
                    run(context, () => client.enqueue(job.filename), done: 'Added to the queue');
                  } else if (v == 'again') {
                    if (await confirm(context, 'Print $name again?', action: 'Print') &&
                        context.mounted && await preflight(context) && context.mounted) {
                      run(context, () => client.startPrint(job.filename), done: 'Print started');
                    }
                  } else if (v == 'remove' && context.mounted) {
                    if (await confirm(context, 'Remove $name from history?',
                            message: 'Only the history entry goes; the file stays.', action: 'Remove', danger: true) &&
                        context.mounted &&
                        await run(context, () => client.deleteJob(job.id!), done: 'Removed from history')) {
                      onChanged?.call();
                    }
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'again', child: Text('Print again')),
                  const PopupMenuItem(value: 'queue', child: Text('Add to the queue')),
                  if (job.id != null && job.status != 'in_progress')
                    const PopupMenuItem(value: 'remove', child: Text('Remove from history')),
                ],
              )
            : job.exists
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                if (job.id != null && job.status != 'in_progress')
                  IconButton(
                    tooltip: 'Remove from history',
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () async {
                      if (!await confirm(context, 'Remove $name from history?',
                              message: 'Only the history entry goes; the file stays.', action: 'Remove', danger: true) ||
                          !context.mounted) {
                        return;
                      }
                      if (await run(context, () => client.deleteJob(job.id!), done: 'Removed from history')) onChanged?.call();
                    },
                  ),
                IconButton(
                  tooltip: 'Add to the queue',
                  icon: const Icon(Icons.queue_rounded),
                  onPressed: () => run(context, () => client.enqueue(job.filename), done: 'Added to the queue'),
                ),
                IconButton(
                  tooltip: 'Print again',
                  icon: const Icon(Icons.replay_rounded),
                  onPressed: () async {
                    if (await confirm(context, 'Print $name again?', action: 'Print') &&
                        context.mounted && await preflight(context) && context.mounted) {
                      run(context, () => client.startPrint(job.filename),
                          done: 'Print started');
                    }
                  },
                ),
              ])
            : null,
      ),
    );
  }
}

/// A print's pictures one after another, like a rough timelapse.
class _Slideshow extends StatefulWidget {
  final MoonrakerClient client;
  final List<String> files;
  final String title;
  const _Slideshow({required this.client, required this.files, required this.title});
  @override
  State<_Slideshow> createState() => _SlideshowState();
}

class _SlideshowState extends State<_Slideshow> {
  final _pics = <int, Uint8List>{};
  int _i = 0, _failed = 0;
  bool _paused = false;
  int _speed = 1; // 0 slow, 1 normal, 2 fast
  int _tick = 0;
  Timer? _t;

  /// Loaded pictures in order; one that failed is skipped, not waited for.
  List<Uint8List> get _ready => [for (var i = 0; i < widget.files.length; i++) ?_pics[i]];
  bool get _done => _pics.length + _failed >= widget.files.length;

  @override
  void initState() {
    super.initState();
    for (final (i, f) in widget.files.indexed) {
      widget.client.snapshotBytes(f).then((b) {
        if (mounted) setState(() => _pics[i] = b);
      }).catchError((_) {
        if (mounted) setState(() => _failed++);
      });
    }
    _t = Timer.periodic(const Duration(milliseconds: 700), (_) {
      // 700 ms ticks: slow shows each picture for 3 ticks, normal 1, fast steps 2 at a time.
      if (!mounted || !_done || _paused || _ready.isEmpty) return;
      if (_speed == 0 && ++_tick % 3 != 0) return;
      setState(() => _i = (_i + (_speed == 2 ? 2 : 1)) % _ready.length);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text('${widget.title} · ${_ready.isEmpty ? 0 : _i % _ready.length + 1}/${_ready.length}'
              '${_failed > 0 ? ' ($_failed couldn\'t load)' : ''}'),
          actions: [
            if (_done && _ready.length > 1)
              PopupMenuButton<int>(
                tooltip: 'Speed',
                icon: const Icon(Icons.speed_rounded),
                initialValue: _speed,
                onSelected: (v) => setState(() => _speed = v),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 0, child: Text('Slow')),
                  PopupMenuItem(value: 1, child: Text('Normal')),
                  PopupMenuItem(value: 2, child: Text('Fast')),
                ],
              ),
            if (_done && _ready.length > 1)
              IconButton(
                tooltip: _paused ? 'Play' : 'Pause',
                icon: Icon(_paused ? Icons.play_arrow_rounded : Icons.pause_rounded),
                onPressed: () => setState(() => _paused = !_paused),
              ),
          ],
        ),
        body: Center(
          child: !_done
              ? Text('Loading ${_pics.length} of ${widget.files.length} pictures…', style: const TextStyle(color: Colors.white70))
              : _ready.isEmpty
                  ? const Text('None of the pictures could be loaded.', style: TextStyle(color: Colors.white70))
                  : GestureDetector(
                      // Tap to step through by hand.
                      onTap: () => setState(() {
                        _paused = true;
                        _i = (_i + 1) % _ready.length;
                      }),
                      child: Image.memory(_ready[_i % _ready.length], gaplessPlayback: true, fit: BoxFit.contain),
                    ),
        ),
      );
}
