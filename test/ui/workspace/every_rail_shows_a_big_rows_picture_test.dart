import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/services/editing/default_layer_helpers.dart'
    show defaultLayerIdForSequence;
import 'package:anicel/src/services/cut_frame_composite_plan.dart'
    show exposedCelIdAt;
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/timeline/collapsed_row_overlay.dart';
import 'package:anicel/src/ui/timeline/row_picture.dart';
import 'package:anicel/src/ui/timeline/timeline_row_block_pictures.dart';
import 'package:anicel/src/ui/timeline_tab_host.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/until_the_brushes_land.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// 🗣️I-187 (유저 2026-12-02): a big row shows the cel it stands on — Q3
/// 「R2 — R1 + 그 아래 이 행의 지금 프레임 그림 한 장」 — on every rail that
/// stands a row big, by one wiring: the timeline's, the conte panel's heads
/// (Q6 「단다 — 같은 버튼 · 같은 코드」) and the row a fold leaves (유저
/// 2026-08-21 「간편오버레이 높이도 해당 행 높이에따라서 맞춤」) — on the
/// canvas's paper (Q12 「배경이 캔버스용지색대로」).
///
/// The rails' own tests hand their rows pictures through a harness; this is
/// the app's: what the workspace wires, and a drawn cel's picture made by
/// the workspace's own render and held in the panels' store.
void main() {
  opensTheEnginesScreens();

  testWidgets('🚨in the app, the timeline, the conte panel and the folded '
      'row each stand a big row\'s picture; a drawn cel\'s picture lands on '
      'the paper, and is drawn again on the paper written', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: newUntitledProject())),
    );
    await tester.pumpAndSettle();
    Future<void> open(String tab) async {
      await tester.tap(find.byKey(ValueKey<String>(tab)));
      await tester.pumpAndSettle();
    }

    Finder picturesIn(Type host) => find.descendant(
      of: find.byType(host),
      matching: find.byType(RowPicture),
    );

    await open('timeline-mode-storyboard-button');
    final panel = tester.widget<StoryboardTabHost>(
      find.byType(StoryboardTabHost),
    );
    final thumbnails = panel.thumbnails!;
    final s = panel.session;
    await untilTheBrushesLand(tester);
    await untilThePanelPicturesLand(tester, thumbnails);

    // The new project's row A, born with its first cel at the first frame.
    s.selectFrameIndex(0);
    await tester.pumpAndSettle();
    final cut = s.requireActiveCut;
    final layer = defaultLayerIdForSequence(1);
    final cel = exposedCelIdAt(
      cut: cut,
      layerId: layer,
      frameIndex: s.playheadCursors.cutFrame.value,
    );
    expect(cel, isNotNull, reason: '⛔전제: a cel at the cursor');
    // Its first tile inked; the rest of its canvas clear, on the paper.
    s.renderCaches.brushFrameStore.storeBakedSurface(
      s.brushFrameKeyForCut(cut, layer, PictureId.first(cel!)),
      aCelFilled(cut.canvasSize, const [255, 0, 0, 255]),
    );

    s.railView.bigRowIds.value = {
      s.repository.requireProject().tracks.first.transitionLayer.id,
    };
    await tester.pumpAndSettle();
    expect(
      picturesIn(StoryboardTabHost),
      findsOneWidget,
      reason: 'the conte panel\'s big head',
    );

    await open('timeline-mode-timeline-button');
    s.railView.bigRowIds.value = {layer};
    await tester.pumpAndSettle();
    final picture = picturesIn(TimelineTabHost);
    expect(picture, findsOneWidget, reason: 'the timeline\'s big row');
    // 걸음 3: its frame blocks show theirs, by the same wiring.
    final blocks = find.descendant(
      of: find.byType(TimelineTabHost),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.painter is TimelineRowBlockPicturesPainter,
      ),
    );
    expect(blocks, findsOneWidget, reason: 'the big row\'s frame blocks');
    final blockPainter =
        tester.widget<CustomPaint>(blocks).painter!
            as TimelineRowBlockPicturesPainter;
    expect(blockPainter.layer.id, layer);
    expect(
      blockPainter.pictures,
      tester.widget<RowPicture>(picture).pictures,
      reason: 'one wiring',
    );
    await untilThePanelPicturesLand(tester, thumbnails);
    final shown = shownBy(tester, picture, layer);
    expect(shown?.drawn, isTrue, reason: '⛔전제: the cel holds pixels');
    expect(
      await farCornerOf(tester, shown?.image),
      ProjectBackground.defaultPaperArgb,
      reason: 'the cel\'s picture, made by the workspace\'s render, its '
          'clear on the project\'s paper',
    );

    // A colour window's paper, written as it closes.
    s.projectSettings
      ..showPaper(const ProjectBackground.color(0xFF00C000))
      ..writeShownPlanes();
    await tester.pumpAndSettle();
    await untilThePanelPicturesLand(tester, thumbnails);
    expect(
      await farCornerOf(tester, shownBy(tester, picture, layer)?.image),
      0xFF00C000,
      reason: 'drawn again on the paper written — asked by the row itself: '
          'this is the first ask since',
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('floating-bottom-collapse')),
    );
    await tester.pumpAndSettle();
    final folded = picturesIn(CollapsedRowOverlay);
    expect(folded, findsOneWidget, reason: 'the row the fold leaves');
    // 🗣️a-big-rows-frame-blocks-lose-their-pictures-when-the-timeline-is-
    // folded (유저 2026-12-04): 「레이어 썸네일보이게 펼치고 타임라인 접어서
    // 보면 레이어쪽은 썸네일 보이는데 프레임쪽이 안보여」 — its frame blocks
    // show theirs too, by the same wiring.
    final foldedBlocks = find.descendant(
      of: find.byType(CollapsedRowOverlay),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is CustomPaint &&
            widget.painter is TimelineRowBlockPicturesPainter,
      ),
    );
    expect(foldedBlocks, findsOneWidget, reason: 'the folded row\'s blocks');
    final foldedPainter =
        tester.widget<CustomPaint>(foldedBlocks).painter!
            as TimelineRowBlockPicturesPainter;
    expect(foldedPainter.layer.id, layer);
    expect(
      foldedPainter.pictures,
      tester.widget<RowPicture>(folded).pictures,
      reason: 'one wiring',
    );
    await untilThePanelPicturesLand(tester, thumbnails);
  });
}

/// What [picture] shows of [layer] now, at the height its painter asks at —
/// the picture it holds.
RowPictureNow? shownBy(WidgetTester tester, Finder picture, LayerId layer) {
  final pictures = tester.widget<RowPicture>(picture).pictures;
  return pictures.at(
    layer,
    pictures.standsAt(layer),
    shownHeight: tester.getSize(picture).height * tester.view.devicePixelRatio,
  );
}

/// [image]'s pixel by its bottom right corner, as ARGB — a pixel clear of
/// the edges a reduction reads past; null for no image.
Future<int?> farCornerOf(WidgetTester tester, ui.Image? image) async {
  if (image == null) {
    return null;
  }
  final bytes = (await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.rawStraightRgba),
  ))!;
  final at = ((image.height - 2) * image.width + image.width - 2) * 4;
  return bytes.getUint8(at + 3) << 24 |
      bytes.getUint8(at) << 16 |
      bytes.getUint8(at + 1) << 8 |
      bytes.getUint8(at + 2);
}
