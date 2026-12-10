import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/session/drags/block_marker_drag.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// A block marker's drag (I-186-Q3) signs up for the drag session's laws
/// (`a_drag_session_signs_up_for_four_laws_test`), and stands on the last
/// cell the hand passed that can take the marker: 「빈곳으로 커서 가면
/// 마지막위치에 마커 멈춰있다가 가능해지면 바뀌는느낌」.
void main() {
  /// The row with its marker on cell [to], told by its name.
  Layer rowWithMarkerOn(int to) =>
      Layer(id: const LayerId('A'), name: 'on $to', frames: const []);

  ({
    BlockMarkerDrag drag,
    ValueNotifier<TimelineDragPreview?> preview,
    List<int> committed,
  })
  open({Set<int> holding = const {2, 3, 4, 7, 8}}) {
    final preview = ValueNotifier<TimelineDragPreview?>(null);
    addTearDown(preview.dispose);
    final committed = <int>[];
    return (
      drag: BlockMarkerDrag(
        from: 2,
        movedTo: (to) => holding.contains(to)
            ? {const LayerId('A'): rowWithMarkerOn(to)}
            : null,
        formsOf: (row) => (shown: row, global: null),
        preview: preview,
        commit: committed.add,
      ),
      preview: preview,
      committed: committed,
    );
  }

  String? shownRow(ValueNotifier<TimelineDragPreview?> preview) =>
      (preview.value as BlockMoveDragPreview?)
          ?.previewLayers[const LayerId('A')]
          ?.name;

  test('a step onto a cell that takes it shows the row with the marker '
      'there, and lands nothing', () {
    final session = open();

    session.drag.update(2);

    expect(shownRow(session.preview), 'on 4');
    expect(session.committed, isEmpty, reason: 'nothing lands mid-drag');
  });

  test('over cells that cannot take it, it stays on the last that could, '
      'and moves on once one can', () {
    final session = open();

    session.drag.update(2);
    session.drag.update(3);
    session.drag.update(4);
    expect(shownRow(session.preview), 'on 4');

    session.drag.update(5);
    expect(shownRow(session.preview), 'on 7');

    session.drag.update(4);
    session.drag.commit();
    expect(session.committed, [7], reason: 'the cell it stood on, not 6');
    expect(session.preview.value, isNull, reason: 'the closer clears it');
  });

  test('a drag that ends back where it started lands nothing', () {
    final session = open();

    session.drag.update(1);
    session.drag.update(0);
    expect(session.preview.value, isNull);

    session.drag.commit();
    expect(session.committed, isEmpty);
  });

  test('a cancel drops the preview and lands nothing', () {
    final session = open();

    session.drag.update(2);
    session.drag.cancel();

    expect(session.preview.value, isNull);
    expect(session.committed, isEmpty);
  });
}
