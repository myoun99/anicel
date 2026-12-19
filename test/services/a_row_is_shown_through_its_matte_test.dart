import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/tree_nodes.dart' show preorderNodes;
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_matte.dart';
import 'package:anicel/src/models/track_matte_resolve.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:anicel/src/services/playback/cut_frame_composite_signature.dart';

/// 🗣️fx-masks-and-mattes-Q1 (유저 2026-12): a row is SHOWN THROUGH another
/// row of its cut, its track matte, as After Effects has it — cut where the
/// row it names lies, whether that one's eye is on or off, and laid as one
/// picture at the row's own strength and blend ([CompositeMatte]).
///
/// Read off the tree the plan resolves ([resolveCutFrameCompositeTree]);
/// every route reads the same tree.
void main() {
  const cutId = CutId('cut');

  /// Row [id], showing cel `<id>0` from frame 0 and cel `<id>2` from frame 2
  /// — none past [until].
  Layer row(
    String id, {
    String? matte,
    bool byLuminance = false,
    bool inverted = false,
    double opacity = 1,
    bool visible = true,
    bool clips = false,
    LayerBlendMode blend = LayerBlendMode.normal,
    String? folder,
    int until = 4,
  }) => Layer(
    id: LayerId(id),
    name: id.toUpperCase(),
    frames: [
      for (final at in [0, 2]) Frame(id: FrameId('$id$at'), duration: 2),
    ],
    timeline: {
      for (final at in [0, 2])
        if (at < until)
          at: TimelineExposure.drawing(FrameId('$id$at'), length: 2),
    },
    matte: matte == null
        ? null
        : TrackMatte(
            row: LayerId(matte),
            byLuminance: byLuminance,
            inverted: inverted,
          ),
    opacity: opacity,
    isVisible: visible,
    clipsToBelow: clips,
    blendMode: blend,
    folderId: folder == null ? null : LayerId(folder),
  );

  Layer folderRow(String id, {String? matte, bool visible = true}) =>
      createFolderLayer(id: LayerId(id), name: id.toUpperCase()).copyWith(
        matte: matte == null ? null : TrackMatte(row: LayerId(matte)),
        isVisible: visible,
      );

  Cut cutOf(List<Layer> layers) => Cut(
    id: cutId,
    name: 'Cut',
    layers: layers,
    duration: 4,
    canvasSize: const CanvasSize(width: 4, height: 4),
  );

  List<CompositeNode<CutFrameCompositeRow>> treeOf(
    List<Layer> layers, {
    int frameIndex = 0,
    String? live,
    List<CutFrameCompositeGhost> Function(Layer row)? ghostsOf,
  }) => resolveCutFrameCompositeTree(
    cut: cutOf(layers),
    frameIndex: frameIndex,
    liveLayerId: live == null ? null : LayerId(live),
    ghostsOf: ghostsOf,
  );

  String shapes(List<CompositeNode<CutFrameCompositeRow>> nodes) =>
      nodes.map(_shapeOf).join(' ');

  test('a row with a matte stands as itself cut by the row it names, as that '
      'one draws there', () {
    expect(
      shapes(treeOf([row('a', matte: 'm'), row('m')])),
      'cut(a0 | m0) m0',
    );
    expect(
      shapes(treeOf([row('m'), row('a', matte: 'm')])),
      'm0 cut(a0 | m0)',
      reason: 'wherever it stands in the stack, not the row above alone',
    );
    expect(
      shapes(treeOf([row('a', matte: 'm'), row('m')], frameIndex: 2)),
      'cut(a2 | m2) m2',
      reason: 'as it draws at THIS frame',
    );
  });

  test('its eye is not asked: a hidden row cuts and is not in the picture', () {
    expect(
      shapes(treeOf([row('a', matte: 'm'), row('m', visible: false)])),
      'cut(a0 | m0)',
    );
  });

  test('the two are one picture, at the row\'s strength and in its blend — '
      'the row in it whole, the matte at its own strength on nothing', () {
    final tree = treeOf([
      row('under'),
      row('a', matte: 'm', opacity: 0.5, blend: LayerBlendMode.add),
      row('m', opacity: 0.4, blend: LayerBlendMode.multiply, visible: false),
    ]);
    final over =
        tree.last as CompositeBackdropBlend<CutFrameCompositeRow>;
    expect(over.blendMode, LayerBlendMode.add);
    final cut = over.source as CompositeMatte<CutFrameCompositeRow>;
    expect((cut.opacity, cut.blendMode), (0.5, LayerBlendMode.normal));
    final a = (cut.node as CompositeLeaf<CutFrameCompositeRow>).payload;
    expect((a.opacity, a.blendMode), (1.0, LayerBlendMode.normal));
    final m =
        (cut.matte.single as CompositeLeaf<CutFrameCompositeRow>).payload;
    expect((m.opacity, m.blendMode), (0.4, LayerBlendMode.normal));
  });

  test('what of it cuts is handed on as it is set', () {
    for (final by in const [
      (byLuminance: false, inverted: false),
      (byLuminance: true, inverted: false),
      (byLuminance: false, inverted: true),
      (byLuminance: true, inverted: true),
    ]) {
      final tree = treeOf([
        row(
          'a',
          matte: 'm',
          byLuminance: by.byLuminance,
          inverted: by.inverted,
        ),
        row('m', visible: false),
      ]);
      expect(
        (tree.single as CompositeMatte<CutFrameCompositeRow>).by,
        by,
      );
    }
  });

  test('a matte that draws nothing there cuts all the same', () {
    expect(
      shapes(
        treeOf([
          row('a', matte: 'm'),
          row('m', until: 2),
        ], frameIndex: 2),
      ),
      'cut(a2 | )',
    );
  });

  test('a row with nothing there to cut is not in the picture', () {
    expect(
      shapes(
        treeOf([
          row('a', matte: 'm', until: 2),
          row('m'),
        ], frameIndex: 2),
      ),
      'm2',
    );
    expect(
      shapes(treeOf([row('a', matte: 'm', visible: false), row('m')])),
      'm0',
    );
  });

  test('one level, as a map\'s is: two rows shown through each other each '
      'read the other whole', () {
    expect(
      shapes(treeOf([row('a', matte: 'b'), row('b', matte: 'a')])),
      'cut(a0 | b0) cut(b0 | a0)',
    );
  });

  test('a matte naming no row there, itself, or a row of no picture is '
      'none', () {
    expect(shapes(treeOf([row('a', matte: 'gone')])), 'a0');
    expect(shapes(treeOf([row('a', matte: 'a')])), 'a0');
    final camera = createCameraLayer(cutId: cutId);
    expect(
      shapes(treeOf([row('a', matte: camera.id.value), camera])),
      'a0',
    );
    // Nor is a row of no picture cut, though it names one: a drawing row
    // keeps its matte through the kinds the type button makes of it.
    final cut = camera.copyWith(matte: const TrackMatte(row: LayerId('m')));
    expect(trackMatteOf([cut, row('m')], cut), isNull);
  });

  test('a folder is cut as one picture — a pass-through one with nothing '
      'else to say too', () {
    expect(
      shapes(
        treeOf([
          row('x', folder: 'f'),
          row('y', folder: 'f'),
          folderRow('f', matte: 'm'),
          row('m', visible: false),
        ]),
      ),
      'cut(group(x0 y0) | m0)',
    );
  });

  test('a folder cuts by its members together, its eye and those of the '
      'folders over it not asked', () {
    expect(
      shapes(
        treeOf([
          row('a', matte: 'f'),
          row('x', folder: 'f'),
          row('y', folder: 'f', visible: false),
          folderRow('f', visible: false),
        ]),
      ),
      'cut(a0 | x0)',
      reason: 'a member\'s own eye is asked, as in the folder\'s picture',
    );
  });

  test('what clips to a row shows where its matte left it, and a clipped row '
      'is cut by its own', () {
    expect(
      shapes(
        treeOf([
          row('a', matte: 'm'),
          row('over', clips: true),
          row('m', visible: false),
        ]),
      ),
      'clip(cut(a0 | m0) | over0)',
    );
    expect(
      shapes(
        treeOf([
          row('a'),
          row('over', clips: true, matte: 'm'),
          row('m', visible: false),
        ]),
      ),
      'clip(a0 | cut(over0 | m0))',
    );
  });

  test('a clipped row in another blend under its matte reads the base\'s '
      'whole colour, as any does', () {
    expect(
      shapes(
        treeOf([
          row('a'),
          row(
            'over',
            clips: true,
            matte: 'm',
            blend: LayerBlendMode.multiply,
          ),
          row('m', visible: false),
        ]),
      ),
      'clip(a0 | blend(opaque(a0) | cut(over0 | m0)))',
    );
  });

  test('the row a pen is on is cut, and cuts, where it has no cel yet', () {
    expect(
      shapes(
        treeOf(
          [row('a', matte: 'm', until: 2), row('m')],
          frameIndex: 2,
          live: 'a',
        ),
      ),
      'cut(a* | m2) m2',
    );
    expect(
      shapes(
        treeOf(
          [row('a', matte: 'm'), row('m', until: 2)],
          frameIndex: 2,
          live: 'm',
        ),
      ),
      'cut(a2 | m*) m*',
    );
  });

  test('a ghost is cut by its row\'s matte as that stands at the frame it '
      'ghosts', () {
    final rows = [row('a', matte: 'm'), row('m', visible: false)];
    expect(
      shapes(
        treeOf(
          rows,
          ghostsOf: (layer) => [
            if (layer.id.value == 'a')
              CutFrameCompositeGhost(
                layer: layer,
                frameId: const FrameId('a2'),
                frameIndex: 2,
                opacity: 0.4,
              ),
          ],
        ),
      ),
      'cut(~a2 | m2) cut(a0 | m0)',
    );
  });

  test('a row with its cel number written on it is cut with the letters on '
      'it, as one', () {
    final numbered = row('a', matte: 'm').copyWith(
      effects: [
        LayerEffect.defaults(
          id: const EffectId('number'),
          kind: EffectKind.celNumber,
        ),
      ],
    );
    final tree = treeOf([numbered, row('m', visible: false)]);
    final cut = tree.single as CompositeMatte<CutFrameCompositeRow>;
    expect(
      preorderNodes([
        cut.node,
      ]).whereType<CompositeCelNumber<CutFrameCompositeRow>>(),
      hasLength(1),
    );
    expect(
      preorderNodes(
        cut.matte,
      ).whereType<CompositeCelNumber<CutFrameCompositeRow>>(),
      isEmpty,
    );
  });

  group('the frame\'s signature', () {
    CutFrameCompositeSignature signed(
      List<Layer> layers, {
      int matteRevision = 0,
    }) => computeCutFrameCompositeSignature(
      cut: cutOf(layers),
      frameIndex: 0,
      revisionOf: (layer, frame) =>
          layer.value == 'm' ? matteRevision : 0,
    );

    test('a stroke on the row it is shown through is another picture, its '
        'eye off or on', () {
      final rows = [row('a', matte: 'm'), row('m', visible: false)];
      expect(signed(rows), signed(rows));
      expect(signed(rows), isNot(signed(rows, matteRevision: 1)));
    });

    test('and so is the way it cuts', () {
      List<Layer> read({bool byLuminance = false, bool inverted = false}) => [
        row('a', matte: 'm', byLuminance: byLuminance, inverted: inverted),
        row('m', visible: false),
      ];
      expect(signed(read()), isNot(signed(read(byLuminance: true))));
      expect(signed(read()), isNot(signed(read(inverted: true))));
      expect(
        signed(read()),
        isNot(signed([row('a'), row('m', visible: false)])),
      );
    });
  });
}

String _shapeOf(CompositeNode<CutFrameCompositeRow> node) {
  String of(List<CompositeNode<CutFrameCompositeRow>> nodes) =>
      nodes.map(_shapeOf).join(' ');
  return switch (node) {
    CompositeLeaf(payload: CutFrameCompositeEntry(:final frame)) =>
      '${frame.id}',
    CompositeLeaf(payload: CutFrameCompositeLiveRow(:final layer)) =>
      '${layer.id.value}*',
    CompositeLeaf(payload: CutFrameCompositeGhost(:final frameId)) =>
      '~$frameId',
    CompositeGroup(:final children) => 'group(${of(children)})',
    CompositeAdjustment(:final children) => 'adjust(${of(children)})',
    CompositeBackdropBlend(:final backdrop, :final source) =>
      'blend(${of(backdrop)} | ${_shapeOf(source)})',
    CompositeClip(:final base, :final scope) =>
      'clip(${_shapeOf(base)} | ${of(scope)})',
    CompositeMatte(:final node, :final matte) =>
      'cut(${_shapeOf(node)} | ${of(matte)})',
    CompositeOpaque(:final of) => 'opaque(${_shapeOf(of)})',
    CompositeCelNumber(:final on) => _shapeOf(on),
    CompositeReadsRows(:final node) => _shapeOf(node),
  };
}
