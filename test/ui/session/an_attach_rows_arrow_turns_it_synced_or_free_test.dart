import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/session_row_button_presses.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/cursor_notice.dart';

/// 🗣️I-229 (유저 2026-12-20): 「어태치 레이어라면 어태치 화살표아이콘 눌러서
/// 어태치타입(프리,싱크) 변경가능하게. 변경시 규칙은 기존 관련 어태치규칙
/// 참고해서 통일」 — a press on the arrow, and what it writes
/// ([SessionRowButtonPresses.toggleAttachSynced]).
void main() {
  setUp(cursorNotices.clear);
  tearDown(cursorNotices.clear);

  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  Layer row(EditorSessionManager s, LayerId id) =>
      s.layers.firstWhere((each) => each.id == id);

  /// A drawing row with a cel and an attach row of each of [modes] over it.
  ({LayerId base, List<LayerId> riders}) ridden(
    EditorSessionManager s,
    List<AttachedMode> modes,
  ) {
    s.createDrawingAtCurrentFrame();
    final base = s.activeLayerId!;
    final riders = <LayerId>[];
    for (final mode in modes) {
      s.selectLayer(base);
      s.folders.addAttachedLayer(AttachedPlacement.above, mode: mode);
      riders.add(s.activeLayerId!);
    }
    return (base: base, riders: riders);
  }

  void press(EditorSessionManager s, LayerId id) =>
      SessionRowButtonPresses(s).toggleAttachSynced(id);

  test('🎯a press turns the row the other way, and a second back — one undo '
      'each', () {
    final s = session();
    final rider = ridden(s, [AttachedMode.synced]).riders.single;

    press(s, rider);
    expect(row(s, rider).attachedMode, AttachedMode.free);
    press(s, rider);
    expect(row(s, rider).attachedMode, AttachedMode.synced);

    s.undo();
    expect(row(s, rider).attachedMode, AttachedMode.free);
    s.undo();
    expect(row(s, rider).attachedMode, AttachedMode.synced);
    expect(cursorNotices.message, isNull);
  });

  test('🎯a folder that rides a base turns no way, and takes no cel as the '
      'base is drawn', () {
    final s = session();
    final base = s.activeLayerId!;
    s.layerStack.addLayerOfKind(LayerKind.folder);
    final folder = s.activeLayerId!;
    s.repository.updateLayer(
      layerId: folder,
      update: (row) => row.copyWith(attachedToLayerId: base),
    );
    final riding = row(s, folder);
    expect(riding.attachedMode, AttachedMode.synced, reason: '⛔premise');

    s.selectLayer(base);
    s.createDrawingAtCurrentFrame();
    expect(row(s, folder), riding);

    final free = riding.copyWith(attachedMode: AttachedMode.free);
    s.repository.replaceLayer(layer: free);
    s.folders.addAttachedLayer(
      AttachedPlacement.above,
      mode: AttachedMode.free,
    );
    final rider = s.activeLayerId!;
    s.rowSelection.value = [
      for (final id in [rider, folder]) LayerRowAddress(id),
    ];
    press(s, rider);
    expect(row(s, rider).attachedMode, AttachedMode.synced);
    expect(row(s, folder), free);
  });

  test('🎯an undo of a turn leaves nothing of it: an empty row turned synced '
      'is given its base\'s cels, and they go with the undo', () {
    final s = session();
    final rider = ridden(s, [AttachedMode.free]).riders.single;
    final empty = row(s, rider);
    expect(empty.frames, isEmpty, reason: '⛔premise');

    press(s, rider);
    final synced = row(s, rider);
    expect(synced.baseFrameLinks, hasLength(1));
    expect(synced.frames, hasLength(1));

    s.undo();
    expect(row(s, rider), empty);
    s.redo();
    expect(row(s, rider), synced);
  });

  test('🎯…and gives back all a turn to free took: the cel kept for a block '
      'its base shows no more, back with the block (F-276)', () {
    final s = session();
    final (:base, :riders) = ridden(s, [AttachedMode.synced]);
    s.selectLayer(base);
    s.selectFrameIndex(3);
    s.createDrawingAtCurrentFrame();
    s.cells.deleteCellAtCurrentFrame();
    final synced = row(s, riders.single);
    expect(synced.baseFrameLinks, hasLength(2), reason: '⛔premise');

    press(s, riders.single);
    expect(row(s, riders.single).baseFrameLinks, isEmpty);

    s.undo();
    expect(row(s, riders.single), synced);
  });

  test('🎯a free row of blocks its base has not stays free, and says why', () {
    final s = session();
    final rider = ridden(s, [AttachedMode.free]).riders.single;
    s.selectLayer(rider);
    s.selectFrameIndex(5);
    s.createDrawingAtCurrentFrame();
    final before = row(s, rider);

    press(s, rider);

    expect(row(s, rider), before);
    expect(cursorNotices.message, AppText.strings.noticeAttachNotSynced);
  });

  test('🎯turned synced, a row wears its base\'s kind; turned free, it keeps '
      'it — one undo gives both back', () {
    final s = session();
    final (:base, :riders) = ridden(s, [AttachedMode.free]);
    final rider = riders.single;
    s.layerSwitches.changeLayerKind(base, LayerKind.image);
    expect(
      row(s, rider).kind,
      LayerKind.animation,
      reason: '⛔premise: a free row\'s kind is its own',
    );

    press(s, rider);
    expect(row(s, rider).attachedMode, AttachedMode.synced);
    expect(row(s, rider).kind, LayerKind.image);

    s.undo();
    expect(row(s, rider).attachedMode, AttachedMode.free);
    expect(row(s, rider).kind, LayerKind.animation);

    press(s, rider);
    press(s, rider);
    expect(row(s, rider).attachedMode, AttachedMode.free);
    expect(row(s, rider).kind, LayerKind.image);
  });

  test('🎯pressed inside the selection, every selected attach row turns as '
      'the pressed one does, in one undo; the base is passed by', () {
    final s = session();
    final (:base, :riders) = ridden(s, [
      AttachedMode.synced,
      AttachedMode.free,
      AttachedMode.synced,
    ]);
    s.rowSelection.value = [
      for (final id in [base, ...riders]) LayerRowAddress(id),
    ];

    press(s, riders.first);
    expect(
      [for (final id in riders) row(s, id).attachedMode],
      [AttachedMode.free, AttachedMode.free, AttachedMode.free],
    );
    expect(row(s, base).attachedToLayerId, isNull);

    s.undo();
    expect(
      [for (final id in riders) row(s, id).attachedMode],
      [AttachedMode.synced, AttachedMode.free, AttachedMode.synced],
    );
  });

  test('a row that rides nothing answers no press', () {
    final s = session();
    final base = ridden(s, const []).base;
    final before = row(s, base);
    press(s, base);
    expect(row(s, base), before);
    expect(cursorNotices.message, isNull);
  });
}
