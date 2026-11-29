import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchy_core/ui.dart';
import 'package:watchy_core/updater.dart';

void main() {
  test('self-update is off on mobile and unknown OSes', () {
    for (final os in ['ios', 'android', 'fuchsia']) {
      expect(updaterSupported(os), isFalse, reason: os);
    }
  });

  test('self-update stays on for desktop', () {
    for (final os in ['macos', 'windows', 'linux']) {
      expect(updaterSupported(os), isTrue, reason: os);
    }
  });

  _assetTests();
}

// A full release: every desktop installer, the extras and the phone builds.
const _release = [
  'Watchy-2.1.0-macos.dmg',
  'Watchy-2.1.0-windows-x64-setup.exe',
  'Watchy-2.1.0-windows-x64-portable.zip',
  'Watchy-2.1.0-linux-x86_64.AppImage',
  'Watchy-2.1.0-linux-x86_64.tar.gz',
  'Watchy-2.1.0-linux-amd64.deb',
  'Watchy-2.1.0-linux-x86_64.rpm',
  'Watchy-2.1.0-linux-x86_64.pkg.tar.zst',
  'Watchy-2.1.0-android.apk',
  'Watchy-2.1.0-ios.ipa',
  'manifest.plist',
];

List<String> _picks(bool Function(String)? m) => m == null ? const [] : _release.where(m).toList();

void _assetTests() {
  test('each desktop install picks exactly its own release asset', () {
    expect(_picks(updateAssetMatcher('macos')), ['Watchy-2.1.0-macos.dmg']);
    expect(_picks(updateAssetMatcher('windows')), ['Watchy-2.1.0-windows-x64-setup.exe']);
    expect(_picks(updateAssetMatcher('linux', appImage: '/home/u/Watchy.AppImage')), ['Watchy-2.1.0-linux-x86_64.AppImage']);
    expect(_picks(updateAssetMatcher('linux', package: 'deb')), ['Watchy-2.1.0-linux-amd64.deb']);
    expect(_picks(updateAssetMatcher('linux', package: 'rpm')), ['Watchy-2.1.0-linux-x86_64.rpm']);
    expect(_picks(updateAssetMatcher('linux', package: 'pacman')), ['Watchy-2.1.0-linux-x86_64.pkg.tar.zst']);
  });

  test('a portable Windows folder updates from the portable zip', () {
    expect(_picks(updateAssetMatcher('windows', portable: true)), ['Watchy-2.1.0-windows-x64-portable.zip']);
  });

  test('the installer updates in place, in the install mode it was installed with', () {
    expect(windowsInstallerArgs(r'C:\Users\m\AppData\Local\Programs\Watchy', perUser: true),
        ['/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS', '/CURRENTUSER', r'/DIR=C:\Users\m\AppData\Local\Programs\Watchy']);
    expect(windowsInstallerArgs(r'C:\Program Files\Watchy', perUser: false), contains('/ALLUSERS'));
  });

  test('PowerShell scripts go over as UTF-16LE base64', () {
    expect(powershellEncoded('dir'), 'ZABpAHIA');
  });

  test('a known package wins over the AppImage; an unknown one falls back to it', () {
    expect(_picks(updateAssetMatcher('linux', appImage: '/a', package: 'rpm')), ['Watchy-2.1.0-linux-x86_64.rpm']);
    expect(_picks(updateAssetMatcher('linux', appImage: '/a', package: 'snap')), ['Watchy-2.1.0-linux-x86_64.AppImage']);
  });

  test('installs that cannot self-update get no matcher', () {
    expect(updateAssetMatcher('linux'), isNull); // tar.gz / dev build
    expect(updateAssetMatcher('linux', package: 'flatpak'), isNull);
    expect(updateAssetMatcher('fuchsia', appImage: '/a', package: 'deb'), isNull);
    for (final os in ['ios', 'android']) {
      expect(updateAssetMatcher(os, appImage: '/a', package: 'deb', store: true), isNull, reason: '$os store build');
    }
  });

  test('sideloaded phones pick their own release asset', () {
    expect(_picks(updateAssetMatcher('android', appImage: '/a', package: 'deb', store: false)), ['Watchy-2.1.0-android.apk']);
    expect(_picks(updateAssetMatcher('ios', store: false)), ['Watchy-2.1.0-ios.ipa']);
  });

  _phoneTests();

  test('package installs use the native tool behind pkexec', () {
    const f = '/tmp/watchy-update1/Watchy-2.1.0-linux-amd64.deb';
    expect(packageInstallCommand('deb', f), ['pkexec', '/usr/bin/apt-get', 'install', '-y', '--allow-downgrades', f]);
    expect(packageInstallCommand('rpm', f), ['pkexec', '/usr/bin/dnf', 'install', '-y', f]);
    expect(packageInstallCommand('pacman', f), ['pkexec', '/usr/bin/pacman', '-U', '--noconfirm', f]);
    expect(packageInstallCommand(null, f), isNull);
    expect(packageInstallCommand('snap', f), isNull);
  });
}

Map<String, dynamic> _latest(String tag) => {
      'tag_name': tag,
      'assets': [for (final n in _release) {'name': n, 'browser_download_url': 'https://github.com/htv-watchy/watchy-app/releases/download/$tag/$n'}],
    };

void _phoneTests() {
  test('phone updates: on for sideloaded iOS and Android, off for store builds and desktop', () {
    expect(phoneUpdaterSupported('android', false), isTrue);
    expect(phoneUpdaterSupported('ios', false), isTrue);
    expect(phoneUpdaterSupported('android', true), isFalse);
    expect(phoneUpdaterSupported('ios', true), isFalse);
    for (final os in ['macos', 'windows', 'linux', 'fuchsia']) {
      expect(phoneUpdaterSupported(os, false), isFalse, reason: os);
    }
  });

  test('Android update downloads the APK release asset', () {
    final u = pickUpdate(_latest('v2.1.0'), '2.0.3', updateAssetMatcher('android', store: false)!, os: 'android')!;
    expect(u.version, '2.1.0');
    expect(u.name, 'Watchy-2.1.0-android.apk');
    expect(u.url, 'https://github.com/htv-watchy/watchy-app/releases/download/v2.1.0/Watchy-2.1.0-android.apk');
  });

  test('iOS update opens the itms-services link to the install page manifest', () {
    final u = pickUpdate(_latest('v2.1.0'), '2.0.3', updateAssetMatcher('ios', store: false)!, os: 'ios')!;
    expect(u.version, '2.1.0');
    final uri = Uri.parse(u.url);
    expect(uri.scheme, 'itms-services');
    expect(uri.queryParameters['action'], 'download-manifest');
    expect(uri.queryParameters['url'], 'https://htv-watchy.github.io/watchy-app/manifest.plist');
  });

  test('no update when the release is not newer or has no asset for the phone', () {
    final apk = updateAssetMatcher('android', store: false)!;
    expect(pickUpdate(_latest('v2.1.0'), '2.1.0', apk, os: 'android'), isNull);
    expect(pickUpdate(_latest('v2.0.9'), '2.1.0', apk, os: 'android'), isNull);
    final desktopOnly = {'tag_name': 'v2.2.0', 'assets': [{'name': 'Watchy-2.2.0-macos.dmg', 'browser_download_url': 'https://x/y.dmg'}]};
    expect(pickUpdate(desktopOnly, '2.1.0', apk, os: 'android'), isNull);
    expect(pickUpdate(desktopOnly, '2.1.0', updateAssetMatcher('ios', store: false)!, os: 'ios'), isNull);
  });

  test('the install link encodes the manifest url', () {
    final uri = iosInstallUri('https://example.com/a b/manifest.plist?x=1&y=2');
    expect(uri.toString(), startsWith('itms-services://?action=download-manifest&url=https%3A%2F%2Fexample.com'));
    expect(uri.queryParameters['url'], 'https://example.com/a b/manifest.plist?x=1&y=2');
  });

  testWidgets('the launch prompt names the version and returns the choice', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(theme: watchyTheme(), home: Builder(builder: (c) { ctx = c; return const SizedBox(); })));
    const u = Update('2.1.0', 'https://x/a.apk', 'Watchy-2.1.0-android.apk');

    var answer = askToUpdate(ctx, u);
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsOneWidget);
    expect(find.textContaining('Watchy 2.1.0 is ready to install'), findsOneWidget);
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(await answer, isTrue);

    answer = askToUpdate(ctx, u);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(await answer, isFalse);
  });

  test('Linux relaunch waits for the old process, then starts the new build', () async {
    final args = linuxRelaunchArgs(424242, '/usr/bin/watchy');
    expect(args.first, '-c');
    expect(args.sublist(2), ['watchy-relaunch', '424242', '/usr/bin/watchy']);
    if (!Platform.isLinux && !Platform.isMacOS) return;
    // Runs the real script with a dead pid and `echo` as the app: it must start it at once.
    final r = await Process.run('/bin/sh', [...linuxRelaunchArgs(999999999, '/bin/echo')]);
    expect(r.exitCode, 0);
  });
}
