// The pen plotter (Elegoo Neptune with plot macros on its pad): plot controls,
// pen setup, and writing text on an A4 page or a photo of a worksheet. Text is
// laid out by the plot service next to the home bridge (neptune/plotter/
// server.py, which wraps plot.py), reached like the slicer at /slicer/plot/*.
//
// Safety: nothing here moves the machine without a deliberate tap. Starting a
// plot, Home, Set origin and Cancel ask first; while it isn't homed only Home
// is offered.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:pdfx/pdfx.dart';

import 'moonraker.dart';
import 'plotter_data.dart';
import 'plotter_more.dart';
import 'plotter_more3.dart';
import 'plotter_tools.dart';
import 'plotter_widgets.dart';
import 'relay.dart';
import 'ui.dart';

part 'plotter_editor_more.dart';

const kPage = Size(210, 297); // A4, mm

/// Where the paper tray's lips cover the sheet (4 mm + 1 mm so the pen clears
/// them): left, right and the top (back) edge. The front is open. Same as the
/// plot service's LIPS, which refuses anything under them.
const kLips = EdgeInsets.fromLTRB(5, 5, 5, 0);

/// Pen colours: the plotter has one pen, so a colour is whichever pen is loaded.
const plotColours = {
  'black': Color(0xFF1B1B1F),
  'blue': Color(0xFF1E50D8),
  'red': Color(0xFFD32F2F),
  'green': Color(0xFF2E7D32),
  'purple': Color(0xFF7B1FA2),
  'orange': Color(0xFFEF6C00),
};

const drawModes = {
  'outline': ('Outline', 'Line art, logos, a printed page'),
  'sketch': ('Sketch', 'A photo as contour lines'),
  'shade': ('Shade', 'A photo with hatching, denser where darker'),
};

const plotStyles = {
  'hand': 'My handwriting',
  'neat': 'Neat',
  'bold': 'Bold',
  'cursive': 'Cursive',
  'script': 'Script',
  'serif': 'Serif',
  'gothic': 'Gothic',
};

/// One block of text on the page. [pos] is its top-left in mm on the paper.
class PlotBox {
  String text;
  String style;
  double em;
  bool mistakes;
  int seed;
  String colour;
  Offset pos;
  PlotBox({
    this.text = '',
    this.style = 'hand',
    this.em = 7,
    this.mistakes = true,
    int? seed,
    this.colour = 'blue',
    this.pos = const Offset(17, 23),
    this.isPicture = false,
  }) : seed = seed ?? math.Random().nextInt(1 << 30);

  // A picture drawn as pen lines (the Draw tab, or added on a page).
  final bool isPicture;
  String? picture; // base64 PNG, at most 1000 px wide
  double aspect = 1; // height / width
  String mode = 'sketch'; // outline, sketch, shade
  double width = 150; // mm
  double level = 0.5; // darkness threshold

  bool get hasContent => gen != null || (isPicture ? picture != null : text.trim().isNotEmpty);

  // From the plot service's preview: strokes relative to [pos] (mm, y down).
  List<List<Offset>> paths = const [];
  Size size = Size.zero;
  int seconds = 0;
  String? error;
  bool busy = false;

  // A generator from the plot service's catalog (the Make tab): its id and values.
  String? gen;
  Map<String, dynamic> params = {};

  /// Transforms (catalog `transforms`), text options (`text_options`) and an
  /// optional wrap width (mm); empty means the service's defaults.
  Map<String, dynamic> tf = {};
  Map<String, dynamic> opts = {};
  double? wrap;

  // Editor-only.
  bool locked = false, hidden = false;
  String label = '';

  Map<String, dynamic> toJson() {
    final j = gen != null
        ? <String, dynamic>{'gen': gen, 'params': params, 'x_mm': pos.dx, 'y_mm': pos.dy}
        : isPicture
        ? <String, dynamic>{
            'image': picture,
            'mode': mode,
            'w_mm': width,
            'x_mm': pos.dx,
            'y_mm': pos.dy,
            'level': level,
          }
        : <String, dynamic>{
            'text': text,
            'style': style,
            'em': em,
            'x_mm': pos.dx,
            'y_mm': pos.dy,
            'mistakes': mistakes ? 0.06 : 0,
            'seed': seed, // the same seed for preview and plot, so they match
            'width': ?wrap,
            if (opts.isNotEmpty) 'opts': opts,
          };
    if (tf.isNotEmpty) j['tf'] = tf;
    return j;
  }

  /// Everything needed to rebuild this box (designs, history, undo). With
  /// [images] false a picture is kept by reference in [imageCache].
  Map<String, dynamic> toStore({bool images = true}) => {
    'text': text,
    'style': style,
    'em': em,
    'mistakes': mistakes,
    'seed': seed,
    'colour': colour,
    'x': pos.dx,
    'y': pos.dy,
    'pic': isPicture,
    if (isPicture) ...{
      if (images) 'image': picture else 'imageRef': _ref(picture),
      'aspect': aspect,
      'mode': mode,
      'width': width,
      'level': level,
    },
    'gen': ?gen,
    if (params.isNotEmpty) 'params': params,
    if (tf.isNotEmpty) 'tf': tf,
    if (opts.isNotEmpty) 'opts': opts,
    'wrap': ?wrap,
    if (locked) 'locked': true,
    if (hidden) 'hidden': true,
    if (label.isNotEmpty) 'label': label,
  };

  static final imageCache = <String, String>{};
  static String? _ref(String? img) {
    if (img == null) return null;
    final k = '${img.length}:${img.hashCode}';
    imageCache[k] = img;
    return k;
  }

  factory PlotBox.fromStore(Map j) {
    final b = PlotBox(
      text: '${j['text'] ?? ''}',
      style: '${j['style'] ?? 'hand'}',
      em: ((j['em'] as num?) ?? 7).toDouble(),
      mistakes: j['mistakes'] != false,
      seed: (j['seed'] as num?)?.toInt(),
      colour: '${j['colour'] ?? 'blue'}',
      pos: Offset(((j['x'] as num?) ?? 17).toDouble(), ((j['y'] as num?) ?? 23).toDouble()),
      isPicture: j['pic'] == true,
    );
    b
      ..picture = j['image'] as String? ?? imageCache[j['imageRef']]
      ..aspect = ((j['aspect'] as num?) ?? 1).toDouble()
      ..mode = '${j['mode'] ?? 'sketch'}'
      ..width = ((j['width'] as num?) ?? 150).toDouble()
      ..level = ((j['level'] as num?) ?? 0.5).toDouble()
      ..gen = j['gen'] as String?
      ..params = ((j['params'] as Map?) ?? {}).cast<String, dynamic>()
      ..tf = ((j['tf'] as Map?) ?? {}).cast<String, dynamic>()
      ..opts = ((j['opts'] as Map?) ?? {}).cast<String, dynamic>()
      ..wrap = (j['wrap'] as num?)?.toDouble()
      ..locked = j['locked'] == true
      ..hidden = j['hidden'] == true
      ..label = '${j['label'] ?? ''}';
    return b;
  }

  /// A copy (new seed for text, so a duplicate isn't letter-for-letter the same).
  PlotBox copy({bool sameSeed = false}) {
    final c = PlotBox.fromStore(toStore(images: false));
    if (!sameSeed) c.seed = math.Random().nextInt(1 << 30);
    return c
      ..paths = paths
      ..size = size
      ..seconds = seconds;
  }

  /// Under the tray's lips or off the A4 sheet? Checks everything it draws,
  /// not just its top-left corner.
  String? get offPage => fitsIn(this, workArea(Offset.zero & kPage)) ? null : kOffPage;
}

const kOffPage = 'This runs under the paper tray\'s lips or off the page; move it in or make it smaller';

/// Boxes grouped by pen colour, in the order the colours first appear: one
/// G-code file (and one pen swap) per group.
List<(String, List<PlotBox>)> groupByColour(Iterable<PlotBox> boxes) {
  final groups = <String, List<PlotBox>>{};
  for (final b in boxes) {
    (groups[b.colour] ??= []).add(b);
  }
  return [for (final e in groups.entries) (e.key, e.value)];
}

/// The projective transform taking the four points [from] to [to] (each
/// top-left, top-right, bottom-right, bottom-left), as a Matrix4 for [Transform].
Matrix4 homography(List<Offset> from, List<Offset> to) {
  // Solve the 8 unknowns of [[a b c][d e f][g h 1]].
  final m = List.generate(8, (_) => List<double>.filled(9, 0));
  for (var i = 0; i < 4; i++) {
    final (x, y, u, v) = (from[i].dx, from[i].dy, to[i].dx, to[i].dy);
    m[2 * i].setAll(0, [x, y, 1, 0, 0, 0, -u * x, -u * y, u]);
    m[2 * i + 1].setAll(0, [0, 0, 0, x, y, 1, -v * x, -v * y, v]);
  }
  for (var c = 0; c < 8; c++) {
    var p = c;
    for (var r = c + 1; r < 8; r++) {
      if (m[r][c].abs() > m[p][c].abs()) p = r;
    }
    final t = m[c];
    m[c] = m[p];
    m[p] = t;
    if (m[c][c].abs() < 1e-12) return Matrix4.identity(); // degenerate corners
    for (var r = 0; r < 8; r++) {
      if (r == c) continue;
      final k = m[r][c] / m[c][c];
      for (var j = c; j < 9; j++) {
        m[r][j] -= k * m[c][j];
      }
    }
  }
  final h = [for (var i = 0; i < 8; i++) m[i][8] / m[i][i]];
  // Column-major; z passes through.
  return Matrix4(h[0], h[3], 0, h[6], h[1], h[4], 0, h[7], 0, 0, 1, 0, h[2], h[5], 0, 1);
}

/// The plot service through the home bridge (or the slicer address).
class PlotApi {
  final http.Client h;
  PlotApi(this.h);

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
    final r = await h.post(
      Uri(scheme: 'http', host: 'bridge', path: '/slicer/plot/$path'),
      headers: {'content-type': 'application/json'},
      body: jsonEncode(body),
    );
    Map<String, dynamic>? j;
    try {
      j = (jsonDecode(r.body) as Map).cast<String, dynamic>();
    } catch (_) {}
    if (r.statusCode == 200 && j != null) return j;
    if (r.statusCode == 502 || (r.statusCode == 404 && j?['error'] == null)) {
      throw MoonrakerError('The plot service isn\'t running next to this printer\'s home bridge.');
    }
    throw MoonrakerError('${j?['error'] ?? 'Plot service error (HTTP ${r.statusCode})'}');
  }

  Future<Map<String, dynamic>> preview(PlotBox b) => _post('preview', b.toJson());

  /// Makes the G-code and uploads it (never starts it). Returns {file, seconds}.
  /// [plot] carries the catalog's plot options (speed and so on).
  Future<Map<String, dynamic>> send(String name, List<PlotBox> boxes, {Map<String, dynamic> plot = const {}}) =>
      _post('send', {
        'name': name,
        'boxes': [for (final b in boxes) b.toJson()],
        if (plot.isNotEmpty) 'plot': plot,
        'start': false,
      });

  /// What the service can make; [PlotCatalog.empty] if it is older than the catalog.
  Future<PlotCatalog> catalog() async {
    final r = await h.get(Uri(scheme: 'http', host: 'bridge', path: '/slicer/plot/catalog'));
    if (r.statusCode == 404) return PlotCatalog.empty;
    if (r.statusCode == 502) {
      throw MoonrakerError('The plot service isn\'t running next to this printer\'s home bridge.');
    }
    if (r.statusCode != 200) throw MoonrakerError('Plot service error (HTTP ${r.statusCode})');
    return PlotCatalog.fromJson(jsonDecode(r.body) as Map);
  }
}

/// An uploaded file waiting for its pen.
class PlotStep {
  final String file, colour;
  final int seconds;
  bool started = false;
  PlotStep(this.file, this.colour, this.seconds);
}

class PlotterPage extends StatefulWidget {
  final Printer printer;
  final MoonrakerClient client;
  const PlotterPage({super.key, required this.printer, required this.client});
  @override
  State<PlotterPage> createState() => _PlotterPageState();
}

class _PlotterPageState extends State<PlotterPage> {
  int _tab = 0;
  final _steps = <PlotStep>[];
  int _filesEpoch = 0;

  /// Write, On a page, Draw, Make: so History can open a design in its tab.
  final _editors = List.generate(4, (_) => GlobalKey<PlotEditorState>());

  @override
  void initState() {
    super.initState();
    loadPens().then((_) => mounted ? setState(() {}) : null);
  }

  void _open(PlotRecord r) {
    final i = PlotEditorState.tabOf(r.design);
    setState(() => _tab = i + 1);
    _editors[i].currentState?.loadDesign(r.design);
    toast(context, 'Opened ${r.name}. Send uploads it again; nothing starts by itself.');
  }

  void _sent(List<PlotStep> steps) {
    setState(() {
      _steps
        ..clear()
        ..addAll(steps);
      _filesEpoch++;
      _tab = 0;
    });
    toast(context, 'Uploaded. Load the ${steps.first.colour.toUpperCase()} pen, then tap Plot.');
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.client;
    return Scaffold(
      appBar: AppBar(
        title: StreamBuilder<PrinterStatus>(
          stream: c.stream,
          initialData: c.status,
          builder: (_, snap) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.printer.name, overflow: TextOverflow.ellipsis, style: T.title),
              Text(
                plotSummary(snap.data!),
                style: T.caption.copyWith(color: C.muted, fontWeight: FontWeight.w400),
              ),
            ],
          ),
        ),
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          _ControlTab(
            client: c,
            steps: _steps,
            filesEpoch: _filesEpoch,
            onClear: () => setState(_steps.clear),
            onOpen: _open,
          ),
          PlotEditor(key: _editors[0], client: c, worksheet: false, onSent: _sent),
          PlotEditor(key: _editors[1], client: c, worksheet: true, onSent: _sent),
          PlotEditor(key: _editors[2], client: c, worksheet: true, draw: true, onSent: _sent),
          PlotEditor(key: _editors[3], client: c, worksheet: true, make: true, onSent: _sent),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.gesture_rounded), label: 'Plot'),
          NavigationDestination(icon: Icon(Icons.edit_rounded), label: 'Write'),
          NavigationDestination(icon: Icon(Icons.description_rounded), label: 'On a page'),
          NavigationDestination(icon: Icon(Icons.draw_rounded), label: 'Draw'),
          NavigationDestination(icon: Icon(Icons.auto_awesome_rounded), label: 'Make'),
        ],
      ),
    );
  }
}

/// "Not homed", "Plotting 42%", "Ready" ...
String plotSummary(PrinterStatus s) {
  if (!s.online) return 'Offline';
  if (s.klippy != 'ready') return 'Klipper ${s.klippy}';
  if (s.state == 'printing') return 'Plotting ${(s.progress * 100).round()}%';
  if (s.state == 'paused') return 'Paused';
  return s.homed ? 'Ready' : 'Not homed';
}

// --- Plot tab: status, queue, pen setup, files --------------------------------

class _ControlTab extends StatelessWidget {
  final MoonrakerClient client;
  final List<PlotStep> steps;
  final int filesEpoch;
  final VoidCallback onClear;
  final void Function(PlotRecord) onOpen;
  const _ControlTab({
    required this.client,
    required this.steps,
    required this.filesEpoch,
    required this.onClear,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) => StreamBuilder<PrinterStatus>(
    stream: client.stream,
    initialData: client.status,
    builder: (context, snap) {
      final s = snap.data!;
      final ready = s.online && s.klippy == 'ready';
      final active = s.state == 'printing' || s.state == 'paused';
      final idle = ready && s.homed && !active;
      return ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _status(context, s, ready, active),
          if (steps.isNotEmpty) ...[const SizedBox(height: 12), _queue(context, idle)],
          if (idle) ...[const SizedBox(height: 12), _pen(context, s)],
          const SizedBox(height: 12),
          if (s.online) _PlotFiles(key: ValueKey('$filesEpoch'), client: client, canPlot: idle),
          if (s.online) const SizedBox(height: 12),
          PlotHistoryPanel(key: ValueKey('h$filesEpoch'), onOpen: onOpen),
          const SizedBox(height: 12),
          Panel(
            title: 'Pens',
            icon: Icons.palette_rounded,
            child: ValueListenableBuilder(
              valueListenable: penBook,
              builder: (context, pens, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in pens)
                        Chip(
                          avatar: CircleAvatar(backgroundColor: Color(p.argb)),
                          label: Text(p.name),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: OutlinedButton.icon(
                      onPressed: () => showPenLibrary(context),
                      icon: const Icon(Icons.edit_rounded),
                      label: const Text('Edit pens'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'The pens you own. Boxes pick one by name, and each pen gets its own file and swap.',
                    style: T.caption.copyWith(color: C.muted),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _status(BuildContext context, PrinterStatus s, bool ready, bool active) {
    final pos = s.toolPosition;
    String p(int i) => pos.length > i ? pos[i].toStringAsFixed(1) : '—';
    final left = s.progress > 0.01 ? s.printDuration * (1 - s.progress) / s.progress : null;
    return Panel(
      title: 'Plotter',
      icon: Icons.gesture_rounded,
      trailing: s.online ? StatusPill(state: s.state, online: s.online, dense: true) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!s.online) ...[
            Hint(client.linkError == null ? 'Connecting…' : 'Can\'t reach the plotter\'s pad.', color: C.muted),
            if (client.linkError != null) ...[
              const SizedBox(height: 8),
              Text(
                'Check that the YUMI pad is switched on and its screen shows Wi-Fi connected, then wait a minute. '
                'If it got a new address, change it under Edit printer (now ${client.host}).\n\n${client.linkError}',
                style: T.caption.copyWith(color: C.muted),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Write, On a page and Draw still preview, so you can prepare a plot now; Send works once the pad is back.',
              style: T.caption.copyWith(color: C.muted),
            ),
          ] else if (s.klippy != 'ready')
            Hint('Klipper is ${s.klippy}. ${s.klippyMessage ?? ''}'.trim(), color: C.danger)
          else ...[
            if (!s.homed) ...[
              const Hint('Not homed. Home it before plotting (it forgets after a restart).'),
              const SizedBox(height: 12),
            ],
            StatGrid(
              columns: 3,
              children: [
                StatTile(label: 'X', value: p(0)),
                StatTile(label: 'Y', value: p(1)),
                StatTile(label: 'Z', value: p(2)),
              ],
            ),
            if (active) ...[
              const SizedBox(height: 12),
              Text(s.filename?.split('/').last ?? '', overflow: TextOverflow.ellipsis, style: T.value),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: s.progress),
              const SizedBox(height: 12),
              StatGrid(
                columns: 3,
                children: [
                  StatTile(label: 'Progress', value: '${(s.progress * 100).round()}%'),
                  StatTile(label: 'Elapsed', value: fmtDuration(s.printDuration)),
                  StatTile(label: 'Left', value: left == null ? '—' : fmtDuration(left)),
                ],
              ),
            ],
          ],
          if (ready) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (s.state == 'printing')
                  FilledButton.tonalIcon(
                    onPressed: () => run(context, client.pause, done: 'Pausing'),
                    icon: const Icon(Icons.pause_rounded),
                    label: const Text('Pause'),
                  ),
                if (s.state == 'paused')
                  FilledButton.icon(
                    onPressed: () => run(context, client.resume, done: 'Resuming'),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Resume'),
                  ),
                if (active)
                  OutlinedButton.icon(
                    onPressed: () async {
                      if (await confirm(
                            context,
                            'Cancel this plot?',
                            message: 'The pen lifts and the plot stops. It can\'t be resumed.',
                            action: 'Cancel plot',
                            danger: true,
                          ) &&
                          context.mounted) {
                        run(context, client.cancel, done: 'Cancelled');
                      }
                    },
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('Cancel'),
                  ),
                if (!active && !s.homed) _homeButton(context, filled: true),
                FilterChip(
                  avatar: const Icon(Icons.lightbulb_outline_rounded, size: 18),
                  label: const Text('Light'),
                  selected: s.plotLight,
                  onSelected: (on) => run(context, () => client.gcode('SET_LED LED=LED_Light WHITE=${on ? 1 : 0}')),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _homeButton(BuildContext context, {bool filled = false}) {
    Future<void> go() async {
      if (await confirm(
            context,
            'Home the plotter?',
            message:
                'The head and bed move to their end stops. Clear the bed of anything but the paper tray, '
                'and keep hands away.',
            action: 'Home',
          ) &&
          context.mounted) {
        run(context, () => client.gcode('G28'), done: 'Homed');
      }
    }

    const icon = Icon(Icons.home_rounded);
    const label = Text('Home');
    return filled
        ? FilledButton.icon(onPressed: go, icon: icon, label: label)
        : OutlinedButton.icon(onPressed: go, icon: icon, label: label);
  }

  Widget _queue(BuildContext context, bool idle) => Panel(
    title: 'Ready to plot',
    icon: Icons.playlist_play_rounded,
    trailing: TextButton(onPressed: onClear, child: const Text('Clear')),
    child: Column(
      children: [
        for (final (i, st) in steps.indexed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(radius: 10, backgroundColor: penColor(st.colour)),
            title: Text('${i == 0 ? 'Load' : 'Swap to'} the ${st.colour.toUpperCase()} pen'),
            subtitle: Text('${st.file} · about ${fmtDuration(st.seconds)}'),
            trailing: st.started
                ? Icon(Icons.check_rounded, color: C.accent)
                : FilledButton(
                    // One at a time, in order: the earlier colours first.
                    onPressed: idle && steps.take(i).every((e) => e.started)
                        ? () async {
                            if (await confirm(
                                  context,
                                  'Load the ${st.colour.toUpperCase()} pen',
                                  message:
                                      'With the ${st.colour} pen in the holder and paper in the tray, '
                                      'plot ${st.file} (about ${fmtDuration(st.seconds)})? '
                                      'The plotter starts moving straight away.',
                                  action: 'Plot',
                                ) &&
                                context.mounted) {
                              await run(context, () async {
                                await client.startPrint(st.file);
                                st.started = true;
                              }, done: 'Plotting ${st.file}');
                            }
                          }
                        : null,
                    child: const Text('Plot'),
                  ),
          ),
      ],
    ),
  );

  Widget _pen(BuildContext context, PrinterStatus s) {
    final v = s.plotVars;
    final down = (v['plot_zdown'] as num?)?.toDouble();
    void setDown(double z) => run(
      context,
      () => client.gcode('SAVE_VARIABLE VARIABLE=plot_zdown VALUE=${math.max(0, z).toStringAsFixed(2)}'),
    );
    return Panel(
      title: 'Pen setup',
      icon: Icons.edit_note_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => run(context, () => client.gcode('PEN_UP')),
                icon: const Icon(Icons.north_rounded),
                label: const Text('Pen up'),
              ),
              OutlinedButton.icon(
                onPressed: () => run(context, () => client.gcode('PEN_DOWN')),
                icon: const Icon(Icons.south_rounded),
                label: const Text('Pen down'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: Text('Pen-down height', style: T.small)),
              IconButton(
                tooltip: 'Lower 0.1 mm (presses harder)',
                onPressed: down == null ? null : () => setDown(down - 0.1),
                icon: const Icon(Icons.remove_rounded),
              ),
              SizedBox(
                width: 64,
                child: Text(
                  down == null ? '—' : 'Z ${down.toStringAsFixed(2)}',
                  textAlign: TextAlign.center,
                  style: T.value,
                ),
              ),
              IconButton(
                tooltip: 'Raise 0.1 mm (lighter)',
                onPressed: down == null ? null : () => setDown(down + 0.1),
                icon: const Icon(Icons.add_rounded),
              ),
            ],
          ),
          Text(
            'Lift ${v['plot_lift'] ?? '—'} mm between strokes · origin X${v['plot_ox'] ?? '—'} Y${v['plot_oy'] ?? '—'}. '
            'The new height applies at the next Pen down.',
            style: T.caption.copyWith(color: C.muted),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final pos = s.toolPosition;
                  final at = pos.length > 1 ? ' (X${pos[0].toStringAsFixed(1)} Y${pos[1].toStringAsFixed(1)})' : '';
                  if (await confirm(
                        context,
                        'Set the origin here?',
                        message:
                            'Saves where the pen is now$at as the top-left of the writing area. '
                            'Text placed on the page was measured for the current origin, so it will land '
                            'somewhere else until the page is measured again.',
                        action: 'Set origin',
                      ) &&
                      context.mounted) {
                    run(context, () => client.gcode('PLOT_SET_ORIGIN'), done: 'Origin saved');
                  }
                },
                icon: const Icon(Icons.my_location_rounded),
                label: const Text('Set origin'),
              ),
              _homeButton(context),
            ],
          ),
        ],
      ),
    );
  }
}

/// Pen G-code in the gcodes root, newest first.
class _PlotFiles extends StatefulWidget {
  final MoonrakerClient client;
  final bool canPlot;
  const _PlotFiles({super.key, required this.client, required this.canPlot});
  @override
  State<_PlotFiles> createState() => _PlotFilesState();
}

class _PlotFilesState extends State<_PlotFiles> {
  late Future<List<GcodeFile>> _files = _load();

  Future<List<GcodeFile>> _load() async {
    final (_, files) = await widget.client.directory('');
    return files.where((f) => f.name.toLowerCase().endsWith('.gcode')).toList()
      ..sort((a, b) => b.modified.compareTo(a.modified));
  }

  @override
  Widget build(BuildContext context) => Panel(
    title: 'Files',
    icon: Icons.folder_rounded,
    trailing: IconButton(
      tooltip: 'Refresh',
      onPressed: () => setState(() => _files = _load()),
      icon: const Icon(Icons.refresh_rounded),
    ),
    child: FutureBuilder<List<GcodeFile>>(
      future: _files,
      builder: (context, snap) {
        if (snap.hasError) return Text(cleanError('${snap.error}'), style: T.small.copyWith(color: C.muted));
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        if (snap.data!.isEmpty) return Text('No files yet', style: T.small.copyWith(color: C.muted));
        return Column(
          children: [
            for (final f in snap.data!)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(f.name, overflow: TextOverflow.ellipsis),
                subtitle: Text('${fmtBytes(f.size)} · ${fmtAgo(f.modified)}'),
                trailing: OutlinedButton(
                  onPressed: widget.canPlot
                      ? () async {
                          if (await confirm(
                                context,
                                'Plot ${f.name}?',
                                message:
                                    'Load the right pen and put the paper in first. '
                                    'The plotter starts moving straight away.',
                                action: 'Plot',
                              ) &&
                              context.mounted) {
                            run(context, () => widget.client.startPrint(f.path), done: 'Plotting ${f.name}');
                          }
                        }
                      : null,
                  child: const Text('Plot'),
                ),
              ),
            if (!widget.canPlot) Hint('Home the plotter, and wait for it to be idle, to plot a file.', color: C.muted),
          ],
        );
      },
    ),
  );
}

// --- Write / On a page / Draw / Make -------------------------------------------

/// A photo or PDF page shown as the paper, straightened by its four corners.
class _Background {
  final Uint8List bytes;
  final Size size; // image pixels
  List<Offset> corners; // top-left, top-right, bottom-right, bottom-left (image px)
  _Background(this.bytes, this.size)
    : corners = [Offset.zero, Offset(size.width, 0), Offset(size.width, size.height), Offset(0, size.height)];
}

/// What the page shows besides the boxes. Screen only; nothing here is plotted.
class PlotView {
  double zoom = 1, gridStep = 5, nudge = 1;
  bool grid = false, snap = false, rulers = false, frames = true, moves = false, origin = false, centre = false;
  bool starts = false, numbers = false, dim = false;
  int paperColour = 0xFFFFFFFF;
  String units = 'mm';
  Guide? guide;
  PaperPreset paper = kA4;
  bool landscape = false;

  Rect get paperArea => paperRect(paper, landscape: landscape);

  Map<String, dynamic> toJson() => {
    'zoom': zoom,
    'gridStep': gridStep,
    'nudge': nudge,
    'grid': grid,
    'snap': snap,
    'rulers': rulers,
    'frames': frames,
    'moves': moves,
    'origin': origin,
    'centre': centre,
    'starts': starts,
    'numbers': numbers,
    'dim': dim,
    'paperColour': paperColour,
    'units': units,
    'guide': guide?.name,
    'paper': paper.name,
    'landscape': landscape,
  };

  void load(Map j) {
    double d(String k, double f) => ((j[k] as num?) ?? f).toDouble();
    zoom = d('zoom', 1);
    gridStep = d('gridStep', 5);
    nudge = d('nudge', 1);
    grid = j['grid'] == true;
    snap = j['snap'] == true;
    rulers = j['rulers'] == true;
    frames = j['frames'] != false;
    moves = j['moves'] == true;
    origin = j['origin'] == true;
    centre = j['centre'] == true;
    starts = j['starts'] == true;
    numbers = j['numbers'] == true;
    dim = j['dim'] == true;
    paperColour = ((j['paperColour'] as num?) ?? 0xFFFFFFFF).toInt();
    units = kUnits.contains(j['units']) ? '${j['units']}' : 'mm';
    guide = kGuides.where((g) => g.name == j['guide']).firstOrNull;
    paper = kPapers.where((p) => p.name == j['paper']).firstOrNull ?? kA4;
    landscape = j['landscape'] == true && paperFits(paper, landscape: true);
  }
}

const kZooms = [1.0, 1.5, 2.0, 3.0, 4.0, 6.0, 8.0];
const kGridSteps = [1.0, 2.0, 2.5, 5.0, 10.0, 20.0, 25.4];
const kNudgeSteps = [0.1, 0.25, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0];
const kEmPresets = [3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 10.0, 12.0, 14.0, 20.0];

class PlotEditor extends StatefulWidget {
  final MoonrakerClient client;

  /// "Write on this page": a page photo behind, any number of boxes.
  final bool worksheet;

  /// "Draw": starts with a picture instead of text.
  final bool draw;

  /// "Make": patterns from the plot service's catalog; starts empty.
  final bool make;
  final void Function(List<PlotStep>) onSent;

  /// For tests: a ready API instead of the home bridge.
  final PlotApi? api;
  const PlotEditor({
    super.key,
    required this.client,
    required this.worksheet,
    this.draw = false,
    this.make = false,
    required this.onSent,
    this.api,
  });
  @override
  State<PlotEditor> createState() => PlotEditorState();
}

class PlotEditorState extends State<PlotEditor> {
  late final List<List<PlotBox>> _pages = [
    [if (!widget.make) _firstBox()],
  ];
  int _page = 0;
  int _sel = 0;
  final _text = TextEditingController();
  final _timers = <PlotBox, Timer>{};
  final _asked = <PlotBox, String>{}; // the newest preview asked for, per box
  final _focus = FocusNode(debugLabel: 'plot page');
  final _undo = UndoStack();
  String? _lastTag;
  final view = PlotView();
  Map<String, dynamic> _plot = {};
  String _mergeRows = '';
  _Background? _bg;
  PlotApi? _api;
  void Function() _release = () {};
  bool _sending = false;
  String? _bgError;
  final _mergeCtl = TextEditingController();
  int _mergeAt = 0;
  (String, Map<String, dynamic>)? _clip; // copied pattern settings
  Map<String, Map<String, Map<String, dynamic>>> _myPresets = {};
  String _prefix = '', _penOrder = 'placed';
  bool _statsAll = false;
  Timer? _autosave;

  void _ss(VoidCallback f) => setState(f);

  /// Previews already fetched, by request (so undo and re-opening are instant).
  static final _cache = <String, (List<List<Offset>>, Size, int, String?)>{};

  PlotBox _firstBox() => PlotBox(
    isPicture: widget.draw,
    pos: widget.draw ? const Offset(10, 10) : (widget.worksheet ? const Offset(20, 40) : const Offset(17, 23)),
  );

  String get _kind => widget.make ? 'make' : (widget.draw ? 'draw' : (widget.worksheet ? 'page' : 'write'));

  /// Which editor (0 Write, 1 On a page, 2 Draw, 3 Make) a saved design belongs in.
  static int tabOf(String design) {
    try {
      return switch ((jsonDecode(design) as Map)['kind']) {
        'write' => 0,
        'draw' => 2,
        'make' => 3,
        _ => 1,
      };
    } catch (_) {
      return 1;
    }
  }

  List<PlotBox> get _boxes => _pages[_page];

  /// The boxes on the page shown (tests look at their previews).
  @visibleForTesting
  List<PlotBox> get pageBoxes => _boxes;
  PlotBox? get _box => _boxes.isEmpty ? null : _boxes[_sel.clamp(0, _boxes.length - 1)];
  PlotCatalog get _cat => plotCatalog.value ?? PlotCatalog.empty;

  @override
  void initState() {
    super.initState();
    _api = widget.api;
    plotCatalog.addListener(_onCatalog);
    loadCatalog(() => _call((a) => a.catalog()));
    PlotStore.prefs().then((p) {
      final v = p['view.$_kind'];
      if (v is Map && mounted) setState(() => view.load(v));
      final o = p['plot'];
      if (o is Map && mounted) setState(() => _plot = o.cast<String, dynamic>());
      final mine = p['presets'];
      if (mine is Map && mounted) {
        setState(
          () => _myPresets = {
            for (final g in mine.entries)
              '${g.key}': {
                for (final e in (g.value as Map).entries) '${e.key}': (e.value as Map).cast<String, dynamic>(),
              },
          },
        );
      }
      if (mounted) {
        setState(() {
          _prefix = '${p['prefix'] ?? ''}';
          _penOrder = '${p['penOrder'] ?? 'placed'}';
        });
      }
    });
  }

  void _onCatalog() => mounted ? setState(() {}) : null;

  @override
  void dispose() {
    plotCatalog.removeListener(_onCatalog);
    for (final t in _timers.values) {
      t.cancel();
    }
    _text.dispose();
    _mergeCtl.dispose();
    _autosave?.cancel();
    _focus.dispose();
    _release();
    super.dispose();
  }

  Future<void> _savePrefs() async {
    final p = await PlotStore.prefs();
    p['view.$_kind'] = view.toJson();
    p['plot'] = _plot;
    p['prefix'] = _prefix;
    p['penOrder'] = _penOrder;
    await PlotStore.setPrefs(p);
  }

  /// Shows [g] behind the page (on screen only), as the Guide lines picker does.
  void setGuide(Guide? g) => _setView(() => view.guide = g);

  void _setView(void Function() f) {
    setState(f);
    _savePrefs();
  }

  /// [f] on the plot service; once more on a fresh link if the relay link dropped.
  Future<V> _call<V>(Future<V> Function(PlotApi) f) async {
    final a = await _link();
    try {
      return await f(a);
    } on RelayError {
      if (widget.api != null) rethrow;
      return f(await _link(dead: a));
    }
  }

  Future<PlotApi>? _linking;

  /// The link to the plot service. Calls made at the same moment (the catalog
  /// and several previews) share one link instead of each opening its own and
  /// leaving the others open; [dead] is replaced once, however many saw it drop.
  Future<PlotApi> _link({PlotApi? dead}) {
    final a = _api;
    if (a != null && !identical(a, dead)) return Future.value(a);
    return _linking ??= () async {
      try {
        if (_api != null) {
          _release();
          _release = () {};
          _api = null;
        }
        final (h, release) = await widget.client.bridgeClient();
        if (!mounted) {
          release(); // the editor closed while connecting
          throw MoonrakerError('Closed');
        }
        _release = release;
        return _api = PlotApi(h);
      } finally {
        _linking = null;
      }
    }();
  }

  // --- Undo ----------------------------------------------------------------------

  String _snapshot() => jsonEncode({
    'pages': [
      for (final p in _pages) [for (final b in p) b.toStore(images: false)],
    ],
    'page': _page,
    'sel': _sel,
  });

  /// Remember the state before a change. Changes with the same [tag] (typing
  /// in one box, dragging one slider) make one undo step.
  void _mark([String tag = '']) {
    _autosaveSoon(); // every change, even the 20th letter of one typing step
    if (tag.isNotEmpty && tag == _lastTag) return;
    _undo.push(_snapshot());
    _lastTag = tag.isEmpty ? null : tag;
  }

  void _restore(String snap) {
    final j = jsonDecode(snap) as Map;
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    final pages = [
      for (final p in j['pages'] as List) [for (final b in p as List) PlotBox.fromStore(b as Map)],
    ];
    setState(() {
      _pages
        ..clear()
        ..addAll(pages.isEmpty ? [<PlotBox>[]] : pages);
      _page = ((j['page'] as num?) ?? 0).toInt().clamp(0, _pages.length - 1);
      _sel = ((j['sel'] as num?) ?? 0).toInt();
    });
    for (final p in _pages) {
      for (final b in p) {
        if (b.hasContent && !_fromCache(b)) _changed(b, now: true);
      }
    }
    _text.text = _box?.text ?? '';
  }

  void _undoIt() {
    final s = _undo.undo(_snapshot());
    if (s != null) _restore(s);
    _lastTag = null;
  }

  void _redoIt() {
    final s = _undo.redo(_snapshot());
    if (s != null) _restore(s);
    _lastTag = null;
  }

  // --- Designs -----------------------------------------------------------------

  /// The whole editor as JSON: pages of boxes, paper, plot options, merge rows.
  String designJson() => jsonEncode({
    'v': 1,
    'kind': _kind,
    'pages': [
      for (final p in _pages) [for (final b in p) b.toStore()],
    ],
    'paper': view.paper.name,
    'landscape': view.landscape,
    if (_plot.isNotEmpty) 'plot': _plot,
    if (_mergeRows.isNotEmpty) 'merge': _mergeRows,
  });

  void loadDesign(String json) {
    final Map j;
    try {
      j = jsonDecode(json) as Map;
      if (j['pages'] is! List) throw const FormatException();
    } catch (_) {
      toast(context, 'That isn\'t a plotter design');
      return;
    }
    _mark();
    setState(() {
      view.paper = kPapers.where((p) => p.name == j['paper']).firstOrNull ?? view.paper;
      view.landscape = j['landscape'] == true && paperFits(view.paper, landscape: true);
      if (j['plot'] is Map) _plot = (j['plot'] as Map).cast<String, dynamic>();
      _mergeRows = '${j['merge'] ?? ''}';
      _mergeCtl.text = _mergeRows;
    });
    _restore(jsonEncode({'pages': j['pages'], 'page': 0, 'sel': 0}));
  }

  void _loadTemplate(PlotTemplate t) {
    _mark();
    final colour = _box?.colour ?? 'blue';
    final boxes = [
      for (final tb in t.boxes)
        PlotBox(text: tb.text, style: tb.style, em: tb.em, colour: colour, pos: Offset(tb.x, tb.y))..wrap = tb.width,
    ];
    if (widget.worksheet) {
      // Add to the page; keep what is there unless it is one empty box.
      if (_boxes.length == 1 && !_boxes.first.hasContent) _boxes.clear();
      _boxes.addAll(boxes);
      _select(_boxes.length - 1);
    } else {
      // Write has one box: the template's text joined.
      final b = _boxes.first;
      b
        ..text = t.boxes.map((e) => e.text).join('\n\n')
        ..style = t.boxes.last.style
        ..em = t.boxes.last.em
        ..pos = Offset(t.boxes.first.x, t.boxes.first.y);
      _select(0);
    }
    for (final b in widget.worksheet ? boxes : [_boxes.first]) {
      _changed(b, now: true);
    }
  }

  Future<void> _saveDesign() async {
    final name = await askText(context, 'Save design', hint: 'Name', action: 'Save');
    if (name == null || name.trim().isEmpty) return;
    await PlotStore.saveDesign(name.trim(), designJson());
    if (mounted) toast(context, 'Saved "${name.trim()}"');
  }

  Future<void> _openDesign() async {
    final d = await PlotStore.designs();
    if (!mounted) return;
    if (d.isEmpty) return toast(context, 'No saved designs yet. Save one first.');
    final pick = await pickFromList<String>(context, 'Saved designs', [
      for (final e in d.entries)
        PickItem(
          e.key,
          e.key,
          group: switch (tabOf(e.value)) {
            0 => 'Write',
            2 => 'Draw',
            3 => 'Make',
            _ => 'On a page',
          },
        ),
    ]);
    if (pick == null || !mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(pick),
        children: [
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'open'), child: const Text('Open')),
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'rename'), child: const Text('Rename')),
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'copy'), child: const Text('Duplicate')),
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, 'delete'), child: const Text('Delete')),
        ],
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'open':
        loadDesign(d[pick]!);
      case 'rename':
        final n = await askText(context, 'Rename design', initial: pick, action: 'Rename');
        if (n != null && n.trim().isNotEmpty && n.trim() != pick) {
          await PlotStore.saveDesign(n.trim(), d[pick]!);
          await PlotStore.deleteDesign(pick);
        }
      case 'copy':
        await PlotStore.saveDesign('$pick copy', d[pick]!);
      case 'delete':
        if (await confirm(context, 'Delete "$pick"?', action: 'Delete', danger: true)) {
          await PlotStore.deleteDesign(pick);
        }
    }
  }

  Future<void> _exportSvg({bool copy = false}) async {
    final svg = designSvg(_boxes, colours: penArgb());
    if (copy) {
      await Clipboard.setData(ClipboardData(text: svg));
      if (mounted) toast(context, 'SVG copied');
      return;
    }
    try {
      final path = await FilePicker.saveFile(
        dialogTitle: 'Save SVG',
        fileName: 'plot_page${_page + 1}.svg',
        bytes: Uint8List.fromList(utf8.encode(svg)),
      );
      if (path != null && mounted) toast(context, 'Saved $path');
    } catch (e) {
      await Clipboard.setData(ClipboardData(text: svg));
      if (mounted) toast(context, 'Couldn\'t save a file here, so the SVG was copied instead');
    }
  }

  Future<void> _pasteDesign() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (!mounted) return;
    if (t == null || t.trim().isEmpty) return toast(context, 'The clipboard is empty');
    loadDesign(t);
  }

  // --- Preview -----------------------------------------------------------------

  bool _fromCache(PlotBox b) {
    final c = _cache[jsonEncode(b.toJson())];
    if (c == null) return false;
    b
      ..paths = c.$1
      ..size = c.$2
      ..seconds = c.$3
      ..error = c.$4;
    return true;
  }

  void _changed(PlotBox b, {bool now = false}) {
    // A finished edit (slider let go, chip tapped) closes its undo step, so the
    // next drag of the same slider is a step of its own.
    if (now) _lastTag = null;
    setState(() {});
    _timers[b]?.cancel();
    if (!b.hasContent) {
      setState(() {
        b.paths = const [];
        b.size = Size.zero;
        b.error = null;
      });
      return;
    }
    if (_fromCache(b)) {
      _settle(b);
      setState(() {});
      return;
    }
    _timers[b] = Timer(Duration(milliseconds: now ? 0 : 450), () => _preview(b));
  }

  Future<void> _preview(PlotBox b) async {
    if (!mounted) return;
    setState(() => b.busy = true);
    final key = jsonEncode(b.toJson());
    _asked[b] = key;
    try {
      final r = await _call((a) => a.preview(b));
      final box = (r['boxes'] as List).first as Map;
      final paths = [
        for (final s in box['paths'] as List)
          [for (final p in s as List) Offset(((p as List)[0] as num).toDouble(), (p[1] as num).toDouble())],
      ];
      final size = Size((box['w'] as num).toDouble(), (box['h'] as num).toDouble());
      _cache[key] = (paths, size, (r['seconds'] as num).toInt(), r['error'] as String?);
      if (_cache.length > 200) _cache.remove(_cache.keys.first);
      // A newer preview of this box was asked for while this one was on its
      // way: don't paint these older lines over it.
      if (_asked[b] != key) return;
      b
        ..paths = paths
        ..size = size
        ..seconds = _cache[key]!.$3
        ..error = _cache[key]!.$4;
      _settle(b);
    } catch (e) {
      if (_asked[b] != key) return;
      b.error = cleanError('$e');
    } finally {
      if (_asked[b] == key) {
        _asked.remove(b);
        if (mounted) setState(() => b.busy = false);
      }
    }
  }

  /// Off the paper preset, or under the tray's lips?
  String? _paperProblem(PlotBox b) {
    if (view.paper == kA4) return null;
    final r = coverRect(b);
    if (r.isEmpty) return null;
    return view.paperArea.inflate(0.01).contains(r.topLeft) && view.paperArea.inflate(0.01).contains(r.bottomRight)
        ? null
        : 'This runs off the ${view.paper.name}; move it in or make it smaller';
  }

  String? _placeProblem(PlotBox b) => b.offPage ?? _paperProblem(b);

  /// A fresh preview arrived: keep the box in, then flag it if it still can't fit.
  void _settle(PlotBox b) {
    if (b.error != null) return;
    final before = b.pos;
    _keepIn(b);
    b.error = _placeProblem(b);
    // Text wraps where it starts: moved text needs a new preview.
    if (b.pos != before && !b.isPicture && b.gen == null) {
      Future.microtask(() => mounted ? _changed(b, now: true) : null);
    }
  }

  /// Placement errors are worked out by the app; recheck them when the paper changes.
  void _recheck() {
    for (final p in _pages) {
      for (final b in p) {
        if (b.paths.isEmpty || b.busy) continue;
        if (b.error == null || b.error == kOffPage || b.error!.startsWith('This runs off the')) {
          b.error = null;
          _settle(b);
        }
      }
    }
  }

  // --- Boxes -------------------------------------------------------------------

  void _select(int i) {
    setState(() => _sel = i.clamp(0, math.max(0, _boxes.length - 1)));
    _text.text = _box?.text ?? '';
    _lastTag = null;
  }

  void _add(PlotBox b) {
    _mark();
    setState(() => _boxes.add(b));
    _select(_boxes.length - 1);
    if (b.hasContent) _changed(b, now: true);
  }

  void _addText() {
    final last = _box;
    final b = PlotBox(
      style: last?.style ?? 'hand',
      em: last?.em ?? 7,
      colour: last?.colour ?? 'blue',
      mistakes: last?.mistakes ?? true,
      pos: const Offset(20, 40),
    );
    if (last != null) b.pos = _place(b, last.pos + Offset(0, math.max(last.size.height, 10) + 10));
    _add(b);
  }

  void _addPicture() {
    final p = PlotBox(isPicture: true, colour: _box?.colour ?? 'black', pos: const Offset(10, 10));
    _add(p);
    _pickPicture(p);
  }

  void addGenerator(CatalogGen g) {
    final params = g.defaults();
    final w = ((params['w'] as num?) ?? 60).toDouble(), h = ((params['h'] as num?) ?? 60).toDouble();
    final area = workArea(view.paperArea);
    final b = PlotBox(colour: _box?.colour ?? 'black', pos: area.topLeft)
      ..gen = g.id
      ..params = params;
    _add(b..pos = _place(b, Offset(area.center.dx - w / 2, area.center.dy - h / 2)));
  }

  void _duplicate() {
    final b = _box;
    if (b == null) return;
    final c = b.copy();
    _add(c..pos = _place(c, b.pos + const Offset(5, 5)));
  }

  void _delete() {
    final b = _box;
    if (b == null || (!widget.make && _boxes.length <= 1)) return;
    _mark();
    _timers.remove(b)?.cancel();
    setState(() => _boxes.remove(b));
    _select(math.min(_sel, _boxes.length - 1));
  }

  void _toggle(String what) {
    final b = _box;
    if (b == null) return;
    _mark();
    setState(() => what == 'lock' ? b.locked = !b.locked : b.hidden = !b.hidden);
  }

  /// Moves the box in the drawing order (later boxes draw last, on top).
  void _order(int delta, {bool toEnd = false}) {
    final b = _box;
    if (b == null || _boxes.length < 2) return;
    _mark();
    final i = _boxes.indexOf(b);
    final to = toEnd ? (delta > 0 ? _boxes.length - 1 : 0) : (i + delta).clamp(0, _boxes.length - 1);
    setState(() {
      _boxes.removeAt(i);
      _boxes.insert(to, b);
      _sel = to;
    });
  }

  void _nudge(double dx, double dy) {
    final b = _box;
    if (b == null) return;
    if (b.locked) return toast(context, 'This box is locked');
    _mark('nudge');
    setState(() => b.pos = _place(b, b.pos + Offset(dx, dy), snapIt: false));
    _moved(b);
  }

  void _align(Align2 how) {
    final b = _box;
    if (b == null) return;
    if (b.locked) return toast(context, 'This box is locked');
    _mark();
    setState(() => alignBoxes([b], how, workArea(view.paperArea)));
    _moved(b);
  }

  void _centre() {
    final b = _box;
    if (b == null) return;
    if (b.locked) return toast(context, 'This box is locked');
    _mark();
    final area = workArea(view.paperArea);
    setState(() {
      alignBoxes([b], Align2.hcentre, area);
      alignBoxes([b], Align2.vcentre, area);
    });
    _moved(b);
  }

  void _spread(bool vertical) {
    if (_boxes.where((b) => !b.locked).length < 3) return toast(context, 'Needs three or more unlocked boxes');
    _mark();
    setState(() => distribute(_boxes, vertical: vertical));
    for (final b in _boxes) {
      _moved(b);
    }
  }

  Future<void> _repeat() async {
    final b = _box;
    if (b == null) return;
    final cols = await askNumber(context, 'Copies across', presets: const [1, 2, 3, 4, 5], unit: '');
    if (cols == null || !mounted) return;
    final rows = await askNumber(context, 'Copies down', presets: const [1, 2, 3, 4, 5, 6, 7, 8], unit: '');
    if (rows == null || !mounted) return;
    final gap = await askNumber(context, 'Gap between copies', presets: const [0, 2, 5, 10], unit: ' mm');
    if (gap == null || !mounted) return;
    final r = coverRect(b);
    final cell = r.size;
    final area = workArea(view.paperArea);
    _mark();
    final all = gridPositions(b.pos, cell, cols.clamp(1, 20), rows.clamp(1, 40), gap: gap.toDouble()).skip(1).toList();
    // Only copies that sit wholly inside the work area (clear of the lips).
    final spots = [
      for (final p in all)
        if (fitsIn(b.copy(sameSeed: true)..pos = p, area)) p,
    ];
    final copies = [for (final p in spots) b.copy(sameSeed: true)..pos = p];
    setState(() => _boxes.addAll(copies));
    for (final c in copies) {
      _moved(c); // text wraps where it starts: each copy needs its own preview
    }
    final left = all.length - spots.length;
    toast(context, 'Added ${spots.length} copies${left > 0 ? '; $left didn\'t fit on the paper' : ''}');
  }

  /// Page-wide tools from the arrange menu.
  void _all(String what) {
    final b = _box;
    _mark();
    setState(() {
      switch (what) {
        case 'lockAll':
          for (final x in _boxes) {
            x.locked = true;
          }
        case 'unlockAll':
          for (final x in _boxes) {
            x.locked = false;
          }
        case 'showAll':
          for (final x in _boxes) {
            x.hidden = false;
          }
        case 'dropHidden':
          _boxes.removeWhere((x) => x.hidden && x != b);
          if (_boxes.isEmpty && !widget.make) _boxes.add(_firstBox());
        case 'onePen':
          for (final x in _boxes) {
            x.colour = b?.colour ?? x.colour;
          }
        case 'everyPage':
          if (b != null) {
            for (final p in _pages) {
              if (!identical(p, _boxes)) p.add(b.copy(sameSeed: true));
            }
          }
      }
    });
    _select(b == null ? 0 : math.max(0, _boxes.indexOf(b)));
  }

  Future<void> _rename() async {
    final b = _box;
    if (b == null) return;
    final n = await askText(context, 'Name this box', initial: b.label, action: 'Save');
    if (n == null) return;
    _mark();
    setState(() => b.label = n.trim());
  }

  String _boxName(PlotBox b) {
    if (b.label.isNotEmpty) return b.label;
    if (b.gen != null) return _cat.byId(b.gen)?.name ?? b.gen!;
    if (b.isPicture) return 'Picture';
    final t = b.text.trim().split('\n').first;
    return t.isEmpty ? 'Empty text' : (t.length > 28 ? '${t.substring(0, 28)}...' : t);
  }

  // --- Pages -------------------------------------------------------------------

  void _goPage(int i) {
    if (i < 0 || i >= _pages.length) return;
    setState(() {
      _page = i;
      _sel = 0;
    });
    _text.text = _box?.text ?? '';
  }

  void _addPage({bool copy = false}) {
    _mark();
    setState(() {
      _pages.insert(
        _page + 1,
        copy ? [for (final b in _boxes) b.copy(sameSeed: true)] : [if (!widget.make) _firstBox()],
      );
    });
    _goPage(_page + 1);
  }

  void _deletePage() {
    if (_pages.length < 2) return;
    _mark();
    setState(() => _pages.removeAt(_page));
    _goPage(math.min(_page, _pages.length - 1));
  }

  void _movePage(int d) {
    final to = _page + d;
    if (to < 0 || to >= _pages.length) return;
    _mark();
    setState(() {
      final p = _pages.removeAt(_page);
      _pages.insert(to, p);
      _page = to;
    });
  }

  void _clearPage() {
    _mark();
    setState(() {
      _boxes
        ..clear()
        ..addAll([if (!widget.make) _firstBox()]);
      _sel = 0;
    });
    _text.text = '';
  }

  // --- Page gestures, in mm on the paper ------------------------------------------

  int? _hit(Offset mm) {
    for (var i = _boxes.length - 1; i >= 0; i--) {
      final r = boxRect(_boxes[i]);
      final hit = Rect.fromLTWH(r.left, r.top, math.max(r.width, 20), math.max(r.height, 8)).inflate(3);
      if (hit.contains(mm)) return i;
    }
    return null;
  }

  /// Where [b] goes when asked to sit at [p]: snapped to the grid (if on), then
  /// slid so everything it draws stays inside the paper's work area, clear of
  /// the tray's lips on every side.
  Offset _place(PlotBox b, Offset p, {bool snapIt = true}) =>
      fitInside(b, view.snap && snapIt ? snap(p, view.gridStep) : p, workArea(view.paperArea));

  /// After a preview (its real size is known now): slide the box back inside
  /// the work area if a transform, a resize or new text made it spill over.
  void _keepIn(PlotBox b) {
    if (b.locked) return;
    final area = workArea(view.paperArea);
    final p = fitInside(b, b.pos, area);
    if (p == b.pos) return;
    final was = b.pos;
    b.pos = p;
    if (!fitsIn(b, area)) b.pos = was; // too big to fit anywhere: leave it, it gets flagged
  }

  void _tap(Offset mm) {
    _focus.requestFocus();
    final i = _hit(mm);
    if (i != null && i != _sel) return _select(i);
    final b = _box;
    if (i == null && b != null && !b.locked) {
      _mark();
      b.pos = _place(b, mm);
      _moved(b);
    }
  }

  int? _dragging;
  Offset _dragRaw = Offset.zero;
  void _dragStart(Offset mm) {
    _focus.requestFocus();
    _dragging = _hit(mm);
    if (_dragging != null && _boxes[_dragging!].locked) _dragging = null;
    if (_dragging == null) return;
    if (_dragging != _sel) _select(_dragging!);
    _mark();
    _dragRaw = _boxes[_dragging!].pos;
  }

  void _dragMove(Offset deltaMm) {
    if (_dragging == null) return;
    _dragRaw += deltaMm;
    final b = _boxes[_dragging!];
    setState(() => b.pos = _place(b, _dragRaw));
  }

  void _dragEnd() {
    if (_dragging != null) _moved(_boxes[_dragging!]);
    _dragging = null;
  }

  /// Text re-wraps where it starts; pictures' and patterns' lines stay the same.
  void _moved(PlotBox b) {
    if (!b.isPicture && b.gen == null) return _changed(b, now: true); // the wrap width depends on where it starts
    if (b.paths.isNotEmpty && !b.busy) setState(() => b.error = _placeProblem(b));
  }

  // --- Pictures and backgrounds --------------------------------------------------

  /// A photo, image or the first page of a PDF, as bytes (null if cancelled).
  Future<Uint8List?> _pickImage({bool camera = false}) async {
    if (camera) {
      return (await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 2400))?.readAsBytes();
    }
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'heic', 'webp', 'pdf'],
    );
    if (picked.isEmpty) return null;
    final f = picked.first;
    final bytes = await f.readAsBytes();
    return f.name.toLowerCase().endsWith('.pdf') ? _pdfPage(bytes) : bytes;
  }

  /// Puts a picture in [b], sized to fill the page (10 mm margins).
  Future<void> _pickPicture(PlotBox b, {bool camera = false}) async {
    try {
      final bytes = await _pickImage(camera: camera);
      if (bytes == null) return;
      final codec = await ui.instantiateImageCodec(bytes);
      final first = (await codec.getNextFrame()).image;
      final (w, h) = (first.width, first.height);
      first.dispose();
      // The service draws at about 0.25 mm per pixel: 1000 px is plenty, and keeps requests small.
      final small = (await (await ui.instantiateImageCodec(
        bytes,
        targetWidth: math.min(w, 1000),
      )).getNextFrame()).image;
      final png = await small.toByteData(format: ui.ImageByteFormat.png);
      small.dispose();
      _mark();
      b
        ..picture = base64Encode(png!.buffer.asUint8List())
        ..aspect = h / w;
      _fill(b);
    } catch (e) {
      if (mounted) setState(() => b.error = 'Couldn\'t open that: ${cleanError('$e')}');
    }
  }

  /// As big as fits on the paper with 10 mm margins, centred.
  void _fill(PlotBox b) {
    final area = workArea(view.paperArea).deflate(5);
    b.width = math.min(area.width, area.height / b.aspect).floorToDouble();
    b.pos = Offset(area.center.dx - b.width / 2, area.center.dy - b.width * b.aspect / 2);
    _changed(b, now: true);
  }

  Future<void> _pickBackground({bool camera = false}) async {
    setState(() => _bgError = null);
    try {
      final bytes = await _pickImage(camera: camera);
      if (bytes == null) return;
      final img = await decodeImageFromList(bytes);
      final bg = _Background(bytes, Size(img.width.toDouble(), img.height.toDouble()));
      img.dispose();
      setState(() => _bg = bg);
      if (mounted) await _adjustCorners();
    } catch (e) {
      if (mounted) setState(() => _bgError = 'Couldn\'t open that: ${cleanError('$e')}');
    }
  }

  /// The PDF's first page as a PNG, about 150 dpi.
  static Future<Uint8List> _pdfPage(Uint8List pdf) async {
    final doc = await PdfDocument.openData(pdf);
    try {
      final page = await doc.getPage(1);
      try {
        final img = await page.render(width: page.width * 2, height: page.height * 2, format: PdfPageImageFormat.png);
        if (img == null) throw Exception('empty page');
        return img.bytes;
      } finally {
        await page.close();
      }
    } finally {
      await doc.close();
    }
  }

  Future<void> _adjustCorners() async {
    final bg = _bg;
    if (bg == null) return;
    final c = await Navigator.push<List<Offset>>(context, MaterialPageRoute(builder: (_) => _CornerEditor(bg: bg)));
    if (c != null) setState(() => bg.corners = c);
  }

  // --- Text helpers ----------------------------------------------------------------

  void _insert(String s) {
    final b = _box;
    if (b == null || b.isPicture || b.gen != null) return;
    final sel = _text.selection;
    final t = _text.text;
    final at = sel.isValid ? sel.start : t.length;
    final end = sel.isValid ? sel.end : t.length;
    _mark();
    _text.value = TextEditingValue(
      text: t.replaceRange(at, end, s),
      selection: TextSelection.collapsed(offset: at + s.length),
    );
    b.text = _text.text;
    _changed(b, now: true);
  }

  Future<void> _insertPhrase() async {
    final s = await pickFromList<String>(context, 'Insert a phrase', [
      for (final p in kSnippets) PickItem(p.text, p.text, group: p.group),
    ]);
    if (s != null) _insert(s);
  }

  Future<void> _insertDate() async {
    final now = DateTime.now();
    final s = await pickFromList<String>(context, 'Insert the date or time', [
      for (final f in kDateFormats) PickItem(formatDate(now, f), formatDate(now, f), subtitle: f),
    ]);
    if (s != null) _insert(s);
  }

  Future<void> _pickTemplate() async {
    final t = await pickFromList<PlotTemplate>(context, 'Templates', [
      for (final t in kTemplates)
        PickItem(t.name, t, group: t.category, subtitle: t.boxes.map((b) => b.text.split('\n').first).join(' / ')),
    ]);
    if (t != null) _loadTemplate(t);
  }

  // --- Send ------------------------------------------------------------------------

  List<String> get _fields => mergeFields([
    for (final p in _pages)
      for (final b in p)
        if (!b.isPicture && b.gen == null) b.text,
  ]);

  List<Map<String, String>> get _rows => _fields.isEmpty ? const [] : parseMergeRows(_mergeRows);

  /// One send at a time: the button is off from the first tap, through the
  /// previews and questions, until the uploads finish.
  Future<void> _send({bool thisPage = false, bool onlyPicked = false}) async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      await _sendNow(thisPage: thisPage, onlyPicked: onlyPicked);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendNow({bool thisPage = false, bool onlyPicked = false}) async {
    final pages = _toSend(thisPage: thisPage, onlyPicked: onlyPicked);
    if (pages.isEmpty) {
      return toast(
        context,
        widget.draw ? 'Pick a picture first' : (widget.make ? 'Pick a pattern first' : 'Write some text first'),
      );
    }
    for (final (pi, page) in pages.indexed) {
      for (final b in page) {
        if (b.paths.isEmpty || b.busy) await _preview(b);
        if (!mounted) return;
        b.error ??= _placeProblem(b);
        if (b.error != null) {
          _goPage(_pages.indexWhere((p) => p.contains(b)));
          _select(_boxes.indexOf(b));
          return toast(context, pages.length > 1 ? 'Page ${pi + 1}: ${b.error!}' : b.error!);
        }
      }
    }
    final rows = _rows;
    if (_fields.isNotEmpty && rows.isEmpty) {
      final go = await confirm(
        context,
        'No mail-merge rows',
        message: 'The text has {${_fields.join('}, {')}} but no names or rows to fill it from. Send it as it is?',
        action: 'Send as it is',
      );
      if (!go || !mounted) return;
    }
    final now = DateTime.now();
    final plan = _plan(pages, rows, now);
    if (plan.length > 50) {
      final go = await confirm(
        context,
        'Upload ${plan.length} files?',
        message:
            'That is a lot of files (${rows.length} copies). Nothing starts by itself, but they all go onto the plotter.',
        action: 'Upload them',
      );
      if (!go || !mounted) return;
    }
    try {
      final steps = <PlotStep>[];
      for (final (name, colour, group) in plan) {
        final r = await _call((a) => a.send(name, group, plot: _plot));
        steps.add(PlotStep('${r['file']}', colour, (r['seconds'] as num).toInt()));
      }
      final base = _baseName(pages, now);
      await PlotStore.addHistory(
        PlotRecord(base, now, [for (final s in steps) s.file], steps.fold(0, (t, s) => t + s.seconds), designJson()),
      );
      if (mounted) widget.onSent(steps);
    } catch (e) {
      if (mounted) toast(context, cleanError('$e'));
    }
  }

  // --- Keys ------------------------------------------------------------------------

  Map<ShortcutActivator, VoidCallback> _keys() {
    final mac = defaultTargetPlatform == TargetPlatform.macOS || defaultTargetPlatform == TargetPlatform.iOS;
    SingleActivator cmd(LogicalKeyboardKey k, {bool shift = false}) =>
        SingleActivator(k, meta: mac, control: !mac, shift: shift);
    return {
      cmd(LogicalKeyboardKey.keyZ): _undoIt,
      cmd(LogicalKeyboardKey.keyZ, shift: true): _redoIt,
      cmd(LogicalKeyboardKey.keyY): _redoIt,
      cmd(LogicalKeyboardKey.keyD): _duplicate,
      cmd(LogicalKeyboardKey.keyL): () => _toggle('lock'),
      cmd(LogicalKeyboardKey.keyH, shift: true): () => _toggle('hide'),
      cmd(LogicalKeyboardKey.bracketRight): () => _order(1),
      cmd(LogicalKeyboardKey.bracketLeft): () => _order(-1),
      cmd(LogicalKeyboardKey.bracketRight, shift: true): () => _order(1, toEnd: true),
      cmd(LogicalKeyboardKey.bracketLeft, shift: true): () => _order(-1, toEnd: true),
      cmd(LogicalKeyboardKey.keyL, shift: true): () => _align(Align2.left),
      cmd(LogicalKeyboardKey.keyR, shift: true): () => _align(Align2.right),
      cmd(LogicalKeyboardKey.keyT, shift: true): () => _align(Align2.top),
      cmd(LogicalKeyboardKey.keyB, shift: true): () => _align(Align2.bottom),
      cmd(LogicalKeyboardKey.keyC, shift: true): () => _align(Align2.hcentre),
      cmd(LogicalKeyboardKey.keyM, shift: true): () => _align(Align2.vcentre),
      cmd(LogicalKeyboardKey.keyN): _addText,
      cmd(LogicalKeyboardKey.keyN, shift: true): _addPage,
      cmd(LogicalKeyboardKey.keyS): _saveDesign,
      cmd(LogicalKeyboardKey.keyO): _openDesign,
      cmd(LogicalKeyboardKey.keyT): _pickTemplate,
      cmd(LogicalKeyboardKey.keyE): _exportSvg,
      cmd(LogicalKeyboardKey.equal): () => _zoomBy(1),
      cmd(LogicalKeyboardKey.minus): () => _zoomBy(-1),
      cmd(LogicalKeyboardKey.digit0): () => _setView(() => view.zoom = 1),
      cmd(LogicalKeyboardKey.enter): _send,
      cmd(LogicalKeyboardKey.slash): () => showShortcutHelp(context),
      // Round 2
      cmd(LogicalKeyboardKey.keyF): _findReplace,
      cmd(LogicalKeyboardKey.keyD, shift: true): () => _addPage(copy: true),
      cmd(LogicalKeyboardKey.keyE, shift: true): () => _exportSvg(copy: true),
      cmd(LogicalKeyboardKey.keyP): _checkFirst,
      cmd(LogicalKeyboardKey.keyP, shift: true): _pageNumbers,
      cmd(LogicalKeyboardKey.keyJ): _centre,
      cmd(LogicalKeyboardKey.keyU): () => _textTool(kTextTools.firstWhere((t) => t.id == 'upper')),
      cmd(LogicalKeyboardKey.keyU, shift: true): () => _textTool(kTextTools.firstWhere((t) => t.id == 'lower')),
      cmd(LogicalKeyboardKey.keyK): () {
        final b = _box;
        if (b?.gen != null) setState(() => _clip = (b!.gen!, Map.of(b.params)));
      },
      cmd(LogicalKeyboardKey.keyK, shift: true): _pasteParams,
      cmd(LogicalKeyboardKey.keyF, shift: true): () => _shareSize(kSizeShares.first),
      cmd(LogicalKeyboardKey.keyW, shift: true): _worksheetMaker,
      cmd(LogicalKeyboardKey.keyG, shift: true): _labelSheet,
      cmd(LogicalKeyboardKey.keyY, shift: true): _copySummary,
      cmd(LogicalKeyboardKey.keyR): () {
        final gens = _cat.generators;
        if (widget.make && gens.isNotEmpty) addGenerator(gens[math.Random().nextInt(gens.length)]);
      },
    };
  }

  /// Plain-letter, arrow, Delete, Home/End and Alt-digit keys: only while the
  /// page itself has the keyboard, so typing in a text field never deletes or
  /// moves a box, toggles the view, or eats letters.
  Map<SingleActivator, VoidCallback> _pageKeys() {
    final n = view.nudge;
    return {
      const SingleActivator(LogicalKeyboardKey.delete): _delete,
      const SingleActivator(LogicalKeyboardKey.backspace): _delete,
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _nudge(-n, 0),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () => _nudge(n, 0),
      const SingleActivator(LogicalKeyboardKey.arrowUp): () => _nudge(0, -n),
      const SingleActivator(LogicalKeyboardKey.arrowDown): () => _nudge(0, n),
      const SingleActivator(LogicalKeyboardKey.arrowLeft, shift: true): () => _nudge(-n * 10, 0),
      const SingleActivator(LogicalKeyboardKey.arrowRight, shift: true): () => _nudge(n * 10, 0),
      const SingleActivator(LogicalKeyboardKey.arrowUp, shift: true): () => _nudge(0, -n * 10),
      const SingleActivator(LogicalKeyboardKey.arrowDown, shift: true): () => _nudge(0, n * 10),
      const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () => _nudge(-0.1, 0),
      const SingleActivator(LogicalKeyboardKey.arrowRight, alt: true): () => _nudge(0.1, 0),
      const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): () => _nudge(0, -0.1),
      const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true): () => _nudge(0, 0.1),
      const SingleActivator(LogicalKeyboardKey.pageUp): () => _goPage(_page - 1),
      const SingleActivator(LogicalKeyboardKey.pageDown): () => _goPage(_page + 1),
      const SingleActivator(LogicalKeyboardKey.home): () => _goPage(0),
      const SingleActivator(LogicalKeyboardKey.end): () => _goPage(_pages.length - 1),
      const SingleActivator(LogicalKeyboardKey.tab): () => _select((_sel + 1) % math.max(1, _boxes.length)),
      const SingleActivator(LogicalKeyboardKey.tab, shift: true): () =>
          _select((_sel - 1 + _boxes.length) % math.max(1, _boxes.length)),
      const SingleActivator(LogicalKeyboardKey.keyG): () => _setView(() => view.grid = !view.grid),
      const SingleActivator(LogicalKeyboardKey.keyR): () => _setView(() => view.rulers = !view.rulers),
      const SingleActivator(LogicalKeyboardKey.keyS): () => _setView(() => view.snap = !view.snap),
      const SingleActivator(LogicalKeyboardKey.keyF): () => _setView(() => view.frames = !view.frames),
      const SingleActivator(LogicalKeyboardKey.keyM): () => _setView(() => view.moves = !view.moves),
      const SingleActivator(LogicalKeyboardKey.keyB): () => _setView(() => view.numbers = !view.numbers),
      const SingleActivator(LogicalKeyboardKey.keyD): () => _setView(() => view.dim = !view.dim),
      const SingleActivator(LogicalKeyboardKey.keyP): () => _setView(() => view.starts = !view.starts),
      for (final (i, k) in const [
        LogicalKeyboardKey.digit1,
        LogicalKeyboardKey.digit2,
        LogicalKeyboardKey.digit3,
        LogicalKeyboardKey.digit4,
        LogicalKeyboardKey.digit5,
        LogicalKeyboardKey.digit6,
        LogicalKeyboardKey.digit7,
        LogicalKeyboardKey.digit8,
        LogicalKeyboardKey.digit9,
      ].indexed)
        SingleActivator(k, alt: true): () => _anchor(i),
    };
  }

  KeyEventResult _pageKey(FocusNode _, KeyEvent e) {
    if (!_focus.hasPrimaryFocus) return KeyEventResult.ignored;
    for (final k in _pageKeys().entries) {
      if (k.key.accepts(e, HardwareKeyboard.instance)) {
        k.value();
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _zoomBy(int d) {
    final i = kZooms.indexOf(view.zoom);
    _setView(() => view.zoom = kZooms[((i < 0 ? 0 : i) + d).clamp(0, kZooms.length - 1)]);
  }

  // --- Build -----------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final page = _PageCanvas(
      boxes: _boxes,
      selected: _sel,
      background: _bg,
      view: view,
      onTap: _tap,
      onDragStart: _dragStart,
      onDragMove: _dragMove,
      onDragEnd: _dragEnd,
    );
    Widget area(double w, double h) {
      final fit = math.min(w, h * kPage.width / kPage.height);
      final pw = fit * view.zoom;
      final sheet = Semantics(
        label: 'Page ${_page + 1} preview, ${_boxes.length} box${_boxes.length == 1 ? '' : 'es'}',
        child: SizedBox(width: pw, height: pw * kPage.height / kPage.width, child: page),
      );
      if (view.zoom == 1) return Center(child: sheet);
      return Scrollbar(
        child: SingleChildScrollView(
          child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: sheet),
        ),
      );
    }

    final controls = _controls(context);
    return CallbackShortcuts(
      bindings: _keys(),
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _pageKey,
        child: LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth >= 900) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: LayoutBuilder(builder: (_, a) => area(a.maxWidth, a.maxHeight)),
                    ),
                  ),
                  SizedBox(
                    width: 380,
                    child: ListView(padding: const EdgeInsets.fromLTRB(0, 16, 16, 16), children: controls),
                  ),
                ],
              );
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                SizedBox(height: 560, child: LayoutBuilder(builder: (_, a) => area(a.maxWidth, a.maxHeight))),
                const SizedBox(height: 16),
                ...controls,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _gap() => const SizedBox(height: 12);

  List<(String, Color)> get _pens => penBook.value.isEmpty
      ? [for (final e in plotColours.entries) (e.key, e.value)]
      : [for (final p in penBook.value) (p.name, Color(p.argb))];

  List<Widget> _pictureFields(PlotBox b, bool phone) => [
    Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (phone)
          OutlinedButton.icon(
            onPressed: () => _pickPicture(b, camera: true),
            icon: const Icon(Icons.photo_camera_rounded),
            label: const Text('Take a photo'),
          ),
        OutlinedButton.icon(
          onPressed: () => _pickPicture(b),
          icon: const Icon(Icons.upload_file_rounded),
          label: Text(b.picture == null ? 'Image or PDF' : 'Another picture'),
        ),
        if (b.picture != null)
          OutlinedButton.icon(
            onPressed: () {
              _mark();
              _fill(b);
            },
            icon: const Icon(Icons.fit_screen_rounded),
            label: const Text('Fill the page'),
          ),
      ],
    ),
    if (b.picture == null) ...[
      const SizedBox(height: 8),
      Text(
        'A photo, a drawing, a logo or a printed page (PDF). It is drawn as pen lines.',
        style: T.caption.copyWith(color: C.muted),
      ),
    ] else ...[
      const SizedBox(height: 12),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final e in drawModes.entries)
            Tooltip(
              message: e.value.$2,
              child: ChoiceChip(
                label: Text(e.value.$1),
                selected: b.mode == e.key,
                onSelected: (_) {
                  _mark();
                  b.mode = e.key;
                  _changed(b, now: true);
                },
              ),
            ),
        ],
      ),
      const SizedBox(height: 4),
      Text(drawModes[b.mode]!.$2, style: T.caption.copyWith(color: C.muted)),
      Row(
        children: [
          Text('Width', style: T.small),
          Expanded(
            child: Slider(
              value: b.width.clamp(20, 200),
              min: 20,
              max: 200,
              divisions: 36,
              label: '${b.width.round()} mm',
              onChanged: (v) {
                _mark('width');
                setState(() => b.width = v);
              },
              onChangeEnd: (_) => _changed(b, now: true),
            ),
          ),
          SizedBox(width: 56, child: Text('${b.width.round()} mm', style: T.small)),
        ],
      ),
      Row(
        children: [
          Text('Darkness', style: T.small),
          Expanded(
            child: Slider(
              value: b.level,
              min: 0.2,
              max: 0.8,
              divisions: 12,
              label: b.level < 0.4 ? 'only the darkest' : (b.level > 0.6 ? 'more of it' : 'middle'),
              onChanged: (v) {
                _mark('level');
                setState(() => b.level = v);
              },
              onChangeEnd: (_) => _changed(b, now: true),
            ),
          ),
        ],
      ),
    ],
  ];

  List<Widget> _genFields(PlotBox b) {
    final g = _cat.byId(b.gen);
    if (g == null) {
      return [
        Hint(
          plotCatalog.value == null
              ? 'Loading the pattern\'s settings...'
              : 'The plot service no longer lists "${b.gen}". It can still be sent as saved.',
          color: C.muted,
        ),
      ];
    }
    return [
      if (g.description.isNotEmpty) ...[
        Text(g.description, style: T.caption.copyWith(color: C.muted)),
        const SizedBox(height: 8),
      ],
      if (g.presets.isNotEmpty) ...[
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final p in g.presets)
              ActionChip(
                label: Text(p.name),
                onPressed: () {
                  _mark();
                  b.params = {...b.params, ...p.params};
                  _changed(b, now: true);
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
      ],
      CatalogForm(
        params: g.params,
        values: b.params,
        onChanged: (k, v) {
          _mark('param:$k');
          setState(() => b.params[k] = v);
        },
        onDone: () => _changed(b, now: true),
      ),
      Wrap(
        spacing: 8,
        children: [
          if (g.params.any((p) => p.key == 'seed'))
            TextButton.icon(
              onPressed: () {
                _mark();
                b.params['seed'] = math.Random().nextInt(1 << 20);
                _changed(b, now: true);
              },
              icon: const Icon(Icons.shuffle_rounded),
              label: const Text('Another one'),
            ),
          TextButton.icon(
            onPressed: () {
              _mark();
              b.params = g.defaults();
              _changed(b, now: true);
            },
            icon: const Icon(Icons.restart_alt_rounded),
            label: const Text('Defaults'),
          ),
        ],
      ),
      ..._genExtras(b, g),
    ];
  }

  List<Widget> _textFields(PlotBox b) => [
    TextField(
      controller: _text,
      minLines: 2,
      maxLines: 6,
      decoration: const InputDecoration(hintText: 'What should it write?'),
      onChanged: (v) {
        _mark('text:${identityHashCode(b)}');
        b.text = v;
        _changed(b);
      },
    ),
    const SizedBox(height: 6),
    Wrap(
      spacing: 4,
      children: [
        TextButton.icon(
          onPressed: _insertPhrase,
          icon: const Icon(Icons.format_quote_rounded),
          label: const Text('Phrase'),
        ),
        TextButton.icon(onPressed: _insertDate, icon: const Icon(Icons.today_rounded), label: const Text('Date')),
        TextButton.icon(
          onPressed: () => _insert('{name}'),
          icon: const Icon(Icons.badge_outlined),
          label: const Text('{name}'),
        ),
      ],
    ),
    ..._textExtras(b),
    const SizedBox(height: 6),
    Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final e in plotStyles.entries)
          ChoiceChip(
            label: Text(e.value),
            selected: b.style == e.key,
            onSelected: (_) {
              _mark();
              b.style = e.key;
              _changed(b, now: true);
            },
          ),
      ],
    ),
    const SizedBox(height: 8),
    Row(
      children: [
        Text('Size', style: T.small),
        Expanded(
          child: Slider(
            value: b.em,
            min: 3,
            max: 20,
            divisions: 34,
            label: '${b.em.toStringAsFixed(1)} mm',
            onChanged: (v) {
              _mark('em');
              setState(() => b.em = v);
            },
            onChangeEnd: (_) => _changed(b, now: true),
          ),
        ),
        SizedBox(width: 56, child: Text('${b.em.toStringAsFixed(1)} mm', style: T.small)),
      ],
    ),
    Wrap(
      spacing: 6,
      children: [
        for (final e in kEmPresets)
          ActionChip(
            label: Text('${e.round()} mm'),
            tooltip: 'Letters ${e.round()} mm tall',
            onPressed: () {
              _mark();
              b.em = e;
              _changed(b, now: true);
            },
          ),
      ],
    ),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Wrap at a set width'),
      subtitle: Text(b.wrap == null ? 'Off: lines run to the right edge' : '${b.wrap!.round()} mm wide'),
      value: b.wrap != null,
      onChanged: (v) {
        _mark();
        b.wrap = v ? 120 : null;
        _changed(b, now: true);
      },
    ),
    if (b.wrap != null)
      Slider(
        value: b.wrap!.clamp(20, 200),
        min: 20,
        max: 200,
        divisions: 36,
        label: '${b.wrap!.round()} mm',
        onChanged: (v) {
          _mark('wrap');
          setState(() => b.wrap = v);
        },
        onChangeEnd: (_) => _changed(b, now: true),
      ),
    if (b.style == 'hand')
      Row(
        children: [
          Expanded(
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Messy mistakes'),
              subtitle: const Text('Now and then a wrong letter, scribbled out'),
              value: b.mistakes,
              onChanged: (v) {
                _mark();
                b.mistakes = v;
                _changed(b, now: true);
              },
            ),
          ),
          IconButton(
            tooltip: 'Write it differently',
            onPressed: () {
              _mark();
              b.seed = math.Random().nextInt(1 << 30);
              _changed(b, now: true);
            },
            icon: const Icon(Icons.shuffle_rounded),
          ),
        ],
      ),
  ];

  Widget _toolbar(PlotBox b) {
    Widget btn(String tip, IconData icon, VoidCallback? f) =>
        IconButton(tooltip: tip, onPressed: f, icon: Icon(icon, size: 20));
    return Wrap(
      children: [
        btn('Undo', Icons.undo_rounded, _undo.canUndo ? _undoIt : null),
        btn('Redo', Icons.redo_rounded, _undo.canRedo ? _redoIt : null),
        btn('Duplicate', Icons.copy_rounded, _duplicate),
        btn(
          b.locked ? 'Unlock' : 'Lock in place',
          b.locked ? Icons.lock_rounded : Icons.lock_open_rounded,
          () => _toggle('lock'),
        ),
        btn(
          b.hidden ? 'Show (and plot)' : 'Hide (don\'t plot)',
          b.hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded,
          () => _toggle('hide'),
        ),
        btn('Bring forward', Icons.flip_to_front_rounded, () => _order(1)),
        btn('Send backward', Icons.flip_to_back_rounded, () => _order(-1)),
        PopupMenuButton<String>(
          tooltip: 'Align and arrange',
          icon: const Icon(Icons.align_horizontal_left_rounded, size: 20),
          onSelected: (v) {
            switch (v) {
              case 'left':
                _align(Align2.left);
              case 'hcentre':
                _align(Align2.hcentre);
              case 'right':
                _align(Align2.right);
              case 'top':
                _align(Align2.top);
              case 'vcentre':
                _align(Align2.vcentre);
              case 'bottom':
                _align(Align2.bottom);
              case 'centre':
                _centre();
              case 'spreadV':
                _spread(true);
              case 'spreadH':
                _spread(false);
              case 'front':
                _order(1, toEnd: true);
              case 'back':
                _order(-1, toEnd: true);
              case 'repeat':
                _repeat();
              case 'rename':
                _rename();
              case 'labels':
                _labelSheet();
              default:
                _all(v);
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'left', child: Text('Align to the left edge')),
            PopupMenuItem(value: 'hcentre', child: Text('Centre across')),
            PopupMenuItem(value: 'right', child: Text('Align to the right edge')),
            PopupMenuItem(value: 'top', child: Text('Align to the top')),
            PopupMenuItem(value: 'vcentre', child: Text('Centre down')),
            PopupMenuItem(value: 'bottom', child: Text('Align to the bottom')),
            PopupMenuItem(value: 'centre', child: Text('Centre on the paper')),
            PopupMenuDivider(),
            PopupMenuItem(value: 'spreadV', child: Text('Space all boxes evenly down')),
            PopupMenuItem(value: 'spreadH', child: Text('Space all boxes evenly across')),
            PopupMenuItem(value: 'front', child: Text('Bring to front')),
            PopupMenuItem(value: 'back', child: Text('Send to back')),
            PopupMenuDivider(),
            PopupMenuItem(value: 'repeat', child: Text('Repeat in a grid...')),
            PopupMenuItem(value: 'rename', child: Text('Name this box...')),
            PopupMenuItem(value: 'labels', child: Text('Fill a label sheet...')),
            PopupMenuDivider(),
            PopupMenuItem(value: 'onePen', child: Text('Every box on this page to this pen')),
            PopupMenuItem(value: 'everyPage', child: Text('Copy this box to every page')),
            PopupMenuItem(value: 'lockAll', child: Text('Lock every box')),
            PopupMenuItem(value: 'unlockAll', child: Text('Unlock every box')),
            PopupMenuItem(value: 'showAll', child: Text('Show every box')),
            PopupMenuItem(value: 'dropHidden', child: Text('Remove hidden boxes')),
          ],
        ),
      ],
    );
  }

  Widget _nudgePad() => Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text('Nudge', style: T.small),
      IconButton(
        tooltip: 'Nudge left',
        onPressed: () => _nudge(-view.nudge, 0),
        icon: const Icon(Icons.arrow_back_rounded, size: 20),
      ),
      IconButton(
        tooltip: 'Nudge up',
        onPressed: () => _nudge(0, -view.nudge),
        icon: const Icon(Icons.arrow_upward_rounded, size: 20),
      ),
      IconButton(
        tooltip: 'Nudge down',
        onPressed: () => _nudge(0, view.nudge),
        icon: const Icon(Icons.arrow_downward_rounded, size: 20),
      ),
      IconButton(
        tooltip: 'Nudge right',
        onPressed: () => _nudge(view.nudge, 0),
        icon: const Icon(Icons.arrow_forward_rounded, size: 20),
      ),
      PopupMenuButton<double>(
        tooltip: 'Nudge step',
        initialValue: view.nudge,
        onSelected: (v) => _setView(() => view.nudge = v),
        itemBuilder: (_) => [for (final s in kNudgeSteps) PopupMenuItem(value: s, child: Text('${_mm(s)} mm'))],
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Text('${_mm(view.nudge)} mm', style: T.small.copyWith(color: C.muted)),
        ),
      ),
    ],
  );

  static String _mm(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

  Widget _penPicker(PlotBox b) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(child: Text('Pen', style: T.small)),
          TextButton(
            onPressed: () => showPenLibrary(context).then((_) => setState(() {})),
            child: const Text('Pens...'),
          ),
        ],
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (name, colour) in _pens)
            Tooltip(
              message: name,
              child: Semantics(
                button: true,
                selected: b.colour == name,
                label: '$name pen',
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () {
                    _mark();
                    setState(() => b.colour = name);
                  },
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: colour,
                      shape: BoxShape.circle,
                      border: Border.all(color: b.colour == name ? C.text : C.border, width: b.colour == name ? 3 : 1),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ],
  );

  List<Widget> _controls(BuildContext context) {
    final b = _box;
    final all = [for (final p in _pages) ...p];
    final visible = all.where((x) => x.hasContent && !x.hidden);
    final total = visible.fold<int>(0, (t, x) => t + x.seconds);
    final colours = {for (final x in visible) x.colour};
    final rows = _rows;
    final copies = rows.isEmpty ? 1 : rows.length;
    final phone =
        !kIsWeb && (defaultTargetPlatform == TargetPlatform.iOS || defaultTargetPlatform == TargetPlatform.android);
    final cat = _cat;
    final paperFit = paperFits(view.paper, landscape: !view.landscape);
    return [
      if (widget.make) ...[
        Panel(
          title: 'Make',
          icon: Icons.auto_awesome_rounded,
          trailing: IconButton(
            tooltip: 'Reload patterns',
            onPressed: () => loadCatalog(() => _call((a) => a.catalog()), force: true),
            icon: const Icon(Icons.refresh_rounded),
          ),
          child: ValueListenableBuilder(
            valueListenable: plotCatalogError,
            builder: (context, err, _) {
              if (plotCatalog.value == null && err == null) {
                return const SizedBox(height: 48, child: Center(child: CircularProgressIndicator()));
              }
              if (cat.generators.isEmpty) {
                return Text(
                  err != null
                      ? 'Couldn\'t load the patterns: $err'
                      : 'The plot service doesn\'t offer patterns yet. Update it on the home bridge, then tap reload.',
                  style: T.small.copyWith(color: C.muted),
                );
              }
              return MakeBrowser(catalog: cat, onAdd: addGenerator);
            },
          ),
        ),
        _gap(),
      ],
      if (widget.worksheet && !widget.draw && !widget.make) ...[
        Panel(
          title: 'The page',
          icon: Icons.image_rounded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (phone)
                    OutlinedButton.icon(
                      onPressed: () => _pickBackground(camera: true),
                      icon: const Icon(Icons.photo_camera_rounded),
                      label: const Text('Take a photo'),
                    ),
                  OutlinedButton.icon(
                    onPressed: _pickBackground,
                    icon: const Icon(Icons.upload_file_rounded),
                    label: const Text('Image or PDF'),
                  ),
                  if (_bg != null) ...[
                    OutlinedButton.icon(
                      onPressed: _adjustCorners,
                      icon: const Icon(Icons.crop_free_rounded),
                      label: const Text('Corners'),
                    ),
                    TextButton(onPressed: () => setState(() => _bg = null), child: const Text('Remove')),
                  ],
                ],
              ),
              if (_bgError != null) ...[const SizedBox(height: 8), Hint(_bgError!, color: C.danger)],
              const SizedBox(height: 8),
              Text(
                'The photo is only a guide on screen; the plotter writes the text.',
                style: T.caption.copyWith(color: C.muted),
              ),
            ],
          ),
        ),
        _gap(),
      ],
      if (b == null)
        Panel(
          title: 'Nothing here yet',
          icon: Icons.add_rounded,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _addText,
                icon: const Icon(Icons.text_fields_rounded),
                label: const Text('Text'),
              ),
              OutlinedButton.icon(
                onPressed: _addPicture,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('Picture'),
              ),
            ],
          ),
        )
      else
        Panel(
          title: !widget.worksheet
              ? 'Text'
              : '${b.gen != null ? 'Pattern' : (b.isPicture ? 'Picture' : 'Text box')} ${_sel + 1} of ${_boxes.length}',
          icon: b.gen != null ? Icons.auto_awesome_rounded : (b.isPicture ? Icons.draw_rounded : Icons.edit_rounded),
          trailing: widget.worksheet
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_boxes.length > 1 || widget.make)
                      IconButton(
                        tooltip: 'Delete this box',
                        onPressed: _delete,
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                    IconButton(
                      tooltip: 'Add a picture',
                      onPressed: _addPicture,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                    ),
                    IconButton(tooltip: 'Add a text box', onPressed: _addText, icon: const Icon(Icons.add_rounded)),
                  ],
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (b.gen != null)
                ..._genFields(b)
              else if (b.isPicture)
                ..._pictureFields(b, phone)
              else
                ..._textFields(b),
              const SizedBox(height: 8),
              _penPicker(b),
              const SizedBox(height: 8),
              _toolbar(b),
              _nudgePad(),
              if (b.locked || b.hidden)
                Text(
                  [if (b.locked) 'Locked: it won\'t move.', if (b.hidden) 'Hidden: it won\'t be plotted.'].join(' '),
                  style: T.caption.copyWith(color: C.muted),
                ),
              const SizedBox(height: 8),
              if (b.error != null)
                Hint(b.error!, color: C.danger)
              else
                Text(
                  b.busy
                      ? 'Updating the preview...'
                      : (b.isPicture || b.gen != null)
                      ? 'Drag it to move it. Tap empty paper to move it there.'
                      : widget.worksheet
                      ? 'Tap a box to pick it, drag to move it. Tap empty paper to move the picked box there.'
                      : 'Tap or drag on the page to place the text.',
                  style: T.caption.copyWith(color: C.muted),
                ),
            ],
          ),
        ),
      if (b != null) ...[_gap(), _positionPanel(b)],
      if (b != null && b.gen == null && !b.isPicture && cat.textOptions.isNotEmpty) ...[
        _gap(),
        FoldPanel(
          key: const ValueKey('fold-opts'),
          title: 'Text options',
          icon: Icons.tune_rounded,
          trailing: TextButton(
            onPressed: () {
              _mark();
              b.opts = {};
              _changed(b, now: true);
            },
            child: const Text('Reset'),
          ),
          child: CatalogForm(
            params: cat.textOptions,
            values: b.opts,
            onChanged: (k, v) {
              _mark('opt:$k');
              setState(() => b.opts[k] = v);
            },
            onDone: () => _changed(b, now: true),
          ),
        ),
      ],
      if (b != null && cat.transforms.isNotEmpty) ...[
        _gap(),
        FoldPanel(
          key: const ValueKey('fold-tf'),
          title: 'Transform',
          icon: Icons.transform_rounded,
          open: b.tf.isNotEmpty,
          trailing: TextButton(
            onPressed: () {
              _mark();
              b.tf = {};
              _changed(b, now: true);
            },
            child: const Text('Clear'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ..._quickTf(b),
              CatalogForm(
                params: cat.transforms,
                values: b.tf,
                onChanged: (k, v) {
                  _mark('tf:$k');
                  setState(() => b.tf[k] = v);
                },
                onDone: () => _changed(b, now: true),
              ),
            ],
          ),
        ),
      ],
      if (widget.worksheet && _boxes.length > 1) ...[
        _gap(),
        FoldPanel(
          key: const ValueKey('fold-boxes'),
          title: 'Boxes (${_boxes.length})',
          icon: Icons.layers_rounded,
          child: Column(
            children: [
              for (final (i, x) in _boxes.indexed.toList().reversed)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  selected: i == _sel,
                  leading: CircleAvatar(radius: 8, backgroundColor: penColor(x.colour)),
                  title: Text(_boxName(x), overflow: TextOverflow.ellipsis),
                  subtitle: x.error == null ? null : Text(x.error!, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => _select(i),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (x.locked) Icon(Icons.lock_rounded, size: 16, color: C.muted, semanticLabel: 'locked'),
                      if (x.hidden)
                        Icon(Icons.visibility_off_rounded, size: 16, color: C.muted, semanticLabel: 'hidden'),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
      _gap(),
      FoldPanel(
        key: const ValueKey('fold-pages'),
        title: 'Pages (${_pages.length})',
        icon: Icons.auto_stories_rounded,
        open: _pages.length > 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < _pages.length; i++)
                  ChoiceChip(label: Text('Page ${i + 1}'), selected: i == _page, onSelected: (_) => _goPage(i)),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              children: [
                IconButton(tooltip: 'New page', onPressed: _addPage, icon: const Icon(Icons.note_add_outlined)),
                IconButton(
                  tooltip: 'Copy this page',
                  onPressed: () => _addPage(copy: true),
                  icon: const Icon(Icons.file_copy_outlined),
                ),
                IconButton(
                  tooltip: 'Move page earlier',
                  onPressed: _page > 0 ? () => _movePage(-1) : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                IconButton(
                  tooltip: 'Move page later',
                  onPressed: _page < _pages.length - 1 ? () => _movePage(1) : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
                IconButton(
                  tooltip: 'Delete this page',
                  onPressed: _pages.length > 1 ? _deletePage : null,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
                _pageExtras(),
              ],
            ),
            Text(
              'Each page becomes its own file(s); you put in a fresh sheet between them.',
              style: T.caption.copyWith(color: C.muted),
            ),
          ],
        ),
      ),
      _gap(),
      FoldPanel(
        key: const ValueKey('fold-view'),
        title: 'Paper and view',
        icon: Icons.crop_portrait_rounded,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: view.paper.name,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Paper'),
              items: [
                for (final p in kPapers)
                  DropdownMenuItem(value: p.name, child: Text('${p.name}  ${_mm(p.w)} x ${_mm(p.h)} mm')),
              ],
              onChanged: (v) => _setView(() {
                view.paper = kPapers.firstWhere((p) => p.name == v);
                if (!paperFits(view.paper, landscape: view.landscape)) view.landscape = !view.landscape;
                _recheck();
              }),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Landscape'),
              subtitle: Text(
                view.paper == kA4 ? 'The tray is portrait A4' : 'Sits in the back-left corner of the tray',
              ),
              value: view.landscape,
              onChanged: paperFit
                  ? (v) => _setView(() {
                      view.landscape = v;
                      _recheck();
                    })
                  : null,
            ),
            Text('Zoom', style: T.small),
            Wrap(
              spacing: 6,
              children: [
                for (final z in kZooms)
                  ChoiceChip(
                    label: Text(z == 1 ? 'Fit' : '${(z * 100).round()}%'),
                    selected: view.zoom == z,
                    onSelected: (_) => _setView(() => view.zoom = z),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                FilterChip(
                  label: const Text('Grid'),
                  selected: view.grid,
                  onSelected: (v) => _setView(() => view.grid = v),
                ),
                FilterChip(
                  label: const Text('Snap to grid'),
                  selected: view.snap,
                  onSelected: (v) => _setView(() => view.snap = v),
                ),
                FilterChip(
                  label: const Text('Rulers'),
                  selected: view.rulers,
                  onSelected: (v) => _setView(() => view.rulers = v),
                ),
                FilterChip(
                  label: const Text('Box frames'),
                  selected: view.frames,
                  onSelected: (v) => _setView(() => view.frames = v),
                ),
                FilterChip(
                  label: const Text('Pen moves'),
                  selected: view.moves,
                  onSelected: (v) => _setView(() => view.moves = v),
                ),
                FilterChip(
                  label: const Text('Origin'),
                  selected: view.origin,
                  onSelected: (v) => _setView(() => view.origin = v),
                ),
                FilterChip(
                  label: const Text('Centre lines'),
                  selected: view.centre,
                  onSelected: (v) => _setView(() => view.centre = v),
                ),
                FilterChip(
                  label: const Text('Stroke starts'),
                  tooltip: 'A dot where each pen stroke begins',
                  selected: view.starts,
                  onSelected: (v) => _setView(() => view.starts = v),
                ),
                FilterChip(
                  label: const Text('Box numbers'),
                  tooltip: 'Each box\'s place in the drawing order',
                  selected: view.numbers,
                  onSelected: (v) => _setView(() => view.numbers = v),
                ),
                FilterChip(
                  label: const Text('Dim other boxes'),
                  selected: view.dim,
                  onSelected: (v) => _setView(() => view.dim = v),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Paper colour (preview only)', style: T.small),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (name, argb) in kPaperColours)
                  Tooltip(
                    message: name,
                    child: Semantics(
                      button: true,
                      selected: view.paperColour == argb,
                      label: '$name paper',
                      child: InkWell(
                        onTap: () => _setView(() => view.paperColour = argb),
                        child: Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: Color(argb),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: view.paperColour == argb ? C.text : C.border,
                              width: view.paperColour == argb ? 3 : 1,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            if (view.grid || view.snap) ...[
              const SizedBox(height: 8),
              Text('Grid step', style: T.small),
              Wrap(
                spacing: 6,
                children: [
                  for (final g in kGridSteps)
                    ChoiceChip(
                      label: Text('${_mm(g)} mm'),
                      selected: view.gridStep == g,
                      onSelected: (_) => _setView(() => view.gridStep = g),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () async {
                final g = await pickFromList<Guide>(context, 'Guide lines (on screen only)', [
                  const PickItem('None', Guide('None', 'none')),
                  for (final g in kGuides) PickItem(g.name, g),
                ]);
                if (g != null && mounted) _setView(() => view.guide = g.kind == 'none' ? null : g);
              },
              icon: const Icon(Icons.view_headline_rounded),
              label: Text(view.guide == null ? 'Guide lines' : view.guide!.name),
            ),
            const SizedBox(height: 6),
            Text(
              'Grey bands are under the tray\'s lips. Guides, grid and rulers are only on screen.',
              style: T.caption.copyWith(color: C.muted),
            ),
          ],
        ),
      ),
      _gap(),
      FoldPanel(
        key: const ValueKey('fold-design'),
        title: 'Design',
        icon: Icons.folder_open_rounded,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _pickTemplate,
              icon: const Icon(Icons.dashboard_customize_outlined),
              label: const Text('Templates'),
            ),
            OutlinedButton.icon(
              onPressed: _saveDesign,
              icon: const Icon(Icons.save_outlined),
              label: const Text('Save'),
            ),
            OutlinedButton.icon(
              onPressed: _openDesign,
              icon: const Icon(Icons.folder_open_rounded),
              label: const Text('Open'),
            ),
            OutlinedButton.icon(
              onPressed: _exportSvg,
              icon: const Icon(Icons.ios_share_rounded),
              label: const Text('Export SVG'),
            ),
            TextButton(onPressed: () => _exportSvg(copy: true), child: const Text('Copy SVG')),
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: designJson()));
                if (context.mounted) toast(context, 'Design copied');
              },
              child: const Text('Copy design'),
            ),
            TextButton(onPressed: _pasteDesign, child: const Text('Paste design')),
            TextButton(onPressed: _saveFile, child: const Text('Save as a file')),
            TextButton(onPressed: _openFile, child: const Text('Open a file')),
            TextButton(onPressed: _recover, child: const Text('Recover last work')),
            if (!widget.draw) TextButton(onPressed: _worksheetMaker, child: const Text('Worksheet maker...')),
            TextButton(onPressed: _copyAllSvg, child: const Text('All pages as one SVG')),
            TextButton(onPressed: _copySummary, child: const Text('Copy a summary')),
            TextButton(onPressed: _clearPage, child: const Text('Clear page')),
            if (!phone) TextButton(onPressed: () => showShortcutHelp(context), child: const Text('Shortcuts')),
          ],
        ),
      ),
      if (!widget.draw) ...[
        _gap(),
        FoldPanel(
          key: const ValueKey('fold-merge'),
          title: 'Mail merge',
          icon: Icons.contacts_rounded,
          open: _fields.isNotEmpty,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _fields.isEmpty
                    ? 'Put {name} (or any {field}) in a text box, then list names here, one per line, '
                          'or paste CSV with a header row. Each line gets its own copy.'
                    : 'Fields: ${_fields.map((f) => '{$f}').join(', ')}. One name per line, or CSV with a header row.',
                style: T.caption.copyWith(color: C.muted),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _mergeCtl,
                minLines: 3,
                maxLines: 8,
                decoration: const InputDecoration(hintText: 'Omar\nSara\nYousef'),
                onChanged: (v) => setState(() {
                  _mergeRows = v;
                  _mergeAt = 0;
                }),
              ),
              ..._mergeExtras(rows),
              const SizedBox(height: 6),
              if (_fields.isNotEmpty)
                Text(
                  rows.isEmpty
                      ? 'No rows yet.'
                      : '${rows.length} cop${rows.length == 1 ? 'y' : 'ies'}: ${applyMerge('{${_fields.first}}', rows.first)}'
                            '${rows.length > 1 ? ', ${applyMerge('{${_fields.first}}', rows[1])}...' : ''}',
                  style: T.small,
                ),
              if (_fields.isNotEmpty && rows.isNotEmpty)
                for (final f in _fields)
                  if (!rows.first.containsKey(f) && f != 'date')
                    Hint('No "$f" column; {$f} will be left as it is.', color: C.warn),
            ],
          ),
        ),
      ],
      _gap(),
      FoldPanel(
        key: const ValueKey('fold-stats'),
        title: 'Stats',
        icon: Icons.analytics_outlined,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_pages.length > 1) ...[
              Wrap(
                spacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('This page'),
                    selected: !_statsAll,
                    onSelected: (_) => setState(() => _statsAll = false),
                  ),
                  ChoiceChip(
                    label: const Text('Whole design'),
                    selected: _statsAll,
                    onSelected: (_) => setState(() => _statsAll = true),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
            PlotStatsView(
              drawSpeed: (_plot['draw_speed'] as num?)?.toDouble(),
              travelSpeed: (_plot['travel_speed'] as num?)?.toDouble(),
              stats: PlotStats.of(_statsAll ? all : _boxes),
              serviceSeconds: (_statsAll ? all : _boxes).fold(
                0,
                (t, x) => t + (x.hasContent && !x.hidden ? x.seconds : 0),
              ),
            ),
          ],
        ),
      ),
      if (cat.plotOptions.isNotEmpty) ...[
        _gap(),
        FoldPanel(
          key: const ValueKey('fold-plot'),
          title: 'Plot options',
          icon: Icons.speed_rounded,
          trailing: TextButton(
            onPressed: () {
              setState(() => _plot = {});
              _savePrefs();
            },
            child: const Text('Reset'),
          ),
          child: CatalogForm(
            params: cat.plotOptions,
            values: _plot,
            onChanged: (k, v) => setState(() => _plot[k] = v),
            onDone: _savePrefs,
          ),
        ),
      ],
      _gap(),
      _sendSettings(),
      _gap(),
      if (total * copies > 3600) ...[
        Hint(
          'That\'s a long plot (about ${fmtDuration(total * copies)}). Outline, a lighter darkness or a smaller size is quicker.',
        ),
        _gap(),
      ],
      FilledButton.icon(
        onPressed: _sending ? null : _send,
        icon: _sending
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.upload_rounded),
        label: Text(colours.length > 1 ? 'Send to the plotter (${colours.length} pens)' : 'Send to the plotter'),
      ),
      if (_pages.length > 1)
        TextButton(
          onPressed: _sending ? null : () => _send(thisPage: true),
          child: Text('Send only page ${_page + 1}'),
        ),
      if (_boxes.length > 1)
        TextButton(
          onPressed: _sending || b == null || !b.hasContent || b.hidden ? null : () => _send(onlyPicked: true),
          child: const Text('Send only the picked box'),
        ),
      TextButton(onPressed: _checkFirst, child: const Text('Check first (lists the files, sends nothing)')),
      const SizedBox(height: 6),
      Text(
        '${total > 0 ? 'About ${fmtDuration(total * copies)} of plotting. ' : ''}'
        '${_pages.length > 1 ? '${_pages.length} pages. ' : ''}'
        '${copies > 1 ? '$copies merged copies. ' : ''}'
        'Sending only uploads it; you start it on the Plot tab'
        '${colours.length > 1 || _pages.length > 1 || copies > 1 ? ', one file at a time' : ''}.',
        style: T.caption.copyWith(color: C.muted),
      ),
    ];
  }
}

/// The A4 sheet with the background, guides and every box's preview, in mm.
class _PageCanvas extends StatelessWidget {
  final List<PlotBox> boxes;
  final int selected;
  final _Background? background;
  final PlotView view;
  final void Function(Offset mm) onTap, onDragStart, onDragMove;
  final VoidCallback onDragEnd;
  const _PageCanvas({
    required this.boxes,
    required this.selected,
    required this.background,
    required this.view,
    required this.onTap,
    required this.onDragStart,
    required this.onDragMove,
    required this.onDragEnd,
  });

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: kPage.width / kPage.height,
    child: LayoutBuilder(
      builder: (context, c) {
        final k = c.maxWidth / kPage.width; // px per mm
        final bg = background;
        return Container(
          decoration: BoxDecoration(
            color: Color(view.paperColour),
            border: Border.all(color: C.border),
          ),
          clipBehavior: Clip.hardEdge,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => onTap(d.localPosition / k),
            onPanStart: (d) => onDragStart(d.localPosition / k),
            onPanUpdate: (d) => onDragMove(d.delta / k),
            onPanEnd: (_) => onDragEnd(),
            child: Stack(
              children: [
                if (bg != null)
                  Positioned(
                    left: 0,
                    top: 0,
                    width: bg.size.width,
                    height: bg.size.height,
                    child: Transform(
                      transform: homography(bg.corners, [
                        Offset.zero,
                        Offset(c.maxWidth, 0),
                        Offset(c.maxWidth, c.maxHeight),
                        Offset(0, c.maxHeight),
                      ]),
                      child: Image.memory(bg.bytes, fit: BoxFit.fill, gaplessPlayback: true),
                    ),
                  ),
                // The tray's lips: nothing can be plotted under them.
                for (final r in [
                  Rect.fromLTWH(0, 0, kLips.left, kPage.height),
                  Rect.fromLTWH(kPage.width - kLips.right, 0, kLips.right, kPage.height),
                  Rect.fromLTWH(0, 0, kPage.width, kLips.top),
                ])
                  Positioned(
                    left: r.left * k,
                    top: r.top * k,
                    width: r.width * k,
                    height: r.height * k,
                    child: const IgnorePointer(
                      child: Tooltip(
                        message: 'Covered by the paper tray',
                        child: ColoredBox(color: Color(0x33808080)),
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: IgnorePointer(child: CustomPaint(painter: _GuidePainter(view, k))),
                ),
                Positioned.fill(child: CustomPaint(painter: _BoxesPainter(boxes, selected, k, view))),
              ],
            ),
          ),
        );
      },
    ),
  );
}

/// Paper outline, grid, guide lines, centre lines, origin and rulers.
class _GuidePainter extends CustomPainter {
  final PlotView v;
  final double k;
  _GuidePainter(this.v, this.k);

  @override
  void paint(Canvas canvas, Size size) {
    final p = v.paperArea;
    Offset o(double x, double y) => Offset(x * k, y * k);
    Rect px(Rect r) => Rect.fromLTRB(r.left * k, r.top * k, r.right * k, r.bottom * k);
    final light = Paint()
      ..color = const Color(0x332962FF)
      ..strokeWidth = 1;
    final mid = Paint()
      ..color = const Color(0x662962FF)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    void h(double y, [Paint? pt]) {
      if (y >= p.top && y <= p.bottom) canvas.drawLine(o(p.left, y), o(p.right, y), pt ?? light);
    }

    void vt(double x, [Paint? pt]) {
      if (x >= p.left && x <= p.right) canvas.drawLine(o(x, p.top), o(x, p.bottom), pt ?? light);
    }

    // Outside a smaller paper: shaded.
    if (v.paper != kA4) {
      final shade = Paint()..color = const Color(0x22000000);
      canvas.drawRect(Rect.fromLTRB(p.right * k, 0, size.width, size.height), shade);
      canvas.drawRect(Rect.fromLTRB(0, p.bottom * k, p.right * k, size.height), shade);
      canvas.drawRect(
        px(p),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = const Color(0xAA2962FF)
          ..strokeWidth = 1.5,
      );
    }
    if (v.grid && v.gridStep * k >= 3) {
      for (var x = p.left; x <= p.right; x += v.gridStep) {
        vt(x);
      }
      for (var y = p.top; y <= p.bottom; y += v.gridStep) {
        h(y);
      }
    }
    final g = v.guide;
    if (g != null) {
      switch (g.kind) {
        case 'ruled':
          for (var y = p.top + g.a * 3; y < p.bottom - g.a; y += g.a) {
            h(y);
          }
          if (g.b > 0) vt(p.left + g.b, Paint()..color = const Color(0x66D32F2F));
        case 'grid':
          for (var x = p.left; x <= p.right; x += g.a) {
            vt(x);
          }
          for (var y = p.top; y <= p.bottom; y += g.a) {
            h(y);
          }
        case 'dots':
          final dot = Paint()..color = const Color(0x882962FF);
          for (var x = p.left + g.a; x < p.right; x += g.a) {
            for (var y = p.top + g.a; y < p.bottom; y += g.a) {
              canvas.drawCircle(o(x, y), math.max(1, 0.3 * k), dot);
            }
          }
        case 'iso':
          final dx = g.a * math.cos(math.pi / 6);
          for (var x = p.left; x <= p.right; x += dx) {
            vt(x);
          }
          final t = math.tan(math.pi / 6);
          canvas.save();
          canvas.clipRect(px(p));
          for (var y = p.top - p.width * t; y <= p.bottom + p.width * t; y += g.a) {
            canvas.drawLine(o(p.left, y), o(p.right, y + p.width * t), light);
            canvas.drawLine(o(p.left, y), o(p.right, y - p.width * t), light);
          }
          canvas.restore();
        case 'staff':
          for (var y = p.top + 15; y + 4 * g.a < p.bottom - 10; y += 4 * g.a + g.b) {
            for (var i = 0; i < 5; i++) {
              h(y + i * g.a, mid);
            }
          }
        case 'calli':
          for (var y = p.top + 10; y + 4 * g.a < p.bottom - 5; y += 5 * g.a) {
            h(y);
            h(y + 1.5 * g.a, mid);
            h(y + 2.5 * g.a, Paint()..color = const Color(0x99D32F2F));
            h(y + 4 * g.a);
          }
        case 'cols':
          final wa = workArea(p);
          for (var i = 1; i < g.a; i++) {
            vt(wa.left + wa.width * i / g.a, mid);
          }
        case 'cornell':
          final top = p.top + 25, bottom = p.bottom - 50;
          h(top, mid);
          h(bottom, mid);
          canvas.drawLine(o(p.left + p.width * 0.3, top), o(p.left + p.width * 0.3, bottom), mid);
        case 'thirds':
          vt(p.left + p.width / 3, mid);
          vt(p.left + p.width * 2 / 3, mid);
          h(p.top + p.height / 3, mid);
          h(p.top + p.height * 2 / 3, mid);
        case 'cross':
        case 'quarter':
          vt(p.center.dx, mid);
          h(p.center.dy, mid);
        case 'golden':
          for (final f in [0.382, 0.618]) {
            vt(p.left + p.width * f, mid);
            h(p.top + p.height * f, mid);
          }
        case 'fold':
          h(p.top + g.a, mid);
        case 'envelope':
          canvas.drawRect(
            px(
              Rect.fromLTRB(
                p.left + p.width * 0.4,
                p.top + p.height * 0.45,
                p.right - p.width * 0.05,
                p.bottom - p.height * 0.15,
              ),
            ),
            mid,
          );
          canvas.drawRect(px(Rect.fromLTWH(p.right - 30, p.top + 8, 22, 26)), mid);
        case 'labels':
          final cols = g.a.round(), rows = g.b.round();
          for (var i = 1; i < cols; i++) {
            vt(p.left + p.width * i / cols, mid);
          }
          for (var i = 1; i < rows; i++) {
            h(p.top + p.height * i / rows, mid);
          }
        // Round 3 kinds.
        case 'hex':
          // Rows of hexagon centres, [a] mm across the flats.
          canvas.save();
          canvas.clipRect(px(p));
          final r = g.a / math.sqrt(3);
          for (var row = 0, y = p.top; y <= p.bottom + r; row++, y += 1.5 * r) {
            for (var x = p.left + (row.isOdd ? g.a / 2 : 0); x <= p.right + g.a; x += g.a) {
              final hex = Path();
              for (var k = 0; k < 6; k++) {
                final t = math.pi / 6 + k * math.pi / 3;
                final q = o(x + r * math.cos(t), y + r * math.sin(t));
                k == 0 ? hex.moveTo(q.dx, q.dy) : hex.lineTo(q.dx, q.dy);
              }
              canvas.drawPath(hex..close(), light..style = PaintingStyle.stroke);
            }
          }
          canvas.restore();
        case 'polar':
          // Circles every [a] mm round the paper's centre, and spokes every [b] degrees.
          canvas.save();
          canvas.clipRect(px(p));
          final ring = Paint()
            ..color = light.color
            ..style = PaintingStyle.stroke;
          for (var rr = g.a; rr < p.longestSide; rr += g.a) {
            canvas.drawCircle(o(p.center.dx, p.center.dy), rr * k, ring);
          }
          if (g.b > 0) {
            for (var d = 0.0; d < 360; d += g.b) {
              final t = d * math.pi / 180;
              canvas.drawLine(
                o(p.center.dx, p.center.dy),
                o(p.center.dx + p.longestSide * math.cos(t), p.center.dy + p.longestSide * math.sin(t)),
                light,
              );
            }
          }
          canvas.restore();
        case 'margin':
          canvas.drawRect(px(workArea(p).deflate(g.a)), mid);
        case 'slant':
          // Slant lines at [b] degrees, every [a] mm (calligraphy).
          canvas.save();
          canvas.clipRect(px(p));
          final dx = p.height / math.tan(g.b * math.pi / 180);
          for (var x = p.left - dx; x <= p.right; x += g.a) {
            canvas.drawLine(o(x, p.bottom), o(x + dx, p.top), light);
          }
          canvas.restore();
      }
    }
    if (v.centre) {
      final red = Paint()
        ..color = const Color(0x88D32F2F)
        ..strokeWidth = 1;
      vt(p.center.dx, red);
      h(p.center.dy, red);
    }
    if (v.origin) {
      final red = Paint()
        ..color = const Color(0xFFD32F2F)
        ..strokeWidth = 2;
      canvas.drawLine(o(0, 0), o(12, 0), red);
      canvas.drawLine(o(0, 0), o(0, 12), red);
      canvas.drawCircle(o(kLips.left, kLips.top), 3, red);
    }
    if (v.rulers) {
      final tick = Paint()
        ..color = const Color(0xAA000000)
        ..strokeWidth = 1;
      final labelEvery = k * 10 >= 24 ? 10 : 50;
      for (var mm = 0; mm <= kPage.height; mm++) {
        if (mm % 5 != 0 && k < 3) continue;
        final len = mm % 10 == 0 ? 10.0 : (mm % 5 == 0 ? 6.0 : 3.0);
        if (mm <= kPage.width) canvas.drawLine(Offset(mm * k, 0), Offset(mm * k, len), tick);
        canvas.drawLine(Offset(0, mm * k), Offset(len, mm * k), tick);
        if (mm % labelEvery == 0 && mm > 0) {
          final tp = TextPainter(
            text: TextSpan(
              text: '$mm',
              style: const TextStyle(fontSize: 11, color: Color(0xAA000000)),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          if (mm <= kPage.width) tp.paint(canvas, Offset(mm * k + 2, 10));
          tp.paint(canvas, Offset(12, mm * k - tp.height / 2));
        }
      }
    }
  }

  @override
  bool shouldRepaint(_GuidePainter old) => true;
}

class _BoxesPainter extends CustomPainter {
  final List<PlotBox> boxes;
  final int selected;
  final double k;
  final PlotView view;
  _BoxesPainter(this.boxes, this.selected, this.k, this.view);

  @override
  void paint(Canvas canvas, Size size) {
    Offset? last;
    final move = Paint()
      ..color = const Color(0x88D32F2F)
      ..strokeWidth = 1;
    final startDot = Paint()..color = const Color(0xCC2E7D32);
    for (final (i, b) in boxes.indexed) {
      if (view.numbers) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${i + 1}',
            style: const TextStyle(fontSize: 11, color: Color(0xFFFFFFFF), backgroundColor: Color(0xCC2962FF)),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(b.pos.dx * k, b.pos.dy * k - tp.height));
      }
      final c = penColor(b.colour);
      final pen = Paint()
        ..color = b.hidden ? c.withValues(alpha: 0.18) : (view.dim && i != selected ? c.withValues(alpha: 0.3) : c)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, penTip(b.colour) * k)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      for (final s in b.paths) {
        if (s.isEmpty) continue;
        final start = Offset((b.pos.dx + s[0].dx) * k, (b.pos.dy + s[0].dy) * k);
        if (view.moves && !b.hidden && last != null) canvas.drawLine(last, start, move);
        final path = Path()..moveTo(start.dx, start.dy);
        for (final p in s.skip(1)) {
          path.lineTo((b.pos.dx + p.dx) * k, (b.pos.dy + p.dy) * k);
        }
        canvas.drawPath(path, pen);
        if (view.starts && !b.hidden) canvas.drawCircle(start, math.max(1.5, 0.6 * k), startDot);
        if (!b.hidden) last = Offset((b.pos.dx + s.last.dx) * k, (b.pos.dy + s.last.dy) * k);
      }
      if (!view.frames && i != selected && b.error == null) continue;
      final rr = boxRect(b);
      final r = Rect.fromLTWH(
        rr.left * k,
        rr.top * k,
        math.max(rr.width, 20) * k,
        math.max(rr.height, 8) * k,
      ).inflate(2 * k);
      canvas.drawRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = i == selected ? 1.5 : 1
          ..color = b.error != null
              ? const Color(0xFFD32F2F)
              : b.locked
              ? const Color(0x88808080)
              : (i == selected ? const Color(0xFF2962FF) : const Color(0x552962FF)),
      );
    }
  }

  @override
  bool shouldRepaint(_BoxesPainter old) => true;
}

/// Drag the four handles onto the paper's corners in the photo.
class _CornerEditor extends StatefulWidget {
  final _Background bg;
  const _CornerEditor({required this.bg});
  @override
  State<_CornerEditor> createState() => _CornerEditorState();
}

class _CornerEditorState extends State<_CornerEditor> {
  late final _c = [...widget.bg.corners];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Page corners'),
      actions: [
        TextButton(
          onPressed: () => setState(() {
            final s = widget.bg.size;
            _c.setAll(0, [Offset.zero, Offset(s.width, 0), Offset(s.width, s.height), Offset(0, s.height)]);
          }),
          child: const Text('Reset'),
        ),
        FilledButton(onPressed: () => Navigator.pop(context, _c), child: const Text('Done')),
        const SizedBox(width: 12),
      ],
    ),
    body: Padding(
      padding: const EdgeInsets.all(24),
      child: LayoutBuilder(
        builder: (context, box) {
          final s = widget.bg.size;
          final k = math.min(box.maxWidth / s.width, box.maxHeight / s.height);
          final o = Offset((box.maxWidth - s.width * k) / 2, (box.maxHeight - s.height * k) / 2);
          return Stack(
            children: [
              Positioned(
                left: o.dx,
                top: o.dy,
                width: s.width * k,
                height: s.height * k,
                child: Image.memory(widget.bg.bytes, fit: BoxFit.fill),
              ),
              Positioned.fill(child: CustomPaint(painter: _QuadPainter([for (final p in _c) o + p * k]))),
              for (final (i, p) in _c.indexed)
                Positioned(
                  left: o.dx + p.dx * k - 22,
                  top: o.dy + p.dy * k - 22,
                  child: GestureDetector(
                    onPanUpdate: (d) => setState(() {
                      final n = _c[i] + d.delta / k;
                      _c[i] = Offset(n.dx.clamp(0, s.width), n.dy.clamp(0, s.height));
                    }),
                    child: Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: C.accent.withValues(alpha: 0.25),
                        border: Border.all(color: C.accent, width: 2),
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Text(
                  'Drag each circle onto a corner of the sheet: top-left, top-right, bottom-right, bottom-left.',
                  textAlign: TextAlign.center,
                  style: T.small.copyWith(color: C.muted),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class _QuadPainter extends CustomPainter {
  final List<Offset> p;
  _QuadPainter(this.p);
  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    Path()..addPolygon(p, true),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xFF2962FF),
  );
  @override
  bool shouldRepaint(_QuadPainter old) => true;
}
