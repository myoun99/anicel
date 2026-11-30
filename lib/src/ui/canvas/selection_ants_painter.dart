import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/material.dart';

import '../../models/canvas_point.dart';
import '../../models/canvas_viewport.dart';
import '../../services/canvas_selection.dart';
import '../../services/canvas_selection_region.dart';
import '../../services/guide_geometry.dart' show GuideTransform;
import '../../services/viewport_transform_matrix.dart';
import '../dashed_path.dart';
import '../theme/app_theme.dart';
import '../repaint_props.dart';
import '../timeline/memo_token.dart';
import 'box_chrome.dart';
import 'canvas_viewport_offset.dart';

/// The committed selection a painter's ants go round — [shape], none while
/// there is none — and what says whose ants are up ([told]).
typedef CommittedAnts = ({AntsShape? shape, AntsOnceTold told});

/// The committed selection as the screen shows it this frame — equal where
/// the same is shown the same way, so a painter built again for it does not
/// repaint.
sealed class AntsShape {
  const AntsShape();

  /// The selection as it stands on the screen this frame.
  CanvasSelectionRegion get region;
}

/// The selection standing: its ants are up once its runs are told
/// ([AntsOnceTold]).
final class AntsStanding extends AntsShape {
  const AntsStanding(this.region);

  @override
  final CanvasSelectionRegion region;

  @override
  bool operator ==(Object other) =>
      other is AntsStanding && other.region == region;

  @override
  int get hashCode => Object.hash(AntsStanding, region);
}

/// The selection as an open box shows it ([region], a region anew): up as
/// it stands, in the frame the box moves it.
final class AntsThroughTheBox extends AntsShape {
  const AntsThroughTheBox(this.region);

  @override
  final CanvasSelectionRegion region;

  @override
  bool operator ==(Object other) =>
      other is AntsThroughTheBox && other.region == region;

  @override
  int get hashCode => Object.hash(AntsThroughTheBox, region);
}

/// The selection as an open box that only MOVES it shows it: [standing]
/// moved [by] whole canvas pixels — the offset the box's floats are drawn
/// at, their own pixels unresampled — and [region] where the box shows it,
/// up as [AntsThroughTheBox] is where [standing]'s runs are not told.
final class AntsMovedByTheBox extends AntsShape {
  const AntsMovedByTheBox({
    required this.standing,
    required this.by,
    required this.region,
  });

  final CanvasSelectionRegion standing;
  final CanvasPoint by;

  @override
  final CanvasSelectionRegion region;

  @override
  bool operator ==(Object other) =>
      other is AntsMovedByTheBox &&
      other.standing == standing &&
      other.by == by &&
      other.region == region;

  @override
  int get hashCode => Object.hash(standing, by, region);
}

/// The selection as an open box that does more than move what it holds
/// shows it, by the pixels on the screen: [region] where the box takes it
/// now; for each float, the selection its resample on the screen was shown
/// with ([shown], `FloatResampleShown.selection`) — null for one drawn as
/// its own pixels —; and where every float is drawn as its own pixels at
/// one offset of whole canvas pixels, that offset ([by]) and the selection
/// it moves ([standing]). Nothing floating, [shown] is empty.
final class AntsWithThePixels extends AntsShape {
  const AntsWithThePixels({
    required this.region,
    required this.shown,
    required this.standing,
    this.by,
  });

  @override
  final CanvasSelectionRegion region;

  final List<CanvasSelectionRegion?> shown;
  final CanvasSelectionRegion standing;
  final CanvasPoint? by;

  @override
  bool operator ==(Object other) =>
      other is AntsWithThePixels &&
      other.region == region &&
      listEquals(other.shown, shown) &&
      other.standing == standing &&
      other.by == by;

  @override
  int get hashCode =>
      Object.hash(region, Object.hashAll(shown), standing, by);
}

/// The ants up: [region]'s outline moved [by] canvas pixels.
typedef AntsUp = ({CanvasSelectionRegion region, CanvasPoint by});

/// 🚨★WHOSE ANTS ARE UP: a selection's whose runs are told (card
/// the-ui-isolate-still-waits-for-the-gpu-in-places W3 「선택 런」, -Q1 ·
/// -Q3 = A: what a reader will ask of the GPU is told before it asks, and
/// the UI's thread waits for no GPU). A selection the ants are handed asks
/// its runs ahead ([CanvasSelectionRegion.askRunsAhead]), and no frame walks
/// its outline till they are told: the last one told stays up meanwhile,
/// none where there was none — 🗣️I-69-Q4ⓒ: a LATE one, never one waited
/// for — and from the frame after they are told, its own. Handed none,
/// none is up at once, with nothing to wait for, and nothing asked before
/// comes back up.
///
/// ↩️Till 2026-11-26 a new selection's ants walked its outline in the frame
/// it stood in, before its runs were told, and that walk waited on the UI's
/// thread for the GPU (`EngineSelectionMasks.runs`).
///
/// Runs refused ahead are told all the same: their readers are answered as
/// they were, and refused as they were.
///
/// 🚨⛔NOT the selection through an open box ([AntsThroughTheBox]): its ants
/// are up in the frame the box moves it, walked as it stands — waited for,
/// as they were. 🗣️관제 2026-11-26 on H84 (card a-rotated-transform-drags-
/// slower-than-an-unrotated-one): the box and what it moves are drawn in
/// the same frame through the same transform, and 「한 프레임 보이는 건
/// 무조건 걸린다」 — ants a frame behind the pixels they go round are that.
/// That shape stays up as the session lands or is taken back, till
/// the standing one's runs are told — or at once, where they were.
///
/// 🚨★A box that RESAMPLES what it holds — a turn, a scale, a flip, 퍼스,
/// 메쉬 — puts its ants up with its pixels ([AntsWithThePixels]): the
/// selection where the box took it as the resample shown was asked, its
/// runs asked together with that resample's laying and up in the frame
/// those pixels are — once every float shows the same one; till then what
/// was up stays up.
/// 🗣️유저 2026-11-26 13:33 (card the-ui-isolate-still-waits-for-the-gpu-in-
/// places-Q5 = 「픽셀을 따른다(같이 세움)」): ants and pixels together a beat
/// behind the box's frame while the hand drags — only the frame follows it
/// at once — and no wait for the GPU; all three meet when the hand stops.
/// ↩️Till then such a box's ants were [AntsThroughTheBox], H84's above:
/// in the box's frame, a frame AHEAD of the resampled pixels, each step a
/// wait for the GPU to walk a region anew.
///
/// 🗣️공통 2026-11-26 (-Q5's lane): where no resample is shown yet, the
/// floats' own pixels are drawn at the box's whole-pixel move, so the ants
/// are the standing selection moved by it — a move's law ([_movedUp]) —
/// told, or what was up stays: 「한 프레임 보이는 건 무조건 걸린다」, and
/// pixels moved under ants that stayed are that frame.
///
/// 🗣️공통 2026-11-26 — -Q5's answer applied to a box with NO pixels (a
/// walk to another frame lets the float go and keeps the box, F-164):
/// nothing to go with, so the box's shape is asked ahead and up once told,
/// a beat late, with no wait for the GPU — the card's law, at the cost the
/// user took in -Q5. 공통's reading, not the user's: reversible.
/// ↩️It was walked in the box's frame, a wait for the GPU each step.
///
/// 🚨★A box that only MOVES the selection ([AntsMovedByTheBox]) moves its
/// told outline by the offset its pixels are drawn at, in their frame: no
/// region anew, no wait for the GPU a step (관제 2026-11-26, from the H84
/// investigation's 「pure move」 row). On the pixel grid, walking pixels —
/// F-591 (유저 2026-11-15): 「변형중에 선택도구 개미행렬 형태가 벡터로
/// 돌아감. 비트맵이니까 픽셀 따라서 격자여야하는데」 — and by the ROUNDED
/// offset the pixels take, where the box's shape walked a fractional move.
///
/// Held by what builds the ants, for every painter it builds in turn — a
/// painter is built anew every frame.
class AntsOnceTold extends ChangeNotifier {
  AntsOnceTold(this._asks);

  /// How a region's runs are asked ahead — done once they are told.
  final Future<void> Function(CanvasSelectionRegion region) _asks;

  /// The ants up, and which asking told them — or the last one whose
  /// answer is moot, so none older is put up.
  AntsUp? _up;
  int _upAsAsked = 0;

  /// The standing selection told last: up again at once, its runs at hand.
  CanvasSelectionRegion? _told;

  /// The region asked last, and how many askings there have been.
  CanvasSelectionRegion? _asked;
  int _askings = 0;

  bool _gone = false;

  static final _still = CanvasPoint(x: 0, y: 0);

  /// The ants up while [shape] is the selection on the screen.
  AntsUp? upOf(AntsShape? shape) => switch (shape) {
    null => _forget(),
    AntsStanding(:final region) => _upOnceTold(region, standing: true),
    AntsThroughTheBox(:final region) => _putUp(region, _still),
    AntsMovedByTheBox(:final standing, :final by, :final region) =>
      _movedUp(standing, by) ?? _putUp(region, _still),
    AntsWithThePixels() => _upWithThePixels(shape),
  };

  /// [standing] moved [by], where its runs are told.
  AntsUp? _movedUp(CanvasSelectionRegion standing, CanvasPoint by) =>
      identical(standing, _told) ? _putUp(standing, by) : null;

  /// The ants of [shape]'s pixels: the selection every float's resample was
  /// shown with, or the standing one where the floats' own pixels are; what
  /// was up while they show the box's steps apart; nothing floating, the
  /// box's shape once told.
  AntsUp? _upWithThePixels(AntsWithThePixels shape) {
    final AntsWithThePixels(:region, :shown, :standing, :by) = shape;
    if (shown.isEmpty) {
      return _upOnceTold(region, standing: false);
    }
    final first = shown.first;
    if (shown.any((each) => each != first)) {
      return _up;
    }
    if (first != null) {
      return _putUp(first, _still);
    }
    return (by == null ? null : _movedUp(standing, by)) ?? _up;
  }

  /// [region]'s runs asked ahead as these ants ask them: done once they are
  /// told — or refused, and then their readers are answered as they were.
  Future<void> askedAhead(CanvasSelectionRegion region) =>
      _asks(region).then((_) {}, onError: (Object _) {});

  /// None up, and nothing asked before comes back up.
  AntsUp? _forget() {
    _told = null;
    _up = _asked = null;
    _upAsAsked = _askings;
    return null;
  }

  /// [region] once its runs are told, asked here the first time it is
  /// handed; the ants up before meanwhile. Told, it is remembered as the
  /// standing selection where it is one ([standing]).
  AntsUp? _upOnceTold(
    CanvasSelectionRegion region, {
    required bool standing,
  }) {
    if (identical(region, _up?.region) || identical(region, _told)) {
      return _putUp(region, _still);
    }
    if (!identical(region, _asked)) {
      _ask(region, standing: standing);
    }
    return _up;
  }

  /// [region] moved [by] up, and whatever was asked before it moot.
  AntsUp _putUp(CanvasSelectionRegion region, CanvasPoint by) {
    _asked = region;
    _upAsAsked = _askings;
    return _up = (region: region, by: by);
  }

  void _ask(CanvasSelectionRegion region, {required bool standing}) {
    _asked = region;
    final asking = _askings += 1;
    void told() {
      if (_gone || asking <= _upAsAsked) {
        return;
      }
      _up = (region: region, by: _still);
      if (standing) {
        _told = region;
      }
      _upAsAsked = asking;
      notifyListeners();
    }

    unawaited(
      _asks(region).then((_) => told(), onError: (Object _) => told()),
    );
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

/// Marching ants: dashed outlines whose dash phase rides the animation.
///
/// R28-S: extracted from the selection layer so the SAME ants can be
/// painted under every tool. The selection is a document fact, not a
/// selection-tool decoration — with the brush armed the user still has to
/// see where paint will land (R26 #18).
class SelectionAntsPainter extends CustomPainter with RepaintOnProps {
  SelectionAntsPainter({
    required Animation<double> repaint,
    required this.viewport,
    required this.committed,
    this.startShape,
    required this.screenOffset,
    required this.marqueeShapes,
    required this.openTrails,
    this.trailCarries = const [],
    this.closeTarget,
    this.closeTargetArmed = true,
    this.cursor,
    this.transformChrome,
    this.handlesInHand = const [],
    this.handleUnderHand,
    this.sessionHasChanges = false,
  }) : _phase = repaint,
       super(
         repaint: Listenable.merge(<Listenable>[
           repaint,
           ?cursor,
           ?handleUnderHand,
           ?committed?.told,
         ]),
       );

  final Animation<double> _phase;
  final CanvasViewport viewport;

  /// The committed selection — its composite outline is the ants, once its
  /// runs are told ([AntsOnceTold]). Null: this painter draws none.
  final CommittedAnts? committed;

  /// [committed]'s region.
  CanvasSelectionRegion? get committedRegion => committed?.shape?.region;

  /// 🚨★★★**WHERE THE SESSION STARTED**, drawn while a transform is live and
  /// gone the moment it is confirmed (I-38).
  ///
  /// > 「변형 도구 사용시, 자유든 일반이든 뭐든 묻지말고 변형도구 사용시
  /// > **기존의 실루엣**(사각형 라인이나 메시워프든 **낡지 않을 구조로**)을
  /// > **초록색 선**(변형하지 않았다는 그 선 ui 그대로)으로 보여줌. 확정시
  /// > 사라짐. 즉 변형중에는 보이도록」 (유저 2026-09-16)
  ///
  /// 🗣️F-231 ① (유저 2026-09-29): 「기존 초록 프리뷰는 **항상 사각형
  /// 변형도구 실루엣**만으로 작동됨. 이상한 쓸데없는 규칙 넣지말고 기존거에
  /// 맞춰서 법 통일하고 잔재 삭제」 — it is the transform box the session
  /// began from (`BoxOnScreen.startSilhouette`), whatever shape the
  /// selection has. ↩️It used to be the session's own selection region, so a
  /// lasso started as a lasso: a reading of 「기존의 실루엣」 as the
  /// selection's outline rather than the tool's, which the user corrected.
  ///
  /// The colour is the one the ants and the confirm button already speak —
  /// `selectionSession(changed: false)`, the 「hasn't been touched」 green —
  /// because that is precisely what this line means: here is the untouched
  /// thing, and the red chrome beside it is what you are doing to it.
  final CanvasSelectionRegion? startShape;
  final Offset screenOffset;

  /// The polygon being dragged right now (not yet folded into the region),
  /// with every copy a symmetry guide is making of it.
  ///
  /// A list because the preview has to show what will LAND: a mirrored drag
  /// commits every copy, so a preview that traced only the pointer's own
  /// rectangle would be a promise the commit breaks. Empty while no outline
  /// is being dragged.
  final List<CanvasSelectionShape> marqueeShapes;

  /// Outlines still being drawn and not yet closable: the lasso's raw
  /// trail or a line's two ends, or a polygon's vertices with the rubber
  /// band to the cursor on the end — with every copy a symmetry guide is
  /// making of it. Drawn open, because they ARE open.
  final List<List<CanvasPoint>> openTrails;

  /// How each of [openTrails] was made from the first, the hand's own — in
  /// the same order, the first the identity — so the rubber band's far end
  /// goes through the same carry and every copy shows the band the hand's
  /// trail does. Empty: the band hangs off the first trail alone.
  ///
  /// a-polygon-being-tapped-shows-no-copies: a polygon closed into every
  /// copy, but while it was tapped out only the hand's own trace and band
  /// showed — the band runs to the cursor, which no guide had carried.
  final List<GuideTransform> trailCarries;

  /// Where tapping would END the outline — the polygon's first vertex, from
  /// the moment it is placed.
  ///
  /// TS6: it used to appear only once three vertices could actually close,
  /// on the grounds that the ring must not promise a tap that does nothing.
  /// The promise is wider than that now — a tap here closes when it can and
  /// abandons the trace when it cannot (유저: 불가능할땐 그냥 취소) — so it
  /// is honest from the first point, which is also the only feedback that
  /// the first point landed at all.
  final CanvasPoint? closeTarget;

  /// Whether that tap would CLOSE (three or more vertices) rather than
  /// abandon. Drawn hollow either way; the ring is one shape with two
  /// meanings, so it is drawn thinner while it can only abandon.
  final bool closeTargetArmed;

  /// The pointer, in this painter's own (viewport-local) coordinates — the
  /// far end of the rubber band from the last placed vertex. Null when the
  /// active shape lays no vertices.
  ///
  /// 유저: *"직선이 커서를 따라 이동하고 찍히면 고정이란 느낌 나야하는데 그게
  /// 없음."* ⚠️A listenable rather than a value: it is merged into this
  /// painter's repaint so the band follows the pointer without anyone
  /// rebuilding the layer above.
  final ValueListenable<Offset?>? cursor;
  final SelectionTransformChrome? transformChrome;

  /// Which of [transformChrome]'s handles are in hand, by their place among
  /// them — the warp point last pressed, or written from the tool settings
  /// (F-586, `BoxWarp.inHand`).
  final List<int> handlesInHand;

  /// Which of [transformChrome]'s handles the hand is on, by its place
  /// among them (H79, `MarkUnderHand`) — a listenable for [cursor]'s
  /// reason.
  final ValueListenable<int?>? handleUnderHand;

  /// R16-① TVP grammar: RED silhouette while the move session holds
  /// unconfirmed changes, GREEN when confirmed/untouched.
  final bool sessionHasChanges;

  /// The colour the SESSION CHROME is drawn in — transform box, handles,
  /// handles. ⛔Three separate constants lived here, and the box's was
  /// a fixed blue that never answered the question the other two did.
  ///
  /// ⚠️The ANTS left this in F-65 (see [antsColour]); R16-①'s red/green
  /// grammar still reads, because the parts that carry it are exactly the
  /// parts a move session puts on screen.
  Color get _sessionColor =>
      AppColors.selectionSession(changed: sessionHasChanges);

  /// Screen pixels. The same number the layer hit-tests the close tap
  /// against, so what the ring says is aimable is what is aimable — and
  /// screen pixels rather than canvas ones, because a finger is the same
  /// size at every zoom.
  static const double closeTargetRadius = 9;

  /// Where the rubber band off open trail [trail] ends, in this painter's
  /// coordinates: the cursor for the hand's own, carried as that trail was
  /// for a copy ([trailCarries]) — null with no cursor, or for a trail no
  /// carry made.
  Offset? bandEndOf(int trail) {
    final end = cursor?.value;
    if (end == null || trail >= math.max(1, trailCarries.length)) {
      return null;
    }
    return trail == 0
        ? end
        : _map(trailCarries[trail].apply(viewport.viewportOffsetToCanvas(end)));
  }

  Offset _map(CanvasPoint point) => viewport.canvasToViewportOffset(point);

  /// The committed region's ants: its pixel-edge outline
  /// ([CanvasSelectionRegion.pixelContours]) and its dashes, cut in CANVAS
  /// space along its sides ([dashedPolygons]) at the pattern `1 / zoom` as
  /// long, and both moved whole through the view and [screenOffset] — the
  /// view moves, turns, flips and scales evenly, so a dash [antsDashes]
  /// long on the canvas's scale is that long on the screen.
  ///
  /// ⚠️No cache HERE. The expensive half — the mask and the boundary walk,
  /// and the path laid from it — is memoised on the region itself, which is
  /// immutable and therefore an exact key. A cache in this class would
  /// either vanish every tick (the painter is rebuilt per frame) or be a
  /// global that the two painters on screen take turns evicting. The dashes
  /// are cut every tick: the march moves them.
  /// ↩️Till 2026-11-16 each point was mapped here every tick and the dashes
  /// cut from the screen path a native path each
  /// (pixel-ants-cost-a-frame-while-moving).
  ///
  /// [up]'s move — whole canvas pixels ([AntsMovedByTheBox]) — is laid on the
  /// canvas side of the view, as the floats it goes round are.
  void _paintCommitted(Canvas canvas, AntsUp up, double phase) {
    final contours = up.region.pixelContours;
    final toScreen =
        (Matrix4.translationValues(screenOffset.dx, screenOffset.dy, 0)
              ..multiply(viewportTransformMatrix(viewport))
              ..translateByDouble(up.by.x, up.by.y, 0, 1))
            .storage;
    final dashes = antsDashes.marchedBy(phase).scaledBy(1 / viewport.zoom);
    paintCutOutline(
      canvas,
      contours.path.transform(toScreen),
      dashedPolygons(contours.starts, contours.xy, dashes).transform(toScreen),
      color: antsColour,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final phase = _phase.value * antsDashes.period;

    // I-38: where this session started, UNDER everything else — it is what
    // the live outline is being compared against, so the live one is what
    // sits on top when they cross.
    //
    // ⚠️`pathIn`: this is the transform tool's BOX where the session began
    // (F-231 ①), chrome as the box itself is — not a selection, so it has no
    // pixels of its own to sit on.
    final start = startShape;
    if (start != null) {
      canvas.drawPath(
        start.pathIn((point) => _map(point) + screenOffset),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = AppColors.selectionSession(changed: false),
      );
    }

    // 🚨The ants of a standing selection whose runs are told, and no other
    // (card the-ui-isolate-still-waits-for-the-gpu-in-places W3): one
    // standing anew keeps the last told one up till its own are —
    // 🗣️I-69-Q4ⓒ: late is fine, only what is done is shown. ⛔A session's
    // shape through an open box is up in its own frame, with the pixels the
    // box moves (H84) — a move's, the told outline moved as they are; a
    // resample's, the selection told with the resample shown (-Q5).
    final up = switch (committed) {
      null => null,
      (:final shape, :final told) => told.upOf(shape),
    };
    if (up != null) {
      // 🚨THE SELECTION'S OUTLINE WALKS THE PIXELS, not the polygon (F-65,
      // 유저: 「선택 커밋될떈 픽셀에 제대로 안착한 상태로. 지금은 **변형되는
      // 픽셀 범위와 개미행렬 위치가 다르다**」) — and so it does while a
      // transform, warp or mesh session moves it (F-591, 유저 2026-11-15:
      // 「변형중에 선택도구 개미행렬 형태가 벡터로 돌아감. 비트맵이니까 픽셀
      // 따라서 격자여야하는데」). One law, standing or moving.
      //
      // ⛔`pathIn` traces where the DRAG went; membership is decided by
      // pixel CENTRE. Both were right about which pixels are in, and only
      // one of them was where the user was looking. The fold still decides
      // everything — unions merge and subtractions cut holes — the line has
      // simply moved onto the edges of the pixels that will actually move.
      //
      // ↩️Till 2026-11-15 a selection a session was moving traced its
      // polygon (`outlineIsLive`): F-65's 「라이브로 선택중일땐 … 벡터로 보여도
      // 상관없는데」 was read as covering it. That sentence is about a
      // selection still being DRAWN — the marquee and the open trails below,
      // which keep `pathIn`.
      _paintCommitted(canvas, up, phase);
    }
    if (marqueeShapes.isNotEmpty) {
      // Copies UNION, the same way the committed fold does — two copies
      // that overlap trace one outline, not two crossing ones.
      var path = Path()
        ..fillType = PathFillType.evenOdd
        ..addPolygon([
          for (final point in marqueeShapes.first.points) _map(point),
        ], true);
      for (final marquee in marqueeShapes.skip(1)) {
        path = Path.combine(
          PathOperation.union,
          path,
          Path()
            ..fillType = PathFillType.evenOdd
            ..addPolygon([
              for (final point in marquee.points) _map(point),
            ], true),
        );
      }
      _paintAnts(canvas, path, phase);
    } else {
      // Not closable yet: show the outline as far as it has been drawn,
      // plus the segment the next tap would lay (TS6). With one vertex the
      // band IS the whole drawing — which is the point, since a lone
      // vertex has no segment of its own to show.
      for (var i = 0; i < openTrails.length; i += 1) {
        final trail = openTrails[i];
        if (trail.isEmpty) {
          continue;
        }
        final band = bandEndOf(i);
        final path = Path()..moveTo(_map(trail.first).dx, _map(trail.first).dy);
        for (final point in trail.skip(1)) {
          final mapped = _map(point);
          path.lineTo(mapped.dx, mapped.dy);
        }
        if (band != null) {
          path.lineTo(band.dx, band.dy);
        }
        if (trail.length >= 2 || band != null) {
          _paintAnts(canvas, path, phase);
        }
      }
    }

    final close = closeTarget;
    if (close != null) {
      // The tap target that ends the outline. A ring, not a filled dot: it
      // has to read as somewhere to aim rather than as a vertex that is
      // already there — and the vertices themselves wear nothing (유저:
      // "꼭짓점 점 그리지말라고. 그냥 라이브로 보이면 찍은건지 알수있으니까"
      // — the band is that liveness).
      canvas.drawCircle(
        _map(close),
        closeTargetRadius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = closeTargetArmed ? 1.5 : 1.0
          ..color = _sessionColor,
      );
    }

    final chrome = transformChrome;
    if (chrome != null) {
      paintBoxChrome(
        canvas,
        chrome,
        color: _sessionColor,
        inHand: handlesInHand,
        underHand: handleUnderHand?.value,
      );
    }
  }

  /// White under-stroke + phase-offset dashes in [antsColour]. The white
  /// underneath is what keeps the black readable on dark artwork, and the
  /// black is what keeps the white readable on light — 「흰색바탕에 검정
  /// 개미가 지나가도록」 is the pair, not the dash alone.
  ///
  /// ★THIS is 「이 공통 ui」. Every marching outline in the app is painted
  /// here already (R28-S pulled it out of the selection layer so the same
  /// ants show under every tool), so 「앞으로 개미행렬은 이 공통 ui를 사용」
  /// is a rule about where the NEXT one goes rather than a change here.
  ///
  /// The pair itself is drawn in one place ([paintDashedOutline]) — a
  /// dashed line that stands still is the same pair with no phase.
  void _paintAnts(Canvas canvas, Path path, double phase) =>
      paintDashedOutline(
        canvas,
        path,
        color: antsColour,
        dashes: antsDashes.marchedBy(phase),
      );

  @override
  Object get props => (
    viewport,
    committed?.shape,
    ByIdentity(committed?.told),
    startShape,
    screenOffset,
    ByList(marqueeShapes),
    // A live trail is a fresh list per pointer sample, and each is compared
    // by identity for that reason — as a `List`'s own `==` already was.
    ByList([for (final trail in openTrails) ByIdentity(trail)]),
    ByList([
      for (final carry in trailCarries)
        (carry.a, carry.b, carry.c, carry.d, carry.tx, carry.ty),
    ]),
    closeTarget,
    closeTargetArmed,
    ByIdentity(cursor),
    transformChrome,
    ByList(handlesInHand),
    ByIdentity(handleUnderHand),
    sessionHasChanges,
  );
}
