import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_reference.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/se_name_tag.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/playback/still_stretches.dart';

import '../../helpers/a_plugin_that_shifts.dart'
    show shiftingFxPluginDescription;

/// Where a cut's rows — or a track's — may show another thing than at the
/// frame before (card a-long-films-conte-play-stands-still-as-the-window-is-
/// let-go-past): each block's start and end, and every frame where a row
/// could move by itself.
void main() {
  Layer row(
    String id,
    Map<int, int> blocks, {
    List<LayerEffect> effects = const [],
    TransformTrack? transformTrack,
    MediaReference? mediaReference,
    SeNameTag? seNameTag,
  }) => Layer(
    id: LayerId(id),
    name: id,
    frames: [
      for (final start in blocks.keys)
        Frame(id: FrameId('$id-$start'), duration: 1),
    ],
    timeline: {
      for (final MapEntry(key: start, value: length) in blocks.entries)
        start: TimelineExposure.drawing(
          FrameId('$id-$start'),
          length: length,
        ),
    },
    effects: effects,
    transformTrack: transformTrack,
    mediaReference: mediaReference,
    seNameTag: seNameTag,
  );

  List<int> startsOf(List<Layer> rows, int frames) {
    final still = stillStretchesOf(rows);
    return [for (var at = 0; at < frames; at += 1) still.startAt(at)];
  }

  test('a stretch runs from where a block of any row starts or ends to the '
      'next', () {
    final rows = [
      row('a', {0: 4, 4: 3}),
      row('b', {2: 3, 8: 1}),
    ];
    expect(startsOf(rows, 12), [0, 0, 2, 2, 4, 5, 5, 7, 8, 9, 9, 9]);
    final still = stillStretchesOf(rows);
    expect(
      [for (var at = 0; at < 10; at += 1) still.endAt(at)],
      [2, 2, 4, 4, 5, 7, 7, 8, 9, null],
    );
  });

  test('an effect its folder has off moves nothing', () {
    LayerEffect folder({required bool on}) => LayerEffect(
      id: const EffectId('f'),
      kind: EffectKind.folder,
      enabled: on,
    );
    final waves = LayerEffect(
      id: const EffectId('w'),
      kind: EffectKind.waveWarp,
      folderId: const EffectId('f'),
    );
    List<int> starts({required bool on}) => startsOf([
      row('a', {0: 4}, effects: [folder(on: on), waves]),
    ], 4);
    expect(starts(on: true), [0, 1, 2, 3], reason: '⛔premise: waves move');
    expect(starts(on: false), [0, 0, 0, 0]);
  });

  test('before the first block, and of no row, the stretch starts at the '
      'first frame', () {
    expect(startsOf([row('a', {3: 2})], 7), [0, 0, 0, 3, 3, 5, 5]);
    expect(startsOf(const [], 3), [0, 0, 0]);
    expect(stillStretchesOf(const []).endAt(9), isNull);
    expect(stillStretchesOf([row('a', {3: 2})]).startAt(-2), -2);
  });

  group('🚨each frame is a stretch of its own where a row could move by '
      'itself', () {
    final pose = TransformTrack(
      keyframes: {2: TransformPose(center: CanvasPoint(x: 1, y: 2))},
    );
    MediaReference shown(String path, {TransformTrack? fx}) => MediaReference(
      assetPath: path,
      pose: TransformPose(center: CanvasPoint(x: 4, y: 4)),
      pictureSize: const CanvasSize(width: 8, height: 8),
      fx: fx,
    );
    LayerEffect blur({bool enabled = true}) => LayerEffect(
      id: const EffectId('blur'),
      kind: EffectKind.blur,
      enabled: enabled,
      parameters: {
        'blurriness': EffectParameter(
          track: PropertyTrack<double>().withKey(2, 5),
        ),
      },
    );
    final moving = {
      'its transform keyed': row('m', {0: 9}, transformTrack: pose),
      'an effect of it keyed': row('m', {0: 9}, effects: [blur()]),
      'its file\'s fx keyed': row(
        'm',
        {0: 9},
        mediaReference: shown('a.png', fx: pose),
      ),
      'its file a movie': row('m', {0: 9}, mediaReference: shown('a.mp4')),
      'a plug-in on it, which is told the moment': row('m', {0: 9}, effects: [
        LayerEffect.defaults(
          id: const EffectId('shift'),
          kind: EffectKind.plugin,
          plugin: shiftingFxPluginDescription,
        ),
      ]),
      'its name tag keyed': row(
        'm',
        {0: 9},
        seNameTag: SeNameTag(
          track: SeNameTagTrack(
            fontSize: PropertyTrack<double>().withKey(2, 40),
          ),
        ),
      ),
    };
    for (final MapEntry(key: how, value: moves) in moving.entries) {
      test(how, () {
        final rows = [row('a', {0: 9}), moves];
        expect(startsOf(rows, 4), [0, 1, 2, 3]);
        expect(stillStretchesOf(rows).endAt(3), 4);
      });
    }

    test('⛔CONTROL: the same rows with nothing keyed are one stretch, and '
        'an effect switched off moves none', () {
      expect(
        startsOf([
          row('m', {0: 9}, effects: [blur(enabled: false)]),
          row('n', {0: 9}, mediaReference: shown('a.png')),
          row('o', {0: 9}, seNameTag: const SeNameTag()),
        ], 4),
        [0, 0, 0, 0],
      );
    });
  });

  test('🚨waves that run on by themselves move at every frame, and stood '
      'still at none', () {
    for (final (speed, alike) in [(0.0, true), (-0.5, false)]) {
      final waves = LayerEffect(
        id: const EffectId('waves'),
        kind: EffectKind.waveWarp,
        parameters: {'waveSpeed': EffectParameter(value: speed)},
      );
      expect(waves.drawsAlike, alike, reason: '$speed');
    }
  });

  // An effect that moves by itself, unkeyed — by the clock — has to say so
  // ([LayerEffect.drawsAlike]), whenever it joins the list.
  for (final kind in EffectKind.values) {
    // Neither is made without what it is of: a plug-in's description, what
    // a file wrote.
    if (kind == EffectKind.plugin || kind == EffectKind.unread) {
      continue;
    }
    test('🚨${kind.name} draws alike at every frame where it says it does', () {
      final effect = LayerEffect(
        id: const EffectId('fx'),
        kind: kind,
        parameters: {
          for (final spec in kind.specs)
            if (spec.isANumber) spec.id: EffectParameter(value: spec.maximum),
        },
      );
      ResolvedLayerEffect at(int frame) => sampleLayerEffectAt(
        effect,
        frameIndex: frame,
        blocks: null,
        worn: null,
      );
      expect(at(3) == at(40), effect.drawsAlike);
      for (final lane in effect.keyedLanes) {
        expect(effect.laneTrack(lane), isNotNull, reason: lane);
      }
    });
  }
}
