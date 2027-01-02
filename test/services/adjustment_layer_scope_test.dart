import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_section_defaults.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:anicel/src/services/playback/cut_frame_composite_signature.dart';
import 'package:anicel/src/models/composite_tree.dart';

/// R6b — WHAT an adjustment layer filters.
///
/// The scope is the whole feature: everything below the row, leaking OUT
/// through pass-through folders (Photoshop's 통과) and stopping at the
/// first buffering one. These build the stack shapes that distinguish
/// those answers and read the tree back.
///
/// ↩️The buffering folders here were in multiply, until every advanced
/// blend went over its backdrop in the shader
/// (a-blurred-folder-cut-by-the-view-moves-on-vulkan): a folder in one
/// gathers the rows below it as its backdrop now. Add buffers as a group
/// that lays its own blend, which is the edge these pin.
void main() {
  const canvasSize = CanvasSize(width: 4, height: 4);

  Layer drawing(String id, {String? folder}) => Layer(
    id: LayerId(id),
    name: id.toUpperCase(),
    frames: [Frame(id: FrameId('frame-$id'), duration: 1)],
    timeline: {0: TimelineExposure.drawing(FrameId('frame-$id'), length: 4)},
    folderId: folder == null ? null : LayerId(folder),
  );

  LayerEffect brightness(double amount) => LayerEffect(
    id: const EffectId('fx'),
    kind: EffectKind.brightnessContrast,
    parameters: {'brightness': EffectParameter(value: amount)},
  );

  Layer adjustment(
    String id, {
    String? folder,
    double amount = 20,
    double opacity = 1,
    bool visible = true,
  }) => createAdjustmentLayer(id: LayerId(id), name: id.toUpperCase()).copyWith(
    folderId: folder == null ? null : LayerId(folder),
    effects: amount == 0 ? const [] : [brightness(amount)],
    opacity: opacity,
    isVisible: visible,
  );

  Layer folderRow(
    String id, {
    String? parent,
    LayerBlendMode? blendMode,
    double opacity = 1,
  }) => createFolderLayer(
    id: LayerId(id),
    name: id.toUpperCase(),
    parentId: parent == null ? null : LayerId(parent),
  ).copyWith(blendMode: blendMode, opacity: opacity);

  Cut cut(List<Layer> layers) => Cut(
    id: const CutId('cut'),
    name: 'Cut',
    layers: layers,
    duration: 24,
    canvasSize: canvasSize,
  );

  List<CompositeNode<CutFrameCompositeRow>> treeOf(Cut source) =>
      resolveCutFrameCompositeTree(cut: source, frameIndex: 0);

  /// The layer ids under a node, depth-first bottom → top.
  List<String> idsUnder(CompositeNode<CutFrameCompositeRow> node) {
    switch (node) {
      case CompositeLeaf(payload: final CutFrameCompositeEntry entry):
        return [entry.layer.id.value];
      case CompositeLeaf(payload: CutFrameCompositeLiveRow(:final layer)):
        // The tree here is asked with NO live row, so this is unreachable —
        // it is named so a live row showing up in a plain resolve reads as
        // a wrong id rather than as a silent skip.
        return [layer.id.value];
      // Nor is a ghost asked for here: named as the live row is.
      case CompositeLeaf(payload: CutFrameCompositeGhost(:final layer)):
        return [layer.id.value];
      case CompositeGroup<CutFrameCompositeRow>(:final children):
      case CompositePassing<CutFrameCompositeRow>(:final children):
      case CompositeAdjustment<CutFrameCompositeRow>(:final children):
      case CompositeBackdropBlend<CutFrameCompositeRow>(:final children):
      case CompositeClip<CutFrameCompositeRow>(:final children):
      case CompositeMatte<CutFrameCompositeRow>(:final children):
      case CompositeOpaque<CutFrameCompositeRow>(:final children):
      case CompositeCelNumber<CutFrameCompositeRow>(:final children):
        return [for (final child in children) ...idsUnder(child)];
      // The rows it reads stand where they stand, not under it.
      case CompositeReadsRows<CutFrameCompositeRow>(:final node):
        return idsUnder(node);
    }
  }

  group('the predicates', () {
    test('an adjustment composites but paints nothing of its own', () {
      expect(LayerKind.adjustment.composites, isTrue);
      expect(LayerKind.adjustment.filtersBelow, isTrue);
      expect(LayerKind.adjustment.paintsArtwork, isFalse);
      expect(LayerKind.adjustment.groupsLayers, isFalse);
      expect(LayerKind.adjustment.holdsDrawings, isFalse);
      expect(LayerKind.adjustment.acceptsBrushInput, isFalse);
    });

    test('it carries EFFECTS and no transform — the one kind that splits', () {
      expect(LayerKind.adjustment.hasLayerEffects, isTrue);
      expect(LayerKind.adjustment.hasLayerTransform, isFalse);
      // …and every other kind still answers both the same way.
      for (final kind in LayerKind.values) {
        if (kind == LayerKind.adjustment) {
          continue;
        }
        expect(kind.hasLayerEffects, kind.hasLayerTransform, reason: kind.name);
      }
    });

    test('no cel export, and the kind is fixed', () {
      expect(LayerKind.adjustment.exportsCels, isFalse);
      expect(LayerKind.adjustment.isFixed, isTrue);
      expect(LayerKind.adjustment.isClipboardCopyable, isFalse);
    });
  });

  group('the scope', () {
    test('wraps everything BELOW it, and nothing above', () {
      final tree = treeOf(
        cut([drawing('a'), drawing('b'), adjustment('fx'), drawing('c')]),
      );
      expect(tree, hasLength(2));
      final scope = tree.first as CompositeAdjustment<CutFrameCompositeRow>;
      expect(idsUnder(scope), ['a', 'b']);
      expect(idsUnder(tree.last), ['c']);
    });

    test('an adjustment at the BOTTOM filters nothing and leaves no node', () {
      final tree = treeOf(cut([adjustment('fx'), drawing('a')]));
      expect(tree.single, isA<CompositeLeaf<CutFrameCompositeRow>>());
    });

    test('two adjustments nest: the upper one includes the lower scope', () {
      final tree = treeOf(
        cut([
          drawing('a'),
          adjustment('fx1'),
          drawing('b'),
          adjustment('fx2', amount: 40),
        ]),
      );
      final outer = tree.single as CompositeAdjustment<CutFrameCompositeRow>;
      expect(outer.effects.single.parameter('brightness'), 40);
      expect(idsUnder(outer), ['a', 'b']);
      final inner =
          outer.children.first as CompositeAdjustment<CutFrameCompositeRow>;
      expect(inner.effects.single.parameter('brightness'), 20);
      expect(idsUnder(inner), ['a']);
    });
  });

  group('folder boundaries (§6-z3)', () {
    test('a PASS-THROUGH folder leaks: the scope reaches below the folder', () {
      // Stack bottom→top: A (top level), M1 (in F), FX (in F), M2 (in F),
      // F's row. F passes through, so FX filters A and M1 both.
      final tree = treeOf(
        cut([
          drawing('a'),
          drawing('m1', folder: 'f'),
          adjustment('fx', folder: 'f'),
          drawing('m2', folder: 'f'),
          folderRow('f'),
        ]),
      );
      expect(tree, hasLength(2));
      final scope = tree.first as CompositeAdjustment<CutFrameCompositeRow>;
      expect(idsUnder(scope), [
        'a',
        'm1',
      ], reason: 'the row OUTSIDE the folder is filtered too — 통과');
      expect(idsUnder(tree.last), ['m2']);
    });

    test('a BUFFERING folder stops the leak at its own edge', () {
      final tree = treeOf(
        cut([
          drawing('a'),
          drawing('m1', folder: 'f'),
          adjustment('fx', folder: 'f'),
          drawing('m2', folder: 'f'),
          folderRow('f', blendMode: LayerBlendMode.normal),
        ]),
      );
      // [A, group(F)] — the adjustment lives INSIDE the group.
      expect(tree, hasLength(2));
      expect(tree.first, isA<CompositeLeaf<CutFrameCompositeRow>>());
      final group = tree.last as CompositeGroup<CutFrameCompositeRow>;
      final scope =
          group.children.first as CompositeAdjustment<CutFrameCompositeRow>;
      expect(idsUnder(scope), [
        'm1',
      ], reason: 'A is outside the buffer and out of reach');
      expect(idsUnder(group), ['m1', 'm2']);
    });

    test('a translucent folder passes it out too, and is mixed with what lay '
        'below it as it was', () {
      final tree = treeOf(
        cut([
          drawing('a'),
          drawing('m1', folder: 'f'),
          adjustment('fx', folder: 'f'),
          drawing('m2', folder: 'f'),
          folderRow('f', opacity: 0.5),
          drawing('b'),
        ]),
      );
      final [mixed, above] = tree;
      final passing = mixed as CompositePassing<CutFrameCompositeRow>;
      expect(
        idsUnder(passing.members.first as CompositeAdjustment<
          CutFrameCompositeRow
        >),
        ['a', 'm1'],
      );
      expect(idsUnder(passing), ['a', 'm1', 'm2']);
      expect([for (final node in passing.without!) ...idsUnder(node)], ['a']);
      expect(idsUnder(above), ['b']);
    });

    test('a second one in it takes the first and all it took, once', () {
      for (final around in [null, 'p']) {
        final tree = treeOf(
          cut([
            drawing('a'),
            drawing('b', folder: around),
            drawing('m1', folder: 'f'),
            adjustment('fx', folder: 'f'),
            drawing('m2', folder: 'f'),
            adjustment('over', folder: 'f'),
            folderRow('f', parent: around, opacity: 0.5),
            if (around != null) folderRow(around),
          ]),
        );
        final passing = tree.single as CompositePassing<CutFrameCompositeRow>;
        expect(passing.members, hasLength(1));
        expect(idsUnder(passing), ['a', 'b', 'm1', 'm2'], reason: '$around');
        expect(
          [for (final node in passing.without!) ...idsUnder(node)],
          ['a', 'b'],
        );
      }
    });

    test('and one in another, each with what lies below it', () {
      final tree = treeOf(
        cut([
          drawing('a'),
          drawing('b', folder: 'f2'),
          drawing('c', folder: 'f1'),
          adjustment('fx', folder: 'f1'),
          folderRow('f1', parent: 'f2', opacity: 0.5),
          folderRow('f2', opacity: 0.5),
        ]),
      );
      List<String> below(CompositePassing<CutFrameCompositeRow> passing) => [
        for (final node in passing.without!) ...idsUnder(node),
      ];
      final outer = tree.single as CompositePassing<CutFrameCompositeRow>;
      final inner =
          outer.members.single as CompositePassing<CutFrameCompositeRow>;
      expect(below(outer), ['a']);
      expect(below(inner), ['a', 'b']);
      expect(idsUnder(inner), ['a', 'b', 'c']);
    });

    test('nested pass-through folders leak all the way out', () {
      // A (top), then F2 { B, F1 { C, FX } } — both folders pass through,
      // so the scope is A + B + C in stack order.
      final tree = treeOf(
        cut([
          drawing('a'),
          drawing('b', folder: 'f2'),
          drawing('c', folder: 'f1'),
          adjustment('fx', folder: 'f1'),
          folderRow('f1', parent: 'f2'),
          folderRow('f2'),
        ]),
      );
      final scope = tree.single as CompositeAdjustment<CutFrameCompositeRow>;
      expect(idsUnder(scope), ['a', 'b', 'c']);
    });

    test('the leak stops at the first BUFFERING ancestor, not the last', () {
      // F2 buffers, F1 passes: the scope covers F1's members and F2's, but
      // not the top-level row below F2.
      final tree = treeOf(
        cut([
          drawing('a'),
          drawing('b', folder: 'f2'),
          drawing('c', folder: 'f1'),
          adjustment('fx', folder: 'f1'),
          folderRow('f1', parent: 'f2'),
          folderRow('f2', blendMode: LayerBlendMode.normal),
        ]),
      );
      expect(tree, hasLength(2));
      expect(idsUnder(tree.first), ['a']);
      final group = tree.last as CompositeGroup<CutFrameCompositeRow>;
      final scope =
          group.children.single as CompositeAdjustment<CutFrameCompositeRow>;
      expect(idsUnder(scope), ['b', 'c']);
    });
  });

  group('the gates', () {
    test('a hidden row filters nothing', () {
      final tree = treeOf(
        cut([drawing('a'), adjustment('fx', visible: false)]),
      );
      expect(tree.single, isA<CompositeLeaf<CutFrameCompositeRow>>());
    });

    test('an empty or no-op chain leaves no node', () {
      expect(
        treeOf(cut([drawing('a'), adjustment('fx', amount: 0)])).single,
        isA<CompositeLeaf<CutFrameCompositeRow>>(),
      );
    });

    test('nor where nothing lies below it, in a folder that is mixed', () {
      final tree = treeOf(
        cut([
          adjustment('fx', folder: 'f'),
          drawing('m1', folder: 'f'),
          folderRow('f', opacity: 0.5),
        ]),
      );
      final passing = tree.single as CompositePassing<CutFrameCompositeRow>;
      expect(passing.members.single, isA<CompositeLeaf<CutFrameCompositeRow>>());
      expect(passing.without, isNull);
    });

    test('a DISABLED effect bypasses it — the row switch writes that', () {
      // R8: the bypass lives on the effects themselves; the layer-label
      // master flips them, so "bypass this row" and "bypass this one
      // effect" are the same mechanism.
      final off = adjustment('fx');
      final tree = treeOf(
        cut([
          drawing('a'),
          off.copyWith(
            effects: [
              for (final effect in off.effects) effect.copyWith(enabled: false),
            ],
          ),
        ]),
      );
      expect(tree.single, isA<CompositeLeaf<CutFrameCompositeRow>>());
    });

    test('opacity 0 filters nothing; below 1 it is the MIX', () {
      expect(
        treeOf(cut([drawing('a'), adjustment('fx', opacity: 0)])).single,
        isA<CompositeLeaf<CutFrameCompositeRow>>(),
      );
      final scope =
          treeOf(cut([drawing('a'), adjustment('fx', opacity: 0.5)])).single
              as CompositeAdjustment<CutFrameCompositeRow>;
      expect(scope.mix, 0.5);
    });

    test('a hidden ANCESTOR takes the adjustment down with the subtree', () {
      final tree = treeOf(
        cut([
          drawing('a'),
          drawing('m1', folder: 'f'),
          adjustment('fx', folder: 'f'),
          folderRow('f').copyWith(isVisible: false),
        ]),
      );
      expect(
        idsUnder(tree.single),
        ['a'],
        reason: 'the hidden folder hides its rows AND its adjustment',
      );
    });
  });

  group('the playback signature', () {
    CutFrameCompositeSignature signatureOf(Cut source) =>
        computeCutFrameCompositeSignature(
          cut: source,
          frameIndex: 0,
          revisionOf: (layerId, frameId) => 1,
        );

    test('the scope, the chain and the mix are all part of the identity', () {
      final base = cut([drawing('a'), drawing('b'), adjustment('fx')]);
      expect(signatureOf(base), signatureOf(base));
      // A different chain.
      expect(
        signatureOf(base),
        isNot(
          signatureOf(
            cut([drawing('a'), drawing('b'), adjustment('fx', amount: 40)]),
          ),
        ),
      );
      // A different mix.
      expect(
        signatureOf(base),
        isNot(
          signatureOf(
            cut([drawing('a'), drawing('b'), adjustment('fx', opacity: 0.5)]),
          ),
        ),
      );
      // A different SCOPE: the same chain, moved down one row.
      expect(
        signatureOf(base),
        isNot(signatureOf(cut([drawing('a'), adjustment('fx'), drawing('b')]))),
      );
    });

    test('a mixed folder says its rows, its strength and what lay below it — '
        'each by itself, whatever the frame is hashed as', () {
      CutFrameCompositeSignature mixed({
        double opacity = 0.5,
        String below = 'a',
        String member = 'm1',
        bool reaches = false,
      }) => signatureOf(
        cut([
          drawing(below),
          drawing(member, folder: 'f'),
          if (reaches) adjustment('fx', folder: 'f'),
          folderRow('f', opacity: opacity),
        ]),
      );
      final base = mixed().nodes.last;
      expect(mixed(), mixed());
      expect(mixed().nodes.last, base);
      expect(mixed(opacity: 0.6).nodes.last, isNot(base));
      expect(mixed(member: 'm2').nodes.last, isNot(base));
      final reached = mixed(reaches: true).nodes.single;
      expect(mixed(reaches: true).nodes.single, reached);
      expect(reached, isNot(base));
      expect(
        mixed(reaches: true, opacity: 0.6).nodes.single,
        isNot(reached),
      );
      expect(mixed(reaches: true, below: 'b').nodes.single, isNot(reached));
      expect(
        [for (final row in mixed(reaches: true).layers) row.layerId.value],
        ['a', 'm1'],
        reason: 'what lies below it is among its rows, and is no second row',
      );
    });

    test('the layers view still walks through an adjustment scope', () {
      final signature = signatureOf(
        cut([drawing('a'), drawing('b'), adjustment('fx')]),
      );
      expect(
        signature.layers.map((layer) => layer.layerId.value),
        ['a', 'b'],
        reason: 'the readers that ask "which cels" must see through it',
      );
    });
  });
}
