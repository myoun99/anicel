import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/app_input_settings.dart' show CanvasTouchDragAction;
import '../../models/canvas_point.dart';
import '../../models/canvas_size.dart';
import '../../models/canvas_viewport.dart';
import '../../services/cache_invalidation_executor.dart';
import '../../services/canvas_color_sampler.dart'
    show CanvasColourSamplerOpener;
import '../../services/canvas_read_source.dart';
import '../../services/canvas_selection.dart' show SelectionMaskOptions;
import '../../services/canvas_selection_region.dart';
import '../../services/cut_piece_slot.dart';
import '../../services/history_manager.dart';
import '../../services/last_stroke_slot.dart';
import '../canvas/picture_up_view.dart' show PaperViews, PaperWithItsPictures;
import '../canvas/viewport_canvas_transform.dart';
import '../dialogs/app_progress_dialog.dart' show AppWaitWindow;
import '../dialogs/behind_the_wait_window.dart'
    show takeBehindTheWaitWindow, workAheadBehindTheWaitWindow;
import '../effective_device_pixel_ratio.dart';
import '../sheet/sheet_shape_targets.dart';
import '../sheet/unread_sheet_ink.dart';
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../shortcuts/editor_shortcut_scope.dart' show editorActionLabel;
import '../text/app_strings.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/icon_while_on.dart';
import '../widgets/panel_flyout.dart' show PanelFlyoutEntry;
import 'brush_canvas_panel.dart';
import 'brush_tool_state.dart';
import 'canvas_selection_commands.dart';
import 'cel_text_commands.dart';
import 'cut_into_the_hand.dart';
import 'selection_in_hand.dart';
import 'temporary_tool.dart' show ToolHoldMemory;
import 'text_tool_options.dart';
import 'transform_tool_options.dart';
import 'canvas_book.dart';
import 'tool_glyph.dart' show HeldToolGlyph;
import '../sheet/sheet_windows.dart' show sheetUnitsView;

/// A PAPER panel: [BrushCanvasPanel] as the sheets mount it — no editing
/// coordinator, no frame keys, a host-local invalidation sink, a view that
/// never rotates, and a viewport snapped ONCE before any stratum reads it.
///
/// ONE recipe for the four sheet panels (the timesheet's sheet and gap
/// panels, the conte, the cut envelope), which each typed it out and each
/// carried the P8 decision below. What differs are values: the paper's
/// size, the bars' contents, the fit rect, the stroke gate, and the
/// [content] Stack a host lays over the snapped view.
///
/// 🚨★★★THE CANVAS IS THE PAPER'S PIXELS; THE SHEET SPEAKS ITS OWN UNITS
/// (F-294, 유저 2026-10-05: 「타임시트 용지패널 용지크기 너무 작음」 · 「이런
/// 패널들은 사이즈 생각할때 dpi를 기준으로 생각할거야」). A sheet is laid in
/// units of its own — the timesheet's rows, the conte's points — and its
/// paper is a size in PIXELS (`SheetPaper`); [paperScale] is the pixels a
/// unit takes. Everything a host hands in is in its units, and this is the
/// ONE place they become pixels: the canvas the panel shows, where its view
/// stops, what Fit frames, where a turn of the book goes. The view the panel
/// keeps is in pixels — 100% is a pixel of the paper to a pixel of the
/// screen, as on the drawing canvas — and [content] is handed that view as
/// its units read it ([sheetUnitsView]), so no painter, ink window or
/// editor over the sheet knows the paper has a resolution at all.
///
/// ↩️The canvas WAS the sheet's units, one for one: a conte page was a
/// canvas 595 pixels across and a timesheet 1096, and the handwriting kept a
/// pixel a unit was as coarse as that.
///
/// 🚨★★★SNAPPED ONCE, HERE (P8, 유저 답 `host` 2026-08-28).
///
/// The paper below and the ink windows above BOTH derive from
/// this. A painter that snapped for itself and an ink window
/// that snapped for itself would land on the same device grid
/// from different starting values — `round(pan) + zoom*left`
/// versus `round(pan + zoom*left)` — and part company by up to a
/// whole device pixel at fractional pans, which reads as the ink
/// jumping off the box the moment the pen lifts. One value
/// cannot drift from itself.
///
/// Snapped AS THE SHEET'S UNITS READ IT: every painter over the sheet takes
/// the view through `applyViewportTransform`, whose own snap must find
/// nothing left to move — and the phase it snaps to is read off the zoom it
/// is handed.
class SheetCanvasPanel extends StatefulWidget {
  const SheetCanvasPanel({
    super.key,
    required this.cacheInvalidationSink,
    required this.sheetSize,
    this.paperScale = 1,
    required this.viewport,
    this.viewportController,
    this.onViewportChanged,
    this.bottomBarLeading = const <Widget>[],
    this.bottomBarSettings = const <PanelFlyoutEntry>[],
    this.transport,
    this.bottomBarHostToken,
    this.fitFocusRect,
    this.unframedFit,
    this.documentName,
    this.documentAbsent = false,
    this.oneToOneOnPill = false,
    required this.viewLimit,
    this.book,
    this.strokeHold,
    this.brushSwitch,
    required this.drawingOn,
    required this.unreadInk,
    this.brushToolState,
    this.colorBackground,
    this.toolHold,
    this.lastStroke,
    this.eyedropper,
    this.cutPieceSlot,
    this.hands,
    this.historyManager,
    required this.content,
  });

  final CacheInvalidationSink cacheInvalidationSink;

  /// The sheet's whole document — its paper and the margin round it — in
  /// the sheet's own units.
  final Size sheetSize;

  /// The paper's pixels a unit of the sheet takes (F-294). One where the
  /// sheet is laid straight in its paper's pixels — the cut envelope's
  /// form, ruled onto whatever paper it is given.
  final double paperScale;

  /// The view, in the PAPER'S PIXELS — as [viewportController] holds it and
  /// [onViewportChanged] reports it.
  final CanvasViewport? viewport;
  final ValueNotifier<CanvasViewport?>? viewportController;
  final ValueChanged<CanvasViewport>? onViewportChanged;
  final List<Widget> bottomBarLeading;

  /// The sheet's own entries in the panel's settings list
  /// ([BrushCanvasPanel.bottomBarSettings]) — what the host carries in
  /// [bottomBarHostToken] too, or the memoised bar keeps the old ones.
  final List<PanelFlyoutEntry> bottomBarSettings;

  /// The band under the sheet — its page turner
  /// ([CanvasTransportBand.ofPages]), its place kept and empty under a
  /// sheet of one page ([BrushCanvasPanel.transport]).
  final CanvasTransportBand? transport;
  final Object? bottomBarHostToken;
  final Rect? fitFocusRect;

  /// What a view nobody has framed yet is fitted to
  /// ([BrushCanvasPanel.unframedFit]) — the conte's page in its book.
  final Rect? unframedFit;

  /// The FILE the sheet is written to, and whether it is not
  /// ([BrushCanvasPanel.documentName]), with the file's 1:1 on the pill
  /// ([BrushCanvasPanel.oneToOneOnPill]): a sheet's page in the export
  /// window is the file it writes (I-127). A paper panel shows no file, so
  /// it hands none.
  final String? documentName;
  final bool documentAbsent;
  final bool oneToOneOnPill;

  /// The sheet's paper, where the view stops ([BrushCanvasPanel.viewLimit],
  /// F-201). ⚠️Required, so a sheet cannot forget to say it: null only
  /// for a panel with no paper on it — the timesheet's no-cut gap.
  final Rect? viewLimit;

  /// The sheet's pages and the page its reader is on
  /// ([BrushCanvasPanel.book], F-201).
  final CanvasBook? book;

  /// The sheet's live-stroke hold, raised by its ink windows. The panel
  /// holds navigation on it while [drawingOn], and lets it go when drawing
  /// turns off under the pen.
  final SheetStrokeHold? strokeHold;

  /// Whether this sheet's DRAWING is on — its ink windows are mounted — and,
  /// with the tool in hand ([brushToolState]), the sheet's answer to
  /// [BrushCanvasPanel.runsTheSelectedTool] (F-80).
  ///
  /// ⛔Asked separately from [strokeHold] on purpose. That one says a stroke
  /// is LIVE right now, and reading its NULLNESS as 「this sheet takes no
  /// tool」 made one flag answer two questions (유저 2026-09-16: 「법
  /// 통일할수있을거같은데」).
  final bool drawingOn;

  /// The tool in hand — the workspace's, as the sheet's ink windows hear it.
  ///
  /// 🗣️F-420 (유저 2026-10-20): 「캔버스 베이스패널에서 브러시허용일때,
  /// 도형도구 선택되있는데 브러시가 그려짐. 선택한 도구가 작동하게하도록」 —
  /// F-80's law, a tool at a time: 「작동가능한거면 해당 도구 작동시키고,
  /// 불가능하면 팬」. While [drawingOn], a tool the sheet runs
  /// ([sheetRunsTool]) is the panel's, as the canvas runs it; under any
  /// other the sheet is the viewer, and a press moves it. ↩️The panel was
  /// handed no tool at all and ran the brush's defaults, and the windows
  /// laid the brush's stroke under whatever was in hand.
  final ValueListenable<BrushToolState>? brushToolState;

  /// The ink the sheet shows, whose cels that would not read its warning
  /// tells ([UnreadInkWarning]); null for a sheet with none.
  final SheetInkShownNow? unreadInk;

  /// Pass-through — see [BrushCanvasPanel.colorBackground]: a sheet's
  /// window is drawn in as the canvas is (F-420), with the same colours.
  final ValueListenable<int>? colorBackground;

  /// Pass-through — see [BrushCanvasPanel.toolHold]: a tool held over the
  /// tool in hand is no tool put down on the sheet either.
  final ToolHoldMemory? toolHold;

  /// The app's last drawing action, told of the strokes drawn here
  /// ([SheetShapeScope.lastStroke]).
  final LastStrokeSlot? lastStroke;

  /// How this sheet's colours are taken — null takes none.
  final SheetEyedropper? eyedropper;

  /// The piece in the cut tool's hand — the app's one, which the stamp lays
  /// here as on the canvas and a cut here fills. Null offers neither.
  final CutPieceSlot? cutPieceSlot;

  /// What the text tool sets a text here with, and the select and move
  /// tools select and transform with — the app's; null offers none of them.
  final SheetHands? hands;

  /// The history what the tools land here goes into — null on a sheet that
  /// is only looked at.
  final HistoryManager? historyManager;

  /// THE SHEET'S BRUSH SWITCH — 「브러시 허용」, at the head of the bar: whether
  /// the brush draws on this sheet (유저 2026-09-25: 「잉크 허용이아니라
  /// 직관적으로 브러시 허용으로 바꾸고, 버튼 법 통일하고, 기본값 off로」).
  ///
  /// ↩️Each sheet host built its own copy of this button — two with English
  /// words pinned in code, one icon for on and another for off (selection
  /// is COLOUR alone here), and the timesheet alone started on. One button
  /// now, one word, and every sheet starts with it off.
  ///
  /// [keyPrefix] names the sheet it sits on (`timesheet`, `conte`,
  /// `envelope`). Null shows no switch — a host with no way to flip it; a
  /// null [onChanged] stands it off in its place ([sheetBrushSwitch]).
  final ({bool allowed, ValueChanged<bool>? onChanged, String keyPrefix})?
  brushSwitch;

  /// The sheet's strata, laid over the SNAPPED viewport — the view as the
  /// sheet's units read it: as it is, and as the pictures laid on the paper
  /// stand at it, which what is drawn on the paper takes ([PaperViews]).
  final Widget Function(BuildContext context, PaperViews views) content;

  @override
  State<SheetCanvasPanel> createState() => _SheetCanvasPanelState();
}

class _SheetCanvasPanelState extends State<SheetCanvasPanel> {
  /// What takes a shape here — the sheet's ink layer says (F-420).
  final SheetShapeTargets _shapes = SheetShapeTargets();

  /// The channel the shapes' drags run on, a polygon's vertices kept there
  /// (F-380).
  final CanvasSelectionCommands _selection = CanvasSelectionCommands();

  /// The warning of the sheet's ink that would not read.
  final UnreadInkWarning _unreadInk = UnreadInkWarning();

  /// Whether this sheet runs the tool in hand: its drawing on, and the
  /// tool one it runs (F-80 · F-420) with all it needs handed in. Otherwise
  /// nothing here can act, so the panel makes a plain primary press pan —
  /// one that no control on the sheet has taken (a timesheet head cell, a
  /// conte cell) — and one finger pans as the viewer does (I-14), under no
  /// tool's cursor (the viewer's: a tip over what it cannot draw on is a
  /// false affordance).
  bool get _runsNow {
    final tool = widget.brushToolState?.value.tool;
    return widget.drawingOn &&
        tool != null &&
        sheetRunsTool(
          tool,
          holdsPieces: widget.cutPieceSlot != null,
          holdsHands: widget.hands != null,
          readsColours: widget.eyedropper != null,
        );
  }

  /// [_runsNow] as last built.
  late bool _runs = _runsNow;

  /// The panel is built again when what it builds from the tool changes,
  /// and for nothing else of the brush (H40 ②: a brush change rebuilds no
  /// sheet). ↩️It asked whether the tool alone was one a sheet runs, so a
  /// tool change under a sheet whose drawing is off — the brush switch's
  /// default — built the panel again for the same answer, and the dock
  /// around it let its image go: ALT's eyedropper did it twice a press
  /// (a-tool-change-lets-the-sheet-panels-dock-image-go, 11-22).
  void _hearTool() {
    if (_runsNow != _runs) {
      setState(() => _runs = _runsNow);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.brushToolState?.addListener(_hearTool);
    _joined = widget.hands?.selection?..join(_selection);
    _shapes.landsText = () => widget.hands?.text?.landForASave().coming;
    _shapes.paperScale = widget.paperScale;
  }

  /// The app's selection in hand this sheet's joined.
  SelectionInHand? _joined;

  @override
  void didUpdateWidget(covariant SheetCanvasPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.brushToolState, widget.brushToolState)) {
      oldWidget.brushToolState?.removeListener(_hearTool);
      widget.brushToolState?.addListener(_hearTool);
    }
    _shapes.paperScale = widget.paperScale;
    _runs = _runsNow;
    // Drawing going off unmounts the ink windows — the pen that was down on
    // one will never be lifted there.
    if (oldWidget.drawingOn && !widget.drawingOn) {
      oldWidget.strokeHold?.releaseAfterFrame();
    }
  }

  @override
  void dispose() {
    widget.brushToolState?.removeListener(_hearTool);
    _unreadInk.dispose();
    _joined?.leave(_selection);
    _selection.dispose();
    super.dispose();
  }

  /// The cut tool's [outline], drawn on the paper's pixels, cut from what
  /// the sheet shows or from its ink ([SheetInkMarks.cutOf]).
  void _cut(CanvasSelectionRegion outline, CanvasPoint begunAt) {
    final slot = widget.cutPieceSlot;
    if (slot == null) {
      return;
    }
    final scale = widget.paperScale;
    final cut = _shapes.cutOf(
      outline.mapped((at) => CanvasPoint(x: at.x / scale, y: at.y / scale)),
      begunAt: Offset(begunAt.x, begunAt.y) / scale,
      hand: slot.hold,
    );
    if (cut == null) {
      cutIntoTheHand(null, slot.hold);
      return;
    }
    final window = AppWaitWindow.working(
      editorActionLabel(EditorActionIds.toolCut),
    );
    unawaited(
      widget.brushToolState?.value.cutSource == CanvasReadSource.display
          ? workAheadBehindTheWaitWindow(
              context,
              cut.step,
              window: window,
              ahead: cut.ahead,
            )
          : takeBehindTheWaitWindow(
              context,
              (ahead: cut.ahead, step: cut.step),
              window: window,
              blocks: cut.reads,
            ),
    );
  }

  /// The eyedropper's reading of the sheet, by the source it is set to as
  /// it is opened.
  CanvasColourSamplerOpener? get _coloursOpen => switch (widget.eyedropper) {
    final eyedropper? => () {
      final source = eyedropper.source();
      return (point, _) => _shapes.colourAt(
        Offset(point.x, point.y) / widget.paperScale,
        source,
      );
    },
    null => null,
  };

  /// [rect], of the sheet's units, on the paper's pixels.
  Rect? _onPaper(Rect? rect) {
    final scale = widget.paperScale;
    return rect == null
        ? null
        : Rect.fromLTRB(
            rect.left * scale,
            rect.top * scale,
            rect.right * scale,
            rect.bottom * scale,
          );
  }

  /// The paper's pixels the sheet's whole document takes.
  CanvasSize get _canvasSize => CanvasSize(
    width: (widget.sheetSize.width * widget.paperScale).ceil(),
    height: (widget.sheetSize.height * widget.paperScale).ceil(),
  );

  /// The sheet's book, its pages on the paper's pixels — the reader's page
  /// is the host's own notifier still.
  CanvasBook? get _bookOnPaper {
    final book = widget.book;
    return book == null
        ? null
        : CanvasBook(
            pages: book.pages.scaledBy(widget.paperScale),
            reading: book.reading,
            followed: book.followed,
          );
  }

  /// The head of the bar: the brush switch, then the host's own commands.
  List<Widget> get _barLeading {
    final brush = widget.brushSwitch;
    return [
      if (brush != null)
        sheetBrushSwitch(
          allowed: brush.allowed,
          onChanged: brush.onChanged,
          keyPrefix: brush.keyPrefix,
        ),
      ...widget.bottomBarLeading,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final widget = this.widget;
    final runs = _runs;
    _unreadInk.show(widget.unreadInk);
    return BrushCanvasPanel(
      coordinator: null,
      availableFrameKeys: const [],
      cacheInvalidationSink: widget.cacheInvalidationSink,
      canvasSize: _canvasSize,
      viewport: widget.viewport,
      viewportController: widget.viewportController,
      onViewportChanged: widget.onViewportChanged,
      // The sheet's ink/header overlays speak zoom/pan only — the paper
      // never rotates (the timesheet's rule; P8 is the drawing canvas's).
      allowViewRotation: false,
      // F-179 · F-272: a sheet is a printed page — no pasteboard, on black.
      canvasBase: true,
      // 🗣️I-218: the vertical bar alone, the whole edge long.
      panbars: CanvasPanbars.tall,
      bottomBarLeading: _barLeading,
      bottomBarSettings: widget.bottomBarSettings,
      transport: widget.transport,
      // The switch is built HERE, so its state joins the host's token here —
      // a host that forgot it would get a switch the memo serves stale.
      // Null stays null: that asks for a bar rebuilt every time.
      bottomBarHostToken: widget.bottomBarHostToken == null
          ? null
          : (widget.bottomBarHostToken, widget.brushSwitch?.allowed),
      fitFocusRect: _onPaper(widget.fitFocusRect),
      unframedFit: _onPaper(widget.unframedFit),
      documentName: widget.documentName,
      documentAbsent: widget.documentAbsent,
      warning: _unreadInk.pill,
      oneToOneOnPill: widget.oneToOneOnPill,
      viewLimit: _onPaper(widget.viewLimit),
      book: _bookOnPaper,
      contentStrokeActive: widget.drawingOn ? widget.strokeHold : null,
      brushToolState: runs ? widget.brushToolState : null,
      colorBackground: widget.colorBackground,
      toolHold: widget.toolHold,
      oneFingerAction: runs ? null : CanvasTouchDragAction.navigate,
      runsTheSelectedTool: runs,
      toolCursorsEnabled: runs,
      contentMarks: _shapes,
      contentIs: widget.unreadInk?.of,
      transformCelsUnderfootChanges: widget.unreadInk?.turned,
      contentTakesPressAt: _shapes.takesPressAt,
      openColourSampler: _coloursOpen,
      coloursComing: () => _shapes.coloursComing,
      onEyedropperPick: widget.eyedropper?.pick,
      cutPieceSlot: widget.cutPieceSlot,
      onCutContent: _cut,
      textCommands: widget.hands?.text,
      textToolOptions: widget.hands?.textOptions,
      transformOptions: widget.hands?.transformOptions,
      onSelectionMaskOptionsChanged: widget.hands?.onMaskOptionsChanged,
      historyManager: widget.historyManager,
      selectionCommands: _selection,
      contentOverride: _paper,
    );
  }

  /// The panel's content: the sheet's paper with its pictures, seen as the
  /// panel's [paperView] sees it, in the sheet's units, under the shapes'
  /// targets.
  Widget _paper(BuildContext context, CanvasViewport paperView) =>
      SheetShapeScope(
        targets: _shapes,
        lastStroke: widget.lastStroke,
        child: PaperWithItsPictures(
          view: renderSnappedViewport(
            sheetUnitsView(paperView, widget.paperScale),
            EffectiveDevicePixelRatio.of(context),
          ),
          builder: widget.content,
        ),
      );
}

/// THE BRUSH SWITCH — 「브러시 허용」 ([SheetCanvasPanel.brushSwitch]): one
/// button, one word, on every panel that writes on what it shows — the
/// sheets and the viewers (I-114: 「다른 캔버스 베이스패널의 브러시
/// 허용이랑 똑같은」). Null [onChanged] stands it off: a viewer showing a
/// file it cannot write on keeps its place on the bar.
Widget sheetBrushSwitch({
  required bool allowed,
  required ValueChanged<bool>? onChanged,
  required String keyPrefix,
}) => AppIconButton(
  keyValue: '$keyPrefix-brush-toggle-button',
  tooltip: AppText.strings.sheetBrushAllow,
  icon: HeldToolGlyph(
    Icon(iconWhileOn(Icons.brush_outlined, on: allowed)),
  ),
  isSelected: allowed,
  size: AppIconButtonSize.strip,
  onPressed: onChanged == null ? null : () => onChanged(!allowed),
);

/// Whether a sheet runs [tool] (F-420) — on its ink, as the canvas runs it
/// on a cel: the painting tools and the bucket in its windows
/// ([canvasToolPaints]), the shape tool and the fill's own shapes through
/// the canvas's own drag, as the cut's outline, the eyedropper and the stamp
/// through its tap, and the select and move tools on the channel of its own
/// ([SelectionInHand]).
/// Every other tool has nothing on a sheet to act on, and a press under it
/// moves the sheet (F-80) — as one does whose hold the host was not handed:
/// the piece in the cut tool's hand, the app's [SheetHands], where a colour
/// taken goes.
bool sheetRunsTool(
  CanvasTool tool, {
  required bool holdsPieces,
  required bool holdsHands,
  required bool readsColours,
}) => switch (tool) {
  CanvasTool.cut || CanvasTool.cutStamp => holdsPieces,
  CanvasTool.text || CanvasTool.select || CanvasTool.move => holdsHands,
  CanvasTool.eyedropper => readsColours,
  _ => inkTakesTool(tool) || canvasToolFills(tool),
};

/// Whether [tool] marks ink with nothing handed to it but the ink — all a
/// viewer's page runs, whose panel is handed neither the app's hands nor
/// what a sheet prints.
bool inkTakesTool(CanvasTool tool) =>
    canvasToolPaints(tool) || canvasToolDrawsShapes(tool);

/// The tools that hold something as the app has them: the channel its text
/// verbs reach and what the next text starts as, the selection its verbs
/// reach, how a transform turns the pixels, and where the softness of a
/// selection is written.
typedef SheetHands = ({
  CelTextCommands? text,
  ValueNotifier<TextToolOptions> textOptions,
  SelectionInHand? selection,
  ValueNotifier<TransformToolOptions> transformOptions,
  ValueChanged<SelectionMaskOptions> onMaskOptionsChanged,
});

/// How a colour is taken off a panel that is no canvas: what its eyedropper
/// reads by now, and where the colour goes.
typedef SheetEyedropper = ({
  CanvasReadSource Function() source,
  ValueChanged<int> pick,
});

/// A sheet's LIVE-STROKE HOLD: raised while the pen is down on the sheet's
/// ink. The panel holds navigation on it, and [brushInput] carries it to the
/// session's brush-input hold — the one a canvas stroke raises, which defers
/// seeks and cut switches under the pen (R15-⑤) and keeps the prerender
/// warmer off the frame.
///
/// ↩️ONE for the three sheets. The timesheet and the conte each typed this
/// out — the notifier, the warm-hold listener, the let-go when the brush
/// went off, the let-go on teardown — and the envelope kept the bare
/// notifier and did none of it, so a stroke on a 봉투 neither deferred a cut
/// switch nor held the warmer.
class SheetStrokeHold extends ValueNotifier<bool> {
  SheetStrokeHold({required ValueChanged<bool> brushInput})
    : _brushInput = brushInput,
      super(false) {
    addListener(_tellBrushInput);
  }

  final ValueChanged<bool> _brushInput;
  bool _disposed = false;

  void _tellBrushInput() => _brushInput(value);

  /// Lets go of a stroke whose ink window is gone.
  ///
  /// 🚨AFTER the frame. The sheet learns its drawing went off in the middle
  /// of a build, and this hold's listeners reach widgets outside that build
  /// — the brush-input hold bumps the timeline's cel tint, whose toolbar
  /// rebuilds on it. Letting go right there is the 「setState during build」
  /// red screen R13-4 met when the canvas view did the same.
  void releaseAfterFrame() {
    if (!value) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed) {
        value = false;
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    // Never leak an open brush-input hold through a mid-stroke teardown.
    if (value) {
      _brushInput(false);
    }
    super.dispose();
  }
}
