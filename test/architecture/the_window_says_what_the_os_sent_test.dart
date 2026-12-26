import 'dart:io';

import 'package:anicel/src/native/os_input_trace.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// 🗣️H85 (유저 2026-11-25, Galaxy Tab: 「S펜으로 호버만 하는데 가끔 클릭이
/// 들어가」): the input inspector's OS lines say what Android handed the
/// window — the activity hands every touch, generic motion and key to
/// `OsInput` on its way, and `OsInput` speaks on the channel Dart hears.
///
/// ⚠️A SOURCE PIN, because no machine this suite runs on is an Android
/// device: it can say the activity hands each event on and to whom; what
/// the tablet sends is the device's to show.
void main() {
  final activity = File(
    'android/app/src/main/kotlin/com/myoun/anicel/MainActivity.kt',
  ).readAsStringSync();
  final adapter = File(
    'android/app/src/main/kotlin/com/myoun/anicel/OsInput.kt',
  ).readAsStringSync();

  for (final (dispatch, said, on) in const [
    ('dispatchTouchEvent', 'OsInput.pen(ev)', 'super.dispatchTouchEvent(ev)'),
    (
      'dispatchGenericMotionEvent',
      'OsInput.pen(ev)',
      'super.dispatchGenericMotionEvent(ev)',
    ),
    ('dispatchKeyEvent', 'OsInput.key(event)', 'super.dispatchKeyEvent(event)'),
  ]) {
    test('the window says each $dispatch to the inspector, and hands it on',
        () {
      final body = sourceBodyOf(activity, 'override fun $dispatch(');
      expect(body, contains(said));
      expect(body, contains(on));
      expect(
        body.indexOf(said),
        lessThan(body.indexOf(on)),
        reason: 'said as the OS handed it, before any view has it',
      );
    });
  }

  test('the adapter is wired, and speaks on the channel Dart hears', () {
    expect(
      sourceBodyOf(activity, 'override fun configureFlutterEngine('),
      contains('OsInput.wire(flutterEngine)'),
    );
    expect(adapter, contains('"${OsInputTrace.channel.name}"'));
    expect(adapter, contains('call.method == "watch"'));
    expect(adapter, contains('invokeMethod("heard", event)'));
    // Both on the clock Android stamps an event by, in the microseconds
    // Flutter's engine stamps its own of it with (AndroidTouchProcessor).
    expect(adapter, contains('"stamp" to event.eventTime * 1000'));
    expect(adapter, contains('"handed" to SystemClock.uptimeMillis() * 1000'));
  });
}
