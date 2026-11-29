import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'settings.dart' show accountUrl;

/// Desktop commands: the macOS menu bar and the Cmd shortcuts (Ctrl on Windows and Linux).
///   Cmd 1 Home · Cmd 2 Guide · Cmd R Refresh · Cmd , Settings · Ctrl Cmd F full screen (macOS menu)
/// The signed-in Shell publishes its commands in [desktopActions]; signed out, the menu keeps only
/// the app and window items.

bool get _mac => defaultTargetPlatform == TargetPlatform.macOS;
bool get _linux => defaultTargetPlatform == TargetPlatform.linux;

/// "⌘R" on macOS, "Ctrl+R" elsewhere: for tooltips.
String shortcutLabel(String key) => _mac ? '⌘$key' : 'Ctrl+$key';

SingleActivator _cmd(LogicalKeyboardKey k) => SingleActivator(k, meta: _mac, control: !_mac);

class DesktopActions {
  final VoidCallback home, guide, refresh, settings, signOut;
  final VoidCallback? update;
  const DesktopActions({required this.home, required this.guide, required this.refresh, required this.settings, required this.signOut, this.update});

  DesktopActions copyWith({VoidCallback? settings}) =>
      DesktopActions(home: home, guide: guide, refresh: refresh, settings: settings ?? this.settings, signOut: signOut, update: update);

  Map<ShortcutActivator, VoidCallback> get shortcuts => {
        _cmd(LogicalKeyboardKey.digit1): home,
        _cmd(LogicalKeyboardKey.digit2): guide,
        _cmd(LogicalKeyboardKey.keyR): refresh,
        _cmd(LogicalKeyboardKey.comma): settings,
        if (!_mac) const SingleActivator(LogicalKeyboardKey.f5): refresh, // Windows and Linux habit
      };
}

/// The commands of the signed-in Shell, or null while signed out.
final desktopActions = ValueNotifier<DesktopActions?>(null);

/// Wraps the desktop Shell: publishes [actions] to the menu bar, and on Windows and Linux binds the Ctrl
/// shortcuts (macOS takes them from the menu bar, so they don't fire twice).
class DesktopShortcuts extends StatefulWidget {
  final DesktopActions actions;
  final Widget child;
  const DesktopShortcuts({super.key, required this.actions, required this.child});
  @override
  State<DesktopShortcuts> createState() => _DesktopShortcutsState();
}

class _DesktopShortcutsState extends State<DesktopShortcuts> {
  @override
  void initState() {
    super.initState();
    _publish();
  }

  @override
  void didUpdateWidget(DesktopShortcuts old) {
    super.didUpdateWidget(old);
    _publish();
  }

  // After the frame: the menu bar rebuilds from this notifier.
  void _publish() => WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) desktopActions.value = widget.actions; });

  @override
  void dispose() {
    final mine = desktopActions.value;
    WidgetsBinding.instance.addPostFrameCallback((_) { if (identical(desktopActions.value, mine)) desktopActions.value = null; });
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _mac ? widget.child : CallbackShortcuts(bindings: widget.actions.shortcuts, child: Focus(autofocus: true, child: widget.child));
}

/// The macOS menu bar (Watchy, View, Account, Window). Elsewhere it returns [child] unchanged.
class DesktopMenuBar extends StatelessWidget {
  final Widget child;
  const DesktopMenuBar({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    if (!_mac) return child;
    return ValueListenableBuilder<DesktopActions?>(
      valueListenable: desktopActions,
      builder: (context, a, child) {
        PlatformMenuItem item(String label, VoidCallback? on, [LogicalKeyboardKey? key]) =>
            PlatformMenuItem(label: label, onSelected: on, shortcut: key == null ? null : SingleActivator(key, meta: true));
        bool has(PlatformProvidedMenuItemType t) => PlatformProvidedMenuItem.hasMenu(t);
        PlatformMenuItem? provided(PlatformProvidedMenuItemType t) => has(t) ? PlatformProvidedMenuItem(type: t) : null;
        return PlatformMenuBar(
          menus: [
            PlatformMenu(label: 'Watchy', menus: [
              PlatformMenuItemGroup(members: [if (provided(PlatformProvidedMenuItemType.about) case final m?) m]),
              PlatformMenuItemGroup(members: [
                item('Settings…', a?.settings, LogicalKeyboardKey.comma),
                if (a?.update != null) item('Install Update…', a!.update),
              ]),
              PlatformMenuItemGroup(members: [if (provided(PlatformProvidedMenuItemType.servicesSubmenu) case final m?) m]),
              PlatformMenuItemGroup(members: [
                for (final t in [PlatformProvidedMenuItemType.hide, PlatformProvidedMenuItemType.hideOtherApplications, PlatformProvidedMenuItemType.showAllApplications])
                  if (provided(t) case final m?) m,
              ]),
              PlatformMenuItemGroup(members: [if (provided(PlatformProvidedMenuItemType.quit) case final m?) m]),
            ]),
            PlatformMenu(label: 'View', menus: [
              PlatformMenuItemGroup(members: [
                item('Home', a?.home, LogicalKeyboardKey.digit1),
                item('Guide', a?.guide, LogicalKeyboardKey.digit2),
              ]),
              PlatformMenuItemGroup(members: [item('Refresh', a?.refresh, LogicalKeyboardKey.keyR)]),
              PlatformMenuItemGroup(members: [if (provided(PlatformProvidedMenuItemType.toggleFullScreen) case final m?) m]),
            ]),
            PlatformMenu(label: 'Account', menus: [
              item('Manage Account…', a == null ? null : () => launchUrl(Uri.parse(accountUrl), mode: LaunchMode.externalApplication)),
              item('Sign Out', a?.signOut),
            ]),
            PlatformMenu(label: 'Window', menus: [
              PlatformMenuItemGroup(members: [
                for (final t in [PlatformProvidedMenuItemType.minimizeWindow, PlatformProvidedMenuItemType.zoomWindow])
                  if (provided(t) case final m?) m,
              ]),
              PlatformMenuItemGroup(members: [if (provided(PlatformProvidedMenuItemType.arrangeWindowsInFront) case final m?) m]),
            ]),
          ],
          child: child!,
        );
      },
      child: child,
    );
  }
}

/// macOS, Windows and Linux window chrome (`watchy/window` channel in `macos/Runner/MainFlutterWindow.swift`,
/// `windows/runner/flutter_window.cpp` and `linux/runner/my_application.cc`, where it paints the GTK header bar):
/// the title bar takes the app background (on macOS the traffic lights sit on the page), and the player can go
/// full screen.
/// No-ops on other platforms and in tests.
class WindowChrome {
  static const _ch = MethodChannel('watchy/window');
  static Color? _app;

  static Future<void> _call(String method, [Object? args]) async {
    if (kIsWeb || !(_mac || _linux || defaultTargetPlatform == TargetPlatform.windows)) return;
    try {
      await _ch.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Not this runner (tests, older builds).
    } on PlatformException {
      // Best effort.
    }
  }

  /// Title bar colour for the app pages ([dark] picks the traffic-light and text appearance).
  static Future<void> appTitleBar(Color c, {required bool dark}) async {
    if (c == _app) return;
    _app = c;
    return _call('setTitleBar', {'color': c.toARGB32(), 'dark': dark});
  }

  /// The player's black title bar while it is open; [restore] goes back to the app's.
  static Future<void> playerTitleBar() => _call('setTitleBar', {'color': 0xFF000000, 'dark': true});
  static Future<void> restoreTitleBar() async {
    final c = _app;
    if (c != null) await _call('setTitleBar', {'color': c.toARGB32(), 'dark': c.computeLuminance() < .5});
  }

  static Future<void> toggleFullScreen() => _call('toggleFullScreen');
}
