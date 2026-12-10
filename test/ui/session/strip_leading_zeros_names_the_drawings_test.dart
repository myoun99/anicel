import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/block_naming.dart';
import '../../helpers/an_empty_drawing_row.dart';

/// 🗣️I-206 (유저 2026-12-09): 「타임라인쪽 프레임 버튼에 들어가는 새 버튼. 0
/// 제거 버튼. 대상 선택같은건 다른거랑 똑같음. 프레임선택되있으면 선택대상
/// 전체. 받는쪽에서 무시할건 알아서 무시 … 0001이면 1로 만드는식. 0010은
/// 10이됨」 — the frame pill's targets (the band's drawings, else the one
/// under the playhead), written by 자동 이름 지정's plan and writing.
///
/// The collaborator is held BY ITS OWN TYPE so the mutation runner names this
/// file as its witness (it picks witnesses by import).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  BlockNaming namingOf(EditorSessionManager s) => s.blockNaming;

  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  Layer rowOf(EditorSessionManager s, LayerId id) =>
      s.layers.firstWhere((layer) => layer.id == id);

  /// What each of [row]'s cells [0, count) reads.
  List<String?> reads(EditorSessionManager s, LayerId row, int count) => [
    for (var index = 0; index < count; index += 1)
      s.frameVerbs.celForLayer(rowOf(s, row), index)?.name,
  ];

  /// A drawing named [name] at [index] on the active row.
  void drawn(EditorSessionManager s, int index, String name) {
    s.selectFrameIndex(index);
    s.createDrawingAtCurrentFrame();
    expect(s.frameVerbs.renameSelectedFrame(name), isNull, reason: '⛔전제');
  }

  /// The active row reading 0001 0002 0010 0003 on cells 0..3.
  LayerId fourWithZeros(EditorSessionManager s) {
    drawn(s, 0, '0001');
    drawn(s, 1, '0002');
    drawn(s, 2, '0010');
    drawn(s, 3, '0003');
    final row = s.activeLayerId!;
    expect(
      reads(s, row, 4),
      ['0001', '0002', '0010', '0003'],
      reason: '⛔전제',
    );
    return row;
  }

  /// Plans the press and writes it, as the button does when no name is
  /// taken outside.
  void press(EditorSessionManager s) {
    final naming = namingOf(s);
    final plan = naming.leadingZerosPlan();
    expect(plan.hasJoins, isFalse, reason: '⛔전제: nothing to ask');
    naming.apply(plan);
  }

  void band(EditorSessionManager s, LayerId row, int start, int end) =>
      s.frameRangeSelection.value = TimelineFrameRangeSelection(
        layerId: row,
        startIndex: start,
        endIndexExclusive: end,
      );

  test('with no band, the drawing under the playhead alone — not the row '
      'from it to its end, as 자동 이름 지정 takes it', () {
    final s = session();
    final row = fourWithZeros(s);
    s.selectFrameIndex(2);

    press(s);

    expect(reads(s, row, 4), ['0001', '0002', '10', '0003']);
  });

  test('standing on a repeat, the drawing it shows: its name reads without '
      'its zeros wherever it is shown', () {
    final s = session();
    drawn(s, 0, '0001');
    drawn(s, 1, '0002');
    s.selectFrameIndex(0);
    s.copyFrameAtCurrentFrame();
    s.selectFrameIndex(2);
    s.pasteLinkedFrameAtCurrentFrame();
    final row = s.activeLayerId!;
    expect(reads(s, row, 3), ['0001', '0002', '0001'], reason: '⛔전제');

    press(s);

    expect(reads(s, row, 3), ['1', '0002', '1']);
  });

  test('a band takes every drawing it shows and nothing past it — in ONE '
      'undo step', () {
    final s = session();
    final row = fourWithZeros(s);
    s.selectFrameIndex(0);
    band(s, row, 1, 3);
    final entries = s.historyManager.undoCount;

    press(s);

    expect(reads(s, row, 4), ['0001', '2', '10', '0003']);
    expect(s.historyManager.undoCount, entries + 1, reason: 'ONE step');
    s.undo();
    expect(reads(s, row, 4), ['0001', '0002', '0010', '0003']);
  });

  test('a band over two rows takes both rows\' drawings', () {
    final s = session();
    final first = s.activeLayerId!;
    drawn(s, 0, '01');
    drawn(s, 1, '02');
    addAnEmptyDrawingRow(s);
    final second = s.activeLayerId!;
    drawn(s, 0, '001');
    drawn(s, 1, '002');
    s.frameRangeSelection.value = TimelineFrameRangeSelection(
      layerId: first,
      startIndex: 0,
      endIndexExclusive: 2,
      layerIds: [first, second],
    );

    press(s);

    expect(reads(s, first, 2), ['1', '2']);
    expect(reads(s, second, 2), ['1', '2']);
  });

  test('a drawing whose name has no zero before its number is not written: '
      'a press over such names writes no step', () {
    final s = session();
    drawn(s, 0, '1');
    drawn(s, 1, '10');
    final row = s.activeLayerId!;
    s.selectFrameIndex(0);
    band(s, row, 0, 2);
    final entries = s.historyManager.undoCount;

    final plan = namingOf(s).leadingZerosPlan();
    expect(namingOf(s).canStripLeadingZeros, isTrue, reason: 'drawings there');
    expect(plan.rows, isEmpty);
    namingOf(s).apply(plan);

    expect(reads(s, row, 2), ['1', '10']);
    expect(s.historyManager.undoCount, entries, reason: 'nothing written');
  });

  test('⛔a SYNCED attach row names nothing of its own (UI-R24 #2): stood '
      "on its cel, the press has nothing — its base's names are what it "
      'prints', () {
    final s = session();
    drawn(s, 0, '0001');
    final base = s.activeLayerId!;
    s.folders.addAttachedLayer(AttachedPlacement.above);
    final mirror = s.activeLayerId!;
    expect(mirror, isNot(base), reason: '⛔전제: stood on the mirror');
    s.selectFrameIndex(0);
    expect(
      s.frameVerbs.celForLayer(rowOf(s, mirror), 0),
      isNotNull,
      reason: '⛔전제: the mirror shows a cel there',
    );

    expect(namingOf(s).canStripLeadingZeros, isFalse);
    expect(namingOf(s).leadingZerosPlan().rows, isEmpty);
    s.selectLayer(base);
    expect(namingOf(s).canStripLeadingZeros, isTrue, reason: 'LIVENESS');
  });

  test('an empty cell under the playhead, with no band, has nothing to '
      'press', () {
    final s = session();
    drawn(s, 0, '0001');
    s.selectFrameIndex(5);

    expect(namingOf(s).canStripLeadingZeros, isFalse);
    expect(namingOf(s).leadingZerosPlan().rows, isEmpty);
  });

  test('a name it gives that another drawing of the row already holds is '
      'asked first — the join listed — and the join written puts the '
      'block on the drawing holding it', () {
    final s = session();
    drawn(s, 0, '1');
    drawn(s, 1, '01');
    final row = s.activeLayerId!;
    s.selectFrameIndex(1);

    final plan = namingOf(s).leadingZerosPlan();
    expect(plan.hasJoins, isTrue);
    expect(plan.joinLines, hasLength(1));
    namingOf(s).apply(plan);

    expect(reads(s, row, 2), ['1', '1']);
    expect(
      s.frameVerbs.celForLayer(rowOf(s, row), 1)!.id,
      s.frameVerbs.celForLayer(rowOf(s, row), 0)!.id,
      reason: 'one drawing, shown twice',
    );
  });
}
