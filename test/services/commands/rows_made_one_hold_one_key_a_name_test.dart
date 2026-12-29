import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_camera.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/drawn_value.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/mask_outline.dart' show MaskPath;
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/transform_track.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/commands/convert_to_linked_cut_command.dart';
import 'package:anicel/src/services/commands/convert_to_linked_cut_plan.dart';
import 'package:anicel/src/services/commands/cut_command_input_planner.dart'
    show planConvertToLinkedCutCommandInput;
import 'package:anicel/src/services/project_repository.dart';

/// Two cuts drawn apart and then converted to 겸용 hold one key a name: the
/// origin's, as its picture is of a drawing's name (원본 승리). ↩️Each kept
/// its own until the first edit of either wrote it over the other's with no
/// word (card `a-conversion-leaves-same-named-keys-apart`).
void main() {
  const track = TrackId('track');

  PropertyKey<double> key(double value, [String? name]) =>
      PropertyKey(value, name: name);
  PropertyKey<CanvasPoint> at(double x, double y, [String? name]) =>
      PropertyKey(CanvasPoint(x: x, y: y), name: name);

  TransformTrack transform({
    Map<int, PropertyKey<CanvasPoint>> position = const {},
    Map<int, PropertyKey<double>> rotation = const {},
    PositionHalves? halves,
  }) => TransformTrack.properties(
    anchorPoint: PropertyTrack.empty(),
    position: PropertyTrack(keys: position),
    halves: halves,
    scale: PropertyTrack.empty(),
    rotation: PropertyTrack(keys: rotation),
    opacity: PropertyTrack.empty(),
  );

  LayerEffect brightness(String id, Map<int, PropertyKey<double>> keys) =>
      LayerEffect.defaults(
        id: EffectId(id),
        kind: EffectKind.brightnessContrast,
      ).withParameter(
        'brightness',
        EffectParameter(value: 0, track: PropertyTrack(keys: keys)),
      );

  Layer row(
    String cut, {
    String name = 'A',
    LayerKind kind = LayerKind.animation,
    TransformTrack? moved,
    List<LayerEffect> effects = const [],
  }) => Layer(
    id: LayerId('$cut-$name'),
    name: name,
    kind: kind,
    frames: const [],
    timeline: const {},
    transformTrack: moved,
    effects: effects,
  );

  Cut cut(String id, List<Layer> layers, {TransformTrack? camera}) => Cut(
    id: CutId(id),
    name: id,
    duration: 24,
    canvasSize: const CanvasSize(width: 8, height: 8),
    layers: layers,
    camera: camera == null ? null : CutCamera.fromTrack(camera),
  );

  ProjectRepository holding(
    List<Cut> cuts, {
    List<List<String>> linked = const [],
  }) => ProjectRepository(
    initialProject: Project(
      id: const ProjectId('project'),
      name: 'P',
      createdAt: DateTime.utc(2026),
      tracks: [Track(id: track, name: 'T', cuts: cuts)],
      linkRegistry: LayerLinkRegistry(
        groups: [
          for (final group in linked)
            LayerLinkGroup(
              id: 'link-${group.first}',
              members: [
                for (final cut in group)
                  LayerLinkMember(
                    trackId: track,
                    cutId: CutId(cut),
                    layerId: LayerId('$cut-A'),
                  ),
              ],
            ),
        ],
      ),
    ),
  );

  Cut cutOf(ProjectRepository repository, String id) => repository
      .requireProject()
      .tracks
      .single
      .cuts
      .firstWhere((cut) => cut.id == CutId(id));

  /// 'c1', the origin, and 'c2' converted to 겸용.
  ({ConvertToLinkedCutCommand convert, ConvertToLinkedCutPlan plan}) converted(
    ProjectRepository repository,
  ) {
    final project = repository.requireProject();
    final (origin, target) = (cutOf(repository, 'c1'), cutOf(repository, 'c2'));
    final input = planConvertToLinkedCutCommandInput(
      project: project,
      originCut: origin,
      targetCut: target,
    );
    return (
      plan: planConvertToLinkedCut(
        project: project,
        originCut: origin,
        targetCut: target,
      ),
      convert: ConvertToLinkedCutCommand(
        repository: repository,
        brushFrameStore: BrushFrameStore(),
        originCutId: origin.id,
        targetCutId: target.id,
        unionLayerIdMap: input.unionLayerIdMap,
        newGroupIdBySource: input.newGroupIdBySource,
        coveringFrameIdBySource: input.coveringFrameIdBySource,
      )..execute(),
    );
  }

  /// The names [plan] says become another key on the target's row [name] —
  /// each after its lane, an effect's after the effect's id.
  List<String> said(ConvertToLinkedCutPlan plan, {String name = 'A'}) => [
    if (plan.replacedKeys[LayerId('c2-$name')] case final names?) ...[
      for (final (:lane, :name) in names.transform) '${lane.name} $name',
      for (final (:effect, :lane, :name) in names.effects)
        '${effect.id.value} $lane $name',
    ],
  ];

  test('🚨a transform\'s key of a name the origin uses holds the origin\'s '
      'value and sides, on its own frame — a key of no name, and of another '
      'name, as it was — and undo puts it back', () {
    final theirs = transform(
      position: {2: at(1, 1), 5: at(9, 9, 'A'), 8: at(7, 7, 'B')},
      rotation: {0: key(30, 'A')},
    );
    final held = PropertyKey(
      CanvasPoint(x: 100, y: 50),
      name: 'A',
      outgoing: KeyExit.hold,
    );
    final repository = holding([
      cut('c1', [row('c1', moved: transform(position: {0: held}))]),
      cut('c2', [row('c2', moved: theirs)]),
    ]);

    final (:convert, :plan) = converted(repository);

    final moved = cutOf(repository, 'c2').layers.single.transformTrack;
    expect(moved.position.keys, {
      2: at(1, 1),
      5: held,
      8: at(7, 7, 'B'),
    });
    expect(
      moved.rotation.keys,
      {0: key(30, 'A')},
      reason: 'a name is one lane\'s: the origin keys no rotation of it',
    );
    expect(said(plan), ['position A']);

    convert.undo();
    expect(cutOf(repository, 'c2').layers.single.transformTrack, theirs);
    convert.execute();
    expect(
      cutOf(repository, 'c2').layers.single.transformTrack.position.keys[5],
      held,
    );
  });

  test('🚨a camera\'s too: its keys are the camera row\'s, kept on the cut',
      () {
    final theirs = transform(rotation: {3: key(5, 'A'), 6: key(6)});
    final repository = holding([
      cut(
        'c1',
        [row('c1', name: 'CAM', kind: LayerKind.camera)],
        camera: transform(rotation: {0: key(45, 'A')}),
      ),
      cut(
        'c2',
        [row('c2', name: 'camera', kind: LayerKind.camera)],
        camera: theirs,
      ),
    ]);

    final (:convert, :plan) = converted(repository);

    expect(cutOf(repository, 'c2').camera.track.rotation.keys, {
      3: key(45, 'A'),
      6: key(6),
    });
    expect(cutOf(repository, 'c1').camera.track.rotation.keys, {
      0: key(45, 'A'),
    });
    expect(said(plan, name: 'camera'), ['rotation A']);

    convert.undo();
    expect(cutOf(repository, 'c2').camera.track, theirs);
  });

  test('an effect\'s, of the effects both rows wear — one the target lets go '
      'of is named whole, not by its keys', () {
    final repository = holding([
      cut('c1', [
        row('c1', effects: [brightness('both', {0: key(30, 'A')})]),
      ]),
      cut('c2', [
        row(
          'c2',
          effects: [
            brightness('both', {4: key(-10, 'A'), 9: key(1, 'B')}),
            brightness('gone', {4: key(-20, 'A')}),
          ],
        ),
      ]),
    ]);

    final (convert: _, :plan) = converted(repository);

    expect(cutOf(repository, 'c2').layers.single.effects, [
      brightness('both', {4: key(30, 'A'), 9: key(1, 'B')}),
    ]);
    expect(said(plan), ['both brightness A']);
    expect(plan.replacedEffects.values.single, [
      brightness('gone', {4: key(-20, 'A')}),
    ]);
  });

  test('of a lane its rows do not show as well: a mask\'s corners while it is '
      'drawn as its box', () {
    PropertyKey<DrawnValue> corners(double x) =>
        PropertyKey(MaskPath([CanvasPoint(x: x, y: 0)]), name: 'A');
    LayerEffect mask(Map<int, PropertyKey<DrawnValue>> keys) {
      final plain = LayerEffect.defaults(
        id: const EffectId('mask'),
        kind: EffectKind.mask,
      );
      final lane = plain.handDrawn.keys.single;
      expect(plain.lanes, isNot(contains(lane)));
      return plain.withDrawn(lane, PropertyTrack(keys: keys));
    }

    final repository = holding([
      cut('c1', [row('c1', effects: [mask({0: corners(1)})])]),
      cut('c2', [row('c2', effects: [mask({4: corners(2)})])]),
    ]);

    converted(repository);

    expect(cutOf(repository, 'c2').layers.single.effects, [
      mask({4: corners(1)}),
    ]);
  });

  test('a position told apart names its X and its Y each on its own', () {
    TransformTrack apart(
      Map<int, PropertyKey<double>> x,
      Map<int, PropertyKey<double>> y,
    ) => transform(
      halves: (x: PropertyTrack(keys: x), y: PropertyTrack(keys: y)),
    );
    final repository = holding([
      cut('c1', [
        row('c1', moved: apart({0: key(1, 'A')}, {0: key(2, 'A')})),
      ]),
      cut('c2', [
        row(
          'c2',
          moved: apart({3: key(30, 'A')}, {4: key(40, 'A'), 5: key(5)}),
        ),
      ]),
    ]);

    final (convert: _, :plan) = converted(repository);

    expect(
      cutOf(repository, 'c2').layers.single.transformTrack,
      apart({3: key(1, 'A')}, {4: key(2, 'A'), 5: key(5)}),
    );
    expect(said(plan), ['positionX A', 'positionY A']);
  });

  test('every pair of rows of the two cuts, each by its own names', () {
    TransformTrack turned(double degrees) =>
        transform(rotation: {0: key(degrees, 'A')});
    final repository = holding([
      cut('c1', [
        row('c1', moved: turned(1)),
        row('c1', name: 'B', moved: turned(2)),
      ]),
      cut('c2', [
        row('c2', moved: turned(3)),
        row('c2', name: 'B', moved: turned(4)),
      ]),
    ]);

    converted(repository);

    expect(
      [
        for (final layer in cutOf(repository, 'c2').layers)
          layer.transformTrack,
      ],
      [turned(1), turned(2)],
    );
  });

  test('an adjustment row takes its twin\'s chain whole, so its keys are not '
      'named apart from it', () {
    final repository = holding([
      cut('c1', [
        row(
          'c1',
          kind: LayerKind.adjustment,
          effects: [brightness('both', {0: key(30, 'A')})],
        ),
      ]),
      cut('c2', [
        row(
          'c2',
          kind: LayerKind.adjustment,
          effects: [brightness('both', {4: key(-10, 'A')})],
        ),
      ]),
    ]);

    final (convert: _, :plan) = converted(repository);

    expect(cutOf(repository, 'c2').layers.single.effects, [
      brightness('both', {0: key(30, 'A')}),
    ]);
    expect(said(plan), isEmpty);
    expect(plan.replacedEffects.values.single, hasLength(1));
  });

  test('🚨the whole family holds the one key: a name only a sibling of the '
      'origin uses is the origin\'s side\'s word, and a sibling of the target '
      'takes it as the target does', () {
    TransformTrack turned(int frame, double degrees, String name) =>
        transform(rotation: {frame: key(degrees, name)});
    final repository = holding(
      [
        cut('c1', [row('c1', moved: turned(0, 10, 'mine'))]),
        cut('c2', [row('c2', moved: turned(2, 20, 'A'))]),
        cut('c3', [row('c3', moved: turned(3, 30, 'A'))]),
        cut('c4', [row('c4', moved: turned(4, 40, 'mine'))]),
      ],
      linked: [
        ['c1', 'c3'],
        ['c2', 'c4'],
      ],
    );

    final (:convert, :plan) = converted(repository);

    Map<int, PropertyKey<double>> turnsOf(String id) =>
        cutOf(repository, id).layers.single.transformTrack.rotation.keys;
    expect(turnsOf('c1'), {0: key(10, 'mine')});
    expect(turnsOf('c2'), {2: key(30, 'A')});
    expect(turnsOf('c3'), {3: key(30, 'A')});
    expect(turnsOf('c4'), {4: key(10, 'mine')});
    expect(said(plan), ['rotation A']);

    convert.undo();
    expect(turnsOf('c2'), {2: key(20, 'A')});
    expect(turnsOf('c4'), {4: key(40, 'mine')});
  });

  test('a name that holds the same in both is not named as one that goes, '
      'and one the origin has not stays the target\'s', () {
    final repository = holding([
      cut('c1', [row('c1', moved: transform(rotation: {0: key(10, 'A')}))]),
      cut('c2', [
        row(
          'c2',
          moved: transform(rotation: {2: key(10, 'A'), 5: key(3, 'B')}),
        ),
      ]),
    ]);

    final (convert: _, :plan) = converted(repository);

    expect(plan.replacedKeys, isEmpty);
    expect(
      cutOf(repository, 'c2').layers.single.transformTrack.rotation.keys,
      {2: key(10, 'A'), 5: key(3, 'B')},
    );
  });
}
