import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/motion_preset.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/value_motion.dart';

/// 🗣️유저 2026-12-29 (the-fx-system-grows-with-its-users-Q2): 「A 전부.」 —
/// the letter after a row's last key is read off what the row goes by.
void main() {
  ValueMotion of(String text) => ValueMotion.of(ValueExpression(text));

  test('each letter is what its pick writes, whatever its numbers', () {
    expect(ValueMotion.of(null), ValueMotion.hold);
    for (final motion in ValueMotion.values) {
      if (motion.text case final text?) {
        expect(of(text), motion);
      }
    }
    expect(of('wiggle( 3, 5.5 )'), ValueMotion.wiggle);
    expect(of(ValueMotion.following('b/rotation')), ValueMotion.follow);
    expect(of('follow("b/rotation")'), ValueMotion.follow);
    expect(of('follow("b/rotation", 25)'), ValueMotion.follow);
  });

  test('anything more is one written by hand — one this build cannot read '
      'too', () {
    expect(of('wiggle(8, 24) + 1'), ValueMotion.written);
    expect(of('follow("b/rotation") * 2'), ValueMotion.written);
    expect(of('follow("a") + follow("b")'), ValueMotion.written);
    expect(of('newer(1)'), ValueMotion.written);
  });

  test("a loop's keys come round again after its last, as it plays them", () {
    List<int> again(ValueMotion motion, Set<int> keyed) =>
        motion.comesRoundAt(keyed, past: 40).toList();
    expect(again(ValueMotion.repeat, {12, 2, 5}), [15, 22, 25, 32, 35]);
    expect(again(ValueMotion.pingPong, {2, 5, 12}), [19, 22, 25, 32, 39]);
    expect(again(ValueMotion.repeat, {4}), isEmpty, reason: 'no way round');
    expect(again(ValueMotion.repeat, {}), isEmpty);
    expect(again(ValueMotion.goOn, {2, 12}), isEmpty);
    expect(again(ValueMotion.hold, {2, 12}), isEmpty);
  });

  test('a kept one is worn by what says the same but for how much, and '
      'comes back from its file', () {
    const kept = MotionPreset(id: 'k', name: '둥실', text: 'value + wiggle(3, 5)');
    expect(kept.isWornBy('value+wiggle(8,24)'), isTrue);
    expect(kept.isWornBy('value - wiggle(3, 5)'), isFalse);
    expect(kept.isWornBy('value +'), isFalse, reason: 'no expression');
    final back = MotionPreset.fromJson(kept.renamed('B').toJson())!;
    expect((back.id, back.name, back.text), ('k', 'B', kept.text));
    expect(MotionPreset.fromJson(const {'id': 'k', 'name': 'B'}), isNull);
  });
}
