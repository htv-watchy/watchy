import 'dart:async';
import 'dart:io' show Platform;
import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'api.dart';
import 'approve.dart';
import 'auth.dart' show isLinkUrl, linkCode;
import 'guide.dart';
import 'home.dart';
import 'linux_window.dart';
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
  /// Incoming `key.zuxi.me/link` links. Phones read them from the OS (app_links); desktop apps
  /// don't claim the link. Tests pass their own stream.
  final Stream<Uri>? links;
  /// Opens a link the app can't use in the browser. Tests swap it.
  final Future<void> Function(Uri)? openBrowser;
  const WatchyApp(this.api, {super.key, this.links, this.openBrowser});
  @override
  State<WatchyApp> createState() => _WatchyAppState();
}

class _WatchyAppState extends State<WatchyApp> {
  late bool _ready = widget.api.signedIn;
  String? _setupError;
  final _nav = GlobalKey<NavigatorState>();
  StreamSubscription<Uri>? _linkSub;
  String? _pendingCode; // a TV code that arrived before this phone was signed in
  (Uri, DateTime)? _opened; // the last /link URL handed to the browser

  @override
  void initState() {
    super.initState();
    if (widget.links != null) {
      _linkSub = widget.links!.listen(_onLink);
    } else if (!kIsWeb && (Platform.isIOS || Platform.isAndroid)) {
      // uriLinkStream also delivers the link that launched the app.
      _linkSub = AppLinks().uriLinkStream.listen(_onLink, onError: (_) {});
    }
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    super.dispose();
  }

  /// A scanned TV QR code: approve it now, or after signing in.
  void _onLink(Uri uri) {
    final code = linkCode(uri);
    if (code == null) {
      // A claimed /link URL without a usable code: the web page can take the code by hand.
      // Skips the same URL coming straight back, so a browser that hands it to the app can't loop.
      final now = DateTime.now();
      if (isLinkUrl(uri) && !(uri == _opened?.$1 && now.difference(_opened!.$2) < const Duration(seconds: 10))) {
        _opened = (uri, now);
        // In-app browser view (Safari view, Custom Tab): an external browser would hand the verified
        // /link URL straight back to this app.
        final open = widget.openBrowser ?? (u) => launchUrl(u, mode: LaunchMode.inAppBrowserView);
        open(uri).catchError((Object _) {});
      }
      return;
    }
    if (_ready) {
      _approve(code);
    } else {
      _pendingCode = code;
    }
  }

  /// After the next frame, so the navigator exists (cold launch) and SetupScreen has made way for the Shell.
  void _approve(String code) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final nav = _nav.currentState;
      if (nav == null || !mounted) return;
      final r = await nav.push<String>(MaterialPageRoute(builder: (_) => ApproveScreen(api: widget.api, code: code)));
      if (r == ApproveScreen.signOut && mounted) {
        _signOut('Your session ended. Sign in again.');
        _pendingCode = code; // approve after signing in again
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _signOut(String? e) => setState(() { widget.api.signOut(); _setupError = e; _ready = false; });

  void _signedIn() {
    setState(() => _ready = true);
    final code = _pendingCode;
    _pendingCode = null;
    if (code != null) _approve(code);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Appearance>(
        valueListenable: appearance,
        builder: (context, mode, _) => MaterialApp(
          title: 'Watchy',
          navigatorKey: _nav,
          debugShowCheckedModeBanner: false,
          theme: watchyTheme(Brightness.light),
          darkTheme: watchyTheme(Brightness.dark),
          themeMode: mode.mode,
          // copyWith(extensions:) replaces them all, so keep the palette next to the width-based type roles.
          builder: (context, child) => LinuxTitleBar(
            brightness: Theme.of(context).brightness,
            child: Theme(data: Theme.of(context).copyWith(extensions: [WatchyType.forWidth(MediaQuery.sizeOf(context).width), WatchyColors.of(context)]), child: child!),
          ),
          home: _ready
              ? Shell(api: widget.api, onSignOut: _signOut)
              : SetupScreen(api: widget.api, error: _setupError, onDone: _signedIn),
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
  bool _prompted = false, _resumeInstall = false;
  AppLifecycleListener? _life;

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
    // Phones: back from "Install unknown apps" (Android) picks the install up again.
    if (phoneUpdaterSupported()) _life = AppLifecycleListener(onResume: () { if (_resumeInstall && _update != null) _install(_update!); });
  }

  @override
  void dispose() {
    _refresh?.cancel();
    _tick?.cancel();
    _updates?.cancel();
    _life?.dispose();
    super.dispose();
  }

  void _checkUpdate() => Updater.check().then((u) async {
        if (!mounted || u == null) return;
        setState(() => _update = u);
        // Phones ask once per launch; the header's update button stays for later.
        if (phoneUpdaterSupported() && !_prompted) {
          _prompted = true;
          if (await askToUpdate(context, u) && mounted) _install(u);
        }
      });

  Future<void> _install(Update u) async {
    _resumeInstall = false;
    final r = await installUpdate(context, u);
    _resumeInstall = r == needsInstallPermission;
  }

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
                  onPressed: () => _install(_update!),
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
                // so they keep the Refresh button. Sideloaded iOS and Android builds show the update button too.
                if (updaterSupported() && !settings) IconButton(tooltip: 'Refresh', onPressed: _load, icon: Icon(Ph.retry, color: c.dim, size: 24)),
                if (_update != null)
                  IconButton(tooltip: 'Update to ${_update!.version}', onPressed: () => _install(_update!), icon: Icon(Ph.update, color: c.accent, size: 24)),
              ]),
            ),
          Expanded(child: body),
        ]),
      ),
      bottomNavigationBar: BottomNav(selected: _tab, onSelect: (i) => setState(() => _tab = i)),
    );
  }
}
