import 'package:flutter/material.dart';
import 'assets.dart';
import 'icons.dart';
import 'models.dart';
import 'nav.dart';
import 'streams.dart';
import 'ui.dart';

/// "Oilers at Canucks" from the team codes, else the playlist's game name ("CAR @ EDM").
String gameName(Game g) {
  final a = teamName(g.away), h = teamName(g.home);
  return a != null && h != null ? '$a at $h' : g.title;
}

/// How far into a live game we are, 0 to 1; null when the game isn't live or has no times.
double? gameProgress(Game g, DateTime now) {
  if (!g.live || g.start == null || g.end == null) return null;
  final total = g.end!.difference(g.start!).inSeconds;
  if (total <= 0) return null;
  return (now.difference(g.start!).inSeconds / total).clamp(0.0, 1.0);
}

/// "8:00 PM" today, "Tomorrow, 8:00 PM", else "Sat, 7:00 PM".
String whenLabel(DateTime t, DateTime now) {
  final day = DateTime(t.year, t.month, t.day).difference(DateTime(now.year, now.month, now.day)).inDays;
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return switch (day) { 0 => fmtTime(t), 1 => 'Tomorrow, ${fmtTime(t)}', _ => '${days[t.weekday - 1]}, ${fmtTime(t)}' };
}

/// The preview's lines (watchy/docs/game-previews.md): the matchup with the local start time, then
/// the team streaks and player notes when the server has them.
List<String> previewLines(Preview p, DateTime now) => [
      '${p.matchup}  ·  ${whenLabel(p.start, now)}',
      if (p.teamStreaks != null) p.teamStreaks!,
      if (p.playerNotes != null) p.playerNotes!,
    ];

/// A game's description, one paragraph per line, in PT Sans. [maxLines] caps each line (hero: 2).
class PreviewText extends StatelessWidget {
  final Preview preview;
  final TextStyle style;
  final int? maxLines;
  const PreviewText(this.preview, {super.key, required this.style, this.maxLines});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        for (final (i, l) in previewLines(preview, DateTime.now()).indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 4),
            child: Text(l, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis, style: style),
          ),
      ]);
}

String broadcastCount(int n) => '$n ${n == 1 ? 'broadcast' : 'broadcasts'}';

/// The line under a broadcast's name: Home feed / Away feed, or nothing.
String? feedLabel(Channel c) => switch (feedRole(c)) {
      Role.home => 'Home feed${teamName(c.home) == null ? '' : '  ·  ${teamName(c.home)} call'}',
      Role.away => 'Away feed${teamName(c.away) == null ? '' : '  ·  ${teamName(c.away)} call'}',
      Role.other => null,
    };

/// Game sheet (Figma `30:1304` phone, `33:2004` tablet): artwork, status, title, time and the broadcast list.
/// Phone: a bottom sheet 54 below the top with a grabber. Tablet: a centred 600-wide card.
/// Tapping a broadcast closes the sheet and calls [onPlay]. With [onCast], each broadcast also gets a
/// "Watch on…" button (play it on a TV), which closes the sheet and calls [onCast].
Future<void> showGameSheet(BuildContext context, Game g, {required ValueChanged<Channel> onPlay, ValueChanged<Channel>? onCast, StreamFormat format = StreamFormat.auto}) {
  final phone = FormFactor.of(context) == FormFactor.phone;
  void play(BuildContext sheet, Channel c) {
    Navigator.of(sheet).pop();
    onPlay(c);
  }

  ValueChanged<Channel>? cast(BuildContext sheet) => onCast == null
      ? null
      : (c) {
          Navigator.of(sheet).pop();
          onCast(c);
        };

  if (phone) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.c.bg,
      barrierColor: context.c.scrim,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (sheet) => GameSheet(g, format: format, grabber: true, onPlay: (c) => play(sheet, c), onCast: cast(sheet)),
    );
  }
  return showDialog(
    context: context,
    barrierColor: context.c.scrim,
    builder: (sheet) => Dialog(
      backgroundColor: sheet.c.bg,
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 600), child: GameSheet(g, format: format, onPlay: (c) => play(sheet, c), onCast: cast(sheet))),
    ),
  );
}

class GameSheet extends StatelessWidget {
  final Game g;
  final StreamFormat format;
  final bool grabber;
  final ValueChanged<Channel> onPlay;
  final ValueChanged<Channel>? onCast;
  const GameSheet(this.g, {super.key, required this.onPlay, this.onCast, this.format = StreamFormat.auto, this.grabber = false});

  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type, now = DateTime.now();
    final status = g.live ? 'Live now' : (g.start != null ? 'Starts ${whenLabel(g.start!, now)}' : 'Starting soon');
    var when = '';
    if (g.start != null && g.end != null) {
      final day = whenLabel(g.start!, now);
      final prefix = day.contains(',') ? day.split(',').first : (g.start!.hour >= 17 ? 'Tonight' : 'Today');
      when = '$prefix, ${fmtTime(g.start!)} – ${fmtTime(g.end!)}';
    }
    if (g.desc?.isNotEmpty ?? false) when += '${when.isEmpty ? '' : '  ·  '}${g.desc}';
    return SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          height: 232,
          child: AlwaysDark(
            child: Stack(fit: StackFit.expand, children: [
              MatchupArt(g),
              if (grabber)
                Align(
                  alignment: Alignment.topCenter,
                  child: Container(margin: const EdgeInsets.only(top: 8), width: 36, height: 5, decoration: BoxDecoration(color: WatchyColors.dark.strokeStrong, borderRadius: BorderRadius.circular(3))),
                ),
              Positioned(
                top: 16,
                right: 16,
                child: Material(
                  color: WatchyColors.dark.scrim,
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Ph.close, size: 20, color: WatchyColors.dark.dim),
                  ),
                ),
              ),
            ]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [LiveBadge(g.live), const SizedBox(width: 8), Flexible(child: Text(status, style: t.bodyS.copyWith(color: c.dim)))]),
            const SizedBox(height: 10),
            Text(gameName(g), style: t.title1.copyWith(color: c.text)),
            if (when.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(when, style: t.body.copyWith(color: c.dim))),
            if (g.preview != null) Padding(padding: const EdgeInsets.only(top: 12), child: PreviewText(g.preview!, style: t.body.copyWith(color: c.text))),
            const SizedBox(height: 28),
            Text('CHOOSE A BROADCAST', style: t.overline.copyWith(color: c.faint)),
            const SizedBox(height: 12),
            for (final (i, f) in g.feeds.indexed) ...[
              if (i > 0) const SizedBox(height: 10),
              BroadcastRow(f, onTap: () => onPlay(f), onCast: onCast == null ? null : () => onCast!(f)),
            ],
            const SizedBox(height: 16),
            Text('Plays in ${format.label} format. You can change it in Settings.', style: t.bodyS.copyWith(color: c.dim)),
          ]),
        ),
      ]),
    );
  }
}

/// One broadcast in the game sheet (Figma "Broadcast row" 28:240): avatar, name, feed line, play icon. Tapping plays it.
/// [onCast] adds a "Watch on…" button after it. [selected] marks the broadcast a TV is playing (remote screen).
class BroadcastRow extends StatelessWidget {
  final Channel c;
  final VoidCallback onTap;
  final VoidCallback? onCast;
  final bool selected;
  const BroadcastRow(this.c, {super.key, required this.onTap, this.onCast, this.selected = false});

  @override
  Widget build(BuildContext context) {
    final p = context.c, t = context.type, sub = feedLabel(c);
    final what = '${c.provider}${sub == null ? '' : ', ${sub.replaceAll('  ·  ', ', ')}'}';
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(side: BorderSide(color: selected ? p.accent : p.stroke), borderRadius: BorderRadius.circular(12)),
      clipBehavior: Clip.antiAlias,
      child: Row(children: [
        Expanded(
          child: Semantics(
            button: true,
            selected: selected,
            label: selected ? 'Playing now: $what' : 'Watch on $what',
            excludeSemantics: true,
            child: InkWell(
              onTap: onTap,
              focusColor: p.accent.withValues(alpha: .25),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 68),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, 12, onCast == null ? 12 : 4, 12),
                  child: Row(children: [
                    ProviderAvatar(c.provider, size: 40),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(c.provider, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelL.copyWith(color: p.text)),
                        if (sub != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyS.copyWith(color: p.dim))),
                      ]),
                    ),
                    const SizedBox(width: 14),
                    Icon(selected ? Ph.done : Ph.tilePlay, size: selected ? 24 : 32, color: p.accent),
                  ]),
                ),
              ),
            ),
          ),
        ),
        if (onCast != null)
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: IconButton(
              tooltip: 'Watch ${c.provider} on a TV',
              onPressed: onCast,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              icon: Icon(Ph.cast, size: 24, color: p.dim),
            ),
          ),
      ]),
    );
  }
}
