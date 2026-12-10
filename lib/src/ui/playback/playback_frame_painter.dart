import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../../models/camera_pose.dart';
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../models/pasteboard_bounds.dart';
import '../../models/project_background.dart';
import '../../models/transition_geometry.dart' show TransitionVeil;
import '../canvas/display_resample.dart';
import '../../services/layer_pose_paint.dart';
import '../canvas/paper_background.dart';
import '../canvas/stage_planes_painter.dart' show paintStagePlane;
import '../canvas/viewport_canvas_transform.dart';
import '../repaint_props.dart';
import '../timeline/memo_token.dart';
import 'transition_veil_paint.dart';

/// Paints what a film's frame lays around its picture — the stage's apron
/// under it, the veils over it — as an export lays the cut drawn through
/// its camera (`ExportFrameRenderer._stackUnit`) between a painter of what
/// goes under it and a painter of what goes over it; and the blank
/// canvas's paper on screen. The picture is never this painter's.
///
/// Canvas mode ([cameraPose] null) draws in canvas space under the
/// interactive [viewport] transform — the exact framing the editing canvas
/// uses. The blank-canvas placeholder paints its paper with it.
///
/// Camera mode looks through the pose instead: the camera's output frame
/// takes the canvas's place under the SAME viewport transform, and what is
/// laid in canvas space is projected with the transform the export renderer
/// uses.
///
/// It lays no letterbox: an export's output IS the camera frame — there is
/// no outside to letterbox, and an alpha master needs the ground
/// transparent. On screen the letterbox is the floor's.
///
/// ↩️It laid the screen's planes too — the apron, an absent plane's
/// checkerboard and the letterbox under a run on the canvas and the film's
/// first cut — till the screen laid them with the picture
/// (`stagePlaneParts`) and the floor (`StageFloorPainter`): two
/// rasterisers, a guest's planes and the screen's own a few levels apart
/// on a turned edge (card the-stage-planes-on-one-rasteriser).
///
/// ↩️It drew the cut's composite too — the playback cache's picture, and a
/// film's — until the screen played the canvas's rows
/// (playback-plays-the-screen-material) and the film drew its cut through
/// the camera as the canvas does (card video-export-speed-Q2, 유저
/// 2026-10-13: 「캔버스 규칙으로」).
class PlaybackFramePainter extends CustomPainter with RepaintOnProps {
  const PlaybackFramePainter({
    required this.canvasSize,
    this.viewport,
    this.cameraPose,
    this.cameraFrameSize,
    this.imageOpacity = 1,
    this.veils = const [],
    // R28 #9: the one paper constant, not a repeated literal.
    this.paperColor = const Color(ProjectBackground.defaultPaperArgb),
    this.paperBackground,
    this.pasteboardColor,
    this.pasteboardReach = PasteboardReach.whole,
    this.paintPaper = true,
    this.devicePixelRatio = 1.0,
  }) : assert(
         cameraPose == null || cameraFrameSize != null,
         'Camera mode needs the camera frame size.',
       );

  final CanvasSize canvasSize;

  /// Pan/zoom of the panel viewport; identity when null.
  final CanvasViewport? viewport;

  /// Non-null = look through the camera.
  final CameraPose? cameraPose;
  final CanvasSize? cameraFrameSize;

  /// The screens one-sided transitions lay over this cut's WHOLE unit — the
  /// camera frame, or the canvas without a camera — in order, each its
  /// color at its opacity ([cutTransitionVeilsAt], F-192). They are part of
  /// the unit, so the unit's own thinning — the stage's fade, which the
  /// unit's caller lays around all of it, or [imageOpacity] above the
  /// stage — thins them with it.
  ///
  /// ↩️F-192 (유저 2026-09-27) took the one-sided transitions out of the
  /// fade: 「컷의 페이드인은 애초에 쌩 검은화면에서 바뀐단거였음. 화이트인은
  /// 쌩 흰화면에서 바뀌는거고 … 백그라운드색을 바꾸는거말고 구조적으로」. An
  /// F.I/F.O/W.I/W.O no longer thins the unit — it lays its own screen over
  /// it. What still thins it is the O.L's dissolve and the track's own
  /// opacity, which are transparency (R3b, "fade is transparency": what a
  /// fade reveals is whatever lies BEHIND the cut — the tracks below, then
  /// the backdrop — never a painted-on wash).
  final List<TransitionVeil> veils;

  /// How thin the cut's own contribution is laid over the stage — its veils
  /// here, its picture beside them. A stacked track above the
  /// stage fades through this, so that fading away it reveals the stage;
  /// the stage's own fade takes its paper and apron along, and is laid
  /// around the whole unit by its caller. 1 costs nothing.
  final double imageOpacity;

  final Color paperColor;

  /// The project PAPER (R10-⑥); when set it wins over [paperColor] —
  /// alpha included (R3b): a thinned paper reveals the pasteboard and the
  /// backdrop behind it.
  final ProjectBackground? paperBackground;

  /// The PASTEBOARD fill behind the paper (R3b, camera mode only): the
  /// bottom covered track's stage fills its whole output frame with this
  /// before the paper lands — the cut unit the fade thins is
  /// pasteboard + paper + picture. Null = no stage fill (upper tracks, an
  /// alpha master, and an ABSENT pasteboard, which prints nothing — its
  /// checkerboard is the screen's alone, `stagePlaneParts`).
  final Color? pasteboardColor;

  /// How far the pasteboard reaches past the paper (I-109): the unit seen
  /// through no camera, and where the camera sees the apron.
  final PasteboardReach pasteboardReach;

  /// False = no paper at all (playlist GAPS, UI-R9 #2): the panel's own
  /// background shows through — the same void the gap-parked scrub
  /// preview shows. There is no cut in a gap, so there is no paper.
  final bool paintPaper;

  /// The view's DPR, for [applyViewportTransform]'s pan-phase snap. The
  /// canvas panel wires it so playback frames land on the SAME device
  /// grid the editing stack snaps to — entering/leaving playback must not
  /// hop the picture by a sub-pixel. Export passes no [viewport], so the
  /// default never reaches pixels there.
  final double devicePixelRatio;

  void _paintPaper(
    Canvas canvas,
    Rect rect, {
    required bool antiAlias,
    required Float64List screen,
  }) {
    if (!paintPaper) {
      return;
    }
    final background = paperBackground;
    if (background != null) {
      paintProjectPaper(
        canvas,
        rect,
        background,
        antiAlias: antiAlias,
        pixelRatio: devicePixelRatio,
      );
    } else {
      canvas.drawRect(
        displayEdgeRect(
          canvas,
          rect,
          antiAlias: antiAlias,
          pixelRatio: devicePixelRatio,
        ),
        Paint()
          ..color = paperColor
          ..isAntiAlias = antiAlias,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }
    final pose = cameraPose;
    final screen = canvas.getTransform();

    canvas.save();
    // CustomPaint does not clip: a zoomed/panned frame must never escape the
    // canvas viewport into neighboring panels.
    canvas.clipRect(Offset.zero & size);

    final resolvedViewport = viewport;
    final frameRect = _viewThrough(canvas);
    final canvasRect = canvasSize.canvasRect;
    // The cut's UNIT — what its fade thins and its transition's screen
    // covers: the camera's frame through the camera; seen through none, as
    // far as its pasteboard reaches — the plane and what is drawn on it
    // thin with the paper (conte-playback-hides-the-pasteboard). ↩️It was
    // the canvas there, while the film was cut at the canvas's edge.
    final unit = frameRect ?? canvasSize.pasteboardAt(pasteboardReach).rect;

    if (pose != null && pasteboardColor != null) {
      // The stage's apron: the camera sees the pasteboard wherever it
      // reaches past the paper — part of the cut unit, so it fades with
      // it.
      //
      // Only as far as it reaches (I-109): past its wall the camera sees
      // what lies under the cut, as the canvas shows the backdrop there —
      // and with the pasteboard off, the paper alone. ↩️It filled the whole
      // frame, wherever the wall stood.
      canvas.save();
      canvas.clipPath(
        (Path()..addRect(canvasSize.pasteboardAt(pasteboardReach).rect))
            .transform(cameraProjectionMatrix(pose, cameraFrameSize!).storage),
      );
      paintStagePlane(
        canvas,
        frameRect!,
        (color: pasteboardColor!, none: false),
        screen: screen,
      );
      canvas.restore();
    }
    // The canvas seen whole stands in for the editing stack's paper — the
    // blank canvas is this — so it cuts the canvas's boundary the way the
    // stack cuts it (`displayEdgeAntiAliased`, F-67-paper-edge), or a cel
    // coming and going would switch the edge line on and off. ↩️Through the
    // camera a paper kept the anti-aliased edge it had, projected — until
    // every road laid its paper with its rows (playback-picture-is-not-the-
    // canvas-picture, and a film since): through the camera this lays an
    // absent paper's checkerboard, which has no edge to cut.
    final edgeAntiAlias =
        resolvedViewport == null ||
        displayEdgeAntiAliased(resolvedViewport, devicePixelRatio);
    if (pose == null) {
      _paintPaper(
        canvas,
        canvasRect,
        antiAlias: edgeAntiAlias,
        screen: screen,
      );
    } else {
      canvas.save();
      applyCameraProjection(canvas, pose, cameraFrameSize!);
      _paintPaper(
        canvas,
        canvasRect,
        antiAlias: edgeAntiAlias,
        screen: screen,
      );
    }
    if (pose != null) {
      canvas.restore();
    }
    // F-192: the transition's own screen over the whole unit, inside the
    // unit's fade so the stage's thinning takes it along; a track above the
    // stage thins it by its own weight, as it thins its picture.
    paintTransitionVeils(canvas, unit, veils, thinnedBy: imageOpacity);
    canvas.restore();
  }

  /// Puts the view on [canvas] — the viewport's transform and, through a
  /// camera, its output frame's clip — and answers that frame: what [paint]
  /// lays the cut's unit in.
  Rect? _viewThrough(Canvas canvas) {
    if (viewport case final resolvedViewport?) {
      applyViewportTransform(
        canvas,
        resolvedViewport,
        devicePixelRatio: devicePixelRatio,
      );
    }
    if (cameraPose == null) {
      return null;
    }
    // The camera's output frame takes the canvas's place in viewport
    // space; the projection inside it is the camera's own
    // ([cameraProjectionMatrix]).
    final frameSize = cameraFrameSize!;
    final frameRect = Rect.fromLTWH(
      0,
      0,
      frameSize.width.toDouble(),
      frameSize.height.toDouble(),
    );
    canvas.clipRect(frameRect);
    return frameRect;
  }

  @override
  Object get props => (
    canvasSize,
    viewport,
    cameraPose,
    cameraFrameSize,
    ByList(veils),
    imageOpacity,
    paperColor,
    paperBackground,
    pasteboardColor,
    pasteboardReach,
    paintPaper,
    // The pan-phase snap reads it — a monitor move must repaint, not
    // keep the old phase.
    devicePixelRatio,
  );
}
