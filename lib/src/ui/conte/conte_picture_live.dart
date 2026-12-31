import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../models/app_camera_look_settings.dart';
import '../../models/bitmap_surface.dart';
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../models/sheet_marks.dart';
import '../../services/camera_frame_corners.dart' show CameraView;
import '../canvas/canvas_zoom_scale.dart';
import '../playback/frame_picture_view.dart';
import '../canvas/outline_clipper.dart';
import '../canvas/picture_up_view.dart' show PaperViews, PictureUpViewScope;
import '../editor_session_manager.dart';
import '../export/export_frame_renderer.dart' show exportFrameGround;
import '../frame_shots.dart' show panelViewOnRaster;
import '../panel_pictures.dart' show panelFrame;
import '../sheet/sheet_ink_strokes.dart';
import '../sheet_painting.dart';
import '../text/canvas_letter_faces.dart';
import 'conte_fonts.dart';
import 'conte_picture_ink.dart';

/// The pictures the brush draws into, painted LIVE while the conte's brush
/// is on (유저 답 conte-picture-display-Q1 「실시간 합성 (정확)」): the cut at
/// the picture's frame through the camera — the frame's one picture
/// ([FramePictureView], one-picture-per-frame ②-3), with the block's conte
/// layer standing in the tree as the live row — so a stroke shows where,
/// and how, the composite will have it, and the pen-up changes nothing.
///
/// Laid over the printed picture as the picture is printed: the camera's
/// frame on the ground the picture renders on ([exportFrameGround]), the
/// layers cropped at the canvas — and the camera's work written over it
/// again inside its shot, since there it covers what the page wrote.
class ContePictureLive extends StatelessWidget {
  const ContePictureLive({
    super.key,
    required this.pictures,
    required this.session,
    required this.surfaceOf,
    required this.strokes,
    required this.views,
    required this.effectiveRatio,
    required this.paper,
    required this.fontFamily,
  });

  final List<ContePicture> pictures;
  final EditorSessionManager session;

  /// The cel each picture draws — its window's own session, so the live
  /// row is the surface the pen is drawing on.
  final BitmapSurface Function(ContePicture picture) surfaceOf;

  /// The sheet's strokes, and what a tool holds of its cels.
  final SheetInkStrokes strokes;

  /// The page's own transforms — paper to screen: a picture is drawn for
  /// the view as it is ([PaperViews.live]); its shot and the camera's work
  /// over it stand where its picture up stands ([PaperViews.shown], F-673).
  final PaperViews views;
  final double effectiveRatio;

  /// The page's size in paper units.
  final Size paper;

  /// The family the sheet sets its words in (`ConteSheetSource.fontFamily`).
  final String? fontFamily;

  /// Built again when the screen's camera look changes
  /// ([AppCameraLookSettings]): it lands as its print does, and the print
  /// is drawn again in the new look (`StoryboardCutThumbnailStore`).
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppCameraLookSettings>(
      valueListenable: AppCameraLookSettings.settings,
      builder: (context, _, _) => IgnorePointer(
        child: ListenableBuilder(
          listenable: strokes.heldMoved,
          builder: (context, _) => Stack(
            children: [
              for (final picture in pictures)
                Positioned.fill(child: _live(context, picture)),
            ],
          ),
        ),
      ),
    );
  }

  /// [picture] composited into a raster of its print's size
  /// ([pictureRasterOf]) and laid where its print is laid ([pictureLaid]),
  /// filtered as its print is ([sheetPictureQuality]) — the brush switch
  /// changes nothing on screen (🗣️F-215-Q1, 유저 2026-10-08: 「둘 다 카메라
  /// 해상도로」; F-215: 「on하든off하든 바뀌는게 없어야」).
  ///
  /// ↩️It drew the canvas's pixels straight onto the screen: magnified past
  /// the camera it showed more than the film has, and sharper than the
  /// print beside it (10-02: 「끄면 부드럽고 켜면 선명」).
  Widget _live(BuildContext context, ContePicture picture) {
    final raster = pictureRasterOf(
      SheetDeviceGrid.through(
        views.live,
        effectiveRatio,
      ).printedPicture(picture.mark),
      effectiveRatio,
      picture.original,
    );
    final box = Size(
      raster.width / effectiveRatio,
      raster.height / effectiveRatio,
    );
    final laid = pictureLaid(picture.mark, views.live);
    return ClipPath(
      clipper: _shotOf(picture),
      child: Stack(
        children: [
          Positioned(
            left: 0,
            top: 0,
            width: box.width,
            height: box.height,
            child: Transform(
              transform: Matrix4.translationValues(laid.left, laid.top, 0)
                ..multiply(
                  Matrix4.diagonal3Values(
                    laid.width / box.width,
                    laid.height / box.height,
                    1,
                  ),
                ),
              filterQuality: sheetPictureQuality(
                raster.width,
                laid,
                effectiveRatio,
              ),
              child: _composite(context, picture, raster, laid.topLeft),
            ),
          ),
          Positioned.fill(child: _cameraWorkOf(picture)),
        ],
      ),
    );
  }

  /// What [picture]'s print is shot through (`Camera.panelViewForCut`):
  /// the camera at its frame, or the canvas its cell's moving camera
  /// sweeps — and how what it shoots lands, the print's as the live one's:
  /// as the screen's row says (`Camera.shotLanding`, F-652-Q3).
  CameraView _printView(ContePicture picture) =>
      session.camera.panelViewForCut(
        picture.cut,
        picture.frame,
        picture.mark.canvasRegion,
        session.camera.shotLanding,
      );

  /// Where the print shot through [view] lays the canvas on its [raster],
  /// in the box's logical pixels ([panelViewOnRaster]).
  CanvasViewport _onTheRaster(CameraView view, CanvasSize raster) =>
      CanvasZoomScale(effectiveRatio).fromDevice(
        panelViewOnRaster(view, raster),
      );

  /// [picture]'s camera work written again over it, inside its shot.
  ///
  /// 🚨Only where the live one covers what the page wrote: inside its shot
  /// (conte-picture-print-and-live-part-at-edges). ↩️Over the whole page, a
  /// moving camera's frames were written twice wherever they ran past the
  /// shot's last whole pixel — 🔬30–58 levels darker along their lines with
  /// the brush on.
  Widget _cameraWorkOf(ContePicture picture) => CustomPaint(
    painter: _CameraWork(
      marks: picture.cameraWork,
      sheet: (
        viewport: views.shown,
        devicePixelRatio: effectiveRatio,
        paper: paper,
      ),
      fontFamily: fontFamily,
    ),
  );

  /// What [picture]'s [raster] holds: the frame's ground, and its canvas
  /// composited where its print lays it ([_onTheRaster]) — the canvas into
  /// the raster —, landed as the print lands, cut to the canvas's outline.
  Widget _composite(
    BuildContext context,
    ContePicture picture,
    CanvasSize raster,
    Offset laidAt,
  ) {
    final paper = PictureUpViewScope.paperOf(context);
    final window = picture.window;
    final view = _printView(picture);
    final drawn = session.editingCanvas.stackAt(
      cut: picture.cut,
      frameIndex: picture.frame,
      drawingLayerId: picture.layer.id,
    );
    return FramePictureView(
      key: ValueKey<String>('conte-picture-live-${window.id}'),
      run: (
        landings: session.playbackRig.prerenderScheduler.landings,
        pictures: session.playbackRig.framePictures,
      ),
      // The frame its print is cut from: the print and the live one are
      // one picture (F-533-Q8).
      picture: panelFrame(picture.cut, picture.frame),
      // And drawn as the print is, by the walk: the brush switch changes no
      // pixel of it (conte-picture-display-Q1 「실시간 합성 (정확)」), where a
      // sheet's tent, its screens laid first, parts by two levels. Nor
      // does a page of them keep a world's sheet each — Q18 「one」 is the
      // canvas's, which the hand pans and zooms (card the-galaxy-tab-
      // canvas-went-slow-on-build-1095-Q18, its cost: one sheet).
      drawnAsItsPrint: true,
      nodes: drawn.nodes,
      viewport: _onTheRaster(view, raster),
      landing: view.landing,
      live: (
        activeSurfacePainter: strokes.paintedOn(window, surfaceOf(picture)),
        floatOverlay: null,
        liftedRows: const {},
      ),
      laysWhatItMisses: true,
      // The page prints this picture under it: taking over from the
      // print, the live one may not go blank for the frames its picture
      // takes to make — it is drawn as it stands meanwhile (F-215, 유저
      // 2026-09-28: 「브러시 허용 on시 … 그림이 사라졌다가 다시 렌더되서
      // 보이기시작. on하든off하든 바뀌는게 없어야」) — from every cel it
      // draws, read for its first frame.
      wholeFrames: false,
      alreadyShown: true,
      // The ground the print stands on, across the camera's frame under
      // what the live one draws — none while it draws nothing (a frame
      // that waits for its plugins, its picture not made yet), so the print
      // shows — and the layers cut at the canvas, as the print's are.
      ground: exportFrameGround,
      cutAtCanvas: picture.cut.canvasSize,
      // On the conte's paper, laid where its view puts it: its frame up
      // stands where it was drawn there through a zoom, with the page and
      // the ink drawn with it (F-673, [PaperWithItsPictures]).
      panelsView: paper?.view,
      carriesTheOverlays: paper != null,
      placedOnPanel: paper == null ? null : laidAt,
    );
  }

  /// Where [picture] shows on the screen: the camera's frame in its slot,
  /// cut INSIDE on the page's grid ([SheetDeviceGrid.livePicture], F-197),
  /// the one call the paper's ink around it stops at too (F-216).
  OutlineClipper _shotOf(ContePicture picture) {
    final shot = SheetDeviceGrid.through(
      views.shown,
      effectiveRatio,
    ).livePicture(picture.mark);
    return OutlineClipper([
      shot.topLeft,
      shot.topRight,
      shot.bottomRight,
      shot.bottomLeft,
    ]);
  }
}

/// The camera's work over the live pictures — its frames, the trails of
/// their corners and its keys' names — printed as the page prints it.
class _CameraWork extends CustomPainter {
  _CameraWork({
    required this.marks,
    required this.sheet,
    required this.fontFamily,
  }) : super(repaint: CanvasLetterFaces.changes);

  final List<SheetMark> marks;

  /// The page as the printer lays it on the screen.
  final ({CanvasViewport? viewport, double devicePixelRatio, Size paper}) sheet;

  /// The family the sheet sets its words in.
  final String? fontFamily;

  @override
  void paint(Canvas canvas, Size size) {
    SheetCanvasPrinter(
      style: conteTextStyleIn(fontFamily),
      images: const SheetMarkImages(),
    ).paint(canvas, size, sheet, marks);
  }

  @override
  bool shouldRepaint(_CameraWork oldDelegate) =>
      !listEquals(oldDelegate.marks, marks) ||
      oldDelegate.sheet != sheet ||
      oldDelegate.fontFamily != fontFamily;
}
