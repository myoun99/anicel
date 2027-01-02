import 'dart:async';
import 'dart:io' show Directory;
import 'dart:typed_data';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_pictures.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_piece.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/media_asset.dart' show normalizedMediaPath;
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/fill_gradient_options.dart';
import 'package:anicel/src/models/shape_tool_options.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/bitmap_surface_geometry.dart'
    show bitmapSurfaceContentBounds;
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/services/cut_piece_slot.dart';
import 'package:anicel/src/services/last_stroke_slot.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';
import 'package:anicel/src/ui/brush/cel_text_commands.dart';
import 'package:anicel/src/ui/brush/selection_in_hand.dart';
import 'package:anicel/src/ui/brush/sheet_canvas_panel.dart';
import 'package:anicel/src/ui/brush/text_tool_options.dart';
import 'package:anicel/src/ui/brush/tool_cursor_sprite.dart';
import 'package:anicel/src/ui/brush/transform_tool_options.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_picture_ink.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_ink.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_tab_host.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_layer.dart';
import 'package:anicel/src/ui/sheet/sheet_windows.dart';
import 'package:anicel/src/ui/sliced_value_listenable_builder.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_controller.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/cel_text_bake.dart'
    show debugCelTextBaker;
import 'package:anicel/src/ui/timesheet_tab_host.dart';
import 'package:anicel/src/ui/widgets/cursor_notice.dart';
import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/carried_media_fixture.dart' show saveProject;
import '../../helpers/cel_text_tool_harness.dart'
    show boxFillingBake, pumpFrames, textField;
import '../../helpers/conte_book.dart';
import '../../helpers/device_viewport.dart';
import '../../helpers/opened_session.dart';
import '../../helpers/project_scratch_folder.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/sheet_photo_drops.dart';
import '../../helpers/surface_rgba_in_place.dart';
import '../../helpers/the_tree_goes_first.dart';

/// 🚨F-420 — A SHEET RUNS THE TOOL IN HAND (유저 2026-10-20: 「캔버스
/// 베이스패널에서 브러시허용일때, 도형도구 선택되있는데 브러시가 그려짐.
/// 선택한 도구가 작동하게하도록.」).
///
/// The brush switch on, a sheet answers a press with the tool in hand —
/// F-80's law, a tool at a time: 「작동가능한거면 해당 도구 작동시키고,
/// 불가능하면 팬」 — on every sheet that takes the pen.
void main() {
  opensTheEnginesScreens();

  /// The sheets' brush switch — on, unless a test turns it.
  late ValueNotifier<bool> brushOn;
  setUp(() => brushOn = ValueNotifier<bool>(true));
  tearDown(() => brushOn.dispose());

  /// The colour behind the one in hand — the rail swatch's back slot, as
  /// the workspace hands it to every sheet (I-190-Q4).
  const behindRgb = 0x00FF00;
  late ValueNotifier<int> behind;
  setUp(() => behind = ValueNotifier<int>(0xFF000000 | behindRgb));
  tearDown(() => behind.dispose());

  /// The colours the eyedropper took, and how it reads.
  late List<int> taken;
  late CanvasReadSource readBy;
  setUp(() {
    taken = [];
    readBy = CanvasReadSource.display;
  });
  SheetEyedropper eyedropper() => (source: () => readBy, pick: taken.add);

  /// The cut tool's hand.
  late CutPieceSlot hand;
  setUp(() => hand = CutPieceSlot());
  tearDown(() => hand.dispose());

  /// The app's last drawing action.
  late LastStrokeSlot last;
  setUp(() => last = LastStrokeSlot());
  tearDown(() => last.dispose());

  /// The app's text channel, and what the next text starts as.
  late CelTextCommands words;
  late ValueNotifier<TextToolOptions> textOptions;
  setUp(() {
    words = CelTextCommands();
    textOptions = ValueNotifier(TextToolOptions.defaults);
    debugCelTextBaker = boxFillingBake;
  });
  tearDown(() {
    debugCelTextBaker = null;
    words.dispose();
    textOptions.dispose();
  });

  /// The app's selection in hand, the canvas's own under it.
  late CanvasSelectionCommands canvasSelection;
  late SelectionInHand selection;
  late ValueNotifier<TransformToolOptions> transform;
  setUp(() {
    canvasSelection = CanvasSelectionCommands();
    selection = SelectionInHand(canvasSelection);
    transform = ValueNotifier(TransformToolOptions.defaults);
  });
  tearDown(() {
    selection.dispose();
    canvasSelection.dispose();
    transform.dispose();
  });
  SheetHands sheetHands() => (
    text: words,
    textOptions: textOptions,
    selection: selection,
    transformOptions: transform,
    onMaskOptionsChanged: (_) {},
  );

  /// Types [letters] into the text in hand.
  Future<void> type(WidgetTester tester, String letters) async {
    await tester.enterText(textField(), letters);
    await pumpFrames(tester);
  }

  /// A piece of one opaque red, [side] pixels a side.
  CutPiece aRedPiece(int side) => CutPiece(
    image: BrushStampImage(
      id: 'red-$side',
      width: side,
      height: side,
      rgba: Uint8List.fromList([
        for (var i = 0; i < side * side; i += 1) ...[255, 0, 0, 255],
      ]),
    ),
    originLeft: 0,
    originTop: 0,
  );

  /// The panel, brush on, with [tool] in hand, on the session's own stores —
  /// and every view it reports from here on. It is built again for what is
  /// [heard], and for [session]'s news where what is [printed] changed, as
  /// the workspace builds it: for a cut come to, no sheet is (F-90).
  Future<List<CanvasViewport>> pumpPanel(
    WidgetTester tester,
    EditorSessionManager session,
    Widget Function(ValueChanged<CanvasViewport> onViewportChanged) panel,
    List<Listenable> heard, {
    Object? Function()? printed,
  }) async {
    final views = <CanvasViewport>[];
    await tester.binding.setSurfaceSize(const Size(1000, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    theTreeGoesFirst(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: Listenable.merge(heard),
            builder: (context, _) => SlicedListenableBuilder<Object?>(
              listenable: session,
              slice: printed ?? () => null,
              builder: (context, _) => panel(views.add),
            ),
          ),
        ),
      ),
    );
    await frames(tester);
    // Whatever the first layout framed is not a move.
    views.clear();
    return views;
  }

  ValueNotifier<BrushToolState> holding(CanvasTool tool) {
    final state = ValueNotifier<BrushToolState>(
      BrushToolState.defaults.copyWith(tool: tool),
    );
    addTearDown(state.dispose);
    return state;
  }

  /// The biggest window of the sheet on screen that takes ink.
  SheetInkWindow aWindow(WidgetTester tester, String keyPrefix) {
    double area(SheetInkWindow window) =>
        window.documentRect.width * window.documentRect.height;
    return [
      for (final window
          in sheetPhotoEntrance(tester).windows().whereType<SheetInkWindow>())
        if (window.refusal == null &&
            find
                .byKey(ValueKey<String>('$keyPrefix-ink-${window.id}'))
                .evaluate()
                .isNotEmpty)
          window,
    ].reduce((a, b) => area(a) >= area(b) ? a : b);
  }

  /// What reads [window]'s cel, for one that asks inside a pump, where no
  /// widget is to be found.
  BitmapSurface Function() celReader(WidgetTester tester, SheetWindow window) {
    final layer = tester.widget<SheetInkLayer>(find.byType(SheetInkLayer));
    return () => layer.sessionStateFor(window).canvasState.currentSurface;
  }

  /// [window]'s cel as it stands.
  BitmapSurface celOf(WidgetTester tester, SheetWindow window) =>
      celReader(tester, window)();

  /// Whether [window]'s cel holds ink at its own [pixel].
  bool celInkAt(WidgetTester tester, SheetWindow window, Offset pixel) {
    final surface = celOf(tester, window);
    return (surfaceRgbaInPlace(surface, pixel.dx.floor(), pixel.dy.floor()) ??
            0) !=
        0;
  }

  /// Whether [window]'s cel holds ink under paper point [paper].
  bool inkUnder(WidgetTester tester, SheetInkWindow window, Offset paper) =>
      celInkAt(tester, window, window.placement.pixelOf(paper));

  /// The colour [window]'s cel holds under paper point [paper], RGB.
  int colourUnder(WidgetTester tester, SheetInkWindow window, Offset paper) {
    final surface = tester
        .widget<SheetInkLayer>(find.byType(SheetInkLayer))
        .sessionStateFor(window)
        .canvasState
        .currentSurface;
    final pixel = window.placement.pixelOf(paper);
    final rgba = surfaceRgbaInPlace(
      surface,
      pixel.dx.floor(),
      pixel.dy.floor(),
    );
    return (rgba ?? 0) >> 8;
  }

  /// A drag on the paper from [from] to [to].
  Future<void> drag(
    WidgetTester tester,
    Offset from,
    Offset to, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final gesture = await tester.startGesture(
      sheetPaperOnScreen(tester, from),
      kind: kind,
    );
    await tester.pump();
    for (var step = 1; step <= 6; step += 1) {
      await gesture.moveTo(
        sheetPaperOnScreen(tester, Offset.lerp(from, to, step / 6)!),
      );
      await tester.pump();
    }
    await gesture.up();
    await tester.pump();
  }

  /// The move tool carrying what stands round [middle] by [by] — pressed
  /// beside it: at the middle is the cross the box turns about.
  Future<void> carry(WidgetTester tester, Offset middle, Offset by) {
    final zoom = sheetPhotoEntrance(tester).viewport.zoom;
    final beside = const Offset(12, 12) / zoom;
    return drag(tester, middle + beside, middle + beside + by);
  }

  /// Where [window] is the one on top: what is right of the pictures in it.
  Rect clearOf(WidgetTester tester, SheetWindow window) {
    final rect = window.documentRect;
    if (window is SheetPictureWindow) {
      return rect;
    }
    final pictures = [
      for (final picture
          in sheetPhotoEntrance(tester)
              .windows()
              .whereType<SheetPictureWindow>())
        if (picture.documentRect.overlaps(rect)) picture.documentRect.right,
    ];
    return pictures.isEmpty
        ? rect
        : Rect.fromLTRB(
            pictures.reduce((a, b) => a > b ? a : b) + 4,
            rect.top,
            rect.right,
            rect.bottom,
          );
  }

  /// A drag across the middle half of [window], top left to bottom right.
  Future<({Offset from, Offset to, Offset middle})> dragAcross(
    WidgetTester tester,
    SheetWindow window, {
    PointerDeviceKind kind = PointerDeviceKind.mouse,
  }) async {
    final rect = clearOf(tester, window);
    final from = rect.center - Offset(rect.width / 4, rect.height / 4);
    final to = rect.center + Offset(rect.width / 4, rect.height / 4);
    await drag(tester, from, to, kind: kind);
    return (from: from, to: to, middle: rect.center);
  }

  const conteCanvas = CanvasSize(width: 640, height: 360);

  /// Cut [id]'s conte row, lying on the canvas as [pose] puts it — as it
  /// is drawn, when null.
  Layer conteRow(String id, {TransformPose? pose}) => Layer(
    id: LayerId('sb-$id'),
    name: 'SB',
    kind: LayerKind.storyboard,
    frames: [Frame(id: FrameId('sb-$id-f'), duration: 1)],
    timeline: {0: TimelineExposure.drawing(FrameId('sb-$id-f'), length: 6)},
    transformTrack: pose == null ? null : TransformTrack(keyframes: {0: pose}),
  );

  Cut conteCut(String id, List<Layer> layers) => Cut(
    id: CutId(id),
    name: id,
    duration: 6,
    canvasSize: conteCanvas,
    layers: layers,
    // Its frame is the canvas: a picture shows it from edge to edge.
    camera: CutCamera(
      keyframes: {
        0: CameraPose(center: CanvasPoint(x: 320, y: 180), scale: 1 / 3),
      },
    ),
  );

  /// The conte of [cuts], [active] the cut it stands on, with [tool] in
  /// hand.
  Future<(EditorSessionManager, List<CanvasViewport>)> pumpConte(
    WidgetTester tester,
    ValueNotifier<BrushToolState> tool,
    List<Cut> cuts, {
    required String active,
  }) async {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('conte-project'),
        name: 'Conte',
        createdAt: DateTime.utc(2026, 10, 20),
        tracks: [
          Track(id: const TrackId('first'), name: 'V1', cuts: cuts),
        ],
      ),
    );
    addTearDown(session.dispose);
    session.selectCut(CutId(active));
    final ink = ConteInkController(
      rowStore: session.renderCaches.conteInkRowStore,
    );
    addTearDown(ink.dispose);
    final cels = ContePictureInkController(
      cels: session.renderCaches.brushFrameStore,
    );
    addTearDown(cels.dispose);
    final views = await pumpPanel(
      tester,
      session,
      (onViewportChanged) => ConteTabHost(
        session: session,
        thumbnails: null,
        viewport: seedFromRender(tester, onConteBody(session, CanvasViewport())),
        onViewportChanged: onViewportChanged,
        inkController: ink,
        pictures: cels,
        brushToolState: tool,
        eyedropper: eyedropper(),
        cutPieceSlot: hand,
        hands: sheetHands(),
        lastStroke: last,
        colorBackground: behind,
        brushAllowed: brushOn.value,
      ),
      [cels, brushOn, session.standingCelLayers.turns],
      printed: () => ConteTabHost.printedBy(session),
    );
    return (session, views);
  }

  /// The timesheet of [project] — the default one, null — with [tool] in
  /// hand.
  Future<(EditorSessionManager, List<CanvasViewport>)> pumpTimesheet(
    WidgetTester tester,
    ValueNotifier<BrushToolState> tool, {
    Project? project,
  }) async {
    final session = EditorSessionManager(
      initialProject: project ?? createDefaultProject(),
    );
    addTearDown(session.dispose);
    final ink = TimesheetInkController(
      store: session.renderCaches.timesheetInkStore,
    );
    addTearDown(ink.dispose);
    final views = await pumpPanel(
      tester,
      session,
      (onViewportChanged) => TimesheetTabHost(
        session: session,
        viewport: CanvasViewport(),
        onViewportChanged: onViewportChanged,
        inkController: ink,
        brushToolState: tool,
        eyedropper: eyedropper(),
        cutPieceSlot: hand,
        hands: sheetHands(),
        lastStroke: last,
        colorBackground: behind,
        brushAllowed: brushOn.value,
        onBrushAllowedChanged: (_) {},
      ),
      [brushOn],
    );
    return (session, views);
  }

  // F-80's law, a tool at a time: what a sheet has for a tool to act on is
  // a cel's pixels — the brush, the eraser, the shape tool, the fill's two,
  // the cut's two, the text tool, the select and move tools and the
  // eyedropper reach them.
  const runs = {
    CanvasTool.brush,
    CanvasTool.eraser,
    CanvasTool.shape,
    CanvasTool.fill,
    CanvasTool.fillShape,
    CanvasTool.eyedropper,
    CanvasTool.cut,
    CanvasTool.cutStamp,
    CanvasTool.text,
    CanvasTool.select,
    CanvasTool.move,
  };

  test('a sheet runs the tools that act on a cel\'s pixels — and one that '
      'holds something, where what holds it is handed in', () {
    Set<CanvasTool> run({
      bool pieces = true,
      bool hands = true,
      bool colours = true,
    }) => {
      for (final tool in CanvasTool.values)
        if (sheetRunsTool(
          tool,
          holdsPieces: pieces,
          holdsHands: hands,
          readsColours: colours,
        ))
          tool,
    };
    expect(run(), runs);
    expect(runs.difference(run(pieces: false)), {
      CanvasTool.cut,
      CanvasTool.cutStamp,
    });
    expect(runs.difference(run(hands: false)), {
      CanvasTool.text,
      CanvasTool.select,
      CanvasTool.move,
    });
    expect(runs.difference(run(colours: false)), {CanvasTool.eyedropper});
  });

  /// The envelope of [project] — the default one, null — with [tool] in
  /// hand.
  Future<(EditorSessionManager, List<CanvasViewport>)> pumpEnvelope(
    WidgetTester tester,
    ValueNotifier<BrushToolState> tool, {
    Project? project,
  }) async {
    final session = EditorSessionManager(
      initialProject: project ?? createDefaultProject(),
    );
    addTearDown(session.dispose);
    final ink = CutEnvelopeInkController(
      store: session.renderCaches.envelopeInkStore,
    );
    addTearDown(ink.dispose);
    final views = await pumpPanel(
      tester,
      session,
      (onViewportChanged) => CutEnvelopeTabHost(
        session: session,
        onViewportChanged: onViewportChanged,
        inkController: ink,
        brushToolState: tool,
        eyedropper: eyedropper(),
        cutPieceSlot: hand,
        hands: sheetHands(),
        lastStroke: last,
        colorBackground: behind,
        brushAllowed: brushOn.value,
      ),
      [brushOn],
      printed: () => CutEnvelopeTabHost.shownBy(session),
    );
    return (session, views);
  }

  final sheets =
      <
        ({
          String name,
          String keyPrefix,
          Future<(EditorSessionManager, List<CanvasViewport>)> Function(
            WidgetTester tester,
            ValueNotifier<BrushToolState> tool,
          )
          pump,
        })
      >[
        (
          name: 'the timesheet',
          keyPrefix: 'timesheet',
          pump: pumpTimesheet,
        ),
        (
          name: 'the conte',
          keyPrefix: 'conte',
          pump: (tester, tool) => pumpConte(tester, tool, [
            conteCut('38', [conteRow('38')]),
          ], active: '38'),
        ),
        (
          name: 'the 봉투',
          keyPrefix: 'envelope',
          pump: pumpEnvelope,
        ),
      ];

  /// Waits for the engine till a step past [steps] is taken.
  Future<void> landed(
    WidgetTester tester,
    EditorSessionManager session,
    int steps,
  ) async {
    await settleAsync(
      tester,
      () => session.historyManager.undoCount > steps,
    );
    await frames(tester);
  }

  /// Puts [tool] in hand.
  Future<void> take(
    WidgetTester tester,
    ValueNotifier<BrushToolState> hand,
    CanvasTool tool,
  ) async {
    hand.value = hand.value.copyWith(tool: tool);
    await frames(tester);
  }

  /// Lands what the move tool has open.
  Future<void> confirmed(WidgetTester tester) async {
    expect(selection.isOpen, isTrue, reason: 'premise');
    selection.confirmPendingMove();
    await frames(tester);
  }

  for (final sheet in sheets) {
    group(sheet.name, () {
      testWidgets('🎯what is selected keeps the brush inside it, and a '
          'deselect lets it out — each ONE undo', (tester) async {
        final tool = holding(CanvasTool.select);
        final (session, _) = await sheet.pump(tester, tool);
        final window = aWindow(tester, sheet.keyPrefix);
        final rect = clearOf(tester, window);
        final history = session.historyManager;
        final steps = history.undoCount;

        // Its left half, from outside the line the brush will draw.
        await drag(
          tester,
          rect.topLeft + const Offset(2, 2),
          Offset(rect.center.dx, rect.bottom - 2),
        );
        expect(selection.now.hasRegion, isTrue);
        expect(identical(selection.now, canvasSelection), isFalse);
        expect(history.undoCount, steps + 1);

        await take(tester, tool, CanvasTool.brush);
        final stroke = await dragAcross(tester, window);
        await frames(tester);
        final inside = Offset.lerp(stroke.from, stroke.middle, 0.5)!;
        final outside = Offset.lerp(stroke.middle, stroke.to, 0.5)!;
        expect(
          (
            inkUnder(tester, window, inside),
            inkUnder(tester, window, outside),
          ),
          (true, false),
        );
        expect(history.undoCount, steps + 2);

        selection.selected.deselect();
        await frames(tester);
        expect(selection.now.hasRegion, isFalse);
        await dragAcross(tester, window);
        await frames(tester);
        expect(inkUnder(tester, window, outside), isTrue);

        session.undo();
        session.undo();
        await frames(tester);
        expect(selection.now.hasRegion, isTrue, reason: 'selected again');
        expect(inkUnder(tester, window, outside), isFalse);
      });

      testWidgets('🎯the move tool carries what is selected, seen where the '
          'hand has it, and lands it — ONE undo, its outline with it', (
        tester,
      ) async {
        final tool = holding(CanvasTool.fillShape);
        tool.value = tool.value.copyWith(fillShape: CanvasShapeKind.rect);
        final (session, _) = await sheet.pump(tester, tool);
        final window = aWindow(tester, sheet.keyPrefix);
        final rect = clearOf(tester, window);
        final history = session.historyManager;
        final before = history.undoCount;
        final here = Offset.lerp(rect.topLeft, rect.center, 0.5)!;
        final size = Offset(rect.width / 10, rect.height / 10);
        await drag(tester, here - size, here + size);
        await landed(tester, session, before);

        await take(tester, tool, CanvasTool.select);
        await drag(tester, here - size * 1.4, here + size * 1.4);
        final selected = selection.now.region!;
        await take(tester, tool, CanvasTool.move);
        final steps = history.undoCount;
        final by = Offset(rect.width / 3, rect.height / 3);
        await carry(tester, here, by);
        await frames(tester);

        final strokes = tester
            .widget<SheetInkLayer>(find.byType(SheetInkLayer))
            .strokes;
        final shown = strokes.paintedOn(window, celOf(tester, window));
        expect(shown.floats!.value, hasLength(1), reason: 'it is seen');
        expect(inkUnder(tester, window, here), isTrue, reason: 'not landed');
        expect(history.undoCount, steps);

        var told = 0;
        last.addListener(() => told += 1);
        await confirmed(tester);
        expect(told, 0, reason: 'nor what was carried');
        ({bool here, bool there}) ink() => (
          here: inkUnder(tester, window, here),
          there: inkUnder(tester, window, here + by),
        );
        expect(ink(), (here: false, there: true));
        expect(history.undoCount, steps + 1);
        expect(selection.now.region, isNot(selected));

        session.undo();
        await frames(tester);
        expect(ink(), (here: true, there: false));
        expect(selection.now.region, selected);
        session.redo();
        await frames(tester);
        expect(ink(), (here: false, there: true));

        // A step shorter than itself: it lies on where it was lifted off,
        // and the hole is made before it is laid.
        await carry(tester, here + by, size);
        await confirmed(tester);
        expect(inkUnder(tester, window, here + by + size / 2), isTrue);
        expect(inkUnder(tester, window, here + by - size / 2), isFalse);
      });

      testWidgets('with nothing selected the move tool takes the ink of the '
          'box pressed, whole', (tester) async {
        final tool = holding(CanvasTool.brush);
        final (session, _) = await sheet.pump(tester, tool);
        final window = aWindow(tester, sheet.keyPrefix);
        final line = await dragAcross(tester, window);
        await frames(tester);
        await take(tester, tool, CanvasTool.move);
        final steps = session.historyManager.undoCount;
        final by = Offset(clearOf(tester, window).width / 5, 0);

        await carry(tester, line.middle, by);
        await confirmed(tester);

        expect(
          (
            inkUnder(tester, window, line.middle),
            inkUnder(tester, window, line.middle + by),
          ),
          (false, true),
        );
        expect(selection.now.hasRegion, isFalse, reason: 'none was made');
        expect(session.historyManager.undoCount, steps + 1);
      });

      testWidgets('🎯a drag of the shape tool draws its box, not the '
          'brush\'s line along the drag — ONE undo', (tester) async {
        final (session, _) = await sheet.pump(
          tester,
          holding(CanvasTool.shape),
        );
        final window = aWindow(tester, sheet.keyPrefix);
        final steps = session.historyManager.undoCount;

        final drag = await dragAcross(tester, window);

        expect(
          (
            corner: inkUnder(tester, window, Offset(drag.from.dx, drag.to.dy)),
            middle: inkUnder(tester, window, drag.middle),
          ),
          (corner: true, middle: false),
          reason:
              'the box\'s corner, which the drag never passed, is drawn — '
              'and the middle, which the brush\'s line along the drag would '
              'cross, is not',
        );
        expect(session.historyManager.undoCount, steps + 1);
        session.undo();
        await tester.pump();
        expect(
          inkUnder(tester, window, Offset(drag.from.dx, drag.to.dy)),
          isFalse,
        );
      });

      // 🗣️I-190-Q4 (유저 답 2026-12-04): 「선 + 채움 — 선은 주색, 채움은
      // 보조색」 — on a sheet as on the canvas: the inside and the stroke
      // over it land into the sheet's history as one step.
      testWidgets('🎯a box of 「선과 채움」 lays its inside in the colour '
          'behind under its line — ONE undo', (tester) async {
        final tool = holding(CanvasTool.shape);
        tool.value = tool.value.copyWith(
          drawShape: CanvasShapeKind.rect,
          shapeOptions: const ShapeToolOptions(part: ShapePart.lineAndFill),
        );
        final (session, _) = await sheet.pump(tester, tool);
        final window = aWindow(tester, sheet.keyPrefix);
        final steps = session.historyManager.undoCount;

        final drag = await dragAcross(tester, window);
        await frames(tester);

        final corner = Offset(drag.from.dx, drag.to.dy);
        expect(colourUnder(tester, window, drag.middle), behindRgb);
        expect(inkUnder(tester, window, corner), isTrue, reason: 'the line');
        expect(session.historyManager.undoCount, steps + 1);
        session.undo();
        await tester.pump();
        expect(inkUnder(tester, window, drag.middle), isFalse);
        expect(inkUnder(tester, window, corner), isFalse);
      });

      // 🗣️I-190-Q6: 「그리고 → 다음 끌기가 그라데이션」 — on a sheet as on the
      // canvas. ↩️Till 2026-12-30 a sheet's windows held no range, and it
      // landed at once.
      testWidgets('a box whose inside waits for its gradient lands with its '
          'line at the drag after it — ONE undo', (tester) async {
        final tool = holding(CanvasTool.shape);
        tool.value = tool.value.copyWith(
          drawShape: CanvasShapeKind.rect,
          shapeOptions: const ShapeToolOptions(
            part: ShapePart.lineAndFill,
            gradient: FillGradientOptions(enabled: true),
          ),
        );
        final (session, _) = await sheet.pump(tester, tool);
        final window = aWindow(tester, sheet.keyPrefix);
        final steps = session.historyManager.undoCount;

        final box = await dragAcross(tester, window);
        await frames(tester);
        expect(session.historyManager.undoCount, steps, reason: 'it waits');

        await drag(tester, box.from, box.to);
        await landed(tester, session, steps);

        final corner = Offset(box.from.dx, box.to.dy);
        expect(inkUnder(tester, window, box.middle), isTrue);
        expect(inkUnder(tester, window, corner), isTrue, reason: 'the line');
        expect(session.historyManager.undoCount, steps + 1);
      });

      testWidgets('the line over a gradient is cut by what is selected, as '
          'the gradient under it is', (tester) async {
        final tool = holding(CanvasTool.select);
        final (session, _) = await sheet.pump(tester, tool);
        final window = aWindow(tester, sheet.keyPrefix);
        final rect = clearOf(tester, window);
        await drag(
          tester,
          rect.topLeft + const Offset(2, 2),
          Offset(rect.center.dx, rect.bottom - 2),
        );
        tool.value = tool.value.copyWith(
          tool: CanvasTool.shape,
          drawShape: CanvasShapeKind.rect,
          shapeOptions: const ShapeToolOptions(
            part: ShapePart.lineAndFill,
            gradient: FillGradientOptions(enabled: true),
          ),
        );
        await frames(tester);
        final steps = session.historyManager.undoCount;

        final box = await dragAcross(tester, window);
        await frames(tester);
        await drag(tester, box.from, box.to);
        await landed(tester, session, steps);

        ({bool line, bool inside}) inkOn(double x) => (
          line: inkUnder(tester, window, Offset(x, box.from.dy)),
          inside: inkUnder(tester, window, Offset(x, box.middle.dy)),
        );
        final aside = rect.width / 8;
        expect(inkOn(rect.center.dx - aside), (line: true, inside: true));
        expect(inkOn(rect.center.dx + aside), (line: false, inside: false));
        expect(session.historyManager.undoCount, steps + 1);
      });

      // 🗣️유저 2026-12-30 (sheets-ink-takes-the-canvas-tools-Q1): 「1.0.2는
      // 나머지까지 같은판에 넣고싶어」 — the fill's two tools.
      ValueNotifier<BrushToolState> filling(
        CanvasTool tool, {
        bool gradient = false,
      }) {
        final state = holding(tool);
        final brush = state.value.copyWith(fillShape: CanvasShapeKind.rect);
        state.value = brush.copyWith(
          fillOptions: brush.fillOptions.copyWith(
            source: CanvasReadSource.layer,
            gradient: FillGradientOptions(enabled: gradient),
          ),
        );
        return state;
      }

      /// The windows of ink on the sheet [but] one.
      List<SheetInkWindow> othersOf(WidgetTester tester, SheetInkWindow but) =>
          [
            for (final each
                in sheetPhotoEntrance(tester)
                    .windows()
                    .whereType<SheetInkWindow>())
              if (each.id != but.id) each,
          ];

      /// Those whose cels hold any ink.
      List<String> othersInked(WidgetTester tester, SheetInkWindow but) => [
        for (final each in othersOf(tester, but))
          if (celOf(tester, each).showsSomething) each.id,
      ];

      testWidgets('🎯a tap of the bucket floods the paper the ink leaves '
          'open, every box of it — ONE undo', (tester) async {
        final (session, _) = await sheet.pump(
          tester,
          filling(CanvasTool.fill),
        );
        final window = aWindow(tester, sheet.keyPrefix);
        final steps = session.historyManager.undoCount;
        final middle = clearOf(tester, window).center;

        await tester.tapAt(sheetPaperOnScreen(tester, middle));
        await landed(tester, session, steps);

        expect(inkUnder(tester, window, middle), isTrue);
        // A page of the timesheet is one window of ink.
        expect(othersInked(tester, window), [
          for (final other in othersOf(tester, window))
            if (other.refusal == null) other.id,
        ]);
        expect(session.historyManager.undoCount, steps + 1);
        session.undo();
        await tester.pump();
        expect(inkUnder(tester, window, middle), isFalse);
        expect(othersInked(tester, window), isEmpty);
      });

      testWidgets('🎯a box of the fill\'s own shape is filled where it was '
          'drawn and nowhere else — ONE undo', (tester) async {
        final (session, _) = await sheet.pump(
          tester,
          filling(CanvasTool.fillShape),
        );
        final window = aWindow(tester, sheet.keyPrefix);
        final steps = session.historyManager.undoCount;

        final drag = await dragAcross(tester, window);
        await landed(tester, session, steps);

        final outside = drag.from - const Offset(4, 4);
        expect(inkUnder(tester, window, drag.middle), isTrue);
        expect(inkUnder(tester, window, outside), isFalse);
        expect(session.historyManager.undoCount, steps + 1);
        session.undo();
        await tester.pump();
        expect(inkUnder(tester, window, drag.middle), isFalse);
      });

      testWidgets('🎯with its gradient on, the box waits for the next drag '
          'and is laid from the colour in hand to the one behind — ONE undo',
          (tester) async {
        final (session, views) = await sheet.pump(
          tester,
          filling(CanvasTool.fillShape, gradient: true),
        );
        final window = aWindow(tester, sheet.keyPrefix);
        final steps = session.historyManager.undoCount;

        final box = await dragAcross(tester, window);
        await frames(tester);
        expect(session.historyManager.undoCount, steps, reason: 'it waits');

        await drag(tester, box.from, box.to);
        await landed(tester, session, steps);

        final near = colourUnder(
          tester,
          window,
          Offset.lerp(box.from, box.to, 0.05)!,
        );
        final far = colourUnder(
          tester,
          window,
          Offset.lerp(box.from, box.to, 0.95)!,
        );
        int green(int rgb) => (rgb >> 8) & 0xFF;
        expect(green(near), lessThan(green(far)));
        expect(session.historyManager.undoCount, steps + 1);
        expect(views, isEmpty, reason: 'neither drag moved the sheet');
      });

      testWidgets('🎯the eyedropper takes the ink it is tapped on, and of '
          'bare paper what is shown — nothing, reading the layer', (
        tester,
      ) async {
        final tool = holding(CanvasTool.brush);
        final (session, views) = await sheet.pump(tester, tool);
        final window = aWindow(tester, sheet.keyPrefix);
        final drawn = await dragAcross(tester, window);
        await frames(tester);
        final steps = session.historyManager.undoCount;
        final ink = 0xFF000000 | colourUnder(tester, window, drawn.middle);
        final bare = Offset(drawn.from.dx, drawn.to.dy);
        tool.value = tool.value.copyWith(tool: CanvasTool.eyedropper);
        await tester.pump();

        Future<void> tap(Offset at) async {
          await tester.tapAt(sheetPaperOnScreen(tester, at));
          await settleAsync(tester, () => taken.isNotEmpty);
          await frames(tester);
        }

        await tap(drawn.middle);
        expect(taken.toSet(), {ink});
        taken.clear();
        await tap(bare);
        expect(taken, hasLength(greaterThan(0)), reason: 'the paper');
        expect(taken.toSet(), isNot(contains(ink)));

        taken.clear();
        readBy = CanvasReadSource.layer;
        await tester.tapAt(sheetPaperOnScreen(tester, bare));
        await frames(tester);
        expect(taken, isEmpty, reason: 'no ink there');
        await tap(drawn.middle);
        expect(taken.toSet(), {ink});
        expect(session.historyManager.undoCount, steps);
        expect(views, isEmpty, reason: 'no tap moved the sheet');
      });

      // 🗣️F-666: an eraser adds no ink, so over a window that holds none it
      // leaves the window as it was — no undo step is made of it.
      // 🗣️유저 2026-12-30 (sheets-ink-takes-the-canvas-tools-Q1): the cut's
      // two tools.
      testWidgets('🎯the stamp lays the piece in hand along its drag, from '
          'where it is pressed — ONE undo', (tester) async {
        final (session, _) = await sheet.pump(
          tester,
          holding(CanvasTool.cutStamp),
        );
        hand.hold(aRedPiece(12));
        final window = aWindow(tester, sheet.keyPrefix);
        final steps = session.historyManager.undoCount;

        final trail = await dragAcross(tester, window);
        await landed(tester, session, steps);

        expect(colourUnder(tester, window, trail.from), 0xFF0000);
        expect(inkUnder(tester, window, trail.middle), isTrue);
        expect(
          inkUnder(tester, window, Offset(trail.from.dx, trail.to.dy)),
          isFalse,
          reason: 'off the trail',
        );
        expect(session.historyManager.undoCount, steps + 1);
        session.undo();
        await tester.pump();
        expect(inkUnder(tester, window, trail.from), isFalse);
        expect(inkUnder(tester, window, trail.middle), isFalse);
      });

      /// The pixels of every cel of the sheet that holds any, by its window.
      Map<String, Map<TileCoord, int>> inkOfAll(WidgetTester tester) => {
        for (final window in sheetPhotoEntrance(tester).windows())
          if (celOf(tester, window) case final cel when cel.showsSomething)
            window.id: {
              for (final MapEntry(key: at, value: tile) in cel.tiles.entries)
                if (tile.pixels.any((byte) => byte != 0))
                  at: Object.hashAll(tile.pixels),
            },
      };

      // 🗣️유저 2026-09-24 (confirm-button-Q2): 「일반상태=마지막 스트로크
      // 재입력」, 「그린걸 픽셀 보관해서 덮는게 … 근본적인 방법」.
      for (final (name, tool) in [
        ('a flood', CanvasTool.fill),
        ('a box and its inside', CanvasTool.shape),
        ('a stamp\'s trail', CanvasTool.cutStamp),
      ]) {
        testWidgets('🎯확정 lays $name again, whole and in every box of it '
            '— ONE undo', (tester) async {
          final inHand = filling(tool);
          inHand.value = inHand.value.copyWith(
            drawShape: CanvasShapeKind.rect,
            shapeOptions: const ShapeToolOptions(
              part: ShapePart.lineAndFill,
              type: ShapeLineType.brush,
            ),
          );
          final (session, _) = await sheet.pump(tester, inHand);
          hand.hold(aRedPiece(12));
          final window = aWindow(tester, sheet.keyPrefix);
          final steps = session.historyManager.undoCount;
          if (tool == CanvasTool.fill) {
            await tester.tapAt(
              sheetPaperOnScreen(tester, clearOf(tester, window).center),
            );
          } else {
            await dragAcross(tester, window);
          }
          await landed(tester, session, steps);
          final laid = inkOfAll(tester);
          expect(laid, isNotEmpty);
          session.undo();
          await frames(tester);
          expect(inkOfAll(tester), isEmpty, reason: '⛔premise');

          expect(last.canReinput, isTrue);
          last.reinput();
          await frames(tester);
          expect(inkOfAll(tester), laid);
          expect(session.historyManager.undoCount, steps + 1);
          session.undo();
          await frames(tester);
          expect(inkOfAll(tester), isEmpty);
        });
      }

      testWidgets('🎯a save takes the text in hand on it, and the hand keeps '
          'it', (tester) async {
        final (session, _) = await sheet.pump(tester, holding(CanvasTool.text));
        final window = aWindow(tester, sheet.keyPrefix);
        await tester.tapAt(
          sheetPaperOnScreen(tester, clearOf(tester, window).center),
        );
        await pumpFrames(tester);
        await type(tester, 'AB');
        expect(celOf(tester, window).texts, isEmpty, reason: '⛔premise');

        final cel = celReader(tester, window);
        List<String>? saved;
        unawaited(
          session.liveStrokeLanding.landAll().then((_) {
            saved = [
              for (final text in cel().texts)
                text.content.spans.single.text,
            ];
          }),
        );
        await settleAsync(tester, () => saved != null);
        expect(saved, ['AB']);
        expect(words.holdsText, isTrue);
      });

      testWidgets('🎯a save takes a flood let go of on it, not yet landed', (
        tester,
      ) async {
        final (session, _) = await sheet.pump(
          tester,
          filling(CanvasTool.fill),
        );
        final window = aWindow(tester, sheet.keyPrefix);
        final middle = clearOf(tester, window).center;
        await tester.tapAt(sheetPaperOnScreen(tester, middle));
        expect(inkUnder(tester, window, middle), isFalse, reason: '⛔premise');

        final cel = celReader(tester, window);
        final pixel = window.placement.pixelOf(middle);
        int? saved;
        unawaited(
          session.liveStrokeLanding.landAll().then(
            (_) => saved =
                surfaceRgbaInPlace(
                  cel(),
                  pixel.dx.floor(),
                  pixel.dy.floor(),
                ) ??
                0,
          ),
        );
        await settleAsync(tester, () => saved != null);
        expect(saved, isNot(0));
      });

      /// The cut in hand, a box, reading [source].
      BrushToolState cutting(
        BrushToolState from, {
        CanvasReadSource source = CanvasReadSource.layer,
        bool takesIt = false,
      }) => from.copyWith(
        tool: CanvasTool.cut,
        cutShape: CanvasShapeKind.rect,
        cutSource: source,
        cutDeletesSource: takesIt,
      );

      testWidgets('🎯the cut takes the ink its box goes round into the hand '
          '— and off the paper with 「원본 삭제」, ONE undo', (tester) async {
        final tool = filling(CanvasTool.fillShape);
        final (session, _) = await sheet.pump(tester, tool);
        final window = aWindow(tester, sheet.keyPrefix);
        final before = session.historyManager.undoCount;
        final box = await dragAcross(tester, window);
        await landed(tester, session, before);
        final steps = session.historyManager.undoCount;
        final from = Offset.lerp(box.from, box.middle, 0.5)!;

        tool.value = cutting(tool.value, takesIt: true);
        await frames(tester);
        var told = 0;
        last.addListener(() => told += 1);
        await drag(tester, from, box.to + const Offset(4, 4));
        await landed(tester, session, steps);
        expect(told, 0, reason: 'a cut\'s hole is no drawing 확정 lays again');

        final piece = hand.piece!;
        final inside =
            window.placement.pixelOf(box.to) - window.placement.pixelOf(from);
        // Its first row and column are the outline's edge, cut through.
        final first = piece.image.rgba[(piece.image.width * 2 + 2) * 4 + 3];
        expect(first, 255, reason: 'it begins with ink');
        expect(piece.image.rgba.last, 0, reason: 'past the ink is nothing');
        expect(piece.image.width, greaterThan(inside.dx.floor()));
        expect(inkUnder(tester, window, box.middle), isFalse);
        expect(
          inkUnder(tester, window, Offset.lerp(box.from, from, 0.5)!),
          isTrue,
          reason: 'outside the cut',
        );
        expect(session.historyManager.undoCount, steps + 1);
        session.undo();
        await tester.pump();
        expect(inkUnder(tester, window, box.middle), isTrue);
      });

      testWidgets('a cut round no ink says so, the hand keeping what it held '
          '— and one read as shown takes the paper too', (tester) async {
        final tool = holding(CanvasTool.cut);
        tool.value = cutting(tool.value);
        final (session, _) = await sheet.pump(tester, tool);
        final red = aRedPiece(4);
        hand.hold(red);
        final window = aWindow(tester, sheet.keyPrefix);
        final notices = cursorNotices.revision;

        await dragAcross(tester, window);
        await settleAsync(tester, () => cursorNotices.revision > notices);
        expect(cursorNotices.message, AppText.strings.noticeNothingToCut);
        expect(hand.piece, same(red));
        await tester.pump(CursorNoticeController.defaultDuration);

        final steps = session.historyManager.undoCount;
        tool.value = cutting(tool.value, source: CanvasReadSource.display);
        await frames(tester);
        await dragAcross(tester, window);
        await settleAsync(tester, () => !identical(hand.piece, red));
        await frames(tester);

        final image = hand.piece!.image;
        expect(
          // Within the outline's edge, which cuts through its pixels.
          [
            for (var y = 2; y < image.height - 2; y += 1)
              for (var x = 2; x < image.width - 2; x += 1)
                image.rgba[(y * image.width + x) * 4 + 3],
          ],
          everyElement(255),
        );
        expect(session.historyManager.undoCount, steps);
      });

      testWidgets('🎯a press of the text tool sets a text on the paper under '
          'it, seen as it is typed — ONE undo, and it is taken again by a '
          'press', (tester) async {
        final (session, _) = await sheet.pump(tester, holding(CanvasTool.text));
        final window = aWindow(tester, sheet.keyPrefix);
        final at = clearOf(tester, window).center;
        final steps = session.historyManager.undoCount;

        await tester.tapAt(sheetPaperOnScreen(tester, at));
        await pumpFrames(tester);
        expect(words.typing, isTrue);
        await type(tester, 'AB');
        final strokes = tester
            .widget<SheetInkLayer>(find.byType(SheetInkLayer))
            .strokes;
        final shown = strokes.paintedOn(window, celOf(tester, window));
        expect(shown.landingPreview?.value, isNotNull, reason: 'it is seen');
        expect(celOf(tester, window).texts, isEmpty, reason: 'and not landed');

        words.confirm();
        await pumpFrames(tester);
        final text = celOf(tester, window).texts.single;
        expect(text.content.spans.single.text, 'AB');
        expect(
          text.content.anchor.x,
          closeTo(window.placement.pixelOf(at).dx, 1),
        );
        expect(session.historyManager.undoCount, steps + 1);

        await tester.tapAt(
          sheetPaperOnScreen(tester, at) + const Offset(3, 3),
        );
        await pumpFrames(tester);
        expect(words.holdsText, isTrue);
        expect(words.tool!.session!.textId, text.id);
        words.confirm();
        await pumpFrames(tester);

        session.undo();
        await tester.pump();
        expect(celOf(tester, window).texts, isEmpty);
      });

      // 🗣️유저 2027-01-02 (sheets-ink-takes-the-canvas-tools-Q10): 「지금대로
      // — 칸의 테두리에서 잘린다」. ⛔Not the stroke's law, which goes on into
      // the next box (F-756). A page of the timesheet is one box.
      if (sheet.keyPrefix != 'timesheet') {
        testWidgets('🎯a text typed past the box it is set in is cut at its '
            'edge: no other box holds any of it, nor shows it', (tester) async {
          final tool = holding(CanvasTool.text);
          final (session, _) = await (sheet.keyPrefix == 'conte'
              ? pumpConte(tester, tool, [
                  for (final cut in ['38', '39'])
                    conteCut(cut, [conteRow(cut)]),
                ], active: '38')
              : sheet.pump(tester, tool));
          final windows = sheetPhotoEntrance(tester).windows();
          SheetWindow? boxAt(Offset at) =>
              switch (sheetInkOwnerAt(windows, at)) {
                final box? when box.refusal == null => box,
                _ => null,
              };
          // Just inside a box, and the box beside it on the right or below.
          final (:at, :box, :beside) = [
            for (final box in windows.whereType<SheetInkWindow>())
              for (final along in const [0.5, 0.2, 0.8])
                for (final (edge, out) in [
                  (
                    box.documentRect.topRight +
                        Offset(0, box.documentRect.height * along),
                    const Offset(1, 0),
                  ),
                  (
                    box.documentRect.bottomLeft +
                        Offset(box.documentRect.width * along, 0),
                    const Offset(0, 1),
                  ),
                ])
                  if (boxAt(edge - out * 6)?.id == box.id)
                    if (boxAt(edge + out * 8) case final beside?
                        when beside.id != box.id)
                      (at: edge - out * 6, box: box, beside: beside),
          ].first;
          await tester.tapAt(sheetPaperOnScreen(tester, at));
          await pumpFrames(tester);
          await type(tester, 'ABCDEFGH\nABCDEFGH\nABCDEFGH');
          words.confirm();
          await pumpFrames(tester);

          final cel = celOf(tester, box);
          final letters = cel.copyWith(
            tiles: cel.texts.single.plate,
            texts: const [],
          );
          bool lettered(Offset paper) {
            final pixel = box.placement.pixelOf(paper);
            final rgba = surfaceRgbaInPlace(
              letters,
              pixel.dx.floor(),
              pixel.dy.floor(),
            );
            return (rgba ?? 0) & 0xFF == 0xFF;
          }

          Offset aLetterIn(SheetWindow window) {
            final rect = window.documentRect;
            return [
              for (var y = rect.top + 2; y < rect.bottom - 2; y += 0.5)
                for (var x = rect.left + 2; x < rect.right - 2; x += 0.5)
                  Offset(x, y),
            ].firstWhere(
              (at) => lettered(at) && boxAt(at)?.id == window.id,
            );
          }

          final inside = aLetterIn(box);
          final past = aLetterIn(beside);
          for (final other in windows) {
            if (other.id != box.id) {
              final held = celOf(tester, other);
              expect(held.texts, isEmpty, reason: other.id);
              expect(held.showsSomething, isFalse, reason: other.id);
            }
          }

          await take(tester, tool, CanvasTool.eyedropper);
          Future<Set<int>> shownAt(Offset paper) async {
            taken.clear();
            await tester.tapAt(sheetPaperOnScreen(tester, paper));
            await settleAsync(tester, () => taken.isNotEmpty);
            await frames(tester);
            return taken.toSet();
          }

          final withIt = (await shownAt(inside), await shownAt(past));
          session.undo();
          await frames(tester);
          final without = (await shownAt(inside), await shownAt(past));
          expect(withIt.$1, isNot(without.$1), reason: '⛔liveness');
          expect(withIt.$2, without.$2);
        });
      }

      // A letter is ink (R9-rest, 유저 2026-10-06: 「셀의 그림이랑 정확히
      // 동일」), for what reads a sheet as for what reads the canvas.
      testWidgets('🎯a letter on the paper is what the eyedropper takes, in '
          'a cut of what is shown, and where the bucket stops', (tester) async {
        readBy = CanvasReadSource.layer;
        final tool = filling(CanvasTool.text);
        final (session, _) = await sheet.pump(tester, tool);
        final window = aWindow(tester, sheet.keyPrefix);
        final rect = clearOf(tester, window);
        await tester.tapAt(sheetPaperOnScreen(tester, rect.center));
        await pumpFrames(tester);
        await type(tester, 'AB');
        words.confirm();
        await pumpFrames(tester);

        final cel = celOf(tester, window);
        final letters = cel.copyWith(
          tiles: cel.texts.single.plate,
          texts: const [],
        );
        int? at(Offset paper) {
          final pixel = window.placement.pixelOf(paper);
          return surfaceRgbaInPlace(
            letters,
            pixel.dx.floor(),
            pixel.dy.floor(),
          );
        }

        // Well inside a letter: as far as two pixels of it, it is solid.
        final pixel = 1 /
            (window.placement.pixelOf(const Offset(1, 0)).dx -
                window.placement.pixelOf(Offset.zero).dx);
        final solid = [
          for (var y = -40; y < 120; y += 1)
            for (var x = -40; x < 120; x += 1)
              rect.center + Offset(x * pixel, y * pixel),
        ].firstWhere(
          (point) => [
            for (var y = -2; y <= 2; y += 1)
              for (var x = -2; x <= 2; x += 1)
                at(point + Offset(x * pixel, y * pixel)),
          ].every((rgba) => (rgba ?? 0) & 0xFF == 0xFF),
        );

        await take(tester, tool, CanvasTool.eyedropper);
        await tester.tapAt(sheetPaperOnScreen(tester, solid));
        await settleAsync(tester, () => taken.isNotEmpty);
        await frames(tester);
        final colour = at(solid)! >> 8;
        expect(taken.toSet(), {0xFF000000 | colour});

        tool.value = cutting(tool.value, source: CanvasReadSource.display);
        await frames(tester);
        final around = Offset(rect.width / 8, rect.height / 8);
        await drag(tester, solid - around, solid + around);
        await settleAsync(tester, () => hand.piece != null);
        final image = hand.piece!.image;
        final middle =
            (image.height ~/ 2 * image.width + image.width ~/ 2) * 4;
        expect(image.rgba.sublist(middle, middle + 4), [
          colour >> 16,
          (colour >> 8) & 0xFF,
          colour & 0xFF,
          0xFF,
        ]);

        await take(tester, tool, CanvasTool.fill);
        final steps = session.historyManager.undoCount;
        final beside = rect.center - Offset(rect.width / 4, rect.height / 4);
        await tester.tapAt(sheetPaperOnScreen(tester, beside));
        await landed(tester, session, steps);
        expect(inkUnder(tester, window, beside), isTrue);
        expect(inkUnder(tester, window, solid), isFalse);
      });

      testWidgets('an eraser drag over a window that holds no ink makes no '
          'step — over ink, one', (tester) async {
        final tool = holding(CanvasTool.eraser);
        final (session, _) = await sheet.pump(tester, tool);
        final window = aWindow(tester, sheet.keyPrefix);
        final history = session.historyManager;
        final steps = history.undoCount;

        await dragAcross(tester, window);
        await frames(tester);
        expect(history.undoCount, steps, reason: 'nothing to erase');

        tool.value = tool.value.copyWith(tool: CanvasTool.brush);
        await tester.pump();
        final drag = await dragAcross(tester, window);
        await frames(tester);
        expect(inkUnder(tester, window, drag.middle), isTrue);
        tool.value = tool.value.copyWith(tool: CanvasTool.eraser);
        await tester.pump();
        await dragAcross(tester, window);
        await frames(tester);
        expect(history.undoCount, steps + 2, reason: 'the line, then erased');
      });

      testWidgets('a window cuts what is drawn on it to what it keeps while '
          'it is drawn, not only where it lands', (tester) async {
        await sheet.pump(tester, holding(CanvasTool.shape));
        final window = aWindow(tester, sheet.keyPrefix);
        final view = tester.widget<InteractiveBrushEditCanvasView>(
          find.byKey(ValueKey<String>('${sheet.keyPrefix}-ink-${window.id}')),
        );
        expect(view.selectionNow!(), isNotNull);
      });

      testWidgets('the brush wears its own tip — and a tool the sheet does '
          'not run wears none', (tester) async {
        final tool = holding(CanvasTool.brush);
        tool.value = tool.value.copyWith(size: 80);
        await sheet.pump(tester, tool);
        final tip = find.byKey(const ValueKey<String>('brush-cursor-overlay'));
        Size extent() => tester.widget<ToolCursorSprite>(tip).look.extent;
        final big = extent();

        tool.value = tool.value.copyWith(size: 8);
        await tester.pump();
        expect(
          extent().width,
          lessThan(big.width),
          reason: 'the brush in hand, not the brush\'s defaults',
        );

        tool.value = tool.value.copyWith(tool: CanvasTool.guide);
        await tester.pump();
        expect(tip, findsNothing, reason: 'a press here moves the sheet');
      });

      // What a press does is asked again when the tool in hand changes —
      // and only then (a-tool-change-lets-the-sheet-panels-dock-image-go,
      // 11-22: the panel was built again for a tool change it answered the
      // same).
      testWidgets('🚨a tool changed in hand changes what a press does: the '
          'brush draws, then the guide tool moves the sheet', (tester) async {
        final tool = holding(CanvasTool.guide);
        final (_, views) = await sheet.pump(tester, tool);
        final window = aWindow(tester, sheet.keyPrefix);
        final tip = find.byKey(const ValueKey<String>('brush-cursor-overlay'));
        expect(tip, findsNothing);

        tool.value = tool.value.copyWith(tool: CanvasTool.brush);
        await tester.pump();
        expect(tip, findsOneWidget, reason: 'the panel runs the brush');
        final drawn = await dragAcross(tester, window);
        await frames(tester);
        expect(inkUnder(tester, window, drawn.middle), isTrue);
        expect(views, isEmpty, reason: 'the brush drew, nothing moved');

        tool.value = tool.value.copyWith(tool: CanvasTool.guide);
        await tester.pump();
        await dragAcross(tester, window);
        await frames(tester);
        expect(views, isNotEmpty, reason: 'the guide tool moved the sheet');
      });

      testWidgets('🚨the brush switched on under the brush in hand draws, '
          'and switched off moves the sheet', (tester) async {
        brushOn.value = false;
        final (_, views) = await sheet.pump(
          tester,
          holding(CanvasTool.brush),
        );
        final tip = find.byKey(const ValueKey<String>('brush-cursor-overlay'));
        expect(tip, findsNothing);

        brushOn.value = true;
        await frames(tester);
        expect(tip, findsOneWidget, reason: 'the panel runs the brush');
        final window = aWindow(tester, sheet.keyPrefix);
        final drawn = await dragAcross(tester, window);
        await frames(tester);
        expect(inkUnder(tester, window, drawn.middle), isTrue);
        expect(views, isEmpty, reason: 'the brush drew, nothing moved');

        brushOn.value = false;
        await frames(tester);
        expect(tip, findsNothing, reason: 'the panel runs no tool');
        await dragAcross(tester, window);
        await frames(tester);
        expect(views, isNotEmpty, reason: 'the brush off, the sheet moved');
      });

      for (final tool in [
        for (final tool in CanvasTool.values)
          if (!runs.contains(tool)) tool,
      ]) {
        for (final kind in const [
          PointerDeviceKind.mouse,
          PointerDeviceKind.touch,
        ]) {
          testWidgets('a ${kind.name} drag of the ${tool.name} tool, which '
              'has nothing on a sheet to act on, moves the sheet and lays '
              'nothing', (tester) async {
            final (_, views) = await sheet.pump(tester, holding(tool));
            final window = aWindow(tester, sheet.keyPrefix);

            final drag = await dragAcross(tester, window, kind: kind);
            await frames(tester);

            expect(views, isNotEmpty, reason: 'the sheet moved');
            expect(inkUnder(tester, window, drag.from), isFalse);
            expect(inkUnder(tester, window, drag.middle), isFalse);
          });
        }
      }
    });
  }

  /// Turns the page of [keyPrefix]'s sheet four times, [page]'s off the
  /// screen.
  Future<void> turnAwayFrom(
    WidgetTester tester,
    SheetWindow page,
    String keyPrefix,
  ) async {
    final next = find.byKey(ValueKey<String>('$keyPrefix-next-page-button'));
    for (var turn = 0; turn < 4; turn += 1) {
      await tester.tap(next);
      await frames(tester);
    }
    final up = tester.widget<SheetInkLayer>(find.byType(SheetInkLayer)).windows;
    expect(
      up.map((window) => window.id),
      isNot(contains(page.id)),
      reason: 'premise: its page is off the screen',
    );
  }

  // The page the pixels were lifted off may be off the screen by the time
  // they land: they come down on it all the same.
  testWidgets('🎯what is carried while the timesheet\'s page is turned lands '
      'on the page it was carried over — ONE undo', (tester) async {
    final project = createDefaultProject();
    final track = project.tracks.first;
    final tool = holding(CanvasTool.brush);
    final (session, _) = await pumpTimesheet(
      tester,
      tool,
      project: project.copyWith(
        tracks: [
          track.copyWith(
            cuts: [track.cuts.first.copyWith(duration: 150 * 6)],
          ),
        ],
      ),
    );
    final page = aWindow(tester, 'timesheet');
    final line = await dragAcross(tester, page);
    await frames(tester);
    await take(tester, tool, CanvasTool.move);
    final by = Offset(page.documentRect.width / 6, 0);
    await carry(tester, line.middle, by);

    await turnAwayFrom(tester, page, 'timesheet');
    final steps = session.historyManager.undoCount;
    await confirmed(tester);

    expect(inkUnder(tester, page, line.middle), isFalse);
    expect(inkUnder(tester, page, line.middle + by), isTrue);
    expect(session.historyManager.undoCount, steps + 1);
    session.undo();
    await frames(tester);
    expect(inkUnder(tester, page, line.middle), isTrue);
    expect(inkUnder(tester, page, line.middle + by), isFalse);
  });

  /// Two cuts, each with a sheet of its own.
  Project twoCuts() => Project(
    id: const ProjectId('two-cuts'),
    name: 'Two',
    createdAt: DateTime.utc(2027),
    tracks: [
      Track(
        id: const TrackId('first'),
        name: 'V1',
        cuts: [
          for (final id in const ['38', '39'])
            conteCut(id, [conteRow(id)]),
        ],
      ),
    ],
  );

  // The canvas's law of a walk (F-86 · F-564), which this sheet's box takes
  // too: what the hand held is let go where it was, and the box goes on over
  // the ink of the cut come to.
  for (final (name, keyPrefix, pump) in [
    ('timesheet', 'timesheet', pumpTimesheet),
    ('봉투', 'envelope', pumpEnvelope),
  ]) {
    testWidgets('🚨a box open over a cut\'s $name as another cut is stood on '
        'lands that one\'s ink on its own, and leaves the first\'s as it was', (
      tester,
    ) async {
      final tool = holding(CanvasTool.brush);
      final (session, _) = await pump(tester, tool, project: twoCuts());
      Future<void> standOn(String cut) async {
        session.selectCut(CutId(cut));
        await frames(tester);
      }

      await standOn('39');
      final second = aWindow(tester, keyPrefix);
      await dragAcross(tester, second);
      await frames(tester);
      await standOn('38');
      final first = aWindow(tester, keyPrefix);
      expect(first.key, isNot(second.key), reason: 'premise: its own sheet');
      final line = await dragAcross(tester, first);
      await frames(tester);
      await take(tester, tool, CanvasTool.move);
      final by = Offset(first.documentRect.width / 6, 0);
      await carry(tester, line.middle, by);

      await standOn('39');
      final steps = session.historyManager.undoCount;
      ({bool here, bool there}) inkOf(SheetInkWindow window) => (
        here: inkUnder(tester, window, line.middle),
        there: inkUnder(tester, window, line.middle + by),
      );
      expect(inkOf(second), (here: true, there: false));
      await confirmed(tester);
      expect(inkOf(first), (here: true, there: false));
      expect(inkOf(second), (here: false, there: true));
      expect(session.historyManager.undoCount, steps + 1);
    });
  }

  group('the conte', () {
    /// A cut whose conte row lost every block: its band has none to write
    /// in.
    Cut blockless(String id) => conteCut(id, [
      conteRow(id).copyWith(frames: const [], timeline: const {}),
    ]);

    /// A cut drawn on its animation row alone, with no conte row to draw in.
    Cut rowless(String id) =>
        conteCut(id, [conteRow(id).copyWith(kind: LayerKind.animation)]);

    /// With 「프레임 자동 생성」 as [makes] says: off, a band with no block
    /// takes no pen.
    void makingBlocks(bool makes) {
      final input = AppInput.settings.value;
      AppInput.settings.value = input.copyWith(autoCreateFrameOnDraw: makes);
      addTearDown(() => AppInput.settings.value = input);
    }

    /// A point of the window that refuses the pen, away from its picture,
    /// where it is the window on top.
    Offset onTheRefusingBand(WidgetTester tester) {
      final windows = sheetPhotoEntrance(tester).windows();
      final band = windows.firstWhere((window) => window.refusal != null);
      final at = Offset(
        band.documentRect.right - 30,
        band.documentRect.center.dy,
      );
      expect(sheetInkOwnerAt(windows, at), same(band), reason: 'premise');
      return at;
    }

    SheetPictureWindow pictureOf(WidgetTester tester, String cut) =>
        sheetPhotoEntrance(tester)
            .windows()
            .whereType<SheetPictureWindow>()
            .firstWhere((window) => window.key.cutId == CutId(cut));

    /// Paper point [paper] on the canvas [window]'s picture prints.
    Offset canvasOf(SheetPictureWindow window, Offset paper) =>
        MatrixUtils.transformPoint(
          Matrix4.inverted(window.picture.canvasToPaper),
          paper,
        );

    ValueNotifier<BrushToolState> thinShapes() {
      final tool = holding(CanvasTool.shape);
      tool.value = tool.value.copyWith(size: 4);
      return tool;
    }

    testWidgets('under the shape tool, a band that takes no pen says why — '
        'once, as it says it to the brush — and takes no shape', (
      tester,
    ) async {
      makingBlocks(false);
      final (session, _) = await pumpConte(tester, holding(CanvasTool.shape), [
        conteCut('38', [conteRow('38')]),
        blockless('39'),
      ], active: '38');
      final at = onTheRefusingBand(tester);
      final steps = session.historyManager.undoCount;
      final notices = cursorNotices.revision;

      await drag(tester, at, at + const Offset(-20, 10));

      expect(cursorNotices.revision, notices + 1);
      expect(
        cursorNotices.message,
        AppStrings.of(
          session.languageSettings.value.programLanguage,
        ).noticeNoFrameHere,
      );
      expect(session.historyManager.undoCount, steps);
      await tester.pump(CursorNoticeController.defaultDuration);
    });

    // 🗣️유저 2026-12-30 (F-756): 「그냥 한 스트로크에서 다른칸. 더 넘어서
    // 그림칸까지 이어지게하고싶음 … 물론 언두한번에 돌아가고. 다른칸에도
    // 그려지고」, Q1 · Q2 「칸마다 제 굵기로, 옆칸에만」 — a shape as a stroke.
    for (final (
          name: name,
          part: part,
          withTheBrush: withTheBrush,
          gradient: gradient,
        )
        in const [
          (
            name: 'a line of the brush',
            part: ShapePart.line,
            withTheBrush: true,
            gradient: false,
          ),
          (
            name: 'a plain line',
            part: ShapePart.line,
            withTheBrush: false,
            gradient: false,
          ),
          (
            name: 'an inside',
            part: ShapePart.fill,
            withTheBrush: true,
            gradient: false,
          ),
          (
            name: 'a line over its inside',
            part: ShapePart.lineAndFill,
            withTheBrush: true,
            gradient: false,
          ),
          (
            name: 'a line over the gradient of the drag after it',
            part: ShapePart.lineAndFill,
            withTheBrush: true,
            gradient: true,
          ),
          (
            name: 'a plain line over the gradient of the drag after it',
            part: ShapePart.lineAndFill,
            withTheBrush: false,
            gradient: true,
          ),
        ]) {
      for (final fromThePicture in const [true, false]) {
        final way = fromThePicture
            ? 'out of a picture onto'
            : 'into a picture from';
        testWidgets('🎯a box of $name drawn $way the paper beside it is laid '
            'in both, its own part in each — ONE undo', (tester) async {
          final tool = holding(CanvasTool.shape);
          tool.value = tool.value.copyWith(
            size: 4,
            drawShape: CanvasShapeKind.rect,
            shapeOptions: ShapeToolOptions(
              part: part,
              type: withTheBrush
                  ? ShapeLineType.brush
                  : ShapeLineType.plain,
              size: 4,
              gradient: FillGradientOptions(enabled: gradient),
            ),
          );
          final (session, _) = await pumpConte(tester, tool, [
            conteCut('38', [conteRow('38')]),
          ], active: '38');
          final picture = pictureOf(tester, '38');
          final slot = picture.slot;
          final inPicture = slot.center;
          final onPaper = Offset(
            slot.right + slot.width / 4,
            slot.center.dy + slot.height / 5,
          );
          final windows = sheetPhotoEntrance(tester).windows();
          final band = sheetInkOwnerAt(windows, onPaper)!;
          expect(band, isA<SheetInkWindow>(), reason: 'premise');
          final steps = session.historyManager.undoCount;

          final (from, to) = fromThePicture
              ? (inPicture, onPaper)
              : (onPaper, inPicture);
          await drag(tester, from, to);
          await frames(tester);
          if (gradient) {
            expect(session.historyManager.undoCount, steps, reason: 'waits');
            await drag(tester, from, to);
          }
          await landed(tester, session, steps);

          // The edge the box has in each, a hair inside it, and the middle
          // of its part there.
          final edge = onPaper.dy - 0.3;
          final middle = (inPicture.dy + onPaper.dy) / 2;
          final here = (inPicture.dx + slot.right) / 2;
          final there = (slot.right + onPaper.dx) / 2;
          bool paperInk(double x, double y) =>
              inkUnder(tester, band as SheetInkWindow, Offset(x, y));
          bool pictureInk(double x, double y) =>
              celInkAt(tester, picture, canvasOf(picture, Offset(x, y)));
          ({bool edge, bool middle}) inThePicture() => (
            edge: pictureInk(here, edge),
            middle: pictureInk(here, middle),
          );
          ({bool edge, bool middle}) onThePaper() =>
              (edge: paperInk(there, edge), middle: paperInk(there, middle));
          final laid = (edge: true, middle: part.laysFill);
          expect(inThePicture(), laid);
          expect(onThePaper(), laid);
          expect(
            (
              thePapersPart: pictureInk(there, edge),
              thePicturesPart: paperInk(here, edge),
            ),
            (thePapersPart: false, thePicturesPart: false),
            reason: 'each keeps only what it shows',
          );
          expect(session.historyManager.undoCount, steps + 1);

          session.undo();
          await tester.pump();
          const none = (edge: false, middle: false);
          expect((inThePicture(), onThePaper()), (none, none));
        });
      }
    }

    testWidgets('🎯a stamp over a picture\'s edge lays its own part in each '
        '— ONE undo', (tester) async {
      final (session, _) = await pumpConte(
        tester,
        holding(CanvasTool.cutStamp),
        [
          conteCut('38', [conteRow('38')]),
        ],
        active: '38',
      );
      hand.hold(aRedPiece(80));
      final picture = pictureOf(tester, '38');
      final slot = picture.slot;
      // Past the ring the paper keeps under it ([sheetInkApron]).
      final from = Offset(slot.right - 6, slot.center.dy);
      final onPaper = Offset(slot.right + 2, slot.center.dy);
      final band =
          sheetInkOwnerAt(sheetPhotoEntrance(tester).windows(), onPaper)!
              as SheetInkWindow;
      final steps = session.historyManager.undoCount;

      await drag(tester, from, from);
      await landed(tester, session, steps);

      bool inThePicture() => celInkAt(tester, picture, canvasOf(picture, from));
      expect((inThePicture(), inkUnder(tester, band, onPaper)), (true, true));
      expect(inkUnder(tester, band, from), isFalse, reason: 'the picture\'s');
      expect(session.historyManager.undoCount, steps + 1);
      session.undo();
      await tester.pump();
      expect((inThePicture(), inkUnder(tester, band, onPaper)), (
        false,
        false,
      ));
    });

    // 🗣️유저 2026-12-30 (-Q2): 「그림칸 안에서 칠하는거랑 밖에서 칠하는건
    // 나누는게」 — a selection too: one begun in a picture is that picture's,
    // on its own canvas, and one begun on the paper takes no picture's.
    testWidgets('🎯a selection begun in a picture stands on its canvas, and '
        'one begun beside it on the paper — each keeping what is drawn to '
        'itself', (tester) async {
      final tool = holding(CanvasTool.select);
      final (session, _) = await pumpConte(tester, tool, [
        conteCut('38', [conteRow('38')]),
      ], active: '38');
      final picture = pictureOf(tester, '38');
      final slot = picture.slot;
      final quarter = Offset(slot.width / 4, slot.height / 4);

      await drag(tester, slot.center - quarter, slot.center + quarter);
      final inThePicture = selection.now.region!;
      final bounds = inThePicture.selectedBounds;
      final corner = canvasOf(picture, slot.center - quarter);
      expect(bounds.left, closeTo(corner.dx, 1.5));
      expect(bounds.top, closeTo(corner.dy, 1.5));

      await take(tester, tool, CanvasTool.brush);
      await drag(
        tester,
        slot.centerLeft + const Offset(4, 0),
        slot.centerRight - const Offset(4, 0),
      );
      await frames(tester);
      bool inkAt(Offset paper) =>
          celInkAt(tester, picture, canvasOf(picture, paper));
      expect((inkAt(slot.center), inkAt(slot.centerLeft + quarter / 2)), (
        true,
        false,
      ));

      // The tool adds unless told otherwise: on another stage it begins
      // anew.
      await take(tester, tool, CanvasTool.select);
      final onPaper = Offset(slot.right + 3, slot.center.dy - 8);
      final to = onPaper + const Offset(20, 16);
      await drag(tester, onPaper, to);
      final onThePaper = selection.now.region!;
      expect(onThePaper.selectedBounds.right - onThePaper.selectedBounds.left,
          isNot(closeTo(bounds.right - bounds.left, 1)));

      session.undo();
      await frames(tester);
      expect(selection.now.region, inThePicture, reason: 'back on its stage');
      await take(tester, tool, CanvasTool.brush);
      final steps = session.historyManager.undoCount;
      await drag(tester, onPaper, to);
      await frames(tester);
      expect(
        session.historyManager.undoCount,
        steps,
        reason: 'the picture is what is selected, not the paper',
      );
    });

    /// Cut 38's one drawing exposed twice: two pictures of one cel.
    Cut exposedTwice() => conteCut('38', [
      conteRow('38').copyWith(
        timeline: {
          for (final start in const [0, 3])
            start: const TimelineExposure.drawing(
              FrameId('sb-38-f'),
              length: 3,
            ),
        },
      ),
    ]);

    /// The second of [exposedTwice]'s pictures, down the paper.
    SheetPictureWindow theSecond(WidgetTester tester) {
      final both = [
        for (final picture
            in sheetPhotoEntrance(tester)
                .windows()
                .whereType<SheetPictureWindow>())
          if (picture.key.cutId == const CutId('38')) picture,
      ]..sort((a, b) => a.slot.top.compareTo(b.slot.top));
      expect(both, hasLength(2), reason: 'premise');
      expect(both.first.key, both.last.key, reason: 'premise: one cel');
      return both.last;
    }

    testWidgets('🎯a selection begun in the second picture of a drawing '
        'exposed twice stands in the second', (tester) async {
      await pumpConte(tester, holding(CanvasTool.select), [
        exposedTwice(),
      ], active: '38');
      final picture = theSecond(tester);
      final slot = picture.slot;
      final quarter = Offset(slot.width / 4, slot.height / 4);

      await drag(tester, slot.center - quarter, slot.center + quarter);

      final bounds = selection.now.region!.selectedBounds;
      final (from, to) = (
        canvasOf(picture, slot.center - quarter),
        canvasOf(picture, slot.center + quarter),
      );
      expect(bounds.left, closeTo(from.dx, 1.5));
      expect(bounds.top, closeTo(from.dy, 1.5));
      expect(bounds.right, closeTo(to.dx, 1.5));
      expect(bounds.bottom, closeTo(to.dy, 1.5));
    });

    testWidgets('🎯a text set in the second picture of a drawing exposed '
        'twice is taken and moved there', (tester) async {
      await pumpConte(tester, holding(CanvasTool.text), [
        exposedTwice(),
      ], active: '38');
      final picture = theSecond(tester);
      final at = picture.slot.center;
      await tester.tapAt(sheetPaperOnScreen(tester, at));
      await pumpFrames(tester);
      await type(tester, 'A');
      words.confirm();
      await pumpFrames(tester);
      CanvasPoint stands() =>
          celOf(tester, picture).texts.single.content.anchor;
      final was = stands();

      final by = Offset(picture.slot.width / 8, 0);
      final on = at + const Offset(1, 1);
      await drag(tester, on, on + by);
      words.confirm();
      await pumpFrames(tester);

      final onTheCanvas = canvasOf(picture, on + by) - canvasOf(picture, on);
      expect(stands().x - was.x, closeTo(onTheCanvas.dx, 2));
      expect(stands().y - was.y, closeTo(0, 2));
    });

    testWidgets('🎯what is selected in a picture goes on being what is kept '
        'once the picture is laid elsewhere on the paper', (tester) async {
      final tool = holding(CanvasTool.select);
      final (session, _) = await pumpConte(tester, tool, [
        conteCut('37', [conteRow('37')]),
        conteCut('38', [conteRow('38')]),
      ], active: '38');
      final before = pictureOf(tester, '38').slot;
      final quarter = Offset(before.width / 4, before.height / 4);
      await drag(tester, before.center - quarter, before.center + quarter);
      await take(tester, tool, CanvasTool.brush);
      // A stroke, so that what is selected is found where it lies now.
      await drag(tester, before.center, before.center + const Offset(4, 0));
      await frames(tester);

      final track = session.activeTrack;
      session.cutCommandCoordinator.commitCutMoveReorder(
        trackId: track.id,
        order: [track.cuts[1].id, track.cuts[0].id],
        beforeGaps: const {},
        afterGaps: const {},
      );
      session
        ..refreshAfterCutCommand()
        ..notifyChanged();
      await frames(tester);
      final picture = pictureOf(tester, '38');
      final slot = picture.slot;
      expect(slot, isNot(before), reason: 'premise');

      final row = Offset(0, slot.height / 8);
      await drag(
        tester,
        slot.centerLeft + row + const Offset(4, 0),
        slot.centerRight + row - const Offset(4, 0),
      );
      await frames(tester);
      bool inkAt(Offset paper) =>
          celInkAt(tester, picture, canvasOf(picture, paper));
      expect(
        (
          inside: inkAt(slot.center + row),
          outside: inkAt(slot.centerLeft + row + quarter / 2),
        ),
        (inside: true, outside: false),
      );
    });

    testWidgets('what is put down on a band that takes no pen has the band '
        'say why', (tester) async {
      makingBlocks(false);
      final tool = holding(CanvasTool.fillShape);
      tool.value = tool.value.copyWith(fillShape: CanvasShapeKind.rect);
      final (session, _) = await pumpConte(tester, tool, [
        conteCut('38', [conteRow('38')]),
        blockless('39'),
      ], active: '38');
      final slot = pictureOf(tester, '38').slot;
      final beside = Offset(slot.right + 40, slot.center.dy);
      const half = Offset(20, 20);
      final before = session.historyManager.undoCount;
      await drag(tester, beside - half, beside + half);
      await landed(tester, session, before);
      await take(tester, tool, CanvasTool.select);
      await drag(tester, beside - half * 1.5, beside + half * 1.5);
      await take(tester, tool, CanvasTool.move);
      final notices = cursorNotices.revision;

      await carry(tester, beside, onTheRefusingBand(tester) - beside);
      await confirmed(tester);

      expect(cursorNotices.revision, greaterThan(notices));
      expect(
        cursorNotices.message,
        AppStrings.of(
          session.languageSettings.value.programLanguage,
        ).noticeNoFrameHere,
      );
      await tester.pump(CursorNoticeController.defaultDuration);
    });

    testWidgets('🎯what is selected on the paper goes on into the box it is '
        'carried to, and leaves the one it came from — ONE undo', (
      tester,
    ) async {
      final tool = holding(CanvasTool.fillShape);
      tool.value = tool.value.copyWith(fillShape: CanvasShapeKind.rect);
      final (session, _) = await pumpConte(tester, tool, [
        conteCut('38', [conteRow('38')]),
      ], active: '38');
      final picture = pictureOf(tester, '38');
      final slot = picture.slot;
      final beside = Offset(slot.right + 40, slot.center.dy);
      const half = Offset(20, 20);
      final band =
          sheetInkOwnerAt(sheetPhotoEntrance(tester).windows(), beside)!
              as SheetInkWindow;
      final before = session.historyManager.undoCount;
      await drag(tester, beside - half, beside + half);
      await landed(tester, session, before);

      await take(tester, tool, CanvasTool.select);
      await drag(tester, beside - half * 1.5, beside + half * 1.5);
      await take(tester, tool, CanvasTool.move);
      final steps = session.historyManager.undoCount;
      await carry(tester, beside, slot.center - beside);
      await confirmed(tester);

      ({bool paper, bool picture}) ink() => (
        paper: inkUnder(tester, band, beside),
        picture: celInkAt(tester, picture, canvasOf(picture, slot.center)),
      );
      expect(ink(), (paper: false, picture: true));
      expect(session.historyManager.undoCount, steps + 1);
      session.undo();
      await frames(tester);
      expect(ink(), (paper: true, picture: false));
    });

    // The stroke's law (F-756) where a selection lands: each box its own
    // share, and none past what is seen of the canvas.
    testWidgets('🎯what is put down across a picture\'s edge leaves each its '
        'own share, and none on the canvas past the camera — ONE undo', (
      tester,
    ) async {
      final tool = holding(CanvasTool.fillShape);
      tool.value = tool.value.copyWith(fillShape: CanvasShapeKind.rect);
      final (session, _) = await pumpConte(tester, tool, [
        conteCut('38', [conteRow('38')]).copyWith(
          camera: CutCamera(
            keyframes: {
              0: CameraPose(center: CanvasPoint(x: 320, y: 180), scale: 0.25),
            },
          ),
        ),
      ], active: '38');
      final picture = pictureOf(tester, '38');
      final slot = picture.slot;
      final edge = Offset(slot.right, slot.center.dy);
      expect(
        canvasOf(picture, edge).dx,
        lessThan(conteCanvas.width - 40),
        reason: 'premise: the canvas goes on past the camera',
      );
      final beside = edge + const Offset(40, 0);
      const half = Offset(20, 20);
      final band =
          sheetInkOwnerAt(sheetPhotoEntrance(tester).windows(), beside)!
              as SheetInkWindow;
      final before = session.historyManager.undoCount;
      await drag(tester, beside - half, beside + half);
      await landed(tester, session, before);
      await take(tester, tool, CanvasTool.select);
      await drag(tester, beside - half * 1.5, beside + half * 1.5);
      await take(tester, tool, CanvasTool.move);
      final steps = session.historyManager.undoCount;
      await carry(tester, beside, edge - beside);
      await confirmed(tester);

      final (inIt, pastIt) = (
        edge - const Offset(4, 0),
        edge + const Offset(4, 0),
      );
      ({bool picture, bool past, bool paper, bool under, bool left}) ink() => (
        picture: celInkAt(tester, picture, canvasOf(picture, inIt)),
        past: celInkAt(tester, picture, canvasOf(picture, pastIt)),
        paper: inkUnder(tester, band, pastIt),
        under: inkUnder(tester, band, inIt),
        left: inkUnder(tester, band, beside),
      );
      expect(ink(), (
        picture: true,
        past: false,
        paper: true,
        under: false,
        left: false,
      ));
      expect(session.historyManager.undoCount, steps + 1);
      session.undo();
      await frames(tester);
      expect(ink(), (
        picture: false,
        past: false,
        paper: false,
        under: false,
        left: true,
      ));
    });

    /// Cut 38 with a conte row and 39 with none, a stroke on whose picture
    /// makes the row — with [tool] in hand.
    Future<EditorSessionManager> besideACutWithNone(
      WidgetTester tester,
      ValueNotifier<BrushToolState> tool,
    ) async {
      final input = AppInput.settings.value;
      AppInput.settings.value = input.copyWith(autoCreateFrameOnDraw: true);
      addTearDown(() => AppInput.settings.value = input);
      final (session, _) = await pumpConte(tester, tool, [
        conteCut('38', [conteRow('38')]),
        rowless('39'),
      ], active: '38');
      return session;
    }

    /// The conte row of cut 39, and the pixels its picture draws in.
    ({Layer? row, Map<TileCoord, int> ink}) madeIn(
      WidgetTester tester,
      EditorSessionManager session,
    ) => (
      row: storyboardLayerForCut(session.cutById(const CutId('39'))!),
      ink: {
        for (final MapEntry(key: at, value: tile)
            in celOf(tester, pictureOf(tester, '39')).tiles.entries)
          if (tile.pixels.any((byte) => byte != 0))
            at: Object.hashAll(tile.pixels),
      },
    );

    // 상담 2027-01-01: laid again after an undo took the cel it had made, a
    // drawing went into a cel no row holds — seen, and left out of the file.
    for (final (name, tool) in [
      ('a stroke', CanvasTool.brush),
      ('a flood', CanvasTool.fill),
      ('a box and its inside', CanvasTool.shape),
      ('a stamp\'s trail', CanvasTool.cutStamp),
    ]) {
      testWidgets('🚨확정 lays $name again with the cel it made, once an undo '
          'took both — and the file holds it', (tester) async {
        final inHand = holding(tool);
        inHand.value = inHand.value.copyWith(
          drawShape: CanvasShapeKind.rect,
          shapeOptions: const ShapeToolOptions(
            part: ShapePart.lineAndFill,
            type: ShapeLineType.brush,
          ),
          fillOptions: inHand.value.fillOptions.copyWith(
            source: CanvasReadSource.layer,
          ),
        );
        final session = await besideACutWithNone(tester, inHand);
        hand.hold(aRedPiece(12));
        final picture = pictureOf(tester, '39');
        final steps = session.historyManager.undoCount;
        if (tool == CanvasTool.fill) {
          await tester.tapAt(
            sheetPaperOnScreen(tester, picture.documentRect.center),
          );
        } else {
          await dragAcross(tester, picture);
        }
        await landed(tester, session, steps);
        final laid = madeIn(tester, session);
        expect((laid.row != null, laid.ink.isEmpty), (true, false));
        session.undo();
        await frames(tester);
        final undone = madeIn(tester, session);
        expect((undone.row, undone.ink.isEmpty), (null, true));

        expect(last.canReinput, isTrue, reason: '⛔premise');
        last.reinput();
        await frames(tester);
        final again = madeIn(tester, session);
        expect(again.row, isNotNull);
        expect(again.ink, laid.ink);
        expect(session.historyManager.undoCount, steps + 1);

        final directory = (await tester.runAsync(
          () => Directory.systemTemp.createTemp('conte_laid_again'),
        ))!;
        deleteAfterSessionEnds(directory);
        await saveProject(tester, session, directory);
        final opened = (await tester.runAsync(
          () => openedSession(
            normalizedMediaPath('${directory.path}/project.anicel'),
          ),
        ))!;
        addTearDown(opened.dispose);
        final cut = opened.cutById(const CutId('39'))!;
        final row = storyboardLayerForCut(cut)!;
        expect(
          opened.renderCaches.brushFrameStore.celHasRenderableContent(
            opened.brushFrameKeyForCut(
              cut,
              row.id,
              PictureId.first(row.frames.single.id),
            ),
          ),
          isTrue,
        );

        session.undo();
        await frames(tester);
        final gone = madeIn(tester, session);
        expect((gone.row, gone.ink.isEmpty), (null, true));
      });
    }

    testWidgets('🚨nor does 확정 put a text or what was carried in a cel an '
        'undo took', (tester) async {
      final tool = holding(CanvasTool.text);
      final session = await besideACutWithNone(tester, tool);
      final picture = pictureOf(tester, '39');
      final to = picture.documentRect.center;
      Future<void> undoneAndConfirmed() async {
        session.undo();
        await frames(tester);
        expect(madeIn(tester, session).row, isNull, reason: '⛔premise');
        words.confirm();
        selection.confirmPendingMove();
        if (last.canReinput) {
          last.reinput();
        }
        await frames(tester);
        final (:row, :ink) = madeIn(tester, session);
        expect((row, ink.isEmpty), (null, true));
        expect(celOf(tester, pictureOf(tester, '39')).texts, isEmpty);
      }

      await tester.tapAt(sheetPaperOnScreen(tester, to));
      await pumpFrames(tester);
      await type(tester, 'AB');
      words.confirm();
      await pumpFrames(tester);
      expect(madeIn(tester, session).row, isNotNull, reason: '⛔premise');
      await undoneAndConfirmed();

      await take(tester, tool, CanvasTool.brush);
      // Off the handwriting: what is begun in a picture stays its canvas's.
      final written = sheetPhotoEntrance(tester)
          .windows()
          .whereType<SheetInkWindow>()
          .firstWhere((window) => window.key.cutId == const CutId('38'));
      final line = await dragAcross(tester, written);
      await frames(tester);
      await take(tester, tool, CanvasTool.move);
      await carry(tester, line.middle, to - line.middle);
      await confirmed(tester);
      expect(madeIn(tester, session).ink, isNotEmpty, reason: '⛔premise');
      await undoneAndConfirmed();
    });

    testWidgets('🚨what is carried over a page of the conte lands on it with '
        'the page scrolled away — ONE undo', (tester) async {
      final tool = holding(CanvasTool.brush);
      final (session, _) = await pumpConte(tester, tool, [
        for (var cut = 0; cut < 40; cut += 1) conteCut('$cut', [conteRow('$cut')]),
      ], active: '0');
      final band = aWindow(tester, 'conte');
      final line = await dragAcross(tester, band);
      await frames(tester);
      await take(tester, tool, CanvasTool.move);
      final by = Offset(band.documentRect.width / 12, 0);
      await carry(tester, line.middle, by);

      await turnAwayFrom(tester, band, 'conte');
      final steps = session.historyManager.undoCount;
      await confirmed(tester);
      ({bool here, bool there}) ink() => (
        here: inkUnder(tester, band, line.middle),
        there: inkUnder(tester, band, line.middle + by),
      );
      expect(ink(), (here: false, there: true));
      expect(session.historyManager.undoCount, steps + 1);
      session.undo();
      await frames(tester);
      expect(ink(), (here: true, there: false));
    });

    testWidgets('a click beside a picture leaves what is selected in it as '
        'it is, the tool adding', (tester) async {
      final tool = holding(CanvasTool.select);
      final (session, _) = await pumpConte(tester, tool, [
        conteCut('38', [conteRow('38')]),
      ], active: '38');
      final slot = pictureOf(tester, '38').slot;
      final quarter = Offset(slot.width / 4, slot.height / 4);
      await drag(tester, slot.center - quarter, slot.center + quarter);
      final selected = selection.now.region!;
      final steps = session.historyManager.undoCount;

      await tester.tapAt(
        sheetPaperOnScreen(tester, Offset(slot.right + 8, slot.center.dy)),
      );
      await frames(tester);
      expect(selection.now.region, selected);
      expect(session.historyManager.undoCount, steps);

      // And it goes on where it was: more of the picture joins it.
      await drag(tester, slot.topLeft + quarter / 4, slot.center);
      expect(
        selection.now.region!.selectedBounds.left,
        lessThan(selected.selectedBounds.left),
      );
      expect(
        selection.now.region!.selectedBounds.right,
        selected.selectedBounds.right,
      );
    });

    testWidgets('🎯what is moved in a picture keeps its very pixels', (
      tester,
    ) async {
      final tool = holding(CanvasTool.brush);
      final (session, _) = await pumpConte(tester, tool, [
        conteCut('38', [conteRow('38')]),
      ], active: '38');
      final picture = pictureOf(tester, '38');
      final slot = picture.slot;
      final a = slot.center - Offset(slot.width / 4, 0);
      final line = Offset(slot.width / 4, slot.height / 4);
      await drag(tester, a, a + line);
      await frames(tester);
      Map<(int, int), int> pixels() {
        final surface = celOf(tester, picture);
        return {
          for (var y = 0; y < conteCanvas.height; y += 1)
            for (var x = 0; x < conteCanvas.width; x += 1)
              if (surfaceRgbaInPlace(surface, x, y) case final rgba?
                  when rgba != 0)
                (x, y): rgba,
        };
      }

      final was = pixels();
      expect(was, isNotEmpty, reason: 'premise');
      await take(tester, tool, CanvasTool.move);
      await carry(tester, a + line / 2, Offset(slot.width / 4, 0));
      await confirmed(tester);

      final now = pixels();
      final dx =
          now.keys.map((at) => at.$1).reduce((a, b) => a < b ? a : b) -
          was.keys.map((at) => at.$1).reduce((a, b) => a < b ? a : b);
      expect(dx, greaterThan(20));
      expect(now, {
        for (final MapEntry(key: (x, y), value: rgba) in was.entries)
          (x + dx, y): rgba,
      });
      expect(session.historyManager.undoCount, 2);
    });

    testWidgets('🎯what is moved in a picture of a row STRETCHED goes in its '
        'cel through the row\'s placement — half as far across, twice as far '
        'down', (tester) async {
      final tool = holding(CanvasTool.brush);
      await pumpConte(tester, tool, [
        conteCut('38', [
          conteRow(
            '38',
            pose: TransformPose(
              center: CanvasPoint(x: 320, y: 180),
              scaleX: 2,
              scaleY: 0.5,
            ),
          ),
        ]),
      ], active: '38');
      final picture = pictureOf(tester, '38');
      final slot = picture.slot;
      // A box as wide as its handles are pressed clear of.
      final line = Offset(slot.width / 4, slot.height / 4);
      final a = slot.center - line / 2;
      await drag(tester, a, a + line);
      await frames(tester);
      Offset corner() {
        final ink = bitmapSurfaceContentBounds(celOf(tester, picture))!;
        return Offset(ink.left.toDouble(), ink.top.toDouble());
      }

      final was = corner();
      final by = Offset(slot.width / 8, slot.height / 16);
      await take(tester, tool, CanvasTool.move);
      await carry(tester, a + line / 2, by);
      await confirmed(tester);

      final went = corner() - was;
      final onTheCanvas = canvasOf(picture, a + by) - canvasOf(picture, a);
      expect(went.dx, closeTo(onTheCanvas.dx / 2, 2));
      expect(went.dy, closeTo(onTheCanvas.dy * 2, 2));
    });

    testWidgets('a text pressed in a picture is set on that picture\'s cel, '
        'and one in a cut with no conte row makes the block it stands in', (
      tester,
    ) async {
      makingBlocks(true);
      final (session, _) = await pumpConte(tester, holding(CanvasTool.text), [
        conteCut('38', [conteRow('38')]),
        rowless('39'),
      ], active: '38');
      final picture = pictureOf(tester, '38');
      await tester.tapAt(sheetPaperOnScreen(tester, picture.slot.center));
      await pumpFrames(tester);
      await type(tester, 'A');
      // Another cel is pressed: what is in hand lands where it was set, and
      // that press only lets go of it.
      final band = sheetPhotoEntrance(tester)
          .windows()
          .whereType<SheetPictureWindow>()
          .firstWhere((window) => window.key.cutId == const CutId('39'));
      final there = sheetPaperOnScreen(tester, band.slot.center);
      await tester.tapAt(there);
      await pumpFrames(tester);
      expect(
        celOf(tester, picture).texts.single.content.spans.single.text,
        'A',
      );
      expect(words.holdsText, isFalse);
      Iterable<Layer> bandsOf39() => session.repository
          .requireProject()
          .tracks
          .single
          .cuts
          .last
          .layers
          .where((layer) => layer.kind == LayerKind.storyboard);
      expect(bandsOf39(), isEmpty, reason: 'premise');
      final steps = session.historyManager.undoCount;

      await tester.tapAt(there);
      await pumpFrames(tester);
      await type(tester, 'B');
      words.confirm();
      await pumpFrames(tester);

      expect(bandsOf39().single.frames, hasLength(1));
      expect(
        celOf(tester, pictureOf(tester, '39')).texts.single.content.spans
            .single.text,
        'B',
      );
      expect(session.historyManager.undoCount, steps + 1);
      session.undo();
      await tester.pump();
      expect(bandsOf39(), isEmpty);
    });

    // 🗣️유저 2026-12-30 (-Q2): 「그림칸 안에서 칠하는거랑 밖에서 칠하는건
    // 나누는게」 — the cut, as the fill.
    for (final inside in const [true, false]) {
      testWidgets('🎯a cut of the ink begun ${inside ? 'in' : 'beside'} a '
          'picture takes nothing over the picture\'s edge', (tester) async {
        final tool = holding(CanvasTool.fillShape);
        tool.value = tool.value.copyWith(fillShape: CanvasShapeKind.rect);
        final (session, _) = await pumpConte(tester, tool, [
          conteCut('38', [conteRow('38')]),
        ], active: '38');
        final picture = pictureOf(tester, '38');
        final slot = picture.slot;
        final inPicture = slot.center;
        final onPaper = Offset(
          slot.right + slot.width / 4,
          slot.center.dy + slot.height / 5,
        );
        final band =
            sheetInkOwnerAt(sheetPhotoEntrance(tester).windows(), onPaper)!
                as SheetInkWindow;
        final before = session.historyManager.undoCount;
        await drag(tester, inPicture, onPaper);
        await landed(tester, session, before);
        final y = (inPicture.dy + onPaper.dy) / 2;
        ({bool picture, bool paper}) ink() => (
          picture: celInkAt(
            tester,
            picture,
            canvasOf(picture, Offset((inPicture.dx + slot.right) / 2, y)),
          ),
          paper: inkUnder(
            tester,
            band,
            Offset((slot.right + onPaper.dx) / 2, y),
          ),
        );
        expect(ink(), (picture: true, paper: true), reason: 'premise');
        final steps = session.historyManager.undoCount;

        tool.value = tool.value.copyWith(
          tool: CanvasTool.cut,
          cutShape: CanvasShapeKind.rect,
          cutDeletesSource: true,
        );
        await frames(tester);
        await drag(
          tester,
          inside ? inPicture : onPaper,
          inside ? onPaper : inPicture,
        );
        await landed(tester, session, steps);

        expect(hand.piece, isNotNull);
        expect(ink(), (picture: !inside, paper: inside));
        expect(session.historyManager.undoCount, steps + 1);
      });
    }

    testWidgets('🎯a cut of what is shown begun in a picture is its cut\'s '
        'own frame\'s, on its canvas', (tester) async {
      final tool = holding(CanvasTool.cut);
      tool.value = tool.value.copyWith(
        cutShape: CanvasShapeKind.rect,
        cutSource: CanvasReadSource.display,
      );
      final (session, _) = await pumpConte(tester, tool, [
        conteCut('38', [conteRow('38')]),
        conteCut('39', [conteRow('39')]),
      ], active: '38');
      final asked = <(CutId, int)>[];
      session.pixelVerbs
        ..cutToolHand = hand.hold
        ..shownPicture = (on) async {
          asked.add((on!.cut.id, on.frame));
          return (
            width: conteCanvas.width,
            height: conteCanvas.height,
            rgba: Uint8List(conteCanvas.width * conteCanvas.height * 4)
              ..fillRange(0, conteCanvas.width * conteCanvas.height * 4, 255),
          );
        };
      final picture = pictureOf(tester, '39');

      final box = await dragAcross(tester, picture);
      await settleAsync(tester, () => hand.isNotEmpty);
      await frames(tester);

      expect(asked, [(const CutId('39'), 0)]);
      final corner = canvasOf(picture, box.from);
      final piece = hand.piece!;
      expect(piece.originLeft, closeTo(corner.dx, 1));
      expect(piece.originTop, closeTo(corner.dy, 1));
    });

    testWidgets('🚨a cut of what is shown takes it off a picture of a cut whose '
        'canvas is another size than the one stood on', (tester) async {
      const size = CanvasSize(width: 800, height: 450);
      final tool = holding(CanvasTool.fillShape);
      tool.value = tool.value.copyWith(fillShape: CanvasShapeKind.rect);
      final (session, _) = await pumpConte(tester, tool, [
        conteCut('38', [conteRow('38')]),
        conteCut('39', [conteRow('39')]).copyWith(
          canvasSize: size,
          camera: CutCamera(
            keyframes: {
              0: CameraPose(center: CanvasPoint(x: 400, y: 225), scale: 1 / 3),
            },
          ),
        ),
      ], active: '38');
      session.pixelVerbs
        ..cutToolHand = hand.hold
        ..shownPicture = (_) async => (
          width: size.width,
          height: size.height,
          rgba: Uint8List(size.width * size.height * 4)
            ..fillRange(0, size.width * size.height * 4, 255),
        );
      final picture = pictureOf(tester, '39');
      final before = session.historyManager.undoCount;
      final box = await dragAcross(tester, picture);
      await landed(tester, session, before);
      final steps = session.historyManager.undoCount;

      tool.value = tool.value.copyWith(
        tool: CanvasTool.cut,
        cutShape: CanvasShapeKind.rect,
        cutSource: CanvasReadSource.display,
        cutDeletesSource: true,
      );
      await frames(tester);
      await drag(tester, box.middle, box.to + const Offset(4, 4));
      await landed(tester, session, steps);
      ({bool kept, bool cut}) ink() => (
        kept: celInkAt(
          tester,
          picture,
          canvasOf(picture, Offset.lerp(box.from, box.middle, 0.5)!),
        ),
        cut: celInkAt(
          tester,
          picture,
          canvasOf(picture, Offset.lerp(box.middle, box.to, 0.5)!),
        ),
      );
      expect(hand.isNotEmpty, isTrue);
      expect(ink(), (kept: true, cut: false));
      expect(session.historyManager.undoCount, steps + 1);
      session.undo();
      await frames(tester);
      expect(ink(), (kept: true, cut: true));
    });

    // 🗣️유저 2026-12-29 (card a-cel-holds-layers-of-its-own): 「없으면
    // 고른(서있는) 레이어만 맞음」 — as the canvas's eyedropper reads it.
    testWidgets('🎯over a picture 「현재 레이어」 is the layer of its cel stood '
        'on', (tester) async {
      readBy = CanvasReadSource.layer;
      final (session, _) = await pumpConte(
        tester,
        holding(CanvasTool.eyedropper),
        [
          conteCut('38', [conteRow('38')]),
        ],
        active: '38',
      );
      final picture = pictureOf(tester, '38');
      final cel = picture.key.pictureId.cel;
      session.repository.replaceLayer(
        layer: rowWithLayersHung(
          session.requireActiveCut.layers.byId(picture.key.layerId)!,
          {
            cel: CelLayers(
              nodes: const [CelLayer.first, CelLayer(number: 2)],
            ),
          },
        ),
      );
      for (final (number, rgba) in [
        (1, [255, 0, 0, 255]),
        (2, [0, 0, 255, 255]),
      ]) {
        session.renderCaches.brushFrameStore.storeBakedSurface(
          picture.key.atLayer(number),
          aCelFilled(conteCanvas, rgba),
        );
      }
      final at = MatrixUtils.transformPoint(
        picture.picture.canvasToPaper,
        const Offset(20, 20),
      );
      Future<Set<int>> pickedOn(int number) async {
        taken.clear();
        session.celLayers.standOn(picture.key.layerId, cel, number);
        await tester.pump();
        await tester.tapAt(sheetPaperOnScreen(tester, at));
        await settleAsync(tester, () => taken.isNotEmpty);
        await frames(tester);
        return taken.toSet();
      }

      expect(await pickedOn(1), {0xFFFF0000});
      expect(await pickedOn(2), {0xFF0000FF});
    });

    testWidgets('🎯a box of the fill\'s own shape is taken by the box it was '
        'pressed in, drawn back over one that takes no pen', (tester) async {
      makingBlocks(false);
      final tool = holding(CanvasTool.fillShape);
      tool.value = tool.value.copyWith(fillShape: CanvasShapeKind.rect);
      final (session, _) = await pumpConte(tester, tool, [
        blockless('38'),
        conteCut('39', [conteRow('39')]),
      ], active: '39');
      final refusing = onTheRefusingBand(tester);
      final slot = pictureOf(tester, '39').slot;
      final at = Offset(refusing.dx + 20, slot.center.dy);
      final pressed =
          sheetInkOwnerAt(sheetPhotoEntrance(tester).windows(), at)!
              as SheetInkWindow;
      expect(pressed.refusal, isNull, reason: '⛔premise');
      expect(refusing.dy, lessThan(at.dy), reason: '⛔premise');
      final steps = session.historyManager.undoCount;

      await drag(tester, at, refusing);
      await landed(tester, session, steps);

      expect(
        inkUnder(tester, pressed, at - const Offset(10, 10)),
        isTrue,
      );
      expect(session.historyManager.undoCount, steps + 1);
    });

    testWidgets('🎯a flood of 「현재 레이어」 in a picture is stopped by the lines '
        'of its own row, whatever row is stood on', (tester) async {
      final tool = holding(CanvasTool.fill);
      tool.value = tool.value.copyWith(
        fillOptions: tool.value.fillOptions.copyWith(
          source: CanvasReadSource.layer,
        ),
      );
      const beside = LayerId('a-38');
      final (session, _) = await pumpConte(tester, tool, [
        conteCut('38', [
          conteRow('38'),
          Layer(
            id: beside,
            name: 'A',
            kind: LayerKind.animation,
            frames: [Frame(id: const FrameId('a-38-f'), duration: 1)],
            timeline: {
              0: const TimelineExposure.drawing(FrameId('a-38-f'), length: 6),
            },
          ),
        ]),
      ], active: '38');
      session.selectLayer(beside);
      final picture = pictureOf(tester, '38');
      // A band across the picture from its top to its bottom, and the ground
      // on either side of it.
      const band = 2;
      session.renderCaches.brushFrameStore.storeBakedSurface(
        picture.key,
        BitmapSurface(
          canvasSize: conteCanvas,
          tiles: {
            for (var y = 0; y * defaultCelTileSize < conteCanvas.height; y += 1)
              TileCoord(x: band, y: y): aTileOfTheAppsSide(
                (bytes) => bytes.fillRange(0, bytes.length, 255),
              ),
          },
        ),
      );
      await frames(tester);
      final steps = session.historyManager.undoCount;
      await tester.tapAt(
        sheetPaperOnScreen(
          tester,
          MatrixUtils.transformPoint(
            picture.picture.canvasToPaper,
            const Offset(100, 180),
          ),
        ),
      );
      await landed(tester, session, steps);

      expect(session.activeLayerId, beside, reason: '⛔premise');
      expect(celInkAt(tester, picture, const Offset(100, 180)), isTrue);
      expect(celInkAt(tester, picture, const Offset(600, 180)), isFalse);
    });

    testWidgets('a shape drawn back out of a box it came to leaves nothing '
        'there', (tester) async {
      final (session, _) = await pumpConte(tester, thinShapes(), [
        conteCut('38', [conteRow('38')]),
      ], active: '38');
      final picture = pictureOf(tester, '38');
      final slot = picture.slot;
      final from = slot.center;
      final onPaper = Offset(slot.right + slot.width / 4, slot.center.dy + 20);
      final band = sheetInkOwnerAt(
        sheetPhotoEntrance(tester).windows(),
        onPaper,
      )!;
      final steps = session.historyManager.undoCount;

      final gesture = await tester.startGesture(
        sheetPaperOnScreen(tester, from),
        kind: PointerDeviceKind.mouse,
      );
      for (final at in [onPaper, from + const Offset(10, 10)]) {
        await gesture.moveTo(sheetPaperOnScreen(tester, at));
        await tester.pump();
        await tester.pump();
      }
      await gesture.up();
      await frames(tester);

      expect(session.historyManager.undoCount, steps + 1);
      expect(celOf(tester, band).showsSomething, isFalse);
    });

    testWidgets('a shape drawn onto a band that takes no pen lands in its own '
        'box, and the band says why — once', (tester) async {
      makingBlocks(false);
      final (session, _) = await pumpConte(tester, thinShapes(), [
        conteCut('38', [conteRow('38')]),
        blockless('39'),
      ], active: '38');
      // Over its band alone, not the picture in it — a box of its own.
      final from = pictureOf(tester, '38').slot.center;
      final band = sheetPhotoEntrance(
        tester,
      ).windows().firstWhere((window) => window.refusal != null);
      final to = band.documentRect.topRight + const Offset(-30, 2);
      final steps = session.historyManager.undoCount;
      final notices = cursorNotices.revision;

      await drag(tester, from, to);
      await frames(tester);

      expect(cursorNotices.revision, notices + 1);
      expect(session.historyManager.undoCount, steps + 1);
      await tester.pump(CursorNoticeController.defaultDuration);
    });

    testWidgets('under a tool the sheet does not run, that band says '
        'nothing: the press moves the sheet', (tester) async {
      makingBlocks(false);
      final (_, views) = await pumpConte(tester, holding(CanvasTool.guide), [
        conteCut('38', [conteRow('38')]),
        blockless('39'),
      ], active: '38');
      final at = onTheRefusingBand(tester);
      final notices = cursorNotices.revision;

      await drag(tester, at, at + const Offset(-20, 10));
      await frames(tester);

      expect(views, isNotEmpty, reason: 'the sheet moved');
      expect(cursorNotices.revision, notices);
    });

    testWidgets('🚨a shape on a picture of a row STRETCHED lands in the cel '
        'through the row\'s placement, as a stroke does — half as far '
        'across, twice as far down', (tester) async {
      // The row lies twice as wide and half as tall about the canvas's
      // middle, its anchor.
      await pumpConte(tester, thinShapes(), [
        conteCut('38', [
          conteRow(
            '38',
            pose: TransformPose(
              center: CanvasPoint(x: 320, y: 180),
              scaleX: 2,
              scaleY: 0.5,
            ),
          ),
        ]),
      ], active: '38');
      final picture = pictureOf(tester, '38');
      final from = picture.slot.center;
      final to = from + Offset(picture.slot.width / 10, picture.slot.height / 10);
      Offset celOf(Offset paper) {
        final canvas = canvasOf(picture, paper);
        return Offset(320 + (canvas.dx - 320) / 2, 180 + (canvas.dy - 180) * 2);
      }

      final start = celOf(from);
      final end = celOf(to);
      // Read as it is drawn, the box would end here.
      final unlaid = canvasOf(picture, to);

      await drag(tester, from, to);
      await frames(tester);

      expect(
        (
          rightEdge: celInkAt(
            tester,
            picture,
            Offset(end.dx, start.dy + (end.dy - start.dy) * 0.75),
          ),
          unlaidRightEdge: celInkAt(
            tester,
            picture,
            Offset(unlaid.dx, start.dy + (unlaid.dy - start.dy) * 0.5),
          ),
        ),
        (rightEdge: true, unlaidRightEdge: false),
      );
    });

    testWidgets('a shape still lands after the cuts trade places — the '
        'windows\' views mounted again under the new order', (tester) async {
      final (session, _) = await pumpConte(tester, thinShapes(), [
        conteCut('37', [conteRow('37')]),
        conteCut('38', [conteRow('38')]),
      ], active: '38');
      // The two trade places as a move drag's reorder commits it.
      final track = session.activeTrack;
      session.cutCommandCoordinator.commitCutMoveReorder(
        trackId: track.id,
        order: [track.cuts[1].id, track.cuts[0].id],
        beforeGaps: const {},
        afterGaps: const {},
      );
      session
        ..refreshAfterCutCommand()
        ..notifyChanged();
      await frames(tester);
      final picture = pictureOf(tester, '38');
      final from = picture.slot.center;
      // Within the canvas: past it the picture shows nothing of the cel, and
      // keeps nothing (F-756-Q2).
      final to = from + Offset(picture.slot.width / 10, picture.slot.height / 10);

      await drag(tester, from, to);
      await frames(tester);

      final start = canvasOf(picture, from);
      final end = canvasOf(picture, to);
      expect(
        (
          corner: celInkAt(tester, picture, Offset(end.dx, start.dy)),
          middle: celInkAt(tester, picture, (start + end) / 2),
        ),
        (corner: true, middle: false),
      );
    });
  });
}

/// The frames an edit is through in. ⛔Not till they settle: the ants of a
/// selection, and a box that waits for its gradient, move for as long as
/// they stand.
Future<void> frames(WidgetTester tester) async {
  for (var frame = 0; frame < 12; frame += 1) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
