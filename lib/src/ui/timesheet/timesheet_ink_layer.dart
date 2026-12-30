import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/bitmap_surface.dart';
import '../../models/canvas_viewport.dart';
import '../../models/cut_id.dart';
import '../../models/sheet_marks.dart';
import '../../models/timesheet_ink_keys.dart';
import '../../models/timesheet_words.dart';
import '../../services/history_manager.dart';
import '../brush/brush_tool_state.dart';
import '../canvas/picture_up_view.dart' show PaperViews;
import '../canvas/viewport_canvas_transform.dart' show canvasRectShown;
import '../effective_device_pixel_ratio.dart';
import '../playback/frame_picture_view.dart' show LiveCelScreen;
import '../session/sheet_photo_hold.dart';
import '../sheet/sheet_image_cache.dart' show SheetImageLookup;
import '../sheet/sheet_reads.dart';
import '../sheet/sheet_ink_layer.dart';
import '../sheet/sheet_ink_strokes.dart';
import '../sheet/sheet_windows.dart';
import '../text/app_face.dart' show appFaceOf;
import 'paint_timesheet_page.dart';
import 'timesheet_document_painter.dart';
import 'timesheet_ink_controller.dart';

/// The ink windows: one per page, the whole paper — a stroke is the page's
/// it starts on, kept to that page ([sheetInkRegions]).
///
/// A pixel of the ink is a pixel of the paper (F-294), and it stays where
/// it was written whatever the sheet prints under it (F-252, 유저
/// 2026-10-01: 「내용물이 뭐가 바뀌던 독립적」).
///
/// [pages] are the pages to lay windows for — every page the layout
/// prints when null.
List<SheetInkWindow> timesheetInkWindows({
  required TimesheetDocumentLayout layout,
  required CutId cutId,
  Iterable<int>? pages,
}) => [
  for (final pageIndex in pages ?? layout.pageIndexes)
    SheetInkWindow(
      id: 'page-$pageIndex',
      key: timesheetInkPageKey(cutId, pageIndex),
      placement: SheetInkPlacement(
        window: layout.pageRect(pageIndex),
        scale: layout.paperScale,
      ),
    ),
];

/// The windows of the pages [shown] of the paper lies on — the pages off it
/// keep their ink on their surfaces, with no window to draw through or show
/// it by: every page's would be a brush view and a screen each.
List<SheetInkWindow> timesheetInkWindowsOn({
  required TimesheetDocumentLayout layout,
  required CutId cutId,
  required Rect shown,
}) => timesheetInkWindows(
  layout: layout,
  cutId: cutId,
  pages: layout.pageStack.pagesMeeting(shown),
);

/// The sheet's ink as it shows, the brush on or off ([SheetInkScreens]):
/// a screen for each page on screen, its cel the one [surfaceOf] says.
class TimesheetInkScreens extends StatelessWidget {
  const TimesheetInkScreens({
    super.key,
    required this.controller,
    required this.layout,
    required this.cutId,
    required this.views,
    required this.surfaceOf,
    required this.strokes,
    required this.paper,
    required this.drawnOn,
    this.imageFor,
    this.imageRepaint,
    this.photoHold,
  });

  /// [SheetInkScreens.paper].
  final Widget paper;

  /// [SheetInkScreens.drawnOn].
  final bool drawnOn;

  final TimesheetInkController controller;
  final TimesheetDocumentLayout layout;
  final CutId cutId;

  /// The paper's views ([SheetInkScreens.views]).
  final PaperViews views;

  /// Forwarded to [SheetInkScreens.surfaceOf].
  final BitmapSurface? Function(SheetWindow window) surfaceOf;

  final SheetInkStrokes strokes;
  final SheetImageLookup? imageFor;
  final Listenable? imageRepaint;
  final SheetPhotoHold? photoHold;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SheetInkScreens(
      windows: timesheetInkWindowsOn(
        layout: layout,
        cutId: cutId,
        // As far past the panel's edge as a screen is up: a page laid only
        // once it is seen brings its ink up a frame after it.
        shown: canvasRectShown(views.live, box.biggest).inflate(
          LiveCelScreen.spares(EffectiveDevicePixelRatio.of(context)) /
              views.live.zoom,
        ),
      ),
      keyPrefix: 'timesheet',
      views: views,
      surfaceOf: surfaceOf,
      strokes: strokes,
      inkChanges: controller,
      imageFor: imageFor,
      imageRepaint: imageRepaint,
      photoHold: photoHold,
      paper: paper,
      drawnOn: drawnOn,
    ),
  );
}

/// The sheet's ink input/display stack: every window hosts the SAME
/// interactive brush view the drawing canvas uses (current brush/eraser,
/// live overlay, dab commit), windowed onto its ink surface by a derived
/// viewport ([SheetInkLayer]).
class TimesheetInkLayer extends StatelessWidget {
  const TimesheetInkLayer({
    super.key,
    required this.controller,
    required this.layout,
    required this.cutId,
    required this.brushToolState,
    required this.historyManager,
    required this.viewport,
    required this.strokeActive,
    required this.strokes,
    required this.anEditMayBegin,
    required this.words,
    this.imageFor,
    this.imageRepaint,
    this.photoHold,
  });

  final TimesheetInkController controller;
  final TimesheetDocumentLayout layout;
  final CutId cutId;
  /// Forwarded to [SheetInkLayer.brushToolState] — heard, not handed over.
  final ValueListenable<BrushToolState> brushToolState;
  final HistoryManager historyManager;

  /// The live panel viewport (the same transform the document painter
  /// applies).
  final CanvasViewport viewport;

  /// Forwarded to [SheetInkLayer.strokeActive].
  final ValueNotifier<bool> strokeActive;

  /// Forwarded to [SheetInkLayer.strokes].
  final SheetInkStrokes strokes;

  /// Forwarded to [SheetInkLayer.anEditMayBegin].
  final bool Function(SheetWindow window)? anEditMayBegin;

  /// The words the sheet prints, as the tools that read it do.
  final TimesheetWords words;

  /// Forwarded to [SheetInkLayer.imageFor] and [SheetInkLayer.imageRepaint].
  final SheetImageLookup? imageFor;
  final Listenable? imageRepaint;

  /// Forwarded to [SheetInkLayer.photoHold].
  final SheetPhotoHold? photoHold;

  /// The pages as they show ([SheetInkLayer.reads]).
  List<SheetPaperShown> _papers(TextStyle face) => [
    for (final page in layout.pageIndexes)
      (
        paper: layout.pageRect(page),
        of: (layout.document, page, words, face),
        prints: (canvas, scale) => paintTimesheetPage(
          canvas,
          document: layout.document,
          layout: layout,
          pageIndex: page,
          words: words,
          face: face,
          width: layout.pageRect(page).width * scale,
          height: layout.pageRect(page).height * scale,
          imageFor: imageFor,
        ),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final face = appFaceOf(DefaultTextStyle.of(context).style);
    return LayoutBuilder(
      builder: (context, box) => _windowsOver(box.biggest, face),
    );
  }

  /// The layer for a [box] of the panel: windows for the pages on screen
  /// only ([timesheetInkWindowsOn]).
  Widget _windowsOver(Size box, TextStyle face) {
    final windows = timesheetInkWindowsOn(
      layout: layout,
      cutId: cutId,
      shown: canvasRectShown(viewport, box),
    );
    return SheetInkLayer(
      windows: windows,
      reads: (
        windows: () => windows,
        windowsMeeting: (paper) => timesheetInkWindowsOn(
          layout: layout,
          cutId: cutId,
          shown: paper,
        ),
        papers: () => _papers(face),
        // The timesheet prints no picture to press on.
        fillOnPicture: (_, _, _) async => null,
        colourOnPicture: (_, _, _) => null,
        cutOnPicture: (_, _, {required takeWhatItCuts}) => null,
      ),
      keyPrefix: 'timesheet',
      viewport: viewport,
      brushToolState: brushToolState,
      strokeActive: strokeActive,
      history: historyManager.gestures,
      inkChanges: controller,
      anEditMayBegin: anEditMayBegin,
      strokes: strokes,
      sessionStateFor: (window) => controller.sessionStateFor(null, window.key),
      textCelOf: (window) => controller.textCelOf(null, window.key),
      onStrokeCommitted: (window, strokeData) => controller.commitStroke(
        plane: null,
        key: window.key,
        strokeData: strokeData,
        historyManager: historyManager,
      ),
      imageFor: imageFor,
      imageRepaint: imageRepaint,
      photoHold: photoHold,
    );
  }
}
