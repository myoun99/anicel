import 'dart:async' show unawaited;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/identity_memo.dart';
import '../../core/page_stack.dart';
import '../../models/app_input_settings.dart';
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../models/conte/conte_ink_keys.dart' show conteInkRowIdOf;
import '../../models/conte/conte_carry.dart' show conteCellsBefore;
import '../../models/conte/conte_page_adds.dart';
import '../../models/conte/conte_page_tabs.dart';
import '../../models/conte/conte_playhead_cell.dart';
import '../../models/conte/conte_sheet_layout.dart';
import '../../models/conte/conte_sheet_source.dart';
import '../../models/cut.dart';
import '../../models/cut_id.dart';
import '../../models/cut_position.dart';
import '../../models/frame.dart';
import '../../models/layer.dart';
import '../../models/layer_folder.dart';
import '../../models/project.dart';
import '../../models/rows_as_printed.dart';
import '../../models/sheet_marks.dart' show SheetPicture;
import '../../models/timeline_row_address.dart';
import '../../models/track_id.dart';
import '../../models/viewport_point.dart';
import '../../services/command.dart' show Command;
import '../../services/cut_piece_slot.dart';
import '../../services/last_stroke_slot.dart';
import '../../services/project_lookup.dart' show brushFrameKeyIn;
import '../brush/brush_canvas_panel.dart'
    show BrushCanvasPanel, CanvasTransportBand;
import '../brush/sheet_canvas_panel.dart';
import '../effective_device_pixel_ratio.dart';
import '../playback/frame_picture_view.dart' show LiveCelScreen;
import '../sheet/sheet_image_cache.dart' show SheetImageLookup;
import '../sheet/sheet_ink_strokes.dart';
import '../sheet/sheet_photo_drop.dart';
import '../sheet/unread_sheet_ink.dart';
import '../sheet/sheet_playhead.dart' show SheetPlayheadFollow;
import '../sheet/sheet_windows.dart'
    show SheetInkWindow, SheetPictureWindow, SheetWindow, sheetUnitsView;
import '../brush/brush_edit_cache_invalidation_sink.dart';
import '../brush/brush_tool_state.dart';
import '../brush/temporary_tool.dart' show ToolHoldMemory;
import '../brush/canvas_book.dart';
import '../canvas/active_stroke_overlay.dart';
import '../canvas/picture_up_view.dart' show PaperViews;
import '../canvas/viewport_canvas_transform.dart'
    show canvasRectShown, rectOnScreen;
import '../layout/device_grid.dart';
import '../editor_session_manager.dart';
import '../storyboard_cut_thumbnail_store.dart' show StoryboardThumbnails;
import '../storyboard_layer_policy.dart'
    show conteOwnFrameAt, storyboardLayerForCut;
import '../timeline/instance_editor_commands.dart'
    show createSeLineWithDialog, editSeEntryInstance;
import '../timeline/layer_name_commands.dart' show renameCutWithDialog;
import '../timeline/length_windows.dart';
import '../timeline/memo_token.dart' show AsPrinted;
import '../timeline/timeline_edge_auto_pan.dart' show edgeAutoPanReach;
import '../dialogs/conte_format_window.dart';
import '../dialogs/dialog_verb.dart';
import '../text/app_strings.dart';
import '../text/imported_fonts.dart' show ImportedFonts;
import '../timesheet/cut_sheet_document.dart' show paperWords;
import '../widgets/app_icon_button.dart';
import '../widgets/cursor_notice.dart' show cursorNotices;
import '../widgets/page_turn_bar.dart' show viewerPage;
import '../widgets/paints_within.dart';
import 'conte_book_page.dart';
import 'conte_sheet_reads.dart';
import 'conte_ink.dart';
import 'conte_page_painter.dart';
import 'conte_paper_adds.dart';
import 'conte_paper_carry.dart';
import 'conte_paper_tabs.dart';
import 'conte_picture_ink.dart';
import 'conte_sheet_builder.dart';

/// The conte PANEL: the sheet as paper inside the canvas panel shell —
/// the timesheet's architecture with conte content (#16, "콘티 패널 =
/// 타임시트 패널과 통일 — 캔버스 베이스, 그리기 가능").
///
/// It draws the very renderer the export does ([ContePagePainter]), so
/// what is on screen is the page. Navigation is the drawing canvas's:
/// wheel zoom, middle-drag/two-finger pan, panbars, Fit. With an
/// [inkController] and [brushToolState] the sheet takes freehand ink with
/// the current brush/eraser; brush off, clicking a cell selects that
/// cut, its storyboard row and the cell's frame, which is how the other
/// panels follow along.
class ConteTabHost extends StatefulWidget {
  const ConteTabHost({
    super.key,
    required this.session,
    required this.thumbnails,
    this.viewport,
    this.viewportController,
    this.onViewportChanged,
    this.inkController,
    this.pictures,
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
    this.fonts,
  });

  final EditorSessionManager session;

  /// The faces brought and carried, which the format window's font row
  /// lists (I-215).
  final ImportedFonts? fonts;

  /// A media image by its asset path — the company logo each body page
  /// prints top-right, the cover's picture. The workspace's decode cache,
  /// the one the envelope prints its logo from.
  final SheetImageLookup? imageFor;

  /// Notifies when an image [imageFor] answered null for has landed — the
  /// page's inputs do not change for it, so this is what repaints it.
  final Listenable? imageRepaint;

  /// The panels' pictures — the SAME store the storyboard strip draws
  /// from, so a cell and its strip panel are one render. A landed one must
  /// REPAINT the page (the painter's compared fields don't change when an
  /// async picture arrives), which is what its `landed` is for.
  final StoryboardThumbnails? thumbnails;

  /// Owned above the tab group so zoom/pan survive tab switches.
  final CanvasViewport? viewport;

  /// The view, OWNED by the caller — forwarded to
  /// [BrushCanvasPanel.viewportController].
  final ValueNotifier<CanvasViewport?>? viewportController;
  final ValueChanged<CanvasViewport>? onViewportChanged;

  /// Conte ink store, owned above the tab group so annotations survive
  /// tab switches. Null renders the sheet read-only.
  final ConteInkController? inkController;

  /// The cels the cells' pictures draw into — the canvas's own. Null
  /// leaves the pictures read-only while the sheet takes ink.
  final ContePictureInkController? pictures;

  /// The editor's current brush/eraser LISTENABLE (R18 UI-3): only the
  /// ink overlay subscribes — tool switches never rebuild the document.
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

  /// The sheet's brush switch (브러시 허용): off protects the page from
  /// stray pen marks AND turns taps back into cell selection (the tap layer
  /// sits under the ink window). Off by default — the conte's first verb
  /// is reading and selecting, not annotating.
  final bool brushAllowed;
  final ValueChanged<bool>? onBrushAllowedChanged;

  // No shrink floor of its own: the conte is a PAGE that scales into
  // whatever it is given. ↩️It had one — the ACTION field that mounted
  // under the page when a cell was selected, a row that did not flex. The
  // ACTION is edited on the page now, and the panel mounts nothing under
  // the shell (the envelope's case).

  /// What the conte prints of [session], to the panel host that hears the
  /// session through it: the project — its cuts, their cels and the camera
  /// they are shot through — and the active cut's canvas, which the next
  /// cut a stroke makes is planned from ([_ConteTabHostState._brushPageOf]).
  /// The models are immutable, so a new one is the only way either moves.
  ///
  /// The project is compared as printed (`projectAsPrinted`): the rail's
  /// folds and twirls at rest, which no page prints — card
  /// a-twirl-rebuilds-the-open-conte-on-the-next-notice (11-20; a twirl
  /// rebuilt the whole conte at the next word, 171 elements in the test VM,
  /// as much as an eye).
  ///
  /// ⛔THE EYE IS PRINTED HERE, so it is kept, not left out as the
  /// timesheet leaves it: a cell's picture is the cut as it shows, and the
  /// page asks the picture store for it again as it prints — the store keys
  /// a picture by its rows' eyes (`StoryboardCutThumbnailStore`), card
  /// an-eye-toggle-holds-the-ui-thread (11-18). The eyes from before the
  /// solo — the file's (`VisibilitySolo.projectAsSavedWithoutSolo`) — as
  /// the store reads them (a-solo-redraws-the-conte-panel-pictures-Q1): a
  /// solo engaged or left prints nothing anew.
  static Object printedBy(EditorSessionManager session) => (
    project: AsPrinted(
      session.repository.requireProject(),
      (project) => projectAsPrinted(
        session.visibilitySolo.projectAsSavedWithoutSolo(project),
        EyeOnThePage.printed,
      ),
    ),
    activeCanvas: session.activeCutOrNull?.canvasSize,
  );

  @override
  State<ConteTabHost> createState() => _ConteTabHostState();
}

/// What the ink windows are mounted with: the sheet's ink, the brush in
/// hand, the pages on screen as the brush draws on them — each where it
/// lies in the stack — and the project those pages are laid from
/// (`_brushPageOf`).
typedef _InkMount = ({
  ConteInkController controller,
  ValueListenable<BrushToolState> tool,
  List<ConteShownPage> pages,
  Project project,
});

class _ConteTabHostState extends State<ConteTabHost> {
  EditorSessionManager get _session => widget.session;

  /// Commit sink required by the panel API; conte ink invalidations stay
  /// local (synthetic ink keys never reach the playback caches).
  final BrushEditCacheInvalidationSink _cacheInvalidationSink =
      BrushEditCacheInvalidationSink();

  /// The page the reader is on (F-201) — a write is a turn, and the panel
  /// keeps it true to the view ([CanvasBook]). A view nobody has moved yet
  /// is fitted to it.
  late final ValueNotifier<int> _reading = ValueNotifier(_openingPage());

  /// Where the reader opens: on the body's first page — the cover and its
  /// blank back lie above it (the conte is worked on in its body; the
  /// book's order is kept for turning and printing) — or, when the view
  /// was left somewhere, on the page it was left at, as [pageReadAt]
  /// reads it from the stored view alone. The panel reads it again once
  /// it has laid out the window.
  int _openingPage() {
    final pages = _resolveSheet().$2;
    final firstBody = math.max(
      0,
      pages.indexWhere((page) => page.kind == ContePageKind.body),
    );
    final kept = _view.value;
    if (kept == null) {
      return firstBody;
    }
    // The view is kept in the paper's pixels; the book is laid in points.
    final view = sheetUnitsView(kept, _metricsOf(pages).paperScale);
    final top = -view.panY / view.zoom;
    return pageReadAt(
      _stackOf(pages),
      current: firstBody,
      top: top,
      bottom: top,
    );
  }

  /// The measurements [pages] are laid by — every page shares one, and a
  /// book has a page to say them: a film with no cut lays one, empty
  /// ([layoutConteSheet]).
  static ConteSheetMetrics _metricsOf(List<ContePageLayout> pages) =>
      pages.first.metrics;

  // The book one page under another (F-201), memoized with the pages it
  // lays.
  final _stack = IdentityMemo<PageStack>();

  PageStack _stackOf(List<ContePageLayout> pages) => _stack.resolve(
    identity: pages,
    build: () => PageStack([
      for (final page in pages)
        ui.Size(page.metrics.pageWidth, page.metrics.pageHeight),
    ]),
  );

  late final SheetStrokeHold _strokeHold = SheetStrokeHold(
    brushInput: (live) => _session.setBrushInputActive(live),
  );

  // Memoized sheet source + pages: the source reads the WHOLE project, so
  // it is rebuilt only when the project object (or the camera aspect that
  // shapes the cells) actually changes — the immutable repository makes
  // identity the staleness check, the timesheet host's pattern.
  final _sheet = IdentityMemo<(ConteSheetSource, List<ContePageLayout>)>();

  /// Each picture's live stroke, by picture — the one its pen draws and its
  /// composite paints. Held HERE, above both: they are let go when this is,
  /// after every view that draws into them. ↩️The pictures' controller held
  /// them, and outlived nothing: let go with a project going off screen, it
  /// left the views still on screen drawing into what it had disposed.
  final Map<String, ActiveStrokeOverlayModel> _strokes = {};

  ActiveStrokeOverlayModel _strokeOf(String picture) =>
      _strokes.putIfAbsent(picture, ActiveStrokeOverlayModel.new);

  /// The bands' strokes in flight, by window — the pen's views write them
  /// and the pages' ink screens show them ([SheetInkStrokes]), so they are
  /// held here, above both, as the pictures' are.
  final SheetInkStrokes _inkStrokes = SheetInkStrokes();

  // The cells with no block — picture and band — take the pen or refuse it
  // as the canvas's 「프레임 자동 생성」 says, so the page is laid again when
  // it flips.
  @override
  void initState() {
    super.initState();
    AppInput.settings.addListener(_onInputSettings);
    // And the reader's page, which the panel moves.
    // ↩️The page turner read the VIEW, and this was built again at every
    // move of it — from above for a caller's view, from here for its own.
    // It reads the page the panel writes back as the view leaves one
    // ([_reading], F-201), and the panel hears the view itself: built again
    // for the view, the host was built whole at every step of a pan
    // (tick-pins-allow-panel-hosts, 10-24).
    _reading.addListener(_onInputSettings);
  }

  void _onInputSettings() => setState(() {});

  /// The handle under the hand — null for none.
  ContePaperCarry? _carry;

  /// The view the pages were last shown through, in their own points.
  CanvasViewport? _live;

  // Every page's handles, memoized with the pages.
  final _tabs = IdentityMemo<Map<int, List<ConteTab>>>();

  /// A handle is pressed: what it carries is held from here on, and the
  /// sheet hears the drag it is moved by.
  void _takeTab(ConteTab tab, DragDownDetails details) {
    if (_carry != null) {
      return;
    }
    final sheet = _resolveSheet();
    final (_, pages) = sheet;
    final carry = ContePaperCarry.take(
      _session,
      tab: tab,
      sheet: sheet,
      from: _cellsBefore(pages, details.localPosition),
    );
    if (carry != null) {
      _session.dragPreview.addListener(_onInputSettings);
      setState(() => _carry = carry);
    }
  }

  /// How many of [pages]' cells lie above [local], on the panel.
  double _cellsBefore(List<ContePageLayout> pages, Offset local) {
    final stack = _stackOf(pages);
    final at = _live!.viewportToCanvas(
      ViewportPoint(x: local.dx, y: local.dy),
    );
    final page = stack.pageAt(at.y);
    return conteCellsBefore(pages, page, at.y - stack.pageRect(page).top);
  }

  /// The hand moved: the book rolls where it reaches past the panel's edge
  /// ([edgeAutoPanReach]), and what it carries goes as far as it stands.
  void _carryTab(DragUpdateDetails details, RenderBox panel) {
    final carry = _carry;
    if (carry == null) {
      return;
    }
    _roll(edgeAutoPanReach(details, panel, Axis.vertical));
    carry.handAt(
      _cellsBefore(carry.pages, panel.globalToLocal(details.globalPosition)),
    );
  }

  /// Rolls the book [by] pixels on: the panel holds the view to the paper.
  void _roll(double by) {
    final live = _live;
    if (by == 0 || live == null) {
      return;
    }
    final ratio = EffectiveDevicePixelRatio.of(context);
    final before =
        _view.value ??
        live.copyWith(
          zoom: live.zoom * ratio / _metricsOf(_resolveSheet().$2).paperScale,
          panX: live.panX * ratio,
          panY: live.panY * ratio,
        );
    _view.value = before.translated(dx: 0, dy: -by * ratio);
    _live = live.translated(
      dx: 0,
      dy: (_view.value!.panY - before.panY) / ratio,
    );
  }

  /// The hand is off it: what it moved is written, and what it carried is
  /// stood on where it landed.
  Future<void> _dropTab() async {
    final carry = _carry;
    if (carry == null) {
      return;
    }
    final before = _session.historyManager.lastStep;
    await carry.drop(context);
    if (!mounted) {
      return;
    }
    _session.dragPreview.removeListener(_onInputSettings);
    setState(() => _carry = null);
    final (:cut, :frame) = carry.landed();
    _standAt(cut, frame, after: _stepSince(before));
  }

  /// The view when the caller keeps none, seeded from
  /// [ConteTabHost.viewport] — so a turn always has a view to scroll.
  late final ValueNotifier<CanvasViewport?> _ownView = ValueNotifier(
    widget.viewport,
  );

  /// The one view the panel shows and a turn scrolls, in DEVICE units.
  ValueNotifier<CanvasViewport?> get _view =>
      widget.viewportController ?? _ownView;

  @override
  void didUpdateWidget(covariant ConteTabHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.viewport != oldWidget.viewport) {
      _ownView.value = widget.viewport;
    }
    if (_drawingIn(oldWidget) && !_drawing) {
      _awaitingPrints = true;
    }
  }

  /// 🗣️F-215 (유저 2026-09-28): 「on하든off하든 바뀌는게 없어야
  /// 구조적으로 맞는거아닌가?」 Switched off, the pictures the brush drew
  /// into stay live until the prints under them have caught up: a stroke
  /// raised its cut's signature, each of its prints renders again, and
  /// standing down at once showed the picture from before the stroke until
  /// the new one landed. The pen goes with the switch; the pictures stay
  /// until [_PrintsCaughtUp] says the store owes none.
  bool _awaitingPrints = false;

  @override
  void dispose() {
    if (_carry case final carry?) {
      _session.dragPreview.removeListener(_onInputSettings);
      carry.letGo();
    }
    AppInput.settings.removeListener(_onInputSettings);
    _ownView.dispose();
    _reading.dispose();
    _strokeHold.dispose();
    for (final stroke in _strokes.values) {
      stroke.dispose();
    }
    _inkStrokes.dispose();
    super.dispose();
  }

  ///
  /// While a handle is under the hand it is the sheet its release would
  /// leave ([ContePaperCarry.shown]).
  (ConteSheetSource, List<ContePageLayout>) _resolveSheet() {
    final committed = _session.repository.requireProject();
    final project = _carry?.shown(committed) ?? committed;
    final aspect = _session.camera.cameraFrameAspect;
    final words = paperWords(_session);
    return _sheet.resolve(
      identity: project,
      key: (aspect, words),
      build: () => _laidOut(project, aspect, words: words),
    );
  }

  /// [project] as the conte prints it, cells shaped by the camera's
  /// [aspect] and its fixed lines written in [words]: the source it reads,
  /// and the book it lays.
  static (ConteSheetSource, List<ContePageLayout>) _laidOut(
    Project project,
    double aspect, {
    required PaperWords words,
  }) {
    final source = buildConteSheetSource(project, words: words);
    return (
      source,
      layoutConteBook(
        source,
        metrics: ConteSheetMetrics.ofWork(
          project.timesheetInfo,
          cameraAspect: aspect,
        ),
      ),
    );
  }

  /// A cell press: the cut, its storyboard row and the frame — the
  /// design's "칸 클릭 = selectCut + selectLayer + selectFrameIndex".
  ///
  /// ↩️F-187 (유저 2026-09-26): the row is what every door that stands on a
  /// conte cell seats ([Standing.layerAConteStandSeats]) — the cut's
  /// storyboard row, or, when it has none, the layer you stood on if the
  /// cut shows it (「컷에설때 콘티레이어가 없다면 마지막에 선 레이어 그냥
  /// 그대로둠」).
  void _selectCell(ContePlacedCell cell) {
    _standAt(CutId(cell.cutId), cell.source.startFrame);
  }

  /// The step an edit of the paper's filed, [before] the last until then —
  /// null where it filed none.
  Command? _stepSince(Command? before) {
    final last = _session.historyManager.lastStep;
    return identical(last, before) ? null : last;
  }

  /// Stands on [cutId]'s conte at [startFrame] of the conte's own ([after]
  /// as [_standIn] has it).
  void _standAt(CutId cutId, int startFrame, {Command? after}) {
    // The cell counts the conte's frames, the cut's own begin the のりしろ
    // earlier in a cut an O.L arrives into (F-227). ↩️The conte's was
    // landed as the cut's own: there a press stood that many frames early,
    // and the wash on another cell than the one pressed.
    final cut = cutPositionOnCurrentTimeline(
      _session.repository.requireProject(),
      cutId,
    )?.cut;
    final frame = cut == null
        ? startFrame
        : conteOwnFrameAt(cut, startFrame) ?? startFrame;
    _standIn(cutId, frame, after: after);
  }

  /// Stands on [cutId]'s conte at its own [frame] — [after] a step that ends
  /// there: the move is the edit's own, not the user's
  /// ([HistoryManager.leftTheUserHere]).
  void _standIn(CutId cutId, int frame, {Command? after}) {
    final before = _session.activeLayerId;
    // The cut, the row and the frame land together, once the frame is
    // there ([EditorSessionManager.goToCut]): the row is seated in the cut
    // it lands in.
    _session.goToCut(
      cutId,
      frame,
      stand: () {
        // 🚨T4 — 「여기 서라」 IS the verb, on this panel too. 유저
        // 2026-08-13: 「어떤 행이든 액티브 바꾸면 풀리도록」. Pressing a conte
        // cell moves you to another cut's storyboard row, which is moving,
        // so it lets a live selection go exactly as a row click and an
        // arrow step do.
        //
        // ⚠️The frame is passed IN rather than seeked afterwards: the
        // standing law asks whether you are landing inside the current
        // selection, and asking that about the frame you are LEAVING
        // answers the wrong question.
        final seat = _session.standing.layerAConteStandSeats(before: before);
        if (seat != null) {
          _session.standOnRow(LayerRowAddress(seat), frameIndex: frame);
        } else {
          _session.selectFrameIndex(frame);
        }
        if (after != null) {
          _session.historyManager.leftTheUserHere(after);
        }
      },
    );
  }

  // What each page adds, memoized with the pages.
  final _adds = IdentityMemo<Map<int, ContePageAdds>>();

  /// A cut's name pressed: the window that names it, over its first cell
  /// stood in.
  void _nameCut(ContePlacedCell cell) {
    _selectCell(cell);
    unawaited(
      renameCutWithDialog(
        context,
        _session,
        _session.cutById(CutId(cell.cutId)),
      ),
    );
  }

  /// A length pressed: the window that sets it, over its cell stood in.
  void _askLength(ContePlacedCell cell, {required bool whole}) {
    final cut = _session.cutById(CutId(cell.cutId));
    if (cut == null) {
      return;
    }
    _selectCell(cell);
    unawaited(
      whole
          ? askCutLength(context, _session, cut, through: _ridingLines)
          : askContePanelLength(
              context,
              _session,
              (cut: cut, frame: cell.source.startFrame),
              through: _ridingLines,
            ),
    );
  }

  /// The DIALOGUE column pressed by [cell]'s rows: the window of the [line]
  /// pressed — or, where the cell writes none, of the one that would stand
  /// there (`SeEntries.seLineSeatIn`). ⛔It goes to no cell: the words'
  /// columns are written in, and only the two ends of a row and its picture
  /// go to it (F-753-Q1 = a, 유저 2026-12-26).
  void _pressDialogue(ContePlacedCell cell, ConteDialogueLine? line) {
    if (line?.of case (:final row, :final start)) {
      unawaited(
        editSeEntryInstance(
          context,
          _session,
          layerId: row,
          globalFrame: start,
        ),
      );
      return;
    }
    final cut = cutPositionOnCurrentTimeline(
      _session.repository.requireProject(),
      CutId(cell.cutId),
    );
    final seat = cut == null
        ? null
        : _session.seEntries.seLineSeatIn(
            cut.track,
            start: cut.startFrame + cell.source.startFrame,
            end: cut.startFrame + cell.source.endFrameExclusive,
          );
    if (seat == null) {
      cursorNotices.show(AppText.strings.noticeNoSeLayer);
      return;
    }
    unawaited(
      seat.there
          ? editSeEntryInstance(
              context,
              _session,
              layerId: seat.row,
              globalFrame: seat.at.start,
            )
          : createSeLineWithDialog(
              context,
              _session,
              layerId: seat.row,
              at: seat.at,
            ),
    );
  }

  /// A length set on the paper takes the lines after it along.
  void _ridingLines(VoidCallback set) =>
      _session.contePanels.ridingLines('Set comma exposure', set);

  /// The ＋ at a cut's foot: one panel more, stood on.
  void _addPanel(CutId cutId) {
    final before = _session.historyManager.lastStep;
    final frame = _session.contePanels.append(cutId);
    if (frame != null) {
      _standIn(cutId, frame, after: _stepSince(before));
    }
  }

  /// A cell's picture at the size its window shows it — the zoom and the
  /// screen's density decide, not a size of the conte's own (유저
  /// 2026-09-25: 「화면이 필요한 만큼(최대 원본)」). ↩️It asked one fixed
  /// 640px picture, which a cell zoomed past about 2.4× stretched. A cell
  /// whose camera moves asks for the canvas that camera sweeps
  /// ([SheetPicture.canvasRegion]).
  ui.Image? _pictureFor(SheetPicture picture, double shownHeight) {
    final resolver = widget.thumbnails?.resolve;
    if (resolver == null) {
      return null;
    }
    final (:cut, :frame) = _shownIn(picture.cutId, picture.pictureFrame);
    return cut == null
        ? null
        : resolver(
            cut,
            frame,
            shownHeight: shownHeight,
            region: picture.canvasRegion,
          );
  }

  /// Which cut's picture stands where the sheet prints [cutId]'s at [frame],
  /// and which of its frames: another's while one is carried there.
  ({Cut? cut, int frame}) _shownIn(String cutId, int frame) {
    final printed = (cutId: cutId, frame: frame);
    final shown = _carry?.pictureAt(_resolveSheet().$1, printed) ?? printed;
    return (
      cut: cutPositionOnCurrentTimeline(
        _session.repository.requireProject(),
        CutId(shown.cutId),
      )?.cut,
      frame: shown.frame,
    );
  }

  /// What the pictures [page] shows are made of, by the cuts as they are
  /// now ([ContePagePainter.picturesMadeOf]).
  List<Object?> Function()? _picturesMadeOf(ContePageLayout page) {
    final madeOf = widget.thumbnails?.madeOf;
    if (madeOf == null) {
      return null;
    }
    final shown = [
      for (final cell in page.cells)
        _shownIn(cell.cutId, cell.source.pictureFrame),
    ];
    return () => [
      for (final (:cut, :frame) in shown)
        (cut?.id, frame, cut == null ? null : madeOf(cut, frame)),
    ];
  }

  /// Whether the sheet takes ink now. ONE gate: the ink layer, the panel's
  /// [SheetCanvasPanel.drawingOn] and the painter's live keys all ask this,
  /// so none can say 「drawing」 while another says not.
  bool get _drawing => _drawingIn(widget);

  static bool _drawingIn(ConteTabHost host) =>
      host.inkController != null &&
      host.brushToolState != null &&
      host.brushAllowed;

  /// What the ink windows are mounted with for the pages on screen — or
  /// null while the sheet's drawing is off.
  _InkMount? _inkMount(List<ConteShownPage> shown) {
    final controller = widget.inkController;
    final tool = widget.brushToolState;
    if (shown.isEmpty || !_drawing || controller == null || tool == null) {
      return null;
    }
    final brush = _brushPages(shown);
    return (
      controller: controller,
      tool: tool,
      pages: brush.pages,
      project: brush.project,
    );
  }

  /// [shown] — not empty — as the brush draws on them ([_brushPageOf]),
  /// and the project they are laid from.
  ({List<ConteShownPage> pages, Project project}) _brushPages(
    List<ConteShownPage> shown,
  ) {
    final drawn = [for (final (:page, :at) in shown) (_brushPageOf(page), at)];
    return (
      pages: [for (final (brush, at) in drawn) (page: brush.page, at: at)],
      project: drawn.first.$1.project,
    );
  }

  // The sheet laid with the conte's next cut in it, memoized as [_sheet]
  // is — plus what the cut is planned from that the project is not: the
  // active cut's canvas, which a new cut takes.
  final _nextSheet =
      IdentityMemo<({Project project, List<ContePageLayout> pages})?>();

  /// [page] as the brush draws on it, and the project it is laid from: the
  /// sheet with the cut a stroke past its last cell makes (H44, 유저 09-26:
  /// 「자동프레임생성 켜져있으면 다음컷이나 다음 열에 그리면 컷 만들도록」) —
  /// that cut put in the project (`AutoFrameForStroke.nextConteCut`) and laid
  /// by the engine that lays the sheet. Every cell before it lies where it
  /// lay, and its own takes the first free row after the last cell: its
  /// picture and band take the pen as a cell with no block does — a stroke
  /// there makes the cut, its conte row and block in the stroke's own undo
  /// step, or, with the canvas's 「프레임 자동 생성」 off, nothing.
  ///
  /// ⛔That row and no other: a stroke further down would make a cut whose
  /// cell is not where it was drawn. With the last page full, the cell falls
  /// on a page the sheet does not have, and no row takes it.
  ({ContePageLayout page, Project project}) _brushPageOf(
    ContePageLayout page,
  ) {
    final project = _session.repository.requireProject();
    final aspect = _session.camera.cameraFrameAspect;
    final words = paperWords(_session);
    final next = _nextSheet.resolve(
      identity: project,
      key: (aspect, _session.activeCutOrNull?.canvasSize, words),
      build: () {
        final next = _session.autoFrame.nextConteCut();
        if (next == null) {
          return null;
        }
        final withNext = _withCutAtTheEnd(project, next.trackId, next.cut);
        final pages = _laidOut(withNext, aspect, words: words).$2;
        return (project: withNext, pages: pages);
      },
    );
    return next == null
        ? (page: page, project: project)
        : (page: next.pages[page.pageIndex], project: next.project);
  }

  @override
  Widget build(BuildContext context) {
    final (_, pages) = _resolveSheet();
    final inkController = widget.inkController;
    inkController?.syncGeometry(_metricsOf(pages));
    // ↩️A key pressed the format window (I-40) until F-580 took 「패널 안」
    // off the shortcut list.
    return KeyedSubtree(
      key: const ValueKey<String>('conte-panel'),
      child: _panel(pages),
    );
  }

  /// The book's front — its cover and the blank page behind it — in the
  /// sheet's format window (I-59: 「콘티 용지패널의 설정버튼안에」, then
  /// I-93: 「타임시트처럼 전용 설정창」), kept with the work as one undo step,
  /// and printed as shown, since the export lays the same book — with the
  /// room picked for [_formatCuts], the same step.
  Future<void> _editFormat() {
    final info = _session.timesheetInfo;
    return askThenCommit<ConteFormatSave>(
      context,
      dialog: (_) => ConteFormatWindow(
        initial: (
          form: info.conteForm,
          outlined: info.conteOutlined,
          cover: info.conteCover,
          blankPage: info.conteBlankPage,
          fixedText: info.conteFixedText,
          cameraRoom: info.conteCameraRoom,
          wordsSize: info.conteWordsSize,
          fontFamily: info.conteFontFamily,
        ),
        cuts: _formatCuts(),
        fonts: widget.fonts,
      ),
      commit: (save) => _session.cutVerbs.saveConteFormat(
        _session.timesheetInfo.copyWith(
          conteForm: save.format.form,
          conteOutlined: save.format.outlined,
          conteCover: save.format.cover,
          conteBlankPage: save.format.blankPage,
          conteFixedText: save.format.fixedText,
          conteCameraRoom: save.format.cameraRoom,
          conteWordsSize: save.format.wordsSize,
          conteFontFamily: () => save.format.fontFamily,
        ),
        cameraRoom: save.cutCameraRoom,
        fixedText: save.cutFixedText,
        fontsJoining: _fontsJoining(save.format.fontFamily),
      ),
    );
  }

  /// The files of [family] — the one the paper's words are now set in —
  /// joining the project, as a text's do when it is set (I-215): another
  /// machine opening the work sets the paper as this one does.
  Command? _fontsJoining(String? family) => family == null
      ? null
      : _session.projectFonts.joiningOf(
          widget.fonts?.filesSetWith(family) ?? const [],
        );

  /// The cuts the format window's 컷 설정 row is about
  /// ([CutVerbs.addressedCutIds], as the cut button's picks are): the
  /// current one by its name, a range by its count, none in the gap.
  ConteFormatCuts? _formatCuts() {
    final cutIds = _session.cutVerbs.addressedCutIds;
    final cut = cutIds.isEmpty ? null : _session.cutById(cutIds.first);
    if (cut == null) {
      return null;
    }
    final strings = AppText.strings;
    return (
      words: cutIds.length == 1
          ? strings.conteCameraRoomCurrentCut(cut.name)
          : strings.conteCameraRoomSelectedCuts(cutIds.length),
      room: cut.metadata.conteCameraRoom,
      fixedText: cut.metadata.conteFixedText,
    );
  }

  /// The sheet's own command, at the head of the panel's pill — after the
  /// brush switch, which the sheet shell puts first, as the timesheet's
  /// format button stands.
  List<Widget> _panelActions() => [
    AppIconButton(
      keyValue: 'conte-format-button',
      tooltip: AppText.strings.conteFormatTitle,
      icon: const Icon(Icons.edit_note),
      size: AppIconButtonSize.strip,
      onPressed: _editFormat,
    ),
  ];

  /// The book on the canvas panel, every page one under another (F-201),
  /// the page turner reading and turning the page the view is on — and
  /// turned to the playhead's cell as the timesheet turns to its row
  /// ([SheetPlayheadFollow]; conte-paper-follows-the-active-cut-and-the-
  /// playhead Q1 = 3 「쪽 단위로만 — 타임시트와 같은 코드」).
  Widget _panel(List<ContePageLayout> pages) {
    final book = CanvasBook(pages: _stackOf(pages), reading: _reading);
    return SheetPlayheadFollow(
      session: _session,
      book: book,
      standOf: () => switch (_playheadCell(pages)) {
        (:final page, :final cell) => (
          page: page,
          place: cell
              .rowBandRect(pages[page].metrics)
              .shift(book.pages.pageRect(page).topLeft),
        ),
        null => null,
      },
      builder: (book) => _canvasPanel(pages, book, _metricsOf(pages)),
    );
  }

  /// The where of the playhead on [pages] ([ContePlayheadIndex]): the cut
  /// under it ([CutUnderPlayhead]) and the frame it is drawn on there
  /// ([PlayheadCursors.cutFrame]), none in a gap.
  ContePlayheadCell? _playheadCell(List<ContePageLayout> pages) {
    final at = _session.cutUnderPlayhead.resolve();
    if (at == null) {
      return null;
    }
    return _playheadIndex
        .resolve(identity: pages, build: () => ContePlayheadIndex(pages))
        .at(at.cut, _session.playheadCursors.cutFrame.value);
  }

  // The playhead's cells by cut, memoized with the pages they index.
  final _playheadIndex = IdentityMemo<ContePlayheadIndex>();

  /// The playhead's place on [page] — its cell's two ends across the cell's
  /// rows, the CUT column and the TIME column, where that cell is on it —
  /// read as the playhead moves.
  ///
  /// 🗣️F-711 (유저 2026-12-15): 「…그림영역까지 덮고있어서 그림 확인에
  /// 방해됨. 그러니 전에 말한대로 왼쪽끝의 컷 이름 칸이랑 오른쪽끝의 초수
  /// 칸에만 칠하도록. 즉 사각형 두개가됨? 그 사이는 칠하지않음」 — 전에 =
  /// 12-03: 「내부 칸에 칠하면 그림이랑 방해되니까 컷번호랑 샤쿠쪽 칸만」.
  List<Rect> _playheadPlaceOn(
    List<ContePageLayout> pages,
    ContePageLayout page,
  ) {
    final at = _playheadCell(pages);
    if (at == null || at.page != page.pageIndex) {
      return const [];
    }
    final (:cut, :time) = at.cell.rowEnds(page.metrics);
    return [cut, time];
  }

  /// The ink of [pages] as it reads now, for the warning of what would not.
  SheetInkShownNow? _unreadInkOf(List<ContePageLayout> pages) =>
      switch (widget.inkController) {
        final ink? => (
          session: _session,
          ink: ink,
          shows: () => [
            for (final page in pages)
              for (final window in conteInkWindows(page)) window.key,
          ],
          of: () => 'the conte',
          turned: null,
        ),
        null => null,
      };

  Widget _canvasPanel(
    List<ContePageLayout> pages,
    CanvasBook book,
    ConteSheetMetrics metrics,
  ) {
    final stack = _stackOf(pages);
    final pageIndex = book.page;
    final onBrushAllowedChanged = widget.onBrushAllowedChanged;
    return SheetCanvasPanel(
      cacheInvalidationSink: _cacheInvalidationSink,
      sheetSize: stack.size,
      paperScale: metrics.paperScale,
      viewport: null,
      viewportController: _view,
      onViewportChanged: widget.onViewportChanged,
      brushSwitch: onBrushAllowedChanged == null
          ? null
          : (
              allowed: widget.brushAllowed,
              onChanged: onBrushAllowedChanged,
              keyPrefix: 'conte',
            ),
      // The page turner, in the band under the book (F-383).
      transport: CanvasTransportBand.ofPages(
        context,
        keyPrefix: 'conte',
        page: viewerPage(pageIndex, pages.length),
        onTurnTo: book.turnTo,
      ),
      bottomBarLeading: _panelActions(),
      bottomBarHostToken: (pageIndex, pages.length),
      unframedFit: stack.pageRect(pageIndex),
      // The book's paper: where the view stops (F-201).
      viewLimit: stack.paper,
      book: book,
      drawingOn: _drawing,
      unreadInk: _unreadInkOf(pages),
      brushToolState: widget.brushToolState,
      colorBackground: widget.colorBackground,
      toolHold: widget.toolHold,
      lastStroke: widget.lastStroke,
      eyedropper: widget.eyedropper,
      cutPieceSlot: widget.cutPieceSlot,
      hands: widget.hands,
      historyManager: widget.session.historyManager,
      strokeHold: _strokeHold,
      content: (context, views) => LayoutBuilder(
        builder: (context, box) => _book(context, views, box.biggest),
      ),
    );
  }

  /// What [page]'s pictures repaint on: a picture of one of its cells' cuts
  /// landed, never another page's (conte-one-eye-repaints-every-track).
  Listenable? _picturesLandedOn(ContePageLayout page) => widget.thumbnails
      ?.noticesFor([for (final cell in page.cells) CutId(cell.cutId)]);

  /// The pictures [shown] draws: the pen's pages' while its views are
  /// mounted, the prints' while they are owed, none otherwise.
  List<List<ContePicture>>? _bookPictures(
    _InkMount? ink,
    List<ConteShownPage> shown, {
    required bool printsOwed,
  }) => ink != null
      ? _picturesOf(ink.pages, ink.project)
      : printsOwed
      ? _picturesOf(shown, _session.repository.requireProject())
      : null;

  /// The pages the view shows, each drawn through the view moved to where
  /// it lies in the stack — and ONE ink layer over them all, its windows in
  /// the stack's own space, so the pen is heard on every page on screen.
  Widget _book(BuildContext context, PaperViews views, Size box) {
    final (source, pages) = _resolveSheet();
    final placed = _pagesShown(
      pages,
      views,
      box,
      EffectiveDevicePixelRatio.of(context),
    );
    final shown = [for (final (:page, standsAt: _) in placed) page];
    final (:ink, :awaited, :pictures) = _penAndPrints(shown);
    final live = _live = views.live;
    return Stack(
      children: [
        for (final (index, (:page, at: _)) in shown.indexed)
          _ofPage(
            placed[index],
            views,
            'page',
            ConteBookPage(
              key: ValueKey<String>('conte-page-${page.pageIndex}'),
              page: page,
              source: source,
              views: _pageViews(views, placed[index]),
              session: _session,
              pictureFor: _pictureFor,
              picturesMadeOf: _picturesMadeOf(page),
              onSelectCell: _selectCell,
              onNameCut: _nameCut,
              onLengthOf: _askLength,
              onDialogue: _pressDialogue,
              wordsRefusalOf: _wordsRefusalOf,
              onWords: _writeWords,
              // Drawing while the pen's views are mounted, through windows.
              drawing: ink != null,
              inkWindows: _inkWindowsOn((ink?.pages ?? shown)[index], ink),
              inkStrokes: _inkStrokes,
              imageFor: widget.imageFor,
              imageRepaint: widget.imageRepaint,
              picturesLanded: _picturesLandedOn(page),
              inkController: widget.inkController,
              pictures: pictures?[index] ?? const [],
              cels: widget.pictures,
              picturesOverInk: contePicturesOverInkIn(_session, page),
              playheadPlace: () => _playheadPlaceOn(pages, page),
            ),
          ),
        if (ink != null) _inkLayer(ink, live, (shown, source), pictures!),
        if (widget.inkController case final controller?
            when shown.isNotEmpty)
          _photoDrop(controller, shown, live),
        // Over the pen's layer and the photos': the brush on or off, a
        // handle and a ＋ are pressed — the ＋ where the two meet.
        _handles(source, pages, placed, views),
        ..._adders(pages, placed, views),
        if (awaited != null) _waitFor(awaited),
      ],
    );
  }

  /// The windows [shown] shows its handwriting through — a block not yet
  /// written on under the name it will write by ([_unwrittenInkIdOf]), while
  /// the pen's views are mounted ([ink]).
  List<SheetInkWindow> _inkWindowsOn(ConteShownPage shown, _InkMount? ink) =>
      conteInkWindows(
        shown.page,
        unwrittenInkIdOf: ink == null ? null : _unwrittenInkIdOf,
      );

  /// [child], the [part] of the page [placed], over the whole panel and
  /// painting its own paper alone ([PaintsWithin]) — a page's own by its
  /// place in the book, so a page that stays on screen stays itself as
  /// others come and go.
  ///
  /// 🗣️ink-on-a-paper-is-never-gone-for-a-frame (유저 2026-12-30):
  /// 「잉크있는상태서 스크롤시 가끔 1프레임 그림이 사라짐」. ↩️The page was named
  /// inside this box and the box was not: the page above scrolled off, each
  /// box took the page of the next, and every page on screen was made anew —
  /// its ink on screens with no frame up yet, and the pen's layer with them.
  static Positioned _ofPage(
    ({ConteShownPage page, Offset standsAt}) placed,
    PaperViews views,
    String part,
    Widget child,
  ) => Positioned.fill(
    key: ValueKey<String>('conte-$part-box-${placed.page.page.pageIndex}'),
    child: PaintsWithin(box: _paperOf(placed, views), child: child),
  );

  /// The paper of a page [placed], on screen: where its pictures stand and
  /// where the view has it by now, the one box round both ([PaperViews]).
  static Rect _paperOf(
    ({ConteShownPage page, Offset standsAt}) placed,
    PaperViews views,
  ) {
    final (:live, :shown) = _pageViews(views, placed);
    final metrics = placed.page.page.metrics;
    final paper = Offset.zero & Size(metrics.pageWidth, metrics.pageHeight);
    return rectOnScreen(live, paper).expandToInclude(
      rectOnScreen(shown, paper),
    );
  }

  /// What the pages [shown] are drawn by: the pen's views, the prints they
  /// wait for, and the pictures either draws.
  ({
    _InkMount? ink,
    StoryboardThumbnails? awaited,
    List<List<ContePicture>>? pictures,
  })
  _penAndPrints(List<ConteShownPage> shown) {
    // A sheet no hand has let go of yet is shown by its prints alone: the
    // cels are still where they were, and none of it takes the pen.
    final moves = _carry?.moves ?? false;
    final ink = moves ? null : _inkMount(shown);
    final awaited = _awaitingPrints ? widget.thumbnails : null;
    return (
      ink: ink,
      awaited: awaited,
      pictures: _bookPictures(
        ink,
        shown,
        printsOwed: awaited != null && !moves,
      ),
    );
  }

  /// The handles of the pages [placed]. Keyed: the pen's layer goes from
  /// under them as one of them begins to carry, and a layer made anew would
  /// drop it.
  Widget _handles(
    ConteSheetSource source,
    List<ContePageLayout> pages,
    List<({ConteShownPage page, Offset standsAt})> placed,
    PaperViews views,
  ) {
    final tabs = _tabs.resolve(
      identity: pages,
      build: () => conteTabsOf(source, pages),
    );
    return Positioned.fill(
      key: const ValueKey<String>('conte-paper-tabs'),
      child: ContePaperTabs(
        tabs: [
          for (final at in placed)
            ..._tabsShown(
              tabs[at.page.page.pageIndex] ?? const [],
              _pageViews(views, at).shown,
            ),
        ],
        scale: views.shown.zoom,
        held: _carry?.tab.of,
        hooks: (
          onTake: _takeTab,
          onCarry: _carryTab,
          onDrop: () => unawaited(_dropTab()),
        ),
      ),
    );
  }

  /// The ＋s of the pages [placed].
  Iterable<Widget> _adders(
    List<ContePageLayout> pages,
    List<({ConteShownPage page, Offset standsAt})> placed,
    PaperViews views,
  ) {
    final adds = _adds.resolve(
      identity: pages,
      build: () => conteAddsOf(pages),
    );
    return [
      for (final at in placed)
        if (adds[at.page.page.pageIndex] case final its?)
          _ofPage(
            at,
            views,
            'adds',
            ContePaperAdds(
              page: at.page.page,
              adds: its,
              view: _pageViews(views, at).shown,
              onAddCut: (after) => _session.contePanels.addCut(after: after),
              onAddPanel: _addPanel,
            ),
          ),
    ];
  }

  /// A page's [tabs] where [view] shows them.
  static Iterable<ConteTabShown> _tabsShown(
    List<ConteTab> tabs,
    CanvasViewport view,
  ) => [
    for (final tab in tabs)
      (tab: tab, at: rectOnScreen(view, tab.rect)),
  ];

  /// The [views] moved to where a page [placed] lies in the stack: through
  /// the view as it is at its corner there, through the view the paper's
  /// pictures stand at at the corner it has through that one.
  static PaperViews _pageViews(
    PaperViews views,
    ({ConteShownPage page, Offset standsAt}) placed,
  ) {
    final (:live, :shown) = views;
    final (page: (page: _, :at), :standsAt) = placed;
    return (
      live: live.translated(dx: live.zoom * at.dx, dy: live.zoom * at.dy),
      shown: shown.translated(
        dx: shown.zoom * standsAt.dx,
        dy: shown.zoom * standsAt.dy,
      ),
    );
  }

  /// The pages of [pages] a panel of [box] meets, or is near enough to for
  /// their ink ([LiveCelScreen.spares]), through either of [views] — the
  /// paper's pictures standing at one, the view as it is the other
  /// ([PaperViews]): a page a zoom in pushes off is drawn till they stand
  /// at it — each with its corner on the device's pixels at [ratio] through
  /// the view as it is, and where it [standsAt] through theirs.
  List<({ConteShownPage page, Offset standsAt})> _pagesShown(
    List<ContePageLayout> pages,
    PaperViews views,
    Size box,
    double ratio,
  ) {
    final stack = _stackOf(pages);
    final meeting = {
      for (final view in [views.live, views.shown])
        ...stack.pagesMeeting(
          canvasRectShown(
            view,
            box,
          ).inflate(LiveCelScreen.spares(ratio) / view.zoom),
        ),
    }.toList()..sort();
    Offset cornerOf(int index, CanvasViewport view) =>
        _onDevicePixels(stack.pageRect(index).topLeft, view, ratio);
    return [
      for (final index in meeting)
        (
          page: (page: pages[index], at: cornerOf(index, views.live)),
          standsAt: cornerOf(index, views.shown),
        ),
    ];
  }

  /// A pool picture dropped on the pages on screen is a photo in the band
  /// a stroke started there writes in — the block, or the next cut, made
  /// as the stroke makes them (I-97).
  Positioned _photoDrop(
    ConteInkController controller,
    List<ConteShownPage> shown,
    CanvasViewport viewport,
  ) => Positioned.fill(
    child: SheetPhotoDrop(
      session: _session,
      ink: controller,
      windows: () => _windowsOn(shown),
      viewport: viewport,
      beforeLanding: _makeWhatTheStrokeLandsIn,
    ),
  );

  /// Every window of [pages] — not empty — as the brush draws on them.
  List<SheetWindow> _windowsOn(List<ConteShownPage> pages) {
    final brush = _brushPages(pages);
    return conteSheetWindows(
      brush.pages,
      pictureWindows: _pictureWindowsOf(
        brush.pages,
        _picturesOf(brush.pages, brush.project),
      ),
      unwrittenInkIdOf: _unwrittenInkIdOf,
      refusalOf: _refusalOfCell,
    );
  }

  /// The windows of the pages that meet [paper], on screen or not
  /// ([SheetReads.windowsMeeting]).
  List<SheetWindow> _windowsMeeting(Rect paper) {
    final (_, pages) = _resolveSheet();
    final stack = _stackOf(pages);
    final meeting = [
      for (final index in stack.pagesMeeting(paper))
        (page: pages[index], at: stack.pageRect(index).topLeft),
    ];
    return meeting.isEmpty ? const [] : _windowsOn(meeting);
  }

  /// What stands the pictures down once [prints] owes none
  /// ([_awaitingPrints]).
  Positioned _waitFor(StoryboardThumbnails prints) => Positioned.fill(
    child: _PrintsCaughtUp(
      prints: prints,
      onCaughtUp: () => setState(() => _awaitingPrints = false),
    ),
  );

  /// The pictures the brush draws into on each of [pages], in their order
  /// and each in its page's own space — none without the cels' controller.
  /// Their cuts and cel keys are [project]'s, the project the pages are
  /// laid from: the next cut is drawn into on the track it will be made on.
  List<List<ContePicture>> _picturesOf(
    List<ConteShownPage> pages,
    Project project,
  ) {
    if (widget.pictures == null) {
      return [for (final _ in pages) const []];
    }
    final cels = _celsOf(project);
    return [
      for (final (:page, at: _) in pages) contePictures(page, cels, _strokeOf),
    ];
  }

  /// Where the pictures of a sheet laid from [project] find their cuts,
  /// cels and camera — each cut with its eyes from before the solo, as its
  /// print has them (`StoryboardCutThumbnailStore.asPictured`): the live
  /// picture and the print are one picture (F-215, F-533-Q8).
  ContePictureProject _celsOf(Project project) => (
    cutOf: (cutId) => switch (cutPositionOf(project, cutId)?.cut) {
      final cut? => _session.visibilitySolo.cutAsWithoutSolo(cut),
      null => null,
    },
    celKeyOf: (cut, layerId, pictureId) =>
        brushFrameKeyIn(project, cut, layerId, pictureId),
    pictureStoodOn: _session.standingCelLayers.pictureIn,
    cameraViewOf: (cut, frameIndex) =>
        _session.camera.cameraViewForCut(
          cut,
          frameIndex,
          _session.camera.shotLanding,
        ),
    conteCelOf: _session.autoFrame.conteCelFor,
    refusalOf: _refusalOfPicture,
  );

  /// Why the picture of [cel] on [row] of [cut] takes no ink: nothing drawn
  /// into it would show — the row's eye is off, a folder's above it, or the
  /// layer's stood on in the cel, as the canvas says it
  /// (`StrokeRefusal.hidden`) — or it has no cel ([_refusalFor]).
  ///
  /// ↩️The eyes were not asked: the stroke went into the hidden cel, and the
  /// paper said nothing (검증/서피스 2026-12-31).
  String? _refusalOfPicture(Cut cut, Layer row, Frame? cel) =>
      !cut.layers.rowVisible(row) ||
          !_session.standingCelLayers.showsIn(row.id, cel)
      ? AppStrings.of(
          _session.languageSettings.value.programLanguage,
        ).noticeLayerHidden
      : cel == null
      ? _refusalFor(cut.id)
      : null;

  /// Why a cell of [cutId] with no block takes no ink, picture and band
  /// alike: its conte row has no frame there, in the canvas's words for a
  /// press on a cell it may not fill (`EditorCanvasArea._drawRefusalFor`).
  /// Null while the canvas's 「프레임 자동 생성」 is on and the stroke makes
  /// it — and for a cut with no conte row, which is given one whatever that
  /// says ([_lacksItsRow]).
  String? _refusalFor(CutId cutId) =>
      _session.autoFrame.autoCreates ? null : _wordsRefusalFor(cutId);

  /// Why a cell of [cutId] with no block takes no words: whatever 「프레임
  /// 자동 생성」 says, they make no frame to be kept in — but for a cut with
  /// no conte row, which is given one ([_writeWords]).
  String? _wordsRefusalFor(CutId cutId) => _lacksItsRow(cutId)
      ? null
      : _strings.noticeNoFrameHere;

  /// Whether [cutId]'s cut has no conte row: what is drawn, dropped or typed
  /// in its cell makes it one, covered by its first frame
  /// (`AutoFrameForStroke.addConteCel`), in the one undo step.
  ///
  /// 🗣️F-776 (유저 2027-01-01): 「컷 만들고 화면이나 내용쪽 편집하려하면
  /// 콘티레이어 존재하지 않는다하거든? 이런 동작 그냥 콘티레이어 생성하게해서
  /// 자연스럽게 이어지게하고」. ↩️It was said that the cut has none (H51,
  /// 유저 2026-09-30: 「콘티레이어가 없다고」), and nothing was taken.
  bool _lacksItsRow(CutId cutId) => switch (_session.cutById(cutId)) {
    final cut? => storyboardLayerForCut(cut) == null,
    null => false,
  };

  /// Keeps [words] typed in [cell], on the conte row its cut is given where
  /// it has none ([_lacksItsRow]).
  void _writeWords(ContePlacedCell cell, String words) {
    final cutId = CutId(cell.cutId);
    _session.historyManager.runAsOneStep('Edit conte words', () {
      if (_lacksItsRow(cutId)) {
        _session.autoFrame.addConteCel(_session.cutById(cutId)!);
      }
      _session.conteWords.write(
        cutId: cutId,
        cellIndex: cell.cellIndex,
        words: words,
      );
    });
  }

  AppStrings get _strings =>
      AppStrings.of(_session.languageSettings.value.programLanguage);

  /// A piece of a stroke landing makes what it was drawn into, in the
  /// stroke's own undo step: the next cut's slot the cut (H44), a cell with
  /// no block the block — its picture and its band alike (유저 답
  /// conte-drawing-target-Q3 「그림 칸과 같이 (토글을 따른다)」) — and a
  /// block's first handwriting the block's id.
  void _makeWhatTheStrokeLandsIn(SheetWindow window) {
    final inkId = conteInkRowIdOf(window.key);
    if (window is! SheetPictureWindow && inkId == null) {
      return;
    }
    final autoFrame = _session.autoFrame;
    if (_session.cutById(window.key.cutId) == null) {
      autoFrame.addConteCut(window.key.cutId);
    }
    final cut = _session.cutById(window.key.cutId);
    if (cut == null) {
      return;
    }
    autoFrame.addConteCel(cut);
    if (inkId != null) {
      _session.storyboardCursor.writeConteBlockInk(cut.id, inkId);
    }
  }

  /// The name the pen writes a block not yet written on under
  /// (`StoryboardCursor.conteInkIdFor`).
  String _unwrittenInkIdOf(ContePlacedCell cell) => _session.storyboardCursor
      .conteInkIdFor(CutId(cell.cutId), cell.source.startFrame);

  /// Why [cell]'s band takes no ink ([_refusalFor]).
  String? _refusalOfCell(ContePlacedCell cell) =>
      _refusalFor(CutId(cell.cutId));

  /// Why [cell], with no block, takes no words ([_wordsRefusalFor]).
  String? _wordsRefusalOf(ContePlacedCell cell) =>
      _wordsRefusalFor(CutId(cell.cutId));

  /// [pictures]' windows — each of [pages]' own — moved to where their
  /// page lies.
  List<SheetPictureWindow> _pictureWindowsOf(
    List<ConteShownPage> pages,
    List<List<ContePicture>> pictures,
  ) => [
    for (var index = 0; index < pages.length; index += 1)
      for (final picture in pictures[index])
        picture.window.shiftedBy(pages[index].at),
  ];

  /// Whether a mark on [window]'s cel may begin: a picture's is the canvas's
  /// own cel, a band's the sheet's [ink].
  bool _anEditMayBegin(ConteInkController ink, SheetWindow window) =>
      aSheetEditMayBegin(
        context,
        session: _session,
        ink: window.plane is CanvasSize ? widget.pictures! : ink,
        window: window,
      );

  /// The one ink layer over the pages on screen: their bands' windows and
  /// their pictures' windows, each moved to where its page lies.
  Positioned _inkLayer(
    _InkMount ink,
    CanvasViewport viewport,
    (List<ConteShownPage>, ConteSheetSource) printed,
    List<List<ContePicture>> pictures,
  ) {
    return Positioned.fill(
      key: const ValueKey<String>('conte-ink-layer-box'),
      // The tool-state boundary (R18 UI-3) went one step further down (H40
      // ②, 2026-09-24): the overlay no longer rebuilds for the brush at all —
      // its windows read it when a stroke starts.
      child: ConteInkLayer(
        key: const ValueKey<String>('conte-ink-layer'),
        controller: ink.controller,
        pages: ink.pages,
        brushToolState: ink.tool,
        historyManager: _session.historyManager,
        viewport: viewport,
        strokeActive: _strokeHold,
        strokes: _inkStrokes,
        pictures: widget.pictures,
        pictureWindows: _pictureWindowsOf(ink.pages, pictures),
        readsOn: ConteSheetReads(
          _session,
          pages: printed.$1,
          pictures: [for (final page in pictures) ...page],
          cels: widget.pictures,
          source: printed.$2,
          pictureFor: _pictureFor,
          imageFor: widget.imageFor,
          toolInHand: () => ink.tool.value,
          windowsMeeting: _windowsMeeting,
        ).of,
        unwrittenInkIdOf: _unwrittenInkIdOf,
        refusalOf: _refusalOfCell,
        beforeLanding: _makeWhatTheStrokeLandsIn,
        anEditMayBegin: (window) => _anEditMayBegin(ink.controller, window),
        imageFor: widget.imageFor,
        imageRepaint: widget.imageRepaint,
        photoHold: _session.sheetPhotoHold,
      ),
    );
  }
}

/// [project] as it stands once [cut] is made after the last cut of
/// [trackId] — where a new cut at a track's end goes, taking no room from
/// a cut behind it (there is none).
Project _withCutAtTheEnd(Project project, TrackId trackId, Cut cut) =>
    project.copyWith(
      tracks: [
        for (final track in project.tracks)
          if (track.id == trackId)
            track.copyWith(cuts: [...track.cuts, cut])
          else
            track,
      ],
    );

/// Where a page lies, moved onto whole device pixels at [viewport]: the
/// page's printers cut its view on the device grid again, and the ink
/// layer places its windows by this same offset — so the printed page
/// and the pen's windows over it land on the same pixels.
Offset _onDevicePixels(Offset at, CanvasViewport viewport, double ratio) {
  final perUnit = DeviceGrid(viewport.zoom * ratio);
  return Offset(perUnit.nearest(at.dx), perUnit.nearest(at.dy));
}

/// Says when [prints] owes no picture any more: the store is asked once the
/// frame this mounts in has painted, and again once each frame a landing
/// sets off has — a page asks for its prints as it PAINTS, so a stroke no
/// paint has reached yet owes a print nobody has asked for, and a landing
/// empties what was asked until the repaint asks again
/// ([StoryboardThumbnails.pending]).
class _PrintsCaughtUp extends StatefulWidget {
  const _PrintsCaughtUp({required this.prints, required this.onCaughtUp});

  final StoryboardThumbnails prints;
  final VoidCallback onCaughtUp;

  @override
  State<_PrintsCaughtUp> createState() => _PrintsCaughtUpState();
}

class _PrintsCaughtUpState extends State<_PrintsCaughtUp> {
  // Heard once: the conte is made again for each project
  // (`EditorPanelTab.builtFor`), and its store is the project's — a wait
  // never meets another store's landings.
  late final Listenable _landings = widget.prints.landed;

  @override
  void initState() {
    super.initState();
    _landings.addListener(_askOnceItHasPainted);
    _askOnceItHasPainted();
  }

  @override
  void dispose() {
    _landings.removeListener(_askOnceItHasPainted);
    super.dispose();
  }

  void _askOnceItHasPainted() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.prints.pending()) {
        widget.onCaughtUp();
      }
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
