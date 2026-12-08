import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/ui/editor_command_actions.dart'
    show createActiveInstance;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/cell_instances.dart';

/// 🚨F-646 (유저 2026-12-04): 「이름 못바꾸는 어태치 싱크행에서 편집버튼
/// 활성화되버리는데 활성화안되서 못쓰게하도록」 — a SYNCED attach row's cels
/// are mirrors that print their base's names (UI-R24 #2): the Edit button
/// over one is dark, and lit over the base's cel and a FREE rider's.
void main() {
  /// Held by its own type — `tool/mutation_run.dart` picks a file's
  /// witnesses by which tests IMPORT it.
  CellInstances cellInstancesOf(EditorSessionManager s) => s.cellInstances;

  /// A session whose drawing row holds a cel at frame 0 and carries a rider
  /// beside it in [mode], standing on frame 0 — a synced rider mirrors the
  /// base's cel there.
  ({EditorSessionManager s, Layer base, Layer rider}) aRider(
    AttachedMode mode,
  ) {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final base = s.activeLayer!;
    s.selectFrameIndex(0);
    createActiveInstance(s);
    s.folders.addAttachedLayer(AttachedPlacement.below, mode: mode);
    final rider = s.layers.firstWhere(
      (layer) => layer.attachedToLayerId == base.id,
    );
    expect(rider.attachedMode, mode, reason: '⛔premise');
    s.selectFrameIndex(0);
    return (s: s, base: base, rider: rider);
  }

  test('⛔over a SYNCED rider\'s cel Edit is dark — and lit over its base\'s',
      () {
    final (:s, :base, :rider) = aRider(AttachedMode.synced);
    s.selectLayer(base.id);
    expect(
      cellInstancesOf(s).canEditCellInstanceAtCurrentFrame,
      isTrue,
      reason: '⛔premise: the base\'s cel takes a name',
    );

    s.selectLayer(rider.id);
    expect(s.selectedFrame, isNotNull, reason: '⛔premise: a mirror cel here');

    expect(cellInstancesOf(s).canEditCellInstanceAtCurrentFrame, isFalse);
  });

  test('over a FREE rider\'s cel Edit is lit: it authors its own '
      '(UI-R21 #3)', () {
    final (:s, base: _, :rider) = aRider(AttachedMode.free);
    createActiveInstance(s);
    s.selectLayer(rider.id);
    expect(s.selectedFrame, isNotNull, reason: '⛔premise: a cel of its own');

    expect(cellInstancesOf(s).canEditCellInstanceAtCurrentFrame, isTrue);
  });
}
