import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/core/tree_nodes.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cel_number_letters.dart';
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
import 'package:anicel/src/models/layer_section_defaults.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:anicel/src/services/editing/default_cut_helpers.dart';

/// A CUT'S ROWS ARE WALKED PLAINLY, AND ANSWER AS THE GENERATORS DID (관제
/// 2026-12-29, card a-strokes-steps-are-made-off-the-screens-thread: 「옛
/// 길과 새 길의 답을 행의 종류마다 견준다」): [preorderNodes] and [holdsRow]
/// beside what they were till then.
void main() {
  /// Every node of [tree] met, and where each row of it stands, as they were
  /// and as they are.
  void expectAsItWas<L>(List<CompositeNode<L>> tree) {
    final met = preorderNodes(tree);
    expect(met, orderedEquals(_metAsItWas(tree)));
    final rows = [
      for (final node in met)
        if (node is CompositeLeaf<L>) node.payload,
    ];
    for (final node in met) {
      for (final row in rows) {
        bool isIt(L each) => identical(each, row);
        expect(holdsRow(node, isIt), _heldAsItWas(node, isIt));
      }
      expect(holdsRow(node, (_) => false), isFalse);
    }
  }

  test('every kind of node there is', () {
    CompositeLeaf<String> row(String name) => CompositeLeaf(name);
    CompositeNode<String> madeOf(int kind, CompositeNode<String> inside) =>
        switch (kind) {
          0 => CompositeGroup(
            children: [row('beside $kind'), inside],
            opacity: 0.5,
            blendMode: LayerBlendMode.multiply,
          ),
          1 => CompositeAdjustment(
            children: [inside, row('beside $kind')],
            effects: const [],
            mix: 1,
          ),
          2 => CompositeBackdropBlend(
            backdrop: [row('behind')],
            source: inside,
            blendMode: LayerBlendMode.screen,
          ),
          3 => CompositeClip(
            base: row('base'),
            scope: [CompositeOpaque(row('base again')), inside],
            opacity: 1,
            blendMode: LayerBlendMode.normal,
          ),
          4 => CompositeMatte(
            node: row('seen'),
            matte: [inside],
            by: (byLuminance: false, inverted: false),
            opacity: 1,
            blendMode: LayerBlendMode.normal,
          ),
          5 => CompositeReadsRows(
            node: row('reader'),
            rows: {
              const LayerId('read'): [inside],
              const LayerId('read too'): [row('read too')],
            },
          ),
          // Its rows alone: they hold what lies below it.
          6 => CompositePassing(
            members: [row('beside $kind'), inside],
            opacity: 0.5,
            without: [row('beside $kind')],
          ),
          _ => CompositeGroup(
            children: [
              inside,
              CompositeCelNumber(
                on: row('written on'),
                letters: CelNumberLetters(
                  text: '1',
                  color: 0xFF000000,
                  center: CanvasPoint(x: 0, y: 0),
                  scale: CanvasPoint(x: 1, y: 1),
                ),
              ),
            ],
            opacity: 1,
            blendMode: LayerBlendMode.normal,
          ),
        };
    const kinds = 8;
    expectAsItWas([row('alone')]);
    for (var outer = 0; outer < kinds; outer += 1) {
      for (var inner = 0; inner < kinds; inner += 1) {
        expectAsItWas([
          row('under'),
          madeOf(outer, madeOf(inner, row('drawn on'))),
          row('over'),
        ]);
      }
    }
  });

  test('every kind of row a cut has: drawn, hidden, in folders one in '
      'another, with an effect, clipped, an adjustment, a sound, the camera, '
      'a direction', () {
    final blur = LayerEffect(
      id: const EffectId('fx'),
      kind: EffectKind.blur,
      parameters: {'blurriness': EffectParameter(value: 4)},
    );
    Layer drawing(String id) => Layer(
      id: LayerId(id),
      name: id,
      frames: [Frame(id: FrameId('frame-$id'), duration: 1)],
      timeline: {
        0: TimelineExposure.drawing(FrameId('frame-$id'), length: 4),
      },
    );
    const cutId = CutId('cut');
    final cut = Cut(
      id: cutId,
      name: 'Cut',
      duration: 4,
      canvasSize: const CanvasSize(width: 4, height: 4),
      layers: [
        drawing('drawn'),
        drawing('hidden').copyWith(isVisible: false),
        drawing('blurred').copyWith(effects: [blur]),
        drawing('clipped').copyWith(
          clipsToBelow: true,
          blendMode: LayerBlendMode.multiply,
        ),
        drawing('in the inner').copyWith(folderId: const LayerId('inner')),
        createFolderLayer(
          id: const LayerId('inner'),
          name: 'inner',
          parentId: const LayerId('outer'),
        ).copyWith(blendMode: LayerBlendMode.normal, effects: [blur]),
        drawing('in the outer').copyWith(folderId: const LayerId('outer')),
        createFolderLayer(
          id: const LayerId('outer'),
          name: 'outer',
        ).copyWith(blendMode: LayerBlendMode.screen, opacity: 0.5),
        createAdjustmentLayer(
          id: const LayerId('adjusts'),
          name: 'adjusts',
        ).copyWith(effects: [blur]),
        createTrackSeLayer(trackId: const TrackId('t'), slot: 1),
        createInstructionLayer(cutId: cutId),
        createCameraLayer(cutId: cutId),
      ],
    );
    void expectWalked(Cut cut, Set<String> drawn) {
      final tree = filmTreeOf(cut, 0);
      expectAsItWas(tree);
      expect({
        for (final cel in celsDrawnBy(tree)) cel.layer.id.value,
      }, drawn);
    }

    const all = {'drawn', 'blurred', 'clipped', 'in the inner', 'in the outer'};
    expectWalked(cut, all);
    // Edited, it is another cut, and its rows are found again.
    for (final id in all) {
      expectWalked(
        cut.copyWith(
          layers: [
            for (final layer in cut.layers)
              layer.copyWith(
                isVisible: layer.isVisible && layer.id.value != id,
              ),
          ],
        ),
        // The base's eye off takes what is clipped to it along.
        all.difference({id, if (id == 'blurred') 'clipped'}),
      );
    }
  });
}

/// [preorderNodes] till 2026-12-29.
Iterable<CompositeNode<L>> _metAsItWas<L>(
  Iterable<CompositeNode<L>> roots,
) sync* {
  for (final node in roots) {
    yield node;
    yield* _metAsItWas(node.children);
  }
}

/// [holdsRow] till 2026-12-29.
bool _heldAsItWas<L>(CompositeNode<L> node, bool Function(L row) test) =>
    _metAsItWas([node]).any(
      (each) => each is CompositeLeaf<L> && test(each.payload),
    );
