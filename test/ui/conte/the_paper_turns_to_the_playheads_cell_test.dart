import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart'
    show InstructionEvent;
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
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_sheet_builder.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/sheet/sheet_playhead.dart';

import '../../helpers/a_canvas_whose_frame_is_told.dart';

/// 🗣️conte-paper-follows-the-active-cut-and-the-playhead (유저 2026-12-14,
/// 관제 전달): Q1 = 3 「쪽 단위로만 — 타임시트와 같은 코드」 · Q2 = 「타임시트
/// 처럼 위에 반투명으로 덮는다」 — the paper turns to the page of the cell the
/// playhead stands on, and washes that cell's two ends (F-711), as the
/// timesheet turns to its row's sheet and washes the row.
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
    final view = ValueNotifier<CanvasViewport?>(null);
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

    // A press on the second cell's picture — the tap layer lays the
    // page's cells last first.
    await tester.tap(
      find
          .descendant(
            of: find.byKey(const ValueKey<String>('conte-page-2')),
            matching: find.descendant(
              of: find.byKey(const ValueKey<String>('conte-cell-tap-layer')),
              matching: find.byType(GestureDetector),
            ),
          )
          .first,
    );
    await tester.pumpAndSettle();

    // The conte's 12 is its own 18 — where the press lands, on that cell.
    expect(session.cutUnderPlayhead.resolve()?.localFrame, 18);
    expect(washOn(tester, 2), endsOfCell(cells.last, pages[2].metrics));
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
