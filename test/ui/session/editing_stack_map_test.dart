import 'dart:collection' show SplayTreeMap;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_layer_resolve.dart'
    show isSyncedAttachedLayer;
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_blend_mode.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/editing_stack_map.dart';

/// THE ROW YOU ARE DRAWING ON COMPOSITES LIKE EVERY OTHER ROW.
///
/// [EditingStackMap] turns the shared composite tree into the editing
/// canvas's stack, and the ACTIVE row is the one leaf it builds by hand
/// instead of forwarding — which is exactly where fields go missing. Two
/// have already: the blend mode ("five fields arrived and four were
/// forwarded", so standing on a multiply row silently made it normal on
/// the editing canvas only) and the CPU-side source effects (#1280 — the
/// keyed colour came back the moment you stood on the row and went again
/// when you stepped off).
///
/// 🚨Built HERE, by its own name, rather than through
/// `session.editingCanvas.stack`. `tool/mutation_run.dart` chooses the
/// tests that will witness a mutation by asking which tests IMPORT the
/// file, and this collaborator was imported by none of them.
void main() {
  /// An effect of [kind] with one parameter moved off its default —
  /// `LayerEffect.defaults` alone resolves to nothing (`isNoOp`), which is
  /// the promise "adding an effect changes nothing until you touch a
  /// value" and would leave the chain empty here.
  LayerEffect effect(EffectKind kind, String parameterId, double value) =>
      LayerEffect(
        id: EffectId('fx-$parameterId'),
        kind: kind,
        parameters: {parameterId: EffectParameter(value: value)},
      );

  /// A session standing on an animation row that has one cel at frame 0,
  /// an ADD blend, and a colour key (a CPU/source-pixel effect).
  ///
  /// ↩️The blend was multiply — the one that went missing — until every
  /// advanced blend went over its backdrop in the shader (a-blurred-folder-
  /// cut-by-the-view-moves-on-vulkan): a row in one paints normal as the
  /// source of a blend node, and the node carries the blend. ↩️Add was a
  /// blend the row carried itself, until it went the same way
  /// (brush-fidelity Q3).
  EditorSessionManager sessionOnADressedRow() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame();
    s.layerSwitches.setLayerBlendMode(
      s.activeLayer!.id,
      LayerBlendMode.add,
    );
    s.effectsAndFx.updateLayerEffects(s.activeLayer!.id, [
      effect(EffectKind.colorKey, 'effectOpacity', 100),
    ]);
    return s;
  }

  /// The stack [EditingStackMap] makes of the active cut at frame 0, with
  /// the active row arriving as a stored-pixel entry (`liveLayerId: null`)
  /// — the branch the canvas takes for a row that already has a cel here.
  (EditingStackMap, List<CompositeNode<CanvasStackRow>>) stackOf(
    EditorSessionManager s,
  ) {
    final cut = s.activeCutOrNull!;
    final map = EditingStackMap(
      opacityVerbs: s.opacityVerbs,
      project: s,
      cut: cut,
      stackCut: cut,
      frameIndex: 0,
      activeLayerId: s.activeLayerId,
      movieLaidAt: s.movieCels.laidAt,
      binding: null,
    );
    return (
      map,
      map.mapTree(resolveCutFrameCompositeTree(cut: cut, frameIndex: 0)),
    );
  }

  /// Every row the stack draws, every node walked through.
  List<CanvasStackRow> rowsIn(List<CompositeNode<CanvasStackRow>> nodes) => [
    for (final node in nodes)
      if (node is CompositeLeaf<CanvasStackRow>)
        node.payload
      else
        ...rowsIn(node.children),
  ];

  CanvasActiveLayerRow activeRowIn(List<CompositeNode<CanvasStackRow>> nodes) =>
      rowsIn(nodes).whereType<CanvasActiveLayerRow>().last;

  test('the active row keeps the blend it composites with — the SAME field '
      'its cached twin carries', () {
    final s = sessionOnADressedRow();
    final (_, nodes) = stackOf(s);

    expect(
      nodes.whereType<CompositeBackdropBlend<CanvasStackRow>>().single.blendMode,
      LayerBlendMode.add,
      reason:
          'being the row you are drawing on is not a reason to '
          'composite differently — this arm dropped the field once and a '
          'multiply row read as normal on the editing canvas alone',
    );
    expect(activeRowIn(nodes).blendMode, LayerBlendMode.normal);
  });

  test('the active row names the SAME cel the image branch would have asked '
      'for', () {
    final s = sessionOnADressedRow();
    final cut = s.activeCutOrNull!;
    final (_, nodes) = stackOf(s);

    expect(
      activeRowIn(nodes).frameKey,
      s.brushFrameKeyForCut(
        cut,
        s.activeLayerId!,
        PictureId.first(s.selectedFrame!.id),
      ),
      reason:
          'the build in which this cel leaves the active slot, the stack '
          'composes ITS image on the spot — a different key would compose '
          'someone else\'s and leave this row blank for a frame. (🪦Until '
          '2026-09-17 the same key served the opposite direction, the '
          'first-activation stand-in.)',
    );
  });

  test('a row you are NOT drawing on asks for its OWN cel', () {
    // 🧪Pinned when the audit's eighteenth family (2026-09-28) moved the
    // brush key onto the project role: a mutant that keyed the image
    // branch with another row's id survived every suite — only the active
    // arm's key was measured.
    final s = sessionOnADressedRow();
    final drawn = s.activeLayer!;
    final cel = s.selectedFrame!.id;
    s.layerStack.addLayer();
    expect(s.activeLayerId, isNot(drawn.id), reason: '⛔premise');
    final cut = s.activeCutOrNull!;
    final (_, nodes) = stackOf(s);

    expect(
      rowsIn(nodes).whereType<CanvasLayerImageRequest>().map((r) => r.frameKey),
      contains(s.brushFrameKeyForCut(cut, drawn.id, PictureId.first(cel))),
    );
  });

  test('the active row\'s CPU half is carried out with it — #1280', () {
    final s = sessionOnADressedRow();
    final (map, _) = stackOf(s);

    expect(
      map.activeSourceEffects.map((effect) => effect.kind),
      [EffectKind.colorKey],
      reason:
          'the row you are DRAWING on is painted tile by tile by the '
          'brush panel\'s own painter, which never applies the colour '
          'keys — without this the keyed colour comes back when you stand '
          'on the row and goes when you step off',
    );
  });

  test('a PAINT-side effect is not carried out as a source one', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame();
    s.effectsAndFx.updateLayerEffects(s.activeLayer!.id, [
      effect(EffectKind.blur, 'blurriness', 8),
    ]);
    final (map, _) = stackOf(s);

    expect(
      map.activeSourceEffects,
      isEmpty,
      reason:
          'a blur folds into an ImageFilter — the split is the law, '
          'not "the chain is non-empty"',
    );
  });

  test('where the row drawn on shows nothing yet, it carries out its '
      'LEADING keys too — what follows them is a step of the chain', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.selectFrameIndex(0);
    s.effectsAndFx.updateLayerEffects(s.activeLayer!.id, [
      effect(EffectKind.colorKey, 'effectOpacity', 100),
      effect(EffectKind.blur, 'blurriness', 8),
    ]);
    final cut = s.activeCutOrNull!;
    final map = EditingStackMap(
      opacityVerbs: s.opacityVerbs,
      project: s,
      cut: cut,
      stackCut: cut,
      frameIndex: 0,
      activeLayerId: s.activeLayerId,
      movieLaidAt: s.movieCels.laidAt,
      binding: null,
    );

    final nodes = map.mapTree(
      resolveCutFrameCompositeTree(
        cut: cut,
        frameIndex: 0,
        liveLayerId: s.activeLayerId,
      ),
    );

    expect(
      rowsIn(nodes).whereType<CanvasActiveLayerRow>(),
      isNotEmpty,
      reason: '⛔fixture: the row stands in the stack with no cel',
    );
    expect(
      map.activeSourceEffects.map((effect) => effect.kind),
      [EffectKind.colorKey],
      reason:
          'a float pasted where the row shows nothing asks the same keys '
          'as one over its cel — the run the chain opens with',
    );
  });

  group('a drag that moves the brush\'s cel (canvas-follows-block-moves)', () {
    /// The stack of [shown] — the cut as a drag shows it — over [s]'s
    /// committed cut, with the active row placed as the canvas places it.
    (EditingStackMap, List<CompositeNode<CanvasStackRow>>) dragged(
      EditorSessionManager s,
      Cut shown, {
      int frameIndex = 0,
    }) {
      final map = EditingStackMap(
        opacityVerbs: s.opacityVerbs,
        project: s,
        cut: s.activeCutOrNull!,
        stackCut: shown,
        frameIndex: frameIndex,
        activeLayerId: s.activeLayerId,
        movieLaidAt: s.movieCels.laidAt,
        binding: null,
      );
      return (
        map,
        map.mapTree(
          resolveCutFrameCompositeTree(
            cut: shown,
            frameIndex: frameIndex,
            liveLayerId: s.activeLayerId,
          ),
        ),
      );
    }

    /// The active row of [s] with its timeline replaced by [timeline].
    Cut withActiveTimeline(
      EditorSessionManager s,
      Map<int, TimelineExposure> timeline,
    ) {
      final cut = s.activeCutOrNull!;
      return cut.copyWith(
        layers: [
          for (final layer in cut.layers)
            if (layer.id == s.activeLayerId)
              layer.copyWith(timeline: SplayTreeMap.of(timeline))
            else
              layer,
        ],
      );
    }

    test('another cel under the playhead composites as an IMAGE, and the '
        'row still carries out its opacity and its keys', () {
      final s = sessionOnADressedRow();
      s.opacityVerbs.setLayerOpacity(layerId: s.activeLayer!.id, opacity: 0.5);
      final held = s.selectedFrame!.id;
      s.selectFrameIndex(2);
      s.createDrawingAtCurrentFrame();
      final other = s.selectedFrame!.id;
      s.selectFrameIndex(0);
      expect(s.selectedFrame!.id, held, reason: '⛔premise');

      final (map, nodes) = dragged(
        s,
        withActiveTimeline(s, {
          0: TimelineExposure.drawing(other, length: 1),
        }),
      );

      expect(rowsIn(nodes).whereType<CanvasActiveLayerRow>(), isEmpty);
      expect(
        rowsIn(nodes).whereType<CanvasLayerImageRequest>().map(
          (r) => r.frameKey,
        ),
        contains(
          s.brushFrameKeyForCut(
            s.activeCutOrNull!,
            s.activeLayerId!,
            PictureId.first(other),
          ),
        ),
      );
      expect(map.activeLayerOpacity, closeTo(0.5, 1e-9));
      expect(
        map.activeSourceEffects.map((effect) => effect.kind),
        [EffectKind.colorKey],
      );
    });

    test('the brush\'s own cel stays LIVE, wherever else the row moved', () {
      final s = sessionOnADressedRow();
      final held = s.selectedFrame!.id;

      final (_, nodes) = dragged(
        s,
        withActiveTimeline(s, {
          0: TimelineExposure.drawing(held, length: 3),
        }),
      );

      expect(activeRowIn(nodes).frameKey!.pictureId.cel, held);
    });

    test('nothing under the playhead draws NOTHING while the brush holds a '
        'cel — and the row still carries out its opacity', () {
      final s = sessionOnADressedRow();
      s.opacityVerbs.setLayerOpacity(layerId: s.activeLayer!.id, opacity: 0.5);
      final held = s.selectedFrame!.id;

      final (map, nodes) = dragged(
        s,
        withActiveTimeline(s, {
          4: TimelineExposure.drawing(held, length: 1),
        }),
      );

      expect(
        rowsIn(nodes).where(
          (row) =>
              row is CanvasActiveLayerRow ||
              (row is CanvasLayerImageRequest &&
                  row.frameKey.layerId == s.activeLayerId),
        ),
        isEmpty,
      );
      expect(map.activeLayerOpacity, closeTo(0.5, 1e-9));
    });

    test('a SYNCED attach row stands LIVE on its mirror cel — the cel the '
        'brush holds is read through the base, as the plan reads it', () {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      s.selectFrameIndex(0);
      s.createDrawingAtCurrentFrame();
      s.folders.addAttachedLayer(AttachedPlacement.above);
      expect(isSyncedAttachedLayer(s.activeLayer!), isTrue, reason: '⛔premise');
      final mirror = s.selectedFrame!.id;

      expect(
        rowsIn(
          s.editingCanvas.stack.nodes,
        ).whereType<CanvasActiveLayerRow>().single.frameKey!.pictureId.cel,
        mirror,
      );
    });

    test('with no cel held, nothing under the playhead is the EMPTY live row '
        '— where the first stroke lands', () {
      final s = sessionOnADressedRow();
      s.selectFrameIndex(1);
      expect(s.selectedFrame, isNull, reason: '⛔premise');

      final (_, nodes) = dragged(s, s.activeCutOrNull!, frameIndex: 1);

      expect(activeRowIn(nodes).frameKey, isNull);
    });
  });

  test('the active row carries its display opacity out with it', () {
    final s = sessionOnADressedRow();
    s.opacityVerbs.setLayerOpacity(layerId: s.activeLayer!.id, opacity: 0.25);
    final (map, _) = stackOf(s);

    expect(
      map.activeLayerOpacity,
      closeTo(0.25, 1e-9),
      reason:
          'the brush panel\'s own painter draws this row and reads '
          'THIS number — the walk is where the chain is already resolved, '
          'so asking a second time somewhere else is how the panel and '
          'the stack come to disagree',
    );
  });

  group('🗣️I-132-Q32 b: every row it hands on carries its plugin\'s run', () {
    /// What a binding made of a chain at [frameIndex]: one key that says
    /// the frame it was bound at.
    ResolvedLayerEffect boundAt(int frameIndex) => ResolvedLayerEffect(
      kind: EffectKind.colorKey,
      values: [frameIndex.toDouble(), 0, 0, 100],
    );
    List<ResolvedLayerEffect> marking(
      List<ResolvedLayerEffect> effects, {
      required Cut cut,
      required int frameIndex,
    }) => [boundAt(frameIndex)];

    EditingStackMap mapOf(EditorSessionManager s) => EditingStackMap(
      opacityVerbs: s.opacityVerbs,
      project: s,
      cut: s.activeCutOrNull!,
      stackCut: s.activeCutOrNull!,
      frameIndex: 0,
      activeLayerId: s.activeLayerId,
      movieLaidAt: s.movieCels.laidAt,
      binding: marking,
    );

    test('the row drawn on where it shows nothing yet — what its first '
        'stroke is shown through', () {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      s.selectFrameIndex(0);
      final map = mapOf(s);

      final nodes = map.mapTree(
        resolveCutFrameCompositeTree(
          cut: s.activeCutOrNull!,
          frameIndex: 0,
          liveLayerId: s.activeLayerId,
        ),
      );

      expect(
        rowsIn(nodes).whereType<CanvasActiveLayerRow>(),
        isNotEmpty,
        reason: '⛔fixture: the row stands in the stack with no cel',
      );
      expect(activeRowIn(nodes).effects, [boundAt(0)]);
      expect(map.activeSourceEffects, [boundAt(0)]);
    });

    test('an onion ghost, at its own frame', () {
      final s = sessionOnADressedRow();
      final row = s.activeLayer!;
      final map = mapOf(s);

      final nodes = map.mapTree(
        resolveCutFrameCompositeTree(
          cut: s.activeCutOrNull!,
          frameIndex: 0,
          ghostsOf: (of) => [
            if (of.id == row.id)
              CutFrameCompositeGhost(
                layer: of,
                frameId: s.selectedFrame!.id,
                frameIndex: 3,
                opacity: 0.4,
              ),
          ],
        ),
      );

      expect(
        rowsIn(nodes).whereType<CanvasGhostImageRequest>().single.effects,
        [boundAt(3)],
      );
    });

    test('a folder\'s chain and an adjustment\'s (🗣️I-132-Q34 a 「어디에 걸어도 '
        '돌고」)', () {
      final s = sessionOnADressedRow();
      final blur = [ResolvedLayerEffect(kind: EffectKind.blur, values: [3])];
      final nodes = mapOf(s).mapTree([
        CompositeAdjustment(
          children: [
            CompositeGroup(
              children: resolveCutFrameCompositeTree(
                cut: s.activeCutOrNull!,
                frameIndex: 0,
              ),
              opacity: 1,
              blendMode: LayerBlendMode.normal,
              effects: blur,
            ),
          ],
          effects: blur,
          mix: 1,
        ),
      ]);

      final adjustment = nodes.single as CompositeAdjustment<CanvasStackRow>;
      expect(adjustment.effects, [boundAt(0)]);
      expect(
        (adjustment.children.single as CompositeGroup<CanvasStackRow>).effects,
        [boundAt(0)],
      );
    });
  });
}
