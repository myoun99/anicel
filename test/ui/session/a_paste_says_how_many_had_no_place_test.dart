import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/widgets/cursor_notice.dart' show cursorNotices;

import '../../helpers/a_session_of_painted_rows.dart';

/// A clip's blocks and keys no row is there for, and its transitions that do
/// not fit, are left out of a paste (🗣️F-715, 유저 2026-12-16: 「붙여넣을때
/// 불가능한 행이나 상황이면 무시되도록」) — and the paste says how many, as
/// whatever the app could not do is said (「투명화 원칙 생각해서
/// 메시지떠야지」, the same day). Where everything went down it says nothing.
///
/// Found by 검증/서피스 on 2026-12-23: a clip of three rows pasted standing a
/// row too low lost the drawings of its last one, unsaid.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(cursorNotices.clear);
  tearDown(cursorNotices.clear);

  /// What the paste said, as how many it left out.
  void expectSaid(int? leftOut, {String? reason}) => expect(
    cursorNotices.message,
    leftOut == null ? isNull : AppText.strings.noticePasteLeftOut(leftOut),
    reason: reason,
  );

  /// Stands on [row] at [frame], no band up.
  TimelineToolbarPanelContext standAt(
    EditorSessionManager s,
    LayerId row,
    int frame,
  ) {
    s.clearFrameRangeSelection();
    s.standOnRow(LayerRowAddress(row), frameIndex: frame);
    return TimelineToolbarPanelContext(s);
  }

  /// Sweeps [rows], as the rail names them — top first — from frame [from] to
  /// [to].
  TimelineToolbarPanelContext bandOver(
    EditorSessionManager s,
    List<TimelineRowAddress> rows, {
    required int from,
    required int to,
  }) {
    final began = rows.whereType<LayerRowAddress>().last.layerId;
    s.standOnRow(LayerRowAddress(began), frameIndex: from);
    s.updateFrameRangeSelectionDrag(
      layerId: began,
      anchorIndex: from,
      headIndex: to,
      spanRows: rows,
    );
    return TimelineToolbarPanelContext(s);
  }

  /// [rows] drawn on the rail in that order and no other.
  void draw(EditorSessionManager s, List<LayerId> rows) =>
      s.clipboard.rowsDrawnIn = (_) => [
        for (final row in rows) LayerRowAddress(row),
      ];

  List<TimelineRowAddress> cellsOf(List<LayerId> rows) => [
    for (final row in rows) LayerRowAddress(row),
  ];

  TransformTrack keyedAt(
    Iterable<int> positions, {
    Iterable<int> turns = const [],
  }) => TransformTrack.empty().copyWith(
    position: PropertyTrack<CanvasPoint>(
      keys: {
        for (final frame in positions)
          frame: PropertyKey(CanvasPoint(x: 1, y: 1)),
      },
    ),
    rotation: PropertyTrack<double>(
      keys: {for (final frame in turns) frame: const PropertyKey(4)},
    ),
  );

  group('three rows of one, two and three blocks', () {
    late LayerId top;
    late LayerId middle;
    late LayerId bottom;

    /// The rows, drawn in that order and no other, copied off frames 0 to 2.
    EditorSessionManager copied() {
      final s = sessionOf((s) {
        bottom = drawingRow(s, [1, 2]);
        middle = drawingRow(s, [1]);
        top = drawingRow(s, const []);
      });
      final rows = [top, middle, bottom];
      draw(s, rows);
      bandOver(s, cellsOf(rows), from: 0, to: 2).copyFrame();
      expect(
        s.clipboard.bankedRowLayerIds,
        [top, middle, bottom],
        reason: '⛔premise',
      );
      return s;
    }

    test('🚨pasted a row too low, the last row\'s three have no row', () {
      final s = copied();
      standAt(s, middle, 6).pasteIndependentFrame();

      expect(shownRow(s, middle).timeline[6], isNotNull, reason: '⛔premise');
      expect(shownRow(s, bottom).timeline[7], isNotNull, reason: '⛔premise');
      expectSaid(3);
    });

    test('pasted on the last row, the two rows\' under it: five', () {
      final s = copied();
      standAt(s, bottom, 6).pasteIndependentFrame();
      expectSaid(5);
    });

    test('🚨where every row takes its own it says nothing', () {
      final s = copied();
      standAt(s, top, 6).pasteIndependentFrame();
      expect(shownRow(s, bottom).timeline[8], isNotNull, reason: '⛔premise');
      expectSaid(null);
    });

    test('a 링크 붙여넣기 says it too', () {
      final s = copied();
      standAt(s, middle, 6).pasteLinkedFrame();
      expect(shownRow(s, middle).timeline[6], isNotNull, reason: '⛔premise');
      expectSaid(3);
    });

    test('a clip of ONE row over a band of many goes to each: nothing is '
        'left', () {
      final s = copied();
      bandOver(s, cellsOf([top]), from: 0, to: 2).copyFrame();
      bandOver(
        s,
        cellsOf([top, middle, bottom]),
        from: 4,
        to: 6,
      ).pasteIndependentFrame();
      expect(shownRow(s, bottom).timeline[4], isNotNull, reason: '⛔premise');
      expectSaid(null);
    });
  });

  test('a row\'s keys go with its blocks: one a frame, on however many of '
      'its lanes', () {
    late LayerId top;
    late LayerId bottom;
    final s = sessionOf((s) {
      bottom = drawingRow(s, const []);
      top = drawingRow(s, const []);
    });
    draw(s, [top, bottom]);
    s.laneVerbs.updateLayerTransformTrack(
      bottom,
      keyedAt([0, 2], turns: [2]),
    );
    bandOver(
      s,
      [
        ...cellsOf([top, bottom]),
        for (final lane in ['position', 'rotation'])
          LaneRowAddress(bottom, lane),
      ],
      from: 0,
      to: 3,
    ).copyFrame();

    standAt(s, bottom, 6).pasteIndependentFrame();
    expectSaid(3, reason: 'its one block, and the keys on 0 and 2');
  });

  test('🚨keys of a row the cut stood in has not are said — and its '
      'camera\'s, which go to that cut\'s camera, are not', () {
    late LayerId cells;
    late LayerId keyed;
    final s = sessionOf((s) {
      keyed = drawingRow(s, const []);
      cells = drawingRow(s, const []);
    });
    s.laneVerbs.updateLayerTransformTrack(keyed, keyedAt([0, 1]));
    bandOver(
      s,
      [LayerRowAddress(cells), LaneRowAddress(keyed, 'position')],
      from: 0,
      to: 3,
    ).copyFrame();

    standAt(s, cells, 6).pasteIndependentFrame();
    expectSaid(null, reason: 'the row is in this cut');

    s.cutVerbs.createCut();
    final there = drawingRow(s, const []);
    standAt(s, there, 6).pasteIndependentFrame();
    expect(shownRow(s, there).timeline[6], isNotNull, reason: '⛔premise');
    expectSaid(2);
  });

  group('a synced row', () {
    late LayerId base;
    late LayerId synced;
    late LayerId other;

    EditorSessionManager session() => sessionOf((s) {
      base = drawingRow(s, const []);
      synced = mirrorsOn(s, base, 1).single;
      other = drawingRow(s, const []);
    });

    test('🚨pasted with its base, hangs its picture in the cel its base\'s '
        'block brings: nothing is left', () {
      final s = session();
      draw(s, [synced, base]);
      bandOver(s, cellsOf([synced, base]), from: 0, to: 0).copyFrame();
      expect(
        s.clipboard.bankedRowLayerIds,
        [synced, base],
        reason: '⛔premise',
      );

      standAt(s, synced, 6).pasteIndependentFrame();
      expect(redAt(s, synced, 6), redAt(s, synced, 0), reason: '⛔premise');
      expectSaid(null);
    });

    test('with no block of its own there has no cel for it', () {
      final s = session();
      draw(s, [other, synced]);
      bandOver(s, cellsOf([other, synced]), from: 0, to: 0).copyFrame();
      expect(
        s.clipboard.bankedRowLayerIds,
        [other, synced],
        reason: '⛔premise',
      );

      standAt(s, other, 40).pasteIndependentFrame();
      expect(shownRow(s, synced).timeline[40], isNull, reason: '⛔premise');
      expectSaid(1);
    });
  });

  group('transitions', () {
    /// The default project with a fade of four frames at frame 1, and a band
    /// over it and the direction row copied.
    (EditorSessionManager, LayerId) copied() {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      s.transitions.updateTransitionInstructions({
        1: const InstructionEvent(instructionId: 'fo', length: 4),
      });
      final direction = drawingRow(s, const []);
      bandOver(
        s,
        cellsOf([s.activeTrack.transitionLayer.id, direction]),
        from: 0,
        to: 6,
      ).copyFrame();
      return (s, direction);
    }

    Iterable<int> starts(EditorSessionManager s) =>
        s.activeTrack.transitionLayer.instructions.keys;

    test('🚨a fade that fits is not said, one that does not is', () {
      final (s, row) = copied();
      standAt(s, row, 8).pasteIndependentFrame();
      expect(starts(s), [1, 9], reason: '⛔premise');
      expectSaid(null);

      standAt(s, row, s.requireActiveCut.duration - 3).pasteIndependentFrame();
      expect(starts(s), [1, 9], reason: '⛔premise');
      expectSaid(1);
    });

    test('…and over a band whose own spans the paste takes', () {
      final (s, row) = copied();
      final end = s.requireActiveCut.duration;
      s.transitions.updateTransitionInstructions({
        1: const InstructionEvent(instructionId: 'fo', length: 4),
        end - 3: const InstructionEvent(instructionId: 'fo', length: 2),
      });
      bandOver(
        s,
        cellsOf([s.activeTrack.transitionLayer.id, row]),
        from: end - 4,
        to: end - 1,
      ).pasteIndependentFrame();
      expect(starts(s), [1], reason: '⛔premise: it took the one there');
      expectSaid(1);
    });
  });
}
