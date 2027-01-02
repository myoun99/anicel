import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/onion_skin_settings.dart';
import 'package:anicel/src/native/lost_screen.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/tools_panel.dart';
import 'package:anicel/src/ui/debug/frame_stats.dart';
import 'package:anicel/src/ui/debug/frame_stats_readout.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/debug/repaint_cause.dart';
import 'package:anicel/src/ui/panels/onion_skin_panel.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart';
import 'package:anicel/src/ui/widgets/live_sheet.dart';
import 'package:anicel/src/ui/widgets/raster_grid_fit.dart';
import 'package:anicel/src/ui/widgets/static_raster.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';
import 'package:anicel/src/ui/widgets/tick_layer.dart';

import '../../helpers/raster_parity.dart';

/// A dock region drawn from ONE image while it stays the same
/// (유저 2026-09-25, raster-cache-when-still-Q1: 「가만히 있는 동안만 한
/// 장으로」) — and painted again the very frame anything in it changes.
///
/// The second half is the whole contract. A region that keeps drawing an
/// old image shows the user a panel that did not react, and nothing about
/// the pixels says so. So every way a region's content can change without
/// its own paint running — a nested boundary repainting, a layer property
/// moving, an ancestor moving it — is driven here and must show on the
/// next frame.
const double _left = 20;
const double _top = 20;
const double _width = 240;
const double _height = 200;

RenderStillRaster _region(WidgetTester tester) =>
    tester.renderObject<RenderStillRaster>(find.byType(StillRaster));

/// One frame with nothing asked of it — what a stroke on the canvas gives
/// every region beside it. A test binding draws a frame only when one was
/// asked for, and a region counts its stillness in frames.
Future<void> _frame(WidgetTester tester) async {
  tester.binding.scheduleFrame();
  await tester.pump();
}

/// Frames until the region draws from its image, and no more.
Future<void> _untilImage(WidgetTester tester) async {
  for (var i = 0; i < StillRaster.maxStillFrames * 2; i += 1) {
    if (_region(tester).debugDrawnFromImage) {
      return;
    }
    await _frame(tester);
  }
}

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  Key? key,
  double left = _left,
}) =>
    pumpSurface(
      tester,
      StillRaster(key: key, debugLabel: 'test', child: child),
      left: left,
      width: _width,
      height: _height,
    );

/// How many images have been made and let go of since a test began to count.
int _made = 0;
int _gone = 0;

const _red = Color(0xFFE53935);
const _blue = Color(0xFF1E88E5);
const _green = Color(0xFF43A047);

/// An `outer` region holding an `inner` one on a ground of its own, and a
/// region `beside` them, all still at once — the outer one first in the order
/// they paint, the inner one before the one beside, which holds [beside].
Future<void> _pumpInnerAndBeside(WidgetTester tester, {Widget? beside}) {
  return pumpSurface(
    tester,
    Row(
      // Stretched, for the reason the frame apart test gives.
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: StillRaster(
            debugLabel: 'outer',
            child: ColoredBox(
              color: _green,
              child: StillRaster(debugLabel: 'inner', child: _box()),
            ),
          ),
        ),
        Expanded(
          child: StillRaster(
            debugLabel: 'beside',
            child: beside ?? _box(color: _blue),
          ),
        ),
      ],
    ),
    left: _left,
    width: _width,
    height: _height,
  );
}

/// The regions on screen, by their labels.
Map<String, RenderStillRaster> _regionsByLabel(WidgetTester tester) => {
  for (final region in tester.renderObjectList<RenderStillRaster>(
    find.byType(StillRaster),
  ))
    region.debugLabel: region,
};

/// A box that is its own repaint boundary, so a property of a layer ABOVE
/// it can change while its picture stays exactly the one it was.
/// How a region is moved: its scroll view's offset, its own place, or the
/// place of a boundary above it.
enum _Moved { scrolled, itself, byAncestor }

Widget _box({Color color = _red}) =>
    RepaintBoundary(child: ColoredBox(color: color));

class _Fill extends CustomPainter {
  _Fill(this.color) : super(repaint: color);

  final ValueNotifier<Color> color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = color.value);
  }

  @override
  bool shouldRepaint(_Fill oldDelegate) => oldDelegate.color != color;
}

class _RectClip extends CustomClipper<Rect> {
  const _RectClip(this.inset);

  final double inset;

  @override
  Rect getClip(Size size) => (Offset.zero & size).deflate(inset);

  @override
  bool shouldReclip(_RectClip oldClipper) => oldClipper.inset != inset;
}

class _PathClip extends CustomClipper<Path> {
  const _PathClip(this.inset);

  final double inset;

  @override
  Path getClip(Size size) =>
      Path()..addOval((Offset.zero & size).deflate(inset));

  @override
  bool shouldReclip(_PathClip oldClipper) => oldClipper.inset != inset;
}

/// Every kind of layer a region can hold, each with a property that
/// changes WITHOUT the picture under it being recorded again — the one
/// change a region cannot see by its own paint, and has to see by its
/// layer tree.
final _layerChanges = <String, Widget Function(bool changed)>{
  'an opacity': (changed) =>
      Opacity(opacity: changed ? 0.3 : 0.8, child: _box()),
  'a transform': (changed) => Transform.scale(
    scale: changed ? 0.5 : 0.9,
    child: _box(),
  ),
  'a boundary moved inside the region': (changed) => Stack(
    children: <Widget>[
      Positioned(
        left: changed ? 120 : 10,
        top: 10,
        width: 60,
        height: 60,
        child: _box(),
      ),
    ],
  ),
  'a rectangular clip': (changed) => ClipRect(
    clipper: _RectClip(changed ? 60 : 4),
    child: _box(),
  ),
  'a rounded clip': (changed) => ClipRRect(
    borderRadius: BorderRadius.circular(changed ? 90 : 4),
    child: _box(),
  ),
  'a superellipse clip': (changed) => ClipRSuperellipse(
    borderRadius: BorderRadius.circular(changed ? 90 : 4),
    child: _box(),
  ),
  'a path clip': (changed) => ClipPath(
    clipper: _PathClip(changed ? 60 : 4),
    child: _box(),
  ),
  'a colour filter': (changed) => ColorFiltered(
    colorFilter: ColorFilter.mode(
      changed ? _blue : const Color(0xFF43A047),
      BlendMode.srcIn,
    ),
    child: _box(),
  ),
  'an image filter': (changed) => ImageFiltered(
    imageFilter: ui.ImageFilter.blur(
      sigmaX: changed ? 12 : 1,
      sigmaY: changed ? 12 : 1,
    ),
    child: _box(),
  ),
  'a shader mask': (changed) => ShaderMask(
    shaderCallback: (bounds) => LinearGradient(
      colors: changed
          ? const <Color>[Color(0xFFFFFFFF), Color(0x00FFFFFF)]
          : const <Color>[Color(0xFFFFFFFF), Color(0xFFFFFFFF)],
    ).createShader(bounds),
    child: _box(),
  ),
  // The box keeps its size, so its picture is kept too and only where the
  // leader sits says anything moved.
  'a leader moved inside the region': (changed) => Stack(
    children: <Widget>[
      Positioned(
        left: changed ? 120 : 10,
        top: 10,
        width: 60,
        height: 60,
        child: CompositedTransformTarget(link: _link, child: _box()),
      ),
    ],
  ),
  'a picture swapped inside a kept layer': (changed) =>
      _KeptPictureLayer(color: changed ? _blue : _red),
};

final _link = LayerLink();

/// How often a transform was asked through [_CountingTransforms].
class _Asks {
  int count = 0;
}

/// Counts every region below it whose way to the root is multiplied
/// through it.
class _CountingTransforms extends SingleChildRenderObjectWidget {
  const _CountingTransforms({required this.asks, required super.child});

  final _Asks asks;

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _RenderCountingTransforms(asks);
}

class _RenderCountingTransforms extends RenderProxyBox {
  _RenderCountingTransforms(this.asks);

  final _Asks asks;

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    asks.count += 1;
    super.applyPaintTransform(child, transform);
  }
}

/// A repaint boundary whose own layer is a transform: whoever paints it
/// moves it by that layer's OFFSET, which lands after the matrix.
class _TransformBoundary extends SingleChildRenderObjectWidget {
  const _TransformBoundary({required super.child});

  @override
  RenderProxyBox createRenderObject(BuildContext context) =>
      _RenderTransformBoundary();
}

class _RenderTransformBoundary extends RenderProxyBox {
  @override
  bool get isRepaintBoundary => true;

  @override
  OffsetLayer updateCompositedLayer({
    required covariant TransformLayer? oldLayer,
  }) => (oldLayer ?? TransformLayer())..transform = Matrix4.identity();
}

/// Paints by handing the SAME picture layer a new picture every time —
/// what `PaintingContext.addLayer` allows, and the one change where no
/// layer is new and only the picture says anything happened.
class _KeptPictureLayer extends LeafRenderObjectWidget {
  const _KeptPictureLayer({required this.color});

  final Color color;

  @override
  _RenderKeptPictureLayer createRenderObject(BuildContext context) =>
      _RenderKeptPictureLayer(color);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderKeptPictureLayer renderObject,
  ) {
    renderObject.color = color;
  }
}

class _RenderKeptPictureLayer extends RenderBox {
  _RenderKeptPictureLayer(this._color);

  Color _color;
  Color get color => _color;
  set color(Color value) {
    if (value == _color) {
      return;
    }
    _color = value;
    markNeedsPaint();
  }

  final LayerHandle<PictureLayer> _kept = LayerHandle<PictureLayer>();

  @override
  bool get isRepaintBoundary => true;

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(offset & size, Paint()..color = _color);
    final layer = _kept.layer ??= PictureLayer(offset & size);
    layer.picture = recorder.endRecording();
    context.addLayer(layer);
  }

  @override
  void dispose() {
    _kept.layer = null;
    super.dispose();
  }
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    // Installed before the first region attaches, so the very first test
    // counts its frames the way every later one does.
    StaticRaster.ensureFrameClock();
  });

  setUp(() {
    StillRaster.debugCachePaysOverride = true;
    // Where the still images run, the bakes paint through (Impeller), and
    // a panel's own StaticRaster zones must not bake under a region here
    // either.
    StaticRaster.debugCapturePaysOverride = false;
  });

  tearDown(() {
    StillRaster.debugCachePaysOverride = null;
    StaticRaster.debugCapturePaysOverride = null;
    MeasurementMode.reset();
  });

  testWidgets('a region is taken after it stays the same, and only once', (
    tester,
  ) async {
    await _pump(tester, _box());
    final region = _region(tester);
    expect(region.debugDrawnFromImage, isFalse);
    for (var still = 1; still <= StillRaster.stillFrames; still += 1) {
      await _frame(tester);
      expect(
        region.debugCaptureCount,
        still < StillRaster.stillFrames ? 0 : 1,
        reason: 'after $still still frames',
      );
    }
    expect(
      region.debugDrawnFromImage,
      isFalse,
      reason: 'the image is taken after the frame, and shows in the next',
    );
    await _frame(tester);
    expect(region.debugDrawnFromImage, isTrue);
    expect(region.standDown, StillStandDown.none);
    for (var i = 0; i < 20; i += 1) {
      await _frame(tester);
    }
    expect(region.debugDrawnFromImage, isTrue);
    expect(region.debugCaptureCount, 1, reason: 'a still region is taken once');
  });

  testWidgets('its image taken is a bake the debug window counts', (
    tester,
  ) async {
    addTearDown(RepaintCause.forget);
    RepaintCause.forget();
    int bakes() => RepaintCause.bakes.values.fold(0, (all, n) => all + n);
    await _pump(tester, _box());
    for (var still = 1; still <= StillRaster.stillFrames; still += 1) {
      await _frame(tester);
    }
    expect(_region(tester).debugCaptureCount, 1, reason: '⛔premise: taken');
    expect(bakes(), 0, reason: 'none counted while the window is down');
    // Kept till it paid for itself: the next is waited for no longer.
    for (var kept = 0; kept < StillRaster.framesToPay; kept += 1) {
      await _frame(tester);
    }
    MeasurementMode.debugWindow.value = true;
    await _pump(tester, _box(color: _blue));
    for (var still = 1; still <= StillRaster.stillFrames; still += 1) {
      await _frame(tester);
    }
    expect(_region(tester).debugCaptureCount, 2, reason: '⛔premise: again');
    expect(bakes(), 1, reason: 'one counted with the window up');
  });

  testWidgets('every image taken adds its bytes to what the regions have '
      'taken, where what they hold stays one image (F-656)', (tester) async {
    final before = StillRaster.censusBytesTaken;
    await _pump(tester, _box());
    for (var still = 1; still <= StillRaster.stillFrames; still += 1) {
      await _frame(tester);
    }
    final region = _region(tester);
    expect(region.debugCaptureCount, 1, reason: '⛔premise: taken');
    final image = region.rasterBytes;
    expect(image, greaterThan(0), reason: '⛔premise: it holds one');
    expect(StillRaster.censusBytesTaken - before, image);
    for (var kept = 0; kept < StillRaster.framesToPay; kept += 1) {
      await _frame(tester);
    }
    await _pump(tester, _box(color: _blue));
    for (var still = 1; still <= StillRaster.stillFrames; still += 1) {
      await _frame(tester);
    }
    expect(region.debugCaptureCount, 2, reason: '⛔premise: again');
    expect(
      StillRaster.censusBytesTaken - before,
      2 * image,
      reason: 'taken twice, the total says both',
    );
    expect(region.rasterBytes, image, reason: 'held, it is the one image');
  });

  testWidgets('each region\'s takes are told by its name, and the debug '
      'window says whose the Σ is, most megapixels first (F-656)', (
    tester,
  ) async {
    RegionTaken takenBy(String region) =>
        StillRaster.censusTakenByRegion[region] ?? (takes: 0, bytes: 0);
    expect(
      [takenBy('f656-narrow'), takenBy('f656-wide')],
      [(takes: 0, bytes: 0), (takes: 0, bytes: 0)],
      reason: '⛔premise: names no other test took under',
    );
    // The window's reset: the regions the file's other tests took are
    // none of the row's.
    FrameStats.reset();
    addTearDown(FrameStats.reset);
    await pumpSurface(
      tester,
      Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: StillRaster(debugLabel: 'f656-narrow', child: _box()),
          ),
          Expanded(
            flex: 3,
            child: StillRaster(
              debugLabel: 'f656-wide',
              child: _box(color: _blue),
            ),
          ),
        ],
      ),
      left: _left,
      width: _width,
      height: _height,
    );
    // One region's image a frame: the second still one is taken on the
    // frame after the first's.
    for (var still = 0; still <= StillRaster.stillFrames + 1; still += 1) {
      await _frame(tester);
    }
    final regions = _regionsByLabel(tester);
    final narrow = regions['f656-narrow']!;
    final wide = regions['f656-wide']!;
    expect(
      [narrow.debugCaptureCount, wide.debugCaptureCount],
      [1, 1],
      reason: '⛔premise: each taken once',
    );
    expect(
      wide.rasterBytes,
      greaterThan(narrow.rasterBytes),
      reason: '⛔premise: the wide one holds more',
    );
    expect(takenBy('f656-narrow'), (takes: 1, bytes: narrow.rasterBytes));
    expect(takenBy('f656-wide'), (takes: 1, bytes: wide.rasterBytes));

    FrameStats.debugFeed(<ui.FrameTiming>[
      ui.FrameTiming(
        vsyncStart: 0,
        buildStart: 0,
        buildFinish: 1000,
        rasterStart: 1000,
        rasterFinish: 2000,
        rasterFinishWallTime: 2000,
      ),
    ]);
    FrameStats.publish();
    final stats = FrameStats.latest.value!;
    expect(
      [for (final taken in stats.regionsTaken) taken.region],
      ['f656-wide', 'f656-narrow'],
      reason: 'most megapixels first, whichever was taken first',
    );
    String said(String region) {
      final (:takes, :bytes) = takenBy(region);
      return '$region $takes · ${(bytes / 4 / 1e6).toStringAsFixed(2)}';
    }

    expect(
      FrameStatsLines.caches(stats),
      contains('retook  ${said('f656-wide')}  ${said('f656-narrow')}'),
      reason: 'whose the Σ is, read off the window by a Copy',
    );
  });

  testWidgets('taking an image asks for no frame of its own', (tester) async {
    // H40 (2026-09-25): a frame asked for here shows nothing new, and it
    // counted as still for every other region — a brush pick with the
    // settings open grew nine frames longer.
    await _pump(tester, _box());
    final region = _region(tester);
    for (var still = 0; still < StillRaster.stillFrames; still += 1) {
      await _frame(tester);
    }
    expect(region.debugCaptureCount, 1);
    expect(
      tester.binding.hasScheduledFrame,
      isFalse,
      reason: 'the image is of what is already on screen; the next frame '
          'that comes anyway draws it',
    );
    await _frame(tester);
    expect(region.debugDrawnFromImage, isTrue);
  });

  testWidgets('regions still at once take their images a frame apart', (
    tester,
  ) async {
    // A snapshot is a fixed price, and the regions one pick changes become
    // still together — taken on one frame, their prices landed on it at
    // once, on the stroke that followed.
    await pumpSurface(
      tester,
      Row(
        // ⚠️Stretched: a childless ColoredBox under the Row's loose height
        // takes the smallest size — zero — and an empty region never takes
        // an image, which left this test measuring nothing.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(child: StillRaster(debugLabel: 'a', child: _box())),
          Expanded(
            child: StillRaster(debugLabel: 'b', child: _box(color: _blue)),
          ),
        ],
      ),
      left: _left,
      width: _width,
      height: _height,
    );
    final regions = tester
        .renderObjectList<RenderStillRaster>(find.byType(StillRaster))
        .toList();
    expect(regions, hasLength(2));
    int taken() => regions.fold(0, (sum, r) => sum + r.debugCaptureCount);
    final tookOn = <int>[];
    for (var frame = 1; frame <= StillRaster.stillFrames + 3; frame += 1) {
      final before = taken();
      await _frame(tester);
      expect(
        taken() - before,
        lessThanOrEqualTo(1),
        reason: 'frame $frame took ${taken() - before} images',
      );
      if (taken() > before) {
        tookOn.add(frame);
      }
    }
    expect(tookOn, hasLength(2), reason: 'both regions took their image');
  });

  testWidgets('a region inside another\'s image is taken after one beside it '
      '(F-533)', (tester) async {
    await _pumpInnerAndBeside(tester);
    final regions = _regionsByLabel(tester);
    final tookOn = <String, int>{};
    for (var frame = 1; frame <= StillRaster.stillFrames + 6; frame += 1) {
      await _frame(tester);
      for (final MapEntry(key: label, value: region) in regions.entries) {
        if (region.debugCaptureCount > 0) {
          tookOn.putIfAbsent(label, () => frame);
        }
      }
    }
    expect(tookOn.keys, containsAll(['outer', 'inner', 'beside']));
    expect(
      tookOn['outer'],
      lessThan(tookOn['beside']!),
      reason: 'premise: the outer region is drawn from its image first',
    );
    expect(
      tookOn['beside'],
      lessThan(tookOn['inner']!),
      reason: 'the region inside the outer one\'s image took the turn of the '
          'one beside it',
    );
  });

  testWidgets('a region that paints nothing but what ticks in it takes no '
      'image — a panel\'s row as a pointer comes onto one of its buttons — '
      'and holds no region\'s turn back', (tester) async {
    final color = ValueNotifier<Color>(_red);
    addTearDown(color.dispose);
    await pumpSurface(
      tester,
      Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: StillRaster(
              debugLabel: 'row',
              child: TickLayer.heard(
                child: CustomPaint(painter: _Fill(color), size: Size.infinite),
              ),
            ),
          ),
          Expanded(child: StillRaster(debugLabel: 'beside', child: _box())),
        ],
      ),
      left: _left,
      width: _width,
      height: _height,
    );
    final regions = _regionsByLabel(tester);
    final row = regions['row']!;
    for (var i = 0; i < StillRaster.stillFrames + 6; i += 1) {
      await _frame(tester);
    }
    expect(row.rasterBytes, isPositive, reason: '⛔premise: its tick in it');
    final taken = StillRaster.censusCaptures;

    color.value = _blue;
    await _frame(tester);
    expect(row.debugLiveTicks, hasLength(1), reason: '⛔premise: cut out');
    expect(row.debugDrawnFromImage, isTrue, reason: 'all but its tick');
    expect(row.rasterBytes, 0);
    expect(StillRaster.censusCaptures, taken);
  });

  group('a region beside holds no turn back', () {
    const gaveItsTurn =
        'the region inside the outer one\'s image gave its turn to one that '
        'does not take it';

    testWidgets('that cannot be taken', (tester) async {
      await _pumpInnerAndBeside(tester, beside: const Texture(textureId: 7));
      final regions = _regionsByLabel(tester);
      for (var frame = 1; frame <= StillRaster.stillFrames + 6; frame += 1) {
        await _frame(tester);
      }
      expect(
        regions['beside']!.standDown,
        StillStandDown.unvouched,
        reason: 'premise: the region beside cannot be taken',
      );
      expect(regions['outer']!.debugCaptureCount, 1, reason: 'premise');
      expect(regions['inner']!.debugCaptureCount, 1, reason: gaveItsTurn);
    });

    testWidgets('that keeps changing', (tester) async {
      final color = ValueNotifier<Color>(_red);
      addTearDown(color.dispose);
      await _pumpInnerAndBeside(
        tester,
        beside: CustomPaint(painter: _Fill(color), size: Size.infinite),
      );
      final regions = _regionsByLabel(tester);
      for (var frame = 1; frame <= StillRaster.stillFrames + 6; frame += 1) {
        color.value = frame.isEven ? _red : _blue;
        await _frame(tester);
      }
      expect(
        regions['beside']!.debugCaptureCount,
        0,
        reason: 'premise: the region beside never stood still',
      );
      expect(regions['outer']!.debugCaptureCount, 1, reason: 'premise');
      expect(regions['inner']!.debugCaptureCount, 1, reason: gaveItsTurn);
    });
  });

  group('when the frames stop (F-533)', () {
    // A click, a hover, a pen lifting: the region changed, its frames
    // ended with the change, and the wait was left for the next stroke to
    // count, drawing the region whole on its first frames.
    const step = Duration(milliseconds: 50);
    const justShort = Duration(milliseconds: 49);
    const theRest = Duration(milliseconds: 1);

    /// The frame a mount leaves asked for, and the gap from its end.
    Future<void> lastFrame(WidgetTester tester) => _frame(tester);

    testWidgets('a region waiting for its image is taken, and asks for no '
        'frame', (tester) async {
      await _pump(tester, _box());
      final region = _region(tester);
      await lastFrame(tester);
      await tester.binding.delayed(justShort);
      expect(region.debugCaptureCount, 0, reason: 'before the gap');
      await tester.binding.delayed(theRest);
      expect(region.debugCaptureCount, 1);
      expect(
        tester.binding.hasScheduledFrame,
        isFalse,
        reason: 'the next frame that comes anyway draws it',
      );
      await _frame(tester);
      expect(region.debugDrawnFromImage, isTrue);
    });

    testWidgets('a frame starts the gap over', (tester) async {
      await _pump(tester, _box());
      final region = _region(tester);
      await lastFrame(tester);
      await tester.binding.delayed(justShort);
      await _frame(tester);
      await tester.binding.delayed(justShort);
      expect(region.debugCaptureCount, 0);
      await tester.binding.delayed(theRest);
      expect(region.debugCaptureCount, 1);
    });

    testWidgets('a frame on its way is waited for', (tester) async {
      await _pump(tester, _box());
      final region = _region(tester);
      await lastFrame(tester);
      tester.binding.scheduleFrame();
      await tester.binding.delayed(step);
      expect(
        region.debugCaptureCount,
        0,
        reason: 'what it would take may be about to change',
      );
      await tester.pump();
      await tester.binding.delayed(step);
      expect(region.debugCaptureCount, 1);
    });

    testWidgets('regions in one gap are taken a step apart', (tester) async {
      await pumpSurface(
        tester,
        Row(
          // Stretched, for the reason the frame apart test above gives.
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(child: StillRaster(debugLabel: 'a', child: _box())),
            Expanded(
              child: StillRaster(debugLabel: 'b', child: _box(color: _blue)),
            ),
          ],
        ),
        left: _left,
        width: _width,
        height: _height,
      );
      final regions = tester
          .renderObjectList<RenderStillRaster>(find.byType(StillRaster))
          .toList();
      await lastFrame(tester);
      int taken() => regions.fold(0, (sum, r) => sum + r.debugCaptureCount);
      await tester.binding.delayed(step);
      expect(taken(), 1);
      await tester.binding.delayed(justShort);
      expect(taken(), 1);
      await tester.binding.delayed(theRest);
      expect(taken(), 2);
    });

    testWidgets('a region inside another\'s image is taken a step after one '
        'beside it', (tester) async {
      await _pumpInnerAndBeside(tester);
      await lastFrame(tester);
      final regions = _regionsByLabel(tester);
      List<String> taken() => [
        for (final MapEntry(key: label, value: region) in regions.entries)
          if (region.debugCaptureCount > 0) label,
      ];
      await tester.binding.delayed(step);
      expect(taken(), ['outer'], reason: 'premise: the outer region first');
      await tester.binding.delayed(step);
      expect(
        taken(),
        ['outer', 'beside'],
        reason: 'the region inside the outer one\'s image took the step of '
            'the one beside it',
      );
      await tester.binding.delayed(step);
      expect(taken(), ['outer', 'inner', 'beside']);
    });

    testWidgets('🎯a region with nothing of its own to hold uses up no step: '
        'the one inside it is taken in the same', (tester) async {
      await _pump(
        tester,
        StillRaster(debugLabel: 'inner', child: _box()),
      );
      await lastFrame(tester);
      final taken = StillRaster.censusCaptures;
      await tester.binding.delayed(step);
      expect(StillRaster.censusCaptures, taken + 1);
      expect(_regionsByLabel(tester)['inner']!.rasterBytes, isPositive);
    });

    for (final first in [true, false]) {
      testWidgets('🎯regions that take none use up no step — a sheet\'s few '
          'looks, ${first ? 'before' : 'after'} the rest', (tester) async {
        final sheet = Expanded(
          child: LiveSheet(child: _box(color: _blue)),
        );
        await pumpSurface(
          tester,
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (first) sheet,
              Expanded(
                child: StillRaster(
                  debugLabel: 'outer',
                  child: ColoredBox(
                    color: _green,
                    child: StillRaster(debugLabel: 'inner', child: _box()),
                  ),
                ),
              ),
              if (!first) sheet,
            ],
          ),
          left: _left,
          width: _width,
          height: _height,
        );
        await lastFrame(tester);
        final regions = _regionsByLabel(tester);
        List<String> taken() => [
          for (final MapEntry(key: label, value: region) in regions.entries)
            if (region.debugCaptureCount > 0) label,
        ];
        await tester.binding.delayed(step);
        expect(taken(), ['outer']);
        await tester.binding.delayed(step);
        expect(
          taken(),
          ['outer', 'inner'],
          reason: 'the inner one gives its turn to one that takes, and to no '
              'other',
        );
        expect(
          [
            for (final region in StillRaster.census)
              if (region.apart) region.standDown,
          ],
          everyElement(StillStandDown.few),
          reason: '⛔premise: the sheet\'s two were asked, and took none',
        );
        expect(
          StillRaster.census.where((region) => region.apart),
          hasLength(2),
        );
      });
    }

    testWidgets('a region that threw an image away waits as many more steps '
        'as it would frames', (tester) async {
      final color = ValueNotifier<Color>(_red);
      addTearDown(color.dispose);
      await _pump(
        tester,
        RepaintBoundary(
          child: CustomPaint(painter: _Fill(color), size: Size.infinite),
        ),
      );
      final region = _region(tester);
      await lastFrame(tester);
      await tester.binding.delayed(step);
      expect(region.debugCaptureCount, 1);
      color.value = _blue;
      await _frame(tester);
      // Twice the shortest wait, two steps: and it is the wait the back-off
      // says, not one step more.
      await tester.binding.delayed(step + justShort);
      expect(region.debugCaptureCount, 1);
      await tester.binding.delayed(theRest);
      expect(region.debugCaptureCount, 2);
    });

    testWidgets('a region the frames took leaves no step behind', (
      tester,
    ) async {
      final color = ValueNotifier<Color>(_red);
      addTearDown(color.dispose);
      await pumpSurface(
        tester,
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(child: StillRaster(debugLabel: 'a', child: _box())),
            Expanded(
              child: StillRaster(
                debugLabel: 'b',
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _Fill(color),
                    size: Size.infinite,
                  ),
                ),
              ),
            ),
          ],
        ),
        left: _left,
        width: _width,
        height: _height,
      );
      final regions = tester
          .renderObjectList<RenderStillRaster>(find.byType(StillRaster))
          .toList();
      // Frames take the first, the second changing all the while.
      for (var frame = 0; frame <= StillRaster.stillFrames; frame += 1) {
        color.value = frame.isEven ? _blue : _red;
        await _frame(tester);
      }
      expect(regions.first.debugCaptureCount, 1);
      expect(regions.last.debugCaptureCount, 0);
      await tester.binding.delayed(step);
      expect(regions.last.debugCaptureCount, 1);
    });

    testWidgets('a region offstage is not taken', (tester) async {
      Future<void> show({required bool offstage}) => pumpSurface(
        tester,
        Offstage(
          offstage: offstage,
          child: StillRaster(debugLabel: 'test', child: _box()),
        ),
        left: _left,
        width: _width,
        height: _height,
      );

      await show(offstage: false);
      final region = _region(tester);
      await lastFrame(tester);
      await show(offstage: true);
      await lastFrame(tester);
      await tester.binding.delayed(step);
      expect(region.debugCaptureCount, 0);
    });

    testWidgets('a region gone empty is not taken', (tester) async {
      // Nothing lets go of an empty region: it stays owed, and its gate is
      // what says no.
      Future<void> show(double side) => pumpSurface(
        tester,
        Center(
          child: SizedBox.square(
            dimension: side,
            child: StillRaster(debugLabel: 'test', child: _box()),
          ),
        ),
        left: _left,
        width: _width,
        height: _height,
      );

      await show(100);
      final region = _region(tester);
      await lastFrame(tester);
      await show(0);
      await lastFrame(tester);
      await tester.binding.delayed(step);
      expect(region.debugCaptureCount, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a region that is gone is owed nothing', (tester) async {
      await _pump(tester, _box());
      await lastFrame(tester);
      await tester.pumpWidget(const SizedBox());
      // A timer left behind fails the test by itself; this says the other
      // half: what is on screen now is not touched.
      expect(tester.takeException(), isNull);
      await tester.binding.delayed(step);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a region whose content says no is not taken', (tester) async {
      await _pump(tester, _box());
      final region = _region(tester);
      await lastFrame(tester);
      await pumpSurface(
        tester,
        StillRaster(debugLabel: 'test', enabled: false, child: _box()),
        left: _left,
        width: _width,
        height: _height,
      );
      await lastFrame(tester);
      await tester.binding.delayed(step);
      expect(region.debugCaptureCount, 0);
    });
  });

  testWidgets('its image is counted, and let go of with the region', (
    tester,
  ) async {
    await _pump(tester, _box());
    await _untilImage(tester);
    final ratio = tester.view.devicePixelRatio;
    expect(
      StillRaster.censusBytes,
      (_width * ratio).ceil() * (_height * ratio).ceil() * 4,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    expect(StillRaster.census, isEmpty);
    expect(StillRaster.censusBytes, 0);
  });

  group('an image thrown away', () {
    /// The images made and not let go of since the test began.
    int held() => _made - _gone;

    setUp(() {
      _made = _gone = 0;
      ui.Image.onCreate = (_) => _made += 1;
      ui.Image.onDispose = (_) => _gone += 1;
      addTearDown(() {
        ui.Image.onCreate = null;
        ui.Image.onDispose = null;
      });
    });

    /// A region standing still on its image, then changed: the frame that
    /// threw the image away made.
    Future<RenderStillRaster> changed(WidgetTester tester) async {
      await _pump(tester, _box());
      await _untilImage(tester);
      final region = _region(tester);
      expect(held(), 1, reason: '⛔premise: it stands on its one image');
      await _pump(tester, _box(color: _blue));
      expect(region.debugDrawnFromImage, isFalse, reason: '⛔premise');
      return region;
    }

    testWidgets('is held through the frames the region moves in, and let go '
        'of as the next is taken', (tester) async {
      final region = await changed(tester);
      final bytes = region.rasterBytes;
      expect(_gone, 0);
      expect(bytes, greaterThan(0), reason: 'held, it is counted');
      await _pump(tester, _box());
      expect(_gone, 0);

      await _untilImage(tester);
      expect(region.debugCaptureCount, 2, reason: '⛔premise: the next');
      expect((_made, _gone), (2, 1));
      expect(region.rasterBytes, bytes, reason: 'the one image');
    });

    testWidgets('is let go of at once where the region is turned off', (
      tester,
    ) async {
      final region = await changed(tester);
      region.enabled = false;
      expect(held(), 0);
      expect(region.rasterBytes, 0);
    });

    testWidgets('goes with the region taken down', (tester) async {
      await changed(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(held(), 0);
    });
  });

  testWidgets('a nested boundary that repaints shows in the next frame', (
    tester,
  ) async {
    final color = ValueNotifier<Color>(_red);
    addTearDown(color.dispose);
    final child = RepaintBoundary(
      child: CustomPaint(painter: _Fill(color), size: Size.infinite),
    );
    await _pump(tester, child);
    await _untilImage(tester);
    expect(_region(tester).debugDrawnFromImage, isTrue);

    color.value = _blue;
    await tester.pump();
    expect(_region(tester).debugDrawnFromImage, isFalse);
    final bytes = await captureBytes(tester);
    expect(
      capturePixelAt(tester, bytes, const Offset(_left + 100, _top + 100)),
      _blue,
      reason: 'the region kept showing its old image',
    );
  });

  testWidgets('a region inside a region that repaints shows in the next '
      'frame', (tester) async {
    final color = ValueNotifier<Color>(_red);
    addTearDown(color.dispose);
    final child = StillRaster(
      debugLabel: 'inner',
      child: CustomPaint(painter: _Fill(color), size: Size.infinite),
    );
    await _pump(tester, child);
    final outer = tester
        .renderObjectList<RenderStillRaster>(find.byType(StillRaster))
        .first;
    for (var i = 0; i < 12 && !outer.debugDrawnFromImage; i += 1) {
      await _frame(tester);
    }
    expect(outer.debugDrawnFromImage, isTrue);

    color.value = _blue;
    await tester.pump();
    final bytes = await captureBytes(tester);
    expect(
      capturePixelAt(tester, bytes, const Offset(_left + 100, _top + 100)),
      _blue,
      reason: 'a region kept showing its old image',
    );
  });

  testWidgets('a region inside a region that changes is taken again alone: '
      'the outer keeps its image and draws the inner live (F-656)', (
    tester,
  ) async {
    final color = ValueNotifier<Color>(_red);
    addTearDown(color.dispose);
    await _pump(
      tester,
      Column(
        // Stretched: a box with no child of its own is as narrow as it may.
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: _box(color: _blue)),
          Expanded(
            child: StillRaster(
              debugLabel: 'inner',
              child: CustomPaint(painter: _Fill(color), size: Size.infinite),
            ),
          ),
        ],
      ),
    );
    final regions = _regionsByLabel(tester);
    final outer = regions['test']!;
    final inner = regions['inner']!;
    bool bothTaken() => outer.debugDrawnFromImage && inner.debugDrawnFromImage;
    for (var i = 0; i < 24 && !bothTaken(); i += 1) {
      await _frame(tester);
    }
    expect(
      bothTaken(),
      isTrue,
      reason: 'each is drawn from an image of its own: the outer holds none '
          'of the inner\'s pixels',
    );
    final outerTaken = outer.debugCaptureCount;
    final innerTaken = inner.debugCaptureCount;

    color.value = _green;
    for (var i = 0; i < 24; i += 1) {
      await _frame(tester);
    }

    expect(
      inner.debugCaptureCount,
      greaterThan(innerTaken),
      reason: '⛔premise: the inner took its own again',
    );
    expect(outer.debugCaptureCount, outerTaken, reason: 'the outer took none');
    expect(outer.debugDrawnFromImage, isTrue);
    final bytes = await captureBytes(tester);
    expect(
      capturePixelAt(tester, bytes, const Offset(_left + 100, _top + 150)),
      _green,
      reason: 'the inner shows what it holds now',
    );
    expect(
      capturePixelAt(tester, bytes, const Offset(_left + 100, _top + 50)),
      _blue,
      reason: 'the outer shows its own',
    );
  });

  // 🗣️the-section-ui-vanishes-from-the-timeline-and-conte-panels (유저
  // 12-12): every timeline row is a region inside the dock's, and the
  // section bands painted over the rows went under them once the dock
  // stood still.
  testWidgets('what is painted over a region inside a region stays over it '
      'when the outer draws from its image', (tester) async {
    await _pump(
      tester,
      Stack(
        fit: StackFit.expand,
        children: [
          StillRaster(debugLabel: 'inner', child: _box()),
          Positioned(
            left: 0,
            top: 0,
            width: 40,
            height: 60,
            child: _box(color: _blue),
          ),
        ],
      ),
    );
    final outer = _regionsByLabel(tester)['test']!;
    for (var i = 0; i < 24 && !outer.debugDrawnFromImage; i += 1) {
      await _frame(tester);
    }
    expect(outer.debugDrawnFromImage, isTrue, reason: '⛔premise');
    final bytes = await captureBytes(tester);
    expect(
      capturePixelAt(tester, bytes, const Offset(_left + 20, _top + 30)),
      _blue,
      reason: 'painted after the inner region, over it',
    );
    expect(
      capturePixelAt(tester, bytes, const Offset(_left + 100, _top + 100)),
      _red,
      reason: 'not vacuous: the inner region shows around it',
    );
  });

  group('a layer property that changes shows in the next frame', () {
    for (final MapEntry(key: what, value: build) in _layerChanges.entries) {
      testWidgets(what, (tester) async {
        await _pump(tester, build(false), key: const ValueKey('cached'));
        await _untilImage(tester);
        expect(
          _region(tester).debugDrawnFromImage,
          isTrue,
          reason: 'the region never took its image, so nothing was tested',
        );
        final before = await captureBytes(tester);

        await _pump(tester, build(true), key: const ValueKey('cached'));
        expect(_region(tester).debugDrawnFromImage, isFalse);
        final after = await captureBytes(tester);

        // The same change, painted by a region that never took an image.
        StillRaster.debugCachePaysOverride = false;
        await _pump(tester, build(true), key: const ValueKey('painted'));
        final painted = await captureBytes(tester);

        final width = (parityCaptureWidth * tester.view.devicePixelRatio)
            .round();
        final moved = compareRasters(
          before,
          after,
          width: width,
          tolerance: 0,
        );
        expect(
          moved.over,
          greaterThan(0),
          reason: 'the change moves no pixel, so this case proves nothing',
        );
        final shown = compareRasters(
          after,
          painted,
          width: width,
          tolerance: 0,
        );
        expect(
          shown.over,
          0,
          reason:
              'the frame after $what changed is not the frame painting '
              'shows: ${shown.over} pixels, worst ${shown.worst}, in '
              '${shown.where} (after vs painted: ${shown.samples})',
        );
      });
    }
  });

  group('content the layer tree cannot vouch for keeps it painting', () {
    final unvouched = <String, Widget>{
      'an external texture': const Texture(textureId: 7),
      'a backdrop filter': BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 2, sigmaY: 2),
        child: _box(),
      ),
    };
    for (final MapEntry(key: what, value: child) in unvouched.entries) {
      testWidgets(what, (tester) async {
        await _pump(tester, child);
        for (var i = 0; i < 20; i += 1) {
          await _frame(tester);
        }
        final region = _region(tester);
        expect(region.debugCaptureCount, 0);
        expect(region.standDown, StillStandDown.unvouched);
      });
    }
  });

  testWidgets('a region whose content says no paints, and lets go at once', (
    tester,
  ) async {
    // The canvas's answer (유저 2026-09-25: 「결과 절대 바뀌면 안되는건
    // 캔버스뿐임」): the image goes the moment the region is told, not at
    // the next change — a canvas switched onto the floor has not changed.
    Future<void> show({required bool enabled}) => pumpSurface(
      tester,
      StillRaster(debugLabel: 'test', enabled: enabled, child: _box()),
      left: _left,
      width: _width,
      height: _height,
    );

    await show(enabled: true);
    await _untilImage(tester);
    final region = _region(tester);
    expect(region.debugDrawnFromImage, isTrue);

    await show(enabled: false);
    expect(region.debugDrawnFromImage, isFalse);
    expect(StillRaster.censusBytes, 0);
    for (var i = 0; i < 20; i += 1) {
      await _frame(tester);
    }
    expect(region.debugDrawnFromImage, isFalse);
    expect(region.standDown, StillStandDown.optedOut);
    expect(region.debugCaptureCount, 1);
  });

  testWidgets('where the engine keeps its own raster cache it never takes '
      'one', (tester) async {
    StillRaster.debugCachePaysOverride = false;
    await _pump(tester, _box());
    for (var i = 0; i < 20; i += 1) {
      await _frame(tester);
    }
    final region = _region(tester);
    expect(region.debugCaptureCount, 0);
    expect(region.standDown, StillStandDown.renderer);
  });

  testWidgets('Show Repaints takes the image again, tinted', (tester) async {
    await _pump(tester, _box());
    await _untilImage(tester);
    final region = _region(tester);
    final untinted = await captureBytes(tester);

    MeasurementMode.showRepaints.value = true;
    await tester.pump();
    expect(region.debugDrawnFromImage, isFalse);
    await _untilImage(tester);
    final tinted = await captureBytes(tester);
    const probe = Offset(_left + 100, _top + 100);
    expect(
      capturePixelAt(tester, tinted, probe),
      isNot(capturePixelAt(tester, untinted, probe)),
    );
  });

  // 검증 2026-11-26 09:17 (the-screen-stands-again-but-the-apps-own-
  // pictures-do-not): an image of the old context draws empty, and the
  // panels stood bare till something in them moved.
  testWidgets('the screen standing again in a context made anew takes the '
      'image again, nothing in the region moved', (tester) async {
    addTearDown(LostScreen.debugForget);
    await _pump(tester, _box());
    await _untilImage(tester);
    final region = _region(tester);
    final taken = region.debugCaptureCount;

    LostScreen.debugStandAgain((
      reason: 0x300E,
      seenAt: DateTime(2026, 11, 26, 9, 15),
      by: ScreenGoneBy.engine,
    ));
    await tester.pump();
    expect(region.debugDrawnFromImage, isFalse, reason: 'the old one went');
    await _untilImage(tester);
    expect(region.debugDrawnFromImage, isTrue);
    expect(region.debugCaptureCount, taken + 1, reason: 'taken anew');
  });

  testWidgets('a still region asks where it sits cheaply, and fully only '
      'when something above moved', (tester) async {
    // A transform to the root for every region on every frame measured
    // ~28 µs a region on the real Windows app (09-25) and left a matrix
    // behind each time.
    Future<void> at(double left) => pumpSurface(
      tester,
      RepaintBoundary(child: StillRaster(debugLabel: 'test', child: _box())),
      left: left,
      width: _width,
      height: _height,
    );
    await at(_left);
    await _untilImage(tester);
    final region = _region(tester);
    for (var i = 0; i < 10; i += 1) {
      await _frame(tester);
    }
    expect(
      region.debugFullPlacementChecks,
      0,
      reason: 'it sits where its image was taken, so nothing was built to '
          'say so',
    );

    await at(_left + 3);
    expect(region.debugDrawnFromImage, isTrue, reason: 'a whole-pixel move');
    expect(
      region.debugFullPlacementChecks,
      1,
      reason: 'the move is asked once, fully',
    );
    final afterMove = region.debugFullPlacementChecks;
    for (var i = 0; i < 5; i += 1) {
      await _frame(tester);
    }
    expect(
      region.debugFullPlacementChecks,
      afterMove,
      reason: 'and where it sits now is remembered',
    );
  });

  testWidgets('regions under an ancestor that moved ask through it once a '
      'frame, not once a region', (tester) async {
    // 🔬Card row-images-placement-check-ui-cost: a scroll moves every
    // row's ancestors, and 32 rows each asking the whole way to the root
    // took 0.45 ms of a frame on the main PC.
    const rows = 8;
    final asks = _Asks();
    Future<void> at(double left) => pumpSurface(
      tester,
      RepaintBoundary(
        child: _CountingTransforms(
          asks: asks,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var row = 0; row < rows; row += 1)
                Expanded(
                  child: StillRaster(debugLabel: 'row $row', child: _box()),
                ),
            ],
          ),
        ),
      ),
      left: left,
      width: _width,
      height: _height,
    );
    await at(_left);
    final regions = _regionsByLabel(tester).values.toList();
    expect(regions, hasLength(rows));
    bool allFromImage() =>
        regions.every((region) => region.debugDrawnFromImage);
    for (var i = 0; i < StillRaster.maxStillFrames * 2; i += 1) {
      if (allFromImage()) {
        break;
      }
      await _frame(tester);
    }
    expect(allFromImage(), isTrue);
    final checks = [
      for (final region in regions) region.debugFullPlacementChecks,
    ];

    asks.count = 0;
    await at(_left + 3);
    expect(allFromImage(), isTrue, reason: 'a whole-pixel move');
    expect(
      [for (final region in regions) region.debugFullPlacementChecks],
      [for (final before in checks) before + 1],
      reason: 'every region asked where it sits now, fully',
    );
    expect(
      asks.count,
      1,
      reason: 'and the ancestor they share multiplied once for all of them',
    );
  });

  testWidgets('a fit asked as the scene is built is the one asked the whole '
      'way, bit for bit', (tester) async {
    // Each ask outside a frame names a frame no real one has: between
    // frames the serial is already the next frame's.
    var frame = -1;
    Future<void> at(double left) => pumpSurface(
      tester,
      Transform.scale(
        scale: 1.25,
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 0.3, top: 0.7),
          child: Transform.translate(
            offset: const Offset(1.1, 2.35),
            child: Column(
              children: <Widget>[
                for (var row = 0; row < 4; row += 1)
                  Padding(
                    padding: EdgeInsets.only(left: row * 0.37),
                    child: SizedBox(height: 13.3, key: ValueKey(row)),
                  ),
              ],
            ),
          ),
        ),
      ),
      left: left,
      width: _width,
      height: _height,
    );
    final ratio = tester.view.devicePixelRatio;
    for (final left in [_left, _left + 0.29, _left + 7.61]) {
      await at(left);
      frame -= 1;
      for (var row = 0; row < 4; row += 1) {
        final box = tester.renderObject(find.byKey(ValueKey(row)));
        final whole = RasterGridFit.of(box, ratio);
        expect(whole, isNotNull);
        expect(
          RasterGridFit.ofPainted(box, ratio, frame: frame),
          whole,
          reason: 'row $row at $left',
        );
      }
    }
  });

  test('a fit asked as the scene is built is none where the whole way '
      'finds no root, as there', () {
    final owner = PipelineOwner()
      ..rootNode = RenderConstrainedBox(
        additionalConstraints: const BoxConstraints(),
      );
    final box = RenderConstrainedBox(
      additionalConstraints: const BoxConstraints(),
    );
    RenderPadding(padding: const EdgeInsets.all(1), child: box).attach(owner);
    expect(RasterGridFit.of(box, 1), isNull);
    expect(RasterGridFit.ofPainted(box, 1, frame: -1), isNull);
  });

  testWidgets('a region under a scale moves when an ancestor and a '
      'descendant of the scale move by opposite amounts', (tester) async {
    // Every offset summed stays put; under the scale, the region still
    // lands half a pixel over — a new sub-pixel phase, as in the group
    // below.
    Future<void> at({required double outer, required double inner}) =>
        pumpSurface(
          tester,
          RepaintBoundary(
            child: Transform.scale(
              scale: 2,
              alignment: Alignment.topLeft,
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Positioned(
                    left: inner,
                    top: 0,
                    width: 60,
                    height: 40,
                    child: RepaintBoundary(
                      child: StillRaster(debugLabel: 'test', child: _box()),
                    ),
                  ),
                ],
              ),
            ),
          ),
          left: outer,
          width: _width,
          height: _height,
        );
    await at(outer: _left, inner: 10);
    await _untilImage(tester);
    final region = _region(tester);
    expect(region.debugDrawnFromImage, isTrue);

    await at(outer: _left + 0.5, inner: 10 - 0.5);
    expect(region.debugDrawnFromImage, isFalse);
  });

  testWidgets('a region paints again when a scale above it changes, with '
      'no offset moving', (tester) async {
    Future<void> scaled(double scale) => pumpSurface(
      tester,
      RepaintBoundary(
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.topLeft,
          child: StillRaster(debugLabel: 'test', child: _box()),
        ),
      ),
      left: _left,
      width: _width,
      height: _height,
    );
    // Both scales, not a scale of 1: that one paints with no transform
    // layer at all, and the layer appearing would say it moved.
    await scaled(1.5);
    await _untilImage(tester);
    final region = _region(tester);
    expect(region.debugDrawnFromImage, isTrue);

    await scaled(2);
    expect(region.debugDrawnFromImage, isFalse);
  });

  testWidgets('a region inside a leader paints again the frame the leader '
      'lands on a new sub-pixel phase', (tester) async {
    final link = LayerLink();
    Future<void> leaderAt(double left) => pumpSurface(
      tester,
      Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned(
            left: left,
            top: 0,
            width: 60,
            height: 40,
            child: CompositedTransformTarget(
              link: link,
              child: StillRaster(debugLabel: 'test', child: _box()),
            ),
          ),
        ],
      ),
      left: _left,
      width: _width,
      height: _height,
    );
    await leaderAt(10);
    await _untilImage(tester);
    final region = _region(tester);
    expect(region.debugDrawnFromImage, isTrue);

    await leaderAt(10.5);
    expect(region.debugDrawnFromImage, isFalse);
  });

  testWidgets('a region a follower places paints again the frame its '
      'leader lands on a new sub-pixel phase', (tester) async {
    // A follower's paint transform is the one it was last added with, so
    // a question asked before the scene is built is a frame late.
    final link = LayerLink();
    Future<void> leaderAt(double left) => pumpSurface(
      tester,
      Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned(
            left: left,
            top: 0,
            width: 10,
            height: 10,
            child: CompositedTransformTarget(
              link: link,
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            left: 0,
            top: 40,
            width: 60,
            height: 40,
            child: CompositedTransformFollower(
              link: link,
              child: StillRaster(debugLabel: 'test', child: _box()),
            ),
          ),
        ],
      ),
      left: _left,
      width: _width,
      height: _height,
    );
    await leaderAt(10);
    await _untilImage(tester);
    final region = _region(tester);
    expect(region.debugDrawnFromImage, isTrue);

    await leaderAt(10.5);
    expect(region.debugDrawnFromImage, isFalse);
  });

  testWidgets('a region inside a boundary whose own layer is a transform '
      'paints again when that boundary lands on a new sub-pixel phase', (
    tester,
  ) async {
    Future<void> at(double left) => pumpSurface(
      tester,
      _TransformBoundary(
        child: StillRaster(debugLabel: 'test', child: _box()),
      ),
      left: left,
      width: _width,
      height: _height,
    );
    await at(_left);
    await _untilImage(tester);
    final region = _region(tester);
    expect(region.debugDrawnFromImage, isTrue);

    await at(_left + 0.5);
    expect(region.debugDrawnFromImage, isFalse);
  });

  group('a region that moves', () {
    // Moved by an ancestor, the region's own layer is not re-added at all:
    // the ancestor's boundary moves, and everything under it is retained.
    Future<void> settleAt(
      WidgetTester tester,
      double left, {
      required bool byAncestor,
    }) {
      final region = StillRaster(debugLabel: 'test', child: _box());
      return pumpSurface(
        tester,
        byAncestor ? RepaintBoundary(child: region) : region,
        left: left,
        width: _width,
        height: _height,
      );
    }

    for (final byAncestor in <bool>[false, true]) {
      final who = byAncestor ? 'moved by an ancestor' : 'moved itself';

      testWidgets('$who by whole pixels keeps its image', (tester) async {
        await settleAt(tester, _left, byAncestor: byAncestor);
        await _untilImage(tester);
        final region = _region(tester);
        final taken = region.debugCaptureCount;

        await settleAt(tester, _left + 3, byAncestor: byAncestor);
        expect(region.debugDrawnFromImage, isTrue);
        expect(region.debugCaptureCount, taken);
      });

      testWidgets('$who onto a new sub-pixel phase paints again', (
        tester,
      ) async {
        // 🚨An image drawn half a pixel off the grid is a resample
        // (RasterGridFit), so it has to go the frame the region lands
        // there — however it got there.
        await settleAt(tester, _left, byAncestor: byAncestor);
        await _untilImage(tester);
        final region = _region(tester);
        expect(region.debugDrawnFromImage, isTrue);

        await settleAt(tester, _left + 0.5, byAncestor: byAncestor);
        expect(region.debugDrawnFromImage, isFalse);
      });
    }

    group('moved by whole device pixels, its corner across 1024,', () {
      // 🔬11-07, a conte row at 150% scrolled sideways 14 px a frame: its
      // device x crossed 1024, the sum that placed it rounded on a
      // coarser grid, and the same pixels read a phase of 7.6e-14 against
      // the 0 its image was taken on — the image dropped, the row drawn
      // live. One law reads every region, so every way one is moved, on
      // both axes, at each ratio the screens here run at.
      const at = 1400 + 2 / 3;
      for (final ratio in const [1.0, 1.25, 1.5, 2.0]) {
        for (final axis in Axis.values) {
          for (final moved in _Moved.values) {
            testWidgets('${moved.name} ${axis.name} at $ratio keeps its '
                'image', (tester) async {
              tester.view.devicePixelRatio = ratio;
              addTearDown(tester.view.resetDevicePixelRatio);
              final scroll = ScrollController();
              addTearDown(scroll.dispose);
              Widget placed(double along) {
                final region = StillRaster(debugLabel: 'test', child: _box());
                return placedAlong(
                  axis,
                  along: along,
                  across: 0,
                  alongExtent: _height,
                  acrossExtent: _height,
                  child: moved == _Moved.byAncestor
                      ? RepaintBoundary(child: region)
                      : region,
                );
              }

              Future<void> pumpAt(double offset) => tester.pumpWidget(
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: sizedAlong(
                      axis,
                      along: 1600,
                      across: _height,
                      child: moved == _Moved.scrolled
                          ? SingleChildScrollView(
                              controller: scroll,
                              scrollDirection: axis,
                              child: sizedAlong(
                                axis,
                                along: 3000,
                                across: _height,
                                child: Stack(children: [placed(at)]),
                              ),
                            )
                          : Stack(
                              clipBehavior: Clip.none,
                              children: [placed(at - offset)],
                            ),
                    ),
                  ),
                ),
              );
              Future<void> moveTo(double offset) async {
                if (moved == _Moved.scrolled) {
                  scroll.jumpTo(offset);
                } else {
                  await pumpAt(offset);
                }
              }

              // Four logical pixels are whole device pixels at each of
              // these ratios: every step lands on the pixels it left.
              final first = (at - 1024 / ratio - 40).floorToDouble();
              await pumpAt(first);
              final dropped = <String>[];
              for (var offset = first; offset < first + 80; offset += 4) {
                await moveTo(offset);
                await _untilImage(tester);
                final region = _region(tester);
                final taken = region.debugCaptureCount;
                await moveTo(offset + 4);
                await _frame(tester);
                if (!region.debugDrawnFromImage ||
                    region.debugCaptureCount != taken) {
                  dropped.add('$offset → ${offset + 4}');
                }
              }
              expect(dropped, isEmpty, reason: 'dropped its image');
            });
          }
        }
      }
    });

    testWidgets('on whole device pixels reads no phase where its sum lands '
        'an ulp short of one', (tester) async {
      // 1000⅔ + 400 rounds at 1400's grid, and back 400 it sums to
      // 1500.9999999999998 device pixels at 150% — 1501 floored bare is a
      // phase of a whole pixel less an ulp.
      tester.view.devicePixelRatio = 1.5;
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: [
              Positioned(
                left: 1000 + 2 / 3 + 400,
                top: 0,
                width: _width,
                height: _height,
                child: Transform.translate(
                  offset: const Offset(-400, 0),
                  child: StillRaster(debugLabel: 'test', child: _box()),
                ),
              ),
            ],
          ),
        ),
      );
      await _untilImage(tester);
      expect(_region(tester).debugDrawnFromImage, isTrue);
      expect(_region(tester).debugGridShift, Offset.zero);
    });
  });

  group('a region that keeps changing', () {
    // A pointer sweeping across a row of buttons: still for a few frames,
    // then changed again. Each image thrown away before it paid for itself
    // is a whole render of the region for nothing.
    testWidgets('is not taken again and again', (tester) async {
      final color = ValueNotifier<Color>(_red);
      addTearDown(color.dispose);
      await _pump(
        tester,
        RepaintBoundary(
          child: CustomPaint(painter: _Fill(color), size: Size.infinite),
        ),
      );
      for (var frame = 0; frame < 100; frame += 1) {
        if (frame % 5 == 0) {
          color.value = frame % 10 == 0 ? _blue : _red;
        }
        await _frame(tester);
      }
      expect(_region(tester).debugCaptureCount, lessThanOrEqualTo(2));
    });

    testWidgets('waits the usual frames again once an image paid off', (
      tester,
    ) async {
      final color = ValueNotifier<Color>(_red);
      addTearDown(color.dispose);
      await _pump(
        tester,
        RepaintBoundary(
          child: CustomPaint(painter: _Fill(color), size: Size.infinite),
        ),
      );
      final region = _region(tester);
      // Taken, then changed right away: the next one waits longer.
      await _untilImage(tester);
      color.value = _blue;
      await _frame(tester);

      Future<int> framesUntilTaken() async {
        final taken = region.debugCaptureCount;
        for (var frames = 1; frames <= StillRaster.maxStillFrames; frames++) {
          await _frame(tester);
          if (region.debugCaptureCount > taken) {
            return frames;
          }
        }
        return -1;
      }

      expect(
        await framesUntilTaken(),
        2 * StillRaster.stillFrames,
        reason: 'an image thrown away at once doubles the wait',
      );
      // Drawn long enough to pay for itself, then changed.
      for (var i = 0; i < StillRaster.maxStillFrames; i += 1) {
        await _frame(tester);
      }
      color.value = _red;
      await _frame(tester);
      expect(await framesUntilTaken(), StillRaster.stillFrames);
    });
  });

  // ─── pixels ─────────────────────────────────────────────────────────
  //
  // An image composited from an offscreen is not bit-for-bit what
  // painting in place gives — the price the user took (「가만히 있는 동안만
  // 한 장으로」: 251 of 3.46 million window pixels, none by more than 5/255,
  // measured on the real app). What must never happen is the image being a
  // RESAMPLE: that moves whole rows and columns, and the sweeps below walk
  // exactly the geometry that produces one (the rule and its history are in
  // static_raster_parity_test.dart).

  Widget onionPanel() => OnionSkinPanel(
    settings: const OnionSkinSettings(),
    currentColorOf: () => 0xFF000000,
    onChanged: (_) {},
  );

  Future<void> expectParity(
    WidgetTester tester,
    Widget child, {
    required String what,
    double left = _left,
    double width = 240,
    // [child] stands in a region of its own already.
    bool itsOwn = false,
  }) async {
    Widget inARegion(String key) => itsOwn
        ? KeyedSubtree(key: ValueKey(key), child: child)
        : StillRaster(
            key: ValueKey(key),
            debugLabel: 'parity',
            child: child,
          );
    StillRaster.debugCachePaysOverride = true;
    final fromImage = await surfaceBytes(
      tester,
      inARegion('image'),
      left: left,
      width: width,
      height: 240,
      settle: () => _untilImage(tester),
    );
    expect(
      _region(tester).debugDrawnFromImage,
      isTrue,
      reason: '$what never took its image, so nothing was compared',
    );
    StillRaster.debugCachePaysOverride = false;
    final painted = await surfaceBytes(
      tester,
      inARegion('painted'),
      left: left,
      width: width,
      height: 240,
      settle: tester.pumpAndSettle,
    );
    final ratio = tester.view.devicePixelRatio;
    final result = compareRasters(
      fromImage,
      painted,
      width: (parityCaptureWidth * ratio).round(),
      tolerance: parityRoundingTolerance,
    );
    expect(
      result.over,
      lessThanOrEqualTo(parityTieBudget),
      reason:
          '$what looks different drawn from its image than painted.\n'
          'ratio $ratio, box ${width}x240 at left $left\n'
          '${result.over} pixels beyond the rounding floor, worst channel '
          '${result.worst}, in ${result.where}\n'
          'Samples (image vs painted): ${result.samples}',
    );
  }

  testWidgets('the image really is being aligned', (tester) async {
    // The fixture-reaches-the-defect guard: every sweep below is vacuous
    // if the region happens to land on the grid anyway.
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pump(tester, onionPanel(), left: _left + 1 / 3);
    await _untilImage(tester);
    expect(_region(tester).debugGridShift, isNot(Offset.zero));
  });

  testWidgets('what a child paints outside the region is clipped the same '
      'either way', (tester) async {
    // The image covers the region's box and nothing else, so painting
    // clips to that box too — the two ways of showing it cannot disagree
    // about what is inside.
    await expectParity(
      tester,
      const OverflowBox(
        maxWidth: 900,
        maxHeight: 900,
        child: SizedBox(
          width: 900,
          height: 900,
          child: ColoredBox(color: Color(0xFFFF0000)),
        ),
      ),
      what: 'a child painting far outside its box',
    );
  });

  testWidgets('the tool column draws the same from its image', (
    tester,
  ) async {
    await expectParity(
      tester,
      ToolsPanel(tool: CanvasTool.brush, onPress: (_) {}),
      what: 'the tool column',
      itsOwn: true,
    );
  });

  for (final ratio in <double>[1.0, 1.25, 1.5, 1.75, 2.0]) {
    testWidgets('the onion panel draws the same at device ratio $ratio', (
      tester,
    ) async {
      tester.view.devicePixelRatio = ratio;
      addTearDown(tester.view.resetDevicePixelRatio);
      await expectParity(
        tester,
        onionPanel(),
        what: 'the onion panel at device ratio $ratio',
      );
    });
  }

  testWidgets('a region on a fractional pixel draws the same', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetDevicePixelRatio);
    for (var eighth = 0; eighth < 8; eighth += 1) {
      await expectParity(
        tester,
        onionPanel(),
        what: 'the onion panel at left 20 + $eighth/8',
        left: _left + eighth / 8,
      );
    }
  });

  testWidgets('a region of fractional device size draws the same', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final width in <double>[240, 240 + 1 / 3, 240.5, 240.75, 241]) {
      await expectParity(
        tester,
        onionPanel(),
        what: 'the onion panel $width wide',
        width: width,
      );
    }
  });
}
