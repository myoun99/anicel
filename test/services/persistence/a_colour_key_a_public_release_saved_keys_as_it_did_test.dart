import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart';
import 'package:anicel/src/services/cel_source_effect_pass.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_project_carry.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_file_a_public_release_saved.dart';
import '../../helpers/a_project_showing_its_cels.dart';
import '../../helpers/project_scratch_folder.dart';

/// The colour keys 1.0.0 saved, written by its own code: build 1111's head
/// (995947b75) saved a row of six — at its defaults, a colour of its own at
/// 60, black at all of it, its Amount keyed, its colour keyed, switched off
/// — and wrote beside them what it applied of each at frames 0 to 5
/// (`CelColorKey.fromResolved` of each alone).
const _sample =
    'test/fixtures/public_files/carried_up/anicel_v41_colour_keys';

/// 🗣️I-226-Q5 (유저 2026-12-17) made a colour key's share its effect
/// opacity, whole by default, and its key colour blue by default; 1.0.0
/// wrote its Amount, none by default, and black. 🗣️유저 2026-12-09 (card
/// files-open-across-versions-from-the-public-release): 「공개하면
/// 마이그레이션 해야하긴하겟지」 — a key 1.0.0 saved keys here as it keyed
/// there ([carryAnicelProjectUp]).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('each colour key 1.0.0 saved keys, frame by frame, as 1.0.0 keyed '
      'it', () async {
    final facts =
        jsonDecode(File('$_sample.facts.json').readAsStringSync())
            as Map<String, dynamic>;
    final opened = await const AnicelFileService().open(
      filePath: '$_sample.anicel',
    );

    final row = _rowOf(
      opened.project,
      cut: facts['cut'] as String,
      row: facts['row'] as String,
    );
    expect(_appliedOf(row.effects), facts['applied']);
  });

  test('a colour key this build saves is read as it was written, not as '
      '1.0.0 wrote one', () async {
    final folder = await Directory.systemTemp.createTemp('qa-colour-key');
    deleteAfterSessionEnds(folder);
    final key = LayerEffect.defaults(
      id: const EffectId('fresh'),
      kind: EffectKind.colorKey,
    );
    final saved = File('${folder.path}/fresh.anicel');
    await const AnicelFileService().save(
      project: _projectKeyedBy([key]),
      brushFrameStore: BrushFrameStore(),
      filePath: saved.path,
    );

    final opened = await const AnicelFileService().open(filePath: saved.path);
    final applied = _appliedOf(
      _rowOf(opened.project, cut: 'public-a', row: 'keyed').effects,
    );
    expect(applied['fresh'], everyElement(_blueWhole));
    expect(_appliedOf([key])['fresh'], everyElement(_blueWhole));
  });

  // ⚖️The save law (`anicelReadableFromFormatVersion`): a format an older
  // reader would misread raises what it says its bones are read from — and
  // 1.0.0 reads a key this build writes as switched off and black. 🔜
  // I-226-Q9 asks the user whether 1.0.0 should open it instead, the key
  // left as an effect it cannot read.
  test('1.0.0 turns away a file this build saves, as one whose bones it '
      'cannot read', () async {
    final folder = await Directory.systemTemp.createTemp('qa-colour-key');
    deleteAfterSessionEnds(folder);
    final saved = File('${folder.path}/past-1.0.0.anicel');
    await const AnicelFileService().save(
      project: _projectKeyedBy([
        LayerEffect.defaults(
          id: const EffectId('k'),
          kind: EffectKind.colorKey,
        ),
      ]),
      brushFrameStore: BrushFrameStore(),
      filePath: saved.path,
    );

    final released = formatSavedIn(
      File('test/fixtures/public_files/anicel_v41.anicel'),
    );
    expect(readableFromIn(saved), greaterThan(released));
  });

  test('a format 41 colour key is carried wherever a chain holds it, and '
      'nothing else is', () {
    Map<String, dynamic> radial() => {
      'kind': 'radialBlur',
      'parameters': {
        'amount': {'value': 30},
      },
    };
    Map<String, dynamic> key() => {
      'kind': 'colorKey',
      'parameters': {
        'amount': {'value': 30},
      },
    };
    Map<String, dynamic> project() => {
      'tracks': [
        {
          'effects': [key(), radial()],
          'conte': {
            'effects': [key()],
          },
          'cuts': [
            {
              'layers': [
                {
                  'effects': [key()],
                },
              ],
            },
          ],
        },
      ],
    };

    final carried = carryAnicelProjectUp(project(), saved: 41);
    final track = (carried['tracks'] as List).single as Map<String, dynamic>;
    final cut = (track['cuts'] as List).single as Map;
    final row = (cut['layers'] as List).single as Map;
    final chains = [
      track['effects'] as List,
      (track['conte'] as Map)['effects'] as List,
      row['effects'] as List,
    ];
    for (final chain in chains) {
      final read = LayerEffect.fromJson({
        ...chain.first as Map<String, dynamic>,
        'id': const EffectId('k').toJson(),
      });
      expect(read.parameters['effectOpacity']!.value, 30);
      expect(read.colors['keyColor']!.keys.values.single.value, 0xFF000000);
    }
    expect(chains.first.last, radial(), reason: 'a radial blur has an Amount');
    expect(
      carryAnicelProjectUp(project(), saved: 42),
      project(),
      reason: 'a file this format wrote is read as it is',
    );
  });
}

final _blueWhole = {
  'red': 0,
  'green': 0,
  'blue': 255,
  'tolerance': 0,
  'amount': 1.0,
  'operation': CelKeyOperation.eraseMatches.name,
};

/// The project 1.0.0's sample was: row `keyed` of cut `public-a` showing
/// one picture, wearing [effects].
Project _projectKeyedBy(List<LayerEffect> effects) {
  const key = BrushFrameKey(
    projectId: ProjectId('default-project'),
    trackId: TrackId('public-track'),
    cutId: CutId('public-a'),
    layerId: LayerId('keyed'),
    frameId: FrameId('one'),
  );
  final shown = showingCels(createDefaultProject(), [key]);
  final [track, ...tracks] = shown.tracks;
  return shown.copyWith(
    tracks: [
      track.copyWith(
        cuts: [
          for (final cut in track.cuts)
            if (cut.id == key.cutId)
              cut.copyWith(
                layers: [
                  for (final layer in cut.layers)
                    if (layer.id == key.layerId)
                      layer.copyWith(effects: effects)
                    else
                      layer,
                ],
              )
            else
              cut,
        ],
      ),
      ...tracks,
    ],
  );
}

Layer _rowOf(Project project, {required String cut, required String row}) =>
    [
      for (final track in project.tracks)
        for (final held in track.cuts)
          if (held.id.value == cut) ...held.layers,
    ].singleWhere((layer) => layer.id.value == row);

/// What a cel's pass applies of each of [effects], alone, at frames 0 to
/// 5 — none where it is dropped — in the words 1.0.0's facts are.
Map<String, Object?> _appliedOf(List<LayerEffect> effects) =>
    jsonDecode(
          jsonEncode({
            for (final effect in effects)
              effect.id.value: [
                for (var frame = 0; frame < 6; frame += 1)
                  switch (resolveLayerEffectsAt(
                    effects: [effect],
                    frameIndex: frame,
                    blocks: null,
                    worn: null,
                  )) {
                    [final resolved] => switch (CelColorKey.fromResolved(
                      resolved,
                    )) {
                      final key? => {
                        'red': key.red,
                        'green': key.green,
                        'blue': key.blue,
                        'tolerance': key.tolerance,
                        'amount': key.amount,
                        'operation': key.operation.name,
                      },
                      null => null,
                    },
                    _ => null,
                  },
              ],
          }),
        )
        as Map<String, Object?>;
