import 'package:anicel/src/core/page_stack.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/conte/conte_book_page.dart';
import 'package:anicel/src/ui/conte/conte_ink.dart';
import 'package:anicel/src/ui/conte/conte_sheet_builder.dart';
import 'package:anicel/src/ui/conte/conte_tab_host.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart'
    show StoryboardThumbnails;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'a_conte_with_words.dart';
import 'device_viewport.dart';
import 'sheet_paper_view.dart';

/// The conte's panel in a [window], its first page of cells at its top left
/// corner, [zoom] pixels a point: the session and that page. The film is
/// [aConteWithWords] where none is handed; the panel stands [within] what a
/// test names round it.
Future<(EditorSessionManager, ContePageLayout)> pumpContePaper(
  WidgetTester tester, {
  bool brush = false,
  Project? film,
  Size window = const Size(900, 1000),
  double zoom = 1,
  StoryboardThumbnails? thumbnails,
  Widget Function(Widget panel)? within,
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
  await tester.binding.setSurfaceSize(window);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ListenableBuilder(
          listenable: session,
          builder: (context, _) => (within ?? (panel) => panel)(
            ConteTabHost(
              session: session,
              thumbnails: thumbnails,
              viewport: seedFromRender(
                tester,
                paperViewShowing(
                  CanvasViewport(
                    zoom: zoom,
                    panX: 20,
                    panY: (20 - stack.pageRect(2).top * zoom).roundToDouble(),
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
    ),
  );
  await tester.pumpAndSettle();
  return (session, pages[2]);
}

Finder keyed(String key) => find.byKey(ValueKey<String>(key));

/// A press at [paper] of the page of cells, where the screen shows it.
Future<void> pressPaper(WidgetTester tester, Offset paper) async {
  final page = keyed('conte-page-2');
  final view = tester.widget<ConteBookPage>(page).views.shown;
  final at = view.canvasToViewport(CanvasPoint(x: paper.dx, y: paper.dy));
  await tester.tapAt(tester.getTopLeft(page) + Offset(at.x, at.y));
  await tester.pumpAndSettle();
}
