import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/envelope/cut_envelope_form.dart';
import 'package:anicel/src/models/envelope/cut_envelope_layout.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/native/windows_key_state.dart' show vkShift;
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/services/input/modifier_keys.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/envelope/cut_envelope_ink.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';
import 'package:anicel/src/ui/debug/input_inspector.dart'
    show InputInspectorHost;
import 'package:anicel/src/ui/envelope/cut_envelope_overlay.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_layer.dart';
import 'package:anicel/src/ui/sheet/sheet_ink_strokes.dart';
import 'package:anicel/src/ui/sheet/sheet_windows.dart';
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_controller.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_layer.dart';
import 'package:anicel/src/ui/timesheet/timesheet_words_in.dart';
import '../../helpers/surface_rgba_in_place.dart';

/// 🚨★★★A STROKE RUNS ON INTO THE NEXT WINDOW — 유저 2026-12-30 (F-756):
/// 「그냥 한 스트로크에서 다른칸 … 이어지게하고싶음 … 물론 언두한번에
/// 돌아가고. 다른칸에도 그려지고」.
///
/// Every window the stroke comes to keeps the piece drawn over it, where it
/// shows, and the pen-up is ONE undo for them all. ↩️From 09-30 (H49) a
/// stroke was the window's it started in and nothing of it landed in
/// another; for the five days before, every window heard the pen itself.
void main() {
  tearDown(CanvasTouchContacts.reset);
  const cutId = CutId('cut-1');

  bool inkAt(BitmapSurface surface, Offset pixel) =>
      (surfaceRgbaInPlace(surface, pixel.dx.floor(), pixel.dy.floor()) ?? 0) !=
      0;

  group('the timesheet', () {
    late TimesheetDocumentLayout layout;
    late TimesheetInkController controller;
    late HistoryManager history;
    late ValueNotifier<bool> strokeActive;
    late SheetInkStrokes strokes;
    late List<bool> holds;
    late List<SheetInkWindow> windows;

    SheetInkWindow window(String id) =>
        windows.singleWhere((window) => window.id == id);

    BitmapSurface surfaceOf(SheetInkWindow window) => controller
        .sessionStateFor(null, window.key)
        .canvasState
        .currentSurface;

    /// Whether [window]'s surface holds ink under paper point [paper].
    bool inkUnder(SheetInkWindow window, Offset paper) =>
        inkAt(surfaceOf(window), window.placement.pixelOf(paper));

    Future<Offset> pumpSheet(
      WidgetTester tester, {
      Widget? under,
      ValueNotifier<BrushToolState>? brush,
    }) async {
      // Two pages, so a stroke can leave the page it starts on.
      layout = TimesheetDocumentLayout(
        document: TimesheetDocument.fromCut(
          cut: Cut(
            id: cutId,
            name: 'Cut 1',
            layers: const [],
            duration: 150,
            canvasSize: const CanvasSize(width: 1280, height: 720),
          ),
          projectName: 'Project',
          fps: 24,
        ),
      );
      controller = TimesheetInkController()..syncGeometry(layout);
      addTearDown(controller.dispose);
      history = HistoryManager();
      strokeActive = ValueNotifier<bool>(false);
      addTearDown(strokeActive.dispose);
      strokes = SheetInkStrokes();
      addTearDown(strokes.dispose);
      holds = <bool>[];
      strokeActive.addListener(() => holds.add(strokeActive.value));
      windows = timesheetInkWindows(
        layout: layout,
        cutId: cutId,
      );
      final size = layout.documentSize;
      await tester.binding.setSurfaceSize(
        Size(size.width + 40, size.height + 40),
      );
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            // Under the app's one observer of every pointer, which counts the
            // fingers resting on the glass (`CanvasTouchContacts`).
            body: InputInspectorHost(
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: size.width,
                  height: size.height,
                  child: Stack(
                    children: [
                      ?under,
                      TimesheetInkLayer(
                        controller: controller,
                        layout: layout,
                        cutId: cutId,
                        brushToolState:
                            brush ?? ValueNotifier(BrushToolState.defaults),
                        historyManager: history,
                        viewport: CanvasViewport(),
                        strokeActive: strokeActive,
                        strokes: strokes,
                        anEditMayBegin: null,
                        words: timesheetWordsIn(AppLanguage.ja),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      return tester.getTopLeft(find.byType(TimesheetInkLayer));
    }

    Future<void> stroke(
      WidgetTester tester,
      Offset origin,
      List<Offset> path, {
      PointerDeviceKind kind = PointerDeviceKind.touch,
    }) async {
      final gesture = await tester.startGesture(
        origin + path.first,
        pointer: 7,
        kind: kind,
      );
      await tester.pump();
      for (final point in path.skip(1)) {
        await gesture.moveTo(origin + point);
        await tester.pump();
      }
      await gesture.up();
      await tester.pump();
    }

    /// A point on the column grid's x, [dy] below the foot of page [page]'s
    /// paper — above it, on the page, when negative.
    Offset nearFootOf(int page, double dy) => Offset(
      layout.halfLeft(page, 0) + 30,
      layout.pageRect(page).bottom + dy,
    );

    /// The same, [dy] below the head of page [page]'s paper.
    Offset nearHeadOf(int page, double dy) => Offset(
      layout.halfLeft(page, 0) + 30,
      layout.pageRect(page).top + dy,
    );

    testWidgets('a stroke from the memo band into the grid is the page\'s, '
        'all of it — one hold, and ONE undo', (tester) async {
      final origin = await pumpSheet(tester);
      final page = window('page-0');
      // What the pen being up lets go of — the session's held seeks and cut
      // switches — must find the stroke already landed.
      bool? landedAtRelease;
      strokeActive.addListener(() {
        if (!strokeActive.value) {
          landedAtRelease = controller.hasInkFor(null, page.key);
        }
      });
      final x = layout.halfLeft(0, 0) + 30;
      final start = Offset(x, layout.memoBandRect(0).top + 20);
      final end = Offset(x, layout.halfRowsTop(0) + 60);
      await stroke(tester, origin, [
        start,
        Offset(x, layout.halfRowsTop(0) - 10),
        end,
      ]);

      expect(inkUnder(page, start), isTrue);
      expect(
        inkUnder(page, end),
        isTrue,
        reason: 'the grid is the page\'s paper too (F-252)',
      );
      expect(holds, [true, false], reason: 'one pen, one hold');
      expect(landedAtRelease, isTrue);

      history.undo();
      expect(controller.hasInkFor(null, page.key), isFalse);
      history.redo();
      expect(controller.hasInkFor(null, page.key), isTrue);
    });

    testWidgets('🎯a stroke off the foot of one page goes on onto the next: '
        'each keeps its own piece, and ONE undo takes both', (tester) async {
      final origin = await pumpSheet(tester);
      final first = window('page-0');
      final second = window('page-1');
      expect(
        layout.pageRect(1).top,
        greaterThanOrEqualTo(layout.pageRect(0).bottom),
        reason: '⛔전제: the pages stack, the second under the first',
      );
      final start = nearFootOf(0, -40);
      final across = nearHeadOf(1, 40);
      await stroke(tester, origin, [
        start,
        nearFootOf(0, -10),
        Offset(start.dx, (layout.pageRect(0).bottom + across.dy) / 2),
        across,
      ]);

      expect(inkUnder(first, start), isTrue);
      expect(inkUnder(second, across), isTrue);
      expect(
        inkAt(surfaceOf(first), first.placement.pixelOf(across)),
        isFalse,
        reason: 'past its own foot the first page keeps nothing',
      );
      expect(holds, [true, false], reason: 'one pen, one hold');
      expect(history.undoCount, 1);

      history.undo();
      expect(controller.hasInkFor(null, first.key), isFalse);
      expect(controller.hasInkFor(null, second.key), isFalse);
      history.redo();
      expect(inkUnder(first, start), isTrue);
      expect(inkUnder(second, across), isTrue);
    });

    testWidgets('a press alone, its tip over the next page too, marks both', (
      tester,
    ) async {
      final brush = ValueNotifier<BrushToolState>(BrushToolState.defaults);
      addTearDown(brush.dispose);
      final origin = await pumpSheet(tester, brush: brush);
      final (first, second) = (window('page-0'), window('page-1'));
      final (at, over) = (nearFootOf(0, -4), nearHeadOf(1, 4));
      brush.value = brush.value.copyWith(
        size: ((over - at).distance + 8) * 2 * first.placement.scale,
        opacity: 1,
        flow: 1,
        hardness: 1,
      );
      await tester.pump();
      await stroke(tester, origin, [at]);
      expect(inkUnder(first, at), isTrue);
      expect(inkUnder(second, over), isTrue);
    });

    // 🗣️유저 2026-12-12: 「남긴다 — 거둬 간 자리까지 그린 획을 그대로 착지」
    // (InteractiveBrushEditCanvasView's cancel) — on every page it got to.
    testWidgets('a stroke the OS takes back on the next page lands on both, as '
        'far as it got — and ONE undo takes both', (tester) async {
      final origin = await pumpSheet(tester);
      final (first, second) = (window('page-0'), window('page-1'));
      final gesture = await tester.startGesture(
        origin + nearFootOf(0, -40),
        pointer: 7,
      );
      await tester.pump();
      // On into the page, each move later than the last: the brush steadies
      // the line, which comes behind the hand as time goes by.
      for (final (index, at) in [
        nearFootOf(0, -10),
        for (var on = 10.0; on <= 100; on += 10) nearHeadOf(1, on),
      ].indexed) {
        await gesture.moveTo(
          origin + at,
          timeStamp: Duration(milliseconds: 16 * (index + 1)),
        );
        await tester.pump();
      }
      expect(strokes.of(second).strokeInHand, isTrue, reason: '⛔premise');

      await gesture.cancel();
      await tester.pump();

      expect(strokes.of(second).strokeInHand, isFalse);
      expect(controller.hasInkFor(null, first.key), isTrue);
      expect(controller.hasInkFor(null, second.key), isTrue);
      expect(history.undoCount, 1);
      history.undo();
      expect(controller.hasInkFor(null, first.key), isFalse);
      expect(controller.hasInkFor(null, second.key), isFalse);
    });

    testWidgets('a finger\'s press that was the first of two leaves nothing on '
        'either page, lit or laid', (tester) async {
      final brush = ValueNotifier<BrushToolState>(BrushToolState.defaults);
      addTearDown(brush.dispose);
      final origin = await pumpSheet(tester, brush: brush);
      final (first, second) = (window('page-0'), window('page-1'));
      final (at, over) = (nearFootOf(0, -4), nearHeadOf(1, 4));
      brush.value = brush.value.copyWith(
        size: ((over - at).distance + 8) * 2 * first.placement.scale,
        opacity: 1,
        flow: 1,
        hardness: 1,
      );
      await tester.pump();
      final one = await tester.startGesture(origin + at, pointer: 7);
      await tester.pump();
      expect(strokes.of(second).strokeInHand, isTrue, reason: '⛔premise');

      final two = await tester.startGesture(
        origin + nearFootOf(0, -200),
        pointer: 8,
      );
      await tester.pump();
      expect(strokes.of(first).strokeInHand, isFalse);
      expect(strokes.of(second).strokeInHand, isFalse);
      await one.up();
      await two.up();
      await tester.pump();

      expect(controller.hasInkFor(null, first.key), isFalse);
      expect(controller.hasInkFor(null, second.key), isFalse);
      expect(history.undoCount, 0);
    });

    testWidgets('a stroke that only comes near the next page leaves it as it '
        'was', (tester) async {
      final origin = await pumpSheet(tester);
      await stroke(tester, origin, [nearFootOf(0, -40), nearFootOf(0, -12)]);
      expect(controller.hasInkFor(null, window('page-0').key), isTrue);
      expect(controller.hasInkFor(null, window('page-1').key), isFalse);
    });

    testWidgets('the eraser goes on onto the next page, as the brush does — '
        'and ONE undo brings back what it rubbed out of both', (tester) async {
      final brush = ValueNotifier<BrushToolState>(BrushToolState.defaults);
      addTearDown(brush.dispose);
      final origin = await pumpSheet(tester, brush: brush);
      final first = window('page-0');
      final second = window('page-1');
      final onFirst = nearFootOf(0, -40);
      final onSecond = nearHeadOf(1, 40);
      await stroke(tester, origin, [onFirst, onFirst + const Offset(12, 0)]);
      await stroke(tester, origin, [onSecond, onSecond + const Offset(12, 0)]);
      expect(inkUnder(first, onFirst), isTrue, reason: '⛔CONTROL: drawn');
      expect(inkUnder(second, onSecond), isTrue, reason: '⛔CONTROL: drawn');

      brush.value = brush.value.copyWith(
        tool: CanvasTool.eraser,
        size: brush.value.size * 4,
      );
      await stroke(tester, origin, [onFirst, nearFootOf(0, -10), onSecond]);
      expect(inkUnder(first, onFirst), isFalse, reason: 'where it started');
      expect(inkUnder(second, onSecond), isFalse, reason: 'and where it went');

      history.undo();
      expect(inkUnder(first, onFirst), isTrue);
      expect(inkUnder(second, onSecond), isTrue);
    });

    testWidgets('🚨F-233: a window reads its page when the pen lands, not when '
        'it was last built', (tester) async {
      // An undo or a stroke just landed changes the page inside its own
      // event, and the window builds again at the next frame. A pen that
      // lands in between draws on the page as it stands — the view asks
      // its host, and the host asks the controller then.
      await pumpSheet(tester);
      final window = windows.singleWhere((w) => w.id == 'page-0');
      final view = tester.widget<InteractiveBrushEditCanvasView>(
        find.byKey(const ValueKey<String>('timesheet-ink-page-0')),
      );
      final before = view.celNow();

      controller.commitStroke(
        plane: null,
        key: window.key,
        strokeData: BrushStrokeCommitData(
          sourceDabs: [
            BrushDab(
              center: CanvasPoint(x: 20, y: 20),
              color: 0xFF000000,
              size: 4,
              opacity: 1,
              flow: 1,
              hardness: 1,
              tipShape: BrushTipShape.round,
              pressure: 1,
              sequence: 0,
            ),
          ],
        ),
        historyManager: history,
      );
      final landed = controller
          .sessionStateFor(null, window.key)
          .canvasState
          .currentSurface;
      expect(
        identical(landed, before),
        isFalse,
        reason: '⛔premise: the stroke landed on the page',
      );
      expect(
        identical(view.celNow(), landed),
        isTrue,
        reason: 'no frame has built since, and the window still answers '
            'with the page as it stands',
      );
    });

    testWidgets('a window taken away mid-stroke does not hold the pen down '
        'for good', (tester) async {
      await pumpSheet(tester);
      final shown = ValueNotifier<bool>(true);
      addTearDown(shown.dispose);
      final size = layout.documentSize;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: size.width,
                height: size.height,
                child: ValueListenableBuilder<bool>(
                  valueListenable: shown,
                  builder: (context, on, _) => SheetInkLayer(
                    windows: on ? windows : const <SheetInkWindow>[],
                    keyPrefix: 'timesheet',
                    viewport: CanvasViewport(),
                    brushToolState: ValueNotifier(BrushToolState.defaults),
                    strokeActive: strokeActive,
                    strokes: strokes,
                    anEditMayBegin: null,
                    history: history.gestures,
                    inkChanges: controller,
                    sessionStateFor: (window) =>
                        controller.sessionStateFor(null, window.key),
                    onStrokeCommitted: (window, strokeData) =>
                        controller.commitStroke(
                          plane: null,
                          key: window.key,
                          strokeData: strokeData,
                          historyManager: history,
                        ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final origin = tester.getTopLeft(find.byType(SheetInkLayer));
      final at = Offset(layout.halfLeft(0, 0) + 30, layout.halfRowsTop(0) + 30);
      final gesture = await tester.startGesture(origin + at, pointer: 7);
      await tester.pump();
      await gesture.moveTo(origin + at + const Offset(10, 10));
      await tester.pump();
      expect(strokeActive.value, isTrue);

      shown.value = false;
      await tester.pump();
      await tester.pump();
      expect(strokeActive.value, isFalse);
      await gesture.up();
      await tester.pump();
    });

    testWidgets('the layer takes every press once: nothing under it hears '
        'one, in a window or outside them all', (tester) async {
      var heard = 0;
      final origin = await pumpSheet(
        tester,
        under: Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (_) => heard += 1,
          ),
        ),
      );
      final onTheGrid = Offset(
        layout.halfLeft(0, 0) + 30,
        layout.halfRowsTop(0) + 30,
      );
      await stroke(tester, origin, [
        onTheGrid,
        onTheGrid + const Offset(12, 6),
      ]);
      await stroke(tester, origin, [const Offset(4, 4), const Offset(8, 8)]);

      expect(heard, 0);
      expect(
        controller.hasInkFor(null, window('page-0').key),
        isTrue,
        reason: 'and the press still draws',
      );
    });

    // 🗣️I-121 (유저 2026-10-21): 「스냅 발생하면 쉬프트 떼기 전까지는
    // 같은스냅」 — on the timesheet too: each window keeps the line its
    // strokes' Shift locked onto, for as long as Shift is held.
    group('the line Shift holds past the pen (I-121)', () {
      /// A point of page 0's grid, [dx] and [dy] on from a corner of it.
      Offset grid(double dx, double dy) => Offset(
        layout.halfLeft(0, 0) + 30 + dx,
        layout.halfRowsTop(0) + 30 + dy,
      );

      /// A stroke Shift locks onto the grid's diagonal, ending at (60, 60).
      Future<void> alongTheDiagonal(WidgetTester tester, Offset origin) =>
          stroke(tester, origin, [grid(0, 0), grid(30, 34), grid(62, 60)]);

      testWidgets('🚨held through the pen-up, the next press lands on the '
          'line the window kept', (tester) async {
        final origin = await pumpSheet(tester);
        final page = window('page-0');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await alongTheDiagonal(tester, origin);
        // (100, 120) falls across the diagonal at (110, 110).
        await stroke(tester, origin, [grid(100, 120)]);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

        expect(inkUnder(page, grid(110, 110)), isTrue);
        expect(inkUnder(page, grid(100, 120)), isFalse);
      });

      // A hand's release lasts longer than the line's question takes to
      // come round (`ShiftLine`): time passes between the two.
      testWidgets('🚨let go and pressed again between them is a new hold: the '
          'press lands where it is', (tester) async {
        final origin = await pumpSheet(tester);
        final page = window('page-0');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await alongTheDiagonal(tester, origin);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump(const Duration(milliseconds: 20));
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await stroke(tester, origin, [grid(100, 120)]);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

        expect(inkUnder(page, grid(100, 120)), isTrue);
        expect(inkUnder(page, grid(110, 110)), isFalse);
      });

      // 🗣️F-592 (유저 2026-11-15): 「어디에 뭘 어떻게 그리던 거기에
      // 스냅이된단거임. 이상한 규칙 만들지말고」 — on Windows a pen hovering
      // lets Shift go in the engine's record with the key still down, and
      // the key's own repeat then comes as a key-down like any other
      // (`ShiftLine`). Windows holds Shift all along: so does the window's
      // line.
      testWidgets('🚨held, the next press lands on the line however long '
          'after, whatever the keyboard said of Shift meanwhile', (
        tester,
      ) async {
        ModifierKeys.debugWindowsKeyDown = (key) => key == vkShift;
        addTearDown(() => ModifierKeys.debugWindowsKeyDown = null);
        final origin = await pumpSheet(tester);
        final page = window('page-0');
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await alongTheDiagonal(tester, origin);
        for (var repeat = 0; repeat < 3; repeat += 1) {
          await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump(const Duration(seconds: 1));
          await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
          await tester.pump(const Duration(milliseconds: 30));
        }
        // (100, 120) falls across the diagonal at (110, 110).
        await stroke(tester, origin, [grid(100, 120)]);
        ModifierKeys.debugWindowsKeyDown = null;
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

        expect(inkUnder(page, grid(110, 110)), isTrue);
        expect(inkUnder(page, grid(100, 120)), isFalse);
      });

      // I-121-Q1: a finger's Shift (the switch on) let go is the key let go:
      // the one question the windows' lines ask counts the fingers on the
      // glass with the key ([CanvasTouchContacts.constrainIsHeld]).
      testWidgets('🚨a finger holding Shift, lifted and laid down again, is a '
          'new hold: the press lands where it is', (tester) async {
        AppInput.settings.value = AppInputSettings.testCorpusBaseline
            .copyWith(strokeFingerModifier: true);
        addTearDown(
          () => AppInput.settings.value = AppInputSettings.testCorpusBaseline,
        );
        final origin = await pumpSheet(tester);
        final page = window('page-0');
        // Beside the sheet, on the page under it — never a stroke's.
        Future<TestGesture> rest(int pointer) async {
          final finger = await tester.startGesture(
            origin + Offset(layout.documentSize.width + 20, 10),
            kind: PointerDeviceKind.touch,
            pointer: pointer,
          );
          await tester.pump();
          return finger;
        }

        var finger = await rest(9);
        await stroke(tester, origin, [
          grid(0, 0),
          grid(30, 34),
          grid(62, 60),
        ], kind: PointerDeviceKind.stylus);
        await finger.up();
        await tester.pump(const Duration(milliseconds: 20));
        finger = await rest(10);
        await stroke(tester, origin, [
          grid(100, 120),
        ], kind: PointerDeviceKind.stylus);
        await finger.up();
        await tester.pump();

        expect(inkUnder(page, grid(100, 120)), isTrue);
        expect(inkUnder(page, grid(110, 110)), isFalse);
      });
    });
  });

  testWidgets('the envelope: a stroke from box to box is laid in both, each '
      'keeping its own piece — and ONE undo', (
    tester,
  ) async {
    final layout = CutEnvelopeLayout.fit(
      form: const CutEnvelopeForm(
        id: 'test',
        name: 'Test',
        aspectRatio: 1,
        boxes: [
          EnvelopeBox(
            id: 'left',
            rect: EnvelopeRect(x: 0, y: 0, width: 0.5, height: 1),
          ),
          EnvelopeBox(
            id: 'right',
            rect: EnvelopeRect(x: 0.5, y: 0, width: 0.5, height: 1),
          ),
        ],
      ),
      paperWidth: 400,
      paperHeight: 400,
    );
    final controller = CutEnvelopeInkController()
      ..syncGeometry(aspectRatio: 1);
    addTearDown(controller.dispose);
    final history = HistoryManager();
    final strokeActive = ValueNotifier<bool>(false);
    addTearDown(strokeActive.dispose);
    final strokes = SheetInkStrokes();
    addTearDown(strokes.dispose);
    final windows = envelopeInkWindows(layout, cutId);
    await tester.binding.setSurfaceSize(const Size(440, 440));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 400,
              child: CutEnvelopeInkOverlay(
                controller: controller,
                windows: windows,
                brushToolState: ValueNotifier(BrushToolState.defaults),
                historyManager: history,
                viewport: CanvasViewport(),
                strokeActive: strokeActive,
                strokes: strokes,
                anEditMayBegin: null,
                reads: null,
              ),
            ),
          ),
        ),
      ),
    );
    final origin = tester.getTopLeft(find.byType(CutEnvelopeInkOverlay));
    final gesture = await tester.startGesture(
      origin + const Offset(100, 200),
      pointer: 7,
    );
    await tester.pump();
    await gesture.moveTo(origin + const Offset(200, 200));
    await tester.pump();
    await gesture.moveTo(origin + const Offset(300, 200));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    final left = windows.singleWhere((window) => window.id == 'left');
    final right = windows.singleWhere((window) => window.id == 'right');
    BitmapSurface surfaceOf(SheetInkWindow window) => controller
        .sessionStateFor(null, window.key)
        .canvasState
        .currentSurface;
    expect(
      inkAt(surfaceOf(left), left.placement.pixelOf(const Offset(150, 200))),
      isTrue,
    );
    expect(
      inkAt(surfaceOf(right), right.placement.pixelOf(const Offset(250, 200))),
      isTrue,
      reason: 'the box it ran on into has its piece',
    );
    expect(
      inkAt(surfaceOf(left), left.placement.pixelOf(const Offset(250, 200))),
      isFalse,
      reason: 'past its own box the left box keeps nothing',
    );

    history.undo();
    expect(controller.hasInkFor(null, left.key), isFalse);
    expect(controller.hasInkFor(null, right.key), isFalse);
  });
}
