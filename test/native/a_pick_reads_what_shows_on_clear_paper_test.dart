import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/canvas_color_sampler.dart';
import 'package:anicel/src/services/canvas_read_source.dart';
import 'package:anicel/src/services/effect_operation.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';
import 'package:anicel/src/ui/export/export_plan.dart';

import '../helpers/a_cel_of_one_tile.dart';
import '../helpers/a_session_of_painted_rows.dart';

/// Card the-eyedropper-reads-what-an-effect-lays-on-clear-paper: an effect
/// may draw where a cel has nothing — a pattern laid by None or Normal, an
/// alpha lifted off none —, and what it draws there is picked as it shows.
/// Every pixel of a cut, picked and drawn by the engine.
void main() {
  const paper = CanvasSize(width: 24, height: 24);
  const ink = [200, 40, 10, 255];
  const blue = 0xFF2060C0;

  LayerEffect of(EffectKind kind, Map<String, double> lanes) => LayerEffect(
    id: EffectId('${kind.name} $lanes'),
    kind: kind,
    parameters: {
      for (final MapEntry(key: id, :value) in lanes.entries)
        id: EffectParameter(value: value),
    },
    colors: {
      if (kind == EffectKind.checkerboard)
        'patternColor': PropertyTrack(keys: {0: const PropertyKey(blue)}),
    },
  );
  LayerEffect checkers(EffectOperation blend) => of(EffectKind.checkerboard, {
    'patternSizeFrom': 1,
    'patternWidth': 5,
    'patternBlend': blend.index.toDouble(),
  });
  // All of it where the cel is clear half shown, and the cel as it is.
  final lifted = of(EffectKind.levels, const {'alphaOutputBlack': 128});

  Layer row(String id, {List<LayerEffect> effects = const []}) => Layer(
    id: LayerId(id),
    name: id,
    frames: [Frame(id: FrameId('$id-1'), duration: 1)],
    timeline: {0: TimelineExposure.drawing(FrameId('$id-1'), length: 1)},
    effects: effects,
  );
  Layer adjusts(List<LayerEffect> effects) => Layer(
    id: const LayerId('adjusts'),
    name: 'adjusts',
    kind: LayerKind.adjustment,
    frames: const [],
    effects: effects,
  );

  /// A cut of [rows], ink on a square in the middle of each — on all of the
  /// paper of the ones [full], and on nothing of the ones [bare] —, under
  /// the V row's [overTheCut].
  EditorSessionManager session(
    List<Layer> rows, {
    List<LayerEffect> overTheCut = const [],
    Set<String> bare = const {},
    Set<String> full = const {},
  }) {
    final s = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('project'),
        name: 'Project',
        tracks: [
          Track(
            id: const TrackId('track'),
            name: 'Track',
            effects: overTheCut,
            cuts: [
              Cut(
                id: const CutId('cut'),
                name: 'Cut',
                duration: 1,
                canvasSize: paper,
                layers: rows,
              ),
            ],
          ),
        ],
        createdAt: DateTime.utc(2026),
      ),
    );
    addTearDown(s.dispose);
    for (final row in rows) {
      if (row.frames.isEmpty) {
        continue;
      }
      final key = s.brushFrameKeyForCut(
        s.requireActiveCut,
        row.id,
        PictureId.first(row.frames.single.id),
      );
      if (s.pixelEditing.coordinator == null) {
        standUpTheCanvasOn(s, key);
      }
      s.pixelEditing.coordinator!.restoreSurfaceSnapshot(
        key,
        aCelOfOneTile(paper, (bytes) {
          const side = defaultCelTileSize * 4;
          final (from, end) = switch (row.id.value) {
            final id when full.contains(id) => (0, 24),
            final id when bare.contains(id) => (0, 0),
            _ => (9, 15),
          };
          for (var y = from; y < end; y += 1) {
            for (var x = from; x < end; x += 1) {
              bytes.setAll(y * side + x * 4, ink);
            }
          }
        }),
      );
    }
    return s;
  }

  int? picked(
    EditorSessionManager s,
    int x,
    int y, [
    CanvasReadSource source = CanvasReadSource.display,
  ]) => sampleCompositeColor(
    cut: s.requireActiveCut,
    frameIndex: 0,
    surfaceResolver: s.renderCaches.brushSurfaceForLayerFrame,
    point: CanvasPoint(x: x + 0.5, y: y + 0.5),
    source: source,
    activeLayerId: const LayerId('a'),
    overTheCut: s.editingCanvas.cutEffectsAtThePlayhead,
  );

  Future<Uint8List> drawn(EditorSessionManager s) async {
    final image =
        await ExportFrameRenderer(
          session: s,
          ground: const ui.Color(0x00000000),
        ).renderComposite(
          ExportFrameTask(cut: s.requireActiveCut, frameIndex: 0),
          ExportSizeMode.canvas,
        );
    final data = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    image.dispose();
    return data!.buffer.asUint8List();
  }

  /// How many pixels show in [s], each picked in the colour it shows in —
  /// within one step of [colours] — and every other picked as none.
  Future<int> shows(
    WidgetTester tester,
    EditorSessionManager s,
    String said, {
    bool colours = true,
  }) async {
    final pixels = (await tester.runAsync(() => drawn(s)))!;
    var shown = 0;
    for (var y = 0; y < paper.height; y += 1) {
      for (var x = 0; x < paper.width; x += 1) {
        final at = (y * paper.width + x) * 4;
        final colour = picked(s, x, y);
        final where = '$said at ($x, $y)';
        expect(colour == null, pixels[at + 3] == 0, reason: where);
        if (colour == null) {
          continue;
        }
        shown += 1;
        for (final (n, shift) in const [(0, 16), (1, 8), (2, 0)]) {
          if (colours) {
            expect(
              colour >> shift & 0xFF,
              closeTo(pixels[at + n], 1),
              reason: '$where, channel $n',
            );
          }
        }
      }
    }
    return shown;
  }

  const all = 24 * 24;
  // The squares of five about the middle, those of the pattern's own.
  const laid = 288;

  testWidgets('🎯a pattern is picked where it shows, on the ink and off it: '
      'on a row, on an adjustment row and on the V row', (tester) async {
    for (final blend in [
      EffectOperation.none,
      EffectOperation.normal,
      EffectOperation.multiply,
      EffectOperation.screen,
    ]) {
      final pattern = [checkers(blend)];
      // A blend's own colours are not picked: a pick reads each as Normal.
      final colours = blend == .none || blend == .normal;
      for (final (said, s) in [
        ('a row', session([row('a', effects: pattern)])),
        ('an adjustment row', session([row('a'), adjusts(pattern)])),
        ('the V row', session([row('a')], overTheCut: pattern)),
        (
          'a row over another',
          session([row('under'), row('a', effects: pattern)]),
        ),
      ]) {
        final shown = await shows(
          tester,
          s,
          '${blend.name} on $said',
          colours: colours,
        );
        if (blend == .normal) {
          expect(shown, greaterThan(laid), reason: '⛔premise');
        } else if (!colours) {
          expect(shown, 36, reason: '⛔premise');
        }
      }
    }
  });

  testWidgets('and as it shows where its row is masked, moved, clipped to or '
      'read as a matte', (tester) async {
    // The paper's upper left quarter: the pattern lies past it all the same.
    final quarter = LayerEffect(
      id: const EffectId('mask'),
      kind: EffectKind.mask,
      drawn: MaskShape.rect,
      parameters: {
        maskWidthId: EffectParameter(value: 12),
        maskHeightId: EffectParameter(value: 12),
      },
      points: {
        maskCenterId: TransformTrack.empty().copyWith(
          position: PropertyTrack(
            keys: {0: PropertyKey(CanvasPoint(x: 6, y: 6))},
          ),
        ),
      },
    );
    final pattern = [checkers(EffectOperation.normal)];
    final moved = TransformTrack.empty().copyWith(
      position: PropertyTrack(
        keys: {0: PropertyKey(CanvasPoint(x: 15, y: 10))},
      ),
    );
    final a = row('a', effects: pattern);
    for (final (said, s, least) in [
      ('masked', session([row('a', effects: [quarter, ...pattern])]), laid),
      ('moved', session([a.copyWith(transformTrack: moved)]), 200),
      (
        'clipped to',
        session([a, row('b').copyWith(clipsToBelow: true)], full: {'b'}),
        laid,
      ),
      (
        'a matte',
        session([
          a.copyWith(isVisible: false),
          row('b').copyWith(matte: const TrackMatte(row: LayerId('a'))),
        ], full: {'b'}),
        laid,
      ),
    ]) {
      final shown = await shows(tester, s, said);
      expect(shown, inInclusiveRange(least, all - 100), reason: said);
    }
  });

  testWidgets('an alpha lifted off none is picked all over', (tester) async {
    for (final (said, s) in [
      ('a row', session([row('a', effects: [lifted])])),
      ('an adjustment row', session([row('a'), adjusts([lifted])])),
      ('the V row', session([row('a')], overTheCut: [lifted])),
    ]) {
      expect(await shows(tester, s, said), all, reason: said);
    }
  });

  testWidgets('a cel nothing is drawn on shows no pattern, its row\'s or one '
      'over it, and none is picked', (tester) async {
    final pattern = [checkers(EffectOperation.normal)];
    for (final (said, s) in [
      ('a row', session([row('a', effects: pattern)], bare: {'a'})),
      ('an adjustment row', session([row('a'), adjusts(pattern)], bare: {'a'})),
      ('the V row', session([row('a')], overTheCut: pattern, bare: {'a'})),
      ('over no row', session([adjusts(pattern)])),
    ]) {
      expect(await shows(tester, s, said), 0, reason: said);
    }
  });

  test('and of a row read alone, over its paper where it shows nothing', () {
    int? of(EffectOperation blend, int x) => picked(
      session([row('a', effects: [checkers(blend)])]),
      x,
      0,
      CanvasReadSource.layer,
    );
    // The first pixel and the one five on lie in two squares.
    Set<int?> two(EffectOperation blend) => {of(blend, 0), of(blend, 5)};
    expect(two(EffectOperation.normal), {blue, canvasPaperColor});
    expect(two(EffectOperation.multiply), {canvasPaperColor});
  });
}
