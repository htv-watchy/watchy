import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'assets.dart';
import 'models.dart';
import 'stream_tags.dart';
export 'stream_tags.dart';
import 'account.dart' show clock24;
import 'bundle.dart';

/// Ice palette, Dark and Light (source: `watchy/tokens/watchy.tokens.json`, `color.dark` / `color.light`).
/// Read it with `context.c.<role>`; the app theme picks Dark or Light (Settings → Appearance).
class WatchyColors extends ThemeExtension<WatchyColors> {
  final Color bg, surface, surfaceHi, stroke, strokeStrong, text, dim, faint, accent, accentDim, onAccent;
  final Color live, onLive, soon, onSoon, error, focus, scrim;

  const WatchyColors({
    required this.bg, required this.surface, required this.surfaceHi, required this.stroke, required this.strokeStrong,
    required this.text, required this.dim, required this.faint, required this.accent, required this.accentDim, required this.onAccent,
    required this.live, required this.onLive, required this.soon, required this.onSoon, required this.error, required this.focus, required this.scrim,
  });

  static const dark = WatchyColors(
    bg: Color(0xFF0A0F16), surface: Color(0xFF121A24), surfaceHi: Color(0xFF1B2533), stroke: Color(0xFF2B3748), strokeStrong: Color(0xFF6B7A8E),
    text: Color(0xFFEEF4FA), dim: Color(0xFFA3B1C2), faint: Color(0xFF8391A3), accent: Color(0xFF5AB4FF), accentDim: Color(0xFF173A5E), onAccent: Color(0xFF04111F),
    live: Color(0xFFFF4D5E), onLive: Color(0xFF0A0F16), soon: Color(0xFFFFB547), onSoon: Color(0xFF0A0F16), error: Color(0xFFFF4D5E), focus: Color(0xFFEEF4FA), scrim: Color(0x990A0F16),
  );

  static const light = WatchyColors(
    bg: Color(0xFFF4F7FA), surface: Color(0xFFFFFFFF), surfaceHi: Color(0xFFE8EDF3), stroke: Color(0xFFD3DBE5), strokeStrong: Color(0xFF7A889B),
    text: Color(0xFF0A0F16), dim: Color(0xFF3F4C5E), faint: Color(0xFF566376), accent: Color(0xFF0B6BC4), accentDim: Color(0xFFD8E9FA), onAccent: Color(0xFFFFFFFF),
    live: Color(0xFFD42A3C), onLive: Color(0xFFFFFFFF), soon: Color(0xFFFFB547), onSoon: Color(0xFF0A0F16), error: Color(0xFFB81F2D), focus: Color(0xFF0A0F16), scrim: Color(0x990A0F16),
  );

  static WatchyColors forBrightness(Brightness b) => b == Brightness.light ? light : dark;

  static WatchyColors of(BuildContext context) => Theme.of(context).extension<WatchyColors>() ?? dark;

  @override
  WatchyColors copyWith() => this;
  @override
  WatchyColors lerp(WatchyColors? o, double t) {
    if (o == null) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return WatchyColors(
      bg: l(bg, o.bg), surface: l(surface, o.surface), surfaceHi: l(surfaceHi, o.surfaceHi), stroke: l(stroke, o.stroke), strokeStrong: l(strokeStrong, o.strokeStrong),
      text: l(text, o.text), dim: l(dim, o.dim), faint: l(faint, o.faint), accent: l(accent, o.accent), accentDim: l(accentDim, o.accentDim), onAccent: l(onAccent, o.onAccent),
      live: l(live, o.live), onLive: l(onLive, o.onLive), soon: l(soon, o.soon), onSoon: l(onSoon, o.onSoon), error: l(error, o.error), focus: l(focus, o.focus), scrim: l(scrim, o.scrim),
    );
  }
}

/// Shorthand for the current palette: `context.c.accent`.
extension WatchyColorsContext on BuildContext {
  WatchyColors get c => WatchyColors.of(this);
}

/// Barlow Condensed SemiBold: titles and game matchups. PT Sans: everything else (the theme default).
/// Source: `watchy/docs/design/foundations/fonts-and-icons.md`.
const titleFont = '${assetPrefix}BarlowCondensed';
const bodyFont = '${assetPrefix}PTSans';

/// Type roles (fonts-and-icons.md §2). Desktop covers desktop and tablet; Phone is for widths under 600.
/// Overline, Badge and Code are all caps: pass upper-case text, the style only sets the spacing.
class WatchyType extends ThemeExtension<WatchyType> {
  final TextStyle display, title1, title2, title3, matchup, matchupS;
  final TextStyle bodyL, body, bodyS, caption;
  final TextStyle labelL, label, labelS, labelXS, overline, badge, code;

  const WatchyType._({
    required this.display, required this.title1, required this.title2, required this.title3, required this.matchup, required this.matchupS,
    required this.bodyL, required this.body, required this.bodyS, required this.caption,
    required this.labelL, required this.label, required this.labelS, required this.labelXS, required this.overline, required this.badge, required this.code,
  });

  static TextStyle _title(double s) => TextStyle(fontFamily: titleFont, fontSize: s, fontWeight: FontWeight.w600);
  static TextStyle _body(double s) => TextStyle(fontFamily: bodyFont, fontSize: s, fontWeight: FontWeight.w400, height: 1.4);
  static TextStyle _label(double s, [double tracking = 0]) => TextStyle(fontFamily: bodyFont, fontSize: s, fontWeight: FontWeight.w700, letterSpacing: s * tracking);

  /// Sizes in role order: titles [display, title1, title2, title3, matchup, matchupS], body [bodyL, body, bodyS, caption],
  /// labels [labelL, label, labelS, labelXS, overline, badge, code].
  factory WatchyType._sizes(List<double> t, List<double> b, List<double> l) => WatchyType._(
        display: _title(t[0]), title1: _title(t[1]), title2: _title(t[2]), title3: _title(t[3]), matchup: _title(t[4]), matchupS: _title(t[5]),
        bodyL: _body(b[0]), body: _body(b[1]), bodyS: _body(b[2]), caption: _body(b[3]),
        labelL: _label(l[0]), label: _label(l[1]), labelS: _label(l[2]), labelXS: _label(l[3]),
        overline: _label(l[4], .10), badge: _label(l[5], .08), code: _label(l[6], .10),
      );

  static final desktop = WatchyType._sizes([44, 32, 28, 22, 20, 16], [16, 14, 13, 12], [16, 15, 14, 12, 12, 11, 28]);
  static final phone = WatchyType._sizes([36, 28, 24, 20, 18, 16], [16, 14, 13, 12], [16, 15, 14, 12, 12, 11, 28]);

  /// Phone sizes below 600 px wide, Desktop sizes otherwise (tablet uses Desktop).
  static WatchyType forWidth(double width) => width < 600 ? phone : desktop;

  static WatchyType of(BuildContext context) => Theme.of(context).extension<WatchyType>() ?? desktop;

  @override
  WatchyType copyWith() => this;
  @override
  WatchyType lerp(WatchyType? other, double t) => other == null || t < .5 ? this : other;
}

/// Shorthand for the current type roles: `context.type.title1`.
extension WatchyTypeContext on BuildContext {
  WatchyType get type => WatchyType.of(this);
}

ThemeData watchyTheme([Brightness brightness = Brightness.dark, WatchyType? type]) {
  final p = WatchyColors.forBrightness(brightness);
  final scheme = brightness == Brightness.light
      ? ColorScheme.light(primary: p.accent, onPrimary: p.onAccent, surface: p.surface, onSurface: p.text, error: p.error)
      : ColorScheme.dark(primary: p.accent, onPrimary: p.onAccent, surface: p.surface, onSurface: p.text, error: p.error);
  return ThemeData(
    brightness: brightness,
    fontFamily: bodyFont,
    scaffoldBackgroundColor: p.bg,
    colorScheme: scheme,
    focusColor: p.accent.withValues(alpha: .25),
    textTheme: TextTheme(bodyMedium: TextStyle(color: p.text)),
    iconTheme: IconThemeData(color: p.text),
    tooltipTheme: TooltipThemeData(decoration: BoxDecoration(color: p.surfaceHi, borderRadius: const BorderRadius.all(Radius.circular(6))), textStyle: TextStyle(color: p.text)),
    dialogTheme: DialogThemeData(backgroundColor: p.surface),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: p.accent),
    extensions: [p, type ?? WatchyType.desktop],
  );
}

/// Pins the Dark palette for its subtree. The player and anything drawn over video or artwork
/// (matchup tiles, brand strips) stay Dark in every app theme (tokens.md: "video UI is always Dark").
class AlwaysDark extends StatelessWidget {
  final Widget child;
  const AlwaysDark({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Theme(
        data: watchyTheme(Brightness.dark, WatchyType.of(context)),
        child: DefaultTextStyle.merge(style: TextStyle(color: WatchyColors.dark.text), child: IconTheme.merge(data: IconThemeData(color: WatchyColors.dark.text), child: child)),
      );
}

/// A clock time in the account's time format (`clock24`): "7:05 PM" or "19:05".
String fmtTime(DateTime t) {
  if (clock24) return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

class Wordmark extends StatelessWidget {
  final double size;
  const Wordmark({super.key, this.size = 30});
  @override
  Widget build(BuildContext context) => Text('watchy', style: TextStyle(fontFamily: '${assetPrefix}Anxler', fontSize: size, color: context.c.text, height: 1));
}

class LiveBadge extends StatelessWidget {
  final bool live;
  const LiveBadge(this.live, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: live ? context.c.live : context.c.soon, borderRadius: BorderRadius.circular(4)),
        child: Text(live ? 'LIVE' : 'SOON', style: context.type.badge.copyWith(color: live ? context.c.onLive : context.c.onSoon)),
      );
}

Widget assetImage(String path, {BoxFit fit = BoxFit.cover, Alignment alignment = Alignment.center, Widget Function()? fallback}) {
  final fb = fallback ?? () => const SizedBox.shrink();
  if (path.endsWith('.svg')) return SvgPicture.asset(path, fit: fit, alignment: alignment, placeholderBuilder: (_) => const SizedBox.shrink());
  return Image.asset(path, fit: fit, alignment: alignment, errorBuilder: (_, __, ___) => fb(), filterQuality: FilterQuality.medium);
}

/// Stream tags (HOME / AWAY / language code, "HOME FR"), drawn top right of a stream option in the
/// condensed title face. Nothing for an English national feed.
class StreamTags extends StatelessWidget {
  final Channel channel;
  final double size;
  const StreamTags(this.channel, {super.key, this.size = 12});
  @override
  Widget build(BuildContext context) {
    final tags = channel.tags;
    if (tags.isEmpty) return const SizedBox.shrink();
    final c = context.c;
    return ExcludeSemantics(
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        for (final (i, t) in tags.indexed) ...[
          if (i > 0) SizedBox(width: size / 3),
          Container(
            padding: EdgeInsets.fromLTRB(size * .42, size * .25, size * .42, size * .17),
            decoration: BoxDecoration(border: Border.all(color: c.strokeStrong), borderRadius: BorderRadius.circular(size / 3)),
            child: Text(t, style: TextStyle(fontFamily: titleFont, fontWeight: FontWeight.w600, fontSize: size, height: 1, letterSpacing: size * .06, color: c.dim)),
          ),
        ],
      ]),
    );
  }
}

/// A stream's name with its tags at the top right: packed after the name, or pushed to the far edge with [spread].
Widget nameWithTags(Widget name, Channel c, {bool spread = false, double size = 12}) => Row(
      mainAxisSize: spread ? MainAxisSize.max : MainAxisSize.min,
      children: [spread ? Expanded(child: name) : Flexible(child: name), SizedBox(width: size * .67), StreamTags(c, size: size)],
    );

/// Spoken form of a stream's tags for semantics labels: "home, FR".
String? tagsLabel(Channel c) {
  final t = c.tags.map((t) => t == 'HOME' || t == 'AWAY' ? t.toLowerCase() : t).join(', ');
  return t.isEmpty ? null : t;
}

class ProviderAvatar extends StatelessWidget {
  final String provider;
  final double size;
  const ProviderAvatar(this.provider, {super.key, this.size = 36});

  String get _initials {
    final w = provider.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).take(2);
    final s = w.map((e) => e[0].toUpperCase()).join();
    return s.isEmpty ? '?' : s;
  }

  @override
  Widget build(BuildContext context) {
    Widget initials() => Center(child: Text(_initials, style: context.type.labelXS.copyWith(fontSize: size / 2.8, color: context.c.text)));
    final logo = providerLogo(provider);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(shape: BoxShape.circle, color: context.c.stroke),
      child: logo == null ? initials() : assetImage(logo, fallback: initials),
    );
  }
}

/// Matchup art, or both team logos when there is no picture for the pairing.
class MatchupArt extends StatelessWidget {
  final Game game;
  /// Where the art sits when it is cropped (the desktop hero keeps the right edge, like the website).
  final Alignment alignment;
  const MatchupArt(this.game, {super.key, this.alignment = Alignment.center});
  @override
  Widget build(BuildContext context) {
    Widget pair(BuildContext context) => Container(
          color: context.c.surfaceHi,
          alignment: Alignment.center,
          child: isTeam(game.away) && isTeam(game.home)
              ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(width: 72, height: 72, child: assetImage(teamLogo(game.away)!, fit: BoxFit.contain)),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: Text('@', style: context.type.title3.copyWith(color: context.c.faint))),
                  SizedBox(width: 72, height: 72, child: assetImage(teamLogo(game.home)!, fit: BoxFit.contain)),
                ])
              : const Wordmark(size: 34),
        );
    final img = matchupImage(game.away, game.home);
    return AlwaysDark(child: Builder(builder: (context) => img == null ? pair(context) : assetImage(img, alignment: alignment, fallback: () => pair(context))));
  }
}

/// Hover/focus feedback for clickable desktop cards and guide cells (Figma "Game card" 10:81, "Guide cell" 10:51):
/// fill changes on hover, and a 2 px focus ring sits outside with a 2 px gap. No zoom and no shadow on desktop.
class Pressable extends StatefulWidget {
  /// Use [child], or [builder] when the content needs the hover/focus state.
  final Widget? child;
  final Widget Function(BuildContext context, bool on)? builder;
  final VoidCallback onTap;
  final BorderRadius radius;
  /// Default to the palette's surface and surfaceHi.
  final Color? color, hoverColor;
  /// Text and icon colour while hovered or focused.
  final Color? hoverForeground;
  /// Also draw the ring while the mouse is over it (cards with no fill change of their own).
  final bool ringOnHover;
  /// 1 px stroke border at rest.
  final bool border;
  final bool autofocus;
  final ValueChanged<bool>? onFocus;
  const Pressable({super.key, this.child, this.builder, required this.onTap, this.radius = const BorderRadius.all(Radius.circular(12)), this.color, this.hoverColor, this.hoverForeground, this.ringOnHover = false, this.border = false, this.autofocus = false, this.onFocus}) : assert(child != null || builder != null);
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hover = false, _focus = false;
  @override
  Widget build(BuildContext context) {
    final on = _hover || _focus;
    final c = context.c, w = widget;
    final ring = _focus || (_hover && w.ringOnHover);
    var child = w.builder?.call(context, on) ?? w.child!;
    if (on && w.hoverForeground != null) {
      child = DefaultTextStyle.merge(style: TextStyle(color: w.hoverForeground), child: IconTheme.merge(data: IconThemeData(color: w.hoverForeground), child: child));
    }
    return FocusableActionDetector(
      autofocus: widget.autofocus,
      mouseCursor: SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) {
        setState(() => _focus = v);
        widget.onFocus?.call(v);
      },
      onFocusChange: (v) {
        if (v) Scrollable.ensureVisible(context, alignment: .5, duration: const Duration(milliseconds: 200));
      },
      actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap())},
      child: GestureDetector(
        onTap: widget.onTap,
        child: Stack(fit: StackFit.passthrough, clipBehavior: Clip.none, children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: on ? w.hoverColor ?? c.surfaceHi : w.color ?? c.surface,
              borderRadius: w.radius,
              border: w.border ? Border.all(color: c.stroke) : null,
            ),
            child: child,
          ),
          if (ring)
            Positioned(
              left: -4, top: -4, right: -4, bottom: -4,
              child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: c.focus, width: 2), borderRadius: w.radius + const BorderRadius.all(Radius.circular(4))))),
            ),
        ]),
      ),
    );
  }
}
