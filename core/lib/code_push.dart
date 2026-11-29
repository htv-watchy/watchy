import 'dart:io';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// "Watchy 2.7.0", or "Watchy 2.7.0 · patch 3" once a code push patch is running.
String versionLabel(String version, int? patch) => patch == null ? 'Watchy $version' : 'Watchy $version · patch $patch';

/// The code push state of the running phone app: the patch number and whether a newer one waits for a restart.
class CodePushState {
  final int? patch;
  final bool restartToUpdate;
  const CodePushState({this.patch, this.restartToUpdate = false});
  static const none = CodePushState();
}

/// Reads the Shorebird patch state. Phones only: other platforms never build the updater.
/// Any failure gives [CodePushState.none]. [os] and [updater] are for tests.
Future<CodePushState> readCodePush({String? os, ShorebirdUpdater Function()? updater}) async {
  final platform = os ?? Platform.operatingSystem;
  if (platform != 'android' && platform != 'ios') return CodePushState.none;
  try {
    final u = (updater ?? ShorebirdUpdater.new)();
    if (!u.isAvailable) return CodePushState.none;
    final patch = await u.readCurrentPatch();
    final status = await u.checkForUpdate();
    return CodePushState(patch: patch?.number, restartToUpdate: status == UpdateStatus.restartRequired);
  } catch (_) {
    return CodePushState.none;
  }
}
