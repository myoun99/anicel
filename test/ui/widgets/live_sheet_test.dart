import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/keyed_keep_alive_stack.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/widgets/app_icon_button.dart';
import 'package:anicel/src/ui/widgets/live_sheet.dart';
import 'package:anicel/src/ui/widgets/rail_glyph_button.dart';
import 'package:anicel/src/ui/widgets/still_raster.dart';
import 'package:anicel/src/ui/widgets/tick_layer.dart';

import '../../helpers/raster_parity.dart';

/// `LiveSheet` — where what a pointer lights is drawn (card
/// the-left-tool-strip-rebakes-on-every-hover, 11-22). What the sheet buys
/// is pinned where it is bought (`a_hover_keeps_its_regions_image_test`,
/// `a_pointer_passing_over_a_strip_takes_no_image_test`); here, that a look
/// drawn on the sheet is the look its box would have painted: the same
/// pixels, in the same place, under and over the same things.
const _red = Color(0xFFE02020);
const _green = Color(0xFF20C040);
const _blue = Color(0xFF2040E0);

/// The surface's box in the capture ([pumpSurface] puts it 20 down).
const double _left = 20;
const double _width = 300;
const double _height = 220;

/// A box that lays one colour over the whole of itself — under what the
/// sheet holds, or over it — as a face lays its state layer and a grip its
/// band ([LaidLook]).
class _Lamp extends LeafRenderObjectWidget {
  const _Lamp(
    this.color, {
    super.key,
    this.over = false,
    this.size = const Size(40, 30),
  });

  /// Null for a lamp that is out.
  final Color? color;
  final bool over;
  final Size size;

  LiveLooks? _looksOf(BuildContext context) =>
      over ? LiveSheet.overOf(context) : LiveSheet.underOf(context);

  @override
  _RenderLamp createRenderObject(BuildContext context) => _RenderLamp()
    ..lampSize = size
    ..wear(_looksOf(context))
    ..color = color;

  @override
  void updateRenderObject(BuildContext context, _RenderLamp renderObject) {
    renderObject
      ..lampSize = size
      ..wear(_looksOf(context))
      ..color = color;
  }
}

class _RenderLamp extends RenderBox {
  /// How many times the sheet drew the lamp's look.
  int drawnBySheet = 0;

  late final LaidLook<Color> laid = LaidLook<Color>(this, () => _color, (
    canvas,
    offset,
    color,
  ) {
    if (laid.onSheet) {
      drawnBySheet += 1;
    }
    canvas.drawRect(offset & size, Paint()..color = color);
  });

  Size _lampSize = Size.zero;
  Size get lampSize => _lampSize;
  set lampSize(Size value) {
    if (value != _lampSize) {
      _lampSize = value;
      markNeedsLayout();
    }
  }

  Color? _color;
  Color? get color => _color;
  set color(Color? value) {
    _color = value;
    if (attached) {
      // Said again, equal or not: what the sheet makes of an equal look
      // is the sheet's to say.
      laid.changed();
      markNeedsPaint();
    }
  }

  void wear(LiveLooks? looks) => laid.wear(looks);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    laid.attached();
  }

  @override
  void detach() {
    laid.detached();
    super.detach();
  }

  @override
  void performLayout() => size = constraints.constrain(_lampSize);

  @override
  void paint(PaintingContext context, Offset offset) =>
      laid.paint(context.canvas, offset);
}

void main() {
  Future<void> pump(WidgetTester tester, Widget surface) => pumpSurface(
    tester,
    Theme(data: buildAppTheme(), child: surface),
    left: _left,
    width: _width,
    height: _height,
  );

  /// The colour at [at], a point of the surface.
  Color at(WidgetTester tester, ByteData bytes, Offset at) =>
      capturePixelAt(tester, bytes, at + const Offset(_left, 20));

  /// How far the captures [a] and [b] are apart.
  ({int worst, int over, String where, String samples}) apart(
    WidgetTester tester,
    ByteData a,
    ByteData b,
  ) => compareRasters(
    a,
    b,
    width: (parityCaptureWidth * tester.view.devicePixelRatio).round(),
    tolerance: 0,
  );

  void expectSame(
    WidgetTester tester,
    ByteData sheet,
    ByteData inPlace, {
    required String reason,
  }) {
    final gap = apart(tester, sheet, inPlace);
    expect(
      gap.over,
      0,
      reason: '$reason — worst ${gap.worst} at ${gap.where}: ${gap.samples}',
    );
  }

  _RenderLamp lampOf(WidgetTester tester, [Finder? lamp]) =>
      tester.renderObject<_RenderLamp>(lamp ?? find.byType(_Lamp));

  /// That the scene just drawn holds the looks laid under as they are now.
  /// ⚠️A capture cannot say: it adds what changed to a scene of its own, and
  /// looks the frame left out are in it.
  void expectTheFrameHasTheLooks(WidgetTester tester) {
    final region = LiveSheet.underOf(
      tester.element(find.byType(_Lamp).first),
    )!.debugRegion!;
    final layer = region.debugLayer!;
    expect(layer.firstChild, isNotNull);
    expect(
      layer.firstChild!.debugSubtreeNeedsAddToScene,
      isFalse,
      reason: 'the looks are still to be added to a scene',
    );
  }

  group('a look laid on the sheet', () {
    testWidgets('lies under what the sheet holds, and one laid over it, '
        'over', (tester) async {
      await pump(
        tester,
        const LiveSheet(
          child: Stack(
            children: [
              Positioned(left: 10, top: 10, child: _Lamp(_red)),
              Positioned(
                left: 30,
                top: 20,
                width: 40,
                height: 30,
                child: ColoredBox(color: _blue),
              ),
              Positioned(left: 60, top: 40, child: _Lamp(_green, over: true)),
            ],
          ),
        ),
      );
      final bytes = await captureBytes(tester);
      expect(at(tester, bytes, const Offset(15, 15)), _red);
      expect(
        at(tester, bytes, const Offset(35, 25)),
        _blue,
        reason: 'the box is painted over the lamp laid under',
      );
      expect(
        at(tester, bytes, const Offset(65, 45)),
        _green,
        reason: 'the lamp laid over is painted over the box',
      );
      for (final lamp in tester.renderObjectList<_RenderLamp>(
        find.byType(_Lamp),
      )) {
        expect(lamp.laid.onSheet, isTrue);
        expect(lamp.drawnBySheet, greaterThan(0));
      }
    });

    // 🚨A filled plate lays its inside at rest and a face in it its hover
    // over that (card a-hover-in-a-capsule-or-a-dock-takes-the-regions-
    // image-again-Q3 — the shown project's tab and its ✕): laid in the
    // order they came to show, the fill laid last hid the hover.
    testWidgets('the look of a box lies under the look of one standing in '
        'it, whichever was laid first', (tester) async {
      Widget surface(Color? outer) => LiveSheet(
        child: Stack(
          children: [
            Positioned(
              left: 10,
              top: 10,
              child: _Lamp(outer, size: const Size(60, 40)),
            ),
            const Positioned(
              left: 10,
              top: 10,
              child: Padding(
                padding: EdgeInsets.all(10),
                child: Padding(
                  padding: EdgeInsets.zero,
                  child: _Lamp(_red, size: Size(20, 20)),
                ),
              ),
            ),
          ],
        ),
      );
      // The one in it lit first, the box after it.
      await pump(tester, surface(null));
      await pump(tester, surface(_blue));
      final bytes = await captureBytes(tester);
      expect(
        at(tester, bytes, const Offset(30, 30)),
        _red,
        reason: 'the deeper look over the shallower',
      );
      expect(at(tester, bytes, const Offset(15, 15)), _blue);
    });

    testWidgets('is drawn where its box stands and as large — through an '
        'offset, a shift and a scale', (tester) async {
      Widget surface(Widget Function(Widget child) sheet) => sheet(
        Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 30, top: 50),
            child: Transform.translate(
              offset: const Offset(12, 7),
              child: Transform.scale(
                scale: 2,
                alignment: Alignment.topLeft,
                child: const _Lamp(_red),
              ),
            ),
          ),
        ),
      );
      await pump(tester, surface((child) => LiveSheet(child: child)));
      expect(lampOf(tester).laid.onSheet, isTrue);
      final onSheet = await captureBytes(tester);
      await pump(tester, surface((child) => LiveSheet.inPlace(child: child)));
      expect(lampOf(tester).laid.onSheet, isFalse);
      final inPlace = await captureBytes(tester);

      // The lamp: 80 × 60 from (42, 57).
      expect(at(tester, inPlace, const Offset(118, 112)), _red);
      expect(at(tester, inPlace, const Offset(126, 112)), isNot(_red));
      expectSame(tester, onSheet, inPlace, reason: 'the lamp on the sheet');
    });

    testWidgets('🎯moves with a scroll in the scroll\'s own frame, and is '
        'cut where its box is', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      // The viewport: 220 × 140 from (40, 40). The lamp: 40 × 30, sixty
      // down what scrolls.
      Widget surface(Widget Function(Widget child) sheet) => sheet(
        Padding(
          padding: const EdgeInsets.all(40),
          child: SingleChildScrollView(
            controller: scroll,
            child: const SizedBox(
              height: 1000,
              child: Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: EdgeInsets.only(top: 60),
                  child: _Lamp(_red),
                ),
              ),
            ),
          ),
        ),
      );
      await pump(tester, surface((child) => LiveSheet(child: child)));
      var bytes = await captureBytes(tester);
      expect(at(tester, bytes, const Offset(50, 110)), _red);
      expect(at(tester, bytes, const Offset(50, 65)), isNot(_red));

      scroll.jumpTo(40);
      // One frame: the scroll's own.
      await tester.pump();
      bytes = await captureBytes(tester);
      expect(
        at(tester, bytes, const Offset(50, 65)),
        _red,
        reason: 'the look went up with its box, in that frame',
      );
      expect(at(tester, bytes, const Offset(50, 125)), isNot(_red));

      // Half out of the viewport's top: the lamp stands 20..50, the
      // viewport starts at 40.
      scroll.jumpTo(80);
      await tester.pump();
      final cut = await captureBytes(tester);
      expect(at(tester, cut, const Offset(50, 45)), _red);
      expect(
        at(tester, cut, const Offset(50, 30)),
        isNot(_red),
        reason: 'what the viewport cuts of the box, it cuts of the look',
      );
      // Another scroll view under another sheet: scrolled as far again.
      await pump(tester, surface((child) => LiveSheet.inPlace(child: child)));
      scroll.jumpTo(80);
      await tester.pump();
      expect(lampOf(tester).laid.onSheet, isFalse);
      expectSame(
        tester,
        cut,
        await captureBytes(tester),
        reason: 'the lamp half scrolled out',
      );
    });

    testWidgets('🎯stands where its box stands in the frame of a move '
        'nothing said — a boundary shifted with the box behind it', (
      tester,
    ) async {
      Widget surface(Offset shift) => LiveSheet(
        child: Align(
          alignment: Alignment.topLeft,
          child: Transform.translate(
            offset: shift,
            // The lamp is not painted again for the shift.
            child: const RepaintBoundary(child: _Lamp(_red)),
          ),
        ),
      );
      await pump(tester, surface(const Offset(10, 10)));
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 15)),
        _red,
      );
      // One frame: the move's own.
      await pump(tester, surface(const Offset(100, 80)));
      expectTheFrameHasTheLooks(tester);
      final bytes = await captureBytes(tester);
      expect(at(tester, bytes, const Offset(105, 85)), _red);
      expect(at(tester, bytes, const Offset(15, 15)), isNot(_red));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('is as large as its box in the frame the box grew in with '
        'the same look', (tester) async {
      Widget surface(Size size) => LiveSheet(
        child: Align(
          alignment: Alignment.topLeft,
          child: _Lamp(_red, size: size),
        ),
      );
      await pump(tester, surface(const Size(40, 30)));
      expect(
        at(tester, await captureBytes(tester), const Offset(80, 15)),
        isNot(_red),
      );
      await pump(tester, surface(const Size(90, 30)));
      expect(
        at(tester, await captureBytes(tester), const Offset(80, 15)),
        _red,
      );
    });

    testWidgets('is cut as its box is in the frame a clip between them '
        'changed in, the box where it was', (tester) async {
      Widget surface(double height) => LiveSheet(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 40,
            height: height,
            child: const ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                maxHeight: 30,
                child: _Lamp(_red),
              ),
            ),
          ),
        ),
      );
      await pump(tester, surface(30));
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 25)),
        _red,
      );
      await pump(tester, surface(20));
      final bytes = await captureBytes(tester);
      expect(at(tester, bytes, const Offset(15, 15)), _red);
      expect(at(tester, bytes, const Offset(15, 25)), isNot(_red));
    });

    // A region drawn from its image adds what changed under it to a scene
    // nobody shows, and its live layers stand in the image as they were
    // added there ([StillRaster]): the looks follow their boxes there too.
    testWidgets('🎯goes with its box in the frame it moves in while the '
        'region around is drawn from its image', (tester) async {
      StillRaster.debugCachePaysOverride = true;
      addTearDown(() => StillRaster.debugCachePaysOverride = null);
      final shift = ValueNotifier<Offset>(const Offset(10, 10));
      addTearDown(shift.dispose);
      Future<void> frames(int count) async {
        for (var frame = 0; frame < count; frame += 1) {
          tester.binding.scheduleFrame();
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      await pump(
        tester,
        StillRaster(
          debugLabel: 'region',
          child: LiveSheet(
            child: TickLayer(
              child: ValueListenableBuilder<Offset>(
                valueListenable: shift,
                builder: (context, offset, child) => Align(
                  alignment: Alignment.topLeft,
                  child: Transform.translate(offset: offset, child: child),
                ),
                child: const RepaintBoundary(child: _Lamp(_red)),
              ),
            ),
          ),
        ),
      );
      final region = tester.renderObject<RenderStillRaster>(
        find.byType(StillRaster),
      );
      await frames(60);
      // The tick has moved: the region draws it live from here on.
      shift.value = const Offset(30, 30);
      await frames(20);
      expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise');
      final taken = region.debugCaptureCount;

      shift.value = const Offset(100, 80);
      await frames(1);
      expect(region.debugDrawnFromImage, isTrue, reason: '⛔premise');
      expect(region.debugCaptureCount, taken, reason: '⛔premise');
      expectTheFrameHasTheLooks(tester);
      final bytes = await captureBytes(tester);
      expect(at(tester, bytes, const Offset(105, 85)), _red);
      expect(at(tester, bytes, const Offset(35, 35)), isNot(_red));
    });

    testWidgets('🎯is not drawn again while it lies still — no frame asks '
        'for it, and an equal look laid again is the same look', (
      tester,
    ) async {
      Widget surface(Color? color) => LiveSheet(
        child: Align(alignment: Alignment.topLeft, child: _Lamp(color)),
      );
      await pump(tester, surface(_red));
      await tester.pump();
      final lamp = lampOf(tester);
      final drawn = lamp.drawnBySheet;
      expect(drawn, greaterThan(0));
      expect(tester.binding.hasScheduledFrame, isFalse);

      for (var frame = 0; frame < 6; frame += 1) {
        tester.binding.scheduleFrame();
        await tester.pump();
      }
      expect(lamp.drawnBySheet, drawn, reason: 'frames drawn for others');
      expect(tester.binding.hasScheduledFrame, isFalse);

      await pump(tester, surface(const Color(0xFFE02020)));
      await tester.pump();
      expect(lamp.drawnBySheet, drawn, reason: 'an equal look laid again');

      await pump(tester, surface(_green));
      expect(lamp.drawnBySheet, drawn + 1, reason: 'another look');
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 15)),
        _green,
      );
    });

    testWidgets('is lifted as its box shows none, and as its box leaves', (
      tester,
    ) async {
      Widget surface(Widget lamp) => LiveSheet(
        child: Align(alignment: Alignment.topLeft, child: lamp),
      );
      await pump(tester, surface(const _Lamp(_red)));
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 15)),
        _red,
      );

      await pump(tester, surface(const _Lamp(null)));
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 15)),
        isNot(_red),
        reason: 'the lamp went out',
      );

      await pump(tester, surface(const _Lamp(_red)));
      await pump(tester, surface(const SizedBox(width: 40, height: 30)));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 15)),
        isNot(_red),
        reason: 'the lamp left',
      );
    });

    // 🎯Card an-outlined-button-leaves-its-edge-behind (유저 2026-12-01): the
    // tool settings keep the brush's panel with the shape tool in hand, and
    // the sheet drew its buttons' edges over the shape's settings.
    testWidgets('🎯is seen only while its box is — not for a box a stack '
        'keeps and shows not, from the frame it turns', (tester) async {
      Widget surface(int shown) => LiveSheet(
        child: Align(
          alignment: Alignment.topLeft,
          child: KeyedKeepAliveStack<int, int>(
            keys: const [0, 1],
            activeKey: shown,
            stateOf: () => shown,
            builder: (context) => shown == 0
                ? const _Lamp(_red)
                : const SizedBox(width: 40, height: 30),
          ),
        ),
      );
      await pump(tester, surface(0));
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 15)),
        _red,
      );

      await pump(tester, surface(1));
      final kept = tester.renderObject<_RenderLamp>(
        find.byType(_Lamp, skipOffstage: false),
      );
      expect(kept.attached, isTrue, reason: '⛔premise: the lamp is kept');
      expect(kept.laid.onSheet, isTrue, reason: '⛔premise: it lays its look');
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 15)),
        isNot(_red),
        reason: 'the stack shows another, in the frame it turned',
      );

      await pump(tester, surface(0));
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 15)),
        _red,
        reason: 'the stack shows the lamp again, in the frame it turned',
      );
    });

    testWidgets('is unseen from the frame its box is hidden in by what '
        'says nothing, and seen from the one it shows in', (tester) async {
      Widget surface({required bool offstage}) => LiveSheet(
        child: Align(
          alignment: Alignment.topLeft,
          child: Offstage(offstage: offstage, child: const _Lamp(_red)),
        ),
      );
      await pump(tester, surface(offstage: false));
      await pump(tester, surface(offstage: true));
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 15)),
        isNot(_red),
      );

      await pump(tester, surface(offstage: false));
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 15)),
        _red,
      );
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  // 🗣️유저 「극한으로 성능개선」: a look at rest costs every frame the app
  // draws, and a dock lays one for every well it holds.
  group('looks that lie still are one image', () {
    /// The sheet's looks laid under, as the region they are.
    RenderStillRaster looksOf(WidgetTester tester) => LiveSheet.underOf(
      tester.element(find.byType(_Lamp).first),
    )!.debugRegion!;

    Future<void> frames(WidgetTester tester, int count) async {
      for (var frame = 0; frame < count; frame += 1) {
        tester.binding.scheduleFrame();
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    /// As many lamps as there are [spots], each where it says.
    Widget lamps(Map<Offset, Color?> spots) => LiveSheet(
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final MapEntry(key: spot, value: color) in spots.entries)
            Positioned(
              left: spot.dx,
              top: spot.dy,
              child: _Lamp(color, size: const Size(20.5, 14)),
            ),
        ],
      ),
    );

    /// Far apart, two of them one over the other, and one past the sheet.
    final spots = <Offset, Color?>{
      const Offset(2, 3): _red,
      const Offset(12, 9): _green,
      const Offset(270.5, 4): _blue,
      const Offset(5, 200): _green,
      const Offset(266, 190.5): _red,
      const Offset(-9, 100): _blue,
    };

    setUp(() => StillRaster.debugCachePaysOverride = true);
    tearDown(() => StillRaster.debugCachePaysOverride = null);

    testWidgets('🎯as large as they are, not as the sheet, and the pixels '
        'they have drawn as they are', (tester) async {
      await pump(tester, lamps(spots));
      final live = await captureBytes(tester);
      expect(looksOf(tester).debugDrawnFromImage, isFalse, reason: '⛔premise');

      await frames(tester, 12);
      final looks = looksOf(tester);
      expect(looks.debugDrawnFromImage, isTrue);
      expectSame(
        tester,
        await captureBytes(tester),
        live,
        reason: 'from the image',
      );
      final ratio = tester.view.devicePixelRatio;
      // A lamp's own pixels and the one each side it may reach into.
      final lamp = (20.5 * ratio + 2) * (14 * ratio + 2);
      expect(looks.rasterBytes / 4, lessThan(spots.length * lamp * 1.5));
      expect(
        looks.rasterBytes / 4,
        lessThan(_width * ratio * _height * ratio / 8),
      );
    });

    testWidgets('🎯a look that turns is the one it is in that frame, and the '
        'image is taken again', (tester) async {
      await pump(tester, lamps(spots));
      await frames(tester, 12);
      expect(looksOf(tester).debugDrawnFromImage, isTrue, reason: '⛔premise');
      final taken = looksOf(tester).debugCaptureCount;

      await pump(tester, lamps({...spots, const Offset(5, 200): _blue}));
      expect(looksOf(tester).debugDrawnFromImage, isFalse);
      expect(
        at(tester, await captureBytes(tester), const Offset(10, 205)),
        _blue,
      );

      await frames(tester, 60);
      expect(looksOf(tester).debugDrawnFromImage, isTrue);
      expect(looksOf(tester).debugCaptureCount, taken + 1);
      expect(
        at(tester, await captureBytes(tester), const Offset(10, 205)),
        _blue,
      );
    });

    testWidgets('goes with its box in the frame it moves in', (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await pump(
        tester,
        LiveSheet(
          child: ListView(
            controller: scroll,
            children: [
              for (var row = 0; row < 40; row += 1)
                SizedBox(
                  height: 20,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _Lamp(
                      row.isEven ? _red : _green,
                      size: const Size(30, 10),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
      await frames(tester, 12);
      expect(looksOf(tester).debugDrawnFromImage, isTrue, reason: '⛔premise');
      var bytes = await captureBytes(tester);
      expect(at(tester, bytes, const Offset(5, 10)), _red);

      scroll.jumpTo(20);
      await frames(tester, 1);
      bytes = await captureBytes(tester);
      expect(at(tester, bytes, const Offset(5, 10)), _green);
      expect(at(tester, bytes, const Offset(5, 30)), _red);
    });

    testWidgets('🎯fewer than pay for an image are drawn as they are', (
      tester,
    ) async {
      const few = RenderStillRaster.paysFrom - 1;
      await pump(tester, lamps(Map.fromEntries(spots.entries.take(few))));
      await frames(tester, 60);
      expect(looksOf(tester).debugCaptureCount, 0);
      expect(looksOf(tester).standDown, StillStandDown.few);
      expect(
        looksOf(tester).debugLayer!.firstChild,
        isNot(isA<ClipRectLayer>()),
        reason: 'a clip they have no need of is one draw more in every frame',
      );

      await pump(tester, lamps(Map.fromEntries(spots.entries.take(few + 1))));
      await frames(tester, 12);
      expect(looksOf(tester).debugDrawnFromImage, isTrue);
    });

    testWidgets('🎯the region around keeps its image while a look turns', (
      tester,
    ) async {
      Widget region(Map<Offset, Color?> spots) =>
          StillRaster(debugLabel: 'region', child: lamps(spots));
      await pump(tester, region(spots));
      await frames(tester, 20);
      final around = tester.renderObject<RenderStillRaster>(
        find.byType(StillRaster),
      );
      expect(around.debugDrawnFromImage, isTrue, reason: '⛔premise');
      expect(looksOf(tester).debugDrawnFromImage, isTrue, reason: '⛔premise');
      final taken = around.debugCaptureCount;

      // As a pointer turns one: the look alone, by nothing its box paints.
      final lamp = lampOf(tester, find.byType(_Lamp).at(3)).._color = _blue;
      lamp.laid.changed();
      await frames(tester, 1);
      expect(around.debugDrawnFromImage, isTrue);
      expect(around.debugCaptureCount, taken);
      expect(
        at(tester, await captureBytes(tester), const Offset(10, 205)),
        _blue,
      );
    });
  });

  group('a box kept through a move in the tree', () {
    testWidgets('lays its look on the sheet it comes to stand in, and '
        'paints it itself where it leaves one', (tester) async {
      final kept = GlobalKey();
      Widget surface({required bool onSheet}) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            height: 100,
            child: LiveSheet(
              child: Align(
                alignment: Alignment.topLeft,
                child: onSheet ? _Lamp(_red, key: kept) : null,
              ),
            ),
          ),
          SizedBox(
            width: 100,
            height: 100,
            child: LiveSheet.inPlace(
              child: Align(
                alignment: Alignment.topLeft,
                child: onSheet ? null : _Lamp(_red, key: kept),
              ),
            ),
          ),
        ],
      );
      await pump(tester, surface(onSheet: false));
      final lamp = lampOf(tester);
      expect(lamp.laid.onSheet, isFalse);
      expect(
        at(tester, await captureBytes(tester), const Offset(115, 15)),
        _red,
      );

      await pump(tester, surface(onSheet: true));
      expect(lampOf(tester), same(lamp), reason: 'the box is kept');
      expect(lamp.laid.onSheet, isTrue);
      expect(lamp.drawnBySheet, greaterThan(0));
      var bytes = await captureBytes(tester);
      expect(at(tester, bytes, const Offset(15, 15)), _red);
      expect(at(tester, bytes, const Offset(115, 15)), isNot(_red));

      await pump(tester, surface(onSheet: false));
      expect(lampOf(tester), same(lamp));
      expect(lamp.laid.onSheet, isFalse);
      final drawn = lamp.drawnBySheet;
      await tester.pump();
      expect(lamp.drawnBySheet, drawn, reason: 'the sheet it left draws none');
      bytes = await captureBytes(tester);
      expect(at(tester, bytes, const Offset(115, 15)), _red);
      expect(at(tester, bytes, const Offset(15, 15)), isNot(_red));
    });

    testWidgets('stands on its sheet still where the sheet is kept through '
        'a move with it', (tester) async {
      // One widget, so nothing under it is built again: the lamp hears of
      // the move only by leaving the tree and coming back into it.
      final sheet = LiveSheet(
        key: GlobalKey(),
        child: const Align(alignment: Alignment.topLeft, child: _Lamp(_red)),
      );
      Widget surface({required bool moved}) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 100, height: 100, child: moved ? null : sheet),
          SizedBox(width: 100, height: 100, child: moved ? sheet : null),
        ],
      );
      await pump(tester, surface(moved: false));
      final lamp = lampOf(tester);
      expect(lamp.laid.onSheet, isTrue);
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 15)),
        _red,
      );

      await pump(tester, surface(moved: true));
      expect(lampOf(tester), same(lamp), reason: 'the box is kept');
      expect(lamp.laid.onSheet, isTrue, reason: 'its sheet came with it');
      final bytes = await captureBytes(tester);
      expect(at(tester, bytes, const Offset(115, 15)), _red);
      expect(at(tester, bytes, const Offset(15, 15)), isNot(_red));
    });
  });

  group('a look is painted in place', () {
    testWidgets('where its box stands aside, over a ground painted in the '
        'sheet — which covers a look laid under', (tester) async {
      Widget surface(Widget Function(Widget child) lampIn) => LiveSheet(
        child: ColoredBox(
          color: _blue,
          child: Align(
            alignment: Alignment.topLeft,
            child: lampIn(const _Lamp(_red)),
          ),
        ),
      );
      // ⚠️What `inPlace` is for: the ground is painted over the sheet.
      await pump(tester, surface((lamp) => lamp));
      expect(lampOf(tester).laid.onSheet, isTrue);
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 15)),
        _blue,
      );

      await pump(tester, surface((lamp) => LiveSheet.inPlace(child: lamp)));
      final lamp = lampOf(tester);
      expect(lamp.laid.onSheet, isFalse);
      expect(lamp.drawnBySheet, 0);
      expect(
        at(tester, await captureBytes(tester), const Offset(15, 15)),
        _red,
      );
    });

    testWidgets('where its box is built over the sheet and drawn '
        'elsewhere — an overlay\'s', (tester) async {
      final portal = OverlayPortalController()..show();
      await pump(
        tester,
        Overlay(
          initialEntries: [
            OverlayEntry(
              builder: (context) => LiveSheet(
                child: OverlayPortal(
                  controller: portal,
                  overlayChildBuilder: (context) => const Positioned(
                    left: 150,
                    top: 100,
                    child: _Lamp(_red),
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      final lamp = lampOf(tester);
      expect(lamp.laid.onSheet, isFalse);
      expect(lamp.drawnBySheet, 0);
      expect(
        at(tester, await captureBytes(tester), const Offset(155, 105)),
        _red,
      );
    });
  });

  testWidgets('a plate that paints itself, with no shape to light, paints '
      'nothing again for a pointer on it — and one with a shape does', (
    tester,
  ) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(290, 190));
    Future<bool> repaintsFor(RoundedSuperellipseBorder? shape) async {
      await mouse.moveTo(const Offset(290, 190));
      await pump(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: RailPlateButton(
            tooltip: '',
            shape: shape,
            onPressed: () {},
            child: const SizedBox(width: 60, height: 40),
          ),
        ),
      );
      final plate = tester.renderObject(find.byType(RailPlateButton));
      expect(plate.debugNeedsPaint, isFalse);
      await mouse.moveTo(const Offset(30, 20));
      return plate.debugNeedsPaint;
    }

    expect(await repaintsFor(null), isFalse);
    expect(await repaintsFor(AppShapes.container(4)), isTrue);
  });

  group('a face on the sheet', () {
    /// The button's captures at rest, under the pointer and pressed.
    Future<({ByteData rest, ByteData hovered, ByteData pressed})> looksOf(
      WidgetTester tester,
      TestGesture mouse,
      Widget surface,
    ) async {
      Future<void> frames() async {
        for (var frame = 0; frame < 3; frame += 1) {
          await tester.pump();
        }
      }

      await mouse.moveTo(const Offset(400, 280));
      await pump(tester, surface);
      await frames();
      final rest = await captureBytes(tester);
      await mouse.moveTo(tester.getCenter(find.byType(AppIconButton)));
      await frames();
      final hovered = await captureBytes(tester);
      await mouse.down(tester.getCenter(find.byType(AppIconButton)));
      await frames();
      final pressed = await captureBytes(tester);
      await mouse.up();
      await frames();
      return (rest: rest, hovered: hovered, pressed: pressed);
    }

    Future<TestGesture> mouseOf(WidgetTester tester) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(400, 280));
      addTearDown(mouse.removePointer);
      return mouse;
    }

    /// A button of [icon] lights on the sheet the pixels it lights in
    /// place: at rest, under the pointer, and pressed.
    Future<void> lightsAsInPlace(WidgetTester tester, Widget icon) async {
      final mouse = await mouseOf(tester);
      Widget surface(Widget Function(Widget child) sheet) => sheet(
        Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: AppIconButton(
              keyValue: 'lit',
              tooltip: 'Lit',
              icon: icon,
              onPressed: () {},
            ),
          ),
        ),
      );
      final inPlace = await looksOf(
        tester,
        mouse,
        surface((child) => LiveSheet.inPlace(child: child)),
      );
      final onSheet = await looksOf(
        tester,
        mouse,
        surface((child) => LiveSheet(child: child)),
      );

      expect(
        apart(tester, inPlace.rest, inPlace.hovered).over,
        greaterThan(100),
        reason: 'a hover is seen',
      );
      expect(
        apart(tester, inPlace.rest, inPlace.pressed).over,
        greaterThan(100),
        reason: 'a press is seen',
      );
      expectSame(tester, onSheet.rest, inPlace.rest, reason: 'at rest');
      expectSame(
        tester,
        onSheet.hovered,
        inPlace.hovered,
        reason: 'under the pointer',
      );
      expectSame(tester, onSheet.pressed, inPlace.pressed, reason: 'pressed');
    }

    // Both faces an icon button wears (`AppIconButton` says which icon is
    // which): the glyph it draws itself, and the box around a widget.
    testWidgets(
      '🎯lights the pixels it lights in place — under the pointer, and '
      'pressed',
      (tester) => lightsAsInPlace(tester, const Icon(Icons.draw)),
    );

    testWidgets(
      '🎯and so does the face around an icon that is a widget',
      (tester) => lightsAsInPlace(tester, const Icon(Icons.draw, size: 18)),
    );

    testWidgets('🎯shows the keyboard\'s focus on the sheet it comes to with '
        'it, as in place', (tester) async {
      final kept = GlobalKey();
      Widget surface(Widget Function(Widget child) sheet) => sheet(
        Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: AppIconButton(
              key: kept,
              keyValue: 'focused',
              tooltip: 'Focused',
              icon: const Icon(Icons.draw),
              onPressed: () {},
            ),
          ),
        ),
      );
      Widget inPlace(Widget child) => LiveSheet.inPlace(child: child);
      Widget onSheet(Widget child) => LiveSheet(child: child);

      await pump(tester, surface(inPlace));
      final rest = await captureBytes(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.pump();
      final focused = await captureBytes(tester);
      expect(
        apart(tester, rest, focused).over,
        greaterThan(100),
        reason: 'the focus is seen',
      );

      // The same button with its focus, on a sheet now: neither its hover
      // nor its spec changed, and the sheet is to draw what it shows.
      await pump(tester, surface(onSheet));
      await tester.pump();
      expectSame(
        tester,
        await captureBytes(tester),
        focused,
        reason: 'focused, come to a sheet',
      );

      await pump(tester, surface(inPlace));
      await tester.pump();
      expectSame(
        tester,
        await captureBytes(tester),
        focused,
        reason: 'focused, in place again',
      );
    });

    testWidgets('lights as it is told to while the pointer is on it — '
        'selected under the pointer', (tester) async {
      final mouse = await mouseOf(tester);
      Widget surface(
        Widget Function(Widget child) sheet, {
        required bool selected,
      }) => sheet(
        Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: AppIconButton(
              keyValue: 'lit',
              tooltip: 'Lit',
              icon: const Icon(Icons.draw),
              isSelected: selected,
              onPressed: () {},
            ),
          ),
        ),
      );
      Future<({ByteData before, ByteData after})> toldUnderThePointer(
        Widget Function(Widget child) sheet,
      ) async {
        await mouse.moveTo(const Offset(400, 280));
        await pump(tester, surface(sheet, selected: false));
        await mouse.moveTo(tester.getCenter(find.byType(AppIconButton)));
        await tester.pump();
        await tester.pump();
        final before = await captureBytes(tester);
        await pump(tester, surface(sheet, selected: true));
        await tester.pump();
        return (before: before, after: await captureBytes(tester));
      }

      final inPlace = await toldUnderThePointer(
        (child) => LiveSheet.inPlace(child: child),
      );
      final onSheet = await toldUnderThePointer(
        (child) => LiveSheet(child: child),
      );
      expect(
        apart(tester, inPlace.before, inPlace.after).over,
        greaterThan(0),
        reason: 'selected is seen',
      );
      expectSame(tester, onSheet.before, inPlace.before, reason: 'before');
      expectSame(tester, onSheet.after, inPlace.after, reason: 'selected');
    });

    testWidgets('takes its light with it as it leaves under the '
        'pointer', (tester) async {
      final mouse = await mouseOf(tester);
      Widget surface({required bool there}) => LiveSheet(
        child: Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: there
                ? AppIconButton(
                    keyValue: 'leaving',
                    tooltip: 'Leaving',
                    icon: const Icon(Icons.draw),
                    onPressed: () {},
                  )
                : null,
          ),
        ),
      );
      await pump(tester, surface(there: false));
      final bare = await captureBytes(tester);

      await pump(tester, surface(there: true));
      await mouse.moveTo(tester.getCenter(find.byType(AppIconButton)));
      await tester.pump();
      await tester.pump();
      expect(
        apart(tester, bare, await captureBytes(tester)).over,
        greaterThan(100),
        reason: 'the button is there, lit',
      );

      await pump(tester, surface(there: false));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expectSame(
        tester,
        await captureBytes(tester),
        bare,
        reason: 'no light is left where it stood',
      );
    });

    // 🗣️card a-hover-in-a-capsule-or-a-dock-takes-the-regions-image-again-Q3
    // (유저 2026-11-26, 「채움까지 불빛 층에」). ↩️Q1 (11-24) had it paint its
    // own inside, in place.
    testWidgets('an outlined face lays its inside on the sheet, its hover '
        'over it — the pixels it paints in place', (tester) async {
      final mouse = await mouseOf(tester);
      final face = Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: AppIconButton(
            keyValue: 'edged',
            tooltip: 'Edged',
            icon: const Icon(Icons.draw),
            outlined: true,
            onPressed: () {},
          ),
        ),
      );
      // In place, on the ground painted around it; on the sheet, on the
      // ground the sheet paints under its looks ([LiveSheet.ground]).
      final inPlace = await looksOf(
        tester,
        mouse,
        LiveSheet.inPlace(
          child: ColoredBox(color: AppColors.surface, child: face),
        ),
      );
      final onSheet = await looksOf(
        tester,
        mouse,
        LiveSheet(ground: AppColors.surface, child: face),
      );
      expect(
        LiveSheet.underOf(tester.element(find.byType(AppIconButton)))?.debugLaid,
        1,
        reason: 'laid on the sheet at rest',
      );
      expect(
        apart(tester, inPlace.rest, inPlace.hovered).over,
        greaterThan(100),
        reason: 'a hover is seen',
      );
      expectSame(tester, onSheet.rest, inPlace.rest, reason: 'at rest');
      expectSame(
        tester,
        onSheet.hovered,
        inPlace.hovered,
        reason: 'under the pointer',
      );
    });
  });
}
