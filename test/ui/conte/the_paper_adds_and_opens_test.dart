import 'package:anicel/src/core/page_stack.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/conte/conte_book_page.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_sheet_builder.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_layer_policy.dart'
    show storyboardLayerForCut;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_conte_with_words.dart';
import '../../helpers/device_viewport.dart';
import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/sheet_paper_view.dart';

/// 🗣️유저 2026-12-29 (card the-conte-paper-is-edited-on-the-paper):
/// 「콘티용지패널은 그냥 컷번호칸쪽의 아래쪽을 패널추가로하고, 컷 추가를 그
/// 왼쪽 여백쪽의 컷 사이에 + 두자 … 그리고 컷이름누르면 컷이름 변경가능하고 …
/// 초던 컷이름이던 누르면 창뜸. 브러시허용켜도 +는 존재하고 조작가능」.
///
/// The film: cut a [0, 8) of two panels, c [8, 16) of one, d [16, 24) with
/// no conte ([aConteWithWords]) — four rows of the page.
void main() {
  /// The panel at a point a pixel, its first page of cells whole on screen.
  Future<(EditorSessionManager, ContePageLayout)> pump(
    WidgetTester tester, {
    bool brush = false,
    Project? film,
  }) async {
    final session = EditorSessionManager(
      initialProject: film ?? aConteWithWords(),
    );
    addTearDown(session.dispose);
    final metrics = ConteSheetMetrics(
      cameraAspect: session.camera.cameraFrameAspect,
    );
    final pages = layoutConteBook(
      buildConteSheetSource(session.repository.requireProject()),
      metrics: metrics,
    );
    // The cover, its blank back, then the cells.
    final stack = PageStack([
      for (var page = 0; page < 3; page += 1)
        Size(metrics.pageWidth, metrics.pageHeight),
    ]);
    final ink = ConteInkController();
    addTearDown(ink.dispose);
    final tool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    addTearDown(tool.dispose);
    await tester.binding.setSurfaceSize(const Size(900, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: session,
            builder: (context, _) => ConteTabHost(
              session: session,
              thumbnails: null,
              viewport: seedFromRender(
                tester,
                paperViewShowing(
                  CanvasViewport(
                    panX: 20,
                    panY: (20 - stack.pageRect(2).top).roundToDouble(),
                  ),
                  metrics.paperScale,
                ),
              ),
              inkController: ink,
              brushToolState: tool,
              brushAllowed: brush,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (session, pages[2]);
  }

  List<Cut> cutsOf(EditorSessionManager s) =>
      s.repository.requireProject().tracks.single.cuts;

  List<(String, int)> lengthsOf(EditorSessionManager s) => [
    for (final cut in cutsOf(s)) (cut.name, cut.duration),
  ];

  Finder keyed(String key) => find.byKey(ValueKey<String>(key));

  /// A press at [paper] of the page of cells, where the screen shows it.
  Future<void> pressPaper(WidgetTester tester, Offset paper) async {
    final page = keyed('conte-page-2');
    final view = tester.widget<ConteBookPage>(page).views.shown;
    final at = view.canvasToViewport(CanvasPoint(x: paper.dx, y: paper.dy));
    await tester.tapAt(tester.getTopLeft(page) + Offset(at.x, at.y));
    await tester.pumpAndSettle();
  }

  for (final brush in [false, true]) {
    final how = brush ? 'with the brush on' : 'with the brush off';

    testWidgets('🎯$how, the ＋ between two cuts puts a second of a cut there, '
        'named and stood in as a new cut is — one undo', (tester) async {
      final (s, _) = await pump(tester, brush: brush);

      await tester.tap(keyed('conte-add-cut-after-a'));
      await tester.pumpAndSettle();

      expect([for (final (name, _) in lengthsOf(s)) name], [
        'a',
        'B',
        'c',
        'd',
      ]);
      expect(cutsOf(s)[1].duration, 24);
      expect([for (final cut in cutsOf(s)) cut.leadingGapFrames], [0, 0, 0, 0]);
      expect(s.activeCutOrNull?.id, cutsOf(s)[1].id);

      s.historyManager.undo();
      expect(lengthsOf(s), [('a', 8), ('c', 8), ('d', 8)]);
    });

    testWidgets('$how, the ＋ at a cut\'s foot puts a panel at its end, stood '
        'on — one undo', (tester) async {
      final (s, _) = await pump(tester, brush: brush);
      s.selectCut(const CutId('d'));
      await tester.pumpAndSettle();

      await tester.tap(keyed('conte-add-panel-a'));
      await tester.pumpAndSettle();

      expect(lengthsOf(s), [('a', 32), ('c', 8), ('d', 8)]);
      final row = storyboardLayerForCut(cutsOf(s).first)!;
      expect(row.timeline.keys, [0, 4, 8]);
      expect(s.activeCutOrNull?.id, const CutId('a'));
      expect(s.currentFrameIndex, 8);
      expect(s.activeLayerId, row.id);

      s.historyManager.undo();
      expect(lengthsOf(s), [('a', 8), ('c', 8), ('d', 8)]);
    });
  }

  testWidgets('the first ＋ puts a cut before the film\'s first, the last '
      'after its last', (tester) async {
    final (s, _) = await pump(tester);

    await tester.tap(keyed('conte-add-cut-after-'));
    await tester.pumpAndSettle();
    await tester.tap(keyed('conte-add-cut-after-d'));
    await tester.pumpAndSettle();

    final names = [for (final cut in cutsOf(s)) cut.name];
    expect(names, hasLength(5));
    expect(names.sublist(1, 4), ['a', 'c', 'd']);
    expect(s.activeCutOrNull?.id, cutsOf(s).last.id);
  });

  testWidgets('a film with no cut offers one ＋, over its first row, and it '
      'makes the first cut', (tester) async {
    final film = aConteWithWords();
    final (s, _) = await pump(
      tester,
      film: film.copyWith(
        tracks: [film.tracks.single.copyWith(cuts: const [])],
      ),
    );

    await tester.tap(keyed('conte-add-cut-after-'));
    await tester.pumpAndSettle();

    expect(lengthsOf(s), [('1', 24)]);
    expect(s.activeCutOrNull?.id, cutsOf(s).single.id);
  });

  testWidgets('🎯a cut\'s name opens the window that names it, over the cut '
      'stood in; under it the box goes to the cell as before', (tester) async {
    final (s, page) = await pump(tester);
    final m = page.metrics;
    final x = (m.cutColumnLeft + m.cutColumnRight) / 2;

    await pressPaper(tester, Offset(x, m.rowTop(2) + 12));

    expect(s.activeCutOrNull?.id, const CutId('c'));
    final field = keyed('rename-cut-text-field');
    expect(field, findsOneWidget);
    await tester.enterText(field, '12B');
    await tester.tap(keyed('rename-cut-confirm-button'));
    await tester.pumpAndSettle();
    expect([for (final (name, _) in lengthsOf(s)) name], ['a', '12B', 'd']);

    await pressPaper(tester, Offset(x, m.rowTop(0) + m.rowHeight / 2));
    expect(s.activeCutOrNull?.id, const CutId('a'));
    expect(field, findsNothing);
  });

  /// Presses the TIME column [down] a row, [row] rows down, and gives
  /// [frames] to the window it opens — under [prefix], or none.
  Future<void> giveLength(
    WidgetTester tester,
    ContePageLayout page, {
    required int row,
    required double down,
    required String prefix,
    required int frames,
  }) async {
    final m = page.metrics;
    await pressPaper(
      tester,
      Offset(
        (m.timeLeft + m.bodyRight) / 2,
        m.rowTop(row) + m.rowHeight * down,
      ),
    );
    expect(keyed('$prefix-dialog'), findsOneWidget);
    await tester.tap(keyed('$prefix-entry-frames'));
    await tester.pump();
    await typeOnThePad(tester, '$prefix-field', '$frames');
    await tester.tap(keyed('$prefix-apply'));
    await tester.pumpAndSettle();
  }

  testWidgets('🎯a length pressed opens the window that sets it: the total at '
      'a cut\'s foot the cut\'s, a panel\'s own the panel\'s', (tester) async {
    final (s, page) = await pump(tester);
    Iterable<int?> panels() => storyboardLayerForCut(
      cutsOf(s).first,
    )!.timeline.values.map((panel) => panel.length);

    await giveLength(
      tester,
      page,
      row: 0,
      down: 0.5,
      prefix: 'conte-panel-length',
      frames: 6,
    );
    expect(panels(), [6, 4], reason: 'the first panel\'s');
    expect(lengthsOf(s), [('a', 10), ('c', 8), ('d', 8)]);
    expect(s.activeCutOrNull?.id, const CutId('a'));

    await giveLength(
      tester,
      page,
      row: 1,
      down: 0.5,
      prefix: 'conte-panel-length',
      frames: 5,
    );
    expect(panels(), [6, 5], reason: 'the last panel\'s, over the total');

    await giveLength(
      tester,
      page,
      row: 1,
      down: 0.9,
      prefix: 'cut-end-line',
      frames: 20,
    );
    expect(lengthsOf(s), [('a', 20), ('c', 8), ('d', 8)]);
    expect(panels(), [6, 14]);

    // One panel prints one length: its cut's, all the way up.
    await giveLength(
      tester,
      page,
      row: 2,
      down: 0.2,
      prefix: 'cut-end-line',
      frames: 9,
    );
    expect(lengthsOf(s), [('a', 20), ('c', 9), ('d', 8)]);
  });

  testWidgets('🎯a panel\'s length is its own: a band held over it and the '
      'next hands it to neither', (tester) async {
    final (s, page) = await pump(tester);
    s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
      trackId: wordsTrack,
      anchorRow: conteRowOfWords,
      startFrame: 0,
      endFrameExclusive: 8,
    );
    await tester.pumpAndSettle();

    await giveLength(
      tester,
      page,
      row: 0,
      down: 0.5,
      prefix: 'conte-panel-length',
      frames: 6,
    );
    final row = storyboardLayerForCut(cutsOf(s).first)!;
    expect([for (final panel in row.timeline.values) panel.length], [6, 4]);
    expect(lengthsOf(s), [('a', 10), ('c', 8), ('d', 8)]);

    s.historyManager.undo();
    expect(s.historyManager.canUndo, isFalse, reason: 'it was one');
    s.edgeDrag.setBlockLength(row.id, start: 0, length: 4);
    expect(s.historyManager.canUndo, isFalse, reason: 'it was so already');
  });

  testWidgets('with the brush on, a press on a name or a length is the '
      'pen\'s', (tester) async {
    final (_, page) = await pump(tester, brush: true);
    final m = page.metrics;
    await pressPaper(
      tester,
      Offset((m.cutColumnLeft + m.cutColumnRight) / 2, m.rowTop(0) + 12),
    );
    await pressPaper(
      tester,
      Offset((m.timeLeft + m.bodyRight) / 2, m.rowTop(1) + m.rowHeight * 0.9),
    );
    expect(find.byType(Dialog), findsNothing);
    expect(keyed('rename-cut-text-field'), findsNothing);
    expect(keyed('cut-end-line-dialog'), findsNothing);
  });
}
