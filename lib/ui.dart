import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'moonraker.dart' show hideSecrets;
import 'package:flutter/services.dart';

class Palette {
  final Color bg, surface, surfaceHi, border, text, muted;

  /// Dark palettes (kept through [Contrast.contrast], which builds a new one).
  final bool isDark;
  const Palette({
    this.isDark = false,
    required this.bg,
    required this.surface,
    required this.surfaceHi,
    required this.border,
    required this.text,
    required this.muted,
  });

  static const dark = Palette(
    isDark: true,
    // 2026-12 "studio" refresh: deeper background, quieter borders.
    bg: Color(0xFF08090C),
    surface: Color(0xFF111318),
    surfaceHi: Color(0xFF191C23),
    border: Color(0xFF23272F),
    text: Color(0xFFECEFF4),
    muted: Color(0xFF8A93A3),
  );
  static const light = Palette(
    bg: Color(0xFFF5F6F8),
    surface: Color(0xFFFFFFFF),
    surfaceHi: Color(0xFFEEF0F3),
    border: Color(0xFFE1E4EA),
    text: Color(0xFF12161D),
    muted: Color(0xFF5A6373),
  );
}

extension Contrast on Palette {
  /// Higher-contrast variant: brighter secondary text and borders.
  Palette contrast() => Palette(
        isDark: isDark,
        bg: bg,
        surface: surface,
        surfaceHi: surfaceHi,
        border: Color.lerp(border, text, 0.45)!,
        text: text,
        muted: Color.lerp(muted, text, 0.5)!,
      );
}

/// Mac: keep the window above other apps (camera views). Off when [on] is false.
void keepOnTop(bool on) {
  if (!Platform.isMacOS) return;
  const MethodChannel('printerhub/statusbar').invokeMethod('setOnTop', on).catchError((_) => null);
}

/// Display units, set from Settings at the app root.
class Units {
  static bool fahrenheit = false, twelveHour = false, grams = false, tenths = false;

  /// "215°" or "419°" (Fahrenheit when set); [unit] adds the C/F letter.
  static String deg(num c, {bool unit = false}) {
    final v = fahrenheit ? c * 9 / 5 + 32 : c;
    // Settings → Appearance → "Tenths of a degree".
    return '${v.toStringAsFixed(tenths ? 1 : 0)}°${unit ? (fahrenheit ? 'F' : 'C') : ''}';
  }
}

const accents = <String, Color>{
  'Mint': Color(0xFF2EE6A6),
  'Blue': Color(0xFF4C8DFF),
  'Violet': Color(0xFF9B7BFF),
  'Orange': Color(0xFFFF8A3D),
  'Pink': Color(0xFFFF5FA2),
  'Lime': Color(0xFFB4E62E),
};

/// Current palette. Set by [buildTheme]; the app root is re-keyed whenever the
/// theme changes, so every widget rebuilds and these plain reads stay in sync.
class C {
  static Palette _p = Palette.dark;
  static Color _accent = accents['Mint']!;

  static bool get dark => _p.isDark;
  static Color get bg => _p.bg;
  static Color get surface => _p.surface;
  static Color get surfaceHi => _p.surfaceHi;
  static Color get border => _p.border;
  static Color get text => _p.text;
  static Color get muted => _p.muted;
  static Color get accent => _accent;

  static const hot = Color(0xFFFF8A3D);
  static const bed = Color(0xFF5B9DFF);
  static const chamber = Color(0xFFB98CFF);
  static const danger = Color(0xFFFF5470);
  static const warn = Color(0xFFF5A524);

  /// Fill for destructive buttons and error snack bars: white text on
  /// [danger] is only 3.1:1, this is 4.8:1.
  static const dangerFill = Color(0xFFD6304F);

  /// A status colour made readable as text/icon on light surfaces (same 32%
  /// darkening the theme uses for `primary`). Unchanged in dark mode.
  static Color ink(Color c) => dark ? c : Color.lerp(c, Colors.black, 0.32)!;

  /// One colour per extruder on multi-tool printers (Snapmaker U1).
  static const tools = [hot, Color(0xFFFFC145), Color(0xFF3DDC97), Color(0xFFFF6FB5)];
}

/// Corner radii. See docs/designs/ui-style.md.
class R {
  static const sm = 8.0, md = 12.0, lg = 16.0, xl = 20.0;
}

/// Type scale (no colour: add it with `copyWith`, C changes at runtime).
/// Body text is the Material default (14). See docs/designs/ui-style.md.
class T {
  static const caption = TextStyle(fontSize: 11);
  static const label = TextStyle(fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 0.8);
  static const small = TextStyle(fontSize: 13);
  static const value = TextStyle(
      fontSize: 15, fontWeight: FontWeight.w600, fontFeatures: [FontFeature.tabularFigures()]);
  static const title = TextStyle(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: -0.2);
  static const heading = TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.3);
  static const hero = TextStyle(
      fontSize: 28,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.6,
      fontFeatures: [FontFeature.tabularFigures()]);
}

/// Motion. See docs/designs/ui-style.md. Everything is skipped when the OS
/// asks for reduced motion.
class M {
  static const fast = Duration(milliseconds: 150);
  static const base = Duration(milliseconds: 260);
  static const enter = Duration(milliseconds: 420);
  static const curve = Curves.easeOutCubic;
  static const stagger = 45; // ms between items, capped at 8 items
  static bool reduced(BuildContext c) => MediaQuery.maybeDisableAnimationsOf(c) ?? false;
}

/// Bumped each time a tab is shown so the [Reveal]s inside it replay.
class RevealScope extends InheritedWidget {
  final int epoch;
  const RevealScope({super.key, required this.epoch, required super.child});
  static int of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<RevealScope>()?.epoch ?? 0;
  @override
  bool updateShouldNotify(RevealScope old) => old.epoch != epoch;
}

/// Fades a child in while it rises 12px, [index] steps later than the first.
class Reveal extends StatefulWidget {
  final int index;
  final Widget child;
  const Reveal({super.key, this.index = 0, required this.child});
  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: M.enter);
  late final _a = CurvedAnimation(parent: _c, curve: M.curve);
  int? _epoch;
  Timer? _t;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final e = RevealScope.of(context);
    if (e == _epoch) return;
    final first = _epoch == null;
    _epoch = e;
    _t?.cancel();
    // Rows built because the list was scrolled show at once: only what's on
    // screen when it opens comes in one after another.
    // (Vertical lists only, and only a row's first build: switching back to
    // a tab replays its entrance even when it's scrolled.)
    final pos = Scrollable.maybeOf(context)?.position;
    final scrolled = first && pos != null && pos.axis == Axis.vertical && pos.hasPixels && pos.pixels > 0;
    if (M.reduced(context) || scrolled) {
      _c.value = 1;
      return;
    }
    _c.value = 0;
    _t = Timer(Duration(milliseconds: M.stagger * math.min(widget.index, 8)),
        () => mounted ? _c.forward() : null);
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _a,
        builder: (_, child) => Opacity(
          opacity: _a.value,
          child: Transform.translate(offset: Offset(0, 12 * (1 - _a.value)), child: child),
        ),
        child: widget.child,
      );
}

/// Wraps each child in a [Reveal] so they enter one after another.
List<Widget> staggered(List<Widget> children) =>
    [for (final (i, w) in children.indexed) Reveal(index: i, child: w)];

const mono = TextStyle(
  fontFamily: 'Menlo',
  fontFamilyFallback: ['Courier New', 'monospace'],
  fontSize: 13,
);

ThemeData buildTheme(Palette p, Color accent) {
  C._p = p;
  C._accent = accent;
  final brightness = C.dark ? Brightness.dark : Brightness.light;
  // Light backgrounds need a deeper accent for readable text and icons.
  final primary = C.dark ? accent : Color.lerp(accent, Colors.black, 0.32)!;
  final scheme = ColorScheme.fromSeed(seedColor: accent, brightness: brightness)
      .copyWith(
    primary: primary,
    onPrimary: C.dark ? const Color(0xFF06120D) : Colors.white,
    secondaryContainer: accent.withValues(alpha: 0.18),
    onSecondaryContainer: p.text,
    surface: p.bg,
    onSurface: p.text,
    error: C.danger,
  );
  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bg,
  );
  // Theme-level text styles replace (not merge with) the platform font, so
  // start each from the theme's own style.
  final tt = base.textTheme;
  TextStyle f(TextStyle s) => tt.bodyMedium!.merge(s);
  return base.copyWith(
    appBarTheme: AppBarTheme(
      backgroundColor: p.bg,
      foregroundColor: p.text,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 16,
      titleTextStyle: f(T.title.copyWith(color: p.text)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.bg,
      surfaceTintColor: Colors.transparent,
      indicatorColor: accent.withValues(alpha: 0.16),
      indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(R.md)),
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith((s) => f(TextStyle(
          fontSize: 11, fontWeight: FontWeight.w600, color: s.contains(WidgetState.selected) ? p.text : p.muted))),
      iconTheme: WidgetStateProperty.resolveWith(
          (s) => IconThemeData(color: s.contains(WidgetState.selected) ? p.text : p.muted)),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: p.bg,
      minWidth: 76,
      indicatorColor: accent.withValues(alpha: 0.16),
      indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(R.md)),
      selectedIconTheme: IconThemeData(color: p.text),
      unselectedIconTheme: IconThemeData(color: p.muted),
      selectedLabelTextStyle: f(TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.text)),
      unselectedLabelTextStyle: f(TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.muted)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surfaceHi,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(R.md),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(R.md),
        borderSide: BorderSide(color: primary, width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    ),
    filledButtonTheme: FilledButtonThemeData(style: _button(f)),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: _button(f).copyWith(side: WidgetStatePropertyAll(BorderSide(color: p.border)))),
    textButtonTheme: TextButtonThemeData(style: _button(f)),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      backgroundColor: primary,
      foregroundColor: scheme.onPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(R.lg)),
    ),
    cardTheme: const CardThemeData(elevation: 0),
    tabBarTheme: TabBarThemeData(
      tabAlignment: TabAlignment.start,
      dividerColor: p.border,
      labelStyle: f(const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
      unselectedLabelStyle: f(const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20), side: BorderSide(color: p.border)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: p.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(R.md), side: BorderSide(color: p.border)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
    }),
    dividerTheme: DividerThemeData(color: p.border, space: 1),
    sliderTheme: SliderThemeData(
      activeTrackColor: accent,
      inactiveTrackColor: p.surfaceHi,
      thumbColor: accent,
      trackHeight: 6,
    ),
    chipTheme: ChipThemeData(
      backgroundColor: p.surfaceHi,
      selectedColor: accent.withValues(alpha: 0.16),
      labelStyle: f(TextStyle(color: p.text)),
      side: BorderSide(color: p.border),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(R.sm)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(R.sm))),
        side: WidgetStatePropertyAll(BorderSide(color: p.border)),
        backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? accent.withValues(alpha: 0.16) : null),
        foregroundColor: WidgetStatePropertyAll(p.text),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : p.muted),
      trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? accent : p.surfaceHi),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
  );
}

/// Buttons: [R.md] corners, 44 tall at least, 14/600 labels.
ButtonStyle _button(TextStyle Function(TextStyle) f) => ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(R.md))),
      textStyle: WidgetStatePropertyAll(f(const TextStyle(fontSize: 14, fontWeight: FontWeight.w600))),
    );

/// The rounded card every section sits in.
class Panel extends StatelessWidget {
  final String? title;
  final IconData? icon;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  /// The panel that holds the screen's main thing (the job, the slice
  /// preview): a soft accent line along its top. One per screen.
  final bool main;

  const Panel({
    super.key,
    this.title,
    this.icon,
    this.trailing,
    required this.child,
    this.padding, // 20 on wide screens, 16 on phones
    this.main = false,
  });

  @override
  Widget build(BuildContext context) {
    final pad = padding ?? EdgeInsets.all(MediaQuery.sizeOf(context).width >= 600 ? 20 : 16);
    final body = Container(
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(R.xl),
        border: Border.all(color: C.border),
      ),
      padding: pad,
      // Transparent Material so list rows and buttons inside show their ink.
      child: Material(
        type: MaterialType.transparency,
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title != null) ...[
            // At least 32 tall; a header button keeps a full 48 px tap target.
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 32),
              child: LayoutBuilder(builder: (context, box) => Row(children: [
                if (icon != null) ...[
                  Icon(icon, size: 18, color: C.muted),
                  const SizedBox(width: 10),
                ],
                // Sentence case, like a heading (not a shouted label).
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(title!, overflow: TextOverflow.ellipsis, style: T.title),
                  ),
                ),
                if (trailing != null)
                  // Full-size tap target (48 px), so the header grows to fit it.
                  // Narrow panels: the buttons shrink a little rather than overflow.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: (box.maxWidth - 90).clamp(48, double.infinity)), // leave the title room
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Theme(
                        data: Theme.of(context).copyWith(materialTapTargetSize: MaterialTapTargetSize.padded),
                        child: trailing!,
                      ),
                    ),
                  ),
              ])),
            ),
            const SizedBox(height: 12),
          ],
          child,
        ],
      ),
    ));
    if (!main) return body;
    // The accent line, clipped to the rounded corners.
    return Stack(children: [
      body,
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(R.xl)),
          child: Container(height: 1.5, color: C.accent.withValues(alpha: 0.25)),
        ),
      ),
    ]);
  }
}

/// A group of choices (preheat, speeds, materials) on one row that scrolls
/// sideways, never wrapping into a lonely second line.
class ChoiceRow extends StatelessWidget {
  final List<Widget> children;
  final Widget? lead; // a short label before the choices ("Preheat")
  const ChoiceRow({super.key, required this.children, this.lead});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          if (lead != null) ...[lead!, const SizedBox(width: 10)],
          for (final (i, c) in children.indexed) ...[if (i > 0) const SizedBox(width: 8), c],
        ]),
      );
}

/// A list row's leading icon: in a 36 px rounded square.
class RowIcon extends StatelessWidget {
  final IconData icon;
  final Color? color;
  const RowIcon(this.icon, {super.key, this.color});

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: C.surfaceHi, borderRadius: BorderRadius.circular(R.md)),
        alignment: Alignment.center,
        child: Icon(icon, size: 20, color: color ?? C.muted),
      );
}

/// A list row in the refreshed style: 56–64 px, [RowIcon] in front, one
/// trailing thing (a value, a chevron or a ⋯ menu).
class ListRow extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  const ListRow({super.key, required this.icon, required this.title, this.iconColor, this.subtitle, this.trailing, this.onTap});

  @override
  Widget build(BuildContext context) => ListTile(
        minTileHeight: 56,
        contentPadding: const EdgeInsets.symmetric(horizontal: 4),
        leading: RowIcon(icon, color: iconColor),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: subtitle == null ? null : Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: C.muted)),
        trailing: trailing ?? (onTap == null ? null : Icon(Icons.chevron_right_rounded, color: C.muted)),
        onTap: onTap,
      );
}

/// A big number with its unit smaller and muted ("215 °C").
Widget heroValue(String value, String unit, {Color? color}) => Text.rich(TextSpan(children: [
      TextSpan(text: value, style: T.hero.copyWith(color: color)),
      if (unit.isNotEmpty) TextSpan(text: ' $unit', style: T.hero.copyWith(fontSize: T.hero.fontSize! * 0.6, color: C.muted)),
    ]));

/// Tappable card surface used by list rows and tiles. Sinks slightly while
/// pressed.
class Tile extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final double radius;
  final bool selected;
  const Tile(
      {super.key, required this.child, this.onTap, this.onLongPress, this.radius = R.lg, this.selected = false});

  @override
  State<Tile> createState() => _TileState();
}

class _TileState extends State<Tile> {
  bool _down = false;

  @override
  // Selected shows as a tint; screen readers hear it too.
  Widget build(BuildContext context) => Semantics(
        selected: widget.selected,
        child: AnimatedScale(
        scale: _down && !M.reduced(context) ? 0.98 : 1,
        duration: M.fast,
        curve: M.curve,
        child: AnimatedContainer(
          duration: M.base,
          curve: M.curve,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(widget.radius)),
          child: Material(
            color: widget.selected ? Color.alphaBlend(C.accent.withValues(alpha: 0.06), C.surface) : C.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(widget.radius),
              side: BorderSide(
                  color: widget.selected ? C.accent : C.border, width: widget.selected ? 1.5 : 1),
            ),
            child: InkWell(
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              // Desktop: right-click does what a long-press does.
              onSecondaryTap: widget.onLongPress,
              onHighlightChanged: (v) => setState(() => _down = v),
              child: widget.child,
            ),
          ),
        ),
      ),
      );
}

/// Circular temperature gauge with a target tick. Animates between readings.
class TempGauge extends StatelessWidget {
  final String label;
  final IconData icon;
  final double temp, target, max;
  final Color color;
  final VoidCallback? onTap;

  const TempGauge({
    super.key,
    required this.label,
    required this.icon,
    required this.temp,
    required this.target,
    required this.max,
    required this.color,
    this.onTap,
    this.onLongPress,
  });

  /// Long-press: usually "turn this heater off".
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final heating = target > 0;
    return Semantics(
      label: '$label ${Units.deg(temp, unit: true)}${heating ? ', heating to ${Units.deg(target, unit: true)}' : ', off'}',
      excludeSemantics: onTap == null,
      button: onTap != null,
      child: Tile(
      radius: R.lg,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 16, 10, 14),
        child: LayoutBuilder(builder: (context, c) {
          final d = math.min(104.0, c.maxWidth);
          return Column(children: [
            SizedBox(
              width: d,
              height: d,
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: temp),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (context, t, _) => CustomPaint(
                  painter: _ArcPainter(
                    (t / max).clamp(0.0, 1.0),
                    heating ? (target / max).clamp(0.0, 1.0) : null,
                    color,
                    C.surfaceHi,
                    C.text,
                  ),
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(
                        Units.deg(t),
                        style: TextStyle(
                            fontSize: d > 90 ? 24 : 20,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                      Text(
                        heating ? '→ ${Units.deg(target)}' : 'off',
                        style: TextStyle(
                            fontSize: 11, color: heating ? color : C.muted),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    style: T.label.copyWith(fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0, color: C.muted)),
              ),
            ]),
          ]);
        }),
      ),
    ));
  }
}

class _ArcPainter extends CustomPainter {
  final double value;
  final double? target;
  final Color color, track, tick;
  _ArcPainter(this.value, this.target, this.color, this.track, this.tick);

  static const _start = math.pi * 0.75, _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(7);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..color = track;
    canvas.drawArc(r, _start, _sweep, false, p);
    if (value > 0) {
      canvas.drawArc(r, _start, _sweep * value, false, p..color = color);
    }
    if (target != null) {
      final a = _start + _sweep * target!;
      final dir = Offset(math.cos(a), math.sin(a));
      final rad = r.width / 2;
      canvas.drawLine(
        r.center + dir * (rad - 7),
        r.center + dir * (rad + 7),
        Paint()
          ..color = tick
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_ArcPainter o) =>
      o.value != value || o.target != target || o.color != color;
}

/// Animated circular progress with a centred label.
class ProgressRing extends StatelessWidget {
  final double value;
  final double size, stroke;
  final Color? color;
  final Widget? center;
  const ProgressRing({
    super.key,
    required this.value,
    this.size = 96,
    this.stroke = 8,
    this.color,
    this.center,
  });

  @override
  Widget build(BuildContext context) => Semantics(
      label: '${(value.clamp(0.0, 1.0) * 100).round()} percent done',
      child: SizedBox(
        width: size,
        height: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: value.clamp(0.0, 1.0)),
          duration: const Duration(milliseconds: 800),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => Stack(fit: StackFit.expand, children: [
            CircularProgressIndicator(
              value: v,
              strokeWidth: stroke,
              strokeCap: StrokeCap.round,
              backgroundColor: C.surfaceHi,
              color: color ?? C.accent,
            ),
            Center(
              child: center ??
                  Text('${(v * 100).toStringAsFixed(0)}%',
                      style: TextStyle(
                          fontSize: size / 4,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ]),
        ),
      ));
}

/// [gaveUp]: several connection attempts failed, so say "Offline" rather
/// than "Connecting" forever.
(Color, String) statusStyle(String state, bool online, {bool gaveUp = false, String? klippy}) {
  // Moonraker answers but Klipper doesn't: not a network problem.
  if (!online && klippy != null) {
    return switch (klippy) {
      'shutdown' => (C.ink(C.danger), 'Shut down'),
      'error' => (C.ink(C.danger), 'Klipper error'),
      'startup' => (C.ink(C.warn), 'Starting'),
      'disconnected' => (C.ink(C.warn), 'Klipper off'),
      _ => (C.ink(C.warn), 'Not ready'),
    };
  }
  if (!online) return (C.muted, gaveUp ? 'Offline' : 'Connecting');
  return switch (state) {
    'printing' => (C.ink(C.accent), 'Printing'),
    'paused' => (C.ink(C.warn), 'Paused'),
    'error' => (C.ink(C.danger), 'Error'),
    'complete' => (C.ink(C.bed), 'Complete'),
    'cancelled' => (C.muted, 'Cancelled'),
    _ => (C.text, 'Ready'),
  };
}

class StatusPill extends StatelessWidget {
  final String state;
  final bool online;

  /// Dot and coloured label only, for use inside a line of text.
  final bool dense;

  /// Shows "Offline" instead of "Connecting" (several attempts failed).
  final bool gaveUp;

  /// Klipper's state when Moonraker answers but Klipper isn't ready.
  final String? klippy;
  const StatusPill({super.key, required this.state, required this.online, this.dense = false, this.gaveUp = false, this.klippy});

  @override
  Widget build(BuildContext context) {
    final (color, label) = statusStyle(state, online, gaveUp: gaveUp, klippy: klippy);
    final live = online && state == 'printing';
    return Semantics(
      label: 'Status: $label',
      excludeSemantics: true,
      child: AnimatedContainer(
      duration: M.base,
      curve: M.curve,
      padding: dense ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: dense ? null : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _Breathe(
          on: live,
          child: Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color)),
      ]),
    ));
  }
}

/// Slow opacity pulse for the "printing" dot.
class _Breathe extends StatefulWidget {
  final bool on;
  final Widget child;
  const _Breathe({required this.on, required this.child});
  @override
  State<_Breathe> createState() => _BreatheState();
}

class _BreatheState extends State<_Breathe> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  // Built once: a CurvedAnimation per build would add a listener to _c each time.
  late final _curve = CurvedAnimation(parent: _c, curve: Curves.easeInOut);
  late final _fade = Tween(begin: 0.4, end: 1.0).animate(_curve);

  void _sync() {
    if (widget.on && !M.reduced(context)) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_Breathe old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: _fade,
        child: widget.child,
      );
}

class StatTile extends StatelessWidget {
  final String label, value;
  const StatTile({super.key, required this.label, required this.value});

  // Read as one "Elapsed: 1h 2m" rather than two separate bits of text.
  @override
  Widget build(BuildContext context) => Keep((label, value, C.muted, T.value), (_) => MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: T.caption.copyWith(color: C.muted)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, maxLines: 1, style: T.value),
            ),
          ],
        ),
      ));
}

/// Shows what [build] made and makes it again only when [on] changes. For
/// parts of a screen that redraws several times a second while printing.
/// [build] must read anything not in [on] when it's used (in a button's
/// handler), not while building.
class Keep extends StatefulWidget {
  final Object on;
  final WidgetBuilder build;
  const Keep(this.on, this.build, {super.key});
  @override
  State<Keep> createState() => _KeepState();
}

class _KeepState extends State<Keep> {
  Widget? _made;

  @override
  void didUpdateWidget(covariant Keep old) {
    super.didUpdateWidget(old);
    if (old.on != widget.on) _made = null;
  }

  @override
  void reassemble() {
    super.reassemble();
    _made = null;
  }

  @override
  Widget build(BuildContext context) => _made ??= widget.build(context);
}

/// Stats in fixed columns (so values line up), 12 apart.
class StatGrid extends StatelessWidget {
  final int columns;
  final List<Widget> children;
  const StatGrid({super.key, this.columns = 3, required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final w = (box.maxWidth - 12 * (columns - 1)) / columns;
        return Wrap(spacing: 12, runSpacing: 12, children: [
          for (final c in children) SizedBox(width: w, child: c),
        ]);
      });
}

/// Amber info strip for "you can't do this right now" hints.
class Hint extends StatelessWidget {
  final String text;
  final Color? color;
  const Hint(this.text, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    final c = C.ink(color ?? C.warn);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(R.md),
      ),
      child: Row(children: [
        Icon(Icons.info_outline_rounded, size: 18, color: c),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: T.small)),
      ]),
    );
  }
}

/// Section heading inside a page.
class Heading extends StatelessWidget {
  final String text;
  const Heading(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 10),
        child: Text(text, style: T.heading),
      );
}

/// Shared empty and error states (loading stays a plain spinner). Doesn't
/// scroll: wrap in a ListView to keep pull-to-refresh working.
class StateView extends StatelessWidget {
  final IconData icon;
  final String text;
  final bool error;
  final Widget? action;

  const StateView.empty(this.icon, this.text, {super.key, this.action}) : error = false;

  StateView.error(String message, {super.key, VoidCallback? onRetry})
      : text = cleanError(message),
        icon = Icons.error_outline_rounded,
        error = true,
        action = onRetry == null
            ? null
            : FilledButton.tonal(onPressed: onRetry, child: const Text('Retry'));

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: error ? 32 : 40, color: error ? C.ink(C.danger) : C.muted),
            const SizedBox(height: 12),
            Text(text,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: T.small.copyWith(color: error ? C.text : C.muted)),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ]),
        ),
      );
}

/// "Exception: x" and "ParallelWaitError(2 errors): x" read as just "x".
String cleanError(String m) =>
    hideSecrets(m).replaceFirst(RegExp(r'^(\w*Exception: |\w+Error\(.*?\): )'), '');

String fmtDuration(num? secs) {
  if (secs == null || secs <= 0 || !secs.isFinite) return '—';
  final d = Duration(seconds: secs.round());
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  if (h >= 48) return '${d.inDays}d ${h % 24}h';
  if (h > 0) return '${h}h ${m}m';
  if (m > 0) return '${m}m ${s}s';
  return '${s}s';
}

String fmtBytes(int b) {
  if (b < 0) return '—';
  if (b < 1024) return '$b B';
  if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
  if (b < 1024 * 1024 * 1024) return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String _two(int n) => n.toString().padLeft(2, '0');
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String fmtAgo(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.isNegative) return d.inMinutes > -1 ? 'just now' : 'in ${fmtDuration(-d.inSeconds)}';
  if (d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes}m ago';
  if (d.inDays < 1) return '${d.inHours}h ago';
  if (d.inDays < 7) return '${d.inDays}d ago';
  return fmtDate(t);
}

String fmtDate(DateTime t) => '${t.year}-${_two(t.month)}-${_two(t.day)}';

/// "18:42:07", or "6:42:07 PM" with the 12-hour setting.
String fmtClock(DateTime t) => Units.twelveHour
    ? '${t.hour % 12 == 0 ? 12 : t.hour % 12}:${_two(t.minute)}:${_two(t.second)} ${t.hour < 12 ? 'AM' : 'PM'}'
    : '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';

/// "18:42", or "6:42 PM" with the 12-hour setting; no date.
String fmtHmOnly(DateTime t) => Units.twelveHour
    ? '${t.hour % 12 == 0 ? 12 : t.hour % 12}:${_two(t.minute)} ${t.hour < 12 ? 'AM' : 'PM'}'
    : '${_two(t.hour)}:${_two(t.minute)}';

/// A stored "HH:mm" (quiet hours, rules) shown the way the clock setting
/// says: "22:00" or "10:00 PM". Anything else is shown as it is.
String fmtHmText(String hhmm) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(hhmm.trim());
  if (m == null) return hhmm;
  return fmtHmOnly(DateTime(2000, 1, 1, int.parse(m[1]!), int.parse(m[2]!)));
}

/// "2026-11-01 18:42": the date once, then the time.
String fmtDateTime(DateTime t) => '${fmtDate(t)} ${fmtHmOnly(t)}';

/// "18:42" today, "Tue 18:42" on another day.
String fmtTime(DateTime t) {
  final now = DateTime.now();
  final hm = fmtHmOnly(t);
  final sameDay =
      t.year == now.year && t.month == now.month && t.day == now.day;
  if (sameDay) return hm;
  // A weekday alone is ambiguous more than six days away.
  if (t.difference(now).inDays.abs() >= 6) return '${fmtDate(t)} $hm';
  return '${_days[t.weekday - 1]} $hm';
}

String fmtFilament(num mm) {
  if (mm <= 0) return '—';
  // Settings → Appearance → "Filament in grams" (1.75 mm, PLA density).
  if (Units.grams) return '${(math.pi * 0.875 * 0.875 * mm / 1000 * 1.24).toStringAsFixed(mm > 300000 ? 0 : 1)} g';
  if (mm >= 1000) return '${(mm / 1000).toStringAsFixed(1)} m';
  return '${mm.toStringAsFixed(0)} mm';
}

void toast(BuildContext context, String text, {bool error = false}) =>
    _snack(ScaffoldMessenger.of(context), text, error: error);

/// Replaces the snackbar on screen (they don't queue up behind each other).
/// Errors are cleaned of "Exception:" and get a Copy button.
void _snack(ScaffoldMessengerState m, String text, {bool error = false}) {
  final t = error ? cleanError(text) : text;
  m
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      backgroundColor: error ? C.dangerFill : null,
      duration: Duration(seconds: error ? 6 : 4),
      action: error
          ? SnackBarAction(
              label: 'Copy', textColor: Colors.white, onPressed: () => Clipboard.setData(ClipboardData(text: t)))
          : null,
      content: Text(t, style: error ? const TextStyle(color: Colors.white) : null),
    ));
}

/// Runs a printer action and reports failure (or success) in a snackbar.
/// Returns whether it worked, so callers can skip follow-up steps.
Future<bool> run(BuildContext context, Future<void> Function() action,
    {String? done}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await action();
    if (done != null) _snack(messenger, done);
    return true;
  } catch (e) {
    _snack(messenger, '$e', error: true);
    return false;
  }
}

Future<bool> confirm(BuildContext context, String title,
    {String? message, String action = 'Confirm', bool danger = false}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel')),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(
                  backgroundColor: C.dangerFill, foregroundColor: Colors.white)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok ?? false;
}

/// A second check when controlling a printer from away, where you can't see
/// what you're stopping. Always true at home.
Future<bool> confirmAway(BuildContext context, bool away, String what) async =>
    !away ||
    await confirm(context, 'You are away from the printer',
        message: 'Really $what? Nobody may be there to check it.', action: 'Yes, $what', danger: true);

/// Number prompt with one-tap presets (0 shows as "Off"). Typed values
/// outside [min]..[max] (or not a whole number) show an error instead of
/// being sent; presets are trusted. [hint] is a line under the title.
Future<int?> askNumber(BuildContext context, String title,
    {List<int> presets = const [], String unit = '°C', int min = 0, int? max, String? hint, int? initial}) =>
    showDialog<int>(
      context: context,
      builder: (_) => _NumberDialog(title: title, presets: presets, unit: unit, min: min, max: max, hint: hint, initial: initial),
    );

/// Why [text] isn't an acceptable whole number in [min]..[max], or null.
String? numberError(String text, {int min = 0, int? max}) {
  final t = text.trim();
  if (t.isEmpty) return 'Type a number';
  final v = int.tryParse(t) ?? double.tryParse(t.replaceAll(',', '.'))?.round();
  if (v == null) return 'Not a number';
  if (v < min) return 'At least $min';
  if (max != null && v > max) return 'At most $max';
  return null;
}

class _NumberDialog extends StatefulWidget {
  final String title, unit;
  final String? hint;
  final List<int> presets;
  final int min;
  final int? max, initial;
  const _NumberDialog(
      {required this.title, required this.presets, required this.unit, required this.min, this.max, this.hint, this.initial});
  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final _c = TextEditingController(text: widget.initial?.toString() ?? '');
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    final e = numberError(_c.text, min: widget.min, max: widget.max);
    if (e != null) return setState(() => _error = e);
    final t = _c.text.trim();
    Navigator.pop(context, int.tryParse(t) ?? double.parse(t.replaceAll(',', '.')).round());
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.hint != null) ...[
              Text(widget.hint!, style: T.small.copyWith(color: C.muted)),
              const SizedBox(height: 12),
            ],
            if (widget.presets.isNotEmpty)
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final p in widget.presets)
                  ActionChip(
                    label: Text(p == 0 ? 'Off' : '$p${widget.unit}'),
                    onPressed: () => Navigator.pop(context, p),
                  ),
              ]),
            const SizedBox(height: 16),
            TextField(
              controller: _c,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: 'Custom',
                suffixText: widget.unit.trim(),
                errorText: _error,
                helperText: widget.max == null ? null : '${widget.min}–${widget.max}${widget.unit}',
              ),
              onChanged: (_) => _error == null ? null : setState(() => _error = null),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _submit, child: const Text('Set')),
        ],
      );
}

/// Free-text prompt.
Future<String?> askText(BuildContext context, String title,
        {String initial = '', String? hint, String action = 'OK', int? maxLength}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _TextDialog(title: title, initial: initial, hint: hint, action: action, maxLength: maxLength),
    );

class _TextDialog extends StatefulWidget {
  final String title, initial, action;
  final String? hint;
  final int? maxLength;
  const _TextDialog({required this.title, required this.initial, required this.action, this.hint, this.maxLength});
  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _c = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: _c,
            autofocus: true,
            maxLength: widget.maxLength,
            decoration: InputDecoration(
              hintText: widget.hint,
              suffixIcon: IconButton(
                tooltip: 'Clear',
                icon: const Icon(Icons.close_rounded, size: 18),
                onPressed: _c.clear,
              ),
            ),
            onSubmitted: (v) => Navigator.pop(context, v.trim()),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, _c.text.trim()), child: Text(widget.action)),
        ],
      );
}


/// Every keyboard shortcut in the app, by screen (Help → Keyboard shortcuts,
/// or ⌘/Ctrl / on the home or a printer's screen).
///
/// [extra]: more shortcuts as (screen, keys, what) records, e.g. the slicer
/// and tools screens' own; grouped by screen after the app's.
List<(String, List<(String, String)>)> keyboardShortcuts({required bool mac, List<(String, String, String)> extra = const []}) {
  final m = mac ? '⌘' : 'Ctrl';
  return [
    ('Printers (home)', [
      ('$m 1–9', 'Open a printer, in the order shown'),
      ('$m F', 'Find a file on every printer'),
      ('$m N', 'Add a printer'),
      ('$m L', 'Camera wall'),
      ('$m ,', 'Settings'),
      ('$m /', 'This list (on a printer too)'),
    ]),
    ('A printer', [
      ('Ctrl Tab / Ctrl Shift Tab', 'Next / previous tab'),
      ('$m 1–5', 'Overview, Control, Files, Tools, History'),
      ('Esc', 'Back'),
    ]),
    ('Files', [
      ('$m F', 'Search'),
      ('$m R / F5', 'Refresh'),
      ('$m A', 'Select all shown'),
      ('Delete${mac ? ' / ⌘ ⌫' : ''}', 'Delete the selected files'),
      ('Esc', 'Clear the selection'),
    ]),
    ('History', [
      ('$m F', 'Search'),
      ('$m R / F5', 'Refresh'),
      ('Esc', 'Clear the search'),
    ]),
    ('Console', [
      ('$m F', 'Find in the output'),
      ('Ctrl L', 'Clear the view'),
    ]),
    ('Camera full screen', [
      ('+ / −', 'Zoom in / out'),
      ('0', 'Back to the whole picture'),
      ('S', 'Save a snapshot'),
    ]),
    ('Camera wall', [
      ('← / →', 'Previous / next printer when cycling'),
      ('Space', 'Hold on this printer'),
    ]),
    // Other screens' own, in the order they first appear.
    for (final screen in {for (final e in extra) e.$1})
      (screen, [for (final (w, k, what) in extra) if (w == screen) (k, what)]),
  ];
}

/// Shows [keyboardShortcuts] in a sheet: one sheet for every shortcut in
/// the app ([extra] adds other screens' own, see [keyboardShortcuts]).
Future<void> showShortcuts(BuildContext context, {required bool mac, List<(String, String, String)> extra = const []}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.85),
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          const Text('Keyboard shortcuts', style: T.title),
          for (final (screen, keys) in keyboardShortcuts(mac: mac, extra: extra)) ...[
            const SizedBox(height: 14),
            Text(screen.toUpperCase(), style: T.label.copyWith(color: C.muted)),
            for (final (k, what) in keys)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 170, child: Text(k, style: mono.copyWith(fontWeight: FontWeight.w700))),
                  Expanded(child: Text(what)),
                ]),
              ),
          ],
        ]),
      ),
    );
