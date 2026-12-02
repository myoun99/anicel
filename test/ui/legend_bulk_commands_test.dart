import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/layer_section_defaults.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/layer_marks.dart';
import 'package:anicel/src/ui/session/layer_switch_verbs.dart';
import 'package:anicel/src/ui/session/opacity_verbs.dart';
import 'package:anicel/src/ui/session/standing.dart';
import 'package:anicel/src/ui/session/visibility_solo.dart';
import 'package:anicel/src/ui/timeline/timeline_row_filter.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

/// The rail legend's bulk commands (R-toolbar round): project-state sweeps
/// (sheet/mark/clip) land as ONE undo entry; the view-ish sweeps
/// (eye/mute/fx/opacity) mirror their per-row toggles.
/// The two collaborators these bulk verbs act through — named so
/// `tool/mutation_run.dart` has a suite to run for each of them.
VisibilitySolo visibilitySoloOf(EditorSessionManager session) =>
    session.visibilitySolo;

Standing standingOf(EditorSessionManager session) => session.standing;

void main() {
  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  // 🚨THE THREE COLLABORATORS THESE SWEEPS LIVE IN, HELD BY THEIR OWN
  // TYPES (2026-09-08). `tool/mutation_run.dart` picks a file's witnesses
  // by which tests IMPORT it, so a collaborator only ever spelled
  // `s.layerSwitches` / `s.layerMarks` / `s.opacityVerbs` is one the
  // campaign reports UNNAMED and never runs a mutant against — every
  // 「one press, ONE undo entry」 law below lives in those three files and
  // they had no witness the campaign could see.
  LayerSwitchVerbs switches(EditorSessionManager s) => s.layerSwitches;
  LayerMarks marks(EditorSessionManager s) => s.layerMarks;
  OpacityVerbs opacity(EditorSessionManager s) => s.opacityVerbs;

  /// The rows the bulk eyes answer for — not the camera, whose eye is the
  /// camera view (F-363-Q2).
  Iterable<Layer> eyeRows(EditorSessionManager s) =>
      s.layers.where((layer) => layer.kind.hasPictureEye);

  /// Whether every row of [cut] with a picture eye shows — the eyes it had
  /// before any solo.
  bool allEyesOn(EditorSessionManager s, CutId cut) => s
      .cutById(cut)!
      .layers
      .where((layer) => layer.kind.hasPictureEye)
      .every((layer) => layer.isVisible);

  test('setAllLayersOnTimesheet flips every cut-owned layer in ONE undo', () {
    final s = session();
    final before = [
      for (final layer in s.requireActiveCut.layers) layer.onTimesheet,
    ];
    expect(before, contains(true), reason: 'fixture has sheet-on layers');

    switches(s).setAllLayersOnTimesheet(false);
    expect(
      s.requireActiveCut.layers.every((layer) => !layer.onTimesheet),
      isTrue,
    );

    s.undo();
    expect([
      for (final layer in s.requireActiveCut.layers) layer.onTimesheet,
    ], before);
  });

  test('D31: the sheet sweep reaches the track TRANSITION row — its flag '
      'gates a printed column now, so "remove all" must silence it too', () {
    final s = session();
    expect(
      s.activeTrack.transitionLayer.onTimesheet,
      isTrue,
      reason: 'fixture default: the flag starts on',
    );

    switches(s).setAllLayersOnTimesheet(false);
    expect(s.activeTrack.transitionLayer.onTimesheet, isFalse);

    switches(s).setAllLayersOnTimesheet(true);
    expect(s.activeTrack.transitionLayer.onTimesheet, isTrue);

    // Still ONE undo per sweep.
    s.undo();
    expect(s.activeTrack.transitionLayer.onTimesheet, isFalse);
  });

  test('flag commands reach track-owned SE rows (R3 #11: mark/sheet used '
      'to dead-end in the cut-scoped lookup)', () {
    final s = session();
    final seLayer = s.activeTrack.seLayers.first;
    expect(seLayer.mark, LayerMark.none);

    marks(s).setLayerMark(seLayer.id, const LayerMark(process: LayerProcess.layout));
    expect(
      s.layers.firstWhere((layer) => layer.id == seLayer.id).mark,
      const LayerMark(process: LayerProcess.layout),
    );
    s.undo();
    expect(
      s.layers.firstWhere((layer) => layer.id == seLayer.id).mark,
      LayerMark.none,
    );

    final sheetBefore = seLayer.onTimesheet;
    switches(s).toggleLayerTimesheet(seLayer.id);
    expect(
      s.layers.firstWhere((layer) => layer.id == seLayer.id).onTimesheet,
      !sheetBefore,
    );
  });

  test('the sheet sweep leaves ATTACH rows alone — they ride their base, '
      'and the sweep has skipped them since the R-toolbar round (#508)', () {
    final s = session();
    s.folders.addAttachedLayer(AttachedPlacement.above);
    final attachId = s.layers
        .firstWhere((layer) => layer.attachedToLayerId != null)
        .id;
    final before = switches(s).isLayerOnTimesheet(attachId);

    switches(s).setAllLayersOnTimesheet(!before);
    expect(switches(s).isLayerOnTimesheet(attachId), before);
  });

  test('the clip flag flips per row and the sweep clears every '
      'one of them in ONE undo (R20-C2)', () {
    final s = session();
    final drawing = s.requireActiveCut.layers
        .firstWhere((layer) => layer.kind == LayerKind.animation)
        .id;
    expect(
      s.layers.firstWhere((layer) => layer.id == drawing).clipsToBelow,
      isFalse,
      reason: 'fixture default: nothing clips',
    );

    switches(s).toggleLayerClip(drawing);
    expect(
      s.layers.firstWhere((layer) => layer.id == drawing).clipsToBelow,
      isTrue,
    );

    switches(s).clearAllClips();
    expect(s.layers.every((layer) => !layer.clipsToBelow), isTrue);
    s.undo();
    expect(
      s.layers.firstWhere((layer) => layer.id == drawing).clipsToBelow,
      isTrue,
      reason: 'the sweep is one entry',
    );
  });

  test('the three row flags read LIVE — the value the press just set, not '
      'the one a captured Layer carries', () {
    // 🚨The rail's bulk-drag depends on this: the button under the finger
    // fires on the DOWN and the sweep spreads what THAT set.
    final s = session();
    final drawing = s.requireActiveCut.layers
        .firstWhere((layer) => layer.kind == LayerKind.animation)
        .id;
    final captured = s.layers.firstWhere((layer) => layer.id == drawing);

    switches(s).toggleLayerTimesheet(drawing);
    expect(switches(s).isLayerOnTimesheet(drawing), !captured.onTimesheet);

    switches(s).toggleLayerVisibility(drawing);
    expect(switches(s).isLayerEyeOn(drawing), !captured.isVisible);

    s.effectsAndFx.setLayerTransformFx(
      drawing,
      enabled: !captured.transformEnabled,
    );
    expect(
      s.laneVerbs.isLaneGroupOn(drawing, transformGroupHeaderLane.laneId),
      !captured.transformEnabled,
    );
  });

  test('visibility sweeps: hide all, show all — every row but the camera, '
      'whose eye is the camera view (F-363-Q2)', () {
    final s = session();
    bool cameraOn() =>
        s.layers.firstWhere((l) => l.kind == LayerKind.camera).isVisible;
    expect(cameraOn(), isTrue, reason: '⛔전제: the view is on');

    switches(s).setAllLayersVisibility(false);
    expect(eyeRows(s).every((layer) => !layer.isVisible), isTrue);
    expect(cameraOn(), isTrue);

    switches(s).setAllLayersVisibility(true);
    expect(eyeRows(s).every((layer) => layer.isVisible), isTrue);
  });

  test('visibility solo MODE flips REAL eyes, follows the active layer and '
      'restores each eye from the snapshot on exit (R4 #7)', () {
    final s = session();
    final firstActive = s.activeLayerId!;
    // Hide one non-active row up front: exiting the solo must bring it
    // back HIDDEN (per-row snapshot restore, not a blanket show-all).
    final other = s.layers
        .firstWhere(
          (layer) => layer.id != firstActive && layer.kind != LayerKind.camera,
        )
        .id;
    switches(s).toggleLayerVisibility(other);
    expect(
      s.layers.firstWhere((layer) => layer.id == other).isVisible,
      isFalse,
    );

    final solo = visibilitySoloOf(s);
    solo.toggleLayerVisibilitySolo();
    expect(s.visibilitySolo.layerVisibilitySoloEnabled, isTrue);
    for (final layer in eyeRows(s)) {
      expect(layer.isVisible, layer.id == firstActive);
    }

    // Switching the active layer re-solos automatically.
    s.selectLayer(other);
    for (final layer in eyeRows(s)) {
      expect(layer.isVisible, layer.id == other);
    }

    // Exit: every eye returns to its snapshot state ('other' was hidden).
    solo.toggleLayerVisibilitySolo();
    expect(s.visibilitySolo.layerVisibilitySoloEnabled, isFalse);
    for (final layer in eyeRows(s)) {
      expect(layer.isVisible, layer.id != other);
    }
  });

  // 🎯F-635 (유저 2026-12-01: 「콘티패널에서 콘티레이어의 활성레이어 솔로가
  // 다른컷 콘티레이어 넘어가면 풀림」): the mode is the session's, the eyes it
  // flips a cut's. ↩️Switching cuts exited it — I-57-Q1's 「당장은 풀려도 ok」.
  test('🎯switching cuts keeps the solo up — the cut left gets its eyes '
      'back, the one come to stands soloed on its row (F-635)', () {
    final s = session();
    final firstCutId = s.requireActiveCut.id;
    s.cutVerbs.createCut();
    s.selectCut(firstCutId);
    final activeId = s.activeLayerId!;

    final solo = visibilitySoloOf(s);
    solo.toggleLayerVisibilitySolo();
    for (final layer in eyeRows(s)) {
      expect(layer.isVisible, layer.id == activeId);
    }

    final otherCutId = s.activeTrack.cuts
        .firstWhere((cut) => cut.id != firstCutId)
        .id;
    s.selectCut(otherCutId);
    expect(s.visibilitySolo.layerVisibilitySoloEnabled, isTrue);
    final standing = s.activeLayerId!;
    expect(
      eyeRows(s).length,
      greaterThan(1),
      reason: '⛔premise: the cut come to has rows to hide',
    );
    for (final layer in eyeRows(s)) {
      expect(
        layer.isVisible,
        layer.id == standing,
        reason: '${layer.name} in the cut come to',
      );
    }
    expect(allEyesOn(s, firstCutId), isTrue, reason: 'the cut left');

    s.selectCut(firstCutId);
    for (final layer in eyeRows(s)) {
      expect(layer.isVisible, layer.id == activeId, reason: 'back again');
    }
    expect(allEyesOn(s, otherCutId), isTrue, reason: 'the cut left again');

    solo.toggleLayerVisibilitySolo();
    expect(allEyesOn(s, firstCutId), isTrue, reason: 'the solo left');
    expect(allEyesOn(s, otherCutId), isTrue);
  });

  test("🎯a switch that keeps you on the track's S row — every cut shows it, "
      'so no row moves — keeps the solo up by the same law (F-635)', () {
    final s = session();
    final firstCutId = s.requireActiveCut.id;
    final sRow = seLayerIdForTrack(s.activeTrack.id, 1);
    s.cutVerbs.createCut();
    final nextCutId = s.requireActiveCut.id;
    s.selectLayer(sRow);
    s.selectCut(firstCutId);
    s.selectLayer(sRow);
    visibilitySoloOf(s).toggleLayerVisibilitySolo();
    expect(
      [for (final layer in eyeRows(s)) if (layer.isVisible) layer.id],
      [sRow],
      reason: '⛔premise: the solo up on S',
    );

    s.selectCut(nextCutId);
    expect(s.activeLayerId, sRow, reason: '⛔premise: the switch moves no row');
    expect(s.visibilitySolo.layerVisibilitySoloEnabled, isTrue);
    expect(eyeRows(s).length, greaterThan(2), reason: '⛔premise');
    expect(
      [for (final layer in eyeRows(s)) if (layer.isVisible) layer.id],
      [sRow],
      reason: 'the cut come to, soloed on S',
    );
    expect(allEyesOn(s, firstCutId), isTrue, reason: 'the cut left');
  });

  /// Two cuts, four frames of gap before the second; the solo put up in
  /// the first, and the playhead stepped on into the gap.
  ({EditorSessionManager s, CutId first, CutId next, int nextStart})
  soloedIntoAGap() {
    final s = session();
    final first = s.requireActiveCut.id;
    s.cutVerbs.createCut();
    final next = s.activeTrack.cuts.firstWhere((cut) => cut.id != first).id;
    s.repository.updateCutLeadingGap(cutId: next, leadingGapFrames: 4);
    s.selectCut(first);
    final firstEnd = s.requireActiveCut.duration;
    visibilitySoloOf(s).toggleLayerVisibilitySolo();
    s.selectGlobalFrame(firstEnd + 1);
    expect(s.activeCutId, isNull, reason: '⛔premise: in the gap');
    return (s: s, first: first, next: next, nextStart: firstEnd + 4);
  }

  test('🎯in a gap the solo waits — the cut left gets its eyes back, and a '
      'step on into the next cut solos it there (F-635)', () {
    final (:s, :first, :next, :nextStart) = soloedIntoAGap();
    expect(s.visibilitySolo.layerVisibilitySoloEnabled, isTrue);
    expect(allEyesOn(s, first), isTrue, reason: 'the cut left');

    s.selectGlobalFrame(nextStart);
    expect(s.activeCutId, next, reason: '⛔premise: in the next cut');
    final standing = s.activeLayerId!;
    expect(eyeRows(s).length, greaterThan(1), reason: '⛔premise');
    for (final layer in eyeRows(s)) {
      expect(layer.isVisible, layer.id == standing, reason: layer.name);
    }
  });

  test('a legend eye pressed in the gap ends the waiting solo as it ends '
      'one up in a cut — the next cut comes with its own eyes (H114)', () {
    final (:s, first: _, :next, :nextStart) = soloedIntoAGap();

    switches(s).setAllLayersVisibility(true);
    expect(s.visibilitySolo.layerVisibilitySoloEnabled, isFalse);

    s.selectGlobalFrame(nextStart);
    expect(s.activeCutId, next, reason: '⛔premise: in the next cut');
    expect(allEyesOn(s, next), isTrue);
  });

  test('a command that changes the cut — a new cut, and its undo — keeps the '
      'solo up by the same law, and the eyes come back whole (F-635)', () {
    final s = session();
    final firstCutId = s.requireActiveCut.id;
    final solo = visibilitySoloOf(s);
    solo.toggleLayerVisibilitySolo();

    s.cutVerbs.createCut();
    final newCutId = s.requireActiveCut.id;
    expect(newCutId, isNot(firstCutId), reason: '⛔premise: a cut come to');
    expect(s.visibilitySolo.layerVisibilitySoloEnabled, isTrue);
    final standing = s.activeLayerId!;
    expect(eyeRows(s).length, greaterThan(1), reason: '⛔premise');
    for (final layer in eyeRows(s)) {
      expect(layer.isVisible, layer.id == standing, reason: layer.name);
    }
    expect(allEyesOn(s, firstCutId), isTrue, reason: 'the cut left');

    s.undo();
    expect(s.requireActiveCut.id, firstCutId, reason: '⛔premise: undone');
    final back = s.activeLayerId!;
    expect(s.visibilitySolo.layerVisibilitySoloEnabled, isTrue);
    for (final layer in eyeRows(s)) {
      expect(layer.isVisible, layer.id == back, reason: layer.name);
    }

    solo.toggleLayerVisibilitySolo();
    expect(allEyesOn(s, firstCutId), isTrue, reason: 'the solo left');
  });

  test('a hidden active layer takes no strokes (R4 #1)', () {
    final s = session();
    s.selectFrameIndex(0);
    s.createDrawingAtCurrentFrame();
    expect(s.editingCanvas.activeBrushEditorSelection, isNotNull);
    switches(s).toggleLayerVisibility(s.activeLayerId!);
    expect(s.editingCanvas.activeBrushEditorSelection, isNull);
    switches(s).toggleLayerVisibility(s.activeLayerId!);
    expect(s.editingCanvas.activeBrushEditorSelection, isNotNull);
  });

  test('opacity drag previews WITHOUT a session notify; the release commits '
      'one write (R4 #4)', () {
    final s = session();
    var notifies = 0;
    s.addListener(() => notifies += 1);
    final id = s.activeLayerId!;

    opacity(s).previewLayerOpacity(id, 0.5);
    expect(notifies, 0);
    // The repo stays untouched during the drag…
    expect(s.layers.firstWhere((layer) => layer.id == id).opacity, 1.0);
    // …while the editing canvas follows the preview.
    expect(s.editingCanvas.stack.activeLayerOpacity, closeTo(0.5, 1e-9));

    opacity(s).commitLayerOpacity(id, 0.5);
    expect(notifies, 1);
    expect(s.layers.firstWhere((layer) => layer.id == id).opacity, 0.5);
    expect(s.opacityVerbs.dragPreview.value, isNull);
  });

  test('the master bar commit writes every targeted row, camera excluded '
      '(R4 #6)', () {
    final s = session();
    final targets = {
      for (final layer in s.layers)
        if (layer.kind.hasPictureOpacity) layer.id,
    };
    final before = {for (final layer in s.layers) layer.id: layer.opacity};
    opacity(s).commitLayersOpacity(targets, 0.3);
    for (final layer in s.layers) {
      if (layer.kind.hasPictureOpacity) {
        expect(layer.opacity, closeTo(0.3, 1e-9));
      } else {
        // The camera's slider is the view dim, and the TRANSITION row is
        // read-only notation — neither has a picture opacity to write.
        expect(layer.opacity, before[layer.id], reason: '${layer.kind}');
      }
    }
  });

  test('the master bar RESTS on the last committed value — previews leave '
      'it alone (UI-R6 #2)', () {
    final s = session();
    expect(s.opacityVerbs.lastMasterOpacity, 1.0);
    final targets = {
      for (final layer in s.layers)
        if (layer.kind.hasPictureOpacity) layer.id,
    };

    opacity(s).previewLayersOpacity(targets, 0.42);
    expect(s.opacityVerbs.lastMasterOpacity, 1.0);

    opacity(s).commitLayersOpacity(targets, 0.42);
    expect(s.opacityVerbs.lastMasterOpacity, closeTo(0.42, 1e-9));
  });

  test('filter engagement moves a FAILING active selection to the nearest '
      'passing layer above, else the first passing (UI-R6 #3 — the standing '
      'law since F-169)', () {
    final s = session();
    final cel = s.activeLayerId!;
    final added = <LayerId>[];
    for (var index = 0; index < 3; index += 1) {
      s.layerStack.addLayerOfKind(LayerKind.animation);
      added.add(s.activeLayerId!);
    }
    // On screen, top down: added[2], added[1], added[0], cel — and above
    // them the instruction, SE and camera rows, which carry no mark.
    const key = LayerMark(process: LayerProcess.key);
    const inbetween = LayerMark(process: LayerProcess.inbetween);
    marks(s).setLayerMark(added[1], key);
    marks(s).setLayerMark(added[2], key);
    marks(s).setLayerMark(cel, inbetween);
    final standing = standingOf(s);
    void setFilter(LayerMark mark) {
      s.railView.rowFilter.value = TimelineRowFilter(markColors: {mark});
      standing.keepStandingShown(filterSparesStanding: false);
    }

    // Two passing rows above, a failing one in between: the NEAREST
    // passing row wins.
    s.selectLayer(cel);
    setFilter(key);
    expect(s.activeLayerId, added[1]);

    // Nothing passing above: falls back to the first passing anywhere.
    s.selectLayer(added[2]);
    setFilter(inbetween);
    expect(s.activeLayerId, cel);

    // A passing active stays put.
    setFilter(inbetween);
    expect(s.activeLayerId, cel);
  });

  test('fx bulk bypass/restore writes every row switch', () {
    final s = session();
    expect(s.layers.every((layer) => s.effectsAndFx.isLayerFxEnabled(layer.id)), isTrue);

    s.effectsAndFx.setAllLayersFxBypassed(true);
    // The TRANSITION row has neither a transform nor a chain, so it owns no
    // fx switch to flip — its flag stays where it was rather than reading
    // as an un-bypassed row the sweep missed.
    expect(
      s.layers
          .where((layer) => layer.kind.hasTransformFxSwitch)
          .every((layer) => !s.effectsAndFx.isLayerFxEnabled(layer.id)),
      isTrue,
    );

    s.effectsAndFx.setAllLayersFxBypassed(false);
    expect(s.layers.every((layer) => s.effectsAndFx.isLayerFxEnabled(layer.id)), isTrue);
  });

  test('resetAllLayersOpacity restores 1.0 for non-camera layers', () {
    final s = session();
    final target = s.layers
        .firstWhere((layer) => layer.kind != LayerKind.camera)
        .id;
    opacity(s).setLayerOpacity(layerId: target, opacity: 0.4);
    opacity(s).resetAllLayersOpacity();
    for (final layer in s.layers) {
      if (layer.kind != LayerKind.camera) {
        expect(layer.opacity, 1.0);
      }
    }
  });
}
