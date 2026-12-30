import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/conte_group.dart' show storyboardLayerForCut;
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_coverage.dart'
    show TimelineBlockEdge;
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/input/value_control_pointers.dart';
import 'package:anicel/src/ui/storyboard_tab_host.dart';
import 'package:anicel/src/ui/timeline/timeline_row_block_pictures.dart';
import 'package:anicel/src/ui/timeline/timeline_row_edit_chrome.dart';
import 'package:anicel/src/ui/timeline_tab_host.dart';

import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_cel_of_one_tile.dart';
import '../../helpers/until_the_brushes_land.dart';
import '../../helpers/until_the_panel_pictures_land.dart';
import '../storyboard_conte_row_probe.dart' show conteRowRect;
import '../storyboard_cut_block_probe.dart';
import '../timeline/timeline_row_chrome_probe.dart';

/// 🗣️H121 (유저 2026-12-03, 17시 빌드): 「블록 엣지에 호버할때 해당 블록에서
/// 커서랑 가까운 일부 그림이 1프레임정도 위치가 튀엇다가 돌아와.」 · 「엣지
/// 드래그중에도 마찬가지」 — on the conte panel: a cut block's pictures
/// hold still, every frame, while a hand rests on its edge and drags it.
void main() {
  opensTheEnginesScreens();
  tearDown(debugClearValueControlPointers);

  /// The red the cut row shows over [area], column by column: how many red
  /// pixels stand in each.
  Future<List<int>> redColumns(
    WidgetTester tester,
    Rect area, {
    Finder? of,
  }) async {
    final element = tester.element(of ?? cutBlocksFinder().first);
    final boundary = element
        .findAncestorRenderObjectOfType<RenderRepaintBoundary>()!;
    final ratio = tester.view.devicePixelRatio;
    final image = (await tester.runAsync(
      () => boundary.toImage(pixelRatio: ratio),
    ))!;
    final bytes = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    final origin = boundary.localToGlobal(Offset.zero);
    final rect = area.shift(-origin);
    final columns = <int>[];
    final width = image.width;
    for (var x = (rect.left * ratio).ceil(); x < rect.right * ratio; x += 1) {
      var count = 0;
      for (var y = (rect.top * ratio).ceil(); y < rect.bottom * ratio; y += 1) {
        final at = (y * width + x) * 4;
        if (x < 0 || x >= width || at + 3 >= bytes.lengthInBytes) {
          continue;
        }
        if (bytes.getUint8(at) > 200 &&
            bytes.getUint8(at + 1) < 60 &&
            bytes.getUint8(at + 2) < 60) {
          count += 1;
        }
      }
      columns.add(count);
    }
    image.dispose();
    return columns;
  }

  /// A cel red over all of [canvas] — the camera looks at its middle, where
  /// a cel of one tile ([aTileOfTheAppsSide]) holds nothing.
  BitmapSurface redAcross(CanvasSize canvas) {
    final tile = aTileOfTheAppsSide((bytes) {
      for (var at = 0; at < bytes.length; at += 4) {
        bytes.setRange(at, at + 4, const [255, 0, 0, 255]);
      }
    });
    return BitmapSurface(
      canvasSize: canvas,
      tiles: {
        for (var y = 0; y * tile.size < canvas.height; y += 1)
          for (var x = 0; x * tile.size < canvas.width; x += 1)
            TileCoord(x: x, y: y): tile,
      },
    );
  }

  /// The conte panel of a film of two cuts, the first one's drawing inked
  /// red — answering where the first cut's block ends (its grip's middle)
  /// and the area of both cuts' blocks.
  Future<({Offset edge, Rect area})> twoCutsShown(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: newUntitledProject())),
    );
    await tester.pumpAndSettle();
    // Inked before the conte panel ever shows, so its first picture of the
    // cut is the red one.
    final s = tester.widget<TimelineTabHost>(find.byType(TimelineTabHost))
        .session;
    final cut1 = s.requireActiveCut;
    final drawing = cut1.layers.firstWhere(
      (layer) => layer.kind == LayerKind.animation,
    );
    s.renderCaches.brushFrameStore.storeBakedSurface(
      s.brushFrameKeyForCut(
        cut1,
        drawing.id,
        PictureId.first(drawing.timeline.values.first.frameId!),
      ),
      redAcross(cut1.canvasSize),
    );
    s.cutVerbs.createCut();
    final cut2 = s.requireActiveCut;
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
    );
    await tester.pumpAndSettle();
    final panel = tester.widget<StoryboardTabHost>(
      find.byType(StoryboardTabHost),
    );
    await untilTheBrushesLand(tester);
    await untilThePanelPicturesLand(tester, panel.thumbnails!);
    await tester.pumpAndSettle();
    final track = s.repository.requireProject().tracks.first.id.value;
    final grip = timelineRowChromeTargets(
      tester,
      track,
      prefix: 'storyboard-plate',
    ).whereType<TimelineRowGripTarget>().firstWhere(
      (target) =>
          target.edge == TimelineBlockEdge.end && target.blockOrdinal == 0,
    );
    final area = cutBlockScreenRect(
      tester,
      cut1.id.value,
    ).expandToInclude(cutBlockScreenRect(tester, cut2.id.value));
    return (
      edge: timelineRowChromeCenter(
        tester,
        track,
        grip.id,
        prefix: 'storyboard-plate',
      ),
      area: area,
    );
  }

  /// The conte panel of a film of two cuts, each with a conte, the first
  /// one's panel inked red and both conte rows big — answering where the
  /// conte row's first block ends (its grip's middle), the row's area and
  /// its pictures' painter.
  Future<({Offset edge, Rect area, Finder pictures})> aBigConteRowShown(
    WidgetTester tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1500, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: newUntitledProject())),
    );
    await tester.pumpAndSettle();
    final s = tester.widget<TimelineTabHost>(find.byType(TimelineTabHost))
        .session;
    LayerId conteOfTheActiveCut() {
      s.layerStack.giveTheCutAConte();
      return storyboardLayerForCut(s.requireActiveCut)!.id;
    }

    final cut1 = s.requireActiveCut;
    final first = conteOfTheActiveCut();
    final conte = s.layers.firstWhere((row) => row.id == first);
    s.renderCaches.brushFrameStore.storeBakedSurface(
      s.brushFrameKeyForCut(
        s.requireActiveCut,
        first,
        PictureId.first(conte.timeline.values.first.frameId!),
      ),
      redAcross(cut1.canvasSize),
    );
    // The second cut's conte, so the first block's end meets another
    // block's start.
    s.cutVerbs.createCut();
    final second = conteOfTheActiveCut();
    s.railView.bigRowIds.value = {first, second};
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('timeline-mode-storyboard-button')),
    );
    await tester.pumpAndSettle();
    final panel = tester.widget<StoryboardTabHost>(
      find.byType(StoryboardTabHost),
    );
    await untilTheBrushesLand(tester);
    await untilThePanelPicturesLand(tester, panel.thumbnails!);
    await tester.pumpAndSettle();
    final track = s.repository.requireProject().tracks.first.id.value;
    final grip = timelineRowChromeTargets(
      tester,
      track,
      prefix: 'storyboard',
    ).whereType<TimelineRowGripTarget>().firstWhere(
      (target) => target.edge == TimelineBlockEdge.end,
    );
    return (
      edge: timelineRowChromeCenter(
        tester,
        track,
        grip.id,
        prefix: 'storyboard',
      ),
      area: conteRowRect(tester, track),
      pictures: find.descendant(
        of: find.byType(StoryboardTabHost),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is CustomPaint &&
              widget.painter is TimelineRowBlockPicturesPainter,
        ),
      ),
    );
  }

  for (final ratio in const [3.0, 1.25, 1.5, 1.75]) {
    group('at $ratio', () {
      setUp(() {
        final view = TestWidgetsFlutterBinding.instance.platformDispatcher
            .implicitView!;
        view.devicePixelRatio = ratio;
        addTearDown(view.resetDevicePixelRatio);
      });

      testWidgets('🎯a hand resting on a cut block\'s edge moves none of the '
          'row\'s pictures, in any frame', (tester) async {
        final (:edge, :area) = await twoCutsShown(tester);
        final still = await redColumns(tester, area);
        expect(
          still.where((count) => count > 0),
          isNotEmpty,
          reason: '⛔premise: the first cut shows its red picture',
        );

        final hand = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await hand.addPointer(location: Offset.zero);
        addTearDown(hand.removePointer);
        await hand.moveTo(edge);
        for (var frame = 0; frame < 6; frame += 1) {
          await tester.pump();
          expect(await redColumns(tester, area), still, reason: 'frame $frame');
        }
        expect(aGripIsLit(tester), isTrue, reason: '⛔premise: the hand is on it');
        await tester.pumpAndSettle();
        expect(await redColumns(tester, area), still, reason: 'settled');
      });

      testWidgets('🎯a hand dragging a cut block\'s end shows, in the first frame '
          'of each step, the pictures that step settles on', (tester) async {
        final (:edge, :area) = await twoCutsShown(tester);
        final still = await redColumns(tester, area);

        final hand = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await hand.addPointer(location: Offset.zero);
        addTearDown(hand.removePointer);
        await hand.moveTo(edge);
        await tester.pumpAndSettle();
        await hand.down(edge);
        await tester.pump();
        expect(await redColumns(tester, area), still, reason: 'pressed');
        for (var step = 0; step < 6; step += 1) {
          await hand.moveBy(const Offset(4, 0));
          await tester.pump();
          final first = await redColumns(tester, area);
          await tester.pumpAndSettle();
          expect(first, await redColumns(tester, area), reason: 'step $step');
        }
        await hand.up();
        await tester.pumpAndSettle();
      });

      testWidgets('🎯a hand resting on a big conte row\'s block edge moves '
          'none of the row\'s pictures, in any frame', (tester) async {
        final (:edge, :area, :pictures) = await aBigConteRowShown(tester);
        final still = await redColumns(tester, area, of: pictures);
        expect(
          still.where((count) => count > 0),
          isNotEmpty,
          reason: '⛔premise: the first panel shows its red picture',
        );

        final hand = await tester.createGesture(
          kind: PointerDeviceKind.mouse,
        );
        await hand.addPointer(location: Offset.zero);
        addTearDown(hand.removePointer);
        await hand.moveTo(edge);
        for (var frame = 0; frame < 6; frame += 1) {
          await tester.pump();
          expect(
            await redColumns(tester, area, of: pictures),
            still,
            reason: 'frame $frame',
          );
        }
        expect(
          aGripIsLit(tester),
          isTrue,
          reason: '⛔premise: the hand is on it',
        );
        await tester.pumpAndSettle();
        expect(
          await redColumns(tester, area, of: pictures),
          still,
          reason: 'settled',
        );
      });
    });
  }
}

/// Whether a row's edit chrome holds a grip under the hand — the hover the
/// test means to make.
bool aGripIsLit(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((paint) => paint.painter)
    .whereType<TimelineRowEditChromePainter>()
    .any((painter) => painter.hoveredId != null);
