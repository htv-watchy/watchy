import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watchy_mac/linux_window.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('the Linux title bar follows the app appearance, once per change', (tester) async {
    final calls = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(linuxWindowChannel, (call) async {
      expect(call.method, 'setDark');
      calls.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(linuxWindowChannel, null));

    Widget app(Brightness b) => LinuxTitleBar(brightness: b, enabled: true, child: const SizedBox());
    await tester.pumpWidget(app(Brightness.dark));
    await tester.pumpWidget(app(Brightness.dark));
    await tester.pumpWidget(app(Brightness.light));
    expect(calls, [true, false]);
  });

  testWidgets('off Linux the title bar sends nothing', (tester) async {
    var called = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(linuxWindowChannel, (call) async { called = true; return null; });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(linuxWindowChannel, null));
    await tester.pumpWidget(const LinuxTitleBar(brightness: Brightness.dark, enabled: false, child: SizedBox()));
    expect(called, isFalse);
  });

  testWidgets('a runner without the channel is ignored', (tester) async {
    await tester.pumpWidget(const LinuxTitleBar(brightness: Brightness.light, enabled: true, child: SizedBox()));
    expect(tester.takeException(), isNull);
  });
}
