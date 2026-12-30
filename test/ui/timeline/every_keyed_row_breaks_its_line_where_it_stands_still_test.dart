import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_pressure_curve.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/drawn_value.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/se_name_tag.dart';
import 'package:anicel/src/models/se_sound.dart';
import 'package:anicel/src/models/tone_curve.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/reference_lane_policy.dart';
import 'package:anicel/src/ui/timeline/scale_lane_form.dart';
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart';
import 'package:anicel/src/ui/timeline/se_sound_lane_policy.dart';
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart';
import 'package:anicel/src/ui/timeline/transform_lane_policy.dart';

/// 🗣️유저 2026-12-02 (Q1 「키 행 전부」): 「이걸 fx의 기본 규칙으로」 — the
/// line between a row's keys runs where its value moves, on every row a key
/// moves. Each family's header and every member, keyed on 1f · 6f · 15f ·
/// 24f and standing still from 6f to 15f: a run to each stretch it moves
/// along, none over the stop — what it draws ([timelineKeysLineStretches]).
/// The camera's own pins are `a_camera_standing_still_has_no_line_test`.
void main() {
  // Frames 0 · 5 · 14 · 23 are the sheet's 1f · 6f · 15f · 24f.
  PropertyTrack<T> stops<T>(T from, T stop, T to) => PropertyTrack<T>()
      .withKey(0, from)
      .withKey(5, stop)
      .withKey(14, stop)
      .withKey(23, to);
  PropertyTrack<double> numbers() => stops(0.0, 1.0, 2.0);
  PropertyTrack<CanvasPoint> places() => stops(
    CanvasPoint(x: 0, y: 0),
    CanvasPoint(x: 9, y: 0),
    CanvasPoint(x: 18, y: 0),
  );
  ToneCurve through(double y) => ToneCurve([
    const BrushCurvePoint(0, 0),
    BrushCurvePoint(0.5, y),
    const BrushCurvePoint(1, 1),
  ]);
  PropertyTrack<DrawnValue> drawings() =>
      stops(through(0.3), through(0.5), through(0.7));
  const broken = [(first: 0, last: 5), (first: 14, last: 23)];

  /// Every lane of [lanes] that holds a key draws [broken].
  void expectBroken(List<PropertyLaneRow> lanes) {
    final keyed = [
      for (final lane in lanes)
        if (lane.keyMarks.isNotEmpty) lane,
    ];
    expect(keyed, isNotEmpty, reason: '⛔전제: a lane keyed');
    for (final lane in keyed) {
      expect(timelineKeysLineStretches(lane), broken, reason: lane.laneId);
    }
  }

  test('a layer\'s Transform: its header and every lane', () {
    final track = TransformTrack.empty().copyWith(
      position: places(),
      rotation: numbers(),
      opacity: numbers(),
    );
    expectBroken([
      transformUnionHeader(track: track, expanded: true),
      ...transformPropertyLanes(track, scaleForm: const TwoScales()),
    ]);
  });

  test('a reference\'s header', () {
    expectBroken([
      referenceGroupHeader(
        TransformTrack.empty().copyWith(rotation: numbers()),
        expanded: false,
      ),
    ]);
  });

  for (final kind in effectKindsAddedAlone) {
    test('${kind.name}: the header and every member', () {
      final effect = LayerEffect(
        id: const EffectId('e'),
        kind: kind,
        parameters: {
          for (final spec in kind.parameters)
            spec.id: EffectParameter(track: numbers()),
        },
        colors: {
          for (final spec in kind.parameters)
            spec.id: stops(0xFF000000, 0xFF0000FF, 0xFFFFFFFF),
        },
        handDrawn: {
          for (final spec in kind.parameters) spec.id: drawings(),
        },
        stand: TransformTrack.empty().copyWith(
          position: places(),
          scale: places(),
        ),
        points: {
          for (final spec in kind.parameters)
            spec.id: TransformTrack.empty().copyWith(position: places()),
        },
      );
      final lanes = effectPropertyLanes([effect], isExpanded: (_) => true);
      expect(lanes.first.isGroupHeader, isTrue, reason: '⛔전제');
      expectBroken(lanes);
    });
  }

  SeNameTagPose posed(TransformTrack track) =>
      (track: track, enabled: true, basis: null, lanes: const []);

  test('the name tag: the header and the member keyed', () {
    final tag = SeNameTag(track: SeNameTagTrack(fontSize: numbers()));
    final lanes = seNameTagPropertyLanes(
      tag,
      expanded: true,
      resolveAt: (_) => tag,
      pose: posed(TransformTrack.empty()),
    );
    expect(lanes.first.isGroupHeader, isTrue, reason: '⛔전제');
    expectBroken(lanes);
  });

  test('the name tag\'s header over its pose\'s keys', () {
    const tag = SeNameTag();
    expectBroken(
      seNameTagPropertyLanes(
        tag,
        expanded: false,
        resolveAt: (_) => tag,
        pose: posed(TransformTrack.empty().copyWith(rotation: numbers())),
      ),
    );
  });

  test('the sound: the header, the Volume and the Pan', () {
    final lanes = seSoundPropertyLanes(
      SeSound(volume: numbers(), pan: stops(-1.0, 0.0, 1.0)),
      expanded: true,
      soundAt: null,
    );
    expect(lanes, hasLength(3), reason: '⛔전제');
    expectBroken(lanes);
  });

  test("the sound's header runs wherever either lane moves — the Pan's "
      "move over the Volume's stop", () {
    final header = seSoundPropertyLanes(
      SeSound(
        volume: numbers(),
        pan: PropertyTrack<double>().withKey(5, -1.0).withKey(14, 1.0),
      ),
      expanded: false,
      soundAt: null,
    ).single;
    expect(timelineKeysLineStretches(header), [(first: 0, last: 23)]);
  });
}
