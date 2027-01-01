import '../../helpers/a_canvas_standing_on_a_frame.dart';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/canvas_viewport.dart';
import 'package:anicel/src/models/cel_number_letters.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/export_spec.dart' show ExportLayerFx;
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/layer_pose_matrix.dart'
    show LayerPlacement, placementMatrix;
import 'package:anicel/src/ui/canvas/bitmap_surface_painter.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/canvas/subtree_buffer_bounds.dart'
    show subtreeBufferBounds;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_cel_group_plan.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/export_plan.dart';
import 'package:anicel/src/ui/playback/layer_frame_image_cache.dart';
import 'package:anicel/src/ui/text/canvas_letter_shapes.dart'
    show CanvasLetterContours;
import 'package:anicel/src/ui/text/cel_number_paint.dart'
    show celNumberExtent, celNumberShapes;

import '../../helpers/cels_parked_cold.dart';
import '../../helpers/placement_reading.dart';
import '../../helpers/the_frame_as_it_stands.dart';

/// 🗣️I-65 (유저 2026-10-24): a CEL NUMBER is written over its row's
/// picture where the row lies — it moves with the layer's transform (Q2 a:
/// 「그림과 함께 움직인다」) — and, 「납품 셀에도 셀번호 적는 거야」 (08-07),
/// into the delivered cel under the tab's 켬 and 기본만 켬 (I-65-Q3).
/// ↩️Q2 메모 wrote it under the FX off too (「fx체크해제해도 셀출력시
/// 내보냄」); Q3 made 끔 turn every fx off, the number with them.
void main() {
  opensTheEnginesScreens();
  const canvas = CanvasSize(width: 320, height: 240);
  const cutId = CutId('cut');
  const layerId = LayerId('a');
  final drawing = Frame(
    id: const FrameId('f1'),
    duration: 1,
    name: '1',
  );
  // Of a number after it: the last of a row's has a word under it (F-781).
  final after = Frame(id: const FrameId('f2'), duration: 1, name: '2');

  final number = LayerEffect(
    id: const EffectId('number'),
    kind: EffectKind.celNumber,
    colors: {'ink': PropertyTrack<int>.empty().withKey(0, 0xFFFF0000)},
  );
  final blur = LayerEffect(
    id: const EffectId('blur'),
    kind: EffectKind.blur,
    parameters: {
      'blurriness': EffectParameter(value: 4),
    },
  );

  Layer row(List<LayerEffect> effects, {TransformTrack? transform}) => Layer(
    id: layerId,
    name: 'A',
    frames: [drawing, after],
    timeline: {
      0: TimelineExposure.drawing(drawing.id, length: 3),
      3: TimelineExposure.drawing(after.id, length: 1),
    },
    effects: effects,
    transformTrack: transform,
  );

  /// The letters' pixels of a straight RGBA picture [width] wide: how many
  /// are red, how many of those are partly there, and where their middle
  /// is — the mean of their pixels' middles.
  ({int count, int soft, CanvasPoint middle}) redOf(
    Uint8List rgba,
    int width,
  ) {
    var count = 0;
    var soft = 0;
    var x = 0.0;
    var y = 0.0;
    for (var at = 0; at < rgba.length; at += 4) {
      final (r, g, b, a) = (rgba[at], rgba[at + 1], rgba[at + 2], rgba[at + 3]);
      if (a == 0 || r < 128 || g > 100 || b > 100) {
        continue;
      }
      count += 1;
      if (a < 255) {
        soft += 1;
      }
      x += (at ~/ 4) % width + 0.5;
      y += (at ~/ 4) ~/ width + 0.5;
    }
    return (
      count: count,
      soft: soft,
      middle: count == 0
          ? CanvasPoint(x: -1, y: -1)
          : CanvasPoint(x: x / count, y: y / count),
    );
  }

  group('on the editing canvas', () {
    final letters = CelNumberLetters(
      text: 'A1',
      color: 0xFFFF0000,
      center: CanvasPoint(x: 160, y: 120),
      scale: CanvasPoint(x: 1, y: 1),
    );

    /// The row drawn on, at [placement], wearing [letters] as the plan
    /// lowers a cel number ([celNumberedRow]) — painted.
    Future<Uint8List> painted(
      WidgetTester tester, {
      LayerPlacement? placement,
      CelNumberLetters? ringed,
    }) async {
      final row = CompositeLeaf<CanvasStackRow>(
        CanvasActiveLayerRow(opacity: 1, placement: placement),
      );
      final store = BrushFrameStore();
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: canvas.width.toDouble(),
                height: canvas.height.toDouble(),
                child: TheFrameAsItStands(
                  nodes: [
                    CompositeGroup(
                      children: [
                        row,
                        CompositeCelNumber(on: row, letters: ringed ?? letters),
                      ],
                      opacity: 1,
                      blendMode: LayerBlendMode.normal,
                      effects: const [],
                    ),
                  ],
                  imageCache: LayerFrameImageCache(frameStore: store),
                  canvasSize: canvas,
                  viewport: CanvasViewport(),
                  activeSurfacePainter: BitmapSurfacePainter(
                    surface: BitmapSurface(canvasSize: canvas),
                    showTransparentBackground: false,
                  ),
                  paintPaper: false,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final painter = tester
          .widgetList<CustomPaint>(
            find.descendant(
              of: find.byType(TheFrameAsItStands),
              matching: find.byType(CustomPaint),
            ),
          )
          .map((paint) => paint.painter)
          .whereType<CustomPainter>()
          .first;
      return (await tester.runAsync(() async {
        final recorder = ui.PictureRecorder();
        final size = Size(canvas.width.toDouble(), canvas.height.toDouble());
        painter.paint(Canvas(recorder, Offset.zero & size), size);
        final image = await recorder.endRecording().toImage(
          canvas.width,
          canvas.height,
        );
        final data = await image.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;
    }

    testWidgets('the letters are written where they stand, and move with '
        'the row', (tester) async {
      final rest = redOf(await painted(tester), canvas.width);
      expect(rest.count, greaterThan(100));
      // The bundle's letters: 'A' holds more ink than '1', so the ink's
      // middle stands left of where they are written.
      expect(rest.middle.x, closeTo(160, 16));
      expect(rest.middle.y, closeTo(120, 4));
      final there = redOf(
        await painted(
          tester,
          placement: placedBy(
            TransformPose(center: CanvasPoint(x: 220, y: 150)),
            canvas,
          ),
        ),
        canvas.width,
      ).middle;
      expect((there.x - rest.middle.x, there.y - rest.middle.y), (60, 30));
    });

    testWidgets('🗣️F-735: the number\'s head ring is drawn round it — its '
        'line inked, what it closes round not', (tester) async {
      for (final mark in InbetweenMark.values) {
        final ringed = CelNumberLetters(
          text: 'A1',
          color: 0xFFFF0000,
          center: CanvasPoint(x: 160, y: 120),
          scale: CanvasPoint(x: 1, y: 1),
          ring: (mark: mark, start: 1, end: 2),
        );
        final (:layers, :stand) = celNumberShapes(ringed)!;
        final [shape as CanvasLetterContours] = layers.first.shapes;
        final [outside, inside] = shape.contours;
        final rgba = await painted(tester, ringed: ringed);
        bool inkedAt(Offset at) {
          final x = (at.dx + stand[4]).floor();
          final y = (at.dy + stand[5]).floor();
          final pixel = (y * canvas.width + x) * 4;
          return rgba[pixel + 3] > 127 && rgba[pixel] > 127;
        }

        // Its foot — where no letter stands — down the ring's middle.
        double foot(List<Offset> contour) =>
            contour.map((corner) => corner.dy).reduce(math.max);
        final middle =
            (outside.map((corner) => corner.dx).reduce(math.min) +
                outside.map((corner) => corner.dx).reduce(math.max)) /
            2;
        final (low, high) = (foot(outside), foot(inside));
        expect(low - high, greaterThan(2), reason: '⛔premise: a line to hit');
        expect(inkedAt(Offset(middle, (low + high) / 2)), isTrue);
        expect(inkedAt(Offset(middle, high - 2)), isFalse, reason: '$mark');
        expect(inkedAt(Offset(middle, low + 2)), isFalse, reason: '$mark');
      }
    });
  });

  // A group's buffer is what its rows stand for ([subtreeBufferBounds]) —
  // so a blur after the number reads the letters where they stand past
  // the paper, as they lie with the row.
  testWidgets('a numbered row\'s buffer reaches its letters past the paper, '
      'where the row lies', (tester) async {
    final paper = ui.Rect.fromLTWH(
      0,
      0,
      canvas.width.toDouble(),
      canvas.height.toDouble(),
    );
    final letters = CelNumberLetters(
      text: 'A1',
      color: 0xFFFF0000,
      center: CanvasPoint(x: 0, y: 120),
      scale: CanvasPoint(x: 1, y: 1),
    );
    final standing = celNumberExtent(letters);
    expect(standing.left, lessThan(0), reason: 'fixture: past the paper');
    ui.Rect bufferOf(LayerPlacement? placement) {
      final row = CompositeLeaf<LayerPlacement?>(placement);
      return subtreeBufferBounds(
        CompositeGroup<LayerPlacement?>(
          children: [
            row,
            CompositeCelNumber(on: row, letters: letters),
          ],
          opacity: 1,
          blendMode: LayerBlendMode.normal,
          effects: const [],
        ),
        within: const ui.Rect.fromLTWH(-1000, -1000, 3000, 3000),
        extentOf: (_) => paper,
        placementOf: (placement) => placement,
        paper: paper,
      );
    }

    expect(bufferOf(null), paper.expandToInclude(standing));
    final moved = placedBy(
      TransformPose(center: CanvasPoint(x: 260, y: 120)),
      canvas,
    );
    final lying = placementMatrix(moved);
    expect(
      bufferOf(moved),
      MatrixUtils.transformRect(
        lying,
        paper,
      ).expandToInclude(MatrixUtils.transformRect(lying, standing)),
    );
  });

  group('in the delivered cel', () {
    const attachId = LayerId('b');

    /// A cut whose row wears [effects] — with a row attached to it beside
    /// it — each drawing a black pixel in the paper's corner: a cel with no
    /// artwork is not written. [clipped], the attached row clips to the
    /// numbered one and is green all over.
    EditorSessionManager sessionOf(
      List<LayerEffect> effects, {
      bool clipped = false,
    }) {
      final attach = Layer(
        id: attachId,
        name: 'A影',
        frames: [drawing],
        timeline: {0: TimelineExposure.drawing(drawing.id, length: 4)},
        attachedToLayerId: layerId,
        clipsToBelow: clipped,
      );
      final session = EditorSessionManager(
        initialProject: Project(
          id: const ProjectId('project'),
          name: 'Project',
          cameraSize: canvas,
          tracks: [
            Track(
              id: const TrackId('track'),
              name: 'Track',
              cuts: [
                Cut(
                  id: cutId,
                  name: 'CUT',
                  duration: 4,
                  canvasSize: canvas,
                  layers: [
                    row(effects),
                    attach,
                    createCameraLayer(cutId: cutId),
                  ],
                ),
              ],
            ),
          ],
          createdAt: DateTime.utc(2026),
        ),
      );
      addTearDown(session.dispose);
      const tile = defaultCelTileSize;
      final pixels = Uint8List(tile * tile * 4)..[3] = 255;
      final green = Uint8List(tile * tile * 4);
      for (var at = 0; at < green.length; at += 4) {
        green
          ..[at + 1] = 255
          ..[at + 3] = 255;
      }
      // Green all over: every tile the paper spans.
      final everyTile = [
        for (var y = 0; y * tile < canvas.height; y += 1)
          for (var x = 0; x * tile < canvas.width; x += 1) (x, y),
      ];
      BitmapSurface surfaceOf({required bool all}) =>
          BitmapSurface(canvasSize: canvas, tileSize: tile).putTiles([
            for (final (x, y) in all ? everyTile : const [(0, 0)])
              (
                coord: TileCoord(x: x, y: y),
                tile: BitmapTile(size: tile, pixels: all ? green : pixels),
              ),
          ]);
      final cut = session.requireActiveCut;
      parkCold(session.renderCaches.brushFrameStore, {
        for (final id in [layerId, attachId])
          session.brushFrameKeyForCut(
            cut,
            id,
            PictureId.first(drawing.id),
          ): surfaceOf(
            all: clipped && id == attachId,
          ),
      });
      return session;
    }

    /// The cel of row [of] — its base wearing [effects] — written with the
    /// tab's FX [fx]: its straight RGBA. [clipped], with the attached row
    /// clipping to it in the cel ([sessionOf]).
    Future<Uint8List> celOf(
      List<LayerEffect> effects, {
      ExportLayerFx fx = ExportLayerFx.on,
      LayerId of = layerId,
      bool clipped = false,
    }) async {
      final session = sessionOf(effects, clipped: clipped);
      final cut = session.requireActiveCut;
      final layer = cut.layers.firstWhere((layer) => layer.id == of);
      final attach = cut.layers.firstWhere((layer) => layer.id == attachId);
      final image =
          await ExportFrameRenderer(
            session: session,
            layerFx: fx,
            ground: const ui.Color(0x00000000),
          ).renderCelGroup(
            ExportCelGroupTask(
              cut: cut,
              baseLayer: layer,
              members: [layer, if (clipped) attach],
              memberFrames: [drawing, if (clipped) drawing],
              baseFrame: drawing,
              celName: '1',
              fileName: 'A1.png',
            ),
            ExportSizeMode.canvas,
            guideColor: const ui.Color(0xFF000000),
          );
      final bytes = await image!.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      image.dispose();
      return bytes!.buffer.asUint8List();
    }

    // Card a-clip-goes-to-after-effects-as-preserve-transparency: what lays
    // the cel with the row it clips to — the AE tab's clipping comp — clips
    // it there. ↩️It was drawn nowhere: an empty cel.
    testWidgets('a member clipped to a row the cel does not hold is drawn '
        'as itself', (tester) async {
      await tester.runAsync(() async {
        final session = sessionOf(const [], clipped: true);
        final cut = session.requireActiveCut;
        final shade = cut.layers.firstWhere((layer) => layer.id == attachId);
        final image =
            await ExportFrameRenderer(
              session: session,
              layerFx: ExportLayerFx.on,
              ground: const ui.Color(0x00000000),
            ).renderCelGroup(
              ExportCelGroupTask(
                cut: cut,
                baseLayer: shade,
                members: [shade],
                memberFrames: [drawing],
                baseFrame: drawing,
                celName: '1',
                fileName: 'B1.png',
              ),
              ExportSizeMode.canvas,
              guideColor: const ui.Color(0xFF000000),
            );
        final bytes = (await image!.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        ))!.buffer.asUint8List();
        image.dispose();
        var green = 0;
        for (var at = 0; at < bytes.length; at += 4) {
          if (bytes[at + 1] == 255 && bytes[at + 3] == 255) {
            green += 1;
          }
        }
        expect(green, bytes.length ~/ 4, reason: 'green all over, as drawn');
      });
      await tester.pumpAndSettle();
    });

    testWidgets('a blur after the number softens its letters; one before '
        'it leaves them as they were', (tester) async {
      await tester.runAsync(() async {
        final plain = redOf(await celOf([number]), canvas.width);
        final before = redOf(await celOf([blur, number]), canvas.width);
        expect((before.count, before.soft), (plain.count, plain.soft));
        final after = redOf(await celOf([number, blur]), canvas.width);
        expect(after.soft, greaterThan(plain.soft));
      });
      await tester.pumpAndSettle();
    });

    testWidgets('the cel wears its number, on the paper\'s middle', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final letters = redOf(await celOf([number]), canvas.width);
        expect(letters.count, greaterThan(100));
        // The bundle's letters, as on the editing canvas above — the cel is
        // the engine's picture too (7′): 'A' holds more ink than '1', so
        // the ink's middle stands left of where they are written.
        expect(letters.middle.x, closeTo(160, 16));
        expect(letters.middle.y, closeTo(120, 4));
        expect(redOf(await celOf(const []), canvas.width).count, 0);
      });
      await tester.pumpAndSettle();
    });

    // 🗣️I-65-Q3 (유저 2026-10-25): 「켬, 기본만 켬, 끔. 켬이랑 끔은 지금처럼
    // 전부 켜고 끄는거고, 기본만 켬은 … 셀번호나 참조fx같은것만 키고
    // 트랜스폼 포함해서 나머지 끄는것」.
    testWidgets('켬 writes the whole chain, 기본만 켬 the number alone, 끔 none '
        'of it', (tester) async {
      await tester.runAsync(() async {
        final numbered = await celOf([number]);
        final both = await celOf([number, blur]);
        expect(both, isNot(numbered), reason: '켬 blurs it');
        expect(
          await celOf([number, blur], fx: ExportLayerFx.basic),
          numbered,
        );
        expect(
          await celOf([number, blur], fx: ExportLayerFx.off),
          await celOf(const []),
        );
      });
      await tester.pumpAndSettle();
    });

    // 🗣️I-65-Q12 (유저 2026-10-27): 「레이어 행의 fx 머리도 같은 법 — 셀
    // 번호도」. ↩️Q5 「출력은 머리를 안 본다」 wrote a link switched off as
    // one switched on.
    testWidgets('a link whose own switch is off is not written — the cel '
        'number\'s neither', (tester) async {
      await tester.runAsync(() async {
        final heads = [
          number.copyWith(enabled: false),
          blur.copyWith(enabled: false),
        ];
        final bare = await celOf(const []);
        expect(await celOf(heads), bare);
        expect(await celOf(heads, fx: ExportLayerFx.basic), bare);
        expect(
          await celOf([number, blur.copyWith(enabled: false)]),
          await celOf([number]),
          reason: 'the one switched on is written',
        );
      });
      await tester.pumpAndSettle();
    });

    // 🗣️I-65-Q4 (유저 2026-10-24): 「fx 를 단 행만 적는다 — 어태치는 번호 없이
    // 나머지 fx 만 입는다」.
    testWidgets('a row attached to the numbered one wears the rest of its '
        'chain, and no number', (tester) async {
      await tester.runAsync(() async {
        final attached = await celOf([number, blur], of: attachId);
        expect(redOf(attached, canvas.width).count, 0);
        expect(attached, await celOf([blur], of: attachId));
        expect(attached, isNot(await celOf(const [], of: attachId)));
      });
      await tester.pumpAndSettle();
    });

    // I-92: a row clipped to is cut by as ONE picture, as a folder is
    // (`meetsAClip`) — the numbered row's letters with its pixels, as the
    // cut's own tree cuts it.
    testWidgets('a row clipped to the numbered one is cut by its letters '
        'too', (tester) async {
      await tester.runAsync(() async {
        final cel = await celOf([number], clipped: true);
        expect(
          redOf(cel, canvas.width).count,
          0,
          reason: 'laid over the clip, the letters would show red',
        );
        var green = 0;
        for (var at = 0; at < cel.length; at += 4) {
          if (cel[at + 1] == 255 && cel[at + 3] == 255) {
            green += 1;
          }
        }
        expect(green, greaterThan(100), reason: 'cut to the letters');
      });
      await tester.pumpAndSettle();
    });
  });
}
