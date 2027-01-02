import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/engine_faces.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_screen.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_ops.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_picture.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_tile_store.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';

import '../helpers/a_shown_surface.dart';
import '../helpers/census_where_textures_are_ram.dart';
import '../helpers/layers_added_again.dart';
import '../helpers/settle_async.dart';
import '../helpers/the_apps_engine_let_go.dart';

/// 🚨THE GRID'S SCREEN SHOWS WHAT ITS ROWS LAY, IN THE FRAME THEY LAY IT
/// (grid-on-the-engine ④ D1, 관제 2026-11-08 20:54): a row's tile is laid
/// where the row stands, in the view's device pixels; a scroll moves it with
/// the row and lays nothing till what the view shows has left the screen;
/// what a row lays in a paint is on the screen that paint's frame shows; the
/// screen is as big as what of its box the view shows, rounded up; and before
/// the app's engine is open, or the grids' passes are compiled on it, a row
/// lays nothing and draws its cells itself.
///
/// 🗣️a-float-in-hand-draws-the-frame-as-it-stands-Q2 (유저 2026-11-12): on
/// the app's textures what is laid is shown once the GPU has finished it,
/// the frame up meanwhile standing where it was laid ([ScreenTexture.present])
/// — a screen here shows a frame in the paint it is laid by, as a test's
/// does where nothing holds the GPU.
void main() {
  late TimelineGridTilePicture tile;
  // The same, for the one case that lets go of it as its store would.
  late TimelineGridTilePicture letGoOf;
  // The same again: a tile baked anew for a span, as an edit's is.
  late TimelineGridTilePicture bakedAnew;
  // The screen opened last, every one opened, and the sizes they were asked.
  late GpuSurface surface;
  final surfaces = <GpuSurface>[];
  final asked = <(int, int)>[];
  const red = [255, 0, 0, 255];
  const green = [0, 255, 0, 255];
  final opener = debugOpenEngineScreen;

  /// A tile on [engine], 120 × 20: red over its left half, green over its
  /// right.
  TimelineGridTilePicture tileOn(GpuEngine engine) {
    final batch = GpuGridBatch(engine);
    final ops = TimelineGridTileOpWriter()
      ..fillRect(0, 0, 60, 20, timelineGridPackRgba(const Color(0xFFFF0000)))
      ..fillRect(60, 0, 60, 20, timelineGridPackRgba(const Color(0xFF00FF00)));
    final picture = batch.picture(120, 20)!;
    batch
      ..draw(picture, ops.build())
      ..flush()
      ..free();
    return TimelineGridTilePicture(picture);
  }

  setUpAll(() async {
    final engine = await openAppGpuEngine();
    tile = tileOn(engine);
    letGoOf = tileOn(engine);
    bakedAnew = tileOn(engine);
  });
  tearDownAll(() {
    debugOpenEngineScreen = opener;
    tile.letGo();
    bakedAnew.letGo();
  });
  setUp(() {
    debugOpenEngineScreen = (_, width, height) async {
      asked.add((width, height));
      surface = shownSurfaceOf(width, height);
      surfaces.add(surface);
      return ScreenTexture.debugOnSurface(surface);
    };
  });
  tearDown(() {
    for (final surface in surfaces) {
      surface.free();
    }
    surfaces.clear();
    asked.clear();
  });

  /// A 300 × 200 view at a ratio of 2, so a logical pixel is two.
  void aSmallView(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(300, 200)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  /// Whether the scene shows [row] as the frame up shows all it lays —
  /// none of what it drew itself of it ([TimelineGridScreenSlot
  /// .debugShowsWhatItDrewItself]): as its last paint found it, or as it
  /// keeps that paint once a frame up shows all it laid.
  bool upIn(WidgetTester tester, _Row row) =>
      !TimelineGridScreenSlot.debugShowsWhatItDrewItself(
        tester.renderObject(
          find.ancestor(
            of: find.byWidgetPredicate(
              (widget) =>
                  widget is CustomPaint && identical(widget.painter, row),
            ),
            matching: find.byType(TimelineGridScreenSlot),
          ),
        ),
      );

  /// The bytes of a screen [width] × [height]: clear, and [runs] — (left,
  /// right, colour) each — over the rows [top] to [bottom], in its pixels.
  Uint8List screenOf(
    List<(int, int, List<int>)> runs, {
    int top = 196,
    int bottom = 216,
    int width = 512,
    int height = 512,
  }) {
    final bytes = Uint8List(width * height * 4);
    for (final (left, right, [r, g, b, a]) in runs) {
      for (var y = top; y < bottom; y++) {
        for (var x = left; x < right; x++) {
          bytes.setAll(
            (y * width + x) * 4,
            surface.bgra ? [b, g, r, a] : [r, g, b, a],
          );
        }
      }
    }
    return bytes;
  }

  // What [aGrid] lays, unscrolled: the view shows 200 × 200 of its box from
  // (40, 0), so a screen of 512 × 512 — spare split either side — starts at
  // (-116, -156), and the row's device (60, 40) is its (176, 196).
  const laidWhole = <(int, int, List<int>)>[
    (176, 236, red),
    (236, 296, green),
  ];

  // ...and once scrolled away and back there: three quarters of the spare
  // lie the way back, so the screen starts at (-194, -156).
  const laidWholeGoingBack = <(int, int, List<int>)>[
    (254, 314, red),
    (314, 374, green),
  ];

  /// A grid of [row], 60 × 10 at (10, 20) — [long] across and [at] along
  /// where those are named, of none where it is null —,
  /// [content] across inside a scroll driven by [scroll]: a viewport
  /// [viewport] across, 20 in from the view's left edge, so what is shown
  /// stands where the viewport's clip puts it, not the view's. The row is
  /// drawn within [clip] where there is one, its slot keyed [slot] — under a
  /// padding of none where it is [padded], another parent with the
  /// constraints it had — and [second], where there is one, 20 below it.
  Widget aGrid(
    _Row? row, {
    ScrollController? scroll,
    TimelineGridScreenClip? clip,
    Key? slot,
    bool padded = false,
    double viewport = 100,
    double content = 400,
    double left = 20,
    double top = 20,
    double long = 60,
    double at = 10,
    Axis axis = Axis.horizontal,
    bool slivers = false,
    _Row? second,
  }) {
    final slotted = TimelineGridScreenSlot(
      key: slot,
      clip: clip,
      child: CustomPaint(painter: row),
    );
    // A scroll of slivers — the timeline's — takes a step into where its
    // content stands as it lays it out; a single child's, at once.
    Widget scrolling(Widget content) => slivers
        ? CustomScrollView(
            controller: scroll,
            scrollDirection: axis,
            slivers: [SliverToBoxAdapter(child: content)],
          )
        : SingleChildScrollView(
            controller: scroll,
            scrollDirection: axis,
            child: content,
          );
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: EdgeInsets.only(left: left),
          child: sizedAlong(
            axis,
            along: viewport,
            across: 100,
            child: scrolling(
              sizedAlong(
                axis,
                along: content,
                across: 100,
                child: TimelineGridScreenHost(
                  child: Stack(
                    children: [
                      if (row != null)
                        Positioned(
                          left: at,
                          top: top,
                          width: long,
                          height: 10,
                          child: padded
                              ? Padding(
                                  padding: EdgeInsets.zero,
                                  child: slotted,
                                )
                              : slotted,
                        ),
                      if (second != null)
                        Positioned(
                          left: at,
                          top: top + 20,
                          width: long,
                          height: 10,
                          child: TimelineGridScreenSlot(
                            child: CustomPaint(painter: second),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// A grid as big as the view, of [row] 60 × 10, 20 in from the view's
  /// right edge and 20 down — or 20 up from its bottom, where [low]
  /// — past the edge of a screen the view outgrew.
  Widget aGridAtTheRight(_Row row, {bool low = false}) => Directionality(
    textDirection: TextDirection.ltr,
    child: TimelineGridScreenHost(
      child: Stack(
        children: [
          Positioned(
            right: 20,
            top: low ? null : 20,
            bottom: low ? 20 : null,
            width: 60,
            height: 10,
            child: TimelineGridScreenSlot(child: CustomPaint(painter: row)),
          ),
        ],
      ),
    ),
  );

  // The faces a tile's words are set in are read as the first screen
  // opens, beside the passes' compile: a word the engine sets waits for
  // them once a process (`TimelineGridTileStore.tileFor`), and by the
  // first row that lays they are there
  // (a-grid-row-paints-its-cells-on-a-canvas-beside-its-tiles-Q3 · Q4).
  // ⚠️The first test of the file: no row here sets a word, so nothing but
  // a screen's opening reads them — none read yet, as a launch finds them.
  testWidgets('the first screen there is to lay on reads the faces its '
      'tiles\' words are set in', (tester) async {
    aSmallView(tester);
    EngineFaces.debugForget();
    expect(EngineFaces.areRead, isFalse, reason: '⛔premise: none read yet');
    await tester.pumpWidget(aGrid(_Row(() => tile)));
    await tester.pump();

    expect(asked, [(512, 512)], reason: '⛔premise: its screen is open');
    expect(await settleAsync(tester, () => EngineFaces.areRead), isTrue);
  });

  testWidgets('a row lays its tile where it stands, in device pixels', (
    tester,
  ) async {
    aSmallView(tester);
    final row = _Row(() => tile);
    await tester.pumpWidget(aGrid(row));
    await tester.pump();

    expect(row.laidLast, isTrue);
    expect(surface.fingerprint(), fingerprintBytes(screenOf(laidWhole)));
    final shown = tester.layers.whereType<TextureLayer>().single;
    // In the box's own pixels: it starts at the view's device 40.
    expect(shown.rect, const Rect.fromLTWH(-78, -78, 256, 256));
    // The id the screen presented by: a texture on a surface has 0.
    expect(shown.textureId, 0);
  });

  // 🗣️guide-shots-show-the-timeline-with-no-blocks (유저 2026-11-30:
  // 「대사의 se블록이 비어있는데? 흰색이아니고?」): the guide's pictures
  // showed every block a row laid on its screen with no body. The screen
  // added its texture itself, of which a test shows nothing — not the
  // screen read back, as the canvas's is ([EngineScreenTexture.shownOver]).
  testWidgets('🚨a picture taken of the view shows what its rows lay on the '
      'screen', (tester) async {
    aSmallView(tester);
    // Its screen opened as the run opens every screen: one a test reads
    // back ([shownScreens]).
    debugOpenEngineScreen = opener;
    final view = GlobalKey();
    final row = _Row(() => tile);
    await tester.pumpWidget(
      RepaintBoundary(key: view, child: aGrid(row)),
    );
    await tester.pump();
    // Painted again once the frame up shows what it lays, the row draws
    // none of it itself: the screen has all of it to show.
    row.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
    await tester.pump();
    expect(upIn(tester, row), isTrue, reason: '⛔전제: the frame up shows it');

    final pixels = (await tester.runAsync(() async {
      final image =
          await (view.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!;
    }))!;
    List<int> at(int x, int y) => [
      for (var channel = 0; channel < 4; channel++)
        pixels.getUint8((y * 300 + x) * 4 + channel),
    ];

    // The row stands at the view's (30, 20), 60 × 10: red over its left
    // half, green over its right — two of the picture's pixels a logical
    // one.
    expect(at(80, 50), red);
    expect(at(150, 50), green);
  });

  // ...and the app's own way is the one it had (관제 2026-11-30, the
  // guide's pictures taken again on build 1105 with this alone): in the
  // app the seam makes a texture's layer (`debugLayerOfScreen`, whose
  // value there is the one this file reads), and the screen hands it what
  // it added as itself before — where it stands, its id, no filter, no
  // freeze.
  testWidgets('🚨in the app the screen goes out as the texture its own '
      'layer names — where it stands, by its id', (tester) async {
    aSmallView(tester);
    expect(
      File('lib/src/ui/engine_screen_texture.dart').readAsStringSync(),
      contains('debugLayerOfScreen = TextureLayer.new;'),
      reason: '⛔전제: the app shows a screen by a texture\'s layer',
    );
    final made = <TextureLayer>[];
    final shows = debugLayerOfScreen;
    debugLayerOfScreen =
        ({required rect, required textureId, required filterQuality}) {
          final layer = TextureLayer(
            rect: rect,
            textureId: textureId,
            filterQuality: filterQuality,
          );
          made.add(layer);
          return layer;
        };
    addTearDown(() => debugLayerOfScreen = shows);
    await tester.pumpWidget(aGrid(_Row(() => tile)));
    await tester.pump();

    final screen = tester.layers.whereType<TextureLayer>().single;
    expect(made, isNotEmpty, reason: 'shown through the seam');
    final added = made.last;
    expect(
      (added.rect, added.textureId, added.filterQuality, added.freeze),
      (screen.rect, screen.textureId, screen.filterQuality, screen.freeze),
    );
    expect(screen.rect, const Rect.fromLTWH(-78, -78, 256, 256));
  });

  testWidgets('a screen stands under a tick its dock draws live', (
    tester,
  ) async {
    aSmallView(tester);
    await tester.pumpWidget(aGrid(_Row(() => tile)));
    await tester.pump();

    final shown = tester.layers.whereType<TextureLayer>().single;
    expect(
      shown.parent,
      isA<TickSceneLayer>()
          .having((tick) => tick.alwaysLive, 'alwaysLive', true)
          // The rows painted over it stay over it only where it is told it
          // reaches (a-tick-layer-can-be-made-without-its-box).
          .having(
            (tick) => tick.size,
            'size',
            tester.getSize(find.byType(TimelineGridScreenHost)),
          ),
    );
  });

  testWidgets('a scroll moves the screen with its rows and lays nothing', (
    tester,
  ) async {
    aSmallView(tester);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(aGrid(_Row(() => tile), scroll: scroll));
    await tester.pump();
    final at = tester.layers.whereType<TextureLayer>().single.rect;

    scroll.jumpTo(15);
    await tester.pump();

    // Laid again, the screen would start where the view shows, and the row
    // stand 30 further left on it.
    expect(surface.fingerprint(), fingerprintBytes(screenOf(laidWhole)));
    expect(tester.layers.whereType<TextureLayer>().single.rect, at);
  });

  testWidgets('🚨F-602: a row that moves without painting is laid again '
      'where it went', (tester) async {
    // 유저 11-16: two rows swapped by a drag each showed the other's
    // blocks. A row that only moves keeps its picture — its slot is a
    // repaint boundary — and paints nothing, and the screen kept laying
    // its tiles where it had stood.
    aSmallView(tester);
    final row = _Row(() => tile);
    await tester.pumpWidget(aGrid(row));
    await tester.pump();
    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf(laidWhole)),
      reason: '⛔전제: laid where it stood',
    );
    final paints = row.paints;

    await tester.pumpWidget(aGrid(row, top: 30));
    await tester.pump();

    expect(row.paints, paints, reason: '⛔전제: it moved and did not paint');
    // Ten logical pixels down: twenty of the screen's.
    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf(laidWhole, top: 216, bottom: 236)),
    );
  });

  testWidgets('a scroll past what the screen holds lays it again where the '
      'row went', (tester) async {
    aSmallView(tester);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(aGrid(_Row(() => tile), scroll: scroll, at: 60));
    await tester.pump();

    scroll.jumpTo(85);
    await tester.pump();

    // 170 device pixels left, and what the view shows past where the screen
    // ended: it starts at -38 now, a quarter of its spare behind what is
    // shown, and the row at -10 is its 28.
    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf([(28, 88, red), (88, 148, green)])),
    );

    // Back: what the view shows starts before where that screen now does.
    scroll.jumpTo(0);
    await tester.pump();

    // Three quarters of the spare before it: from -194, the row at 160.
    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf([(354, 414, red), (414, 474, green)])),
    );
  });

  // 🗣️a-block-edge-hover-jumps-its-pictures-near-the-cursor-Q3 (유저
  // 2026-12-04, 「(가) 상한까지만 기다린다」). ↩️Till then a lay waited for no
  // GPU here (the-grid-lay-waits-on-the-ui-thread, 관제 2026-11-12) — and
  // till 2026-11-12, for all of it.
  testWidgets('🚨a scroll past what the screen holds lays it again waiting '
      'for the GPU on the thread that builds the frame — for its bound, and '
      'no longer', (tester) async {
    aSmallView(tester);
    final bounds = <Duration>[];
    debugOpenEngineScreen = (_, width, height) async {
      surface = shownSurfaceOf(width, height);
      surfaces.add(surface);
      return ScreenTexture.debugOnSurface(
        surface,
        done: Future.value,
        doneWithin: (bound) {
          bounds.add(bound);
          return appGpuEngine.doneWithin(bound);
        },
      );
    };
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(aGrid(_Row(() => tile), scroll: scroll));
    await tester.pump();
    await tester.pump();

    final (waits, boundsBefore) = (debugWaitsHere, bounds.length);
    for (final to in [85.0, 0.0]) {
      scroll.jumpTo(to);
      await tester.pump();
      await tester.pump();
    }

    expect(
      bounds.length - boundsBefore,
      2,
      reason: '⛔premise: each scroll was laid',
    );
    expect(debugWaitsHere - waits, 2, reason: 'each lay waited here');
    expect(
      bounds.toSet().single,
      lessThan(const Duration(microseconds: 8333)),
      reason: 'by one bound, under half a frame at 120 Hz',
    );
    expect(surface.fingerprint(), fingerprintBytes(screenOf(laidWholeGoingBack)));
  });

  group('🚨a step the frame up holds waits for no lay (card eight-px-scroll-'
      'sits-on-the-line)', () {
    // Late by the bound always, and up by the frame after.
    final bounds = <Duration>[];
    var lays = 0;
    setUp(() {
      bounds.clear();
      lays = 0;
      debugOpenEngineScreen = (_, width, height) async {
        surface = shownSurfaceOf(width, height);
        surfaces.add(surface);
        return ScreenTexture.debugOnSurface(
          surface,
          done: () {
            lays += 1;
            return Future.value();
          },
          doneWithin: (bound) {
            bounds.add(bound);
            return false;
          },
        );
      };
    });

    Future<(_Row, ScrollController)> aStrip(WidgetTester tester) async {
      aSmallView(tester);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      final row = _Row(() => tile, drawsItself: true);
      await tester.pumpWidget(
        aGrid(row, scroll: scroll, content: 4000, long: 3900),
      );
      for (var frames = 0; frames < 4; frames += 1) {
        await tester.pump();
      }
      expect(upIn(tester, row), isTrue, reason: '⛔premise: the row is up');
      return (row, scroll);
    }

    testWidgets('🎯laid again with room to spare, its frame waits for '
        'nothing and the row draws nothing itself', (tester) async {
      final (row, scroll) = await aStrip(tester);
      final (waited, laid, drawn) = (bounds.length, lays, row.drawnItself);

      // 100 of the 156 device pixels the screen has past what is shown.
      scroll.jumpTo(50);
      await tester.pump();

      expect(lays - laid, 1, reason: '⛔premise: the step was laid');
      expect(bounds.length - waited, 0, reason: 'the frame up had it all');
      expect(row.drawnItself - drawn, 0);
    });

    testWidgets('🎯the room lies ahead of the way it goes: steps longer than '
        'half of it, one a frame, wait for nothing after the first', (
      tester,
    ) async {
      final (row, scroll) = await aStrip(tester);
      for (final (way, from) in [(1, 0.0), (-1, 1000.0)]) {
        scroll.jumpTo(from);
        await tester.pump();
        await tester.pump();
        scroll.jumpTo(from + way * 100);
        await tester.pump();
        await tester.pump();
        final (waited, laid, drawn) = (bounds.length, lays, row.drawnItself);
        for (var step = 2; step <= 6; step += 1) {
          // 200 device pixels of the 312 there are to spare.
          scroll.jumpTo(from + way * 100 * step);
          await tester.pump();
        }
        expect(lays - laid, 5, reason: '⛔premise: each step was laid');
        expect(bounds.length - waited, 0, reason: 'going $way');
        expect(row.drawnItself - drawn, 0, reason: 'going $way');
      }
    });

    testWidgets('🚨and what the view shows in that frame is what it shows '
        'once the lay is up: nothing old, nothing bare — by steps on and '
        'back, small and long', (tester) async {
      aSmallView(tester);
      // Surfaces in turn, as the app's: a lay leaves the one up alone.
      final waited = <Duration>[];
      debugOpenEngineScreen = (_, width, height) async {
        final three = [
          for (var i = 0; i < 3; i++) shownSurfaceOf(width, height),
        ];
        surfaces.addAll(three);
        for (var i = 0; i < 3; i++) {
          shownScreens[i] = three[i];
        }
        return ScreenTexture.debugInTurn(
          {for (var i = 0; i < 3; i++) i: three[i]},
          done: Future.value,
          doneWithin: (bound) {
            waited.add(bound);
            return false;
          },
        );
      };
      addTearDown(
        () => shownScreens.removeWhere((_, shown) => surfaces.contains(shown)),
      );
      final scroll = ScrollController(initialScrollOffset: 1000);
      addTearDown(scroll.dispose);
      final view = GlobalKey();
      // Red and green by turns, 50 each: a step shows.
      final row = _Row(() => tile, parts: 39);
      await tester.pumpWidget(
        RepaintBoundary(
          key: view,
          child: aGrid(row, scroll: scroll, content: 4000, long: 3900),
        ),
      );
      Future<int> shown() async => (await tester.runAsync(() async {
        final image =
            await (view.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final bytes = await image.toByteData();
        image.dispose();
        return fingerprintBytes(bytes!.buffer.asUint8List());
      }))!;
      for (var frames = 0; frames < 4; frames += 1) {
        await tester.pump();
      }

      var waitedForNone = 0;
      var was = await shown();
      for (final step in const [10, 30, 70, 110, 110, -10, -30, -70, -110]) {
        final before = waited.length;
        scroll.jumpTo(scroll.offset + step);
        await tester.pump();
        waitedForNone += waited.length == before ? 1 : 0;
        final now = await shown();
        expect(now, isNot(was), reason: '⛔premise: $step on, it moved');
        for (var frames = 0; frames < 3; frames += 1) {
          await tester.pump();
        }
        expect(now, await shown(), reason: '$step on');
        was = now;
      }
      expect(waitedForNone, greaterThan(5), reason: '⛔premise');
    });

    testWidgets('a step past what the frame up holds waits, as it did', (
      tester,
    ) async {
      final (_, scroll) = await aStrip(tester);
      final waited = bounds.length;

      scroll.jumpTo(100);
      await tester.pump();

      expect(bounds.length - waited, 1);
    });

    testWidgets('🚨a row that lays less than it did is waited for, though it '
        'draws nothing itself: the frame up shows it as it was (H121)', (
      tester,
    ) async {
      final (row, scroll) = await aStrip(tester);
      for (final to in [null, 50.0]) {
        final (waited, drawn) = (bounds.length, row.drawnItself);
        row.layFrom(
          to == null ? null : const Rect.fromLTWH(0, 0, 60, 20),
        );
        if (to != null) {
          scroll.jumpTo(to);
        }
        await tester.pump();
        expect(bounds.length - waited, 1, reason: 'scrolled to $to');
        if (to == null) {
          expect(row.drawnItself - drawn, 0, reason: '⛔premise');
        }
        await tester.pump();
      }
    });

    testWidgets('🎯a row painted again that lays what it laid, where it did, '
        'has the screen laid no more: a step of a value carried on the '
        'canvas paints the rows it changes nothing on', (tester) async {
      final (row, _) = await aStrip(tester);
      final (waited, laid, drawn) = (bounds.length, lays, row.drawnItself);
      final paints = row.paints;

      for (var step = 1; step <= 3; step += 1) {
        row.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
        await tester.pump();
        expect(row.paints - paints, step, reason: 'LIVENESS: painted');
      }

      expect(lays - laid, 0);
      expect(bounds.length - waited, 0, reason: 'none is waited for');
      expect(row.drawnItself - drawn, 0, reason: 'the frame up shows it');
    });

    for (final (what, change) in <(String, void Function(_Row row))>[
      (
        'another part of its tile',
        (row) => row.layFrom(const Rect.fromLTWH(0, 0, 60, 20)),
      ),
      (
        'its tile elsewhere along it',
        (row) => row
          ..inset = 10
          ..layFrom(const Rect.fromLTWH(0, 0, 120, 20)),
      ),
      ('nothing', (row) => row.layFrom(null)),
    ]) {
      testWidgets('...and one that lays $what has it laid, once', (
        tester,
      ) async {
        final (row, _) = await aStrip(tester);
        final laid = lays;

        change(row);
        for (var frames = 0; frames < 4; frames += 1) {
          await tester.pump();
        }

        expect(lays - laid, 1);
        expect(upIn(tester, row), isTrue);
      });
    }
  });

  testWidgets('🚨a scroll past what the screen holds while its frame is on '
      'the GPU shows the one up where it was laid — and lays where the row '
      'went once that one is up', (tester) async {
    aSmallView(tester);
    // The GPU finishes at once, till the test holds it.
    var holding = false;
    final gates = <Completer<GpuWaited?>>[];
    debugOpenEngineScreen = (_, width, height) async {
      surface = shownSurfaceOf(width, height);
      surfaces.add(surface);
      return ScreenTexture.debugOnSurface(
        surface,
        done: () {
          if (!holding) {
            return Future.value();
          }
          gates.add(Completer<GpuWaited?>());
          return gates.last.future;
        },
      );
    };
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(aGrid(_Row(() => tile), scroll: scroll));
    await tester.pump();
    // Up once the GPU has finished it: shown by the frame after.
    await tester.pump();
    Rect shown() => tester.layers.whereType<TextureLayer>().single.rect;
    final atFirst = shown();
    holding = true;

    scroll.jumpTo(85);
    await tester.pump();
    expect(gates, hasLength(1), reason: '⛔premise: laid where the row went');
    expect(shown(), atFirst, reason: 'the frame up, where it was laid');

    scroll.jumpTo(0);
    await tester.pump();
    expect(gates, hasLength(1), reason: 'one frame on the GPU at a time');

    gates.last.complete();
    await tester.pump();
    await tester.pump();
    expect(gates, hasLength(2), reason: 'laid again where the row went last');
    final atScrolled = shown();
    expect(atScrolled, isNot(atFirst), reason: 'the frame up, where laid');

    gates.last.complete();
    await tester.pump();
    await tester.pump();
    expect(gates, hasLength(2), reason: 'a frame put up laid another');
    expect(
      shown(),
      atFirst.shift(const Offset(-39, 0)),
      reason: 'the newest, where it was laid: its spare the way back',
    );
    expect(surface.fingerprint(), fingerprintBytes(screenOf(laidWholeGoingBack)));
  });

  testWidgets('🚨what a row comes to lay, and stops drawing, is on the frame '
      'up — or the row draws it as well, till a frame up shows it (card '
      'a-fast-vertical-timeline-scroll-paints-row-pictures-a-notch-behind-'
      'their-labels)', (tester) async {
    aSmallView(tester);
    // The GPU finishes at once, till the test holds it.
    var holding = false;
    final gates = <Completer<GpuWaited?>>[];
    debugOpenEngineScreen = (_, width, height) async {
      surface = shownSurfaceOf(width, height);
      surfaces.add(surface);
      return ScreenTexture.debugOnSurface(
        surface,
        done: () {
          if (!holding) {
            return Future.value();
          }
          gates.add(Completer<GpuWaited?>());
          return gates.last.future;
        },
      );
    };
    // A row with nothing laid yet — its tile being rastered, its cells
    // drawn by itself.
    final row = _Row(() => tile)..layFrom(null);
    await tester.pumpWidget(aGrid(row));
    await tester.pump();
    await tester.pump();
    expect(row.laidLast, isTrue, reason: '⛔premise: the row lays here');
    holding = true;

    row.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
    await tester.pump();
    expect(gates, hasLength(1), reason: '⛔premise: its lay is on the GPU');
    expect(
      row.answers.last,
      isFalse,
      reason: '🚨the frame up was laid before the tile — the row draws it too',
    );

    gates.last.complete();
    await tester.pump();
    await tester.pump();
    expect(
      upIn(tester, row),
      isTrue,
      reason: 'the frame up shows it now, and the row was asked again',
    );
  });

  // 🗣️a-block-edge-hover-jumps-its-pictures-near-the-cursor (H121, 유저
  // 2026-12-03: 「블록 엣지에 호버할때 해당 블록에서 커서랑 가까운 일부 그림이
  // 1프레임정도 위치가 튀엇다가 돌아와」): the frame a hover laid a block's
  // span anew in showed the row's own drawing of it — Flutter's, not the
  // engine's — till the GPU finished the lay. Q3 「(가) 상한까지만
  // 기다린다」 (2026-12-04).
  group('🚨a lay the GPU finishes within its bound is up in the frame that '
      'laid it (H121-Q3)', () {
    const blue = [0, 0, 255, 255];
    // The GPU done within the bound where [within] says, else finishing at
    // once — then, once [holding], each lay on a gate of its own.
    var within = false;
    var holding = false;
    final gates = <Completer<GpuWaited?>>[];
    final bounds = <Duration>[];
    setUp(() {
      (within, holding) = (false, false);
      gates.clear();
      bounds.clear();
      debugOpenEngineScreen = (_, width, height) async {
        surface = shownSurfaceOf(width, height);
        surfaces.add(surface);
        final texture = ScreenTexture.debugOnSurface(
          surface,
          done: () {
            if (!holding) {
              return Future.value();
            }
            gates.add(Completer<GpuWaited?>());
            return gates.last.future;
          },
          doneWithin: (bound) {
            bounds.add(bound);
            return within;
          },
        );
        // Read back as a picture of the view is taken
        // ([screenDrawnAsAPicture]).
        shownScreens[texture.textureId.value] = surface;
        return texture;
      };
    });
    tearDown(
      () => shownScreens.removeWhere((_, shown) => surfaces.contains(shown)),
    );

    /// A row that draws itself blue over all of it where its lay is not
    /// up, in a view keyed by the key answered — laying here, nothing laid
    /// yet — and the GPU held.
    Future<(_Row, GlobalKey)> aRowThatLays(WidgetTester tester) async {
      aSmallView(tester);
      final view = GlobalKey();
      final row = _Row(() => tile, drawsItself: true)..layFrom(null);
      await tester.pumpWidget(RepaintBoundary(key: view, child: aGrid(row)));
      await tester.pump();
      await tester.pump();
      expect(row.laidLast, isTrue, reason: '⛔premise: the row lays here');
      holding = true;
      return (row, view);
    }

    /// What a picture taken of [view] shows at the row's left half and its
    /// right, two of its pixels a logical one.
    Future<List<List<int>>> shownAtTheRow(
      WidgetTester tester,
      GlobalKey view,
    ) async {
      final pixels = (await tester.runAsync(() async {
        final image =
            await (view.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary)
                .toImage(pixelRatio: 2);
        final bytes = await image.toByteData();
        image.dispose();
        return bytes!;
      }))!;
      return [
        for (final (x, y) in [(80, 50), (150, 50)])
          [
            for (var channel = 0; channel < 4; channel++)
              pixels.getUint8((y * 300 + x) * 4 + channel),
          ],
      ];
    }

    Path? shownOnly(WidgetTester tester) =>
        TimelineGridScreenHost.debugShownOnly(
          tester.layers.whereType<TextureLayer>().single,
        );

    testWidgets('🚨and the view shows that frame — none of what the row, '
        'painted before the lay, drew itself of it', (tester) async {
      final (row, view) = await aRowThatLays(tester);
      within = true;

      row.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
      await tester.pump();

      expect(bounds, isNotEmpty, reason: '⛔premise: the lay waited, bounded');
      expect(
        row.answers.last,
        isFalse,
        reason: '⛔premise: painted before the lay, it drew it itself',
      );
      expect(gates, isEmpty, reason: 'up in its paint: none to go up later');
      expect(shownOnly(tester), isNull, reason: 'the frame up, whole');
      expect(
        await shownAtTheRow(tester, view),
        [red, green],
        reason: 'the frame up — not what the row drew itself',
      );
      // 🗣️F-658 (유저 2026-12-08, 「콘티패널 줌 … 극한으로 성능 좋게」): a
      // zoom step lays every span anew, and its lay is up within the bound
      // nearly always.
      expect(
        row.drawnItself,
        0,
        reason: '🚨what no scene shows is never drawn',
      );

      final (paints, lays) = (row.paints, bounds.length);
      await tester.pump();
      expect(
        TimelineGridScreenSlot.debugShowsWhatItDrewItself(
          tester.renderObject(find.byType(TimelineGridScreenSlot)),
        ),
        isFalse,
        reason: 'after it, what it drew itself is let go of',
      );
      expect(
        (row.paints, bounds.length),
        (paints, lays),
        reason: 'kept as the frame up shows it: asked nothing, laid nothing',
      );
      expect(await shownAtTheRow(tester, view), [red, green]);
    });

    testWidgets('past it the row draws it itself till the frame up shows it, '
        'as it did', (tester) async {
      final (row, view) = await aRowThatLays(tester);

      row.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
      await tester.pump();

      expect(bounds, isNotEmpty, reason: '⛔premise: the lay waited, bounded');
      expect(gates, hasLength(1), reason: 'up once the GPU has finished it');
      expect(row.answers.last, isFalse, reason: 'it draws it itself');
      expect(shownOnly(tester), isNotNull, reason: 'the frame up cut under it');
      expect(
        await shownAtTheRow(tester, view),
        [blue, blue],
        reason: 'what the row drew itself',
      );
      expect(
        row.drawnItself,
        1,
        reason: 'drawn once, as the scene first showed it, and kept',
      );
      final (paints, lays) = (row.paints, bounds.length);

      gates.last.complete();
      await tester.pump();
      await tester.pump();
      expect(upIn(tester, row), isTrue, reason: 'the frame up shows it now');
      expect(
        (row.paints, bounds.length),
        (paints, lays),
        reason: 'kept as the frame up shows it: asked nothing, laid nothing',
      );
      expect(shownOnly(tester), isNull, reason: 'the frame up, whole');
      expect(await shownAtTheRow(tester, view), [red, green]);
    });

    // A row whose own lay was not drawn stands drawing itself with none on
    // the GPU to say it is up: the lay it is up by is another row's.
    testWidgets('🚨what a row drew itself stands in the scene handed over '
        'once, and is out of the very one another row\'s lay comes up in, '
        'holding it too', (tester) async {
      aSmallView(tester);
      debugOpenEngineScreen = (_, width, height) async {
        final each = [
          for (var i = 0; i < 3; i += 1) shownSurfaceOf(width, height),
        ];
        // The second lay finds its surface gone.
        each[1].free();
        surfaces.addAll([each.first, surface = each.last]);
        return ScreenTexture.debugInTurn(
          {for (final (index, one) in each.indexed) index: one},
          done: Future.value,
          doneWithin: (_) => true,
        );
      };
      final row = _Row(
        () => tile,
        drawsItself: true,
        changed: ValueNotifier(0),
      )..layFrom(null);
      final other = _Row(() => tile, changed: ValueNotifier(0))..layFrom(null);
      await tester.pumpWidget(aGrid(row, second: other));
      await tester.pump();
      await tester.pump();
      row.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
      await tester.pump();
      expect(
        tester.takeException(),
        isStateError,
        reason: '⛔premise: its lay was not drawn',
      );
      final drawn = tester.layers.whereType<OpacityLayer>().singleWhere(
        (layer) => layer.alpha == 255,
      );
      expect(drawn.engineLayer, isNotNull, reason: '⛔premise: in the scene');
      expect(
        layersAddedAgain(tester),
        isEmpty,
        reason: 'it stands: handed over in no frame after the one it came in',
      );

      other.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
      // Asked before the rows see the frame up, which lets go of it.
      ({bool stands, bool inTheScene})? asked;
      tester.binding.addPostFrameCallback(
        (_) => asked = (
          stands: drawn.attached,
          inTheScene: drawn.engineLayer != null,
        ),
      );
      await tester.pump();
      expect(asked, (stands: true, inTheScene: false));
    });
  });

  // 🗣️Card a-zoom-in-frame-lays-a-rows-cells-off-its-end-line (검증/서피스
  // 11-24, S5_BA's cut 352): an Alt+wheel step in on the timeline, and for
  // a frame a row's cells stood as wide as before the step, from where the
  // step scrolled the axis to — some 170 px short of the end line. The step
  // laid its spans anew under the names they had — their frames — and the
  // row took the frame up, laid before the step at the width before it, as
  // showing them; it went up at the box's place, which the scroll had
  // moved.
  group('🚨a row that lays something else than it laid draws it itself '
      'till a frame up shows it (card a-zoom-in-frame-lays-a-rows-cells-off-'
      'its-end-line)', () {
    /// The GPU, finishing at once till the test holds it: then each lay
    /// waits on a gate of its own.
    ({List<Completer<GpuWaited?>> gates, void Function() hold}) aHeldGpu() {
      var holding = false;
      final gates = <Completer<GpuWaited?>>[];
      debugOpenEngineScreen = (_, width, height) async {
        surface = shownSurfaceOf(width, height);
        surfaces.add(surface);
        return ScreenTexture.debugOnSurface(
          surface,
          done: () {
            if (!holding) {
              return Future.value();
            }
            gates.add(Completer<GpuWaited?>());
            return gates.last.future;
          },
        );
      };
      return (gates: gates, hold: () => holding = true);
    }

    for (final (what, change) in <(
      String,
      Future<void> Function(
        WidgetTester tester,
        _Row row,
        void Function(TimelineGridTilePicture) bake,
      ),
    )>[
      (
        'its tile stretched along the row — a zoom step\'s',
        (tester, row, _) => tester.pumpWidget(aGrid(row, long: 90)),
      ),
      (
        'another part of its tile — a span a zoom step cut otherwise',
        (tester, row, _) async =>
            row.layFrom(const Rect.fromLTWH(0, 0, 60, 20)),
      ),
      (
        'another tile — a span an edit baked anew',
        (tester, row, bake) async {
          bake(bakedAnew);
          row.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
        },
      ),
    ]) {
      testWidgets(what, (tester) async {
        aSmallView(tester);
        final gpu = aHeldGpu();
        var laid = tile;
        final row = _Row(() => laid);
        await tester.pumpWidget(aGrid(row));
        await tester.pump();
        await tester.pump();
        expect(
          upIn(tester, row),
          isTrue,
          reason: '⛔premise: the frame up shows what the row lays',
        );
        final paints = row.paints;
        gpu.hold();

        await change(tester, row, (baked) => laid = baked);
        await tester.pump();
        expect(row.paints, greaterThan(paints), reason: 'LIVENESS: painted');
        expect(gpu.gates, isNotEmpty, reason: '⛔premise: its lay is held');
        expect(
          row.answers.last,
          isFalse,
          reason: '🚨the frame up shows what the row laid before — it draws '
              'what it lays now itself',
        );

        for (final gate in [...gpu.gates]) {
          gate.complete();
        }
        await tester.pump();
        await tester.pump();
        expect(upIn(tester, row), isTrue, reason: 'the frame up shows it now');
      });
    }

    // What a scroll of the timeline does as it crosses into another window
    // of frames: the row's box stands elsewhere, and its cells where they
    // stood (`TimelineFrameGeometry.windowedAt`). Taken as something else,
    // every crossing would draw the row's cells as well, a frame of them.
    testWidgets('and one laid out elsewhere that lays the same where it laid '
        'it on the screen\'s box — a window of frames moved — draws '
        'nothing itself', (tester) async {
      aSmallView(tester);
      final gpu = aHeldGpu();
      final row = _Row(() => tile);
      await tester.pumpWidget(aGrid(row, at: 0.3));
      await tester.pump();
      await tester.pump();
      expect(upIn(tester, row), isTrue, reason: '⛔premise: shown');
      final paints = row.paints;
      gpu.hold();

      // At 0.1 now, laying 0.2 in, to where it ended: on the box, from 0.3
      // to 60.3 as before — but for a float, as a window's origin taken off
      // and added back lands (0.1 + 0.2 is not 0.3).
      row.inset = 0.2;
      await tester.pumpWidget(aGrid(row, at: 0.1, long: 60.2));
      expect(0.1 + 0.2, isNot(0.3), reason: '⛔premise: a float apart');
      expect(row.paints, paints + 1, reason: 'LIVENESS: laid out, painted');
      expect(
        upIn(tester, row),
        isTrue,
        reason: 'the frame up shows what it lays, where it lays it',
      );
    });
  });

  for (final slivers in [false, true]) {
  testWidgets('🚨a row a scroll brings past where the frame up was laid draws '
      'itself in that frame, though it laid long before — and stops once a '
      'frame up holds it (card a-fast-vertical-timeline-scroll-paints-row-'
      'pictures-a-notch-behind-their-labels ⓐ) — in a scroll of '
      '${slivers ? 'slivers' : 'one child'}', (tester) async {
    // 검증 11-26 22:52: a step of the wheel, and the row it brought in at
    // the edge stood without its blocks for a frame, cut where the frame up
    // ended. It had laid while out of the view — on no screen's pixels, the
    // screen holding only what the view shows and its room — and, scrolled
    // in, painted nothing, so it went on answering that the frame up showed
    // it.
    aSmallView(tester);
    var holding = false;
    final gates = <Completer<GpuWaited?>>[];
    debugOpenEngineScreen = (_, width, height) async {
      surface = shownSurfaceOf(width, height);
      surfaces.add(surface);
      return ScreenTexture.debugOnSurface(
        surface,
        done: () {
          if (!holding) {
            return Future.value();
          }
          gates.add(Completer<GpuWaited?>());
          return gates.last.future;
        },
      );
    };
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    // 250 down a viewport 100 tall: past the screen's room below it.
    final row = _Row(() => tile);
    await tester.pumpWidget(
      aGrid(
        row,
        scroll: scroll,
        axis: Axis.vertical,
        top: 250,
        slivers: slivers,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(
      upIn(tester, row),
      isTrue,
      reason: '⛔premise: laid out of the view, the row takes itself as up',
    );
    final paints = row.paints;
    holding = true;

    scroll.jumpTo(200);
    await tester.pump();
    expect(gates, hasLength(1), reason: '⛔premise: laid again, on the GPU');
    expect(row.paints, paints + 1, reason: 'asked again in that frame');
    expect(row.answers.last, isFalse, reason: 'the frame up has it not');

    gates.last.complete();
    await tester.pump();
    await tester.pump();
    expect(upIn(tester, row), isTrue, reason: 'the frame up holds it now');
  });

  testWidgets('🚨the frame up is not shown under a row that draws itself — '
      'one it holds in part (card a-fast-vertical-timeline-scroll-paints-'
      'row-pictures-a-notch-behind-their-labels, t15) — in a scroll of '
      '${slivers ? 'slivers' : 'one child'}', (tester) async {
    // 검증 t15 at 0.9, measured: a row the frame up held in part drew
    // itself whole over the frame up's picture of it, and the pixels its
    // shapes cover in part were laid twice — up to 12/255 at its slanted
    // edges, its corners and its foot.
    aSmallView(tester);
    var holding = false;
    final gates = <Completer<GpuWaited?>>[];
    debugOpenEngineScreen = (_, width, height) async {
      surface = shownSurfaceOf(width, height);
      surfaces.add(surface);
      return ScreenTexture.debugOnSurface(
        surface,
        done: () {
          if (!holding) {
            return Future.value();
          }
          gates.add(Completer<GpuWaited?>());
          return gates.last.future;
        },
      );
    };
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    // 170 down: across the bottom edge of the frame up, laid to 178.
    final row = _Row(() => tile);
    await tester.pumpWidget(
      aGrid(
        row,
        scroll: scroll,
        axis: Axis.vertical,
        top: 170,
        slivers: slivers,
      ),
    );
    await tester.pump();
    await tester.pump();
    final whole = tester.layers.whereType<TextureLayer>().single;
    expect(whole.rect.bottom, 178, reason: '⛔premise: holds it in part');
    expect(TimelineGridScreenHost.debugShownOnly(whole), isNull);
    holding = true;

    scroll.jumpTo(90);
    await tester.pump();
    expect(row.answers.last, isFalse, reason: '⛔premise: it draws itself');
    final up = tester.layers.whereType<TextureLayer>().single;
    expect(up.rect.bottom, 178, reason: '⛔premise: the frame up as it was');
    final only = TimelineGridScreenHost.debugShownOnly(up);
    expect(only, isNotNull, reason: 'cut out where the row draws');
    expect(only!.contains(const Offset(40, 174)), isFalse, reason: 'its row');
    expect(only.contains(const Offset(40, 120)), isTrue, reason: 'the rest');

    gates.last.complete();
    await tester.pump();
    await tester.pump();
    expect(upIn(tester, row), isTrue, reason: '⛔premise: up now');
    expect(
      TimelineGridScreenHost.debugShownOnly(
        tester.layers.whereType<TextureLayer>().single,
      ),
      isNull,
      reason: 'no row draws itself: the frame up whole',
    );
  });

  testWidgets('🚨a row draws itself where the frame up lacks it, and nowhere '
      'else: a step past the screen\'s room brings in a strip, and the rest '
      'is up (card eight-px-scroll-sits-on-the-line) — in a scroll of '
      '${slivers ? 'slivers' : 'one child'}', (tester) async {
    // 🔬12-27: a wheel over 24 rows at 8 px a frame, the GPU past its bound
    // — every row drew every span in the view again for the strip a step
    // brought in, over half of the frame's build.
    aSmallView(tester);
    var holding = false;
    final gates = <Completer<GpuWaited?>>[];
    debugOpenEngineScreen = (_, width, height) async {
      surface = shownSurfaceOf(width, height);
      surfaces.add(surface);
      return ScreenTexture.debugOnSurface(
        surface,
        done: () {
          if (!holding) {
            return Future.value();
          }
          gates.add(Completer<GpuWaited?>());
          return gates.last.future;
        },
      );
    };
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    // Five spans of 60.2 from 10 on, under a viewport 100 across: the
    // third starts at 130.4, eight tenths into a pixel of the view's.
    final row = _Row(() => tile, parts: 5);
    await tester.pumpWidget(
      aGrid(row, scroll: scroll, long: 301, slivers: slivers),
    );
    await tester.pump();
    await tester.pump();
    expect(upIn(tester, row), isTrue, reason: '⛔premise: all of it up');
    final laid = tester.layers.whereType<TextureLayer>().single.rect;
    expect(laid.right, 178, reason: '⛔premise: ends in the third span');
    holding = true;
    row.answers.clear();

    scroll.jumpTo(120);
    await tester.pump();
    expect(gates, hasLength(1), reason: '⛔premise: laid again, on the GPU');
    expect(
      row.answers,
      [true, true, false, false, true],
      reason: '120 to 220 shows: the second span is on the frame up, the '
          'third in part, the fourth not, and the others are not seen',
    );
    final only = TimelineGridScreenHost.debugShownOnly(
      tester.layers.whereType<TextureLayer>().single,
    );
    expect(only, isNotNull, reason: 'cut out under the span it draws');
    expect(only!.contains(const Offset(125, 25)), isTrue, reason: 'up');
    expect(only.contains(const Offset(150, 25)), isFalse, reason: 'drawn');
    expect(
      [for (final x in [130.45, 130.55]) only.contains(Offset(x, 25))],
      [true, false],
      reason: 'cut on the pixel the row cuts itself on',
    );

    gates.last.complete();
    await tester.pump();
    await tester.pump();
    expect(upIn(tester, row), isTrue, reason: 'the frame up holds it now');
  });

  testWidgets('🚨a row a scroll back brings in, held by the frame up as the '
      'scroll came, draws itself in that frame once a frame laid further on '
      'goes up before it (card a-fast-vertical-timeline-scroll-paints-row-'
      'pictures-a-notch-behind-their-labels ⓐ again) — in a scroll of '
      '${slivers ? 'slivers' : 'one child'}', (tester) async {
    // 검증 11-27 00:04, at 1.5: the first step back up after steps down, and
    // the row it brought in at the top stood cut for a frame where the frame
    // up began. The frame up as the step came — laid higher, before the
    // steps down — held it; the one laid at the last step down went up
    // between the step and its frame, and holds it not.
    aSmallView(tester);
    var holding = false;
    final gates = <Completer<GpuWaited?>>[];
    debugOpenEngineScreen = (_, width, height) async {
      surface = shownSurfaceOf(width, height);
      surfaces.add(surface);
      return ScreenTexture.debugOnSurface(
        surface,
        done: () {
          if (!holding) {
            return Future.value();
          }
          gates.add(Completer<GpuWaited?>());
          return gates.last.future;
        },
      );
    };
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    // 30 down a viewport 100 tall: in the view, and on the frame up.
    final row = _Row(() => tile);
    await tester.pumpWidget(
      aGrid(
        row,
        scroll: scroll,
        axis: Axis.vertical,
        top: 30,
        slivers: slivers,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(upIn(tester, row), isTrue, reason: '⛔premise: on the frame up');
    holding = true;

    // A step down past what the frame up has room for: laid again lower,
    // the GPU still at it.
    scroll.jumpTo(150);
    await tester.pump();
    expect(gates, hasLength(1), reason: '⛔premise: laid again, on the GPU');
    final paints = row.paints;

    // Back up, the frame up as the step comes laid higher: the row is on it.
    // The GPU finishes the one laid lower before the step's frame.
    scroll.jumpTo(0);
    gates.first.complete();
    await tester.pump();
    final up = tester.layers.whereType<TextureLayer>().single.rect;
    expect(up.top, greaterThan(40), reason: '⛔premise: up, laid lower');
    expect(row.paints, paints + 1, reason: 'asked again in that frame');
    expect(row.answers.last, isFalse, reason: 'the frame up has it not');
  });
  }

  for (final axis in Axis.values) {
    testWidgets('🚨a scroll ${axis.name} and back, a step a frame, has what '
        'the view shows on the frame up in every frame, the GPU a frame '
        'behind (card the-left-edge-of-the-rows-blinks-for-a-frame-as-a-'
        'scroll-rewinds)', (tester) async {
      // 검증 11-25: rewinding the timeline, the left 3 px of the rows were
      // blank for a frame, nearly every time. The screen was laid again
      // only once what the view shows had left where it was laid — so the
      // frame up, laid before, had not got what was past it.
      aSmallView(tester);
      final gates = <Completer<GpuWaited?>>[];
      debugOpenEngineScreen = (_, width, height) async {
        surface = shownSurfaceOf(width, height);
        surfaces.add(surface);
        return ScreenTexture.debugOnSurface(
          surface,
          done: () {
            gates.add(Completer<GpuWaited?>());
            return gates.last.future;
          },
        );
      };
      Future<void> theGpuFinishes() async {
        for (final gate in gates) {
          if (!gate.isCompleted) {
            gate.complete();
          }
        }
        await tester.pump(Duration.zero);
      }

      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        aGrid(_Row(() => tile), scroll: scroll, axis: axis),
      );
      await tester.pump();
      await theGpuFinishes();
      await tester.pump();
      final lays = gates.length;

      final steps = [
        for (var to = 10.0; to <= 300; to += 10) to,
        for (var to = 290.0; to >= 0; to -= 10) to,
      ];
      final bare = <double>[];
      for (final to in steps) {
        scroll.jumpTo(to);
        await tester.pump();
        final up = tester.layers.whereType<TextureLayer>().single.rect;
        // What the view shows of the box, in its own pixels: the viewport's
        // 100 along, from the scroll, and all of it across.
        final (from, end) = axis == Axis.horizontal
            ? (up.left, up.right)
            : (up.top, up.bottom);
        if (from > to || end < to + 100) {
          bare.add(to);
        }
        await theGpuFinishes();
      }

      expect(gates.length - lays, greaterThan(1), reason: '⛔premise: laid');
      expect(bare, isEmpty, reason: 'the frame up had not what was shown');
    });
  }

  testWidgets('a scroll down past what the screen holds lays it again, and '
      'back up', (tester) async {
    aSmallView(tester);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      aGrid(_Row(() => tile), scroll: scroll, axis: Axis.vertical, top: 60),
    );
    await tester.pump();
    expect(asked, [(512, 512)], reason: '⛔premise');

    scroll.jumpTo(85);
    await tester.pump();

    // 170 device pixels up: the row at -50 is the screen's 28.
    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf(laidWhole, top: 28, bottom: 48)),
    );

    scroll.jumpTo(0);
    await tester.pump();

    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf(laidWhole, top: 354, bottom: 374)),
    );
  });

  testWidgets('a box out of the view lays nothing', (tester) async {
    aSmallView(tester);
    final row = _Row(() => tile);
    await tester.pumpWidget(aGrid(row));
    await tester.pump();

    // A mark no lay would leave: laid again, the screen would come up clear.
    final lay = GpuGridLay(appGpuEngineOpen.value!);
    addTearDown(lay.free);
    lay.lay(surface, (0, 0, 512, 512), [
      (picture: tile.picture, from: (0, 0, 120, 20), onto: (0, 0, 120, 20)),
    ]);
    final marked = surface.fingerprint();

    await tester.pumpWidget(aGrid(row, left: 200));
    await tester.pump();

    expect(surface.fingerprint(), marked);
  });

  testWidgets('a box never in the view opens no screen', (tester) async {
    aSmallView(tester);
    await tester.pumpWidget(aGrid(_Row(() => tile), left: 200));
    await tester.pump();
    await tester.pump();

    expect(asked, isEmpty);
  });

  // 512 × (1 / 1.9) × 1.9 is 511.99999999999994: a screen standing exactly
  // on what it shows would, off by that last bit, be laid again every frame.
  testWidgets('a frame that moved nothing lays nothing, whatever the last '
      'bit of the ratio', (tester) async {
    tester.view
      ..physicalSize = const Size(512, 512)
      ..devicePixelRatio = 1.9;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(aGridAtTheRight(_Row(() => tile)));
    await tester.pump();
    expect(asked, [(512, 512)], reason: 'no step more for the last bit');
    final laid = surface.fingerprint();

    final lay = GpuGridLay(appGpuEngineOpen.value!);
    addTearDown(lay.free);
    lay.lay(surface, (0, 0, 512, 512), const []);
    final wiped = surface.fingerprint();
    expect(wiped, isNot(laid), reason: '⛔premise: wiped by hand');

    tester.binding.scheduleForcedFrame();
    await tester.pump();

    expect(surface.fingerprint(), wiped);
  });

  testWidgets('what a row lays in a paint is shown in that frame', (
    tester,
  ) async {
    aSmallView(tester);
    final row = _Row(() => tile);
    await tester.pumpWidget(aGrid(row));
    await tester.pump();

    // The green half alone, over the whole row.
    row.layFrom(const Rect.fromLTWH(60, 0, 60, 20));
    await tester.pump();

    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf([(176, 296, green)])),
    );
  });

  testWidgets('a row that comes is shown in the frame it comes in', (
    tester,
  ) async {
    aSmallView(tester);
    await tester.pumpWidget(aGrid(_Row(() => tile)));
    await tester.pump();
    await tester.pumpWidget(aGrid(null));
    await tester.pump();
    expect(surface.fingerprint(), fingerprintBytes(screenOf([])));

    await tester.pumpWidget(aGrid(_Row(() => tile)));

    expect(surface.fingerprint(), fingerprintBytes(screenOf(laidWhole)));
  });

  testWidgets('a tile its store lets go of lives while a row lays it', (
    tester,
  ) async {
    aSmallView(tester);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final row = _Row(() => letGoOf);
    await tester.pumpWidget(aGrid(row, scroll: scroll, at: 60));
    await tester.pump();
    expect(letGoOf.debugHolds, 2, reason: 'the store and the row');

    letGoOf.letGo();
    scroll.jumpTo(85);
    await tester.pump();

    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf([(28, 88, red), (88, 148, green)])),
    );
    row.layFrom(null);
    await tester.pump();
    expect(letGoOf.debugHolds, 0, reason: 'freed once no row lays it');
  });

  // 🚨A flush waits for no turn of the engine's thread, and one that draws
  // nothing is told after its rows laid what it was to draw (card
  // a-grid-screen-present-blocks-the-ui-thread; 브러시/렌더링 2026-12-08
  // 19:02 ⓒ): a row that laid one of its pictures paints again, to lay
  // what is baked anew — and no other row does.
  testWidgets('a row that laid a picture its flush drew nothing of paints '
      'again, and no other row does', (tester) async {
    aSmallView(tester);
    final batch = appGpuGridKernels.kept.batch;
    final lost = TimelineGridTilePicture(batch.picture(120, 20)!);
    final refused = batch.picture(1, 1)!;
    batch
      ..draw(
        lost.picture,
        (TimelineGridTileOpWriter()..fillRect(
              0,
              0,
              120,
              20,
              timelineGridPackRgba(const Color(0xFFFF0000)),
            ))
            .build(),
      )
      ..draw(refused, Int32List.fromList([99]));
    final row = _Row(() => lost, changed: ValueNotifier(0));
    final other = _Row(() => tile, changed: ValueNotifier(0));
    await tester.pumpWidget(aGrid(row, second: other));
    await tester.pump();
    expect(row.laidLast, isTrue, reason: '⛔premise: it laid the lost one');
    final (rowPaints, otherPaints) = (row.paints, other.paints);

    expect(await settleAsync(tester, () => lost.picture.isLost), isTrue);
    await tester.pump();

    expect(row.paints, greaterThan(rowPaints), reason: 'it laid one');
    expect(other.paints, otherPaints, reason: 'it laid none');
    await tester.runAsync(
      () => expectLater(appGpuEngine.done(), throwsA(isA<GpuRefused>())),
    );
    row.layFrom(null);
    await tester.pump();
    lost.letGo();
    refused.free();
  });

  // 🗣️F-658-Q3 (유저 2026-12-08, 「칸마다 진짜 그림을 빠르게 — 구조로」):
  // what a row asks the grid's batch in its paint goes to the engine as the
  // row has painted, baked while the frame paints on — not with the lay,
  // as the scene is built, where the bake and the lay ran one after the
  // other within the lay's bound.
  testWidgets('🚨what a row asks the engine in its paint is handed over as '
      'the row has painted — before what paints after it', (tester) async {
    aSmallView(tester);
    final batch = appGpuGridKernels.kept.batch;
    final asked = <TimelineGridTilePicture>[];
    var asks = false;
    final changed = ValueNotifier(0);
    final row = _Row(() {
      if (!asks) {
        return tile;
      }
      final picture = batch.picture(120, 20)!;
      batch.draw(
        picture,
        (TimelineGridTileOpWriter()..fillRect(
              0,
              0,
              120,
              20,
              timelineGridPackRgba(const Color(0xFFFF0000)),
            ))
            .build(),
      );
      return (asked..add(TimelineGridTilePicture(picture))).last;
    }, changed: changed);
    final after = _Sees(() => batch.debugFlushes, changed);
    await tester.pumpWidget(
      CustomPaint(foregroundPainter: after, child: aGrid(row)),
    );
    await tester.pump();
    await tester.pump();
    expect(row.laidLast, isTrue, reason: '⛔premise: the row lays here');

    asks = true;
    final flushed = batch.debugFlushes;
    changed.value += 1;
    await tester.pump();

    expect(asked, hasLength(1), reason: '⛔premise: it asked one in its paint');
    expect(
      after.seen.last,
      flushed + 1,
      reason: 'handed over as the row painted, not as the scene is built',
    );
    expect(batch.debugFlushes, flushed + 1, reason: 'and not again at the lay');
    asks = false;
    row.layFrom(null);
    await tester.pump();
    for (final picture in asked) {
      picture.letGo();
    }
  });

  testWidgets('a row that lays nothing leaves nothing shown', (tester) async {
    aSmallView(tester);
    final row = _Row(() => tile);
    await tester.pumpWidget(aGrid(row));
    await tester.pump();
    expect(surface.fingerprint(), isNot(fingerprintBytes(screenOf([]))));

    row.layFrom(null);
    await tester.pump();

    expect(surface.fingerprint(), fingerprintBytes(screenOf([])));
  });

  testWidgets('a row drawn within a clip lays its tile within the clip, '
      'each part of the tile where it stood', (tester) async {
    aSmallView(tester);
    // A quarter of the row at each end: red's first half, green's last.
    final clip = _Rects.of([
      const Rect.fromLTWH(0, 0, 15, 10),
      const Rect.fromLTWH(45, 0, 15, 10),
    ]);
    await tester.pumpWidget(aGrid(_Row(() => tile), clip: clip));
    await tester.pump();

    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf([(176, 206, red), (266, 296, green)])),
    );
  });

  testWidgets('a row built again within another clip lays within that one', (
    tester,
  ) async {
    aSmallView(tester);
    final row = _Row(() => tile);
    await tester.pumpWidget(
      aGrid(row, clip: _Rects.of([const Rect.fromLTWH(0, 0, 30, 10)])),
    );
    await tester.pump();
    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf([(176, 236, red)])),
      reason: '⛔premise: the left half alone',
    );

    await tester.pumpWidget(
      aGrid(row, clip: _Rects.of([const Rect.fromLTWH(30, 0, 30, 10)])),
    );
    await tester.pump();

    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf([(236, 296, green)])),
    );
  });

  testWidgets('a clip that moves by itself lays the row again within it', (
    tester,
  ) async {
    aSmallView(tester);
    final at = ValueNotifier([const Rect.fromLTWH(0, 0, 30, 10)]);
    addTearDown(at.dispose);
    await tester.pumpWidget(aGrid(_Row(() => tile), clip: _Rects(at)));
    await tester.pump();
    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf([(176, 236, red)])),
      reason: '⛔premise: the left half alone',
    );

    at.value = [const Rect.fromLTWH(30, 0, 30, 10)];
    await tester.pump();

    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf([(236, 296, green)])),
    );
  });

  testWidgets('the screen stands under its rows', (tester) async {
    aSmallView(tester);
    await tester.pumpWidget(aGrid(_Row(() => tile)));
    await tester.pump();

    final layers = tester.layers;
    final shown = layers.whereType<TextureLayer>().single;
    final row = tester
        .renderObject(find.byType(TimelineGridScreenSlot))
        .debugLayer!;
    expect(
      layers.indexOf(shown),
      lessThan(layers.indexOf(row)),
      reason: 'a frame shows what comes after over what comes before',
    );
  });

  testWidgets('a row built again within a clip that moves by itself lays '
      'again as that clip moves', (tester) async {
    aSmallView(tester);
    final row = _Row(() => tile);
    await tester.pumpWidget(
      aGrid(row, clip: _Rects.of([const Rect.fromLTWH(0, 0, 60, 10)])),
    );
    await tester.pump();
    final at = ValueNotifier([const Rect.fromLTWH(0, 0, 30, 10)]);
    addTearDown(at.dispose);
    await tester.pumpWidget(aGrid(row, clip: _Rects(at)));
    await tester.pump();
    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf([(176, 236, red)])),
      reason: '⛔premise: the left half alone',
    );

    at.value = [const Rect.fromLTWH(30, 0, 30, 10)];
    await tester.pump();

    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf([(236, 296, green)])),
    );
  });
  testWidgets('a part of the row its clip leaves none of is not laid', (
    tester,
  ) async {
    aSmallView(tester);
    final before = tile.debugHolds;
    // The second rect lies past the row's end.
    await tester.pumpWidget(
      aGrid(
        _Row(() => tile),
        clip: _Rects.of([
          const Rect.fromLTWH(0, 0, 30, 10),
          const Rect.fromLTWH(70, 0, 10, 10),
        ]),
      ),
    );
    await tester.pump();

    expect(tile.debugHolds - before, 1, reason: 'the one part laid');
  });

  testWidgets('before the engine is open a row lays nothing', (tester) async {
    aSmallView(tester);
    final row = _Row(() => tile);
    debugOpenEngineScreen = (_, _, _) => Completer<ScreenTexture>().future;
    await tester.pumpWidget(aGrid(row));
    await tester.pump();

    expect(row.laidLast, isFalse);
    expect(tester.layers.whereType<TextureLayer>(), isEmpty);
  });

  // 🗣️관제 2026-11-10 18:14 (gpu-canonical-store ⑦: 「선 = UI 스레드가 직접
  // 하는 커널 컴파일 0개」): the passes were compiled where the first row
  // laid, the app stopped meanwhile.
  testWidgets('till the grids\' passes are compiled a row lays nothing, and '
      'none is compiled here', (tester) async {
    aSmallView(tester);
    // As at launch: compiled off this isolate, and not yet.
    AppKernels.debugCompileHere = false;
    appGpuGridKernels.debugForget();
    addTearDown(() {
      AppKernels.debugCompileHere = true;
      // For the test after too: a compile still on its way would come on
      // this test's clock, which pumps no more.
      appGpuGridKernels.debugForget();
    });
    final built = debugKernelsCompiledHere;
    final row = _Row(() => tile);
    await tester.pumpWidget(aGrid(row));
    await tester.pump();

    expect(asked, [(512, 512)], reason: '⛔premise: its screen is open');
    expect(row.laidLast, isFalse);
    expect(debugKernelsCompiledHere, built);

    expect(
      await settleAsync(tester, () => row.laidLast),
      isTrue,
      reason: 'LIVENESS: laid once they are compiled',
    );
    expect(surface.fingerprint(), fingerprintBytes(screenOf(laidWhole)));
  });

  // 관제 2026-11-09 08:07 E③: it opened a texture as big as the view for
  // the grids no row of which lays on it.
  testWidgets('a grid no row lays on opens no screen, till one comes', (
    tester,
  ) async {
    aSmallView(tester);
    await tester.pumpWidget(aGrid(null));
    await tester.pump();
    await tester.pump();
    expect(asked, isEmpty);
    expect(tester.layers.whereType<TextureLayer>(), isEmpty);

    final row = _Row(() => tile);
    await tester.pumpWidget(aGrid(row));
    await tester.pump();
    await tester.pump();

    expect(asked, [(512, 512)]);
    expect(row.laidLast, isTrue);
    expect(surface.fingerprint(), fingerprintBytes(screenOf(laidWhole)));
  });

  // 관제 2026-11-09 08:07 E②: as big as the view, it held a panel's strip
  // at the price of the whole window.
  testWidgets('a screen is as big as what of its box the view shows', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(3000, 2000)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(aGrid(_Row(() => tile)));
    await tester.pump();

    expect(asked, [(512, 512)]);
  });

  testWidgets('a side that fills a step keeps room to scroll where its box '
      'goes on', (tester) async {
    tester.view
      ..physicalSize = const Size(600, 200)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    // 512 of its 800 shown: 512 and the room is the step past 512.
    await tester.pumpWidget(aGrid(_Row(() => tile), viewport: 256));
    await tester.pump();

    expect(asked, [(1024, 512)]);
  });

  testWidgets('a side scrolled to its box\'s end keeps room to scroll back', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(600, 200)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final scroll = ScrollController(initialScrollOffset: 144);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      aGrid(_Row(() => tile), scroll: scroll, viewport: 256),
    );
    await tester.pump();

    expect(asked, [(1024, 512)]);
  });

  // 2.9999999999999996 to 515 at 1.35; 1136.0000000000002 to
  // 1648.0000000000002 at 1.1: each 512 wide, and a pixel more by a bare
  // floor or ceiling.
  for (final (ratio, device) in const [(1.35, 3), (1.1, 1136)]) {
    testWidgets('a box of a whole step at a ratio of $ratio needs no step '
        'more for the last bit', (tester) async {
      tester.view
        ..physicalSize = const Size(2000, 200)
        ..devicePixelRatio = ratio;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: [
              Positioned(
                left: device / ratio,
                top: 0,
                width: 512 / ratio,
                height: 50,
                child: TimelineGridScreenHost(
                  child: TimelineGridScreenSlot(
                    child: CustomPaint(painter: _Row(() => tile)),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump();

      expect(asked, [(512, 512)]);
    });
  }

  testWidgets('a panel that grows within its screen paints no row again', (
    tester,
  ) async {
    aSmallView(tester);
    final row = _Row(() => tile);
    await tester.pumpWidget(aGrid(row));
    await tester.pump();
    await tester.pump();
    final painted = row.paints;

    await tester.pumpWidget(aGrid(row, viewport: 110));
    await tester.pump();

    expect(asked, [(512, 512)], reason: '⛔premise: 220 and the room fit');
    expect(row.paints, painted);
  });

  testWidgets('a side its box shows whole keeps no room', (tester) async {
    tester.view
      ..physicalSize = const Size(600, 200)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      aGrid(_Row(() => tile), viewport: 256, content: 256),
    );
    await tester.pump();

    expect(asked, [(512, 512)]);
  });

  // Nothing tells the box of this one: its own size stays, no row paints,
  // no scroll moves.
  testWidgets('a panel grown around a box that stays is laid on a screen as '
      'big as what it now shows', (tester) async {
    tester.view
      ..physicalSize = const Size(600, 200)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final row = _Row(() => tile);
    await tester.pumpWidget(aGrid(row));
    await tester.pump();
    expect(asked, [(512, 512)], reason: '⛔premise: 200 and the room');

    await tester.pumpWidget(aGrid(row, viewport: 280));
    await tester.pump();
    await tester.pump();

    // 560 shown and the room. The row at device 60 to 180, 40 to 60: 464
    // spare split either side from the viewport's 40.
    expect(asked, [(512, 512), (1024, 512)]);
    expect(
      surface.fingerprint(),
      fingerprintBytes(
        screenOf([(252, 312, red), (312, 372, green)], width: 1024),
      ),
    );
  });

  // 타임라인/콘티 리뷰 2026-11-09 A: a window grown stayed laid on the
  // screen it opened at, and what stood past that one's edge was laid
  // nowhere.
  testWidgets('a view that grows is laid on a screen as big as it, and the '
      'one it outgrew is let go of', (tester) async {
    aSmallView(tester);
    final holding = ScreenTexture.liveBytes;
    await tester.pumpWidget(aGridAtTheRight(_Row(() => tile)));
    await tester.pump();
    expect(asked, [(512, 512)], reason: '⛔premise: the view it opened at');

    tester.view.physicalSize = const Size(600, 200);
    await tester.pump();
    await tester.pump();

    expect(asked, [(512, 512), (1024, 512)]);
    // 300 logical across: the row stands at 220 to 280, device 440 to 560,
    // on a screen with 424 spare across and 312 down.
    expect(
      surface.fingerprint(),
      fingerprintBytes(
        screenOf([(652, 712, red), (712, 772, green)], width: 1024),
      ),
    );
    expect(ScreenTexture.liveBytes - holding, 1024 * 512 * 4);
  });

  testWidgets('a view that only grows taller is laid on a screen as tall', (
    tester,
  ) async {
    aSmallView(tester);
    await tester.pumpWidget(aGridAtTheRight(_Row(() => tile), low: true));
    await tester.pump();
    expect(asked, [(512, 512)], reason: '⛔premise: the view it opened at');

    tester.view.physicalSize = const Size(300, 600);
    await tester.pump();
    await tester.pump();

    expect(asked, [(512, 512), (512, 1024)]);
    // 300 logical down: the row stands at 270 to 280, device 540 to 560, on
    // a screen with 212 spare across and 424 down.
    expect(
      surface.fingerprint(),
      fingerprintBytes(
        screenOf(
          [(246, 306, red), (306, 366, green)],
          top: 752,
          bottom: 772,
          height: 1024,
        ),
      ),
    );
  });

  // 타임라인/콘티 2026-11-09 01:46: the size a MediaQuery tells of stays.
  testWidgets('a view moved to a screen of twice the ratio at the size it '
      'had is laid on a screen as big as its pixels', (tester) async {
    aSmallView(tester);
    await tester.pumpWidget(aGridAtTheRight(_Row(() => tile)));
    await tester.pump();
    expect(asked, [(512, 512)], reason: '⛔premise: the view it opened at');

    tester.view
      ..physicalSize = const Size(600, 400)
      ..devicePixelRatio = 4;
    await tester.pump();
    await tester.pump();

    expect(asked, [(512, 512), (1024, 512)]);
    // Still 150 logical across: the row stands at 70 to 130, 20 to 30 —
    // device 280 to 520, 80 to 120 — on a screen with 424 spare across and
    // 112 down.
    expect(
      surface.fingerprint(),
      fingerprintBytes(
        screenOf(
          [(492, 612, red), (612, 732, green)],
          top: 136,
          bottom: 176,
          width: 1024,
        ),
      ),
    );
  });

  // 타임라인/콘티 리뷰 2026-11-09 B: they laid on the smaller one held.
  testWidgets('while a screen as big as the view opens, a row past the edge '
      'of the one held draws its cells itself', (tester) async {
    aSmallView(tester);
    final row = _Row(() => tile);
    await tester.pumpWidget(aGridAtTheRight(row));
    await tester.pump();
    expect(row.laidLast, isTrue, reason: '⛔premise: laid on the one opened');
    final held = surface;

    final opening = Completer<ScreenTexture>();
    debugOpenEngineScreen = (_, _, _) => opening.future;
    tester.view.physicalSize = const Size(600, 200);
    await tester.pump();
    // The frame it outgrew the screen in: the row the view grew round
    // paints nothing by itself — it has laid on it, and it shows what it
    // holds from the start of what the view shows.
    expect(
      tester.layers.whereType<TextureLayer>().single.rect,
      const Rect.fromLTWH(0, -78, 256, 256),
    );

    await tester.pump();

    // The row stands at device 440 to 560, past the 512 the one held has.
    expect(row.laidLast, isFalse);
    expect(
      held.fingerprint(),
      fingerprintBytes(screenOf([])),
      reason: 'the one held holds nothing of a row that draws itself',
    );

    final bigger = shownSurfaceOf(1024, 512);
    surfaces.add(bigger);
    surface = bigger;
    opening.complete(ScreenTexture.debugOnSurface(bigger));
    // It has come before the frame: a pump draws one at once.
    await tester.idle();
    await tester.pump();

    expect(row.laidLast, isTrue, reason: 'in the frame after it came');
    await tester.pump();
    expect(
      bigger.fingerprint(),
      fingerprintBytes(
        screenOf([(652, 712, red), (712, 772, green)], width: 1024),
      ),
    );
  });

  // The app's rows: a band as long as its cut, of which the view shows a
  // window.
  testWidgets('a row that goes on past what the view shows lays on a screen '
      'that has what the view shows of it', (tester) async {
    aSmallView(tester);
    final row = _Row(() => tile);
    await tester.pumpWidget(aGrid(row, long: 380));
    await tester.pump();

    expect(row.laidLast, isTrue);
  });

  // Card the-first-lanes-opened-retake-the-rows-already-there (11-22): the
  // screen had one answer for all its rows — none laid till a texture held
  // what the view showed — and a row's lanes opened on the timeline, its
  // rows' area passing a step of the texture's side, painted every row
  // already there again, twice.
  testWidgets('🚨a row the screen held has whole goes on laying while a '
      'bigger one opens, and is laid on that one as it comes — painted '
      'neither time', (tester) async {
    tester.view
      ..physicalSize = const Size(600, 200)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final row = _Row(() => tile);
    await tester.pumpWidget(aGrid(row));
    await tester.pump();
    await tester.pump();
    expect(asked, [(512, 512)], reason: '⛔premise: 200 and the room');
    final (held, painted) = (surface, row.paints);

    final opening = Completer<ScreenTexture>();
    debugOpenEngineScreen = (_, width, height) {
      asked.add((width, height));
      return opening.future;
    };
    await tester.pumpWidget(aGrid(row, viewport: 280));
    await tester.pump();
    await tester.pump();

    expect(asked, [(512, 512), (1024, 512)], reason: '⛔premise: outgrown');
    expect(row.paints, painted, reason: 'painted as the screen was outgrown');
    // 560 shown of the 512 it has: laid from the start of what the view
    // shows, the viewport's 40 — the row's device 60 to 180 is its 20 to
    // 140.
    expect(
      held.fingerprint(),
      fingerprintBytes(screenOf([(20, 80, red), (80, 140, green)])),
    );
    expect(tester.layers.whereType<TextureLayer>(), hasLength(1));

    final bigger = shownSurfaceOf(1024, 512);
    surfaces.add(bigger);
    surface = bigger;
    opening.complete(ScreenTexture.debugOnSurface(bigger));
    await tester.pump();
    await tester.pump();

    expect(row.paints, painted, reason: 'painted as the bigger one came');
    expect(
      bigger.fingerprint(),
      fingerprintBytes(
        screenOf([(252, 312, red), (312, 372, green)], width: 1024),
      ),
    );
  });

  /// Rows 60 × 10, each [left] of its own in a grid [width] across at the
  /// view's corner: a grid that grows as a row comes.
  Widget rowsIn(double width, List<(double, _Row)> rows) => Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: width,
        height: 100,
        child: TimelineGridScreenHost(
          child: Stack(
            children: [
              for (final (left, row) in rows)
                Positioned(
                  key: ValueKey(row),
                  left: left,
                  top: 20,
                  width: 60,
                  height: 10,
                  child: TimelineGridScreenSlot(
                    child: CustomPaint(painter: row),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );

  testWidgets('🚨a row that comes past the edge of the screen held draws its '
      'cells itself in the frame it comes in — the rows that screen has '
      'laying on, unpainted — and lays once a bigger one has opened', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(600, 200)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (first, second) = (_Row(() => tile), _Row(() => tile));
    await tester.pumpWidget(rowsIn(100, [(10, first)]));
    await tester.pump();
    await tester.pump();
    expect(asked, [(512, 512)], reason: '⛔premise: 200 across');
    expect(
      surface.fingerprint(),
      fingerprintBytes(screenOf(laidWhole)),
      reason: '⛔premise: the first laid, at device 20',
    );
    final (held, painted) = (surface, first.paints);

    final opening = Completer<ScreenTexture>();
    debugOpenEngineScreen = (_, width, height) {
      asked.add((width, height));
      return opening.future;
    };
    // The grid grows to 600 device pixels, a row at its 440 to 560.
    await tester.pumpWidget(rowsIn(300, [(10, first), (220, second)]));

    expect(second.paints, 1, reason: '⛔premise: it came, and painted');
    expect(second.laidLast, isFalse, reason: 'laid where nothing shows it');
    expect(first.paints, painted);
    // Drawing itself whole, the frame up is not shown under it where the
    // frame up reaches it (검증 t15: laid twice there).
    final up = tester.layers.whereType<TextureLayer>().single;
    expect(up.rect.right, greaterThan(240), reason: '⛔premise: reaches it');
    final only = TimelineGridScreenHost.debugShownOnly(up);
    expect(only?.contains(const Offset(240, 25)), isFalse, reason: 'the row');
    expect(only?.contains(const Offset(150, 25)), isTrue, reason: 'the rest');
    expect(
      held.fingerprint(),
      fingerprintBytes(screenOf([(20, 80, red), (80, 140, green)])),
      reason: 'the first, from the start of what the view shows',
    );

    await tester.pump();
    await tester.pump();

    expect(asked, [(512, 512), (1024, 512)], reason: '⛔premise: outgrown');
    expect((first.paints, second.paints), (painted, 1));

    final bigger = shownSurfaceOf(1024, 512);
    surfaces.add(bigger);
    surface = bigger;
    opening.complete(ScreenTexture.debugOnSurface(bigger));
    await tester.pump();
    await tester.pump();

    expect(second.laidLast, isTrue);
    expect((first.paints, second.paints), (painted, 2));
    // 600 shown of 1024: 424 spare, 212 before it.
    expect(
      bigger.fingerprint(),
      fingerprintBytes(
        screenOf([
          (232, 292, red),
          (292, 352, green),
          (652, 712, red),
          (712, 772, green),
        ], width: 1024),
      ),
    );
  });

  testWidgets('a row that drew its cells itself lays again once the screen '
      'held has it, whatever opens', (tester) async {
    aSmallView(tester);
    final row = _Row(() => tile);
    await tester.pumpWidget(aGridAtTheRight(row));
    await tester.pump();
    final held = surface;
    debugOpenEngineScreen = (_, _, _) => Completer<ScreenTexture>().future;
    tester.view.physicalSize = const Size(600, 200);
    await tester.pump();
    await tester.pump();
    expect(row.laidLast, isFalse, reason: '⛔premise: past the one held');
    final painted = row.paints;

    // The view as it was: the row at device 140 to 260 again.
    tester.view.physicalSize = const Size(300, 200);
    await tester.pump();
    await tester.pump();

    expect(row.laidLast, isTrue);
    expect(row.paints, painted + 1);
    expect(
      held.fingerprint(),
      fingerprintBytes(screenOf([(246, 306, red), (306, 366, green)])),
    );
  });

  testWidgets('a row that drew its cells itself and went is asked no more', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(600, 200)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (first, second) = (_Row(() => tile), _Row(() => tile));
    await tester.pumpWidget(rowsIn(100, [(10, first)]));
    await tester.pump();
    debugOpenEngineScreen = (_, _, _) => Completer<ScreenTexture>().future;
    await tester.pumpWidget(rowsIn(300, [(10, first), (220, second)]));
    await tester.pump();
    expect(second.laidLast, isFalse, reason: '⛔premise: past the one held');
    final painted = first.paints;

    // The grid as it was, the row gone: what is shown is held again.
    await tester.pumpWidget(rowsIn(100, [(10, first)]));
    await tester.pump();
    await tester.pump();

    expect(first.paints, painted);
    expect(surface.fingerprint(), fingerprintBytes(screenOf(laidWhole)));
  });

  testWidgets('a frame that moves nothing lays nothing while a bigger '
      'screen opens', (tester) async {
    tester.view
      ..physicalSize = const Size(600, 200)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    var laid = 0;
    debugOpenEngineScreen = (_, width, height) {
      asked.add((width, height));
      if (asked.length > 1) {
        return Completer<ScreenTexture>().future;
      }
      surface = shownSurfaceOf(width, height);
      surfaces.add(surface);
      return Future.value(
        ScreenTexture.debugOnSurface(
          surface,
          done: () {
            laid++;
            return Future.value();
          },
        ),
      );
    };
    final row = _Row(() => tile);
    await tester.pumpWidget(aGrid(row));
    await tester.pump();
    await tester.pump();

    await tester.pumpWidget(aGrid(row, viewport: 280));
    await tester.pump();
    await tester.pump();
    expect(asked, [(512, 512), (1024, 512)], reason: '⛔premise: outgrown');
    expect(row.laidLast, isTrue, reason: '⛔premise: laying on the one held');
    final laidOutgrown = laid;

    for (var frame = 0; frame < 4; frame += 1) {
      await tester.pump();
    }

    expect(laid, laidOutgrown);
  });

  // 타임라인/콘티 리뷰 2026-11-09 H: it let go of what it laid as it went,
  // and was not laid out again to paint it anew.
  testWidgets('a row moved onto another grid\'s screen lays anew there: '
      'what the frame up of the screen it left showed is not shown by this '
      'one', (tester) async {
    aSmallView(tester);
    var holding = false;
    final gates = <Completer<GpuWaited?>>[];
    debugOpenEngineScreen = (_, width, height) async {
      final opened = shownSurfaceOf(width, height);
      surfaces.add(opened);
      return ScreenTexture.debugOnSurface(
        opened,
        done: () {
          if (!holding) {
            return Future.value();
          }
          gates.add(Completer<GpuWaited?>());
          return gates.last.future;
        },
      );
    };
    final slot = GlobalKey();
    final moved = _Row(() => tile);
    final stays = _Row(() => tile);
    // Two grids: [moved] on the first or the second, [stays] on the
    // second all along.
    Widget grids({required bool onTheSecond}) {
      Widget aRow(_Row row, {Key? key}) => SizedBox(
        width: 60,
        height: 10,
        child: TimelineGridScreenSlot(
          key: key,
          child: CustomPaint(painter: row),
        ),
      );
      Widget aHost(List<Widget> rows) => SizedBox(
        width: 70,
        height: 40,
        child: TimelineGridScreenHost(child: Column(children: rows)),
      );
      return Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: Row(
            children: [
              aHost([if (!onTheSecond) aRow(moved, key: slot)]),
              aHost([
                aRow(stays),
                if (onTheSecond) aRow(moved, key: slot),
              ]),
            ],
          ),
        ),
      );
    }

    await tester.pumpWidget(grids(onTheSecond: false));
    for (var paint = 0; paint < 4; paint += 1) {
      // Laid again and again on the second, so its lays outnumber the
      // first's.
      stays.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
      await tester.pump();
      await tester.pump();
    }
    expect(upIn(tester, moved), isTrue, reason: '⛔premise: up on the first');
    holding = true;

    await tester.pumpWidget(grids(onTheSecond: true));
    expect(moved.laidLast, isTrue, reason: '⛔premise: it lays on the second');
    expect(
      moved.answers.last,
      isFalse,
      reason: 'the second\'s frame up was laid before the row came',
    );
    for (final gate in gates) {
      gate.complete();
    }
  });

  testWidgets('a row moved to another parent lays its tile again', (
    tester,
  ) async {
    aSmallView(tester);
    final slot = GlobalKey();
    final row = _Row(() => tile);
    await tester.pumpWidget(aGrid(row, slot: slot));
    await tester.pump();
    final laid = fingerprintBytes(screenOf(laidWhole));
    expect(surface.fingerprint(), laid, reason: '⛔premise');

    await tester.pumpWidget(aGrid(row, slot: slot, padded: true));

    expect(surface.fingerprint(), laid);
  });

  // 타임라인/콘티 리뷰 2026-11-09 I.
  testWidgets('a clip is asked for its rects once a paint, however many '
      'tiles its row lays', (tester) async {
    aSmallView(tester);
    final at = ValueNotifier([const Rect.fromLTWH(0, 0, 30, 10)]);
    addTearDown(at.dispose);
    final clip = _Rects(at);
    final row = _Row(() => tile, times: 3);
    await tester.pumpWidget(aGrid(row, clip: clip));
    await tester.pump();
    expect(row.laidLast, isTrue, reason: '⛔premise');
    final before = clip.asked;

    at.value = [const Rect.fromLTWH(30, 0, 30, 10)];
    await tester.pump();

    expect(clip.asked - before, 1);
  });

  // 관제 2026-11-09 08:07 E①.
  testWidgets('what a screen holds is on the census till it is freed', (
    tester,
  ) async {
    aSmallView(tester);
    final holding = ScreenTexture.liveBytes;
    await tester.pumpWidget(aGrid(_Row(() => tile)));
    await tester.pump();

    expect(ScreenTexture.liveBytes - holding, 512 * 512 * 4);
    expect(
      collectMemoryCensusWhereTexturesAreRam(
        const [],
      ).items.singleWhere((item) => item.id == 'timelineTiles').bytes,
      // ...beside what the grids' batch and lay keep for their next.
      TimelineGridTileStore.instance.tileImageBytes +
          ScreenTexture.liveBytes +
          AppGpuGridBatch.keptGridBytes,
    );

    await tester.pumpWidget(const SizedBox());

    expect(ScreenTexture.liveBytes, holding);
  });

  // 🚨THE NEXT PAGE LAID AHEAD IS THE FRAME UP THE MOMENT THE TURN STANDS
  // THE VIEW ON IT (card a-page-turn-while-playing-takes-a-long-frame-on-
  // the-surface, 관제 12-01): a playing run's page turn came in a frame no
  // frame up was laid for, and every row drew its cells itself — on the
  // Surface Pro 11 the frames that first drew them took 21–53 ms. Laid
  // ahead, a row is up by the law it always was; a turn none was laid
  // ahead for — by hand, or before the GPU finished it — is what it was.
  group('the next page laid ahead', () {
    // A screen on three surfaces in turn, the frame up's id the index of
    // its surface — the GPU finishing each frame at once till [holding],
    // then as the test opens its gate.
    var three = <GpuSurface>[];
    var holding = false;
    final gates = <Completer<GpuWaited?>>[];
    // ...and a lay done within its bound where this says so (H121-Q3).
    var within = false;
    setUp(() {
      (holding, within) = (false, false);
      gates.clear();
      debugOpenEngineScreen = (_, width, height) async {
        asked.add((width, height));
        three = [for (var i = 0; i < 3; i++) shownSurfaceOf(width, height)];
        surfaces.addAll(three);
        surface = three.first;
        return ScreenTexture.debugInTurn(
          {for (var i = 0; i < 3; i++) i: three[i]},
          done: () {
            if (!holding) {
              return Future.value();
            }
            gates.add(Completer<GpuWaited?>());
            return gates.last.future;
          },
          doneWithin: (_) => within,
        );
      };
    });

    TextureLayer upOf(WidgetTester tester) =>
        tester.layers.whereType<TextureLayer>().single;

    /// What a row 190 along says it lays where a turn [along] on stands it:
    /// its whole tile, 1 : 1.
    TimelineGridScreenAhead aTurn({double along = 180}) => (
      axis: Axis.horizontal,
      along: along,
      tiles: [
        (
          picture: tile,
          from: const Rect.fromLTWH(0, 0, 120, 20),
          onto: const Rect.fromLTWH(0, 0, 60, 10),
        ),
      ],
    );

    // A turn 180 on stands the row where [aGrid]'s stands unscrolled: the
    // view's 30, its device 60 — the screen's 176.
    int turnedTo() => fingerprintBytes(screenOf(laidWhole));

    /// ...and with a row 20 below it: the screen's 236.
    int bothTurnedTo() {
      final bytes = screenOf(laidWhole);
      final below = screenOf(laidWhole, top: 236, bottom: 256);
      for (var at = 0; at < bytes.length; at += 1) {
        bytes[at] |= below[at];
      }
      return fingerprintBytes(bytes);
    }

    /// [row] 190 along — past what the frame up holds, the screen laid to
    /// the box's 178 — standing, at rest.
    Future<ScrollController> standing(
      WidgetTester tester,
      _Row row, {
      _Row? second,
    }) async {
      aSmallView(tester);
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await tester.pumpWidget(
        aGrid(row, scroll: scroll, at: 190, second: second),
      );
      await tester.pump();
      await tester.pump();
      expect(upIn(tester, row), isTrue, reason: '⛔premise: at rest');
      return scroll;
    }

    Future<void> layAhead(WidgetTester tester) async {
      TimelineGridScreenHost.layTheNextPageAhead();
      await tester.pump();
    }

    /// Whether a surface but the one up holds what [laid] — [turnedTo]
    /// where none is named — fingerprints: laid ahead.
    bool laidAheadOn(WidgetTester tester, [int? laid]) => [
      for (final (at, next) in three.indexed)
        if (at != upOf(tester).textureId) next.fingerprint(),
    ].contains(laid ?? turnedTo());

    testWidgets('🎯a turn its next page was laid ahead for has it up in the '
        'frame it turns in, where the turn stands it: the row is asked '
        'nothing, and nothing is laid', (tester) async {
      final row = _Row(() => tile)..ahead = aTurn;
      final scroll = await standing(tester, row);
      final holds = tile.debugHolds;
      await layAhead(tester);
      expect(laidAheadOn(tester), isTrue, reason: '⛔premise: laid ahead');
      expect(tile.debugHolds, holds + 1, reason: '⛔premise: held by it');
      final before = upOf(tester).textureId;
      holding = true;
      final paints = row.paints;

      scroll.jumpTo(180);
      await tester.pump();

      final up = upOf(tester);
      expect(up.textureId, isNot(before), reason: 'the frame laid ahead');
      expect(three[up.textureId].fingerprint(), turnedTo());
      // In the box's own pixels: where the screen stood, 180 on.
      expect(up.rect, const Rect.fromLTWH(102, -78, 256, 256));
      expect(TimelineGridScreenHost.debugShownOnly(up), isNull);
      expect(row.paints, paints, reason: 'the row is asked nothing');
      expect(gates, isEmpty, reason: 'nothing is laid at the turn');
      expect(tile.debugHolds, holds, reason: 'up, it holds the tile no more');
    });

    testWidgets('🎯a row painted again in the frame its next page laid ahead '
        "turns in — as a run's rows are, their window turned — is up in "
        'it', (tester) async {
      final row = _Row(() => tile)..ahead = aTurn;
      final scroll = await standing(tester, row);
      // Half its tile before the turn: what it lays at the turn, the frame
      // laid ahead alone holds.
      row.layFrom(const Rect.fromLTWH(0, 0, 60, 20));
      for (var frame = 0; frame < 4; frame += 1) {
        await tester.pump();
      }
      expect(upIn(tester, row), isTrue, reason: '⛔premise: at rest again');
      await layAhead(tester);
      expect(laidAheadOn(tester), isTrue, reason: '⛔premise: laid ahead');
      holding = true;
      final paints = row.paints;

      scroll.jumpTo(180);
      row.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
      await tester.pump();

      expect(row.paints, paints + 1, reason: '⛔premise: painted at the turn');
      expect(upIn(tester, row), isTrue, reason: 'up since the turn');
      final up = upOf(tester);
      expect(three[up.textureId].fingerprint(), turnedTo());
      expect(TimelineGridScreenHost.debugShownOnly(up), isNull);
      expect(gates, hasLength(1), reason: '⛔premise: laid again as it was');

      gates.single.complete();
      await tester.pump();
      await tester.pump();
      expect(upIn(tester, row), isTrue);
      expect(TimelineGridScreenHost.debugShownOnly(upOf(tester)), isNull);
    });

    testWidgets('a turn that comes before the GPU has finished the frame '
        'laid ahead is what a turn was: the row draws itself till the frame '
        'laid where it turned is up, and the one laid ahead never is', (
      tester,
    ) async {
      final row = _Row(() => tile)..ahead = aTurn;
      final scroll = await standing(tester, row);
      holding = true;
      await layAhead(tester);
      expect(gates, hasLength(1), reason: '⛔premise: laid ahead, on the GPU');
      final before = upOf(tester).textureId;
      final paints = row.paints;

      scroll.jumpTo(180);
      await tester.pump();

      expect(row.paints, paints + 1, reason: 'asked, the frame up has it not');
      expect(row.answers.last, isFalse, reason: 'it draws itself');
      expect(upOf(tester).textureId, before, reason: 'the frame up stands');
      expect(gates, hasLength(2), reason: 'laid where it turned');

      gates.first.complete();
      await tester.pump();
      expect(upOf(tester).textureId, before, reason: 'let go of, never up');

      gates.last.complete();
      await tester.pump();
      await tester.pump();
      expect(upIn(tester, row), isTrue, reason: 'up now');
      // Laid as a scroll on is: a quarter of its spare behind the view.
      expect(
        three[upOf(tester).textureId].fingerprint(),
        fingerprintBytes(screenOf([(98, 158, red), (158, 218, green)])),
      );
    });

    testWidgets('a page turned by hand — a scroll of another length — lets '
        'go of the frame laid ahead: the row draws itself, as it did', (
      tester,
    ) async {
      final row = _Row(() => tile)..ahead = aTurn;
      final scroll = await standing(tester, row);
      final holds = tile.debugHolds;
      await layAhead(tester);
      expect(laidAheadOn(tester), isTrue, reason: '⛔premise: laid ahead');
      final before = upOf(tester).textureId;
      holding = true;

      scroll.jumpTo(170);
      await tester.pump();

      expect(row.answers.last, isFalse, reason: 'it draws itself');
      final up = upOf(tester);
      expect(up.textureId, before, reason: 'the frame laid ahead is not up');
      expect(TimelineGridScreenHost.debugShownOnly(up), isNotNull);
      expect(tile.debugHolds, holds, reason: 'let go of');
    });

    testWidgets('a row painted again after its next page was laid ahead — '
        'an edit — lets go of it: the turn finds the row as a turn '
        'did', (tester) async {
      final row = _Row(() => tile)..ahead = aTurn;
      final scroll = await standing(tester, row);
      await layAhead(tester);
      expect(laidAheadOn(tester), isTrue, reason: '⛔premise: laid ahead');
      row.layFrom(const Rect.fromLTWH(0, 0, 60, 20));
      // Laid, up, painted again as it is up, laid again: at rest once more.
      for (var frame = 0; frame < 4; frame += 1) {
        await tester.pump();
      }
      expect(upIn(tester, row), isTrue, reason: '⛔premise: at rest again');
      holding = true;
      final before = upOf(tester).textureId;

      scroll.jumpTo(180);
      await tester.pump();

      expect(row.answers.last, isFalse, reason: 'it draws itself');
      expect(upOf(tester).textureId, before, reason: 'none laid ahead is up');
    });

    testWidgets('...and so does one that lays here what it did: what the '
        'next page holds of it may be new', (tester) async {
      final row = _Row(() => tile)..ahead = aTurn;
      final scroll = await standing(tester, row);
      await layAhead(tester);
      expect(laidAheadOn(tester), isTrue, reason: '⛔premise: laid ahead');
      final paints = row.paints;
      row.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
      await tester.pump();
      expect(row.paints, paints + 1, reason: '⛔premise: painted');
      holding = true;
      final before = upOf(tester).textureId;

      scroll.jumpTo(180);
      await tester.pump();

      expect(upOf(tester).textureId, before, reason: 'none laid ahead is up');
    });

    testWidgets('a row moved without painting after its next page was laid '
        'ahead (F-602) lets go of it: laid of the row where it stood', (
      tester,
    ) async {
      final row = _Row(() => tile)..ahead = aTurn;
      final scroll = await standing(tester, row);
      await layAhead(tester);
      expect(laidAheadOn(tester), isTrue, reason: '⛔premise: laid ahead');
      final paints = row.paints;
      await tester.pumpWidget(aGrid(row, scroll: scroll, at: 190, top: 30));
      await tester.pump();
      expect(row.paints, paints, reason: '⛔premise: moved, not painted');
      holding = true;
      final before = upOf(tester).textureId;

      scroll.jumpTo(180);
      await tester.pump();

      expect(row.answers.last, isFalse, reason: 'it draws itself');
      expect(upOf(tester).textureId, before, reason: 'none laid ahead is up');
    });

    testWidgets('🚨what the frame laid ahead holds of a row that, turned, '
        'lays otherwise than it said is not shown: the frame up is cut out '
        'there till a frame laid as it lays is up', (tester) async {
      final row = _Row(() => tile)..ahead = aTurn;
      final scroll = await standing(tester, row);
      await layAhead(tester);
      holding = true;

      scroll.jumpTo(180);
      row.layFrom(null);
      await tester.pump();

      final up = upOf(tester);
      expect(
        three[up.textureId].fingerprint(),
        turnedTo(),
        reason: '⛔premise: the frame laid ahead is up, the row on it',
      );
      final only = TimelineGridScreenHost.debugShownOnly(up);
      expect(only, isNotNull, reason: 'cut out where the row lays nothing');
      // The row stands at the box's (190, 20), 60 × 10.
      expect(only!.contains(const Offset(220, 25)), isFalse, reason: 'its row');
      expect(only.contains(const Offset(220, 60)), isTrue, reason: 'the rest');

      gates.single.complete();
      await tester.pump();
      await tester.pump();
      expect(
        TimelineGridScreenHost.debugShownOnly(upOf(tester)),
        isNull,
        reason: 'a frame laid as it lays is up',
      );
    });

    testWidgets('...of a row that lays what it did before the turn as well: '
        'the screen is laid again for what it lays no more', (tester) async {
      final row = _Row(() => tile)
        ..ahead = () {
          final (:axis, :along, :tiles) = aTurn();
          return (
            axis: axis,
            along: along,
            tiles: [
              ...tiles,
              (
                picture: bakedAnew,
                from: const Rect.fromLTWH(0, 0, 40, 20),
                onto: const Rect.fromLTWH(60, 0, 20, 10),
              ),
            ],
          );
        };
      final scroll = await standing(tester, row);
      await layAhead(tester);
      holding = true;

      scroll.jumpTo(180);
      row.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
      await tester.pump();
      expect(
        TimelineGridScreenHost.debugShownOnly(upOf(tester)),
        isNotNull,
        reason: '⛔premise: cut out where the row lays nothing now',
      );

      gates.single.complete();
      await tester.pump();
      await tester.pump();
      expect(
        TimelineGridScreenHost.debugShownOnly(upOf(tester)),
        isNull,
        reason: 'a frame laid as it lays is up',
      );
    });

    testWidgets('a row that cannot say yet what it lays there — its tiles '
        'not baked — has none laid ahead till it can', (tester) async {
      var baked = false;
      final row = _Row(() => tile)..ahead = () => baked ? aTurn() : null;
      await standing(tester, row);

      await layAhead(tester);
      expect(laidAheadOn(tester), isFalse);

      baked = true;
      await layAhead(tester);
      expect(laidAheadOn(tester), isTrue);
    });

    testWidgets('🚨a row that says nothing of a turn — as a wave band does — '
        'is on the frame laid ahead as it lays now: the frame up the turn '
        'puts up holds every row, as every lay does', (tester) async {
      final row = _Row(() => tile)..ahead = aTurn;
      final band = _Row(() => tile);
      final scroll = await standing(tester, row, second: band);
      await layAhead(tester);
      holding = true;
      final paints = (row.paints, band.paints);

      scroll.jumpTo(180);
      await tester.pump();

      final up = upOf(tester);
      expect(three[up.textureId].fingerprint(), bothTurnedTo());
      expect(TimelineGridScreenHost.debugShownOnly(up), isNull);
      expect((row.paints, band.paints), paints, reason: 'none is asked');
      expect(gates, isEmpty, reason: 'nothing is laid at the turn');
    });

    testWidgets('one row that cannot say yet keeps every row from being '
        'laid ahead: a frame laid ahead without it would hold it as it lays '
        'now, and its next page no more', (tester) async {
      var baked = false;
      final row = _Row(() => tile)..ahead = aTurn;
      final later = _Row(() => tile)..ahead = () => baked ? aTurn() : null;
      await standing(tester, row, second: later);

      await layAhead(tester);
      expect(laidAheadOn(tester), isFalse);
      expect(laidAheadOn(tester, bothTurnedTo()), isFalse);

      baked = true;
      await layAhead(tester);
      expect(laidAheadOn(tester, bothTurnedTo()), isTrue);
    });

    testWidgets('a row that paints again only once a frame laid after the '
        'turn is up finds nothing up of the frame laid ahead: that frame '
        'was laid of what the row laid before the turn', (tester) async {
      final own = ValueNotifier(0);
      addTearDown(own.dispose);
      final row = _Row(() => tile)..ahead = aTurn;
      final later = _Row(() => tile, changed: own)
        ..ahead = aTurn
        ..layFrom(const Rect.fromLTWH(0, 0, 60, 20));
      final scroll = await standing(tester, row, second: later);
      await layAhead(tester);
      expect(
        laidAheadOn(tester, bothTurnedTo()),
        isTrue,
        reason: '⛔premise: laid ahead',
      );
      holding = true;
      scroll.jumpTo(180);
      await tester.pump();
      final paints = later.paints;
      // The other row painted again: a frame laid as both lay goes up.
      row.layFrom(const Rect.fromLTWH(0, 0, 60, 20));
      await tester.pump();
      expect(gates, hasLength(1), reason: '⛔premise: laid again');
      gates.single.complete();
      await tester.pump();
      await tester.pump();
      expect(later.paints, paints, reason: '⛔premise: not painted since');

      later.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
      await tester.pump();

      expect(later.answers.last, isFalse, reason: 'it draws itself');
    });

    testWidgets('...and so does one once that frame is up in the frame that '
        'laid it (H121-Q3)', (tester) async {
      final own = ValueNotifier(0);
      addTearDown(own.dispose);
      final row = _Row(() => tile)..ahead = aTurn;
      final later = _Row(() => tile, changed: own)
        ..ahead = aTurn
        ..layFrom(const Rect.fromLTWH(0, 0, 60, 20));
      final scroll = await standing(tester, row, second: later);
      await layAhead(tester);
      expect(
        laidAheadOn(tester, bothTurnedTo()),
        isTrue,
        reason: '⛔premise: laid ahead',
      );
      (holding, within) = (true, true);
      scroll.jumpTo(180);
      await tester.pump();
      final paints = later.paints;
      row.layFrom(const Rect.fromLTWH(0, 0, 60, 20));
      await tester.pump();
      await tester.pump();
      expect(gates, isEmpty, reason: '⛔premise: up in the frame laid in');
      expect(later.paints, paints, reason: '⛔premise: not painted since');

      later.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
      await tester.pump();

      expect(later.answers.last, isFalse, reason: 'it draws itself');
    });

    testWidgets('nothing is laid ahead while a frame laid is not up yet — '
        'no row is asked what it lays there — and it is once that frame '
        'is up', (tester) async {
      var asked = 0;
      final row = _Row(() => tile)
        ..ahead = () {
          asked += 1;
          return aTurn();
        };
      final scroll = await standing(tester, row);
      holding = true;
      // Moved without painting (F-602): laid again where it stands.
      await tester.pumpWidget(aGrid(row, scroll: scroll, at: 190, top: 30));
      await tester.pump();
      expect(gates, hasLength(1), reason: '⛔premise: a frame on the GPU');

      await layAhead(tester);

      expect(asked, 0, reason: 'no row is asked');
      expect(gates, hasLength(1), reason: 'none is laid ahead');

      gates.single.complete();
      await tester.pump();
      await tester.pump();
      await layAhead(tester);
      expect(asked, isPositive);
      expect(gates, hasLength(2), reason: 'laid ahead, on the GPU');
    });

    testWidgets('nothing is laid ahead between a turn and its rows painting '
        'in it — a lay comes with them that would let it go — and it is '
        'once they have', (tester) async {
      var asked = 0;
      final row = _Row(() => tile)
        ..ahead = () {
          asked += 1;
          return aTurn();
        };
      final scroll = await standing(tester, row);
      await layAhead(tester);
      expect(laidAheadOn(tester), isTrue, reason: '⛔premise: laid ahead');
      scroll.jumpTo(180);
      await tester.pump();
      asked = 0;

      await layAhead(tester);

      expect(asked, 0, reason: 'no row is asked');

      row.layFrom(const Rect.fromLTWH(0, 0, 120, 20));
      for (var frame = 0; frame < 4; frame += 1) {
        await tester.pump();
      }
      expect(upIn(tester, row), isTrue, reason: '⛔premise: at rest again');
      holding = true;
      await layAhead(tester);
      expect(asked, isPositive);
      expect(gates, hasLength(1), reason: 'laid ahead, on the GPU');
    });

    testWidgets('a grid gone lets go of what its frame laid ahead held', (
      tester,
    ) async {
      final holds = tile.debugHolds;
      final row = _Row(() => tile)..ahead = aTurn;
      await standing(tester, row);
      await layAhead(tester);
      expect(laidAheadOn(tester), isTrue, reason: '⛔premise: laid ahead');

      await tester.pumpWidget(const SizedBox());

      expect(tile.debugHolds, holds);
    });
  });

  // 🗣️gpu-canonical-store-Q11 (유저 2026-11-10): 「장치를 잃으면 앱은 꺼지지
  // 않고 새 장치를 열어 사본으로 되살린다」. ⚠️THE FILE'S LAST: it loses the
  // app's engine, and the tile every test above lays is that engine's.
  testWidgets('a screen goes with the engine it was opened on — its rows '
      'lay nothing, let go of what they laid and draw their cells '
      'themselves — and they lay again on the next engine\'s', (tester) async {
    aSmallView(tester);
    var drawn = tile;
    final row = _Row(() => drawn);
    await tester.pumpWidget(aGrid(row));
    await tester.pump();
    expect(row.laidLast, isTrue, reason: '⛔premise: laid');
    final held = tile.debugHolds;

    theAppsEngineLostAndLetGo();
    await tester.pump();

    expect(row.laidLast, isFalse);
    expect(tile.debugHolds, held - 1, reason: 'let go of by the row');
    expect(tester.layers.whereType<TextureLayer>(), isEmpty);

    // The next engine's, with a tile its store would draw on it.
    final next = (await tester.runAsync(openAppGpuEngine))!;
    drawn = tileOn(next);
    addTearDown(drawn.letGo);
    await tester.pump();
    await tester.pump();

    expect(asked, [(512, 512), (512, 512)], reason: 'opened again');
    expect(row.laidLast, isTrue);
    expect(surface.fingerprint(), fingerprintBytes(screenOf(laidWhole)));
  });
}

/// A row that lays a part of its tile over all of itself where its grid's
/// screen takes it ([TimelineGridScreenSlot.laying]) — the whole, till
/// [layFrom] names another, or none, and paints it again — [times] over.
class _Row extends CustomPainter {
  _Row(
    this._tile, {
    this.times = 1,
    this.parts = 1,
    this.drawsItself = false,
    ValueNotifier<int>? changed,
  }) : _changes = changed ?? _changed,
       super(repaint: changed ?? _changed);

  final TimelineGridTilePicture Function() _tile;
  final int times;

  /// Over how many stretches of it, side by side, it lays its tile — as a
  /// row of the timeline lays its spans.
  final int parts;
  static final ValueNotifier<int> _changed = ValueNotifier(0);

  /// What paints it again: every row's, or one of its own.
  final ValueNotifier<int> _changes;

  Rect? _from = const Rect.fromLTWH(0, 0, 120, 20);
  void layFrom(Rect? value) {
    _from = value;
    _changes.value += 1;
  }

  /// How far in along the row it lays its tile, to the row's end.
  double inset = 0;

  /// Whether its last paint could lay its tile.
  bool laidLast = false;

  /// Whether it draws itself what a lay answers the frame up does not show:
  /// blue, over all of it.
  final bool drawsItself;

  /// What each lay answered: whether the frame up showed it.
  final answers = <bool>[];

  /// How many times it was painted.
  int paints = 0;

  /// How many times what it drew itself was drawn
  /// ([TimelineGridScreenLaying.drawItself]).
  int drawnItself = 0;

  /// What it says it lays where the next page's turn stands it
  /// ([TimelineGridScreenLaying.laysAhead]) — nothing, where null.
  TimelineGridScreenAhead? Function()? ahead;

  @override
  void paint(Canvas canvas, Size size) {
    paints += 1;
    final laying = TimelineGridScreenSlot.laying;
    laidLast = laying != null;
    if (_from case final from?) {
      final wide = (size.width - inset) / parts;
      for (var laid = 0; laid < times * parts; laid += 1) {
        if (laying?.lay((
              picture: _tile(),
              from: from,
              onto: Rect.fromLTWH(
                inset + wide * (laid % parts),
                0,
                wide,
                size.height,
              ),
            ))
            case final up?) {
          answers.add(up);
          if (drawsItself) {
            TimelineGridScreenSlot.drawItselfWhere(up, canvas, (canvas) {
              drawnItself += 1;
              canvas.drawRect(
                Offset.zero & size,
                Paint()..color = const Color(0xFF0000FF),
              );
            });
          }
        }
      }
    }
    if (ahead case final says?) {
      laying?.laysAhead(says);
    }
  }

  @override
  bool shouldRepaint(_Row oldDelegate) => false;
}

/// What [read] answered each time it was painted — painted with [repaint].
class _Sees extends CustomPainter {
  _Sees(this.read, Listenable repaint) : super(repaint: repaint);

  final int Function() read;
  final seen = <int>[];

  @override
  void paint(Canvas canvas, Size size) => seen.add(read());

  @override
  bool shouldRepaint(_Sees oldDelegate) => false;
}

/// A clip of the rects [at] holds, which clips again as they move.
class _Rects extends TimelineGridScreenClip {
  _Rects(this.at) : super(reclip: at);

  _Rects.of(List<Rect> rects) : this(ValueNotifier(rects));

  final ValueListenable<List<Rect>> at;

  /// How many times it was asked for its rects.
  int asked = 0;

  @override
  List<Rect> rectsIn(Size size) {
    asked += 1;
    return at.value;
  }

  @override
  bool shouldReclip(_Rects oldClipper) =>
      !listEquals(oldClipper.at.value, at.value);
}
