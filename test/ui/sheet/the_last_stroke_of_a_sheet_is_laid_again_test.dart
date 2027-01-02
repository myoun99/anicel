import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/command.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/last_stroke_slot.dart';
import 'package:anicel/src/services/selection_clip.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_ink.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_layer.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_strokes.dart';
import 'package:anicel/src/ui/sheet/sheet_last_stroke.dart';
import 'package:anicel/src/ui/sheet/sheet_shape_targets.dart';
import 'package:anicel/src/ui/sheet/sheet_stroke_across.dart';
import 'package:anicel/src/ui/sheet/sheet_windows.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_controller.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_layer.dart';
import 'package:anicel/src/ui/timesheet/timesheet_words_in.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The last stroke of a sheet as 확정 lays it again ([SheetLastStroke]): in
/// every box it was kept in, as one step — or in none, where one of them is
/// gone or takes no mark.
void main() {
  SheetInkWindow box(String id, {String? refusal}) => SheetInkWindow(
    id: id,
    key: BrushFrameKey(
      projectId: const ProjectId('p'),
      trackId: const TrackId('t'),
      cutId: const CutId('c'),
      layerId: const LayerId('l'),
      pictureId: PictureId.first(FrameId(id)),
    ),
    placement: const SheetInkPlacement(
      window: Rect.fromLTWH(0, 0, 100, 100),
      scale: 1,
    ),
    refusal: refusal,
  );

  BrushStrokeCommitData stroke(double x) => BrushStrokeCommitData(
    sourceDabs: [
      BrushDab(
        center: CanvasPoint(x: x, y: 4),
        color: 0xFF000000,
        size: 2,
        opacity: 1,
        flow: 1,
        hardness: 1,
        tipShape: BrushTipShape.round,
        pressure: 1,
        sequence: 0,
      ),
    ],
  );

  final (a, b) = (box('a'), box('b'));
  late _Ground ground;
  late HistoryManager history;
  late LastStrokeSlot slot;
  late SheetLastStroke last;
  late List<(String, double)> laid;
  late bool underWay;
  late int told;

  setUp(() {
    ground = _Ground([a, b]);
    history = HistoryManager();
    laid = [];
    underWay = false;
    told = 0;
    slot = LastStrokeSlot()..addListener(() => told += 1);
    addTearDown(slot.dispose);
    last = SheetLastStroke(
      ground: ground,
      underWay: () => underWay,
      history: () => history.gestures,
      commit: (window, stroke) => history.execute(
        _Lays(() => laid.add((window.id, stroke.sourceDabs.single.center.x))),
      ),
    )..slot = slot;
  });

  /// What one gesture of a hand [lands].
  void drag(void Function() lands) {
    final step = history.gestures.open('Stroke');
    lands();
    step.close();
  }

  /// A stroke down in both boxes.
  void drawn() => drag(
    () => last
      ..landed(a, stroke(1))
      ..landed(b, stroke(2)),
  );

  test('🎯it is laid again in every box it was kept in, as one step', () {
    expect(slot.canReinput, isFalse);
    drawn();
    expect(slot.canReinput, isTrue);
    expect(slot.heldOn(null), isEmpty);
    slot.reinput();
    expect(laid, [('a', 1.0), ('b', 2.0)]);
    expect(history.undoCount, 1);
  });

  test('🎯a shape\'s inside and its line are both laid again, in a box each '
      'and in their order', () {
    history.runAsOneStep('Shape', () {
      last
        ..landed(a, stroke(1))
        ..landed(b, stroke(2))
        ..landed(b, stroke(3));
    });
    slot.reinput();
    expect(laid, [('a', 1.0), ('b', 2.0), ('b', 3.0)]);
    expect(history.undoCount, 1);
  });

  test('the next stroke is the last one, and one that landed nothing is '
      'none', () {
    drawn();
    drag(() => last.landed(b, stroke(7)));
    drag(() {});
    slot.reinput();
    expect(laid, [('b', 7.0)]);
  });

  test('🚨with one of its boxes gone no door is lit and none of it is laid — '
      'told as the box goes and as it comes back', () async {
    drawn();
    told = 0;
    ground.strokeWindows = [b, box('c')];
    last.windowsMoved([a, b]);
    await pumpEventQueue();
    expect((slot.canReinput, told), (false, 1));
    slot.reinput();
    expect(laid, isEmpty);

    // Another going the same way is no news.
    ground.strokeWindows = [box('c')];
    last.windowsMoved([b, box('c')]);
    await pumpEventQueue();
    expect((slot.canReinput, told), (false, 1));
    ground.strokeWindows = [a, b];
    last.windowsMoved([box('c')]);
    await pumpEventQueue();
    expect((slot.canReinput, told), (true, 2));
  });

  testWidgets('🚨the sheet says so as the page drawn on goes, its cut made '
      'short, and as it comes back', (tester) async {
    final controller = TimesheetInkController();
    final (active, strokes) = (ValueNotifier(false), SheetInkStrokes());
    final (targets, tool) = (
      SheetShapeTargets(),
      ValueNotifier(BrushToolState.defaults),
    );
    addTearDown(controller.dispose);
    addTearDown(active.dispose);
    addTearDown(strokes.dispose);
    addTearDown(tool.dispose);
    await tester.binding.setSurfaceSize(const Size(2000, 4000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Future<TimesheetDocumentLayout> sheetOf(int duration) async {
      final layout = TimesheetDocumentLayout(
        document: TimesheetDocument.fromCut(
          cut: Cut(
            id: const CutId('c'),
            name: '1',
            layers: const [],
            duration: duration,
            canvasSize: const CanvasSize(width: 1280, height: 720),
          ),
          projectName: 'p',
          fps: 24,
        ),
      );
      controller.syncGeometry(layout);
      await tester.pumpWidget(
        MaterialApp(
          home: SheetShapeScope(
            targets: targets,
            lastStroke: slot,
            child: TimesheetInkLayer(
              controller: controller,
              layout: layout,
              cutId: const CutId('c'),
              brushToolState: tool,
              historyManager: history,
              viewport: CanvasViewport(),
              strokeActive: active,
              strokes: strokes,
              anEditMayBegin: null,
              words: timesheetWordsIn(AppLanguage.ja),
            ),
          ),
        ),
      );
      await tester.pump();
      return layout;
    }

    final layout = await sheetOf(150);
    final pen = await tester.startGesture(
      layout.pageRect(1).center,
      kind: PointerDeviceKind.stylus,
    );
    await pen.moveBy(const Offset(60, 10));
    await pen.up();
    await tester.pump();
    expect(slot.canReinput, isTrue, reason: '⛔premise: drawn on page two');

    // With the pen down for the next, nothing is laid under it.
    await pen.down(layout.pageRect(1).center + const Offset(0, 40));
    await pen.moveBy(const Offset(60, 10));
    await tester.pump();
    final steps = history.undoCount;
    slot.reinput();
    await tester.pump();
    expect(history.undoCount, steps);
    await pen.up();
    await tester.pump();
    expect(history.undoCount, steps + 1, reason: 'its own line, once');
    slot.reinput();
    expect(history.undoCount, steps + 2);

    told = 0;
    expect((await sheetOf(24)).pageIndexes, [0], reason: '⛔premise');
    expect((slot.canReinput, told), (false, 1));
    await sheetOf(150);
    expect((slot.canReinput, told), (true, 2));
  });

  testWidgets('🚨the box drawn in goes too far off to be drawn through, which '
      'is no news, and is taken away from there, which is', (tester) async {
    final controller = CutEnvelopeInkController()..syncGeometry(aspectRatio: 1);
    final (active, strokes) = (ValueNotifier(false), SheetInkStrokes());
    final (targets, tool) = (
      SheetShapeTargets(),
      ValueNotifier(BrushToolState.defaults),
    );
    addTearDown(controller.dispose);
    addTearDown(active.dispose);
    addTearDown(strokes.dispose);
    addTearDown(tool.dispose);
    Future<void> pump({
      required List<SheetWindow> drawnThrough,
      required List<SheetWindow> there,
    }) => tester.pumpWidget(
      MaterialApp(
        home: SheetShapeScope(
          targets: targets,
          lastStroke: slot,
          child: SheetInkLayer(
            windows: drawnThrough,
            reads: (
              windows: () => there,
              windowsMeeting: (_) => there,
              papers: () => const [],
              fillOnPicture: (_, _, _) async => null,
              colourOnPicture: (_, _, _) => null,
              cutOnPicture: (_, _, {required takeWhatItCuts}) => null,
            ),
            keyPrefix: 'timesheet',
            viewport: CanvasViewport(),
            brushToolState: tool,
            strokeActive: active,
            strokes: strokes,
            anEditMayBegin: null,
            history: history.gestures,
            inkChanges: controller,
            sessionStateFor: (window) =>
                controller.sessionStateFor(null, window.key),
            onStrokeCommitted: (window, strokeData) => controller.commitStroke(
              plane: null,
              key: window.key,
              strokeData: strokeData,
              historyManager: history,
            ),
          ),
        ),
      ),
    );

    await pump(drawnThrough: [a], there: [a]);
    final pen = await tester.startGesture(
      const Offset(20, 20),
      kind: PointerDeviceKind.stylus,
    );
    await pen.moveBy(const Offset(30, 10));
    await pen.up();
    await tester.pump();
    expect(slot.canReinput, isTrue, reason: '⛔premise: drawn in the box');

    told = 0;
    for (var build = 0; build < 2; build += 1) {
      await pump(drawnThrough: const [], there: [a]);
      await tester.pump();
      expect((slot.canReinput, told), (true, 0));
    }
    await pump(drawnThrough: const [], there: const []);
    await tester.pump();
    expect((slot.canReinput, told), (false, 1));
  });

  test('🚨a box whose cel may not be marked keeps the whole of it off', () {
    drawn();
    ground.shut.add('b');
    slot.reinput();
    expect(laid, isEmpty);
  });

  test('a box that takes no ink any more says why, and none is laid', () {
    drawn();
    ground.strokeWindows = [a, box('b', refusal: 'no block')];
    slot.reinput();
    expect(laid, isEmpty);
    expect(ground.said, ['no block']);
  });

  test('🎯a box too far off to be drawn through has its fill again', () {
    drawn();
    ground.strokeWindows = [a];
    expect(slot.canReinput, isFalse, reason: '⛔premise: it is nowhere');
    ground.farOff = [b];
    expect(slot.canReinput, isTrue);
    slot.reinput();
    expect({for (final (box, _) in laid) box}, {'a', 'b'});
  });

  test('a pen down on the sheet is drawing, and nothing is laid under it', () {
    drawn();
    underWay = true;
    slot.reinput();
    expect(laid, isEmpty);
  });

  test('🚨the sheet gone, it is laid nowhere — and the canvas\'s own is not '
      'let go of with it', () async {
    var canvas = 0;
    slot.reinputHandler = () => canvas += 1;
    drawn();
    last.gone();
    expect(slot.canReinput, isFalse);
    slot.reinput();
    expect(laid, isEmpty);
    expect(canvas, 0);

    drawn();
    slot.hold(stroke(9), step: null);
    last.gone();
    expect(slot.heldOn(null).single.stroke.sourceDabs.single.center.x, 9);
    slot.reinput();
    expect(laid, isEmpty);
    expect(canvas, 1);
  });
}

final class _Lays implements Command {
  _Lays(this._lay);

  final VoidCallback _lay;

  @override
  String get description => 'lays';

  @override
  void execute() => _lay();

  @override
  void undo() {}
}

final class _Ground implements SheetStrokeGround {
  _Ground(this.strokeWindows);

  @override
  List<SheetWindow> strokeWindows;

  List<SheetWindow> farOff = const [];

  @override
  List<SheetWindow> get fillWindows => [...strokeWindows, ...farOff];

  final Set<String> shut = {};

  @override
  bool mayMark(SheetWindow window) => !shut.contains(window.id);

  @override
  BitmapSurface celOf(SheetWindow window) => throw UnimplementedError();

  @override
  SelectionClip? keepsAt(List<SheetWindow> windows, int index) =>
      throw UnimplementedError();

  @override
  ActiveStrokeOverlayModel strokeOn(SheetWindow window) =>
      throw UnimplementedError();

  final List<String> said = [];

  @override
  void refuse(String why) => said.add(why);

  @override
  void land(
    SheetWindow window,
    SelectionClip keeps,
    BrushStrokeCommitData stroke,
  ) => throw UnimplementedError();
}
