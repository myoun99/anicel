import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:anicel/src/ui/timeline/axis_turn.dart' show sizedAlong;
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart';
import 'package:anicel/src/ui/widgets/angle_dial.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:anicel/src/ui/widgets/icon_button_box.dart' show FaceGround;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fx_plugin_file.dart';

/// 🗣️the-fx-system-grows-with-its-users-Q2 (유저 2026-12-29): a value an
/// effect does not read now is in the app's one off look on its row — the
/// row stays where it is, and can be set — and a value is taken hold of by
/// what its effect says: a bar, a dial, or its number alone.
void main() {
  const id = EffectId('fx');
  final layer = Layer(
    id: const LayerId('layer'),
    name: 'A',
    kind: LayerKind.animation,
    frames: const [],
  );

  PropertyLaneRow rowOf(LayerEffect effect, String lane) => effectPropertyLanes(
    [effect],
    isExpanded: (_) => true,
    valueAt: (effectId, parameter, time) =>
        effectParameterValueAtTime([effect], effectId, parameter, time),
  ).singleWhere((row) => row.laneId == effectLaneId(id, lane));

  Future<List<String>> pump(
    WidgetTester tester,
    PropertyLaneRow lane, {
    ValueNotifier<int?>? cursor,
    Axis axis = Axis.horizontal,
  }) async {
    final written = <String>[];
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
                layer: layer,
                lane: lane,
                axis: axis,
                metrics: TimelineGridMetrics.defaults,
                frameCursor: cursor,
                laneEdit: PropertyLaneEditCallbacks(
                  onToggleKeyAt: (_, _, _) {},
                  onSetValue: (_, _, _, input) => written.add(input),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return written;
  }

  // How much of the row's own pixels is left under the ground laid over
  // them, and that it is the ground the row stands on.
  double shown(WidgetTester tester) {
    final row = find.byType(TimelineLaneControlsRow);
    final ground = tester
        .widgetList<FaceGround>(
          find.descendant(of: row, matching: find.byType(FaceGround)),
        )
        .first
        .ground;
    final over = tester
        .widgetList<DecoratedBox>(
          find.descendant(of: row, matching: find.byType(DecoratedBox)),
        )
        .where((box) => box.position == DecorationPosition.foreground)
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .map((decoration) => decoration.color)
        .nonNulls
        .toList();
    for (final cover in over) {
      expect(cover.withValues(alpha: 1), ground!.withValues(alpha: 1));
    }
    return over.fold(1, (left, cover) => left * (1 - cover.a));
  }

  for (final axis in Axis.values) {
    testWidgets('a circle\'s second radius is off while the circle has one, '
        'at each frame by itself (${axis.name})', (tester) async {
      final circle = LayerEffect.defaults(id: id, kind: EffectKind.circle);
      // One radius till frame 4, two from it.
      final keyed = circle.withParameter(
        'circleEdge',
        circle
            .parameterOf('circleEdge')
            .copyWith(
              track: PropertyTrack<double>(
                keys: {0: const PropertyKey(0), 4: const PropertyKey(1)},
              ),
            ),
      );
      final row = rowOf(keyed, 'circleEdgeRadius');
      expect([for (final frame in [0, 3, 4, 9]) row.readAt!(frame)], [
        false,
        false,
        true,
        true,
      ]);
      expect(
        rowOf(keyed, 'circleRadius').readAt,
        isNull,
        reason: 'read whatever the edge is',
      );

      final cursor = ValueNotifier<int?>(0);
      addTearDown(cursor.dispose);
      await pump(tester, row, cursor: cursor, axis: axis);
      final stood = tester.getRect(find.byType(TimelineLaneControlsRow));
      expect(shown(tester), closeTo(AppColors.offAlpha, 1e-6));
      cursor.value = 4;
      await tester.pumpAndSettle();
      expect(shown(tester), 1);
      expect(tester.getRect(find.byType(TimelineLaneControlsRow)), stood);
    });
  }

  testWidgets('⛔off is not shut: it can be set before it is read', (
    tester,
  ) async {
    final circle = LayerEffect.defaults(id: id, kind: EffectKind.circle);
    final row = rowOf(circle, 'circleEdgeRadius');
    final written = await pump(tester, row);
    expect(shown(tester), closeTo(AppColors.offAlpha, 1e-6));
    await tester.tapAt(tester.getCenter(find.byType(FieldSlider)));
    await tester.pumpAndSettle();
    expect(written, hasLength(1));
  });

  group('a value is taken hold of by what its effect says', () {
    Map<String, Object?> said(String kind, String? look) => {
      'id': 'turn',
      'kind': kind,
      'label': 'Turn',
      'default': 90,
      'min': 0,
      'max': 360,
      'look': ?look,
    };
    for (final (kind, look, bars, dials) in [
      ('number', null, 1, 0),
      ('number', 'slider', 1, 0),
      ('number', 'value', 0, 0),
      ('angle', null, 0, 1),
      ('angle', 'dial', 0, 1),
      ('angle', 'slider', 1, 0),
      ('angle', 'value', 0, 0),
    ]) {
      testWidgets('$kind said ${look ?? 'nothing'}', (tester) async {
        final effect = LayerEffect.defaults(
          id: id,
          kind: EffectKind.plugin,
          plugin: fxPluginDescriptionOf('halo', params: [said(kind, look)]),
        );
        await pump(tester, rowOf(effect, 'turn'));
        expect(find.byType(FieldSlider), findsNWidgets(bars));
        expect(find.byType(AngleDial), findsNWidgets(dials));
        expect(find.textContaining('90'), findsWidgets);
      });
    }

    testWidgets('an angle\'s bar writes an angle', (tester) async {
      final effect = LayerEffect.defaults(
        id: id,
        kind: EffectKind.plugin,
        plugin: fxPluginDescriptionOf(
          'halo',
          params: [said('angle', 'slider')],
        ),
      );
      final written = await pump(tester, rowOf(effect, 'turn'));
      final bar = tester.widget<FieldSlider>(find.byType(FieldSlider));
      expect((bar.value, bar.min, bar.max, bar.unit), (90, 0, 360, '°'));
      bar.onChanged!(180);
      bar.onChangeEnd!(180);
      final spec = effect.specOf('turn')!;
      expect(parseEffectLaneValue(spec, written.single), 180);
    });
  });
}
