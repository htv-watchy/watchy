import 'package:flutter/material.dart';
import 'models.dart';
import 'icons.dart';
import 'ui.dart';

class HomeView extends StatelessWidget {
  final List<Game> games;
  final String? error;
  final ValueChanged<Channel> onPlay;
  const HomeView({super.key, required this.games, required this.onPlay, this.error});

  @override
  Widget build(BuildContext context) {
    if (games.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(error != null ? "Can't reach the stream server" : 'No live games right now', style: context.type.title3),
          const SizedBox(height: 10),
          Text(error ?? 'Games appear here when they start. This window refreshes automatically.', style: context.type.body.copyWith(color: context.c.dim)),
        ]),
      );
    }
    return FocusTraversalGroup(
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(36, 14, 36, 40),
        itemCount: games.length,
        separatorBuilder: (_, __) => const SizedBox(height: 28),
        itemBuilder: (_, i) => _GameRow(games[i], onPlay, autofocus: i == 0),
      ),
    );
  }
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
          onTap: () => onPlay(g.feeds.first),
          // Artwork tile: Dark in both themes.
          child: AlwaysDark(
            child: Stack(fit: StackFit.expand, children: [
              MatchupArt(g),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment(0, .2), colors: [Color(0xE60A0F16), Color(0x000A0F16)]))),
              Positioned(left: 12, top: 12, child: LiveBadge(g.live)),
              Positioned(left: 14, bottom: 12, child: Row(children: [const Icon(Ph.play, size: 20), const SizedBox(width: 4), Text('Watch', style: context.type.label)])),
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
          Wrap(spacing: 10, runSpacing: 10, children: [for (final c in g.feeds) _FeedChip(c, () => onPlay(c))]),
        ]),
      ),
    ]);
  }
}

class _FeedChip extends StatelessWidget {
  final Channel c;
  final VoidCallback onTap;
  const _FeedChip(this.c, this.onTap);
  @override
  Widget build(BuildContext context) {
    final role = feedRole(c);
    final showRole = role != Role.other && !RegExp(r'\b(home|away)\b', caseSensitive: false).hasMatch(c.provider);
    return Pressable(
      onTap: onTap,
      color: context.c.surfaceHi,
      hoverColor: context.c.accent,
      hoverForeground: context.c.onAccent,
      outline: false,
      radius: BorderRadius.circular(10),
      builder: (context, on) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          ProviderAvatar(c.provider, size: 32),
          const SizedBox(width: 10),
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(c.provider, style: context.type.labelS),
            if (showRole) Text(role == Role.home ? 'Home feed' : 'Away feed', style: context.type.caption.copyWith(color: on ? context.c.onAccent : context.c.dim)),
          ]),
        ]),
      ),
    );
  }
}
