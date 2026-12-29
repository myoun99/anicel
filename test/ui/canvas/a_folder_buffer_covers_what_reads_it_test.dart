import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cel_number_letters.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/transform_pose.dart';
import 'package:anicel/src/services/composite_effect_paint.dart'
    show resolveCompositeEffectPlan;
import 'package:anicel/src/services/layer_pose_matrix.dart';
import 'package:anicel/src/ui/canvas/subtree_buffer_bounds.dart';
import 'package:anicel/src/ui/text/cel_number_paint.dart' show celNumberExtent;

import '../../helpers/a_chain_planned.dart';
import '../../helpers/placement_reading.dart';

/// 🚨★★★ONE LAW FOR HOW BIG A SUB-TREE'S BUFFER IS (card
/// export-folders-and-rows-at-their-extent): what of it lies within what
/// reads the buffer — the rect each row stands for, under its own
/// placement, a folder's the union of its children's. The editing stack and
/// the camera both ask it (`every_route_composites_a_group_the_same_way`).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const canvas = CanvasSize(width: 100, height: 100);
  const everywhere = Rect.fromLTRB(-1000, -1000, 1000, 1000);

  CompositeNode<_Row> row(Rect extent, {LayerPlacement? placement}) =>
      CompositeLeaf((extent: extent, placement: placement));

  CompositeNode<_Row> folder(
    List<CompositeNode<_Row>> children, {
    List<ResolvedLayerEffect> effects = const [],
  }) => CompositeGroup(
    children: children,
    opacity: 1,
    blendMode: LayerBlendMode.normal,
    effects: effects,
  );

  Rect boundsOf(CompositeNode<_Row> node, {Rect within = everywhere}) =>
      subtreeBufferBounds(
        node,
        within: within,
        extentOf: (row) => row.extent,
        placementOf: (row) => row.placement,
        paper: canvas.canvasRect,
      );

  // subtreeCovered: a row drawn on a part of what it stands for.
  group('where of it what is drawn lies', () {
    const part = Rect.fromLTRB(20, 30, 40, 50);
    const whole = Rect.fromLTRB(0, 0, 100, 100);
    Rect inkOf(CompositeNode<_Row> node, {Rect ink = part}) =>
        subtreeCovered(
          node,
          rowOf: (row) => (
            covered: (stands: row.extent, ink: ink),
            placement: row.placement,
          ),
          paper: canvas.canvasRect,
        ).ink;
    final moved = placedBy(
      TransformPose(center: CanvasPoint(x: 60, y: 50)),
      canvas,
    );
    final blur = [
      ResolvedLayerEffect(kind: EffectKind.blur, values: [6, 0]),
    ];

    test('a row\'s, as it lies, and a folder\'s rows\' together, one of '
        'nothing adding nothing', () {
      expect(inkOf(row(whole)), part);
      expect(
        inkOf(folder([row(whole), row(whole, placement: moved)])),
        const Rect.fromLTRB(20, 30, 50, 50),
      );
      expect(inkOf(folder([row(whole)]), ink: Rect.zero), Rect.zero);
    });

    test('a number written on a row: its letters, as the row lies', () {
      final letters = CelNumberLetters(
        text: '7',
        color: 0xFF000000,
        center: CanvasPoint(x: 80, y: 20),
        scale: CanvasPoint(x: 1, y: 1),
      );
      const on = CompositeLeaf<_Row>((extent: whole, placement: null));
      expect(
        inkOf(
          folder([on, CompositeCelNumber(on: on, letters: letters)]),
        ),
        part.expandToInclude(celNumberExtent(letters)),
      );
    });

    test('past a chain: as far as it paints — and all it stands for where a '
        'step of it may draw there', () {
      expect(inkOf(folder([row(whole)], effects: blur)), part.inflate(6));
      final key = ResolvedLayerEffect(
        kind: EffectKind.colorKey,
        values: [for (final spec in colorKeyParameterSpecs) spec.defaultValue],
      );
      expect(
        inkOf(folder([row(whole)], effects: [key, ...blur])),
        part.inflate(6),
      );
      // A line drawn from what is drawn, and one from the paper's edge past
      // it.
      CompositeNode<_Row> lined({required BlurEdge edge}) => folder(
        [row(whole)],
        effects: [
          ResolvedLayerEffect(
            kind: EffectKind.directionalBlur,
            values: [
              for (final spec in EffectKind.directionalBlur.specs)
                switch (spec.id) {
                  'blurLength' => 9,
                  final id when id == blurEdgeSpec.id => edge.index + 0.0,
                  _ => spec.defaultValue,
                },
            ],
          ),
        ],
      );
      // Nine taps a pixel apart, straight down, and the pixel each reads
      // past.
      expect(
        inkOf(lined(edge: BlurEdge.black)),
        const EdgeInsets.symmetric(horizontal: 1, vertical: 5)
            .inflateRect(part),
      );
      final all = lined(edge: BlurEdge.replicate);
      expect(inkOf(all), boundsOf(all));
    });

    test('what clips and what a matte cuts: its own; made opaque, all of '
        'it', () {
      expect(
        inkOf(
          CompositeClip(
            base: row(whole),
            scope: [row(whole, placement: moved)],
            opacity: 1,
            blendMode: LayerBlendMode.normal,
          ),
        ),
        part,
      );
      expect(inkOf(CompositeOpaque(row(whole))), whole);
      expect(
        inkOf(
          CompositeBackdropBlend(
            backdrop: [row(whole)],
            source: row(whole, placement: moved),
            blendMode: LayerBlendMode.hue,
          ),
        ),
        const Rect.fromLTRB(20, 30, 50, 50),
      );
    });
  });

  test('a row: the rect it stands for, within what reads it', () {
    expect(
      boundsOf(
        row(const Rect.fromLTRB(0, 0, 100, 100)),
        within: const Rect.fromLTRB(10, 20, 50, 60),
      ),
      const Rect.fromLTRB(10, 20, 50, 60),
    );
  });

  test('a placed row: that rect where its placement puts it', () {
    final moved = placedBy(
      TransformPose(center: CanvasPoint(x: 60, y: 50)),
      canvas,
    );

    expect(
      boundsOf(row(const Rect.fromLTRB(0, 0, 100, 100), placement: moved)),
      const Rect.fromLTRB(10, 0, 110, 100),
    );
  });

  test('a folder: the union of its children at every depth, an empty one '
      'adding nothing', () {
    expect(
      boundsOf(
        folder([
          row(const Rect.fromLTRB(20, 20, 30, 30)),
          row(const Rect.fromLTWH(300, 300, 0, 0)),
          folder([row(const Rect.fromLTRB(60, 60, 70, 80))]),
        ]),
      ),
      const Rect.fromLTRB(20, 20, 70, 80),
    );
  });

  test('an adjustment: the union of its scope', () {
    expect(
      boundsOf(
        CompositeAdjustment(
          children: [
            row(const Rect.fromLTRB(20, 20, 30, 30)),
            row(const Rect.fromLTRB(60, 60, 70, 80)),
          ],
          effects: const [],
          mix: 1,
        ),
        within: const Rect.fromLTRB(50, 0, 100, 100),
      ),
      const Rect.fromLTRB(50, 20, 70, 80),
    );
  });

  // a-folders-blur-is-cut-at-the-papers-edge: what holds a blurred folder
  // holds its blur, as it holds a blurred row's.
  group('a chain of its own', () {
    final blur = [
      ResolvedLayerEffect(kind: EffectKind.blur, values: [6, 0]),
    ];
    final reach = resolveCompositeEffectPlan(
      blur,
      paper: canvas.canvasRect,
    ).outsetPixels.left;
    const content = Rect.fromLTRB(20, 20, 70, 80);
    final held = row(content);
    final scopes = <String, CompositeNode<_Row> Function(
      List<CompositeNode<_Row>> children,
      List<ResolvedLayerEffect> effects,
    )>{
      'a folder': (children, effects) => folder(children, effects: effects),
      'an adjustment': (children, effects) =>
          CompositeAdjustment(children: children, effects: effects, mix: 0.5),
    };

    test('premise: the blur reaches past what it blurs', () {
      expect(reach, greaterThan(0));
    });

    for (final MapEntry(key: name, value: scope) in scopes.entries) {
      test('$name stands for its rows and as far as its chain reaches', () {
        expect(boundsOf(scope([held], blur)), content.inflate(reach));
      });

      test('$name in another, or under a blend, is held with its reach', () {
        for (final MapEntry(key: outer, value: around) in scopes.entries) {
          expect(
            boundsOf(around([scope([held], blur)], const [])),
            content.inflate(reach),
            reason: 'in $outer of no chain',
          );
          expect(
            boundsOf(around([scope([held], blur)], blur)),
            content.inflate(2 * reach),
            reason: 'in $outer of a chain of its own',
          );
        }
        expect(
          boundsOf(
            CompositeBackdropBlend(
              backdrop: [scope([held], blur)],
              source: row(const Rect.fromLTRB(40, 40, 50, 50)),
              blendMode: LayerBlendMode.multiply,
            ),
          ),
          content.inflate(reach),
        );
      });

      test('$name that holds nothing stands for nothing', () {
        expect(boundsOf(scope(const [], blur)).isEmpty, isTrue);
        expect(
          boundsOf(folder([scope(const [], blur), held])),
          content,
          reason: 'and adds nothing to what holds it',
        );
      });
    }
  });
}

typedef _Row = ({Rect extent, LayerPlacement? placement});
