import 'package:anicel/src/ui/widgets/app_window.dart' show AppWindow;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/sheet_canvas_panel.dart';
import 'package:anicel/src/ui/conte/conte_book_page.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_sheet_builder.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';
import 'package:anicel/src/ui/sheet/sheet_playhead.dart';
import 'package:anicel/src/ui/widgets/cursor_notice.dart'
    show CursorNoticeController;

import '../../helpers/a_canvas_whose_frame_is_told.dart';
import '../../helpers/canvas_pill.dart';

/// 🗣️conte-paper-follows-the-active-cut-and-the-playhead (유저 2026-12-14,
/// 관제 전달): Q1 = 3 「쪽 단위로만 — 타임시트와 같은 코드」 · Q2 = 「타임시트
/// 처럼 위에 반투명으로 덮는다」 — the paper turns to the page of the cell the
/// playhead stands on, and washes that cell's two ends (F-711), as the
/// timesheet turns to its row's sheet and washes the row.
/// Closes the window a press on a cut's name or its seconds opens over the
/// cell it went to (🗣️유저 2026-12-29, card
/// the-conte-paper-is-edited-on-the-paper: 「초던 컷이름이던 누르면 창뜸」).
Future<void> closeTheWindow(WidgetTester tester) async {
  if (find.byType(AppWindow).evaluate().firstOrNull case final window?) {
    Navigator.of(window).pop();
    await tester.pumpAndSettle();
  }
}

void main() {
  /// Eight one-cell cuts: five rows a page, so two body pages (2 and 3)
  /// after the cover and its blank back.
  Project project() => Project(
    id: const ProjectId('book'),
    name: 'Book',
    createdAt: DateTime.utc(2026, 12, 14),
    tracks: [
      Track(
        id: const TrackId('track'),
        name: 'Video',
        cuts: [
          for (var index = 1; index <= 8; index += 1)
            Cut(
              id: CutId('$index'),
              name: '$index',
              duration: 12,
              canvasSize: const CanvasSize(width: 640, height: 360),
              layers: [
                Layer(
                  id: LayerId('$index-sb'),
                  name: 'SB',
                  kind: LayerKind.storyboard,
                  frames: [Frame(id: FrameId('$index-0'), duration: 1)],
                  timeline: {
                    0: TimelineExposure.drawing(
                      FrameId('$index-0'),
                      length: 12,
                    ),
                  },
                ),
              ],
            ),
        ],
      ),
    ],
  );

  /// The view the paper keeps.
  late ValueNotifier<CanvasViewport?> view;

  /// The paper with its brush off, opened on its first body page.
  Future<(EditorSessionManager, List<ContePageLayout>)> pump(
    WidgetTester tester, {
    Project? of,
  }) async {
    final session = EditorSessionManager(initialProject: of ?? project());
    addTearDown(session.dispose);
    final pages = layoutConteBook(
      buildConteSheetSource(session.repository.requireProject()),
      metrics: ConteSheetMetrics(
        cameraAspect: session.camera.cameraFrameAspect,
      ),
    );
    view = ValueNotifier<CanvasViewport?>(null);
    addTearDown(view.dispose);
    final ink = ConteInkController();
    addTearDown(ink.dispose);
    final tool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    addTearDown(tool.dispose);
    await tester.binding.setSurfaceSize(const Size(900, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: Listenable.merge([session, view]),
            builder: (context, _) => ConteTabHost(
              session: session,
              thumbnails: null,
              viewportController: view,
              inkController: ink,
              brushToolState: tool,
              brushAllowed: false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (session, pages);
  }

  /// The page the reader is on.
  int reading(WidgetTester tester) => tester
      .widget<SheetCanvasPanel>(find.byType(SheetCanvasPanel))
      .book!
      .page;

  /// Where page [pageIndex] washes the playhead's place, now.
  List<Rect> washOn(WidgetTester tester, int pageIndex) =>
      (tester
                  .widget<CustomPaint>(
                    find.descendant(
                      of: find.byKey(ValueKey<String>('conte-page-$pageIndex')),
                      matching: find.byKey(
                        const ValueKey<String>('conte-playhead-overlay'),
                      ),
                    ),
                  )
                  .painter!
              as SheetPlayheadPainter)
          .placeOf();

  /// [cell]'s two ends across its rows — its CUT column and its TIME
  /// column (F-711) — measured off the page, not asked of the host.
  List<Rect> endsOfCell(ContePlacedCell cell, ConteSheetMetrics metrics) {
    final top = metrics.rowTop(cell.rowOnPage);
    final bottom = metrics.rowTop(cell.rowOnPage + cell.rowSpan);
    return [
      Rect.fromLTRB(metrics.cutColumnLeft, top, metrics.cutColumnRight, bottom),
      Rect.fromLTRB(metrics.timeLeft, top, metrics.bodyRight, bottom),
    ];
  }

  List<Rect> endsOf(
    List<ContePageLayout> pages,
    int pageIndex,
    String cutId,
  ) => endsOfCell(
    pages[pageIndex].cells.firstWhere((cell) => cell.cutId == cutId),
    pages[pageIndex].metrics,
  );

  testWidgets('🚨F-711: the wash lies on the cell\'s cut name and its '
      'seconds alone — its picture and its words stay clear', (tester) async {
    final (_, pages) = await pump(tester);
    final cell = pages[2].cells.firstWhere((cell) => cell.cutId == '1');

    final wash = washOn(tester, 2);

    expect(wash, endsOfCell(cell, pages[2].metrics));
    for (final rect in wash) {
      for (final clear in [
        cell.pictureRect,
        cell.actionRect,
        cell.dialogueRect,
      ]) {
        expect(rect.intersect(clear).isEmpty, isTrue, reason: '$rect × $clear');
      }
    }
  });

  testWidgets('🚨a stand on a cut on another page turns the paper to it and '
      'washes its cell', (tester) async {
    final (session, pages) = await pump(tester);
    expect(reading(tester), 2, reason: '⛔전제: open on the first body page');
    expect(washOn(tester, 2), endsOf(pages, 2, '1'), reason: '⛔전제: cut 1');

    session.selectCut(const CutId('7'));
    await tester.pumpAndSettle();

    expect(reading(tester), 3);
    expect(washOn(tester, 3), endsOf(pages, 3, '7'));
  });

  testWidgets('a reader who turns away keeps the page while the playhead '
      'keeps its page and cut — another cut turns it again', (tester) async {
    final (session, pages) = await pump(tester);
    session.selectCut(const CutId('7'));
    await tester.pumpAndSettle();
    expect(reading(tester), 3, reason: '⛔전제');

    await tester.tap(
      find.byKey(const ValueKey<String>('conte-previous-page-button')),
    );
    await tester.pumpAndSettle();
    expect(reading(tester), 2, reason: '⛔전제: turned back by hand');
    expect(washOn(tester, 2), isEmpty, reason: 'its cell is on page 3');

    session.selectFrameIndex(5);
    await tester.pumpAndSettle();
    expect(reading(tester), 2, reason: 'the same cell — the page is kept');

    session.selectCut(const CutId('8'));
    await tester.pumpAndSettle();
    expect(reading(tester), 3);
    expect(washOn(tester, 3), endsOf(pages, 3, '8'));
  });

  /// The middle of [place], a rect of page [pageIndex]'s paper, on the
  /// screen.
  Offset onScreen(WidgetTester tester, int pageIndex, Rect place) {
    final page = find.byKey(ValueKey<String>('conte-page-$pageIndex'));
    final at = tester
        .widget<ConteBookPage>(page)
        .views
        .shown
        .canvasToViewport(CanvasPoint(x: place.center.dx, y: place.center.dy));
    return tester.getTopLeft(page) + Offset(at.x, at.y);
  }

  group('F-779: a film played', () {
    late EditorSessionManager session;
    late List<ContePageLayout> pages;

    /// The cell of [cutId], across its rows, on the screen — down from the
    /// window's top, under the pill's band.
    ({double top, double bottom}) cellOf(WidgetTester tester, String cutId) {
      final page = pages.firstWhere(
        (page) => page.cells.any((cell) => cell.cutId == cutId),
      );
      final [number, _] = endsOf(pages, page.pageIndex, cutId);
      final window =
          tester.getTopLeft(find.byType(SheetCanvasPanel)).dy +
          pillBandOf(tester);
      double down(double y) =>
          onScreen(
            tester,
            page.pageIndex,
            Rect.fromLTRB(number.left, y, number.right, y),
          ).dy -
          window;
      return (top: down(number.top), bottom: down(number.bottom));
    }

    /// The film played from its first frame, the paper zoomed on the page's
    /// top until three cells stand in the window.
    Future<void> play(WidgetTester tester) async {
      (session, pages) = await pump(tester);
      // A hand on the paper, so the view is the reader's to zoom.
      final [number, _] = endsOf(pages, 2, '1');
      await tester.dragFrom(
        onScreen(tester, 2, number),
        const Offset(0, 40),
      );
      await tester.pumpAndSettle();
      view.value = view.value!.copyWith(zoom: view.value!.zoom * 1.8);
      await tester.pumpAndSettle();
      session.playbackRig.playback.play(scope: PlaybackScope.allCuts);
      await tester.pump();
      await tester.pump();
      expect(cellOf(tester, '1').top, greaterThan(-0.5));
    }

    Future<void> comesTo(WidgetTester tester, int cut) async {
      session.playbackRig.playback.seekToGlobalFrame((cut - 1) * 12 + 2);
      await tester.pump();
      await tester.pump();
    }

    Future<void> stop(WidgetTester tester) async {
      session.playbackRig.playback.stop();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
    }

    testWidgets('🎯the paper stays while the playhead\'s cell is in sight, '
        'and stands it at the window\'s top once it is not — no zoom, '
        'nothing across', (tester) async {
      await play(tester);
      final window =
          tester.getSize(find.byType(SheetCanvasPanel)).height -
          pillBandOf(tester) -
          bandCoverOf(tester);
      final before = view.value!;
      // The first cut whose cell is not whole in the window.
      final out = [
        for (var cut = 2; cut <= 5; cut += 1)
          if (cellOf(tester, '$cut').bottom > window) cut,
      ].first;
      expect(out, greaterThan(2), reason: '⛔premise: one more in sight');

      await comesTo(tester, out - 1);
      expect(view.value, before, reason: 'in sight');

      await comesTo(tester, out);
      // The view is shown on the device's pixels: within half of one.
      expect(
        cellOf(tester, '$out').top,
        closeTo(0, 0.5 / tester.view.devicePixelRatio + 1e-6),
      );
      expect(view.value!.copyWith(panY: before.panY), before);
      expect(reading(tester), 2);
      await stop(tester);
    });

    testWidgets('🚨a hand on the paper has it: nothing moves under it, and '
        'the run takes it up at the next cell', (tester) async {
      await play(tester);
      final before = view.value!;
      final hand = await tester.startGesture(
        tester.getCenter(find.byType(SheetCanvasPanel)),
      );
      await comesTo(tester, 5);
      expect(view.value, before);
      await comesTo(tester, 7);
      expect(view.value, before, reason: 'nor to another page');

      await hand.up();
      await tester.pump();
      expect(view.value, before, reason: 'the same cell');
      await comesTo(tester, 8);
      expect(cellOf(tester, '8').top, greaterThan(-0.5));
      expect(reading(tester), 3);
      await stop(tester);
    });

    testWidgets('stopped, a stand on a cell out of sight on the page read '
        'leaves the paper (Q1 = 3, by pages alone)', (tester) async {
      await play(tester);
      await stop(tester);
      final before = view.value;
      session.selectCut(const CutId('5'));
      await tester.pumpAndSettle();
      expect(view.value, before);
    });
  });

  // F-753 (유저 2026-12-26): 「컷 번호 써져있는 칸 눌러도 해당컷으로
  // 이동하게. 그림칸 눌러서 이동하는거랑 법/규칙 통일」 · -Q1 「시간 칸도
  // 간다」.
  for (final (column, end) in const [('number', 0), ('seconds', 1)]) {
    testWidgets('🎯a press on a cut\'s $column goes to the cut, as one on its '
        'picture does — and one that drags pans the paper', (tester) async {
      final (session, pages) = await pump(tester);
      Offset printed(String cutId) =>
          onScreen(tester, 2, endsOf(pages, 2, cutId)[end]);
      Rect picture(String cutId) =>
          pages[2].cells.firstWhere((cell) => cell.cutId == cutId).pictureRect;

      await tester.tapAt(printed('3'));
      await tester.pumpAndSettle();
      await closeTheWindow(tester);
      final byPrint = (session.activeCutId, session.currentFrameIndex);
      final row = session.activeLayerId;
      expect(byPrint, (const CutId('3'), 0));
      expect(washOn(tester, 2), endsOf(pages, 2, '3'));

      session.selectCut(const CutId('1'));
      await tester.pumpAndSettle();
      await tester.tapAt(onScreen(tester, 2, picture('3')));
      await tester.pumpAndSettle();
      expect((session.activeCutId, session.currentFrameIndex), byPrint);
      expect(session.activeLayerId, row, reason: 'on the same row');

      final before = printed('4');
      await tester.dragFrom(before, const Offset(0, -120));
      await tester.pumpAndSettle();
      expect(session.activeCutId, const CutId('3'), reason: 'no press');
      expect(printed('4'), isNot(before), reason: 'the paper went along');
    });
  }

  testWidgets('the words\' column takes no such press (F-753-Q1 = a)', (
    tester,
  ) async {
    final (session, pages) = await pump(tester);
    final metrics = pages[2].metrics;
    final [_, seconds] = endsOf(pages, 2, '3');

    await tester.tapAt(
      onScreen(
        tester,
        2,
        Rect.fromLTRB(
          metrics.dialogueLeft,
          seconds.top,
          metrics.timeLeft,
          seconds.bottom,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(session.activeCutId, const CutId('1'));
    // This film has no S row to write a line on, and the press says so.
    await tester.pump(CursorNoticeController.defaultDuration);
  });

  /// Cuts `1` and `2` of 24 frames joined by an O.L of 12 on frames
  /// 18–29: `2` runs six frames of its own before its start, and its
  /// conte — two cells of 12 — begins there (F-227).
  Project arrivedInto() {
    Cut cut(String name, Map<int, TimelineExposure> conte) => Cut(
      id: CutId(name),
      name: name,
      duration: 24,
      canvasSize: const CanvasSize(width: 640, height: 360),
      layers: [
        Layer(
          id: LayerId('$name-sb'),
          name: 'SB',
          kind: LayerKind.storyboard,
          frames: [
            for (final exposure in conte.values)
              Frame(id: exposure.frameId!, duration: 1),
          ],
          timeline: conte,
        ),
      ],
    );
    final bare = Track(
      id: const TrackId('track'),
      name: 'Video',
      cuts: [
        cut('1', {
          0: const TimelineExposure.drawing(FrameId('1-0'), length: 24),
        }),
        cut('2', {
          6: const TimelineExposure.drawing(FrameId('2-0'), length: 12),
          18: const TimelineExposure.drawing(FrameId('2-1'), length: 12),
        }),
      ],
    );
    return Project(
      id: const ProjectId('arrived'),
      name: 'Arrived',
      createdAt: DateTime.utc(2026, 12, 14),
      tracks: [
        bare.copyWith(
          transitionLayer: bare.transitionLayer.copyWith(
            instructions: {
              18: const InstructionEvent(instructionId: 'ol', length: 12),
            },
          ),
        ),
      ],
    );
  }

  testWidgets('🚨in a cut an O.L arrives into, the wash stands on the cell '
      'that prints the frame — its conte counts from its start, not its '
      'own first frame', (tester) async {
    final (session, pages) = await pump(tester, of: arrivedInto());
    final cells = [
      for (final cell in pages[2].cells)
        if (cell.cutId == '2') cell,
    ];
    expect(cells, hasLength(2), reason: '⛔전제: two cells of 12');

    session.selectCut(const CutId('2'));
    session.selectFrameIndex(15);
    await tester.pumpAndSettle();

    // Its own frame 15 is its conte's 9 — the first cell's 0–11.
    expect(washOn(tester, 2), endsOfCell(cells.first, pages[2].metrics));

    session.selectFrameIndex(27);
    await tester.pumpAndSettle();

    // Its own 27, the conte's 21 — the second cell's 12–23.
    expect(washOn(tester, 2), endsOfCell(cells.last, pages[2].metrics));

    session.selectFrameIndex(15);
    await tester.pumpAndSettle();
    expect(
      washOn(tester, 2),
      endsOfCell(cells.first, pages[2].metrics),
      reason: '⛔전제: back on the first cell',
    );

    // A press on the second cell's picture, and one on either column beside
    // a cell (F-753).
    for (final (cell, place, frame) in [
      (cells.last, cells.last.pictureRect, 18),
      for (final end in [0, 1]) ...[
        (cells.first, endsOfCell(cells.first, pages[2].metrics)[end], 6),
        (cells.last, endsOfCell(cells.last, pages[2].metrics)[end], 18),
      ],
    ]) {
      await tester.tapAt(onScreen(tester, 2, place));
      await tester.pumpAndSettle();
      await closeTheWindow(tester);

      // The conte's 12 is its own 18 — where the press lands, on that cell.
      expect(session.cutUnderPlayhead.resolve()?.localFrame, frame);
      expect(washOn(tester, 2), endsOfCell(cell, pages[2].metrics));
    }
  });

  // D7-2-Q4 (유저 2026-12-19): 「눈금자가 캔버스를 따라간다」.
  testWidgets('🚨the wash goes to another cell as the canvas shows its frame', (
    tester,
  ) async {
    final (session, pages) = await pump(tester, of: arrivedInto());
    final cells = [
      for (final cell in pages[2].cells)
        if (cell.cutId == '2') cell,
    ];
    session.selectCut(const CutId('2'));
    session.selectFrameIndex(15);
    await tester.pumpAndSettle();
    final screen = aCanvasToldOf(session);

    session.frameScrub.scrubFrameIndex(27);
    screen
      ..standHanded = session.playheadCursors.stand
      ..isOnItsWay = true;
    await tester.pump();
    expect(session.currentFrameIndex, 27, reason: '⛔전제: it stands there');
    expect(
      washOn(tester, 2),
      endsOfCell(cells.first, pages[2].metrics),
      reason: 'the canvas shows frame 15 still',
    );

    screen
      ..standUp = session.playheadCursors.stand
      ..isOnItsWay = false;
    session.playheadCursors.canvas.moved();
    await tester.pump();
    expect(washOn(tester, 2), endsOfCell(cells.last, pages[2].metrics));
  });
}
