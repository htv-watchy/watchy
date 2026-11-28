import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'desktop_menu.dart' show WindowChrome;

/// Windows: F11 and Alt+Enter toggle full screen anywhere in the app (the player also takes F, like on
/// macOS). The title bar colours go through [WindowChrome]. Elsewhere it returns [child] unchanged.
class DesktopWindow extends StatelessWidget {
  final Widget child;
  /// Toggles full screen; tests swap it.
  final VoidCallback? onFullscreen;
  const DesktopWindow({super.key, required this.child, this.onFullscreen});

  @override
  Widget build(BuildContext context) {
    if (onFullscreen == null && (kIsWeb || defaultTargetPlatform != TargetPlatform.windows)) return child;
    final toggle = onFullscreen ?? WindowChrome.toggleFullScreen;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f11): toggle,
        const SingleActivator(LogicalKeyboardKey.enter, alt: true): toggle,
      },
      child: child,
    );
  }
}
