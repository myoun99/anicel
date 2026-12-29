import 'dart:ui' show Offset, Size;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/effect_handle.dart';
import 'package:anicel/src/models/effect_handles.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/ui/canvas/canvas_viewport_offset.dart';
import 'package:anicel/src/ui/canvas/effect_marks_shown.dart';
import 'package:anicel/src/ui/canvas/row_transform_box.dart'
    show RowBoxGuideInk;
import 'package:anicel/src/ui/widgets/handle_mark.dart';
import 'package:flutter_test/flutter_test.dart';

/// Where the strips, the colours and the colour to take of an effect are on
/// screen ([EffectMarksShown.laidOn]).
void main() {
  const paper = CanvasSize(width: 400, height: 300);
  const room = Size(800, 600);

  EffectMarksShown shownOf(
    LayerEffect effect, [
    List<EffectHandle>? handles,
  ]) => EffectMarksShown(
    sampleLayerEffectAt(
      effect,
      frameIndex: 0,
      blocks: null,
      worn: null,
    ),
    handles ?? handlesOfEffect(effect),
    paper: paper,
    lane: null,
    toCanvas: (point) => point,
    fromCanvas: (point) => point,
  );

  LayerEffect effectOf(EffectKind kind, [Map<String, double> values = const {}]) =>
      LayerEffect(
        id: const EffectId('fx'),
        kind: kind,
        parameters: {
          for (final MapEntry(:key, :value) in values.entries)
            key: EffectParameter(value: value),
        },
      );

  /// Where each carried mark is drawn.
  List<Offset> drawn(EffectMarksShown marks, CanvasViewport viewport) => [
    for (final mark in marks.laidOn(viewport, room).carried)
      viewport.canvasToViewportOffset(mark.at) + mark.aside,
  ];

  test('the marks of no place stand side by side under the picture\'s '
      'middle, none on another', () {
    final marks = shownOf(effectOf(EffectKind.fourColorGradient));
    final at = drawn(marks, CanvasViewport(panX: 100, panY: 50));
    expect(at, hasLength(3));
    expect(at[1].dx, closeTo(100 + 200, 1e-9));
    for (final one in at) {
      expect(one.dy, closeTo(50 + 300 + 14, 1e-9));
    }
    expect(at[1].dx - at[0].dx, handleStripLong + 10);
    expect(at[2].dx - at[1].dx, handleStripLong + 10);
  });

  test('🎯a value that is not read has no mark, and one that comes to be '
      'read has its own', () {
    List<String?> carriedOn(double ground) => [
      for (final mark in shownOf(
        effectOf(EffectKind.unmult, {'unmultGround': ground}),
      ).laidOn(CanvasViewport(), room).carried)
        mark.handle.value,
    ];
    expect(carriedOn(0), ['unmultBlack', 'unmultSoftness']);
    expect(carriedOn(1), ['unmultWhite', 'unmultSoftness']);
  });

  test('🚨where the picture\'s foot is out of the view they stand at the '
      'view\'s own, all of them in it', () {
    final marks = shownOf(effectOf(EffectKind.glow, {'glowColors': 1}));
    for (final view in [
      CanvasViewport(zoom: 8, panX: -900, panY: -300),
      CanvasViewport(zoom: 8, panX: 700, panY: -2000),
      CanvasViewport(zoom: 8, panX: -3100, panY: -2900),
      CanvasViewport(panY: -900),
    ]) {
      final laid = marks.laidOn(view, room);
      final feet = [
        for (final mark in laid.carried)
          if (mark.shape == HandleMarkShape.strip)
            view.canvasToViewportOffset(mark.at) + mark.aside,
        for (final swatch in laid.swatches) swatch.at,
      ];
      expect(feet, hasLength(4));
      for (final one in feet) {
        expect(one.dx, inInclusiveRange(20, room.width - 20), reason: '$view');
        expect(one.dy, inInclusiveRange(14, room.height - 14), reason: '$view');
      }
    }
  });

  test('a share and a colour about a place hang beside it: the strip under '
      'it, the colour along its way, a line back to it', () {
    final marks = shownOf(
      effectOf(EffectKind.dropShadow, {
        'shadowDirection': 90,
        'shadowDistance': 50,
      }),
    );
    final view = CanvasViewport(zoom: 2);
    final laid = marks.laidOn(view, room);
    final [_, _, strip] = laid.carried;
    expect(strip.shape, HandleMarkShape.strip);
    expect(strip.at.x, closeTo(250, 1e-9));
    expect(strip.at.y, closeTo(150, 1e-9));
    expect(strip.aside, const Offset(0, 24));

    // The shadow falls to the right, and its colour is past its end.
    final colour = laid.swatches.single;
    expect(colour.at.dx, closeTo(2 * 250 + 26, 1e-6));
    expect(colour.at.dy, closeTo(2 * 150, 1e-6));
    final leader = laid.guides.last;
    expect(leader.ink, RowBoxGuideInk.leader);
    expect(leader.line.first.x, closeTo(250, 1e-9));
    expect(leader.line.last.x, closeTo(250 + 13, 1e-9));
  });

  test('a colour to take stands where it is drawn: what it is on is what it '
      'takes', () {
    final marks = shownOf(effectOf(EffectKind.colorKey));
    final pick = marks
        .laidOn(CanvasViewport(), room)
        .carried
        .singleWhere((mark) => mark.handle.mark == EffectMark.pick);
    expect(pick.shape, HandleMarkShape.pick);
    expect(pick.aside, Offset.zero);
    expect(pick.valuesAt, isNull);
    expect(pick.at.y, closeTo(300 + 14, 1e-9));

    // About a place, it is beside it — and there it is what it takes.
    final beside = shownOf(effectOf(EffectKind.colorKey), const [
      EffectHandle(EffectMark.pick, value: 'keyColor', way: 180, about: 'p'),
    ]).laidOn(CanvasViewport(zoom: 2), room).carried.single;
    expect(beside.at.x, closeTo(200, 1e-9));
    expect(beside.at.y, closeTo(150 + 13, 1e-9));
    expect(beside.aside, Offset.zero);
  });

  test('a strip carries its whole range in its length, across the screen '
      'however the canvas is turned', () {
    final marks = shownOf(effectOf(EffectKind.noise, {'noiseAmount': 30}));
    for (final view in [
      CanvasViewport(zoom: 3),
      CanvasViewport(zoom: 0.5, rotationDegrees: 40),
    ]) {
      final strip = marks.laidOn(view, room).carried.single;
      expect(strip.share, closeTo(0.3, 1e-9));
      final stood = view.canvasToViewportOffset(strip.at);
      Map<String, double> carriedBy(Offset by) =>
          strip.valuesAt!(view.viewportOffsetToCanvas(stood + by));
      expect(
        carriedBy(const Offset(handleStripLong / 2, 9))['noiseAmount'],
        closeTo(80, 1e-6),
      );
      expect(
        carriedBy(const Offset(-handleStripLong, 0))['noiseAmount'],
        closeTo(-70, 1e-6),
        reason: 'its lane keeps it to its range, not the strip',
      );
    }
  });

  test('⛔premise: a point is where its cross is', () {
    final marks = shownOf(effectOf(EffectKind.spherize));
    expect(marks.points.single.at, CanvasPoint(x: 200, y: 150));
  });
}
