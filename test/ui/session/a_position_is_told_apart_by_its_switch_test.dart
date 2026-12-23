import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_frame_range.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track_camera_row.dart';
import 'package:anicel/src/models/track_frame_range.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/models/working_panel.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/lane_verbs.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart'
    show seNameTagGroupLaneId;
import 'package:anicel/src/ui/timeline/session_lane_callbacks.dart'
    show sessionLaneEditCallbacks;
import 'package:anicel/src/ui/timeline/timeline_lane_provider.dart'
    show timelineLanesForLayer;
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/timeline/transform_lane_editing.dart'
    show transformTrackWithPositionDragged;
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart'
    show transformGroupHeaderLane;

/// A POSITION TOLD APART BY ITS SWITCH, on every row that has one — a
/// layer's, the camera's and an S row's (card
/// `a-position-splits-into-its-x-and-its-y`) — and every lane verb on the
/// two lanes that take its place.
///
/// The collaborator the switch lives in — named so
/// `tool/mutation_run.dart` runs this file for it.
LaneVerbs laneVerbsOf(EditorSessionManager session) => session.laneVerbs;

void main() {
  late EditorSessionManager s;
  setUp(() => s = EditorSessionManager(initialProject: createDefaultProject()));
  tearDown(() => s.dispose());

  CanvasPoint p(double x, double y) => CanvasPoint(x: x, y: y);

  Layer cel() => s.requireActiveCut.layers.first;
  Layer camera() => s.requireActiveCut.layers.firstWhere(
    (layer) => layer.kind == LayerKind.camera,
  );
  Layer sound() => s.activeTrack.seLayers.first;
  TransformTrack trackOf(Layer row) => row.kind == LayerKind.camera
      ? s.requireActiveCut.camera.track
      : s.layerById(row.id)!.transformTrack;

  List<PropertyLaneRow> lanesOf(Layer row) => timelineLanesForLayer(
    layer: s.layerById(row.id)!,
    session: s,
    expandedGroupKeys: {
      laneGroupKey(row.id, transformGroupHeaderLane.laneId),
      laneGroupKey(row.id, seNameTagGroupLaneId),
    },
  );
  PropertyLaneRow lane(Layer row, String laneId) =>
      lanesOf(row).singleWhere((lane) => lane.laneId == laneId);

  void type(Layer row, String laneId, int frame, String input) =>
      s.laneVerbs.setLaneValueAt(
        row.id,
        laneId,
        frame,
        input,
        frameIsGlobal: false,
        description: 'typed',
        scaleLinked: true,
      );

  void tellApart(Layer row, {bool apart = true}) =>
      expect(laneVerbsOf(s).setPositionApart(row.id, apart: apart), isTrue);

  for (final (name, rowOf) in [
    ('a layer', cel),
    ('the camera', camera),
    ('an S row', sound),
  ]) {
    group('$name\'s position', () {
      test('🎯told apart shows its X and its Y in its place, each keyed as it '
          'was and reading its own number — one undo', () {
        final row = rowOf();
        type(row, 'position', 2, '10, 20');
        type(row, 'position', 6, '30, 40');
        final before = trackOf(row);
        final order = [for (final lane in lanesOf(row)) lane.laneId];
        expect(lane(row, 'position').apart, isFalse, reason: '⛔전제');

        tellApart(row);

        expect([for (final lane in lanesOf(row)) lane.laneId], [
          for (final laneId in order)
            if (laneId == 'position') ...['position-x', 'position-y'] else
              laneId,
        ]);
        for (final (laneId, shown) in [
          ('position-x', ['10.00', '30.00']),
          ('position-y', ['20.00', '40.00']),
        ]) {
          final half = lane(row, laneId);
          expect(half.apart, isTrue);
          expect(half.keyedFrames, {2, 6});
          expect([half.valueLabel!(2), half.valueLabel!(6)], shown);
        }

        s.undo();
        expect(trackOf(row), before);
      });

      test('put together again it is what it was', () {
        final row = rowOf();
        type(row, 'position', 2, '10, 20');
        type(row, 'position', 6, '30, 40');

        tellApart(row);
        expect(
          laneVerbsOf(s).setPositionApart(row.id, apart: true),
          isFalse,
          reason: 'it is already',
        );
        tellApart(row, apart: false);

        final joined = trackOf(row);
        expect(joined.halves, isNull);
        expect(
          {
            for (final MapEntry(key: frame, value: key)
                in joined.position.keys.entries)
              frame: key.value,
          },
          {2: p(10, 20), 6: p(30, 40)},
        );
      });

      test('put together with its X keyed alone, its Y stands where the '
          'row rests', () {
        final row = rowOf();
        final rest = s.positionAtRest(row);
        expect(rest.y, isNot(0), reason: '⛔premise');
        tellApart(row);
        type(row, 'position-x', 4, '77');

        tellApart(row, apart: false);
        expect(trackOf(row).position.keys[4]!.value, p(77, rest.y));
      });

      test('a value typed on the X keys the X alone, and a hand on the '
          'canvas both', () {
        final row = rowOf();
        tellApart(row);
        final still = lane(row, 'position-y').valueLabel!(4);

        type(row, 'position-x', 4, '77');
        expect(lane(row, 'position-x').valueLabel!(4), '77.00');
        expect(lane(row, 'position-y').keyedFrames, isEmpty);
        expect(lane(row, 'position-y').valueLabel!(4), still);

        s.selectFrameIndex(8);
        s.laneVerbs.editLayerTransformAtPlayhead(
          row.id,
          (track, frame) => transformTrackWithPositionDragged(
            track,
            frameIndex: frame,
            position: p(5, 6),
          ),
          description: 'dragged',
        );
        expect(lane(row, 'position-x').keyedFrames, {4, 8});
        expect(lane(row, 'position-y').keyedFrames, {8});
        expect(lane(row, 'position-y').valueLabel!(8), '6.00');
      });

      test('its header stands for the two: a key made, moved off and reset '
          'on it is each half\'s', () {
        final row = rowOf();
        tellApart(row);
        final header = row.kind == LayerKind.se
            ? seNameTagGroupLaneId
            : transformGroupHeaderLane.laneId;
        final span = TimelineLaneSelection(
          layerId: row.id,
          laneId: header,
          startIndex: 3,
          endIndexExclusive: 4,
        );

        s.laneVerbs.createLaneKeysForSelection(span);
        expect(trackOf(row).halves!.x.keys.keys, [3]);
        expect(trackOf(row).halves!.y.keys.keys, [3]);
        expect(trackOf(row).position.isEmpty, isTrue);

        type(row, 'position-x', 3, '-7');
        type(row, 'position-y', 3, '-9');
        s.selectFrameIndex(3);
        expect(s.laneVerbs.resetLaneGroup(row.id, header), isTrue);
        final halves = trackOf(row).halves!;
        expect(
          p(halves.x.keys[3]!.value, halves.y.keys[3]!.value),
          s.positionAtRest(row),
        );

        expect(s.laneVerbs.removeLaneKeysForSelection(span), isTrue);
        expect(trackOf(row).halves!.x.isEmpty, isTrue);
        expect(trackOf(row).halves!.y.isEmpty, isTrue);
      });
    });
  }

  test('the rails\' switch tells it apart and puts it together', () {
    final edits = sessionLaneEditCallbacks(
      s,
      frameIsGlobal: false,
      transformOptions: null,
    );
    edits.onTellApart!(cel(), apart: true);
    expect(trackOf(cel()).halves, isNotNull);
    edits.onTellApart!(cel(), apart: false);
    expect(trackOf(cel()).halves, isNull);
  });

  group('keys copied off one kind of position go on the other as the same '
      'place', () {
    late ToolbarPanelContext pill;
    setUp(() {
      s.selectLayer(cel().id);
      pill = TimelineToolbarPanelContext(s);
    });

    void standOn(String laneId, int frame) {
      s.selectFrameIndex(frame);
      s.standOnRow(LaneRowAddress(cel().id, laneId));
    }

    test('whole → told apart', () {
      type(cel(), 'position', 2, '10, 20');
      standOn(transformGroupHeaderLane.laneId, 2);
      pill.copyFrame();
      tellApart(cel());

      standOn(transformGroupHeaderLane.laneId, 9);
      pill.pasteIndependentFrame();
      expect(trackOf(cel()).halves!.x.keys[9]?.value, 10);
      expect(trackOf(cel()).halves!.y.keys[9]?.value, 20);

      standOn('position-y', 12);
      pill.pasteIndependentFrame();
      expect(trackOf(cel()).halves!.y.keys[12]?.value, 20);
      expect(trackOf(cel()).halves!.x.keys[12], isNull);
    });

    test('told apart → whole', () {
      type(cel(), 'position', 2, '10, 20');
      tellApart(cel());
      standOn(transformGroupHeaderLane.laneId, 2);
      pill.copyFrame();
      tellApart(cel(), apart: false);
      // The row stands elsewhere as the keys land: a half that is copied
      // stands by its own number, not there.
      type(cel(), 'position', 6, '500, 600');

      standOn('position', 9);
      pill.pasteIndependentFrame();
      expect(trackOf(cel()).position.keys[9]?.value, p(10, 20));
    });

    test('⛔a half alone goes on no whole position: one number is no place', () {
      type(cel(), 'position', 2, '10, 20');
      tellApart(cel());
      standOn('position-x', 2);
      pill.copyFrame();
      tellApart(cel(), apart: false);

      standOn('position', 9);
      expect(pill.canPasteIndependentFrame, isFalse);
    });

    test('🚨a half cut off a band takes its own keys and leaves the other '
        'half\'s', () {
      type(cel(), 'position', 2, '10, 20');
      tellApart(cel());
      final verbs = laneVerbsOf(s);
      final copy = verbs.keyCopyOf(
        TimelineLaneSelection(
          layerId: cel().id,
          laneId: 'position-x',
          startIndex: 0,
          endIndexExclusive: 9,
        ),
      )!;

      verbs.liftKeysOnRow(cel().id, copy, start: 0);
      expect(trackOf(cel()).halves!.x.isEmpty, isTrue);
      expect(trackOf(cel()).halves!.y.keys.keys, [2]);
    });
  });

  group('what holds the position goes on with the lanes that take its '
      'place', () {
    for (final (name, rowOf) in [
      ('a layer', cel),
      ('the camera', camera),
      ('an S row', sound),
    ]) {
      test('🎯$name: stood on, told apart, and one undo takes it back', () {
        final row = rowOf();
        final whole = LaneRowAddress(row.id, 'position');
        final half = LaneRowAddress(row.id, 'position-x');
        type(row, 'position', 2, '10, 20');
        s.standOnRow(whole);

        tellApart(row);
        expect(s.currentRow, half);
        expect(s.standing.currentRowListenable.value, half);

        s.undo();
        expect(trackOf(row).halves, isNull, reason: 'the one press');
        expect(s.currentRow, whole);
        expect(s.standing.currentRowListenable.value, whole);

        s.redo();
        expect(trackOf(row).halves, isNotNull);
        expect(s.currentRow, half);
      });
    }

    test('stood on its Y, put together, it is the position', () {
      tellApart(cel());
      s.standOnRow(LaneRowAddress(cel().id, 'position-y'));
      tellApart(cel(), apart: false);
      expect(s.currentRow, LaneRowAddress(cel().id, 'position'));
    });

    test('⛔another row\'s switch moves no stand and no selection', () {
      final whole = LaneRowAddress(cel().id, 'position');
      s.standOnRow(whole);
      s.rowSelection.value = [whole];
      tellApart(camera());
      expect(s.currentRow, whole);
      expect(s.rowSelection.value, [whole]);
    });

    test('the storyboard\'s rail, whichever cut\'s camera it shows', () {
      final first = s.requireActiveCut.id;
      s.cutVerbs.createCut();
      final second = s.requireActiveCut.id;
      expect(second, isNot(first), reason: '⛔premise');
      s.selectCut(first);
      final rail = trackCameraRowId(s.activeTrack.id);
      s.standOnRow(
        LaneRowAddress(rail, 'position'),
        panel: WorkingPanel.storyboard,
      );
      expect(s.currentRow, LaneRowAddress(rail, 'position'));

      tellApart(camera());
      expect(s.currentRow, LaneRowAddress(rail, 'position-x'));

      s.selectCut(second);
      expect(
        s.standing.storyboardStandingRow,
        LaneRowAddress(rail, 'position'),
        reason: 'this cut\'s camera has its position whole',
      );
    });

    test('a range of its keys', () {
      s.laneRangeSelection.value = TimelineLaneSelection(
        layerId: cel().id,
        laneId: 'position',
        startIndex: 1,
        endIndexExclusive: 4,
        laneIds: const ['position', 'scale'],
      );
      tellApart(cel());
      expect(
        s.laneRangeSelection.value,
        TimelineLaneSelection(
          layerId: cel().id,
          laneId: 'position-x',
          startIndex: 1,
          endIndexExclusive: 4,
          laneIds: const ['position-x', 'position-y', 'scale'],
        ),
      );
      tellApart(cel(), apart: false);
      expect(s.laneRangeSelection.value?.spanLaneIds, ['position', 'scale']);
    });

    test('the rows picked, a band of cells and the storyboard\'s', () {
      final row = LayerRowAddress(cel().id);
      LaneRowAddress lane(String laneId) => LaneRowAddress(cel().id, laneId);
      final whole = [row, lane('position'), lane('scale')];
      final apart = [
        row,
        lane('position-x'),
        lane('position-y'),
        lane('scale'),
      ];

      s.rowSelection.value = whole;
      tellApart(cel());
      expect(s.rowSelection.value, apart);
      tellApart(cel(), apart: false);
      expect(s.rowSelection.value, whole);

      s.frameRangeSelection.value = TimelineFrameRangeSelection(
        layerId: cel().id,
        startIndex: 0,
        endIndexExclusive: 3,
        rows: whole,
      );
      s.trackFrameRangeSelection.value = TrackFrameRangeSelection(
        trackId: s.activeTrack.id,
        anchorRow: lane('position'),
        startFrame: 0,
        endFrameExclusive: 3,
      );
      tellApart(cel());
      expect(s.frameRangeSelection.value?.rows, apart);
      expect(s.frameRangeSelection.value?.endIndexExclusive, 3);
      expect(s.trackFrameRangeSelection.value?.anchorRow, lane('position-x'));
      expect(s.trackFrameRangeSelection.value?.spanRows, [
        lane('position-x'),
        lane('position-y'),
      ]);
      expect(s.trackFrameRangeSelection.value?.endFrameExclusive, 3);
    });
  });

  test('🚨told apart, a key keeps the name its linked twin holds at the same '
      'value and gives up the one it would be moved by', () {
    void keyNamedA() => s.laneVerbs.updateLayerTransformTrack(
      cel().id,
      TransformTrack.empty().copyWith(
        position: PropertyTrack(
          keys: {2: PropertyKey(p(10, 20), name: 'A')},
        ),
      ),
    );
    keyNamedA();
    final first = s.requireActiveCut.id;
    s.cutVerbs.createLinkedCutFromActiveCut();
    final twin = s.requireActiveCut.id;
    expect(twin, isNot(first), reason: '⛔전제: the twin is stood in');
    keyNamedA();

    tellApart(cel());
    expect(trackOf(cel()).halves!.x.keys[2]?.name, 'A');
    expect(trackOf(cel()).halves!.y.keys[2]?.name, 'A');

    // The whole position is moved down in the other cut, where the twin's
    // halves are no lane of its name's.
    s.selectCut(first);
    type(cel(), 'position', 2, '10, 99');
    tellApart(cel());
    expect(trackOf(cel()).halves!.x.keys[2]?.name, 'A');
    expect(trackOf(cel()).halves!.y.keys[2]?.name, isNull);
    expect(trackOf(cel()).halves!.y.keys[2]?.value, 99);

    // And the X, one name still, moves on both.
    type(cel(), 'position-x', 2, '55');
    s.selectCut(twin);
    expect(trackOf(cel()).halves!.x.keys[2]?.value, 55);
    expect(trackOf(cel()).halves!.y.keys[2]?.value, 20);
  });

  test('⛔a range of a lane the row has not acts on nothing', () {
    final row = cel();
    type(row, 'position', 2, '10, 20');
    final gone = TimelineLaneSelection(
      layerId: row.id,
      laneId: 'position',
      startIndex: 0,
      endIndexExclusive: 9,
    );
    tellApart(row);
    final before = trackOf(row);

    expect(s.laneVerbs.removeLaneKeysForSelection(gone), isFalse);
    s.laneVerbs.createLaneKeysForSelection(gone);
    expect(trackOf(row), before);
  });
}
