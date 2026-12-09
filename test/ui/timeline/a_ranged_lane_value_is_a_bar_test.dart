import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart' show EffectKind;
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectLaneBar;
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/se_sound_lane_policy.dart'
    show panLaneBar;
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart';
import 'package:anicel/src/ui/widgets/drag_value_label.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';

/// **I-199 ③ — a number with a range is a bar, its form the room's.**
///
/// 🗣️I-199-Q1 (유저 2026-12-08): 「타임라인에도 큰 슬라이더 위젯 두는데
/// 작은슬라이더 버전 두고, 이펙트 패널은 자리 넓으니 큰 슬라이더 두는식. 즉
/// 내용들은 최대한 같고 겉모습 조작」.
void main() {
  final brightness = EffectKind.brightnessContrast.parameters.first;
  final layer = Layer(
    id: const LayerId('layer'),
    name: 'A',
    kind: LayerKind.animation,
    frames: const [],
  );

  PropertyLaneRow laneOf(LaneValueBar bar, {String text = '0'}) =>
      PropertyLaneRow(
        laneId: 'lane',
        label: 'Brightness',
        keyMarks: const {},
        valueLabel: (_) => text,
        bar: bar,
      );

  Future<List<String>> pump(
    WidgetTester tester,
    PropertyLaneRow lane, {
    double? width,
  }) async {
    final commits = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width ?? TimelineGridMetrics.defaults.railRowExtent,
              height: 40,
              child: TimelineLaneControlsRow(
                layer: layer,
                lane: lane,
                metrics: TimelineGridMetrics.defaults,
                width: width,
                laneEdit: PropertyLaneEditCallbacks(
                  onToggleKeyAt: (_, _, _) {},
                  onSetValue: (_, _, _, input) => commits.add(input),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return commits;
  }

  FieldSlider barOf(WidgetTester tester) =>
      tester.widget<FieldSlider>(find.byType(FieldSlider));

  testWidgets('an effect number with a range is a bar, not a number box — '
      'the settings bar where its column has the room, its name in the row '
      'and not again inside it', (tester) async {
    await pump(tester, laneOf(effectLaneBar(brightness)!));

    expect(find.byType(DragValueLabel), findsNothing);
    final bar = barOf(tester);
    expect((bar.min, bar.max), (-100.0, 100.0));
    expect(bar.label, 'Brightness', reason: 'the form with its ± and pencil');
    expect(bar.nameInside, isFalse);
  });

  testWidgets('a tap on the bar writes the number there, once', (
    tester,
  ) async {
    final commits = await pump(tester, laneOf(effectLaneBar(brightness)!));

    final track = find.byType(FieldSliderTrack);
    await tester.tapAt(tester.getTopLeft(track) + const Offset(1, 9));
    await tester.pumpAndSettle();

    expect(commits, hasLength(1));
    expect(
      brightness.clamp(double.parse(commits.single)),
      lessThan(-90),
      reason: 'the bar\'s left end is its minimum',
    );
  });

  testWidgets('a bar whose widest number and hands do not fit its column '
      'writes its number alone — the micro bar', (tester) async {
    final LaneValueBar huge = (
      min: 0,
      max: 1e15,
      unit: ' px',
      origin: null,
      read: double.tryParse,
      write: (value) => '$value',
      words: null,
    );
    await pump(tester, laneOf(huge));

    expect(barOf(tester).label, isNull);
  });

  testWidgets('the effects panel\'s wider row gives its spare room to the '
      'value: the bar grows, the name keeps the rail\'s', (tester) async {
    final rail = TimelineGridMetrics.defaults.railRowExtent;
    await pump(tester, laneOf(effectLaneBar(brightness)!));
    final railBar = tester.getSize(find.byType(FieldSlider)).width;

    await pump(tester, laneOf(effectLaneBar(brightness)!), width: rail + 200);

    expect(tester.getSize(find.byType(FieldSlider)).width, railBar + 200);
  });

  testWidgets('a pan bar fills out from its centre and writes its side', (
    tester,
  ) async {
    await pump(tester, laneOf(panLaneBar, text: 'L30'));

    final bar = barOf(tester);
    expect(bar.fillOrigin, 0);
    expect(bar.value, -30);
    expect(bar.valueTextBuilder!(-30, ''), 'L30');
  });
}
