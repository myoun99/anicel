import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_correction.dart';
import 'package:anicel/src/models/brush_edit_canvas_input_settings.dart';
import 'package:anicel/src/models/brush_in_and_out.dart';
import 'package:anicel/src/models/brush_mixing_method.dart';
import 'package:anicel/src/models/brush_shape.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/brush_stroke_commit_data.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/canvas_touch_contacts.dart';
import 'package:anicel/src/ui/canvas/interactive_brush_edit_canvas_view.dart';

import '../brush_canvas_test_helpers.dart';

/// 🚨THE LINE IS SEEN TO THE PEN AT EVERY POINT, and its last half — whose way
/// is known a point later (`StrokeCurve`, F-749-Q2) — is taken back without
/// a trace: at every point the screen shows, to the byte, what would land were
/// the pen to lift there, whatever a brush carries along its line.
void main() {
  setUp(() {
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInput.settings.value.copyWith(
      curvesFastStrokes: true,
    );
  });
  tearDown(() {
    CanvasTouchContacts.reset();
    AppInput.settings.value = AppInputSettings.testCorpusBaseline;
  });

  const side = 128;
  const canvas = CanvasSize(width: 3 * side, height: 2 * side);

  /// Bands of ink with bare canvas between: what a mixing brush lifts, a blur
  /// rubs and an eraser takes.
  final cel = BitmapSurface(
    canvasSize: canvas,
    tileSize: side,
    tiles: {
      for (var row = 0; row < 2; row += 1)
        for (var column = 0; column < 3; column += 1)
          TileCoord(x: column, y: row): BitmapTile(
            size: side,
            pixels: Uint8List.fromList([
              for (var y = 0; y < side; y += 1)
                for (var x = 0; x < side; x += 1)
                  ...((x ~/ 24).isEven
                      ? [200, 40 + column * 60, 30, 255]
                      : const [0, 0, 0, 0]),
            ]),
          ),
    },
  );

  /// Points far apart, over the corners of the tiles, round a hook the line
  /// never goes to the end of.
  const hand = [
    Offset(40, 60),
    Offset(90, 60),
    Offset(150, 110),
    Offset(120, 170),
    Offset(125, 100),
    Offset(260, 90),
    Offset(262, 150),
    Offset(255, 140),
  ];

  BrushTipMask grain(int seed) => BrushTipMask(
    id: 'grain $seed',
    size: 16,
    alpha: Uint8List.fromList([
      for (var i = 0; i < 256; i += 1) (i * seed * 37) % 256,
    ]),
  );

  const round = BrushShape(
    size: 24,
    color: 0xFF2040C0,
    flow: 0.5,
    hardness: 0.7,
    correction: BrushCorrection.none,
  );

  final brushes = <String, BrushEditCanvasInputSettings>{
    for (final MapEntry(key: name, value: shape) in <String, BrushShape>{
      'dabs that lay their share': round,
      'whole stamps thrown apart': round.copyWith(
        spacing: 0.6,
        scatterRadiusRatio: 0.7,
        scatterCount: 2,
      ),
      'a line that comes in': round.copyWith(
        inAndOut: const BrushInAndOut(inLength: 200),
      ),
      'a paper met by each dab': round.copyWith(textureMaskSource: grain(3)),
      'a paper met by the whole stroke': round.copyWith(
        textureMaskSource: grain(3),
        textureOnStroke: true,
      ),
      'a second tip': round.copyWith(
        dualMask: grain(5),
        dualSpacing: 0.3,
        dualDensity: 0.8,
      ),
      'a brush that mixes': round.copyWith(
        mixesGroundColor: true,
        paintAmount: 0.4,
      ),
      'a brush with no paint of its own': round.copyWith(
        mixesGroundColor: true,
        paintAmount: 0,
      ),
      'a brush that blurs': round.copyWith(
        mixesGroundColor: true,
        mixingMethod: BrushMixingMethod.blur,
      ),
    }.entries)
      name: BrushEditCanvasInputSettings.fromShape(shape),
    'half as strong': BrushEditCanvasInputSettings.fromShape(
      round,
    ).copyWith(opacity: 0.5),
    'an eraser': BrushEditCanvasInputSettings.fromShape(round, erase: true),
  };

  Map<TileCoord, Uint8List> pixelsOf(Map<TileCoord, BitmapTile> over) => {
    for (final MapEntry(key: coord, value: tile) in cel.tiles.entries)
      coord: Uint8List.fromList((over[coord] ?? tile).pixels),
  };

  /// A fresh canvas a stroke of [settings] is drawn on, and what shows it.
  Future<ActiveStrokeOverlayModel> opens(
    WidgetTester tester,
    BrushEditCanvasInputSettings settings, {
    ValueChanged<BrushStrokeCommitData>? onLanded,
  }) async {
    final overlay = ActiveStrokeOverlayModel();
    addTearDown(overlay.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: InteractiveBrushEditCanvasView(
              key: UniqueKey(),
              celNow: () => cel,
              layerId: const LayerId('layer-a'),
              pictureId: const PictureId.first(FrameId('frame-a')),
              inputSettings: () => settings,
              overlayModel: overlay,
              onSourceStrokeCommitted: (data) => onLanded?.call(data),
            ),
          ),
        ),
      ),
    );
    return overlay;
  }

  /// When the pen's sample [at] is taken.
  Duration when(int at) => Duration(milliseconds: 100 + 8 * at);

  /// The pen at [place], its sample [at] of a stroke, seen by a frame.
  Future<void> samples(WidgetTester tester, Offset place, int at) async {
    final position = canvasGlobalOffset(tester, place);
    tester.binding.handlePointerEvent(
      at == 0
          ? PointerDownEvent(
              pointer: 1,
              kind: PointerDeviceKind.stylus,
              position: position,
              timeStamp: when(at),
              pressure: 1,
              pressureMin: 0,
              pressureMax: 1,
            )
          : PointerMoveEvent(
              pointer: 1,
              kind: PointerDeviceKind.stylus,
              position: position,
              timeStamp: when(at),
              pressure: 1,
              pressureMin: 0,
              pressureMax: 1,
            ),
    );
    await tester.pump();
  }

  /// The pen through the first [to] points of [hand]: what each step shows,
  /// and what lands as it lifts there.
  Future<
    ({List<Map<TileCoord, Uint8List>> shown, Map<TileCoord, Uint8List> landed})
  >
  draws(
    WidgetTester tester,
    BrushEditCanvasInputSettings settings, {
    required int to,
  }) async {
    BrushStrokeCommitData? landed;
    final overlay = await opens(
      tester,
      settings,
      onLanded: (data) => landed = data,
    );
    final shown = <Map<TileCoord, Uint8List>>[];
    for (var at = 0; at < to; at += 1) {
      await samples(tester, hand[at], at);
      shown.add(pixelsOf(overlay.shownTiles));
    }
    tester.binding.handlePointerEvent(
      PointerUpEvent(
        pointer: 1,
        kind: PointerDeviceKind.stylus,
        position: canvasGlobalOffset(tester, hand[to - 1]),
        timeStamp: when(to),
      ),
    );
    await tester.pump();
    return (
      shown: shown,
      landed: pixelsOf({
        for (final (:coord, :tile) in landed!.promotedTiles!) coord: tile,
      }),
    );
  }

  int apart(Map<TileCoord, Uint8List> one, Map<TileCoord, Uint8List> other) {
    var differ = 0;
    for (final MapEntry(key: coord, value: bytes) in one.entries) {
      final there = other[coord]!;
      for (var at = 0; at < bytes.length; at += 1) {
        differ += bytes[at] == there[at] ? 0 : 1;
      }
    }
    return differ;
  }

  for (final MapEntry(key: name, value: settings) in brushes.entries) {
    testWidgets('🎯$name: at every point the screen shows what a lift there '
        'lands', (tester) async {
      final whole = await draws(tester, settings, to: hand.length);
      for (var to = 2; to <= hand.length; to += 1) {
        final lifted = await draws(tester, settings, to: to);
        expect(
          apart(whole.shown[to - 1], lifted.landed),
          0,
          reason: 'at point $to of ${hand.length}',
        );
        expect(
          apart(whole.shown[to - 1], whole.shown[to - 2]),
          greaterThan(0),
          reason: '⛔premise: point $to shows something',
        );
      }
    });
  }

  testWidgets('🚨a stroke let go leaves nothing for the next to show: its end, '
      'shown and not laid, goes with it', (tester) async {
    final settings = BrushEditCanvasInputSettings.fromShape(round);
    Future<Map<TileCoord, Uint8List>> pressed({required bool afterOne}) async {
      final overlay = await opens(tester, settings);
      if (afterOne) {
        await samples(tester, hand[4], 0);
        await samples(tester, hand[5], 1);
        expect(overlay.shownTiles, isNotEmpty, reason: '⛔premise');
        tester.binding.handlePointerEvent(
          PointerCancelEvent(
            pointer: 1,
            kind: PointerDeviceKind.stylus,
            position: canvasGlobalOffset(tester, hand[5]),
            timeStamp: when(2),
          ),
        );
        await tester.pump();
        expect(overlay.shownTiles, isEmpty, reason: '⛔premise: let go');
      }
      await samples(tester, hand[0], 0);
      final shown = pixelsOf(overlay.shownTiles);
      tester.binding.handlePointerEvent(
        PointerCancelEvent(
          pointer: 1,
          kind: PointerDeviceKind.stylus,
          position: canvasGlobalOffset(tester, hand[0]),
          timeStamp: when(1),
        ),
      );
      await tester.pump();
      return shown;
    }

    final alone = await pressed(afterOne: false);
    expect(apart(alone, pixelsOf(const {})), greaterThan(0));
    expect(apart(await pressed(afterOne: true), alone), 0);
  });

  testWidgets('the line reaches the pen at every point, and turns inside the '
      'corner the points make', (tester) async {
    final settings = BrushEditCanvasInputSettings.fromShape(
      round.copyWith(size: 6, flow: 1, hardness: 1),
    );
    final bare = pixelsOf(const {});
    final drawn = await draws(tester, settings, to: hand.length);
    bool inked(Map<TileCoord, Uint8List> shown, Offset at) {
      final (x, y) = (at.dx.floor(), at.dy.floor());
      final coord = TileCoord(x: x ~/ side, y: y ~/ side);
      final byte = ((y % side) * side + x % side) * 4 + 2;
      return shown[coord]![byte] != bare[coord]![byte];
    }

    for (final (at, shown) in drawn.shown.indexed) {
      expect(inked(shown, hand[at]), isTrue, reason: 'point $at: at the pen');
    }
    // The hook's end, shown and taken back; and a quarter of the way from it
    // to the middle between its two neighbours' middles, where the curve is.
    const hook = 3;
    expect(inked(drawn.shown.last, hand[hook]), isFalse);
    final curve = (hand[hook - 1] + hand[hook] * 6 + hand[hook + 1]) / 8;
    expect(inked(drawn.shown.last, curve), isTrue);
  });
}
