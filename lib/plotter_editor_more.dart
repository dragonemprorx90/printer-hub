// Round-2 editor tools (text tools, find and replace, positions, pattern
// extras, quick transforms, merge rows, page tools, send plan). A part of
// plotter_page.dart so it can reach the editor's state; the pure logic is in
// plotter_more.dart. Nothing here talks to the plotter: sending still goes
// through _send, which only uploads (start:false).
part of 'plotter_page.dart';

extension _EditorMore on PlotEditorState {
  Rect get _area => workArea(view.paperArea);
  List<PlotBox> get _texts => [
    for (final p in _pages)
      for (final b in p)
        if (!b.isPicture && b.gen == null) b,
  ];

  /// A box's rect with the same minimum size taps use (before its preview arrives).
  Rect _rectOf(PlotBox b) => coverRect(b);

  void _setPos(PlotBox b, Offset p) {
    if (b.locked) return toast(context, 'This box is locked');
    _mark();
    _ss(() => b.pos = fitInside(b, p, _area));
    _moved(b);
  }

  /// Moves [b] so what it draws (not its frame) starts at [topLeft]: lines that
  /// reach past the frame would otherwise put it off by their overhang.
  void _setCover(PlotBox b, Offset topLeft) => _setPos(b, b.pos + (topLeft - _rectOf(b).topLeft));

  // --- Text -----------------------------------------------------------------------

  Future<void> _textTool(TextTool t) async {
    final b = _box;
    if (b == null || b.isPicture || b.gen != null) return;
    var n = 0;
    if (t.ask != null) {
      final v = await askNumber(
        context,
        t.ask!,
        presets: t.id == 'wrap' ? const [20, 30, 40, 50] : const [2, 3, 4, 5],
        unit: '',
      );
      if (v == null || !mounted) return;
      n = v;
    }
    _mark();
    b.text = t.run(b.text, n, math.Random());
    _text.text = b.text;
    _changed(b, now: true);
  }

  Future<void> _findReplace() async {
    final find = TextEditingController(), repl = TextEditingController();
    var matchCase = false, words = false, everywhere = true;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Find and replace'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: find,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Find'),
              ),
              TextField(
                controller: repl,
                decoration: const InputDecoration(labelText: 'Replace with'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Match upper and lower case'),
                value: matchCase,
                onChanged: (v) => set(() => matchCase = v!),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Whole words only'),
                value: words,
                onChanged: (v) => set(() => words = v!),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Every text box on every page'),
                subtitle: const Text('Off: only the picked box'),
                value: everywhere,
                onChanged: (v) => set(() => everywhere = v!),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Replace')),
          ],
        ),
      ),
    );
    if (go != true || !mounted) return;
    final targets = everywhere ? _texts : [?_box].where((b) => !b.isPicture && b.gen == null).toList();
    _mark();
    var total = 0;
    for (final b in targets) {
      final (t, n) = findReplace(b.text, find.text, repl.text, matchCase: matchCase, words: words);
      if (n == 0) continue;
      total += n;
      b.text = t;
      _changed(b, now: true);
    }
    _text.text = _box?.text ?? '';
    toast(context, total == 0 ? 'Not found' : 'Replaced $total');
  }

  List<Widget> _textExtras(PlotBox b) {
    final (letters, words, lines) = textCounts(b.text);
    final bad = undrawable(b.text);
    final groups = <String>{for (final t in kTextTools) t.group};
    return [
      Wrap(
        spacing: 4,
        children: [
          PopupMenuButton<TextTool>(
            tooltip: 'Text tools',
            onSelected: _textTool,
            itemBuilder: (_) => [
              for (final g in groups) ...[
                if (g != groups.first) const PopupMenuDivider(),
                for (final t in kTextTools.where((t) => t.group == g))
                  PopupMenuItem(value: t, child: Text(t.ask == null ? t.label : '${t.label}...')),
              ],
            ],
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [Icon(Icons.text_rotation_none_rounded, size: 18), SizedBox(width: 6), Text('Text tools')],
              ),
            ),
          ),
          TextButton.icon(
            onPressed: _findReplace,
            icon: const Icon(Icons.find_replace_rounded),
            label: const Text('Find'),
          ),
        ],
      ),
      Text(
        '$letters letter${letters == 1 ? '' : 's'} · $words word${words == 1 ? '' : 's'} · $lines line${lines == 1 ? '' : 's'}',
        style: T.caption.copyWith(color: C.muted),
      ),
      if (bad.isNotEmpty)
        Hint(
          'The plotter can\'t draw ${bad.take(8).map((c) => c == '\t' ? 'tab' : c).join(' ')}. '
          'Text tools > Make it drawable swaps them for plain letters.',
          color: C.warn,
        ),
    ];
  }

  // --- Position -------------------------------------------------------------------

  void _anchor(int i) {
    final b = _box;
    if (b == null) return;
    _setCover(b, anchorPos(i, _area, _rectOf(b).size));
  }

  void _backOnPaper() {
    final b = _box;
    if (b == null) return;
    _setCover(b, keepInside(_rectOf(b), _area));
  }

  /// The box's mirror image position across (or down) the work area.
  void _mirrorPos({required bool across}) {
    final b = _box;
    if (b == null) return;
    final r = _rectOf(b), a = _area;
    _setCover(b, across ? Offset(a.left + a.right - r.right, r.top) : Offset(r.left, a.top + a.bottom - r.bottom));
  }

  void _swapNext() {
    final b = _box;
    if (b == null || _boxes.length < 2) return;
    final o = _boxes[(_boxes.indexOf(b) + 1) % _boxes.length];
    if (b.locked || o.locked) return toast(context, 'One of them is locked');
    _mark();
    _ss(() {
      final p = b.pos;
      b.pos = o.pos;
      o.pos = p;
    });
    _moved(b);
    _moved(o);
  }

  void _shareSize((String, double, double) s) {
    final b = _box;
    final g = _cat.byId(b?.gen);
    if (b == null || g == null) return;
    if (b.locked) return toast(context, 'This box is locked');
    final size = shareSize(s, _area);
    _mark();
    for (final (k, v) in [('w', size.width), ('h', size.height)]) {
      final p = g.params.where((x) => x.key == k).firstOrNull;
      if (p != null) b.params[k] = p.clean(v);
    }
    b
      ..size = Size.zero
      ..paths = const [];
    b.pos = fitInside(b, b.pos, _area);
    _changed(b, now: true);
  }

  Widget _positionPanel(PlotBox b) {
    final r = boxRect(b);
    Widget field(String label, double v, void Function(double) set) => Expanded(
      child: TextFormField(
        key: ValueKey('$label${identityHashCode(b)}${v.toStringAsFixed(1)}${view.units}'),
        initialValue: fmtUnit(v, view.units),
        decoration: InputDecoration(labelText: label, suffixText: view.units),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onFieldSubmitted: (s) {
          final n = parseUnit(s, view.units);
          if (n != null) set(n);
        },
      ),
    );
    const icons = [
      Icons.north_west_rounded,
      Icons.north_rounded,
      Icons.north_east_rounded,
      Icons.west_rounded,
      Icons.filter_center_focus_rounded,
      Icons.east_rounded,
      Icons.south_west_rounded,
      Icons.south_rounded,
      Icons.south_east_rounded,
    ];
    return FoldPanel(
      key: const ValueKey('fold-pos'),
      title: 'Position and size',
      icon: Icons.open_with_rounded,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              field('X (from the left)', r.left, (v) => _setCover(b, Offset(v, r.top))),
              const SizedBox(width: 12),
              field('Y (from the top)', r.top, (v) => _setCover(b, Offset(r.left, v))),
            ],
          ),
          Wrap(
            spacing: 6,
            children: [
              for (final u in kUnits)
                ChoiceChip(
                  label: Text(u),
                  tooltip: 'Show positions in $u',
                  selected: view.units == u,
                  onSelected: (_) => _setView(() => view.units = u),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text('Move to', style: T.small),
          SizedBox(
            width: 144,
            child: GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (var i = 0; i < 9; i++)
                  IconButton(
                    tooltip: 'Move to the ${kAnchors[i].toLowerCase()}',
                    onPressed: () => _anchor(i),
                    icon: Icon(icons[i], size: 18),
                  ),
              ],
            ),
          ),
          Wrap(
            spacing: 4,
            children: [
              TextButton(onPressed: _backOnPaper, child: const Text('Back onto the paper')),
              TextButton(onPressed: () => _mirrorPos(across: true), child: const Text('Mirror place across')),
              TextButton(onPressed: () => _mirrorPos(across: false), child: const Text('Mirror place down')),
              if (_boxes.length > 1) TextButton(onPressed: _swapNext, child: const Text('Swap with the next box')),
            ],
          ),
          if (b.gen != null && _cat.byId(b.gen) != null) ...[
            const SizedBox(height: 8),
            Text('Pattern size', style: T.small),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final s in kSizeShares) ActionChip(label: Text(s.$1), onPressed: () => _shareSize(s))],
            ),
          ],
          const SizedBox(height: 4),
          Text(
            'Spots are inside the paper\'s work area (clear of the tray\'s lips). Alt 1-9 does the same from the keyboard.',
            style: T.caption.copyWith(color: C.muted),
          ),
        ],
      ),
    );
  }

  // --- Patterns ----------------------------------------------------------------------

  void _surprise(CatalogGen g) {
    final b = _box;
    if (b == null) return;
    final r = math.Random();
    _mark();
    for (final p in g.params) {
      if (p.key == 'w' || p.key == 'h') continue;
      b.params[p.key] = switch (p.type) {
        'number' || 'int' when p.min != null && p.max != null => p.clean(p.min! + r.nextDouble() * (p.max! - p.min!)),
        'choice' when p.choices.isNotEmpty => p.choices[r.nextInt(p.choices.length)],
        'bool' => r.nextBool(),
        _ => b.params[p.key],
      };
    }
    _changed(b, now: true);
  }

  Future<void> _savePreset(PlotBox b) async {
    final name = await askText(context, 'Save as my preset', hint: 'Name', action: 'Save');
    if (name == null || name.trim().isEmpty) return;
    _ss(() => (_myPresets[b.gen!] ??= {})[name.trim()] = Map.of(b.params));
    await _saveMyPresets();
    if (mounted) toast(context, 'Saved "${name.trim()}"');
  }

  Future<void> _dropPreset(String gen, String name) async {
    if (!await confirm(context, 'Delete your preset "$name"?', action: 'Delete', danger: true)) return;
    _ss(() => _myPresets[gen]?.remove(name));
    await _saveMyPresets();
  }

  Future<void> _saveMyPresets() async {
    final p = await PlotStore.prefs();
    p['presets'] = _myPresets;
    await PlotStore.setPrefs(p);
  }

  /// One page per catalog preset of the picked pattern.
  void _sampler(PlotBox b, CatalogGen g) {
    if (g.presets.isEmpty) return;
    _mark();
    final pages = [
      for (final p in g.presets.take(40))
        [
          b.copy(sameSeed: true)
            ..params = {...g.defaults(), ...p.params}
            ..label = p.name,
        ],
    ];
    _ss(() => _pages.insertAll(_page + 1, pages));
    for (final p in pages) {
      _changed(p.first, now: true);
    }
    toast(context, 'Added ${pages.length} pages, one per preset');
  }

  /// A new page with [n] copies of the pattern, each with its own seed, in a grid.
  Future<void> _variations(PlotBox b, CatalogGen g) async {
    final n = await askNumber(context, 'How many variations?', presets: const [4, 6, 9, 12], unit: '');
    if (n == null || !mounted) return;
    final count = n.clamp(2, 20), cols = count <= 4 ? 2 : 3, rows = (count / cols).ceil();
    final a = _area, gap = 5.0;
    final cw = (a.width - gap * (cols - 1)) / cols, ch = (a.height - gap * (rows - 1)) / rows;
    final seed = g.params.where((p) => p.key == 'seed').firstOrNull;
    final r = math.Random();
    _mark();
    final page = <PlotBox>[
      for (var i = 0; i < count; i++)
        b.copy(sameSeed: true)
          ..params = {
            ...b.params,
            for (final p in g.params.where((p) => p.key == 'w' || p.key == 'h'))
              p.key: p.clean(p.key == 'w' ? cw.floorToDouble() : ch.floorToDouble()),
            if (seed != null) 'seed': seed.clean(r.nextInt(1 << 20)),
          }
          ..pos = Offset(a.left + (i % cols) * (cw + gap), a.top + (i ~/ cols) * (ch + gap)),
    ];
    _ss(() => _pages.insert(_page + 1, page));
    _goPage(_page + 1);
    for (final x in page) {
      _changed(x, now: true);
    }
  }

  Future<void> _patternInfo(CatalogGen g) => showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(g.name),
      content: SizedBox(
        width: 420,
        child: ListView(
          shrinkWrap: true,
          children: [
            Text('${g.category} · id "${g.id}" · ${g.presets.length} presets', style: T.small),
            if (g.description.isNotEmpty) Text(g.description, style: T.caption.copyWith(color: C.muted)),
            const SizedBox(height: 8),
            for (final p in g.params)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(p.label),
                subtitle: Text(
                  [
                    p.type,
                    if (p.min != null || p.max != null) '${p.min ?? ''} to ${p.max ?? ''}',
                    if (p.step != null) 'step ${p.step}',
                    if (p.choices.isNotEmpty) p.choices.join(', '),
                    'default ${p.def}',
                  ].join(' · '),
                ),
              ),
          ],
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
    ),
  );

  List<Widget> _genExtras(PlotBox b, CatalogGen g) {
    final mine = _myPresets[g.id] ?? const {};
    return [
      if (mine.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text('My presets', style: T.small),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final e in mine.entries)
              InputChip(
                label: Text(e.key),
                onPressed: () {
                  _mark();
                  b.params = {...g.defaults(), ...e.value};
                  _changed(b, now: true);
                },
                onDeleted: () => _dropPreset(g.id, e.key),
                deleteButtonTooltipMessage: 'Delete ${e.key}',
              ),
          ],
        ),
      ],
      Wrap(
        spacing: 4,
        children: [
          TextButton.icon(
            onPressed: () => _surprise(g),
            icon: const Icon(Icons.casino_outlined),
            label: const Text('Surprise me'),
          ),
          TextButton(onPressed: () => _savePreset(b), child: const Text('Save as my preset')),
          TextButton(
            onPressed: () {
              _ss(() => _clip = (g.id, Map.of(b.params)));
              toast(context, 'Settings copied');
            },
            child: const Text('Copy settings'),
          ),
          if (_clip?.$1 == g.id) TextButton(onPressed: _pasteParams, child: const Text('Paste settings')),
          if (g.presets.isNotEmpty) TextButton(onPressed: () => _sampler(b, g), child: const Text('A page per preset')),
          TextButton(onPressed: () => _variations(b, g), child: const Text('Variations...')),
          TextButton(onPressed: () => _patternInfo(g), child: const Text('About this pattern')),
        ],
      ),
    ];
  }

  void _pasteParams() {
    final b = _box, c = _clip;
    if (b == null || c == null || b.gen != c.$1) return;
    _mark();
    b.params = Map.of(c.$2);
    _changed(b, now: true);
  }

  // --- Quick transforms ---------------------------------------------------------------

  List<Widget> _quickTf(PlotBox b) {
    final keys = {for (final p in _cat.transforms) p.key};
    final quick = kQuickTf.where((q) => keys.contains(q.key)).toList();
    if (quick.isEmpty) return const [];
    return [
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final q in quick)
            ActionChip(
              label: Text(q.label),
              onPressed: () {
                _mark();
                b.tf = applyQuickTf(b.tf, q, _cat.transforms);
                _changed(b, now: true);
              },
            ),
        ],
      ),
      const SizedBox(height: 8),
    ];
  }

  // --- Mail merge rows ------------------------------------------------------------------

  void _setRows(String s) {
    _ss(() {
      _mergeRows = s;
      _mergeAt = 0;
    });
    _mergeCtl.text = s;
  }

  Future<void> _numberRowsAsk() async {
    final from = await askNumber(context, 'Start at', presets: const [1, 100], unit: '');
    if (from == null || !mounted) return;
    final to = await askNumber(context, 'End at', presets: const [10, 20, 50, 100], unit: '');
    if (to == null || !mounted) return;
    final style = await pickFromList<String>(context, 'Numbers look like', [
      for (final (id, label) in kNumberStyles) PickItem(label, id),
    ]);
    if (style == null || !mounted) return;
    _setRows(numberRows(from, to, pad: '${math.max(from, to)}'.length, style: style));
  }

  Future<void> _sampleRows() async {
    final s = await pickFromList<List<String>>(context, 'Sample rows', [
      for (final e in kMergeSamples.entries) PickItem(e.key, e.value, subtitle: e.value.take(4).join(', ')),
    ]);
    if (s != null) _setRows(s.join('\n'));
  }

  Future<void> _rowsFromFile() async {
    try {
      final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['csv', 'txt']);
      if (picked.isEmpty) return;
      _setRows(utf8.decode(await picked.first.readAsBytes(), allowMalformed: true));
    } catch (e) {
      if (mounted) toast(context, 'Couldn\'t read that file: ${cleanError('$e')}');
    }
  }

  List<Widget> _mergeExtras(List<Map<String, String>> rows) {
    final first = _texts.where((b) => mergeFields([b.text]).isNotEmpty).firstOrNull;
    final at = rows.isEmpty ? 0 : _mergeAt.clamp(0, rows.length - 1);
    return [
      Wrap(
        spacing: 4,
        children: [
          PopupMenuButton<String>(
            tooltip: 'Tidy the rows',
            onSelected: (op) => _setRows(editRows(_mergeRows, op)),
            itemBuilder: (_) => [for (final (id, label) in kRowTools) PopupMenuItem(value: id, child: Text(label))],
            child: const Padding(padding: EdgeInsets.all(10), child: Text('Tidy rows')),
          ),
          TextButton(onPressed: _numberRowsAsk, child: const Text('Number rows...')),
          TextButton(onPressed: _sampleRows, child: const Text('Sample lists...')),
          TextButton(onPressed: _rowsFromFile, child: const Text('From a file...')),
          if (_mergeRows.isNotEmpty) TextButton(onPressed: () => _setRows(''), child: const Text('Clear rows')),
        ],
      ),
      if (rows.isNotEmpty && first != null)
        Row(
          children: [
            IconButton(
              tooltip: 'Previous copy',
              onPressed: at > 0 ? () => _ss(() => _mergeAt = at - 1) : null,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Semantics(
                liveRegion: true,
                child: Text(
                  'Copy ${at + 1} of ${rows.length}: ${applyMerge(first.text, rows[at]).split('\n').first}',
                  style: T.small,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Next copy',
              onPressed: at < rows.length - 1 ? () => _ss(() => _mergeAt = at + 1) : null,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
    ];
  }

  // --- Pages --------------------------------------------------------------------------

  Future<void> _copyPageTimes() async {
    final n = await askNumber(context, 'How many copies of this page?', presets: const [2, 3, 5, 10], unit: '');
    if (n == null || !mounted) return;
    _mark();
    _ss(() {
      for (var i = 0; i < n.clamp(1, 50); i++) {
        _pages.insert(_page + 1, [for (final b in _boxes) b.copy(sameSeed: true)]);
      }
    });
  }

  void _pageTool(String what) {
    _mark();
    final cur = _boxes;
    _ss(() {
      switch (what) {
        case 'reverse':
          final r = _pages.reversed.toList();
          _pages
            ..clear()
            ..addAll(r);
        case 'dropEmpty':
          _pages.removeWhere((p) => !identical(p, cur) && !p.any((b) => b.hasContent));
        case 'split':
          // Every box after the first on this page gets a page of its own.
          final rest = cur.skip(1).toList();
          cur.removeRange(1, cur.length);
          _pages.insertAll(_page + 1, [
            for (final b in rest) [b],
          ]);
        case 'merge':
          for (final p in _pages) {
            if (!identical(p, cur)) cur.addAll(p);
          }
          _pages
            ..clear()
            ..add(cur);
      }
      _page = math.max(0, _pages.indexWhere((p) => identical(p, cur)));
      _sel = 0;
    });
    _text.text = _box?.text ?? '';
  }

  Future<void> _pageNumbers() async {
    final spot = await pickFromList<int>(context, 'Page numbers go', [
      for (final (i, s) in kPageNumberSpots.indexed) PickItem(s, i),
    ]);
    if (spot == null || !mounted) return;
    final style = await pickFromList<int>(context, 'Page numbers read', [
      for (final (i, s) in kPageLabelStyles.indexed) PickItem(s, i),
    ]);
    if (style == null || !mounted) return;
    _mark();
    final a = _area;
    final pos = switch (spot) {
      0 => Offset(a.center.dx - 10, a.bottom - 12),
      1 => Offset(a.right - 35, a.bottom - 12),
      _ => Offset(a.right - 35, a.top + 2),
    };
    _ss(() {
      for (final (i, p) in _pages.indexed) {
        p
          ..removeWhere((b) => b.label == 'Page number')
          ..add(
            PlotBox(text: pageLabel(i + 1, _pages.length, style), style: 'neat', em: 4, colour: 'black', pos: pos)
              ..label = 'Page number'
              ..mistakes = false,
          );
      }
    });
    for (final p in _pages) {
      _changed(p.last, now: true);
    }
  }

  void _dropPageNumbers() {
    _mark();
    _ss(() {
      for (final p in _pages) {
        p.removeWhere((b) => b.label == 'Page number');
        if (p.isEmpty && !widget.make) p.add(_firstBox());
      }
      _sel = 0;
    });
    _text.text = _box?.text ?? '';
  }

  Widget _pageExtras() => Wrap(
    children: [
      IconButton(
        tooltip: 'First page',
        onPressed: _page > 0 ? () => _goPage(0) : null,
        icon: const Icon(Icons.first_page_rounded),
      ),
      IconButton(
        tooltip: 'Last page',
        onPressed: _page < _pages.length - 1 ? () => _goPage(_pages.length - 1) : null,
        icon: const Icon(Icons.last_page_rounded),
      ),
      PopupMenuButton<String>(
        tooltip: 'More page tools',
        icon: const Icon(Icons.more_horiz_rounded),
        onSelected: (v) => switch (v) {
          'times' => _copyPageTimes(),
          'numbers' => _pageNumbers(),
          'noNumbers' => _dropPageNumbers(),
          _ => _pageTool(v),
        },
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'times', child: Text('Copy this page several times...')),
          PopupMenuItem(value: 'reverse', child: Text('Reverse the page order')),
          PopupMenuItem(value: 'dropEmpty', child: Text('Remove empty pages')),
          PopupMenuDivider(),
          PopupMenuItem(value: 'numbers', child: Text('Add page numbers...')),
          PopupMenuItem(value: 'noNumbers', child: Text('Remove page numbers')),
          PopupMenuDivider(),
          PopupMenuItem(value: 'split', child: Text('One box per page')),
          PopupMenuItem(value: 'merge', child: Text('Put every page on this one')),
        ],
      ),
    ],
  );

  // --- Send plan -------------------------------------------------------------------------

  /// Every file a send would upload, in order: (name, pen, boxes). Nothing is sent.
  /// The start of every file name: the set prefix or the first words, then the time.
  String _baseName(List<List<PlotBox>> pages, DateTime now) {
    final first = pages.first.first;
    final what = _prefix.trim().isNotEmpty
        ? slug(_prefix)
        : first.gen != null
        ? slug(_cat.byId(first.gen)?.name ?? first.gen!)
        : (first.isPicture ? 'drawing' : slug(first.text));
    return '${what}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
  }

  List<(String, String, List<PlotBox>)> _plan(List<List<PlotBox>> pages, List<Map<String, String>> rows, DateTime now) {
    final base = _baseName(pages, now);
    final library = [for (final p in penBook.value) p.name];
    final out = <(String, String, List<PlotBox>)>[];
    for (final row in rows.isEmpty ? <Map<String, String>?>[null] : rows) {
      for (final (pi, page) in pages.indexed) {
        final boxes = row == null
            ? page
            : [
                for (final b in page)
                  b.isPicture || b.gen != null ? b : (b.copy(sameSeed: true)..text = applyMerge(b.text, row, now: now)),
              ];
        final groups = groupByColour(boxes);
        if (_penOrder == 'az') groups.sort((a, b) => a.$1.toLowerCase().compareTo(b.$1.toLowerCase()));
        if (_penOrder == 'library') {
          int at(String c) => library.contains(c) ? library.indexOf(c) : library.length;
          groups.sort((a, b) => at(a.$1).compareTo(at(b.$1)));
        }
        for (final (colour, group) in groups) {
          final name = [
            base,
            if (row != null) slug(row.values.isEmpty ? 'row' : row.values.first, words: 2),
            if (pages.length > 1) 'p${pi + 1}',
            slug(colour, words: 2),
          ].join('_');
          // Two rows (or pens) that slug alike would overwrite each other's file.
          var unique = name;
          for (var n = 2; out.any((o) => o.$1 == unique); n++) {
            unique = '${name}_$n';
          }
          out.add((unique, colour, group));
        }
      }
    }
    return out;
  }

  List<List<PlotBox>> _toSend({bool thisPage = false, bool onlyPicked = false}) {
    if (onlyPicked) {
      final b = _box;
      return b == null || !b.hasContent || b.hidden
          ? []
          : [
              [b],
            ];
    }
    return [
      for (final p in thisPage ? [_boxes] : _pages)
        if (p.any((b) => b.hasContent && !b.hidden)) p.where((b) => b.hasContent && !b.hidden).toList(),
    ];
  }

  Future<void> _checkFirst() async {
    final pages = _toSend();
    if (pages.isEmpty) return toast(context, 'Nothing to send yet');
    final plan = _plan(pages, _rows, DateTime.now());
    final secs = plan.fold<int>(0, (t, s) => t + s.$3.fold(0, (u, b) => u + b.seconds));
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${plan.length} file${plan.length == 1 ? '' : 's'} would be uploaded'),
        content: SizedBox(
          width: 460,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final (i, (name, colour, boxes)) in plan.take(200).indexed)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(radius: 8, backgroundColor: penColor(colour)),
                  title: Text('${i + 1}. $name.gcode'),
                  subtitle: Text('$colour pen · ${boxes.length} box${boxes.length == 1 ? '' : 'es'}'),
                ),
              if (plan.length > 200) Text('... and ${plan.length - 200} more', style: T.small),
              const SizedBox(height: 8),
              Text(
                '${secs > 0 ? 'About ${fmtDuration(secs)} of plotting. ' : ''}'
                'Nothing has been sent. Sending only uploads; you start each file on the Plot tab.',
                style: T.caption.copyWith(color: C.muted),
              ),
            ],
          ),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ),
    );
  }

  Widget _sendSettings() => FoldPanel(
    key: const ValueKey('fold-send'),
    title: 'Send settings',
    icon: Icons.tune_rounded,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          initialValue: _prefix,
          decoration: const InputDecoration(
            labelText: 'File names start with',
            hintText: 'Leave empty to use the first words',
          ),
          onChanged: (v) => _prefix = v,
          onFieldSubmitted: (_) => _savePrefs(),
        ),
        const SizedBox(height: 8),
        Text('Pen order', style: T.small),
        Wrap(
          spacing: 6,
          children: [
            for (final (id, label) in const [
              ('placed', 'As placed'),
              ('library', 'Pen library order'),
              ('az', 'A to Z'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _penOrder == id,
                onSelected: (_) {
                  _ss(() => _penOrder = id);
                  _savePrefs();
                },
              ),
          ],
        ),
        Text(
          'Each pen is its own file; this is the order they are queued in.',
          style: T.caption.copyWith(color: C.muted),
        ),
      ],
    ),
  );

  // --- Design files and recovery ------------------------------------------------------------

  Future<void> _saveFile() async {
    try {
      final path = await FilePicker.saveFile(
        dialogTitle: 'Save design',
        fileName: 'plot_design.json',
        bytes: Uint8List.fromList(utf8.encode(designJson())),
      );
      if (path != null && mounted) toast(context, 'Saved $path');
    } catch (e) {
      await Clipboard.setData(ClipboardData(text: designJson()));
      if (mounted) toast(context, 'Couldn\'t save a file here, so the design was copied instead');
    }
  }

  Future<void> _openFile() async {
    try {
      final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['json']);
      if (picked.isEmpty || !mounted) return;
      loadDesign(utf8.decode(await picked.first.readAsBytes(), allowMalformed: true));
    } catch (e) {
      if (mounted) toast(context, 'Couldn\'t open that file: ${cleanError('$e')}');
    }
  }

  Future<void> _recover() async {
    final s = (await PlotStore.prefs())['autosave.$_kind'];
    if (!mounted) return;
    if (s is! String) return toast(context, 'Nothing to recover yet');
    loadDesign(s);
  }

  /// Keeps the latest work on this device a moment after each change.
  void _autosaveSoon() {
    _autosave?.cancel();
    _autosave = Timer(const Duration(seconds: 2), () async {
      if (!mounted) return;
      final p = await PlotStore.prefs();
      p['autosave.$_kind'] = designJson();
      await PlotStore.setPrefs(p);
    });
  }

  // --- Round 3: worksheet maker, label sheets, summary, all pages as SVG ------------

  Future<void> _worksheetMaker() async {
    var type = kWorksheetTypes.first.$1, level = 0, count = 20;
    var answers = true;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Worksheet maker'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: type,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Kind of sheet'),
                  items: [for (final (id, name) in kWorksheetTypes) DropdownMenuItem(value: id, child: Text(name))],
                  onChanged: (v) => set(() => type = v ?? type),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (i, l) in kWorksheetLevels.indexed)
                      ChoiceChip(label: Text(l), selected: level == i, onSelected: (_) => set(() => level = i)),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final c in kWorksheetCounts)
                      ChoiceChip(
                        label: Text('$c questions'),
                        selected: count == c,
                        onSelected: (_) => set(() => count = c),
                      ),
                  ],
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Answers on a page of their own'),
                  value: answers,
                  onChanged: (v) => set(() => answers = v),
                ),
                Text(
                  'Every tap makes a new set. Word sheets use the built-in word lists.',
                  style: T.caption.copyWith(color: C.muted),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Make it')),
          ],
        ),
      ),
    );
    if (go != true || !mounted) return;
    final words = [for (final l in kWordLists.values) ...l];
    final w = makeWorksheet(type, count: count, level: level, rng: math.Random(), words: words);
    if (w.questions.isEmpty) return toast(context, 'Nothing to make for that one');
    final em = count > 30 ? 4.0 : (count > 20 ? 5.0 : 6.0);
    PlotBox box(String text, double y, double size, String style) =>
        PlotBox(text: text, style: style, em: size, colour: _box?.colour ?? 'blue', pos: Offset(20, y))
          ..mistakes = false;
    _mark();
    final sheet = [box('${w.title}          Name:', 15, 7, 'bold'), box(w.questionText, 32, em, 'neat')];
    _ss(() {
      if (_boxes.length == 1 && !_boxes.first.hasContent) _boxes.clear();
      _boxes.addAll(sheet);
      if (answers) {
        _pages.insert(_page + 1, [box('Answers: ${w.title}', 15, 7, 'bold'), box(w.answerText, 32, em, 'neat')]);
      }
    });
    _select(_boxes.length - 1);
    for (final p in _pages) {
      for (final b in p) {
        if (b.paths.isEmpty && b.hasContent) _changed(b, now: true);
      }
    }
  }

  /// Copies of the picked box at every label of a sheet (only those clear of the lips).
  Future<void> _labelSheet() async {
    final b = _box;
    if (b == null) return;
    if (b.locked) return toast(context, 'This box is locked');
    final l = await pickFromList<LabelLayout>(context, 'Fill a label sheet (A4)', [
      for (final x in kLabelLayouts) PickItem(x.name, x, subtitle: '${x.cols * x.rows} labels'),
    ]);
    if (l == null || !mounted) return;
    final area = workArea(view.paperArea);
    final spots = [
      for (final o in l.origins())
        if (fitsIn(b.copy(sameSeed: true)..pos = o + const Offset(3, 3), area)) o + const Offset(3, 3),
    ];
    if (spots.isEmpty) return toast(context, 'No label on that sheet holds this box clear of the tray\'s lips');
    _mark();
    final copies = [for (final p in spots.skip(1)) b.copy(sameSeed: true)..pos = p];
    _ss(() {
      b.pos = spots.first;
      _boxes.addAll(copies);
    });
    for (final c in [b, ...copies]) {
      _moved(c); // text wraps where it starts: each copy needs its own preview
    }
    final left = l.cols * l.rows - spots.length;
    toast(context, 'Filled ${spots.length} labels${left > 0 ? '; $left are under the tray\'s lips or too small' : ''}');
  }

  String _summary() => designSummary([
    for (final p in _pages)
      [
        for (final b in p)
          (
            kind: b.gen != null ? 'Pattern' : (b.isPicture ? 'Picture' : 'Text'),
            what: _boxName(b),
            pen: b.colour,
            at: b.pos,
          ),
      ],
  ]);

  Future<void> _copySummary() async {
    await Clipboard.setData(ClipboardData(text: _summary()));
    if (mounted) toast(context, 'Summary copied');
  }

  Future<void> _copyAllSvg() async {
    final svg = joinSvgPages([for (final p in _pages) designSvg(p, colours: penArgb())]);
    await Clipboard.setData(ClipboardData(text: svg));
    if (mounted) toast(context, 'All ${_pages.length} pages copied as one SVG');
  }
}
