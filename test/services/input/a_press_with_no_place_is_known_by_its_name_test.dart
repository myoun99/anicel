import 'package:anicel/src/services/input/key_in_the_hand.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Card a-held-key-sent-without-its-scan-code-is-never-let-go: a Space a
/// program presses with no scan code comes from no place on the keyboard, and
/// Windows still says whether that key is down.
void main() {
  const vkSpace = 0x20;
  const vkEnter = 0x0D;
  const nowhere = PhysicalKeyboardKey(0x1600000000);

  Set<int> keysOf(PhysicalKeyboardKey place, {required Set<int> down}) =>
      KeyInTheHand.virtualKeysOf(
        KeyDownEvent(
          physicalKey: place,
          logicalKey: LogicalKeyboardKey.space,
          timeStamp: Duration.zero,
        ),
        isDown: down.contains,
      );

  test('a press from no place on the keyboard is asked of by its name', () {
    expect(keysOf(nowhere, down: {vkSpace, vkEnter}), {vkSpace});
  });

  test('and is not asked of at all where the keyboard knows nothing of it', () {
    for (final place in [nowhere, PhysicalKeyboardKey.space]) {
      expect(keysOf(place, down: {vkEnter}), isEmpty, reason: '$place');
    }
  });
}
