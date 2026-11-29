import 'dart:async';
import 'dart:io' show Platform;
import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'api.dart';
import 'desktop_window.dart';
import 'approve.dart';
import 'desktop_home.dart';
import 'desktop_menu.dart';
import 'auth.dart' show isLinkUrl, linkCode;
import 'guide.dart';
import 'home.dart';
import 'models.dart';
import 'nav.dart';
import 'phone_pager.dart';
import 'player.dart';
import 'player_controls.dart' show touchPlatform;
import 'remote_control.dart';
import 'remote_ui.dart';
import 'settings.dart';
import 'setup.dart';
import 'stats.dart';
import 'stats_view.dart';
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
  /// Incoming `watchy.zuxi.me/link` (and old `key.zuxi.me/link`) links. Phones read them from the OS (app_links); desktop apps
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
          builder: (context, child) {
            final colors = WatchyColors.of(context);
            // The title bar takes the page background, so the window buttons sit on the app.
            WindowChrome.appTitleBar(colors.bg, dark: Theme.of(context).brightness == Brightness.dark);
            return DesktopMenuBar(child: Theme(data: Theme.of(context).copyWith(extensions: [WatchyType.forWidth(MediaQuery.sizeOf(context).width), colors]), child: DesktopWindow(child: child!)));
          },
          home: _ready
              ? Shell(api: widget.api, onSignOut: _signOut)
              : SetupScreen(api: widget.api, error: _setupError, onDone: _signedIn),
        ),
      );
}

class Shell extends StatefulWidget {
  final Api api;
  final ValueChanged<String?> onSignOut;
  /// TV remote control. Defaults to the real one on iOS and Android with a device token; tests pass a fake.
  final RemoteControl? remote;
  const Shell({super.key, required this.api, required this.onSignOut, this.remote});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  // The account's start view: Guide opens on Guide; Home and Schedule (the app has none) open Home.
  late int _tab = widget.api.account.startView == 'guide' ? 1 : 0;
  List<Channel>? _channels;
  List<Programme> _guide = const [];
  List<Preview> _previews = const [];
  String? _error;
  Timer? _refresh, _tick, _updates;
  Update? _update;
  bool _prompted = false, _resumeInstall = false, _tvChipHidden = false;
  /// Desktop Home scrolled past the top: the header turns solid.
  bool _scrolled = false;
  AppLifecycleListener? _life;
  RemoteControl? _remote;
  /// The Stats page: its client, a Refresh signal and (phone) whether its full table is open.
  late final StatsClient _stats = StatsClient(client: widget.api.auth.client, token: () => widget.api.token);
  final _statsReload = ValueNotifier(0);
  bool _statsTable = false;
  /// Phone: the Guide / Home / Stats pages, and whether a nav tap is animating them (its
  /// in-between page changes are ignored so the nav doesn't flicker through Home).
  PageController? _pages;
  bool _paging = false;

  @override
  void initState() {
    super.initState();
    _load();
    // Re-check the saved login on every launch: removed accounts are signed out,
    // a rotated key is picked up. Offline is fine: keep the key we have.
    widget.api.refresh().catchError((Object e) { if (e is AuthException && mounted) widget.onSignOut(e.message); });
    // The account's profile and preferences (name, avatar, favourite team, time format) from the server.
    widget.api.account.addListener(_accountChanged);
    _syncAccount();
    _checkUpdate();
    _updates = Timer.periodic(const Duration(hours: 6), (_) => _checkUpdate());
    _refresh = Timer.periodic(const Duration(minutes: 2), (_) => _load());
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
    // Phones control this account's TVs (watchy/docs/remote-control.md). The relay refusing the
    // token re-checks the sign-in, which signs out when it really ended.
    _remote = widget.remote ??
        (touchPlatform() && widget.api.token != null
            ? RemoteControl.forApi(widget.api, onSignedOut: () => widget.api.refresh().catchError((Object e) { if (e is AuthException && mounted) widget.onSignOut(e.message); }))
            : null);
    _remote?.start().catchError((Object _) {});
    _life = AppLifecycleListener(onResume: () {
      // Settings may have changed in another app while this one was away.
      _syncAccount();
      // The network may have changed while the app was away.
      _remote?.networkChanged();
      // Phones: back from "Install unknown apps" (Android) picks the install up again.
      if (phoneUpdaterSupported() && _resumeInstall && _update != null) _install(_update!);
    });
  }

  void _accountChanged() { if (mounted) setState(() {}); }

  void _syncAccount() => widget.api.account.sync().catchError((Object e) { if (e is AuthException && mounted) widget.onSignOut(e.message); });

  @override
  void dispose() {
    widget.api.account.removeListener(_accountChanged);
    _refresh?.cancel();
    _tick?.cancel();
    _updates?.cancel();
    _life?.dispose();
    _statsReload.dispose();
    _pages?.dispose();
    if (widget.remote == null) _remote?.dispose();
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
    if (_tab == statsTab) _statsReload.value++;
    try {
      // Game descriptions refresh with the guide; a failed call shows none (never throws).
      final pv = widget.api.previews();
      final ch = await widget.api.channels();
      List<Programme>? g;
      try { g = await widget.api.guide(); } catch (_) {}
      final previews = await pv;
      if (!mounted) return;
      setState(() { _channels = ch; _guide = g ?? _guide; _previews = previews; _error = null; });
    } on AuthException catch (e) {
      if (mounted) widget.onSignOut(e.message);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() { _channels ??= const []; _error = e.message; });
    }
  }

  void _play(Channel c) {
    final games = buildGames(_channels ?? const [], _guide, null, _previews);
    final queue = [for (final g in games) ...g.feeds];
    Navigator.of(context).push(PageRouteBuilder(
      pageBuilder: (_, __, ___) => PlayerScreen(api: widget.api, onSignOut: widget.onSignOut, queue: queue, index: queue.indexWhere((x) => x.id == c.id).clamp(0, queue.length - 1), onCast: _remote == null ? null : (c) => _watchOn(c, fromPlayer: true)),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
  }

  /// "Watch on…": pick a TV, open [c] there and show the remote. From the player, the phone's own
  /// playback closes once a TV is picked.
  Future<void> _watchOn(Channel c, {bool fromPlayer = false}) async {
    final remote = _remote;
    if (remote == null) return;
    final tv = await showWatchOnSheet(context, remote, channel: c);
    if (tv == null || !mounted) return;
    if (fromPlayer) Navigator.of(context).pop();
    remote.watch(tv, c);
    _openRemote();
  }

  /// Header button and TV chip: pick a TV, connect, then show the remote.
  Future<void> _pickTv() async {
    final remote = _remote;
    if (remote == null) return;
    final tv = await showWatchOnSheet(context, remote);
    if (tv == null || !mounted) return;
    remote.connect(tv);
    _openRemote();
  }

  void _openRemote() => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RemoteScreen(remote: _remote!)));

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final live = (_channels == null) ? null : buildGames(_channels!, _guide, null, _previews);
    _remote?.games = live ?? const [];
    final form = FormFactor.of(context);
    // A desktop window at 1100 px or narrower gets the tablet layout: it keeps the Ctrl shortcuts,
    // with Settings as its tab.
    if (form.touch) {
      final shell = _touchShell(form, live);
      final settings = form == FormFactor.phone ? _phoneSettings : () => setState(() => _tab = settingsTab);
      return updaterSupported() ? DesktopShortcuts(actions: _desktopActions.copyWith(settings: settings), child: shell) : shell;
    }
    final stats = _tab == statsTab;
    final home = _tab != 1 && !stats; // Settings (2) is a dialog on desktop: show Home
    // Header (website `.topnav`): floats over the Home hero with a fade behind it, solid once the page
    // scrolls and on Guide.
    final solid = !home || _scrolled || live == null || live.isEmpty;
    final header = DesktopHeader(
      home: home,
      stats: stats,
      onStats: () => setState(() => _tab = statsTab),
      solid: solid,
      error: _error,
      updateLabel: _update == null ? null : 'Update to ${_update!.version}',
      onUpdate: () => _install(_update!),
      onHome: () => setState(() { _tab = 0; _scrolled = false; }),
      onGuide: () => setState(() => _tab = 1),
      onRefresh: _load,
      username: widget.api.username,
      account: widget.api.account,
      onSettings: _settings,
      onSignOut: () => widget.onSignOut(null),
    );
    final Widget body = stats
        ? _statsView()
        : live == null
        ? Center(child: CircularProgressIndicator(color: c.accent))
        : _tab == 1
            ? GuideView(channels: _channels!, programmes: _guide, onPlay: _play)
            : NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.metrics.axis == Axis.vertical && n.depth == 0) {
                    final s = n.metrics.pixels > 8;
                    if (s != _scrolled) setState(() => _scrolled = s);
                  }
                  return false;
                },
                child: HomeView(games: live, error: _error, onPlay: _play, prefs: widget.api.prefs),
              );
    return DesktopShortcuts(
      actions: _desktopActions,
      child: Scaffold(
        body: solid && !(home && live != null && live.isNotEmpty)
            ? Column(children: [header, Expanded(child: body)])
            // Home: the hero runs under the header (it leaves the header's height clear at the top).
            : Stack(children: [Positioned.fill(child: body), Positioned(left: 0, right: 0, top: 0, child: header)]),
      ),
    );
  }

  Widget _statsView() => StatsView(
        client: _stats,
        favourite: widget.api.account.favouriteTeam,
        reload: _statsReload,
        onTableChanged: (v) => setState(() => _statsTable = v),
        onSignedOut: widget.onSignOut,
      );

  // Home re-reads the favourite team when the dialog closes.
  void _settings() => showSettings(context, widget.api.prefs, username: widget.api.username, account: widget.api.account, onSignOut: () => widget.onSignOut(null)).then((_) {
        if (mounted) setState(() {});
      });

  /// The desktop commands: the macOS menu bar and the Cmd (Ctrl) shortcuts.
  DesktopActions get _desktopActions => DesktopActions(
        home: () => setState(() { _tab = 0; _scrolled = false; }),
        guide: () => setState(() => _tab = 1),
        refresh: _load,
        settings: _settings,
        signOut: () => widget.onSignOut(null),
        update: _update == null ? null : () => _install(_update!),
      );

  /// Phone and tablet: wordmark header, bottom nav, pull to refresh. Phones get [_phoneShell].
  /// Tablet: Home / Guide / Stats / Settings tabs.
  Widget _touchShell(FormFactor form, List<Game>? live) {
    if (form == FormFactor.phone) return _phoneShell(live);
    final c = context.c;
    final settings = _tab == 2;
    final stats = _tab == statsTab;
    final body = settings
        ? SettingsView(prefs: widget.api.prefs, username: widget.api.username, account: widget.api.account, onSignOut: () => widget.onSignOut(null))
        : stats
        ? _statsView()
        : live == null
            ? Center(child: CircularProgressIndicator(color: c.accent))
            : RefreshIndicator(
                onRefresh: _load,
                color: c.accent,
                backgroundColor: c.surface,
                notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
                child: _tab == 1 ? GuideView(channels: _channels!, programmes: _guide, onPlay: _play) : HomeView(games: live, error: _error, onPlay: _play, prefs: widget.api.prefs, onCast: _remote == null ? null : _watchOn),
              );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // The phone Settings tab and the phone stats table have their own title bars.
          if (!((settings || (stats && _statsTable)) && form == FormFactor.phone))
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 6),
              child: Row(children: [
                const Wordmark(size: 26),
                const Spacer(),
                if (_error != null && !settings && !stats) Flexible(child: Text(_error!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.type.bodyS.copyWith(color: c.error))),
                // Desktop windows narrower than 1100 get this layout too: a mouse can't pull to refresh,
                // so they keep the Refresh button. Sideloaded iOS and Android builds show the update button too.
                if (updaterSupported() && !settings) IconButton(tooltip: 'Refresh', onPressed: _load, icon: Icon(Ph.retry, color: c.dim, size: 24)),
                if (_update != null)
                  IconButton(tooltip: 'Update to ${_update!.version}', onPressed: () => _install(_update!), icon: Icon(Ph.update, color: c.accent, size: 24)),
                if (_remote != null && !settings) CastButton(remote: _remote!, onPressed: _pickTv),
              ]),
            ),
          // A Watchy TV on this Wi-Fi: a dismissible chip on Home.
          if (_remote != null && _tab == 0 && !_tvChipHidden) TvAvailableChip(remote: _remote!, onOpen: _pickTv, onDismiss: () => setState(() => _tvChipHidden = true)),
          Expanded(
            // Builder: the Scaffold's MediaQuery (bottom padding = the floating nav).
            child: Builder(builder: (context) => Stack(children: [
              Positioned.fill(child: body),
              // While a TV is playing: what it shows, on Home, floating above the nav.
              if (_remote != null && _tab == 0)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: MediaQuery.paddingOf(context).bottom + 8,
                  child: ClipRRect(borderRadius: BorderRadius.circular(16), child: RemoteMiniBar(remote: _remote!, onOpen: _openRemote)),
                ),
            ])),
          ),
        ]),
      ),
      // Floating pill: content scrolls behind it (scroll views pad by MediaQuery's bottom padding).
      extendBody: true,
      bottomNavigationBar: BottomNav(selected: _tab, onSelect: (i) => setState(() { _tab = i; _statsTable = false; })),
    );
  }

  /// Page index of a phone tab: Guide 0, Home 1, Stats 2 (Settings, a tablet tab, counts as Home).
  static int _pageOf(int tab) => switch (tab) { guideTab => 0, statsTab => 2, _ => 1 };

  /// Phone nav tap: select now, then slide the pages there.
  Future<void> _goToTab(int tab) async {
    setState(() { _tab = tab; _statsTable = false; });
    final pages = _pages;
    if (pages == null || !pages.hasClients) return;
    _paging = true;
    await pages.animateToPage(_pageOf(tab), duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
    _paging = false;
  }

  /// Phone Settings: a full screen opened from the header gear, with a Back button.
  /// Home re-reads the favourite team when it closes.
  Future<void> _phoneSettings() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (route) {
      final c = route.c;
      return Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: Row(children: [IconButton(tooltip: 'Back', onPressed: () => Navigator.of(route).pop(), icon: Icon(Ph.back, color: c.text, size: 24))]),
            ),
            Expanded(
              child: SettingsView(prefs: widget.api.prefs, username: widget.api.username, account: widget.api.account, onSignOut: () {
                Navigator.of(route).pop();
                widget.onSignOut(null);
              }),
            ),
          ]),
        ),
      );
    }));
    if (mounted) setState(() {});
  }

  /// Phone: wordmark header with Cast and the Settings gear on the right, then Guide / Home / Stats
  /// as pages you swipe between, in step with the bottom nav. Home is the middle page.
  Widget _phoneShell(List<Game>? live) {
    final c = context.c;
    if (_tab == settingsTab) _tab = homeTab; // a tablet tab: the window shrank to phone width
    final stats = _tab == statsTab;
    final page = _pageOf(_tab);
    final pages = _pages ??= PageController(initialPage: page);
    // Back from a tablet-width layout (or any other drift): put the pages on the selected tab.
    if (pages.hasClients && !_paging && pages.page?.round() != page && !pages.position.isScrollingNotifier.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted && pages.hasClients && !_paging) pages.jumpToPage(_pageOf(_tab)); });
    }
    Widget refreshable(Widget child) => live == null
        ? Center(child: CircularProgressIndicator(color: c.accent))
        : RefreshIndicator(
            onRefresh: _load,
            color: c.accent,
            backgroundColor: c.surface,
            notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
            child: child,
          );
    final home = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // A Watchy TV on this Wi-Fi: a dismissible chip on Home.
      if (_remote != null && !_tvChipHidden) TvAvailableChip(remote: _remote!, onOpen: _pickTv, onDismiss: () => setState(() => _tvChipHidden = true)),
      Expanded(child: refreshable(live == null ? const SizedBox() : HomeView(games: live, error: _error, onPlay: _play, prefs: widget.api.prefs, onCast: _remote == null ? null : _watchOn))),
    ]);
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // The phone stats table has its own title bar.
          if (!(stats && _statsTable))
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 6),
              child: Row(children: [
                const Wordmark(size: 26),
                const Spacer(),
                if (_error != null && !stats) Flexible(child: Text(_error!, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.type.bodyS.copyWith(color: c.error))),
                // Desktop windows at phone width can't pull to refresh, so they keep the Refresh button.
                if (updaterSupported()) IconButton(tooltip: 'Refresh', onPressed: _load, icon: Icon(Ph.retry, color: c.dim, size: 24)),
                if (_update != null)
                  IconButton(tooltip: 'Update to ${_update!.version}', onPressed: () => _install(_update!), icon: Icon(Ph.update, color: c.accent, size: 24)),
                if (_remote != null) CastButton(remote: _remote!, onPressed: _pickTv),
                IconButton(key: const ValueKey('settings-gear'), tooltip: 'Settings', onPressed: _phoneSettings, icon: Icon(Ph.settings, color: c.dim, size: 24)),
              ]),
            ),
          Expanded(
            // Builder: the Scaffold's MediaQuery (bottom padding = the floating nav).
            child: Builder(builder: (context) => Stack(children: [
              Positioned.fill(
                child: PhonePager(
                  controller: pages,
                  enabled: !(stats && _statsTable),
                  onPageChanged: (i) {
                    if (_paging) return;
                    setState(() { _tab = phoneNavTabs[i].$3; _statsTable = false; });
                  },
                  pages: [
                    refreshable(live == null ? const SizedBox() : GuideView(channels: _channels!, programmes: _guide, onPlay: _play)),
                    home,
                    _statsView(),
                  ],
                ),
              ),
              // While a TV is playing: what it shows, on Home, floating above the nav.
              if (_remote != null && _tab == homeTab)
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: MediaQuery.paddingOf(context).bottom + 8,
                  child: ClipRRect(borderRadius: BorderRadius.circular(16), child: RemoteMiniBar(remote: _remote!, onOpen: _openRemote)),
                ),
            ])),
          ),
        ]),
      ),
      // Floating pill: content scrolls behind it (scroll views pad by MediaQuery's bottom padding).
      extendBody: true,
      bottomNavigationBar: BottomNav(tabs: phoneNavTabs, selected: _tab, onSelect: _goToTab),
    );
  }
}
