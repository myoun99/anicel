import 'dart:convert';

import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/rows_of_numbers.dart';
import 'package:anicel/src/models/se_sound.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/track_se_window.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/project_repository.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 2026-12-29 (the-fx-system-grows-with-its-users-Q2): 「A 전부.」 —
/// a row's value may go by an expression, which may ask for another row.
void main() {
  const paper = CanvasSize(width: 200, height: 100);

  /// A row keyed as [keys] say, by the expression [said].
  PropertyTrack<double> row(
    Map<int, double> keys, [
    String? said,
    int seed = 0,
  ]) => PropertyTrack<double>(
    keys: {
      for (final MapEntry(:key, :value) in keys.entries)
        key: PropertyKey(value),
    },
    expression: said == null ? null : ValueExpression(said, seed: seed),
  );

  Layer turning(String id, PropertyTrack<double> rotation) => Layer(
    id: LayerId(id),
    name: id,
    frames: const [],
    transformTrack: TransformTrack.empty().copyWith(rotation: rotation),
  );

  Cut cutOf(List<Layer> layers, {CutCamera? camera, String id = 'cut'}) => Cut(
    id: CutId(id),
    name: id,
    duration: 48,
    canvasSize: paper,
    layers: layers,
    camera: camera,
  );

  ProjectRepository written(
    List<Cut> cuts, {
    List<Layer> seLayers = const [],
    ProjectFrameRate frameRate = ProjectFrameRate.fps24,
  }) => ProjectRepository(
    initialProject: Project(
      id: const ProjectId('p'),
      name: 'p',
      createdAt: DateTime.utc(2026, 12, 30),
      frameRate: frameRate,
      tracks: [
        Track(
          id: const TrackId('t'),
          name: 't',
          cuts: cuts,
          seLayers: seLayers,
        ),
      ],
    ),
  );

  Layer layerIn(ProjectRepository repository, String id, {int cut = 0}) =>
      repository.requireProject().tracks.first.cuts[cut].layers.firstWhere(
        (layer) => layer.id.value == id,
      );

  double turnAt(Layer layer, double time) =>
      layer.transformTrack.rotation.resolveAtTime(
        time: time,
        orElse: () => 0,
        space: doubleKeySpace,
      );

  test('what the keys say goes through what is written, once it lies in a '
      'cut', () {
    final loops = row({0: 0, 10: 20}, 'loopOut("cycle") + 1');
    expect(turnAt(turning('a', loops), 15), 20, reason: 'in no cut: its keys');
    final repository = written([cutOf([turning('a', loops)])]);
    expect(turnAt(layerIn(repository, 'a'), 5), 11);
    expect(turnAt(layerIn(repository, 'a'), 15), 11);
  });

  test('one this build cannot read is kept, and its keys are the value', () {
    final repository = written([
      cutOf([turning('a', row({0: 3}, 'newer(1)'))]),
    ]);
    final layer = layerIn(repository, 'a');
    expect(turnAt(layer, 5), 3);
    final back = Layer.fromJson(
      jsonDecode(jsonEncode(layer.toJson())) as Map<String, dynamic>,
    );
    expect(back.transformTrack.rotation.expression?.text, 'newer(1)');
  });

  test('🚨a row follows another of its cut, as that is now', () {
    final repository = written([
      cutOf([
        turning('a', row({}, 'follow("b/rotation", 2) + value')),
        turning('b', row({0: 0, 10: 100}, 'value * 2')),
      ]),
    ]);
    expect(turnAt(layerIn(repository, 'a'), 5), 102);

    repository.updateLayer(
      layerId: const LayerId('b'),
      update: (layer) => layer.copyWith(
        transformTrack: layer.transformTrack.copyWith(
          rotation: layer.transformTrack.rotation.withKey(10, 10),
        ),
      ),
    );
    expect(turnAt(layerIn(repository, 'a'), 5), 12);
  });

  test('a row that follows one goes with it while a drag shows it elsewhere, '
      'a second as long as it was', () {
    final cut = written(frameRate: const ProjectFrameRate.integer(12), [
      cutOf([
        turning('a', row({}, 'follow("b/rotation") + time')),
        turning('b', row({0: 1})),
      ]),
    ]).requireProject().tracks.first.cuts.first;
    final shown = cutShowingDragPreview(
      cut,
      LaneEditPreview.row(row: turning('b', row({0: 50}))),
    );
    expect(turnAt(shown.layers.first, 12), 51);
    expect(turnAt(cut.layers.first, 12), 2);
  });

  test('a row of its own layer goes by its lane, and a row with no key '
      'follows from where it rests', () {
    final repository = written([
      cutOf(
        [
          Layer(
            id: const LayerId('a'),
            name: 'a',
            frames: const [],
            transformTrack: TransformTrack.empty().copyWith(
              rotation: row({0: 7}),
              opacity: row({}, 'follow("rotation") * 10'),
              position: PropertyTrack(
                expression: ValueExpression('value + follow("rotation")'),
              ),
              scale: PropertyTrack(
                expression: ValueExpression('follow("camera/position")'),
              ),
            ),
          ),
        ],
        camera: CutCamera.fromTrack(
          TransformTrack.empty().copyWith(
            position: PropertyTrack(
              keys: {0: PropertyKey(CanvasPoint(x: 3, y: 4))},
            ),
          ),
        ),
      ),
    ]);
    final track = layerIn(repository, 'a').transformTrack;
    expect(
      resolveOpacityTrackAt(track.opacity, 0),
      closeTo(0.7, 1e-12),
      reason: 'an opacity is the per cents its row shows',
    );
    expect(
      resolveAnchorTrackAt(track.position, 0),
      CanvasPoint(x: 107, y: 57),
      reason: 'the middle of the paper, both ways',
    );
    expect(
      track.position.resolveAtTime(
        time: 0,
        orElse: () => CanvasPoint(x: -500, y: -500),
        space: pointKeySpace,
      ),
      CanvasPoint(x: 107, y: 57),
      reason: 'whatever who reads it takes an unkeyed one for',
    );
    expect(
      track.resolveAt(frameIndex: 0, orElse: () => layerIdentityPose(paper)).scale,
      CanvasPoint(x: 0.03, y: 0.04),
      reason: 'each part follows its own, a size in per cents',
    );
  });

  test('a position told apart follows as it did whole', () {
    Layer halved({required bool apart}) => Layer(
      id: const LayerId('a'),
      name: 'a',
      frames: const [],
      transformTrack: apart
          ? TransformTrack.properties(
              anchorPoint: PropertyTrack.empty(),
              position: PropertyTrack.empty(),
              scale: PropertyTrack.empty(),
              rotation: PropertyTrack.empty(),
              opacity: PropertyTrack.empty(),
              halves: (
                x: row({}, 'follow("b/position") + wiggle(8, 24)', 5),
                y: row({}, 'follow("b/position") + wiggle(8, 24)', 5),
              ),
            )
          : TransformTrack.empty().copyWith(
              position: PropertyTrack(
                expression: ValueExpression(
                  'follow("b/position") + wiggle(8, 24)',
                  seed: 5,
                ),
              ),
            ),
    );
    final other = Layer(
      id: const LayerId('b'),
      name: 'b',
      frames: const [],
      transformTrack: TransformTrack.empty().copyWith(
        position: PropertyTrack(
          keys: {0: PropertyKey(CanvasPoint(x: 10, y: 1000))},
        ),
      ),
    );
    CanvasPoint standing({required bool apart}) =>
        layerIn(
              written([
                cutOf([halved(apart: apart), other]),
              ]),
              'a',
            ).transformTrack
            .resolveAt(frameIndex: 9, orElse: () => layerIdentityPose(paper))
            .center;
    final whole = standing(apart: false);
    expect(whole.y, greaterThan(900));
    expect(standing(apart: true), whole);
  });

  test('🚨two that ask for each other get neither, whichever way round, and '
      'one that asks for them stands', () {
    for (final turned in [false, true]) {
      final rows = [
        turning('a', row({0: 1}, 'value + follow("b/rotation")')),
        turning('b', row({0: 2}, 'value + follow("a/rotation")')),
        turning('c', row({0: 4}, 'value + follow("a/rotation")')),
        turning('d', row({0: 8}, 'value + follow("d/rotation")')),
      ];
      final repository = written([
        cutOf(turned ? rows.reversed.toList() : rows),
      ]);
      expect(turnAt(layerIn(repository, 'a'), 0), 1);
      expect(turnAt(layerIn(repository, 'b'), 0), 2);
      expect(turnAt(layerIn(repository, 'c'), 0), 5);
      expect(turnAt(layerIn(repository, 'd'), 0), 8);
    }
  });

  test('a write that touches neither leaves the very row there', () {
    final repository = written([
      cutOf([
        turning('a', row({}, 'follow("b/rotation")')),
        turning('b', row({0: 1})),
        turning('c', row({})),
      ]),
    ]);
    final before = layerIn(repository, 'a');
    repository.updateLayer(
      layerId: const LayerId('c'),
      update: (layer) => layer.copyWith(name: 'other'),
    );
    expect(identical(layerIn(repository, 'a'), before), isTrue);
  });

  test('a second has as many frames as the work says, and says so when that '
      'is changed', () {
    final repository = written([
      cutOf([turning('a', row({}, 'time'))]),
    ]);
    expect(turnAt(layerIn(repository, 'a'), 12), 0.5);
    repository.updateProjectFrameRate(const ProjectFrameRate.integer(12));
    expect(turnAt(layerIn(repository, 'a'), 12), 1);
  });

  test('rows made alike are thrown apart, a cut like another alike', () {
    Cut cut(String id) => cutOf(id: id, [
      for (final row_ in ['a', 'b'])
        turning('$id-$row_', row({}, 'wiggle(8, 24)', 77)),
    ]);
    final repository = written([cut('one'), cut('two')]);
    double at(int cut, String id) =>
        turnAt(layerIn(repository, id, cut: cut), 31);
    expect(at(0, 'one-a'), isNot(at(0, 'one-b')));
    expect(at(1, 'two-a'), at(0, 'one-a'));
    expect(at(1, 'two-b'), at(0, 'one-b'));
  });

  test('a track\'s own rows follow one another on its frames', () {
    Layer sound(String id, {PropertyTrack<double>? pan}) => Layer(
      id: LayerId(id),
      name: id,
      kind: LayerKind.se,
      frames: const [],
      seSound: SeSound(volume: row({0: 0, 10: 1}), pan: pan),
    );
    final repository = written(
      [
        cutOf([turning('a', row({}))]),
      ],
      seLayers: [
        sound('s1'),
        sound('s2', pan: row({}, 'follow("s1/sound:volume") - 100')),
      ],
    );
    final rows = repository.requireProject().tracks.first.seLayers;
    expect(rows[1].seSound.panAt(5), -0.5, reason: '50 and -50, as shown');
  });

  test("🎯a track's row seen from a cut says there what it says on the "
      "track's frames", () {
    PropertyTrack<double> volumeOf(String said) =>
        row({7: 0, 17: 1}, said);
    for (final said in [
      'value',
      'frame / 100',
      'time',
      'valueAtTime(time - 2 / 24)',
      'loopOut()',
      'follow("s1/sound:volume", 3)',
      'wiggle(8, 24)',
    ]) {
      Layer sound(String id, PropertyTrack<double> volume) => Layer(
        id: LayerId(id),
        name: id,
        kind: LayerKind.se,
        frames: const [],
        seSound: SeSound(volume: volume),
      );
      final whole = written(
        [
          cutOf([turning('a', row({}))]),
        ],
        seLayers: [
          sound('s1', row({0: 0, 30: 3})),
          sound('s2', volumeOf(said)),
        ],
      ).requireProject().tracks.first.seLayers[1];
      final seen = const TrackSeWindow(
        cutStartFrame: 7,
        cutDurationFrames: 24,
      ).displayLayer(whole);
      for (final frame in [0, 3, 9, 21]) {
        expect(
          seen.seSound.volume.resolveAtTime(
            time: frame.toDouble(),
            orElse: () => 1,
            space: doubleKeySpace,
          ),
          closeTo(
            whole.seSound.volume.resolveAtTime(
              time: frame + 7,
              orElse: () => 1,
              space: doubleKeySpace,
            ),
            1e-9,
          ),
          reason: '$said at $frame',
        );
      }
    }
  });

  test('🚨what a hand sees is what it keys: a value set where an '
      'expression carries the row is the value shown', () {
    for (final said in [
      'value + wiggle(8, 24)',
      'value * 3 - 1',
      'wiggle(3, 5)',
      'loopOut()',
    ]) {
      final repository = written([
        cutOf([turning('a', row({0: 5, 12: 9}, said, 3))]),
      ]);
      final turned = layerIn(repository, 'a').transformTrack.rotation;
      for (final frame in [0, 5, 12]) {
        final keyed = turned.withKey(frame, turned.heldToShow(frame, 40));
        expect(
          turnAt(turning('a', keyed), frame.toDouble()),
          closeTo(40, 1e-9),
          reason: '$said at $frame',
        );
      }
    }
    final following = layerIn(
      written([
        cutOf([
          turning('a', row({0: 5}, 'follow("b/rotation")')),
          turning('b', row({0: 1})),
        ]),
      ]),
      'a',
    ).transformTrack.rotation;
    expect(following.heldToShow(0, 40), 5, reason: 'its keys as they were');
    expect(row({0: 5}).heldToShow(0, 40), 40);
  });

  test('🚨a copy follows the copy of the row it did, an effect\'s value and '
      'the camera\'s with it', () {
    final effect = LayerEffect(
      id: const EffectId('fx'),
      kind: EffectKind.blur,
    );
    final amount = effect.parameters.keys.first;
    final keyed = effect.withParameter(
      amount,
      EffectParameter(
        track: row({}, 'follow("b/rotation") + follow(\'rotation\')'),
      ),
    );
    final layer = turning('a', row({0: 1})).copyWith(effects: [keyed]);
    LayerId? copied(LayerId id) =>
        id.value == 'b' ? const LayerId('longer-b') : null;
    expect(
      layer
          .namingRows(copied)
          .effects
          .single
          .parameters[amount]!
          .track
          .expression!
          .text,
      'follow("longer-b/rotation") + follow(\'rotation\')',
    );
    final camera = CutCamera.fromTrack(
      TransformTrack.empty().copyWith(
        rotation: row({}, 'follow("b/rotation") + follow("c/rotation")'),
      ),
    );
    expect(
      camera.namingRows(copied).track.rotation.expression!.text,
      'follow("longer-b/rotation") + follow("c/rotation")',
    );

    final repository = written([
      cutOf([
        layer,
        turning('b', row({0: 20})),
      ]),
    ]);
    expect(
      layerIn(repository, 'a').effects.single.parameters[amount]!.resolveAt(0),
      21,
    );
  });

  test('🚨effects copied together follow one another\'s copies, and what lies '
      'outside as before', () {
    LayerEffect blur(String id, [String? said]) {
      final effect = LayerEffect(id: EffectId(id), kind: EffectKind.blur);
      return effect.withParameter(
        effect.parameters.keys.first,
        EffectParameter(value: 5, track: row({}, said)),
      );
    }

    final lane = blur('a').parameters.keys.first;
    var minted = 0;
    final copies = effectsCopied([
      blur('a'),
      blur('ab', 'follow("fx:a:$lane") + follow("fx:other:$lane")'),
    ], mint: () => EffectId('new-${minted += 1}'));
    expect(copies.map((copy) => copy.id.value), ['new-1', 'new-2']);
    expect(
      copies.last.parameters[lane]!.track.expression!.text,
      'follow("fx:new-1:$lane") + follow("fx:other:$lane")',
    );
    expect(
      layerIn(
        written([
          cutOf([turning('l', row({})).copyWith(effects: copies)]),
        ]),
        'l',
      ).effects.last.parameters[lane]!.resolveAt(0),
      5,
      reason: 'one it follows is not there, so its own',
    );

    // Two rows of one link group, whose effects are called the same.
    minted = 0;
    final pair = [blur('a'), blur('ab', 'follow("fx:a:$lane")')];
    final four = effectsCopied(
      [...pair, ...pair],
      mint: () => EffectId('new-${minted += 1}'),
    );
    expect(
      [
        for (final effect in four)
          ?effect.parameters[lane]!.track.expression?.text,
      ],
      ['follow("fx:new-1:$lane")', 'follow("fx:new-3:$lane")'],
    );
  });

  test('its numbers are keyed, and all of it is in the file beside the '
      'keys', () {
    final track = PropertyTrack<double>(
      keys: {0: const PropertyKey(5)},
      expression: ValueExpression(
        'value + max(linear(1, 0, 1, 0, 3), 0)',
        seed: 9,
        keyed: {
          4: row({0: 0, 10: 100}),
        },
      ),
    );
    final repository = written([cutOf([turning('a', track)])]);
    final layer = layerIn(repository, 'a');
    expect(turnAt(layer, 5), 55);

    final json =
        jsonDecode(jsonEncode(layer.toJson())) as Map<String, dynamic>;
    final transform = json['transform'] as Map<String, dynamic>;
    expect(transform['rotation'], hasLength(1), reason: 'the keys as ever');
    expect(jsonEncode(json), isNot(contains('footing')));
    final back = Layer.fromJson(json);
    expect(
      back.transformTrack.rotation,
      track,
      reason: 'and what it stood on is no part of it',
    );
  });
}
