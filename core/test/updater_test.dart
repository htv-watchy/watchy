import 'package:flutter_test/flutter_test.dart';
import 'package:watchy_mac/updater.dart';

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

  test('a known package wins over the AppImage; an unknown one falls back to it', () {
    expect(_picks(updateAssetMatcher('linux', appImage: '/a', package: 'rpm')), ['Watchy-2.1.0-linux-x86_64.rpm']);
    expect(_picks(updateAssetMatcher('linux', appImage: '/a', package: 'snap')), ['Watchy-2.1.0-linux-x86_64.AppImage']);
  });

  test('installs that cannot self-update get no matcher', () {
    expect(updateAssetMatcher('linux'), isNull); // tar.gz / dev build
    expect(updateAssetMatcher('linux', package: 'flatpak'), isNull);
    for (final os in ['ios', 'android', 'fuchsia']) {
      expect(updateAssetMatcher(os, appImage: '/a', package: 'deb'), isNull, reason: os);
    }
  });

  test('package installs use the native tool behind pkexec', () {
    const f = '/tmp/watchy-update1/Watchy-2.1.0-linux-amd64.deb';
    expect(packageInstallCommand('deb', f), ['pkexec', '/usr/bin/apt-get', 'install', '-y', '--allow-downgrades', f]);
    expect(packageInstallCommand('rpm', f), ['pkexec', '/usr/bin/dnf', 'install', '-y', f]);
    expect(packageInstallCommand('pacman', f), ['pkexec', '/usr/bin/pacman', '-U', '--noconfirm', f]);
    expect(packageInstallCommand(null, f), isNull);
    expect(packageInstallCommand('snap', f), isNull);
  });
}
