import 'shown_pace.dart';

/// What a run counts off the way its playhead goes ([went]): the frames it
/// did not show to keep real time this pass ([dropped]) — the
/// DaVinci-style dropped frame indicator, 유저 2026-10-15 F-365-Q2:
/// 「건너뛴 프레임 수를 재생 버튼 왼쪽에 빨갛게」 — and the pace it showed
/// the rest at ([pace], I-208). One question answers both: whether the
/// frame the playhead leaves had its picture.
final class PlayheadWayCount {
  PlayheadWayCount({ShownPace? pace}) : pace = pace ?? ShownPace();

  /// The frames a second the run showed.
  final ShownPace pace;

  int _dropped = 0;

  /// Those the playhead went over, and those it stood on whose picture
  /// never came. Starts again on every wrap-around, and on play and seek
  /// ([startAfresh]).
  int get dropped => _dropped;

  /// 🚨[dropped] IS COUNTED HERE, OFF THE WAY THE PLAYHEAD WENT — from
  /// where it stands to where it goes, its clock's way or onto the frame it
  /// waited for: the [passed] frames gone over without standing on them,
  /// and the frame it leaves if that one's picture never came ([shown]). A
  /// move that wraps ([back]) starts the new pass's count, and counts
  /// nothing; a frame the run WAITS before is not one it skipped. ↩️Each
  /// clock kept its own count off its own raw readings — the wall clock by
  /// lap, the device by a step back — and with a run that can wait both
  /// were wrong the same way: they counted the frames a run then WAITED
  /// before, which it went on to show. Each also left a last reading
  /// behind, which a run going on from a wait had to remember to forget.
  ///
  /// The frame it leaves, shown, is told to [pace] — as it wraps too: the
  /// pace runs on over the lap's end.
  ///
  /// A frame gone over, or left without its picture, is the run falling
  /// behind its clock ([ShownPace.fellBehind]) — the wrap's too.
  void went({required bool back, required int passed, required bool shown}) {
    if (shown) {
      pace.shown();
    }
    if (passed > 0 || !shown) {
      pace.fellBehind();
    }
    _dropped = back ? 0 : _dropped + passed + (shown ? 0 : 1);
  }

  /// The run fell behind its clock with no frame dropped: its clock put
  /// back to a picture, or a wait for one ([ShownPace.fellBehind]).
  void fellBehind() => pace.fellBehind();

  /// The run starts again, or is put on a frame: nothing counted is its.
  void startAfresh() {
    _dropped = 0;
    pace.clear();
  }
}
