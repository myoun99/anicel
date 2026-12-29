import 'dart:ui' show Rect;

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_layers.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart' show PasteboardBounds;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:anicel/src/services/playback/cut_frame_composite_signature.dart';
import 'package:anicel/src/ui/canvas/subtree_buffer_bounds.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Leaf = CompositeLeaf<CutFrameCompositeRow>;
typedef _Group = CompositeGroup<CutFrameCompositeRow>;
typedef _Clip = CompositeClip<CutFrameCompositeRow>;

/// 유저 2026-12-29 (card a-cel-holds-layers-of-its-own): a cel's layers are
/// laid where its row is, one over another — passing through it, a multiply
/// in the cel reaching what lies below the cel, wherever the row has no
/// strength, blend or fx of its own; one picture first where it has.
void main() {
  const paper = CanvasSize(width: 80, height: 60);

  CelLayer layer(
    int number, {
    double opacity = 1,
    LayerBlendMode blend = LayerBlendMode.normal,
    bool shown = true,
    bool clips = false,
  }) => CelLayer(
    number: number,
    laying: (
      opacity: opacity,
      blendMode: blend,
      isVisible: shown,
      clipsToBelow: clips,
    ),
  );

  CelLayers of(
    List<CelLayerNode> nodes, {
    double opacity = 1,
    LayerBlendMode blend = LayerBlendMode.normal,
    bool shown = true,
  }) => CelLayers(
    nodes: nodes,
    laying: (
      opacity: opacity,
      blendMode: blend,
      isVisible: shown,
      clipsToBelow: false,
    ),
  );

  final blur = LayerEffect(
    id: const EffectId('b'),
    kind: EffectKind.blur,
    parameters: {'blurriness': EffectParameter(value: 3)},
  );

  Cut cut(
    CelLayers? layers, {
    double opacity = 1,
    LayerBlendMode blend = LayerBlendMode.normal,
    List<LayerEffect> effects = const [],
    TransformTrack? moved,
  }) => Cut(
    id: const CutId('cut'),
    name: '1',
    duration: 4,
    canvasSize: paper,
    layers: [
      Layer(
        id: const LayerId('a'),
        name: 'A',
        frames: [
          Frame(
            id: const FrameId('f'),
            duration: 1,
            name: '1',
            layers: layers,
          ),
        ],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('f'), length: 4),
        },
        opacity: opacity,
        blendMode: blend,
        effects: effects,
        transformTrack: moved,
      ),
    ],
  );

  List<CompositeNode<CutFrameCompositeRow>> nodesOf(Cut cut) =>
      resolveCutFrameCompositeTree(cut: cut, frameIndex: 0);

  /// Each leaf of [nodes] as its layer's number, its strength and its blend.
  List<(int, double, LayerBlendMode)> laid(
    List<CompositeNode<CutFrameCompositeRow>> nodes,
  ) => [
    for (final node in nodes)
      ...switch (node) {
        _Leaf(payload: final CutFrameCompositeEntry cel) => [
          (cel.celLayer, cel.opacity, cel.blendMode),
        ],
        // One in a blend that reads what lies under it, over that.
        CompositeBackdropBlend(
          :final backdrop,
          :final source,
          :final blendMode,
        ) =>
          [
            ...laid(backdrop),
            for (final (number, opacity, _) in laid([source]))
              (number, opacity, blendMode),
          ],
        _ => const <(int, double, LayerBlendMode)>[],
      },
  ];

  /// The one picture [nodes] are, and the blend it is laid in.
  (_Group, LayerBlendMode) onePicture(
    List<CompositeNode<CutFrameCompositeRow>> nodes,
  ) => switch (nodes.single) {
    final _Group group => (group, group.blendMode),
    CompositeBackdropBlend(source: final _Group group, :final blendMode) => (
      group,
      blendMode,
    ),
    final other => throw StateError('not one picture: $other'),
  };

  final moved = TransformTrack(
    keyframes: {
      0: TransformPose(
        center: CanvasPoint(x: 10, y: 20),
        scaleX: 0.5,
        scaleY: 0.5,
      ),
    },
  );

  const normal = LayerBlendMode.normal;
  const multiply = LayerBlendMode.multiply;

  test('🎯a cel of one plain layer is the one leaf it was, however it was '
      'laid', () {
    for (final given in [null, CelLayers.plain]) {
      expect(laid(nodesOf(cut(given))), [(1, 1.0, normal)]);
    }
  });

  group('laid by a row with no look of its own, they stand in its place', () {
    test('the lowest first, each as it is laid itself', () {
      final nodes = nodesOf(
        cut(of([layer(3), layer(1, opacity: 0.5, blend: multiply)])),
      );
      expect(laid(nodes), [(3, 1.0, normal), (1, 0.5, multiply)]);
    });

    test('and lie where the row does', () {
      final row = nodesOf(cut(null, moved: moved)).single as _Leaf;
      final lies = (row.payload as CutFrameCompositeEntry).placement;
      expect(lies, isNotNull, reason: '전제');
      expect([
        for (final node in nodesOf(
          cut(of([layer(1), layer(2)]), moved: moved),
        ))
          ((node as _Leaf).payload as CutFrameCompositeEntry).placement,
      ], [lies, lies]);
    });

    test('one whose eye is shut is not there, nor any of a cel whose eye '
        'is', () {
      expect(
        laid(nodesOf(cut(of([layer(1, shown: false), layer(2)])))),
        [(2, 1.0, normal)],
      );
      expect(nodesOf(cut(of([layer(1), layer(2)], shown: false))), isEmpty);
    });

    test('one that clips is cut by the one it stands on, and shows nowhere '
        'where that does not', () {
      final clip = nodesOf(
        cut(of([layer(1), layer(2, clips: true), layer(3, clips: true)])),
      ).single as _Clip;
      expect(laid([clip.base]), [(1, 1.0, normal)]);
      expect(laid(clip.scope), [(2, 1.0, normal), (3, 1.0, normal)]);
      expect(
        nodesOf(cut(of([layer(1, shown: false), layer(2, clips: true)]))),
        isEmpty,
      );
      expect(nodesOf(cut(of([layer(2, clips: true)]))), isEmpty);
    });

    test('a folder that passes through leaves its members there; one laid '
        'any other way is one picture', () {
      CelFolder folder(CelLaying laying) =>
          CelFolder(nodes: [layer(2), layer(3)], laying: laying);
      const passing = (
        opacity: 1.0,
        blendMode: LayerBlendMode.passThrough,
        isVisible: true,
        clipsToBelow: false,
      );
      expect(laid(nodesOf(cut(of([layer(1), folder(passing)])))), [
        (1, 1.0, normal),
        (2, 1.0, normal),
        (3, 1.0, normal),
      ]);
      for (final laying in <CelLaying>[
        laidPlain,
        (
          opacity: 0.5,
          blendMode: LayerBlendMode.passThrough,
          isVisible: true,
          clipsToBelow: false,
        ),
      ]) {
        final [_, group] = nodesOf(cut(of([layer(1), folder(laying)])));
        expect((group as _Group).opacity, laying.opacity);
        expect(laid(group.children), [(2, 1.0, normal), (3, 1.0, normal)]);
      }
      expect(
        laid(
          nodesOf(
            cut(
              of([
                layer(1),
                folder((
                  opacity: 1,
                  blendMode: normal,
                  isVisible: false,
                  clipsToBelow: false,
                )),
              ]),
            ),
          ),
        ),
        [(1, 1.0, normal)],
      );
    });

    test('a cel laid at half its strength, or in a blend, is one picture at '
        'it', () {
      final (group, blend) = onePicture(
        nodesOf(cut(of([layer(1), layer(2)], opacity: 0.5, blend: multiply))),
      );
      expect((group.opacity, blend), (0.5, multiply));
      expect(laid(group.children), [(1, 1.0, normal), (2, 1.0, normal)]);
    });
  });

  group('🎯laid by a row with a look of its own, they are one picture '
      'first, and the row lays that', () {
    final two = of([layer(1), layer(2, opacity: 0.5)]);
    const both = [(1, 1.0, normal), (2, 0.5, normal)];

    test('its strength and blend once, and not on each', () {
      for (final (opacity, blend) in [(0.5, normal), (1.0, multiply)]) {
        final (group, laidIn) = onePicture(
          nodesOf(cut(two, opacity: opacity, blend: blend)),
        );
        expect((group.opacity, laidIn), (opacity, blend));
        expect(laid(group.children), both);
      }
    });

    test('its fx on the picture, lying where the row does', () {
      final row = nodesOf(cut(null, effects: [blur], moved: moved)).single;
      final entry = (row as _Leaf).payload as CutFrameCompositeEntry;
      final group =
          nodesOf(cut(two, effects: [blur], moved: moved)).single as _Group;
      expect(group.effects, entry.effects);
      expect(group.placement, entry.placement);
      expect(laid(group.children), both);
      expect(
        [
          for (final node in group.children)
            ((node as _Leaf).payload as CutFrameCompositeEntry).effects,
        ],
        [isEmpty, isEmpty],
      );
    });

    test('covering what a row of one picture does', () {
      const ink = Rect.fromLTWH(10, 10, 20, 20);
      Covered covers(CelLayers? layers) => subtreeCovered(
        nodesOf(cut(layers, effects: [blur], moved: moved)).single,
        rowOf: (row) => (
          covered: row.effects.isEmpty
              ? (stands: ink, ink: ink)
              : coveredPastItsChain(
                  (stands: ink, ink: ink),
                  row.effects,
                  paper: paper.canvasRect,
                ),
          placement: (row as CutFrameCompositeEntry).placement,
        ),
        paper: paper.canvasRect,
      );
      expect(covers(two), covers(null));
    });
  });

  test('a picture of the frame is another once any layer of it, its order '
      'or where they lie is', () {
    CutFrameCompositeSignature signed(Cut cut, {int second = 1}) =>
        computeCutFrameCompositeSignature(
          cut: cut,
          frameIndex: 0,
          revisionOf: (_, picture) => picture.number == 2 ? second : 1,
        );
    final layers = of([layer(1), layer(2)]);
    final was = signed(cut(layers));
    expect(signed(cut(layers)), was);
    expect(signed(cut(layers), second: 2), isNot(was));
    expect(signed(cut(of([layer(2), layer(1)]))), isNot(was));
    final blurred = signed(cut(layers, effects: [blur]));
    expect(signed(cut(layers, effects: [blur])), blurred);
    expect(
      signed(cut(layers, effects: [blur], moved: moved)),
      isNot(blurred),
    );
  });
}
