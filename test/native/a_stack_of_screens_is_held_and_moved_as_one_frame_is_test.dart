import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show FilterQuality, Offset, Rect;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/debug/screen_asked.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';

import '../helpers/a_shown_surface.dart';
import '../helpers/engine_screen_pins.dart';

/// 🚨A STACK OF SCREENS IS HELD, MOVED AND DRAWN WHERE IT DIFFERS AS ONE
/// FRAME IS ([EngineStackScreen.showStack]). 🗣️유저 (card
/// a-cut-change-remounts-every-timeline-row-Q2): 「한 화면에 섞어
/// 그린다(근본)」 — the two cuts of an O.L are mixed on one target. Shown
/// again on the target that holds it, a stack draws what any of its
/// screens made again alone, and moves with a pan, quadrilaterals and all
/// — the target showing, byte for byte, what one drawn whole shows. A
/// stroke on a frame an O.L shows draws its dabs, not the screen.
void main() {
  // The letters read their faces from the bundle.
  TestWidgetsFlutterBinding.ensureInitialized();
  const canvas = CanvasSize(width: 256, height: 128);
  const side = 128;
  final engine = EngineScreenPins(
    'a stack of screens is held and moved as one frame is',
  );
  setUp(ScreenAsked.forget);
  tearDown(ScreenAsked.forget);

  /// A cel of [seed]'s pixels over the page's two tiles — alphas of every
  /// kind — with [marked] green.
  BitmapSurface cel(int seed, {(int, int, int, int)? marked}) {
    BitmapTile tile(int column) {
      final pixels = Uint8List(side * side * 4);
      for (var y = 0; y < side; y++) {
        for (var x = 0; x < side; x++) {
          final worldX = x + column * side;
          final n = worldX * 7 + y * 13 + seed * 101;
          final alpha = switch (((worldX + seed * 9) ~/ 16 + y ~/ 32) % 4) {
            0 => 0,
            1 => 255,
            2 => 96 + (n & 63),
            _ => 200 + (n & 31),
          };
          final green = switch (marked) {
            (final l, final t, final r, final b) =>
              worldX >= l && worldX < r && y >= t && y < b,
            null => false,
          };
          pixels.setAll((y * side + x) * 4, switch ((alpha, green)) {
            (0, _) => const [0, 0, 0, 0],
            (_, true) => [0, 255, 0, alpha],
            _ => [
              (n * 37) & 255,
              (n * 23 + 91) & 255,
              (n * 11) & 255,
              alpha,
            ],
          });
        }
      }
      return BitmapTile(size: side, pixels: pixels);
    }

    return BitmapSurface(
      canvasSize: canvas,
      tileSize: side,
      tiles: {
        for (final column in [0, 1])
          TileCoord(x: column, y: 0): tile(column),
      },
    );
  }

  /// A frame of one row, [surface], over [paper].
  StackedFrame frameOf(BitmapSurface surface, String cut, int paper) =>
      stackedFrameOf(
        [
          CompositeLeaf(
            CanvasLayerImageRequest(
              frameKey: BrushFrameKey(
                projectId: const ProjectId('p'),
                trackId: const TrackId('t'),
                cutId: CutId(cut),
                layerId: const LayerId('l'),
                pictureId: const PictureId.first(FrameId('f')),
              ),
              opacity: 1,
            ),
          ),
        ],
        page: (
          canvasSize: canvas,
          pasteboardReach: PasteboardReach.whole,
          paintPaper: true,
          paperBackground: ProjectBackground.color(paper),
          look: null,
        ),
        surfaceOf: (_) => surface,
      );

  /// A screen of the engine's with [frame] laid on it, freed at the
  /// test's end.
  EngineStackScreen screenOf(StackedFrame frame) {
    final screen = EngineStackScreen(engine.composite, engine.letters);
    addTearDown(screen.free);
    unawaited(screen.compose(frame));
    return screen;
  }

  const size = (220, 150);

  /// How every part lands: on the pixel grid, as the canvas seen through
  /// no camera does — a pan by whole device pixels moves it by whole
  /// texels.
  const fitted = PictureLanding.fitted;

  /// The live cut's camera, panned by [pan] logical pixels.
  CanvasViewport live([Offset pan = Offset.zero]) =>
      CanvasViewport(panX: 20 + pan.dx, panY: 10 + pan.dy);

  /// The other cut's — its camera turned and shrunk on the screen, as an
  /// O.L partner's shot is —, panned with the live one.
  CanvasViewport partner([Offset pan = Offset.zero]) => CanvasViewport(
    zoom: 0.75,
    panX: 34 + pan.dx,
    panY: 6 + pan.dy,
    rotationDegrees: 9,
  );

  /// An O.L's stack: [a] whole, then [b] with a wash over it at [opacity],
  /// cut to its box — every corner a part of a texel off the grid.
  List<ScreenStackPart> stackOf(
    EngineStackScreen a,
    EngineStackScreen b, {
    Offset pan = Offset.zero,
    int opacity = 30000,
    StackPaint wash = const StackColour(0x80FF8000),
  }) => [
    StackedScreen(a, viewport: live(pan), landing: fitted),
    StackedQuad(
      const (
        Offset(12.3, 8.6),
        Offset(150.7, 14.2),
        Offset(140.1, 90.4),
        Offset(20.5, 80.9),
      ),
      wash,
      viewport: live(pan),
      landing: fitted,
    ),
    StackedGroup(
      [StackedScreen(b, viewport: partner(pan), landing: fitted)],
      opacity: opacity,
      within: [
        StackedOutline(
          const (
            Offset(5.5, 5.25),
            Offset(240.75, 5.25),
            Offset(240.75, 120.5),
            Offset(5.5, 120.5),
          ),
          viewport: partner(pan),
          landing: fitted,
        ),
      ],
    ),
  ];

  /// Shows [parts] on [target]: what it asked of the engine — null where
  /// it drew nothing ([ScreenAsked]).
  ScreenAsk? askedOn(GpuSurface target, List<ScreenStackPart> parts) {
    ScreenAsked.forget();
    EngineStackScreen.showStack(parts, target, size, devicePixelRatio: 1);
    return ScreenAsked.last;
  }

  /// What [parts] show on a target drawn whole.
  int whole(List<ScreenStackPart> parts) {
    final (width, height) = size;
    final target = shownSurfaceOf(width, height);
    addTearDown(target.free);
    EngineStackScreen.showStack(parts, target, size, devicePixelRatio: 1);
    return target.fingerprint();
  }

  GpuSurface aTarget() {
    final (width, height) = size;
    final target = shownSurfaceOf(width, height);
    addTearDown(target.free);
    return target;
  }

  final allOfIt = size.$1 * size.$2;

  test('a stack shown again after the other cut was drawn on draws where '
      'it changed alone, and shows what a stack drawn whole shows', () {
    final a = screenOf(frameOf(cel(1), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(2), 'b', 0xFFF0E0D0));
    final target = aTarget();
    askedOn(target, stackOf(a, b));
    // The second screen's — a stroke on the partner's frame — alone.
    const stroke = (40, 30, 70, 52);
    unawaited(
      b.compose(
        frameOf(cel(2, marked: stroke), 'b', 0xFFF0E0D0),
        changed: const Rect.fromLTRB(40, 30, 70, 52),
      ),
    );

    final asked = askedOn(target, stackOf(a, b));

    expect(asked, isNotNull, reason: 'what the partner made again is drawn');
    expect(asked!.moved, isNull);
    // The tile it made again, turned and shrunk: some 18,000 of 33,000.
    expect(
      asked.texels,
      lessThan(allOfIt * 3 ~/ 5),
      reason: 'the tile made again, not the screen',
    );
    expect(target.fingerprint(), whole(stackOf(a, b)));
  });

  test('a stack both of whose cuts were drawn on, apart, draws round both '
      'and shows what a stack drawn whole shows', () {
    final a = screenOf(frameOf(cel(13), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(14), 'b', 0xFFF0E0D0));
    final target = aTarget();
    askedOn(target, stackOf(a, b));
    unawaited(
      a.compose(
        frameOf(cel(13, marked: (10, 10, 30, 30)), 'a', 0xFF30A060),
        changed: const Rect.fromLTRB(10, 10, 30, 30),
      ),
    );
    unawaited(
      b.compose(
        frameOf(cel(14, marked: (200, 90, 230, 110)), 'b', 0xFFF0E0D0),
        changed: const Rect.fromLTRB(200, 90, 230, 110),
      ),
    );

    askedOn(target, stackOf(a, b));

    expect(target.fingerprint(), whole(stackOf(a, b)));
  });

  // Another screen in the place of one the target holds is drawn where the
  // two hold their tiles apart: here another cel and paper on each tile,
  // so the world where it lands — the page panned 20 × 10 texels in, 200 ×
  // 128 of them —, and nothing of the room past it. Each laid through
  // first: of one still to be laid, the engine tells nothing at once.
  test('a stack of another screen in the same place is drawn where the two '
      'hold their tiles apart', () async {
    final a = screenOf(frameOf(cel(15), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(16), 'b', 0xFFF0E0D0));
    final c = screenOf(frameOf(cel(17), 'c', 0xFF2040C0));
    final target = aTarget();
    askedOn(target, stackOf(a, b));
    await engine.composite.engine.done();

    final asked = askedOn(target, stackOf(c, b));

    expect(asked?.texels, 200 * 128);
    expect(target.fingerprint(), whole(stackOf(c, b)));
  });

  // A picture on a sheet is shot into a raster and that laid on the page
  // (`ShownAsAPrint`): a step of a stroke goes through both.
  test('a stack laid on a screen of its own is what a target shows of it, a '
      'step at a time: laid again where it changed alone, and shown so', () {
    final a = screenOf(frameOf(cel(21), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(22), 'b', 0xFFF0E0D0));
    final raster = a.another();
    addTearDown(raster.free);
    void lay() => raster.layShown(stackOf(a, b), size, devicePixelRatio: 1);
    List<ScreenStackPart> laidAt(
      double wider,
      FilterQuality quality, {
      double? taller,
    }) => [
      StackedPrint(
        raster,
        size: CanvasSize(width: size.$1, height: size.$2),
        laid: Rect.fromLTWH(
          0,
          0,
          size.$1 * wider,
          size.$2 * (taller ?? wider),
        ),
        quality: quality,
      ),
    ];
    final asItIs = laidAt(1, FilterQuality.none);

    lay();
    final target = aTarget();
    askedOn(target, asItIs);
    expect(target.fingerprint(), whole(stackOf(a, b)));
    lay();
    expect(askedOn(target, asItIs), isNull, reason: 'nothing changed');

    // On the second tile of the first, which shows from 148 texels in: the
    // raster's second column of tiles alone, from 128.
    final before = target.fingerprint();
    unawaited(
      a.compose(
        frameOf(cel(21, marked: (140, 30, 190, 62)), 'a', 0xFF30A060),
        changed: const Rect.fromLTRB(140, 30, 190, 62),
      ),
    );
    lay();
    final asked = askedOn(target, asItIs);
    expect(asked, isNotNull);
    expect(asked!.texels, (220 - 128) * 150, reason: 'the tiles laid again');
    expect(target.fingerprint(), whole(stackOf(a, b)));
    expect(target.fingerprint(), isNot(before), reason: '⛔premise');

    // Another stack there, and another size.
    raster.layShown(stackOf(b, a), size, devicePixelRatio: 1);
    askedOn(target, asItIs);
    expect(target.fingerprint(), whole(stackOf(b, a)));
    raster.layShown(stackOf(b, a), (64, 48), devicePixelRatio: 1);
    expect(raster.bytes, lessThan(4 << 20), reason: 'of that size');

    lay();
    expect(
      whole(laidAt(1.5, FilterQuality.none)),
      isNot(whole(laidAt(1.5, FilterQuality.low))),
      reason: 'read as it is told to be',
    );
    expect(
      whole(laidAt(1, FilterQuality.none, taller: 0.5)),
      isNot(whole(laidAt(1, FilterQuality.none))),
      reason: 'as tall as it is told, apart from how wide',
    );
  });

  test('a group cut to an outline lays nothing past it: cut off the '
      'target, the stack is what is under the group', () {
    final a = screenOf(frameOf(cel(18), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(19), 'b', 0xFFF0E0D0));
    final offTheTarget = [
      StackedScreen(a, viewport: live(), landing: fitted),
      StackedGroup(
        [StackedScreen(b, viewport: partner(), landing: fitted)],
        within: [
          StackedOutline(
            const (
              Offset(-900, -900),
              Offset(-800, -900),
              Offset(-800, -800),
              Offset(-900, -800),
            ),
            viewport: partner(),
            landing: fitted,
          ),
        ],
      ),
    ];

    expect(
      whole(offTheTarget),
      whole([StackedScreen(a, viewport: live(), landing: fitted)]),
    );
  });

  test('a stack shown again with nothing made again draws nothing', () {
    final a = screenOf(frameOf(cel(3), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(4), 'b', 0xFFF0E0D0));
    final target = aTarget();
    askedOn(target, stackOf(a, b));

    expect(askedOn(target, stackOf(a, b)), isNull);
  });

  test('whether a target shows a stack already is asked of all of it: its '
      'screens, its cameras, and the texels asked for', () {
    final a = screenOf(frameOf(cel(1), 'a', 0xFFF4F1E8));
    final b = screenOf(frameOf(cel(2), 'b', 0xFFE8F1F4));
    final other = screenOf(frameOf(cel(3), 'a', 0xFFF4F1E8));
    final (width, height) = size;
    final all = (0, 0, width, height);
    final left = (0, 0, 100, height);
    final target = shownSurfaceOf(width, height);
    addTearDown(target.free);
    bool shows(
      List<ScreenStackPart> parts, {
      (int, int, int, int)? holding,
    }) => EngineStackScreen.isShownOn(parts, target, size, (
      devicePixelRatio: 1,
      corner: (0, 0),
      holding: holding ?? all,
    ));
    expect(shows(stackOf(a, b)), isFalse, reason: 'nothing is drawn on it');

    EngineStackScreen.showStack(
      stackOf(a, b),
      target,
      size,
      devicePixelRatio: 1,
      holding: left,
    );
    expect(shows(stackOf(a, b), holding: left), isTrue);
    expect(shows(stackOf(a, b)), isFalse, reason: 'it holds the left alone');

    askedOn(target, stackOf(a, other));
    askedOn(target, stackOf(a, b));
    expect(shows(stackOf(other, b), holding: left), isFalse);
    expect(
      shows(stackOf(a, b, pan: const Offset(3, 0)), holding: left),
      isFalse,
    );
    expect(shows(stackOf(a, b, opacity: 20000), holding: left), isFalse);
  });

  test('a stack panned by whole device pixels is moved, its '
      'quadrilaterals with it, and shows what one drawn whole shows', () {
    final a = screenOf(frameOf(cel(5), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(6), 'b', 0xFFF0E0D0));
    final target = aTarget();
    askedOn(target, stackOf(a, b));
    const pan = Offset(7, -3);

    final asked = askedOn(target, stackOf(a, b, pan: pan));

    expect(asked?.moved, (7, -3));
    expect(asked!.texels, lessThan(allOfIt ~/ 4), reason: 'what it uncovers');
    expect(target.fingerprint(), whole(stackOf(a, b, pan: pan)));
  });

  test('a stack whose cameras are not panned alike — its screens panned, '
      'a quadrilateral not — is drawn whole', () {
    final a = screenOf(frameOf(cel(7), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(8), 'b', 0xFFF0E0D0));
    final target = aTarget();
    askedOn(target, stackOf(a, b));
    const pan = Offset(7, -3);
    final panned = stackOf(a, b, pan: pan);
    final moved = [panned[0], stackOf(a, b)[1], panned[2]];

    final asked = askedOn(target, moved);

    expect(asked?.moved, isNull);
    expect(asked!.texels, allOfIt);
    expect(target.fingerprint(), whole(moved));
  });

  test('🚨a floor lies under the whole target, past what is laid over it and '
      'through it, and stays where a pan moves the stack over it', () {
    final a = screenOf(frameOf(cel(20), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(21), 'b', 0xFFF0E0D0));
    const floor = StackColour(0xFF204080);
    // All of it thinned: what it lays is seen through.
    StackedGroup thinned([Offset pan = Offset.zero]) =>
        StackedGroup(stackOf(a, b, pan: pan), opacity: 40000);
    List<ScreenStackPart> onIt([Offset pan = Offset.zero]) => [
      const StackedFloor(floor),
      thinned(pan),
    ];
    final (bare, target) = (aTarget(), aTarget());
    askedOn(bare, [thinned()]);
    askedOn(target, onIt());

    final (over, seen) = (bare.read(), target.read());
    var (through, past) = (0, 0);
    for (var at = 0; at < seen.length; at += 4) {
      final alpha = over[at + 3];
      if (alpha == 0) past += 1;
      if (alpha > 0 && alpha < 255) through += 1;
      expect(seen[at + 3], 255, reason: 'nothing is seen through both');
      for (final (channel, laid) in const [(0, 0x20), (1, 0x40), (2, 0x80)]) {
        expect(
          seen[at + channel],
          closeTo(over[at + channel] + laid * (255 - alpha) / 255, 2),
          reason: 'texel ${at ~/ 4}, channel $channel',
        );
      }
    }
    expect(through, greaterThan(0), reason: 'LIVENESS: seen through it');
    expect(past, greaterThan(1000), reason: 'LIVENESS: past it');

    const pan = Offset(9, -4);
    expect(askedOn(target, onIt(pan))?.moved, (9, -4));
    expect(target.fingerprint(), whole(onIt(pan)));
  });

  test('a floor that is a checker has its cells from where the view\'s '
      'corner stands on the target', () {
    final a = screenOf(frameOf(cel(22), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(23), 'b', 0xFFF0E0D0));
    const checker = StackChecker(
      light: 0xFFFFFFFF,
      dark: 0xFFCCCCCC,
      cell: 8,
    );
    Uint8List shown(List<ScreenStackPart> parts) {
      final target = aTarget();
      EngineStackScreen.showStack(
        parts,
        target,
        size,
        devicePixelRatio: 1,
        corner: (5, 3),
      );
      return target.read();
    }

    final over = shown(stackOf(a, b));
    final seen = shown([const StackedFloor(checker), ...stackOf(a, b)]);
    var past = 0;
    for (var at = 0; at < seen.length; at += 4) {
      if (over[at + 3] != 0) {
        continue;
      }
      past += 1;
      final (x, y) = (at ~/ 4 % size.$1, at ~/ 4 ~/ size.$1);
      final light = ((x - 5) / 8).floor() + ((y - 3) / 8).floor();
      expect(seen[at], light.isEven ? 0xFF : 0xCC, reason: '($x, $y)');
    }
    expect(past, greaterThan(1000), reason: 'LIVENESS: past what is over it');
  });

  test("a stack laying a checker — the target's own cells — is drawn "
      'whole when panned', () {
    final a = screenOf(frameOf(cel(9), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(10), 'b', 0xFFF0E0D0));
    const checker = StackChecker(
      light: 0xFFFFFFFF,
      dark: 0xFFCCCCCC,
      cell: 8,
    );
    final target = aTarget();
    askedOn(target, stackOf(a, b, wash: checker));
    const pan = Offset(5, 3);

    final asked = askedOn(target, stackOf(a, b, pan: pan, wash: checker));

    expect(asked?.moved, isNull);
    expect(asked!.texels, allOfIt);
    expect(
      target.fingerprint(),
      whole(stackOf(a, b, pan: pan, wash: checker)),
    );
  });

  // 🔬The window made smaller, 2026-12-31: a frame drawn onto the target of
  // the frame before last kept that one's cells, light where the window had
  // them dark.
  test('a checker is drawn anew where the view\'s corner alone stands '
      'elsewhere on the target', () {
    final a = screenOf(frameOf(cel(9), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(10), 'b', 0xFFF0E0D0));
    const checker = StackChecker(
      light: 0xFFFFFFFF,
      dark: 0xFFCCCCCC,
      cell: 8,
    );
    // The view's corner four texels on, and its cameras four back: each
    // lands on the texel it was on.
    void show(GpuSurface target, {required bool smaller}) =>
        EngineStackScreen.showStack(
          [
            const StackedFloor(checker),
            ...stackOf(a, b, pan: smaller ? const Offset(-4, 0) : Offset.zero),
          ],
          target,
          size,
          devicePixelRatio: 1,
          corner: (smaller ? 9 : 5, 3),
        );
    final target = aTarget();
    show(target, smaller: false);
    show(target, smaller: true);

    final afresh = aTarget();
    show(afresh, smaller: true);
    expect(target.fingerprint(), afresh.fingerprint());
  });

  test('a stack of another shape — the partner at another share — is '
      'drawn whole', () {
    final a = screenOf(frameOf(cel(11), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(12), 'b', 0xFFF0E0D0));
    final target = aTarget();
    askedOn(target, stackOf(a, b));

    final asked = askedOn(target, stackOf(a, b, opacity: 40000));

    expect(asked?.texels, allOfIt);
    expect(target.fingerprint(), whole(stackOf(a, b, opacity: 40000)));
  });

  test('a dim round a frame is moved by a pan with the stack under it, and is '
      'another round another frame or at another strength', () {
    final a = screenOf(frameOf(cel(13), 'a', 0xFF30A060));
    final b = screenOf(frameOf(cel(14), 'b', 0xFFF0E0D0));
    const frame = (
      Offset(30.4, 20.2),
      Offset(130.4, 20.2),
      Offset(130.4, 90.8),
      Offset(30.4, 90.8),
    );
    const carried = (
      Offset(33.4, 18.2),
      Offset(133.4, 18.2),
      Offset(133.4, 88.8),
      Offset(33.4, 88.8),
    );
    List<ScreenStackPart> dimmed(
      StackCorners corners, {
      Offset pan = Offset.zero,
      int dim = 0x80000000,
    }) => [
      ...stackOf(a, b, pan: pan),
      StackedAllBut(
        corners,
        dim,
        viewport: live(pan),
        landing: fitted,
      ),
    ];
    final target = aTarget();
    askedOn(target, dimmed(frame));

    expect(askedOn(target, dimmed(carried))?.texels, allOfIt);
    expect(target.fingerprint(), whole(dimmed(carried)));
    expect(askedOn(target, dimmed(carried)), isNull, reason: 'as it lies');

    const pan = Offset(7, -3);
    expect(askedOn(target, dimmed(carried, pan: pan))?.moved, (7, -3));
    expect(target.fingerprint(), whole(dimmed(carried, pan: pan)));

    final darker = dimmed(carried, pan: pan, dim: 0xA0000000);
    expect(askedOn(target, darker)?.texels, allOfIt);
    expect(target.fingerprint(), whole(darker));
  });
}
