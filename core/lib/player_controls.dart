import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'assets.dart';
import 'icons.dart';
import 'models.dart';
import 'streams.dart';
import 'ui.dart';

/// Phones and tablets get the touch player (tap toggles controls); desktop keeps keys, hover and tap-to-pause.
bool touchPlatform([String? os]) =>
    const {'ios', 'android'}.contains(os ?? Platform.operatingSystem);

/// Playback within this distance of the end of the seekable window counts as live.
const liveSlack = Duration(seconds: 10);

/// True when playback is at the live edge, or the stream has no seekable window yet.
bool atLiveEdge(Duration position, Duration duration) =>
    duration <= Duration.zero || duration - position < liveSlack;

/// Where a ±[seconds] jump lands, kept inside the seekable window.
Duration seekTarget(Duration position, Duration duration, int seconds) {
  final t = position + Duration(seconds: seconds);
  if (t < Duration.zero) return Duration.zero;
  return duration > Duration.zero && t > duration ? duration : t;
}

/// "Home feed" / "Away feed" under a broadcast chip, or nothing for other feeds.
String? feedLabel(Channel c) => switch (feedRole(c)) {
      Role.home => 'Home feed',
      Role.away => 'Away feed',
      Role.other => null
    };

/// Touch controls drawn over the video on phones and tablets (Figma `21:500`, always Dark).
/// Stateless: the player owns playback and visibility; every tap reports back through a callback.
class PhonePlayerControls extends StatelessWidget {
  final Channel channel;
  final int index, count;

  /// Broadcasts of the same game, shown as chips when there is more than one.
  final List<Channel> feeds;
  final String? error;
  final bool ready, playing;
  final Duration position, duration;
  final VoidCallback onBack,
      onPlayPause,
      onBack10,
      onForward10,
      onLive,
      onOptions,
      onRetry;
  final ValueChanged<Duration> onSeek;
  final ValueChanged<Channel> onFeed;

  /// "Watch on…" (play this broadcast on a TV); null hides the button.
  final VoidCallback? onCast;

  const PhonePlayerControls({
    super.key,
    required this.channel,
    required this.index,
    required this.count,
    required this.feeds,
    this.error,
    required this.ready,
    required this.playing,
    required this.position,
    required this.duration,
    required this.onBack,
    required this.onPlayPause,
    required this.onBack10,
    required this.onForward10,
    required this.onLive,
    required this.onOptions,
    required this.onRetry,
    required this.onSeek,
    required this.onFeed,
    this.onCast,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final live = atLiveEdge(position, duration);
    return Stack(fit: StackFit.expand, children: [
      // Dim the picture while controls show, darker at the top and bottom edges.
      const IgnorePointer(child: ColoredBox(color: Color(0x4D000000))),
      const IgnorePointer(
          child: DecoratedBox(
              decoration: BoxDecoration(
                  gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      stops: [
            0,
            .38,
            .66,
            1
          ],
                      colors: [
            Color(0xB3000000),
            Color(0x00000000),
            Color(0x00000000),
            Color(0xB3000000)
          ])))),
      SafeArea(
        minimum: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(children: [
          // Top bar: back, title, player options.
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _RoundButton(
                icon: Ph.back,
                tooltip: 'Back',
                size: 44,
                iconSize: 24,
                onTap: onBack,
                plain: true),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 2),
                    const LiveBadge(true),
                    const SizedBox(height: 4),
                    Text(matchupName(channel.away, channel.home, channel.game,
                            long: MediaQuery.sizeOf(context).shortestSide >= 600),
                        style: context.type.title3.copyWith(color: c.text),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    Text(
                        error ??
                            (count > 1
                                ? '${channel.provider}  ·  ${index + 1}/$count'
                                : channel.provider),
                        style: context.type.bodyS
                            .copyWith(color: error != null ? c.error : c.dim),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis),
                  ]),
            ),
            const SizedBox(width: 8),
            if (onCast != null)
              _RoundButton(
                  icon: Ph.cast,
                  tooltip: 'Watch on…',
                  size: 44,
                  iconSize: 24,
                  onTap: onCast,
                  plain: true),
            _RoundButton(
                icon: Ph.playerOptions,
                tooltip: 'Stream format',
                onTap: onOptions,
                plain: true),
          ]),
          // Centre: −10 s, play/pause (or retry after an error), +10 s.
          Expanded(
            child: Center(
              child: error != null
                  ? _RoundButton(
                      icon: Ph.retry,
                      tooltip: 'Retry',
                      size: 56,
                      iconSize: 32,
                      onTap: onRetry)
                  : ready
                      ? Row(mainAxisSize: MainAxisSize.min, children: [
                          _RoundButton(
                              icon: Ph.back10,
                              tooltip: 'Back 10 seconds',
                              onTap: onBack10),
                          const SizedBox(width: 48),
                          _RoundButton(
                              icon: playing ? Ph.pause : Ph.play,
                              tooltip: playing ? 'Pause' : 'Play',
                              size: 56,
                              iconSize: 32,
                              onTap: onPlayPause),
                          const SizedBox(width: 48),
                          _RoundButton(
                              icon: Ph.forward10,
                              tooltip: 'Forward 10 seconds',
                              onTap: live ? null : onForward10),
                        ])
                      : const SizedBox.shrink(),
            ),
          ),
          if (ready && error == null) ...[
            Row(children: [
              Expanded(
                  child: _Scrubber(
                      position: position, duration: duration, onSeek: onSeek)),
              const SizedBox(width: 12),
              _LiveEdge(live: live, onTap: onLive),
            ]),
            const SizedBox(height: 12),
          ],
          if (feeds.length > 1)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final f in feeds) ...[
                    _FeedChip(
                        feed: f,
                        selected: f.id == channel.id,
                        onTap: () => onFeed(f)),
                    if (f != feeds.last) const SizedBox(width: 8),
                  ],
                ]),
              ),
            ),
        ]),
      ),
    ]);
  }
}

/// Circular touch target. [plain] drops the backing disc (top-bar icons).
class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final double size, iconSize;
  final VoidCallback? onTap;
  final bool plain;
  const _RoundButton(
      {required this.icon,
      required this.tooltip,
      this.size = 40,
      this.iconSize = 20,
      required this.onTap,
      this.plain = false});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: onTap != null,
        label: tooltip,
        child: Material(
          color: plain ? Colors.transparent : const Color(0x8C000000),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox.square(
                dimension: size,
                child: Icon(icon,
                    size: iconSize, color: onTap == null ? c.faint : c.text)),
          ),
        ),
      ),
    );
  }
}

/// Seek bar over the stream's seekable window; full at the live edge.
class _Scrubber extends StatelessWidget {
  final Duration position, duration;
  final ValueChanged<Duration> onSeek;
  const _Scrubber(
      {required this.position, required this.duration, required this.onSeek});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final total = duration.inMilliseconds;
    final seekable = total > 0;
    final v =
        seekable ? (position.inMilliseconds / total).clamp(0.0, 1.0) : 1.0;
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 4,
        activeTrackColor: c.accent,
        inactiveTrackColor: c.text.withValues(alpha: .24),
        disabledActiveTrackColor: c.accent,
        disabledInactiveTrackColor: c.text.withValues(alpha: .24),
        thumbColor: c.accent,
        disabledThumbColor: c.accent,
        overlayColor: c.accent.withValues(alpha: .2),
        thumbShape: const RoundSliderThumbShape(
            enabledThumbRadius: 7, disabledThumbRadius: 7),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
        trackShape: const RoundedRectSliderTrackShape(),
      ),
      child: Slider(
        value: v,
        semanticFormatterCallback: (_) => atLiveEdge(position, duration)
            ? 'Live'
            : '${(duration - position).inSeconds} seconds behind live',
        onChanged: seekable
            ? (x) => onSeek(Duration(milliseconds: (x * total).round()))
            : null,
      ),
    );
  }
}

/// Red dot + LIVE at the live edge; grey and tappable (jump to live) when behind.
class _LiveEdge extends StatelessWidget {
  final bool live;
  final VoidCallback onTap;
  const _LiveEdge({required this.live, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Semantics(
      button: !live,
      label: live ? 'At live edge' : 'Go to live',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: live ? null : onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                    shape: BoxShape.circle, color: live ? c.live : c.faint)),
            const SizedBox(width: 6),
            Text('LIVE',
                style:
                    context.type.badge.copyWith(color: live ? c.text : c.dim)),
          ]),
        ),
      ),
    );
  }
}

/// Broadcast chip: provider avatar, name, home/away label; the playing one is raised and underlined.
class _FeedChip extends StatelessWidget {
  final Channel feed;
  final bool selected;
  final VoidCallback onTap;
  const _FeedChip(
      {required this.feed, required this.selected, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final sub = feedLabel(feed);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: (selected ? c.surfaceHi : c.surface).withValues(alpha: .85),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: selected ? c.strokeStrong : c.stroke)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 14, 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                ProviderAvatar(feed.provider, size: 32),
                const SizedBox(width: 10),
                Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(feed.provider,
                          style: context.type.labelS.copyWith(color: c.text)),
                      if (sub != null)
                        Text(sub,
                            style: context.type.caption
                                .copyWith(color: c.dim, height: 1.2)),
                      const SizedBox(height: 3),
                      Container(
                          width: 24,
                          height: 3,
                          decoration: BoxDecoration(
                              color: selected ? c.accent : Colors.transparent,
                              borderRadius: BorderRadius.circular(2))),
                    ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Player options sheet: Stream format (same setting as Settings → Playback).
Future<StreamFormat?> showStreamFormatSheet(
        BuildContext context, StreamFormat current) =>
    showModalBottomSheet<StreamFormat>(
      context: context,
      backgroundColor: WatchyColors.dark.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => AlwaysDark(
        child: Builder(builder: (context) {
          final c = context.c;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Text('STREAM FORMAT',
                            style: context.type.overline
                                .copyWith(color: c.faint))),
                    for (final f in StreamFormat.values)
                      ListTile(
                        selected: f == current,
                        title: Text(f.label,
                            style: context.type.label.copyWith(color: c.text)),
                        subtitle: Text(f.hint,
                            style: context.type.bodyS.copyWith(color: c.dim)),
                        trailing: f == current
                            ? Icon(Ph.done, color: c.accent, size: 20)
                            : null,
                        onTap: () => Navigator.of(context).pop(f),
                      ),
                  ]),
            ),
          );
        }),
      ),
    );
