import 'dart:async';
import 'package:flutter/material.dart';
import 'game_sheet.dart';
import 'icons.dart';
import 'models.dart';
import 'remote.dart';
import 'remote_control.dart';
import 'ui.dart';

/// Phone UI of the TV remote control (`watchy/docs/remote-control.md` → Controller UI):
/// the "Watch on…" device picker, the remote / now-playing screen and the Home mini bar.

/// "Watch on…": this account's TVs with how each can be reached. Returns the TV picked.
/// [channel] is the broadcast that will open there.
Future<RemoteReceiver?> showWatchOnSheet(BuildContext context, RemoteControl remote, {Channel? channel}) => showModalBottomSheet<RemoteReceiver>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.c.bg,
      barrierColor: context.c.scrim,
      constraints: const BoxConstraints(maxWidth: 600),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (sheet) => WatchOnSheet(remote: remote, channel: channel, onPick: (r) => Navigator.of(sheet).pop(r)),
    );

class WatchOnSheet extends StatelessWidget {
  final RemoteControl remote;
  final Channel? channel;
  final ValueChanged<RemoteReceiver> onPick;
  const WatchOnSheet({super.key, required this.remote, required this.onPick, this.channel});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: remote,
        builder: (context, _) {
          final c = context.c, t = context.type;
          final tvs = remote.receivers;
          return SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  Icon(Ph.cast, size: 24, color: c.text),
                  const SizedBox(width: 10),
                  Expanded(child: Semantics(header: true, child: Text('Watch on…', style: t.title2.copyWith(color: c.text)))),
                  IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(), icon: Icon(Ph.close, size: 24, color: c.dim)),
                ]),
                if (channel != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('${channel!.game}  ·  ${channel!.broadcaster}', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.body.copyWith(color: c.dim)),
                  ),
                const SizedBox(height: 16),
                if (tvs.isEmpty) ...[
                  const SizedBox(height: 12),
                  Icon(Ph.device, size: 44, color: c.faint),
                  const SizedBox(height: 12),
                  Text('No TVs found', textAlign: TextAlign.center, style: t.title3.copyWith(color: c.text)),
                  const SizedBox(height: 6),
                  Text('Open Watchy on a TV signed in to this account. It shows up here when it is on.', textAlign: TextAlign.center, style: t.body.copyWith(color: c.dim)),
                  const SizedBox(height: 12),
                ] else
                  for (final (i, r) in tvs.indexed) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _ReceiverRow(r, current: r.id == remote.targetId, onTap: r.reach == ReceiverReach.offline ? null : () => onPick(r)),
                  ],
              ]),
            ),
          );
        },
      );
}

class _ReceiverRow extends StatelessWidget {
  final RemoteReceiver r;
  final bool current;
  final VoidCallback? onTap;
  const _ReceiverRow(this.r, {required this.onTap, this.current = false});

  @override
  Widget build(BuildContext context) {
    final c = context.c, t = context.type;
    final name = r.name.trim().isEmpty ? 'TV' : r.name.trim(), reach = reachLabel(r.reach);
    final on = onTap != null;
    return Semantics(
      button: true,
      enabled: on,
      label: '$name, $reach${current ? ', connected' : ''}',
      excludeSemantics: true,
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(side: BorderSide(color: current ? c.accent : c.stroke), borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          focusColor: c.accent.withValues(alpha: .25),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 68),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
              child: Row(children: [
                Icon(Ph.device, size: 24, color: on ? c.text : c.faint),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelL.copyWith(color: on ? c.text : c.faint)),
                    Padding(padding: const EdgeInsets.only(top: 2), child: Text(reach, style: t.bodyS.copyWith(color: on ? c.dim : c.faint))),
                  ]),
                ),
                if (on) Icon(current ? Ph.done : Ph.disclosure, size: 20, color: current ? c.accent : c.dim),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The path badge: how the phone reaches the TV right now.
String pathLabel(RemoteStatus? status, RemoteFailure? failure) => switch (status) {
      RemoteStatus.direct => 'On Wi-Fi',
      RemoteStatus.relay => 'Via internet',
      RemoteStatus.unreachable => switch (failure) { RemoteFailure.signedOut => 'Signed out', RemoteFailure.network => 'No connection', _ => 'Offline' },
      RemoteStatus.connecting => 'Connecting…',
      _ => 'Not connected',
    };

/// "Updated 50 s ago" once a state is older than [after]; null while fresh.
String? staleLabel(DateTime? updatedAt, DateTime now, {Duration after = const Duration(seconds: 40)}) {
  if (updatedAt == null) return null;
  final age = now.difference(updatedAt);
  if (age < after) return null;
  return age.inSeconds < 90 ? 'Updated ${age.inSeconds} s ago' : 'Updated ${age.inMinutes} min ago';
}

/// Remote / now playing: what the TV shows, play/pause, stop, volume and mute (hidden when the
/// TV can't set its volume), the path badge and the other broadcasts of the same game.
class RemoteScreen extends StatefulWidget {
  final RemoteControl remote;
  const RemoteScreen({super.key, required this.remote});
  @override
  State<RemoteScreen> createState() => _RemoteScreenState();
}

class _RemoteScreenState extends State<RemoteScreen> {
  Timer? _tick;
  double? _drag; // the volume under the finger, until the TV reports it

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 5), (_) => setState(() {})); // "Updated N s ago"
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: widget.remote, builder: _build);

  Widget _build(BuildContext context, Widget? _) {
    final c = context.c, t = context.type, remote = widget.remote;
    final tv = remote.tv, game = remote.game, name = remote.targetName;
    final lost = remote.status == RemoteStatus.unreachable || !remote.active;
    final playing = tv != null && tv.onPlayer;
    final stale = lost ? null : staleLabel(remote.updatedAt, DateTime.now());

    final String status, title;
    String? detail;
    if (!remote.active) {
      status = 'Not connected';
      title = name;
      detail = 'Pick a TV again with Watch on… in a game.';
    } else if (remote.status == RemoteStatus.unreachable) {
      status = "Can't reach $name";
      title = tv?.title ?? name;
      detail = switch (remote.failure) {
        RemoteFailure.signedOut => 'This phone is signed out. Sign in again.',
        RemoteFailure.network => 'Check this phone\'s connection. Trying again…',
        _ => 'The TV is off or Watchy is closed there. Trying again…',
      };
    } else if (tv == null) {
      status = 'Connecting to $name…';
      title = name;
    } else if (tv.screen == 'signin') {
      status = 'Signed out';
      title = '$name is signed out';
      detail = 'Sign in on the TV, then pick a broadcast here.';
    } else if (!playing) {
      status = 'Ready';
      title = 'Nothing is playing';
      detail = 'Open a game on this phone and choose Watch on… to play it on $name.';
    } else {
      status = tv.buffering ? 'Buffering…' : (tv.playing ? 'Playing' : 'Paused');
      title = tv.title ?? game?.title ?? 'Watchy';
      detail = tv.feed;
    }

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
              Row(children: [
                IconButton(tooltip: 'Back', onPressed: () => Navigator.of(context).pop(), icon: Icon(Ph.back, size: 24, color: c.text)),
                const SizedBox(width: 4),
                Icon(Ph.device, size: 20, color: c.dim),
                const SizedBox(width: 8),
                Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelL.copyWith(color: c.text))),
                const SizedBox(width: 8),
                _PathBadge(pathLabel(remote.status, remote.failure), ok: remote.status == RemoteStatus.direct || remote.status == RemoteStatus.relay),
              ]),
              const SizedBox(height: 12),
              AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: game != null && playing ? MatchupArt(game) : ColoredBox(color: c.surfaceHi, child: Center(child: Icon(Ph.device, size: 44, color: c.faint))),
                ),
              ),
              const SizedBox(height: 20),
              Semantics(
                liveRegion: true,
                child: Text([status, if (stale != null) stale].join('  ·  ').toUpperCase(), style: t.overline.copyWith(color: lost ? c.error : c.faint)),
              ),
              const SizedBox(height: 6),
              Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.title1.copyWith(color: c.text)),
              if (detail != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(detail, style: t.body.copyWith(color: c.dim))),
              if (remote.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Icon(Ph.error, size: 20, color: c.error),
                      const SizedBox(width: 8),
                      Expanded(child: Text(remote.error!, style: t.body.copyWith(color: c.error))),
                    ]),
                  ),
                ),
              if (playing && !lost) ...[
                const SizedBox(height: 24),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  _CircleButton(icon: Ph.close, tooltip: 'Stop', onTap: remote.stop),
                  const SizedBox(width: 28),
                  _CircleButton(icon: tv.playing ? Ph.pause : Ph.play, tooltip: tv.playing ? 'Pause' : 'Play', primary: true, onTap: tv.playing ? remote.pause : remote.play),
                  const SizedBox(width: 28),
                  // Keeps play/pause in the middle when there is no mute button.
                  if (tv.canVolume) _muteButton(tv) else const SizedBox(width: 56),
                ]),
              ],
              if (tv != null && tv.canVolume && !lost) ...[
                const SizedBox(height: 20),
                _volume(context, tv, withMute: !playing),
              ],
              if (game != null && playing && !lost && game.feeds.length > 1) ...[
                const SizedBox(height: 28),
                Text('CHANGE BROADCAST', style: t.overline.copyWith(color: c.faint)),
                const SizedBox(height: 12),
                for (final (i, f) in game.feeds.indexed) ...[
                  if (i > 0) const SizedBox(height: 10),
                  BroadcastRow(f, selected: f.id == tv.channel, onTap: () { if (f.id != tv.channel) remote.open(f); }),
                ],
              ],
              if (remote.active) ...[
                const SizedBox(height: 24),
                Center(
                  child: TextButton(
                    onPressed: () {
                      remote.disconnect();
                      Navigator.of(context).pop();
                    },
                    style: TextButton.styleFrom(foregroundColor: c.accent, textStyle: t.labelS, minimumSize: const Size(44, 44)),
                    child: const Text('Disconnect'),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }

  Widget _muteButton(TvState tv) {
    final muted = tv.muted ?? false;
    return _CircleButton(icon: muted ? Ph.muted : Ph.volume, tooltip: muted ? 'Unmute' : 'Mute', onTap: () => widget.remote.mute(!muted));
  }

  /// A slider when the TV reports its level, else step buttons.
  Widget _volume(BuildContext context, TvState tv, {required bool withMute}) {
    final c = context.c, t = context.type, remote = widget.remote;
    final level = tv.volume;
    if (level == null) {
      return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        if (withMute) ...[_muteButton(tv), const SizedBox(width: 28)],
        _CircleButton(icon: Ph.minus, tooltip: 'Volume down', onTap: () => remote.volumeStep(-5)),
        const SizedBox(width: 28),
        _CircleButton(icon: Ph.plus, tooltip: 'Volume up', onTap: () => remote.volumeStep(5)),
      ]);
    }
    final shown = (_drag ?? level.toDouble()).clamp(0.0, 100.0);
    return Row(children: [
      if (withMute) _muteButton(tv) else Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Icon(tv.muted == true ? Ph.muted : Ph.volume, size: 20, color: c.dim)),
      Expanded(
        child: SliderTheme(
          data: SliderTheme.of(context).copyWith(activeTrackColor: c.accent, inactiveTrackColor: c.stroke, thumbColor: c.accent, overlayColor: c.accent.withValues(alpha: .15), trackHeight: 4),
          child: Slider(
            value: shown,
            max: 100,
            semanticFormatterCallback: (v) => 'Volume ${v.round()}',
            onChanged: (v) => setState(() => _drag = v),
            onChangeEnd: (v) async {
              await remote.setVolume(v.round());
              if (mounted) setState(() => _drag = null);
            },
          ),
        ),
      ),
      SizedBox(width: 36, child: Text('${shown.round()}', textAlign: TextAlign.end, style: t.labelS.copyWith(color: c.dim))),
    ]);
  }
}

class _PathBadge extends StatelessWidget {
  final String label;
  final bool ok;
  const _PathBadge(this.label, {required this.ok});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: ok ? c.accentDim : c.surfaceHi, borderRadius: BorderRadius.circular(999), border: Border.all(color: ok ? c.accentDim : c.stroke)),
      child: Text(label, style: context.type.labelXS.copyWith(color: ok ? c.text : c.dim)),
    );
  }
}

/// Round control: 72 accent for play/pause, 56 surface for the rest.
class _CircleButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool primary;
  final VoidCallback onTap;
  const _CircleButton({required this.icon, required this.tooltip, required this.onTap, this.primary = false});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final size = primary ? 72.0 : 56.0;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          color: primary ? c.accent : c.surfaceHi,
          shape: CircleBorder(side: primary ? BorderSide.none : BorderSide(color: c.stroke)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            focusColor: c.focus.withValues(alpha: .2),
            child: SizedBox.square(dimension: size, child: Icon(icon, size: primary ? 32 : 24, color: primary ? c.onAccent : c.text)),
          ),
        ),
      ),
    );
  }
}

/// Home mini bar: shows while the picked TV is on its player. Tap opens the remote screen.
class RemoteMiniBar extends StatelessWidget {
  final RemoteControl remote;
  final VoidCallback onOpen;
  const RemoteMiniBar({super.key, required this.remote, required this.onOpen});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: remote,
        builder: (context, _) {
          final tv = remote.tv;
          final up = remote.status == RemoteStatus.direct || remote.status == RemoteStatus.relay;
          if (tv == null || !tv.onPlayer || !up) return const SizedBox.shrink();
          final c = context.c, t = context.type;
          final title = tv.title ?? remote.game?.title ?? 'Watchy';
          final sub = '${tv.buffering ? 'Buffering' : (tv.playing ? 'Playing' : 'Paused')} on ${remote.targetName}';
          return Material(
            color: c.surfaceHi,
            shape: Border(top: BorderSide(color: c.stroke)),
            child: Row(children: [
              Expanded(
                child: Semantics(
                  button: true,
                  label: '$title, $sub. Open remote',
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: onOpen,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                      child: Row(children: [
                        Icon(Ph.device, size: 24, color: c.accent),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.matchupS.copyWith(color: c.text)),
                            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyS.copyWith(color: c.dim)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: tv.playing ? 'Pause' : 'Play',
                onPressed: tv.playing ? remote.pause : remote.play,
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                icon: Icon(tv.playing ? Ph.pause : Ph.play, size: 24, color: c.text),
              ),
              const SizedBox(width: 8),
            ]),
          );
        },
      );
}

/// Home header button "Watch on another device": opens the TV picker. Accent while a TV is connected.
class CastButton extends StatelessWidget {
  final RemoteControl remote;
  final VoidCallback onPressed;
  const CastButton({super.key, required this.remote, required this.onPressed});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: remote,
        builder: (context, _) {
          final on = remote.active && (remote.status == RemoteStatus.direct || remote.status == RemoteStatus.relay);
          return IconButton(
            tooltip: on ? 'Connected to ${remote.targetName}' : 'Watch on another device',
            isSelected: on,
            onPressed: onPressed,
            icon: Icon(Ph.cast, size: 24, color: on ? context.c.accent : context.c.dim),
          );
        },
      );
}

/// The TVs this phone found on the Wi-Fi (direct path), for the Home chip.
List<RemoteReceiver> wifiTvs(RemoteControl remote) => [for (final r in remote.receivers) if (r.reach == ReceiverReach.wifi) r];

/// A small Home chip when a Watchy TV is on this Wi-Fi and no TV is picked yet: "Living Room TV
/// available". Tapping opens the picker; the close button hides it ([onDismiss]).
class TvAvailableChip extends StatelessWidget {
  final RemoteControl remote;
  final VoidCallback onOpen, onDismiss;
  const TvAvailableChip({super.key, required this.remote, required this.onOpen, required this.onDismiss});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: remote,
        builder: (context, _) {
          final tvs = wifiTvs(remote);
          if (tvs.isEmpty || remote.active) return const SizedBox.shrink();
          final c = context.c, t = context.type;
          final name = tvs.first.name.trim().isEmpty ? 'A Watchy TV' : tvs.first.name.trim();
          final label = tvs.length == 1 ? '$name available' : '${tvs.length} TVs available';
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Material(
                color: c.surface,
                shape: StadiumBorder(side: BorderSide(color: c.stroke)),
                clipBehavior: Clip.antiAlias,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                    child: Semantics(
                      button: true,
                      label: '$label. Open Watch on',
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: onOpen,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Ph.device, size: 16, color: c.accent),
                            const SizedBox(width: 8),
                            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelS.copyWith(color: c.text))),
                          ]),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss',
                    onPressed: onDismiss,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                    icon: Icon(Ph.close, size: 16, color: c.dim),
                  ),
                ]),
              ),
            ),
          );
        },
      );
}
