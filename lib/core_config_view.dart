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
                      context, MaterialPageRoute(builder: (_) => _ConfigFile(client: widget.client, path: f.path))),
                ),
            ]);
          },
        ),
      );
}

class _ConfigFile extends StatefulWidget {
  final MoonrakerClient client;
  final String path;
  const _ConfigFile({required this.client, required this.path});
  @override
  State<_ConfigFile> createState() => _ConfigFileState();
}

class _ConfigFileState extends State<_ConfigFile> {
  late var _text = widget.client.readConfigFile(widget.path);
  String _find = '';
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _explain(String header) {
    final sec = sectionFor(header);
    final name = sec?.name ?? '';
    final opts = [for (final o in configOptions) if (o.section == name) o];
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          Text(header.trim(), style: mono.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Text(sec?.summary ?? 'Not in the app\'s reference yet. See the Klipper config reference.'),
          if (opts.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('SETTINGS', style: T.label.copyWith(color: C.muted)),
            for (final o in opts) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(o.option, style: mono), subtitle: Text(o.meaning)),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(widget.path.split('/').last), actions: [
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
            final lines = snap.data!.split('\n');
            final sections = [for (final (i, l) in lines.indexed) if (l.trimLeft().startsWith('[')) i];
            final f = _find.trim().toLowerCase();
            return Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      decoration: const InputDecoration(isDense: true, hintText: 'Find in this file', prefixIcon: Icon(Icons.search_rounded)),
                      onChanged: (v) => setState(() => _find = v),
                    ),
                  ),
                  // Jump to a section.
                  if (sections.isNotEmpty)
                    PopupMenuButton<int>(
                      tooltip: 'Go to a section',
                      icon: const Icon(Icons.list_rounded),
                      onSelected: (i) => _scroll.jumpTo((i * 20.0).clamp(0, _scroll.position.maxScrollExtent)),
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
                child: ListView.builder(
                  controller: _scroll,
                  itemExtent: 20,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  itemCount: lines.length,
                  itemBuilder: (_, i) {
                    final l = lines[i];
                    final header = l.trimLeft().startsWith('[');
                    final hit = f.isNotEmpty && l.toLowerCase().contains(f);
                    final comment = l.trimLeft().startsWith('#') || l.trimLeft().startsWith(';');
                    final text = Text(l,
                        maxLines: 1,
                        overflow: TextOverflow.fade,
                        softWrap: false,
                        style: mono.copyWith(
                          fontSize: 12,
                          color: header ? C.ink(C.accent) : comment ? C.muted : C.text,
                          fontWeight: header ? FontWeight.w700 : null,
                          backgroundColor: hit ? C.warn.withValues(alpha: 0.3) : null,
                        ));
                    return header ? InkWell(onTap: () => _explain(l), child: text) : text;
                  },
                ),
              ),
            ]);
          },
        ),
      );
}
