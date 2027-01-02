import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show TextStyle;

import '../../models/brush_frame_key.dart';
import '../../models/cel_photo.dart';
import '../../models/sheet_marks.dart';
import '../../models/sheet_paint_layer.dart';
import '../../models/timesheet_document.dart';
import '../../models/timesheet_words.dart';
import '../../services/dialogue_reader.dart';
import '../sheet/sheet_image_cache.dart' show SheetImageLookup;
import '../sheet_painting.dart' show SheetInkLaid;
import 'timesheet_document_painter.dart';

/// Paints page [pageIndex] of [document] onto [canvas] over [width] by
/// [height] of it — the panel's strata, in the panel's order
/// ([SheetStratum]), [layers] and [contentParts] as
/// [renderTimesheetPageImage] takes them: what an export rasterizes, and
/// what the 「서식 맞추기」 window draws its sample cut with over a
/// company's picture (I-197-Q4), one painting for both.
void paintTimesheetPage(
  ui.Canvas canvas, {
  required TimesheetDocument document,
  required TimesheetDocumentLayout layout,
  required int pageIndex,
  required TimesheetWords words,
  required TextStyle face,
  required double width,
  required double height,
  ({
    List<SheetInk> windows,
    SheetInkLaid? laid,
    List<CelPhoto> Function(BrushFrameKey key) photosFor,
  })?
  ink,
  SheetImageLookup? imageFor,
  Set<SheetPaintLayer>? layers,
  Set<TimesheetContentPart>? contentParts,
}) {
  final page = layout.pageRect(pageIndex);
  TimesheetDocumentPainter painterOf(Set<SheetPaintLayer> drawn) =>
      TimesheetDocumentPainter(
        document: document,
        layout: layout,
        face: face,
        layers: drawn,
        contentParts: contentParts,
        words: words,
        ink: ink?.windows ?? const [],
        inkLaid: ink?.laid,
        inkPhotosFor: ink?.photosFor,
        imageFor: imageFor,
        // The image's pixels to a unit of the sheet, as it lays the page
        // below — what the photos are sampled for.
        effectiveRatio: math.min(width / page.width, height / page.height),
      );
  canvas
    ..save()
    ..scale(width / page.width, height / page.height)
    ..translate(-page.left, -page.top)
    ..clipRect(page);
  // A page's dialogue is read with the dictionary loaded once.
  DialogueReader.hold();
  for (final stratum in SheetStratum.values) {
    final drawn = {
      for (final layer in stratum.layers)
        if (drawsSheetLayer(layers, layer)) layer,
    };
    if (drawn.isNotEmpty) {
      painterOf(drawn).paint(canvas, layout.documentSize);
    }
  }
  DialogueReader.letGo();
  canvas.restore();
}
