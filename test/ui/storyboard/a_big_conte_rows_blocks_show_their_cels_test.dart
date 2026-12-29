import 'package:flutter/gestures.dart' show HitTestResult, PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/conte_group.dart' show storyboardLayerForCut;
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart'
    show LayerRowAddress;
import 'package:anicel/src/models/track_camera_row.dart'
    show trackCameraRowId;
import 'package:anicel/src/models/track_conte_row.dart' show trackConteRowId;
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/panel_picture_paint.dart' show panelBandHeight;
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/timeline/collapsed_row_overlay.dart';
import 'package:anicel/src/ui/timeline/row_picture.dart' show RowPictures;
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineStandingWashColor;
import 'package:anicel/src/ui/timeline/timeline_frame_hover.dart'
    show TimelineHoverWash;
import 'package:anicel/src/ui/timeline/timeline_row_block_pictures.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';
import 'package:anicel/src/ui/timeline/timeline_row_edit_chrome.dart'
    show TimelineRowChromeResolver, TimelineRowEditChromeLayer;

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/storyboard_host.dart' show pumpStoryboardHostOn;
import '../../helpers/the_bottom_panel_up.dart';
import '../../helpers/until_the_brushes_land.dart';
import '../../helpers/until_the_panel_pictures_land.dart';
import '../storyboard_conte_row_probe.dart'
    show conteRowFinder, conteRowRect;

/// 🗣️F-639 (유저 2026-12-03): 「콘티레이어 로컬에서는 펼쳤을때 썸네일
/// 보이는데 왜 콘티패널에선 블록에서 펼쳤을때 안보이는지? 왜 통일
/// 안한건지?」 — the conte panel's big conte row shows its blocks' cels by
/// the timeline row's own painter, each block asking the cut it lies in, at
/// the frame of that cut's row it was laid from.
void main() {
  opensTheEnginesScreens();

  testWidgets('handed other pictures, a big conte row asks those', (
    tester,
  ) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.layerStack.giveTheCutAConte();
    final conte = storyboardLayerForCut(s.requireActiveCut)!.id;
    s.railView.bigRowIds.value = {conte};
    final heardFor = <LayerId>[];
    RowPictures picturesHeardBy(ValueNotifier<int> cursor) => (
      standsAt: (_) => 0,
      at: (_, _, {required shownHeight}) => null,
      noticesFor: (rows) {
        heardFor.addAll(rows);
        return cursor;
      },
      cursor: cursor,
    );
    final first = ValueNotifier(0);
    final second = ValueNotifier(0);
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    final blocks = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint &&
          widget.painter is TimelineRowBlockPicturesPainter,
    );
    RowPictures asked() =>
        (tester.widget<CustomPaint>(blocks).painter!
                as TimelineRowBlockPicturesPainter)
            .pictures;
    Listenable heard() => asked().cursor;

    await pumpStoryboardHostOn(tester, s, pictures: picturesHeardBy(first));
    expect(heard(), same(first), reason: '⛔전제: the row asks the first');
    // Asked by itself: the rail's cel of the conte hears its row too.
    heardFor.clear();
    asked().noticesFor(const []);
    expect(
      heardFor,
      [conte],
      reason: 'heard for the rows it lays, not for the one it is',
    );
    await pumpStoryboardHostOn(tester, s, pictures: picturesHeardBy(second));
    expect(heard(), same(second));
  });

  testWidgets('🚨a big conte row\'s block under the pointer wears the '
      'standing wash, its plate stays (I-211-Q1), and its edges keep to its '
      'bands — the cut block\'s way, as a timeline big row\'s (F-667)', (
    tester,
  ) async {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.layerStack.giveTheCutAConte();
    final conte = storyboardLayerForCut(s.requireActiveCut)!.id;
    final track = s.repository.requireProject().tracks.first.id;
    final scope = trackConteRowId(track, seat: 0).value;
    TimelineRowChromeResolver edges() => tester
        .widgetList<TimelineRowEditChromeLayer>(
          find.byType(TimelineRowEditChromeLayer),
        )
        .map((chrome) => chrome.resolver)
        .singleWhere((resolver) => resolver.gripIdScope == scope);
    final row = (
      standsAt: (_) => 0,
      at: (_, _, {required shownHeight}) => null,
      noticesFor: (_) => const _Silent(),
      cursor: const _Silent(),
    );

    await pumpStoryboardHostOn(tester, s, pictures: row);
    expect(edges().gripBand, isNull, reason: 'at its own height, no bands');

    s.railView.bigRowIds.value = {conte};
    // Stood on the camera row: the conte's block is not the one stood on,
    // which wears no second wash.
    s.standOnRow(
      LayerRowAddress(trackCameraRowId(track)),
      panel: WorkingPanel.storyboard,
      globalFrameIndex: 0,
    );
    await pumpStoryboardHostOn(tester, s, pictures: row);
    expect(edges().gripBand, panelBandHeight);
    final hoverWash = find.byType(TimelineHoverWash);
    final washFor = tester.widget<TimelineHoverWash>(hoverWash);
    final rect = conteRowRect(tester, track.value);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: rect.bottomRight + const Offset(0, 40));
    await mouse.moveTo(Offset(rect.left + 6, rect.center.dy));
    await tester.pump();
    final at = washFor.hover.value;
    expect(at?.frame, 0, reason: 'the conte\'s first block');
    final wash = washFor.washOf(at!);
    expect(wash, isNotNull, reason: 'its block wears the standing wash');
    final washed = wash!.rect.shift(tester.getTopLeft(hoverWash));
    expect(washed.top, moreOrLessEquals(rect.top, epsilon: 0.5));
    expect(washed.bottom, moreOrLessEquals(rect.bottom, epsilon: 0.5));
    expect((wash.decoration as BoxDecoration).color, timelineStandingWashColor);
    await mouse.moveTo(rect.bottomRight + const Offset(0, 40));
    await tester.pump();
    expect(washFor.hover.value, isNull);
  });

  testWidgets('🚨a press on a big conte row is a hit on the row — what '
      'listens above it hears it', (tester) async {
    // ↩️F-667's hover region stood not opaque, and told every render object
    // above it that nothing was hit: a listener over the rows that defers
    // to its child — the timeline's count of the hands in its rows — never
    // heard the press (master red, 2026-12-08).
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.layerStack.giveTheCutAConte();
    final conte = storyboardLayerForCut(s.requireActiveCut)!.id;
    final track = s.repository.requireProject().tracks.first.id;
    s.railView.bigRowIds.value = {conte};
    await pumpStoryboardHostOn(
      tester,
      s,
      pictures: (
        standsAt: (_) => 0,
        at: (_, _, {required shownHeight}) => null,
        noticesFor: (_) => const _Silent(),
        cursor: const _Silent(),
      ),
    );
    final rect = conteRowRect(tester, track.value);
    final hit = HitTestResult();
    tester.binding.hitTestInView(
      hit,
      Offset(rect.left + 6, rect.center.dy),
      tester.view.viewId,
    );

    expect(
      hit.path.map((entry) => entry.target),
      contains(tester.renderObject(conteRowFinder(track.value))),
    );
  });

  testWidgets('🚨a big conte row on the conte panel lays its blocks\' '
      'pictures, each asked of its own cut\'s conte; at its own height, '
      'none', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: newUntitledProject())),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
    );
    await tester.pumpAndSettle();
    await pullTheBottomPanelUp(tester);
    final panel = tester.widget<StoryboardTabHost>(
      find.byType(StoryboardTabHost),
    );
    final thumbnails = panel.thumbnails!;
    final s = panel.session;
    await untilTheBrushesLand(tester);
    await untilThePanelPicturesLand(tester, thumbnails);

    LayerId conteOfTheActiveCut() {
      s.layerStack.giveTheCutAConte();
      return storyboardLayerForCut(s.requireActiveCut)!.id;
    }

    final first = conteOfTheActiveCut();
    s.cutVerbs.createCut();
    final second = conteOfTheActiveCut();
    final cut2 = s.requireActiveCut;
    final cut2Start = s.activeCutGlobalStartFrame;
    expect(cut2Start, greaterThan(0), reason: '⛔전제: cut 2 lies after cut 1');
    // Cut 2's conte's first panel inked; cut 1's left clear.
    final inked = s.layers.firstWhere((row) => row.id == second);
    s.renderCaches.brushFrameStore.storeBakedSurface(
      s.brushFrameKeyForCut(
        cut2,
        second,
        PictureId.first(inked.timeline.values.first.frameId!),
      ),
      aCelFilled(cut2.canvasSize, const [255, 0, 0, 255]),
    );

    s.railView.bigRowIds.value = {first, second};
    await tester.pumpAndSettle();
    final blocks = find.descendant(
      of: find.byType(StoryboardTabHost),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.painter is TimelineRowBlockPicturesPainter,
      ),
    );
    expect(blocks, findsOneWidget, reason: 'the big conte row\'s blocks');
    final painter =
        tester.widget<CustomPaint>(blocks).painter!
            as TimelineRowBlockPicturesPainter;
    final track = s.repository.requireProject().tracks.first.id;
    expect(painter.layer.id, trackConteRowId(track, seat: 0));
    expect(
      cellsPainterOf(tester, s).blockPictures,
      isTrue,
      reason: 'its words leave the strip for the band, as a timeline big '
          'row\'s do (I-187-Q13)',
    );

    final atCut2 = painter.pictures.at(
      painter.layer.id,
      cut2Start,
      shownHeight: 48,
    );
    expect(
      atCut2?.drawn,
      isTrue,
      reason: 'cut 2\'s first block shows cut 2\'s conte\'s inked panel',
    );
    expect(
      atCut2?.canvas,
      Size(
        cut2.canvasSize.width.toDouble(),
        cut2.canvasSize.height.toDouble(),
      ),
    );
    final atCut1 = painter.pictures.at(painter.layer.id, 0, shownHeight: 48);
    expect(atCut1, isNotNull, reason: 'cut 1\'s block asks cut 1\'s conte');
    expect(atCut1!.drawn, isFalse, reason: 'its panel holds no pixels');

    s.railView.bigRowIds.value = const {};
    await tester.pumpAndSettle();
    expect(blocks, findsNothing, reason: 'at its own height, no pictures');
    expect(cellsPainterOf(tester, s).blockPictures, isFalse);

    // The row a fold leaves, stood on the conte row: big by the same
    // question, and the same pictures.
    s.railView.bigRowIds.value = {first, second};
    await tester.pumpAndSettle();
    final rect = conteRowRect(tester, track.value);
    await tester.tapAt(Offset(rect.left + 10, rect.center.dy));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('floating-bottom-collapse')),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(CollapsedRowOverlay),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is CustomPaint &&
              widget.painter is TimelineRowBlockPicturesPainter,
        ),
      ),
      findsOneWidget,
      reason: 'the folded conte row\'s blocks',
    );
    await untilThePanelPicturesLand(tester, thumbnails);
  });
}

/// A notice no one gives.
class _Silent implements Listenable {
  const _Silent();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

/// The conte row's cells painter on the conte panel.
TimelineRowCellsPainter cellsPainterOf(
  WidgetTester tester,
  EditorSessionManager s,
) {
  final track = s.repository.requireProject().tracks.first.id.value;
  return tester
          .widget<CustomPaint>(
            find.byKey(ValueKey<String>('storyboard-conte-cells-$track')),
          )
          .painter!
      as TimelineRowCellsPainter;
}
