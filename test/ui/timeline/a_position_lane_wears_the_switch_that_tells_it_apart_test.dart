import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart';

import '../../helpers/app_icon_button_probe.dart';

/// THE SWITCH THAT TELLS A POSITION APART stands on the lane where a Scale
/// wears its chain — on the position off, on each of its halves on (card
/// `a-position-splits-into-its-x-and-its-y`). This half is the ROW; what a
/// press does to the row's keys is the session's
/// (`a_position_is_told_apart_by_its_switch_test`).
void main() {
  final layer = Layer(id: const LayerId('sc'), name: 'S', frames: const []);

  PropertyLaneRow lane(bool? apart) => PropertyLaneRow(
    laneId: 'position',
    label: 'Position',
    keyMarks: const {},
    valueLabel: (_) => '150, 80',
    apart: apart,
  );

  Future<List<bool>> pumpRow(
    WidgetTester tester, {
    required bool? apart,
    Axis axis = Axis.horizontal,
    bool offered = true,
  }) async {
    final presses = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: TimelineLaneControlsRow(
              layer: layer,
              lane: lane(apart),
              metrics: TimelineGridMetrics.defaults,
              axis: axis,
              keyPrefix: 'timeline',
              width: axis == Axis.horizontal
                  ? 600
                  : TimelineGridMetrics.defaults.layerRowHeight,
              height: axis == Axis.horizontal ? 40 : 600,
              laneEdit: PropertyLaneEditCallbacks(
                onToggleKeyAt: (_, _, _) {},
                onSetValue: (_, _, _, _) {},
                onTellApart: offered
                    ? (_, {required apart}) => presses.add(apart)
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return presses;
  }

  final button = find.byKey(
    const ValueKey<String>('timeline-lane-apart-sc-position'),
  );

  for (final axis in Axis.values) {
    testWidgets('$axis: off on the position whole and on on a half, it asks '
        'for the other on the press', (tester) async {
      for (final apart in [false, true]) {
        final presses = await pumpRow(tester, apart: apart, axis: axis);
        expect(tester.appIconButton(button).isSelected, apart);
        expect(
          tester.appIconButton(button).tooltip,
          AppText.strings.tlLaneTellApart,
        );

        final gesture = await tester.startGesture(
          tester.getCenter(button),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(presses, [!apart], reason: 'on the DOWN');
        await gesture.up();
        await tester.pump();
        expect(presses, [!apart], reason: 'and once');
      }
    });
  }

  testWidgets('⛔a lane with nothing to tell apart wears none, and neither '
      'does a rail that tells none apart', (tester) async {
    await pumpRow(tester, apart: null);
    expect(button, findsNothing);
    await pumpRow(tester, apart: false, offered: false);
    expect(button, findsNothing);
  });

  testWidgets('it takes its room from the NAME: the value stays in the column '
      'every lane has it in', (tester) async {
    final value = find.byKey(
      const ValueKey<String>('timeline-lane-value-sc-position'),
    );
    await pumpRow(tester, apart: null);
    final bare = tester.getRect(value);
    await pumpRow(tester, apart: false);
    expect(tester.getRect(value), bare);
    expect(tester.getRect(button).right, lessThanOrEqualTo(bare.left));
    expect(tester.takeException(), isNull);
  });
}
