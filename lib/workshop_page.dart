import 'dart:convert';

import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'charts.dart';
import 'insights.dart';
import 'moonraker.dart';
import 'settings.dart';
import 'tools_materials.dart' show findMaterial, metresOf;
import 'tools_reference.dart' show problemSearchFor;
import 'core_help_page.dart' show HelpPage, HelpTab;
import 'ui.dart';

/// Workshop: stats, records, maintenance log, parts, filament inventory and
/// notes for one printer. Everything here only reads the printer; nothing is
/// sent to it.
class WorkshopPage extends StatefulWidget {
  final MoonrakerClient client;
  final Printer printer;
  final int initialTab; // 0 Stats, 1 Maintenance, 2 Filament, 3 Notes, 4 Quote
  const WorkshopPage({super.key, required this.client, required this.printer, this.initialTab = 0});
  @override
  State<WorkshopPage> createState() => _WorkshopPageState();
}

class _WorkshopPageState extends State<WorkshopPage> {
  List<PrintJob>? _jobs;
  List<Spool>? _spools;
  String? _error;
  String get _k => widget.printer.key;
  String _noteFind = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final jobs = await widget.client.allHistory();
      List<Spool>? spools;
      try {
        if (await widget.client.hasSpoolman()) spools = await widget.client.spools();
      } catch (_) {}
      if (mounted) setState(() => (_jobs = jobs, _spools = spools, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 5,
    initialIndex: widget.initialTab,
    child: Scaffold(
      appBar: AppBar(
        title: Text('Workshop · ${widget.printer.name}'),
        bottom: const TabBar(
          isScrollable: true,
          tabs: [
            Tab(text: 'Stats'),
            Tab(text: 'Maintenance'),
            Tab(text: 'Filament'),
            Tab(text: 'Notes'),
            Tab(text: 'Quote'),
          ],
        ),
      ),
      // Quote and Calculators work without the printer; the history
      // tabs wait for it (or say why it can't be reached).
      body: TabBarView(
        children: [
          for (final tab in [_stats, _maintenance, _filament, _notes])
            _error != null
                ? ListView(
                    children: [
                      const SizedBox(height: 48),
                      StateView.error(_error!, onRetry: _load),
                      Text(
                        'Quote still works.',
                        textAlign: TextAlign.center,
                        style: T.small.copyWith(color: C.muted),
                      ),
                    ],
                  )
                : _jobs == null
                ? const Center(child: CircularProgressIndicator())
                : _list(tab()),
          _QuoteTab(client: widget.client),
        ],
      ),
    ),
  );

  Widget _list(List<Widget> w) => RefreshIndicator(
    onRefresh: _load,
    child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final (i, x) in w.indexed) ...[if (i > 0) const SizedBox(height: 12), Reveal(index: i, child: x)],
      ],
    ),
  );

  /// Extra stats: success by length, start time and weekday; the typical
  /// print; this month against last; what failures cost; gaps and pace.
  List<Widget> _moreStats(List<PrintJob> jobs) {
    final density = settings.number('filamentDensity', 1.24);
    final cur = settings.text('currency', r'$');
    String pct(double v) => '${(v * 100).round()}%';
    Widget rates(String title, IconData icon, List<(String, int, double)> rows, String hint) => Panel(
      title: title,
      icon: icon,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          BarChart(
            values: [for (final r in rows) r.$3 * 100],
            labels: [for (final r in rows) r.$1],
            format: (v) => '${v.round()}%',
          ),
          const SizedBox(height: 4),
          Text(
            '$hint ${[for (final r in rows) '${r.$1}: ${r.$2} prints'].join(' · ')}',
            style: T.caption.copyWith(color: C.muted),
          ),
        ],
      ),
    );
    final byLength = durationBuckets(jobs), byTime = rateByStartTime(jobs), byDay = rateByWeekday(jobs);
    final (n0, h0, kg0) = monthTotals(jobs);
    final (n1, h1, kg1) = monthTotals(jobs, offset: 1);
    final (lostH, lostG) = failureWaste(jobs, density: density);
    final gap = longestGap(jobs), failed = mostFailed(jobs), busiest = busiestMonth(jobs);
    final (py, hy, ky) = yearPace(jobs, density: density);
    final med = medianDuration(jobs);
    final done = [
      for (final j in jobs)
        if (jobOk(j)) j,
    ];
    final series = monthlySeries(jobs, density: density);
    Widget trend(String title, IconData icon, List<double> v, String Function(double) f, Color c) => Panel(
      title: title,
      icon: icon,
      child: BarChart(values: v, labels: [for (final m in series) m.$1], format: f, color: c),
    );
    return [
      if (series.any((m) => m.$2 > 0)) ...[
        trend(
          'Prints per month',
          Icons.bar_chart_rounded,
          [for (final m in series) m.$2.toDouble()],
          (v) => '${v.round()}',
          C.accent,
        ),
        trend(
          'Print hours per month',
          Icons.schedule_rounded,
          [for (final m in series) m.$3],
          (v) => '${v.round()}',
          C.bed,
        ),
        trend(
          'Filament per month',
          Icons.cable_rounded,
          [for (final m in series) m.$4],
          (v) => v.toStringAsFixed(1),
          C.hot,
        ),
      ],
      if (byLength.length >= 2)
        rates('Success by print length', Icons.hourglass_bottom_rounded, byLength, 'Long prints fail more often?'),
      if (byTime.length >= 2) rates('Success by start time', Icons.schedule_rounded, byTime, 'When prints started.'),
      if (byDay.length >= 2) rates('Success by weekday', Icons.calendar_view_week_rounded, byDay, ''),
      Panel(
        title: 'The typical print',
        icon: Icons.straighten_rounded,
        child: Column(
          children: [
            if (med != null) _row('Median length', fmtDuration(med)),
            if (done.isNotEmpty)
              _row(
                'Average filament',
                '${(done.fold(0.0, (a, j) => a + gramsFromMm(j.filament, density)) / done.length).round()} g',
              ),
            if (busiest != null) _row('Busiest month', '${busiest.$1} · ${busiest.$2} prints'),
            if (averageCost(
                  jobs,
                  pricePerKg: settings.number('filamentPrice', 20),
                  watts: settings.number('printerWatts', 350),
                  pricePerKwh: settings.number('kwhPrice', 0.30),
                  density: density,
                )
                case final c?)
              _row('Average cost of a print', '$cur${c.toStringAsFixed(2)}'),
            _row('Printing in the last 30 days', pct(utilisation(jobs))),
            if (gap != null) _row('Longest break', '${gap.$2.inDays} days from ${fmtDate(gap.$1)}'),
          ],
        ),
      ),
      Panel(
        title: 'This month against last',
        icon: Icons.compare_arrows_rounded,
        child: Column(
          children: [
            _row('Prints', '$n0 vs $n1 · ${changeText(n0, n1)}'),
            _row('Hours', '${h0.toStringAsFixed(1)} vs ${h1.toStringAsFixed(1)} · ${changeText(h0, h1)}'),
            _row('Filament', '${kg0.toStringAsFixed(2)} vs ${kg1.toStringAsFixed(2)} kg · ${changeText(kg0, kg1)}'),
            if (yearToDate(jobs) case ((final ny, final hy0), (final ly, final hl)) when ly > 0)
              _row(
                'This year so far vs last',
                '$ny vs $ly prints · ${hy0.round()} vs ${hl.round()} h · ${changeText(ny, ly)}',
              ),
          ],
        ),
      ),
      if (estimateRatioByMaterial(jobs) case final est when est.isNotEmpty)
        Panel(
          title: 'Slicer estimates by material',
          icon: Icons.timer_outlined,
          child: Column(
            children: [
              for (final (m, r, n) in est)
                _row(
                  '$m ($n prints)',
                  (r - 1).abs() < 0.03
                      ? 'on time'
                      : '${((r - 1).abs() * 100).round()}% ${r > 1 ? 'longer' : 'shorter'}',
                ),
            ],
          ),
        ),
      if (lostH > 0 || failed != null)
        Panel(
          title: 'What failures cost',
          icon: Icons.money_off_rounded,
          child: Column(
            children: [
              _row('Print time lost', '${lostH.toStringAsFixed(1)} h'),
              _row(
                'Filament wasted',
                '${lostG.round()} g · $cur${(lostG / 1000 * settings.number('filamentPrice', 20)).toStringAsFixed(2)}',
              ),
              if (failed != null) _row('Fails most: ${failed.$1}', '${failed.$2} of ${failed.$3}', color: C.danger),
              if (failurePoints(jobs) case (final e, final m, final l) when e + m + l > 0) ...[
                _row('Where they stopped', '$e early · $m midway · $l near the end'),
                if (e * 2 > e + m + l)
                  Hint('Most stop in the first 10%: look at the first layer (bed level, Z offset, a clean plate).'),
              ],
            ],
          ),
        ),
      if (py > 0)
        Panel(
          title: 'This year at this pace',
          icon: Icons.trending_up_rounded,
          child: Column(
            children: [
              _row('Prints', '$py'),
              _row('Print hours', hy.round().toString()),
              _row('Filament', '${ky.toStringAsFixed(1)} kg'),
            ],
          ),
        ),
    ];
  }

  Widget _row(String a, String b, {Color? color}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Expanded(child: Text(a, overflow: TextOverflow.ellipsis)),
        const SizedBox(width: 12),
        // Long values (costs with a breakdown, "in about 12 days") get the
        // room they need but never push the row off a phone screen.
        Flexible(
          child: Text(
            b,
            textAlign: TextAlign.end,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: T.value.copyWith(fontSize: 14, color: color),
          ),
        ),
      ],
    ),
  );

  void _copy(String text, String what) {
    Clipboard.setData(ClipboardData(text: text));
    toast(context, '$what copied');
  }

  // ------------------------------------------------------------ stats

  Map<String, String> get _reasons => {
    for (final e in (jsonDecode(settings.text('failReasons.$_k', '{}')) as Map).entries) '${e.key}': '${e.value}',
  };

  List<Widget> _stats() {
    final jobs = _jobs!;
    if (jobs.isEmpty) return [const StateView.empty(Icons.history_rounded, 'No prints yet.')];
    final r = records(jobs);
    final hours = jobs.fold(0.0, (a, j) => a + j.duration) / 3600;
    final grams = jobs.fold(0.0, (a, j) => a + gramsFromMm(j.filament, settings.number('filamentDensity', 1.24)));
    final cur = settings.text('currency', r'$');
    String pct(double v) => '${(v * 100).round()}%';
    final days = printsPerDay(jobs);
    final reasons = reasonBreakdown(_reasons);
    final costs = monthlyCost(
      jobs,
      pricePerKg: settings.number('filamentPrice', 20),
      watts: settings.number('printerWatts', 350),
      pricePerKwh: settings.number('kwhPrice', 0.30),
    );
    return [
      RepaintBoundary(
        key: _cardKey,
        child: Panel(
          title: '${widget.printer.name} · odometer',
          icon: Icons.speed_rounded,
          child: Wrap(
            spacing: 24,
            runSpacing: 12,
            children: [
              StatTile(label: 'Prints', value: '${jobs.length}'),
              StatTile(label: 'Print hours', value: hours.toStringAsFixed(0)),
              StatTile(label: 'Filament', value: '${(grams / 1000).toStringAsFixed(2)} kg'),
              StatTile(label: 'Success', value: pct(successRate(jobs))),
              StatTile(label: 'Print days', value: '${r.printDays}'),
              StatTile(label: 'Avg print', value: fmtDuration(hours * 3600 / jobs.length)),
              StatTile(
                label: 'Energy',
                value: '${(hours * settings.number('printerWatts', 350) / 1000).toStringAsFixed(0)} kWh',
              ),
            ],
          ),
        ),
      ),
      Panel(
        title: 'This month',
        icon: Icons.compare_arrows_rounded,
        child: Builder(
          builder: (_) {
            final (n, h, kg) = monthTotals(jobs);
            final (n0, h0, kg0) = monthTotals(jobs, offset: 1);
            String d(num a, num b, String unit, [int dp = 0]) =>
                '${a.toStringAsFixed(dp)}$unit${b == 0 ? '' : ' (${a >= b ? '+' : ''}${(a - b).toStringAsFixed(dp)} vs last month)'}';
            final (wn, wh) = weekTotals(jobs);
            final (wn0, wh0) = weekTotals(jobs, offset: 1);
            return Column(
              children: [
                _row('Prints this week', '$wn${wn0 == 0 ? '' : ' (${wn >= wn0 ? '+' : ''}${wn - wn0} vs last week)'}'),
                _row(
                  'Hours this week',
                  '${wh.toStringAsFixed(0)} h${wh0 == 0 ? '' : ' (last week ${wh0.toStringAsFixed(0)} h)'}',
                ),
                _row('Prints', d(n, n0, '')),
                _row('Print hours', d(h, h0, ' h')),
                _row('Filament', d(kg, kg0, ' kg', 2)),
              ],
            );
          },
        ),
      ),
      Panel(
        title: 'Records',
        icon: Icons.emoji_events_outlined,
        child: Column(
          children: [
            if (r.longest != null) _row('Longest: ${r.longest!.filename}', fmtDuration(r.longest!.duration)),
            if (r.heaviest != null)
              _row('Heaviest: ${r.heaviest!.filename}', '${gramsFromMm(r.heaviest!.filament).round()} g'),
            _row('Best run of good prints', '${r.bestStreak}'),
            if (bestDay(jobs) case (final d, final n)) _row('Busiest day: ${fmtDate(d)}', '$n prints'),
            _row('Success of the last 10', pct(recentSuccess(jobs))),
            if ([for (final j in jobs) settings.number('rating.$_k.${jobKey(j)}', 0)].where((x) => x > 0).toList()
                case final rs when rs.isNotEmpty)
              _row(
                'Your rating (${rs.length} rated)',
                '${(rs.reduce((a, b) => a + b) / rs.length).toStringAsFixed(1)} / 5 ★',
              ),
            if (_bestRated(jobs) case (final m, final r)) _row('Best-rated material', '$m · ${r.toStringAsFixed(1)} ★'),
            if (estimateRatio(jobs) case final r?)
              _row(
                'Slicer estimates',
                r >= 1
                    ? '${((r - 1) * 100).round()}% short of real time'
                    : '${((1 - r) * 100).round()}% longer than real time',
              ),
            _row('Current run', '${r.currentStreak}', color: r.currentStreak > 0 ? C.ink(C.accent) : null),
          ],
        ),
      ),
      Panel(
        title: 'Last 7 days',
        icon: Icons.view_day_outlined,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var d = 0; d < 7; d++)
              Builder(
                builder: (_) {
                  final day = DateTime.now().subtract(Duration(days: d));
                  final mine = [
                    for (final j in jobs)
                      if (dayKey(j.start) == dayKey(day)) j,
                  ];
                  return _row(
                    d == 0
                        ? 'Today'
                        : d == 1
                        ? 'Yesterday'
                        : fmtDate(day),
                    mine.isEmpty
                        ? '—'
                        : '${mine.length} · ${fmtDuration(mine.fold<double>(0, (a, j) => a + j.duration))}'
                              '${mine.any((j) => !jobOk(j) && j.status != 'in_progress') ? ' · ${mine.where((j) => !jobOk(j) && j.status != 'in_progress').length} not finished' : ''}',
                  );
                },
              ),
          ],
        ),
      ),
      Panel(title: 'Last 12 weeks', icon: Icons.calendar_month_rounded, child: _Heatmap(days)),
      Panel(
        title: 'When you print',
        icon: Icons.schedule_rounded,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Bars(labels: const ['M', 'T', 'W', 'T', 'F', 'S', 'S'], values: hoursByWeekday(jobs), unit: 'h'),
            const SizedBox(height: 12),
            Text('Starts by hour of day', style: T.caption.copyWith(color: C.muted)),
            const SizedBox(height: 4),
            _Bars(
              labels: [for (var h = 0; h < 24; h++) h % 6 == 0 ? '$h' : ''],
              values: [for (final n in startsByHour(jobs)) n.toDouble()],
              unit: '',
            ),
          ],
        ),
      ),
      Panel(
        title: 'Printed most',
        icon: Icons.repeat_rounded,
        child: Column(children: [for (final (n, c) in mostPrinted(jobs)) _row(n, '$c×')]),
      ),
      ..._moreStats(jobs),
      Panel(
        title: 'Success by material',
        icon: Icons.category_outlined,
        child: Column(
          children: [
            for (final (m, rate, n) in rateBy(jobs, (j) => j.material).take(8))
              _row(
                '$m · $n prints · avg ${fmtDuration([for (final j in jobs)
                      if ((j.material ?? 'Unknown') == m) j.duration].fold(0.0, (a, b) => a + b) / n)}',
                pct(rate),
              ),
          ],
        ),
      ),
      Panel(
        title: 'Success by month',
        icon: Icons.bar_chart_rounded,
        child: Column(
          children: [
            for (final (m, rate, n) in (rateBy(
              jobs,
              (j) => monthKey(j.start),
            )..sort((a, b) => b.$1.compareTo(a.$1))).take(6))
              _row('$m · $n prints', pct(rate)),
          ],
        ),
      ),
      Panel(
        title: 'Cost per month',
        icon: Icons.payments_outlined,
        child: Column(
          children: [
            for (final (m, f, e) in costs.take(6))
              _row(
                '$m  (filament $cur${f.toStringAsFixed(2)} + power $cur${e.toStringAsFixed(2)})',
                '$cur${(f + e).toStringAsFixed(2)}',
              ),
          ],
        ),
      ),
      Panel(
        title: 'Monthly budget',
        icon: Icons.savings_outlined,
        trailing: TextButton(
          onPressed: () async {
            final b = await askNumber(
              context,
              'Spend at most per month',
              presets: const [10, 25, 50, 100],
              unit: ' $cur',
            );
            if (b == null) return;
            settings.setNumber('budget', b.toDouble());
            setState(() {});
          },
          child: Text(settings.number('budget', 0) > 0 ? 'Change' : 'Set'),
        ),
        child: Builder(
          builder: (_) {
            final budget = settings.number('budget', 0);
            final now = costs.where((c) => c.$1 == monthKey(DateTime.now())).firstOrNull;
            final spent = now == null ? 0.0 : now.$2 + now.$3;
            if (budget <= 0) {
              return Hint('Set a monthly budget to see how this month is going (${widget.printer.name} only).');
            }
            final f = spent / budget;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _row(
                  'This month',
                  '$cur${spent.toStringAsFixed(2)} of $cur${budget.toStringAsFixed(0)}',
                  color: f >= 1
                      ? C.ink(C.danger)
                      : f >= 0.8
                      ? C.ink(C.warn)
                      : null,
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: f.clamp(0, 1).toDouble(),
                    color: f >= 1
                        ? C.danger
                        : f >= 0.8
                        ? C.warn
                        : C.accent,
                  ),
                ),
              ],
            );
          },
        ),
      ),
      Panel(
        title: 'Filament cost by material',
        icon: Icons.pie_chart_outline_rounded,
        child: Column(
          children: [
            for (final (m, c) in costByMaterial(jobs, settings.pricePerKg).take(8))
              _row(m, '$cur${c.toStringAsFixed(2)}'),
          ],
        ),
      ),
      Panel(
        title: 'First layers',
        icon: Icons.photo_library_outlined,
        trailing: TextButton(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => _FirstLayers(client: widget.client, jobs: jobs),
            ),
          ),
          child: const Text('Compare'),
        ),
        child: Hint('Your home bridge saves a picture after the first layer. Compare the last prints side by side.'),
      ),
      Panel(
        title: 'Why prints failed',
        icon: Icons.report_outlined,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (reasons.isEmpty) Hint('Tag failed prints below to see what goes wrong most.'),
            for (final (reason, n) in reasons)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(reason),
                trailing: Text('$n', style: T.value.copyWith(fontSize: 14)),
                children: [
                  if (problemSearchFor(reason).isNotEmpty)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => HelpPage.open(
                          context,
                          tab: HelpTab.problems,
                          query: problemSearchFor(reason),
                          client: widget.client,
                        ),
                        icon: const Icon(Icons.healing_outlined, size: 16),
                        label: const Text('How to fix it'),
                      ),
                    ),
                  for (final j in jobs)
                    if (_reasons[jobKey(j)] == reason)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${fmtDate(j.start)} · ${j.filename.split('/').last}${j.material == null ? '' : ' · ${j.material}'}',
                          style: T.small.copyWith(color: C.muted),
                        ),
                      ),
                ],
              ),
            const SizedBox(height: 8),
            for (final j in jobs.where((j) => !jobOk(j) && j.status != 'in_progress').take(15))
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(j.filename, overflow: TextOverflow.ellipsis),
                subtitle: Text('${fmtDate(j.start)} · ${j.status}', style: T.caption.copyWith(color: C.muted)),
                trailing: DropdownButton<String>(
                  value: _reasons[jobKey(j)],
                  hint: const Text('Why?'),
                  underline: const SizedBox(),
                  items: [for (final r in failureReasons) DropdownMenuItem(value: r, child: Text(r))],
                  onChanged: (v) {
                    final m = _reasons..[jobKey(j)] = v!;
                    settings.setText('failReasons.$_k', jsonEncode(m));
                    setState(() {});
                  },
                ),
              ),
          ],
        ),
      ),
      Panel(
        title: 'Export',
        icon: Icons.ios_share_rounded,
        // Workshop's own exports (the job list as CSV is History's "Export CSV").
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => _copy(
                const JsonEncoder.withIndent(' ').convert([
                  for (final j in jobs)
                    {
                      'file': j.filename,
                      'status': j.status,
                      'start': j.start.toIso8601String(),
                      'seconds': j.duration.round(),
                      'filament_mm': j.filament.round(),
                      'material': j.material,
                      'reason': _reasons[jobKey(j)],
                      'note': settings.text('jobNote.$_k.${jobKey(j)}'),
                    },
                ]),
                'History JSON',
              ),
              icon: const Icon(Icons.data_object_rounded),
              label: const Text('Copy history as JSON'),
            ),
            OutlinedButton.icon(
              onPressed: _saveCard,
              icon: const Icon(Icons.image_outlined),
              label: const Text('Save the odometer as a picture'),
            ),
            OutlinedButton.icon(
              // One summary (was also an icon on "The typical print").
              onPressed: () => _copy(
                '${statsSummary(widget.printer.name, jobs, density: settings.number('filamentDensity', 1.24)).replaceFirst(RegExp(r'\.$'), '')}'
                    ', best run ${r.bestStreak} good prints in a row.',
                'Stats',
              ),
              icon: const Icon(Icons.short_text_rounded),
              label: const Text('Copy stats summary'),
            ),
          ],
        ),
      ),
    ];
  }

  final _cardKey = GlobalKey();

  /// The odometer panel as a PNG, to share.
  Future<void> _saveCard() async {
    final b = _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (b == null) return;
    try {
      final img = await b.toImage(pixelRatio: 3);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) return;
      final saved = await FilePicker.saveFile(
        fileName: '${widget.printer.name.replaceAll(RegExp(r'[^\w-]+'), '_')}-stats.png',
        bytes: png.buffer.asUint8List(),
      );
      if (saved != null && mounted) toast(context, 'Picture saved');
    } catch (e) {
      if (mounted) toast(context, 'Could not save: $e', error: true);
    }
  }

  /// The material whose prints you rated highest (two ratings or more).
  (String, double)? _bestRated(List<PrintJob> jobs) {
    final by = <String, List<double>>{};
    for (final j in jobs) {
      final r = settings.number('rating.$_k.${jobKey(j)}', 0);
      if (r > 0 && j.material != null) by.putIfAbsent(j.material!, () => []).add(r);
    }
    final ok = [
      for (final e in by.entries)
        if (e.value.length >= 2) (e.key, e.value.reduce((a, b) => a + b) / e.value.length),
    ];
    if (ok.isEmpty) return null;
    return ok.reduce((a, b) => b.$2 > a.$2 ? b : a);
  }

  // ------------------------------------------------------------ maintenance

  String get _maintKey => 'maint.$_k';
  List<Map<String, dynamic>> get _log => settings.jsonList('maintLog.$_k');
  List<Map<String, dynamic>> get _parts => settings.jsonList('parts.$_k');

  List<Widget> _maintenance() {
    final jobs = _jobs!;
    final hours = jobs.fold(0.0, (a, j) => a + j.duration) / 3600;
    final perDay = hoursPerDay(jobs);
    final upcoming = [
      for (final m in settings.jsonList(_maintKey))
        if ((m['hours'] as num) > 0)
          ('${m['name']}', daysUntil((m['hours'] as num) - (hours - (m['since'] as num)), perDay)),
    ]..sort((a, b) => (a.$2 ?? 1e9).compareTo(b.$2 ?? 1e9));
    final nozzleSince = DateTime.fromMillisecondsSinceEpoch(settings.number('nozzleSince.$_k', 0).toInt());
    final wear = nozzleHours(jobs, nozzleSince);
    final nozzleLife = settings.number('nozzleLife', 500);
    return [
      Panel(
        title: 'Coming up',
        icon: Icons.event_outlined,
        child: perDay <= 0
            ? Hint(
                'Shows when each reminder falls due once you have printed in the last 30 days. '
                'Reminders are set in Tools → Maintenance.',
              )
            : Column(
                children: [
                  for (final (name, d) in upcoming.take(6))
                    _row(
                      name,
                      d == null
                          ? '—'
                          : d < 1
                          ? 'now'
                          : 'in about ${d.round()} days',
                    ),
                  _row('Your pace', '${perDay.toStringAsFixed(1)} print hours a day'),
                ],
              ),
      ),
      Panel(
        title: 'Nozzle wear',
        icon: Icons.hardware_outlined,
        trailing: TextButton(
          onPressed: () async {
            if (!await confirm(
              context,
              'New nozzle fitted?',
              message: 'Starts the wear count from now.',
              action: 'Yes',
            )) {
              return;
            }
            settings.setNumber('nozzleSince.$_k', DateTime.now().millisecondsSinceEpoch.toDouble());
            _addLog('Fitted a new nozzle');
          },
          child: const Text('New nozzle'),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _row(
              'Wear hours (CF / GF count ×3, PA / PC ×1.5)',
              '${wear.toStringAsFixed(0)} / ${nozzleLife.round()} h',
              color: wear >= nozzleLife ? C.ink(C.danger) : null,
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: (wear / nozzleLife).clamp(0, 1).toDouble(),
                color: wear >= nozzleLife ? C.danger : C.accent,
              ),
            ),
            if (daysUntil(nozzleLife - wear, perDay) case final d? when wear < nozzleLife)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'At your pace, about ${d.round()} days left on this nozzle.',
                  style: T.small.copyWith(color: C.muted),
                ),
              ),
            if (nozzleSince.millisecondsSinceEpoch == 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Hint('Counting from the first print. Tap New nozzle when you change it.'),
              ),
          ],
        ),
      ),
      Panel(
        title: 'Maintenance log',
        icon: Icons.history_edu_rounded,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_log.isNotEmpty)
              IconButton(
                tooltip: 'Copy the log',
                icon: const Icon(Icons.copy_rounded),
                onPressed: () => _copy(
                  [
                    for (final e in _log)
                      '${fmtDate(DateTime.fromMillisecondsSinceEpoch(e['at'] as int))}  ${e['text']}',
                  ].join('\n'),
                  'Maintenance log',
                ),
              ),
            IconButton(
              tooltip: 'Log maintenance',
              icon: const Icon(Icons.add_rounded),
              onPressed: () async {
                final t = await askText(context, 'What did you do?', hint: 'e.g. Lubricated Z rods', action: 'Log');
                if (t != null && t.trim().isNotEmpty) _addLog(t.trim());
              },
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // One tap for the usual jobs.
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final t in const [
                  'Cleaned the nozzle',
                  'Cleaned the plate',
                  'Changed the PTFE tube',
                  'Tensioned the belts',
                  'Lubricated rails / rods',
                  'Cleaned the fans',
                  'Tightened screws',
                ])
                  ActionChip(label: Text(t), onPressed: () => _addLog(t)),
              ],
            ),
            const SizedBox(height: 8),
            if (_log.isEmpty)
              Hint('Log what you fix or clean, with the date.')
            else
              Column(
                children: [
                  for (final (i, e) in _log.reversed.indexed.take(30))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text('${e['text']}'),
                      subtitle: Text(
                        fmtDate(DateTime.fromMillisecondsSinceEpoch(e['at'] as int)),
                        style: T.caption.copyWith(color: C.muted),
                      ),
                      trailing: IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () {
                          final l = _log..removeAt(_log.length - 1 - i);
                          settings.setJsonList('maintLog.$_k', l);
                          setState(() {});
                        },
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
      Panel(
        title: 'Spare parts',
        icon: Icons.inventory_2_outlined,
        trailing: IconButton(
          tooltip: 'Add part',
          icon: const Icon(Icons.add_rounded),
          onPressed: () async {
            final name = await askText(context, 'Spare part', hint: 'e.g. 0.4 mm nozzle', action: 'Next');
            if (name == null || name.trim().isEmpty || !mounted) return;
            final n = await askNumber(context, 'How many?', presets: const [1, 2, 5, 10], unit: '');
            if (n == null) return;
            settings.setJsonList('parts.$_k', [
              ..._parts,
              {'name': name.trim(), 'n': n, 'low': 1},
            ]);
            setState(() {});
          },
        ),
        child: _parts.isEmpty
            ? Hint('Keep count of spare nozzles, PTFE tube, hotends and so on.')
            : Column(
                children: [
                  for (final (i, p) in _parts.indexed)
                    Row(
                      children: [
                        Expanded(
                          child: InkWell(
                            onTap: () async {
                              final n = await askNumber(
                                context,
                                'Warn when ${p['name']} is down to',
                                presets: const [0, 1, 2, 5],
                                unit: '',
                              );
                              if (n == null) return;
                              final l = _parts;
                              l[i] = {...l[i], 'low': n};
                              settings.setJsonList('parts.$_k', l);
                              setState(() {});
                            },
                            child: Text('${p['name']}  ·  warn at ${p['low'] ?? 1}', style: T.small),
                          ),
                        ),
                        if ((p['n'] as int) <= (p['low'] as int? ?? 1))
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Text('low', style: T.label.copyWith(color: C.ink(C.warn))),
                          ),
                        IconButton(
                          tooltip: 'One fewer',
                          icon: const Icon(Icons.remove_rounded, size: 18),
                          onPressed: () => _setPart(i, (p['n'] as int) - 1),
                        ),
                        Text('${p['n']}', style: T.value),
                        IconButton(
                          tooltip: 'One more',
                          icon: const Icon(Icons.add_rounded, size: 18),
                          onPressed: () => _setPart(i, (p['n'] as int) + 1),
                        ),
                      ],
                    ),
                ],
              ),
      ),
    ];
  }

  /// This printer's reminders onto every other printer, counting from each one's hours now.
  void _setPart(int i, int n) {
    final p = _parts;
    if (n < 0) {
      p.removeAt(i);
    } else {
      p[i] = {...p[i], 'n': n};
    }
    settings.setJsonList('parts.$_k', p);
    setState(() {});
  }

  void _addLog(String text) {
    settings.setJsonList('maintLog.$_k', [
      ..._log,
      {'text': text, 'at': DateTime.now().millisecondsSinceEpoch},
    ]);
    setState(() {});
  }

  // ------------------------------------------------------------ filament

  List<Map<String, dynamic>> get _localSpools => settings.jsonList('localSpools');

  List<Widget> _filament() {
    final spools =
        _spools ??
        [
          for (final (i, s) in _localSpools.indexed)
            Spool(
              -1 - i,
              '${s['name']}',
              '${s['material']}',
              s['color'] as int?,
              (s['grams'] as num).toDouble(),
              (s['price'] as num?)?.toDouble(),
            ),
        ];
    final cur = settings.text('currency', r'$');
    final lowParts = [
      for (final part in _parts)
        if ((part['n'] as int) <= (part['low'] as int? ?? 1)) '- ${part['name']} (${part['n']} left)',
    ];
    final spoolList = shoppingList(
      spools,
      limit: settings.number('shopLimit', 200),
      pricePerKg: (s) => s.pricePerKg ?? settings.pricePerKg(s.material),
      currency: cur,
    );
    final list = [
      if (spoolList.isNotEmpty) spoolList,
      if (lowParts.isNotEmpty) ['Spare parts to buy:', ...lowParts].join('\n'),
    ].join('\n\n');
    return [
      Panel(
        title: 'Inventory',
        icon: Icons.warehouse_outlined,
        trailing: _spools == null
            ? IconButton(tooltip: 'Add spool', icon: const Icon(Icons.add_rounded), onPressed: _addLocalSpool)
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_spools == null) Hint('No Spoolman on this printer, so these spools are kept on this device.'),
            if (spools.isEmpty) Text('No spools yet.', style: TextStyle(color: C.muted)),
            for (final (m, g, n) in inventory(spools)) _row('$m · $n spools', '${(g / 1000).toStringAsFixed(2)} kg'),
            if (daysOfFilament(spools.fold(0.0, (a, s) => a + (s.remaining ?? 0)), _jobs!) case final d?)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Hint('At the last 30 days\' pace this lasts about ${d.round()} days.'),
              ),
            const Divider(height: 24),
            // With Spoolman, each spool is listed (and found, labelled, switched)
            // in Tools → Spoolman; only device-kept spools are listed here.
            if (_spools != null && spools.isNotEmpty)
              Text('Each spool is in Tools → Spoolman.', style: T.small.copyWith(color: C.muted)),
            if (_spools == null)
              for (final s in spools)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: CircleAvatar(
                    radius: 10,
                    backgroundColor: s.color == null ? C.surfaceHi : Color(s.color! | 0xFF000000),
                  ),
                  title: Text('${s.material} ${s.name}'.trim()),
                  subtitle: Text(
                    [
                      if (s.id < 0 && settings.number('localSpool.$_k', -1).round() == -1 - s.id) 'in use',
                      if (s.color != null) colorName(s.color!),
                      if (pricePerGram(s) != null) '$cur${pricePerGram(s)!.toStringAsFixed(3)}/g',
                      // Metres left, to compare with what a sliced file needs.
                      if (findMaterial(s.material) case final f? when (s.remaining ?? 0) > 0)
                        '≈ ${metresOf(f, s.remaining!).round()} m',
                    ].join(' · '),
                    style: T.caption.copyWith(color: C.muted),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${(s.remaining ?? 0).round()} g', style: T.value.copyWith(fontSize: 14)),
                      if (s.id < 0)
                        IconButton(
                          tooltip: 'Set grams left',
                          icon: const Icon(Icons.edit_rounded, size: 18),
                          onPressed: () async {
                            final g = await askNumber(context, 'Grams left', unit: ' g');
                            if (g == null) return;
                            final l = _localSpools;
                            l[-1 - s.id] = {...l[-1 - s.id], 'grams': g};
                            settings.setJsonList('localSpools', l);
                            setState(() {});
                          },
                        ),
                    ],
                  ),
                  onLongPress: () => _spoolMenu(s),
                ),
          ],
        ),
      ),
      Panel(
        title: 'Shopping list',
        icon: Icons.shopping_cart_outlined,
        trailing: list.isEmpty
            ? null
            : TextButton(onPressed: () => _copy(list, 'Shopping list'), child: const Text('Copy')),
        child: Text(
          list.isEmpty ? 'Every spool has more than ${settings.number('shopLimit', 200).round()} g.' : list,
          style: T.small.copyWith(color: list.isEmpty ? C.muted : C.text),
        ),
      ),
      Panel(
        title: 'Drying guide',
        icon: Icons.local_fire_department_outlined,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (m, t, h) in dryPresets) _row(m, '$t°C · $h h'),
            const SizedBox(height: 8),
            Hint('Long-press a spool above to log that you dried it (or, without Spoolman, to say it\'s in use).'),
          ],
        ),
      ),
      Panel(
        title: 'Drying log',
        icon: Icons.water_drop_outlined,
        child: settings.jsonList('dryLog').isEmpty
            ? Text('Nothing dried yet.', style: TextStyle(color: C.muted))
            : Column(
                children: [
                  for (final e in settings.jsonList('dryLog').reversed.take(20))
                    _row('${e['spool']}', fmtDate(DateTime.fromMillisecondsSinceEpoch(e['at'] as int))),
                ],
              ),
      ),
      Panel(
        title: 'Material notes',
        icon: Icons.sticky_note_2_outlined,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (settings.jsonList('materialNotes').isNotEmpty)
              IconButton(
                tooltip: 'Copy all notes',
                icon: const Icon(Icons.copy_rounded),
                onPressed: () => _copy(
                  [for (final n in settings.jsonList('materialNotes')) '${n['m']}: ${n['t']}'].join('\n'),
                  'Notes',
                ),
              ),
            IconButton(
              tooltip: 'Add note',
              icon: const Icon(Icons.add_rounded),
              onPressed: () async {
                final m = await askText(context, 'Material or brand', hint: 'e.g. eSun PETG', action: 'Next');
                if (m == null || m.trim().isEmpty || !mounted) return;
                final t = await askText(
                  context,
                  'Note for ${m.trim()}',
                  hint: '235°C, bed 80°C, slow first layer',
                  action: 'Save',
                );
                if (t == null) return;
                settings.setJsonList('materialNotes', [
                  ...settings.jsonList('materialNotes'),
                  {'m': m.trim(), 't': t},
                ]);
                setState(() {});
              },
            ),
          ],
        ),
        child: settings.jsonList('materialNotes').isEmpty
            ? Hint('Keep the temperatures and tips that work for each brand.')
            : Column(
                children: [
                  for (final (i, n) in settings.jsonList('materialNotes').indexed)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text('${n['m']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text('${n['t']}'),
                      onTap: () async {
                        final t = await askText(context, 'Note for ${n['m']}', initial: '${n['t']}', action: 'Save');
                        if (t == null) return;
                        final l = settings.jsonList('materialNotes');
                        l[i] = {...l[i], 't': t};
                        settings.setJsonList('materialNotes', l);
                        setState(() {});
                      },
                      trailing: IconButton(
                        tooltip: 'Remove',
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () async {
                          if (!await confirm(
                                context,
                                'Remove the note for ${n['m']}?',
                                action: 'Remove',
                                danger: true,
                              ) ||
                              !mounted) {
                            return;
                          }
                          settings.setJsonList('materialNotes', settings.jsonList('materialNotes')..removeAt(i));
                          setState(() {});
                        },
                      ),
                    ),
                ],
              ),
      ),
    ];
  }

  Future<void> _addLocalSpool() async {
    final m = await askText(context, 'Material', hint: 'PLA', action: 'Next');
    if (m == null || m.trim().isEmpty || !mounted) return;
    final name = await askText(context, 'Brand and colour', hint: 'Sunlu red', action: 'Next');
    if (name == null || !mounted) return;
    final g = await askNumber(context, 'Grams on the spool', presets: const [250, 500, 1000], unit: ' g');
    if (g == null) return;
    settings.setJsonList('localSpools', [
      ..._localSpools,
      {'material': m.trim().toUpperCase(), 'name': name.trim(), 'grams': g},
    ]);
    setState(() {});
  }

  Future<void> _spoolMenu(Spool s) async {
    final local = s.id < 0;
    final inUse = local && settings.number('localSpool.$_k', -1).round() == -1 - s.id;
    final pick = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text('${s.material} ${s.name}'.trim())),
            ListTile(
              leading: const Icon(Icons.water_drop_outlined),
              title: const Text('Log that I dried it'),
              onTap: () => Navigator.pop(ctx, 'dry'),
            ),
            if (local)
              ListTile(
                leading: Icon(inUse ? Icons.radio_button_checked : Icons.radio_button_off),
                title: Text(inUse ? 'Stop using it on ${widget.printer.name}' : 'In use on ${widget.printer.name}'),
                subtitle: const Text('Each print\'s filament comes off it'),
                onTap: () => Navigator.pop(ctx, 'use'),
              ),
            if (local)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded),
                title: const Text('Remove'),
                onTap: () => Navigator.pop(ctx, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (pick == null || !mounted) return;
    if (pick == 'dry') return _logDrying(s);
    if (pick == 'use') {
      settings.setNumber('localSpool.$_k', inUse ? -1 : (-1 - s.id).toDouble());
    } else if (pick == 'remove') {
      if (!await confirm(context, 'Remove this spool?', action: 'Remove', danger: true) || !mounted) return;
      settings.setJsonList('localSpools', _localSpools..removeAt(-1 - s.id));
      settings.setNumber('localSpool.$_k', -1);
    }
    setState(() {});
  }

  void _logDrying(Spool s) {
    settings.setJsonList('dryLog', [
      ...settings.jsonList('dryLog'),
      {'spool': '${s.material} ${s.name}'.trim(), 'at': DateTime.now().millisecondsSinceEpoch},
    ]);
    toast(context, 'Logged drying for ${s.material} ${s.name}');
    setState(() {});
  }

  // ------------------------------------------------------------ notes

  List<Widget> _notes() {
    final find = _noteFind.toLowerCase();
    final jobs = [
      for (final j in _jobs!.take(find.isEmpty ? 30 : 500))
        if (find.isEmpty ||
            j.filename.toLowerCase().contains(find) ||
            settings.text('jobNote.$_k.${jobKey(j)}').toLowerCase().contains(find))
          j,
    ];
    final checklist = settings.strings('checklist');
    return [
      Panel(
        title: 'Pinned note',
        icon: Icons.push_pin_outlined,
        trailing: TextButton(
          onPressed: () async {
            final t = await askText(
              context,
              'Note pinned to ${widget.printer.name}',
              initial: settings.text('pinNote.$_k'),
              hint: 'e.g. 0.6 mm nozzle fitted',
              action: 'Pin',
            );
            if (t == null) return;
            settings.setText('pinNote.$_k', t.trim());
            setState(() {});
          },
          child: Text(settings.text('pinNote.$_k').isEmpty ? 'Add' : 'Change'),
        ),
        child: Text(
          settings.text('pinNote.$_k').isEmpty ? 'Shows at the top of the Overview.' : settings.text('pinNote.$_k'),
          style: T.small.copyWith(color: settings.text('pinNote.$_k').isEmpty ? C.muted : C.text),
        ),
      ),
      TextField(
        decoration: const InputDecoration(
          isDense: true,
          hintText: 'Search notes and prints',
          prefixIcon: Icon(Icons.search_rounded),
        ),
        onChanged: (v) => setState(() => _noteFind = v),
      ),
      Panel(
        title: 'Pre-print checklist',
        icon: Icons.checklist_rounded,
        trailing: IconButton(
          tooltip: 'Add item',
          icon: const Icon(Icons.add_rounded),
          onPressed: () async {
            final t = await askText(context, 'Checklist item', hint: 'e.g. Plate is clean', action: 'Add');
            if (t == null || t.trim().isEmpty) return;
            settings.setStrings('checklist', [...checklist, t.trim()]);
            setState(() {});
          },
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show before every print'),
              value: settings.flag('checklistOn', false),
              onChanged: (v) => setState(() => settings.setFlag('checklistOn', v)),
            ),
            for (final (i, t) in checklist.indexed)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(Icons.check_box_outline_blank_rounded, size: 18),
                title: Text(t),
                trailing: IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () {
                    settings.setStrings('checklist', [...checklist]..removeAt(i));
                    setState(() {});
                  },
                ),
              ),
            if (checklist.isEmpty) Hint('e.g. "Plate is clean", "Glue on for PETG", "Spool has enough left".'),
          ],
        ),
      ),
      Panel(
        title: 'Print notes',
        icon: Icons.edit_note_rounded,
        child: Column(
          children: [
            for (final j in jobs)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(j.filename, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  settings.text('jobNote.$_k.${jobKey(j)}').isEmpty
                      ? '${fmtDate(j.start)} · tap to add a note'
                      : settings.text('jobNote.$_k.${jobKey(j)}'),
                  style: T.caption.copyWith(color: C.muted),
                ),
                onTap: () async {
                  final t = await askText(
                    context,
                    'Note',
                    initial: settings.text('jobNote.$_k.${jobKey(j)}'),
                    action: 'Save',
                  );
                  if (t == null) return;
                  settings.setText('jobNote.$_k.${jobKey(j)}', t);
                  setState(() {});
                },
              ),
          ],
        ),
      ),
    ];
  }
}

/// 12 weeks of print days, one square per day, darker = more prints.
class _Heatmap extends StatelessWidget {
  final List<int> days;
  const _Heatmap(this.days);
  @override
  Widget build(BuildContext context) {
    final most = days.fold(1, (a, b) => b > a ? b : a);
    final total = days.fold(0, (a, b) => a + b);
    return Semantics(
      label: '$total prints in the last ${days.length} days',
      child: Wrap(
        spacing: 3,
        runSpacing: 3,
        children: [
          for (final n in days)
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: n == 0 ? C.surfaceHi : C.accent.withValues(alpha: 0.25 + 0.75 * n / most),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
        ],
      ),
    );
  }
}

/// The pre-print checklist from Workshop → Notes, when it's switched on.
/// True when every item is ticked (or there's no checklist).
Future<bool> preflight(BuildContext context) async {
  final items = settings.strings('checklist');
  if (!settings.flag('checklistOn', false) || items.isEmpty) return true;
  final ticked = <int>{};
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('Before you print'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, t) in items.indexed)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(t),
                value: ticked.contains(i),
                onChanged: (v) => set(() => v! ? ticked.add(i) : ticked.remove(i)),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: ticked.length == items.length ? () => Navigator.pop(ctx, true) : null,
            child: const Text('All good'),
          ),
        ],
      ),
    ),
  );
  return ok == true;
}

/// Simple labelled bars (no axes), tallest = full height.
class _Bars extends StatelessWidget {
  final List<String> labels;
  final List<double> values;
  final String unit;
  const _Bars({required this.labels, required this.values, required this.unit});
  @override
  Widget build(BuildContext context) {
    final most = values.fold(0.0, (a, b) => b > a ? b : a);
    return Semantics(
      label: [
        for (var i = 0; i < values.length; i++)
          if (labels[i].isNotEmpty) '${labels[i]} ${values[i].round()}$unit',
      ].join(', '),
      child: SizedBox(
        height: 72,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < values.length; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Flexible(
                        // Gives way if the label is taller (bigger text): the bar shrinks, nothing overflows.
                        child: Container(
                          height: most == 0 ? 2 : 2 + 52 * values[i] / most,
                          decoration: BoxDecoration(
                            color: C.accent.withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(labels[i], style: T.caption.copyWith(color: C.muted)),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Every printer's history side by side, and all of them together.
class FleetPage extends StatefulWidget {
  final List<Printer> printers;
  const FleetPage({super.key, required this.printers});
  @override
  State<FleetPage> createState() => _FleetPageState();
}

class _FleetPageState extends State<FleetPage> {
  Widget _fleetRow(String a, String b) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Expanded(child: Text(a, overflow: TextOverflow.ellipsis)),
        Text(b, style: T.small.copyWith(color: C.muted)),
      ],
    ),
  );

  late final Future<List<(Printer, List<QueuedJob>)>> _queues = Future.wait([
    for (final p in widget.printers)
      clientFor(p).queue().then<(Printer, List<QueuedJob>)>((q) => (p, q.$1)).catchError((_) => (p, <QueuedJob>[])),
  ]);

  /// Slicer estimates for queued files, for finish times.
  final _est = <String, double?>{};

  Future<void> _estimates(Printer p, List<QueuedJob> jobs) async {
    for (final j in jobs.take(10)) {
      final k = '${p.key}|${j.filename}';
      if (_est.containsKey(k)) continue;
      _est[k] = null;
      final m = await clientFor(p).metadata(j.filename).catchError((_) => <String, dynamic>{});
      if (mounted) setState(() => _est[k] = (m['estimated_time'] as num?)?.toDouble());
    }
  }

  late final Future<List<(Printer, List<PrintJob>?)>> _data = Future.wait([
    for (final p in widget.printers)
      clientFor(p).allHistory().then<(Printer, List<PrintJob>?)>((j) => (p, j)).catchError((_) => (p, null)),
  ]);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('All printers')),
    body: FutureBuilder<List<(Printer, List<PrintJob>?)>>(
      future: _data,
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final rows = snap.data!;
        final all = [for (final (_, j) in rows) ...?j];
        String h(List<PrintJob> j) => (j.fold(0.0, (a, x) => a + x.duration) / 3600).toStringAsFixed(0);
        String kg(List<PrintJob> j) => (j.fold(0.0, (a, x) => a + gramsFromMm(x.filament)) / 1000).toStringAsFixed(2);
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Panel(
              title: 'Together',
              icon: Icons.groups_2_outlined,
              child: Wrap(
                spacing: 24,
                runSpacing: 12,
                children: [
                  StatTile(label: 'Prints', value: '${all.length}'),
                  StatTile(label: 'Print hours', value: h(all)),
                  StatTile(label: 'Filament', value: '${kg(all)} kg'),
                  StatTile(label: 'Success', value: '${(successRate(all) * 100).round()}%'),
                  if (monthlyCost(
                        all,
                        pricePerKg: settings.number('filamentPrice', 20),
                        watts: settings.number('printerWatts', 350),
                        pricePerKwh: settings.number('kwhPrice', 0.30),
                      ).where((c) => c.$1 == monthKey(DateTime.now())).firstOrNull
                      case final m?)
                    StatTile(
                      label: 'This month',
                      value: '${settings.text('currency', r'$')}${(m.$2 + m.$3).toStringAsFixed(2)}',
                    ),
                  StatTile(label: 'Prints this week', value: '${weekTotals(all).$1}'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            FutureBuilder<List<(Printer, List<QueuedJob>)>>(
              future: _queues,
              builder: (context, q) {
                final qs = [
                  for (final (p, jobs) in q.data ?? const <(Printer, List<QueuedJob>)>[])
                    if (jobs.isNotEmpty) (p, jobs),
                ];
                if (qs.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Panel(
                    title: 'Queues',
                    icon: Icons.queue_rounded,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (p, jobs) in qs) ...[
                          Builder(
                            builder: (_) {
                              _estimates(p, jobs);
                              return const SizedBox.shrink();
                            },
                          ),
                          Text('${p.name} · ${jobs.length}', style: const TextStyle(fontWeight: FontWeight.w700)),
                          for (final (i, j) in jobs.take(10).indexed)
                            Builder(
                              builder: (_) {
                                final st = clientFor(p).status;
                                final times = queueFinishTimes(
                                  [
                                    for (final x in jobs.take(10))
                                      if (_est['${p.key}|${x.filename}'] case final e?) e * st.etaFactor else null,
                                  ],
                                  from: DateTime.now(),
                                  currentLeft: st.state == 'printing' ? (st.eta ?? 0) : 0,
                                );
                                final known = _est['${p.key}|${j.filename}'] != null;
                                return Text(
                                  '  ${j.filename.split('/').last}${known ? ' · done ${fmtTime(times[i])}' : ''}',
                                  style: T.small.copyWith(color: C.muted),
                                  overflow: TextOverflow.ellipsis,
                                );
                              },
                            ),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
            if ([
                  for (final (p, j) in rows)
                    if (j != null) (p.name, j),
                ]
                case final hist when hist.length >= 2) ...[
              Panel(
                title: 'Compare printers',
                icon: Icons.leaderboard_outlined,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BarChart(
                      values: [for (final (_, j) in hist) recentHours(j)],
                      labels: [for (final (n, _) in hist) n],
                      format: (v) => '${v.round()} h',
                    ),
                    Text('Print hours in the last 30 days.', style: T.caption.copyWith(color: C.muted)),
                    const SizedBox(height: 8),
                    for (final (n, j) in hist) _fleetRow(n, '${(utilisation(j) * 100).round()}% of the time printing'),
                    if (fleetLeaders(hist) case (final rel, final busy)) ...[
                      if (rel != null) _fleetRow('Most reliable', '${rel.$1} · ${(rel.$2 * 100).round()}%'),
                      if (busy != null) _fleetRow('Busiest', '${busy.$1} · ${busy.$2.round()} h in 30 days'),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            for (final (p, j) in rows) ...[
              Panel(
                title: p.name,
                icon: Icons.print_rounded,
                child: j == null
                    ? Text('Not reachable right now.', style: TextStyle(color: C.muted))
                    : Wrap(
                        spacing: 24,
                        runSpacing: 12,
                        children: [
                          StatTile(label: 'Prints', value: '${j.length}'),
                          StatTile(label: 'Print hours', value: h(j)),
                          StatTile(label: 'Filament', value: '${kg(j)} kg'),
                          StatTile(label: 'Success', value: '${(successRate(j) * 100).round()}%'),
                          StatTile(
                            label: 'Share of hours',
                            value: all.isEmpty
                                ? '—'
                                : '${(double.parse(h(j)) * 100 / (double.parse(h(all)) == 0 ? 1 : double.parse(h(all)))).round()}%',
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 12),
            ],
          ],
        );
      },
    ),
  );
}

/// What to charge for a print: pick a file (or type the grams and hours),
/// then add machine wear, your time and a markup.
class _QuoteTab extends StatefulWidget {
  final MoonrakerClient client;
  const _QuoteTab({required this.client});
  @override
  State<_QuoteTab> createState() => _QuoteTabState();
}

class _QuoteTabState extends State<_QuoteTab> {
  double _grams = 50, _hours = 2;
  String? _file, _material;

  double _n(String k, double d) => settings.number('quote.$k', d);

  Future<void> _pickFile() async {
    final files = await widget.client.listFiles().catchError((_) => <GcodeFile>[]);
    if (!mounted || files.isEmpty) return;
    final f = await showModalBottomSheet<GcodeFile>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          children: [
            for (final f in files..sort((a, b) => b.modified.compareTo(a.modified)))
              ListTile(title: Text(f.name), onTap: () => Navigator.pop(ctx, f)),
          ],
        ),
      ),
    );
    if (f == null) return;
    final m = await widget.client.metadata(f.path).catchError((_) => <String, dynamic>{});
    if (!mounted) return;
    setState(() {
      _file = f.name;
      _material = '${m['filament_type'] ?? ''}'.split(';').first.trim();
      if (_material!.isEmpty) _material = null;
      _hours = ((m['estimated_time'] as num?) ?? _hours * 3600) / 3600;
      _grams =
          (m['filament_weight_total'] as num?)?.toDouble() ??
          (m['filament_total'] is num ? gramsFromMm((m['filament_total'] as num).toDouble()) : _grams);
    });
  }

  Widget _field(String label, double value, ValueChanged<double> set, {String suffix = ''}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: TextFormField(
      key: ValueKey('$label $value'),
      initialValue: value.toStringAsFixed(value == value.roundToDouble() ? 0 : 2),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, suffixText: suffix, isDense: true),
      onFieldSubmitted: (v) => setState(() => set(double.tryParse(v.replaceAll(',', '.')) ?? value)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cur = settings.text('currency', r'$');
    final q = quote(
      grams: _grams,
      hours: _hours,
      pricePerKg: settings.pricePerKg(_material),
      watts: settings.number('printerWatts', 350),
      pricePerKwh: settings.number('kwhPrice', 0.30),
      wearPerHour: _n('wear', 0.2),
      labour: _n('labour', 0),
      markupPct: _n('markup', 30),
    );
    String m(double v) => '$cur${v.toStringAsFixed(2)}';
    final copies = _n('copies', 1).clamp(1, 1000).round();
    final step = _n('round', 0); // round the price up to this (0 = don't)
    final discount = _n('discount', 0).clamp(0, 100), vat = _n('vat', 0).clamp(0, 100);
    // Discount applies to the price before rounding; VAT goes on last.
    final net = q.$5 * (1 - discount / 100);
    final each = step > 0 ? (net / step).ceil() * step : net;
    final withVat = each * (1 + vat / 100);
    // A minimum charge for the whole order (incl. VAT), e.g. to cover setup.
    final minOrder = _n('min', 0).clamp(0, 1e6).toDouble();
    final order = withVat * copies < minOrder ? minOrder : withVat * copies;
    final atMin = minOrder > 0 && withVat * copies < minOrder;
    final text =
        '${_file ?? 'Print'}${_material == null ? '' : ' ($_material)'}: ${_grams.round()} g, ${fmtDuration(_hours * 3600)}. '
        '${atMin
            ? 'Price ${m(order)} (minimum order)'
            : copies > 1
            ? '$copies × ${m(withVat)} = ${m(order)}'
            : 'Price ${m(withVat)}'}'
        '${vat > 0 ? ' incl. ${vat.round()}% VAT' : ''}${discount > 0 ? ' (${discount.round()}% off)' : ''}.';
    final saved = settings.jsonList('quotes');
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (saved.isNotEmpty) ...[
          Panel(
            title: 'Saved quotes',
            icon: Icons.receipt_long_outlined,
            child: Column(
              children: [
                for (final (i, q) in saved.indexed.toList().reversed.take(10))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text('${q['text']}'),
                    subtitle: Text(fmtDate(DateTime.fromMillisecondsSinceEpoch(q['at'] as int))),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: '${q['text']}'));
                      toast(context, 'Quote copied');
                    },
                    trailing: IconButton(
                      tooltip: 'Remove',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () => setState(() => settings.setJsonList('quotes', [...saved]..removeAt(i))),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        Panel(
          title: 'The print',
          icon: Icons.description_outlined,
          trailing: TextButton(onPressed: _pickFile, child: const Text('From a file')),
          child: Column(
            children: [
              if (_file != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(_file!, style: T.small.copyWith(color: C.muted)),
                ),
              _field('Filament', _grams, (v) => _grams = v, suffix: 'g'),
              _field('Print time', _hours, (v) => _hours = v, suffix: 'h'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          title: 'Your rates',
          icon: Icons.tune_rounded,
          child: Column(
            children: [
              _field('Machine wear per hour', _n('wear', 0.2), (v) => settings.setNumber('quote.wear', v), suffix: cur),
              _field(
                'Your time (design, post-processing)',
                _n('labour', 0),
                (v) => settings.setNumber('quote.labour', v),
                suffix: cur,
              ),
              _field('Markup', _n('markup', 30), (v) => settings.setNumber('quote.markup', v), suffix: '%'),
              _field('Copies', _n('copies', 1), (v) => settings.setNumber('quote.copies', v)),
              _field(
                'Round the price up to (0 = no)',
                _n('round', 0),
                (v) => settings.setNumber('quote.round', v),
                suffix: cur,
              ),
              _field(
                'Discount',
                _n('discount', 0),
                (v) => settings.setNumber('quote.discount', v.clamp(0, 100).toDouble()),
                suffix: '%',
              ),
              _field(
                'VAT / sales tax',
                _n('vat', 0),
                (v) => settings.setNumber('quote.vat', v.clamp(0, 100).toDouble()),
                suffix: '%',
              ),
              _field(
                'Minimum order (0 = none)',
                _n('min', 0),
                (v) => settings.setNumber('quote.min', v.clamp(0, 1e6).toDouble()),
                suffix: cur,
              ),
              Hint(
                'Filament price (per material when set), power and electricity price come from Settings → Cost estimate.',
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          title: 'Price',
          icon: Icons.sell_outlined,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton(
                onPressed: () {
                  settings.setJsonList('quotes', [
                    ...settings.jsonList('quotes'),
                    {'text': text, 'at': DateTime.now().millisecondsSinceEpoch},
                  ]);
                  setState(() {});
                  toast(context, 'Quote saved');
                },
                child: const Text('Save'),
              ),
              TextButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: text));
                  toast(context, 'Quote copied');
                },
                child: const Text('Copy'),
              ),
            ],
          ),
          child: Column(
            children: [
              for (final (l, v) in [('Filament', q.$1), ('Power', q.$2), ('Machine wear', q.$3), ('Your time', q.$4)])
                Row(
                  children: [
                    Expanded(child: Text(l)),
                    Text(m(v), style: T.value.copyWith(fontSize: 14)),
                  ],
                ),
              const Divider(height: 20),
              if (discount > 0)
                Row(
                  children: [
                    Expanded(child: Text('Discount ${discount.round()}%')),
                    Text('−${m(q.$5 - net)}', style: T.value.copyWith(fontSize: 14)),
                  ],
                ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'With ${_n('markup', 30).round()}% markup',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(m(each), style: vat > 0 ? T.value : T.hero),
                ],
              ),
              if (vat > 0)
                Row(
                  children: [
                    Expanded(
                      child: Text('With ${vat.round()}% VAT', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    Text(m(withVat), style: T.hero),
                  ],
                ),
              const SizedBox(height: 4),
              Text(
                '${_material ?? 'Filament'} at ${m(settings.pricePerKg(_material))}/kg · '
                '${_grams > 0 ? '${m(withVat / _grams)} per gram' : ''}'
                '${_hours > 0 ? ' · ${m(withVat / _hours)} per print hour' : ''}',
                style: T.caption.copyWith(color: C.muted),
              ),
              if (copies > 1)
                Row(
                  children: [
                    Expanded(child: Text('$copies copies')),
                    Text(m(withVat * copies), style: T.value),
                  ],
                ),
              if (atMin)
                Row(
                  children: [
                    Expanded(
                      child: Text('Minimum order applies', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                    Text(m(order), style: T.hero),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Does a part fit each saved printer? Uses the build volume each printer
/// reports, so it needs them online.
/// First-layer pictures of recent prints, side by side.
class _FirstLayers extends StatefulWidget {
  final MoonrakerClient client;
  final List<PrintJob> jobs;
  const _FirstLayers({required this.client, required this.jobs});
  @override
  State<_FirstLayers> createState() => _FirstLayersState();
}

class _FirstLayersState extends State<_FirstLayers> {
  late final _files = widget.client.snapshotFiles().catchError((_) => <String>[]);
  String _kind = 'first'; // or 'end': the picture when the print finished

  Future<List<(PrintJob, String)>> get _pics async {
    final files = await _files;
    return [
      for (final j in widget.jobs.take(60))
        if (snapshotsFor(j, files).where((f) => f.endsWith('__$_kind.jpg')).firstOrNull case final f?) (j, f),
    ].take(24).toList();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_kind == 'first' ? 'First layers' : 'Finished prints'),
      actions: [
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 'first', label: Text('First layer')),
            ButtonSegment(value: 'end', label: Text('Finished')),
          ],
          selected: {_kind},
          onSelectionChanged: (v) => setState(() => _kind = v.first),
        ),
        const SizedBox(width: 8),
      ],
    ),
    body: FutureBuilder<List<(PrintJob, String)>>(
      future: _pics,
      builder: (context, snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        if (snap.data!.isEmpty) {
          return const StateView.empty(
            Icons.photo_library_outlined,
            'No first-layer pictures yet. They come from your home bridge with a camera.',
          );
        }
        return GridView.extent(
          padding: const EdgeInsets.all(16),
          maxCrossAxisExtent: 320,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 4 / 3.6,
          children: [
            for (final (j, f) in snap.data!)
              Tile(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: FutureBuilder<Uint8List>(
                        future: widget.client.snapshotBytes(f),
                        builder: (_, s) => s.data == null
                            ? Container(color: C.surfaceHi)
                            : InteractiveViewer(child: Image.memory(s.data!, fit: BoxFit.cover)),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        '${jobOk(j) ? '✓' : '✕'} ${j.filename.split('/').last} · ${fmtDate(j.start)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: T.caption,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}
