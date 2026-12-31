import 'dart:ui' show Offset, Rect, Size;

import '../../models/canvas_point.dart';
import '../../models/conte/conte_sheet_layout.dart';
import '../../models/conte/conte_sheet_source.dart';
import '../../models/drawing_guide.dart' show SymmetryShape;
import '../../services/canvas_flood_fill.dart' show FillRange;
import '../brush/brush_tool_state.dart';
import '../editor_session_manager.dart';
import '../playback/colour_on_frame.dart';
import '../playback/fill_picture_over.dart' show fillRangeOn;
import '../sheet/sheet_image_cache.dart' show SheetImageLookup;
import '../sheet/sheet_reads.dart';
import '../sheet/sheet_windows.dart';
import '../sheet_painting.dart' show SheetPictureLookup;
import 'conte_ink.dart' show ConteShownPage;
import 'conte_page_painter.dart';
import 'conte_picture_ink.dart';
import 'conte_words_in.dart';

/// What the conte tells the tools that read it ([SheetReads]): the [pages]
/// on screen as they print, and in a picture the canvas's own reading of
/// its cut's frame and its block's row.
final class ConteSheetReads {
  ConteSheetReads(
    this._session, {
    required this.pages,
    required this.pictures,
    required this.cels,
    required this.source,
    required this.pictureFor,
    required this.imageFor,
    required this.toolInHand,
    required this.windowsMeeting,
  });

  final EditorSessionManager _session;
  final List<ConteShownPage> pages;
  final List<ContePicture> pictures;

  /// The cels the pictures draw into, each canvas size its own editor.
  final ContePictureInkController? cels;
  final ConteSheetSource source;
  final SheetPictureLookup pictureFor;
  final SheetImageLookup? imageFor;
  final BrushToolState Function() toolInHand;
  final List<SheetWindow> Function(Rect paper) windowsMeeting;

  /// These, of the pages' [windows].
  SheetReads of(List<SheetWindow> windows) => (
    windows: () => windows,
    windowsMeeting: windowsMeeting,
    papers: () => [for (final (:page, :at) in pages) _paperOf(page, at)],
    fillOnPicture: _fillOn,
    colourOnPicture: (window, point, source) => switch (_rowIn(window)) {
      final row? => colourOnFrame(_session, point, on: row, source: source),
      null => null,
    },
    cutOnPicture: (window, region, {required takeWhatItCuts}) =>
        switch (_rowIn(window)) {
          (:final cut, :final frameIndex, row: _) =>
            _session.pixelVerbs.cutShown(
              region,
              takeWhatItCuts: takeWhatItCuts,
              on: (cut: cut, frame: frameIndex),
              through: cels?.coordinatorFor(cut.canvasSize),
            ),
          null => null,
        },
  );

  SheetPaperShown _paperOf(ContePageLayout page, Offset at) {
    final words = conteWordsIn(
      _session.languageSettings.value.notationLanguage,
    );
    final size = Size(page.metrics.pageWidth, page.metrics.pageHeight);
    return (
      paper: at & size,
      of: (page, source, words),
      prints: (canvas, scale) => ContePagePainter(
        page: page,
        source: source,
        pictureFor: pictureFor,
        imageFor: imageFor,
        words: words,
      ).paint(canvas, size * scale),
    );
  }

  /// The frame [window]'s picture is of, and its block's row.
  RowOfAFrame? _rowIn(SheetPictureWindow window) => pictures
      .where((picture) => picture.window.id == window.id)
      .map(
        (picture) => (
          cut: picture.cut,
          frameIndex: picture.frame,
          row: picture.layer.id,
        ),
      )
      .firstOrNull;

  Future<FillRange?> _fillOn(
    SheetPictureWindow window,
    CanvasPoint point,
    SymmetryShape? symmetry,
  ) async {
    final row = _rowIn(window);
    final tool = toolInHand();
    return row == null
        ? null
        : fillRangeOn(
            _session,
            point,
            on: row,
            options: tool.fillOptions,
            opacity: tool.activeOpacity,
            space: window.placement,
            symmetry: symmetry,
          );
  }
}
