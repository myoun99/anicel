import 'package:flutter/foundation.dart';

import '../../models/cut.dart' show Cut;
import '../../models/cut_id.dart';
import '../../models/layer_id.dart';
import '../../models/onion_skin_settings.dart' show OnionSkinPlacement;
import '../../services/playback/frame_demand.dart'
    show DemandedPicture, standingPicturesOf;
import '../canvas/frame_on_canvas.dart' show CanvasFrameScreen;
import '../playback/frame_pictures.dart' show FramePictures;
import '../playback/moves_wait_for_their_pictures.dart';
import '../playback/picture_failure_report.dart';
import '../playback/playback_pictures.dart' show PictureState;

/// 🚨★★★A CANVAS THAT STANDS GOES TO A FRAME WITH ITS PICTURE — the law of
/// [MovesWaitForTheirPictures], its places the frames of the project's
/// cuts: a move of the playhead to a frame whose pictures are not there
/// leaves the session standing on the frame it shows — the playhead, the
/// timeline's current cell and the frame number with it — and lands, all
/// of it together, once they are. They are made at once, at the front of
/// the store's line ([FramePictures.makeShown]).
///
/// ↩️The playhead went at once and the canvas composed the frame as it
/// stood, at the canvas's own resolution, until its picture came: the same
/// frame composed twice, one after the other (🔬Surface Pro 11, S5_BA cut
/// 352: move → picture on screen p50 58 ms, 28 ms without, 11-18).
///
/// 🗣️H98 (유저 2026-11-26: 「레이어이동도 재생헤드가 진짜 그림 준비되면
/// 이동하는거랑 같은법 적용해서 준비되면 이동하도록? 레이어솔로하고
/// 다른레이어 이동하는 상황이라던가」): so does a move onto another row
/// ([moveToRow]) that changes what the canvas shows — the row, its eyes and
/// the screen stand where they are until the picture of the row it goes to
/// is made, and land together. ↩️The row and its eyes went at once, and
/// the canvas showed the row left until its picture came (🔬probe,
/// 2026-11-26: the solo's frame after a → b stood on b with the picture of
/// a).
class StandsWithItsPicture extends MovesWaitForTheirPictures {
  StandsWithItsPicture({
    required FramePictures Function() pictures,
    required Cut? Function() cut,
    required Cut? Function(CutId) cutById,
    required Cut Function(Cut cut, LayerId? row) stoodOn,
    required int Function() frame,
    required OnionSkinPlacement Function() placement,
    CanvasFrameScreen? Function()? shownOn,
    Object Function()? stand,
    void Function(VoidCallback seat)? passing,
  }) : this._(
         _CanvasFrames(
           pictures: pictures,
           cut: cut,
           cutById: cutById,
           stoodOn: stoodOn,
           frame: frame,
           placement: placement,
           shownOn: shownOn,
           stand: stand,
         ),
         passing ?? (seat) => seat(),
       );

  StandsWithItsPicture._(_CanvasFrames frames, this._passing)
    : _frames = frames,
      super(
        stood: frames.stood,
        isThere: frames.isThere,
        make: frames.make,
        drawAhead: frames.drawAhead,
      );

  final _CanvasFrames _frames;

  /// Seats a row on whose frame a move does not stay: it stands on another
  /// next ([StandingCelLayers.passing]).
  final void Function(VoidCallback seat) _passing;

  /// What the move that waits does as it lands, axis by axis — the row it
  /// seats and the frame it stands on, each the last asked: a move along
  /// one goes with the one along the other that waits. Of the move it was
  /// asked for alone ([_landingWaiting]).
  _Landing? _landing;

  /// Moves the playhead to [frame] of [inCut] — of the cut stood in, where
  /// none is named: [land] now, where its pictures are there or nothing
  /// shows them; once they are, else. The move after replaces it — but a
  /// row the one that waits seats, which it seats too where it stays in its
  /// cut and names no row: [onRow], the row [land] seats.
  ///
  /// 🗣️Q3 = stand (유저 2026-11-18 13:43, 「컷도 앞 컷에 서 있는다」): a move
  /// into another cut waits as one within a cut does — the cut, its row
  /// and the frame stand where they are until the frame it goes to is
  /// made, and land together. ↩️A cut switch landed at once, and the canvas
  /// composed the new cut's frame as it stood until its picture came.
  void moveTo(
    int frame,
    VoidCallback land, {
    CutId? inCut,
    LayerId? onRow,
  }) {
    final stood = _frames.cut();
    final into = inCut == null || inCut == stood?.id
        ? stood
        : _frames.cutById(inCut);
    if (into == null) {
      _landing = null;
      moveToPlace(null, land);
      return;
    }
    final seat = onRow == null && into == stood
        ? _landingWaiting?.seat
        : null;
    _go(
      (scope: (cut: into.id, row: onRow ?? seat?.row), at: frame),
      seat: seat,
      stand: land,
    );
  }

  /// Moves the canvas onto [row] of the cut stood in: [seat] — which seats
  /// it — now, where what the canvas shows there is what it shows ([stoodOn]
  /// says no eye moves) and no move onto a row waits; else as a move of the
  /// playhead, on the frame it stands on or goes to ([moveTo]).
  void moveToRow(LayerId row, VoidCallback seat) {
    final cut = _frames.cut();
    final stood = _frames.stood();
    if (cut == null || stood == null) {
      seat();
      return;
    }
    final waiting = _landingWaiting;
    if (waiting?.seat == null && identical(_frames.stoodOn(cut, row), cut)) {
      seat();
      return;
    }
    _go(
      (scope: (cut: cut.id, row: row), at: waiting?.to.at ?? stood.at),
      seat: (row: row, seat: seat),
      stand: waiting?.stand,
    );
  }

  /// [_landing], where it is the move that waits, in the cut stood in.
  _Landing? get _landingWaiting {
    final landing = _landing;
    final to = waiting?.to;
    return landing != null &&
            to == landing.to &&
            _cutOf(to!) == _frames.cut()?.id
        ? landing
        : null;
  }

  void _go(
    PicturePlace to, {
    required _Seat? seat,
    required VoidCallback? stand,
  }) {
    final landing = _landing = _Landing(to: to, seat: seat, stand: stand);
    moveToPlace(to, () {
      if (identical(_landing, landing)) {
        _landing = null;
      }
      switch (landing) {
        case _Landing(seat: (row: _, :final seat), stand: final stand?):
          _passing(seat);
          stand();
        case _Landing(:final seat, :final stand):
          seat?.seat();
          stand?.call();
      }
    });
  }

  /// The cut a move that waits goes into, where it is not the one stood in:
  /// null while none waits, or one waits within the cut stood in.
  CutId? get cutWaitedFor => switch (waiting) {
    (:final from, :final to) when _cutOf(to) != _cutOf(from) => _cutOf(to),
    _ => null,
  };
}

/// Where the canvas stands: a cut, and the row a move names in it — null,
/// the row it stands on, its eyes as they are.
typedef _Stand = ({CutId cut, LayerId? row});

CutId _cutOf(PicturePlace place) => (place.scope as _Stand).cut;

/// A row a move seats as it lands, and what seats it.
typedef _Seat = ({LayerId row, VoidCallback seat});

/// What a move does as it lands: [seat]s its row, then [stand]s on its
/// frame.
final class _Landing {
  _Landing({required this.to, required this.seat, required this.stand});

  final PicturePlace to;
  final _Seat? seat;
  final VoidCallback? stand;
}

/// The canvas's places: a frame of a cut, standing on a row of it, its
/// pictures the store's ([FramePictures]).
final class _CanvasFrames {
  _CanvasFrames({
    required FramePictures Function() pictures,
    required this.cut,
    required this.cutById,
    required this.stoodOn,
    required int Function() frame,
    required OnionSkinPlacement Function() placement,
    required CanvasFrameScreen? Function()? shownOn,
    required Object Function()? stand,
  }) : _pictures = pictures,
       _shownOn = shownOn,
       _stand = stand,
       _frame = frame,
       _placement = placement;

  final FramePictures Function() _pictures;
  final Cut? Function() cut;

  /// The cut with an id, anywhere in the project — where a move goes.
  final Cut? Function(CutId) cutById;

  /// A cut as the canvas shows it standing on a row of it — itself where
  /// none is named (`VisibilitySolo.cutStoodOn`).
  final Cut Function(Cut cut, LayerId? row) stoodOn;

  final int Function() _frame;
  final OnionSkinPlacement Function() _placement;

  /// The screen the canvas shows its frame on — null while none does.
  final CanvasFrameScreen? Function()? _shownOn;

  /// Where the playhead stands, as that screen is told of it.
  final Object Function()? _stand;

  /// The frame the session stands on, in the cut stood in.
  PicturePlace? stood() => switch (cut()) {
    final cut? => (scope: (cut: cut.id, row: null), at: _frame()),
    null => null,
  };

  /// The cut a canvas standing on [place] shows.
  Cut? _cutAt(PicturePlace place) {
    final (:cut, :row) = place.scope as _Stand;
    return switch (cutById(cut)) {
      final there? => stoodOn(there, row),
      null => null,
    };
  }

  /// Whether every picture a canvas standing on [place] shows is there, or
  /// will not come.
  bool isThere(PicturePlace place) {
    final cut = _cutAt(place);
    if (cut == null) {
      return true;
    }
    final shown = standingPicturesOf(cut, place.at, _placement());
    final over = shown.over;
    return _isThere(shown.frame) && (over == null || _isThere(over));
  }

  bool _isThere(DemandedPicture picture) =>
      _pictures().standingOf(picture).state != PictureState.toCome;

  /// Draws [place]'s pictures on the canvas's screen, unseen
  /// ([CanvasFrameScreen.drawAhead]).
  Future<PutUp>? drawAhead(PicturePlace place) {
    final (cut, stand) = (_cutAt(place), _stand);
    if (cut == null || stand == null) {
      return null;
    }
    return _shownOn
        ?.call()
        ?.drawAhead(standingPicturesOf(cut, place.at, _placement()).frame)
        ?.then((putUp) => () => putUp(stand()));
  }

  /// Makes [place]'s pictures at once.
  Future<void> make(
    PicturePlace place, {
    required bool Function() givenUp,
  }) async {
    final cut = _cutAt(place);
    if (cut == null) {
      return;
    }
    final pictures = _pictures();
    final shown = standingPicturesOf(cut, place.at, _placement());
    await Future.wait([
      for (final picture in [shown.frame, ?shown.over])
        if (!_isThere(picture)) _madeNow(pictures, picture, givenUp),
    ]);
  }

  /// [picture] made now for a move — given up where its making threw, as
  /// a screen's own making gives up (`FramePictureView`).
  Future<void> _madeNow(
    FramePictures pictures,
    DemandedPicture picture,
    bool Function() givenUp,
  ) => pictures
      .makeShown(
        pictures.stackOf(picture),
        picture,
        shouldAbort: givenUp,
        // Kept as the canvas that goes to the frame keeps them where it
        // makes it itself (`FramePictureView`, a screen that draws live):
        // the pen's steps patch into them (🔬S5_BA cut 352, Surface Pro 11:
        // with the cels in hand p50 83–154 ms to the picture, 186 ms not
        // kept, 249 ms where the canvas made it itself, 11-18) — this the
        // canvas it moves stands as (`FramePictureView.standsAs`).
        canvas: this,
      )
      .then<void>(
        (_) {},
        onError: (Object error, StackTrace stack) {
          pictures.noteFailure(picture, error: error);
          reportPictureFailure(
            (error, stack),
            library: 'stands with its picture',
            doing: 'making the frame a move waits for',
            of: (cut: picture.cut, frameIndex: picture.frameIndex),
          );
        },
      );
}
