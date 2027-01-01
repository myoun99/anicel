import 'package:flutter/foundation.dart';

import 'ants.dart';

/// THE ANTS THE CANVAS'S PICTURE HAS IN IT, WHERE IT IS SEEN BENEATH THE
/// WINDOW (`PictureUpView.ants`): of the line in the hand, told at each point
/// the hand comes by, and round the selection that stands — in no frame of
/// the app's, as a stroke's step is told.
///
/// 🗣️유저 2026-12-31 (card an-outline-drawn-by-hand-keeps-up-with-the-
/// cursor): 「지금 사실상 브러시보다 선택도구의 개미행렬선택이 더 느리거든?
/// 긋는동안? 벡터니까 이게 더 빨라야하고 이건 거의 커서랑 동일한곳에
/// 있을수준으로 빨라야할거같은데」. ↩️The app drew them over the picture in a
/// frame of its own, which the compositor shows a frame after one of the
/// picture's: 🔬on the Surface, 11 ms behind the pen where a brush's line
/// stood 9 (2027-01-01).
final class AntsInThePicture extends ChangeNotifier {
  final Map<Object, List<Ants>> _told = Map.identity();

  /// Draws none of them, for a test that counts what is drawn: ants go over
  /// ink as they march, and with the hand that lets go of them.
  @visibleForTesting
  static bool debugNone = false;

  /// Everyone's, none while nobody has any.
  List<Ants> get all => [
    if (!debugNone)
      for (final ants in _told.values) ...ants,
  ];

  bool get isEmpty => debugNone || _told.isEmpty;

  /// How far along their march they are.
  double get phase => _phase;
  double _phase = 0;

  /// How many pictures were drawn since the march's last step, but for the
  /// one that step was told for.
  int _drawn = 0;

  /// [teller]'s are [ants] now.
  void areNow(Object teller, List<Ants> ants) {
    if (listEquals(ants, _told[teller] ?? const [])) {
      return;
    }
    if (ants.isEmpty) {
      _told.remove(teller);
    } else {
      _told[teller] = ants;
    }
    notifyListeners();
  }

  /// A picture was drawn with them as they are.
  void drawn() => _drawn += 1;

  /// They have marched to [phase].
  ///
  /// ⛔Told to nobody where the picture was drawn since the last step — by
  /// the hand that draws the line, or a stroke in the selection —: the next
  /// of those marches them on. A picture drawn between two of the hand's is
  /// one the second waits behind.
  void marchTo(double phase) {
    if (phase == _phase) {
      return;
    }
    _phase = phase;
    if (_told.isEmpty) {
      return;
    }
    final byAHand = _drawn > 0;
    _drawn = byAHand ? 0 : -1;
    if (!byAHand) {
      notifyListeners();
    }
  }
}
