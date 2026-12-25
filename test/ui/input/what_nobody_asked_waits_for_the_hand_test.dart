import 'package:anicel/src/ui/input/hand_at_rest.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// [HandAtRest]: what the app has to say with nobody asking is said once the
/// hand has been still for [HandAtRest.rest] with nothing down.
void main() {
  late bool down;
  late HandAtRest hand;
  late List<String> said;

  setUp(() {
    down = false;
    said = [];
    hand = HandAtRest(anyDown: () => down);
  });

  const almost = Duration(milliseconds: 1999);
  const theRestOfIt = Duration(milliseconds: 1);

  testWidgets('it is said a whole rest after it came, and once', (
    tester,
  ) async {
    hand.say(() => said.add('a'));
    await tester.pump(almost);
    expect(said, isEmpty);
    await tester.pump(theRestOfIt);
    expect(said, ['a']);

    hand.heard();
    await tester.pump(HandAtRest.rest * 2);
    expect(said, ['a']);
  });

  testWidgets('🚨the hand heard, the rest begins again — a key as much as a '
      'pointer, and the key goes on to whoever it is for', (tester) async {
    hand.say(() => said.add('a'));
    for (var step = 0; step < 5; step += 1) {
      await tester.pump(almost);
      if (step.isEven) {
        hand.heard();
      } else {
        expect(
          hand.heardKey(
            const KeyDownEvent(
              physicalKey: PhysicalKeyboardKey.keyB,
              logicalKey: LogicalKeyboardKey.keyB,
              timeStamp: Duration.zero,
            ),
          ),
          isFalse,
        );
      }
    }
    await tester.pump(almost);
    expect(said, isEmpty);
    await tester.pump(theRestOfIt);
    expect(said, ['a']);
  });

  testWidgets('🚨held where it stands is no rest: nothing is said till it is '
      'lifted', (tester) async {
    down = true;
    hand.say(() => said.add('a'));
    await tester.pump(HandAtRest.rest * 5);
    expect(said, isEmpty);
    down = false;
    hand.heard();
    await tester.pump(almost);
    expect(said, isEmpty);
    await tester.pump(theRestOfIt);
    expect(said, ['a']);
  });

  testWidgets('all that waits is said, in the order it came — and what is '
      'said of it can wait for the next rest', (tester) async {
    hand
      ..say(() {
        said.add('a');
        hand.say(() => said.add('c'));
      })
      ..say(() => said.add('b'));
    await tester.pump(HandAtRest.rest);
    expect(said, ['a', 'b']);
    await tester.pump(HandAtRest.rest);
    expect(said, ['a', 'b', 'c']);
  });

  testWidgets('gone, it says nothing', (tester) async {
    hand
      ..say(() => said.add('a'))
      ..dispose();
    await tester.pump(HandAtRest.rest * 2);
    expect(said, isEmpty);
  });
}
