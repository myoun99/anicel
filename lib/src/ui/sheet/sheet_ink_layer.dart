import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../models/bitmap_surface.dart';
import '../../models/canvas_viewport.dart';
import '../../models/cel_photo.dart';
import '../../models/brush_edit_session_state.dart';
import '../../services/brush_stroke_commit_data.dart';
import '../../services/canvas_flood_fill.dart';
import '../../services/canvas_read_source.dart';
import '../../services/guide_stroke_input.dart' show ShiftLine;
import '../../services/canvas_selection_paint_clip.dart';
import '../../services/canvas_selection_region.dart';
import '../../services/canvas_selection_shape.dart';
import '../../services/selection_clip.dart';
import '../../services/commands/brush_stroke_history_command.dart';
import '../../services/history_manager.dart';
import '../brush/brush_tool_state.dart';
import '../canvas/active_stroke_overlay.dart';
import '../canvas/bitmap_surface_painter.dart';
import '../canvas/canvas_press.dart'
    show canvasPenTailAction, canvasPressDraws;
import '../canvas/canvas_touch_contacts.dart' show CanvasTouchContacts;
import '../canvas/content_gradient_scope.dart';
import '../canvas/draw_through_transform.dart';
import '../canvas/interactive_brush_edit_canvas_view.dart';
import '../canvas/shape_show.dart';
import '../canvas/text/cel_text_tool.dart' show CelTextCel;
import '../canvas/picture_up_view.dart' show PaperViews;
import '../canvas/stroke_in_flight.dart';
import '../effective_device_pixel_ratio.dart';
import '../playback/frame_picture_view.dart'
    show LiveCelScreen, PaperUnderInk, PaperUnderInkBoundary;
import '../session/sheet_photo_hold.dart';
import '../sheet_painting.dart' show SheetDeviceGrid;
import '../widgets/cursor_notice.dart' show cursorNotices;
import '../widgets/followed.dart';
import 'sheet_fill.dart';
import 'sheet_image_cache.dart' show SheetImageLookup;
import 'sheet_ink_marks.dart';
import 'sheet_marks_seat.dart';
import 'sheet_ink_strokes.dart';
import 'sheet_photo_boxes.dart';
import 'sheet_photos.dart' show SheetPhotosPainter;
import 'sheet_last_stroke.dart';
import 'sheet_reads.dart';
import 'sheet_shape_targets.dart';
import 'sheet_stroke_across.dart';
import 'sheet_view_hands.dart';
import 'sheet_windows.dart';

/// 🚨★★★A SHEET'S INK AS IT SHOWS, THE BRUSH ON OR OFF (F-215, 유저
/// 2026-10-01: 「허용 on하면 칸 잉크는 선명해지고 살짝오른쪽이동 … 대체
/// 왜?」): every ink window's photos and its cel shown by the engine on a
/// screen of its own ([LiveCelScreen]) — the stroke in flight with it —
/// cut where the window shows its own ([sheetInkWindowsShown]), on the
/// screen's grid (F-216). The switch mounts the views that take strokes
/// over it ([SheetInkLayer]) and moves no pixel of it: one widget shows
/// the ink both ways, in one place.
///
/// ↩️The page's painter printed the ink with the brush off
/// (`printSheetInkAsLive`) and each window's brush view painted it with
/// the brush on, the two kept alike by drawing through one painter — each
/// tile a picture made on this thread, which for a tile the engine keeps
/// was its pixels read back, premultiplied and uploaded again (board
/// the-screen-premultiplies-ram-tiles-to-show-them).
///
/// A picture's cel is not shown here: its cut's composite shows it.
class SheetInkScreens extends StatefulWidget {
  const SheetInkScreens({
    super.key,
    required this.windows,
    required this.keyPrefix,
    required this.views,
    required this.surfaceOf,
    required this.strokes,
    required this.inkChanges,
    this.above = const [],
    this.imageFor,
    this.imageRepaint,
    this.photoHold,
    this.paper,
    this.drawnOn = false,
  });

  /// The sheet as printed, laid under all of it — none where the ink lies on
  /// what is no paper of a sheet's (a viewer's page).
  final Widget? paper;

  /// Whether the pen draws on the sheet now: its ink, with [paper] under it,
  /// may be seen beneath the window then ([PaperUnderInk]).
  final bool drawnOn;

  /// The sheet's windows, bottom of the stack first.
  final List<SheetWindow> windows;

  /// Widget-key prefix — `timesheet`, `conte`, `envelope`.
  final String keyPrefix;

  /// The paper's views ([PaperWithItsPictures]): each window's screen is
  /// laid and drawn through the view as it is, and cut where the screens
  /// stand — the view the sheet painter takes.
  final PaperViews views;

  /// The surface [window] shows — the cel the brush draws on while it is
  /// on — or null where it has no ink to show.
  final BitmapSurface? Function(SheetWindow window) surfaceOf;

  final SheetInkStrokes strokes;

  /// What says the windows' surfaces moved ([SheetInkLayer.inkChanges]).
  final Listenable inkChanges;

  /// What stands over every window, which each yields to (F-216).
  final List<SheetInkAbove> above;

  /// The pool files the photos are drawn from (I-97), and what says one
  /// has landed.
  final SheetImageLookup? imageFor;
  final Listenable? imageRepaint;

  /// The hand on the sheet's photos — a photo it holds is shown where it
  /// has it, before it lands.
  final SheetPhotoHold? photoHold;

  @override
  State<SheetInkScreens> createState() => _SheetInkScreensState();
}

class _SheetInkScreensState extends State<SheetInkScreens> {
  /// Each window's cel as its screen shows it, by window — the painter
  /// kept while it paints what it was made of ([SheetInkStrokes.paintedOn]):
  /// one handed anew is a frame stood anew on its screen.
  final Map<String, BitmapSurfacePainter> _painters = {};

  /// What lies under the ink: the sheet's paper and its photos.
  final PaperUnderInk _under = PaperUnderInk();

  @override
  void dispose() {
    _under.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => ListenableBuilder(
      listenable: Listenable.merge([
        widget.inkChanges,
        widget.strokes.heldMoved,
      ]),
      builder: (context, _) => _screens(context, box.biggest),
    ),
  );

  /// The screens of the windows over a panel of [panel] — only those near
  /// enough to it to be seen ([LiveCelScreen.meets]): each laid where the
  /// view as it is puts it, and cut, its photos with it, where the paper's
  /// pictures stand ([PaperViews]).
  Widget _screens(BuildContext context, Size panel) {
    final ratio = EffectiveDevicePixelRatio.of(context);
    final (:live, :shown) = widget.views;
    List<SheetInkShown> through(CanvasViewport view) => sheetInkWindowsShown(
      widget.windows,
      widget.above,
      SheetDeviceGrid.through(view, ratio),
      view,
    );
    final laid = through(live);
    final standing = shown == live ? laid : through(shown);
    final showing = <String>{};
    final photos = <Widget>[];
    final inks = <Widget>[];
    void lay(SheetInkWindow window, int index, BitmapSurface surface, Rect at) {
      Widget framed(String what, Widget child) => Positioned.fill(
        key: ValueKey<String>('${widget.keyPrefix}-$what-shown-${window.id}'),
        child: _InkWindowFrame(
          shows: standing[index].shows,
          owns: _ownsNoPress,
          yieldsTo: standing[index].yieldsTo,
          child: child,
        ),
      );
      photos.add(framed('photos', _photosOf(window, surface, shown)));
      inks.add(
        framed(
          'ink',
          Stack(
            fit: StackFit.expand,
            children: [
              _inkOf(window, surface, (shows: at, panel: panel), showing),
            ],
          ),
        ),
      );
    }

    for (final (index, (:window, :shows, yieldsTo: _)) in laid.indexed) {
      if (window is SheetInkWindow && LiveCelScreen.meets(shows, panel, ratio)) {
        if (widget.surfaceOf(window) case final surface?) {
          lay(window, index, surface, shows);
        }
      }
    }
    _painters.removeWhere((id, _) => !showing.contains(id));
    return _laidUp(photos, inks);
  }

  /// The sheet: every photo under every ink (I-97), as no window shows
  /// where another does ([sheetInkWindowsShown]).
  Widget _laidUp(List<Widget> photos, List<Widget> inks) => IgnorePointer(
    child: Stack(
      children: [
        Positioned.fill(
          child: PaperUnderInkBoundary(
            paper: _under,
            child: Stack(
              fit: StackFit.expand,
              children: [?widget.paper, ...photos],
            ),
          ),
        ),
        ...inks,
      ],
    ),
  );

  /// Whether [window]'s ink may be seen beneath the window, with what lies
  /// under it in its frames ([PaperUnderInk]) — which a picture composited
  /// live is not in: Flutter gives no picture of a texture.
  bool _mayBeSeenBeneath(SheetWindow window) =>
      widget.paper != null &&
      widget.drawnOn &&
      !widget.above.any(
        (upper) =>
            upper.isUnderToo && upper.rect.overlaps(window.documentRect),
      );

  /// [window]'s photos as they stand on [surface] — or on the surface it
  /// has now — through [shown], the view the paper's pictures stand at, on
  /// a boundary of their own: a stroke repaints its ink and not them.
  Widget _photosOf(
    SheetInkWindow window,
    BitmapSurface surface,
    CanvasViewport shown,
  ) => RepaintBoundary(
    child: _laidAs(
      window,
      shown,
      _WindowPhotos(
        window: window,
        viewport: shown,
        photosOf: () => (widget.surfaceOf(window) ?? surface).photos,
        files: (
          hold: widget.photoHold,
          imageFor: widget.imageFor,
          imageRepaint: widget.imageRepaint,
        ),
      ),
    ),
  );

  static bool _ownsNoPress(Offset position) => false;

  /// [window]'s cel on [surface], shown by the engine on a screen whose box
  /// is where the window shows ([at]'s `shows`) on a panel of `panel` —
  /// through the window's ink viewport moved onto that box, its stretch
  /// laid in the cel ([SheetInkWindow.celLaidBy]) — and named [showing].
  ///
  /// ⚠️The box is the window's, on the device grid ([SheetWindow.shownOn]):
  /// laid with the paper, a pan moves it whole pixels and its screen draws
  /// nothing for it, and the cel lands on the pixels the panel's view puts
  /// it on.
  Widget _inkOf(
    SheetInkWindow window,
    BitmapSurface surface,
    ({Rect shows, Size panel}) at,
    Set<String> showing,
  ) {
    final painter = _painters[window.id] = widget.strokes.paintedOn(
      window,
      surface,
      kept: _painters[window.id],
    );
    showing.add(window.id);
    final (:shows, :panel) = at;
    return Positioned.fromRect(
      rect: shows,
      child: LiveCelScreen(
        cel: window.key,
        painter: painter,
        viewport: window
            .inkViewport(widget.views.live)
            .translated(dx: -shows.left, dy: -shows.top),
        placement: window.celLaidBy,
        piece: window.pixels,
        panel: (-shows.topLeft) & panel,
        paper: _mayBeSeenBeneath(window) ? _under : null,
      ),
    );
  }
}

/// [view] — [window]'s — laid as the window says ([SheetWindow.viewLaidBy])
/// under the panel's [viewport]: the sheet's ink wider than its surface's
/// own shape, a picture's cel where its row's placement puts it. The view
/// draws through its own viewport ([SheetWindow.inkViewport]) and a press
/// reaches it back through the same map, so the brush writes the pixel
/// under the pen — wherever on the panel that pixel's own place is: which
/// presses are the window's is its frame's to say ([_InkWindowFrame.owns]).
Widget _laidAs(SheetWindow window, CanvasViewport viewport, Widget view) =>
    switch (window.viewLaidBy(viewport)) {
      final laid? => DrawThroughTransform(transform: laid, child: view),
      null => view,
    };

/// The hand on a sheet's photos ([SheetPhotoHold]), the pool files they
/// are drawn from (I-97) and what says one of those has landed.
typedef _PhotoFiles = ({
  SheetPhotoHold? hold,
  SheetImageLookup? imageFor,
  Listenable? imageRepaint,
});

/// [window]'s photos (I-97), through its ink viewport over the panel's
/// [viewport]: those [photosOf] reads off its cel — or the one a grab has
/// where it has it, before it lands ([SheetPhotoHold.shownOn]). ONE way
/// for the views' windows ([SheetInkLayer]) and the ink's screens
/// ([SheetInkScreens]).
///
/// ⚠️The cel is read when the hand says something, not when this was last
/// built: a grab let go lands its step and stops showing in the same
/// breath, and a frame that drew what the cel carried before the step is
/// the photo jumping back to where it stood.
class _WindowPhotos extends StatelessWidget {
  const _WindowPhotos({
    required this.window,
    required this.viewport,
    required this.photosOf,
    required this.files,
  });

  final SheetWindow window;
  final CanvasViewport viewport;
  final List<CelPhoto> Function() photosOf;
  final _PhotoFiles files;

  @override
  Widget build(BuildContext context) {
    final inkViewport = window.inkViewport(viewport);
    final ratio = EffectiveDevicePixelRatio.of(context);
    final hold = files.hold;
    return ListenableBuilder(
      listenable: Listenable.merge([hold]),
      builder: (context, _) {
        final photos = photosOf();
        return CustomPaint(
          painter: SheetPhotosPainter(
            photos: hold?.shownOn(window.key, photos) ?? photos,
            viewport: inkViewport,
            devicePixelRatio: ratio,
            imageFor: files.imageFor,
            repaint: files.imageRepaint,
          ),
        );
      },
    );
  }
}

/// The live ink input windows for ONE sheet panel, bottom-of-stack first.
///
/// The caller keeps its own controller and its own plane axis: it answers
/// [sessionStateFor] and [onStrokeCommitted] for a window and this widget
/// asks nothing about what a plane is. That is what let three panels with
/// three different controller shapes mount ink through one widget.
///
/// The window on top where the pen lands hears the stroke, the whole of it
/// ([sheetInkOwnerAt]), and hands it on to every window it runs on into
/// ([SheetStrokeAcross]; [sheetInkRegions] says what each keeps), and the
/// layer takes the press once for them all: with the brush on, what lies
/// under it — the header's editors, the cells' taps — is not reachable
/// (the switch doubles as the edit-mode switch).
class SheetInkLayer extends StatefulWidget {
  const SheetInkLayer({
    super.key,
    required this.windows,
    required this.keyPrefix,
    required this.viewport,
    required this.brushToolState,
    required this.strokeActive,
    required this.history,
    required this.sessionStateFor,
    required this.onStrokeCommitted,
    required this.inkChanges,
    required this.strokes,
    required this.anEditMayBegin,
    this.beforeLanding,
    this.textCelOf,
    this.reads,
    this.imageFor,
    this.imageRepaint,
    this.photoHold,
  });

  final List<SheetWindow> windows;

  /// Widget-key prefix — `timesheet`, `conte`, `envelope`. Each window's
  /// key is `<prefix>-ink-<window id>`, which is what the panels spelled
  /// by hand.
  final String keyPrefix;

  /// The live panel viewport — the same transform the sheet painter takes.
  final CanvasViewport viewport;

  /// The brush in hand — heard, not handed over (H40 ②, 2026-09-24): the
  /// windows read it when a stroke starts, so a brush change rebuilds no
  /// window. The hosts used to rebuild this whole layer on every one.
  final ValueListenable<BrushToolState> brushToolState;

  /// Raised while the pen is down on the sheet, once for the stroke — so
  /// the panel's gesture layer holds navigation exactly as it does for
  /// canvas strokes.
  final ValueNotifier<bool> strokeActive;

  /// Where a stroke's landing becomes ONE step with what was made for it
  /// to land in (the conte's block, its cut — [onStrokeCommitted]'s
  /// caller), and with its landings on the windows it ran on into: the
  /// pen-up folds them — the rail swipe's many-landings-one-undo, said of a
  /// stroke.
  final HistoryGestures history;

  final BrushEditSessionState Function(SheetWindow window) sessionStateFor;

  final void Function(SheetWindow window, BrushStrokeCommitData strokeData)
  onStrokeCommitted;

  /// Told a step is landing on a window's cel, before it does and in the
  /// same step — where what it lands in is made or named (the conte's
  /// block). Null where every cel stands already.
  final ValueChanged<SheetWindow>? beforeLanding;

  /// A window's cel, for a text — null in a host that sets none, and where
  /// its picture would not read.
  final CelTextCel? Function(SheetWindow window)? textCelOf;

  /// Whether a mark on [window]'s cel may begin — asked by a press that
  /// would draw there, a stroke's or a shape's (`aSheetEditMayBegin`). Null
  /// where nothing refuses.
  final bool Function(SheetWindow window)? anEditMayBegin;

  /// What the bucket and the eyedropper read of the sheet — null on one no
  /// tool reads.
  final SheetReads? reads;

  /// What says the surfaces of [windows] moved — a stroke, an undo, a redo,
  /// a restored file ([SheetInkController]).
  ///
  /// 🚨THE LAYER HEARS IT, NOT WHOEVER MOUNTS THE LAYER. A view paints its
  /// surface as it stood when the view was built, so ink that moved under a
  /// layer nobody built again is not on screen. ↩️Each host heard its ink
  /// for that (F-80 ②) and a host that did not — the export window's papers
  /// (실기 I-127, 2026-11-01: 「떼는 순간 미리보기에서 사라집니다. 탭을 다녀오면
  /// 나옵니다」), the viewer — lost a stroke at the pen's lift.
  final Listenable inkChanges;

  /// Each window's live stroke — what its view writes into and the sheet's
  /// ink screens show ([SheetInkScreens]), held above both.
  final SheetInkStrokes strokes;

  /// The pool files a window's photos are drawn from (I-97) — null while
  /// one is still being read, and no photo at all where this is null — and
  /// what says one has landed.
  final SheetImageLookup? imageFor;
  final Listenable? imageRepaint;

  /// The project's hand for the photos on its sheets (I-97): a press of
  /// the tool on one takes it, into the box every box on the canvas wears
  /// ([SheetPhotoBoxes]) — null where nobody holds them, and a photo is
  /// then only drawn.
  final SheetPhotoHold? photoHold;

  @override
  State<SheetInkLayer> createState() => _SheetInkLayerState();
}

class _SheetInkLayerState extends State<SheetInkLayer>
    implements SheetMarksSeat {
  /// What its panel's tools find and mark here.
  late final SheetMarksOnTheInk _marks = SheetMarksOnTheInk(this);

  @override
  RenderBox? get box => switch (mounted ? context.findRenderObject() : null) {
    final RenderBox box when box.hasSize => box,
    _ => null,
  };

  @override
  CanvasViewport get viewport => widget.viewport;

  @override
  BrushToolState get tool => widget.brushToolState.value;

  @override
  SheetReads? get reads => widget.reads;

  @override
  SheetImageLookup? get photoFiles => widget.imageFor;

  @override
  Listenable get inkChanges => widget.inkChanges;

  @override
  CelTextCel? textCelOf(SheetWindow window) => widget.textCelOf?.call(window);

  @override
  void beforeLanding(SheetWindow window) => widget.beforeLanding?.call(window);

  @override
  SheetInkStrokes get strokes => widget.strokes;

  @override
  double get paperScale => _shapeTargets?.paperScale ?? 1;

  @override
  SelectionClip? keepsAt(List<SheetWindow> windows, int index) =>
      _marks.keepsAt(windows, index);

  /// What [window] keeps of a stroke begun on it now — nothing of one
  /// begun outside what is selected.
  SelectionClip _keepsNow(SheetWindow window) =>
      keepsAt(widget.windows, widget.windows.indexOf(window)) ??
      SelectionClip.outline(_nowhere);

  static final _nowhere = CanvasSelectionRegion.shape(
    CanvasSelectionShape.rect(left: 0, top: 0, right: 0, bottom: 0),
  );

  void _tellMarks() => _shapeTargets?.inkMoved();

  /// The windows whose view has the stroke in flight.
  final Set<String> _stroking = <String>{};

  /// The stroke's ONE line, from its first window going down to its last
  /// coming up — what every window it crossed lands into
  /// ([HistoryGestures.open]).
  HistoryLine? _stroke;

  /// What each window's view holds up.
  final SheetViewHands _hands = SheetViewHands();

  /// What a hand holds over the sheet, landed for a save — the stroke in
  /// flight, a fill let go of, the text its panel holds — and what of it is
  /// still worked out.
  Future<void>? _landForASave() {
    final coming = [
      ..._hands.landForASave(),
      ?_shapeTargets?.landsText?.call(),
    ];
    return coming.isEmpty ? null : Future.wait(coming);
  }

  /// The last stroke drawn here, for 확정 to lay again.
  late final SheetLastStroke _last = SheetLastStroke(
    ground: this,
    underWay: () => _stroke != null,
    history: () => widget.history,
    commit: _lay,
  );

  /// Each window's line Shift holds past a stroke ([ShiftLine], I-121) —
  /// its own, as its view draws in its own cel. Each asks whether Shift is
  /// still held as the canvas's does ([CanvasTouchContacts.constrainIsHeld],
  /// F-592), and goes with its window ([_releaseWindowsGone]).
  final Map<String, ShiftLine> _shiftLines = {};

  static ShiftLine _aShiftLine() =>
      ShiftLine(held: CanvasTouchContacts.constrainIsHeld);

  /// Where the sheet's panel asks what takes a shape (F-420).
  SheetShapeTargets? _shapeTargets;

  /// Each window's stroke past itself ([SheetStrokeAcross]), kept while its
  /// view has the hand.
  final Map<String, SheetStrokeAcross> _across = {};

  SheetStrokeAcross _acrossFrom(SheetWindow window) => _across.putIfAbsent(
    window.id,
    () => SheetStrokeAcross(from: window.id, ground: this),
  );

  /// Each window's fill past itself, as [_across] its stroke's.
  final Map<String, SheetFillAcross> _fillsAcross = {};

  SheetFillAcross _fillAcrossFrom(SheetWindow window) =>
      _fillsAcross.putIfAbsent(
        window.id,
        () => SheetFillAcross(from: window.id, seat: this),
      );

  @override
  List<SheetWindow> get fillWindows => _everyWindowOf(widget);

  static List<SheetWindow> _everyWindowOf(SheetInkLayer layer) =>
      layer.reads?.windows() ?? layer.windows;

  @override
  ShapeShow? showOn(SheetWindow window) => _hands.shapeOf(window.id).now;

  @override
  GradientRangeHold? holdOn(SheetWindow window) =>
      _hands.rangeOf(window.id).now;

  @override
  GradientRangeHold? get heldRange => _hands.heldRange;

  @override
  void asOneStep(VoidCallback landings) =>
      widget.history.runAsOneStep(BrushStrokeHistoryCommand.label, landings);

  FloodFillOptions get _fillOptions => tool.fillOptions;

  /// 🗣️유저 2026-12-30 (sheets-ink-takes-the-canvas-tools-Q2): 「그림칸
  /// 안에서 칠하는거랑 밖에서 칠하는건 나누는게 좋을듯」 — one pressed in a
  /// picture stays its canvas's, and one read as the layer stops at every
  /// picture's edge. An outline the hand drew reads nothing: it covers what
  /// it was drawn over, as a stroke does — and so the shape tool's inside.
  @override
  bool fillReaches(SheetWindow window, {required SheetWindow from}) =>
      switch (widget.brushToolState.value.tool) {
        CanvasTool.fillShape || CanvasTool.shape => true,
        CanvasTool.fill =>
          from is SheetInkWindow &&
              (window is SheetInkWindow ||
                  _fillOptions.source == CanvasReadSource.display),
        _ => false,
      };

  @override
  List<SheetWindow> get strokeWindows => widget.windows;

  @override
  BitmapSurface celOf(SheetWindow window) =>
      widget.sessionStateFor(window).canvasState.currentSurface;

  @override
  ActiveStrokeOverlayModel strokeOn(SheetWindow window) =>
      widget.strokes.of(window);

  @override
  bool mayMark(SheetWindow window) =>
      widget.anEditMayBegin?.call(window) ?? true;

  @override
  void refuse(String why) => cursorNotices.show(why);

  /// Whether the bucket pours here, as the windows were last built with it:
  /// the one thing of the brush a window is built from (H40 ②).
  late bool _fills = _fillsNow;

  /// It reads the sheet, so ink over what is not read — a viewer's page —
  /// takes none: its panel moves the page under it (`inkTakesTool`).
  bool get _fillsNow =>
      widget.brushToolState.value.tool == CanvasTool.fill &&
      widget.reads != null;

  void _hearTool() {
    if (widget.brushToolState.value.tool != CanvasTool.eyedropper) {
      _marks.forgetColours();
    }
    if (_fills != _fillsNow) {
      setState(() => _fills = _fillsNow);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.brushToolState.addListener(_hearTool);
    widget.imageRepaint?.addListener(_marks.forgetColours);
    widget.inkChanges.addListener(_tellMarks);
    widget.history.holds(_landForASave);
  }

  @override
  void didUpdateWidget(SheetInkLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _last.windowsMoved(_everyWindowOf(oldWidget));
    if (!identical(oldWidget.history, widget.history)) {
      oldWidget.history.letsGo(_landForASave);
      widget.history.holds(_landForASave);
    }
    if (!identical(oldWidget.inkChanges, widget.inkChanges)) {
      oldWidget.inkChanges.removeListener(_tellMarks);
      widget.inkChanges.addListener(_tellMarks);
    }
    if (!identical(oldWidget.imageRepaint, widget.imageRepaint)) {
      oldWidget.imageRepaint?.removeListener(_marks.forgetColours);
      widget.imageRepaint?.addListener(_marks.forgetColours);
    }
    if (!identical(oldWidget.brushToolState, widget.brushToolState)) {
      oldWidget.brushToolState.removeListener(_hearTool);
      widget.brushToolState.addListener(_hearTool);
      _fills = _fillsNow;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = SheetShapeScope.maybeOf(context);
    _last.slot = scope?.lastStroke;
    _shapeTargets = followed(
      _shapeTargets,
      scope?.targets,
      leaves: (targets) => targets.stopAnswering(_marks),
      joins: (targets) => targets.answerWith(_marks),
    );
  }

  @override
  void dispose() {
    widget.brushToolState.removeListener(_hearTool);
    widget.imageRepaint?.removeListener(_marks.forgetColours);
    widget.inkChanges.removeListener(_tellMarks);
    _shapeTargets?.stopAnswering(_marks);
    widget.strokes.shows(null);
    widget.history.letsGo(_landForASave);
    _last.gone();
    for (final line in _shiftLines.values) {
      line.letGo();
    }
    // ⛔A stroke's line closes on every way out: left open, it would take
    // every step written after it.
    _stroke?.close();
    super.dispose();
  }

  /// Whether the tool in hand marks through the windows' own views — the
  /// painting tools (F-420), the bucket, and whatever holds a range for its
  /// gradient, which the next press drags. Under the shape tool the canvas's
  /// own drag takes the press; under any other the press moves the sheet,
  /// and no window may lay the brush's stroke for a tool that is not the
  /// brush.
  bool get _takesStrokes =>
      canvasToolPaints(widget.brushToolState.value.tool) ||
      _fillsNow ||
      heldRange != null;

  /// The photos' boxes, asked whether a press is theirs.
  final _photoBoxes = GlobalKey();

  /// Whether a press at [global] is a photo's — its boxes' own answer, the
  /// one they give the pointer (I-97-Q3: 「어느 도구든」). A tool's layer
  /// over the sheet stands aside for it, as the brush's view does under
  /// them.
  @override
  bool isAPhotosPress(Offset global) {
    final boxes = _photoBoxes.currentContext?.findRenderObject();
    return boxes is RenderBox &&
        boxes.hasSize &&
        boxes.hitTest(
          BoxHitTestResult(),
          position: boxes.globalToLocal(global),
        );
  }

  /// The panel's gradient line as [window]'s view drags it.
  GradientLine _gradientLineOn(SheetWindow window, ContentGradientScope line) {
    RenderBox box() => context.findRenderObject()! as RenderBox;
    return ContentGradientLine(
      line,
      global: (point) => box().localToGlobal(viewport.shownOf(window, point)),
      onTheCel: (global) =>
          viewport.onTheCelOf(window, box().globalToLocal(global)),
    );
  }

  void _windowStroking(String id, {required bool active}) {
    final wasDown = _stroking.isNotEmpty;
    if (active) {
      _stroking.add(id);
    } else {
      _stroking.remove(id);
    }
    final down = _stroking.isNotEmpty;
    if (down && !wasDown) {
      _stroke = widget.history.open(
        BrushStrokeHistoryCommand.label,
        ofAStroke: true,
      );
    }
    if (!down && wasDown) {
      _stroke?.close();
      _stroke = null;
    }
    widget.strokeActive.value = down;
  }

  /// The stroke [window] took, confined to [keeps] of its surface as it
  /// stands NOW — the canvas selection's funnel — or whole where the window
  /// keeps it all. The last drawing action from here on, as one with what
  /// else lands in its step.
  @override
  void land(
    SheetWindow window,
    SelectionClip keeps,
    BrushStrokeCommitData strokeData,
  ) {
    if (_put(window, keeps, strokeData) case final landed?) {
      _last.landed(window, landed);
    }
  }

  @override
  void put(
    SheetWindow window,
    SelectionClip keeps,
    BrushStrokeCommitData laid,
  ) => _put(window, keeps, laid);

  /// What of [strokeData] landed — null for nothing.
  BrushStrokeCommitData? _put(
    SheetWindow window,
    SelectionClip keeps,
    BrushStrokeCommitData strokeData,
  ) {
    final landed = clipStrokeCommitToSelection(
      strokeData,
      clip: keeps,
      surface: celOf(window),
    );
    if (landed != null) {
      _lay(window, landed);
    }
    return landed;
  }

  /// [stroke] laid in [window]'s cel, that cel made first where there is
  /// none — each time: an undo takes away the one a stroke made.
  void _lay(SheetWindow window, BrushStrokeCommitData stroke) {
    beforeLanding(window);
    widget.onStrokeCommitted(window, stroke);
  }

  /// Whether a press at [position], a point of this layer, is [window]'s:
  /// it is the window on top there ([sheetInkOwnerAt]).
  bool _owns(SheetWindow window, Offset position) => identical(
    sheetInkOwnerAt(widget.windows, viewport.paperOf(position)),
    window,
  );

  /// A press past this layer lets go of the photo held on it, as a press
  /// past its cell does (I-97-Q4 「칸 밖은 해제」) — on another sheet, on
  /// another panel.
  void _pressedOutside(PointerDownEvent event) {
    final hold = widget.photoHold;
    final held = hold?.held;
    if (hold == null || held == null || !sheetPhotoPress(event)) {
      return;
    }
    if (widget.windows.any((window) => window.key == held.key)) {
      hold.letGoOf(held);
    }
  }

  /// A window taken away mid-stroke never reports the stroke's end, and
  /// the pen would stay down for good. After the frame: this runs during
  /// build, and the flag's listeners rebuild widgets.
  ///
  /// A window gone takes its hand for a shape with it too, once no view of
  /// it holds one up — and its line.
  void _releaseWindowsGone(Set<String> mountedIds) {
    _hands.releaseGone(mountedIds);
    _across.removeWhere((id, _) => !mountedIds.contains(id));
    _fillsAcross.removeWhere((id, _) => !mountedIds.contains(id));
    _shiftLines.removeWhere((id, line) {
      if (mountedIds.contains(id)) {
        return false;
      }
      line.letGo();
      return true;
    });
    final gone = [
      for (final id in _stroking)
        if (!mountedIds.contains(id)) id,
    ];
    if (gone.isEmpty) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      for (final id in gone) {
        if (_stroking.contains(id)) {
          _windowStroking(id, active: false);
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.inkChanges,
    builder: (context, _) => _layer(context),
  );

  Widget _layer(BuildContext context) {
    final windows = widget.windows;
    final regions = sheetInkRegions(windows);
    final keeping = [
      for (var index = 0; index < windows.length; index += 1)
        if (regions[index] != null) (index: index, window: windows[index]),
    ];
    _releaseWindowsGone({for (final entry in keeping) entry.window.id});
    // Where each shows its own (F-216) — what it keeps past the edges of
    // the windows above it is never on screen — the print's answer too
    // (F-215).
    final shown = sheetInkWindowsShown(
      windows,
      const [],
      SheetDeviceGrid.through(
        widget.viewport,
        EffectiveDevicePixelRatio.of(context),
      ),
      widget.viewport,
    );
    final hold = widget.photoHold;
    // It claims the press, after the window it lands on has heard it — and
    // where that window refuses the pen, says why, as the canvas does — to
    // a press that would draw, and to none that moves the view.
    final layer = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (_takesStrokes &&
            canvasPressDraws(
              event,
              penTailActive: canvasPenTailAction() != null,
            )) {
          _marks.refuseAt(event.localPosition);
        }
      },
      child: Stack(
        children: [
          for (final (:index, window: _) in keeping)
            Positioned.fill(child: _framed(context, shown[index])),
          // The photos over every window's brush (I-97-Q3): a press on one
          // is the photo's, and no stroke starts there.
          if (hold != null)
            Positioned.fill(
              child: SheetPhotoBoxes(
                key: _photoBoxes,
                hold: hold,
                keyPrefix: widget.keyPrefix,
                windows: [
                  for (final entry in keeping) _photoWindowOf(entry.window),
                ],
              ),
            ),
        ],
      ),
    );
    return hold == null
        ? layer
        : TapRegion(onTapOutside: _pressedOutside, child: layer);
  }

  /// The photos [window]'s cel carries now.
  List<CelPhoto> _photosOf(SheetWindow window) =>
      celOf(window).photos;

  /// [window] as its photos' boxes see it.
  SheetPhotoWindow _photoWindowOf(SheetWindow window) {
    final surface = celOf(window);
    return (
      id: window.id,
      key: window.key,
      photosNow: () => _photosOf(window),
      canvasSize: surface.canvasSize,
      viewport: window.inkViewport(widget.viewport),
      laid: window.viewLaidBy(widget.viewport),
      owns: (position) => _owns(window, position),
    );
  }

  /// [shown]'s window in its frame: showing its own where [shown] says,
  /// hearing the presses it owns, its photos under its brush view.
  Widget _framed(BuildContext context, SheetInkShown shown) {
    final window = shown.window;
    return _InkWindowFrame(
      shows: shown.shows,
      // The press is its own where it is the window on top, and the stroke
      // with it wherever the pen goes after — a press of a tool that lays
      // strokes (F-420).
      owns: (position) => _takesStrokes && _owns(window, position),
      yieldsTo: shown.yieldsTo,
      // A picture's photos under its view (I-97), on a boundary of their
      // own; an ink window's photos and ink are shown under every view
      // ([SheetInkScreens]), the brush on or off. ⛔Both always — a child
      // that came and went would remount the view.
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: IgnorePointer(
              child: window is SheetInkWindow
                  ? const SizedBox.shrink()
                  : _laidAs(
                      window,
                      widget.viewport,
                      _WindowPhotos(
                        window: window,
                        viewport: widget.viewport,
                        photosOf: () => _photosOf(window),
                        files: (
                          hold: widget.photoHold,
                          imageFor: widget.imageFor,
                          imageRepaint: widget.imageRepaint,
                        ),
                      ),
                    ),
            ),
          ),
          RepaintBoundary(
            child: _laidAs(window, widget.viewport, _view(window)),
          ),
        ],
      ),
    );
  }

  /// [window]'s brush view: a stroke it takes kept to what the window
  /// keeps of its surface ([_keepsNow]).
  ///
  /// The brush is read as it is, a pixel of its size a pixel of the
  /// surface — the canvas's own reading (유저 2026-09-30, H50: 「원본
  /// 1:1그대로 공용로직 그대로 적용해서 원복하자」), wherever the stroke
  /// goes on from there too ([SheetStrokeAcross]).
  /// ↩️The conte's paper read it at the pictures' scale (F-217) while a
  /// stroke crossed from a picture onto the paper, and so scaled a brush
  /// drew too thin to hold together.
  Widget _view(SheetWindow window) {
    final gradient = ContentGradientScope.maybeOf(context);
    return InteractiveBrushEditCanvasView(
      key: ValueKey<String>('${widget.keyPrefix}-ink-${window.id}'),
      celNow: () => celOf(window),
      layerId: window.key.layerId,
      pictureId: window.key.pictureId,
      inputSettings: () => widget.brushToolState.value.toInputSettings(),
      viewport: window.inkViewport(widget.viewport),
      selectionNow: () => _keepsNow(window),
      anEditMayBegin: () => mayMark(window),
      // The sheet paper is painted below this stack; an opaque
      // background here would cover it.
      showTransparentBackground: false,
      // Input only, whatever it draws on: an ink window's cel is shown by
      // its screen ([SheetInkScreens]) and a picture's by its cut's composite,
      // each from the stroke the view writes into.
      overlayModel: widget.strokes.of(window),
      paintsContent: false,
      // F-420: the shape tool's drag lands what it traced in this view.
      shapeShow: _hands.shapeOf(window.id),
      strokeLander: _hands.landerOf(window.id),
      gradientRangeHold: _hands.rangeOf(window.id),
      shiftLine: _shiftLines.putIfAbsent(window.id, _aShiftLine),
      goesOn: _acrossFrom(window),
      fillGoesOn: _fillAcrossFrom(window),
      fillRangeAt: _fills && widget.reads != null
          ? (point, symmetry) => _marks.fillRangeOn(window, point, symmetry)
          : null,
      fillsContinuously: () => _fillOptions.continuous,
      fillGradient: gradient?.inHand,
      gradientLine: gradient == null ? null : _gradientLineOn(window, gradient),
      onActiveStrokeChanged: (stroke) => _windowStroking(
        window.id,
        active: stroke != StrokeInFlight.none,
      ),
      onSourceStrokeCommitted: (strokeData) =>
          land(window, _keepsNow(window), strokeData),
    );
  }
}

/// A window SHOWS its own rect and HEARS the presses it [owns] — the ones
/// it is the window on top at ([sheetInkOwnerAt]) — and every move of the
/// stroke after, wherever the pen goes: the pointer is its view's. It
/// clips what the view PAINTS, not what it hears.
///
/// ↩️It was a `ClipRect` with a rect clipper — the one `CustomClipper` the
/// 08-28 audit left of three byte-identical copies — which clipped the
/// press by the window's rect; then it heard every press (09-25, one
/// paper), until one window has the hand again (H49).
class _InkWindowFrame extends SingleChildRenderObjectWidget {
  const _InkWindowFrame({
    required this.shows,
    required this.owns,
    required this.yieldsTo,
    required super.child,
  });

  final Rect shows;

  /// Whether a press at a point of the layer is this window's.
  final bool Function(Offset position) owns;

  /// Where windows above this one show theirs — cut out of [shows].
  final List<Path> yieldsTo;

  @override
  _RenderInkWindowFrame createRenderObject(BuildContext context) =>
      _RenderInkWindowFrame(shows, owns, yieldsTo);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderInkWindowFrame renderObject,
  ) {
    renderObject
      ..shows = shows
      ..owns = owns
      ..yieldsTo = yieldsTo;
  }
}

class _RenderInkWindowFrame extends RenderProxyBox {
  _RenderInkWindowFrame(this._shows, this.owns, this._yieldsTo);

  /// A hit test's question alone — nothing is painted by it.
  bool Function(Offset position) owns;

  Rect _shows;

  Rect get shows => _shows;

  set shows(Rect value) {
    if (value == _shows) {
      return;
    }
    _shows = value;
    markNeedsPaint();
  }

  List<Path> _yieldsTo;

  List<Path> get yieldsTo => _yieldsTo;

  /// A path has no value equality: any shape to yield to repaints the
  /// frame's clip — never the view under it, which is its own boundary.
  set yieldsTo(List<Path> value) {
    if (value.isEmpty && _yieldsTo.isEmpty) {
      return;
    }
    _yieldsTo = value;
    markNeedsPaint();
  }

  final LayerHandle<ClipRectLayer> _clip = LayerHandle<ClipRectLayer>();
  final LayerHandle<ClipPathLayer> _cutClip = LayerHandle<ClipPathLayer>();

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      owns(position) && super.hitTest(result, position: position);

  @override
  Rect? describeApproximatePaintClip(RenderObject child) => _shows;

  @override
  void paint(PaintingContext context, Offset offset) {
    // The ink's screens clip by the same cut (F-215).
    final cut = sheetInkShownCut(_shows, _yieldsTo);
    if (cut == null) {
      _cutClip.layer = null;
      _clip.layer = context.pushClipRect(
        needsCompositing,
        offset,
        _shows,
        super.paint,
        oldLayer: _clip.layer,
      );
      return;
    }
    _clip.layer = null;
    _cutClip.layer = context.pushClipPath(
      needsCompositing,
      offset,
      _shows,
      cut,
      super.paint,
      oldLayer: _cutClip.layer,
    );
  }

  @override
  void dispose() {
    _clip.layer = null;
    _cutClip.layer = null;
    super.dispose();
  }
}
