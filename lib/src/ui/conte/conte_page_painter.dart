import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/brush_frame_key.dart';
import '../../models/canvas_viewport.dart';
import '../../models/cel_photo.dart';
import '../../models/conte/conte_page_marks.dart';
import '../../models/conte/conte_sheet_layout.dart';
import '../../models/conte/conte_sheet_source.dart';
import '../../models/conte/conte_words.dart';
import '../../models/sheet_marks.dart';
import '../../models/sheet_paint_layer.dart';
import '../repaint_props.dart';
import '../sheet/sheet_image_cache.dart' show SheetImageLookup;
import '../sheet_painting.dart';
import '../text/laid_out_glyph.dart' show laidOutWords;
import '../timeline/memo_token.dart';
import '../timeline/timeline_cut_end_handle.dart'
    show timelineCutEndPreviewFrameCount;
import '../timeline/timeline_drag_preview.dart' show TimelineDragPreview;
import 'conte_fonts.dart';

export '../../models/sheet_paint_layer.dart' show SheetPaintLayer;

/// [cut]'s length as the conte prints it while [preview] is in flight.
///
/// 🚨The SAME law the timeline's end line and the timesheet read
/// ([timelineCutEndPreviewFrameCount]) — a second answer here is how two
/// panels print one number differently for the length of a drag (F-88,
/// 유저: 「콘티패널의 초수도 똑같이」).
int conteLiveFramesOf(ConteCutSource cut, TimelineDragPreview? preview) =>
    timelineCutEndPreviewFrameCount(
      preview: preview,
      cutId: cut.cutId,
      playbackFrameCount: cut.durationFrames,
    );

/// What a conte page PRINTS of a drag: every cut's live length — the one
/// thing [ContePagePainter] reads off its `dragPreview` — compared by value.
///
/// 🚨sheet-prints-only-its-drags: a drag that moves nothing the conte prints
/// — a lane value, a block — prints the same, and the page neither repaints
/// nor stands its bake down for it.
Object conteDragPrint(ConteSheetSource source, TimelineDragPreview? preview) =>
    ByList([for (final cut in source.cuts) conteLiveFramesOf(cut, preview)]);

/// The conte page on a Canvas — the panel's and the PNG export's printer.
///
/// It decides nothing: the page is [contePageMarks], the one walk the PDF
/// replays too, and this prints those marks ([SheetCanvasPrinter]). What it
/// adds is what only a live panel has — the images it finds by name and the
/// drag a cut's length is following.
///
/// The paper is WHITE and the ink is black whatever the app theme is: this
/// is a printed page shown on a screen, not a panel.
class ContePagePainter extends CustomPainter with RepaintOnProps {
  ContePagePainter({
    required this.page,
    required this.source,
    this.pictureFor,
    this.picturesMadeOf,
    this.imageFor,
    this.viewport,
    this.effectiveRatio = 1.0,
    this.layers,
    this.inkImageFor,
    this.inkPhotosFor,
    this.picturesOverInk = const [],
    this.dragPreview,
    required this.words,
    // The thumbnail store (async pictures): a landed render must repaint
    // this painter even though none of the compared fields changed —
    // without it the cells stayed blank until the next pan/zoom.
    super.repaint,
  });

  final ContePageLayout page;
  final ConteSheetSource source;

  /// The words the page prints, in the notation language.
  final ConteWords words;

  /// The session's drag channel, or null where nothing can be in flight
  /// (the exports and focused tests, which print the built lengths).
  ///
  /// The sheet's NUMBERS follow a cut-length drag through it (F-88); the
  /// page geometry does not — the paper re-flows when the drag lands, so a
  /// step costs one text repaint rather than a re-layout.
  final ValueListenable<TimelineDragPreview?>? dragPreview;

  /// The panel's pan/zoom (the canvas-shell mount, #16). Null fits the page
  /// into the size it is given (the export paths).
  final CanvasViewport? viewport;

  /// The view's DPR — the SAME one the host snapped with.
  final double effectiveRatio;

  /// The finished composite for a cell, or null while it renders (the cell
  /// prints its form and text either way — a conte with no pictures yet is
  /// still a conte).
  final SheetPictureLookup? pictureFor;

  /// What the pictures the page shows are made of, cell by cell, asked as
  /// two of these compare — null where nothing is shown in them.
  ///
  /// 🚨THE MARKS DO NOT SAY IT (card a-moved-panels-picture-stays-behind-on-
  /// the-conte-paper, 2026-12-30): a picture's mark names its cut and its
  /// frame, and two panels that trade places leave the first of them at the
  /// frame it was. ↩️The words traded and the pictures stood where they
  /// were, till something else painted them. The storyboard's strip told
  /// them so already ([StoryboardThumbnails.madeOf]).
  final List<Object?> Function()? picturesMadeOf;

  /// A media image by its asset path — the company logo, and the files the
  /// ink's photos are drawn from (I-97).
  final SheetImageLookup? imageFor;

  /// Which strata to draw; null draws every one. [SheetPaintLayer] is the
  /// three sheets' shared vocabulary.
  final Set<SheetPaintLayer>? layers;

  /// The sheet ink's raster for one window key (R5) — each cell's row-band
  /// surface, at [ConteSheetMetrics.paperScale] over document points — for
  /// an EXPORT, which has no view to draw it through. Null (the resolver or
  /// the image) draws no ink.
  final ui.Image? Function(BrushFrameKey key)? inkImageFor;

  /// The photos laid on one window's ink (I-97), for an export, beside its
  /// raster — each drawn from its file by [imageFor].
  final List<CelPhoto> Function(BrushFrameKey key)? inkPhotosFor;

  /// on the paper shows there (F-216). Empty yields to none.
  final List<SheetPictureOverInk> picturesOverInk;

  ConteSheetMetrics get metrics => page.metrics;

  /// What this page prints, with the drag's lengths where one is in flight.
  List<SheetMark> marks() =>
      contePageMarks(
        page,
        source,
        liveFramesOf: _liveFramesOf,
        words: words,
      );

  @override
  void paint(Canvas canvas, Size size) {
    final printed = marks();
    SheetCanvasPrinter(
      style: conteTextStyleIn(source.fontFamily),
      layers: layers,
      images: SheetMarkImages(
        pictureFor: pictureFor,
        imageFor: imageFor,
        inkImageFor: inkImageFor,
        inkPhotosFor: inkPhotosFor,
      ),
      picturesOverInk: picturesOverInk,
    ).paint(
      canvas,
      size,
      (
        viewport: viewport,
        devicePixelRatio: effectiveRatio,
        paper: Size(metrics.pageWidth, metrics.pageHeight),
      ),
      printed,
    );
  }

  /// The live length of the cut [cutId] names ([conteLiveFramesOf]), or
  /// null with no drag channel.
  int? _liveFramesOf(String cutId) {
    final channel = dragPreview;
    return channel == null
        ? null
        : conteLiveFramesOf(source.cutById(cutId), channel.value);
  }

  @override
  // pictureFor/imageFor/inkImageFor/inkPhotosFor are deliberately absent:
  // fresh closures every build, and comparing them made every rebuild a
  // full-page repaint. What they answer arrives through `repaint` — a
  // landed thumbnail or logo, a stroke or its undo.
  //
  // ⛔Compared by what it PRINTS, not by what it was built from: the page
  // and the source are new objects after any change to the project, and
  // comparing them re-recorded every stratum for one typed letter (유저
  // 2026-09-25: 「텍스트 바뀌거나 하는데 용지 리빌드하면 너무
  // 비효율적이잖아」).
  Object get props => (
    ByList(_printed()),
    // The face they print in, which no mark says (I-215).
    source.fontFamily,
    viewport,
    effectiveRatio,
    ByList([
      for (final over in picturesOverInk) (over.picture, ByList(over.canvas)),
    ]),
    drawsSheetLayer(layers, SheetPaintLayer.picture)
        ? ByList(picturesMadeOf?.call() ?? const [])
        : null,
  );

  /// What this painter puts on the page: its strata's marks.
  List<SheetMark> _printed() => [
    for (final mark in marks())
      if (drawsSheetLayer(layers, mark.layer)) mark,
  ];
}

/// The conte's LINE BREAKS — one source for the panel and the PDF.
///
/// The panel lays the paragraph out in the one glyph cache
/// ([laidOutWords], `SheetCanvasPrinter`); this reads that layout back line
/// by line, and the PDF prints exactly these lines with NO second wrap.
/// Sharing the faces ([conteTextStyle]) makes the measurement identical,
/// sharing the lines makes disagreement structurally impossible — the ICU
/// niceties (no line opening with 。」, space-eating breaks) ride along
/// into the PDF for free.
///
/// Fonts shrink a STEP at a time and then clip (design): a column that
/// silently reflows to nothing is worse than one that admits it ran out.
///
/// Trailing whitespace at a break is trimmed (the break ate it — the old
/// greedy wrap's rule), and a hard `\n` never rides at a line's end.
List<String> conteWrappedLines(String text, TextStyle style, double maxWidth) {
  if (text.isEmpty) {
    return const [];
  }
  final painter = laidOutWords(text, style, wrapAt: maxWidth);
  final lines = <String>[];
  var index = 0;
  while (index < text.length) {
    final range = painter.getLineBoundary(TextPosition(offset: index));
    var end = range.isValid && range.end > index ? range.end : index + 1;
    if (end > text.length) {
      end = text.length;
    }
    var line = text.substring(index, end);
    if (line.endsWith('\n')) {
      line = line.substring(0, line.length - 1);
    }
    lines.add(line.trimRight());
    // A boundary that stops ON the newline would re-answer the same line
    // forever; step over it so the next line begins past the break.
    if (end < text.length && text.codeUnitAt(end) == 0x0A) {
      end += 1;
    }
    index = end;
  }
  return lines;
}
