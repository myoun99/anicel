import 'dart:math' as math;
import 'dart:ui' show Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/dirty_region.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/guide_transform.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/brush_live_stroke_rasterizer.dart';
import 'package:anicel/src/ui/canvas/active_stroke_overlay.dart';
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';

/// 🚨A STEP IS TOLD WHEREVER ITS ROW LIES — what its dab moved, grown by as
/// far as each chain it passes through reads past a pixel, the row's own
/// chain among them, through the row's pose ([StackedFrame.movedSince]): a
/// canvas that stands patches it into its picture (one-picture-per-frame,
/// 유저 2026-10-25 「원본 기준 위에서 푼다」). ↩️A spread anywhere over the
/// row was not told, and the row's own until it read its spread off the
/// canvas's grid (nested-folder-buffers-read-past-the-view-Q1 = c); no pose
/// was told until 2026-10-30, and none off the axes, or under a chain or a
/// blend of the row's own, until 2026-12-23 — the frame drawn as it stands
/// at each step. And a step under any was its tile's width.
///
/// The width is asserted, not that a rect came: a rect that is not grown
/// by the spread still comes, and patches a step whose blur it cuts.
void main() {
  // 24×8 at tile size 8; the dab moves (0, 2)–(5, 7) of it.
  const canvasSize = CanvasSize(width: 24, height: 8);
  final blur = [
    ResolvedLayerEffect(kind: EffectKind.blur, values: [4, 0]),
  ];

  BrushDab dabAt(double x) => BrushDab(
    center: CanvasPoint(x: x, y: 4),
    color: 0xFF000000,
    size: 3,
    opacity: 1,
    flow: 1,
    hardness: 1,
    tipShape: BrushTipShape.round,
    pressure: 1,
    sequence: 0,
  );

  /// What [nodes] say of a dab in the first tile, the live row drawn where
  /// [nodes] stand it.
  Future<({bool located, Rect? dirty})> aDabUnder(
    WidgetTester tester,
    List<CompositeNode<CanvasStackRow>> nodes,
  ) async {
    final overlay = ActiveStrokeOverlayModel(tileSize: 8);
    addTearDown(overlay.dispose);
    final rasterizer = BrushLiveStrokeRasterizer(
      pasteboard: canvasSize.pasteboardAt(PasteboardReach.whole),
    );
    final frame = stackedFrameOf(
      nodes,
      page: (
        canvasSize: canvasSize,
        pasteboardReach: PasteboardReach.whole,
        paintPaper: true,
        paperBackground: const ProjectBackground.color(0xFF00FF00),
        look: null,
      ),
      // A row another reads a blur map by is drawn from a cel of its own.
      surfaceOf: (_) => BitmapSurface(canvasSize: canvasSize, tileSize: 8),
      live: (
        rows: (
          activeSurfacePainter: BitmapSurfacePainter(
            surface: BitmapSurface(
              canvasSize: canvasSize,
              tileSize: 8,
              tiles: {
                for (var x = 0; x < 3; x += 1)
                  TileCoord(x: x, y: 0): BitmapTile.blank(size: 8),
              },
            ),
            overlayModel: overlay,
            showTransparentBackground: false,
          ),
          floatOverlay: null,
          liftedRows: const {},
        ),
        painters: LiftedRowPainters(),
      ),
    );
    final before = frame.tokens;
    expect(before, isNotNull, reason: '⛔premise: the live row is in hand');
    await tester.runAsync(() async {
      rasterizer.blendFrom([dabAt(2)], from: 0);
      overlay.updateRegion(
        source: rasterizer,
        region: DirtyRegion.fromXYWH(x: 0, y: 2, width: 5, height: 5),
      );
    });
    final moved = frame.movedSince(before);
    return (located: moved.located, dirty: moved.dirty);
  }

  CompositeNode<CanvasStackRow> row({
    GuideTransform? placement,
    List<ResolvedLayerEffect> effects = const [],
    LayerBlendMode blendMode = LayerBlendMode.normal,
  }) => CompositeLeaf<CanvasStackRow>(
    CanvasActiveLayerRow(
      opacity: 1,
      placement: placement,
      effects: effects,
      blendMode: blendMode,
    ),
  );

  CompositeNode<CanvasStackRow> blurredFolder(
    List<CompositeNode<CanvasStackRow>> children,
  ) => CompositeGroup<CanvasStackRow>(
    children: children,
    opacity: 1,
    blendMode: LayerBlendMode.normal,
    effects: blur,
  );

  testWidgets('a row alone: its dab and the hairline', (tester) async {
    final moved = await aDabUnder(tester, [row()]);
    expect(moved.located, isTrue);
    expect(moved.dirty, const Rect.fromLTRB(-1, 1, 6, 8));
  });

  testWidgets('a row in a blurred folder: grown by the folder\'s blur', (
    tester,
  ) async {
    final moved = await aDabUnder(tester, [
      blurredFolder([row()]),
    ]);
    expect(moved.located, isTrue);
    expect(
      moved.dirty,
      const Rect.fromLTRB(-5, -3, 10, 12),
      reason: 'the dab, the blur\'s 4 on each side and the hairline',
    );
  });

  testWidgets('a row in a blurred folder in a blurred folder: grown by both',
      (tester) async {
    final moved = await aDabUnder(tester, [
      blurredFolder([
        blurredFolder([row()]),
      ]),
    ]);
    expect(moved.located, isTrue);
    expect(moved.dirty, const Rect.fromLTRB(-9, -7, 14, 16));
  });

  testWidgets('a row under a blurring adjustment: grown by its blur', (
    tester,
  ) async {
    final moved = await aDabUnder(tester, [
      CompositeAdjustment<CanvasStackRow>(
        children: [row()],
        effects: blur,
        mix: 1,
      ),
    ]);
    expect(moved.located, isTrue);
    expect(moved.dirty, const Rect.fromLTRB(-5, -3, 10, 12));
  });

  testWidgets('a row in a folder that is mixed with what lies below it: '
      'where it is, and as far as what is laid over it there reads', (
    tester,
  ) async {
    CompositeNode<CanvasStackRow> mixed(
      List<CompositeNode<CanvasStackRow>> members, {
      List<CompositeNode<CanvasStackRow>>? without,
    }) => CompositePassing<CanvasStackRow>(
      members: members,
      opacity: 0.5,
      without: without,
    );
    final plain = await aDabUnder(tester, [
      mixed([row()]),
    ]);
    expect(plain.located, isTrue);
    expect(plain.dirty, const Rect.fromLTRB(-1, 1, 6, 8));

    final live = row();
    final blurred = await aDabUnder(tester, [
      mixed([
        CompositeAdjustment<CanvasStackRow>(
          children: [live],
          effects: blur,
          mix: 1,
        ),
      ], without: [live]),
    ]);
    expect(blurred.located, isTrue);
    expect(blurred.dirty, const Rect.fromLTRB(-5, -3, 10, 12));
  });

  // The dab where each pose lays it, half a pixel past it — a pixel is laid
  // by its centre — and the hairline.
  for (final (name, placed, dirty) in [
    (
      'moved',
      row(placement: const GuideTransform(1, 0, 0, 1, 3, 0)),
      const Rect.fromLTRB(1.5, 0.5, 9.5, 8.5),
    ),
    (
      'doubled',
      row(placement: const GuideTransform(2, 0, 0, 2, 0, 0)),
      const Rect.fromLTRB(-1.5, 2.5, 11.5, 15.5),
    ),
    (
      'flipped',
      row(placement: const GuideTransform(-1, 0, 0, 1, 24, 0)),
      const Rect.fromLTRB(17.5, 0.5, 25.5, 8.5),
    ),
    (
      'turned a quarter',
      row(placement: const GuideTransform(0, 1, -1, 0, 8, 2)),
      const Rect.fromLTRB(-0.5, 0.5, 7.5, 8.5),
    ),
    (
      'turned off the axes',
      row(placement: const GuideTransform(0.8, 0.6, -0.6, 0.8, 3, 0)),
      const Rect.fromLTRB(-2.7, 0.1, 7.3, 10.1),
    ),
    (
      'doubled that adds',
      row(
        placement: const GuideTransform(2, 0, 0, 2, 0, 0),
        blendMode: LayerBlendMode.add,
      ),
      const Rect.fromLTRB(-1.5, 2.5, 11.5, 15.5),
    ),
    // Its blur is as wide as the row lies: its 4 are 8 of the canvas's.
    (
      'doubled that blurs of its own',
      row(placement: const GuideTransform(2, 0, 0, 2, 0, 0), effects: blur),
      const Rect.fromLTRB(-9.5, -5.5, 19.5, 23.5),
    ),
  ]) {
    testWidgets('a row $name: told where its pose lays the step', (
      tester,
    ) async {
      final moved = await aDabUnder(tester, [placed]);
      expect(moved.located, isTrue);
      final told = moved.dirty!;
      for (final (side, want) in [
        (told.left, dirty.left),
        (told.top, dirty.top),
        (told.right, dirty.right),
        (told.bottom, dirty.bottom),
      ]) {
        expect(side, closeTo(want, 1e-9), reason: '$told, not $dirty');
      }
    });
  }

  testWidgets('a row that adds, unposed: told where the step is', (
    tester,
  ) async {
    final moved = await aDabUnder(tester, [
      row(blendMode: LayerBlendMode.add),
    ]);
    expect(moved.dirty, const Rect.fromLTRB(-1, 1, 6, 8));
  });

  testWidgets('a row that blurs of its own: grown by its own blur', (
    tester,
  ) async {
    final moved = await aDabUnder(tester, [row(effects: blur)]);
    expect(moved.located, isTrue);
    expect(moved.dirty, const Rect.fromLTRB(-5, -3, 10, 12));
  });

  testWidgets('a row that blurs of its own in a blurred folder: grown by '
      'both', (tester) async {
    final moved = await aDabUnder(tester, [
      blurredFolder([row(effects: blur)]),
    ]);
    expect(moved.located, isTrue);
    expect(moved.dirty, const Rect.fromLTRB(-9, -7, 14, 16));
  });

  // I-132-Q3: a spin takes each pixel round its centre — the paper's
  // middle, (12, 4), the dab from 12 to its left to 7 and from 2 above it
  // to 3 below: 45° each way takes its far corners round to the left of it
  // and as far up and down as they go aslant, its near ones to 2.8 short of
  // the centre.
  testWidgets('a row in a spinning folder: grown by how far the dab itself '
      'goes round', (tester) async {
    final moved = await aDabUnder(tester, [
      CompositeGroup<CanvasStackRow>(
        children: [row()],
        opacity: 1,
        blendMode: LayerBlendMode.normal,
        effects: [
          ResolvedLayerEffect(
            kind: EffectKind.radialBlur,
            values: [90, 0, 0, 0],
            points: {'center': null},
          ),
        ],
      ),
    ]);
    expect(moved.located, isTrue);
    final dirty = moved.dirty!;
    final far = math.sqrt(12 * 12 + 3 * 3);
    final aslant = math.sqrt(0.5);
    // And the texels its taps read past it, and the hairline.
    for (final (side, least) in [
      (12 - far - dirty.left, 1),
      (4 - (12 + 2) * aslant - dirty.top, 1),
      (dirty.right - 12 + (7 - 3) * aslant, 1),
      (dirty.bottom - 4 - (12 + 3) * aslant, 1),
    ]) {
      expect(side, inInclusiveRange(least, 7), reason: '$dirty');
    }
  });

  // What wraps round the paper comes back at its other side.
  testWidgets('a row whose blur wraps round the paper: told all over it, '
      'where the step reaches past an edge', (tester) async {
    ResolvedLayerEffect blurBy(double edge) => ResolvedLayerEffect(
      kind: EffectKind.blur,
      values: [4, 0, edge],
    );
    // Black, Replicate, Reflect, Wrap-around.
    for (final (edge, dirty) in [
      (0.0, const Rect.fromLTRB(-5, -3, 10, 12)),
      (1.0, const Rect.fromLTRB(-1, -1, 10, 9)),
      (2.0, const Rect.fromLTRB(-1, -1, 10, 9)),
      (3.0, const Rect.fromLTRB(-1, -1, 25, 9)),
    ]) {
      final moved = await aDabUnder(tester, [
        row(effects: [blurBy(edge)]),
      ]);
      expect(moved.located, isTrue);
      expect(moved.dirty, dirty, reason: 'by border $edge');
    }
  });

  // 🗣️I-132-Q21 a: a camera lens blur reads its blur map's row where it
  // shows, pixel for pixel — so a step on that row moves the row that reads
  // it there, and as far past as that row's chain reads past a pixel.
  group('a step on a blur map\'s row', () {
    const map = LayerId('map');
    const cel = BrushFrameKey(
      projectId: ProjectId('p'),
      trackId: TrackId('t'),
      cutId: CutId('c'),
      layerId: LayerId('reader'),
      pictureId: PictureId.first(FrameId('f')),
    );
    final lens = ResolvedLayerEffect(
      kind: EffectKind.cameraLensBlur,
      values: [
        for (final spec in EffectKind.cameraLensBlur.parameters)
          if (spec.id == 'blurRadius') 4 else spec.defaultValue,
      ],
      layers: {'blurMapLayer': map},
    );

    /// A row whose lens blur reads the live row as its map.
    CompositeNode<CanvasStackRow> reading({
      GuideTransform? placement,
      List<ResolvedLayerEffect> after = const [],
    }) => CompositeReadsRows<CanvasStackRow>(
      node: CompositeLeaf(
        CanvasLayerImageRequest(
          frameKey: cel,
          opacity: 1,
          placement: placement,
          effects: [lens, ...after],
        ),
      ),
      rows: {
        map: [row()],
      },
    );

    testWidgets('its eye off: told where it is read, grown by the reading '
        'row\'s chain', (tester) async {
      final moved = await aDabUnder(tester, [reading()]);
      expect(moved.located, isTrue);
      expect(moved.dirty, const Rect.fromLTRB(-5, -3, 10, 12));
      final blurred = await aDabUnder(tester, [reading(after: blur)]);
      expect(blurred.dirty, const Rect.fromLTRB(-9, -7, 14, 16));
    });

    testWidgets('shown as well: told where it stands and where it is read, '
        'both', (tester) async {
      final moved = await aDabUnder(tester, [row(), reading(after: blur)]);
      expect(moved.located, isTrue);
      expect(moved.dirty, const Rect.fromLTRB(-9, -7, 14, 16));
    });

    testWidgets('read by a row in a blurred folder: grown by both', (
      tester,
    ) async {
      final moved = await aDabUnder(tester, [
        blurredFolder([reading()]),
      ]);
      expect(moved.dirty, const Rect.fromLTRB(-9, -7, 14, 16));
    });

    // The dab in the reader's own pixels, (0, 1)–(2.5, 3.5) and the half a
    // pixel past it, grown by its chain's 4 there and laid as it lies.
    testWidgets('read by a posed row: told where its pose lays what it makes '
        'of it', (tester) async {
      final moved = await aDabUnder(tester, [
        reading(placement: const GuideTransform(2, 0, 0, 2, 0, 0)),
      ]);
      expect(moved.located, isTrue);
      expect(moved.dirty, const Rect.fromLTRB(-10.5, -8.5, 15.5, 17.5));
    });

    testWidgets('read by a row posed onto a line: shown nowhere', (
      tester,
    ) async {
      final moved = await aDabUnder(tester, [
        reading(placement: const GuideTransform(0, 0, 0, 1, 12, 0)),
      ]);
      expect(moved.located, isTrue);
      expect(moved.dirty!.size, const Size(2, 2));
    });
  });
}
