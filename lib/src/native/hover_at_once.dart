import 'package:flutter/services.dart';

/// Whether Android hands the app a pen over the glass, or a mouse, as soon as
/// it has it.
///
/// Android keeps what a pointer does back until the app's next frame begins,
/// and hands it over as one (`ViewRootImpl.onBatchedInputEventPending`). Of a
/// touch Flutter's view asks it not to, at each press
/// (`View.requestUnbufferedDispatch(MotionEvent)`); that ends with the lift,
/// and of a pointer that hovers it asks nothing. The other form of the call
/// is of a whole class of devices and lasts till it is taken back: that is
/// what the runner makes here, on Android 11 and later — before it there is
/// none.
///
/// ⚠️Android's own word of it: more events to handle, and none of its
/// resampling. ⏳A trial (`PenTrial.hoverAtOnce`), off as it comes.
abstract final class HoverAtOnce {
  /// The runner's channel and its one method, spelled again in
  /// `MainActivity.kt`; `a_hover_is_handed_over_at_once_test.dart` reads both.
  static const channel = MethodChannel('anicel/hover_at_once');
  static const turnMethod = 'turn';

  static bool _on = false;

  static bool get on => _on;

  /// Told to the runner as it turns, and not again.
  static set on(bool on) {
    if (on == _on) {
      return;
    }
    _on = on;
    channel.invokeMethod<void>(turnMethod, on).ignore();
  }
}
