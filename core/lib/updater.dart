import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'dart:convert';
import 'ui.dart';

/// Self-update from GitHub Releases: Windows runs the new installer silently,
/// macOS swaps in the app from the new DMG, Linux replaces the AppImage, and the
/// .deb/.rpm/pacman packages (their /usr/bin/watchy wrapper sets WATCHY_PACKAGE)
/// reinstall through the system package tool behind pkexec.
/// Phones can't install silently: Android downloads the signed APK and opens the system
/// installer (MainActivity's `tech.fenna.watchy/update` channel); iOS (Ad Hoc) opens the
/// itms-services link to the install page's manifest. Both are off in store builds.
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '0.0.0');
/// Desktop builds update from this repo; the phone app (watchy-mobile defines.json) passes htv-watchy/watchy-mobile.
const _repo = String.fromEnvironment('UPDATE_REPO', defaultValue: 'htv-watchy/watchy-app');

/// `--dart-define=STORE_BUILD=true` for builds meant for a store (the Play AAB): no phone self-update.
const storeBuild = bool.fromEnvironment('STORE_BUILD');

/// The manifest that the GitHub Pages install page serves for the latest signed IPA. watchy-mobile builds the
/// page and this repo's install-page.yml deploys it, so the URL stays the same for phones on 2.6.0 or older.
const iosManifestUrl = String.fromEnvironment('UPDATE_IOS_MANIFEST', defaultValue: 'https://htv-watchy.github.io/watchy-app/manifest.plist');

/// The over-the-air install link iOS opens for [manifest].
Uri iosInstallUri([String manifest = iosManifestUrl]) => Uri.parse('itms-services://?action=download-manifest&url=${Uri.encodeComponent(manifest)}');

class Update {
  final String version, url, name;
  const Update(this.version, this.url, this.name);
}

bool isNewer(String latest, String current) {
  List<int> parts(String v) => v.replaceFirst(RegExp(r'^[vV]'), '').split(RegExp(r'[.-]')).map((e) => int.tryParse(e) ?? 0).toList();
  final a = parts(latest), b = parts(current);
  for (var i = 0; i < (a.length > b.length ? a.length : b.length); i++) {
    final x = i < a.length ? a[i] : 0, y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

/// Whether [os] (default: this device) can self-update at all. Linux also needs `$APPIMAGE` or `$WATCHY_PACKAGE` (see [updateAssetMatcher]).
/// Desktop only: this gates dart:io Process and exit. Phones use [phoneUpdaterSupported].
bool updaterSupported([String? os]) => const {'macos', 'windows', 'linux'}.contains(os ?? Platform.operatingSystem);

/// Whether [os] is a sideloaded phone build (Android APK, iOS Ad Hoc) that checks for updates.
/// [store] builds never do.
bool phoneUpdaterSupported([String? os, bool store = storeBuild]) => !store && const {'android', 'ios'}.contains(os ?? Platform.operatingSystem);

/// Release-asset suffix per Linux package format (a release contract with app.yml).
const _packageAssets = {'deb': '-linux-amd64.deb', 'rpm': '-linux-x86_64.rpm', 'pacman': '-linux-x86_64.pkg.tar.zst'};

/// The release-asset test for an install on [os], or null when that install can't self-update.
/// [appImage] is $APPIMAGE, [package] is $WATCHY_PACKAGE (deb, rpm or pacman). On Linux a known
/// package wins over appImage; an unknown package value falls back to the AppImage rule.
/// On Windows, [portable] is an unzipped portable build (no Inno Setup uninstaller beside the exe):
/// it updates from the portable zip instead of the installer.
bool Function(String name)? updateAssetMatcher(String os, {String? appImage, String? package, bool portable = false, bool store = storeBuild}) {
  if (phoneUpdaterSupported(os, store)) return os == 'android' ? (n) => n.endsWith('-android.apk') : (n) => n.endsWith('-ios.ipa');
  if (!updaterSupported(os)) return null;
  if (os == 'windows') return portable ? (n) => n.endsWith('-windows-x64-portable.zip') : (n) => n.endsWith('-setup.exe');
  if (os == 'macos') return (n) => n.endsWith('.dmg');
  final suffix = _packageAssets[package];
  if (suffix != null) return (n) => n.endsWith(suffix);
  if (appImage != null) return (n) => n.endsWith('-x86_64.AppImage');
  return null; // tar.gz and dev builds
}

/// The privileged command that installs the downloaded package file at [path], or null for an unknown [package].
List<String>? packageInstallCommand(String? package, String path) => switch (package) {
      'deb' => ['pkexec', '/usr/bin/apt-get', 'install', '-y', '--allow-downgrades', path],
      'rpm' => ['pkexec', '/usr/bin/dnf', 'install', '-y', path],
      'pacman' => ['pkexec', '/usr/bin/pacman', '-U', '--noconfirm', path],
      _ => null,
    };

/// The update in a GitHub `releases/latest` body [release] for an install at [current] that
/// takes the assets [wanted] picks, or null. On iOS ([os]) the update's url is the
/// itms-services link, since iOS installs from the manifest, never from the IPA url.
Update? pickUpdate(Map<String, dynamic> release, String current, bool Function(String name) wanted, {String os = '', String manifest = iosManifestUrl}) {
  final tag = release['tag_name'] as String? ?? '';
  if (!isNewer(tag, current)) return null;
  for (final a in (release['assets'] as List? ?? const [])) {
    final name = a['name'] as String? ?? '';
    if (!wanted(name)) continue;
    final url = os == 'ios' ? iosInstallUri(manifest).toString() : a['browser_download_url'] as String? ?? '';
    if (url.isEmpty) continue;
    return Update(tag.replaceFirst(RegExp(r'^[vV]'), ''), url, name);
  }
  return null;
}

/// The Inno Setup uninstall key of an install (installer.iss AppId).
const windowsUninstallKey = r'Software\Microsoft\Windows\CurrentVersion\Uninstall\{6A0C1C1E-5E7B-4C4B-9D7E-57A7C11E2B10}_is1';

/// Arguments for the downloaded installer: silent, over the install in [dir], in the same
/// install mode ([perUser] or all users, which asks for admin), then installer.iss relaunches Watchy.
List<String> windowsInstallerArgs(String dir, {required bool perUser}) => [
      '/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS',
      perUser ? '/CURRENTUSER' : '/ALLUSERS',
      '/DIR=$dir',
    ];

/// [script] as a PowerShell `-EncodedCommand` value (base64 of UTF-16LE), so no quoting reaches the shell.
String powershellEncoded(String script) => base64.encode([for (final u in script.codeUnits) ...[u & 0xff, u >> 8]]);

/// Unpacks the portable zip at $env:WATCHY_ZIP into $env:WATCHY_OUT.
const portableUnpackScript = r'''
$ErrorActionPreference = 'Stop'
Expand-Archive -LiteralPath $env:WATCHY_ZIP -DestinationPath $env:WATCHY_OUT -Force
''';

/// Waits for Watchy ($env:WATCHY_PID) to quit, copies the unpacked build ($env:WATCHY_SRC) over
/// the portable folder ($env:WATCHY_DST), then starts it again.
const portableSwapScript = r'''
$ErrorActionPreference = 'Stop'
$p = Get-Process -Id ([int]$env:WATCHY_PID) -ErrorAction SilentlyContinue
if ($p) { $p.WaitForExit(30000) | Out-Null }
Copy-Item -Path (Join-Path $env:WATCHY_SRC '*') -Destination $env:WATCHY_DST -Recurse -Force
Start-Process -FilePath (Join-Path $env:WATCHY_DST 'Watchy.exe') -WorkingDirectory $env:WATCHY_DST
''';

/// The folder of the running Watchy.exe.
String get _exeDir => File(Platform.resolvedExecutable).parent.path;

/// A Windows build without the Inno Setup uninstaller next to it: the portable zip.
bool get _windowsPortable => Platform.isWindows && !File('$_exeDir\\unins000.exe').existsSync();

class Updater {
  /// Which release asset this install can update itself from, or null.
  static bool Function(String name)? get _wanted => updaterSupported() || phoneUpdaterSupported()
      ? updateAssetMatcher(Platform.operatingSystem, appImage: Platform.environment['APPIMAGE'], package: Platform.environment['WATCHY_PACKAGE'], portable: _windowsPortable)
      : null;

  static Future<Update?> check() async {
    final wanted = _wanted;
    if (wanted == null || appVersion == '0.0.0') return null; // dev builds and tar.gz installs don't self-update
    try {
      final r = await http.get(Uri.parse('https://api.github.com/repos/$_repo/releases/latest'), headers: {'Accept': 'application/vnd.github+json'}).timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return null;
      return pickUpdate(jsonDecode(r.body) as Map<String, dynamic>, appVersion, wanted, os: Platform.operatingSystem);
    } catch (_) {}
    return null;
  }
}

/// The phone's launch prompt: true when the user taps Update.
Future<bool> askToUpdate(BuildContext context, Update u) async {
  final c = context.c;
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: c.surface,
      title: Text('Update available', style: ctx.type.title3),
      content: Text('Watchy ${u.version} is ready to install. You are on $appVersion.', style: ctx.type.body),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Later')),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          style: FilledButton.styleFrom(backgroundColor: c.accent, foregroundColor: c.onAccent),
          child: const Text('Update'),
        ),
      ],
    ),
  );
  return yes ?? false;
}

/// Android's half of the phone updater (MainActivity.kt).
const updateChannel = MethodChannel('tech.fenna.watchy/update');

/// Result of [installUpdate] on Android when "Install unknown apps" is off: the system setting
/// is open, and the caller retries when the app resumes.
const needsInstallPermission = 'needs_permission';

/// Installs [u]. Returns [needsInstallPermission] when Android has to be allowed to install apps first.
Future<String?> installUpdate(BuildContext context, Update u) async {
  if (phoneUpdaterSupported()) return _installPhone(context, u);
  if (!updaterSupported()) return null; // never reaches dart:io Process or exit elsewhere
  final status = ValueNotifier<String>('Downloading Watchy ${u.version}…');
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      backgroundColor: context.c.surface,
      content: Row(children: [
        SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: context.c.accent)),
        const SizedBox(width: 18),
        Expanded(child: ValueListenableBuilder(valueListenable: status, builder: (_, s, __) => Text(s))),
      ]),
    ),
  );
  try {
    final dir = await Directory.systemTemp.createTemp('watchy-update');
    final file = File('${dir.path}/${u.name}');
    final res = await http.Client().send(http.Request('GET', Uri.parse(u.url)));
    if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
    await res.stream.pipe(file.openWrite());
    status.value = 'Installing…';
    await _apply(file);
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Update failed: $e")));
    }
  }
  return null;
}

Future<String?> _installPhone(BuildContext context, Update u) async {
  void fail(Object e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Update failed: $e')));
  }

  if (Platform.isIOS) {
    // iOS asks "Install Watchy?", then replaces the app (Ad Hoc: registered devices only).
    try {
      if (!await launchUrl(Uri.parse(u.url), mode: LaunchMode.externalApplication)) fail('could not open the install link');
    } catch (e) {
      fail(e);
    }
    return null;
  }
  // Android: the system installer needs "Install unknown apps" for Watchy, once.
  try {
    if (await updateChannel.invokeMethod<bool>('canInstall') == false) {
      await updateChannel.invokeMethod<void>('openInstallSettings');
      return needsInstallPermission;
    }
  } catch (e) {
    fail(e);
    return null;
  }
  if (!context.mounted) return null;
  final progress = ValueNotifier<double?>(null);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      backgroundColor: ctx.c.surface,
      content: ValueListenableBuilder(
        valueListenable: progress,
        builder: (_, p, __) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Downloading Watchy ${u.version}…', style: ctx.type.body),
          const SizedBox(height: 16),
          LinearProgressIndicator(value: p, color: ctx.c.accent),
        ]),
      ),
    ),
  );
  try {
    final dir = Directory('${await updateChannel.invokeMethod<String>('updateDir')}');
    await dir.create(recursive: true);
    final file = File('${dir.path}/${u.name}');
    final res = await http.Client().send(http.Request('GET', Uri.parse(u.url)));
    if (res.statusCode != 200) throw 'HTTP ${res.statusCode}';
    final total = res.contentLength ?? 0;
    var got = 0;
    final sink = file.openWrite();
    await for (final chunk in res.stream) {
      sink.add(chunk);
      got += chunk.length;
      if (total > 0) progress.value = got / total;
    }
    await sink.close();
    if (context.mounted) Navigator.of(context).pop();
    await updateChannel.invokeMethod<void>('installApk', {'path': file.path}); // the system installer takes over
  } catch (e) {
    if (context.mounted) Navigator.of(context).pop();
    fail(e);
  }
  return null;
}

Future<void> _apply(File f) async {
  if (!updaterSupported()) return;
  if (Platform.isWindows) {
    final dir = _exeDir;
    if (f.path.endsWith('.zip')) {
      // Portable: unpack and check the new build while Watchy still runs, then swap it in after quitting.
      try {
        final probe = File('$dir\\.watchy-update');
        probe.writeAsStringSync('');
        probe.deleteSync();
      } catch (_) {
        throw 'Watchy can\'t write to $dir. Move the folder somewhere you can write to, or use the installer';
      }
      final out = '${f.parent.path}\\new';
      const ps = ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-EncodedCommand'];
      final r = await Process.run('powershell.exe', [...ps, powershellEncoded(portableUnpackScript)], environment: {'WATCHY_ZIP': f.path, 'WATCHY_OUT': out});
      if (r.exitCode != 0 || !File('$out\\Watchy.exe').existsSync()) throw 'Could not unpack the update';
      await Process.start('powershell.exe', [...ps, powershellEncoded(portableSwapScript)],
          mode: ProcessStartMode.detached, environment: {'WATCHY_PID': '$pid', 'WATCHY_SRC': out, 'WATCHY_DST': dir});
      exit(0);
    }
    // Inno Setup: install silently over this install, in its mode, then relaunch (see installer.iss).
    // Per-user installs have their uninstall key in HKCU; all-users installs in HKLM.
    final perUser = (await Process.run('reg', ['query', 'HKCU\\$windowsUninstallKey'])).exitCode == 0;
    await Process.start(f.path, windowsInstallerArgs(dir, perUser: perUser), mode: ProcessStartMode.detached);
    exit(0);
  }
  if (Platform.isMacOS) {
    // .../Watchy.app/Contents/MacOS/Watchy -> .../Watchy.app
    final app = File(Platform.resolvedExecutable).parent.parent.parent.path;
    final script = '''
set -e
while kill -0 \$PPID_WATCHY 2>/dev/null; do sleep 0.3; done
MNT=\$(mktemp -d)
hdiutil attach -nobrowse -readonly -mountpoint "\$MNT" "${f.path}"
rm -rf "$app"
ditto "\$MNT/Watchy.app" "$app"
hdiutil detach "\$MNT" -quiet || true
xattr -dr com.apple.quarantine "$app" 2>/dev/null || true
open "$app"
''';
    await Process.start('/bin/bash', ['-c', script], mode: ProcessStartMode.detached, environment: {'PPID_WATCHY': '$pid'});
    exit(0);
  }
  if (Platform.isLinux) {
    final cmd = packageInstallCommand(Platform.environment['WATCHY_PACKAGE'], f.path);
    if (cmd != null) {
      // .deb/.rpm/pacman install: pkexec asks for the admin password, then the new files land in /opt/watchy.
      final r = await Process.run(cmd.first, cmd.sublist(1));
      if (r.exitCode != 0) throw 'Install was cancelled or failed (exit ${r.exitCode})';
      await _relaunchLinux('/usr/bin/watchy');
      exit(0);
    }
    final current = Platform.environment['APPIMAGE']!;
    await Process.run('chmod', ['+x', f.path]);
    final tmp = '$current.new';
    await f.copy(tmp);
    await Process.run('chmod', ['+x', tmp]);
    await File(tmp).rename(current); // atomic replace on the same filesystem
    await _relaunchLinux(current);
    exit(0);
  }
}

/// Starts [exe] once this process has exited. Watchy is single-instance on Linux, so a new
/// copy started while this one still runs would only bring this window forward and quit.
Future<void> _relaunchLinux(String exe) => Process.start('/bin/sh', linuxRelaunchArgs(pid, exe), mode: ProcessStartMode.detached);

/// `sh` arguments that wait for process [waitFor] to end, then start [exe].
List<String> linuxRelaunchArgs(int waitFor, String exe) =>
    ['-c', 'while kill -0 "\$1" 2>/dev/null; do sleep 0.2; done; exec "\$2"', 'watchy-relaunch', '$waitFor', exe];
