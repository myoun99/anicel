import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;

import '../../models/cut_id.dart';
import '../canvas/frame_on_canvas.dart';
import '../playback/canvas_playback_controller.dart' show PlaybackScope;
import '../../services/playback/playback_frame_mapping.dart'
    show PlaybackPosition;
import 'playback_own_frame.dart';
import 'playback_rig.dart';
import 'session_roles.dart';

/// Where the playhead stands, as both axes draw it: handed to the canvas
/// with the frame it shows there ([CanvasStand]), and told apart by
/// identity — a frame come back to is another stand, its picture up the
/// time before or not.
final class PlayheadStand {
  PlayheadStand._(this._place, this._trackFrame);

  final _Place _place;

  /// The frame of the cut stood in.
  int get cutFrame => _place.cutFrame;

  /// The track's frame, moved with an edit of the track that leaves the
  /// playhead on its cut's frame.
  int? _trackFrame;

  /// Whether a frame of the app's has been made since the playhead came
  /// here — and the canvas, where it goes there, been handed its frame.
  bool _aFramePassed = false;
}

/// The frame a stand is on: the cut's own — and the film's, where the
/// canvas shows the film (a run of it, a gap parked in).
typedef _Place = ({CutId? cut, int cutFrame, int? filmFrame});

/// WHERE THE PLAYHEAD IS DRAWN, as the two value channels a frame axis
/// reads it from: [cutFrame] for the axes that count the active cut's own
/// frames (the timeline, the x-sheet, and the row either folds into), and
/// [trackFrame] for the one that counts the track's (the storyboard, and
/// the row it folds into).
///
/// 🚨ONE OBJECT FOR A PANEL AND FOR THE ROW IT FOLDS INTO (유저 2026-09-27,
/// folded-row-playhead-during-playback-Q1: 「재생을 따른다」 — 「접힌
/// 오버레이도 재생헤드나 인덱스나 스크롤이동이나 다 구조적으로 동기화」).
/// Each tab host used to derive its own channel, and the folded row — built
/// by the workspace, not by either host — had only the editing cursor to
/// read: it stood where playback had started while the open panel ran with
/// the film (measured 09-27: playing frame 150, folded playhead 0).
///
/// 🚨★★★DRAWN FOR THE FRAME THE CANVAS SHOWS ([FrameOnCanvas]; D7-2-Q4, 유저
/// 2026-12-19: 「눈금자가 캔버스를 따라간다」): a channel moves as the picture
/// of the frame the playhead went to goes up, in the frame that shows it —
/// at once where no canvas shows one, or where the canvas draws nothing for
/// the move. ⛔Where the playhead STANDS is not asked here: a verb asks
/// [cutFrameNow] · [trackFrameNow].
///
/// ⚠️[cutFrame] goes into another cut with the timeline's rows, which are
/// that cut's at once: the cut left's frame over them would be a frame of
/// neither. [trackFrame], of an axis every cut lies on, goes with the
/// picture there too.
///
/// Cheap per tick on purpose: a tick reads playback's own position, and the
/// track's layout is [TimelineAccess.trackFrameAxis]'s memo. Both channels
/// are value notifiers, so a tick that leaves one where it stands fires
/// nothing on it.
class PlayheadCursors {
  PlayheadCursors({
    required ProjectAccess project,
    required SelectionAccess selection,
    required TimelineAccess timeline,
    required PlaybackRig playbackRig,
  }) : _project = project,
       _selection = selection,
       _timeline = timeline,
       _playbackRig = playbackRig {
    // Answered at construction, so a teardown never builds a channel only
    // to dispose it.
    sync();
    canvas.addListener(_draw);
  }

  final ProjectAccess _project;
  final SelectionAccess _selection;
  final TimelineAccess _timeline;
  final PlaybackRig _playbackRig;

  /// The screen the canvas shows its frame on: what is drawn by the
  /// playhead is drawn for the frame up there.
  final FrameOnCanvas canvas = FrameOnCanvas();

  late final ValueNotifier<int> _cutFrame = ValueNotifier<int>(cutFrameNow());
  late final ValueNotifier<int?> _trackFrame = ValueNotifier<int?>(
    trackFrameNow(),
  );

  /// Where the playhead stands: what a canvas is handed with the frame it
  /// shows there ([CanvasStand]).
  PlayheadStand get stand => _stand;
  late PlayheadStand _stand = PlayheadStand._(_placeNow(), trackFrameNow());

  /// Where it is drawn — [stand], or one before it whose picture is the one
  /// up.
  late PlayheadStand _drawnAt = _stand;

  /// The stands whose pictures are still to come up, [stand] last.
  final List<PlayheadStand> _toCome = [];

  /// [stand], and the one whose picture is up: what Flutter lays over the
  /// canvas is shown as it was laid for that one (`ShownWithThePicture`).
  ValueListenable<StandShown> get shown => _shown;
  late final ValueNotifier<StandShown> _shown = ValueNotifier(_shownNow);

  StandShown get _shownNow => (stands: _stand, up: _drawnAt);

  /// The active cut's frame the playhead stands on — what the timeline's
  /// playhead, rulers and lane values follow, and the row the timeline folds
  /// into with them. Playback ticks and editing seeks land HERE — never as a
  /// panel rebuild; that is the whole playback-performance architecture.
  ///
  /// ↩️F-587 (유저 2026-11-13): 「재생중에는 바꾸지않고 재생전 마지막 상태
  /// 유지」 — a lane's values follow it as a HAND moves it. A run's ticks
  /// still land here for the playhead and the rulers; what a rail's row
  /// shows of the frame is not asked until the run ends
  /// (`PlaybackStillness`).
  ValueListenable<int> get cutFrame => _cutFrame;

  /// The track's frame the storyboard draws its playhead on; null when
  /// there is nowhere to draw it (no cut and no parking).
  ValueListenable<int?> get trackFrame => _trackFrame;

  /// [cutFrame]'s answer, asked now: the frame of the cut's own playback
  /// stands on while it plays ([ownFrameOf]), the editing playhead
  /// otherwise.
  int cutFrameNow() {
    final editing = _selection.currentFrameIndex;
    final playing = _playbackRig.playback.globalFrameIndexListenable.value;
    if (playing == null) {
      return editing;
    }
    final position = _playbackRig.playback.position;
    if (position != null) {
      return ownFrameOf(position);
    }
    return _playbackRig.playback.isPastTheFilm
        ? runwayFrameAt(playing) ?? editing
        : editing;
  }

  /// The frame of the active cut's own at the track's [trackFrame], over its
  /// end where that is — its runway, which a take may be begun on past the
  /// film ([CanvasPlaybackController.roll]); null with no cut active.
  int? runwayFrameAt(int trackFrame) {
    final cutId = _project.activeCutId;
    final axis = _timeline.trackFrameAxis();
    final entry = cutId == null ? null : axis.entryFor(cutId);
    return entry == null ? null : axis.localIn(entry, trackFrame);
  }

  /// The frame of its cut's OWN a playing [position] stands on
  /// ([playbackOwnFrameOf]) — the run's own, or the last it handed on at a
  /// stop.
  int ownFrameOf(PlaybackPosition position) => playbackOwnFrameOf(
    position,
    playback: _playbackRig.playback,
    axis: _timeline.trackFrameAxis(),
  );

  /// [trackFrame]'s answer, asked now: the playback position while playback
  /// is active (an activeCut-scope playlist is rebased to frame 0, so it is
  /// mapped through the cut's slot on the track), the editing playhead
  /// otherwise. An over-end playhead on the track's LAST cut stays
  /// unclamped — it lives in the endless runway, exactly like the timeline
  /// shows it.
  int? trackFrameNow() {
    final playback = _playbackRig.playback;
    // All-cuts playback speaks TRACK-GLOBAL frames directly — including the
    // GAP frames between cuts, where there is no cut position to map
    // through (R10-⑤: the ruler must keep moving through gaps).
    if (playback.isActive && playback.scope == PlaybackScope.allCuts) {
      final global = playback.globalFrameIndexListenable.value;
      if (global != null) {
        return global;
      }
    }
    final axis = _timeline.trackFrameAxis();
    final position = playback.isActive ? playback.position : null;
    if (position == null) {
      // Editing playhead: a GAP PARKING reads its exact stored global
      // (R16-⑥); otherwise the playhead clamps to the CUT's last frame
      // (UI-R9 #4 — the timeline's over-end runway is a clipped view of
      // the cut, never the trailing gap). No cut + no parking = no playhead.
      // ★The storyboard's flip starts from this very answer.
      return axis.storyboardFrameOf(
        parkedGlobalFrame: _timeline.editingSession.gapGlobalFrame,
        activeCutId: _project.activeCutId,
        localFrame: _selection.currentFrameIndex,
      );
    }
    // A cut played alone: its playlist frame is the cut's own, shown where
    // the storyboard shows the cut — inside its block.
    return axis.clampedToCutGlobalOf(position.cutId, position.localFrameIndex);
  }

  /// The film's frame where the canvas shows the film and not the cut: a
  /// run of it, or a gap the playhead is parked in.
  int? _filmFrameNow() {
    final playback = _playbackRig.playback;
    return playback.isActive && playback.scope == PlaybackScope.allCuts
        ? playback.globalFrameIndexListenable.value
        : _timeline.editingSession.gapGlobalFrame;
  }

  _Place _placeNow() => (
    cut: _project.activeCutId,
    cutFrame: cutFrameNow(),
    filmFrame: _filmFrameNow(),
  );

  /// Re-answers where the playhead stands — the session wires this to every
  /// channel it can move on — and where it is drawn.
  void sync() {
    final place = _placeNow();
    if (place != _stand._place) {
      _stand = PlayheadStand._(place, trackFrameNow());
      _toCome.add(_stand);
    } else {
      _stand._trackFrame = trackFrameNow();
    }
    _draw();
  }

  /// Draws the playhead for the picture the canvas shows ([_seen]), and
  /// asks again once the app's frame the move is built in is made.
  void _draw() {
    if (_seen() case final seen?) {
      _drawnAt = seen;
      _toCome.removeRange(0, _toCome.indexOf(seen) + 1);
    }
    final ofThisCut = _drawnAt._place.cut == _stand._place.cut;
    _cutFrame.value = (ofThisCut ? _drawnAt : _stand).cutFrame;
    _trackFrame.value = _drawnAt._trackFrame;
    _shown.value = _shownNow;
    if (_toCome.isNotEmpty && !identical(_askedAfter, _stand)) {
      final asked = _askedAfter = _stand;
      SchedulerBinding.instance
        ..addPostFrameCallback((_) {
          asked._aFramePassed = true;
          if (!_disposed) {
            _draw();
          }
        })
        ..ensureVisualUpdate();
    }
  }

  /// The stand [_draw] asked after the app's frame for last.
  PlayheadStand? _askedAfter;

  /// The stand whose picture the canvas shows: [stand] where nothing is to
  /// come, where no canvas shows a frame, and where the canvas has nothing
  /// to put up for it — handed its frame, or a frame of the app's made
  /// since and it was not. Null where what it shows is of none to come.
  PlayheadStand? _seen() {
    final screen = canvas.screen;
    final up = screen?.standUp;
    if (_toCome.isEmpty || screen == null || up == null) {
      return _stand;
    }
    final nothingToCome = identical(screen.standHanded, _stand)
        ? !screen.isOnItsWay
        : _stand._aFramePassed && !canvas.awaitsTheFilm;
    if (nothingToCome) {
      return _stand;
    }
    for (final stand in _toCome) {
      if (identical(stand, up)) {
        return stand;
      }
    }
    return null;
  }

  bool _disposed = false;

  void dispose() {
    _disposed = true;
    canvas.dispose();
    _cutFrame.dispose();
    _trackFrame.dispose();
    _shown.dispose();
  }
}
