import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/position_told_apart.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/transform_track.dart';

/// A position TOLD APART into its X and its Y, and put together again —
/// After Effects' Separate Dimensions (card
/// `a-position-splits-into-its-x-and-its-y`, 🗣️유저 2026-12-20 「ae가
/// 기준이니까 추천대로」).
void main() {
  CanvasPoint p(double x, double y) => CanvasPoint(x: x, y: y);
  final rest = p(960, 540);
  NamedKeyValue<Object?>? free(TransformPropertyId _, String _) => null;

  TransformTrack whole(Map<int, PropertyKey<CanvasPoint>> keys) =>
      TransformTrack.empty().copyWith(position: PropertyTrack(keys: keys));
  TransformTrack apart(TransformTrack track) =>
      positionToldApart(track, heldElsewhere: free);
  TransformTrack together(TransformTrack track) =>
      positionPutTogether(
        track,
        rest: rest,
        frames: 24,
        heldElsewhere: free);

  TransformPose at(TransformTrack track, double time) => track.resolveAtTime(
    time: time,
    orElse: () => TransformPose(center: rest),
  );
  void playsTheSame(TransformTrack a, TransformTrack b, {required int last}) {
    for (var half = 0; half <= last * 2; half += 1) {
      final (one, other) = (at(a, half / 2).center, at(b, half / 2).center);
      expect(one.x, closeTo(other.x, 1e-6), reason: 'x at ${half / 2}');
      expect(one.y, closeTo(other.y, 1e-6), reason: 'y at ${half / 2}');
    }
  }

  test('each key is one of the X and one of the Y, on its frame, with its '
      'sides and its name', () {
    const ease = EaseSide(influence: 0.6, speed: 2);
    final track = apart(
      whole({
        2: PropertyKey(p(10, 20), outgoing: ease, name: 'A'),
        9: PropertyKey(p(30, -5), incoming: ease, outgoing: KeyExit.hold),
      }),
    );

    expect(track.position.isEmpty, isTrue);
    expect(track.halves!.x.keys, {
      2: const PropertyKey(10.0, outgoing: ease, name: 'A'),
      9: const PropertyKey(30.0, incoming: ease, outgoing: KeyExit.hold),
    });
    expect(track.halves!.y.keys, {
      2: const PropertyKey(20.0, outgoing: ease, name: 'A'),
      9: const PropertyKey(-5.0, incoming: ease, outgoing: KeyExit.hold),
    });
  });

  test('🎯a straight way eased, thrown and held plays the same told apart, '
      'and the same again put together', () {
    final track = whole({
      0: PropertyKey(
        p(0, 100),
        outgoing: const EaseSide(influence: 0.7, speed: 0),
      ),
      12: PropertyKey(
        p(300, 40),
        incoming: const EaseSide(influence: 0.2, speed: 3),
        outgoing: KeyExit.hold,
      ),
      20: PropertyKey(p(-50, 80)),
      31: PropertyKey(p(10, 80)),
    });

    playsTheSame(apart(track), track, last: 34);
    expect(together(apart(track)), track);
  });

  test('told apart with no key it stands where it stood, and stays apart — '
      'in a file too', () {
    final track = apart(TransformTrack.empty());

    expect(track.halves, isNotNull);
    expect(track.isEmpty, isTrue);
    expect(track.isUntouched, isFalse, reason: 'or a file would leave it out');
    expect(track.poses, isFalse);
    expect(at(track, 5).center, rest);
    expect(track == TransformTrack.empty(), isFalse);
    expect(
      TransformTrack.fromJson(
        jsonDecode(jsonEncode(track.toJson())) as Map<String, dynamic>,
      ),
      track,
    );
  });

  test('a file keeps the two halves\' keys as they are', () {
    final track = apart(
      whole({3: PropertyKey(p(1, 2), name: 'A'), 7: PropertyKey(p(3, 4))}),
    ).copyWith(positionX: PropertyTrack<double>().withKey(5, 8));

    final json = jsonDecode(jsonEncode(track.toJson())) as Map<String, dynamic>;
    expect(json.keys, unorderedEquals(['position', 'positionX', 'positionY']));
    expect(TransformTrack.fromJson(json), track, reason: 'read off the halves');
  });

  // 1.0.0 went public before the two (format 41): it passes them over, and
  // read no position it would stand the picture in the middle of its canvas
  // — a value shown wrong, not one it says it cannot show.
  group('🚨a build from before the two reads where the row stands', () {
    TransformTrack before(Map<String, dynamic> json) => TransformTrack.fromJson({
      for (final MapEntry(:key, :value)
          in (jsonDecode(jsonEncode(json)) as Map<String, dynamic>).entries)
        if (key != 'positionX' && key != 'positionY') key: value,
    });

    test('keyed alike it plays the same', () {
      final track = apart(
        whole({
          0: PropertyKey(p(0, 100), outgoing: const EaseSide(influence: 0.7)),
          12: PropertyKey(p(300, 40), outgoing: KeyExit.hold),
          20: PropertyKey(p(-50, 80), name: 'A'),
        }),
      );
      playsTheSame(before(track.toJson()), track, last: 22);
      expect(before(track.toJson()).position.namedKeysByFrame, {20: 'A'});
    });

    test('keyed on frames of their own it stands on every one of them', () {
      final track = TransformTrack.empty().withPositionHalves((
        x: PropertyTrack<double>().withKey(0, 0).withKey(10, 100),
        y: PropertyTrack<double>().withKey(5, 7).withKey(20, 40),
      ));
      for (final frame in [0, 5, 10, 20]) {
        expect(
          at(before(track.toJson()), frame.toDouble()).center,
          at(track, frame.toDouble()).center,
        );
      }
    });

    test('one keyed alone takes the other\'s rest from the cut that saves it '
        '— a layer\'s and the camera\'s — and says nothing where no one '
        'knows it', () {
      final track = TransformTrack.empty().withPositionHalves((
        x: PropertyTrack<double>().withKey(0, 0).withKey(10, 100),
        y: PropertyTrack.empty(),
      ));
      final cut = Cut(
        id: const CutId('cut'),
        name: 'cut',
        duration: 24,
        canvasSize: const CanvasSize(width: 1920, height: 1080),
        layers: [
          Layer(
            id: const LayerId('a'),
            name: 'A',
            frames: const [],
            transformTrack: track,
          ),
        ],
        camera: CutCamera.fromTrack(track),
      );
      final json = cut.toJson();
      for (final saved in [
        ((json['layers'] as List).single as Map<String, dynamic>)['transform'],
        json['camera'],
      ]) {
        playsTheSame(before(saved as Map<String, dynamic>), track, last: 12);
      }
      final again = Cut.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
      );
      expect(
        again.layers
            .firstWhere((layer) => layer.id == const LayerId('a'))
            .transformTrack,
        track,
      );
      expect(again.camera.track, track);
      expect(track.toJson(), isNot(contains('position')));
    });
  });


  group('put together', () {
    test('every frame either half is keyed on keys where the two stood', () {
      final track = TransformTrack.empty().withPositionHalves((
        x: PropertyTrack<double>().withKey(0, 0).withKey(10, 100),
        y: PropertyTrack<double>().withKey(5, 7),
      ));

      final keys = together(track).position.keys;
      expect(keys.keys, [0, 5, 10]);
      expect(keys[0]!.value, p(0, 7));
      expect(keys[5]!.value, at(track, 5).center);
      expect(keys[10]!.value, p(100, 7));
    });

    test('a half with no key stands at rest, and the other\'s sides are the '
        'key\'s', () {
      const ease = EaseSide();
      final track = TransformTrack.empty().withPositionHalves((
        x: PropertyTrack(
          keys: {
            0: const PropertyKey(0.0, outgoing: ease),
            8: const PropertyKey(90.0, incoming: ease),
          },
        ),
        y: PropertyTrack.empty(),
      ));

      final joined = together(track);
      expect(joined.position.keys[0]!.value, p(0, rest.y));
      expect(joined.position.keys[0]!.outgoing, ease);
      playsTheSame(joined, track, last: 10);
    });

    test('sides the halves do not agree on run straight', () {
      final track = TransformTrack.empty().withPositionHalves((
        x: PropertyTrack(
          keys: {0: const PropertyKey(0.0, outgoing: KeyExit.hold)},
        ),
        y: PropertyTrack(
          keys: {0: const PropertyKey(0.0, outgoing: EaseSide())},
        ),
      ));

      expect(together(track).position.keys[0]!.outgoing, KeySide.linear);
    });

    test('⛔one name, one value: a name the halves keyed apart gives to two '
        'places is given up', () {
      final track = TransformTrack.empty().withPositionHalves((
        x: PropertyTrack(
          keys: {
            0: const PropertyKey(5.0, name: 'A'),
            10: const PropertyKey(5.0, name: 'A'),
          },
        ),
        y: PropertyTrack(
          keys: {4: const PropertyKey(0.0), 8: const PropertyKey(100.0)},
        ),
      ));

      expect(together(track).position.keyNames, isEmpty);
    });
  });

  test('a name another row holds at another value is given up, one it holds '
      'at this value kept', () {
    final track = whole({
      0: PropertyKey(p(1, 2), name: 'A'),
      5: PropertyKey(p(3, 4), name: 'B'),
    });
    final told = positionToldApart(
      track,
      heldElsewhere: (property, name) => switch ((property, name)) {
        (TransformPropertyId.positionX, 'A') => const PropertyKey(1.0).held,
        (TransformPropertyId.positionY, 'A') => const PropertyKey(9.0).held,
        _ => null,
      },
    );

    expect(told.halves!.x.namedKeysByFrame, {0: 'A', 5: 'B'});
    expect(told.halves!.y.namedKeysByFrame, {5: 'B'});
  });

  test('a position is keyed whole or told apart, never both', () {
    expect(
      () => TransformTrack.properties(
        anchorPoint: PropertyTrack.empty(),
        position: PropertyTrack<CanvasPoint>().withKey(0, p(1, 1)),
        halves: (x: PropertyTrack.empty(), y: PropertyTrack.empty()),
        scale: PropertyTrack.empty(),
        rotation: PropertyTrack.empty(),
        opacity: PropertyTrack.empty(),
      ),
      throwsA(isA<AssertionError>()),
    );
  });

  test('its lanes are the two in the place of the one, and a pose keyed on '
      'it keys both', () {
    final track = apart(whole({0: PropertyKey(p(1, 2))}));
    expect(track.lanes, hasLength(6));
    expect(track.lanes.sublist(1, 3), [track.halves!.x, track.halves!.y]);

    final posed = track.withPositionKeyed(4, p(8, 9));
    expect(posed.halves!.x.keys[4]!.value, 8);
    expect(posed.halves!.y.keys[4]!.value, 9);
    expect(posed.keyframeAt(4)!.center, p(8, 9));
    expect(posed.withoutKeyframe(4), track);
  });

  test('a named key of one half moves its own half alone', () {
    final before = apart(
      whole({
        0: PropertyKey(p(1, 2), name: 'A'),
        5: PropertyKey(p(1, 2), name: 'A'),
      }),
    );
    final after = before.copyWith(
      positionX: before.halves!.x.withKey(0, 50),
    );

    final changes = transformNamedKeyChanges(before, after);
    expect(changes.positionX.keys, ['A']);
    expect(changes.positionY, isEmpty);
    expect(changes.position, isEmpty);
    final linked = transformTrackWithNamedKeys(after, changes);
    expect(linked.halves!.x.keys[5]!.value, 50);
    expect(linked.halves!.y.keys[5]!.value, 2);
  });
}
