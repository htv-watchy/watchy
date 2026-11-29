import 'dart:async';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'api.dart';
import 'assets.dart';
import 'desktop.dart';
import 'desktop_menu.dart';
import 'models.dart';
import 'player_controls.dart';
import 'streams.dart';
import 'icons.dart';
import 'ui.dart';

/// Full-window live player. Desktop (Figma 14:767): Up/Down switch streams, Space pauses, F full screen
/// (macOS), Esc goes back.
/// Phone and tablet: landscape, tap shows or hides the controls ([PhonePlayerControls]).
class PlayerScreen extends StatefulWidget {
  final Api api;
  final ValueChanged<String?> onSignOut;
  final List<Channel> queue;
  final int index;
  /// Touch layout; defaults to iOS and Android.
  final bool? touch;
  /// "Watch on…" for the broadcast on screen (touch layout); null hides the button.
  final ValueChanged<Channel>? onCast;
  const PlayerScreen({super.key, required this.api, required this.onSignOut, required this.queue, required this.index, this.touch, this.onCast});
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late int _i = widget.index;
  late final Player _player = Player(configuration: const PlayerConfiguration(title: 'Watchy'));
  late final VideoController _video = VideoController(_player);
  final _subs = <StreamSubscription>[];
  String? _error;
  bool _osd = true, _buffering = true, _playing = false, _started = false;
  Timer? _hide;
  late final bool _touch = widget.touch ?? touchPlatform();
  Duration _pos = Duration.zero, _dur = Duration.zero;
  bool _locked = false;

  // Auto-recovery: the server's HLS muxer restarts when an upstream mirror hiccups
  // (same URL, back within ~1–2 s). Retry quietly instead of showing an error.
  static const _backoff = [0, 1000, 2000, 4000, 5000];
  static const _window = Duration(seconds: 60), _stableAfter = Duration(seconds: 10);
  int _attempt = 0;
  DateTime? _retryStart;
  Timer? _retry, _stable;
  final _focus = FocusNode();

  // Stream format (MPEG-TS or fMP4) for the current channel; see streams.dart.
  static const _startWindow = Duration(seconds: 10);
  StreamFormat _format = StreamFormat.fmp4;
  bool _auto = true, _fallbackUsed = false, _probing = false, _authTried = false;
  DateTime? _startedAt;
  int _gen = 0;
  late final String _secretAtOpen = widget.api.secret;

  Channel get _ch => widget.queue[_i];

  /// The channel's URL for the current format, with the current key (it may have been
  /// refreshed by a re-auth since the queue was built).
  String get _url {
    final now = widget.api.secret;
    final ts = _secretAtOpen.isNotEmpty && now.isNotEmpty && now != _secretAtOpen ? _ch.url.replaceFirst('/$_secretAtOpen/', '/$now/') : _ch.url;
    return streamUrl(ts, _format, now);
  }

  static const _unavailable = 'Stream unavailable';
  /// Desktop retries with Enter; touch shows a Retry button instead of the hint.
  String? get _errorText => _error == _unavailable && !_touch ? '$_unavailable · press Enter to retry' : _error;

  void _log(String m) { if (kDebugMode) debugPrint('watchy: $m'); }

  @override
  void initState() {
    super.initState();
    if (!_touch) WindowChrome.playerTitleBar();
    _subs.addAll([
      _player.stream.buffering.listen((v) { if (mounted) setState(() => _buffering = v); }),
      _player.stream.playing.listen((v) { if (mounted) setState(() => _playing = v); }),
      // Picture on screen: playback works, so drop any earlier (recoverable) error.
      _player.stream.width.listen((w) { if (mounted && (w ?? 0) > 0) _markStarted(); }),
      _player.stream.position.listen((p) { if (mounted && p > Duration.zero && !_started) _markStarted(); }),
      // Reset the retry budget after 10 s of steady playback.
      _player.stream.playing.listen((v) {
        _stable?.cancel();
        if (v) _stable = Timer(_stableAfter, () { _attempt = 0; _retryStart = null; _authTried = false; });
      }),
      // mpv also reports minor errors mid-play; only act when playback has actually stalled.
      _player.stream.error.listen((e) { if (!_started || !_playing || _buffering) _onFailure('error: $e'); }),
      // A live stream never ends on its own: the source dropped.
      _player.stream.completed.listen((done) { if (done) _onFailure('source ended'); }),
      if (_touch) ...[
        _player.stream.position.listen((p) {
          // Rebuild only while the scrubber is on screen.
          if (mounted && _osd) { setState(() => _pos = p); } else { _pos = p; }
        }),
        _player.stream.duration.listen((d) { if (mounted) setState(() => _dur = d); }),
      ],
    ]);
    if (_touch) SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _tune();
  }

  void _markStarted() {
    final first = !_started;
    setState(() { _started = true; _error = null; });
    if (!first) return;
    _startedAt = DateTime.now();
    if (_auto) Streams.remember(channelKey(_ch.url), _format);
    _log('playing ${channelKey(_ch.url)} as ${_format.label}');
  }

  /// mpv only reports a failure as text, so ask the server what's wrong with the
  /// manifest before deciding: re-auth (401/403 only), switch format, or just retry.
  void _onFailure(String reason) {
    if (!mounted || _retry?.isActive == true || _error != null || _probing) return;
    final early = !_started || (_startedAt != null && DateTime.now().difference(_startedAt!) < _startWindow);
    final tsAuto = _auto && !_fallbackUsed && _format == StreamFormat.ts;
    if (!early && !tsAuto) { _scheduleRetry(reason); return; }
    _classify(reason, early);
  }

  Future<void> _classify(String reason, bool early) async {
    final gen = _gen;
    _probing = true;
    int? code;
    try { code = (await http.get(Uri.parse(_url)).timeout(const Duration(seconds: 8))).statusCode; } catch (_) {}
    _probing = false;
    if (!mounted || gen != _gen) return;
    if (code == 401 || code == 403) { _reauth(reason); return; }
    final badManifest = code == 404 || (code != null && code >= 500);
    if (_auto && !_fallbackUsed &&
        ((code == 404 && _format == StreamFormat.ts) || (!_started && badManifest) || (early && code == 200))) {
      _fallBack(code == 200 ? reason : 'http $code');
      return;
    }
    // Forced MPEG-TS: index.m3u8 404s while the source has more than one audio track
    // (not an auth problem). Two quick retries first: a muxer restart also 404s briefly.
    if (!_auto && _format == StreamFormat.ts && code == 404 && !_started && _attempt >= 2) {
      _retry?.cancel();
      setState(() { _error = "This channel isn't available in MPEG-TS · try Auto or fMP4 in Settings → Playback"; _buffering = false; });
      return;
    }
    _scheduleRetry(reason);
  }

  /// Switch once to the other format. Counts as one of the retry attempts.
  void _fallBack(String why) {
    final from = _format;
    _format = _format.other;
    _fallbackUsed = true;
    _retryStart ??= DateTime.now();
    _attempt++;
    _log('format fallback ${from.label} -> ${_format.label} for ${channelKey(_ch.url)} (${why.split('\n').first.replaceAll(RegExp(r'https?://\S+'), '<url>')})');
    setState(() { _started = false; _buffering = true; });
    _player.open(Media(_url));
  }

  /// 401/403 on the stream: the existing /auth/key path, once per stable session.
  Future<void> _reauth(String reason) async {
    if (_authTried) { setState(() { _error = _unavailable; _buffering = false; }); return; }
    _authTried = true;
    final gen = _gen;
    try {
      await widget.api.refresh();
    } on AuthException catch (e) {
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.onSignOut(e.message);
      return;
    } catch (_) { /* offline: keep the key and retry */ }
    if (mounted && gen == _gen) _scheduleRetry(reason);
  }

  void _scheduleRetry(String reason) {
    if (!mounted || _retry?.isActive == true || _error != null) return;
    _stable?.cancel();
    final now = DateTime.now();
    _retryStart ??= now;
    if (now.difference(_retryStart!) > _window) {
      setState(() { _error = _unavailable; _buffering = false; });
      return;
    }
    final wait = _backoff[_attempt.clamp(0, _backoff.length - 1)];
    _attempt++;
    debugPrint('watchy: auto-retry #$_attempt in ${wait}ms (${reason.split('\n').first.replaceAll(RegExp(r'https?://\S+'), '<url>')})');
    setState(() => _buffering = true);
    // Same channel, same (currently working) format.
    _retry = Timer(Duration(milliseconds: wait), () { if (mounted) _player.open(Media(_url)); });
  }

  void _resetRetries() { _retry?.cancel(); _stable?.cancel(); _attempt = 0; _retryStart = null; }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Phones play in landscape (Figma 21:500); tablets keep whatever way they are held.
    if (_touch && !_locked && MediaQuery.sizeOf(context).shortestSide < 600) {
      _locked = true;
      SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    }
  }

  @override
  void dispose() {
    if (!_touch) WindowChrome.restoreTitleBar();
    if (_touch) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      if (_locked) SystemChrome.setPreferredOrientations([]);
    }
    _resetRetries();
    _hide?.cancel();
    for (final s in _subs) { s.cancel(); }
    _player.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _tune() async {
    _resetRetries();
    _gen++;
    _authTried = false;
    _probing = false;
    // New channel (or a manual retry): pick the format afresh.
    final (f, why) = Streams.choose(widget.api.prefs, channelKey(_ch.url));
    _format = f;
    _auto = Streams.setting(widget.api.prefs) == StreamFormat.auto;
    _fallbackUsed = false;
    _startedAt = null;
    _log('format ${f.label} for ${channelKey(_ch.url)} ($why)');
    setState(() { _error = null; _started = false; _buffering = true; });
    _showOsd();
    await _player.open(Media(_url));
  }

  void _showOsd() {
    setState(() => _osd = true);
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () { if (mounted) setState(() => _osd = false); });
  }

  void _step(int d) {
    if (widget.queue.length < 2) return;
    _i = (_i + d + widget.queue.length) % widget.queue.length;
    _tune();
  }

  void _togglePause() {
    _player.playOrPause();
    _showOsd();
  }

  /// Touch: a tap on the picture shows the controls, or hides them if they are showing.
  void _toggleOsd() {
    if (!_osd) { _showOsd(); return; }
    _hide?.cancel();
    setState(() => _osd = false);
  }

  void _seek(Duration to) {
    _player.seek(to);
    setState(() => _pos = to);
    _showOsd();
  }

  void _jump(int seconds) => _seek(seekTarget(_pos, _dur, seconds));

  void _pick(Channel c) {
    _i = widget.queue.indexOf(c);
    _tune();
    _focus.requestFocus();
  }

  Future<void> _options() async {
    _hide?.cancel();
    final prefs = widget.api.prefs;
    final f = await showStreamFormatSheet(context, Streams.setting(prefs));
    if (!mounted) return;
    if (f != null && f != Streams.setting(prefs)) {
      await Streams.setSetting(prefs, f);
      if (mounted) _tune();
    } else {
      _showOsd();
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape || k == LogicalKeyboardKey.backspace) { Navigator.of(context).pop(); }
    else if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.pageUp) { _step(-1); }
    else if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.pageDown) { _step(1); }
    else if (k == LogicalKeyboardKey.space) { _togglePause(); }
    // Alt+Enter is left to DesktopWindow (full screen on Windows).
    else if (k == LogicalKeyboardKey.enter && !HardwareKeyboard.instance.isAltPressed) { _error != null ? _tune() : _showOsd(); }
    else if (k == LogicalKeyboardKey.keyF && !_touch) { WindowChrome.toggleFullScreen(); }
    else { return KeyEventResult.ignored; }
    return KeyEventResult.handled;
  }

  @override
  // Video UI is always Dark, whatever the app theme (tokens.md).
  Widget build(BuildContext context) => AlwaysDark(child: Builder(builder: _touch ? _buildTouch : _build));

  Widget _buildTouch(BuildContext context) {
    const d = WatchyColors.dark;
    final ready = _started && _error == null;
    final shown = _osd || _error != null;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _key,
        child: Stack(fit: StackFit.expand, children: [
          Video(controller: _video, controls: NoVideoControls, fill: Colors.black),
          GestureDetector(behavior: HitTestBehavior.opaque, onTap: _toggleOsd),
          if (_error == null && (!ready || _buffering)) IgnorePointer(child: Center(child: CircularProgressIndicator(color: d.text))),
          IgnorePointer(
            ignoring: !shown,
            child: AnimatedOpacity(
              opacity: shown ? 1 : 0,
              duration: const Duration(milliseconds: 250),
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: _toggleOsd,
                child: PhonePlayerControls(
                  channel: _ch,
                  index: _i,
                  count: widget.queue.length,
                  feeds: widget.queue.where((c) => c.game == _ch.game).toList(),
                  error: _errorText,
                  ready: ready,
                  playing: _playing,
                  position: _pos,
                  duration: _dur,
                  onBack: () => Navigator.of(context).pop(),
                  onPlayPause: _togglePause,
                  onBack10: () => _jump(-10),
                  onForward10: () => _jump(10),
                  onLive: () => _seek(_dur),
                  onOptions: _options,
                  onRetry: _tune,
                  onSeek: _seek,
                  onFeed: _pick,
                  onCast: widget.onCast == null ? null : () { _hide?.cancel(); widget.onCast!(_ch); },
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _build(BuildContext context) {
    const d = WatchyColors.dark;
    final ready = _started && _error == null;
    final sameGame = widget.queue.where((c) => c.game == _ch.game).toList();
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _key,
        child: MouseRegion(
          onHover: (_) => _showOsd(),
          cursor: _osd ? SystemMouseCursors.basic : SystemMouseCursors.none,
          child: GestureDetector(
            onTap: _togglePause,
            child: Stack(fit: StackFit.expand, children: [
              Video(controller: _video, controls: NoVideoControls, fill: Colors.black),
              if (_error == null && (!ready || _buffering)) Center(child: CircularProgressIndicator(color: d.text)),
              AnimatedOpacity(
                opacity: _osd || _error != null ? 1 : 0,
                duration: const Duration(milliseconds: 250),
                child: Stack(children: [
                  // Scrims: gray/950 at 85% fading out over the top 240 px and the bottom 180 px.
                  const Positioned(left: 0, right: 0, top: 0, height: 240, child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xD90A0F16), Color(0x000A0F16)]))))),
                  const Positioned(left: 0, right: 0, bottom: 0, height: 180, child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x000A0F16), Color(0xD90A0F16)]))))),
                  Positioned(
                    left: 28, top: 24, right: 28,
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      DesktopIconButton(icon: Ph.back, tooltip: 'Back (Esc)', color: d.text, onTap: () => Navigator.of(context).pop()),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const LiveBadge(true),
                          const SizedBox(height: 8),
                          Text(matchupName(_ch.away, _ch.home, _ch.game, long: true), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.type.title3.copyWith(color: d.text)),
                          const SizedBox(height: 4),
                          Text(_errorText ?? '${_ch.broadcaster}${widget.queue.length > 1 ? '  ·  ${_i + 1}/${widget.queue.length}  ·  ↑↓ change stream' : ''}',
                              style: context.type.body.copyWith(color: _error != null ? d.error : d.text)),
                        ]),
                      ),
                      if (ready) DesktopIconButton(icon: _playing ? Ph.pause : Ph.play, tooltip: _playing ? 'Pause (Space)' : 'Play (Space)', color: d.text, onTap: _togglePause),
                    ]),
                  ),
                  if (sameGame.length > 1)
                    Positioned(
                      left: 28, right: 28, bottom: 24,
                      child: Wrap(spacing: 10, runSpacing: 10, children: [
                        for (final c in sameGame) FeedChip(c, selected: c.id == _ch.id, onTap: () => _pick(c)),
                      ]),
                    ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
