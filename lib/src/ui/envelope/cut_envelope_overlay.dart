import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/canvas_viewport.dart';
import '../../services/history_manager.dart';
import '../brush/brush_tool_state.dart';
import '../session/sheet_photo_hold.dart';
import '../sheet/sheet_image_cache.dart' show SheetImageLookup;
import '../sheet/sheet_reads.dart';
import '../sheet/sheet_ink_layer.dart';
import '../sheet/sheet_ink_strokes.dart';
import '../sheet/sheet_windows.dart';
import 'cut_envelope_ink.dart';

/// The envelope's ink input layer: one brush canvas per MOUNTED box.
///
/// Mounting is gated ([mountedEnvelopeInkWindows]) because the analog form
/// has 86 inking boxes and each window costs a session — and a stroke is
/// kept by the mounted boxes it goes over ([sheetInkRegions]).
/// With the gate the count sits at conte's order of magnitude.
///
/// The gate is applied by the HOST, not here: the ink's screens show what
/// the views of exactly these boxes draw on ([SheetInkScreens]), and one
/// shared list is what keeps the two from ever disagreeing (which would
/// show a stroke on a surface it is not drawn on, or lose it).
class CutEnvelopeInkOverlay extends StatelessWidget {
  const CutEnvelopeInkOverlay({
    super.key,
    required this.controller,
    required this.windows,
    required this.brushToolState,
    required this.historyManager,
    required this.viewport,
    required this.strokeActive,
    required this.strokes,
    required this.anEditMayBegin,
    required this.reads,
    this.imageFor,
    this.imageRepaint,
    this.photoHold,
  });

  final CutEnvelopeInkController controller;

  /// The windows to mount — already gated.
  final List<SheetInkWindow> windows;

  /// Forwarded to [SheetInkLayer.brushToolState] — heard, not handed over.
  final ValueListenable<BrushToolState> brushToolState;
  final HistoryManager historyManager;

  /// The live panel viewport — the same transform the painter applies.
  final CanvasViewport viewport;

  /// Forwarded to [SheetInkLayer.strokeActive].
  final ValueNotifier<bool> strokeActive;

  /// Forwarded to [SheetInkLayer.strokes].
  final SheetInkStrokes strokes;

  /// Forwarded to [SheetInkLayer.anEditMayBegin].
  final bool Function(SheetWindow window)? anEditMayBegin;

  /// Forwarded to [SheetInkLayer.reads].
  final SheetReads? reads;

  /// Forwarded to [SheetInkLayer.imageFor] and [SheetInkLayer.imageRepaint].
  final SheetImageLookup? imageFor;
  final Listenable? imageRepaint;

  /// Forwarded to [SheetInkLayer.photoHold].
  final SheetPhotoHold? photoHold;

  @override
  Widget build(BuildContext context) {
    return SheetInkLayer(
      windows: windows,
      reads: reads,
      keyPrefix: 'envelope',
      viewport: viewport,
      brushToolState: brushToolState,
      strokeActive: strokeActive,
      strokes: strokes,
      history: historyManager.gestures,
      inkChanges: controller,
      anEditMayBegin: anEditMayBegin,
      // ⛔One plane, so the window's plane stays null and this controller
      // never asks. That is the whole shape of the envelope's difference.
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
