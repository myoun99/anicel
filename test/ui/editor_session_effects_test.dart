import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_folder.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/effects_and_fx.dart';
import 'package:anicel/src/ui/timeline/effect_lane_editing.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:anicel/src/models/composite_tree.dart';
import '../helpers/a_folder_made_by_hand.dart';

/// The R6 effect chain through the SESSION — the wiring the timeline host
/// drives: add, edit, undo, and the editing canvas reading it back.
void main() {
  late EditorSessionManager session;

  setUp(() {
    session = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(session.dispose);
  });

  List<ResolvedLayerEffect> stackEffectsOf(
    List<CompositeNode<CanvasStackRow>> nodes,
  ) {
    for (final node in nodes) {
      switch (node) {
        case CompositeLeaf(payload: CanvasActiveLayerRow(:final effects)):
          return effects;
        case CompositeLeaf(payload: final CanvasLayerImageRequest request):
          if (request.effects.isNotEmpty) {
            return request.effects;
          }
        case CompositeLeaf(payload: CanvasNameTagRow()):
          break;
        case CompositeGroup<CanvasStackRow>(:final children):
        case CompositePassing<CanvasStackRow>(:final children):
        case CompositeAdjustment<CanvasStackRow>(:final children):
        case CompositeBackdropBlend<CanvasStackRow>(:final children):
        case CompositeClip<CanvasStackRow>(:final children):
        case CompositeMatte<CanvasStackRow>(:final children):
        case CompositeOpaque<CanvasStackRow>(:final children):
        case CompositeCelNumber<CanvasStackRow>(:final children):
        case CompositeReadsRows<CanvasStackRow>(:final children):
          final inner = stackEffectsOf(children);
          if (inner.isNotEmpty) {
            return inner;
          }
      }
    }
    return const [];
  }

  test('adding an effect is one undo step and changes no pixel yet', () {
    final layerId = session.activeLayer!.id;
    expect(
      effectsOf(session).canAddEffectToActiveLayer(EffectKind.blur),
      isTrue,
    );

    effectsOf(session).addEffectToActiveLayer(EffectKind.blur);
    final effect = session.activeLayer!.effects.single;
    expect(effect.kind, EffectKind.blur);
    expect(
      resolveLayerEffectsAt(
        effects: [effect],
        frameIndex: 0,
        blocks: null,
        worn: null,
      ),
      isEmpty,
      reason: 'a fresh effect is all defaults — nothing to paint',
    );

    session.undo();
    expect(session.activeLayer!.effects, isEmpty);
    session.redo();
    expect(session.activeLayer!.effects.single.id, effect.id);
    expect(session.activeLayer!.id, layerId);
  });

  test('two effects added in a row get distinct ids (the lane address)', () {
    effectsOf(session).addEffectToActiveLayer(EffectKind.blur);
    effectsOf(session).addEffectToActiveLayer(EffectKind.blur);
    final effects = session.activeLayer!.effects;
    expect(effects, hasLength(2));
    expect(effects.first.id, isNot(effects.last.id));
    expect(
      effectLaneId(effects.first.id, 'blurriness'),
      isNot(effectLaneId(effects.last.id, 'blurriness')),
    );
  });

  test('a lane value edit reaches the composite and undoes in one step', () {
    effectsOf(session).addEffectToActiveLayer(EffectKind.blur);
    final layer = session.activeLayer!;
    final laneId = effectLaneId(layer.effects.single.id, 'blurriness');

    final edited = effectsWithLaneValueEdited(
      layer.effects,
      laneId: laneId,
      frameIndex: 0,
      input: '9',
      scaleLinked: false,
    )!;
    effectsOf(session).updateLayerEffects(layer.id, edited, description: 'Set Blurriness');

    // R9 #18: the edit lands as a KEY, and one key resolves to itself at
    // every frame — so the pixels are what the static slot used to give.
    expect(
      session.activeLayer!.effects.single.parameterOf('blurriness').resolveAt(0),
      9,
    );
    expect(
      stackEffectsOf(
        session.editingCanvas.stack.nodes,
      ).single.parameter('blurriness'),
      9,
      reason: 'the editing canvas reads the same resolver the routes do',
    );

    session.undo();
    expect(
      session.activeLayer!.effects.single.parameterOf('blurriness').resolveAt(0),
      0,
    );
    expect(stackEffectsOf(session.editingCanvas.stack.nodes), isEmpty);
  });

  test('the fx switch bypasses the chain on the editing canvas too', () {
    effectsOf(session).addEffectToActiveLayer(EffectKind.blur);
    final layer = session.activeLayer!;
    effectsOf(session).updateLayerEffects(
      layer.id,
      effectsWithLaneValueEdited(
        layer.effects,
        laneId: effectLaneId(layer.effects.single.id, 'blurriness'),
        frameIndex: 0,
        input: '9',
        scaleLinked: false,
      )!,
    );
    expect(stackEffectsOf(session.editingCanvas.stack.nodes), isNotEmpty);

    effectsOf(session).toggleLayerFx(layer.id);
    expect(
      stackEffectsOf(session.editingCanvas.stack.nodes),
      isEmpty,
      reason: 'the fx switch is one switch for every kind of FX',
    );
  });

  test('removing an effect drops its keys, and undo brings both back', () {
    effectsOf(session).addEffectToActiveLayer(EffectKind.hueSaturation);
    final layer = session.activeLayer!;
    final effectId = layer.effects.single.id;
    effectsOf(session).updateLayerEffects(
      layer.id,
      effectsWithLaneKeyToggled(
        effectsWithLaneValueEdited(
          layer.effects,
          laneId: effectLaneId(effectId, 'hue'),
          frameIndex: 0,
          input: '40',
          scaleLinked: false,
        )!,
        laneId: effectLaneId(effectId, 'hue'),
        frameIndex: 3,
      )!,
    );
    expect(
      session.activeLayer!.effects.single.parameterOf('hue').isAnimated,
      isTrue,
    );

    // ↩️F-87 (유저 2026-09-12): the fx menu's remove entry is gone — an effect
    // is removed by a RANGE over its header and the one Delete.
    session.updateLaneRangeSelectionDrag(
      layerId: layer.id,
      laneId: effectGroupLaneId(effectId),
      anchorIndex: 0,
      headIndex: 3,
      spanLaneIds: const [],
    );
    session.deleteSelectionSubject(cutsAreThisPanels: false);
    expect(session.activeLayer!.effects, isEmpty);
    session.undo();
    final restored = session.activeLayer!.effects.single;
    expect(restored.parameterOf('hue').track.keyAt(3), isNotNull);
    // R9 #18: the value edit is a key at frame 0, not the static slot.
    expect(restored.parameterOf('hue').track.keyAt(0)!.value, 40);
  });

  test('an ATTACH row with no cel yet still previews the BASE\'s effects', () {
    // The fallback node (active row, nothing exposed) has to resolve its
    // chain the way the composite entry does — from the FX CARRIER. Reading
    // the row's own would leave the live surface unfiltered until the first
    // cel exists, then snap to filtered.
    effectsOf(session).addEffectToActiveLayer(EffectKind.blur);
    final base = session.activeLayer!;
    effectsOf(session).updateLayerEffects(
      base.id,
      effectsWithLaneValueEdited(
        base.effects,
        laneId: effectLaneId(base.effects.single.id, 'blurriness'),
        frameIndex: 0,
        input: '9',
        scaleLinked: false,
      )!,
    );
    session.folders.addAttachedLayer(AttachedPlacement.above);
    final attached = session.activeLayer!;
    expect(attached.attachedToLayerId, base.id);
    expect(attached.effects, isEmpty, reason: 'the chain lives on the base');

    // Specifically the ACTIVE node — the live surface the next stroke
    // lands in — not just "some node in the stack carries effects".
    List<ResolvedLayerEffect> activeNodeEffects() {
      for (final node in session.editingCanvas.stack.nodes) {
        if (node case CompositeLeaf(payload: final CanvasActiveLayerRow row)) {
          return row.effects;
        }
      }
      fail('the attach row with no cel must still get an active node');
    }

    expect(activeNodeEffects().single.parameter('blurriness'), 9);
    // …and the BASE's fx switch is what bypasses it.
    effectsOf(session).toggleLayerFx(base.id);
    expect(activeNodeEffects(), isEmpty);
  });

  test('the CAMERA row takes no effect chain', () {
    final camera = session.requireActiveCut.layers.firstWhere(
      (layer) => layer.kind == LayerKind.camera,
    );
    session.selectLayer(camera.id);
    expect(
      effectsOf(session).canAddEffectToActiveLayer(EffectKind.blur),
      isFalse,
    );
    effectsOf(session).addEffectToActiveLayer(EffectKind.blur);
    expect(
      session.requireActiveCut.layers
          .firstWhere((layer) => layer.id == camera.id)
          .effects,
      isEmpty,
    );
  });

  // I-65: the letters print the row's drawing's number, so only a row whose
  // drawings carry one takes a cel number — a folder takes a blur, not a
  // number.
  test('a CEL NUMBER goes on a row whose drawings are numbered, and on no '
      'other', () {
    final drawing = session.activeLayer!;
    expect(drawing.kind.numbersItsDrawings, isTrue, reason: 'fixture');
    expect(
      effectsOf(session).canAddEffectToActiveLayer(EffectKind.celNumber),
      isTrue,
    );
    effectsOf(session).addEffectToActiveLayer(EffectKind.celNumber);
    expect(
      session.activeLayer!.effects.map((effect) => effect.kind),
      [EffectKind.celNumber],
    );

    groupTheActiveRowIntoAFolder(session);
    final folder = session.requireActiveCut.layers.folderLayers.single;
    session.selectLayer(folder.id);
    expect(
      effectsOf(session).canAddEffectToActiveLayer(EffectKind.blur),
      isTrue,
      reason: 'fixture: the folder takes a chain',
    );
    expect(
      effectsOf(session).canAddEffectToActiveLayer(EffectKind.celNumber),
      isFalse,
    );
    effectsOf(session).addEffectToActiveLayer(EffectKind.celNumber);
    expect(
      session.requireActiveCut.layers.folderLayers.single.effects,
      isEmpty,
    );
  });

  group('the adjustment layer (R6b)', () {
    /// The adjustment scope node in the editing stack, or null.
    CompositeAdjustment<CanvasStackRow>? scopeIn(
      List<CompositeNode<CanvasStackRow>> nodes,
    ) {
      for (final node in nodes) {
        if (node is CompositeAdjustment<CanvasStackRow>) {
          return node;
        }
        if (node is CompositeGroup<CanvasStackRow>) {
          final inner = scopeIn(node.children);
          if (inner != null) {
            return inner;
          }
        }
      }
      return null;
    }

    test('Add Layer creates one, named FX1, above the active row', () {
      final base = session.activeLayer!;
      session.layerStack.addLayerOfKind(LayerKind.adjustment);
      final created = session.activeLayer!;
      expect(created.kind, LayerKind.adjustment);
      expect(created.name, 'FX1');
      expect(created.effects, isEmpty);
      expect(created.frames, isEmpty);
      final layers = session.requireActiveCut.layers;
      expect(
        layers.indexWhere((layer) => layer.id == created.id),
        greaterThan(layers.indexWhere((layer) => layer.id == base.id)),
        reason: 'above the active row — which is what puts it in front',
      );
      session.undo();
      expect(
        session.requireActiveCut.layers.any(
          (layer) => layer.kind == LayerKind.adjustment,
        ),
        isFalse,
      );
    });

    test('an EMPTY adjustment filters nothing; adding an effect does', () {
      // A default cut's rows start on a BLANK exposure, so give the row
      // below the adjustment an actual cel — a scope with nothing in it is
      // correctly no scope at all.
      session.createDrawingAtCurrentFrame();
      session.layerStack.addLayerOfKind(LayerKind.adjustment);
      expect(scopeIn(session.editingCanvas.stack.nodes), isNull);

      effectsOf(session).addEffectToActiveLayer(EffectKind.brightnessContrast);
      final row = session.activeLayer!;
      effectsOf(session).updateLayerEffects(
        row.id,
        effectsWithLaneValueEdited(
          row.effects,
          laneId: effectLaneId(row.effects.single.id, 'brightness'),
          frameIndex: 0,
          input: '30',
          scaleLinked: false,
        )!,
      );

      final scope = scopeIn(session.editingCanvas.stack.nodes);
      expect(scope, isNotNull);
      expect(scope!.effects.single.parameter('brightness'), 30);
      expect(scope.mix, 1);
      expect(
        scope.children,
        isNotEmpty,
        reason: 'the rows below it are what it filters',
      );
    });

    test('it takes effects but no transform lanes', () {
      session.layerStack.addLayerOfKind(LayerKind.adjustment);
      final row = session.activeLayer!;
      expect(
        effectsOf(session).canAddEffectToActiveLayer(EffectKind.blur),
        isTrue,
      );
      expect(row.kind.hasLayerTransform, isFalse);
      // …and the coordinator refuses a transform outright — writing one is
      // a programming error, not a silently ignored edit.
      expect(
        () => session.laneVerbs.updateLayerTransformTrack(
          row.id,
          TransformTrack.empty(),
        ),
        throwsStateError,
      );
    });

    test('it joins the stack without splitting an attach group', () {
      // A new row lands PAST the whole attach group (R26 #36) — otherwise
      // attachedGroupEndIndex shrinks and link-duplicate/독립시키기/폴더
      // 생성 all operate on a truncated slice, losing the attach row.
      final base = session.activeLayer!;
      session.folders.addAttachedLayer(AttachedPlacement.above);
      session.selectLayer(base.id);
      session.layerStack.addLayerOfKind(LayerKind.adjustment);

      final layers = session.requireActiveCut.layers;
      final baseIndex = layers.indexWhere((layer) => layer.id == base.id);
      final attachIndex = layers.indexWhere(
        (layer) => layer.attachedToLayerId == base.id,
      );
      final fxIndex = layers.indexWhere(
        (layer) => layer.kind == LayerKind.adjustment,
      );
      expect(attachIndex, baseIndex + 1, reason: 'the group stayed together');
      expect(fxIndex, greaterThan(attachIndex));
    });

    test('it INHERITS the active row\'s folder, so it filters something', () {
      // A row inserted into a folder's contiguous run without belonging to
      // it breaks the folder invariant AND (for this kind) composites in a
      // scope with nothing in it — a silent no-op of the whole feature.
      session.createDrawingAtCurrentFrame();
      final member = session.activeLayer!;
      groupTheActiveRowIntoAFolder(session);
      session.selectLayer(member.id);
      session.layerStack.addLayerOfKind(LayerKind.adjustment);

      final row = session.activeLayer!;
      expect(row.kind, LayerKind.adjustment);
      expect(row.folderId, isNotNull);
      expect(row.folderId, member.folderId ?? row.folderId);
      expect(
        folderStructureProblem(session.requireActiveCut.layers),
        isNull,
        reason: 'the folder still sits directly above its member run',
      );

      effectsOf(session).addEffectToActiveLayer(EffectKind.brightnessContrast);
      final withValue = session.activeLayer!;
      effectsOf(session).updateLayerEffects(
        withValue.id,
        effectsWithLaneValueEdited(
          withValue.effects,
          laneId: effectLaneId(withValue.effects.single.id, 'brightness'),
          frameIndex: 0,
          input: '30',
          scaleLinked: false,
        )!,
      );
      expect(
        scopeIn(session.editingCanvas.stack.nodes),
        isNotNull,
        reason: 'inside the folder it must still find the member below it',
      );
    });

    test('the row survives a save/load round trip as an adjustment', () {
      session.layerStack.addLayerOfKind(LayerKind.adjustment);
      effectsOf(session).addEffectToActiveLayer(EffectKind.blur);
      final row = session.activeLayer!;

      final reloaded = EditorSessionManager(
        initialProject: Project.fromJson(
          session.repository.requireProject().toJson(),
        ),
      );
      addTearDown(reloaded.dispose);
      final restored = reloaded.requireActiveCut.layers.firstWhere(
        (layer) => layer.id == row.id,
      );
      expect(restored.kind, LayerKind.adjustment);
      expect(restored.effects.single.kind, EffectKind.blur);
    });
  });

  test('a lane RANGE move shifts effect keys as one rigid group', () {
    effectsOf(session).addEffectToActiveLayer(EffectKind.blur);
    final layer = session.activeLayer!;
    final effectId = layer.effects.single.id;
    final laneId = effectLaneId(effectId, 'blurriness');
    var effects = layer.effects;
    for (final frame in [2, 3]) {
      effects = effectsWithLaneKeyToggled(
        effects,
        laneId: laneId,
        frameIndex: frame,
      )!;
    }
    effectsOf(session).updateLayerEffects(layer.id, effects);

    session.updateLaneRangeSelectionDrag(
      layerId: layer.id,
      laneId: laneId,
      anchorIndex: 2,
      headIndex: 3,
      spanLaneIds: const [],
    );
    expect(session.laneMove.beginLaneRangeMoveDrag(), isTrue);
    session.laneMove.updateLaneRangeMoveDrag(frameDelta: 5);
    session.laneMove.endLaneRangeMoveDrag();

    expect(
      session.activeLayer!.effects.single
          .parameterOf('blurriness')
          .track
          .keys
          .keys
          .toList(),
      [7, 8],
    );
    session.undo();
    expect(
      session.activeLayer!.effects.single
          .parameterOf('blurriness')
          .track
          .keys
          .keys
          .toList(),
      [2, 3],
    );
  });

  test('saving and reloading the project keeps the chain identical', () {
    effectsOf(session).addEffectToActiveLayer(EffectKind.brightnessContrast);
    final layer = session.activeLayer!;
    effectsOf(session).updateLayerEffects(
      layer.id,
      effectsWithLaneValueEdited(
        layer.effects,
        laneId: effectLaneId(layer.effects.single.id, 'brightness'),
        frameIndex: 0,
        input: '25',
        scaleLinked: false,
      )!,
    );
    final before = session.activeLayer!.effects;

    final json = session.repository.requireProject().toJson();
    final reloaded = EditorSessionManager(
      initialProject: Project.fromJson(json),
    );
    addTearDown(reloaded.dispose);
    expect(
      reloaded.requireActiveCut.layers
          .firstWhere((candidate) => candidate.id == layer.id)
          .effects,
      before,
    );
  });

  test('🚨the effect header\'s eyeball switches the effect off and back as one '
      'undo, read off the row the project holds (F-102)', () {
    effectsOf(session).addEffectToActiveLayer(EffectKind.blur);
    final layerId = session.activeLayer!.id;
    final effect = session.activeLayer!.effects.single;
    expect(effect.enabled, isTrue, reason: 'fixture premise: a fresh effect');

    session.laneVerbs.toggleLaneEffectEnabled(
      layerId,
      effect.id,
      description: 'Toggle Blur',
    );
    expect(session.activeLayer!.effects.single.enabled, isFalse);

    session.undo();
    expect(session.activeLayer!.effects.single.enabled, isTrue);
  });
}

/// The collaborator that owns the laws above, under its OWN name.
///
/// 🚨`tool/mutation_run.dart` picks the tests that will witness a mutation by
/// asking which tests IMPORT the file. Round 8 carved ~50 collaborators out of
/// `EditorSessionManager` and every pin still arrived through the session, so
/// 63 of the 71 files under `lib/src/ui/session/` reported UNNAMED and the
/// campaign skipped exactly the code that round wrote. ⛔Widening the runner to
/// transitive reachability was tried and reverted (one small file drew 390
/// namers); a collaborator that holds a law gets a test that names it instead.
EffectsAndFx effectsOf(EditorSessionManager session) => session.effectsAndFx;
