import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/app_camera_look_settings.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/brush_frame_cache_invalidation.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/cel_layers_edited.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/memory_allowance.dart';
import 'package:anicel/src/services/playback/editor_cache_invalidation_hub.dart';
import 'package:anicel/src/ui/media/viewer_raster_budget.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart';

import '../helpers/the_places_failures_say.dart';

/// The camera frame every store here renders through.
ui.Size _original() => const ui.Size(1920, 1080);

void main() {
  Future<ui.Image> tinyImage() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 2, 2), Paint());
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(2, 2);
    } finally {
      picture.dispose();
    }
  }

  /// [paint]'s asks, made again whenever a picture lands — the way every
  /// surface that shows these pictures repaints on its landings — until
  /// nothing is left to render.
  ///
  /// ⛔Bounded: a store that never comes to rest fails here in two seconds,
  /// not at the runner's ten-minute limit (a mutant that never ended a
  /// render held the machine that long per test).
  Future<void> shownUntilIdle(
    WidgetTester tester,
    StoryboardCutThumbnailStore store,
    void Function() paint,
  ) async {
    store.addListener(paint);
    try {
      await tester.runAsync(() async {
        paint();
        for (var wait = 0; store.pending; wait += 1) {
          if (wait == 400) {
            fail('the store never came to rest');
          }
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      });
    } finally {
      store.removeListener(paint);
    }
  }

  Cut cut({bool layerVisible = true}) => Cut(
    id: const CutId('cut'),
    name: 'Cut',
    duration: 24,
    canvasSize: const CanvasSize(width: 8, height: 8),
    layers: [
      Layer(
        id: const LayerId('layer'),
        name: 'A',
        isVisible: layerVisible,
        frames: [
          Frame(id: const FrameId('f1'), duration: 1),
        ],
      ),
    ],
  );

  testWidgets('renders lazily, once per signature', (tester) async {
    var renderCount = 0;
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, _, _) {
        renderCount += 1;
        return tinyImage();
      },
    );
    addTearDown(store.dispose);
    var notified = 0;
    store.addListener(() => notified += 1);

    await tester.runAsync(() async {
      expect(store.thumbnailFor(cut(), 0, shownHeight: 72), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    expect(renderCount, 1);
    expect(notified, 1);
    expect(store.thumbnailFor(cut(), 0, shownHeight: 72), isNotNull);
    expect(renderCount, 1, reason: 'unchanged signature must not re-render');
  });

  testWidgets('what a surface is handed asks this store and hears its '
      'landings', (tester) async {
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, _, _) => tinyImage(),
    );
    addTearDown(store.dispose);
    final thumbnails = store.thumbnails;
    var landed = 0;
    thumbnails.landed.addListener(() => landed += 1);

    await tester.runAsync(() async {
      expect(
        thumbnails.resolve(cut(), 0, shownHeight: 72),
        isNull,
        reason: 'kicks a render',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    expect(landed, 1, reason: 'the render that landed said so');
    expect(
      thumbnails.resolve(cut(), 0, shownHeight: 72),
      same(store.thumbnailFor(cut(), 0, shownHeight: 72)),
    );
    expect(store.thumbnails, same(thumbnails), reason: 'one value, kept');
  });

  testWidgets('the SIZE is part of the key: a picture renders at the width '
      'its shown height asks, on the viewer\'s ladder and never past the '
      'original (유저 09-25 「화면이 필요한 만큼(최대 원본)」)', (tester) async {
    final widths = <int>[];
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, width, _) {
        widths.add(width);
        return tinyImage();
      },
    );
    addTearDown(store.dispose);

    // Three surfaces showing the one panel at three sizes.
    await shownUntilIdle(tester, store, () {
      store.thumbnailFor(cut(), 0, shownHeight: 60); // a strip block
      store.thumbnailFor(cut(), 0, shownHeight: 400); // a conte cell
      store.thumbnailFor(cut(), 0, shownHeight: 5000); // zoomed far in
    });

    // 60 of 1080 → the ladder's floor, 1/16; 400 → up to 1/2; 5000 → the
    // original and no further.
    expect(widths, [120, 960, 1920]);
    // Each width caches on its own, and a height the ladder rounds to a
    // width already held renders nothing new.
    await shownUntilIdle(tester, store, () {
      store.thumbnailFor(cut(), 0, shownHeight: 60);
      store.thumbnailFor(cut(), 0, shownHeight: 300);
      store.thumbnailFor(cut(), 0, shownHeight: 5000);
    });
    expect(widths, hasLength(3));
  });

  testWidgets('🚨ONE render at a time, however many panels a paint asks for '
      '(유저 09-28: V행을 키우다 튕겼다)', (tester) async {
    // Measured on the user's film: every panel on screen started its own
    // render in the paint that asked, and each thaws its cut's cels at the
    // canvas's full size — 104 at once while the V rows grew for a second.
    final running = <Completer<ui.Image>>[];
    var mostAtOnce = 0;
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, _, _) {
        final render = Completer<ui.Image>();
        running.add(render);
        final open = running.where((each) => !each.isCompleted).length;
        mostAtOnce = open > mostAtOnce ? open : mostAtOnce;
        return render.future;
      },
    );
    addTearDown(store.dispose);
    void paint() {
      for (var panel = 0; panel < 26; panel += 1) {
        store.thumbnailFor(cut(), panel, shownHeight: 72);
      }
    }

    store.addListener(paint);
    addTearDown(() => store.removeListener(paint));
    await tester.runAsync(() async {
      paint();
      for (var landed = 0; landed < 26; landed += 1) {
        await Future<void>.delayed(Duration.zero);
        // A repaint while it runs (a hover, a scroll) asks again.
        paint();
        await Future<void>.delayed(Duration.zero);
        expect(
          running.where((each) => !each.isCompleted),
          hasLength(1),
          reason: 'render ${landed + 1} of 26 runs alone',
        );
        running.last.complete(await tinyImage());
        await Future<void>.delayed(Duration.zero);
      }
    });
    await tester.pump();

    expect(running, hasLength(26), reason: 'and every panel shown is drawn');
    expect(mostAtOnce, 1);
    expect(store.pending, isFalse);
  });

  testWidgets('🚨a width the hand has passed is never rendered — after each '
      'render, only what the surfaces show NOW is', (tester) async {
    final rendered = <(int, int)>[];
    final running = <Completer<ui.Image>>[];
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, frame, width, _) {
        rendered.add((frame, width));
        final render = Completer<ui.Image>();
        running.add(render);
        return render.future;
      },
    );
    addTearDown(store.dispose);
    // A V row being dragged taller: every paint shows the four panels at
    // the height the hand is at.
    var height = 60.0;
    void paint() {
      for (final panel in [0, 8, 16, 23]) {
        store.thumbnailFor(cut(), panel, shownHeight: height);
      }
    }

    store.addListener(paint);
    addTearDown(() => store.removeListener(paint));
    await tester.runAsync(() async {
      paint();
      await Future<void>.delayed(Duration.zero);
      // The drag goes on while the first render runs: two more steps of
      // the picture ladder, and a paint at each.
      for (final step in [400.0, 5000.0]) {
        height = step;
        paint();
      }
      await Future<void>.delayed(Duration.zero);
      while (store.pending) {
        running.last.complete(await tinyImage());
        await Future<void>.delayed(Duration.zero);
      }
    });
    await tester.pump();

    expect(rendered, [
      (0, 120), // begun before the hand moved on
      (0, 1920),
      (8, 1920),
      (16, 1920),
      (23, 1920),
    ], reason: 'no panel at 120 or 960 past the first');
  });

  testWidgets('until its own width lands, a panel shows the SHARPEST picture '
      'it holds at another — a zoom never flashes an empty cell', (
    tester,
  ) async {
    Future<ui.Image> imageOf(int width) async {
      final recorder = ui.PictureRecorder();
      Canvas(
        recorder,
      ).drawRect(Rect.fromLTWH(0, 0, width.toDouble(), 2), Paint());
      final picture = recorder.endRecording();
      try {
        return await picture.toImage(width, 2);
      } finally {
        picture.dispose();
      }
    }

    final pending = <(int, int), Completer<ui.Image>>{};
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, frame, width, _) =>
          (pending[(frame, width)] = Completer<ui.Image>()).future,
    );
    addTearDown(store.dispose);

    late ui.Image small;
    late ui.Image whole;
    await tester.runAsync(() async {
      // The panel in a strip, then zoomed far in — one render each, in
      // turn.
      for (final (height, width) in [(60.0, 120), (5000.0, 1920)]) {
        store.thumbnailFor(cut(), 0, shownHeight: height);
        await Future<void>.delayed(Duration.zero);
        final image = await imageOf(width);
        width == 120 ? small = image : whole = image;
        pending[(0, width)]!.complete(image);
        await Future<void>.delayed(Duration.zero);
      }
    });

    expect(
      store.thumbnailFor(cut(), 0, shownHeight: 400),
      same(whole),
      reason: '960 is still rendering: the sharpest held stands in',
    );
    expect(
      store.thumbnailFor(cut(), 7, shownHeight: 400),
      isNull,
      reason: 'another panel\'s picture never stands in',
    );
    // The 960 render was asked in the test's fake zone, so it starts, and
    // later lands, in that zone's queue.
    await tester.pump();
    late ui.Image own;
    await tester.runAsync(() async {
      pending[(0, 960)]!.complete(own = await imageOf(960));
    });
    await tester.pump();
    expect(store.thumbnailFor(cut(), 0, shownHeight: 400), same(own));
    expect(store.thumbnailFor(cut(), 0, shownHeight: 60), same(small));
  });

  // Card a-panel-behind-a-dragged-edge-shows-no-picture-till-let-go (검증
  // 2026-12-28): the edge of the panel before it dragged, a panel stood on
  // another frame at every step, and no picture is made till the hand is up.
  group('a panel moved to another frame shows what it showed till the new '
      'one lands', () {
    Cut divided(List<(int, String)> panels) => Cut(
      id: const CutId('cut'),
      name: 'Cut',
      duration: 60,
      canvasSize: const CanvasSize(width: 8, height: 8),
      layers: [
        Layer(
          id: const LayerId('conte'),
          name: 'Conte',
          kind: LayerKind.storyboard,
          frames: [
            for (final id in {for (final (_, id) in panels) id})
              Frame(id: FrameId(id), duration: 1),
          ],
          timeline: SplayTreeMap.of({
            for (final (nth, (at, id)) in panels.indexed)
              at: TimelineExposure.drawing(
                FrameId(id),
                length: (nth + 1 < panels.length ? panels[nth + 1].$1 : 60) - at,
              ),
          }),
        ),
      ],
    );

    /// A store holding [cut]'s panel at each of [frames], and rendering
    /// nothing more once held.
    Future<({StoryboardCutThumbnailStore store, void Function() hold})>
    showing(WidgetTester tester, Cut cut, List<int> frames) async {
      Completer<ui.Image>? hand;
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        render: (_, _, _, _) => hand?.future ?? tinyImage(),
      );
      addTearDown(store.dispose);
      await shownUntilIdle(tester, store, () {
        for (final frame in frames) {
          store.thumbnailFor(cut, frame, shownHeight: 72);
        }
      });
      return (store: store, hold: () => hand = Completer<ui.Image>());
    }

    testWidgets('at every step, and every other panel its own', (tester) async {
      final before = divided([(0, 'a'), (10, 'b'), (20, 'c')]);
      final (:store, :hold) = await showing(tester, before, [0, 10, 20]);
      ui.Image? shows(Cut cut, int frame) =>
          store.thumbnailFor(cut, frame, shownHeight: 72);
      final [a, b, c] = [for (final at in [0, 10, 20]) shows(before, at)!];
      hold();

      for (var step = 1; step <= 12; step += 1) {
        final dragged = divided([(0, 'a'), (10 + step, 'b'), (20 + step, 'c')]);
        expect(shows(dragged, 0), same(a), reason: 'step $step');
        // ⛔At step 10 `b` stands where `c` did, whose picture is held there.
        expect(shows(dragged, 10 + step), same(b), reason: 'step $step');
        expect(shows(dragged, 20 + step), same(c), reason: 'step $step');
      }
    });

    testWidgets('two panels of one drawing are two panels', (tester) async {
      final before = divided([(0, 'a'), (10, 'b'), (20, 'b')]);
      final (:store, :hold) = await showing(tester, before, [0, 10, 20]);
      ui.Image? shows(Cut cut, int frame) =>
          store.thumbnailFor(cut, frame, shownHeight: 72);
      final [first, second] = [for (final at in [10, 20]) shows(before, at)!];
      hold();

      final dragged = divided([(0, 'a'), (13, 'b'), (23, 'b')]);
      expect(shows(dragged, 13), same(first));
      expect(shows(dragged, 23), same(second));
    });

    testWidgets('the one it showed last, not one of before', (tester) async {
      final before = divided([(0, 'a'), (10, 'b')]);
      final after = divided([(0, 'a'), (14, 'b')]);
      final (:store, :hold) = await showing(tester, before, [10]);
      ui.Image? shows(Cut cut, int frame) =>
          store.thumbnailFor(cut, frame, shownHeight: 72);
      await shownUntilIdle(tester, store, () => shows(after, 14));
      final last = shows(after, 14)!;
      hold();

      expect(shows(divided([(0, 'a'), (17, 'b')]), 17), same(last));
    });

    testWidgets('as wide as it is shown, where another surface shows it at '
        'another size', (tester) async {
      final before = divided([(0, 'a'), (10, 'b')]);
      final (:store, :hold) = await showing(tester, before, [10]);
      final narrow = store.thumbnailFor(before, 10, shownHeight: 72)!;
      ui.Image? wide(Cut cut, int frame) =>
          store.thumbnailFor(cut, frame, shownHeight: 700);
      await shownUntilIdle(tester, store, () => wide(before, 10));
      final whole = wide(before, 10)!;
      // The narrow one shown last.
      expect(store.thumbnailFor(before, 10, shownHeight: 72), same(narrow));
      hold();

      final dragged = divided([(0, 'a'), (13, 'b')]);
      expect(wide(dragged, 13), same(whole));
      expect(store.thumbnailFor(dragged, 13, shownHeight: 72), same(narrow));
    });

    testWidgets('at a frame it has a picture of, that one, however wide', (
      tester,
    ) async {
      final before = divided([(0, 'a'), (10, 'b')]);
      final moved = divided([(0, 'a'), (14, 'b')]);
      final (:store, :hold) = await showing(tester, before, [10]);
      ui.Image? wide(Cut cut, int frame) =>
          store.thumbnailFor(cut, frame, shownHeight: 700);
      await shownUntilIdle(tester, store, () => wide(moved, 14));
      hold();

      expect(
        wide(before, 10),
        same(store.thumbnailFor(before, 10, shownHeight: 72)),
      );
    });

    testWidgets('in a cut an O.L arrives into, whose conte begins later', (
      tester,
    ) async {
      final before = divided([(6, 'a'), (16, 'b')]);
      final (:store, :hold) = await showing(tester, before, [6, 16]);
      final was = store.thumbnailFor(before, 16, shownHeight: 72)!;
      hold();

      expect(
        store.thumbnailFor(
          divided([(6, 'a'), (19, 'b')]),
          19,
          shownHeight: 72,
        ),
        same(was),
      );
    });

    testWidgets('a panel new to the cut shows none, and a cell showing the '
        'canvas its camera sweeps none of the camera\'s view', (tester) async {
      final before = divided([(0, 'a'), (10, 'b')]);
      final (:store, :hold) = await showing(tester, before, [0, 10]);
      hold();

      final split = divided([(0, 'a'), (10, 'b'), (15, 'new')]);
      expect(store.thumbnailFor(split, 15, shownHeight: 72), isNull);
      expect(
        store.thumbnailFor(
          divided([(0, 'a'), (12, 'b')]),
          12,
          shownHeight: 72,
          region: const Rect.fromLTWH(0, 0, 8, 8),
        ),
        isNull,
      );
    });

    testWidgets('a panel given another drawing where it stands keeps the '
        'picture of its frame', (tester) async {
      final before = divided([(0, 'a'), (10, 'b')]);
      final (:store, :hold) = await showing(tester, before, [10]);
      final was = store.thumbnailFor(before, 10, shownHeight: 72)!;
      hold();

      expect(
        store.thumbnailFor(
          divided([(0, 'a'), (10, 'z')]),
          10,
          shownHeight: 72,
        ),
        same(was),
      );
    });

    testWidgets('and its own once that lands', (tester) async {
      final before = divided([(0, 'a'), (10, 'b')]);
      final (:store, hold: _) = await showing(tester, before, [0, 10]);
      final dragged = divided([(0, 'a'), (12, 'b')]);
      final stood = store.thumbnailFor(dragged, 12, shownHeight: 72);
      expect(stood, isNotNull);
      await shownUntilIdle(
        tester,
        store,
        () => store.thumbnailFor(dragged, 12, shownHeight: 72),
      );
      expect(
        store.thumbnailFor(dragged, 12, shownHeight: 72),
        isNot(same(stood)),
      );
    });
  });

  testWidgets('layer visibility change re-renders — and the picture it '
      'replaces is let go of at once', (tester) async {
    final rendered = <ui.Image>[];
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, _, _) async {
        final image = await tinyImage();
        rendered.add(image);
        return image;
      },
    );
    addTearDown(store.dispose);

    await tester.runAsync(() async {
      store.thumbnailFor(cut(), 0, shownHeight: 72);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      store.thumbnailFor(cut(layerVisible: false), 0, shownHeight: 72);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });

    expect(rendered, hasLength(2));
    expect(rendered.first.debugDisposed, isTrue, reason: 'the one replaced');
    expect(rendered.last.debugDisposed, isFalse, reason: 'the one held');
  });

  testWidgets('🚨what a cut\'s pictures are made of: a lane twirled on a '
      'row leaves it, an eye turned off changes it — what a surface built '
      'again with the new cut repaints by (11-22)', (tester) async {
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, _, _) async => tinyImage(),
    );
    addTearDown(store.dispose);
    final madeOf = store.thumbnails.madeOf;
    final before = cut();
    final twirled = before.copyWith(
      layers: [
        for (final layer in before.layers)
          layer.copyWith(lanesExpanded: !layer.lanesExpanded),
      ],
    );
    expect(twirled, isNot(same(before)), reason: '⛔premise: a new cut');

    expect(madeOf(twirled, 0), madeOf(before, 0));
    expect(madeOf(cut(layerVisible: false), 0), isNot(madeOf(before, 0)));
  });

  testWidgets('hub brush-frame events invalidate the cut', (tester) async {
    var renderCount = 0;
    final hub = EditorCacheInvalidationHub();
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, _, _) {
        renderCount += 1;
        return tinyImage();
      },
      invalidationHub: hub,
    );
    addTearDown(store.dispose);
    // ONE cut: a stroke leaves the model as it was — the pixels live
    // outside it — so the same instance is asked before and after.
    final shown = cut();

    await tester.runAsync(() async {
      store.thumbnailFor(shown, 0, shownHeight: 72);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    expect(renderCount, 1);

    hub.invalidateBrushFrame(
      BrushFrameCacheInvalidation.wholeFrame(
        const BrushFrameKey(
          projectId: ProjectId('project'),
          trackId: TrackId('track'),
          cutId: CutId('cut'),
          layerId: LayerId('layer'),
          pictureId: PictureId.first(FrameId('f1')),
        ),
      ),
    );

    await tester.runAsync(() async {
      store.thumbnailFor(shown, 0, shownHeight: 72);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();

    expect(renderCount, 2);
  });

  // I-22: at the ten-minute floor every panel of the film is asked for on
  // every paint.
  testWidgets('a panel\'s picture is read off its composite once per edit, '
      'however many paints ask', (tester) async {
    final hub = EditorCacheInvalidationHub();
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, _, _) => tinyImage(),
      invalidationHub: hub,
    );
    addTearDown(store.dispose);
    final shown = cut();

    await tester.runAsync(() async {
      for (var paint = 0; paint < 5; paint += 1) {
        for (final panel in [0, 8, 16]) {
          store.thumbnailFor(shown, panel, shownHeight: 72);
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    expect(store.debugSignaturesRead, 3, reason: 'one a panel');

    hub.invalidateBrushFrame(
      BrushFrameCacheInvalidation.wholeFrame(
        const BrushFrameKey(
          projectId: ProjectId('project'),
          trackId: TrackId('track'),
          cutId: CutId('cut'),
          layerId: LayerId('layer'),
          pictureId: PictureId.first(FrameId('f1')),
        ),
      ),
    );
    store.thumbnailFor(shown, 0, shownHeight: 72);
    expect(
      store.debugSignaturesRead,
      4,
      reason: 'a stroke moves the edit generation, and nothing else: the '
          'panel asked for is read anew',
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  });

  // R4-⑩ regression pins: everything the camera-view render consumes must
  // join the signature — these edits used to leave a permanently stale
  // (often permanently EMPTY) thumbnail.
  group('signature covers the full camera-view render input', () {
    Future<int> renderCountAfter(
      WidgetTester tester,
      Cut Function() before,
      Cut Function() after,
    ) async {
      var renderCount = 0;
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        render: (_, _, _, _) {
          renderCount += 1;
          return tinyImage();
        },
      );
      addTearDown(store.dispose);
      await tester.runAsync(() async {
        store.thumbnailFor(before(), 0, shownHeight: 72);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        store.thumbnailFor(after(), 0, shownHeight: 72);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();
      return renderCount;
    }

    testWidgets('camera keyframe edits re-render', (tester) async {
      expect(
        await renderCountAfter(
          tester,
          cut,
          () => cut().copyWith(
            camera: CutCamera(
              keyframes: {
                0: CameraPose(center: CanvasPoint(x: 1, y: 1), scale: 0.5),
              },
            ),
          ),
        ),
        2,
      );
    });

    testWidgets('layer transform-lane edits re-render', (tester) async {
      expect(
        await renderCountAfter(tester, cut, () {
          final base = cut();
          return base.copyWith(
            layers: [
              base.layers.single.copyWith(
                transformTrack: TransformTrack(
                  keyframes: {
                    0: TransformPose(center: CanvasPoint(x: 9, y: 9)),
                  },
                ),
              ),
            ],
          );
        }),
        2,
      );
    });

    for (final (what, edited) in <(String, Layer Function(Layer))>[
      (
        'the colour a row shows in',
        (row) =>
            row.copyWith(layerColor: const LayerColor(main: 0xFF3E8CEC)),
      ),
      ('a row\'s clip', (row) => row.copyWith(clipsToBelow: true)),
      (
        'the folder a row stands in',
        (row) => row.copyWith(folderId: const LayerId('folder')),
      ),
    ]) {
      testWidgets('$what re-renders', (tester) async {
        expect(
          await renderCountAfter(tester, cut, () {
            final base = cut();
            return base.copyWith(layers: [edited(base.layers.single)]);
          }),
          2,
        );
      });
    }

    Layer named(Layer row, {String name = '1', InbetweenMark? mark}) =>
        row.copyWith(
          frames: [
            row.frames.first.copyWith(name: name, headMark: mark),
            ...row.frames.skip(1),
          ],
        );

    /// [base] with its one row's numbers written on its picture, where
    /// [numbered].
    Cut writing(Cut base, {required bool numbered}) => base.copyWith(
      layers: [
        named(base.layers.single).copyWith(
          effects: [
            if (numbered)
              LayerEffect(
                id: const EffectId('n'),
                kind: EffectKind.celNumber,
              ),
          ],
        ),
      ],
    );

    for (final numbered in [true, false]) {
      testWidgets('another notation picked ${numbered ? 're-renders a cut that '
                'writes its numbers: the only one\'s word is in it (F-781)' : 'is '
                'no part of a picture that writes none'}', (tester) async {
        addTearDown(
          () =>
              AppLanguageSettings.settings.value = const AppLanguageSettings(),
        );
        final base = writing(cut(), numbered: numbered);
        expect(
          await renderCountAfter(tester, () => base, () {
            AppLanguageSettings.settings.value = const AppLanguageSettings(
              notationLanguage: AppLanguage.ko,
            );
            return base;
          }),
          numbered ? 2 : 1,
        );
      });
    }

    for (final (what, edited) in <(String, Layer Function(Layer))>[
      ('a cel\'s name', (row) => named(row, name: '2')),
      ('the mark round it', (row) => named(row, mark: InbetweenMark.one)),
      ('its row\'s name', (row) => row.copyWith(name: 'another')),
      (
        'what a row linked with it shows',
        // Its other cel, which it shows nowhere itself: the one it shows is
        // the last no longer, and writes no end.
        (row) => row.copyWith(celsShownBeside: {const FrameId('f2')}),
      ),
    ]) {
      for (final numbered in [true, false]) {
        testWidgets('$what ${numbered ? 're-renders a cut that writes its '
                  'numbers (F-781)' : 'is no part of a picture that writes '
                  'none'}', (tester) async {
          Cut of(Layer Function(Layer) as) {
            final base = writing(cut(), numbered: numbered);
            final row = base.layers.single;
            return base.copyWith(
              layers: [
                as(
                  row.copyWith(
                    frames: [
                      row.frames.single,
                      Frame(id: const FrameId('f2'), duration: 1, name: '9'),
                    ],
                    timeline: {
                      0: const TimelineExposure.drawing(
                        FrameId('f1'),
                        length: 24,
                      ),
                    },
                  ),
                ),
              ],
            );
          }

          expect(
            await renderCountAfter(
              tester,
              () => of((row) => row),
              () => of(edited),
            ),
            numbered ? 2 : 1,
          );
        });
      }
    }

    /// A cut whose one cel holds [layers].
    Cut holding(CelLayers layers) {
      final base = cut();
      final row = base.layers.single;
      return base.copyWith(
        layers: [
          row.copyWith(
            frames: [
              row.frames.first.copyWith(layers: layers),
              ...row.frames.skip(1),
            ],
          ),
        ],
      );
    }

    final two = CelLayers.plain.withOver(const [0], const CelLayer(number: 2));
    final three = two.withOver(const [1], const CelLayer(number: 3));
    final inAFolder = two.foldered(
      const [[1]],
      name: null,
      laying: laidPlain,
    );

    // A cel's layers are the cut's as its rows are: each change of them that
    // is one of the picture. ↩️None was told (상담 2026-12-31): an eye shut on
    // a layer inside a cel left the conte's panel as it stood till the next
    // stroke.
    for (final (what, before, after) in <(String, CelLayers, CelLayers)>[
      ('the eye', two, two.relaid(const [1], laidPlain.withEye(
        isVisible: false,
      ))),
      ('the strength', two, two.relaid(const [1], laidPlain.withOpacity(0.5))),
      ('the blend', two, two.relaid(
        const [1],
        laidPlain.withBlend(LayerBlendMode.multiply),
      )),
      ('the clip', two, two.relaid(const [1], laidPlain.withClip(
        clips: true,
      ))),
      ('the colour', two, two.relaid(const [1], (
        opacity: 1,
        blendMode: LayerBlendMode.normal,
        isVisible: true,
        clipsToBelow: false,
        layerColor: const LayerColor(main: 0xFF3E8CEC),
      ))),
      ('the place', two, two.moved(const [[1]], const [0])),
      ('the going', two, two.without(const [[1]])!),
      ('another in its place', two, three.without(const [[1]])!),
      ('a folder\'s eye', inAFolder, inAFolder.relaid(
        const [1],
        laidPlain.withEye(isVisible: false),
      )),
      ('the eye in a folder', inAFolder, inAFolder.relaid(
        const [1, 0],
        laidPlain.withEye(isVisible: false),
      )),
      ('the cel\'s own strength', two, two.laidBy(laidPlain.withOpacity(0.5))),
    ]) {
      testWidgets('$what of a layer inside a cel re-renders, and its undo '
          'again', (tester) async {
        expect(
          await renderCountAfter(
            tester,
            () => holding(before),
            () => holding(after),
          ),
          2,
        );
        expect(
          await renderCountAfter(
            tester,
            () => holding(after),
            () => holding(before),
          ),
          2,
        );
      });
    }

    testWidgets('a name given to a layer inside a cel and a folder in it shut '
        'do NOT re-render', (tester) async {
      for (final (before, after) in [
        (two, two.renamed(const [1], 'line')),
        (inAFolder, inAFolder.turned(const [1], collapsed: true)),
      ]) {
        expect(
          await renderCountAfter(
            tester,
            () => holding(before),
            () => holding(after),
          ),
          1,
        );
      }
    });

    testWidgets('exposure-only timeline edits re-render where the frame '
        'shown is exposed otherwise', (tester) async {
      expect(
        await renderCountAfter(tester, cut, () {
          final base = cut();
          return base.copyWith(
            layers: [
              base.layers.single.copyWith(
                timeline: {
                  4: const TimelineExposure.drawing(FrameId('f1'), length: 4),
                },
              ),
            ],
          );
        }),
        2,
      );
    });

    testWidgets('an unchanged cut does NOT re-render — fades left the cut '
        'for the track (R4), so they no longer churn thumbnails', (
      tester,
    ) async {
      expect(await renderCountAfter(tester, cut, cut), 1);
    });
  });

  // 🗣️I-187-Q12 (유저 2026-12-02): 「그림이 존재하면 블록이 원래색
  // 돌아가듯이 배경이 캔버스용지색대로.」 ↩️Nothing said which paper a panel
  // was drawn on: a paper changed left every panel on the old one.
  testWidgets('🎯a picture drawn on another paper is drawn again — a '
      'panel\'s and a big row\'s cel alike — and the same paper asks for '
      'none', (tester) async {
    const white = ProjectBackground.defaultBackground;
    const green = ProjectBackground.color(0xFF00C000);
    const off = ProjectBackground.color(0xFF00C000, none: true);
    var paper = white;
    final panels = <ProjectBackground>[];
    final cels = <ProjectBackground>[];
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, _, _) {
        panels.add(paper);
        return tinyImage();
      },
      renderCel: (_, _, _, _) {
        cels.add(paper);
        return tinyImage();
      },
      paper: () => paper,
    );
    addTearDown(store.dispose);
    const cel = BrushFrameKey(
      projectId: ProjectId('p'),
      trackId: TrackId('t'),
      cutId: CutId('cut'),
      layerId: LayerId('layer'),
      pictureId: PictureId.first(FrameId('f1')),
    );
    void paint() {
      store.thumbnailFor(cut(), 0, shownHeight: 72);
      store.celPictureFor(cut(), cel, 0, shownHeight: 48);
    }

    await shownUntilIdle(tester, store, paint);
    final onWhite = store.thumbnails.madeOf(cut(), 0);
    await shownUntilIdle(tester, store, paint);
    expect(panels, [white], reason: 'the same paper');
    expect(cels, [white], reason: 'the same paper');
    expect(store.thumbnails.madeOf(cut(), 0), onWhite);

    paper = green;
    expect(
      store.thumbnails.madeOf(cut(), 0),
      isNot(onWhite),
      reason: 'what a surface compares to paint them again',
    );
    await shownUntilIdle(tester, store, paint);
    expect(panels, [white, green]);
    expect(cels, [white, green]);

    paper = off;
    await shownUntilIdle(tester, store, paint);
    expect(
      (panels.last, cels.last),
      (off, off),
      reason: 'the paper taken off, its colour kept',
    );
  });

  // 🗣️F-652-Q3 (유저 2026-12-05): 「따로로 하자」 — a panel on screen lands
  // as the screen's row says. ↩️Nothing said which look a panel had been
  // drawn in: a look changed left every panel in the old one.
  testWidgets('🎯a panel drawn in another camera look is drawn again, every '
      'painter showing one told; a cel\'s picture, shot through no camera, '
      'is not', (tester) async {
    final look = ValueNotifier(const AppCameraLookSettings());
    addTearDown(look.dispose);
    var panels = 0;
    var cels = 0;
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, _, _) {
        panels += 1;
        return tinyImage();
      },
      renderCel: (_, _, _, _) {
        cels += 1;
        return tinyImage();
      },
      look: look,
    );
    addTearDown(store.dispose);
    const cel = BrushFrameKey(
      projectId: ProjectId('p'),
      trackId: TrackId('t'),
      cutId: CutId('cut'),
      layerId: LayerId('layer'),
      pictureId: PictureId.first(FrameId('f1')),
    );
    void paint() {
      store.thumbnailFor(cut(), 0, shownHeight: 72);
      store.celPictureFor(cut(), cel, 0, shownHeight: 48);
    }

    await shownUntilIdle(tester, store, paint);
    final best = store.thumbnails.madeOf(cut(), 0);
    expect((panels, cels), (1, 1));
    var heard = 0;
    final painter = store.noticesFor([cut().id]);
    void hear() => heard += 1;
    painter.addListener(hear);
    addTearDown(() => painter.removeListener(hear));

    look.value = const AppCameraLookSettings(landing: PictureLanding.fitted);
    expect(heard, 1, reason: 'the painter showing the cut paints again');
    expect(
      store.thumbnails.madeOf(cut(), 0),
      isNot(best),
      reason: 'what a surface compares to paint them again',
    );
    await shownUntilIdle(tester, store, paint);
    expect((panels, cels), (2, 1));

    await shownUntilIdle(tester, store, paint);
    expect((panels, cels), (2, 1), reason: 'the same look');
  });

  // 🔬a-storyboard-drag-asks-every-cut-at-every-step (2026-12-28): the V
  // row's painter is built anew at every step of a drag, over every cut.
  test('🚨a painter of many cuts comes and goes without them walked', () {
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, _, _) => tinyImage(),
    );
    addTearDown(store.dispose);
    var walked = 0;
    void hear() {}
    store.noticesFor(
        Iterable.generate(1500, (at) {
          walked += 1;
          return CutId('c$at');
        }),
      )
      ..addListener(hear)
      ..removeListener(hear);

    expect(walked, 0);
  });

  testWidgets('a FAILED render is remembered (no hot re-kick loop) and a '
      'content change retries', (tester) async {
    var renderCount = 0;
    var failFirst = true;
    // ⛔The binding's own handler takes the report ([WidgetTester.
    // takeException]) — an overridden `FlutterError.onError` turns any
    // failure after it into a ten-minute hang in the binding's assert.
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, _, _) async {
        renderCount += 1;
        if (failFirst) {
          failFirst = false;
          throw StateError('render exploded');
        }
        return tinyImage();
      },
    );
    addTearDown(store.dispose);

    await tester.runAsync(() async {
      store.thumbnailFor(cut(), 0, shownHeight: 72);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // Same signature: the failure must NOT re-kick on every build.
      store.thumbnailFor(cut(), 0, shownHeight: 72);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    expect(renderCount, 1);
    expect(
      tester.takeException(),
      isStateError,
      reason: 'failures surface, never vanish',
    );

    await tester.runAsync(() async {
      // A content change retries and succeeds.
      store.thumbnailFor(cut(layerVisible: false), 0, shownHeight: 72);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(renderCount, 2);
      expect(
        store.thumbnailFor(cut(layerVisible: false), 0, shownHeight: 72),
        isNotNull,
      );
    });
    await tester.pump();
  });

  testWidgets('a render that throws before it begins is a failed render too '
      '— the store does not stop', (tester) async {
    var renders = 0;
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, frame, _, _) {
        renders += 1;
        if (frame == 0) {
          throw StateError('no camera');
        }
        return tinyImage();
      },
    );
    addTearDown(store.dispose);

    await shownUntilIdle(tester, store, () {
      store.thumbnailFor(cut(), 0, shownHeight: 72);
      store.thumbnailFor(cut(), 8, shownHeight: 72);
    });
    await tester.pump();

    expect(
      tester.takeException(),
      isStateError,
      reason: 'surfaced, never vanished',
    );
    expect(renders, 2, reason: 'the next panel still rendered');
    expect(store.thumbnailFor(cut(), 8, shownHeight: 72), isNotNull);
  });

  testWidgets('a failed render is said by the frame it is of — a panel\'s '
      'and a big row\'s cel alike', (tester) async {
    final refused = StateError('refused');
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, _, _) => throw refused,
      renderCel: (_, _, _, _) => throw refused,
    );
    addTearDown(store.dispose);
    const cel = BrushFrameKey(
      projectId: ProjectId('p'),
      trackId: TrackId('t'),
      cutId: CutId('cut'),
      layerId: LayerId('layer'),
      pictureId: PictureId.first(FrameId('f1')),
    );

    for (final (asked, frame) in [
      (() => store.thumbnailFor(cut(), 8, shownHeight: 72), 8),
      (() => store.celPictureFor(cut(), cel, 3, shownHeight: 48), 3),
    ]) {
      final (:said, :stop) = hearTheirPlaces();
      await shownUntilIdle(tester, store, asked);
      await tester.pump();
      stop();
      expect(tester.takeException(), same(refused));
      expect(said, [(of: 'cCut', frame: frame)]);
    }
  });

  // 2026-09-11: the store held every panel ever looked at, uncounted. It is
  // bounded now by ONE VIEWER'S SHARE (`ViewerRasterBudget`); its test seam
  // scales a "page" down so four 2×2 pictures fill the budget.
  group('bounded in bytes, like a viewer', () {
    // A 2×2 picture costs 16 bytes. A 16-byte page makes the budget four
    // pages (64 bytes, four pictures) and the pressure floor one picture.
    setUp(() => ViewerRasterBudget.debugPageBytesOverride = 16);
    tearDown(() => ViewerRasterBudget.debugPageBytesOverride = null);

    Future<void> ask(
      WidgetTester tester,
      StoryboardCutThumbnailStore store,
      List<int> frames,
    ) async {
      await tester.runAsync(() async {
        for (final frame in frames) {
          store.thumbnailFor(cut(), frame, shownHeight: 72);
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
    }

    testWidgets('holds at most its budget: the least recently asked-for '
        'picture goes first, and comes back when asked again', (tester) async {
      var renders = 0;
      final reported = <int>[];
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        render: (_, _, _, _) {
          renders += 1;
          return tinyImage();
        },
        onHeldBytesChanged: reported.add,
      );
      addTearDown(store.dispose);

      await ask(tester, store, [0, 1, 2, 3, 4]);
      expect(renders, 5);
      expect(store.thumbnailBytes, 64, reason: 'four pictures fit, not five');
      expect(reported.last, 64, reason: 'the census hears what is held');

      // Frame 0 was the least recently asked-for, so it went. Asking again
      // renders it again — an evicted panel must not stay empty for good.
      await ask(tester, store, [0]);
      expect(renders, 6, reason: 'the evicted panel came back');
      expect(store.thumbnailFor(cut(), 0, shownHeight: 72), isNotNull);
    });

    testWidgets('a picture the budget lets go of is disposed at once — a '
        'panel asks for what it draws on every paint', (tester) async {
      final rendered = <ui.Image>[];
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        render: (_, _, _, _) async {
          final image = await tinyImage();
          rendered.add(image);
          return image;
        },
      );
      addTearDown(store.dispose);

      await tester.runAsync(() async {
        for (final frame in [0, 1, 2, 3, 4]) {
          store.thumbnailFor(cut(), frame, shownHeight: 72);
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      expect(rendered, hasLength(5));
      expect(rendered.first.debugDisposed, isTrue, reason: 'let go of');
      expect(
        [for (final image in rendered.skip(1)) image.debugDisposed],
        everyElement(isFalse),
        reason: 'the four that fit are held',
      );
    });

    testWidgets('a picture asked for again is kept over one that was not', (
      tester,
    ) async {
      var renders = 0;
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        render: (_, _, _, _) {
          renders += 1;
          return tinyImage();
        },
      );
      addTearDown(store.dispose);

      await ask(tester, store, [0, 1, 2, 3]);
      expect(store.thumbnailFor(cut(), 0, shownHeight: 72), isNotNull);
      // The fifth picture pushes out frame 1 — nobody asked for it since —
      // and not frame 0, which was just asked for.
      await ask(tester, store, [4]);
      expect(
        store.thumbnailFor(cut(), 0, shownHeight: 72),
        isNotNull,
        reason: 'kept',
      );
      expect(renders, 5, reason: 'frame 0 was still held — no re-render');
      await ask(tester, store, [1]);
      expect(renders, 6, reason: 'frame 1 went, so asking for it renders');
    });

    testWidgets('the memory warning halves it and gives pictures back, '
        'never below one page', (tester) async {
      final reported = <int>[];
      var notified = 0;
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        render: (_, _, _, _) => tinyImage(),
        onHeldBytesChanged: reported.add,
      );
      addTearDown(store.dispose);

      await ask(tester, store, [0, 1, 2, 3]);
      store.addListener(() => notified += 1);
      store.respondToMemoryPressure();
      expect(store.thumbnailBytes, 32, reason: 'halved: two pictures left');
      expect(reported.last, 32);
      expect(
        notified,
        1,
        reason: 'panels still showing a dropped picture must rebuild',
      );
      await tester.pump();
      store
        ..respondToMemoryPressure()
        ..respondToMemoryPressure();
      expect(store.thumbnailBytes, 16, reason: 'never below one page');
      await tester.pump();
    });

    testWidgets('a lowered allowance is given back at the next landing', (
      tester,
    ) async {
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        render: (_, _, _, _) => tinyImage(),
      );
      addTearDown(store.dispose);
      addTearDown(() => MemoryAllowance.factor.value = 1);

      await ask(tester, store, [0, 1, 2, 3]);
      expect(store.thumbnailBytes, 64);
      MemoryAllowance.factor.value = 0.5;
      await ask(tester, store, [9]);

      expect(store.thumbnailBytes, 32, reason: 'the halved allowance');
    });

    testWidgets('disposing tells the census nothing is held', (tester) async {
      final reported = <int>[];
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        render: (_, _, _, _) => tinyImage(),
        onHeldBytesChanged: reported.add,
      );
      await ask(tester, store, [0]);
      expect(reported.last, 16);
      store.dispose();
      expect(reported.last, 0);
    });
  });
  testWidgets('the REGION is part of the key: a cell whose camera moves asks '
      'for the canvas that camera sweeps, as wide as that canvas allows, and '
      'the camera\'s view never stands in for it', (tester) async {
    final asks = <(int, ui.Rect?)>[];
    final store = StoryboardCutThumbnailStore(
      originalSize: _original,
      render: (_, _, width, region) {
        asks.add((width, region));
        return tinyImage();
      },
    );
    addTearDown(store.dispose);
    const swept = ui.Rect.fromLTWH(0, 0, 3840, 1080);

    await shownUntilIdle(tester, store, () {
      store.thumbnailFor(cut(), 0, shownHeight: 5000);
    });
    await tester.runAsync(() async {
      expect(
        store.thumbnailFor(cut(), 0, shownHeight: 5000, region: swept),
        isNull,
        reason: 'the camera\'s view is another picture of the frame',
      );
    });
    await shownUntilIdle(tester, store, () {
      store.thumbnailFor(cut(), 0, shownHeight: 5000, region: swept);
    });

    expect(asks, [(1920, null), (3840, swept)]);
    expect(
      store.thumbnailFor(cut(), 0, shownHeight: 5000, region: swept),
      isNotNull,
    );
  });

  // 🔬conte-one-eye-repaints-every-track (2026-11-08): one conte row's eye on
  // one track re-rendered its pictures, and every landing repainted every
  // track's V row — each painter heard the whole store.
  group('🚨a painter hears its own cuts\' pictures, never another cut\'s', () {
    Cut named(String id) => Cut(
      id: CutId(id),
      name: id,
      duration: 24,
      canvasSize: const CanvasSize(width: 8, height: 8),
      layers: [
        Layer(
          id: LayerId('$id-layer'),
          name: 'A',
          frames: [
            Frame(id: FrameId('$id-f1'), duration: 1),
          ],
        ),
      ],
    );
    final a = named('a');
    final b = named('b');

    /// How many times the painter of each of [cuts] alone heard [store].
    Map<CutId, int> listenedBy(
      StoryboardCutThumbnailStore store,
      List<Cut> cuts,
    ) {
      final heard = {for (final cut in cuts) cut.id: 0};
      for (final cut in cuts) {
        store.thumbnails
            .noticesFor([cut.id])
            .addListener(() => heard[cut.id] = heard[cut.id]! + 1);
      }
      return heard;
    }

    testWidgets('a landing tells the painters of its cut', (tester) async {
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        render: (_, _, _, _) => tinyImage(),
      );
      addTearDown(store.dispose);
      final heard = listenedBy(store, [a, b]);

      await tester.runAsync(() async {
        store.thumbnailFor(a, 0, shownHeight: 72);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });

      expect(heard, {a.id: 1, b.id: 0});
    });

    testWidgets('🚨and the painters of every cut asked for while it was out: '
        'what they asked is gone, so they ask again (2026-09-28)', (
      tester,
    ) async {
      // Made on the real clock, where it is completed: a completer made on
      // the fake one tells its listeners only when that clock turns.
      late final Completer<ui.Image> aRendered;
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        render: (cut, _, _, _) =>
            cut.id == a.id ? aRendered.future : tinyImage(),
      );
      addTearDown(store.dispose);
      final heard = listenedBy(store, [a, b]);

      await tester.runAsync(() async {
        aRendered = Completer<ui.Image>();
        store.thumbnailFor(a, 0, shownHeight: 72);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        store.thumbnailFor(b, 0, shownHeight: 72);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(heard, {a.id: 0, b.id: 0}, reason: 'the premise: a is out');
        aRendered.complete(await tinyImage());
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });

      expect(heard, {a.id: 1, b.id: 1});
      expect(store.pending, isFalse, reason: 'b waits for its painter');
    });

    testWidgets('and the painters of every cut whose picture it let go', (
      tester,
    ) async {
      // Four 2×2 pictures fill the budget ('bounded in bytes, like a viewer').
      ViewerRasterBudget.debugPageBytesOverride = 16;
      addTearDown(() => ViewerRasterBudget.debugPageBytesOverride = null);
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        render: (_, _, _, _) => tinyImage(),
      );
      addTearDown(store.dispose);
      final heard = listenedBy(store, [a, b]);
      await tester.runAsync(() async {
        for (final frame in [0, 1, 2, 3]) {
          store.thumbnailFor(a, frame, shownHeight: 72);
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      expect(heard, {a.id: 4, b.id: 0}, reason: 'the premise: a\'s four');

      await tester.runAsync(() async {
        store.thumbnailFor(b, 0, shownHeight: 72);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });

      expect(heard, {a.id: 5, b.id: 1}, reason: 'b\'s landing let a\'s go');
    });

    testWidgets('and the memory warning tells every painter that shows a '
        'picture: what it gave back is asked for again', (tester) async {
      ViewerRasterBudget.debugPageBytesOverride = 16;
      addTearDown(() => ViewerRasterBudget.debugPageBytesOverride = null);
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        render: (_, _, _, _) => tinyImage(),
      );
      addTearDown(store.dispose);
      final heard = listenedBy(store, [a, b]);
      await tester.runAsync(() async {
        for (final (cut, frame) in [(a, 0), (a, 1), (b, 0), (b, 1)]) {
          store.thumbnailFor(cut, frame, shownHeight: 72);
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      expect(heard, {a.id: 2, b.id: 2}, reason: 'the premise: four landed');

      store.respondToMemoryPressure();

      expect(store.thumbnailBytes, 32, reason: 'the premise: two given back');
      expect(heard, {a.id: 3, b.id: 3});
    });

    test('a stroke tells the painters of the cut it is on', () async {
      final hub = EditorCacheInvalidationHub();
      final store = StoryboardCutThumbnailStore(
        originalSize: _original,
        render: (_, _, _, _) => tinyImage(),
        invalidationHub: hub,
      );
      addTearDown(store.dispose);
      final heard = listenedBy(store, [a, b]);

      for (final frame in ['a-f1', 'a-f1']) {
        hub.invalidateBrushFrame(
          BrushFrameCacheInvalidation.wholeFrame(
            BrushFrameKey(
              projectId: const ProjectId('project'),
              trackId: const TrackId('track'),
              cutId: a.id,
              layerId: const LayerId('a-layer'),
              pictureId: PictureId.first(FrameId(frame)),
            ),
          ),
        );
      }
      await Future<void>.delayed(Duration.zero);

      expect(heard, {a.id: 1, b.id: 0}, reason: 'once for the batch');
    });
  });
}
