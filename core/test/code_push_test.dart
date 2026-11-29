import 'package:flutter_test/flutter_test.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:watchy_core/code_push.dart';

class _Fake implements ShorebirdUpdater {
  final bool available;
  final int? patch;
  final UpdateStatus status;
  final bool throws;
  _Fake({this.available = true, this.patch, this.status = UpdateStatus.upToDate, this.throws = false});
  @override
  bool get isAvailable => available;
  @override
  Future<Patch?> readCurrentPatch() async => patch == null ? null : Patch(number: patch!);
  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async {
    if (throws) throw Exception('boom');
    return status;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  test('versionLabel with and without a patch', () {
    expect(versionLabel('2.7.0', null), 'Watchy 2.7.0');
    expect(versionLabel('2.7.0', 3), 'Watchy 2.7.0 · patch 3');
  });

  test('desktop never builds the updater', () async {
    final s = await readCodePush(os: 'macos', updater: () => fail('constructed'));
    expect(s, same(CodePushState.none));
  });

  test('unavailable gives none', () async {
    final s = await readCodePush(os: 'android', updater: () => _Fake(available: false, patch: 3));
    expect(s.patch, isNull);
    expect(s.restartToUpdate, isFalse);
  });

  test('patch with restart required', () async {
    final s = await readCodePush(os: 'android', updater: () => _Fake(patch: 3, status: UpdateStatus.restartRequired));
    expect(s.patch, 3);
    expect(s.restartToUpdate, isTrue);
  });

  test('up to date does not prompt', () async {
    final s = await readCodePush(os: 'ios', updater: () => _Fake(patch: 3));
    expect(s.patch, 3);
    expect(s.restartToUpdate, isFalse);
  });

  test('a throwing check gives none', () async {
    final s = await readCodePush(os: 'android', updater: () => _Fake(patch: 3, throws: true));
    expect(s.patch, isNull);
    expect(s.restartToUpdate, isFalse);
  });
}
