import 'dart:collection';

/// The pace a run's pictures reached the screen at: the film frames it
/// showed, each told as the playhead leaves it ([shown]) — where the frames
/// it dropped are counted, off the same question
/// (`CanvasPlaybackController.droppedFrames`) — read as frames a second
/// over the last [window] ([perSecond]).
///
/// 🗣️I-208 (유저 2026-12-09): 「재생시 실제 지금 갱신되는 fps를 어딘가에
/// 표시하고싶음」. ⚠️A run that shows every picture (F-364-Q1 b, the
/// default) drops none: where the app is too slow for the film, its clock
/// is put back and the frames come later — the drop count stays at 0, and
/// this pace is what says so.
///
/// Read as the gaps between the frames told over the time they span, not
/// as a count over the window: a film at 24 a second puts 24 or 25 of its
/// frames inside any one second by where the second starts, and 24 gaps of
/// 1/24 s each are 24 a second wherever it starts.
final class ShownPace {
  ShownPace({Duration Function()? now}) : _now = now ?? _sinceStarted;

  /// What [perSecond] reads over.
  static const Duration window = Duration(seconds: 1);

  static final Stopwatch _clock = Stopwatch()..start();
  static Duration _sinceStarted() => _clock.elapsed;

  final Duration Function() _now;

  /// When each frame told was left, oldest first: those of the last
  /// [window], and the last one before it, where their gaps start.
  final ListQueue<Duration> _left = ListQueue<Duration>();

  /// The frames told since the run started counting ([clear]).
  int _told = 0;

  /// The run left a frame it showed.
  void shown() {
    final now = _now();
    _left.addLast(now);
    _told += 1;
    while (_left.length > 2 && _left.elementAt(1) <= now - window) {
      _left.removeFirst();
    }
  }

  /// The run starts counting afresh: it began, or was put on a frame.
  void clear() {
    _left.clear();
    _told = 0;
  }

  /// The frames a second the run showed over the last [window] — null till
  /// it has left two since it started counting ([clear]). A run that stands
  /// — waiting for a picture, or too slow for its next — has the time it
  /// has stood since its last frame counted in, once that is longer than
  /// any gap before it: its pace falls as it stands, to none.
  double? perSecond() {
    if (_told < 2) {
      return null;
    }
    final now = _now();
    var gaps = 0;
    var spanned = Duration.zero;
    var longest = Duration.zero;
    for (var i = _left.length - 2; i >= 0; i -= 1) {
      final gap = _left.elementAt(i + 1) - _left.elementAt(i);
      gaps += 1;
      spanned += gap;
      longest = gap > longest ? gap : longest;
      if (_left.elementAt(i) <= now - window) {
        break;
      }
    }
    final standing = now - _left.last;
    if (standing > longest) {
      spanned += standing;
    }
    if (spanned <= Duration.zero) {
      return null;
    }
    return gaps * Duration.microsecondsPerSecond / spanned.inMicroseconds;
  }
}
