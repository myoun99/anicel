import 'dart:ui' as ui show SceneBuilder;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_gpu_settings.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/native/beneath_the_window.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/tool_cursor_look.dart';
import 'package:anicel/src/ui/brush/tool_cursor_sprite.dart';
import 'package:anicel/src/ui/canvas/picture_up_view.dart';

import '../helpers/a_shown_surface.dart';
import '../helpers/brush_canvas_fixture.dart';
import '../helpers/layers_added_again.dart';
import '../helpers/settle_async.dart';

/// 🚨★★★WHERE THE CANVAS'S PICTURE IS SEEN BENEATH THE WINDOW, SO IS THE
/// CURSOR THE APP DRAWS OVER IT — moved in no frame of the app's (card
/// the-line-stands-within-ten-ms-of-the-pen). 🗣️유저 2026-12-25: 「펜
/// 따라오는거 1자리수도 가능한가? 진짜 극한으로하면」.
void main() {
  // What was laid over, where it stood each time — nowhere where null —, how
  // often one was opened and let go of, and whether the compositor takes it.
  final laid = <SmallPicture>[];
  final stood = <PlaceBeneath?>[];
  var opened = 0;
  var freed = 0;
  var takes = true;
  var there = true;

  // What the canvas's own layer, below the cursor's, does in each frame.
  void Function()? asTheFrameIsPutTogether;

  late PicturesUpTogether canvas;
  late ValueNotifier<Offset?> aim;

  setUp(() {
    laid.clear();
    stood.clear();
    (opened, freed, takes, there) = (0, 0, true, true);
    asTheFrameIsPutTogether = null;
    canvas = PicturesUpTogether();
    aim = ValueNotifier(const Offset(40, 30));
    AppGpu.settings.value = const AppGpuSettings(beneathTheWindow: true);
    BeneathTheWindow.debugOpen = (_) => (
      show: (_, _, {required marked}) {},
      reads: (_, _) => Future.value(true),
      look: () => Future.value(true),
      over: () {
        opened += 1;
        return there
            ? (
                lays: laid.add,
                stands: (corner) {
                  stood.add(corner);
                  return takes;
                },
                free: () => freed += 1,
              )
            : null;
      },
      free: () {},
    );
    BeneathTheWindow.debugFind(null);
  });
  tearDown(() {
    BeneathTheWindow.debugForget();
    AppGpu.debugReset();
    aim.dispose();
  });

  const sprite = ValueKey<String>('the sprite');
  const below = ValueKey<String>('the canvas');
  const window = ValueKey<String>('the window');

  /// A sprite of [side] by [side], its point in its middle, over a canvas of
  /// 200 by 100 at (10, 20) of the window.
  Future<void> shows(
    WidgetTester tester, {
    double side = 8,
    Color colour = const Color(0xFF00FF00),
    bool goesBeneath = true,
  }) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: window,
        child: ColoredBox(
          color: const Color(0xFFFFFFFF),
          child: Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: 10, top: 20),
              child: SizedBox(
                width: 200,
                height: 100,
                child: _TheCanvas(
                  key: below,
                  asTheFrameIsPutTogether: () =>
                      asTheFrameIsPutTogether?.call(),
                  child: ToolCursorSprite(
                    key: sprite,
                    position: aim,
                    look: ToolCursorLook(
                      key: (side, colour),
                      painter: _Filled(colour),
                      extent: Size.square(side),
                      hotspot: Offset(side / 2, side / 2),
                    ),
                    over: goesBeneath ? canvas : null,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  /// Whether the app's frame up has the sprite's [colour] in it.
  Future<bool> inTheFrame(
    WidgetTester tester, {
    Color colour = const Color(0xFF00FF00),
  }) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(window),
    );
    final bytes = await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData();
      image.dispose();
      return bytes!;
    });
    final wanted = [
      (colour.r * 255).round(),
      (colour.g * 255).round(),
      (colour.b * 255).round(),
    ];
    final pixels = bytes!.buffer.asUint8List();
    for (var at = 0; at < pixels.length; at += 4) {
      if (pixels[at] == wanted[0] &&
          pixels[at + 1] == wanted[1] &&
          pixels[at + 2] == wanted[2]) {
        return true;
      }
    }
    return false;
  }

  /// The canvas's picture comes to be seen beneath, and the look is made for
  /// there.
  Future<void> goesBeneath(WidgetTester tester) async {
    canvas
      ..mayLayAHole = true
      ..seenBeneath = true;
    tester.renderObject(find.byKey(sprite)).markNeedsPaint();
    await tester.pump();
    expect(
      await settleAsync(tester, () => stood.isNotEmpty),
      isTrue,
      reason: '⛔premise: it stands over the canvas\'s picture',
    );
  }

  Future<void> atOneToOne(WidgetTester tester, [double ratio = 1]) async {
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('while the app\'s frames show the canvas, they show the cursor: '
      'nothing is made for beneath', (tester) async {
    await atOneToOne(tester);
    await shows(tester);
    aim.value = const Offset(60, 30);
    expect(SchedulerBinding.instance.hasScheduledFrame, isTrue);
    await tester.pump();
    expect(await inTheFrame(tester), isTrue);
    expect(opened, 0);
  });

  testWidgets('🎯a cursor over a canvas seen beneath the window stands there '
      'too, in none of the app\'s frames, and a move asks for none', (
    tester,
  ) async {
    await atOneToOne(tester);
    await shows(tester);
    await goesBeneath(tester);

    expect(await inTheFrame(tester), isFalse);
    expect(laid, hasLength(1));
    expect((laid.single.width, laid.single.height), (8, 8));
    expect(laid.single.texels, [
      for (var n = 0; n < 64; n += 1) ...[0, 255, 0, 255],
    ]);
    // The canvas at (10, 20), the aim at (40, 30) and the look's point at
    // (4, 4) of it.
    expect(stood.last, (x: 46, y: 46));

    await tester.pumpAndSettle();
    stood.clear();
    aim.value = const Offset(60.4, 31.6);
    aim.value = const Offset(70, 32);
    expect(SchedulerBinding.instance.hasScheduledFrame, isFalse);
    expect(stood, [(x: 66, y: 48), (x: 76, y: 48)]);
    expect(laid, hasLength(1), reason: 'moved, not laid again');
  });

  testWidgets('it is made in the screen\'s pixels and stands on one', (
    tester,
  ) async {
    await atOneToOne(tester, 1.5);
    await shows(tester);
    await goesBeneath(tester);
    expect((laid.single.width, laid.single.height), (12, 12));
    expect(stood.last, (x: 69, y: 69));
  });

  for (final (said, lies) in [
    (' from its hole', true),
    (', painted with none', false),
  ]) {
    testWidgets('🚨in the very frame the canvas rises$said, so does the '
        'cursor, where it is by then', (tester) async {
      await atOneToOne(tester);
      await shows(tester);
      await goesBeneath(tester);
      aim.value = const Offset(90, 40);
      expect(await inTheFrame(tester), isFalse, reason: '⛔premise');

      canvas
        ..mayLayAHole = lies
        ..seenBeneath = false;
      expect(await inTheFrame(tester), isTrue);
      stood.clear();
      aim.value = const Offset(100, 40);
      expect(SchedulerBinding.instance.hasScheduledFrame, isTrue);
      expect(stood, isEmpty, reason: 'the app\'s frames show it');
    });
  }

  testWidgets('🚨another look takes the place of the one that stands, which '
      'stands till it is made', (tester) async {
    await atOneToOne(tester);
    await shows(tester);
    await goesBeneath(tester);

    const red = Color(0xFFFF0000);
    await shows(tester, side: 12, colour: red);
    expect(await inTheFrame(tester, colour: red), isFalse);
    expect(
      await settleAsync(tester, () => laid.length == 2),
      isTrue,
      reason: 'LIVENESS: the new look is made',
    );
    expect((laid.last.width, laid.last.height), (12, 12));
    expect(laid.last.texels.take(4), [255, 0, 0, 255]);
    expect(stood.last, (x: 44, y: 44), reason: 'by its own point');
    await tester.pumpAndSettle();
    expect(await inTheFrame(tester, colour: red), isFalse);
  });

  testWidgets('it goes with its aim, and comes back with it', (tester) async {
    await atOneToOne(tester);
    await shows(tester);
    await goesBeneath(tester);
    aim.value = null;
    expect(stood.last, isNull);
    await tester.pump();

    aim.value = const Offset(20, 20);
    await tester.pump();
    expect(stood.last, (x: 26, y: 36));
    expect(await inTheFrame(tester), isFalse);
    expect(laid, hasLength(1), reason: 'the look is as it was');
  });

  testWidgets('it goes with its tool, taken off', (tester) async {
    await atOneToOne(tester);
    await shows(tester);
    await goesBeneath(tester);
    await tester.pumpWidget(const SizedBox());
    expect(stood.last, isNull);
  });

  testWidgets('🚨a canvas that left leaves no cursor to the next that goes '
      'beneath', (tester) async {
    await atOneToOne(tester);
    await shows(tester);
    await goesBeneath(tester);
    final screen = Object();
    final picture = shownSurfaceOf(4, 4);
    addTearDown(picture.free);
    BeneathTheWindow.show(screen, null, picture, (x: 0, y: 0));
    canvas.seenBeneath = false;
    BeneathTheWindow.left(screen);
    Object? found = 'not told';
    BeneathTheWindow.onceFree(() => found = stood.last);
    await tester.pumpAndSettle();
    expect(found, isNull);
  });

  /// The canvas's picture is the app's frames' again, the cursor with it.
  Future<void> rises(WidgetTester tester) async {
    canvas
      ..mayLayAHole = false
      ..seenBeneath = false;
    tester.renderObject(find.byKey(sprite)).markNeedsPaint();
    await tester.pump();
    expect(await inTheFrame(tester), isTrue, reason: '⛔premise: it rose');
  }

  testWidgets('🚨over a canvas the app\'s frames show, one that stands is '
      'handed to the engine once, and all around it', (tester) async {
    await atOneToOne(tester);
    await shows(tester);
    await tester.pump();
    expect(layersAddedAgain(tester), isEmpty);

    await goesBeneath(tester);
    await rises(tester);
    // Its image was taken: the frame after that is a whole one.
    tester.binding.scheduleFrame();
    await tester.pump();
    expect(layersAddedAgain(tester), isEmpty, reason: 'and risen again');
  });

  testWidgets('🚨in the very frame that lays the hole again, the cursor goes '
      'beneath with it', (tester) async {
    await atOneToOne(tester);
    await shows(tester);
    await goesBeneath(tester);
    await rises(tester);
    stood.clear();

    // The canvas's box is painted; its layer says the rest as the frame is
    // put together.
    canvas.mayLayAHole = true;
    asTheFrameIsPutTogether = () => canvas.seenBeneath = true;
    tester.renderObject(find.byKey(below)).markNeedsPaint();
    await tester.pump();
    expect(canvas.seenBeneath, isTrue, reason: '⛔premise');
    expect(stood, [(x: 46, y: 46)]);
    expect(await inTheFrame(tester), isFalse);
  });

  testWidgets('🚨one that lost its aim while the canvas was the app\'s frames\' '
      'is not there as the canvas is seen beneath again', (tester) async {
    await atOneToOne(tester);
    await shows(tester);
    await goesBeneath(tester);
    await rises(tester);
    aim.value = null;
    await tester.pump();
    expect(stood.last, isNull);
  });

  testWidgets('🚨nor one whose tool was taken off meanwhile', (tester) async {
    await atOneToOne(tester);
    await shows(tester);
    await goesBeneath(tester);
    await rises(tester);
    await tester.pumpWidget(const SizedBox());
    expect(stood.last, isNull);
  });

  testWidgets('🚨one grown larger than the canvas is the app\'s frames\' from '
      'there on, and none of what it was is left beneath', (tester) async {
    await atOneToOne(tester);
    await shows(tester);
    await goesBeneath(tester);
    await shows(tester, side: 202);
    await tester.pump();
    expect(stood.last, isNull);
    expect(await inTheFrame(tester), isTrue);
  });

  for (final (said, hinders) in <(String, void Function())>[
    ('where no picture can stand over the canvas\'s', () => there = false),
    ('where the compositor takes none', () => takes = false),
  ]) {
    testWidgets('🚨$said, the app\'s frames show the cursor', (tester) async {
      hinders();
      await atOneToOne(tester);
      await shows(tester);
      canvas
        ..mayLayAHole = true
        ..seenBeneath = true;
      tester.renderObject(find.byKey(sprite)).markNeedsPaint();
      await tester.pump();
      expect(
        await settleAsync(tester, () => opened > 0),
        isTrue,
        reason: 'LIVENESS: it was asked',
      );
      await tester.pumpAndSettle();
      expect(await inTheFrame(tester), isTrue);
      aim.value = const Offset(60, 30);
      expect(SchedulerBinding.instance.hasScheduledFrame, isTrue);
      await tester.pump();
      expect(opened, 1, reason: 'asked once');
      expect(freed, there ? 1 : 0);
    });
  }

  testWidgets('a cursor larger than the canvas is the app\'s frames\'', (
    tester,
  ) async {
    await atOneToOne(tester);
    await shows(tester, side: 201);
    canvas
      ..mayLayAHole = true
      ..seenBeneath = true;
    tester.renderObject(find.byKey(sprite)).markNeedsPaint();
    final painted = _Filled.painted;
    await tester.pumpAndSettle();
    expect(_Filled.painted, painted + 1, reason: 'no pixels are made of it');
    expect(await inTheFrame(tester), isTrue);
    expect(opened, 0);
  });

  for (final (cursor, tool, key) in const [
    (DrawingCursor.brush, CanvasTool.brush, 'brush-cursor-overlay'),
    (DrawingCursor.pen, CanvasTool.brush, 'pen-cursor-overlay'),
    (DrawingCursor.crosshair, CanvasTool.eraser, 'crosshair-cursor-overlay'),
    (DrawingCursor.crosshair, CanvasTool.fill, 'fill-cursor-icon'),
  ]) {
    testWidgets('🚨on the canvas panel the $key goes over the panel\'s own '
        'pictures', (tester) async {
      final settings = AppInput.settings.value;
      addTearDown(() => AppInput.settings.value = settings);
      AppInput.settings.value = settings.copyWith(drawingCursor: cursor);
      final frameKeys = BrushCanvasFixture.createFrameKeys();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BrushCanvasPanel(
              coordinator: BrushCanvasFixture.createCoordinator(
                frameKeys: frameKeys,
              ),
              availableFrameKeys: frameKeys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              brushToolState: ValueNotifier(
                BrushToolState.defaults.copyWith(tool: tool),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final sprite = find.byKey(ValueKey<String>(key));
      expect(
        tester.widget<ToolCursorSprite>(sprite).over,
        same(PictureUpViewScope.togetherOf(tester.element(sprite))),
      );
      expect(tester.widget<ToolCursorSprite>(sprite).over, isNotNull);
    });
  }
}

/// Lays a layer below its child's that is told as each frame is put together
/// it is painted in.
class _TheCanvas extends SingleChildRenderObjectWidget {
  const _TheCanvas({
    super.key,
    required this.asTheFrameIsPutTogether,
    super.child,
  });

  final void Function() asTheFrameIsPutTogether;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTheCanvas(asTheFrameIsPutTogether);
}

class _RenderTheCanvas extends RenderProxyBox {
  _RenderTheCanvas(this._told);

  final void Function() _told;

  @override
  void paint(PaintingContext context, Offset offset) {
    context.addLayer(_TellsAsItIsAdded(_told));
    super.paint(context, offset);
  }
}

class _TellsAsItIsAdded extends ContainerLayer {
  _TellsAsItIsAdded(this._told);

  final void Function() _told;

  @override
  void addToScene(ui.SceneBuilder builder) {
    _told();
    super.addToScene(builder);
  }
}

class _Filled extends CustomPainter {
  /// How many times one was painted, for the app's frames or for pixels.
  static int painted = 0;

  const _Filled(this.colour);

  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    painted += 1;
    canvas.drawRect(Offset.zero & size, Paint()..color = colour);
  }

  @override
  bool shouldRepaint(_Filled oldDelegate) => oldDelegate.colour != colour;
}
