import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/display_filter.dart' show PictureLanding;
import '../../models/canvas_viewport.dart';
import '../engine_screen_texture.dart' show PicturesLeftUp;
import '../sliced_value_listenable_builder.dart' show SlicedListenableBuilder;
import '../told_outside_the_build.dart';
import 'ants_in_the_picture.dart';
import 'viewport_canvas_transform.dart';

/// The whole device pixels a picture drawn through [drawnFor] is moved by
/// to stand where the view [now] lays it, on a screen of [devicePixelRatio],
/// a picture landed as [landing] says ([landedViewport]) — null where the
/// view has zoomed, turned or flipped since: the picture
/// stands as drawn till the next is up. Moved with the view there, it would
/// be shown stretched or turned by Flutter meanwhile.
///
/// On whole device pixels: a texel stays a device pixel.
(double, double)? panSince(
  CanvasViewport drawnFor,
  CanvasViewport now,
  double devicePixelRatio, {
  required PictureLanding landing,
}) {
  final snapped = landedViewport(now, devicePixelRatio, landing);
  if (drawnFor.copyWith(panX: snapped.panX, panY: snapped.panY) != snapped) {
    return null;
  }
  return (
    ((snapped.panX - drawnFor.panX) * devicePixelRatio).roundToDouble(),
    ((snapped.panY - drawnFor.panY) * devicePixelRatio).roundToDouble(),
  );
}

/// The view a picture drawn through [drawnFor] stands at on the screen,
/// moved by [pan] — whole device pixels on a screen of [devicePixelRatio]
/// ([panSince]).
CanvasViewport viewMovedBy(
  CanvasViewport drawnFor,
  (double, double) pan,
  double devicePixelRatio,
) {
  final (x, y) = pan;
  return drawnFor.copyWith(
    panX: drawnFor.panX + x / devicePixelRatio,
    panY: drawnFor.panY + y / devicePixelRatio,
  );
}

/// A picture on the canvas: the view it stands at, the view being [now]
/// ([viewMovedBy] — the view as it is, where it shows none).
abstract interface class StandingPicture {
  CanvasViewport standingFor(CanvasViewport now);

  /// What it holds of what lies over it where it is seen beneath the window,
  /// as that says of itself (`FramePictureView.overBeneath`) — null where it
  /// holds none.
  Object? get heldBeneath;

  /// Whether it was drawn to be seen beneath the window: what lies over the
  /// canvas there is in it, the ants among it ([AntsInThePicture]).
  bool get isDrawnToBeBeneath;
}

/// 🚨★★★WHAT IS DRAWN OVER THE CANVAS IS DRAWN THROUGH THE VIEW ITS PICTURE
/// STANDS AT — one clock for the picture and everything on it.
///
/// 🗣️a-pan-moves-the-overlays-before-the-canvas-Q1 (유저 2026-11-15): 「(다)
/// 오버레이를 그림에 맞춰 늦춘다」. A frame is up once the GPU has finished
/// it ([ScreenTexture.present]), and through a zoom, a turn or a flip the
/// picture stands as drawn till then — so what is drawn over it waits for
/// it, and the two move as one body. 관제 (11-16): every one of the family
/// that stands on the canvas's coordinates keeps this clock — the stage's
/// planes, the guides, the camera's frame, the fade, the ants, the boxes —
/// and nothing that follows the hand does (the app's cursor, the pen's
/// mapping, a box carried by the pen: 11-12 「어긋나는거 ok」).
///
/// The picture is the one that carries the overlays
/// ([FramePictureView.carriesTheOverlays]) — on a panel's paper, every
/// picture laid on it, which go up together ([PaperWithItsPictures]); with
/// none carrying them, the view as it is.
final class PictureUpView extends ChangeNotifier {
  /// The pictures that carry the overlays, the one that came last last.
  final List<StandingPicture> _pictures = [];

  /// The picture that carries the overlays, if one does — the one that
  /// came last.
  @visibleForTesting
  StandingPicture? get debugCarrier => _pictures.lastOrNull;

  /// The view what is drawn over the canvas is drawn through, the view
  /// being [now]: where the carrier that came last stands — or, where it
  /// stands at [now], one that came before it stands. Pictures that go up
  /// together stand at one view ([PicturesUpTogether]); one that shows no
  /// frame yet, a window just come on the paper, stands at [now].
  CanvasViewport standing(CanvasViewport now) {
    for (final picture in _pictures.reversed) {
      final standing = picture.standingFor(now);
      if (standing != now) {
        return standing;
      }
    }
    return now;
  }

  /// What the picture up holds of what lies over it where it is seen beneath
  /// the window ([StandingPicture.heldBeneath]): what is drawn over the canvas
  /// draws that itself where it holds none, and what goes with it as it is in
  /// that picture where it does.
  Object? get heldBeneath {
    for (final picture in _pictures) {
      if (picture.heldBeneath case final held?) {
        return held;
      }
    }
    return null;
  }

  /// The ants on the canvas: told by the hand that draws a line and by the
  /// selection that stands (`AntsMarch`), and laid by the picture where it
  /// is seen beneath the window.
  final AntsInThePicture ants = AntsInThePicture();

  /// Whether the picture up holds [ants], and what is drawn over the canvas
  /// draws none of them.
  bool get holdsTheAnts =>
      _pictures.any((picture) => picture.isDrawnToBeBeneath);

  /// [picture] carries the overlays from now on ([_told]).
  void carriedBy(StandingPicture picture) {
    _pictures
      ..remove(picture)
      ..add(picture);
    _told();
  }

  /// [picture] carries them no more ([_told]).
  void letGoOf(StandingPicture picture) {
    if (_pictures.remove(picture)) {
      _told();
    }
  }

  /// The picture stands at another view, the view as it was: a frame up
  /// ([_told]).
  void moved() => _told();

  /// Tells what is drawn over the canvas that the view it stands at moved —
  /// at once, but where the app's frame is being built, laid out or
  /// painted: once that frame is done.
  ///
  /// 🚨A CARRIER COMES OR GOES as a picture's box is built or let go, and a
  /// frame goes up in the paint that drew it on a screen that shows it as
  /// soon as it is drawn (`ScreenTexture.debugOnSurface`): where nothing
  /// may be built again. ↩️Told none till 2026-11-16: a run seen through
  /// the camera let the frame's picture go of them, and they stood on at
  /// the view it was last up at
  /// (a_cut_played_alone_plays_on_the_canvas_test.dart).
  void _told() => tellOutsideTheBuild(() {
    if (!_disposed) {
      notifyListeners();
    }
  });

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    ants.dispose();
    super.dispose();
  }
}

/// 🚨★★★THE PICTURES OF ONE CANVAS GO UP TOGETHER: a frame the GPU has
/// finished goes up once every other frame of the canvas's pictures being
/// drawn meanwhile has finished too, or failed.
///
/// 🗣️관제 2026-11-16 (a-pan-moves-the-overlays-before-the-canvas (ㄱ)): 「덮는
/// 어니언 = 묶는다」 — the card's title is 「캔버스에 보이는 것은 한 몸으로」,
/// and the ghosts over the frame, on a texture of their own, are seen on
/// the canvas. Each picture is put up once the GPU has finished it
/// ([ScreenTexture.present]): two drawn for one view of a zoom came up a
/// frame apart where one finished later.
///
/// A frame drawn alone — a stroke's step, the ghosts standing — waits for
/// nothing; one drawn beside another waits for the slower.
/// ⛔Not one texture for the frame and its ghosts: the frame's every step
/// would composite the ghosts again, on the path a stroke takes.
final class PicturesUpTogether {
  /// The frames being drawn that have not gone up.
  int _drawing = 0;

  /// The frames finished, each waiting for the rest.
  final List<Completer<void>> _finished = [];

  /// What waits for every frame being drawn to be up ([beingDrawn]).
  Completer<void>? _allUp;

  /// Whether the canvas's own picture is seen beneath the window
  /// (`BeneathTheWindow`), told by the box that shows it: a step drawn is
  /// seen then in no frame of the app's, so a stroke's waits for none
  /// (`_BrushEditOverlay._askTheNextStep`).
  bool seenBeneath = false;

  /// Whether that box's layer is one that may lay the hole it is seen through
  /// (`SeenThroughAHole`), said as the box is painted: whether it does,
  /// [seenBeneath], is known only as the frame is put together.
  bool mayLayAHole = false;

  /// The picture each was told of last as it is ([seenBeneath],
  /// [mayLayAHole]): on a panel's paper every window's box tells, and one is
  /// seen beneath the window.
  Object? _seenBeneath;
  Object? _mayLayAHole;

  /// Told by [picture]'s box whether it [is] seen beneath the window.
  void isSeenBeneath(Object picture, bool is_) {
    if (is_ || _seenBeneath == null || identical(_seenBeneath, picture)) {
      seenBeneath = is_;
      _seenBeneath = is_ ? picture : null;
    }
  }

  /// Told by [picture]'s box whether its layer may lay [aHole].
  void mayLay(Object picture, {required bool aHole}) {
    if (aHole || _mayLayAHole == null || identical(_mayLayAHole, picture)) {
      mayLayAHole = aHole;
      _mayLayAHole = aHole ? picture : null;
    }
  }

  /// The frames of the canvas's pictures being drawn now, as one: ends
  /// once every one of them has gone up, or failed — null where none is
  /// being drawn.
  Future<void>? get beingDrawn {
    if (_drawing == 0) {
      return null;
    }
    return (_allUp ??= Completer<void>()).future;
  }

  /// The steps up as they went to the GPU that it has still to be through
  /// with, oldest first, each by when it is ([goesAhead]).
  final List<Future<void>> _ahead = [];

  /// How many steps are on their way beside the next at the most
  /// ([aStepWaitsFor]).
  ///
  /// 🚨ONE, SO THAT NONE PILE UP (card the-galaxy-tab-canvas-went-slow-on-
  /// build-1095, `_BrushEditOverlay.stepPendingOverlayDabs`): two are enough
  /// for one to be made while the other is drawn.
  static const int _besideTheNext = 1;

  /// A step of a stroke is up, though the GPU is not [through] with it: seen
  /// beneath the window once it is, whatever the app does
  /// (`ScreenTexture.present`). A step that failed is through as well — who
  /// drew it says so.
  void goesAhead(Future<void> through) {
    final over = through.then<void>((_) {}, onError: (Object _) {});
    _ahead.add(over);
    _oneIsDrawn();
    unawaited(over.then((_) => _ahead.remove(over)));
  }

  /// What a stroke's next step waits for (`_BrushEditOverlay._stepNow`):
  /// every frame being drawn to be up, or the oldest of the steps gone ahead
  /// to be through where as many are on their way as may be — null where it
  /// goes now.
  Future<void>? get aStepWaitsFor =>
      beingDrawn ?? (_ahead.length > _besideTheNext ? _ahead.first : null);

  /// When all drawn so far is up and through with — null where it is now.
  Future<void>? get allSeen => beingDrawn ?? _ahead.lastOrNull;

  /// What waits for the next to be drawn ([theNextDrawn]).
  Completer<void>? _nextDrawn;

  /// Ends once one more is drawn than are by now: a step turned back for a
  /// surface is drawn once one is to be had, in no frame of the app's
  /// (`ScreenTexture`).
  Future<void> get theNextDrawn => (_nextDrawn ??= Completer<void>()).future;

  void _oneIsDrawn() {
    final waited = _nextDrawn;
    _nextDrawn = null;
    waited?.complete();
  }

  /// [done] — a frame of one of the canvas's pictures, finishing on the
  /// GPU — as the frame goes up ([ScreenTexture.present]).
  Future<void> joined(Future<void> done) {
    _drawing += 1;
    _oneIsDrawn();
    final up = Completer<void>();
    unawaited(
      done.then(
        (_) {
          _finished.add(up);
          _letUp();
        },
        onError: (Object error, StackTrace stack) {
          _drawing -= 1;
          up.completeError(error, stack);
          _letUp();
        },
      ),
    );
    return up.future;
  }

  void _letUp() {
    if (_finished.length < _drawing) {
      return;
    }
    final finished = [..._finished];
    _finished.clear();
    _drawing -= finished.length;
    for (final up in finished) {
      up.complete();
    }
    // After the frames: each is up before what waited for them all goes.
    if (_drawing == 0) {
      final allUp = _allUp;
      _allUp = null;
      allUp?.complete();
    }
  }
}

/// Where the pictures of a canvas find its [PictureUpView], and go up
/// [together].
class PictureUpViewScope extends InheritedWidget {
  const PictureUpViewScope({
    super.key,
    required this.view,
    required this.together,
    this.picturesLeftUp,
    this.panelsView,
    required super.child,
  });

  final PictureUpView view;
  final PicturesUpTogether together;

  /// Where the canvas's picture is left up for the screen that takes its
  /// place ([PicturesLeftUp]) — none where null.
  final PicturesLeftUp? picturesLeftUp;

  /// The view of a panel's paper as it is, as [view] is asked with it —
  /// what lays the pictures laid on the paper where they lie, each on a box
  /// of its own (a sheet's ink window, `LiveCelScreen`), and what each
  /// stands for to what is drawn with it ([PaperWithItsPictures]). Null
  /// where the canvas's pictures are boxes the panel's own.
  final CanvasViewport? panelsView;

  static PictureUpViewScope? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PictureUpViewScope>();

  static PictureUpView? maybeOf(BuildContext context) => _of(context)?.view;

  static PicturesUpTogether? togetherOf(BuildContext context) =>
      _of(context)?.together;

  static PicturesLeftUp? picturesLeftUpOf(BuildContext context) =>
      _of(context)?.picturesLeftUp;

  /// The paper's view and its clock, where the pictures are laid on a
  /// panel's paper ([panelsView]) — null where they are not.
  static ({CanvasViewport view, PictureUpView clock})? paperOf(
    BuildContext context,
  ) {
    final scope = _of(context);
    final view = scope?.panelsView;
    return scope == null || view == null
        ? null
        : (view: view, clock: scope.view);
  }

  @override
  bool updateShouldNotify(PictureUpViewScope oldWidget) =>
      !identical(view, oldWidget.view) ||
      !identical(together, oldWidget.together) ||
      !identical(picturesLeftUp, oldWidget.picturesLeftUp) ||
      panelsView != oldWidget.panelsView;
}

/// The views a panel's paper is seen through: the view as it is, which a
/// pen and the next frame of each picture laid on the paper go by, and the
/// one those pictures stand at ([PictureUpView]).
typedef PaperViews = ({CanvasViewport live, CanvasViewport shown});

/// 🚨★★★A PANEL'S PAPER AND THE PICTURES LAID ON IT ARE ONE BODY (F-673,
/// 유저 2026-12-09: 「타임시트용지패널이나 콘티용지패널이나 컷봉투패널등
/// 캔버스 베이스패널에 그린 잉크가 패널 줌 조작할때마다 위치가 크게
/// 흔들림」) — the canvas's law ([PictureUpView], 🗣️a-pan-moves-the-overlays-
/// before-the-canvas-Q1 「(다) 오버레이를 그림에 맞춰 늦춘다」) on the paper
/// panels: the timesheet's sheet and gap, the conte, the cut envelope, the
/// viewers.
///
/// What [builder] lays on the paper of [view] — its view as it is, as the
/// paper's units read it — finds here the clock its pictures carry, each a
/// box of its own laid where the view puts it, all of them going up
/// together with the panel's others (`LiveCelScreen`), and is built again
/// as they stand at another view.
///
/// 🚨★★★AND FOR NOTHING ELSE THE CLOCK TELLS. ↩️Built at all of it, the
/// paper was painted again as a picture on it went beneath the window, which
/// the clock tells too: another paper than the picture had taken along
/// (`PaperUnderInk`), so it came back into the app's frames, rested, went
/// beneath, and so on for as long as nobody did anything — and a stroke begun
/// meanwhile waited for the app's frames (2027-01-01, card F-778).
class PaperWithItsPictures extends StatefulWidget {
  const PaperWithItsPictures({
    super.key,
    required this.view,
    required this.builder,
  });

  final CanvasViewport view;
  final Widget Function(BuildContext context, PaperViews views) builder;

  @override
  State<PaperWithItsPictures> createState() => _PaperWithItsPicturesState();
}

class _PaperWithItsPicturesState extends State<PaperWithItsPictures> {
  final PictureUpView _clock = PictureUpView();

  /// What the paper's pictures go up together by where the panel names
  /// none.
  final PicturesUpTogether _together = PicturesUpTogether();

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final panel = PictureUpViewScope._of(context);
    return PictureUpViewScope(
      view: _clock,
      together: panel?.together ?? _together,
      picturesLeftUp: panel?.picturesLeftUp,
      panelsView: widget.view,
      child: SlicedListenableBuilder<CanvasViewport>(
        listenable: _clock,
        slice: () => _clock.standing(widget.view),
        builder: (context, shown) =>
            widget.builder(context, (live: widget.view, shown: shown)),
      ),
    );
  }
}
