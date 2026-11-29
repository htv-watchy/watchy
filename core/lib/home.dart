import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'assets.dart';
import 'desktop.dart';
import 'game_sheet.dart';
import 'models.dart';
import 'icons.dart';
import 'nav.dart';
import 'settings.dart';
import 'streams.dart';
import 'ui.dart';

class HomeView extends StatelessWidget {
  final List<Game> games;
  final String? error;
  final ValueChanged<Channel> onPlay;
  /// Saved settings (favourite team, stream format) for the phone and tablet Home; optional on desktop.
  final SharedPreferences? prefs;
  /// "Watch on…" for a broadcast (phone and tablet game sheet); null hides the button.
  final ValueChanged<Channel>? onCast;
  const HomeView({super.key, required this.games, required this.onPlay, this.error, this.prefs, this.onCast});

  @override
  Widget build(BuildContext context) {
    if (games.isNotEmpty && FormFactor.of(context).touch) return TouchHome(games: games, onPlay: onPlay, prefs: prefs, onCast: onCast);
    if (games.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(error != null ? "Can't reach the stream server" : 'No live games right now', style: context.type.title3),
          const SizedBox(height: 10),
          Text(error ?? 'Games appear here when they start. This window refreshes automatically.', style: context.type.body.copyWith(color: context.c.dim)),
        ]),
      );
    }
    // Desktop list: the favourite team's games first (Settings → Home), then the usual order.
    final team = prefs == null ? null : FavouriteTeam.read(prefs!);
    final list = [...teamGames(games, team), for (final g in games) if (!isTeamGame(g, team)) g];
    return FocusTraversalGroup(
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(36, 14, 36, 40),
        itemCount: list.length,
        separatorBuilder: (_, __) => const SizedBox(height: 28),
        itemBuilder: (_, i) => _GameRow(list[i], onPlay, autofocus: i == 0),
      ),
    );
  }
}

bool isTeamGame(Game g, String? team) => team != null && (g.away == team || g.home == team);

/// [team]'s games in Home order: live first, then by start.
List<Game> teamGames(List<Game> games, String? team) => [for (final g in games) if (isTeamGame(g, team)) g];

/// The hero's games: with a favourite team, its live game (else its next one) first, then the usual
/// featured games (live, else upcoming) without it; at most 4.
List<Game> featuredGames(List<Game> games, String? team) {
  final live = [for (final g in games) if (g.live) g], next = [for (final g in games) if (!g.live) g];
  final usual = live.isNotEmpty ? live : next;
  final mine = teamGames(games, team);
  final lead = mine.isEmpty ? null : mine.first;
  return [if (lead != null) lead, for (final g in usual) if (g != lead) g].take(4).toList();
}

class _GameRow extends StatelessWidget {
  final Game g;
  final ValueChanged<Channel> onPlay;
  final bool autofocus;
  const _GameRow(this.g, this.onPlay, {this.autofocus = false});

  @override
  Widget build(BuildContext context) {
    var sub = '';
    if (g.start != null && g.end != null) sub = '${fmtTime(g.start!)} – ${fmtTime(g.end!)}';
    if (g.desc?.isNotEmpty ?? false) sub += '${sub.isEmpty ? '' : '  ·  '}${g.desc}';
    if (sub.isEmpty) sub = g.live ? 'Live now' : 'Starting soon';

    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: 320,
        height: 180,
        child: Pressable(
          autofocus: autofocus,
          ringOnHover: true,
          onTap: () => onPlay(g.feeds.first),
          // Artwork tile: Dark in both themes.
          child: AlwaysDark(
            child: Stack(fit: StackFit.expand, children: [
              MatchupArt(g),
              // gray/950 from 45% down to 90% at the bottom (Figma "scrim gradient").
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, stops: [.45, 1], colors: [Color(0x000A0F16), Color(0xE60A0F16)]))),
              Positioned(left: 12, top: 12, child: LiveBadge(g.live)),
              Positioned(left: 14, bottom: 12, child: Row(children: [const Icon(Ph.play, size: 20), const SizedBox(width: 4), Text('Watch', style: context.type.labelS)])),
            ]),
          ),
        ),
      ),
      const SizedBox(width: 28),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 4),
          Text(g.title, style: context.type.title2),
          const SizedBox(height: 6),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.type.body.copyWith(color: context.c.dim)),
          const SizedBox(height: 18),
          Text('${g.feeds.length} ${g.feeds.length == 1 ? 'STREAM' : 'STREAMS'}', style: context.type.overline.copyWith(color: context.c.faint)),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: [for (final c in g.feeds) FeedChip(c, onTap: () => onPlay(c))]),
        ]),
      ),
    ]);
  }
}

/// Phone and tablet Home (Figma `29:1290` phone, `33:1635` tablet): hero carousel of featured games,
/// a rail for the favourite team (Settings → Home) when one is set, then Live now and Up next.
/// With a favourite team, its game leads the hero.
/// Tapping a card opens the game sheet; the hero's Watch plays the first broadcast.
class TouchHome extends StatelessWidget {
  final List<Game> games;
  final ValueChanged<Channel> onPlay;
  final SharedPreferences? prefs;
  final ValueChanged<Channel>? onCast;
  const TouchHome({super.key, required this.games, required this.onPlay, this.prefs, this.onCast});

  @override
  Widget build(BuildContext context) {
    final phone = FormFactor.of(context) == FormFactor.phone;
    final live = [for (final g in games) if (g.live) g], next = [for (final g in games) if (!g.live) g];
    final team = prefs == null ? null : FavouriteTeam.read(prefs!);
    final mine = teamGames(games, team);
    final format = prefs == null ? StreamFormat.auto : Streams.setting(prefs!);
    void open(Game g) => showGameSheet(context, g, onPlay: onPlay, onCast: onCast, format: format);
    final featured = featuredGames(games, team);
    return ListView(
      padding: EdgeInsets.only(top: 4, bottom: 28 + MediaQuery.paddingOf(context).bottom), // clear of the floating nav
      children: [
        _Hero(featured, phone: phone, onWatch: (g) => onPlay(g.feeds.first), onOpen: open),
        // The favourite team's row comes first, above Live now.
        if (mine.isNotEmpty) _Rail(teamName(team) ?? team!, mine, phone: phone, onOpen: open, teamRail: true),
        if (live.isNotEmpty) _Rail('Live now', live, phone: phone, onOpen: open),
        if (next.isNotEmpty) _Rail('Up next', next, phone: phone, onOpen: open),
      ],
    );
  }
}

/// Featured games, one page each, with page dots. Phone: 16:9 art on top with the info below it, as tall as the
/// tallest featured card; tablet: 786×420, art to the right.
class _Hero extends StatefulWidget {
  final List<Game> games;
  final bool phone;
  final ValueChanged<Game> onWatch, onOpen;
  const _Hero(this.games, {required this.phone, required this.onWatch, required this.onOpen});
  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.c, games = widget.games, phone = widget.phone;
    final pad = phone ? 16.0 : 24.0;
    return Column(children: [
      SizedBox(
        height: phone ? _phoneHeight(context, MediaQuery.sizeOf(context).width - 2 * pad) : 420,
        child: PageView.builder(
          itemCount: games.length,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (_, i) => Padding(padding: EdgeInsets.symmetric(horizontal: pad), child: _HeroCard(games[i], phone: phone, onWatch: widget.onWatch, onOpen: widget.onOpen)),
        ),
      ),
      if (games.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Semantics(
            label: 'Featured game ${_page + 1} of ${games.length}',
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (var i = 0; i < games.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == _page ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(color: i == _page ? c.accent : c.strokeStrong, borderRadius: BorderRadius.circular(3)),
                ),
            ]),
          ),
        ),
      SizedBox(height: phone ? 28 : 32),
    ]);
  }

  /// Phone: one height for every page, the tallest card's: the 16:9 art plus its info below.
  double _phoneHeight(BuildContext context, double width) {
    final t = context.type, base = DefaultTextStyle.of(context).style, scaler = MediaQuery.textScalerOf(context), w = width - 2 * _HeroCard.phoneInset, now = DateTime.now();
    double text(String s, TextStyle style, int? maxLines) =>
        (TextPainter(text: TextSpan(text: s, style: base.merge(style)), maxLines: maxLines, textDirection: TextDirection.ltr, textScaler: scaler)..layout(maxWidth: w)).height;
    var info = 0.0;
    for (final g in widget.games) {
      final status = text('LIVE', t.badge, 1) + 6 > text('Live now', t.bodyS, 1) ? text('LIVE', t.badge, 1) + 6 : text('Live now', t.bodyS, 1);
      var h = status + 8 + text(gameName(g), t.title1, 2);
      final p = g.preview;
      if (p != null) {
        for (final (i, l) in previewLines(p, now).indexed) { h += (i == 0 ? 8 : 4) + text(l, t.bodyS, 2); }
      } else {
        h += 8 + text(_HeroCard.broadcastsLine(g), t.body, 1);
      }
      if (h > info) info = h;
    }
    return width * 9 / 16 + _HeroCard.phoneInfoPad.vertical + info + 16 + 46 + 2;
  }
}

class _HeroCard extends StatelessWidget {
  final Game g;
  final bool phone;
  final ValueChanged<Game> onWatch, onOpen;
  const _HeroCard(this.g, {required this.phone, required this.onWatch, required this.onOpen});

  /// Phone: the info sits below the art, inset by these.
  static const phoneInset = 20.0;
  static const phoneInfoPad = EdgeInsets.fromLTRB(phoneInset, 16, phoneInset, 20);
  static String broadcastsLine(Game g) => '${broadcastCount(g.feeds.length)}: ${g.feeds.map((f) => f.provider).join(', ')}';

  @override
  Widget build(BuildContext context) {
    final status = [g.live ? 'Live now' : (g.start != null ? whenLabel(g.start!, DateTime.now()) : 'Starting soon'), if (g.desc?.isNotEmpty ?? false) g.desc!].join('  ·  ');
    // Pinned Dark: the card sits on artwork in both themes.
    return AlwaysDark(
      child: Builder(builder: (context) {
        final c = context.c, t = context.type;
        final info = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: phone ? MainAxisSize.max : MainAxisSize.min, children: [
          Row(children: [LiveBadge(g.live), const SizedBox(width: 8), Flexible(child: Text(status, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyS.copyWith(color: c.dim)))]),
          const SizedBox(height: 8),
          Text(gameName(g), maxLines: 2, overflow: TextOverflow.ellipsis, style: t.title1.copyWith(color: c.text)),
          if (g.preview != null)
            Padding(padding: const EdgeInsets.only(top: 8), child: PreviewText(g.preview!, maxLines: 2, style: t.bodyS.copyWith(color: c.text)))
          // Phone with a description: the broadcasts are one tap away (Broadcasts), so the line goes.
          else ...[
            const SizedBox(height: 8),
            Text(broadcastsLine(g), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.body.copyWith(color: c.dim)),
          ],
          phone ? const Spacer() : const SizedBox(height: 16),
          Row(mainAxisSize: phone ? MainAxisSize.max : MainAxisSize.min, children: [
            _expand(phone, _HeroButton('Watch', Ph.play, primary: true, onTap: () => onWatch(g))),
            const SizedBox(width: 12),
            _expand(phone, _HeroButton('Broadcasts', Ph.broadcasts, onTap: () => onOpen(g))),
          ]),
        ]);
        // Phone: the 16:9 art fills the card's top; everything else sits below it.
        if (phone) {
          return ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: ColoredBox(
              color: c.surfaceHi,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => onOpen(g), child: MatchupArt(g)),
                ),
                Expanded(child: Padding(padding: phoneInfoPad, child: info)),
              ]),
            ),
          );
        }
        return ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: ColoredBox(
            color: c.surfaceHi,
            child: Stack(children: [
              Positioned(left: 120, right: 0, top: 0, bottom: 0, child: MatchupArt(g)),
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    // light enough that the away team shows through
                    gradient: LinearGradient(begin: Alignment.centerLeft, end: Alignment.centerRight, stops: [0, .5, .85], colors: [Color(0xD90A0F16), Color(0xA60A0F16), Color(0x000A0F16)]),
                  ),
                ),
              ),
              // Tap the artwork for the game sheet; the buttons sit above it.
              Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => onOpen(g))),
              Positioned(left: 32, bottom: 32, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: info)),
            ]),
          ),
        );
      }),
    );
  }

  static Widget _expand(bool phone, Widget w) => phone ? Expanded(child: w) : w;
}

class _HeroButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool primary;
  final VoidCallback onTap;
  const _HeroButton(this.label, this.icon, {required this.onTap, this.primary = false});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return SizedBox(
      height: 46,
      child: FilledButton.icon(
        onPressed: onTap,
        style: FilledButton.styleFrom(
          backgroundColor: primary ? c.accent : c.accentDim,
          foregroundColor: primary ? c.onAccent : c.text,
          padding: const EdgeInsets.symmetric(horizontal: 22),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: context.type.label,
        ),
        icon: Icon(icon, size: 20),
        label: Text(label),
      ),
    );
  }
}

/// A titled row of rail cards that scrolls sideways, with See all (the full list in a sheet).
class _Rail extends StatelessWidget {
  final String title;
  final List<Game> games;
  final bool phone, teamRail;
  final ValueChanged<Game> onOpen;
  const _Rail(this.title, this.games, {required this.phone, required this.onOpen, this.teamRail = false});

  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type;
    final pad = phone ? 16.0 : 24.0, width = phone ? 240.0 : 300.0;
    return Padding(
      padding: EdgeInsets.only(bottom: phone ? 28 : 32),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: pad),
          child: Row(children: [
            Expanded(child: Semantics(header: true, child: Text(title, style: t.title3.copyWith(color: c.text)))),
            TextButton(
              onPressed: () => _seeAll(context),
              style: TextButton.styleFrom(foregroundColor: c.accent, textStyle: t.labelS, minimumSize: const Size(44, 44), padding: const EdgeInsets.symmetric(horizontal: 4)),
              child: Text('See all', semanticsLabel: 'See all $title'),
            ),
          ]),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: width * 9 / 16 + 54,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: pad),
            itemCount: games.length,
            separatorBuilder: (_, __) => SizedBox(width: phone ? 12 : 16),
            itemBuilder: (_, i) => SizedBox(width: width, child: RailCard(games[i], teamRail: teamRail, onTap: () => onOpen(games[i]))),
          ),
        ),
      ]),
    );
  }

  void _seeAll(BuildContext context) => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: context.c.bg,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
        builder: (sheet) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: .92,
          maxChildSize: .92,
          builder: (sheet, scroll) => CustomScrollView(controller: scroll, slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(phone ? 16 : 24, 16, 8, 12),
                child: Row(children: [
                  Expanded(child: Semantics(header: true, child: Text(title, style: sheet.type.title2.copyWith(color: sheet.c.text)))),
                  IconButton(tooltip: 'Close', onPressed: () => Navigator.of(sheet).pop(), icon: Icon(Ph.close, size: 24, color: sheet.c.dim)),
                ]),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(phone ? 16 : 24, 0, phone ? 16 : 24, 24),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 320, crossAxisSpacing: 12, mainAxisSpacing: 16, childAspectRatio: 1.25),
                itemCount: games.length,
                itemBuilder: (_, i) => RailCard(games[i], teamRail: teamRail, onTap: () {
                  Navigator.of(sheet).pop();
                  onOpen(games[i]);
                }),
              ),
            ),
          ]),
        ),
      );
}

/// Rail card (Figma 28:164): 16:9 art pinned Dark with the Live/Soon badge and, for live games, a progress bar;
/// then the game name and a status line.
class RailCard extends StatelessWidget {
  final Game g;
  final VoidCallback onTap;
  final bool teamRail;
  const RailCard(this.g, {super.key, required this.onTap, this.teamRail = false});

  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type, now = DateTime.now();
    final when = g.live ? 'Live now' : (g.start != null ? whenLabel(g.start!, now) : 'Starting soon');
    final sub = teamRail || !g.live ? '$when  ·  ${broadcastCount(g.feeds.length)}' : broadcastCount(g.feeds.length);
    final progress = gameProgress(g, now);
    return Semantics(
      button: true,
      label: '${gameName(g)}, $sub',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: AlwaysDark(
                child: Stack(fit: StackFit.expand, children: [
                  MatchupArt(g),
                  Positioned(left: 8, top: 8, child: LiveBadge(g.live)),
                  if (progress != null)
                    Positioned(
                      left: 8,
                      right: 8,
                      bottom: 8,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(value: progress, minHeight: 4, color: WatchyColors.dark.accent, backgroundColor: WatchyColors.dark.strokeStrong),
                      ),
                    ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(gameName(g), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.matchupS.copyWith(color: c.text)),
          const SizedBox(height: 2),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyS.copyWith(color: c.dim)),
        ]),
      ),
    );
  }
}
