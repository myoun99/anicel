import 'dart:async';
import 'dart:ui' as ui;

import 'package:gpu_engine/gpu_engine.dart' show GpuShown;

import '../core/display_filter.dart' show PictureLanding;
import '../models/brush_frame_key.dart';
import '../models/cel_pictures.dart' show celLayersOf;
import '../models/composite_tree.dart';
import '../models/cut.dart';
import '../models/pasteboard_bounds.dart';
import '../services/camera_frame_corners.dart'
    show CameraView, cameraViewOver, pictureView;
import '../services/cel_looks.dart';
import '../services/cut_frame_composite_plan.dart' show layerColorOfRow;
import '../services/playback/frame_demand.dart';
import 'canvas/canvas_layer_stack_view.dart'
    show CanvasStackRow, celAsItself;
import 'debug/row_picture_steps.dart';
import 'editor_session_manager.dart';
import 'export/export_frame_renderer.dart'
    show celsAsWritten, exportFrameGround;
import 'frame_shots.dart';

/// A panel's picture — a storyboard block's, a conte cell's, on screen and
/// on a page written to a file: [render]s [cut] at a frame through its
/// camera, or over the canvas a conte cell's moving camera sweeps
/// ([pictureView]), so many pixels wide.
///
/// 🚨★★★CUT FROM THE FRAME'S ONE PICTURE (F-533-Q8, 유저 2026-11-05:
/// 「프레임 그림에서 잘라 쓴다」 · 「재료가 둘? … 최대한 하나로 통합하고싶음」 ·
/// 「콘티용지패널의 그림도 그렇고 최대한 하나만 쓰는방향으로 하자.
/// 효율적으로」): the picture the frame's maker keeps of it
/// ([FramePictures.pictureOf]) — the canvas's own wherever the panel stacks
/// the frame as the canvas does, the cut's rows on its paper with no ghost,
/// so a panel of the frame a pen is on composes nothing. It stacks the
/// cut's rows alone, no V row's fx and no track's SE row (R4 「변형은
/// 블록의 것이 아니다」; ⛔the printed picture carries no V row,
/// `EditingCanvas._underTheCutsFx`): a frame the canvas shows under them is
/// a picture of its own.
///
/// Shot as every picture of a frame that goes to a file is
/// ([frameOnTheEngine]), on [exportFrameGround].
///
/// 🚨★★★THE PRINT IS ITS LIVE ONE (conte-picture-print-and-live-part-at-
/// edges, 유저 11-07 「0 으로 맞춘다」 — F-215 「on하든off하든 바뀌는게
/// 없어야」). ↩️It was drawn as a film draws a row's picture
/// (`CameraFrameRenderService.renderThroughCamera`: the camera's projection
/// unsnapped, a texel copy where it moved pixels whole) and cut on the
/// camera's own outline: 🔬half a pixel from the live one wherever the
/// camera put the canvas between pixels — every slanted line in an
/// odd-sized shot — and an edge's pixel apart where it saw past the canvas.
/// So a panel is a film's frame only where the camera lands on whole
/// pixels; elsewhere it is that frame snapped to the panel's grid.
///
/// ↩️It was composed again for the panel, every row at the canvas's size
/// (`ExportFrameRenderer.renderPicture`) — 🔬S5_BA cut 352, 68 rows: about
/// 180 Mpx a picture, seconds of a Surface Pro 11's GPU each time the pen
/// came up — and showed the pasteboard inside the camera's frame, which a
/// film cuts.
class PanelPictures {
  PanelPictures({
    required this.session,
    PictureLanding Function()? landing,
    this.giveWay,
    this.leavingOut,
  }) : landing = landing ?? (() => session.camera.shotLanding);

  final EditorSessionManager session;

  /// How what these pictures shoot through the camera lands
  /// ([CameraView.landing]) — the screen's row for the panels on screen
  /// (`Camera.shotLanding`), unless a writer says otherwise: the conte
  /// tab's 「카메라 품질」 for a conte PDF's cells (🗣️F-652-Q3, 유저
  /// 2026-12-05: 「따로로 하자」). Asked at every picture: what is on screen
  /// follows the row as it changes.
  final PictureLanding Function() landing;

  /// The hand a picture on screen stands behind
  /// ([PlaybackPrerenderScheduler.untilHandUp]) — asked again at every step
  /// that waits: before the picture is read, before the engine is asked for
  /// it, and before it is read back and handed on to land. None where
  /// someone waits for it: a page written to a file.
  ///
  /// 🚨★ASKED AT EVERY STEP, NOT AT THE FIRST ALONE (card drawing-on-a-
  /// conte-layer-is-much-slower-in-the-conte-panel-than-in-the-timeline,
  /// 2026-12-04). Asked once, a picture whose wait had ended ran on into a
  /// stroke begun meanwhile and landed in its first frames, and the row
  /// showing it was drawn again live and taken again in them. 🔬Main PC,
  /// the person's 2560×1369 window, the conte at 9%, strokes 1.25 s apart:
  /// the conte panel's Cut row was taken again inside every stroke, and
  /// those strokes' first frames rastered at twice the timeline panel's.
  /// A step the engine was already handed runs to its end, as the warmer's
  /// lay does.
  final Future<void> Function()? giveWay;

  /// Where a page written to a file asks for the pictures: the cels its
  /// file goes without — a panel's rows written as a file writes them
  /// ([celsAsWritten]), every other cel read as it is now and stopping the
  /// picture where it would not read ([_looks]). None for a panel on
  /// screen, which skips a cel noted unreadable till its content changes
  /// (유저 2026-10-16).
  final Set<BrushFrameKey>? leavingOut;

  /// [cut] at [frameIndex], [width] pixels wide — over the canvas [region]
  /// where it is not the camera's view.
  Future<ui.Image> render(
    Cut cut,
    int frameIndex, {
    required int width,
    ui.Rect? region,
  }) => pictureOfShot(
    () => _handedOnAtRest(
      frame(cut, frameIndex, width: width, region: region),
    ),
  );

  /// [made] — a frame the engine made — once the hand is off again
  /// ([giveWay]): what reads it back and lands it does so with the hand
  /// off. Freed here if the wait fails.
  Future<GpuShown> _handedOnAtRest(Future<GpuShown> made) async {
    final shown = await made;
    try {
      await giveWay?.call();
    } on Object {
      shown.free();
      rethrow;
    }
    return shown;
  }

  /// [render]'s frame as the engine keeps it, for the caller to free: what a
  /// writer that reads it back itself takes (a conte PDF's cell, read once
  /// as its file keeps it).
  Future<GpuShown> frame(
    Cut cut,
    int frameIndex, {
    required int width,
    ui.Rect? region,
  }) async {
    final view = session.camera.panelViewForCut(
      cut,
      frameIndex,
      region,
      landing(),
    );
    return _madeAtRest(
      read: () => session.movieCels.hydrate(cut, frameIndex),
      shoot: () => frameOnTheEngine(
        pictures: session.playbackRig.framePictures,
        letGoUnwanted: session.playbackRig.playbackCache.letGoUnwanted,
        nodes: _written(
          session.editingCanvas
              .stackAt(cut: cut, frameIndex: frameIndex, drawingLayerId: null)
              .nodes,
        ),
        frame: panelFrame(cut, frameIndex),
        view: view,
        output: view.frameSize.scaledToWidth(width),
        ground: exportFrameGround,
        looks: _looks(),
      ),
    );
  }

  /// [nodes] as the page asking writes them ([leavingOut]), or as a screen
  /// stacks them where none writes.
  List<CompositeNode<CanvasStackRow>> _written(
    List<CompositeNode<CanvasStackRow>> nodes,
  ) => switch (leavingOut) {
    final leaveOut? => celsAsWritten(nodes, leaveOut: leaveOut),
    null => nodes,
  };

  /// Who looks at a panel's cels: a file's looks where a page asks
  /// ([leavingOut]), a screen's where none does.
  CelLooks _looks() => CelLooks(
    session.renderCaches.brushFrameStore,
    forAFile: leavingOut != null,
  );

  /// A frame's making with the hand off ([giveWay]): asked before what it
  /// is made of is [read] — a movie's frames decoded — and again before
  /// the engine is asked to [shoot] it.
  Future<GpuShown> _madeAtRest({
    required Future<void> Function() read,
    required Future<GpuShown> Function() shoot,
  }) async {
    await giveWay?.call();
    await read();
    await giveWay?.call();
    return shoot();
  }

  /// [cel] of [cut] as itself ([celAsItself]) over the cut's canvas, on its
  /// paper, [width] pixels wide — seen at [frameIndex], where a movie's
  /// picture of it is decoded: the picture a big row shows of its cel
  /// (I-187), over the checker an empty one shows alone.
  ///
  /// 🗣️I-187-Q8 (유저 2026-12-02): 「이 레이어랑 프레임 썸네일은 순수한
  /// 그림만을 보여주는것임. 즉 다른거없이 그 레이어의 그림만 보임」 — through
  /// no camera, and nothing of the rows over or under it.
  ///
  /// 🗣️I-187-Q12 (유저 2026-12-02): 「그림이 존재하면 블록이 원래색
  /// 돌아가듯이 배경이 캔버스용지색대로.」 — its clear pixels show the paper
  /// as the canvas shows it: the one paper a frame's page is laid with
  /// (`ProjectSettings.shownPlanes`), clear where the paper is off, and the
  /// checker under it shows there. ↩️Q8 was read as no paper at all.
  ///
  /// In the one colour its row shows in ([layerColorOfRow]) — CLIP STUDIO's
  /// thumbnail of a row whose レイヤーカラー is on, so a row tells its colour
  /// by its picture (a-row-shows-in-one-colour; 유저 2026-12-20 「판단
  /// 알아서 클튜기준으로 해줘」). ⛔Nothing else the row is laid with: Q8
  /// stands for its fx, its strength and its blend.
  ///
  /// Shot as a panel is, so a picture made for this shot alone is let go
  /// with it (`PlaybackCacheBudget.letGoUnwanted`).
  ///
  /// 🗣️a-row-picture-waits-for-the-bake-after-pen-up (유저 2026-12-04):
  /// 「굽는거 관계없이 펜업하면 바로 보이게」 · 「레이어 펼치면 … 빈블록인
  /// 상태에서 바뀌는데 바로 바뀌게 … 같은 근본적인 해결으로」 — laid at the
  /// front of the store's line, as the frame a screen stands on is
  /// (`FramePictures.makeShown`): a picture on screen now. ↩️It was laid
  /// as one made ahead, behind the warmer's lays, and waited for the
  /// warmer's quiet (`untilQuiet`) — 🔬Surface Pro 11, S5_BA cut 352: a
  /// row stood big showed its first picture after 1,308 ms, 1,234 of them
  /// that wait (F-639).
  Future<ui.Image> cel(
    Cut cut,
    BrushFrameKey cel,
    int frameIndex, {
    required int width,
  }) => pictureOfShot(
    () => _handedOnAtRest(_celFrame(cut, cel, frameIndex, width)),
  );

  /// [cel]'s frame as the engine keeps it, for [cel] to read back.
  Future<GpuShown> _celFrame(
    Cut cut,
    BrushFrameKey cel,
    int frameIndex,
    int width,
  ) {
    final view = cameraViewOver(cut.canvasSize.canvasRect);
    // What of its making each wait was, for a big row's (F-639 ①).
    final asked = RowPictureSteps.nowMicros;
    return _madeAtRest(
      read: () async {
        final handUp = RowPictureSteps.nowMicros;
        RowPictureSteps.waited(handUp - asked);
        await session.movieCels.hydrate(cut, frameIndex);
        RowPictureSteps.hydrated(RowPictureSteps.nowMicros - handUp);
      },
      shoot: () => frameOnTheEngine(
        pictures: session.playbackRig.framePictures,
        letGoUnwanted: session.playbackRig.playbackCache.letGoUnwanted,
        nodes: celAsItself(
          cel,
          layers: celLayersOf(cut, cel.layerId, cel.pictureId.cel),
          shownIn: layerColorOfRow(cut, cel.layerId),
        ),
        frame: panelFrame(cut, frameIndex),
        view: view,
        output: view.frameSize.scaledToWidth(width),
        ground: const ui.Color(0x00000000),
        cutsToTheCanvas: false,
        shownNow: true,
      ),
    );
  }
}

/// The frame a panel of [cut] at [frameIndex] is cut from, and a conte
/// picture drawn live stands on (`ContePictureLive`) — its print and it one
/// picture: on its paper, no ghost, as a canvas standing on it shows it.
/// A big row's cel is shot on it too ([PanelPictures.cel], I-187-Q12).
DemandedPicture panelFrame(Cut cut, int frameIndex) => (
  cut: cut,
  frameIndex: frameIndex,
  paintPaper: true,
  ghosts: FrameGhosts.none,
);
