import 'package:flutter/material.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_layer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_book.dart';
import 'package:anicel/src/ui/brush/sheet_canvas_panel.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_gesture_layer.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart'
    show LiveCelScreen;
import 'package:anicel/src/ui/sheet/sheet_ink_layer.dart' show SheetInkScreens;
import 'package:anicel/src/ui/sheet/sheet_ink_strokes.dart'
    show SheetInkStrokesHold;
import 'package:anicel/src/ui/timesheet/timesheet_document_painter.dart';
import 'package:anicel/src/ui/timesheet/timesheet_ink_controller.dart';
import 'package:anicel/src/ui/timesheet_tab_host.dart';
import 'package:anicel/src/ui/sheet/sheet_windows.dart' show sheetUnitsView;
import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/canvas_pill.dart';
import '../../helpers/device_viewport.dart';
import '../../helpers/sheet_paper_view.dart';
import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/text_finders.dart';

/// THE TIMESHEET'S PAGE VIEW LAYS ITS SHEETS ONE UNDER ANOTHER (F-201,
/// 유저 2026-09-27 F-201-timesheet-pages-Q1: 「타임시트 페이지 보기도
/// 쌓는다」) — the conte's and the viewer's law: the page turner's ◀ ▶ scroll
/// to a sheet, the readout reads the sheet you are on, and playback crossing
/// into a sheet moves the view to it.
///
/// ↩️R26 #41 (07-23) showed ONE sheet at a time and swapped the paper under
/// a view that never moved; its pins stood in this file.

/// 150 frames at 24fps and 6s pages = two sheets of paper.
const _twoPageDuration = 150;

const _dataModeKey = ValueKey<String>('timesheet-data-mode-toggle-button');
const _prevKey = ValueKey<String>('timesheet-previous-page-button');
const _nextKey = ValueKey<String>('timesheet-next-page-button');
const _pageLabelKey = ValueKey<String>('timesheet-page-readout');
const _pageInputKey = ValueKey<String>('timesheet-page-readout-input');

TimesheetDocument _document({int duration = _twoPageDuration}) {
  return TimesheetDocument.fromCut(
    cut: Cut(
      id: const CutId('cut-1'),
      name: 'Cut 1',
      layers: const [],
      duration: duration,
      canvasSize: const CanvasSize(width: 1280, height: 720),
    ),
    projectName: 'Project',
    fps: 24,
  );
}

/// The default project with its one cut stretched over two sheets.
Project _twoPageProject() {
  final project = createDefaultProject();
  final track = project.tracks.first;
  return project.copyWith(
    tracks: [
      track.copyWith(
        cuts: [track.cuts.first.copyWith(duration: _twoPageDuration)],
      ),
    ],
  );
}

void main() {
  group('TimesheetDocumentLayout — the sheets one under another', () {
    test('page view lays every sheet, each the paper it prints, one under '
        'another — the stack the exports print', () {
      final document = _document();
      final layout = TimesheetDocumentLayout(document: document);
      expect(document.pages, hasLength(2), reason: '⛔전제');

      expect(layout.pageIndexes, [0, 1]);
      expect(layout.pageRect(1).top, greaterThan(layout.pageRect(0).bottom));
      expect(layout.pageRect(0), layout.pageStack.pageRect(0));
      expect(layout.pageRect(1), layout.pageStack.pageRect(1));
      expect(layout.documentSize, layout.pageStack.size);
      // The paper spans both sheets and the gap between them.
      expect(layout.paper.top, layout.pageRect(0).top);
      expect(layout.paper.bottom, layout.pageRect(1).bottom);
    });

    test('a page read past the last sheet reads the last one — a shorter cut '
        'does not strand the reader on blank paper', () {
      final layout = TimesheetDocumentLayout(document: _document());
      final reading = ValueNotifier<int>(9);
      addTearDown(reading.dispose);
      final book = CanvasBook(pages: layout.pageStack, reading: reading);

      expect(book.page, 1);
      expect(layout.pageLabel(book.page), '2/2');
    });

    test('ink windows are laid for the pages asked — every page when none '
        'are named', () {
      final document = _document();
      final layout = TimesheetDocumentLayout(document: document);

      final second = timesheetInkWindows(
        layout: layout,
        cutId: const CutId('cut-1'),
        pages: const [1],
      );
      expect(second.map((window) => window.id), ['page-1']);
      expect(second.first.documentRect, layout.pageRect(1));

      final all = timesheetInkWindows(
        layout: layout,
        cutId: const CutId('cut-1'),
      );
      expect(all.map((window) => window.id), ['page-0', 'page-1']);
    });

    testWidgets('the ink shown is laid before its page is seen, as far off '
        'the panel as a screen is up', (tester) async {
      final layout = TimesheetDocumentLayout(document: _document());
      final controller = TimesheetInkController();
      addTearDown(controller.dispose);
      final spares = LiveCelScreen.spares(tester.view.devicePixelRatio);
      for (final (off, laid) in [(spares / 2, true), (spares * 2, false)]) {
        final view = CanvasViewport(
          panY: 600 + off - layout.pageRect(1).top,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                width: 800,
                height: 600,
                child: SheetInkStrokesHold(
                  builder: (context, strokes) => TimesheetInkScreens(
                    controller: controller,
                    layout: layout,
                    cutId: const CutId('cut-1'),
                    views: (live: view, shown: view),
                    surfaceOf: (_) => null,
                    strokes: strokes,
                    paper: const SizedBox.expand(),
                    drawnOn: false,
                  ),
                ),
              ),
            ),
          ),
        );
        final windows = tester
            .widget<SheetInkScreens>(find.byType(SheetInkScreens))
            .windows;
        expect(
          windows.map((window) => window.id).contains('page-1'),
          laid,
          reason: '$off past the foot of the panel',
        );
      }
    });
  });

  group('Timesheet page view', () {
    late EditorSessionManager session;
    late ValueNotifier<int> reading;

    TimesheetDocumentLayout layoutOf() => TimesheetDocumentLayout(
      document: TimesheetDocument.fromCut(
        cut: session.activeCutOrNull!,
        projectName: session.repository.requireProject().name,
        fps: session.projectSettings.projectFps,
      ),
    );

    Future<void> pumpHost(WidgetTester tester, {CanvasViewport? render}) async {
      session = EditorSessionManager(initialProject: _twoPageProject());
      addTearDown(session.dispose);
      final inkController = TimesheetInkController();
      addTearDown(inkController.dispose);
      final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
      addTearDown(brushTool.dispose);
      reading = ValueNotifier<int>(0);
      addTearDown(reading.dispose);

      await tester.binding.setSurfaceSize(const Size(1200, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TimesheetTabHost(
              session: session,
              reading: reading,
              // [render] is said in the sheet's units; the host keeps its
              // view in the paper's pixels (F-294).
              viewport: seedFromRender(
                tester,
                paperViewShowing(
                  render ?? CanvasViewport(),
                  layoutOf().paperScale,
                ),
              ),
              onViewportChanged: (_) {},
              inkController: inkController,
              brushToolState: brushTool,
              // Drawing ON: the sheet's ink windows are what follow the
              // pages on screen (the brush switch starts off since
              // 2026-09-25).
              brushAllowed: true,
              onBrushAllowedChanged: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    String pageText(WidgetTester tester) => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(_pageLabelKey),
            matching: find.anyText(),
          ),
        )
        .data!;

    bool enabled(WidgetTester tester, Key key) =>
        tester.appIconButton(find.byKey(key)).onPressed != null;

    /// The view the panel paints and hit-tests with — kept in the paper's
    /// pixels (F-294) — as the sheet's units read it.
    CanvasViewport painted(WidgetTester tester) => sheetUnitsView(
      tester
          .widget<CanvasViewportGestureLayer>(
            find.byType(CanvasViewportGestureLayer),
          )
          .viewport,
      layoutOf().paperScale,
    );

    /// Where [page]'s top stands on screen, down from the panel's top.
    double pageTopOnScreen(WidgetTester tester, int page) {
      final view = painted(tester);
      return layoutOf().pageRect(page).top * view.zoom + view.panY;
    }

    /// Where a turn puts a sheet's top: half a gap under the view's top —
    /// the window's, under the pill's band (유저 2026-09-30: 「판정을
    /// 알약까지 포함해서 판정. 타임시트 최대 스크롤기준이나」).
    double turnedTop(WidgetTester tester) =>
        pillBandOf(tester) +
        layoutOf().pageStack.gap / 2 * painted(tester).zoom;

    testWidgets('the MODE stays in the pill and the PAGES lie in the band '
        'under the bars', (tester) async {
      // 유저 확정 ⑥ (2026-08-13) split what used to be one row. The two mode
      // toggles are things you press while reading and stayed in the pill;
      // turning pages moved to a seat of its own — the left edge then, the
      // band under the bars since F-383 — because three controls at 44px of
      // the pill's shedding budget were most of what a rail-width sheet had
      // to spend, and what it spent them on was losing the lot.
      await pumpHost(tester);

      // R2 #13: the panbar is its own capsule on the top edge now, so what
      // the mode is left of is FIT — the head of the view controls it
      // shares the pill with.
      final fitX = tester
          .getCenter(find.byKey(const ValueKey<String>('canvas-viewport-fit')))
          .dx;

      final modeX = tester.getCenter(find.byKey(_dataModeKey)).dx;
      expect(modeX, lessThan(fitX));

      for (final key in [_prevKey, _pageLabelKey, _nextKey]) {
        expect(
          find.descendant(
            of: find.byKey(const ValueKey<String>('canvas-transport')),
            matching: find.byKey(key),
          ),
          findsOneWidget,
        );
      }

      // The status strip is gone entirely (R2 #13) and its commands came
      // with the page cluster into the one pill.
      expect(
        find.byKey(const ValueKey<String>('timesheet-brush-toggle-button')),
        findsOneWidget,
      );
      expect(
        tester
            .getCenter(
              find.byKey(
                const ValueKey<String>('timesheet-brush-toggle-button'),
              ),
            )
            .dx,
        lessThan(modeX),
      );
    });

    testWidgets('▶ scrolls to the next sheet — its top half a gap under the '
        'view\'s — and ◀ comes back; the ends disable', (tester) async {
      await pumpHost(tester, render: CanvasViewport());

      expect(pageText(tester), '1/2');
      expect(enabled(tester, _prevKey), isFalse);
      expect(enabled(tester, _nextKey), isTrue);

      await tester.tap(find.byKey(_nextKey));
      await tester.pumpAndSettle();

      expect(reading.value, 1);
      expect(pageText(tester), '2/2');
      expect(pageTopOnScreen(tester, 1), closeTo(turnedTop(tester), 1e-6));
      expect(enabled(tester, _prevKey), isTrue);
      expect(enabled(tester, _nextKey), isFalse);

      await tester.tap(find.byKey(_prevKey));
      await tester.pumpAndSettle();

      expect(reading.value, 0);
      expect(pageText(tester), '1/2');
      expect(
        pageTopOnScreen(tester, 0),
        closeTo(pillBandOf(tester), 1e-6),
        reason: 'the first sheet\'s top stops on the view\'s — the paper, '
            'under the pill\'s band',
      );
    });

    testWidgets('the page readout is the shared drag readout: dragging it '
        'turns pages, its PENCIL types one', (tester) async {
      await pumpHost(tester);

      // 8px per page (see the page turner) — 40px right is well past one page
      // but the last sheet clamps it.
      await tester.drag(find.byKey(_pageLabelKey), const Offset(40, 0));
      await tester.pumpAndSettle();
      expect(reading.value, 1);

      // The pencil under the readout opens the entry (tool-settings-panel-
      // tidy, 2026-10-10). ↩️A tap on the readout did (R10 — a double tap
      // before that), and every press waited for its release to know a tap
      // from a drag.
      await tester.tap(
        find.byKey(ValueKey<String>('${_pageLabelKey.value}-edit')),
      );
      await tester.pumpAndSettle();
      await openThePadsKeyboard(tester);
      await tester.enterText(find.byKey(_pageInputKey), '1');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(reading.value, 0);
    });

    testWidgets('the ink windows are the pages\' on screen: scrolling to the '
        'next sheet brings its own, and back takes it away', (tester) async {
      await pumpHost(tester, render: CanvasViewport());
      final second = find.byKey(
        const ValueKey<String>('timesheet-ink-page-1'),
      );

      expect(
        find.byKey(const ValueKey<String>('timesheet-ink-page-0')),
        findsOneWidget,
      );
      expect(
        second,
        findsNothing,
        reason: '⛔전제: the second sheet is below the view',
      );

      await tester.tap(find.byKey(_nextKey));
      await tester.pumpAndSettle();
      expect(second, findsOneWidget);

      // Back on the first sheet, the second is below the view again. (The
      // way down is not the mirror: a turn puts the sheet under the pill's
      // band, and the first sheet's tail still shows beside the pill.)
      await tester.tap(find.byKey(_prevKey));
      await tester.pumpAndSettle();
      expect(second, findsNothing);
    });

    testWidgets('playback started while the reader is on another sheet takes '
        'the reader to the playhead\'s at once — before the playhead leaves '
        'its sheet', (tester) async {
      await pumpHost(tester, render: CanvasViewport());
      await tester.tap(find.byKey(_nextKey));
      await tester.pumpAndSettle();
      expect(reading.value, 1, reason: '⛔전제: reading the second sheet');

      session.playbackRig.playback.play(scope: PlaybackScope.allCuts);
      await tester.pump();
      await tester.pump();

      expect(reading.value, 0);
      expect(pageText(tester), '1/2');

      session.playbackRig.playback.stop();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    });

    testWidgets('🚨stopped, a stand on the next sheet turns the reader to it '
        '— and a reader who turns away keeps the page while the playhead '
        'keeps its sheet', (tester) async {
      // 관제 2026-12-14 (conte-paper-follows-the-active-cut-and-the-playhead,
      // 유저에게 알림 · 되돌릴 수 있음): the sheets follow alike, playing or
      // not — the conte paper's law. ↩️Idle kept the page (e3f383117, no
      // user's word for it).
      await pumpHost(tester, render: CanvasViewport());
      final frames = layoutOf().document.pageFrameCount;
      expect(reading.value, 0, reason: '⛔전제');

      session.selectFrameIndex(frames + 2);
      await tester.pumpAndSettle();
      expect(reading.value, 1);

      await tester.tap(find.byKey(_prevKey));
      await tester.pumpAndSettle();
      expect(reading.value, 0, reason: '⛔전제: turned back by hand');

      session.selectFrameIndex(frames + 3);
      await tester.pumpAndSettle();
      expect(reading.value, 0, reason: 'the same sheet — the page is kept');
    });

    testWidgets('playback crossing into the next sheet moves the view to it '
        '— the reader goes where the playhead is', (tester) async {
      await pumpHost(tester, render: CanvasViewport());
      final layout = layoutOf();
      expect(reading.value, 0, reason: '⛔전제');

      session.playbackRig.playback.play(scope: PlaybackScope.allCuts);
      await tester.pump();
      session.playbackRig.playback.seekToGlobalFrame(
        layout.document.pageFrameCount + 2,
      );
      await tester.pump();
      await tester.pump();

      expect(reading.value, 1);
      expect(pageText(tester), '2/2');
      expect(pageTopOnScreen(tester, 1), closeTo(turnedTop(tester), 1e-6));

      session.playbackRig.playback.stop();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    });

    testWidgets('🎯F-779: a played row out of sight is brought to the '
        'window\'s top, the sheet\'s other half with it — and one in sight '
        'moves nothing', (tester) async {
      // The sheet's left half alone, a stretch of its rows.
      await pumpHost(tester, render: CanvasViewport(zoom: 4));
      final layout = layoutOf();
      Rect rowNow(int frame) {
        final view = painted(tester);
        final row = TimesheetPlayheadPainter.rowOf(
          layout.document,
          layout,
          frame,
        )!;
        return Rect.fromLTRB(
          row.left * view.zoom + view.panX,
          row.top * view.zoom + view.panY,
          row.right * view.zoom + view.panX,
          row.bottom * view.zoom + view.panY,
        );
      }

      final playback = session.playbackRig.playback;
      playback.play(scope: PlaybackScope.allCuts);
      await tester.pump();
      await tester.pump();
      final window = tester.getSize(find.byType(SheetCanvasPanel));
      Future<void> comesTo(int frame) async {
        playback.seekToGlobalFrame(frame);
        await tester.pump();
        await tester.pump();
      }

      final top = pillBandOf(tester);
      final half = layout.document.pageFrameCount ~/ 2;
      await comesTo(half - 1);
      expect(rowNow(half - 1).top, closeTo(top, 1e-6));
      await comesTo(half - 20);
      expect(rowNow(half - 20).top, closeTo(top, 1e-6));
      final stood = painted(tester);
      await comesTo(half - 19);
      expect(painted(tester), stood, reason: 'in sight');

      expect(
        rowNow(half).left,
        greaterThanOrEqualTo(window.width),
        reason: '⛔premise: the other half is out of the window',
      );
      await comesTo(half);
      expect(rowNow(half).left, lessThan(window.width));
      expect(rowNow(half).top, greaterThanOrEqualTo(top - 1e-6));
      expect(rowNow(half).bottom, lessThanOrEqualTo(window.height));
      expect(painted(tester).zoom, stood.zoom);

      playback.stop();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    });
  });
}
