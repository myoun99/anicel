import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/text/vertical_writing_text.dart';
import 'package:anicel/src/ui/timeline/axis_turn.dart';
import 'package:anicel/src/ui/timeline/effect_lane_editing.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:anicel/src/ui/timeline/layer_kind_icon.dart';
import 'package:anicel/src/ui/timeline/layer_rail_columns.dart'
    show LayerFoldTwirl, layerRailGuideWidth;
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/timeline_current_row.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️the-fx-system-grows-with-its-users-Q3 (유저 2026-12-29): a folder of
/// effects is a header over theirs, as the layers' is over rows: it folds
/// them, it shows their keys, and a verb on it is a verb on them.
void main() {
  const folder = EffectId('f');
  const inner = EffectId('g');
  const blur = EffectId('blur');
  const deep = EffectId('deep');
  const last = EffectId('last');

  LayerEffect keyed(EffectId id, EffectId? inside, int frame, double value) =>
      LayerEffect(
        id: id,
        kind: EffectKind.blur,
        folderId: inside,
        parameters: {
          'blurriness': EffectParameter(
            value: 0,
            track: PropertyTrack<double>(keys: {frame: PropertyKey(value)}),
          ),
        },
      );

  final chain = [
    LayerEffect(id: folder, kind: EffectKind.folder, name: 'Glow up'),
    keyed(blur, folder, 3, 30).copyWith(name: 'Haze'),
    LayerEffect(id: inner, kind: EffectKind.folder, folderId: folder),
    keyed(deep, inner, 5, 50),
    keyed(last, null, 7, 70),
  ];
  final all = {
    for (final effect in chain) effectGroupLaneId(effect.id),
  };

  List<PropertyLaneRow> rows({Set<String>? open}) => effectPropertyLanes(
    chain,
    isExpanded: (open ?? all).contains,
    rowHasBlocks: true,
  );
  List<PropertyLaneRow> headers({Set<String>? open}) => [
    for (final row in rows(open: open))
      if (row.isGroupHeader) row,
  ];

  test('🎯its header is over theirs, each a step in, and says how many it '
      'holds; a named effect says what it is', () {
    expect(
      [for (final row in headers()) (row.label, row.depth, row.aside)],
      [
        ('Glow up', 0, '2'),
        ('Haze', 1, 'Gaussian Blur'),
        ('Folder', 1, '1'),
        ('Gaussian Blur', 2, null),
        ('Gaussian Blur', 0, null),
      ],
    );
    expect(
      [for (final row in headers()) row.headsAFolder],
      [true, false, true, false, false],
    );
  });

  test('it folds what it holds, however deep, and nothing else', () {
    List<String> open(Set<EffectId> ids) => [
      for (final row in headers(
        open: {for (final id in ids) effectGroupLaneId(id)},
      ))
        row.laneId,
    ];
    String at(EffectId id) => effectGroupLaneId(id);
    expect(open({folder}), [at(folder), at(blur), at(inner), at(last)]);
    expect(open({inner, blur}), [at(folder), at(last)]);
    expect(open({folder, inner}), [for (final effect in chain) at(effect.id)]);
  });

  test('its keys are theirs, and a reset of it theirs', () {
    final keys = {for (final row in headers()) row.laneId: row.keyedFrames};
    expect(keys[effectGroupLaneId(folder)], {3, 5});
    expect(keys[effectGroupLaneId(inner)], {5});
    expect(effectLaneKeyFrames(chain, effectGroupLaneId(folder)), {3, 5});
    final reset = effectsWithGroupReset(
      chain,
      laneId: effectGroupLaneId(folder),
      frameIndexes: const [3, 5, 7],
      keyedFramesOnly: true,
      paper: const CanvasSize(width: 100, height: 100),
    )!;
    double at(int index, int frame) =>
        reset[index].parameterOf('blurriness').track.keyAt(frame)!.value;
    expect((at(1, 3), at(3, 5), at(4, 7)), (0, 0, 70));
    expect(
      effectsWithGroupReset(
        reset,
        laneId: effectGroupLaneId(inner),
        frameIndexes: const [5],
        paper: const CanvasSize(width: 100, height: 100),
      ),
      isNull,
      reason: 'nothing left to reset',
    );
  });

  test('⛔it has no graph, no basis and no value of its own', () {
    for (final row in headers().where((row) => row.headsAFolder)) {
      expect(row.headsAGraph, isFalse);
      expect(row.groupBasis, isNull);
    }
    expect(headers()[1].headsAGraph, isTrue);
    expect(headers()[1].groupBasis, isNotNull);
  });

  test('stood in it, its header is lit; off, nothing in it is touched on '
      'the canvas', () {
    const layer = LayerId('cel');
    final value = effectLaneId(deep, 'blurriness');
    bool lit(String header) => currentRowIsInsideGroup(
      LaneRowAddress(layer, value),
      layer,
      header,
      effects: chain,
    );
    expect(lit(effectGroupLaneId(folder)), isTrue);
    expect(lit(effectGroupLaneId(inner)), isTrue);
    expect(lit(effectGroupLaneId(blur)), isFalse);
    expect(effectBoxedOn(chain, value), isNotNull, reason: '⛔premise');
    expect(
      effectBoxedOn([
        chain.first.copyWith(enabled: false),
        ...chain.skip(1),
      ], value),
      isNull,
    );
  });

  // Along the rail a line, down a column letters that stand.
  Finder nameOf(PropertyLaneRow lane) => find.byWidgetPredicate(
    (widget) => switch (widget) {
      Text(:final data) => data == lane.label,
      VerticalWritingText(:final text) => text == lane.label,
      _ => false,
    },
  );

  for (final axis in Axis.values) {
    // ↩️Its twirl stood in with it, a step for each (F-774).
    testWidgets('its row wears the folder\'s glyph, and its name is a step in '
        'for each it stands in, its twirl in one place (${axis.name})', (
      tester,
    ) async {
      Future<({double twirl, double name})> placesOf(
        PropertyLaneRow lane,
      ) async {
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
        expect(tester.takeException(), isNull);
        expect(
          find.byIcon(layerKindIcon(LayerKind.folder)),
          lane.headsAFolder ? findsOneWidget : findsNothing,
        );
        if (lane.headsAFolder) {
          final glyph = find.byIcon(layerKindIcon(LayerKind.folder));
          expect(
            startAlong(axis, tester.getRect(nameOf(lane))) -
                endAlong(axis, tester.getRect(glyph)),
            greaterThanOrEqualTo(4),
            reason: 'it stands clear of the name',
          );
        }
        final name = lane.headsAFolder
            ? find.byIcon(layerKindIcon(LayerKind.folder))
            : nameOf(lane);
        return (
          twirl: startAlong(axis, tester.getRect(find.byType(LayerFoldTwirl))),
          name: startAlong(axis, tester.getRect(name)),
        );
      }

      final places = [for (final row in headers()) await placesOf(row)];
      expect({for (final place in places) place.twirl}, hasLength(1));
      final one = places[1].name - places.first.name;
      expect(one, greaterThan(0));
      expect(
        [for (final place in places) place.name - places.first.name],
        [0, one, one, one + layerRailGuideWidth, 0],
      );
    });
  }

  testWidgets('a long name and what it is share the header\'s room', (
    tester,
  ) async {
    final [_, haze, ...] = headers();
    expect(haze.aside, isNotNull, reason: '⛔premise');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 420,
              height: 28,
              child: TimelineLaneControlsRow(
                layer: Layer(
                  id: const LayerId('cel'),
                  name: 'A',
                  frames: const [],
                ),
                lane: haze,
                axis: Axis.horizontal,
                metrics: TimelineGridMetrics.defaults,
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getRect(find.text('Haze')).right,
      lessThan(tester.getRect(find.text('Gaussian Blur')).left),
    );
  });
}
