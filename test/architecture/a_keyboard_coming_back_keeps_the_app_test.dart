import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// a-keyboard-waking-restarts-the-app-on-the-galaxy-tab (H70, 유저
/// 2026-11-24: 「갤탭 키보드 절전상태?였다가 재인식되면 앱 튕기고
/// 재기동됨」; 11-26: 「키보드뿐만아니고 다른 블루투스기기던 다른기기던
/// 해결되있는거맞나」): the activity takes every change the SDK it is built
/// for knows itself, so no device or setting coming and going tears it
/// down — a change its `configChanges` does not name has Android build the
/// activity, and the Flutter engine with it, again.
///
/// ↩️Until 11-26 this pinned the four input device changes by name; an HDR
/// screen, DeX, a SIM or bold text still rebuilt the app. `allKnown` is
/// every name the target SDK knows, written out by aapt2 (36: 0xd000ffff,
/// all nineteen), so a new SDK's new change is not missed.
///
/// ⚠️A SOURCE PIN, because this suite runs no Android: it can say the
/// manifest asks for every change; the app standing through a keyboard's
/// sleep is the tablet's to show.
void main() {
  test('the activity takes every change its SDK knows itself, and says '
      'nothing beside it', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final activity = manifest.indexOf('android:name=".MainActivity"');
    expect(activity, greaterThanOrEqualTo(0), reason: 'premise: declared');
    final said = RegExp(
      'android:configChanges="([^"]*)"',
    ).firstMatch(manifest.substring(activity));
    expect(said, isNotNull, reason: 'premise: it names its changes');

    // Nothing beside it: a name list goes stale with the next SDK, and
    // resourcesUnused says the activity uses no resources — its
    // LaunchTheme is one.
    expect(said!.group(1), 'allKnown');
  });
}
