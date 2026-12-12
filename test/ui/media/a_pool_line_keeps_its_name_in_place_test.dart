import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/ui/media/media_pool_drag_chip.dart';
import 'package:anicel/src/ui/media/media_pool_panel.dart';
import 'package:anicel/src/ui/media/media_pool_picks.dart';
import 'package:anicel/src/ui/media/media_pool_view.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/layer_label_controls.dart'
    show layerKindDisplayName;
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart'
    show timelineLayerRowHeight;
import 'package:anicel/src/ui/widgets/content_scrollbar.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart' show PanelFlyoutItem;

/// 🗣️asset-placement-presets Q4 · Q6 (유저 2026-11-17): the pool is a list
/// of one line a file, as a layer is a line — the names stay put and the
/// columns right of them scroll sideways (「프리미어방식」) — with two view
/// buttons right of its ＋: the preset face, and list ↔ icons.
void main() {
  const door = 'C:/snd/door.wav';
  const cloud = 'C:/pic/cloud.png';

  final assets = [
    MediaAsset(
      path: door,
      name: 'door',
      preset: const MediaPreset(seName: 'BGM', dialogue: 'slam'),
    ),
    MediaAsset(path: cloud, name: 'cloud', kind: MediaAssetKind.image),
  ];

  Future<void> pump(
    WidgetTester tester, {
    MediaPoolView view = const MediaPoolView(),
    List<MediaAsset>? files,
    double width = 260,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: width,
            height: 300,
            child: MediaPoolPanel(
              picks: MediaPoolPicks(claim: () {}),
              assets: files ?? assets,
              usesOf: (_) => const [],
              onRenameAsset: (_, _) {},
              onRelinkAsset: (_, _, _) {},
              onRemoveAsset: (_) {},
              onExportAssetWav: (_) async => true,
              onPromoteAsset: (_) async => true,
              view: view,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder cell(String column, String path) =>
      find.byKey(ValueKey<String>('media-pool-cell-$column-$path'));
  Finder line(String path) =>
      find.byKey(ValueKey<String>('media-asset-row-$path'));

  testWidgets('a file is one line as high as a layer\'s, and its columns say '
      'what it is', (tester) async {
    await pump(tester);
    expect(tester.getSize(line(door)).height, timelineLayerRowHeight);
    expect(find.text(AppText.strings.mediaLength), findsOneWidget);
    expect(
      tester.widget<Text>(cell('kept', door)).data,
      AppText.strings.mediaReferencedState,
    );
  });

  testWidgets('scrolled sideways, the names stay where they are and the '
      'columns move under them', (tester) async {
    await pump(tester);
    final name = find.text('cloud');
    final date = cell('date', cloud);
    final nameAt = tester.getTopLeft(name);
    final sizeAt = tester.getTopLeft(cell('size', cloud));

    // From the head of the first column — the one the 260px panel shows.
    await tester.drag(
      find.text(AppText.strings.imFile),
      const Offset(-120, 0),
    );
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(name), nameAt, reason: 'pinned');
    expect(
      tester.getTopLeft(cell('size', cloud)).dx,
      lessThan(sizeAt.dx),
      reason: 'the columns scrolled',
    );
    expect(date, findsOneWidget);
  });

  // asset-placement-presets Q6 stood the two on the row over the files;
  // I-212-Q1 (유저 2026-12-10) moved them into the pool's ⋮, and F-691
  // made a line each or big pictures one row.
  test("the pool's ⋮ ticks its presets, and one row reads and turns to "
      'the other way of laying the files', () {
    final strings = AppText.strings;
    final view = ValueNotifier(const MediaPoolView());
    addTearDown(view.dispose);
    PanelFlyoutItem row(String key) =>
        mediaPoolSettingsEntries(view, onSortByName: () {})
            .whereType<PanelFlyoutItem>()
            .singleWhere((row) => row.keyValue == key);
    expect(row('media-view-presets').checked, isFalse);
    expect(row('media-view').label, strings.mediaViewIcons);

    row('media-view-presets').onSelected!();
    expect(view.value, const MediaPoolView(presets: true));
    row('media-view').onSelected!();
    expect(view.value, const MediaPoolView(presets: true, icons: true));
    expect(row('media-view-presets').checked, isTrue);
    expect(row('media-view').label, strings.mediaViewList);

    row('media-view').onSelected!();
    expect(view.value, const MediaPoolView(presets: true));
  });

  testWidgets('the preset face says what a placement makes: the sound\'s '
      'block with its name tag and words, the picture\'s kind of layer', (
    tester,
  ) async {
    await pump(tester, view: const MediaPoolView(presets: true));
    expect(
      find.byKey(const ValueKey<String>('media-asset-preset-block-$door')),
      findsOneWidget,
    );
    expect(find.text('BGM'), findsOneWidget);
    expect(find.text('slam'), findsOneWidget);
    expect(
      tester.widget<Text>(cell('kind', cloud)).data,
      layerKindDisplayName(LayerKind.image),
    );
  });

  /// A point on [path]'s line over its first column, just past its name.
  Offset onTheColumns(WidgetTester tester, String path, String name) =>
      Offset(
        tester.getTopRight(line(path)).dx + 12,
        tester.getCenter(find.text(name)).dy,
      );

  testWidgets('🗣️F-693: a drag on the columns scrolls them and carries '
      'nothing off — the name is the grip', (tester) async {
    await pump(tester);
    final nameAt = tester.getTopLeft(find.text('cloud'));
    final sizeAt = tester.getTopLeft(cell('size', cloud));

    final hand = await tester.startGesture(
      onTheColumns(tester, cloud, 'cloud'),
    );
    for (var step = 0; step < 6; step += 1) {
      await hand.moveBy(const Offset(-20, 0));
      await tester.pump();
    }
    expect(find.byType(MediaPoolDragChip), findsNothing, reason: 'no grip');
    await hand.up();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('cloud')), nameAt, reason: 'pinned');
    expect(
      tester.getTopLeft(cell('size', cloud)).dx,
      lessThan(sizeAt.dx),
      reason: 'the columns scrolled',
    );

    // F-702-Q5: what is picked lifts — and a press picks it.
    await tester.tap(find.text('cloud'));
    await tester.pump(const Duration(milliseconds: 500));
    final grip = await tester.startGesture(
      tester.getCenter(find.text('cloud')),
    );
    await grip.moveBy(const Offset(0, 20));
    await tester.pump();
    expect(find.byType(MediaPoolDragChip), findsOneWidget, reason: 'grip');
    await grip.up();
    await tester.pumpAndSettle();
  });

  testWidgets('🗣️F-693: …and up and down — the lines scroll by hand on '
      'their columns', (tester) async {
    final many = [
      for (var index = 0; index < 30; index += 1)
        MediaAsset(
          path: 'C:/pic/p$index.png',
          name: 'p$index',
          kind: MediaAssetKind.image,
        ),
    ];
    await pump(tester, files: many);
    final eighthAt = tester.getTopLeft(find.text('p8')).dy;

    await tester.dragFrom(
      onTheColumns(tester, 'C:/pic/p3.png', 'p3'),
      const Offset(0, -100),
    );
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(find.text('p8')).dy, lessThan(eighthAt));
  });

  testWidgets("🗣️F-693: the columns' sideways bar stands at the foot, under "
      "them alone, as thick as the lines' own — and scrolls them", (
    tester,
  ) async {
    await pump(tester);
    final lane = find.byKey(
      const ValueKey<String>('media-pool-list-across-lane'),
    );
    final panel = tester.getRect(find.byType(MediaPoolPanel));
    final thickness = ContentScrollbar.laneIn(tester.element(lane));
    final rect = tester.getRect(lane);
    expect(rect.bottom, panel.bottom);
    expect(rect.height, thickness);
    expect(rect.left, tester.getTopRight(line(cloud)).dx, reason: 'not names');
    expect(rect.right, panel.right - thickness, reason: 'not the corner');

    final sizeAt = tester.getTopLeft(cell('size', cloud)).dx;
    await tester.drag(
      find.byKey(const ValueKey<String>('media-pool-list-across-thumb')),
      const Offset(30, 0),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(cell('size', cloud)).dx, lessThan(sizeAt));
  });
}
