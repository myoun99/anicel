import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/session_row_button_presses.dart';

import '../../helpers/a_session_of_painted_rows.dart';
import '../../helpers/pill_row_clipboard.dart';

/// Two rows linked with each other share their cels, and a cel one of them
/// still shows stays when the other's block of it goes (F-136, 유저
/// 2026-09-14: 「똑같은거니까 법 통일해서 해결」) — a row that shows it by
/// the block of its base too.
///
/// ↩️A synced row keeps no blocks of its own, and was asked for those: a
/// block of the row linked with it, let go of its base, carried onto another
/// row took the picture out from under it, and a deleted one the cel
/// (01-01, by verbs in any order; 1.0.1 too).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The synced row of a base, and the free one linked with it.
  late LayerId synced;
  late LayerId free;
  late LayerId elsewhere;
  late EditorSessionManager s;

  setUp(() {
    s = sessionOf((s) {
      elsewhere = drawingRow(s, const []);
      final base = drawingRow(s, const [2]);
      synced = mirrorsOn(s, base, 1).single;
      s.selectLayer(base);
      copyRowsWithThePill(s);
      pasteLinkedWithThePill(s);
      free = s.layers
          .lastWhere((row) => row.attachedToLayerId != null && row.id != synced)
          .id;
      SessionRowButtonPresses(s).toggleAttachSynced(free);
    });
    expect(shownRow(s, free).attachedMode, AttachedMode.free, reason: '⛔전제');
    expect(shownRow(s, synced).attachedMode, AttachedMode.synced,
        reason: '⛔전제');
  });

  /// The red the synced row shows on each frame a block of its base stands
  /// on.
  List<int> shownBySynced() => [
    for (final frame in [0, 2]) redAt(s, synced, frame),
  ];

  test('🎯a block of the free row stays where it is as it is let go on '
      'another row, and the synced one shows what it did', () {
    final was = shownBySynced();
    expect(was, everyElement(isPositive), reason: '⛔전제');
    expect(redAt(s, free, 2), was.last, reason: '⛔전제: one bank');

    sweep(s, free, from: 2, to: 2);
    drag(s, free, onto: elsewhere, frames: 2);
    s.rangeMove.endFrameRangeMoveDrag();

    expect(shownBySynced(), was);
  });

  test('🎯a block of the free row deleted leaves the synced one its cel, and '
      'what is done on it after', () {
    final was = shownBySynced();
    s
      ..selectLayer(free)
      ..selectFrameIndex(2);
    s.cells.deleteCellAtCurrentFrame();
    expect(shownRow(s, free).timeline.keys, [0], reason: '⛔전제');

    expect(shownBySynced(), was);
    final cel = shownRow(s, synced).timeline[2]!.frameId!;
    expect(shownRow(s, synced).frameById(cel), isNotNull);
    expect(shownRow(s, free).frameById(cel), isNotNull);
  });

  test('🎯the base\'s block deleted with the free row\'s, at once, takes the '
      'cel both showed out of their bank', () {
    final base = shownRow(s, synced).attachedToLayerId!;
    final cel = shownRow(s, synced).timeline[2]!.frameId!;
    expect(shownRow(s, free).timeline[2]!.frameId, cel, reason: '⛔premise');
    final before = s.requireActiveCut.layers;

    sweep(s, base, from: 2, to: 2, over: free);
    s.cells.deleteCellAtCurrentFrame();

    expect(shownRow(s, base).timeline.keys, [0], reason: '⛔premise');
    expect(shownRow(s, free).timeline.keys, [0], reason: '⛔premise');
    for (final row in [synced, free]) {
      expect(
        s.requireActiveCut.layers.byId(row)!.frameById(cel),
        isNull,
        reason: 'shown nowhere, and left behind in nobody\'s bank',
      );
    }
    s.historyManager.undo();
    expect(s.requireActiveCut.layers, before);
  });
}
