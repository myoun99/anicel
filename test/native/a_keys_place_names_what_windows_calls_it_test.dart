import 'dart:io' show Platform;

import 'package:anicel/src/native/windows_key_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// A key held is asked of the keyboard itself (`KeyInTheHand`), which knows
/// it by its virtual key and not by its place — and no test with a stand-in
/// for the keyboard would see the two taken for one another.
///
/// The keys here are the same under every layout; a letter's is not.
void main() {
  int placeOf(PhysicalKeyboardKey key) =>
      kWindowsToPhysicalKey.entries.singleWhere((e) => e.value == key).key;

  test('a key\'s place names every virtual key it presses — and none where '
      'there is no Windows', () {
    const vkSpace = 0x20;
    const vkHome = 0x24;
    const vkNumpad7 = 0x67;
    const vkF5 = 0x74;
    final named = {
      PhysicalKeyboardKey.space: contains(vkSpace),
      PhysicalKeyboardKey.f5: contains(vkF5),
      PhysicalKeyboardKey.home: contains(vkHome),
      // Num Lock says which of the two it is.
      PhysicalKeyboardKey.numpad7: containsAll([vkHome, vkNumpad7]),
    };
    for (final MapEntry(:key, :value) in named.entries) {
      expect(
        windowsVirtualKeysOf(placeOf(key)),
        Platform.isWindows ? value : isEmpty,
        reason: '$key',
      );
    }
    if (Platform.isWindows) {
      expect(
        windowsVirtualKeysOf(placeOf(PhysicalKeyboardKey.home)),
        isNot(contains(vkNumpad7)),
      );
    }
  });
}
