import 'dart:collection';

import '../../core/collection_equality.dart' show listsMatch;
import '../../core/identity_memo.dart';
import '../../models/project.dart';
import '../../services/playback/frame_demand.dart' show DemandedPicture;

/// WHAT EACH FRAME OF A RUN SHOWS, read once a frame while the project
/// stands: the tracks' cuts and their transitions are the project's.
///
/// 🔬Read anew at every asking, they were 21% of the UI isolate's samples
/// while the conte played the Surface's 1500-cut test file — the budget's
/// walks ask some 9,000 steps each, a few walks a picture made (2026-12-04,
/// card conte-view-playback-costs-three-times-the-cpu-on-a-1500-cut-file).
///
/// 🚨KEPT BY THE STRETCH, NOT BY THE FRAME: frames one after another that
/// show the same pictures are one entry, so whoever walks the run passes
/// them by at once ([alikeTo]). ↩️Each frame was kept by itself, 32,768 at
/// most — and a walk of a longer film read every frame anew, each time
/// (2026-12-24, card a-long-films-conte-play-stands-still-as-the-window-
/// is-let-go-past).
class RunFrames {
  RunFrames({
    required Project Function() project,
    required bool Function() inFlight,
    required List<DemandedPicture> Function(int frame) read,
  }) : _project = project,
       _inFlight = inFlight,
       _read = read;

  final Project Function() _project;

  /// Whether a drag in flight moves the frames: nothing read under it is
  /// kept.
  final bool Function() _inFlight;

  final List<DemandedPicture> Function(int frame) _read;

  final _kept = IdentityMemo<_Stretches>();

  /// The pictures [frame] shows — the very list the frame before it is
  /// answered with, where it shows the same.
  List<DemandedPicture> at(int frame) => _inFlight()
      ? List.unmodifiable(_read(frame))
      : _stretchAt(frame).pictures;

  /// The first frame after [frame] not known to show what it does.
  int alikeTo(int frame) => _inFlight() ? frame + 1 : _stretchAt(frame).end;

  _Stretch _stretchAt(int frame) => _kept
      .resolve(identity: _project(), build: _Stretches.new)
      .at(frame, _read);
}

/// Frames from [start] up to [end] that show [pictures].
final class _Stretch {
  _Stretch(this.start, this.pictures) : end = start + 1;

  final int start;
  final List<DemandedPicture> pictures;
  int end;

  /// The one that starts where it ends, once read after it.
  _Stretch? next;

  bool holds(int frame) => frame >= start && frame < end;
}

final class _Stretches {
  final _byStart = SplayTreeMap<int, _Stretch>();

  /// The one asked last: a walk asks its frames one after another.
  _Stretch? _last;

  _Stretch at(int frame, List<DemandedPicture> Function(int frame) read) {
    if (_last case final last?) {
      if (last.holds(frame)) {
        return last;
      }
      if (last.next case final next? when next.holds(frame)) {
        return _last = next;
      }
    }
    final before = _byStart[_byStart.lastKeyBefore(frame + 1)];
    if (before != null && before.holds(frame)) {
      return _last = before;
    }
    return _last = _readOn(before, frame, List.unmodifiable(read(frame)));
  }

  /// [frame], which shows [pictures], after [before], the stretch before it:
  /// one frame more of it, or a stretch of its own.
  _Stretch _readOn(
    _Stretch? before,
    int frame,
    List<DemandedPicture> pictures,
  ) {
    final follows = before != null && before.end == frame;
    if (follows && listsMatch(before.pictures, pictures, _isOnePicture)) {
      before.end += 1;
      return before;
    }
    final stretch = _byStart[frame] = _Stretch(frame, pictures);
    if (follows) {
      before.next = stretch;
    }
    return stretch;
  }

  static bool _isOnePicture(DemandedPicture a, DemandedPicture b) =>
      identical(a.cut, b.cut) &&
      a.frameIndex == b.frameIndex &&
      a.paintPaper == b.paintPaper &&
      a.ghosts == b.ghosts;
}
