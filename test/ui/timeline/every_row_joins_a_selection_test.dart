import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;
import '../../helpers/library_source.dart';

/// 🚨B4-3 (유저, 몇 번째인지 세지 않겠다고 했다) — **EVERY ROW JOINS A
/// SELECTION.**
///
/// > 「행의 **다른 fx끼리 넘어서 선택범위가 불가능.** 그 너머의 다른 행
/// > 선택해야 그때서야 가능. **이런 다른규칙 삭제좀하자고. 몇번이나 말하는지
/// > 모르겠는데**」
///
/// ⚠️The span RESOLVER never had a rule about lanes — it is a plain slice of
/// the drawn row list, and it was already right. What was missing was
/// WIRING, in three places: a lane row that heads no fx chain got no drag
/// target at all, the one that DOES head a chain was handed `onCrossed` and
/// never `onSelectCrossed` (the only thing that grows a selection mid-drag),
/// and the x-sheet repeated both.
///
/// ⚠️A row-selection test that only ever builds LAYER rows cannot see any of
/// this. That is what the existing ones do, which is how the wiring stayed
/// missing while the file that owns the law stayed green.
void main() {
  const trackId = TrackId('fx-track');
  const layerA = LayerId('fx-a');
  const layerB = LayerId('fx-b');

  EditorSessionManager session() {
    final manager = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('fx'),
        name: 'FX',
        createdAt: DateTime.utc(2026, 8, 22),
        tracks: [
          Track(
            id: trackId,
            name: 'V',
            cuts: [
              Cut(
                id: const CutId('cut'),
                name: '1',
                duration: 8,
                canvasSize: const CanvasSize(width: 32, height: 32),
                layers: [
                  Layer(id: layerA, name: 'A', frames: const [], timeline: {}),
                  Layer(id: layerB, name: 'B', frames: const [], timeline: {}),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    addTearDown(manager.dispose);
    return manager;
  }

  /// A rail that twirls BOTH layers open — the shape the user is looking at
  /// and the shape no existing selection test builds.
  List<TimelineDisplayRow> railRows(EditorSessionManager s) {
    final rows = <TimelineDisplayRow>[];
    for (var index = 0; index < s.layers.length; index += 1) {
      final layer = s.layers[index];
      rows.add(TimelineDisplayRow.layer(layer, layerIndex: index));
      rows.add(
        TimelineDisplayRow.lane(
          layer,
          transformGroupHeaderLane,
          layerIndex: index,
        ),
      );
    }
    return rows;
  }

  /// The display indices of the fx rows — never a hard-coded count, because
  /// a cut's layer list is longer than the two this fixture names.
  List<int> laneIndices(List<TimelineDisplayRow> rows) => [
    for (var i = 0; i < rows.length; i += 1)
      if (rows[i].address is LaneRowAddress) i,
  ];

  test('the premise: more than one layer shows an fx row, with a layer row '
      'between them', () {
    final s = session();
    final rows = railRows(s);
    final lanes = laneIndices(rows);
    expect(
      lanes.length,
      greaterThanOrEqualTo(2),
      reason: 'two fx rows to span between',
    );
    expect(
      lanes[1] - lanes[0],
      greaterThanOrEqualTo(2),
      reason:
          'and at least one ordinary row in between, which is the '
          'crossing the user could not make',
    );
  });

  test('a span anchored on one layer\'s fx row reaches the OTHER layer\'s '
      'fx row', () {
    final s = session();
    final rows = railRows(s);
    final lanes = laneIndices(rows);
    final from = lanes[0];
    final to = lanes[1];

    s.rowSelectionVerbs.beginRowSelection(rows[from].address);
    s.rowSelectionVerbs.updateRowSelection(rows, to - from);

    expect(
      s.rowSelection.value,
      [for (var i = from; i <= to; i += 1) rows[i].address],
      reason:
          '「행의 다른 fx끼리 넘어서 선택범위가 불가능」 — it must be. The '
          'span is a slice of the drawn rows, and nothing about a lane makes '
          'it a different kind of row to slice',
    );
  });

  test('and it reads the same way backwards', () {
    final s = session();
    final rows = railRows(s);
    final lanes = laneIndices(rows);
    final from = lanes[1];
    final to = lanes[0];

    s.rowSelectionVerbs.beginRowSelection(rows[from].address);
    s.rowSelectionVerbs.updateRowSelection(rows, to - from);

    expect(s.rowSelection.value, [
      for (var i = to; i <= from; i += 1) rows[i].address,
    ]);
  });

  test(
    'a span that stops ON a lane keeps it — no snapping out to the layer',
    () {
      final s = session();
      final rows = railRows(s);
      final lane = laneIndices(rows).first;

      s.rowSelectionVerbs.beginRowSelection(rows[lane - 1].address);
      s.rowSelectionVerbs.updateRowSelection(rows, 1);

      expect(
        s.rowSelection.value,
        [rows[lane - 1].address, rows[lane].address],
        reason:
            'the head is a lane and stays one — 「선택범위는 어떤 레이어를 '
            '건너든 자유롭게, 규칙 두지 말 것」',
      );
    },
  );

  /// ⚠️Everything above passes WITHOUT the fix — the resolver was already
  /// right, and driving the session directly walks straight past the part
  /// that was broken. What follows is the part that was: both grids must
  /// hand every lane row a target that can grow a selection.
  ///
  /// 🚨This is why a green law file proved nothing. The gap was one hook
  /// not being passed, in a widget file no selection test opened.
  group('the WIRING, which the session-level tests cannot see', () {
    // A grid is a LIBRARY — the file plus the collaborator parts the audit's
    // SRP cuts (2026-09-02) put beside it; the wiring is asked of all of it.
    String source(String path) => librarySource(path);

    for (final path in [
      'lib/src/ui/timeline/layer_timeline_grid.dart',
      'lib/src/ui/timeline/xsheet_timeline_grid.dart',
    ]) {
      test('$path hands EVERY row to the shared wrapper', () {
        final text = source(path);
        expect(
          text,
          contains('layerRowDragWrapper('),
          reason:
              'the row\'s target comes from the shared wrapper (the audit\'s '
              'clone scans, 2026-09-03 and round 8) — a grid that builds '
              'one by hand is the copy that drifts',
        );
        expect(
          text,
          isNot(contains('LayerRowDragTarget(')),
          reason:
              '⛔a grid that constructs a target itself is deciding which '
              'hooks that row gets, and that is the decision the fx header '
              'got wrong: it was handed onCrossed and never onSelectCrossed. '
              'Which target a row gets is a question about the ROW, and it '
              'is answered once, in layerRowDragWrapper',
        );
        expect(
          text,
          isNot(contains('laneSelectOnlyDragTarget(')),
          reason:
              'the lane branch is inside the wrapper now, not routed to '
              'from each grid',
        );
      });
    }

    test('the shared wrapper answers for a LANE row, both targets', () {
      // Both grids used to route lane rows themselves, which is how one of
      // them came to carry onCrossed and no onSelectCrossed at all.
      final text = source('lib/src/ui/timeline/layer_row_drag.dart');
      expect(text, contains('Widget _laneSelectOnlyDragTarget('));
      final law = text.substring(
        text.indexOf('Widget _laneSelectOnlyDragTarget('),
      );
      expect(
        law,
        contains('LaneRowSubject('),
        reason: 'the lane row is the subject the span reads',
      );
      expect(
        law,
        contains('onSelectCrossed:'),
        reason:
            'the select half is the entire reason this target exists — '
            'onCrossed is deliberately empty beside it',
      );
      expect(
        law,
        contains('EffectRowSubject('),
        reason:
            'and the fx CHAIN HEADER'
            's re-order target is the branch beside it, in the same law',
      );
      expect(
        RegExp('onSelectCrossed:').allMatches(law).length,
        greaterThanOrEqualTo(2),
        reason:
            'the select-only lane and the fx header each hand the span on — '
            'the header was handed onCrossed and never this, and that '
            'omission was the whole bug',
      );
    });

    test(
      'and the layer row\'s target is wired ONCE, in the shared wrapper',
      () {
        // Both grids used to spell this target themselves, and the sheet's
        // copy drifted behind the rail's (A5-4 / F-16, F-31). The wrapper is
        // where the layer row's hand-over lives now — for the movable row's
        // drag target and the unmovable row's select-only target alike.
        final text = source('lib/src/ui/timeline/layer_row_drag.dart');
        expect(text, contains('Widget layerRowDragWrapper('));
        final wrapper = text.substring(
          text.indexOf('Widget layerRowDragWrapper('),
        );
        expect(
          RegExp('onSelectCrossed:').allMatches(wrapper).length,
          greaterThanOrEqualTo(2),
          reason:
              'the unmovable row\'s select-only target and the movable row\'s '
              'drag target each hand the span on',
        );
      },
    );

    test('and the subject maps to the lane\'s own address', () {
      // ⚠️A5-3② moved this switch OUT of the timeline's host and beside the
      // subjects, because both rails have to give the same answer and a
      // surface with no way to name its subjects could not offer row
      // selection at all. This pin follows it rather than being deleted:
      // the arm it guards is the same arm, and it now guards it for every
      // rail at once instead of for one host.
      expect(
        source('lib/src/ui/timeline/layer_row_drag.dart'),
        contains('LaneRowSubject(:final layerId, :final laneId)'),
        reason:
            'a select-only lane anchors where it is drawn; without this '
            'arm the switch would not compile, which is the point of a '
            'sealed subject',
      );
    });

    test('and every surface of the session\'s rows reaches that one map', () {
      // 🚨A5-3② — the storyboard passed null for the selection hooks, and
      // null means "this surface takes no part in row selection". The rail
      // that cannot name its subjects is the rail that skips the select
      // step, so naming and offering are pinned together — in the one place
      // the surfaces take their hooks from.
      final hooks = source('lib/src/ui/timeline/session_row_drag_hooks.dart');
      expect(
        hooks,
        contains('timelineRowAddressOfDragSubject'),
        reason: 'the hooks must reach the shared map, not keep their own',
      );
      expect(
        hooks,
        contains('isInRowSelection:'),
        reason: 'the hooks must offer the select-first phase (A5-3②)',
      );
      for (final path in [
        'lib/src/ui/timeline_tab_host.dart',
        'lib/src/ui/storyboard_tab_host.dart',
        'lib/src/ui/panels/effects_panel.dart',
      ]) {
        expect(
          source(path),
          contains('= sessionRowDragHooks('),
          reason: '$path must take the session\'s hooks, not make its own',
        );
      }
    });
  });
}
