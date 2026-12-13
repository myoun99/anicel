import 'widgets/empty_state_text.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/app_frame_grid_settings.dart';
import '../models/app_language.dart';
import '../models/canvas_viewport.dart';
import '../models/canvas_size.dart';
import '../models/cut.dart';
import '../models/inbetween_mark.dart';
import '../models/layer.dart';
import '../models/rows_as_printed.dart';
import '../models/sheet_paper.dart';
import '../models/sheet_sources.dart';
import '../models/timesheet_document.dart';
import 'brush/brush_canvas_panel.dart'
    show BrushCanvasPanel, CanvasTransportBand;
import 'brush/sheet_canvas_panel.dart';
import 'canvas/picture_up_view.dart' show PaperViews;
import 'text/app_strings.dart';
import 'brush/brush_edit_cache_invalidation_sink.dart';
import 'brush/brush_tool_state.dart';
import 'brush/temporary_tool.dart' show ToolHoldMemory;
import 'brush/canvas_book.dart';
import 'brush/canvas_stage.dart' show StandsOnTheStage;
import 'dialogs/dialog_verb.dart';
import 'dialogs/timesheet_format_window.dart';
import 'editor_session_manager.dart';
import 'widgets/app_icon_button.dart';
import 'widgets/tick_layer.dart';
import 'sliced_value_listenable_builder.dart' show SlicedListenable;
import 'timeline/memo_token.dart' show AsPrinted, ByIdentity, ByList;
import 'timesheet/cut_sheet_document.dart';
import 'timesheet/timesheet_document_painter.dart';
import 'effective_device_pixel_ratio.dart';
import 'timesheet/timesheet_ink_controller.dart';
import 'timesheet/timesheet_paper.dart';
import 'sheet/sheet_image_cache.dart' show SheetImageLookup;

/// The Timesheet tab's content: the active cut rendered as a paper
/// timesheet DOCUMENT (not an editing grid) inside the canvas panel shell,
/// so navigation feels exactly like the drawing canvas — wheel zoom,
/// middle-drag/two-finger pan, panbars, Fit. With an [inkController] and
/// [brushToolState] the sheet takes freehand ink memos with the current
/// brush/eraser (S2): ink on the paper, one surface per page (F-252).
class TimesheetTabHost extends StatefulWidget {
  const TimesheetTabHost({
    super.key,
    required this.session,
    this.reading,
    this.viewport,
    this.viewportController,
    this.onViewportChanged,
    this.inkController,
    this.brushToolState,
    this.colorBackground,
    this.toolHold,
    this.brushAllowed = false,
    this.onBrushAllowedChanged,
    this.dataSheet = false,
    this.onDataSheetChanged,
    this.imageFor,
    this.imageRepaint,
  });

  final EditorSessionManager session;

  /// The page the reader is on, the sheets lying one under another
  /// (F-201) — owned above the tab group with the viewport, so a tab
  /// switch doesn't lose the reader's place. The panel keeps it true to the
  /// view ([CanvasBook]); a write to it is a turn — the page turner's ◀ ▶,
  /// and playback crossing into a page. Null keeps one of the host's own.
  final ValueNotifier<int>? reading;

  /// Owned above the tab group so zoom/pan survive tab switches.
  final CanvasViewport? viewport;

  /// The view, OWNED by the caller — forwarded to
  /// [BrushCanvasPanel.viewportController].
  final ValueNotifier<CanvasViewport?>? viewportController;
  final ValueChanged<CanvasViewport>? onViewportChanged;

  /// Sheet ink stores, owned above the tab group so annotations survive
  /// tab switches. Null renders the sheet read-only.
  final TimesheetInkController? inkController;

  /// The editor's current brush/eraser LISTENABLE; required for ink
  /// input. A listenable, not a value (R18 UI-3): the sheet layout never
  /// depends on the tool state, so only the ink overlay subscribes —
  /// tool switches and setting tweaks must not rebuild the whole document.
  final ValueListenable<BrushToolState>? brushToolState;

  /// The colour behind, for the sheet's windows
  /// ([SheetCanvasPanel.colorBackground]).
  final ValueListenable<int>? colorBackground;

  /// Pass-through — see [SheetCanvasPanel.toolHold].
  final ToolHoldMemory? toolHold;

  /// The sheet's brush switch (브러시 허용, owned above the tab group): off
  /// protects the sheet from stray pen marks AND turns taps into
  /// header/memo text editing (the edit layer sits under the ink windows).
  /// Off by default, like every sheet's.
  final bool brushAllowed;
  final ValueChanged<bool>? onBrushAllowedChanged;

  /// DATA-sheet mode (UI-R24 #1): the sheet prints the EXPORT-SOURCE data
  /// (ghost chains verbatim, the labels XDTS/TDTS write) instead of the
  /// notation shorthand — for auditing exactly what the file will carry.
  /// View state, session-only, owned above the tab group like the brush
  /// switch beside it.
  final bool dataSheet;
  final ValueChanged<bool>? onDataSheetChanged;

  /// The pool files the ink's photos are drawn from (I-97), from the decode
  /// cache the conte and the envelope print from — and what says one has
  /// landed.
  final SheetImageLookup? imageFor;
  final Listenable? imageRepaint;

  @override
  State<TimesheetTabHost> createState() => _TimesheetTabHostState();
}

/// What a sheet prints of the session ([_TimesheetTabHostState._printedBy]),
/// each model object by IDENTITY — they are immutable, so a new one is the
/// only way any of them changes — and the rows as it prints them
/// ([AsPrinted]): beside their eyes and the rail's folds and twirls.
typedef _Printed = ({
  AsPrinted<Cut> cut,
  int cutStartFrame,
  ByIdentity<Object> info,
  String projectName,
  AppLanguage notation,
  ByIdentity<Object> instructionSet,
  AsPrinted<List<Layer>> trackSe,
  AsPrinted<Layer> transition,
  ByList<String> linkedCuts,
  int fps,
  InbetweenMark unnamedMark,
});

/// What the sheet's panel shows of its paper ([_TimesheetTabHostState
/// ._shapeOf]): the pages and their size, the scale they are drawn at and
/// the pixels the ink lays on them, the frames a page holds, and the rows
/// it leaves off.
typedef _Shape = ({
  int pages,
  int pageFrameCount,
  Size size,
  Rect paper,
  double paperScale,
  CanvasSize paperPixels,
  int rowsLeftOff,
});

class _TimesheetTabHostState extends State<TimesheetTabHost> {
  /// Commit sink required by the panel API; sheet ink invalidations stay
  /// local (synthetic ink keys never reach the playback caches).
  final BrushEditCacheInvalidationSink _cacheInvalidationSink =
      BrushEditCacheInvalidationSink();

  // Memoized sheet document + layout: building them is the expensive part
  // of this host's rebuild, and most session notifies (fx toggles, waveform
  // loads, selections, committed seeks) change none of their inputs — the
  // model objects are immutable, so identity is the staleness check.
  TimesheetDocument? _document;
  TimesheetDocumentLayout? _layout;
  _Printed? _documentPrinted;
  bool? _documentDataSheet;

  Cut? get _documentCut => _documentPrinted?.cut.value;

  bool get _dataSheet => widget.dataSheet;

  /// What the sheet prints of the session: the cut under the playhead and
  /// everything else its document is made of — null in the GAP state (no
  /// active cut, UI-R9 #3), where the host renders the bare sheet
  /// background instead of a document.
  ///
  /// F-90: the cut it prints is the cut UNDER THE PLAYHEAD — the one being
  /// played or dragged over, which a scrub keeps apart from the cut open for
  /// editing — so a drag over a gap prints that bare background too.
  ///
  /// ONE answer to whether the document is made again ([_resolveLayouts])
  /// and to whether the session's news reaches this host at all
  /// ([_printedNews]): the sheet shows nothing else of the session, so a
  /// notify that leaves this alone has nothing to show.
  static _Printed? _printedBy(EditorSessionManager session) {
    const eye = EyeOnThePage.notPrinted;
    final at = session.cutUnderPlayhead.resolve();
    if (at == null) {
      return null;
    }
    // 🔬The rows are compared as the sheet prints them: a row the same
    // shown or hidden — its columns are the rows on the sheet
    // (`onTimesheet`), its のりしろ the transition row's spans as drawn, not
    // as played — and an eye toggled, keyed on the cut's identity, built
    // its document again and repainted every page (card
    // an-eye-toggle-holds-the-ui-thread, 11-18); and no fold or twirl of
    // the rail's — one made the cut anew without a word to the session, and
    // the next word built the document again (card
    // a-frame-lane-band-lets-its-image-go-on-one-row-pick-and-not-another,
    // 11-20). The conte prints the eye and still hears it
    // (`ConteTabHost.printedBy`).
    return (
      cut: AsPrinted(at.cut, (cut) => cutAsPrinted(cut, eye)),
      cutStartFrame: at.startFrame,
      info: ByIdentity(session.timesheetInfo),
      projectName: session.repository.requireProject().name,
      // What a page writes of itself is in the sheet's language (F-542).
      notation: session.languageSettings.value.notationLanguage,
      instructionSet: ByIdentity(session.camera.cameraInstructionSet),
      // Track-owned SE rows join the memo key: their edits change the track
      // list identity, not the cut's.
      trackSe: AsPrinted(
        session.activeTrack.seLayers,
        (rows) => ByList(rowsAsPrinted(rows, eye)),
      ),
      // Same story for the transition row: track-owned, so an edit there
      // changes the track's identity rather than the cut's. It is keyed as
      // it PRINTS (F-229): an O.L writes the cuts it joins and the word of
      // the sheet's language, so a rename next door or a language switch
      // reprints.
      transition: AsPrinted(
        session.transitions.names.rowNamed(
          session.activeTrack,
          session.activeTrack.transitionLayer,
          olWord: sheetOlWord(session),
        ),
        (row) => rowAsPrinted(row, eye),
      ),
      // The 겸용 cuts' names the header writes (F-558), keyed as they
      // print: 🔬a rename on another track hands the printed cut back as
      // the same object (`mappedOrSame`, 11-08), and the header kept the
      // old name.
      linkedCuts: ByList(
        sheetLinkedCutNames(session.repository.requireProject(), at.cut),
      ),
      fps: session.projectSettings.projectFps,
      // An app preference, not the session's (F-489): a pick reprints.
      unnamedMark: AppFrameGridSettings.settings.value.unnamedMark,
    );
  }

  /// What the panel round the paper is built from — null in the GAP state.
  ///
  /// 🔬A crossing built the whole panel again — its pill, its view, its
  /// tools — round a paper that kept its shape: a scrub over the conte paid
  /// it at every cut it crossed (F-657, test VM 2026-12-11: 94 elements
  /// under the sheet's canvas, 55 of them the paper and what it holds). A
  /// cut that prints on the same shape changes the paper alone, and the
  /// layers that read the document hear it themselves ([_paper]) — the
  /// conte's and the timeline's law: a host hears what it shows.
  static _Shape? _shapeOf(TimesheetDocumentLayout? layout) {
    if (layout == null) {
      return null;
    }
    final document = layout.document;
    return (
      pages: document.pages.length,
      pageFrameCount: document.pageFrameCount,
      size: layout.documentSize,
      paper: layout.paper,
      paperScale: layout.paperScale,
      paperPixels: layout.paperPixelSize,
      rowsLeftOff: document.unprintedCelRows,
    );
  }

  TimesheetDocumentLayout? _resolveLayouts(EditorSessionManager session) {
    final printed = _printedBy(session);
    if (printed == null) {
      return null;
    }
    if (_document == null ||
        _documentPrinted != printed ||
        _documentDataSheet != _dataSheet) {
      _documentPrinted = printed;
      _documentDataSheet = _dataSheet;
      _document = cutSheetDocument(
        session,
        cut: printed.cut.value,
        cutStartFrame: printed.cutStartFrame,
        dataSheet: _dataSheet,
      );
      _layout = null;
    }
    return _layout ??= TimesheetDocumentLayout(document: _document!);
  }

  /// The session's news — and the app's pick of the unnamed mark — as this
  /// sheet hears it: only a change to what it prints ([_printedBy]).
  ///
  /// 🔬Every notify used to rebuild the sheet's shell — 50 elements, the
  /// panel's pill and layers round a document the memo then handed back
  /// unchanged — for a guide picked on the canvas or the onion switched on
  /// (session-news-rebuilds-unsliced, 2026-10-20).
  ///
  /// The cut under the playhead is heard here too — F-90: a crossing, played
  /// or dragged over, turns the sheet over to it, and a scrub tells the
  /// session nothing. ↩️The workspace built this whole host again for it
  /// (F-657: the panel round the paper at every cut a conte scrub crossed).
  late final SlicedListenable<_Printed?> _printedNews = SlicedListenable(
    Listenable.merge([
      widget.session,
      widget.session.cutUnderPlayhead.listenable,
      widget.session.languageSettings,
      AppFrameGridSettings.settings,
    ]),
    () => _printedBy(widget.session),
  );

  /// What the panel round the paper shows of it ([_shapeOf]) — the news
  /// the panel hears; the paper and the playhead row hear [_printedNews]
  /// themselves ([_paper]).
  late final SlicedListenable<_Shape?> _shapeNews = SlicedListenable(
    _printedNews,
    () => _shapeOf(_resolveLayouts(widget.session)),
  );

  late final ValueNotifier<int> _ownReading = ValueNotifier(0);

  /// [TimesheetTabHost.reading], or the host's own.
  ValueNotifier<int> get _reading => widget.reading ?? _ownReading;

  /// The sheet's book (F-201): the sheets one under another and the page
  /// the reader is on.
  CanvasBook _bookOf(TimesheetDocumentLayout layout) =>
      CanvasBook(pages: layout.pageStack, reading: _reading);

  late final SheetStrokeHold _strokeHold = SheetStrokeHold(
    brushInput: (live) => widget.session.setBrushInputActive(live),
  );

  @override
  void dispose() {
    _shapeNews.dispose();
    _printedNews.dispose();
    _strokeHold.dispose();
    _ownReading.dispose();
    super.dispose();
  }

  /// What the ink windows are mounted with — or null while the sheet's
  /// drawing is off. ONE gate for the ink layer and the panel's
  /// [SheetCanvasPanel.drawingOn].
  ({TimesheetInkController controller, ValueListenable<BrushToolState> tool})?
  _inkMount() {
    final controller = widget.inkController;
    final tool = widget.brushToolState;
    if (controller == null || tool == null || !widget.brushAllowed) {
      return null;
    }
    return (controller: controller, tool: tool);
  }

  /// The brush switch both of this sheet's panels carry — the gap panel
  /// too, so the switch keeps its place when a cut is selected.
  ({bool allowed, ValueChanged<bool> onChanged, String keyPrefix})?
  _brushSwitch() {
    final onChanged = widget.onBrushAllowedChanged;
    return onChanged == null
        ? null
        : (
            allowed: widget.brushAllowed,
            onChanged: onChanged,
            keyPrefix: 'timesheet',
          );
  }

  /// The sheet's format, and the paper of the cut it shows — the cut
  /// under the playhead the sheet prints ([_resolveLayouts]).
  Future<void> _editSheetFormat() {
    final session = widget.session;
    final cut = session.cutUnderPlayhead.resolve()?.cut;
    return askThenCommit<TimesheetFormat>(
      context,
      dialog: (_) => TimesheetFormatWindow(
        initialInfo: session.timesheetInfo,
        papers: session.sheetForms,
        fitting: (
          hold: session.projectFile.holdFileBytes,
          notation: session.languageSettings.value.notationLanguage,
        ),
        sheet: cut == null
            ? null
            : (
                kind: cut.metadata.sheetKind,
                celRows: SheetSources.of(cut: cut).celRows,
                fps: session.projectSettings.projectFps,
                words: AppText.strings.conteCameraRoomCurrentCut(cut.name),
                fixedText: cut.metadata.sheetFixedText,
              ),
      ),
      commit: (format) => session.updateTimesheetFormat(
        info: format.info,
        cutId: cut?.id,
        kind: format.kind,
        fixedText: format.cutFixedText,
      ),
    );
  }

  /// The sheet's own commands, at the head of the panel's pill — after the
  /// brush switch, which the sheet shell puts first on every sheet.
  ///
  /// They lived in a status strip across the top of the panel until R2 #13
  /// took the strip (and the frame, and the bottom bar) away. A panel has
  /// one pill now and everything it offers is in it, each on the app's
  /// standard icon button (R26 #42) rather than a hand-rolled InkWell.
  ///
  /// The format's button wears the warning while the cut's paper leaves
  /// [rowsLeftOff] rows off ([TimesheetDocument.unprintedCelRows]) and says
  /// how many under its name — 🗣️I-197-Q8 (유저 2026-12-10): 「서식 버튼이
  /// 빨개지고 툴팁으로」, 「n행이 용지에 안 들어감」 on the button that is
  /// always there, no new place.
  List<Widget> _panelActions(int rowsLeftOff) {
    final strings = AppText.strings;
    return [
      AppIconButton(
        keyValue: 'timesheet-format-button',
        tooltip: rowsLeftOff == 0
            ? strings.sheetFormatTitle
            : '${strings.sheetFormatTitle}\n'
                  '${strings.sheetRowsLeftOff(rowsLeftOff)}',
        icon: const Icon(Icons.edit_note),
        size: AppIconButtonSize.strip,
        danger: rowsLeftOff > 0,
        onPressed: _editSheetFormat,
      ),
    ];
  }

  /// R26 #41 — the sheet's MODE toggle, at the far left of the pill:
  ///
  ///   [notation/data] │ ═══ the view controls ═══
  ///
  /// ↩️[page/continuous] stood beside it until the continuous view was
  /// deleted (F-252-Q1, 2026-10-08).
  ///
  /// ⛔The page cluster used to follow them here. It moved to the panel's
  /// left edge (유저 확정 ⑥ 2026-08-13) because three controls at 44px of
  /// budget each were most of what the pill had to spend, and a rail-width
  /// sheet was shedding the lot — turning pages and reading the page
  /// competing for the same row. It stands under the sheet now
  /// ([_pageTurner], F-383).
  List<Widget> _bottomBarLeading() {
    return [
      // Notation ↔ DATA sheet (UI-R24 #1): data prints the export-source
      // labels (ghost chains verbatim, exactly what XDTS/TDTS write) so
      // the output data can be audited on the sheet itself.
      AppIconButton(
        keyValue: 'timesheet-data-mode-toggle-button',
        tooltip: _dataSheet
            ? AppText.strings.sheetModeNotation
            : AppText.strings.sheetModeData,
        icon: const Icon(Icons.receipt_long_outlined),
        isSelected: _dataSheet,
        onPressed: _toggleDataSheet,
      ),
    ];
  }

  /// Notation ⇄ data — the switch's press, and its key's (I-40).
  void _toggleDataSheet() => widget.onDataSheetChanged?.call(!_dataSheet);

  /// Turning the sheet's pages, in the band under it (F-383) rather than in
  /// the pill.
  CanvasTransportBand? _pageTurner(
    BuildContext context,
    TimesheetDocumentLayout layout,
  ) {
    final book = _bookOf(layout);
    return CanvasTransportBand.ofPages(
      context,
      keyPrefix: 'timesheet',
      page: (
        index: book.page,
        count: layout.document.pages.length,
        // '1/2' — the spelling shared with the printed ページ header (R26 #41).
        spell: layout.pageLabel,
      ),
      onTurnTo: book.turnTo,
    );
  }

  /// The paper the sheet prints, seen through [views], and the playhead's
  /// row over it — built again as what the sheet prints changes, the panel
  /// round them left as it stood while the paper keeps its shape
  /// ([_shapeOf]).
  Widget _paper(BuildContext context, PaperViews views) {
    final session = widget.session;
    final layout = _resolveLayouts(session);
    if (layout == null) {
      // The GAP state's panel takes the place of this one as it builds.
      return const SizedBox.shrink();
    }
    return Stack(
      children: [
        Positioned.fill(
          child: TimesheetPaper(
            session: session,
            layout: layout,
            cutId: _documentCut!.id,
            views: views,
            strokeHold: _strokeHold,
            cacheInvalidationSink: _cacheInvalidationSink,
            inkController: widget.inkController,
            inkTool: _inkMount()?.tool,
            imageFor: widget.imageFor,
            imageRepaint: widget.imageRepaint,
          ),
        ),
        // The playhead row highlight repaints ALONE (R13-2): cursor moves,
        // seeks and playback ticks drive this thin layer through its repaint
        // listenable — the sheet painter above never rebuilds for them.
        //
        // 🚨OVER EVERYTHING, the live ink windows included (board:
        // timesheet-playhead-row-over-ink). It lay over the printed ink and
        // under the live windows, so writing on the playhead's row was tinted
        // with the brush off and not with it on — and the brush switch
        // changes nothing on a sheet (F-215, 유저 2026-09-28: 「on하든off하든
        // 바뀌는게 없어야」). It takes no input, so the pen goes through it.
        //
        // 🚨ON A TICK LAYER, not a bare boundary (card
        // a-playhead-move-lets-the-timesheets-dock-image-go, 11-21). ↩️To a
        // still region ([StillRaster]) a boundary painted again is the region
        // changed: every frame picked drew the sheet's dock live and every
        // rest took its image again — 🔬14 picks, 14 images, none drawn twice
        // (test VM, the engine open); the real app the same (검증 11-21
        // 21:26). A tick is drawn live between what the region holds — the
        // tool cursors' law on this panel (F-428).
        Positioned.fill(
          child: IgnorePointer(
            child: TickLayer.heard(
              child: CustomPaint(
                key: const ValueKey<String>('timesheet-playhead-overlay'),
                painter: TimesheetPlayheadPainter(
                  effectiveRatio: EffectiveDevicePixelRatio.of(context),
                  document: layout.document,
                  layout: layout,
                  viewport: views.shown,
                  resolvePlayheadFrame: () => _resolvePlayheadFrame(session),
                  repaint: Listenable.merge([
                    session.editingFrameCursor,
                    session.frameSeekCommitted,
                    session.editingSession.gapParkingListenable,
                    session.playbackRig.playback.globalFrameIndexListenable,
                  ]),
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    final inkController = widget.inkController;
    final ink = _inkMount();

    // A change to the paper's shape ([_shapeNews]) builds the panel round
    // it again; a change to what the sheet prints on that shape reaches the
    // paper alone ([_paper]), which hands the windows fresh ink session
    // surfaces. The ink — a stroke, an undo, a redo — is not heard here:
    // its windows and its stratum hear it themselves
    // ([SheetInkLayer.inkChanges]). The playhead deliberately does NOT
    // live here (R13-2): cursor moves, committed seeks and playback ticks
    // repaint the thin playhead overlay only — repainting the whole B4
    // sheet per playhead move was the timesheet's share of the frame-flip
    // hitch. Page-granular playhead facts (auto page turn, Fit target,
    // the frame label) rebuild through the token-gated scope below.
    // And the page read, which the panel moves as the view scrolls.
    final listenable = Listenable.merge([_shapeNews, _reading]);

    final sheet = ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final strings = AppStrings.of(
          session.languageSettings.value.programLanguage,
        );
        // What this build shows is the shape the news is held against.
        _shapeNews.reread();
        final layout = _resolveLayouts(session);
        if (layout == null) {
          // The GAP state (UI-R9 #3 + UI-R10 #17): no cut selected, but
          // the PANEL FRAME stays up like the canvas — only the content
          // empties out.
          return SheetCanvasPanel(
            cacheInvalidationSink: _cacheInvalidationSink,
            // The stage a sheet will stand on: its paper, bare.
            sheetSize: SheetPaper.timesheet.extent,
            // The GAP state has no cut, so there is no ink and no tool to
            // run: a press moves the page (F-80), which is what this panel
            // already did.
            drawingOn: false,
            viewport: widget.viewport,
            viewportController: widget.viewportController,
            onViewportChanged: widget.onViewportChanged,
            brushSwitch: _brushSwitch(),
            bottomBarLeading: [..._panelActions(0), ..._bottomBarLeading()],
            bottomBarHostToken: (_dataSheet, 0, 0),
            // No cut, no paper: nothing for the view to stop at.
            viewLimit: null,
            // F-179: the backdrop shows through — no fill of the sheet's own.
            content: (context, _) => SizedBox.expand(
              key: const ValueKey<String>('timesheet-empty-no-cut'),
              child: StandsOnTheStage(
                child: EmptyStateText(
                  strings.noCutSelected,
                  place: EmptyStatePlace.stage,
                ),
              ),
            ),
          );
        }
        final document = _document!;
        inkController?.syncGeometry(layout);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _TimesheetPlayheadScope(
                session: session,
                pageFrameCount: document.pageFrameCount,
                pageCount: document.pages.length,
                builder: (context, playheadFrame, playbackGlobalFrame) {
                  final playheadPage =
                      (playheadFrame ~/ document.pageFrameCount).clamp(
                        0,
                        document.pages.length - 1,
                      );
                  final book = _bookOf(layout);
                  final visiblePage = book.page;
                  // Playback follows the sheet (③): the sheet TURNS TO the
                  // playhead's page — the view moves to it, the sheets
                  // lying one under another (F-201; ↩️R26 #41 swapped the
                  // paper under a view that never moved). Idle keeps the
                  // viewport and the page user-owned.
                  if (playbackGlobalFrame != null &&
                      playheadPage != visiblePage) {
                    // Out of build: the turn writes the page notifier that
                    // this very subtree reads.
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) {
                        book.turnTo(playheadPage);
                      }
                    });
                  }
                  return SheetCanvasPanel(
                    cacheInvalidationSink: _cacheInvalidationSink,
                    sheetSize: layout.documentSize,
                    paperScale: layout.paperScale,
                    viewport: widget.viewport,
                    viewportController: widget.viewportController,
                    onViewportChanged: widget.onViewportChanged,
                    brushSwitch: _brushSwitch(),
                    bottomBarLeading: [
                      ..._panelActions(document.unprintedCelRows),
                      ..._bottomBarLeading(),
                    ],
                    transport: _pageTurner(context, layout),
                    bottomBarHostToken: (
                      _dataSheet,
                      visiblePage,
                      document.pages.length,
                      document.unprintedCelRows,
                    ),
                    viewLimit: layout.paper,
                    book: book,
                    drawingOn: ink != null,
                    brushToolState: widget.brushToolState,
                    colorBackground: widget.colorBackground,
                    toolHold: widget.toolHold,
                    strokeHold: _strokeHold,
                    content: (context, views) => ListenableBuilder(
                      listenable: _printedNews,
                      builder: (context, _) => _paper(context, views),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
    // ↩️A key pressed the format window and the notation ⇄ data switch
    // (I-40) until F-580 took 「패널 안」 off the shortcut list.
    return sheet;
  }
}

/// The current sheet playhead frame: the playing local frame during
/// playback, the editing playhead otherwise — and, since F-90, a live
/// scrub's parked frame inside the cut the sheet prints.
int _resolvePlayheadFrame(EditorSessionManager session) =>
    session.cutUnderPlayhead.localFrame;

/// Token-gated host for the sheet panel's PLAYHEAD-derived fact (R13-2):
/// the auto page turn needs the playhead, but rebuilding the whole panel
/// per cursor move was the timesheet's share of the frame-flip hitch. This
/// scope listens to the playhead signals and rebuilds ONLY when its derived
/// token changes — the playhead's page, and whether playback runs.
class _TimesheetPlayheadScope extends StatefulWidget {
  const _TimesheetPlayheadScope({
    required this.session,
    required this.pageFrameCount,
    required this.pageCount,
    required this.builder,
  });

  final EditorSessionManager session;
  final int pageFrameCount;
  final int pageCount;

  /// Builds the panel subtree; [playbackGlobalFrame] is null while not
  /// playing (the auto-frame gate).
  final Widget Function(
    BuildContext context,
    int playheadFrame,
    int? playbackGlobalFrame,
  )
  builder;

  @override
  State<_TimesheetPlayheadScope> createState() =>
      _TimesheetPlayheadScopeState();
}

class _TimesheetPlayheadScopeState extends State<_TimesheetPlayheadScope> {
  /// 🚨Taken at MOUNT ([initState]). It was a lazy `late` initializer, so
  /// the first signal derived the token it was compared against from the
  /// state that signal brought — equal by construction, and swallowed:
  /// playback started on another sheet turned nothing until the playhead
  /// crossed a page.
  late Object _token;

  Object _deriveToken() {
    final session = widget.session;
    final playbackGlobalFrame =
        session.playbackRig.playback.globalFrameIndexListenable.value;
    final playheadFrame = _resolvePlayheadFrame(session);
    final page = widget.pageFrameCount <= 0
        ? 0
        : (playheadFrame ~/ widget.pageFrameCount).clamp(
            0,
            widget.pageCount - 1,
          );
    return (page, playbackGlobalFrame != null);
  }

  void _handlePlayheadSignal() {
    final next = _deriveToken();
    if (next == _token) {
      return;
    }
    setState(() => _token = next);
  }

  @override
  void initState() {
    super.initState();
    _token = _deriveToken();
    final session = widget.session;
    session.editingFrameCursor.addListener(_handlePlayheadSignal);
    session.frameSeekCommitted.addListener(_handlePlayheadSignal);
    session.playbackRig.playback.globalFrameIndexListenable.addListener(
      _handlePlayheadSignal,
    );
  }

  @override
  void dispose() {
    final session = widget.session;
    session.editingFrameCursor.removeListener(_handlePlayheadSignal);
    session.frameSeekCommitted.removeListener(_handlePlayheadSignal);
    session.playbackRig.playback.globalFrameIndexListenable.removeListener(
      _handlePlayheadSignal,
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = widget.session;
    return widget.builder(
      context,
      _resolvePlayheadFrame(session),
      session.playbackRig.playback.globalFrameIndexListenable.value,
    );
  }
}
