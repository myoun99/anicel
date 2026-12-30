import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_cache_invalidation.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/services/editing/default_layer_helpers.dart'
    show defaultLayerIdForSequence;
import 'package:anicel/src/services/cut_frame_composite_plan.dart'
    show exposedCelIdAt;
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/timeline/row_picture.dart';
import 'package:anicel/src/ui/timeline_tab_host.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/until_the_brushes_land.dart';
import '../../helpers/until_the_panel_pictures_land.dart';

/// 🗣️a-row-picture-waits-for-the-bake-after-pen-up (유저 2026-12-04):
/// 「굽는거 관계없이 펜업하면 바로 보이게」 · 「레이어 펼치면 … 빈블록인
/// 상태에서 바뀌는데 바로 바뀌게 … 같은 근본적인 해결으로」 — a big row's
/// picture of its cel is made once the hand is off, whatever the warmer
/// waits for: the quiet after the last input (`untilQuiet`) is the bake's
/// gate, not the picture's — here, that the pen down holds it and the
/// hand lifted lets it land.
void main() {
  opensTheEnginesScreens();

  testWidgets('🚨a big row\'s picture is drawn again once a stroke lands — '
      'asked while the pen is down, made once the hand lifts', (
    tester,
  ) async {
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
    final panel = tester.widget<StoryboardTabHost>(
      find.byType(StoryboardTabHost),
    );
    final thumbnails = panel.thumbnails!;
    final s = panel.session;
    await untilTheBrushesLand(tester);
    await untilThePanelPicturesLand(tester, thumbnails);
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-timeline-button')),
    );
    await tester.pumpAndSettle();

    // The new project's row A, its first cel at the cursor, inked.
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
    final key = s.brushFrameKeyForCut(cut, layer, PictureId.first(cel!));
    final store = s.renderCaches.brushFrameStore;
    store.storeBakedSurface(
      key,
      aCelFilled(cut.canvasSize, const [255, 0, 0, 255]),
    );
    s.railView.bigRowIds.value = {layer};
    await tester.pumpAndSettle();
    await untilThePanelPicturesLand(tester, thumbnails);
    final picture = find.descendant(
      of: find.byType(TimelineTabHost),
      matching: find.byType(RowPicture),
    );
    expect(picture, findsOneWidget, reason: '⛔전제: the row stands big');
    RowPictureNow? shown() {
      final pictures = tester.widget<RowPicture>(picture).pictures;
      return pictures.at(
        layer,
        pictures.standsAt(layer),
        shownHeight:
            tester.getSize(picture).height * tester.view.devicePixelRatio,
      );
    }

    final before = shown()?.image;
    expect(before, isNotNull, reason: '⛔전제: its first picture landed');

    // The pen down, a stroke lands under it — its pixels put, told through
    // the hub as a commit tells them — and the picture is asked again.
    s.setBrushInputActive(true);
    store.storeBakedSurface(
      key,
      aCelFilled(cut.canvasSize, const [0, 0, 255, 255]),
    );
    s.renderCaches.cacheInvalidationHub.invalidateBrushFrame(
      BrushFrameCacheInvalidation.wholeFrame(key),
    );
    // The hub's notice comes a microtask later, and the row repaints on the
    // frame after it.
    await tester.pump();
    await tester.pump();
    expect(
      thumbnails.pending(),
      isTrue,
      reason: '⛔전제: asked again, and waiting while the pen is down',
    );

    // The pen up.
    // ⚠️The warmer's quiet after it is zero under the test (`PlaybackRig`),
    // so here the quiet's gate opens as the hand lifts too: which gate the
    // picture stands behind is not told apart in this file (a mutant giving
    // it `untilQuiet` survives — 2026-12-04). The scheduler's own test
    // tells the two apart with an hour's quiet ('untilHandUp is the hand
    // alone'), and the device times the wait (`RowPictureSteps`, F-639).
    s.setBrushInputActive(false);
    final landed = await settleAsync(tester, () => !thumbnails.pending());
    expect(landed, isTrue, reason: 'the picture landed, the hand off');
    expect(
      shown()?.image,
      allOf(isNotNull, isNot(same(before))),
      reason: 'drawn again, not the picture from before the stroke',
    );
    await untilThePanelPicturesLand(tester, thumbnails);
  });
}
