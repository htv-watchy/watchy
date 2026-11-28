import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The Linux runner's window channel (linux/runner/my_application.cc).
const linuxWindowChannel = MethodChannel('tech.fenna.watchy/window');

/// Keeps the Linux title bar (GTK header bar) in the Ice colours of the app's current
/// appearance, so switching Light/Dark in Settings or in the system repaints it too.
/// Anywhere but Linux it only returns [child].
class LinuxTitleBar extends StatefulWidget {
  final Brightness brightness;
  final Widget child;
  /// Tests pass their own; defaults to whether this is the Linux desktop app.
  final bool? enabled;
  const LinuxTitleBar({super.key, required this.brightness, required this.child, this.enabled});

  @override
  State<LinuxTitleBar> createState() => _LinuxTitleBarState();
}

class _LinuxTitleBarState extends State<LinuxTitleBar> {
  Brightness? _sent;

  bool get _on => widget.enabled ?? (!kIsWeb && Platform.isLinux);

  void _sync() {
    if (!_on || _sent == widget.brightness) return;
    _sent = widget.brightness;
    // An older runner without the channel is fine: the title bar just stays dark.
    linuxWindowChannel.invokeMethod<void>('setDark', widget.brightness == Brightness.dark).catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    _sync();
    return widget.child;
  }
}
