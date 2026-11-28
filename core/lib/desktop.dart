import 'package:flutter/material.dart';
import 'models.dart';
import 'nav.dart' show SelectedBar;
import 'ui.dart';

/// Desktop controls from the Watchy App Figma file (page "Screens - Desktop", 1280×800): header tabs,
/// icon buttons, buttons and feed chips. Mouse, hover and keyboard; focus shows a 2 px ring outside
/// the control with a 2 px gap (Focus collection, Standard mode).

/// Draws the focus ring around [child] when [show] is set: 2 px [WatchyColors.focus], 2 px gap.
class FocusRing extends StatelessWidget {
  final bool show;
  final BorderRadius radius;
  final Widget child;
  const FocusRing({super.key, required this.show, required this.radius, required this.child});
  @override
  Widget build(BuildContext context) => Stack(clipBehavior: Clip.none, children: [
        child,
        if (show)
          Positioned(
            left: -4, top: -4, right: -4, bottom: -4,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: context.c.focus, width: 2),
                  borderRadius: radius + const BorderRadius.all(Radius.circular(4)),
                ),
              ),
            ),
          ),
      ]);
}

/// Hover and keyboard-focus state for a desktop control, with Enter/Space to activate.
class Hoverable extends StatefulWidget {
  final VoidCallback? onTap;
  final bool autofocus;
  final String? tooltip;
  final Widget Function(BuildContext context, bool hover, bool focus) builder;
  const Hoverable({super.key, required this.onTap, required this.builder, this.autofocus = false, this.tooltip});
  @override
  State<Hoverable> createState() => _HoverableState();
}

class _HoverableState extends State<Hoverable> {
  bool _hover = false, _focus = false;
  @override
  Widget build(BuildContext context) {
    final tap = widget.onTap;
    Widget w = FocusableActionDetector(
      enabled: tap != null,
      autofocus: widget.autofocus,
      mouseCursor: tap == null ? MouseCursor.defer : SystemMouseCursors.click,
      onShowHoverHighlight: (v) => setState(() => _hover = v),
      onShowFocusHighlight: (v) => setState(() => _focus = v),
      actions: {if (tap != null) ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => tap())},
      child: GestureDetector(onTap: tap, behavior: HitTestBehavior.opaque, child: widget.builder(context, _hover, _focus)),
    );
    if (widget.tooltip != null) w = Tooltip(message: widget.tooltip!, waitDuration: const Duration(milliseconds: 500), child: w);
    return w;
  }
}

/// Header tab (Figma "Tab" 9:26): label over a 4×24 bar. Selected: surface-hi fill, text label, accent bar.
/// Hover: surface. Rest: dim label.
class DesktopTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const DesktopTab({super.key, required this.label, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    const r = BorderRadius.all(Radius.circular(10));
    return Semantics(
      selected: selected,
      button: true,
      child: Hoverable(
        onTap: onTap,
        builder: (context, hover, focus) => FocusRing(
          show: focus,
          radius: r,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
            decoration: BoxDecoration(color: selected ? c.surfaceHi : hover ? c.surface : Colors.transparent, borderRadius: r),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(label, style: context.type.label.copyWith(color: selected || hover ? c.text : c.dim)),
              const SizedBox(height: 6),
              SelectedBar(selected),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Round 40 px icon button (Figma "Icon button" 9:52): icon dim at rest, text on hover and focus,
/// surface-hi behind it on hover. [color] overrides the rest colour (the player draws it in text).
class DesktopIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final Color? color;
  const DesktopIconButton({super.key, required this.icon, required this.tooltip, required this.onTap, this.color});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    const r = BorderRadius.all(Radius.circular(20));
    return Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      child: Hoverable(
        onTap: onTap,
        tooltip: tooltip,
        builder: (context, hover, focus) => FocusRing(
          show: focus,
          radius: r,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: hover ? c.surfaceHi : Colors.transparent, borderRadius: r),
            child: Icon(icon, size: 20, color: hover || focus ? c.text : color ?? c.dim),
          ),
        ),
      ),
    );
  }
}

/// 46 px button (Figma "Button" 9:79). Primary: accent fill, on-accent label. Secondary: accent-dim, text label.
class DesktopButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  final bool primary;
  final bool autofocus;
  const DesktopButton({super.key, required this.label, required this.onTap, this.icon, this.primary = true, this.autofocus = false});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    const r = BorderRadius.all(Radius.circular(10));
    final fg = primary ? c.onAccent : c.text;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Hoverable(
        onTap: onTap,
        autofocus: autofocus,
        builder: (context, hover, focus) => FocusRing(
          show: focus,
          radius: r,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 22),
            decoration: BoxDecoration(
              // No hover rule for accent controls yet (foundations, open question 3): a light lift only.
              color: primary ? (hover ? Color.alphaBlend(c.text.withValues(alpha: .08), c.accent) : c.accent) : (hover ? Color.alphaBlend(c.text.withValues(alpha: .06), c.accentDim) : c.accentDim),
              borderRadius: r,
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 20, color: fg), const SizedBox(width: 8)],
              Text(label, style: context.type.label.copyWith(color: fg)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// "Home feed" / "Away feed" under the provider, unless the provider name already says so.
String? feedRoleLabel(Channel c) {
  final role = feedRole(c);
  if (role == Role.other || RegExp(r'\b(home|away)\b', caseSensitive: false).hasMatch(c.provider)) return null;
  return role == Role.home ? 'Home feed' : 'Away feed';
}

/// A stream of a game (Figma "Feed chip" 10:37): avatar, provider and feed. Rest: surface + stroke border.
/// Hover: surface-hi. Selected (the stream playing): surface-hi + text + 4×24 accent bar under the label.
class FeedChip extends StatelessWidget {
  final Channel channel;
  final VoidCallback onTap;
  final bool selected;
  const FeedChip(this.channel, {super.key, required this.onTap, this.selected = false});
  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type;
    const r = BorderRadius.all(Radius.circular(10));
    final role = feedRoleLabel(channel);
    return Semantics(
      button: true,
      selected: selected,
      label: [channel.provider, if (role != null) role].join(', '),
      excludeSemantics: true,
      child: Hoverable(
        onTap: onTap,
        builder: (context, hover, focus) => FocusRing(
          show: focus,
          radius: r,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            decoration: BoxDecoration(color: selected || hover ? c.surfaceHi : c.surface, border: Border.all(color: c.stroke), borderRadius: r),
            child: Stack(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 7, 16, 7),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  ProviderAvatar(channel.provider, size: 32),
                  const SizedBox(width: 10),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(channel.provider, style: t.labelS.copyWith(color: c.text, height: 1.25)),
                    if (role != null) Text(role, style: t.caption.copyWith(color: c.dim, height: 1.2)),
                  ]),
                ]),
              ),
              if (selected) const Positioned(left: 49, bottom: 0, child: SelectedBar(true)),
            ]),
          ),
        ),
      ),
    );
  }
}
