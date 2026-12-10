import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart';

import '../../models/project_background.dart';
import '../../native/lost_screen.dart';
import 'display_resample.dart';
import 'raster_picture.dart';

/// Paints the project PAPER (R10-⑥ / R3b): the paper color, alpha
/// included — a thinned paper lets the pasteboard and the backdrop behind
/// it show through, which is the four-plane stage's whole point. The
/// checkerboard belongs to an ABSENT plane ([paintAbsentPlane]); the paper
/// itself never checkers.
///
/// A paper that is NONE (F-114, 유저 2026-09-15: 「없음버튼 누르면 없는상태.
/// 즉 해당 용지부분이 체크무늬되도록」) paints nothing here, on every route
/// that paints paper through this function; the checkerboard where it would
/// be is the stage planes' to draw, never this function's.
///
/// [antiAlias] is REQUIRED: on the display the paper's edge is the canvas's
/// edge, and how it is cut is the display law's answer
/// (`displayEdgeAntiAliased` in `display_resample.dart` — F-67-paper-edge).
/// A default here would let a new route inherit an edge nobody chose, the
/// door A4 shut on `filterQuality`. An edge not anti-aliased is cut on the
/// grid of [pixelRatio] ([displayEdgeRect]).
void paintProjectPaper(
  Canvas canvas,
  Rect rect,
  ProjectBackground background, {
  required bool antiAlias,
  required double pixelRatio,
}) {
  final color = Color(background.paintedArgb);
  if (color.a <= 0) {
    return;
  }
  canvas.drawRect(
    displayEdgeRect(
      canvas,
      rect,
      antiAlias: antiAlias,
      pixelRatio: pixelRatio,
    ),
    Paint()
      ..color = color
      ..isAntiAlias = antiAlias,
  );
}

/// The alpha checkerboard — what an ABSENT plane shows (F-114: 「해당 용지
/// 부분이 체크무늬되도록」), and what the export and import previews draw
/// where a picture's alpha stays open. Canvas-space cells, so the checker
/// zooms with the artwork and always reads at drawing resolution — an
/// absent plane on screen lays it in the screen's ([paintAbsentPlane]).
///
/// 🪦It used to be the rendering of an ALPHA-PREVIEW toggle in the settings
/// menu (R3b). 유저 2026-09-16: 「설정의 알파 미리보기 필요없어졌으니 잔재 싹
/// 삭제」 — the switch and its app-view notifier are gone; the checkerboard
/// stayed, because every OTHER caller was drawing real absent alpha.
///
/// 🚨ONE DRAW, HOWEVER MUCH IT COVERS (F-373, 2026-10-17): one period of
/// the checker ([_checkerTile]) repeated by a shader. It was a `drawRect`
/// per grey cell, and on Impeller nothing keeps a still surface baked
/// (`StaticRaster.capturePays`), so every frame replayed every one of
/// them: under a 4000×3000 picture in the import window's preview that
/// was about 94,000 rects and 370–540 ms of raster a frame on the Surface
/// Pro 11, and a press in the window showed most of a second late (유저
/// F-373: 「배치창 조작이 너무느림」). As one tile the same frames
/// rasterized in 3–65 ms — no slower than with no checker at all.
///
/// ⛔NEAREST, not smoothed: drawn on that device against the cells it
/// replaced, nearest gave the same pixels at 1× and 2× and the same grain
/// zoomed out to 0.2×, where smoothing (low · medium) blurred the cells
/// and washed the grain out.
void paintAlphaCheckerboard(Canvas canvas, Rect rect) =>
    drawShadedRect(canvas, rect, Paint()..shader = _checkerShader);

/// An ABSENT plane on screen (F-114): the checkerboard over [region] — a
/// rect in whatever space the canvas is in now, its edge cut by
/// [antiAlias] — in the SCREEN's cells. [screen] is the canvas's transform
/// where the painter's box is: `canvas.getTransform()` at the top of its
/// `paint`, before the view or a camera moved it.
///
/// 🚨ONE CELL GRID FOR EVERY ABSENT PLANE ON SCREEN
/// (camera-checkerboard-rides-the-canvas, 2026-10-23). The editing canvas
/// laid its planes in its box, so its cells sat eight logical pixels from
/// the box's corner at every zoom; laid under the view and the camera, the
/// same checker took the canvas's cells — measured four pixels at 50% —
/// and pressing play with the camera view on changed the pattern. An
/// absent plane shows on screen 「the way the editing canvas shows it」
/// (F-114), and 유저 09-17: 「보이는 중이랑 결과랑 절대로 다르면 안 되」. So
/// every absent plane on screen lays its cells here — the floor's by this
/// painter, every plane laid on a screen with a picture (the apron, a
/// paper, the fade's wash) by the same cells as a stack lays them
/// ([absentPlaneCell], `absentPlaneChecker`) — and planes that meet are
/// one pattern. ↩️Each called [paintAlphaCheckerboard] in
/// the space it happened to be in.
void paintAbsentPlane(
  Canvas canvas,
  Rect region, {
  required Float64List screen,
  required bool antiAlias,
}) {
  final now = canvas.getTransform();
  // Where the canvas stands as the screen does — its painter has only cut
  // it since it read [screen] — the screen's cells are the canvas's own:
  // nothing to undo, and the region's clip alone cuts the checker's edge,
  // as the wider rect below leaves it to. The same pixels.
  //
  // 🔬F-658 (2026-12-09, Surface Pro 11, the user's OP, the conte zoomed a
  // notch at a time): a row's frame blocks each lay their picture's plane
  // so, and the undoing — two inversions, a transform, a clip inside the
  // clip — was 0.8% of the UI thread across a step, beside the fill's 2.0%.
  if (listEquals(now, screen)) {
    drawShadedRect(
      canvas,
      region,
      Paint()
        ..shader = _checkerShader
        ..isAntiAlias = antiAlias,
    );
    return;
  }
  final onScreen = Matrix4.tryInvert(Matrix4.fromFloat64List(screen));
  if (onScreen == null) {
    return;
  }
  onScreen.multiply(Matrix4.fromFloat64List(now));
  final back = Matrix4.tryInvert(onScreen);
  if (back == null) {
    return;
  }
  canvas.save();
  canvas.clipRect(region, doAntiAlias: antiAlias);
  canvas.transform(back.storage);
  // Past the region on every side, so the clip alone cuts its edge: the
  // checker's own rect is anti-aliased, and laid ON the edge it thinned the
  // edge's pixels however the clip had cut them (measured 10-23: a row a
  // quarter pasteboard at 150% under a clip that kept it whole).
  paintAlphaCheckerboard(
    canvas,
    MatrixUtils.transformRect(onScreen, region).inflate(2),
  );
  canvas.restore();
}

/// [_checkerTile] repeated from the origin of whatever space the canvas is
/// in — the cells' own grid, so they zoom and pan with the artwork.
///
/// 🚨MADE AGAIN EACH TIME THE SCREEN STANDS AGAIN IN A CONTEXT MADE ANEW
/// (board the-screen-stands-again-but-the-apps-own-pictures-do-not, 검증
/// 2026-11-26): its tile was drawn in the context that went, and draws
/// empty in the new one.
///
/// ⛔SECOND (card near-miss-copies-with-no-single-owner, 2026-12-04): the
/// fill range mark's `_checkerPaint` (fill_range_mark.dart) makes the same
/// tile shader over its own tile — the third is the one that makes them one
/// maker.
ui.ImageShader get _checkerShader {
  if (_checker case final made? when !_checkerStands.stoodSince) {
    return made;
  }
  _checker?.dispose();
  return _checker = ui.ImageShader(
    checkerTile(
      light: const Color(absentPlaneLight),
      dark: const Color(absentPlaneDark),
      cell: absentPlaneCell,
    ),
    TileMode.repeated,
    TileMode.repeated,
    Float64List(16)
      ..[0] = 1
      ..[5] = 1
      ..[10] = 1
      ..[15] = 1,
    filterQuality: FilterQuality.none,
  );
}

ui.ImageShader? _checker;
final _checkerStands = ScreenStandsSeen();

/// An absent plane's checker (F-114): a cell's side in the screen's
/// logical pixels, white, and grey where row + column is odd — ONE
/// spelling for the tile Flutter repeats ([checkerTile]) and the one the
/// engine lays on a screen shown as a stack (`StackChecker`).
const double absentPlaneCell = 8;
const int absentPlaneLight = 0xFFFFFFFF;
const int absentPlaneDark = 0xFFCCCCCC;

/// One period of a checker of [cell]-pixel cells, two by two: [light]
/// where row + column is even, [dark] where it is odd — four cells, none
/// over another: a translucent cell drawn over another would blend the two.
/// ONE tile for every checker Flutter repeats — an absent plane's
/// ([paintAbsentPlane]) and the fill range's mark —; the engine lays an
/// absent plane's on a screen shown as a stack by the same cells
/// (`StackChecker`).
///
/// ↩️Each repeated a tile of its own, the one algorithm drawn twice
/// (near-miss-copies-with-no-single-owner), until the stack's checker made
/// it three.
ui.Image checkerTile({
  required Color light,
  required Color dark,
  required double cell,
}) {
  final recorder = ui.PictureRecorder();
  final lit = Paint()..color = light;
  final shade = Paint()..color = dark;
  Canvas(recorder)
    ..drawRect(Rect.fromLTWH(0, 0, cell, cell), lit)
    ..drawRect(Rect.fromLTWH(cell, cell, cell, cell), lit)
    ..drawRect(Rect.fromLTWH(cell, 0, cell, cell), shade)
    ..drawRect(Rect.fromLTWH(0, cell, cell, cell), shade);
  final side = (2 * cell).round();
  return rasterPicture(recorder, side, side);
}
