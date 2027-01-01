import 'dart:ui' show Rect;

import '../../models/brush_dab.dart';
import '../../models/guide_transform.dart';
import '../../services/canvas_selection.dart' show carryStampDab;
import '../../services/canvas_selection_region.dart';
import '../../services/layer_pose_matrix.dart' show placedRectBounds;
import '../../services/selection_clip.dart';
import '../canvas/content_marks.dart';
import 'sheet_fill.dart' show SheetDabsLanded;
import 'sheet_marks_seat.dart';
import 'sheet_stroke_across.dart' show SheetRefusals, paperOntoTheCelOf;
import 'sheet_windows.dart';

extension SheetWindowPlace on SheetWindow {
  /// Where a tool on it stands ([ContentPlace]).
  ContentPlace get place => (cel: key, window: id);
}

/// The one of [windows] at [place] — or, that window gone, as a picture's is
/// once its block starts at another frame, one its cel is still seen
/// through. Null where there is none.
SheetWindow? sheetWindowAt(List<SheetWindow> windows, ContentPlace place) {
  final itsCels = windows.where((window) => window.key == place.cel);
  return itsCels.where((window) => window.id == place.window).firstOrNull ??
      itsCels.firstOrNull;
}

/// The stage a selection on [seat]'s sheet stands on ([ContentStage]): the
/// canvas of the picture [on], or the paper, [paperScale] of its pixels a
/// unit — null where [on] is up nowhere.
///
/// 🗣️유저 2026-12-30 (sheets-ink-takes-the-canvas-tools-Q2, of the fill):
/// 「그림칸 안에서 칠하는거랑 밖에서 칠하는건 나누는게」 — a selection begun in a
/// picture is that picture's, and one begun on the paper takes the
/// handwriting of every box it covers, and no picture's.
ContentStage? sheetStageOn(
  SheetMarksSeat seat,
  ContentPlace? on, {
  required double paperScale,
}) {
  final windows = seat.strokeWindows;
  if (on == null) {
    final cels = {
      for (final (index, window) in windows.indexed)
        if (window is SheetInkWindow)
          if ((
                _ontoThePaperOf(window, paperScale),
                sheetInkRegionOf(windows, index),
              )
              case (final placement?, final keeps?))
            window.key: ?_liftCelOf(
              seat,
              window,
              placement: placement,
              keeps: keeps,
            ),
    };
    return (
      on: null,
      viewport: (panel) => panel,
      wall: null,
      cels: [...cels.values],
      // Of the sheet as it is asked, not as it was lifted off: a page may be
      // turned under what the hand holds.
      placementsOf: (cel) => [
        for (final window in seat.strokeWindows)
          if (window.key == cel) ?_ontoThePaperOf(window, paperScale),
      ],
      land: (landing) => _landOnThePaper(
        seat,
        landing,
        paperScale,
        liftedOff: windows,
      ),
    );
  }
  final picture = sheetWindowAt(windows, on);
  if (picture is! SheetPictureWindow) {
    return null;
  }
  final placement = picture.placement;
  final cel = _liftCelOf(seat, picture, placement: placement, keeps: null);
  return (
    on: on,
    viewport: (panel) => picture.inkViewport(
      sheetUnitsView(panel, paperScale),
    ),
    wall: seat.celOf(picture).pasteboard,
    cels: [?cel],
    placementsOf: (cel) => [
      if (cel == on.cel) placement ?? const GuideTransform.identity(),
    ],
    land: null,
  );
}

/// The way from the stage of [picture] — or of the paper — onto the paper,
/// in the paper's units.
GuideTransform stageOntoThePaper(
  SheetWindow? picture, {
  required double paperScale,
}) {
  if (picture is! SheetPictureWindow) {
    return GuideTransform(1 / paperScale, 0, 0, 1 / paperScale, 0, 0);
  }
  final map = picture.canvasToPaper.storage;
  return GuideTransform(map[0], map[1], map[4], map[5], map[12], map[13]);
}

/// Where [window]'s cel lies on the paper's pixels — null for a window that
/// shows nothing of it.
///
/// ⚠️An ink window's is spelled of its own numbers, not read off points of
/// its map: a cel kept at the paper's own scale lies there by a move alone,
/// and its pixels cross as they are ([carryStampDab]).
GuideTransform? _ontoThePaperOf(SheetWindow window, double paperScale) {
  if (window is! SheetInkWindow) {
    return paperOntoTheCelOf(window)
        .compose(stageOntoThePaper(null, paperScale: paperScale))
        .back;
  }
  final placement = window.placement;
  final down = paperScale / placement.scale;
  final across = down * placement.stretch;
  return GuideTransform(
    across,
    0,
    0,
    down,
    placement.window.left * paperScale - placement.origin.dx * across,
    placement.window.top * paperScale - placement.origin.dy * down,
  );
}

ContentLiftCel? _liftCelOf(
  SheetMarksSeat seat,
  SheetWindow window, {
  required GuideTransform? placement,
  required CanvasSelectionRegion? keeps,
}) {
  final cel = window.refusal == null ? seat.textCelOf(window) : null;
  return cel == null
      ? null
      : (
          cel: cel,
          window: window.id,
          placement: placement,
          keeps: keeps,
          landIn: (land) => seat.asOneStep(() {
            seat.beforeLanding(window);
            land();
          }),
        );
}

/// Lands what was lifted off the paper: each cel's hole, and the stamps on
/// every window they come to — each keeping of them what it shows.
///
/// 🗣️유저 2026-12-30 (sheets-ink-takes-the-canvas-tools-Q4): 「붓처럼 — 그림
/// 칸에 닿은 몫은 그 그림에 들어간다」 — a picture is one of them, and of its
/// canvas past the camera nothing is marked, as a stroke's (F-756).
///
/// 🚨THEY COME OUT WHERE THEY LIE ON THE PAPER, on screen or not, and leave
/// the windows they were [liftedOff] whether or not those are up still.
/// ↩️The stamps asked the windows on screen alone: with the page they lay
/// on turned away the hole was made and the writing came out nowhere.
///
/// 🚨AND ALL OF IT LANDS OR NONE DOES: one cel among them that may not be
/// marked would keep its share out — a hole with no writing, or the writing
/// twice. What is not landed is where it was, as nothing was written yet.
///
/// A window that takes no ink says why where they come to it, as it does to
/// a stroke.
void _landOnThePaper(
  SheetMarksSeat seat,
  ContentLanding landing,
  double paperScale, {
  required List<SheetWindow> liftedOff,
}) {
  final holes = {...landing.holes};
  final areas = _areasOf(landing.stamps, paperScale);
  final windows = _windowsUnder(seat, areas);
  areas.forEach(SheetRefusals(windows, refuse: seat.refuse).over);
  final shares = <_Share>[
    for (final (index, window) in windows.indexed)
      if (window.refusal == null)
        if (sheetInkRegionOf(windows, index) case final keeps?)
          if (_comingTo(window, keeps, landing.stamps, paperScale)
              case final stamps when stamps.isNotEmpty)
            (window, [?holes.remove(window.key), ...stamps], keeps),
  ];
  for (final (index, window) in liftedOff.indexed) {
    if (sheetInkRegionOf(liftedOff, index) case final keeps?) {
      if (holes.remove(window.key) case final hole?) {
        shares.add((window, [hole], keeps));
      }
    }
  }
  if (!shares.every((share) => seat.mayMark(share.$1))) {
    return;
  }
  seat.asOneStep(() {
    for (final (window, dabs, keeps) in shares) {
      final clip = SelectionClip.outline(keeps);
      if (seat.dabsLaid(window, dabs, keeps: clip) case final laid?) {
        seat.put(window, clip, laid);
      }
    }
    landing.beside();
  });
}

/// What lands on a window's cel, and what of it the window keeps.
typedef _Share = (SheetWindow, List<BrushDab>, CanvasSelectionRegion);

/// Where each of [stamps] comes down on the paper, in its units.
List<Rect> _areasOf(List<BrushDab> stamps, double paperScale) {
  final ontoThePaper = stageOntoThePaper(null, paperScale: paperScale);
  return [
    for (final stamp in stamps)
      if (stamp.stamp?.landingRect(stamp.center) case final lands?)
        placedRectBounds(ontoThePaper, lands.rect),
  ];
}

/// Every window of the sheet under [areas] — the ones on screen as they
/// stand there ([SheetReads.windowsMeeting]).
List<SheetWindow> _windowsUnder(SheetMarksSeat seat, List<Rect> areas) {
  if (areas.isEmpty) {
    return const [];
  }
  final up = {for (final window in seat.strokeWindows) window.id: window};
  final whole = seat.reads?.windowsMeeting(
    areas.reduce((all, area) => all.expandToInclude(area)),
  );
  return [
    for (final window in whole ?? seat.strokeWindows) up[window.id] ?? window,
  ];
}

/// [stamps] carried onto [window]'s cel, each that comes to what of it is
/// kept.
List<BrushDab> _comingTo(
  SheetWindow window,
  CanvasSelectionRegion keeps,
  List<BrushDab> stamps,
  double paperScale,
) {
  final onTheStage = _ontoThePaperOf(window, paperScale);
  final onTheCel = onTheStage?.back;
  return [
    if (onTheStage != null && onTheCel != null)
      for (final stamp in stamps)
        ?_onTheCel(stamp, keeps, to: onTheCel, from: onTheStage),
  ];
}

/// [stamp] carried onto a cel of which [keeps] is kept — null where it comes
/// to none of that.
BrushDab? _onTheCel(
  BrushDab stamp,
  CanvasSelectionRegion keeps, {
  required GuideTransform to,
  required GuideTransform from,
}) {
  final there = carryStampDab(stamp, to: to, from: from);
  final lands = there.stamp?.landingRect(there.center);
  return lands == null || !keeps.mayCover(lands) ? null : there;
}
