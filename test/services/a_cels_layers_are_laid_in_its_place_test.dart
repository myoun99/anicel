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
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart' show PasteboardBounds;
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/cel_layers_laid.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:anicel/src/services/playback/cut_frame_composite_signature.dart';
import 'package:anicel/src/services/row_paint.dart';
import 'package:anicel/src/ui/canvas/subtree_buffer_bounds.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Leaf = CompositeLeaf<CutFrameCompositeRow>;
typedef _Group = CompositeGroup<CutFrameCompositeRow>;
typedef _Clip = CompositeClip<CutFrameCompositeRow>;
typedef _Passing = CompositePassing<CutFrameCompositeRow>;

/// 유저 2026-12-29 (card a-cel-holds-layers-of-its-own): a cel's layers are
/// laid where its row is, one over another — passing through it, a multiply
/// in the cel reaching what lies below the cel, wherever the row has no
/// blend or fx of its own; one picture first where it has. At a strength
/// they are mixed with what lies below, by a folder, the cel and the row
/// alike (card
/// a-passing-folder-under-full-strength-loses-the-blends-inside).
void main() {
  const paper = CanvasSize(width: 80, height: 60);

  CelLayer layer(
    int number, {
    double opacity = 1,
    LayerBlendMode blend = LayerBlendMode.normal,
    bool shown = true,
    bool clips = false,
    LayerColor? color,
  }) => CelLayer(
    number: number,
    laying: (
      opacity: opacity,
      blendMode: blend,
      isVisible: shown,
      clipsToBelow: clips,
      layerColor: color,
    ),
  );

  CelLayers of(
    List<CelLayerNode> nodes, {
    double opacity = 1,
    LayerBlendMode blend = LayerBlendMode.normal,
    bool shown = true,
    LayerColor? color,
  }) => CelLayers(
    nodes: nodes,
    laying: (
      opacity: opacity,
      blendMode: blend,
      isVisible: shown,
      clipsToBelow: false,
      layerColor: color,
    ),
  );

  test('what stands in a cel is hidden by the eyes over it alone: the cel\'s '
      'and every folder\'s it is in', () {
    CelLayers held({bool cel = true, bool outer = true, bool inner = true}) {
      CelFolder folder(List<CelLayerNode> nodes, {required bool shown}) =>
          CelFolder(nodes: nodes, laying: layer(1, shown: shown).laying);
      return of([
        folder([
          layer(1),
          folder([layer(2, shown: false)], shown: inner),
        ], shown: outer),
      ], shown: cel);
    }

    const deep = [0, 1, 0];
    expect(celEyeShutOver(held(), deep), isFalse, reason: 'its own is no lid');
    expect(celEyeShutOver(held(cel: false), deep), isTrue);
    expect(celEyeShutOver(held(outer: false), deep), isTrue);
    expect(celEyeShutOver(held(inner: false), deep), isTrue);
    expect(celEyeShutOver(held(inner: false), const [0, 0]), isFalse);
    expect(celEyeShutOver(held(outer: false), const [0]), isFalse);
    expect(celEyeShutOver(held(cel: false), const []), isFalse);
  });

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

  group('🎯a cel of which one layer shows, and as it was drawn, is laid as '
      'the one of a plain cel is: no picture is made of it first', () {
    final alone = [
      of([layer(2)]),
      of([layer(1, shown: false), layer(2)]),
      of([
        CelFolder(nodes: [layer(2)]),
        layer(4, shown: false),
      ]),
    ];

    test('by a row of any look, where the row lies', () {
      for (final (opacity, blend, effects) in [
        (0.5, normal, <LayerEffect>[]),
        (1.0, multiply, <LayerEffect>[]),
        (0.7, normal, [blur]),
      ]) {
        Cut row(CelLayers? layers) => cut(
          layers,
          opacity: opacity,
          blend: blend,
          effects: effects,
          moved: moved,
        );
        CutFrameCompositeEntry entryOf(CelLayers? layers) =>
            switch (nodesOf(row(layers)).single) {
              _Leaf(:final CutFrameCompositeEntry payload) => payload,
              CompositeBackdropBlend(
                source: _Leaf(:final CutFrameCompositeEntry payload),
              ) =>
                payload,
              final other => throw StateError('a picture first: $other'),
            };
        final plain = entryOf(null);
        for (final layers in alone) {
          final entry = entryOf(layers);
          expect(entry.celLayer, 2);
          expect(
            (entry.opacity, entry.blendMode, entry.placement),
            (plain.opacity, plain.blendMode, plain.placement),
          );
          expect(entry.effects, plain.effects);
        }
      }
    });

    test('and an onion ghost of it, in its tint', () {
      for (final layers in alone) {
        final nodes = resolveCutFrameCompositeTree(
          cut: cut(layers),
          frameIndex: 0,
          ghostsOf: (row) => [
            CutFrameCompositeGhost(
              layer: row,
              frameId: const FrameId('f'),
              frameIndex: 1,
              opacity: 0.4,
              tint: 0xFF112233,
            ),
          ],
        );
        final ghost =
            (nodes.first as _Leaf).payload as CutFrameCompositeGhost;
        expect(
          (ghost.celLayer, ghost.opacity, ghost.tint),
          (2, 0.4, 0xFF112233),
        );
      }
    });

    test('nor is one made of it by a folder of its own that lays it as it '
        'is; by one of any look it is', () {
      CelFolder folder(CelLaying laying, CelLayer inIt) =>
          CelFolder(laying: laying, nodes: [inIt]);
      final half = of([folder(laidPlain, layer(2, opacity: 0.5))]);
      expect(laid(nodesOf(cut(half))), [(2, 0.5, normal)]);
      for (final looked in [
        folder(laidPlain, layer(2, blend: multiply)),
        folder(layer(1, opacity: 0.5).laying, layer(2)),
        folder(layer(1, blend: multiply).laying, layer(2)),
      ]) {
        final (group, _) = onePicture(nodesOf(cut(of([looked]))));
        expect(group.children, hasLength(1));
      }
    });

    test('but not one laid in the cel by a look of its own, nor one of a '
        'cel laid by one', () {
      for (final layers in [
        of([layer(2, opacity: 0.5)]),
        of([layer(2, blend: multiply)]),
        of([layer(2)], opacity: 0.5),
      ]) {
        // Passed through, and mixed at the row's strength.
        final node = nodesOf(cut(layers, opacity: 0.5)).single;
        expect((node as CompositePassing).opacity, 0.5);
      }
    });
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

    test('and where none shows, a strength mixes nothing', () {
      expect(
        nodesOf(
          cut(of([layer(1, shown: false)], opacity: 0.5), opacity: 0.5),
        ),
        isEmpty,
      );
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
      expect(
        laid(
          nodesOf(
            cut(of([layer(1), layer(2, shown: false), layer(3, clips: true)])),
          ),
        ),
        [(1, 1.0, normal)],
        reason: 'not cut by the next one down either',
      );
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
        layerColor: null,
      );
      expect(laid(nodesOf(cut(of([layer(1), folder(passing)])))), [
        (1, 1.0, normal),
        (2, 1.0, normal),
        (3, 1.0, normal),
      ]);
      final [_, group] = nodesOf(cut(of([layer(1), folder(laidPlain)])));
      expect((group as _Group).opacity, 1);
      expect(laid(group.children), [(2, 1.0, normal), (3, 1.0, normal)]);
      final [_, mixed] = nodesOf(
        cut(
          of([
            layer(1),
            folder((
              opacity: 0.5,
              blendMode: LayerBlendMode.passThrough,
              isVisible: true,
              clipsToBelow: false,
              layerColor: null,
            )),
          ]),
        ),
      );
      expect((mixed as _Passing).opacity, 0.5);
      expect(laid(mixed.members), [(2, 1.0, normal), (3, 1.0, normal)]);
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
                  layerColor: null,
                )),
              ]),
            ),
          ),
        ),
        [(1, 1.0, normal)],
      );
    });

    test('a cel laid in a blend is one picture at its strength', () {
      final (group, blend) = onePicture(
        nodesOf(cut(of([layer(1), layer(2)], opacity: 0.5, blend: multiply))),
      );
      expect((group.opacity, blend), (0.5, multiply));
      expect(laid(group.children), [(1, 1.0, normal), (2, 1.0, normal)]);
    });

    test('at half the cel\'s strength, or its row\'s, or both, mixed at it',
        () {
      List<double> strengthsOver(
        List<CompositeNode<CutFrameCompositeRow>> nodes,
      ) => switch (nodes) {
        [final _Passing mixed] => [
          mixed.opacity,
          ...strengthsOver(mixed.members),
        ],
        _ => [
          for (final (_, strength, _) in laid(nodes)) strength,
        ],
      };
      final layers = [layer(1), layer(2)];
      expect(strengthsOver(nodesOf(cut(of(layers, opacity: 0.5)))), [
        0.5,
        1,
        1,
      ]);
      expect(strengthsOver(nodesOf(cut(of(layers), opacity: 0.4))), [
        0.4,
        1,
        1,
      ]);
      expect(
        strengthsOver(nodesOf(cut(of(layers, opacity: 0.5), opacity: 0.4))),
        [0.4, 0.5, 1, 1],
      );
    });
  });

  group('🎯one in a layer colour is laid in it', () {
    const red = LayerColor(main: 0xFFFF0000);
    final inRed = [layerColorStep(red)];
    List<ResolvedLayerEffect> worn(CompositeNode<CutFrameCompositeRow> node) =>
        ((node as _Leaf).payload as CutFrameCompositeEntry).effects;

    test('it alone, and as it was drawn while the colour is off', () {
      final nodes = nodesOf(
        cut(
          of([
            layer(1),
            layer(2, color: red),
            layer(3, color: red.copyWith(isOn: false)),
          ]),
        ),
      );
      expect([for (final node in nodes) worn(node)], [isEmpty, inRed, isEmpty]);
    });

    test('the base of a clip in it still, and what clips to it in its own',
        () {
      final clip = nodesOf(
        cut(of([layer(1, color: red), layer(2, clips: true)])),
      ).single as _Clip;
      expect(worn(clip.base), inRed);
      expect([for (final node in clip.scope) worn(node)], [isEmpty]);
    });

    test('and in the cel\'s picture by itself, laid by no row', () {
      final clip = celLaidAlone(
        of([layer(1, color: red), layer(2, clips: true)]),
        paintedPlain,
      ).single as CompositeClip<CelLayerAlone>;
      expect(
        (clip.base as CompositeLeaf<CelLayerAlone>).payload.paint.effects,
        inRed,
      );
    });

    test('a folder, or the cel, makes what it holds one picture and shows '
        'that in it', () {
      final folder = CelFolder(
        nodes: [layer(1), layer(2)],
        laying: (
          opacity: 1,
          blendMode: LayerBlendMode.passThrough,
          isVisible: true,
          clipsToBelow: false,
          layerColor: red,
        ),
      );
      for (final layers in [
        of([folder]),
        of([layer(1), layer(2)], color: red),
      ]) {
        final group = nodesOf(cut(layers)).single as _Group;
        expect(group.effects, inRed);
        expect(laid(group.children), [(1, 1.0, normal), (2, 1.0, normal)]);
      }
    });

    test('on an onion ghost of the cel too, passed through at its strength',
        () {
      final nodes = resolveCutFrameCompositeTree(
        cut: cut(of([layer(1), layer(2, color: red)])),
        frameIndex: 0,
        ghostsOf: (row) => [
          CutFrameCompositeGhost(
            layer: row,
            frameId: const FrameId('f'),
            frameIndex: 1,
            opacity: 0.4,
          ),
        ],
      );
      final ghost = nodes.first as _Passing;
      expect(ghost.opacity, 0.4);
      expect(
        [
          for (final node in ghost.children)
            if ((node as _Leaf).payload
                case CutFrameCompositeGhost(:final celLayer, :final effects))
              (celLayer, effects.length),
        ],
        [(1, 0), (2, 1)],
      );
    });
  });

  group('🎯laid by a row with a look of its own, they are one picture '
      'first, and the row lays that', () {
    final two = of([layer(1), layer(2, opacity: 0.5)]);
    const both = [(1, 1.0, normal), (2, 0.5, normal)];

    test('its strength and blend once, and not on each', () {
      for (final (opacity, blend) in [(0.5, multiply), (1.0, multiply)]) {
        final (group, laidIn) = onePicture(
          nodesOf(cut(two, opacity: opacity, blend: blend)),
        );
        expect((group.opacity, laidIn), (opacity, blend));
        expect(laid(group.children), both);
      }
    });

    test('laid alone, by a tint of its own — where its strength alone mixes '
        'them', () {
      List<CompositeNode<CelLayerAlone>> alone(int? tint) =>
          celLaidAlone(two, (
            opacity: 0.5,
            blendMode: normal,
            effects: const [],
            tint: tint,
          ));
      final group = alone(0xffc80000).single;
      expect(
        ((group as CompositeGroup<CelLayerAlone>).tint, group.opacity),
        (0xffc80000, 0.5),
      );
      final mixed = alone(null).single as CompositePassing<CelLayerAlone>;
      expect(mixed.opacity, 0.5);
      expect(mixed.members, hasLength(2));
    });

    test('and so for a row that clips to it, whatever its look', () {
      final base = cut(two).layers.single;
      final over = Layer(
        id: const LayerId('over'),
        name: 'over',
        frames: [Frame(id: const FrameId('o'), duration: 1)],
        timeline: {0: const TimelineExposure.drawing(FrameId('o'), length: 4)},
        clipsToBelow: true,
      );
      final clip = nodesOf(
        cut(null).copyWith(layers: [base, over]),
      ).single as _Clip;
      expect(laid((clip.base as _Group).children), both);
      expect(laid(clip.scope), [(1, 1.0, normal)]);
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

  test('🎯a multiply in the cel reaches what lies below the cel — as far as '
      'the folder of rows it is in, where that is one picture', () {
    const inFolder = LayerId('f');
    final row = cut(
      of([layer(1), layer(2, blend: multiply)]),
    ).layers.single;
    final below = Layer(
      id: const LayerId('below'),
      name: 'below',
      frames: [Frame(id: const FrameId('b'), duration: 1)],
      timeline: {0: const TimelineExposure.drawing(FrameId('b'), length: 4)},
    );
    List<CompositeNode<CutFrameCompositeRow>> tree(LayerBlendMode? folder) =>
        nodesOf(
          cut(null).copyWith(
            layers: [
              below,
              row.copyWith(folderId: folder == null ? null : inFolder),
              if (folder != null)
                createFolderLayer(
                  id: inFolder,
                  name: 'F',
                ).copyWith(blendMode: folder),
            ],
          ),
        );
    List<String> under(List<CompositeNode<CutFrameCompositeRow>> nodes) => [
      for (final node in nodes)
        if (node case CompositeBackdropBlend(:final backdrop))
          for (final leaf in backdrop)
            if (leaf case _Leaf(payload: final CutFrameCompositeEntry cel))
              '${cel.layer.id.value}${cel.celLayer}',
    ];

    expect(under(tree(null)), ['below1', 'a1']);
    expect(under(tree(LayerBlendMode.passThrough)), ['below1', 'a1']);
    final kept = tree(normal);
    expect(under(kept), isEmpty);
    expect(under((kept.last as _Group).children), ['a1']);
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

    // The one colour on the row, shown before its pose, and on a folder the
    // row is in, after. (An effect says whose it is.)
    const red = LayerColor(main: 0xFFFF0000);
    final plain = cut(layers, moved: moved);
    final row = plain.layers.single;
    expect(
      signed(
        plain.copyWith(
          layers: [
            row.copyWith(folderId: const LayerId('f')),
            createFolderLayer(
              id: const LayerId('f'),
              name: 'F',
            ).copyWith(blendMode: normal, layerColor: red),
          ],
        ),
      ),
      isNot(signed(plain.copyWith(layers: [row.copyWith(layerColor: red)]))),
    );
  });
}
