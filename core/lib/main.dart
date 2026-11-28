import 'dart:async';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'guide.dart';
import 'home.dart';
import 'models.dart';
import 'nav.dart';
import 'player.dart';
import 'settings.dart';
import 'setup.dart';
import 'updater.dart';
import 'icons.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  appearance.value = AppearanceSetting.read(prefs);
  final api = await Api.load(prefs);
  runApp(WatchyApp(api));
}

class WatchyApp extends StatefulWidget {
  final Api api;
  const WatchyApp(this.api, {super.key});
  @override
  State<WatchyApp> createState() => _WatchyAppState();
}

class _WatchyAppState extends State<WatchyApp> {
  late bool _ready = widget.api.signedIn;
  String? _setupError;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Appearance>(
        valueListenable: appearance,
        builder: (context, mode, _) => MaterialApp(
          title: 'Watchy',
          debugShowCheckedModeBanner: false,
          theme: watchyTheme(Brightness.light),
          darkTheme: watchyTheme(Brightness.dark),
          themeMode: mode.mode,
          // copyWith(extensions:) replaces them all, so keep the palette next to the width-based type roles.
          builder: (context, child) => Theme(data: Theme.of(context).copyWith(extensions: [WatchyType.forWidth(MediaQuery.sizeOf(context).width), WatchyColors.of(context)]), child: child!),
          home: _ready
              ? Shell(api: widget.api, onSignOut: (e) => setState(() { widget.api.signOut(); _setupError = e; _ready = false; }))
              : SetupScreen(api: widget.api, error: _setupError, onDone: () => setState(() => _ready = true)),
        ),
      );
}

class Shell extends StatefulWidget {
  final Api api;
  final ValueChanged<String?> onSignOut;
  const Shell({super.key, required this.api, required this.onSignOut});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _tab = 0;
  List<Channel>? _channels;
  List<Programme> _guide = const [];
  String? _error;
  Timer? _refresh, _tick, _updates;
  Update? _update;

  @override
  void initState() {
    super.initState();
    _load();
    // Re-check the saved login on every launch: removed accounts are signed out,
    // a rotated key is picked up. Offline is fine: keep the key we have.
    widget.api.refresh().catchError((Object e) { if (e is AuthException && mounted) widget.onSignOut(e.message); });
    _checkUpdate();
    _updates = Timer.periodic(const Duration(hours: 6), (_) => _checkUpdate());
    _refresh = Timer.periodic(const Duration(minutes: 2), (_) => _load());
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _tick?.cancel();
    _updates?.cancel();
    super.dispose();
  }

  void _checkUpdate() => Updater.check().then((u) { if (mounted && u != null) setState(() => _update = u); });

  Future<void> _load() async {
    try {
      final ch = await widget.api.channels();
      List<Programme>? g;
      try { g = await widget.api.guide(); } catch (_) {}
      if (!mounted) return;
      setState(() { _channels = ch; _guide = g ?? _guide; _error = null; });
    } on AuthException catch (e) {
      if (mounted) widget.onSignOut(e.message);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() { _channels ??= const []; _error = e.message; });
    }
  }

  void _play(Channel c) {
    final games = buildGames(_channels ?? const [], _guide);
    final queue = [for (final g in games) ...g.feeds];
    Navigator.of(context).push(PageRouteBuilder(
      pageBuilder: (_, __, ___) => PlayerScreen(api: widget.api, onSignOut: widget.onSignOut, queue: queue, index: queue.indexWhere((x) => x.id == c.id).clamp(0, queue.length - 1)),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget tab(String label, int i) {
      final sel = (_tab == 1 ? 1 : 0) == i; // Settings (2) is a dialog on desktop: show Home
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: TextButton(
          onPressed: () => setState(() => _tab = i),
          style: TextButton.styleFrom(
            backgroundColor: sel ? c.surfaceHi : Colors.transparent,
            foregroundColor: sel ? c.text : c.dim,
            shape: const StadiumBorder(),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            textStyle: context.type.label,
          ),
          child: Text(label),
        ),
      );
    }

    final live = (_channels == null) ? null : buildGames(_channels!, _guide);
    final form = FormFactor.of(context);
    if (form.touch) return _touchShell(form, live);
    return Scaffold(
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(36, 22, 36, 10),
          child: Row(children: [
            const Wordmark(size: 28),
            const SizedBox(width: 32),
            tab('Home', 0),
            tab('Guide', 1),
            const Spacer(),
            if (_update != null)
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: FilledButton.icon(
                  onPressed: () => installUpdate(context, _update!),
                  style: FilledButton.styleFrom(backgroundColor: c.accent, foregroundColor: c.onAccent),
                  icon: const Icon(Ph.update, size: 20),
                  label: Text('Update to ${_update!.version}'),
                ),
              ),
            if (_error != null) Padding(padding: const EdgeInsets.only(right: 16), child: Text(_error!, style: context.type.bodyS.copyWith(color: c.error))),
            Text(fmtTime(DateTime.now()), style: context.type.body.copyWith(color: c.dim)),
            const SizedBox(width: 8),
            IconButton(tooltip: 'Refresh', onPressed: _load, icon: Icon(Ph.retry, color: c.dim, size: 20)),
            IconButton(tooltip: 'Settings', onPressed: () => showSettings(context, widget.api.prefs), icon: Icon(Ph.settings, color: c.dim, size: 20)),
            IconButton(tooltip: 'Sign out', onPressed: () => widget.onSignOut(null), icon: Icon(Ph.signOut, color: c.dim, size: 20)),
          ]),
        ),
        Expanded(
          child: live == null
              ? Center(child: CircularProgressIndicator(color: c.accent))
              : _tab == 1
                  ? GuideView(channels: _channels!, programmes: _guide, onPlay: _play)
                  : HomeView(games: live, error: _error, onPlay: _play),
        ),
      ]),
    );
  }

  /// Phone and tablet: wordmark header, Home / Guide / Settings in the bottom nav, pull to refresh.
  /// The phone Settings tab has its own title instead of the header (Figma `20:466`).
  Widget _touchShell(FormFactor form, List<Game>? live) {
    final c = context.c;
    final settings = _tab == 2;
    final body = settings
        ? SettingsView(prefs: widget.api.prefs, username: widget.api.username, onSignOut: () => widget.onSignOut(null))
        : live == null
            ? Center(child: CircularProgressIndicator(color: c.accent))
            : RefreshIndicator(
                onRefresh: _load,
                color: c.accent,
                backgroundColor: c.surface,
                notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
                child: _tab == 1 ? GuideView(channels: _channels!, programmes: _guide, onPlay: _play) : HomeView(games: live, error: _error, onPlay: _play, prefs: widget.api.prefs),
              );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!(settings && form == FormFactor.phone))
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 6),
              child: Row(children: [
                const Wordmark(size: 26),
                const Spacer(),
                if (_error != null && !settings) Flexible(child: Text(_error!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.type.bodyS.copyWith(color: c.error))),
                // Desktop windows narrower than 1100 get this layout too: a mouse can't pull to refresh,
                // so they keep the Refresh button. iOS and Android never have an update.
                if (updaterSupported() && !settings) IconButton(tooltip: 'Refresh', onPressed: _load, icon: Icon(Ph.retry, color: c.dim, size: 24)),
                if (_update != null)
                  IconButton(tooltip: 'Update to ${_update!.version}', onPressed: () => installUpdate(context, _update!), icon: Icon(Ph.update, color: c.accent, size: 24)),
              ]),
            ),
          Expanded(child: body),
        ]),
      ),
      bottomNavigationBar: BottomNav(selected: _tab, onSelect: (i) => setState(() => _tab = i)),
    );
  }
}
