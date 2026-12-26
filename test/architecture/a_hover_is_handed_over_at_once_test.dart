import 'dart:io';

import 'package:anicel/src/native/hover_at_once.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/source_body.dart';

/// Card every-platforms-pen-is-read-as-near-to-the-tablet-as-it-lets-us
/// (🔬검증/메인PC 2026-12-26, a Galaxy Tab): Android hands a pen over the glass
/// to the app once a frame, and on it at once. The runner asks it for the one
/// as for the other where the app says so ([HoverAtOnce]).
///
/// ⚠️A SOURCE PIN, because no machine this suite runs on is a tablet: it can
/// say the runner asks, and takes it back; how soon a hover comes then is the
/// device's to show.
void main() {
  final activity = File(
    'android/app/src/main/kotlin/com/myoun/anicel/MainActivity.kt',
  ).readAsStringSync();

  test('the Android runner turns it as the app says', () {
    final channel = activity.indexOf('"${HoverAtOnce.channel.name}"');
    expect(channel, isNot(-1), reason: 'premise: the channel is there');
    final handler = sourceBodyOf(
      activity.substring(channel),
      'setMethodCallHandler',
    );
    expect(handler, contains('"${HoverAtOnce.turnMethod}"'));
    expect(handler, contains('handHoverOnAtOnce(call.arguments == true)'));
  });

  test("it is asked of Flutter's own view, for every pointer, and taken back",
      () {
    final body = sourceBodyOf(activity, 'private fun handHoverOnAtOnce(');
    // ⛔The form of the call that lasts is Android 11's: asked of 10, the app
    // goes down.
    expect(body, contains('Build.VERSION.SDK_INT < Build.VERSION_CODES.R'));
    expect(body, contains('findViewById<View>(FlutterActivity.FLUTTER_VIEW_ID)'));
    expect(body, contains('requestUnbufferedDispatch('));
    expect(
      body,
      contains(
        'if (on) InputDevice.SOURCE_CLASS_POINTER '
        'else InputDevice.SOURCE_CLASS_NONE',
      ),
    );
  });
}
