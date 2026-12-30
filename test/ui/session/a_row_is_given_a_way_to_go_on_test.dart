import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/se_sound.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/motion_preset_library.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/lane_motions.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectGroupLaneId, effectLaneId;
import 'package:anicel/src/ui/timeline/layer_drop_policy.dart'
    show ownsTheLane;
import 'package:anicel/src/ui/timeline/number_lane.dart';
import 'package:anicel/src/ui/timeline/se_sound_lane_policy.dart'
    show seSoundVolumeLaneId;
import 'package:anicel/src/ui/timeline/timeline_current_row.dart'
    show currentRowIsInsideGroup;

import '../../helpers/project_scratch_folder.dart';

/// 🗣️유저 2026-12-29 (the-fx-system-grows-with-its-users-Q2): 「A 전부.」 —
/// WHAT THE LETTER AFTER A ROW'S LAST KEY PICKS, and what is typed for it.
void main() {
  const a = LayerId('a');
  const b = LayerId('b');
  const s = LayerId('s');
  const blur = EffectId('a-blur');
  late EditorSessionManager session;
  late LaneMotions motions;

  Layer row(LayerId id, String name, {List<LayerEffect> effects = const []}) =>
      Layer(id: id, name: name, frames: const [], effects: effects);

  setUp(() {
    session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'p',
        createdAt: DateTime.utc(2026, 12, 30),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 't',
            seLayers: [
              Layer(
                id: s,
                name: 'S1',
                kind: LayerKind.se,
                frames: const [],
                seSound: const SeSound(),
              ),
            ],
            cuts: [
              Cut(
                id: const CutId('cut'),
                name: 'cut',
                duration: 48,
                canvasSize: const CanvasSize(width: 200, height: 100),
                layers: [
                  row(
                    a,
                    'A',
                    effects: [
                      LayerEffect.defaults(id: blur, kind: EffectKind.blur),
                    ],
                  ),
                  row(b, 'B'),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    motions = session.laneMotions;
  });
  tearDown(() => session.dispose());

  ValueExpression? goesBy(LayerId layer, String lane) {
    final held = session.laneVerbs.laneVerbLayerFor(layer)!;
    return lane == 'rotation'
        ? held.transformTrack.rotation.expression
        : held.transformTrack.opacity.expression;
  }

  void pick(LayerId layer, String lane, String? text) =>
      motions.goBy(layer, lane, text, description: 'pick');

  List<String> followed(LayerId layer, String lane) => [
    for (final (of: _, :rows) in motions.followable(layer, lane))
      for (final row in rows) row.name,
  ];

  test('🎯a pick writes what the row goes by, one undo — and none at all '
      'where its keys alone say again', () {
    pick(a, 'opacity', 'loopOut()');
    expect(goesBy(a, 'opacity')?.text, 'loopOut()');
    expect(goesBy(b, 'opacity'), isNull);
    session.undo();
    expect(goesBy(a, 'opacity'), isNull);
    session.redo();
    pick(a, 'opacity', null);
    expect(goesBy(a, 'opacity'), isNull);
  });

  test('🚨two rows picked alike move apart, and one whose numbers are picked '
      'over moves as it did', () {
    pick(a, 'rotation', 'wiggle(8, 24)');
    pick(b, 'rotation', 'wiggle(8, 24)');
    final seed = goesBy(a, 'rotation')!.seed;
    expect(seed, isNonZero);
    expect(goesBy(b, 'rotation')!.seed, isNot(seed));
    pick(a, 'rotation', 'wiggle(2, 24)');
    expect(goesBy(a, 'rotation')!.seed, seed);
  });

  test('🎯the rows to follow are every row of numbers of the cut under its '
      "layer's name, but itself and those that go by it", () {
    final rows = motions.followable(a, 'rotation');
    expect([for (final each in rows) each.of], ['A', 'B']);
    expect(rows.first.rows.map((row) => row.name), [
      isNot('rotation'),
      ...List.filled(rows.first.rows.length - 1, isNot('rotation')),
    ]);
    expect(followed(a, 'rotation'), contains('opacity'));
    expect(followed(a, 'rotation'), contains('b/rotation'));
    expect(
      followed(a, 'rotation'),
      contains(effectLaneId(blur, 'blurriness')),
    );
    expect(
      followed(b, 'rotation'),
      contains('a/${effectLaneId(blur, 'blurriness')}'),
    );

    pick(b, 'rotation', 'follow("a/rotation")');
    pick(b, 'opacity', 'follow("rotation")');
    expect(followed(a, 'rotation'), isNot(contains('b/rotation')));
    expect(
      followed(a, 'rotation'),
      isNot(contains('b/opacity')),
      reason: 'it goes by it through another',
    );
    expect(followed(a, 'rotation'), contains('b/scale'));
  });

  test("a track's S row follows the track's, and none of a cut", () {
    final rows = followed(s, seSoundVolumeLaneId);
    expect(rows, isNotEmpty);
    expect(rows.where((name) => name.startsWith('a/')), isEmpty);
    expect(rows, isNot(contains(seSoundVolumeLaneId)));
  });

  test('🎯of two rows that show one name the second says so, and the name '
      'typed is its row alone', () {
    session.selectLayer(a);
    session.effectsAndFx.addEffectToActiveLayer(EffectKind.blur);
    final [first, second] = [
      for (final effect in session.laneVerbs.laneVerbLayerFor(a)!.effects)
        'a/${effectLaneId(effect.id, 'blurriness')}',
    ];
    final label = motions.labelOf(b, first)!;
    expect(label, startsWith('A · '));
    expect(motions.labelOf(b, second), '$label (2)');
    expect(
      motions.write(b, 'rotation', 'follow("$label (2)")', description: 'x'),
      isTrue,
    );
    expect(goesBy(b, 'rotation')?.text, 'follow("$second")');
  });

  test('an effect that goes to another row leaves what followed it saying '
      'its row is gone', () {
    final followed = 'a/${effectLaneId(blur, 'blurriness')}';
    pick(b, 'rotation', 'follow("$followed")');
    expect(motions.said(b, 'rotation').fault, isNull, reason: '⛔premise');
    final row = session.laneVerbs.laneVerbLayerFor(a)!;
    session.laneVerbs.moveEffectsNamedByRows(
      [(row: row, effects: const [blur])],
      into: b,
      chain: row.effects,
    );
    expect(session.laneVerbs.laneVerbLayerFor(a)!.effects, isEmpty);
    expect(motions.said(b, 'rotation').fault, isNotNull);
  });

  test('🎯what is typed calls a row by the name it shows, and is written by '
      "the row's own", () {
    final label = motions.labelOf(a, 'b/rotation')!;
    expect(label, startsWith('B · '));
    expect(
      motions.write(a, 'rotation', 'follow("$label", 25)', description: 'x'),
      isTrue,
    );
    expect(goesBy(a, 'rotation')?.text, 'follow("b/rotation", 25)');
    expect(motions.said(a, 'rotation'), (
      text: 'follow("$label", 25)',
      fault: null,
    ));
    expect(
      motions.write(a, 'rotation', ' value ', description: 'x'),
      isTrue,
    );
    expect(goesBy(a, 'rotation'), isNull, reason: 'its keys alone');
    expect(motions.said(a, 'rotation').text, 'value');
  });

  test('🚨what is typed wrong is kept with why, and the last right one goes '
      'on', () {
    pick(a, 'rotation', 'wiggle(8, 24)');
    var told = 0;
    motions.drafts.addListener(() => told += 1);
    expect(
      motions.write(a, 'rotation', 'wigle(8, 24)', description: 'x'),
      isFalse,
    );
    expect(told, 1);
    expect(goesBy(a, 'rotation')?.text, 'wiggle(8, 24)');
    expect(motions.said(a, 'rotation'), (
      text: 'wigle(8, 24)',
      fault: AppText.strings.tlFaultUnknownName('wigle'),
    ));

    pick(a, 'rotation', 'loopOut()');
    expect(motions.said(a, 'rotation'), (
      text: 'loopOut()',
      fault: null,
    ), reason: 'another picked since is what the row says');
  });

  test('a row that is not there, and a circle, are told as such', () {
    String? fault(String typed) {
      expect(motions.write(a, 'rotation', typed, description: 'x'), isFalse);
      return motions.said(a, 'rotation').fault;
    }

    expect(
      fault('follow("ghost")'),
      AppText.strings.tlFaultUnknownRow('ghost'),
    );
    pick(b, 'rotation', 'follow("a/rotation")');
    final own = motions.labelOf(a, 'rotation')!;
    final other = motions.labelOf(a, 'b/rotation')!;
    expect(
      fault('follow("$other")'),
      AppText.strings.tlFaultCircle('$own → $other → $own'),
    );
    expect(fault('follow("$own")'), isNotNull, reason: 'itself');
    expect(fault('value +'), AppText.strings.tlFaultEndsShort);
  });

  test('rows of one name are told apart by the name they show', () {
    final cut = session.activeCutOrNull!;
    session.repository.replaceLayer(
      layer: cut.layers
          .firstWhere((layer) => layer.id == b)
          .copyWith(name: 'A'),
    );
    final names = {
      for (final (of: _, :rows) in motions.followable(a, 'opacity'))
        for (final row in rows) motions.labelOf(a, row.name),
    };
    final rows = [
      for (final (of: _, :rows) in motions.followable(a, 'opacity')) ...rows,
    ];
    expect(names, hasLength(rows.length));
  });

  test('🚨a value typed for a number of it lands on that number', () {
    pick(a, 'rotation', 'wiggle(8, 24)');
    session.laneVerbs.setLaneValueAt(
      a,
      numberLaneId('rotation', 1),
      0,
      '30',
      frameIsGlobal: false,
      description: 'x',
      scaleLinked: false,
    );
    expect(goesBy(a, 'rotation')?.text, 'wiggle(8, 30)');
  });

  test("🚨a value typed for an effect's row is the value the row shows", () {
    final lane = effectLaneId(blur, 'blurriness');
    motions.goBy(a, lane, 'value + 7', description: 'x');
    session.laneVerbs.setLaneValueAt(
      a,
      lane,
      0,
      '30',
      frameIsGlobal: false,
      description: 'x',
      scaleLinked: false,
    );
    final value = session.laneVerbs
        .laneVerbLayerFor(a)!
        .effects
        .single
        .parameters['blurriness']!;
    expect(value.track.keys[0]!.value, 23);
    expect(value.resolveAt(0), 30);
  });

  test("a number's row, and its text's, are the effect's they stand under",
      () {
    final lane = effectLaneId(blur, 'blurriness');
    motions.goBy(a, lane, 'wiggle(8, 24)', description: 'x');
    for (final under in [numberLaneId(lane, 1), expressionLaneId(lane)]) {
      final address = LaneRowAddress(a, under);
      expect(
        ownsTheLane(LaneRowAddress(a, effectGroupLaneId(blur)), address),
        isTrue,
        reason: under,
      );
      expect(
        currentRowIsInsideGroup(
          address,
          a,
          effectGroupLaneId(blur),
          effects: session.activeCutOrNull!.layers.first.effects,
        ),
        isTrue,
        reason: under,
      );
    }
    session.standOnRow(LaneRowAddress(a, numberLaneId(lane, 1)));
    expect(session.laneVerbs.effectStoodOn?.effect, blur);
  });

  test('the ways of moving a person keeps are kept on this device', () async {
    final room = Directory.systemTemp.createTempSync('anicel_motions_');
    deleteAfterSessionEnds(room);
    final path = '${room.path}/motion_presets.json';
    final library = MotionPresetLibrary(filePath: path);
    addTearDown(library.dispose);
    await library.save('둥실', 'value + time');
    final again = MotionPresetLibrary(filePath: path);
    addTearDown(again.dispose);
    await again.load();
    expect(again.presets.single.name, '둥실');
    expect(again.presets.single.text, 'value + time');
  });
}
