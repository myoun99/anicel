import 'dart:ui' show Rect;

import 'package:vector_math/vector_math_64.dart' show Matrix4;

import '../../models/brush_frame_key.dart';
import '../../models/brush_history_policy.dart';
import '../../models/canvas_size.dart';
import '../../models/conte/conte_page_marks.dart'
    show conteCameraMarksOf, contePictureOf;
import '../../models/conte/conte_sheet_layout.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/frame.dart';
import '../../models/frame_id.dart';
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/project_id.dart';
import '../../models/sheet_marks.dart';
import '../../models/track_id.dart';
import '../../services/brush_frame_edit_session_store.dart';
import '../../services/brush_frame_editing_coordinator.dart';
import '../../services/brush_frame_store.dart';
import '../../services/camera_frame_corners.dart'
    show CameraView, pictureView;
import '../../services/camera_projection_matrix.dart';
import '../../services/cut_frame_composite_plan.dart' show layerPlacementAt;
import '../../services/project_lookup.dart' show cutPositionOf;
import '../canvas/active_stroke_overlay.dart';
import '../editor_session_manager.dart';
import '../playback/camera_shot.dart' show outlineThrough;
import '../sheet/sheet_ink_controller.dart';
import '../sheet/sheet_windows.dart';
import '../sheet_painting.dart' show SheetPictureOverInk;
import '../storyboard_layer_policy.dart';

/// What a picture window asks of the project the conte prints — the
/// session's own answers, so the pen and the printed picture read one
/// project: the cut, the cel's key and the camera at a frame.
typedef ContePictureProject = ({
  Cut? Function(CutId cutId) cutOf,
  BrushFrameKey Function(Cut cut, LayerId layerId, PictureId pictureId)
  celKeyOf,
  // The picture of a cel its pen draws into ([StandingCelLayers]): the
  // canvas's own answer.
  PictureId Function(LayerId row, Frame cel) pictureStoodOn,
  CameraView Function(Cut cut, int frameIndex) cameraViewOf,
  // The cel a picture of a cell with no block draws into, the conte row it
  // is on and the cut the picture draws through — named before it exists
  // (`AutoFrameForStroke.conteCelFor`); null for a cut with a block.
  ({Cut cut, Layer layer, FrameId frameId})? Function(Cut cut) conteCelOf,
  // Why the picture of a cel takes no ink, on the row it is of and through
  // the cut it draws through — null where it takes it, and where the cell
  // has no cel ([cel] null) while the stroke makes it.
  String? Function(Cut cut, Layer row, Frame? cel) refusalOf,
});

/// One picture the conte draws into while its brush is on: the window its
/// pen goes through, and what its live composite is painted from — the
/// cut at the picture's frame with the block's conte layer drawn live, the
/// picture as the page prints it and the camera's work written over it.
typedef ContePicture = ({
  SheetPictureWindow window,
  Cut cut,
  Layer layer,
  int frame,
  SheetPicture mark,
  Rect shown,
  List<SheetMark> cameraWork,

  /// What the picture shows, in its own pixels: the camera's frame, or the
  /// region its cell's moving camera sweeps (`pictureView`) — the most its
  /// raster ever has (`pictureRasterOf`, F-215-Q1).
  CanvasSize original,
});

/// The pictures of [page] the brush draws into: one per cell, into its
/// block's cel (conte-drawing-target ③). Their windows go ABOVE every ink
/// window, so a cell's band keeps what is drawn around its picture and the
/// cel what is drawn on it.
///
/// A cell with no block — a cut with no conte row, or a row whose every
/// block is gone — has nothing to draw into yet. Its picture draws as the
/// canvas's 「프레임 자동 생성」 would have it (유저 답 conte-drawing-target-
/// Q2 「토글을 따른다 (캔버스와 한 법)」): into the cel its first stroke
/// makes, through the cut as it will stand — or, where there is a row and
/// the toggle is off, into nothing, refusing the pen as the canvas does. So
/// does one on a row that is hidden ([ContePictureProject.refusalOf]).
///
/// [overlayOf] gives picture `id`'s live stroke, the one its pen draws and
/// its composite paints — held by what holds them both, which lets it go
/// after them.
List<ContePicture> contePictures(
  ContePageLayout page,
  ContePictureProject project,
  ActiveStrokeOverlayModel Function(String id) overlayOf,
) => [
  for (final cell in page.cells) ?_pictureOf(page, cell, project, overlayOf),
];

/// What [cell]'s picture draws into: its block's cel on [cut]'s conte row —
/// or, for a cell with no block, the cel its first stroke makes, drawn
/// through the cut `AutoFrameForStroke.conteCelFor` gives.
({Cut cut, Layer layer, FrameId frameId, bool pending})? _drawnOf(
  Cut cut,
  ContePlacedCell cell,
  ContePictureProject project,
) {
  final row = storyboardLayerForCut(cut);
  final frameId = cell.source.frameId;
  if (row != null && frameId != null) {
    return (cut: cut, layer: row, frameId: frameId, pending: false);
  }
  final made = project.conteCelOf(cut);
  if (made == null) {
    return null;
  }
  return (
    cut: made.cut,
    layer: made.layer,
    frameId: made.frameId,
    pending: true,
  );
}

ContePicture? _pictureOf(
  ContePageLayout page,
  ContePlacedCell cell,
  ContePictureProject project,
  ActiveStrokeOverlayModel Function(String id) overlayOf,
) {
  final found = project.cutOf(CutId(cell.cutId));
  final drawn = found == null ? null : _drawnOf(found, cell, project);
  if (drawn == null) {
    return null;
  }
  final (:cut, :layer, :frameId, :pending) = drawn;
  // One not made yet stands on the row already, as the stroke makes it.
  final cel = pending ? null : layer.frameById(frameId);
  final frame = cell.source.pictureFrame;
  final mark = contePictureOf(cell, page.metrics);
  final shown = mark.frame;
  final placement = layerPlacementAt(cut: cut, layer: layer, frameIndex: frame);
  final camera = project.cameraViewOf(cut, frame);
  final canvasToPaper = conteCanvasToPaper(mark, camera);
  // The cell, not the drawing: a drawing exposed twice is two pictures.
  final id = 'picture-${cell.cutId}-${cell.source.startFrame}';
  return (
    window: SheetPictureWindow(
      id: id,
      key: project.celKeyOf(
        cut,
        layer.id,
        // One not made yet is born with its first.
        switch (cel) {
          final cel? => project.pictureStoodOn(layer.id, cel),
          null => PictureId.first(frameId),
        },
      ),
      plane: cut.canvasSize,
      picture: (
        picture: mark,
        canvas: outlineThrough(cut.canvasSize, canvasToPaper),
        canvasToPaper: canvasToPaper,
      ),
      placement: placement,
      overlay: overlayOf(id),
      refusal: project.refusalOf(cut, layer, cel),
    ),
    cut: cut,
    layer: layer,
    frame: frame,
    mark: mark,
    shown: shown,
    cameraWork: [...conteCameraMarksOf(cell, page.metrics)],
    original: pictureView(camera, mark.canvasRegion).frameSize,
  );
}

/// A cut's canvas → the paper, for [mark]'s picture: what the picture
/// shows ([pictureView] — [camera], the camera at its frame, or the canvas
/// its cell's moving camera sweeps), then that view laid in
/// [SheetPicture.frame] — where every printer lays the picture, so the pen
/// lands where the print shows its stroke.
Matrix4 conteCanvasToPaper(SheetPicture mark, CameraView camera) {
  final view = pictureView(camera, mark.canvasRegion);
  final shown = mark.frame;
  final scale = shown.width / view.frameSize.width;
  return Matrix4.translationValues(shown.left, shown.top, 0)
    ..multiply(Matrix4.diagonal3Values(scale, scale, 1))
    ..multiply(cameraProjectionMatrix(view.pose, view.frameSize));
}

/// The pictures of [page] the paper's ink yields to — each cell's, and
/// where it shows its cut's canvas: no ink on the paper shows there, on
/// any printer (F-216). A cell whose cut [cutOf] does not find prints no
/// picture, and yields nothing.
List<SheetPictureOverInk> contePicturesOverInk(
  ContePageLayout page, {
  required Cut? Function(CutId cutId) cutOf,
  required CameraView Function(Cut cut, int frameIndex) cameraViewOf,
}) => [
  for (final cell in page.cells)
    if (cutOf(CutId(cell.cutId)) case final cut?)
      _overInk(
        contePictureOf(cell, page.metrics),
        cut,
        cameraViewOf(cut, cell.source.pictureFrame),
      ),
];

/// [page]'s pictures as the paper's ink yields to them, read off
/// [session]'s project and camera — the panel's call, and the exports'.
/// Where ink yields is the view's outline alone ([conteCanvasToPaper]),
/// however its picture lands: the screen's landing is as good as any.
List<SheetPictureOverInk> contePicturesOverInkIn(
  EditorSessionManager session,
  ContePageLayout page,
) => contePicturesOverInk(
  page,
  cutOf: (cutId) =>
      cutPositionOf(session.repository.requireProject(), cutId)?.cut,
  cameraViewOf: (cut, frameIndex) =>
      session.camera.cameraViewForCut(
        cut,
        frameIndex,
        session.camera.shotLanding,
      ),
);

SheetPictureOverInk _overInk(
  SheetPicture picture,
  Cut cut,
  CameraView camera,
) {
  final canvasToPaper = conteCanvasToPaper(picture, camera);
  return (
    picture: picture,
    canvas: outlineThrough(cut.canvasSize, canvasToPaper),
    canvasToPaper: canvasToPaper,
  );
}

/// The cels the conte's pictures draw into: the SESSION's cel store,
/// through a coordinator of its own per canvas size — a cut's canvas may
/// differ from the one the canvas panel stands on, and a coordinator holds
/// one. The plane of a picture window is its cel's canvas size.
///
/// ⛔It selects nothing on the canvas: its coordinators are its own, and
/// the canvas's sessions follow the store rather than whoever wrote it
/// (`BrushFrameEditingCoordinator._storeMovedPast`).
class ContePictureInkController extends SheetInkController<CanvasSize> {
  /// [cacheInvalidationSink] is the canvas's own: the cel is the canvas's,
  /// and the pictures and the playback that show it have to hear.
  ContePictureInkController({
    required BrushFrameStore cels,
    super.cacheInvalidationSink,
  }) : _cels = cels,
       super(const {}, store: cels);

  final BrushFrameStore _cels;

  final Map<CanvasSize, BrushFrameEditingCoordinator> _coordinators = {};

  /// Where a coordinator stands before its first cel is selected — never a
  /// cel of the project, and never written: every read and commit selects
  /// the window's own cel first.
  static const BrushFrameKey _standing = BrushFrameKey(
    projectId: ProjectId('conte-picture'),
    trackId: TrackId('conte-picture'),
    cutId: CutId('conte-picture'),
    layerId: LayerId('conte-picture'),
    pictureId: PictureId.first(FrameId('conte-picture')),
  );

  @override
  BrushFrameEditingCoordinator coordinatorFor(CanvasSize plane) =>
      _coordinators.putIfAbsent(
        plane,
        () => BrushFrameEditingCoordinator(
          initialFrameKey: _standing,
          frameStore: _cels,
          sessionStore: BrushFrameEditSessionStore(canvasSize: plane),
          historyPolicy: const BrushHistoryPolicy(),
        ),
      );

  @override
  BrushFrameStore storeFor(CanvasSize plane) => _cels;
}
