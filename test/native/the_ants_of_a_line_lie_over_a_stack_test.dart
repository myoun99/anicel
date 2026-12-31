import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/core/display_filter.dart' show PictureLanding;
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/canvas_selection_region.dart';
import 'package:anicel/src/services/canvas_selection_shape.dart';
import 'package:anicel/src/ui/canvas/ants.dart';
import 'package:anicel/src/ui/canvas/ants_line.dart';
import 'package:anicel/src/ui/canvas/ants_round.dart';
import 'package:anicel/src/ui/canvas/ants_strip.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_offset.dart';
import 'package:anicel/src/ui/canvas/squares_met.dart';
import 'package:anicel/src/ui/debug/screen_asked.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';

import '../helpers/a_shown_surface.dart';
import '../helpers/engine_screen_pins.dart';

/// 🚨THE ANTS OF A LINE UNDER THE HAND LIE OVER THE CANVAS'S PICTURE
/// ([EngineStackScreen.showStack]'s `ants`): where and as the app draws them
/// over it, drawn again alone where they moved — and what a target shows so
/// is, byte for byte, what one drawn whole shows.
///
/// 🗣️유저 2026-12-31 (card an-outline-drawn-by-hand-keeps-up-with-the-
/// cursor): 「이건 거의 커서랑 동일한곳에 있을수준으로 빨라야할거같은데」.
void main() {
  // The letters read their faces from the bundle.
  TestWidgetsFlutterBinding.ensureInitialized();
  const canvas = CanvasSize(width: 512, height: 512);
  final engine = EngineScreenPins('the ants of a line lie over a stack');
  setUp(ScreenAsked.forget);
  tearDown(ScreenAsked.forget);

  /// A frame of an empty cel over [paper], laid on a screen of the engine's.
  EngineStackScreen screenOver(int paper) {
    final screen = EngineStackScreen(engine.composite, engine.letters);
    addTearDown(screen.free);
    unawaited(
      screen.compose(
        stackedFrameOf(
          [
            const CompositeLeaf(
              CanvasLayerImageRequest(
                frameKey: BrushFrameKey(
                  projectId: ProjectId('p'),
                  trackId: TrackId('t'),
                  cutId: CutId('c'),
                  layerId: LayerId('l'),
                  pictureId: PictureId.first(FrameId('f')),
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
          surfaceOf: (_) => BitmapSurface(canvasSize: canvas),
        ),
      ),
    );
    return screen;
  }

  const size = (480, 400);
  final (width, height) = size;
  final view = CanvasViewport(zoom: 1.25, panX: -20, panY: 12);

  List<ScreenStackPart> stackOf(EngineStackScreen screen, CanvasViewport view) =>
      [
        const StackedFloor(StackColour(0xFF204080)),
        StackedScreen(screen, viewport: view, landing: PictureLanding.fitted),
      ];

  GpuSurface aTarget() {
    final target = shownSurfaceOf(width, height);
    addTearDown(target.free);
    return target;
  }

  /// Shows the stack on [target] with [ants] over it: what it asked of the
  /// engine, null where it drew nothing.
  ScreenAsk? askedOn(
    GpuSurface target,
    EngineStackScreen screen, {
    AntsOver? ants,
    CanvasViewport? through,
    GpuSurface? last,
    GpuSheets Function(GpuEngine engine)? sheetsOn,
    double devicePixelRatio = 1,
  }) {
    ScreenAsked.forget();
    EngineStackScreen.showStack(
      stackOf(screen, through ?? view),
      target,
      size,
      devicePixelRatio: devicePixelRatio,
      last: last,
      ants: ants,
      sheetsOn: sheetsOn,
    );
    return ScreenAsked.last;
  }

  int whole(
    EngineStackScreen screen, {
    AntsOver? ants,
    CanvasViewport? through,
  }) {
    final target = aTarget();
    askedOn(target, screen, ants: ants, through: through);
    return target.fingerprint();
  }

  CanvasPoint flower(int i) {
    final angle = i / 60;
    final out = 90 + 60 * math.sin(i / 17);
    return CanvasPoint(
      x: 210 + out * math.cos(angle),
      y: 170 + out * math.sin(angle),
    );
  }

  /// A lasso of [length] points round to where it began, on [strip].
  AntsLine lasso(AntsStrip strip, int length) => AntsLine(
    strip,
    length: length,
    then: [strip.line.first],
    closed: true,
  );
  AntsStrip flowerOf(int length) =>
      AntsStrip([for (var i = 0; i < length; i += 1) flower(i)]);

  final allOfIt = width * height;

  /// An ellipse with a hole in it, and a box apart.
  final selected = CanvasSelectionRegion([
    CanvasSelectionStep.copies([
      CanvasSelectionShape.ellipse(left: 100, top: 60, right: 280, bottom: 260),
      CanvasSelectionShape.rect(left: 60, top: 90, right: 90, bottom: 210),
    ], SelectionCombineMode.replace),
    CanvasSelectionStep.copies([
      CanvasSelectionShape.rect(left: 150, top: 120, right: 230, bottom: 200),
    ], SelectionCombineMode.subtract),
  ]);
  AntsRound aRound() => AntsRound(selected);

  test('🚨a selection\'s ants that march are drawn again on the squares they '
      'lie on alone, a line in the hand beside them, and show what a target '
      'drawn whole shows', () {
    final screen = screenOver(0xFFE0E4E8);
    final target = aTarget();
    askedOn(target, screen);
    final bare = target.fingerprint();
    final round = aRound();
    final strip = flowerOf(40);
    for (var step = 1; step <= 12; step += 1) {
      strip.line.add(flower(39 + step));
      AntsOver ants(List<Ants> all) =>
          AntsOver(all, view: view, phase: step * 0.7);
      final asked = askedOn(
        target,
        screen,
        ants: ants([round, if (step.isEven) lasso(strip, 40 + step)]),
      );
      expect(asked!.moved, isNull);
      expect(asked.texels, lessThan(allOfIt * 3 ~/ 4));
      final fresh = aTarget();
      askedOn(
        fresh,
        screen,
        ants: ants([
          aRound(),
          if (step.isEven) lasso(flowerOf(40 + step), 40 + step),
        ]),
      );
      expect(target.fingerprint(), fresh.fingerprint(), reason: '$step');
    }
    askedOn(target, screen);
    expect(target.fingerprint(), bare);
  });

  for (final (said, sheeted) in const [
    ('from a view\'s sheets', true),
    ('by the walk', false),
  ]) {
    group('drawn $said,', () {
      GpuSheets Function(GpuEngine engine)? sheets() {
        GpuSheets? kept;
        addTearDown(() => kept?.free());
        return sheeted ? (engine) => kept ??= GpuSheets(engine) : null;
      }

      test('🚨a line that grows and marches is drawn again on the squares it '
          'lies on alone, and shows what one drawn whole shows', () {
        final screen = screenOver(0xFFE0E4E8);
        final target = aTarget();
        final sheetsOn = sheets();
        askedOn(target, screen, sheetsOn: sheetsOn);
        final strip = AntsStrip([flower(0), flower(1), flower(2)]);
        for (var length = 4; length <= 300; length += 1) {
          strip.line.add(flower(length - 1));
          if (length % 37 != 0) {
            continue;
          }
          final ants = AntsOver(
            [lasso(strip, length)],
            view: view,
            phase: (length % 9).toDouble(),
          );
          final asked = askedOn(target, screen, ants: ants, sheetsOn: sheetsOn);
          expect(asked, isNotNull);
          expect(asked!.moved, isNull);
          expect(asked.texels, lessThan(allOfIt * 3 ~/ 4));
          final fresh = aTarget();
          askedOn(
            fresh,
            screen,
            ants: AntsOver(
              [lasso(flowerOf(length), length)],
              view: view,
              phase: ants.phase,
            ),
            sheetsOn: sheetsOn,
          );
          expect(target.fingerprint(), fresh.fingerprint(), reason: '$length');
        }
      });
    });
  }

  test('🚨a line that is gone leaves what was under it, one that stands as it '
      'stood draws nothing, and one alone draws its thread', () {
    final screen = screenOver(0xFFE0E4E8);
    final target = aTarget();
    askedOn(target, screen);
    final bare = target.fingerprint();
    AntsOver across() => AntsOver(
      [
        AntsLine(
          AntsStrip([CanvasPoint(x: 40, y: 40), CanvasPoint(x: 300, y: 44)]),
          length: 2,
        ),
      ],
      view: view,
      phase: 2,
    );

    final asked = askedOn(target, screen, ants: across());
    expect(target.fingerprint(), isNot(bare), reason: '⛔premise');
    expect(asked!.texels, lessThan(allOfIt ~/ 3));
    expect(askedOn(target, screen, ants: across()), isNull);

    // The same line marched on, and seen through another view than its stack.
    for (final (phase, seen) in [
      (3.0, view),
      (3.0, view.copyWith(panX: view.panX + 1)),
    ]) {
      final before = target.fingerprint();
      final moved = AntsOver(across().all, view: seen, phase: phase);
      expect(askedOn(target, screen, ants: moved), isNotNull);
      expect(target.fingerprint(), isNot(before));
      expect(target.fingerprint(), whole(screen, ants: moved));
    }

    askedOn(target, screen);
    expect(target.fingerprint(), bare);
    expect(askedOn(target, screen), isNull);
  });

  test('🚨panned with what is under it, it is drawn where it was moved to and '
      'where it lies now', () {
    final screen = screenOver(0xFFE0E4E8);
    final target = aTarget();
    AntsOver ants(CanvasViewport view, int length) =>
        AntsOver([lasso(flowerOf(length), length)], view: view, phase: 0);
    askedOn(target, screen, ants: ants(view, 200));
    final panned = view.copyWith(panX: view.panX + 13, panY: view.panY - 70);

    final asked = askedOn(
      target,
      screen,
      ants: ants(panned, 260),
      through: panned,
    );

    expect(asked!.moved, (13, -70));
    expect(
      target.fingerprint(),
      whole(screen, ants: ants(panned, 260), through: panned),
    );
  });

  /// A line down the canvas at [x].
  AntsLine downAt(double x) => AntsLine(
    AntsStrip([CanvasPoint(x: x, y: 30), CanvasPoint(x: x, y: 290)]),
    length: 2,
  );

  test('🚨panned, what it left behind goes from where the pan took it', () {
    final screen = screenOver(0xFFE0E4E8);
    final target = aTarget();
    AntsOver at(double x, CanvasViewport view) =>
        AntsOver([downAt(x)], view: view, phase: 0);
    askedOn(target, screen, ants: at(60, view));
    final panned = view.copyWith(panX: view.panX + 130);

    askedOn(target, screen, ants: at(320, panned), through: panned);

    expect(
      target.fingerprint(),
      whole(screen, ants: at(320, panned), through: panned),
    );
  });

  test('🚨on a target that holds a part of the stack, it is drawn again in '
      'that part alone', () {
    final screen = screenOver(0xFFE0E4E8);
    final target = aTarget();
    ScreenAsk? asked(double x) {
      ScreenAsked.forget();
      EngineStackScreen.showStack(
        stackOf(screen, view),
        target,
        size,
        devicePixelRatio: 1,
        holding: (0, 0, 200, 100),
        ants: AntsOver([downAt(x)], view: view, phase: 0),
      );
      return ScreenAsked.last;
    }

    asked(300);
    expect(asked(310), isNull, reason: 'past what it holds');
    final into = asked(100);
    expect(into!.texels, lessThanOrEqualTo(SquaresMet.side * 2 * 100));
  });

  test('🚨on a target that takes the frame before\'s, it is drawn where that '
      'one had it and where it is now', () {
    final screen = screenOver(0xFFE0E4E8);
    final (before, target) = (aTarget(), aTarget());
    AntsOver ants(int length) =>
        AntsOver([lasso(flowerOf(length), length)], view: view, phase: 4);
    askedOn(before, screen, ants: ants(120));

    final asked = askedOn(target, screen, ants: ants(200), last: before);

    expect(asked!.moved, (0, 0));
    expect(asked.texels, lessThan(allOfIt * 3 ~/ 4));
    expect(target.fingerprint(), whole(screen, ants: ants(200)));
  });

  test('🚨lies where the app\'s own drawing of it lies, light and dark alike, '
      'whatever the view and the display', () async {
    /// [view] panned to have the line in the middle of the target.
    CanvasViewport inTheMiddle(CanvasViewport view, double ratio) {
      final at = view.canvasToViewportOffset(CanvasPoint(x: 210, y: 170));
      return view.copyWith(
        panX: width / 2 / ratio - at.dx,
        panY: height / 2 / ratio - at.dy,
      );
    }

    // Over black what it draws is its light, and over white its dark.
    final black = screenOver(0xFF000000);
    final white = screenOver(0xFFFFFFFF);
    final shownBy = [
      // Not on the texels' own edges: the app's test canvas gives those to
      // the texels on both sides.
      (CanvasViewport(panX: 0.3, panY: 0.4), 1.0, 0.0),
      (view, 1.0, 3.0),
      (CanvasViewport(zoom: 0.8, panX: 10, panY: 20), 2.0, 1.5),
      (
        inTheMiddle(
          CanvasViewport(zoom: 0.7, rotationDegrees: 31, flipHorizontal: true),
          1.5,
        ),
        1.5,
        7.0,
      ),
    ];
    for (final (Ants line, (view, ratio, phase)) in [
      for (final shown in shownBy) ...[
        (lasso(flowerOf(330), 330), shown),
        (aRound(), shown),
      ],
    ]) {
      Uint8List over(EngineStackScreen screen, {bool bare = false}) {
        final target = aTarget();
        askedOn(
          target,
          screen,
          through: view,
          devicePixelRatio: ratio,
          ants: bare ? null : AntsOver([line], view: view, phase: phase),
        );
        return target.read();
      }

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder)..scale(ratio);
      line.paint(canvas, view: view, phase: phase);
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, height);
      final app = (await image.toByteData())!.buffer.asUint8List();
      image.dispose();
      picture.dispose();

      final (bareBlack, overBlack) = (over(black, bare: true), over(black));
      final (bareWhite, overWhite) = (over(white, bare: true), over(white));
      var (appLight, appDark) = (0.0, 0.0);
      var (engineLight, engineDark) = (0.0, 0.0);
      // How much of its dark lies on another texel than the app's.
      var elsewhere = 0.0;
      var astray = 0;
      bool drawnBy(Uint8List app, int x, int y) {
        for (var dy = -1; dy <= 1; dy += 1) {
          for (var dx = -1; dx <= 1; dx += 1) {
            final (atX, atY) = (x + dx, y + dy);
            if (atX >= 0 &&
                atX < width &&
                atY >= 0 &&
                atY < height &&
                app[(atY * width + atX) * 4 + 3] > 0) {
              return true;
            }
          }
        }
        return false;
      }

      for (var y = 0; y < height; y += 1) {
        for (var x = 0; x < width; x += 1) {
          final at = (y * width + x) * 4;
          final alpha = app[at + 3] / 255;
          final light = app[at] / 255;
          appLight += light;
          appDark += alpha - light;
          final toLight = overBlack[at] - bareBlack[at];
          final toDark = bareWhite[at] - overWhite[at];
          engineLight += toLight / 255;
          engineDark += toDark / 255;
          elsewhere += (toDark / 255 - (alpha - light)).abs();
          if (toLight + toDark > 24 && !drawnBy(app, x, y)) {
            astray += 1;
          }
        }
      }
      final said = '${line.runtimeType} $view × $ratio';
      expect(astray, 0, reason: said);
      expect(appLight, greaterThan(300), reason: '⛔premise: $said');
      expect(engineDark, closeTo(appDark, appDark * 0.05), reason: said);
      expect(engineLight, closeTo(appLight, appLight * 0.05), reason: said);
      // A dash in another's place is all of it elsewhere, twice over; an edge
      // softened by four samples and by what it covers, a part of it.
      expect(elsewhere, lessThan(appDark * 0.8), reason: said);
    }
  });
}
