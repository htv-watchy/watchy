import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'assets.dart';
import 'models.dart';

class C {
  static const bg = Color(0xFF0B0E13);
  static const surface = Color(0xFF151A22);
  static const surfaceHi = Color(0xFF1E2530);
  static const stroke = Color(0xFF2A3240);
  static const text = Color(0xFFF2F4F8);
  static const dim = Color(0xFF9AA4B2);
  static const faint = Color(0xFF5F6978);
  static const accent = Color(0xFF4C8DFF);
  static const accentDim = Color(0xFF1F3A66);
  static const live = Color(0xFFE5484D);
  static const soon = Color(0xFFF0A93B);
}

/// Barlow Condensed SemiBold: titles and game matchups. PT Sans: everything else (the theme default).
/// Source: `watchy/docs/design/foundations/fonts-and-icons.md`.
const titleFont = 'BarlowCondensed';
const bodyFont = 'PTSans';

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

ThemeData watchyTheme([WatchyType? type]) => ThemeData(
      brightness: Brightness.dark,
      fontFamily: bodyFont,
      scaffoldBackgroundColor: C.bg,
      colorScheme: const ColorScheme.dark(primary: C.accent, surface: C.surface, onSurface: C.text),
      focusColor: C.accent.withValues(alpha: .25),
      textTheme: const TextTheme(bodyMedium: TextStyle(color: C.text)),
      tooltipTheme: const TooltipThemeData(decoration: BoxDecoration(color: C.surfaceHi, borderRadius: BorderRadius.all(Radius.circular(6)))),
      extensions: [type ?? WatchyType.desktop],
    );

String fmtTime(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

class Wordmark extends StatelessWidget {
  final double size;
  const Wordmark({super.key, this.size = 30});
  @override
  Widget build(BuildContext context) => Text('watchy', style: TextStyle(fontFamily: 'Anxler', fontSize: size, color: C.text, height: 1));
}

class LiveBadge extends StatelessWidget {
  final bool live;
  const LiveBadge(this.live, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: live ? C.live : C.soon, borderRadius: BorderRadius.circular(4)),
        child: Text(live ? 'LIVE' : 'SOON', style: context.type.badge.copyWith(color: live ? C.text : C.bg)),
      );
}

Widget assetImage(String path, {BoxFit fit = BoxFit.cover, Widget Function()? fallback}) {
  final fb = fallback ?? () => const SizedBox.shrink();
  if (path.endsWith('.svg')) return SvgPicture.asset(path, fit: fit, placeholderBuilder: (_) => const SizedBox.shrink());
  return Image.asset(path, fit: fit, errorBuilder: (_, __, ___) => fb(), filterQuality: FilterQuality.medium);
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
    Widget initials() => Center(child: Text(_initials, style: context.type.labelXS.copyWith(fontSize: size / 2.8, color: C.text)));
    final logo = providerLogo(provider);
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(shape: BoxShape.circle, color: C.stroke),
      child: logo == null ? initials() : assetImage(logo, fallback: initials),
    );
  }
}

/// Matchup art, or both team logos when there is no picture for the pairing.
class MatchupArt extends StatelessWidget {
  final Game game;
  const MatchupArt(this.game, {super.key});
  @override
  Widget build(BuildContext context) {
    Widget pair() => Container(
          color: C.surfaceHi,
          alignment: Alignment.center,
          child: isTeam(game.away) && isTeam(game.home)
              ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(width: 72, height: 72, child: assetImage(teamLogo(game.away)!, fit: BoxFit.contain)),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 18), child: Text('@', style: context.type.title3.copyWith(color: C.faint))),
                  SizedBox(width: 72, height: 72, child: assetImage(teamLogo(game.home)!, fit: BoxFit.contain)),
                ])
              : const Wordmark(size: 34),
        );
    final img = matchupImage(game.away, game.home);
    return img == null ? pair() : assetImage(img, fallback: pair);
  }
}

/// Hover/focus feedback for clickable cards: lifts and outlines.
class Pressable extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final BorderRadius radius;
  final Color color, hoverColor;
  final Color? hoverBorder;
  final bool autofocus;
  final ValueChanged<bool>? onFocus;
  const Pressable({super.key, required this.child, required this.onTap, this.radius = const BorderRadius.all(Radius.circular(12)), this.color = C.surface, this.hoverColor = C.surfaceHi, this.hoverBorder = C.text, this.autofocus = false, this.onFocus});
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hover = false, _focus = false;
  @override
  Widget build(BuildContext context) {
    final on = _hover || _focus;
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
        child: AnimatedScale(
          scale: on ? 1.03 : 1,
          duration: const Duration(milliseconds: 140),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: on ? widget.hoverColor : widget.color,
              borderRadius: widget.radius,
              border: Border.all(color: on && widget.hoverBorder != null ? widget.hoverBorder! : C.stroke, width: on && widget.hoverBorder != null ? 2 : 1),
              boxShadow: on ? const [BoxShadow(color: Color(0x66000000), blurRadius: 18, offset: Offset(0, 8))] : null,
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
