import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_tip_mask.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/separable_blend_mode.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/brush_commit_builder.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';

/// The live stroke is CPU-rasterized with the same math as the commit path,
/// so the pixels on screen while drawing must be byte-identical to the
/// committed pixels — for every hardness, tip shape, and fractional center.
/// These tests lock that unification:
///
/// 1. `BrushLiveStrokeRasterizer` output == `materialize...` output, exactly.
/// 2. The pen-up composite fast path == full re-rasterization onto a painted
///    base, within one rounding step (source-over associativity).
/// 3. The overlay's decoded tile images — drawn through the production
///    painter exactly like committed tiles — reproduce the buffer's
///    premultiplied bytes: initial decode, mid-decode coalescing, and the
///    source-over composite onto committed artwork.

BrushDab _dab({
  required double x,
  required double y,
  double size = 10,
  int color = 0xFF336699,
  double opacity = 0.8,
  double flow = 0.7,
  double hardness = 0.5,
  BrushTipShape tipShape = BrushTipShape.round,
  int sequence = 0,
  double roundness = 1.0,
  double angleDegrees = 0.0,
  BrushTipMask? tipMask,
  BrushDualView? dual,
  bool second = false,
  BrushTipMask? textureMask,
  double textureScale = 1.0,
  double textureDensity = 1.0,
}) {
  return BrushDab(
    center: CanvasPoint(x: x, y: y),
    color: color,
    size: size,
    opacity: opacity,
    flow: flow,
    hardness: hardness,
    tipShape: tipShape,
    pressure: 1.0,
    sequence: sequence,
    roundness: roundness,
    angleDegrees: angleDegrees,
    tipMask: tipMask,
    dual: dual,
    second: second,
    textureMask: textureMask,
    textureScale: textureScale,
    textureDensity: textureDensity,
  );
}

/// A dab of a stroke's second tip as `BrushSecondStroke` lays it.
BrushDab _second({
  required double x,
  required double y,
  required BrushDualView dual,
  double size = 10,
}) => _dab(
  x: x,
  y: y,
  size: size,
  color: 0xFF000000,
  opacity: 1.0,
  flow: 1.0,
  tipMask: _testTipMask,
  dual: dual,
  second: true,
);

const _fullMultiply = BrushDualView();
const _halfOverlay = BrushDualView(
  compositeMode: SeparableBlendMode.overlay,
  density: 0.5,
);

/// Deterministic 8x8 gradient-with-holes mask for parity scenarios.
final BrushTipMask _testTipMask = BrushTipMask(
  id: 'parity-test-tip',
  size: 8,
  alpha: Uint8List.fromList([
    for (var index = 0; index < 64; index += 1)
      if (index % 7 == 0) 0 else ((index * 4 + 16) % 256),
  ]),
);

const int _canvasWidth = 40;
const int _canvasHeight = 40;
const _canvasSize = CanvasSize(width: _canvasWidth, height: _canvasHeight);
final _pasteboard = _canvasSize.pasteboardAt(PasteboardReach.whole);

/// Canvas-wide straight-alpha bytes of the sparse live rasterizer.
Uint8List _rasterizerBytes(BrushLiveStrokeRasterizer rasterizer) {
  final bytes = Uint8List(_canvasWidth * _canvasHeight * 4);
  for (var y = 0; y < _canvasHeight; y += 1) {
    rasterizer.copyRow(0, y, _canvasWidth, bytes, y * _canvasWidth * 4);
  }
  return bytes;
}

Uint8List _liveBufferFor(List<BrushDab> dabs) {
  final rasterizer = BrushLiveStrokeRasterizer(pasteboard: _pasteboard);
  rasterizer.blendFrom(dabs, from: 0);
  return _rasterizerBytes(rasterizer);
}

/// Canvas-wide straight-alpha bytes of the materialized surface.
Uint8List _materializedBytes(
  List<BrushDab> dabs, {
  BitmapSurface? baseSurface,
}) {
  final result = materializeBrushDabSequenceOnBitmapSurface(
    surface:
        baseSurface ?? BitmapSurface(canvasSize: _canvasSize),
    sequence: BrushDabSequence(dabs),
  );
  return _surfaceBytes(result.surface);
}

Uint8List _surfaceBytes(BitmapSurface surface) {
  final bytes = Uint8List(_canvasWidth * _canvasHeight * 4);
  final tile = surface.tileAt(TileCoord(x: 0, y: 0));
  if (tile == null) {
    return bytes;
  }
  final tilePixels = tile.pixels;
  for (var y = 0; y < _canvasHeight; y += 1) {
    for (var x = 0; x < _canvasWidth; x += 1) {
      final tileOffset = (y * tile.size + x) * 4;
      final outOffset = (y * _canvasWidth + x) * 4;
      for (var channel = 0; channel < 4; channel += 1) {
        bytes[outOffset + channel] = tilePixels[tileOffset + channel];
      }
    }
  }
  return bytes;
}

void _expectExact(Uint8List actual, Uint8List expected, String reason) {
  expect(actual.length, expected.length);
  for (var index = 0; index < actual.length; index += 1) {
    if (actual[index] != expected[index]) {
      final pixel = index ~/ 4;
      fail(
        '$reason: channel ${index % 4} at pixel '
        '(${pixel % _canvasWidth}, ${pixel ~/ _canvasWidth}) is '
        '${actual[index]}, expected ${expected[index]}.',
      );
    }
  }
}

void main() {
  group('live stroke rasterizer matches the commit rasterizer exactly', () {
    final scenarios = <String, List<BrushDab>>{
      'hard round dab on fractional center': [
        _dab(x: 9.13, y: 8.62, hardness: 1.0, opacity: 1.0, flow: 1.0),
      ],
      'soft round dab on fractional center': [
        _dab(x: 14.37, y: 12.81, size: 16, hardness: 0.3),
      ],
      'fully soft dab': [_dab(x: 14.5, y: 14.5, hardness: 0.0, size: 16)],
      'square tip dab': [_dab(x: 11.4, y: 9.7, tipShape: BrushTipShape.square)],
      'overlapping translucent stroke': [
        for (var i = 0; i < 6; i += 1)
          _dab(
            x: 7.37 + i * 3.21,
            y: 9.81 + i * 1.43,
            color: 0x8040A0C0,
            sequence: i,
          ),
      ],
      'canvas edge overhang': [
        _dab(x: 0.6, y: 0.4, size: 14, sequence: 0),
        _dab(x: 38.7, y: 38.9, size: 14, sequence: 1),
      ],
      'soft elliptical tip on fractional center': [
        _dab(
          x: 14.37,
          y: 12.81,
          size: 16,
          hardness: 0.3,
          roundness: 0.4,
          angleDegrees: 30,
        ),
      ],
      'hard thin elliptical tip': [
        _dab(
          x: 19.5,
          y: 19.5,
          size: 24,
          hardness: 1.0,
          opacity: 1.0,
          flow: 1.0,
          roundness: 0.05,
          angleDegrees: 137,
        ),
      ],
      'sampled tip on fractional center': [
        _dab(x: 14.37, y: 12.81, size: 16, tipMask: _testTipMask),
      ],
      'paper-textured translucent stroke (canvas-anchored)': [
        for (var i = 0; i < 3; i += 1)
          _dab(
            x: 9.6 + i * 5.2,
            y: 13.1 + i * 2.3,
            size: 12,
            color: 0x9040A0C0,
            hardness: 0.6,
            textureMask: _testTipMask,
            textureScale: 0.8,
            textureDensity: 0.9,
            sequence: i,
          ),
      ],
      'paper texture under a dual stroke\'s sampled tip': [
        _dab(
          x: 16.4,
          y: 15.8,
          size: 14,
          tipMask: _testTipMask,
          dual: _halfOverlay,
          textureMask: _testTipMask,
          textureScale: 1.2,
          textureDensity: 0.5,
        ),
        _second(x: 15.1, y: 16.9, size: 10, dual: _halfOverlay),
      ],
      'dual stroke over a soft round dab': [
        _dab(x: 13.4, y: 12.7, size: 14, hardness: 0.5, dual: _fullMultiply),
        _second(x: 12.2, y: 13.5, size: 9, dual: _fullMultiply),
        _second(x: 15.8, y: 11.9, size: 7, dual: _fullMultiply),
      ],
      'dual stroke over a sampled tip, translucent overlap': [
        for (var i = 0; i < 3; i += 1)
          _dab(
            x: 10.3 + i * 4.1,
            y: 12.2 + i * 1.7,
            size: 12,
            color: 0x9040A0C0,
            tipMask: _testTipMask,
            dual: _halfOverlay,
            sequence: i,
          ),
        for (var i = 0; i < 4; i += 1)
          _second(
            x: 9.7 + i * 3.4,
            y: 12.9 + i * 1.2,
            size: 8,
            dual: _halfOverlay,
          ),
      ],
      'sampled tip rotated and squashed, overlapping stroke': [
        for (var i = 0; i < 4; i += 1)
          _dab(
            x: 9.2 + i * 4.3,
            y: 11.6 + i * 2.1,
            size: 14,
            color: 0x9040A0C0,
            roundness: 0.6,
            angleDegrees: 30,
            tipMask: _testTipMask,
            sequence: i,
          ),
      ],
    };

    scenarios.forEach((name, dabs) {
      test(name, () {
        _expectExact(_liveBufferFor(dabs), _materializedBytes(dabs), name);
      });
    });

    test('a dual stroke blended as the pen moves shows what it shows at once',
        () {
      // The pen hands the overlay each advance's first-tip dabs with the
      // second tip's that follow them; the view is of the two planes, so
      // where the pieces break changes nothing.
      final dabs = [
        for (var i = 0; i < 6; i += 1) ...[
          _dab(
            x: 8.4 + i * 3.7,
            y: 11.3 + i * 2.2,
            size: 11,
            dual: _halfOverlay,
            sequence: i,
          ),
          _second(x: 9.1 + i * 3.5, y: 11.8 + i * 2.0, dual: _halfOverlay),
        ],
      ];
      final rasterizer = BrushLiveStrokeRasterizer(pasteboard: _pasteboard);
      for (var from = 0; from < dabs.length; from += 4) {
        rasterizer.blendFrom(dabs.sublist(0, from + 4), from: from);
      }
      _expectExact(
        _rasterizerBytes(rasterizer),
        _materializedBytes(dabs),
        'dual stroke in pieces',
      );
    });
  });

  group('pen-up composite fast path matches full re-rasterization', () {
    test('stroke over painted base, byte for byte', () {
      final baseDabs = [
        for (var i = 0; i < 5; i += 1)
          _dab(x: 8.5 + i * 4.0, y: 12.5, color: 0xCC994411, sequence: i),
      ];
      final base = materializeBrushDabSequenceOnBitmapSurface(
        surface: BitmapSurface(canvasSize: _canvasSize),
        sequence: BrushDabSequence(baseDabs),
      ).surface;

      final strokeDabs = [
        for (var i = 0; i < 5; i += 1)
          _dab(x: 10.2 + i * 3.6, y: 13.4, color: 0x9040A0C0, sequence: i),
      ];
      final rasterizer = BrushLiveStrokeRasterizer(pasteboard: _pasteboard);
      rasterizer.blendFrom(strokeDabs, from: 0);

      final composite = compositeStrokePixelsOntoBitmapSurface(
        surface: base,
        strokePixels: rasterizer.strokePixelsWithinBounds()!,
        bounds: rasterizer.strokeBounds!,
      );
      // The stroke re-derived from its dabs, as the commit lands it with no
      // live buffer to hand.
      final reference = brushCommitResultForBrushDabSequenceOnBitmapSurface(
        surface: base,
        sequence: BrushDabSequence(strokeDabs),
        layerId: const LayerId('l'),
        pictureId: const PictureId.first(FrameId('f')),
      );

      expect(composite.dirtyTiles.isNotEmpty, isTrue);
      // ↩️This compared against the same dabs laid on the base one by one
      // and allowed 8 levels: the two routes rounded at different points.
      // A stroke re-derived from its dabs piles up on an empty buffer and
      // composites once now, exactly as the live overlay does
      // (erase-live-and-dab-route-round-apart), and a dab settles at its
      // opacity against the STROKE's buffer (F-205) — which the base under
      // it is not.
      _expectExact(
        _surfaceBytes(composite.surface),
        _surfaceBytes(reference.afterSurface),
        'composite vs re-derived',
      );
    });

    test('erase stroke with hard square dabs is exact', () {
      // Binary coverage (square tip, hardness 1, full opacity/flow) has no
      // per-dab quantization: buffer-then-one-destination-out equals the
      // per-dab destination-out route byte for byte.
      final baseDabs = [
        for (var i = 0; i < 5; i += 1)
          _dab(
            x: 8.5 + i * 4.0,
            y: 12.5,
            color: 0xFF994411,
            opacity: 1.0,
            flow: 1.0,
            hardness: 1.0,
            sequence: i,
          ),
      ];
      final base = materializeBrushDabSequenceOnBitmapSurface(
        surface: BitmapSurface(canvasSize: _canvasSize),
        sequence: BrushDabSequence(baseDabs),
      ).surface;

      final eraseDabs = [
        for (var i = 0; i < 4; i += 1)
          _dab(
            x: 10.0 + i * 3.0,
            y: 12.0,
            size: 6,
            opacity: 1.0,
            flow: 1.0,
            hardness: 1.0,
            tipShape: BrushTipShape.square,
            sequence: i,
          ).copyWith(erase: true),
      ];
      final rasterizer = BrushLiveStrokeRasterizer(pasteboard: _pasteboard);
      rasterizer.blendFrom(eraseDabs, from: 0);

      final composite = compositeStrokePixelsOntoBitmapSurface(
        surface: base,
        strokePixels: rasterizer.strokePixelsWithinBounds()!,
        bounds: rasterizer.strokeBounds!,
        erase: true,
      );
      final reference = materializeBrushDabSequenceOnBitmapSurface(
        surface: base,
        sequence: BrushDabSequence(eraseDabs),
      );

      expect(composite.dirtyTiles.isNotEmpty, isTrue);
      _expectExact(
        _surfaceBytes(composite.surface),
        _surfaceBytes(reference.surface),
        'erase composite vs per-dab erase',
      );
    });

    test('translucent erase, byte for byte', () {
      final baseDabs = [
        for (var i = 0; i < 5; i += 1)
          _dab(
            x: 8.5 + i * 4.0,
            y: 12.5,
            color: 0xFF994411,
            opacity: 1.0,
            flow: 1.0,
            hardness: 1.0,
            sequence: i,
          ),
      ];
      final base = materializeBrushDabSequenceOnBitmapSurface(
        surface: BitmapSurface(canvasSize: _canvasSize),
        sequence: BrushDabSequence(baseDabs),
      ).surface;

      final eraseDabs = [
        for (var i = 0; i < 5; i += 1)
          _dab(x: 10.2 + i * 3.6, y: 13.4, sequence: i).copyWith(erase: true),
      ];
      final rasterizer = BrushLiveStrokeRasterizer(pasteboard: _pasteboard);
      rasterizer.blendFrom(eraseDabs, from: 0);

      final composite = compositeStrokePixelsOntoBitmapSurface(
        surface: base,
        strokePixels: rasterizer.strokePixelsWithinBounds()!,
        bounds: rasterizer.strokeBounds!,
        erase: true,
      );
      // The erase re-derived from its dabs, as the commit lands it.
      final reference = brushCommitResultForBrushDabSequenceOnBitmapSurface(
        surface: base,
        sequence: BrushDabSequence(eraseDabs),
        layerId: const LayerId('l'),
        pictureId: const PictureId.first(FrameId('f')),
      );

      // ↩️Compared against per-dab erasing within 8 levels, for the reason
      // the paint case above gives; the re-derived erase piles its coverage
      // up and erases once, as the overlay does, so it is the same bytes.
      _expectExact(
        _surfaceBytes(composite.surface),
        _surfaceBytes(reference.afterSurface),
        'erase composite vs re-derived erase',
      );
    });

    test('opaque stroke over blank base is exact', () {
      final strokeDabs = [
        for (var i = 0; i < 4; i += 1)
          _dab(
            x: 9.3 + i * 4.1,
            y: 11.8,
            opacity: 1.0,
            flow: 1.0,
            hardness: 1.0,
            sequence: i,
          ),
      ];
      final rasterizer = BrushLiveStrokeRasterizer(pasteboard: _pasteboard);
      rasterizer.blendFrom(strokeDabs, from: 0);

      final composite = compositeStrokePixelsOntoBitmapSurface(
        surface: BitmapSurface(canvasSize: _canvasSize),
        strokePixels: rasterizer.strokePixelsWithinBounds()!,
        bounds: rasterizer.strokeBounds!,
      );

      _expectExact(
        _surfaceBytes(composite.surface),
        _materializedBytes(strokeDabs),
        'opaque composite',
      );
    });
  });

  group('overlay tile images decode as the live buffer', () {
    // Renders the overlay exactly the way production does: through
    // BitmapSurfacePainter, over the given surface.
    Future<Uint8List> paintedCanvasBytes(
      ActiveStrokeOverlayModel model, {
      BitmapSurface? baseSurface,
    }) async {
      final recorder = ui.PictureRecorder();
      BitmapSurfacePainter(
        surface:
            baseSurface ?? BitmapSurface(canvasSize: _canvasSize),
        overlayModel: model,
        showTransparentBackground: false,
        // The shared tile-image cache's stale fallback is keyed by
        // COORDINATE within a scope; without a distinct scope per paint,
        // a not-yet-decoded tile here can show a PREVIOUS test's artwork
        // at the same coordinate (the per-pixel fallback is skipped when
        // a stale image exists). A fresh scope forces the deterministic
        // per-pixel path. ↩️Both fallbacks are gone since 2026-09-17: a
        // tile with no picture is pictured inside the paint. A lineage is
        // what the level pyramid and the picture budget count a paint by
        // now ([BitmapSurfacePainter.lineage]); a fresh one shares nothing
        // with another test's.
        lineage: Object(),
      ).paint(
        Canvas(recorder),
        const Size(_canvasWidth * 1.0, _canvasHeight * 1.0),
      );
      final image = await recorder.endRecording().toImage(
        _canvasWidth,
        _canvasHeight,
      );
      final byteData = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      return byteData!.buffer.asUint8List();
    }

    void updateRegion(
      ActiveStrokeOverlayModel model,
      BrushLiveStrokeRasterizer rasterizer,
      DirtyRegion region,
    ) {
      model.updateRegion(source: rasterizer, region: region);
    }

    test('decoded overlay tiles equal the premultiplied buffer', () async {
      final dabs = [
        _dab(x: 9.13, y: 8.62, size: 12, hardness: 0.4),
        _dab(x: 12.4, y: 10.1, size: 12, hardness: 0.4, sequence: 1),
      ];
      final rasterizer = BrushLiveStrokeRasterizer(pasteboard: _pasteboard);
      final region = rasterizer.blendFrom(dabs, from: 0)!;

      // A small tile size makes the stroke span several overlay tiles.
      final model = ActiveStrokeOverlayModel(tileSize: 16);
      addTearDown(model.dispose);
      updateRegion(model, rasterizer, region);
      expect(model.hasStrokeContent, isTrue);
      expect(model.tileImages.length, greaterThan(1));

      _expectExact(
        await paintedCanvasBytes(model),
        _premultipliedCanvasBytes(_rasterizerBytes(rasterizer)),
        'decoded overlay',
      );
    });

    test(
      'tiles touched while decoding re-decode with the newest content',
      () async {
        // Two overlapping translucent batches pushed back to back: the
        // second update lands while the first decode is still in flight, so
        // the shared tiles must re-snapshot the newer buffer state once the
        // running decode finishes (stale content would blend the overlap
        // wrong or drop the second batch).
        final firstBatch = [_dab(x: 9.5, y: 9.5, size: 12, color: 0x8040A0C0)];
        final secondBatch = [
          _dab(x: 12.5, y: 10.5, size: 12, color: 0x80C04010, sequence: 1),
        ];
        final rasterizer = BrushLiveStrokeRasterizer(pasteboard: _pasteboard);
        final model = ActiveStrokeOverlayModel(tileSize: 16);
        addTearDown(model.dispose);

        final firstRegion = rasterizer.blendFrom(firstBatch, from: 0)!;
        updateRegion(model, rasterizer, firstRegion);
        final allDabs = [...firstBatch, ...secondBatch];
        final secondRegion = rasterizer.blendFrom(allDabs, from: 1)!;
        updateRegion(model, rasterizer, secondRegion);

        _expectExact(
          await paintedCanvasBytes(model),
          _premultipliedCanvasBytes(_rasterizerBytes(rasterizer)),
          'coalesced decode',
        );
      },
    );

    test(
      'overlay composites onto committed artwork with source-over',
      () async {
        final baseDabs = [
          _dab(
            x: 6.5,
            y: 6.5,
            size: 6,
            color: 0xFF994411,
            opacity: 1.0,
            flow: 1.0,
            hardness: 1.0,
          ),
        ];
        final base = materializeBrushDabSequenceOnBitmapSurface(
          surface: BitmapSurface(canvasSize: _canvasSize),
          sequence: BrushDabSequence(baseDabs),
        ).surface;

        final strokeDabs = [
          _dab(
            x: 20.5,
            y: 20.5,
            size: 6,
            color: 0xFF2266AA,
            opacity: 1.0,
            flow: 1.0,
            hardness: 1.0,
          ),
        ];
        final rasterizer = BrushLiveStrokeRasterizer(pasteboard: _pasteboard);
        final region = rasterizer.blendFrom(strokeDabs, from: 0)!;
        final model = ActiveStrokeOverlayModel(tileSize: 16);
        addTearDown(model.dispose);
        updateRegion(model, rasterizer, region);

        final painted = await paintedCanvasBytes(model, baseSurface: base);
        int offsetOf(int x, int y) => (y * _canvasWidth + x) * 4;
        // Committed artwork outside the stroke stays visible below the
        // overlay layer...
        expect(painted[offsetOf(6, 6) + 3], 255);
        expect(painted[offsetOf(6, 6)], 0x99);
        // ...and the live stroke paints its own pixels above it.
        expect(painted[offsetOf(20, 20) + 3], 255);
        expect(painted[offsetOf(20, 20)], 0x22);
      },
    );

    test(
      'R27 #4: a PRE-BLENDED stroke displays byte-identically to the '
      'committed surface — multiply / behind / erase, translucent inks '
      'over translucent base',
      () async {
        // Translucent everything: exactly where the old GPU-float preview
        // drifted ±1/255 from the integer commit.
        final baseDabs = [
          _dab(
            x: 12.5,
            y: 12.5,
            size: 14,
            color: 0xB0994411,
            opacity: 0.8,
            flow: 0.9,
            hardness: 0.5,
          ),
        ];
        final base = materializeBrushDabSequenceOnBitmapSurface(
          surface: BitmapSurface(canvasSize: _canvasSize),
          sequence: BrushDabSequence(baseDabs),
        ).surface;

        for (final mode in const [
          BrushBlendMode.color,
          BrushBlendMode.multiply,
          BrushBlendMode.behind,
          BrushBlendMode.erase,
        ]) {
          final strokeDabs = [
            _dab(
              x: 16.5,
              y: 14.2,
              size: 12,
              color: 0x902266AA,
              opacity: 0.7,
              flow: 0.8,
              hardness: 0.4,
            ),
          ];
          final rasterizer = BrushLiveStrokeRasterizer(
            pasteboard: _pasteboard,
          );
          final region = rasterizer.blendFrom(strokeDabs, from: 0)!;

          // On screen AFTER PEN-UP: the committed surface, no overlay.
          final committed = compositeStrokePixelsOntoBitmapSurface(
            surface: base,
            strokePixels: rasterizer.strokePixelsWithinBounds()!,
            bounds: rasterizer.strokeBounds!,
            erase: mode == BrushBlendMode.erase,
            blendMode: mode,
          );
          final emptyOverlay = ActiveStrokeOverlayModel();
          addTearDown(emptyOverlay.dispose);
          final committedDisplay = await paintedCanvasBytes(
            emptyOverlay,
            baseSurface: committed.surface,
          );

          // The ALIGNED grid (overlay tile == surface tile): the base pass
          // skips replaced coordinates and lays the result tiles srcOver.
          // ↩️A MISMATCHED grid (isolation layer + BlendMode.src
          // replacement) was held too till 2026-11-14, when a pre-blend on
          // a grid parted from its cel's was refused (board
          // `the-off-engine-cpu-commit-lives-only-for-tests`); the aligned
          // one was 64 over a 128 cel — mismatched as well — before that.
          // ↩️stroke_overlay_pre_blend_parity_test held the overlay's Dart
          // pre-blend to the commit in all fifteen modes till then; the
          // two are one landing now (the rasterizer's `_landOnEngine`, for
          // the overlay and for `promoteStrokeTiles`), and each mode is
          // pinned by blend/tests.rs
          // `every_device_composites_the_pinned_grid_in_every_mode`.
          final model = ActiveStrokeOverlayModel()
            ..blendMode = mode
            ..erase = mode == BrushBlendMode.erase
            ..preBlendBase = base;
          addTearDown(model.dispose);
          updateRegion(model, rasterizer, region);
          expect(model.preBlended, isTrue);
          _expectExact(
            await paintedCanvasBytes(model, baseSurface: base),
            committedDisplay,
            '${mode.name}: live display == committed display',
          );
        }
      },
    );

    test(
      'a pre-blended tile at the PASTEBOARD EDGE still covers its whole '
      'coordinate — the base pass skipped that tile, so a clamped image '
      'would cut a transparent strip through committed artwork',
      () async {
        // The engine's grid does not divide the pasteboard, so the last
        // coordinate is a partial rect: the wall stands at 80, mid-tile.
        // ↩️A 32px grid till 2026-11-14, when a cel was drawn off the
        // engine's grid too (board
        // `the-off-engine-cpu-commit-lives-only-for-tests`).
        //
        // ⚠️H2 (2026-08-22) moved the wall in: the pasteboard now reaches
        // 2× the canvas, i.e. 40×2 = 80, not 120. The dabs below moved
        // with it — at their old places they sat entirely PAST the wall,
        // where nothing is written and there is no partial tile to test.
        const overlayTile = 128;
        final base = materializeBrushDabSequenceOnBitmapSurface(
          surface: BitmapSurface(canvasSize: _canvasSize, tileSize: overlayTile),
          sequence: BrushDabSequence([
            _dab(
              x: 73.5,
              y: 12.5,
              size: 20,
              color: 0xFF994411,
              opacity: 1,
              flow: 1,
              hardness: 1,
            ),
          ]),
        ).surface;
        final rasterizer = BrushLiveStrokeRasterizer(pasteboard: _pasteboard);
        final region = rasterizer.blendFrom([
          _dab(x: 72.5, y: 14.5, size: 10, color: 0xFF2266AA),
        ], from: 0)!;

        final model = ActiveStrokeOverlayModel(tileSize: overlayTile)
          ..preBlendBase = base;
        addTearDown(model.dispose);
        model.updateRegion(source: rasterizer, region: region);

        expect(model.tileImages, isNotEmpty);
        for (final entry in model.tileImages.entries) {
          expect(
            entry.value.width,
            overlayTile,
            reason: '${entry.key}: a pre-blended tile is never clamped',
          );
          expect(entry.value.height, overlayTile);
        }
      },
    );

    // ↩️Till 2026-11-14 an overlay or a cel off the stroke's grid, or a
    // source that is not the rasterizer, fell to a CPU pre-blend (board
    // `the-off-engine-cpu-commit-lives-only-for-tests`).
    test('a pre-blend is the engine\'s: an overlay or a cel off its grid, '
        'or a source that is not the stroke on it, is turned away', () {
      final rasterizer = BrushLiveStrokeRasterizer(pasteboard: _pasteboard);
      addTearDown(rasterizer.clear);
      final region = rasterizer.blendFrom([_dab(x: 8.5, y: 8.5)], from: 0)!;
      final cel = BitmapSurface(canvasSize: _canvasSize, tileSize: 128);
      final coords = region.toTileCoords(tileSize: 128).toList();

      ActiveStrokeOverlayModel overlay(int tileSize, BitmapSurface base) {
        final model = ActiveStrokeOverlayModel(tileSize: tileSize)
          ..preBlendBase = base;
        addTearDown(model.dispose);
        return model;
      }

      for (final (what, model, source)
          in <(String, ActiveStrokeOverlayModel, ActiveStrokePixelSource)>[
            ('an overlay off the grid', overlay(64, cel), rasterizer),
            (
              'a cel off the grid',
              overlay(
                128,
                BitmapSurface(canvasSize: _canvasSize, tileSize: 64),
              ),
              rasterizer,
            ),
            ('a source not the stroke', overlay(128, cel), _NotTheStroke()),
          ]) {
        expect(
          () => model.stageRegion(source: source, coords: coords),
          throwsStateError,
          reason: '$what: staged',
        );
        model.updateRegion(source: source, region: region);
        expect(model.pictureOwed, throwsStateError, reason: '$what: shown');
      }
      expect(
        overlay(128, cel).stageRegion(source: rasterizer, coords: coords),
        isTrue,
        reason: 'control: on the grid, the stroke itself pre-blends',
      );
    });

    test('reset clears the tile images and dabs', () async {
      final rasterizer = BrushLiveStrokeRasterizer(pasteboard: _pasteboard);
      final dabs = [_dab(x: 8.5, y: 8.5)];
      final region = rasterizer.blendFrom(dabs, from: 0)!;
      final model = ActiveStrokeOverlayModel(tileSize: 16);
      addTearDown(model.dispose);
      model.dabs.addAll(dabs);
      updateRegion(model, rasterizer, region);
      expect(model.hasStrokeContent, isTrue);

      model.reset();

      expect(model.hasStrokeContent, isFalse);
      expect(model.tileImages, isEmpty);
      expect(model.dabs, isEmpty);
    });

    test(
      'a decode landing after reset is discarded, not resurrected',
      () async {
        final rasterizer = BrushLiveStrokeRasterizer(pasteboard: _pasteboard);
        final dabs = [_dab(x: 8.5, y: 8.5)];
        final region = rasterizer.blendFrom(dabs, from: 0)!;
        final model = ActiveStrokeOverlayModel(tileSize: 16);
        addTearDown(model.dispose);
        updateRegion(model, rasterizer, region);

        // Reset while the decode is still in flight (pointer cancel / next
        // stroke starting): the late image must be dropped.
        model.reset();

        expect(model.hasStrokeContent, isFalse);
        expect(model.tileImages, isEmpty);
      },
    );
  });
}

/// Full-canvas expected bytes: the straight-alpha buffer premultiplied the
/// way Skia rasterizes the region pictures (mul-div-255 rounding).
Uint8List _premultipliedCanvasBytes(Uint8List straight) {
  final out = Uint8List(straight.length);
  for (var offset = 0; offset < straight.length; offset += 4) {
    final alpha = straight[offset + 3];
    if (alpha == 0) {
      continue;
    }
    out[offset] = _mul255Round(straight[offset], alpha);
    out[offset + 1] = _mul255Round(straight[offset + 1], alpha);
    out[offset + 2] = _mul255Round(straight[offset + 2], alpha);
    out[offset + 3] = alpha;
  }
  return out;
}

int _mul255Round(int value, int alpha) {
  final product = value * alpha + 128;
  return (product + (product >> 8)) >> 8;
}

/// A pixel source that is not the stroke on the engine.
class _NotTheStroke implements ActiveStrokePixelSource {
  @override
  PasteboardWall get pasteboard => _pasteboard;

  @override
  void copyRow(int x, int y, int count, Uint8List target, int targetOffset) {}
}
