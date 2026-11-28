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
}
