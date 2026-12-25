import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../models/pasteboard_bounds.dart' show PasteboardBounds;
import '../../models/project.dart' show defaultProjectBackdropArgb;
import '../repaint_props.dart';
import 'canvas_layer_stack_view.dart'
    show StackChecker, StackColour, StackPaint;
import 'paper_background.dart'
    show absentPlaneCell, absentPlaneDark, absentPlaneLight, paintAbsentPlane;
import 'viewport_canvas_transform.dart' show applyViewportTransform;

/// One plane of the stage (R3b): its colour and whether it is there at all
/// (F-114) — one value, so a colour never travels without its absence.
typedef StagePlane = ({Color color, bool none});

/// The colour a project's backdrop or pasteboard is drawn in on screen:
/// the colour its setting says, whichever palette the app wears.
///
/// 🗣️F-598 (유저 2026-11-16): 「그거는 따로 설정한게있으니 설정한거
/// 따르도록. 그러니 모드 바꾼다고 안바뀌도록」 — the backdrop and the
/// pasteboard are settings of their own, and a switch of the app's light
/// or dark mode leaves them as they are.
///
/// ↩️I-143-Q5 (유저 2026-10-30, 「바닥을 따라 밝게」, `3b64ee960`) read
/// the start both share (#141517) as 「the floor」 of the palette worn, so a
/// project left at it went light with the light palette. Withdrawn by F-598.
Color stageColorOnScreen(int argb) => Color(argb);

/// The ground a canvas panel's shell lays under its stage — the one surface
/// with no panel behind it, so it states its own colour — and so what a
/// translucent backdrop shows through it on screen ([backdropOnScreen]).
///
/// 🗣️F-598-Q1 (유저 2026-11-16, 「비치는 바탕도 모드와 상관없이 고정」):
/// the dark floor a backdrop starts at, whichever palette the app wears —
/// so a translucent backdrop shows the same on screen in either mode, as
/// its setting does ([stageColorOnScreen]).
///
/// ↩️It was the palette's lowest surface (`surfaceContainerLowest`): a
/// translucent backdrop went light with the light palette though its
/// setting stayed.
const Color stageGround = Color(defaultProjectBackdropArgb);

/// The [backdrop] as the screen shows it: over the panel's [ground], once.
///
/// 🗣️F-114 (유저 2026-09-15): 「불투명도는 체크무늬는 안되고 진짜 불투명도를
/// 낮추는행위」 — a translucent backdrop is the backdrop thinner, and what
/// lies behind it shows: the panel's ground, laid once. Whatever lays the
/// backdrop again over planes the screen already has — the film over the
/// editing canvas, the fade's wash over the unit — lays THIS, opaque, so
/// nothing under it shows through twice. An ABSENT backdrop stays absent:
/// its checkerboard covers what is under it already.
///
/// ↩️The film laid the backdrop's own colour over the editing canvas's
/// planes and the wash took that colour at the fade's share: a translucent
/// backdrop played darker than it stood, a frame with no cut showed the
/// editing cut's pasteboard through it, and a fade thinned to a colour the
/// film never showed (a-translucent-backdrop-lies-twice-on-the-film,
/// measured 10-23).
StagePlane backdropOnScreen(StagePlane backdrop, Color ground) =>
    backdrop.none
    ? backdrop
    : (color: Color.alphaBlend(backdrop.color, ground), none: false);

/// One [plane] over [region], in the space the canvas is in: the
/// checkerboard in the screen's cells where the plane is absent
/// ([paintAbsentPlane] — [screen] is the canvas's transform at the
/// painter's box), otherwise its colour wherever that has any alpha — its
/// edge anti-aliased either way, so a plane turned off and on moves no
/// edge. The paper is not one of these planes: its edge is the canvas's,
/// cut by the display law, so its absence is laid on the screen with its
/// picture (`stagePlaneParts`).
///
/// ONE way to lay a plane of the stage (F-114: 「페이스트보드도 백그라운드도
/// 동일하게」): the floor with a camera or without ([StageFloorPainter]),
/// an export's apron (`PlaybackFramePainter`), and — as a stack lays them,
/// [stackPaintOfPlane] — every plane on a screen.
/// ↩️Each spelled the switch of its own (fade-wash-ignores-an-absent-
/// backdrop's 「다섯 곳」, 2026-10-23).
void paintStagePlane(
  Canvas canvas,
  Rect region,
  StagePlane plane, {
  required Float64List screen,
}) {
  switch (stackPaintOfPlane(plane)) {
    case StackChecker():
      paintAbsentPlane(canvas, region, screen: screen, antiAlias: true);
    case StackColour(:final argb):
      canvas.drawRect(region, Paint()..color = Color(argb));
    case null:
      break;
  }
}

/// What [plane] lays, on a canvas ([paintStagePlane]) or on a screen shown
/// as a stack (`StackedQuad`): the checkerboard in the screen's cells
/// where it is absent ([absentPlaneChecker]), otherwise its colour — and
/// nothing where that has no alpha.
StackPaint? stackPaintOfPlane(StagePlane plane) => plane.none
    ? absentPlaneChecker
    : plane.color.a <= 0
    ? null
    : StackColour(plane.color.toARGB32());

/// An absent plane's checkerboard as a stack lays it: [paintAbsentPlane]'s
/// cells, from the screen's corner.
const absentPlaneChecker = StackChecker(
  light: absentPlaneLight,
  dark: absentPlaneDark,
  cell: absentPlaneCell,
);

/// The stage's floor over the box whole, moved by no view
/// ([StageFloorPainter]), told to what is drawn over it ([under]).
class StageFloor extends StatelessWidget {
  const StageFloor({super.key, required this.backdrop, required this.child});

  final StagePlane backdrop;
  final Widget child;

  /// The floor what [context] draws lies on — null where none is told, or
  /// one that is seen through itself.
  ///
  /// 🚨ASKED OF WHO LAYS IT: a picture seen beneath the window is seen
  /// without what Flutter lays under it, and lies on the same floor laid
  /// again there (`PlaceBeneath`). Read from the project a second time, the
  /// two could part.
  static StagePlane? under(BuildContext context) =>
      switch (context.dependOnInheritedWidgetOfExactType<_FloorLaid>()) {
        _FloorLaid(:final plane) when plane.none || plane.color.a == 1 => plane,
        _ => null,
      };

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: StageFloorPainter(backdrop: backdrop),
    child: _FloorLaid(plane: backdrop, child: child),
  );
}

class _FloorLaid extends InheritedWidget {
  const _FloorLaid({required this.plane, required super.child});

  final StagePlane plane;

  @override
  bool updateShouldNotify(_FloorLaid oldWidget) => plane != oldWidget.plane;
}

/// What a camera view shows past its frame — the stage's floor there
/// ([StageFloorPainter]).
const Color stageLetterbox = Color(0xFF15191C);

/// The stage's floor (R3b): the backdrop every cut's unit lies on — what
/// an uncovered frame shows and a fade or a dissolve reveals — over the
/// box, or seen through the camera in the camera's frame with the
/// letterbox past it. An ABSENT backdrop (F-114) is the checkerboard there,
/// as the apron's is: one plane, laid the one way ([paintStagePlane]).
///
/// ONE floor under every cut, Flutter's to lay — the editing canvas's
/// panel lays it, and the film under its tracks —, and every plane over it
/// the screen's (`stagePlaneParts`): the letterbox is laid once, so no
/// unit can cover the one under it with it. ↩️Seen through no camera the
/// floor was a widget of its own — a colour, or a checkerboard painter —
/// spelling the plane's switch once more; and the editing canvas laid it
/// in a painter of its own with the pasteboard (`StagePlanesPainter`).
class StageFloorPainter extends CustomPainter with RepaintOnProps {
  const StageFloorPainter({
    required this.backdrop,
    this.camera,
    this.devicePixelRatio = 1,
  });

  final StagePlane backdrop;

  /// Where the floor is seen through the camera: the camera's frame, laid
  /// through the panel's pan/zoom (identity when null). Null lays the
  /// floor over the whole box, which no view moves.
  final ({CanvasSize frameSize, CanvasViewport? viewport})? camera;

  /// The pan-phase snap's device grid — the frame lands where the frames
  /// over it clip to.
  final double devicePixelRatio;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final screen = canvas.getTransform();
    // 🚨 Clip to our own box, because the camera's frame below, laid
    // through the view, reaches as far as the view takes it. A
    // `CustomPaint` clips nothing on its own, so the display list's BOUNDS
    // become that whole quad, and the engine sizes a raster cache entry
    // from the bounds times the transform. Measured when the pasteboard
    // was laid here (three canvas widths and heights, 7020 x 4962 units at
    // the default cut size — five, 11700 x 8270, then):
    //
    //   369 MiB  x  zoom²  x  dpr²
    //
    // ⚠️ That constant is the CUT canvas (`defaultCutCanvasSize`, 2340 x
    // 1654). Working it from the camera size gives 197.75 MiB, which is
    // what the commit adding this clip said, and misses by a factor of
    // two. With dpr since measured at 1.0 the corrected figure lands
    // within 5% of both real-app readings: 90% zoom predicts 313 MB
    // against 296 measured, 131% predicts 664 against 634.
    //
    // Measured on the real app: the picture cache ran to ~1 GB on an
    // EMPTY project and tracked zoom² exactly, with a cliff where the
    // allocation finally failed. One draw. Everything past this box is
    // composited away anyway, so the app was paying hundreds of megabytes
    // to rasterize pixels it then threw out.
    //
    // This is a return to the convention, not an invention — the other
    // canvas-space painters clip (`canvas_layer_stack_view`,
    // `editor_canvas_area` twice, `camera_frame_overlay`, whose comment
    // says in as many words that CustomPaint does not clip).
    canvas.save();
    canvas.clipRect(box);
    var region = box;
    if (camera case (:final frameSize, :final viewport)?) {
      canvas.drawRect(box, Paint()..color = stageLetterbox);
      if (viewport != null) {
        applyViewportTransform(
          canvas,
          viewport,
          devicePixelRatio: devicePixelRatio,
        );
      }
      region = frameSize.canvasRect;
    }
    paintStagePlane(canvas, region, backdrop, screen: screen);
    canvas.restore();
  }

  @override
  Object get props => (backdrop, camera, devicePixelRatio);
}
