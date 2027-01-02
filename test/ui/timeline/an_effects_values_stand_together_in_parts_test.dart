import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/effect_handle_places.dart';
import 'package:anicel/src/ui/session/effects_and_fx.dart'
    show ActiveRowChain;
import 'package:anicel/src/ui/session/lane_edit_subject.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show sizedAlong, startAlong;
import 'package:anicel/src/ui/timeline/canvas_path_lanes.dart';
import 'package:anicel/src/ui/timeline/effect_lane_editing.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:anicel/src/ui/timeline/lane_graph.dart';
import 'package:anicel/src/ui/timeline/lane_graph_seats.dart';
import 'package:anicel/src/ui/timeline/layer_rail_columns.dart'
    show LayerFoldTwirl;
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/timeline_current_row.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fx_plugin_file.dart';

/// 🗣️the-fx-system-grows-with-its-users-Q2 (유저 2026-12-29): 「sdk에서
/// 플러그인만드는쪽에서 직접 고를수있게」 — values that stand together do
/// under a header of their own, which is a header as every other: it folds,
/// it shows its values' keys, and a verb on it is a verb on what it heads
/// (`lanesUnder`) — no more than that.
void main() {
  Map<String, Object?> number(String id, {String? group}) => {
    'id': id,
    'kind': 'number',
    'label': id.toUpperCase(),
    'default': 10,
    'min': 0,
    'max': 100,
    'handle': 'bar',
    'group': ?group,
  };

  final halo = fxPluginDescriptionOf(
    'com.example.halo',
    name: 'Halo',
    groups: [
      {'id': 'light', 'label': 'Light'},
      {'id': 'shape', 'label': 'Shape'},
    ],
    params: [
      number('first'),
      number('radius', group: 'shape'),
      number('between'),
      {
        'id': 'center',
        'kind': 'point',
        'label': 'CENTER',
        'group': 'shape',
      },
      number('strength', group: 'light'),
    ],
  );
  const id = EffectId('fx-halo');
  LayerEffect keyed(LayerEffect effect, String lane, int frame, double value) =>
      effect.withParameter(
        lane,
        EffectParameter(
          value: 10,
          track: PropertyTrack<double>(keys: {frame: PropertyKey(value)}),
        ),
      );
  final plain = LayerEffect.defaults(
    id: id,
    kind: EffectKind.plugin,
    plugin: halo,
  );
  final effect = keyed(
    keyed(keyed(plain, 'radius', 3, 40), 'strength', 5, 50),
    'first',
    7,
    70,
  );
  final whole = effectGroupLaneId(id);
  final shape = effectLaneId(id, '@shape');
  final light = effectLaneId(id, '@light');
  final radius = effectLaneId(id, 'radius');
  final strength = effectLaneId(id, 'strength');

  List<PropertyLaneRow> rows({Set<String>? open}) => effectPropertyLanes(
    [effect],
    isExpanded: (header) => open == null || open.contains(header),
  );

  test('a part stands where the first of its values does, and heads them', () {
    expect([for (final row in rows()) (row.label, row.isGroupHeader)], [
      ('Halo', true),
      ('FIRST', false),
      ('Shape', true),
      ('RADIUS', false),
      ('CENTER', false),
      ('BETWEEN', false),
      ('Light', true),
      ('STRENGTH', false),
    ]);
    expect(
      [for (final row in rows()) if (row.headsAPart) row.laneId],
      [shape, light],
    );
  });

  test('it folds by itself, and with the effect', () {
    expect(
      [for (final row in rows(open: {whole, light})) row.label],
      ['Halo', 'FIRST', 'Shape', 'BETWEEN', 'Light', 'STRENGTH'],
    );
    expect(
      [for (final row in rows(open: {shape, light})) row.label],
      ['Halo'],
    );
  });

  test('its keys are its values\' keys, and no others\'', () {
    final keys = {for (final row in rows()) row.laneId: row.keyedFrames};
    expect(keys[whole], {3, 5, 7});
    expect(keys[shape], {3});
    expect(keys[light], {5});
    expect(effectLaneKeyFrames([effect], shape), {3});
    expect(effectLaneKeyFrames([effect], whole), {3, 5, 7});
  });

  test('a verb on it is a verb on its values', () {
    expect(effectLaneDisplayOrder(effect, part: '@shape'), [
      radius,
      effectLaneId(id, 'center'),
    ]);
    // Its reset leaves what it does not head.
    final reset = effectsWithGroupReset(
      [effect],
      laneId: shape,
      frameIndexes: const [3, 5, 7],
      keyedFramesOnly: true,
      paper: const CanvasSize(width: 100, height: 80),
    )!.single;
    double at(LayerEffect of, String lane, int frame) =>
        of.parameterOf(lane).track.keyAt(frame)!.value;
    expect(at(reset, 'radius', 3), 10);
    expect(at(reset, 'strength', 5), 50);
    expect(at(reset, 'first', 7), 70);
    // The canvas shows the paths and the marks of what it heads.
    expect(canvasPathLanesOn(shape, [effect]), [effectLaneId(id, 'center')]);
    expect(canvasPathLanesOn(light, [effect]), isEmpty);
    expect(effectBoxedOn([effect], shape)?.lane, '@shape');
    final marks = EffectHandlePlaces(
      halo.handles,
      layout: halo.layout,
      number: (_) => 10,
      point: (_) => CanvasPoint(x: 0, y: 0),
      paper: const CanvasSize(width: 100, height: 80),
    );
    List<String?> on(String? lane) => [
      for (final place in marks.shown(lane: lane)) place.handle.value,
    ];
    expect(on('@shape'), unorderedEquals(['radius', 'center']));
    expect(on('@light'), ['strength']);
    expect(on(null), hasLength(5));
  });

  test('⛔it is no effect: nothing that takes an effect by its header takes '
      'it by a part\'s', () {
    expect(parseEffectLaneId(shape)?.parameterId, isNotNull);
    expect(effectHeaderOf(shape), (effectId: id, part: '@shape'));
    expect(effectHeaderOf(whole), (effectId: id, part: null));
    expect(effectHeaderOf(radius), isNull);
    expect(effectHeaderLaneIds(effect), [whole, light, shape]);
  });

  test('stood on a value, its part and its effect are both lit', () {
    const layer = LayerId('cel');
    bool lit(String standsOn, String header) => currentRowIsInsideGroup(
      LaneRowAddress(layer, standsOn),
      layer,
      header,
      effects: [effect],
    );
    expect([lit(radius, shape), lit(radius, whole)], [true, true]);
    expect([lit(radius, light), lit(strength, shape)], [false, false]);
    // On the part's own row: the effect it is of, and not itself.
    expect([lit(shape, whole), lit(shape, shape)], [true, false]);
  });

  for (final axis in Axis.values) {
    // Its name alone stands in, behind a line (F-774). ↩️Its twirl went with
    // it.
    testWidgets('its twirl stands where its effect\'s does '
        '(${axis.name})', (tester) async {
      Future<double> twirlStart(PropertyLaneRow lane) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: sizedAlong(
                  axis,
                  along: 420,
                  across: 28,
                  child: TimelineLaneControlsRow(
                    layer: Layer(
                      id: const LayerId('cel'),
                      name: 'A',
                      frames: const [],
                    ),
                    lane: lane,
                    axis: axis,
                    metrics: TimelineGridMetrics.defaults,
                  ),
                ),
              ),
            ),
          ),
        );
        return startAlong(axis, tester.getRect(find.byType(LayerFoldTwirl)));
      }

      final [ofWhole, _, ofShape, ...] = rows();
      expect(await twirlStart(ofShape), await twirlStart(ofWhole));
    });
  }

  group('in its effect\'s graph', () {
    const row = LayerId('cel');
    final layer = Layer(
      id: row,
      name: 'A',
      frames: const [],
      effects: [effect],
    );
    final key = laneGroupKey(row, whole);
    final center = effectLaneId(id, 'center');

    TimelineGraphSeat seatOf({
      Set<String> selected = const {},
      Set<String>? open,
    }) => seatLaneGraphs(
      [
        for (final lane in rows(open: open))
          TimelineDisplayRow.lane(layer, lane, layerIndex: 0),
      ],
      LaneGraphsView(open: {key: const LaneGraph()}),
      selection: {for (final lane in selected) LaneRowAddress(row, lane)},
    )[1].graph!;

    List<String> drawn(TimelineGraphSeat seat, {String? standsOn}) =>
        laneGraphDrawnLanes(
          seat,
          standsOn == null ? null : LaneRowAddress(row, standsOn),
        );

    test('its row stands for the lanes under it, picked or stood on', () {
      expect(drawn(seatOf(selected: {shape})), [radius, center]);
      expect(drawn(seatOf(), standsOn: shape), [radius, center]);
      expect(drawn(seatOf(selected: {shape, strength})), [
        radius,
        center,
        strength,
      ]);
      expect(drawn(seatOf(), standsOn: radius), [radius]);
    });

    test('two graphs of the same lanes are not one where a lane has gone '
        'to another part', () {
      TimelineGraphSeat of(List<String> under) => TimelineGraphSeat(
        groupKey: key,
        graph: const LaneGraph(),
        lanes: [shape, radius, center],
        picked: const [],
        pinned: const [],
        parts: {shape: under},
      );
      expect(of([radius, center]), of([radius, center]));
      expect(of([radius]), isNot(of([radius, center])));
    });

    test('folded it shows none, and is no lane picked or stood on', () {
      final folded = {whole, light};
      final all = seatOf(open: folded).lanes;
      expect(all, contains(strength));
      expect(drawn(seatOf(open: folded, selected: {shape})), all);
      expect(drawn(seatOf(open: folded), standsOn: shape), all);
    });

    test('a pin of a value in a folded part still reaches every graph', () {
      final asked = <String>{};
      laneGraphLineAmong(
        laneGroupKey(row, radius),
        rows: [layer],
        lanesOf: (of, expanded) {
          asked.addAll(expanded);
          return const [];
        },
      );
      expect(asked, {key, laneGroupKey(row, shape)});
    });
  });

  group('on a session\'s row', () {
    late EditorSessionManager s;
    setUp(() {
      s = EditorSessionManager(initialProject: createDefaultProject());
      s.selectLayer(s.requireActiveCut.layers.first.id);
    });
    tearDown(() => s.dispose());

    /// [effect] added to the row stood on, and the id it goes by there.
    EffectId added() {
      s.effectsAndFx.addEffectCopies(const ActiveRowChain(), [effect]);
      return s.commitLayerById(s.activeLayerId!)!.effects.single.id;
    }

    test('🗣️F-396: an effect added is shown whole, its parts open', () {
      final own = added();
      expect(s.commitLayerById(s.activeLayerId!)!.expandedLaneGroups, {
        effectGroupLaneId(own),
        effectLaneId(own, '@shape'),
        effectLaneId(own, '@light'),
      });
      s.undo();
      expect(
        s.commitLayerById(s.activeLayerId!)!.expandedLaneGroups,
        isEmpty,
        reason: 'one undo takes the effect and folds what it opened',
      );
    });

    test('a verb over its row reaches its values alone', () {
      final own = added();
      final on = s.commitLayerById(s.activeLayerId!)!;
      expect(
        s.laneVerbs.laneVerbTargets(
          [effectLaneId(own, '@shape')],
          on: LaneEditSubject(
            transformTrack: on.transformTrack,
            effects: on.effects,
            commit: (_, _) {},
            preview: (_) => null,
          ),
        ),
        [effectLaneId(own, 'radius'), effectLaneId(own, 'center')],
      );
    });

    test('a part that folds takes who stood in it to its header', () {
      final row = s.activeLayerId!;
      final own = added();
      final header = effectLaneId(own, '@shape');
      s.standOnRow(LaneRowAddress(row, effectLaneId(own, 'radius')));
      s.handOffCurrentRowOnFold(row, laneId: effectLaneId(own, '@light'));
      expect(
        s.currentRow,
        LaneRowAddress(row, effectLaneId(own, 'radius')),
        reason: 'another part folded',
      );
      s.handOffCurrentRowOnFold(row, laneId: header);
      expect(s.currentRow, LaneRowAddress(row, header));
      s.handOffCurrentRowOnFold(row, laneId: effectGroupLaneId(own));
      expect(s.currentRow, LaneRowAddress(row, effectGroupLaneId(own)));
    });
  });
}
