import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/cut_id.dart';
import '../../models/envelope/cut_envelope_layout.dart';
import '../../models/envelope/cut_envelope_source.dart';
import '../brush/brush_tool_state.dart';
import '../brush/sheet_canvas_panel.dart' show SheetStrokeHold;
import '../canvas/picture_up_view.dart' show PaperViews;
import '../editor_session_manager.dart';
import '../effective_device_pixel_ratio.dart';
import '../sheet/paper_writes.dart';
import '../sheet/sheet_reads.dart';
import '../sheet/sheet_image_cache.dart' show SheetImageLookup;
import '../sheet/sheet_ink_layer.dart';
import '../sheet/sheet_ink_strokes.dart';
import '../sheet/sheet_photo_drop.dart';
import '../sheet/unread_sheet_ink.dart';
import '../sheet/sheet_strata.dart';
import '../sheet/sheet_windows.dart';
import '../text/app_face.dart';
import 'cut_envelope_edit_layer.dart';
import 'cut_envelope_ink.dart';
import 'cut_envelope_overlay.dart';
import 'cut_envelope_painter.dart';

/// A CUT'S ENVELOPE AS IT IS EDITED, over a snapped view: the strata, the
/// ink windows of the boxes on screen while the sheet draws, and the photo
/// drop — on whatever paper [layout] rules the form onto.
///
/// 🗣️ONE stack for the envelope panel and the cel export's envelope
/// (I-127, 유저 2026-10-25: 「셀 출력의 타임시트나 컷봉투에도 … 동등하게
/// 가능하도록. 법 통일하면서」). Ink is measured against the FORM, so the
/// export's paper — another size than the panel's — writes where the
/// panel does. ↩️The panel's host wrote it inline, and the export showed
/// the envelope as a picture.
class CutEnvelopePaper extends StatelessWidget {
  const CutEnvelopePaper({
    super.key,
    required this.session,
    required this.layout,
    required this.source,
    required this.owner,
    required this.views,
    required this.strokeHold,
    this.inkController,
    this.inkTool,
    this.imageFor,
    this.imageRepaint,
  });

  final EditorSessionManager session;

  /// The form ruled onto the paper shown.
  final CutEnvelopeLayout layout;

  /// What the envelope prints of its cut.
  final CutEnvelopeSource source;

  /// The cut whose envelope's ink this is (`cutEnvelopeInkOwner`), or null
  /// with no cut — a bare form, which takes no ink.
  final CutId? owner;

  /// The views as the sheet's units read them ([SheetCanvasPanel.content]):
  /// the pen goes by the one as it is, and what is drawn on the paper by the
  /// one its ink stands at.
  final PaperViews views;

  /// The sheet's live-stroke hold ([SheetCanvasPanel.strokeHold]).
  final SheetStrokeHold strokeHold;

  /// The envelope's ink; null prints none and takes none.
  final CutEnvelopeInkController? inkController;

  /// The tool in hand while the sheet DRAWS ([SheetCanvasPanel.drawingOn]);
  /// null while it does not.
  final ValueListenable<BrushToolState>? inkTool;

  /// Resolves a media asset path (the logo) to a decoded image, and says
  /// when one it answered null for has landed.
  final SheetImageLookup? imageFor;
  final Listenable? imageRepaint;

  @override
  Widget build(BuildContext context) {
    final inkController = this.inkController;
    final inkTool = this.inkTool;
    final owner = this.owner;
    final windows = owner == null || inkController == null
        ? const <SheetInkWindow>[]
        : envelopeInkWindows(layout, owner);
    final inking = inkController != null && inkTool != null;
    return SheetInkStrokesHold(
      builder: (context, strokes) => LayoutBuilder(
        builder: (context, constraints) {
          // ONE gate: the boxes whose windows take strokes now.
          final mounted = inking
              ? mountedEnvelopeInkWindows(
                  windows,
                  views.live,
                  constraints.biggest,
                )
              : const <SheetInkWindow>[];
          final drawn = {for (final window in mounted) window.key};
          final face = appFaceOf(DefaultTextStyle.of(context).style);
          CutEnvelopePainter painterOf(
            SheetStratum stratum, {
            Listenable? repaint,
          }) => CutEnvelopePainter(
            layout: layout,
            source: source,
            face: face,
            viewport: views.shown,
            effectiveRatio: EffectiveDevicePixelRatio.of(context),
            layers: stratum.layers,
            imageFor: imageFor,
            repaint: repaint,
          );
          // Baked, not merely isolated — see the note on the conte
          // page.
          final printed = SheetStrata(
            sheet: 'envelope',
            painters: {
              SheetStratum.form: painterOf(SheetStratum.form),
              // A landed logo — nothing the painter compares changes
              // for it.
              SheetStratum.content: painterOf(
                SheetStratum.content,
                repaint: imageRepaint,
              ),
            },
          );
          return Stack(
            children: [
              // Its ink over them, the brush on or off (F-215): a box whose
              // window takes strokes shows what its view draws on.
              if (inkController != null && owner != null)
                Positioned.fill(
                  child: SheetInkScreens(
                    key: const ValueKey<String>('cut-envelope-ink-screens'),
                    windows: windows,
                    keyPrefix: 'envelope',
                    views: views,
                    surfaceOf: (window) => inkController.shownSurfaceFor(
                      null,
                      window.key,
                      drawing: drawn.contains(window.key),
                    ),
                    strokes: strokes,
                    inkChanges: inkController,
                    imageFor: imageFor,
                    imageRepaint: imageRepaint,
                    photoHold: session.sheetPhotoHold,
                    paper: printed,
                    drawnOn: drawn.isNotEmpty,
                  ),
                )
              else
                Positioned.fill(child: printed),
              // Under the ink windows: reachable exactly when the brush is
              // off (the switch doubles as the edit-mode switch), as on the
              // timesheet. A bare form prints nothing of a cut's to type
              // into.
              if (owner != null)
                Positioned.fill(
                  child: CutEnvelopeEditLayer(
                    key: const ValueKey<String>('cut-envelope-edit-layer'),
                    layout: layout,
                    source: source,
                    viewport: views.shown,
                    commitOf: (value) => _commitOf(value, owner),
                  ),
                ),
              if (inking)
                Positioned.fill(
                  // The tool-state boundary: the brush reaches only this
                  // overlay, so a tool switch never reprints the sheet —
                  // and since H40 ② (2026-09-24) not even the overlay
                  // rebuilds for it: its windows read the brush when a
                  // stroke starts.
                  child: CutEnvelopeInkOverlay(
                    key: const ValueKey<String>('cut-envelope-ink-layer'),
                    controller: inkController,
                    windows: mounted,
                    brushToolState: inkTool,
                    historyManager: session.historyManager,
                    viewport: views.live,
                    strokeActive: strokeHold,
                    strokes: strokes,
                    reads: _reads(windows, face),
                    anEditMayBegin: (window) => aSheetEditMayBegin(
                      context,
                      session: session,
                      ink: inkController,
                      window: window,
                    ),
                    imageFor: imageFor,
                    imageRepaint: imageRepaint,
                    photoHold: session.sheetPhotoHold,
                  ),
                ),
              // A pool picture dropped on a box is its photo (I-97).
              if (inkController != null && owner != null)
                Positioned.fill(
                  child: SheetPhotoDrop(
                    session: session,
                    ink: inkController,
                    windows: () => windows,
                    viewport: views.live,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Size get _paperSize => Size(layout.paperWidth, layout.paperHeight);

  /// What the tools that read the envelope read of it: every box, one too far
  /// off to be drawn through among them, on its one paper.
  SheetReads _reads(List<SheetInkWindow> windows, TextStyle face) => (
    windows: () => windows,
    windowsMeeting: (_) => windows,
    papers: () => [
      (
        paper: Offset.zero & _paperSize,
        of: (layout, source, face),
        prints: (canvas, scale) => CutEnvelopePainter(
          layout: layout,
          source: source,
          face: face,
          imageFor: imageFor,
        ).paint(canvas, _paperSize * scale),
      ),
    ],
    // The envelope prints no picture to press on.
    fillOnPicture: (_, _, _) async => null,
    colourOnPicture: (_, _, _) => null,
    cutOnPicture: (_, _, {required takeWhatItCuts}) => null,
  );

  /// Where the words typed into a box printing [value] land — by the roads
  /// the timesheet's header writes by ([PaperWrites]): a worker on the
  /// envelope's cut ([owner]), a CUT line's name on that line's own cut.
  ValueChanged<String> _commitOf(EnvelopeTypedValue value, CutId owner) {
    final writes = PaperWrites(session);
    return switch (value) {
      EnvelopeTypedEpisode() => writes.episode,
      EnvelopeTypedTitle() => writes.title,
      EnvelopeTypedCutName(:final cut) => (name) => writes.cutName(cut, name),
      EnvelopeTypedStaffName(:final stage) => (name) =>
          writes.staffName(owner, stage, name),
    };
  }
}
