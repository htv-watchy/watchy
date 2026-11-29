import 'account.dart';
import 'dart:async';
import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'assets.dart';
import 'desktop.dart';
import 'game_sheet.dart';
import 'home.dart';
import 'icons.dart';
import 'models.dart';
import 'profile_ui.dart';
import 'ui.dart';

/// Desktop Home, laid out like the website's Home (watchy-web `Home.tsx`, Ice 2:151): a full-width hero
/// with the featured game's art, then rows of full-art game cards: the favourite team's row first, then
/// Live now and Starting soon. Hovering or focusing a card previews that game in the hero; leaving the
/// cards (and the hero) for [peekResetMs] puts the featured game back. Clicking a card features it.
/// The header floats over the hero (see `main.dart`), so the hero leaves [navHeight] clear at the top.
class DesktopHome extends StatefulWidget {
  final List<Game> games;
  final ValueChanged<Channel> onPlay;
  final String? team;
  final double navHeight;
  final ScrollController? controller;
  const DesktopHome({super.key, required this.games, required this.onPlay, this.team, this.navHeight = desktopNavHeight, this.controller});

  @override
  State<DesktopHome> createState() => _DesktopHomeState();
}

/// The website's `--nav-h`.
const desktopNavHeight = 64.0;

/// The website's `--gutter` on desktop.
const _gutter = 40.0;

/// How long the hero waits after the pointer or focus leaves before it resets (website: PEEK_RESET_MS).
const peekResetMs = 350;

/// "1h 05m", "42m", "<1m" (website `duration`).
String shortDuration(Duration d) {
  final m = (d.inSeconds / 60).round().clamp(0, 1 << 30);
  if (m < 1) return '<1m';
  final h = m ~/ 60;
  return h > 0 ? '${h}h ${(m % 60).toString().padLeft(2, '0')}m' : '${m}m';
}

String streamCount(int n) => '$n ${n == 1 ? 'stream' : 'streams'}';

class _DesktopHomeState extends State<DesktopHome> {
  String? _picked, _peek;
  Timer? _reset;
  late final ScrollController _scroll = widget.controller ?? ScrollController();

  @override
  void dispose() {
    _reset?.cancel();
    if (widget.controller == null) _scroll.dispose();
    super.dispose();
  }

  Game? _find(String? title) {
    if (title == null) return null;
    for (final g in widget.games) {
      if (g.title == title) return g;
    }
    return null;
  }

  void _hold() => _reset?.cancel();
  void _peekAt(Game g) {
    _hold();
    if (_peek != g.title) setState(() => _peek = g.title);
  }

  void _release() {
    _hold();
    _reset = Timer(const Duration(milliseconds: peekResetMs), () {
      if (mounted) setState(() => _peek = null);
    });
  }

  void _pick(Game g) {
    _hold();
    setState(() {
      _picked = g.title;
      _peek = null;
    });
    if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final games = widget.games, team = widget.team;
    final mine = teamGames(games, team);
    final live = [
          for (final g in games)
            if (g.live) g
        ],
        next = [
          for (final g in games)
            if (!g.live) g
        ];
    final featured = _find(_picked) ?? featuredGames(games, team).first;
    final hero = _find(_peek) ?? featured;
    final rows = [
      if (mine.isNotEmpty) (teamName(team) ?? team!, mine),
      if (live.isNotEmpty) ('Live now', live),
      if (next.isNotEmpty) ('Starting soon', next),
    ];
    // A plain focus node first, so the window has focus for the shortcuts without a ring on a card.
    return Focus(
      autofocus: true,
      child: FocusTraversalGroup(
        child: ListView(
          controller: _scroll,
          padding: const EdgeInsets.only(bottom: 48),
          children: [
            MouseRegion(
              onEnter: (_) => _hold(),
              onExit: (_) {
                if (_peek != null) _release();
              },
              child: Focus(
                skipTraversal: true,
                canRequestFocus: false,
                onFocusChange: (v) {
                  if (v) {
                    _hold();
                  } else if (_peek != null) {
                    _release();
                  }
                },
                child: DesktopHero(hero, navHeight: widget.navHeight, onPlay: widget.onPlay),
              ),
            ),
            for (final (name, list) in rows) ...[
              const SizedBox(height: 32),
              _Row(
                name,
                list,
                featured: featured.title,
                onPeek: _peekAt,
                onLeave: _release,
                onPick: _pick,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The hero (website `.hero`): art cropped to the right edge with a blurred copy and a scrim toward the left,
/// a fade into the page at the bottom; the badge and matchup clear of the header's fade, then the game name,
/// times, progress, the AI description, and Watch with a chip per stream.
class DesktopHero extends StatelessWidget {
  final Game g;
  final double navHeight;
  final ValueChanged<Channel> onPlay;
  const DesktopHero(this.g, {super.key, required this.navHeight, required this.onPlay});

  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type, now = DateTime.now();
    final width = MediaQuery.sizeOf(context).width;
    final heroH = (width * .45).clamp(420.0, 580.0);
    final timed = g.start != null && g.end != null && g.end!.isAfter(g.start!);
    final pct = timed ? (now.difference(g.start!).inSeconds / g.end!.difference(g.start!).inSeconds).clamp(0.0, 1.0) : 0.0;
    final p = g.preview;
    Color fade(double a) => c.bg.withValues(alpha: a);
    // Website scrim stops are in px from the left edge: 0, 520, 860, 1120.
    double at(double px) => (px / width).clamp(0.0, 1.0);

    final top = Row(children: [HeroTag(g)]);

    final main = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Semantics(header: true, child: Text(gameName(g), maxLines: 2, overflow: TextOverflow.ellipsis, style: t.display.copyWith(color: c.text, height: 1.15, letterSpacing: -.44))),
      const SizedBox(height: 8),
      Text(
        [if (timed) '${fmtTime(g.start!)} – ${fmtTime(g.end!)}', streamCount(g.feeds.length)].join('   ·   '),
        style: t.bodyS.copyWith(color: c.dim, fontFeatures: const [FontFeature.tabularFigures()]),
      ),
      if (timed) ...[
        const SizedBox(height: 12),
        Row(children: [
          Container(
            width: 360,
            height: 4,
            decoration: BoxDecoration(color: c.stroke, borderRadius: BorderRadius.circular(2)),
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(widthFactor: pct, child: Container(decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(2)))),
          ),
          const SizedBox(width: 12),
          Text(now.isBefore(g.start!) ? 'Starts in ${shortDuration(g.start!.difference(now))}' : '${shortDuration(g.end!.difference(now))} left',
              style: t.caption.copyWith(color: c.dim, fontFeatures: const [FontFeature.tabularFigures()])),
        ]),
      ],
      if (p != null)
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final (i, l) in previewLines(p, now).indexed)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 0 : 4),
                  child: Text(l,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.body.copyWith(color: i == 0 ? c.text : c.dim, shadows: [Shadow(color: fade(.85), blurRadius: 8, offset: const Offset(0, 1))])),
                ),
            ]),
          ),
        ),
      const SizedBox(height: 20),
      // Keyed by game so a new game (or a hover preview) starts collapsed.
      HeroStreams(g, key: ValueKey(g.title), onPlay: onPlay),
    ]);

    return Semantics(
      container: true,
      label: 'Featured game',
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: heroH),
        child: Stack(children: [
          Positioned.fill(
            child: ExcludeSemantics(
              child: ClipRect(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  layoutBuilder: (cur, prev) => Stack(fit: StackFit.expand, children: [...prev, if (cur != null) cur]),
                  child: _HeroArt(g, key: ValueKey(g.title)),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    stops: [0, at(520), at(860), at(1120)],
                    colors: [fade(.85), fade(.85 * .72), fade(.85 * .30), fade(0)],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 200,
            child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [fade(0), c.bg])))),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(_gutter, navHeight + 16, _gutter, p == null ? 120 : 24),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: 760, minHeight: heroH - navHeight - 16 - (p == null ? 120 : 24)),
              child: IntrinsicHeight(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  // Clear of the header's 130 px fade (website: 140 - nav - 16).
                  SizedBox(height: (140 - navHeight - 16).clamp(0, 200).toDouble()),
                  top,
                  const Expanded(child: SizedBox(height: 48)),
                  main,
                ]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

class _HeroArt extends StatelessWidget {
  final Game g;
  const _HeroArt(this.g, {super.key});
  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        MatchupArt(g, alignment: Alignment.centerRight),
        // Blurred copy, masked so it shows only toward the left, under the scrim.
        ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (r) => const LinearGradient(stops: [0, .45, .75], colors: [Colors.black, Colors.black, Colors.transparent]).createShader(r),
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 24, sigmaY: 24, tileMode: TileMode.clamp),
            child: Transform.scale(scale: 1.06, child: MatchupArt(g, alignment: Alignment.centerRight)),
          ),
        ),
      ]);
}

/// Badge over the art (website `.tag`): Live (with a dot on cards), the start time, or Soon.
class HeroTag extends StatelessWidget {
  final Game g;
  final bool pip;
  const HeroTag(this.g, {super.key, this.pip = false});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final bg = g.live ? c.live : c.soon, fg = g.live ? c.onLive : c.onSoon;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (pip && g.live) ...[Container(width: 8, height: 8, decoration: BoxDecoration(color: fg, shape: BoxShape.circle)), const SizedBox(width: 6)],
        Text(
            g.live
                ? 'LIVE'
                : g.start != null
                    ? fmtTime(g.start!).toUpperCase()
                    : 'SOON',
            style: context.type.badge.copyWith(color: fg, height: 1.2)),
      ]),
    );
  }
}

/// Streams shown before "+N more" when a game has more than [heroStreamLimit]: one HOME and one AWAY
/// stream by their side tags, in that order. A side with no tagged stream takes the next stream in feed order.
const heroStreamLimit = 3;

List<Channel> heroPicks(List<Channel> feeds) {
  if (feeds.length <= heroStreamLimit) return feeds;
  Channel? side(String s) {
    for (final f in feeds) {
      if (streamSide(f) == s) return f;
    }
    return null;
  }

  final slots = [side('home'), side('away')];
  final rest = feeds.where((f) => !slots.contains(f)).iterator;
  for (var i = 0; i < slots.length; i++) {
    if (slots[i] == null && rest.moveNext()) slots[i] = rest.current;
  }
  return [for (final s in slots) s!];
}

/// The hero's Watch button and stream chips. Past [heroStreamLimit] streams it shows the [heroPicks] and a
/// "+N more" chip that opens the rest inline (and "Show less" to close them again).
class HeroStreams extends StatefulWidget {
  final Game g;
  final ValueChanged<Channel> onPlay;
  const HeroStreams(this.g, {super.key, required this.onPlay});
  @override
  State<HeroStreams> createState() => _HeroStreamsState();
}

class _HeroStreamsState extends State<HeroStreams> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final g = widget.g, feeds = g.feeds;
    final picks = heroPicks(feeds);
    final more = [
      for (final f in feeds)
        if (!picks.contains(f)) f
    ];
    return Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
      WatchPill(label: g.live ? 'Watch live' : 'Watch', onTap: () => widget.onPlay(feeds.first)),
      for (final f in picks) StreamPill(f, onTap: () => widget.onPlay(f)),
      if (_open)
        for (final f in more) StreamPill(f, onTap: () => widget.onPlay(f)),
      if (more.isNotEmpty) MoreStreamsPill(count: more.length, open: _open, onTap: () => setState(() => _open = !_open)),
    ]);
  }
}

/// "+N more" / "Show less": same pill as [StreamPill], with a caret instead of a logo.
class MoreStreamsPill extends StatelessWidget {
  final int count;
  final bool open;
  final VoidCallback onTap;
  const MoreStreamsPill({super.key, required this.count, required this.open, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type;
    const r = BorderRadius.all(Radius.circular(999));
    return Semantics(
      button: true,
      expanded: open,
      label: open ? 'Show fewer streams' : 'Show $count more streams',
      excludeSemantics: true,
      child: Hoverable(
        onTap: onTap,
        builder: (context, hover, focus) => FocusRing(
          show: focus,
          radius: r,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            constraints: const BoxConstraints(minHeight: 59),
            padding: const EdgeInsets.fromLTRB(20, 9, 20, 9),
            decoration: BoxDecoration(color: hover ? c.surfaceHi : c.surface, border: Border.all(color: c.stroke), borderRadius: r),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(open ? 'Show less' : '+$count more', style: t.label.copyWith(color: c.text, height: 1.2)),
              const SizedBox(width: 8),
              Icon(open ? Ph.expand : Ph.dropdown, size: 16, color: c.dim),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Website Watch button: accent pill, play icon, "Watch live".
class WatchPill extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const WatchPill({super.key, required this.label, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    const r = BorderRadius.all(Radius.circular(999));
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Hoverable(
        onTap: onTap,
        builder: (context, hover, focus) => FocusRing(
          show: focus,
          radius: r,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.fromLTRB(22, 13, 26, 13),
            decoration: BoxDecoration(color: hover ? Color.alphaBlend(c.text.withValues(alpha: .08), c.accent) : c.accent, borderRadius: r),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Ph.play, size: 16, color: c.onAccent),
              const SizedBox(width: 8),
              Text(label, style: context.type.label.copyWith(color: c.onAccent, height: 1.2)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Website stream chip: a pill with the provider's round logo, its name, and its tags (HOME / AWAY / language) top right.
class StreamPill extends StatelessWidget {
  final Channel channel;
  final VoidCallback onTap;
  const StreamPill(this.channel, {super.key, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type;
    const r = BorderRadius.all(Radius.circular(999));
    final role = tagsLabel(channel);
    return Semantics(
      button: true,
      label: ['Watch on ${channel.broadcaster}', if (role != null) role].join(', '),
      excludeSemantics: true,
      child: Hoverable(
        onTap: onTap,
        builder: (context, hover, focus) => FocusRing(
          show: focus,
          radius: r,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            constraints: const BoxConstraints(minHeight: 59),
            padding: const EdgeInsets.fromLTRB(10, 9, 18, 9),
            decoration: BoxDecoration(color: hover ? c.surfaceHi : c.surface, border: Border.all(color: c.stroke), borderRadius: r),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              ProviderAvatar(channel.broadcaster, size: 32),
              const SizedBox(width: 10),
              nameWithTags(Text(channel.broadcaster, style: t.label.copyWith(color: c.text, height: 1.2)), channel),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A titled row of game cards that scrolls sideways (website `.row-title` + `.row-track`).
class _Row extends StatelessWidget {
  final String title;
  final List<Game> games;
  final String featured;
  final ValueChanged<Game> onPeek, onPick;
  final VoidCallback onLeave;
  const _Row(this.title, this.games, {required this.featured, required this.onPeek, required this.onLeave, required this.onPick});

  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type;
    return Semantics(
      container: true,
      label: title,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: _gutter),
          child: Row(children: [
            Flexible(child: Semantics(header: true, child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.title3.copyWith(color: c.text, height: 1.15)))),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(999)),
              child: Text('${games.length}', style: t.labelXS.copyWith(color: c.dim, height: 1.2)),
            ),
          ]),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 180 + 8 + 32,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: const EdgeInsets.fromLTRB(_gutter, 8, _gutter, 32),
            itemCount: games.length,
            separatorBuilder: (_, __) => const SizedBox(width: 24),
            itemBuilder: (_, i) => GameCard(
              games[i],
              onTap: () => onPick(games[i]),
              onPeek: (on) => on ? onPeek(games[i]) : onLeave(),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Website game card (Web/Game Card 15:42): 320×180 art pinned Dark, a light scrim at the bottom with the
/// matchup and stream count, the badge top-left. Hover lifts the shadow and rings it; focus draws the ring
/// outside with a gap. [onPeek] fires on hover and focus (true) and when both leave (false).
class GameCard extends StatefulWidget {
  final Game g;
  final VoidCallback onTap;
  final ValueChanged<bool> onPeek;
  const GameCard(this.g, {super.key, required this.onTap, required this.onPeek});
  @override
  State<GameCard> createState() => _GameCardState();
}

class _GameCardState extends State<GameCard> {
  bool _hover = false, _focus = false, _ring = false;

  void _set({bool? hover, bool? focus}) {
    final was = _hover || _focus;
    setState(() {
      _hover = hover ?? _hover;
      _focus = focus ?? _focus;
    });
    final on = _hover || _focus;
    if (on != was) widget.onPeek(on);
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.g;
    const r = BorderRadius.all(Radius.circular(12));
    final shadow = WatchyColors.of(context) == WatchyColors.light ? const Color(0x1F0A0F16) : const Color(0x66000000);
    return Semantics(
      button: true,
      label: '${gameName(g)}, ${g.live ? 'live' : g.start != null ? 'starts ${fmtTime(g.start!)}' : 'starting soon'}, ${streamCount(g.feeds.length)}',
      excludeSemantics: true,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => _ring = v),
        onFocusChange: (v) {
          _set(focus: v);
          if (v) Scrollable.ensureVisible(context, alignment: .5, duration: const Duration(milliseconds: 200));
        },
        shortcuts: const {SingleActivator(LogicalKeyboardKey.enter): ActivateIntent()},
        actions: {ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => widget.onTap())},
        // A MouseRegion, not the detector's hover highlight: that one only fires in keyboard highlight mode.
        child: MouseRegion(
          onEnter: (_) => _set(hover: true),
          onExit: (_) => _set(hover: false),
          child: GestureDetector(
            onTap: widget.onTap,
            child: FocusRing(
              show: _ring,
              radius: r,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 320,
                height: 180,
                decoration: BoxDecoration(
                  borderRadius: r,
                  boxShadow: [_hover || _focus ? BoxShadow(color: shadow, blurRadius: 34, offset: const Offset(0, 16)) : BoxShadow(color: shadow, blurRadius: 22, offset: const Offset(0, 8))],
                ),
                child: ClipRRect(
                  borderRadius: r,
                  child: AlwaysDark(
                    child: Builder(builder: (context) {
                      final c = context.c, t = context.type;
                      const textShadow = [Shadow(color: Color(0x990A0F16), blurRadius: 6, offset: Offset(0, 1))];
                      return Stack(fit: StackFit.expand, children: [
                        MatchupArt(g),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [.4, .62, 1], colors: [Color(0x000A0F16), Color(0x590A0F16), Color(0xB30A0F16)]),
                          ),
                        ),
                        Positioned(left: 12, top: 12, child: HeroTag(g, pip: true)),
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 14,
                          child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                            Expanded(child: Text(gameName(g), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.matchup.copyWith(color: c.text, height: 1.15, shadows: textShadow))),
                            const SizedBox(width: 12),
                            Text(streamCount(g.feeds.length), style: t.caption.copyWith(color: c.text, shadows: textShadow)),
                          ]),
                        ),
                        if (_hover) IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(borderRadius: r, border: Border.all(color: c.strokeStrong, width: 2)))),
                      ]);
                    }),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Website header tab (`.nav-tab`): bold label, dim at rest, text when hovered or selected, with the
/// 24×4 accent bar under the selected one. Keyboard focus on the selected tab fills it with accent.
class TopNavTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const TopNavTab({super.key, required this.label, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    const r = BorderRadius.all(Radius.circular(8));
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Hoverable(
        onTap: onTap,
        builder: (context, hover, focus) {
          final filled = focus && selected;
          return FocusRing(
            show: focus && !selected,
            radius: r,
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 15),
              decoration: BoxDecoration(color: filled ? c.accent : Colors.transparent, borderRadius: r),
              child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                Text(label,
                    style: context.type.label.copyWith(
                        color: filled
                            ? c.onAccent
                            : selected || hover
                                ? c.text
                                : c.dim,
                        height: 1.2)),
                if (selected)
                  Positioned(
                    bottom: -11,
                    child: Container(width: 24, height: 4, decoration: BoxDecoration(color: filled ? c.onAccent : c.accent, borderRadius: BorderRadius.circular(2))),
                  ),
              ]),
            ),
          );
        },
      ),
    );
  }
}

/// Website avatar button (`UserMenu`): the account's avatar (or the username's initial without [account]);
/// opens a menu with the display name, Settings and Sign out.
class AccountButton extends StatelessWidget {
  final String username;
  final VoidCallback onSettings, onSignOut;
  final AccountSync? account;
  const AccountButton({super.key, required this.username, required this.onSettings, required this.onSignOut, this.account});
  @override
  Widget build(BuildContext context) {
    final a = account;
    return a == null ? _build(context, username) : ListenableBuilder(listenable: a, builder: (context, _) => _build(context, shownName(a.profile, username)));
  }

  Widget _build(BuildContext context, String name) {
    final c = context.c, t = context.type;
    final initial = avatarLetter(name);
    Widget item(IconData icon, String label, VoidCallback onTap) => MenuItemButton(
          onPressed: onTap,
          leadingIcon: Icon(icon, size: 20, color: c.dim),
          style: MenuItemButton.styleFrom(minimumSize: const Size(220, 44), padding: const EdgeInsets.symmetric(horizontal: 16), textStyle: t.label, foregroundColor: c.text),
          child: Text(label),
        );
    return MenuAnchor(
      alignmentOffset: const Offset(-180, 8),
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(c.surface),
        side: WidgetStatePropertyAll(BorderSide(color: c.stroke)),
        shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(12)))),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 8)),
      ),
      menuChildren: [
        if (name.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, style: t.labelL.copyWith(color: c.text)),
              Text(name != username && username.isNotEmpty ? 'Signed in as $username' : 'Signed in to your Watchy account', style: t.bodyS.copyWith(color: c.dim)),
            ]),
          ),
        item(Ph.settings, 'Settings', onSettings),
        item(Ph.signOut, 'Sign out', onSignOut),
      ],
      builder: (context, menu, _) => Semantics(
        button: true,
        label: 'Account${name.isEmpty ? '' : ', $name'}',
        excludeSemantics: true,
        child: Hoverable(
          onTap: () => menu.isOpen ? menu.close() : menu.open(),
          tooltip: name.isEmpty ? 'Account' : name,
          builder: (context, hover, focus) => FocusRing(
            show: focus,
            radius: const BorderRadius.all(Radius.circular(22)),
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: hover ? c.surfaceHi : Colors.transparent),
              child: account != null
                  ? AccountAvatar(account: account!, username: username)
                  : Container(
                      width: 32,
                      height: 32,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: c.accent),
                      child: Text(initial, style: t.labelXS.copyWith(color: c.onAccent, fontSize: 13)),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Desktop header (website `.topnav`): wordmark, Home and Guide tabs, then the error line, the update button,
/// Refresh and the account button. Over the Home hero it is transparent with a 130 px fade behind it;
/// [solid] gives it the page colour and a bottom rule (scrolled, Guide).
class DesktopHeader extends StatelessWidget {
  final bool home, solid;
  /// The Stats tab is selected (Home and Guide aren't).
  final bool stats;
  final VoidCallback? onStats;
  final String? error, updateLabel, username;
  final VoidCallback onHome, onGuide, onRefresh, onSettings, onSignOut, onUpdate;
  final AccountSync? account;
  const DesktopHeader({
    super.key,
    required this.home,
    required this.solid,
    required this.onHome,
    required this.onGuide,
    required this.onRefresh,
    required this.onSettings,
    required this.onSignOut,
    required this.onUpdate,
    this.stats = false,
    this.onStats,
    this.error,
    this.updateLabel,
    this.username,
    this.account,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SizedBox(
      height: desktopNavHeight,
      child: Stack(clipBehavior: Clip.none, children: [
        if (!solid)
          Positioned(
            left: 0, right: 0, top: 0, height: 130,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0, .55, 1],
                    colors: [c.bg.withValues(alpha: .92), c.bg.withValues(alpha: .85), c.bg.withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          decoration: BoxDecoration(color: solid ? c.bg : Colors.transparent, border: Border(bottom: BorderSide(color: solid ? c.stroke : Colors.transparent))),
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Row(children: [
            Semantics(
              button: true,
              label: 'Watchy home',
              excludeSemantics: true,
              child: GestureDetector(onTap: onHome, child: const MouseRegion(cursor: SystemMouseCursors.click, child: Wordmark(size: 30))),
            ),
            const SizedBox(width: 28),
            TopNavTab(label: 'Home', selected: home && !stats, onTap: onHome),
            TopNavTab(label: 'Guide', selected: !home && !stats, onTap: onGuide),
            if (onStats != null) TopNavTab(label: 'Stats', selected: stats, onTap: onStats!),
            const SizedBox(width: 16),
            Expanded(
              child: error == null
                  ? const SizedBox.shrink()
                  : Text(error!, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.right, style: context.type.bodyS.copyWith(color: c.error)),
            ),
            const SizedBox(width: 16),
            if (updateLabel != null) ...[DesktopButton(label: updateLabel!, icon: Ph.update, onTap: onUpdate), const SizedBox(width: 16)],
            DesktopIconButton(icon: Ph.retry, tooltip: 'Refresh', onTap: onRefresh),
            const SizedBox(width: 12),
            AccountButton(username: username ?? '', account: account, onSettings: onSettings, onSignOut: onSignOut),
          ]),
        ),
      ]),
    );
  }
}
