import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart';

import '../core/display_filter.dart' show PictureLanding;
import '../core/sync_image_upload.dart';
import '../models/canvas_size.dart';
import '../models/canvas_viewport.dart';
import '../models/composite_tree.dart';
import '../native/app_gpu_engine.dart';
import '../native/engine_refusals.dart';
import '../native/screen_texture.dart';
import '../services/camera_frame_corners.dart'
    show CameraView, cameraViewOver;
import '../services/camera_projection_matrix.dart';
import '../services/cel_looks.dart';
import '../services/playback/frame_demand.dart';
import '../services/layer_pose_matrix.dart'
    show LayerPlacement, viewportOfTheShot;
import '../services/viewport_transform_matrix.dart' show viewportOfSimilarity;
import 'canvas/canvas_layer_stack_view.dart'
    show CanvasStackRow, EngineStackScreen, FramePage;
import 'canvas/fx_plugin_stages.dart';
import 'canvas/viewport_canvas_transform.dart' show applyViewportTransform;
import 'playback/camera_shot.dart'
    show canvasCutOnScreen, clipToTheCut, shotClipOnScreen;
import 'playback/frame_pictures.dart';
import 'playback/stacked_frame_picture.dart' show FramePictureKey;

/// A frame on the engine, for its taker to free, and the canvas rect it is
/// a picture of, a pixel a pixel ([shotOfItsWorld]).
typedef RegionShot = ({GpuShown frame, ui.Rect over});

/// What a shot lays over its picture, in CANVAS space under the view the
/// picture is shown through — handed the scale that view rasters a canvas
/// pixel at, which a `Canvas` will not tell anyone: a pass that rasters a
/// picture of its own (an SE tag with its row's effects) asks it as a
/// folder does.
typedef CameraOverlayPass = void Function(ui.Canvas canvas, double rasterScale);

/// A picture a shot lays over its frame's, as the canvas lays one over the
/// frame it stands on: the picture [of] the cut's frame that its [nodes]
/// are, on no paper — and, where it stands in the shot, where that [shot]
/// lies on the canvas at the frame (`shotPlacement`). The SE rows' name
/// tags stand in it (`FrameGhosts.nameTags`; 🗣️F-651, I-67-Q1 「이름표를
/// 카메라 화면 기준으로 읽는다」); the onion's ghosts that lie on top, on the
/// canvas itself, cut at its edge as the frame is (`FrameGhosts.alone`).
typedef ShotOver = ({
  FrameGhosts of,
  List<CompositeNode<CanvasStackRow>> nodes,
  LayerPlacement? shot,
});

/// Lets go of a frame's picture where no step of a run wants it
/// (`PlaybackCacheBudget.letGoUnwanted`).
typedef LetGoUnwanted = Future<void> Function(FramePictureKey key);

/// Whose pictures a shot is read off, and who is told of one it is done with
/// ([frameOnTheEngine]).
typedef ShotOf = ({FramePictures pictures, LetGoUnwanted letGoUnwanted});

/// What a shot of a frame's world draws ([shotOfItsWorld]): the [nodes] of
/// [frame] on [page], over [ground], their cels read by [looks].
typedef WorldDrawn = ({
  List<CompositeNode<CanvasStackRow>> nodes,
  DemandedPicture frame,
  FramePage page,
  ui.Color ground,
  CelLooks looks,
});

/// The frame [shoot] makes on the engine ([frameOnTheEngine]) read back
/// once as a picture of the caller's own to dispose ([pictureOfLaid]), and
/// the frame let go.
///
/// Shot again where the engine it was made on went before it was read,
/// and another stands in its place ([EngineRefusals.anotherStandsFor]):
/// the word that a device is gone comes inside a wait, and the read is
/// the first one after the frame's last lay (🔬2026-12-01: a device
/// destroyed as the shot drew over its picture refused nothing till the
/// read, gone for memory or not).
Future<ui.Image> pictureOfShot(Future<GpuShown> Function() shoot) async {
  for (;;) {
    final laid = await shoot();
    try {
      return await pictureOfLaid(laid);
    } on GpuRefused {
      if (!await EngineRefusals.anotherStandsFor(laid.export.engine)) {
        rethrow;
      }
    } finally {
      laid.free();
    }
  }
}

/// [picture] on a frame [export] makes ([frameOfRows]), for the caller to
/// free: what a writer is handed of a picture the app draws for itself, a
/// sheet's page or a conte's, read back the way a frame made on the engine
/// is ([pictureOfLaid]). [picture] stays the caller's.
Future<GpuShown> frameOfPicture(GpuExport export, ui.Image picture) async {
  final rows = await picture.toByteData();
  return frameOfRows(
    export,
    rows!.buffer.asUint8List(),
    picture.width,
    picture.height,
  );
}

/// [rows] — [width] × [height] premultiplied pixels, red first — on a
/// frame [export] makes of them ([GpuExport.stack]), uploaded, for the
/// caller to free. [rows] stay the caller's.
Future<GpuShown> frameOfRows(
  GpuExport export,
  Uint8List rows,
  int width,
  int height,
) async {
  final uploaded = export.upload(rows, width, height);
  try {
    final frame = export.stack(width, height, laid: [uploaded.whole]);
    try {
      await frame.standing();
    } on Object {
      frame.free();
      rethrow;
    }
    return frame;
  } finally {
    uploaded.free();
  }
}

/// [laid] — a frame an export made ([GpuExport.stack]) — read back once
/// as a picture, by that export ([GpuShown.export]): what a panel or a
/// preview is handed of a frame made on the engine, while the hand goes on
/// ([GpuReadout]).
Future<ui.Image> pictureOfLaid(GpuShown laid) async {
  final rows = await laid.export.read(laid).take();
  return pictureOf(PremultipliedRows(rows, laid.width, laid.height));
}

/// [frame]'s one picture of [nodes] ([FramePictures.pictureOf]) shown
/// through [view] onto a frame of [output] pixels the export makes
/// ([GpuExport.shot]) — on [ground], cut at the canvas's edge where
/// [cutsToTheCanvas] says ([canvasCutOnScreen]; a film shows no pasteboard,
/// 「페이스트보드는 포함 안 시킴」), and [over] rastered and laid over it
/// through the same view — for the caller to free: its last picture made on
/// the engine, so what a writer takes of it is read back once
/// (gpu-export-path ①⑵), and a panel's picture of it is read back as one
/// ([pictureOfShot]). ↩️`frameShot` read it back as a picture for every
/// caller, until a conte PDF read its cells as its file keeps them (card
/// conte-pdf-panels-read-back-twice).
///
/// ⚠️A cut on whole pixels is laid within them, and only an anti-aliased
/// one — a camera turned — through the cover the app rasters of it: the
/// one cut either way ([canvasCutOnScreen]).
///
/// 🚨★★★ONE DOOR FOR EVERY PICTURE OF A FRAME THAT GOES TO A FILE OR A
/// PANEL (7′, exports on the engine — 유저 11-08 「지금화면이랑
/// 맞출필요는없어 … 바뀌고 나서만 동일하면되」): a panel's print, a film's
/// frame, a still, a layered file's row, a cel. Each is the picture the
/// engine keeps of the frame, as the canvas shows it ([EngineStackScreen
/// .show]: the view landed as [view] says — the camera's look through the
/// camera, snapped over the canvas itself ([CameraView.landing]) — and read
/// by its scale's filter) — so a still and a panel through one view on one
/// paper are one picture, to the byte. ↩️An export composited its rows again on Flutter, each through the
/// camera (`CameraFrameRenderService.renderThroughCamera`), and a panel's
/// picture came out a few levels apart from the still beside it.
///
/// A frame there is no picture to cut from — its page alone, one a canvas
/// holds as its own over what no cel stores — is drawn as its cels stand
/// ([FramePictures.drawingNow]), through the same view.
///
/// On [frame]'s page, or [page] where the picture is drawn on another
/// ([FramePictures.keyOfStack]): a file's rows on the ground it is made on.
///
/// 🚨★★★ITS CELS ARE LOOKS ([CelLooks]; `gpu-canonical-store-Q10`, 유저
/// 2026-11-10 「추천대로 법 지키도록」): what a shot reads leaves the store as
/// it found it. Held by [looks] where a run holds them across its frames,
/// else for this shot alone.
///
/// ⚠️[nodes] are asked of the frame after its movie cels are hydrated
/// (`MovieCelHydrator.hydrate`): where a movie's picture was laid is part
/// of where its row lies.
///
/// Its picture is made in the store's line as one made ahead, or at its
/// front where [shownNow] says it is on screen now
/// ([FramePictures.pictureOf]).
///
/// The [picturesOver] are laid over it, the first lowest, under [over]: each
/// shot through the same view, after its shot's placement on the canvas
/// where it stands in one ([ShotOver]).
///
/// 🚨A SHOT IS WORK OF ONE ENGINE ([_oneShot]) — and shot again, whole, on
/// the next where the one it began on refused it and another stands in
/// its place ([EngineRefusals.anotherStandsFor]): the picture it had
/// taken, its target and its frame are let go with the shot, and taken
/// again.
///
/// 🚨[outOfTheLine] draws it as its cels stand, asking no picture of the
/// store: what a frame in that line waits for (`CelInOne`) would stand
/// behind the frame that waits, and neither would come.
///
/// Read off [pictures]' own stores: its frames' pictures, and the cels they
/// are of. [letGoUnwanted] is told of a picture the shot is done with
/// (`PlaybackCacheBudget.letGoUnwanted`).
Future<GpuShown> frameOnTheEngine({
  required FramePictures pictures,
  required LetGoUnwanted letGoUnwanted,
  required List<CompositeNode<CanvasStackRow>> nodes,
  required DemandedPicture frame,
  FramePage? page,
  required CameraView view,
  required CanvasSize output,
  required ui.Color ground,
  bool cutsToTheCanvas = true,
  List<ShotOver> picturesOver = const [],
  CameraOverlayPass? over,
  CelLooks? looks,
  bool shownNow = false,
  bool outOfTheLine = false,
}) async {
  final store = pictures.store;
  final looking = looks ?? CelLooks(pictures.layerImages.frameStore);
  for (;;) {
    // The tools open as the shot begins: a refusal is asked of their
    // engine. ⚠️Read with no wait — the shot asks for its picture in the
    // turn it is asked in, as it did before it was shot again
    // ([_oneShot]). ⚠️Not the ones the shot takes: those are the next
    // engine's once the app let this one go as the shot waited, and the
    // refusal is of this one's picture on that one's target.
    final began = store.toolsOpen;
    try {
      return await _oneShot(
        pictures: pictures,
        letGoUnwanted: letGoUnwanted,
        nodes: nodes,
        frame: frame,
        page: page,
        onTheRaster: panelViewOnRaster(view, output),
        landing: view.landing,
        output: output,
        ground: ground,
        cutsToTheCanvas: cutsToTheCanvas,
        picturesOver: picturesOver,
        over: over,
        looks: looking,
        shownNow: shownNow,
        outOfTheLine: outOfTheLine,
      );
    } on GpuRefused {
      // ⚠️None open as it began — the app's engine still on its way —
      // and the refusal is told: of an engine opened and gone within
      // the one shot.
      if (began == null ||
          !await EngineRefusals.anotherStandsFor(began.composite.engine)) {
        rethrow;
      }
      // The store's tools are the next engine's once the app has let
      // this one go (`RenderCaches`): the same ones are no other to
      // shoot on, and the refusal is told. ⚠️The loop's bound, which no
      // test reaches: a session's store lets go with its tools.
      if (identical(await store.tools, began)) {
        rethrow;
      }
    }
  }
}

/// [drawn] shot square over what of the canvas [region] its world reaches ([_worldOf]), a pixel a pixel, the
/// pasteboard kept: past its world a frame holds nothing. Null where its
/// world reaches none of [region].
///
/// 🔬Card a-rider-bake-draws-the-whole-wall-a-cel (저장 11-16, Surface): a
/// bake drew each cel over the whole wall — 7020×4962 on the default canvas
/// — ≈125 ms to draw and ≈60 ms to read which of its pixels are clear, for a
/// 28-pixel ink. ⛔Not the ink's own box: what a frame is drawn over is where
/// it stands, the page and every row's content as far as its chain reaches —
/// the one law its picture is kept over.
Future<RegionShot?> shotOfItsWorld(
  ShotOf of,
  WorldDrawn drawn, {
  required ui.Rect region,
  bool outOfTheLine = false,
}) async {
  final world = await _worldOf(of.pictures, drawn);
  final over = world.intersect(region);
  if (over.isEmpty) {
    return null;
  }
  final view = cameraViewOver(over);
  final shot = await frameOnTheEngine(
    pictures: of.pictures,
    letGoUnwanted: of.letGoUnwanted,
    nodes: drawn.nodes,
    frame: drawn.frame,
    page: drawn.page,
    view: view,
    output: view.frameSize,
    ground: drawn.ground,
    cutsToTheCanvas: false,
    looks: drawn.looks,
    outOfTheLine: outOfTheLine,
  );
  return (frame: shot, over: over);
}

/// The world [of] stands in ([StackedFrame.extent]): the
/// page and every row's content as far as its chain reaches, which the
/// engine keeps the frame's picture over. Its cels are read as the shot
/// reads them — as looks held for the frame — and one that would
/// not read stops the frame with why, as the shot's making stops it
/// (`FramePictures.make`).
///
/// 🚨Card an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-
/// read (공통 12-18): a cel that would not read was drawn without, and a
/// frame of it alone reached no world — the shot never asked, and a bake
/// laid its cel as an empty one and landed (an fx RASTERIZE of a row whose
/// one cel's file blinked).
Future<ui.Rect> _worldOf(FramePictures pictures, WorldDrawn of) async {
  final (:nodes, :frame, :page, ground: _, :looks) = of;
  final ahead = await pictures.readInStack(
    nodes,
    frame,
    page: page,
    looks: looks,
  );
  final drawn = pictures.drawingNow(
    nodes,
    frame,
    page: page,
    looks: looks,
    ahead: ahead,
  );
  if (drawn.missed case (final missed, final stack)) {
    Error.throwWithStackTrace(missed, stack);
  }
  return drawn.frame.extent;
}

/// [frameOnTheEngine]'s one shot: its target is opened on the engine its
/// tools are of and its frame made by the export there, so where the app
/// let an engine go while the shot waited — the picture it took another's
/// than its tools', or its export — the engine refuses the shot by name,
/// and none of it is carried over.
///
/// ↩️The target was opened on the engine the app had as the shot came to
/// it (`appGpuEngine`), after the waits the picture and the tools were
/// taken across: 관제 2026-11-13's 「기다린 뒤 지금의 엔진을 묻는다」, the
/// one place it was left.
///
/// ⚠️THE PICTURE IS ASKED FOR BEFORE ANY WAIT, the tools after it: asked
/// for a turn later — the tools taken first, 2026-12-01 — an export
/// window's preview got no picture where it had one, and drew the frame
/// as it stands on a screen of its own (🔬`export_conte_test.dart`, five
/// tests left that screen).
Future<GpuShown> _oneShot({
  required FramePictures pictures,
  required LetGoUnwanted letGoUnwanted,
  required List<CompositeNode<CanvasStackRow>> nodes,
  required DemandedPicture frame,
  required FramePage? page,
  required CanvasViewport onTheRaster,
  required PictureLanding landing,
  required CanvasSize output,
  required ui.Color ground,
  required bool cutsToTheCanvas,
  required List<ShotOver> picturesOver,
  required CameraOverlayPass? over,
  required CelLooks looks,
  required bool shownNow,
  bool outOfTheLine = false,
}) async {
  final picture = outOfTheLine
      ? null
      : await pictures.pictureOf(
          nodes,
          frame,
          shouldAbort: _stays,
          page: page,
          looks: looks,
          shownNow: shownNow,
        );
  GpuSurface? target;
  GpuShown? laid;
  try {
    // ⚠️What the frame read ahead is handed to its drawing, as the walk's
    // is (`FramePictures.drawingNow`). NO PIN KEEPS THIS LINE (mutant m21
    // of card `one-cut-of-fnk02-holds-nine-gigabytes`, 2026-11-15, lives):
    // it differs only where shots of one run overlap and its [looks] go on
    // twice between a cel landing and the drawing — the cel is then read
    // again here, on this thread. A pin would hold one cel's look ahead
    // landed and another's not, across two other shots of a session's
    // renderer — a store a test can stand in for is not a session's, and a
    // worker's turns cannot hold one cel of a frame back. 관제 11-15 22:26:
    // a note, not a pin.
    final asItStands = picture == null
        ? await pictures
              .readInStack(nodes, frame, page: page, looks: looks)
              .then(
                (ahead) => pictures.drawingNow(
                  nodes,
                  frame,
                  page: page,
                  looks: looks,
                  ahead: ahead,
                ),
              )
        : null;
    final tools = await pictures.store.tools;
    final raster = target = ScreenTexture.surfaceOfAShot(
      tools.composite.engine,
      output.width,
      output.height,
    );
    final size = (output.width, output.height);
    Future<void> showOn(GpuSurface onto) async {
      if (picture != null) {
        picture.screen.show(
          onto,
          size,
          viewport: onTheRaster,
          devicePixelRatio: 1,
          landing: landing,
        );
      } else {
        final screen = EngineStackScreen(tools.composite, tools.letters);
        try {
          // Its plug-ins' steps run first, as a picture's are when it is
          // laid (🗣️I-132-Q34 a).
          await await FxPluginStages.recordedThrough<Future<void>>(
            () => screen.compose(asItStands!.frame),
            discard: (round) => round.ignore(),
          );
          screen.show(
            onto,
            size,
            viewport: onTheRaster,
            devicePixelRatio: 1,
            landing: landing,
          );
        } finally {
          screen.free();
        }
      }
      // Why it did not show is the done's asked in the turn it is shown
      // ([GpuScreen.showStack]).
      await tools.composite.engine.done();
    }

    await showOn(raster);
    final made = laid = await _cutOver(
      raster,
      output,
      ground: gpuColourOf(ground.toARGB32()),
      cut: cutsToTheCanvas
          ? canvasCutOnScreen(
              frame.cut.canvasSize,
              onTheRaster,
              1,
              landing,
            )
          : null,
    );
    for (final (:of, nodes: laidOver, shot: standsIn) in picturesOver) {
      if (laidOver.isEmpty) {
        continue;
      }
      // Through the view the frame is shot through — after where its shot
      // lies on the canvas, where it stands in one — on nothing, laid over
      // the frame as a screen lays it over the shot (🗣️F-651).
      final one = await _oneShot(
        pictures: pictures,
        letGoUnwanted: letGoUnwanted,
        nodes: laidOver,
        frame: (
          cut: frame.cut,
          frameIndex: frame.frameIndex,
          paintPaper: false,
          ghosts: of,
        ),
        page: null,
        onTheRaster: standsIn == null
            ? onTheRaster
            : viewportOfTheShot(onTheRaster, standsIn),
        landing: landing,
        output: output,
        ground: const ui.Color(0x00000000),
        cutsToTheCanvas: standsIn == null && cutsToTheCanvas,
        picturesOver: const [],
        over: null,
        looks: looks,
        shownNow: shownNow,
      );
      try {
        made.export.lay(made, one);
      } finally {
        one.free();
      }
    }
    if (over != null) {
      await layDrawnOver(made.export, made, (canvas) {
        applyViewportTransform(canvas, onTheRaster);
        over(canvas, onTheRaster.zoom.abs());
      });
    }
    if (asItStands?.thrown case (final error, final stack)) {
      Error.throwWithStackTrace(error, stack);
    }
    await made.standing();
    laid = null;
    return made;
  } finally {
    laid?.free();
    target?.free();
    // 🚨Shot, the picture is left as the shot found it: one a step of the
    // run wants or a screen holds stays, and one made for the shot alone
    // goes ([PlaybackCacheBudget.letGoUnwanted]) — the shot's hold on it
    // released ([FramePictures.pictureOf]), whatever became of the shot.
    if (picture != null) {
      unawaited(
        letGoUnwanted(pictures.keyOfLooks(nodes, frame, looks, page: page)),
      );
      picture.release();
    }
  }
}

/// What [shot] shows laid over [ground], a frame of [output] — cut where
/// [cut] says, whole where there is none: within the whole pixels a hard
/// cut falls on, else through the cover the app rasters of it.
Future<GpuShown> _cutOver(
  GpuSurface shot,
  CanvasSize output, {
  required int ground,
  required ({List<ui.Offset> corners, ui.Clip behavior})? cut,
}) async {
  final export = await appGpuExportKernels.ready;
  final CanvasSize(:width, :height) = output;
  if (cut == null) {
    return export.shot(shot, width, height, ground: ground);
  }
  if (cut.behavior != ui.Clip.antiAlias) {
    final within = _wholePixelsOf(cut.corners);
    return export.shot(shot, width, height, ground: ground, within: within);
  }
  final covered = await _rasterOf(width, height, (canvas) {
    clipToTheCut(canvas, cut);
    canvas.drawPaint(ui.Paint()..color = const ui.Color(0xFFFFFFFF));
  });
  final cover = export.cover(
    Uint8List.fromList([
      for (var at = 3; at < covered.length; at += 4) covered[at],
    ]),
    width,
    height,
  );
  try {
    return export.shot(shot, width, height, ground: ground, cover: cover);
  } finally {
    cover.free();
  }
}

/// The pixels a hard cut's [corners] bound — [left, top, right, bottom),
/// whole pixels already ([shotClipOnScreen]).
(int, int, int, int) _wholePixelsOf(List<ui.Offset> corners) {
  var bounds = ui.Rect.fromPoints(corners.first, corners.first);
  for (final corner in corners.skip(1)) {
    bounds = bounds.expandToInclude(ui.Rect.fromPoints(corner, corner));
  }
  return (
    bounds.left.round(),
    bounds.top.round(),
    bounds.right.round(),
    bounds.bottom.round(),
  );
}

/// What [draw] draws on a raster of [onto]'s size, laid over [onto]
/// ([drawnOnTheEngine]).
Future<void> layDrawnOver(
  GpuExport export,
  GpuShown onto,
  void Function(ui.Canvas canvas) draw,
) async {
  final over = await drawnOnTheEngine(export, onto.width, onto.height, draw);
  try {
    export.lay(onto, over);
  } finally {
    over.free();
  }
}

/// What [draw] draws on a raster of [width] × [height], on the engine to
/// be laid over a frame there, for the caller to free: what the app draws
/// over a frame made on the engine — a shot's overlay, a stage's apron, a
/// cut's veils — drawn by Flutter and laid by the engine
/// (gpu-export-path ①⑵: the letters are Flutter's, Q30).
///
/// ↩️Where its painter said where it inked — a cut's names — only the
/// whole pixels round them were rastered, read back and put up
/// (🗣️an-exports-overlay-raster-reads-back-the-whole-frame-Q1, 유저
/// 2026-11-12 23:46: 「빠른 길 — 이름표 둘레만 굽는다」; 🔬a 4K frame's names
/// inked 1–20% of it, and the whole of it took 165–370 ms), until the
/// names were rows of the engine's picture (card
/// the-flutter-fx-chain-is-a-second-chain): nothing over a frame inks a
/// part of it alone since.
Future<GpuShown> drawnOnTheEngine(
  GpuExport export,
  int width,
  int height,
  void Function(ui.Canvas canvas) draw,
) async {
  _rastered(width, height);
  return export.upload(await _rasterOf(width, height, draw), width, height);
}

/// The size of each raster [drawnOnTheEngine] has made since a test began
/// recording them — null, recording none, till one does: what a test reads
/// of how much of a frame an overlay was rastered on, which its pixels do
/// not show.
///
/// ⚠️Written under `assert`, so it costs a release build nothing.
@visibleForTesting
List<(int, int)>? debugOverlayRasters;

void _rastered(int width, int height) {
  assert(() {
    debugOverlayRasters?.add((width, height));
    return true;
  }());
}

/// What [draw] draws on a raster of [width] × [height], premultiplied
/// RGBA.
///
/// [draw] is recorded on the whole raster — a painter that reads where it
/// stands on its canvas or how far it reaches reads what it would there. A
/// picture drawn on a canvas is what
/// `every_overlay_is_laid_on_the_engine_test` takes for a frame composed by
/// Flutter, and this one is the overlay's own lines and letters.
Future<Uint8List> _rasterOf(
  int width,
  int height,
  void Function(ui.Canvas canvas) draw,
) async {
  final recorder = ui.PictureRecorder();
  draw(
    ui.Canvas(
      recorder,
      ui.Offset.zero & ui.Size(width.toDouble(), height.toDouble()),
    ),
  );
  final drawn = recorder.endRecording();
  try {
    final image = await drawn.toImage(width, height);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    drawn.dispose();
  }
}

bool _stays() => false;

/// Where [view] lays the canvas on a raster of [output] pixels — its
/// camera's projection onto it, a device pixel the raster's: what every
/// [frameOnTheEngine] is drawn through, and a conte picture's live one
/// (`ContePictureLive`).
///
/// 🚨ONE SPELLING OF IT (conte-picture-print-and-live-part-at-edges, 유저
/// 11-07 「0 으로 맞춘다」). ↩️The live one reached the same map by another
/// road — through the paper, the slot's scale and then the box's — and
/// stood its camera at the middle of the frame's height scaled to the
/// box, where the print's stands at the middle of its raster's rounded
/// height: apart wherever the raster's height is rounded (a camera frame
/// or a moving camera's region off the raster's aspect).
CanvasViewport panelViewOnRaster(CameraView view, CanvasSize output) =>
    viewportOfSimilarity(
      cameraProjectionMatrix(view.pose, view.frameSize, outputSize: output),
    )!;
