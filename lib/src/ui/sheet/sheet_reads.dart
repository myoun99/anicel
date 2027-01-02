import 'dart:async';
import 'dart:ui' as ui;

import '../../models/bitmap_surface.dart';
import '../../models/canvas_point.dart';
import '../../models/cel_photo.dart';
import '../../models/drawing_guide.dart' show SymmetryShape;
import '../../models/guide_transform.dart';
import '../../services/canvas_flood_fill.dart' show FillRange;
import '../../services/canvas_read_source.dart';
import '../../services/canvas_selection_region.dart';
import '../../services/command.dart' show WorkAhead;
import '../../services/layer_pose_matrix.dart' show placementMatrix;
import '../sheet_painting.dart' show paintSheetInkWindow;
import 'sheet_image_cache.dart' show SheetImageLookup;
import 'sheet_windows.dart';

/// One paper of a sheet: where it lies among the windows, and what is
/// printed on it under its photos and its ink — its form, its words, its
/// pictures — drawn from its corner at [prints]' scale, pixels to a unit.
/// A paper that is [of] what another is of prints the same.
typedef SheetPaperShown = ({
  ui.Rect paper,
  Object of,
  FutureOr<void> Function(ui.Canvas canvas, double scale) prints,
});

/// What a sheet tells the tools that read it — the bucket, the eyedropper,
/// the cut.
typedef SheetReads = ({
  /// Every window of the papers on screen, bottom of the stack first — one
  /// too far off to be drawn through among them.
  List<SheetWindow> Function() windows,

  /// Every window of the sheet that may meet [paper], bottom of the stack
  /// first — of a page turned away, or of a box too small to be drawn in,
  /// as of one on screen: where what the hand carried comes down.
  List<SheetWindow> Function(ui.Rect paper) windowsMeeting,

  /// The papers on screen.
  List<SheetPaperShown> Function() papers,

  /// The range a fill pressed on a picture makes: the canvas's own there.
  Future<FillRange?> Function(
    SheetPictureWindow window,
    CanvasPoint point,
    SymmetryShape? symmetry,
  )
  fillOnPicture,

  /// The colour an eyedropper takes at [point] of the canvas a picture
  /// shows: the canvas's own there.
  int? Function(
    SheetPictureWindow window,
    CanvasPoint point,
    CanvasReadSource source,
  )
  colourOnPicture,

  /// The step that puts what [window]'s picture shows in [region] of its
  /// canvas in the cut tool's hand, and takes it off the picture's own rows
  /// where the cut does: the canvas's own there.
  ({WorkAhead ahead, void Function() step})? Function(
    SheetPictureWindow window,
    CanvasSelectionRegion region, {
    required bool takeWhatItCuts,
  })
  cutOnPicture,
});

/// A sheet's ink as it shows, for what reads it: every window, the cel of
/// each with its texts laid on it, and the files its photos are drawn from.
typedef SheetCels = ({
  List<SheetWindow> windows,
  BitmapSurface Function(SheetWindow window) celOf,
  SheetImageLookup? photoFiles,
});

/// The photos laid on a paper, by the window each is in, and the files they
/// are drawn from.
typedef SheetPhotosLaid = ({
  Map<SheetInkWindow, List<CelPhoto>> of,
  SheetImageLookup? files,
});

/// Whether [window] is one of [paper]'s.
bool isSheetWindowOn(SheetWindow window, ui.Rect paper) =>
    paper.contains(window.documentRect.center);

/// The photos of [cels] laid on [paper].
SheetPhotosLaid sheetPhotosOn(ui.Rect paper, SheetCels cels) => (
  of: {
    for (final window in cels.windows)
      if (window is SheetInkWindow && isSheetWindowOn(window, paper))
        if (cels.celOf(window).photos case final photos
            when photos.isNotEmpty)
          window: photos,
  },
  files: cels.photoFiles,
);

/// Draws [paper] with its [photos] laid on it — all that shows under its
/// ink — [onto] the pixels of [canvas].
Future<void> paintSheetUnderItsInk(
  ui.Canvas canvas,
  SheetPaperShown paper, {
  required GuideTransform onto,
  required SheetPhotosLaid photos,
}) async {
  final corner = onto.apply(
    CanvasPoint(x: paper.paper.left, y: paper.paper.top),
  );
  final scale = onto.grows;
  canvas
    ..save()
    ..translate(corner.x, corner.y);
  await paper.prints(canvas, scale);
  canvas
    ..restore()
    ..transform(placementMatrix(onto).storage);
  for (final MapEntry(key: window, value: its) in photos.of.entries) {
    paintSheetInkWindow(
      canvas,
      null,
      window.placement,
      photos: its,
      photoFiles: photos.files,
      displayScale: scale,
    );
  }
}
