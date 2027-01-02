import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../models/brush_frame_key.dart';
import '../../models/canvas_viewport.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/envelope/cut_envelope_layout.dart';
import '../../models/envelope/cut_envelope_presets.dart';
import '../../models/envelope/cut_envelope_source.dart';
import '../../models/pasteboard_bounds.dart';
import '../../models/sheet_paper.dart';
import '../../services/cut_piece_slot.dart';
import '../brush/brush_canvas_panel.dart' show BrushCanvasPanel;
import '../brush/sheet_canvas_panel.dart';
import '../canvas/picture_up_view.dart' show PaperViews;
import '../brush/brush_edit_cache_invalidation_sink.dart';
import '../brush/brush_tool_state.dart';
import '../../services/last_stroke_slot.dart';
import '../brush/temporary_tool.dart' show ToolHoldMemory;
import '../dialogs/dialog_verb.dart';
import '../dialogs/envelope_format_window.dart';
import '../editor_session_manager.dart';
import '../sliced_value_listenable_builder.dart' show SlicedListenable;
import '../text/app_strings.dart';
import '../widgets/app_icon_button.dart';
import '../sheet/sheet_image_cache.dart' show SheetImageLookup;
import 'cut_envelope_builder.dart';
import 'cut_envelope_ink.dart';
import 'cut_envelope_paper.dart';

/// The cut-envelope PANEL: the 봉투 as paper inside the canvas panel shell
/// — the timesheet's and conte's architecture with envelope content.
///
/// It draws the very painter the export does, so what is on screen is the
/// sheet. Navigation is the drawing canvas's: wheel zoom, middle-drag pan,
/// panbars, Fit. With an [inkController] and [brushToolState] the sheet
/// takes freehand ink in whichever boxes a stroke goes over.
class CutEnvelopeTabHost extends StatefulWidget {
  const CutEnvelopeTabHost({
    super.key,
    required this.session,
    this.formId = CutEnvelopePresets.analogId,
    this.onFormIdChanged,
    this.viewport,
    this.viewportController,
    this.onViewportChanged,
    this.inkController,
    this.brushToolState,
    this.colorBackground,
    this.toolHold,
    this.lastStroke,
    this.eyedropper,
    this.cutPieceSlot,
    this.hands,
    this.brushAllowed = false,
    this.onBrushAllowedChanged,
    this.imageFor,
    this.imageRepaint,
  });

  final EditorSessionManager session;

  /// Which bundled form to print — the work's choice
  /// (`TimesheetInfo.envelopeFormId`), chosen here and kept with the work.
  final String formId;
  final ValueChanged<String>? onFormIdChanged;

  /// Owned above the tab group so zoom/pan survive tab switches.
  final CanvasViewport? viewport;

  /// The view, OWNED by the caller — forwarded to
  /// [BrushCanvasPanel.viewportController].
  final ValueNotifier<CanvasViewport?>? viewportController;
  final ValueChanged<CanvasViewport>? onViewportChanged;

  /// Envelope ink store, owned above the tab group so annotations survive
  /// tab switches. Null renders the sheet read-only.
  final CutEnvelopeInkController? inkController;

  /// The editor's current brush/eraser: only the ink overlay subscribes,
  /// so tool switches never rebuild the sheet.
  final ValueListenable<BrushToolState>? brushToolState;

  /// The colour behind, for the sheet's windows
  /// ([SheetCanvasPanel.colorBackground]).
  final ValueListenable<int>? colorBackground;

  /// Pass-through — see [SheetCanvasPanel.toolHold].
  final ToolHoldMemory? toolHold;

  /// Pass-through — see [SheetCanvasPanel.lastStroke].
  final LastStrokeSlot? lastStroke;

  /// Pass-through — see [SheetCanvasPanel.eyedropper].
  final SheetEyedropper? eyedropper;

  /// Pass-through — see [SheetCanvasPanel.cutPieceSlot].
  final CutPieceSlot? cutPieceSlot;

  /// Pass-through — see [SheetCanvasPanel.hands].
  final SheetHands? hands;

  /// The sheet's brush switch (브러시 허용). Off by default — an envelope is
  /// read before it is written on, and the brush off protects it from stray
  /// pen marks.
  final bool brushAllowed;
  final ValueChanged<bool>? onBrushAllowedChanged;

  /// Resolves a media asset path (the logo) to a decoded image.
  final SheetImageLookup? imageFor;

  /// Notifies when an image [imageFor] answered null for has landed — the
  /// page's inputs do not change for it, so this is what repaints it.
  final Listenable? imageRepaint;

  // No shrink floor of its own: the envelope is a PAGE that scales into
  // whatever it is given and mounts no chrome row under the shell — the
  // conte's case too — so the panel's own floor is the whole story. Stating
  // a larger number here would only raise the bottom dock's minimum for
  // every tab beside it.

  /// What the panel round the envelope shows of [session], to the panel
  /// host that hears the session through it: the work's form it is printed
  /// on. What the paper reads of the cut under the playhead (F-90) the
  /// paper hears itself ([printedBy]).
  ///
  /// 🔬↩️It was the envelope itself as well, and the cut under the playhead
  /// turned the whole host over: a scrub over the conte built the panel —
  /// its pill, its view, its tools — again at every cut it crossed, round a
  /// paper that kept its form (F-657, the timesheet's case beside it).
  static Object shownBy(EditorSessionManager session) =>
      session.timesheetInfo.envelopeFormId;

  /// What the envelope's paper prints of [session] — what it reads of the
  /// cut under the playhead (F-90) and whose ink it is — the news the paper
  /// hears ([_CutEnvelopeTabHostState._paper]).
  ///
  /// 🔬↩️It was the PROJECT, by identity: every edit anywhere in the work
  /// — an eye toggled, a stroke on another cut — built the envelope again
  /// for nothing it prints (card an-eye-toggle-holds-the-ui-thread, 11-18;
  /// the sheets' law, session-news-rebuilds-unsliced 10-20).
  static Object printedBy(EditorSessionManager session) {
    final cut = session.cutUnderPlayhead.resolve()?.cut;
    return (
      source: _sourceOf(session, cut),
      owner: _ownerOf(session, cut),
    );
  }

  /// Whose ink the envelope of [cut] shows — none with no cut there.
  static CutId? _ownerOf(EditorSessionManager session, Cut? cut) =>
      cut == null
      ? null
      : cutEnvelopeInkOwner(session.repository.requireProject(), cut.id);

  /// What the envelope of [cut] reads — none with no cut there.
  static CutEnvelopeSource _sourceOf(EditorSessionManager session, Cut? cut) =>
      cut == null
      ? const CutEnvelopeSource()
      : buildCutEnvelopeSource(
          project: session.repository.requireProject(),
          cut: cut,
        );

  @override
  State<CutEnvelopeTabHost> createState() => _CutEnvelopeTabHostState();
}

class _CutEnvelopeTabHostState extends State<CutEnvelopeTabHost> {
  late final SheetStrokeHold _strokeHold = SheetStrokeHold(
    brushInput: (live) => widget.session.setBrushInputActive(live),
  );

  /// Commit sink required by the panel API; envelope ink invalidations stay
  /// local (its synthetic keys never reach the playback caches).
  final BrushEditCacheInvalidationSink _cacheInvalidationSink =
      BrushEditCacheInvalidationSink();

  /// What the paper prints changing ([CutEnvelopeTabHost.printedBy]) — the
  /// work's news, and the cut under the playhead, which a scrub tells the
  /// session nothing of (F-90).
  late final SlicedListenable<Object> _printedNews = SlicedListenable(
    Listenable.merge([
      widget.session,
      widget.session.cutUnderPlayhead.listenable,
    ]),
    () => CutEnvelopeTabHost.printedBy(widget.session),
  );

  @override
  void dispose() {
    _printedNews.dispose();
    _strokeHold.dispose();
    super.dispose();
  }

  // ↩️A key pressed the format window (I-40) until F-580 took 「패널 안」 off
  // the shortcut list.
  @override
  Widget build(BuildContext context) => _sheet();

  /// Whose envelope it is now.
  CutId? _ownerShown() => CutEnvelopeTabHost._ownerOf(
    widget.session,
    widget.session.cutUnderPlayhead.resolve()?.cut,
  );

  /// The ink of the envelope of the cut under the playhead, laid by
  /// [layout].
  Iterable<BrushFrameKey> _inkShownOn(CutEnvelopeLayout layout) {
    final owner = _ownerShown();
    return [
      if (owner != null)
        for (final window in envelopeInkWindows(layout, owner)) window.key,
    ];
  }

  /// The envelope of the cut under the playhead (F-90), like the sheet
  /// beside it, laid out by [layout] and seen through [views] — built again
  /// as what it prints changes, the panel round it left as it stood.
  Widget _paper(CutEnvelopeLayout layout, PaperViews views) {
    final session = widget.session;
    final cut = session.cutUnderPlayhead.resolve()?.cut;
    final inkController = widget.inkController;
    final brushToolState = widget.brushToolState;
    final inking =
        inkController != null && brushToolState != null && widget.brushAllowed;
    return CutEnvelopePaper(
      session: session,
      layout: layout,
      source: CutEnvelopeTabHost._sourceOf(session, cut),
      owner: CutEnvelopeTabHost._ownerOf(session, cut),
      views: views,
      strokeHold: _strokeHold,
      inkController: inkController,
      inkTool: inking ? brushToolState : null,
      imageFor: widget.imageFor,
      imageRepaint: widget.imageRepaint,
    );
  }

  Widget _sheet() {
    final form = CutEnvelopePresets.byId(widget.formId);

    // The panel shows the envelope's OWN paper — A4 on its side at 300dpi
    // (F-294, 유저 2026-10-05: 「콘티패널이랑 컷봉투패널의 용지는 300dpi」 ·
    // 「컷봉투 가로a4 수용할게」), whatever cut it is the envelope of. Ink is
    // measured against the FORM, not this, so a paper of another size —
    // an export's — never moves what is already written.
    //
    // ↩️It showed the CUT-fitted paper, the size the export drops into a
    // working file at (「what is on screen is what ships」): a paper that
    // changed with the cut under the playhead, and 1920 across with none.
    // The export still chooses its own paper (`CutEnvelopePaperMode`).
    final paper = SheetPaper.envelope.pixelSize;
    final layout = CutEnvelopeLayout.fit(
      form: form,
      paperWidth: paper.width.toDouble(),
      paperHeight: paper.height.toDouble(),
    );
    final inkController = widget.inkController;
    inkController?.syncGeometry(aspectRatio: form.aspectRatio);
    final brushToolState = widget.brushToolState;
    final inking =
        inkController != null && brushToolState != null && widget.brushAllowed;
    final onBrushAllowedChanged = widget.onBrushAllowedChanged;

    return SheetCanvasPanel(
      cacheInvalidationSink: _cacheInvalidationSink,
      // The form is ruled straight onto the paper's pixels (its layout
      // scales with the paper it is given), so a unit here IS a pixel.
      sheetSize: SheetPaper.envelope.extent,
      viewport: widget.viewport,
      viewportController: widget.viewportController,
      onViewportChanged: widget.onViewportChanged,
      brushSwitch: onBrushAllowedChanged == null
          ? null
          : (
              allowed: widget.brushAllowed,
              onChanged: onBrushAllowedChanged,
              keyPrefix: 'envelope',
            ),
      bottomBarLeading: _panelActions(),
      fitFocusRect: paper.canvasRect,
      viewLimit: paper.canvasRect,
      drawingOn: inking,
      unreadInk: inkController == null
          ? null
          : (
              session: widget.session,
              ink: inkController,
              shows: () => _inkShownOn(layout),
              of: _ownerShown,
              turned: _printedNews,
            ),
      brushToolState: brushToolState,
      colorBackground: widget.colorBackground,
      toolHold: widget.toolHold,
      lastStroke: widget.lastStroke,
      eyedropper: widget.eyedropper,
      cutPieceSlot: widget.cutPieceSlot,
      hands: widget.hands,
      historyManager: widget.session.historyManager,
      strokeHold: _strokeHold,
      content: (context, views) => ListenableBuilder(
        listenable: _printedNews,
        builder: (context, _) => _paper(layout, views),
      ),
    );
  }

  /// The envelope's own command, at the head of the panel's pill (R2 #13
  /// — the status strip it lived in is gone with the rest of the frame), as
  /// the timesheet's format button stands. Off with nothing to write the
  /// form back to.
  List<Widget> _panelActions() => [
    AppIconButton(
      keyValue: 'envelope-format-button',
      tooltip: AppText.strings.envelopeFormatTitle,
      icon: const Icon(Icons.edit_note),
      size: AppIconButtonSize.strip,
      onPressed: _formatEditor,
    ),
  ];

  /// The envelope's format window — which form it is printed on, the work's
  /// choice (`TimesheetInfo.envelopeFormId`) — or null where there is
  /// nowhere to write it back.
  VoidCallback? get _formatEditor {
    final onFormChanged = widget.onFormIdChanged;
    if (onFormChanged == null) {
      return null;
    }
    return () => askThenCommit<String>(
      context,
      dialog: (_) => EnvelopeFormatWindow(initialFormId: widget.formId),
      commit: onFormChanged,
    );
  }
}
