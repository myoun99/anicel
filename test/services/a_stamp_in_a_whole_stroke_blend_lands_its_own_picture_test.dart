import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_dab_sequence.dart';
import 'package:anicel/src/models/brush_stamp_image.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut_piece.dart';
import 'package:anicel/src/native/engine_tile_ledger.dart';
import 'package:anicel/src/services/bitmap_surface_brush_commit.dart';
import 'package:anicel/src/services/brush_commit_builder.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/brush_stroke_blend.dart';
import 'package:anicel/src/services/canvas_selection_paint_clip.dart';
import 'package:anicel/src/services/cut_piece_stamp.dart';

import '../helpers/brush_canvas_fixture.dart';
import '../helpers/surface_rgba_in_place.dart';

/// 🔬card whole-canvas-pixel-verbs-are-slow-on-a-5000-canvas (2026-12-04):
/// 픽셀 아래 붙여넣기 lays the pixel board as ONE stamp in BEHIND, a blend
/// that takes the whole stroke as one buffer (BB-1) — and one stamp is that
/// buffer. It was piled on an empty surface, read back to the CPU a tile at
/// a time and handed up again: 1,600 reads for a 5000² board. Laid as its
/// own picture in the mode, it lands the pixels that buffer gave.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final cels = BrushCanvasFixture.createFrameKeys();

  /// A 40x30 piece of every alpha, so each blend has something to weigh.
  final piece = CutPiece(
    image: BrushStampImage(
      id: 'p',
      width: 40,
      height: 30,
      rgba: Uint8List.fromList([
        for (var index = 0; index < 40 * 30; index += 1) ...[
          (40 + index * 7) & 0xff,
          (200 - index * 3) & 0xff,
          90,
          (index * 11) & 0xff,
        ],
      ]),
    ),
    originLeft: 0,
    originTop: 0,
  );
  final dab = buildCutStampDab(
    piece: piece,
    center: CanvasPoint(x: 60, y: 60),
  );

  /// A coordinator whose cel holds a bar of ink under the stamp, so every
  /// blend has something to land against.
  BrushFrameEditingCoordinator inked() {
    final coordinator = BrushCanvasFixture.createCoordinator(frameKeys: cels);
    coordinator.commitSourceStroke(
      sourceDabs: [
        for (var x = 30; x <= 90; x += 2)
          BrushDab(
            center: CanvasPoint(x: x.toDouble(), y: 60),
            color: 0xFF2040C0,
            size: 14,
            opacity: 1,
            flow: 1,
            hardness: 1,
            tipShape: BrushTipShape.square,
            pressure: 1,
            sequence: 0,
          ),
      ],
    );
    return coordinator;
  }

  /// The stroke's buffer composited as one — the road a stroke of brush
  /// dabs takes: the stamp piled on an empty surface, its alpha under the
  /// stroke's ceiling, laid in the mode.
  BitmapSurface byTheBuffer(
    BitmapSurface surface,
    BrushBlendMode mode,
    double opacity,
  ) {
    final raster = rasterizeStrokeCoverage(
      dabs: [dab],
      canvasSize: surface.canvasSize,
      tileSize: surface.tileSize,
    )!;
    final pixels = Uint8List.fromList(raster.pixels);
    final coverage = strokeCoverageMask(
      pixelCount: raster.bounds.width * raster.bounds.height,
      opacity: opacity,
    );
    if (coverage != null) {
      applyCoverageToStrokeAlpha(
        pixels: pixels,
        mask: coverage,
        pixelCount: coverage.length,
      );
    }
    return compositeStrokePixelsOntoBitmapSurface(
      surface: surface,
      strokePixels: pixels,
      bounds: raster.bounds,
      blendMode: mode,
    ).surface;
  }

  List<int?> around(BitmapSurface surface) => [
    for (var y = 35; y < 85; y += 1)
      for (var x = 30; x < 92; x += 1) surfaceRgbaInPlace(surface, x, y),
  ];

  for (final mode in BrushBlendMode.values.where(
    (mode) => mode.blendsTheWholeStroke,
  )) {
    test('one stamp in ${mode.name} lands its own picture in that blend — '
        'the pixels the stroke\'s buffer gives — with no tile read back', () {
      final coordinator = inked();
      final key = coordinator.activeFrameKey;
      final surface = coordinator.currentSurfaceOf(key);
      final ledger = EngineTileLedger.instance;
      final reads = ledger.debugTileReads;

      final laid = brushCommitResultForBrushDabSequenceOnBitmapSurface(
        surface: surface,
        sequence: BrushDabSequence([dab]),
        layerId: key.layerId,
        pictureId: key.pictureId,
        blendMode: mode,
      );

      expect(
        ledger.debugTileReads - reads,
        0,
        reason: 'nothing of it came back to the CPU',
      );
      expect(laid.hasChanges, isTrue, reason: '⛔premise: it lands');
      expect(around(laid.afterSurface), around(byTheBuffer(surface, mode, 1)));
    });
  }

  /// The most any channel of [a] parts from [b]'s.
  int farthest(List<int?> a, List<int?> b) {
    var most = 0;
    for (var at = 0; at < a.length; at += 1) {
      final (x, y) = (a[at] ?? 0, b[at] ?? 0);
      for (var shift = 0; shift < 32; shift += 8) {
        final apart = ((x >> shift) & 0xff) - ((y >> shift) & 0xff);
        most = apart.abs() > most ? apart.abs() : most;
      }
    }
    return most;
  }

  // F-12: a stroke opacity is a ceiling on the whole stroke, and one stamp's
  // whole stroke is the stamp: the ceiling is its opacity, rounded once on
  // the engine where the buffer's road rounds it into the alpha first.
  for (final mode in BrushBlendMode.values.where(
    (mode) => mode.blendsTheWholeStroke,
  )) {
    test('one stamp under a stroke opacity in ${mode.name} lands as that '
        'stamp at that opacity, with no tile read back — a level at most '
        'from the stroke\'s buffer under that ceiling', () {
      final coordinator = inked();
      final key = coordinator.activeFrameKey;
      final surface = coordinator.currentSurfaceOf(key);
      final ledger = EngineTileLedger.instance;
      final reads = ledger.debugTileReads;

      BitmapSurface laid(BrushDab stamp, double opacity) =>
          brushCommitResultForBrushDabSequenceOnBitmapSurface(
            surface: surface,
            sequence: BrushDabSequence([stamp], opacity),
            layerId: key.layerId,
            pictureId: key.pictureId,
            blendMode: mode,
          ).afterSurface;
      final ceiling = laid(dab, 0.5);

      expect(ledger.debugTileReads - reads, 0);
      expect(
        around(ceiling),
        around(laid(dab.copyWith(opacity: 128 / 255), 1)),
        reason: 'the ceiling (0.5 → 128 of 255) is the stamp\'s opacity',
      );
      expect(
        farthest(around(ceiling), around(byTheBuffer(surface, mode, 0.5))),
        lessThanOrEqualTo(1),
      );
    });
  }

  // ⛔A run of stamps under a stroke opacity in plain colour piles as ONE
  // buffer, and one alone rounds as a run does: by the buffer.
  test('one stamp under a stroke opacity in plain colour lands by the '
      'stroke\'s buffer, as a run of them does', () {
    final coordinator = inked();
    final key = coordinator.activeFrameKey;
    final surface = coordinator.currentSurfaceOf(key);

    final laid = brushCommitResultForBrushDabSequenceOnBitmapSurface(
      surface: surface,
      sequence: BrushDabSequence([dab], 0.5),
      layerId: key.layerId,
      pictureId: key.pictureId,
    );

    expect(
      around(laid.afterSurface),
      around(byTheBuffer(surface, BrushBlendMode.color, 0.5)),
    );
  });
}
