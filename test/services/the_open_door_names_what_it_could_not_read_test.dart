import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/unread_parts.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q3): 「열 때 알림 한 번」 — what a project holds of kinds this build has
/// no word for, each kind once, as the project first names it, wherever it
/// stands: a track's chain or a row's.
void main() {
  LayerEffect unread(String id, String kind) => LayerEffect.fromJson({
    'id': {'value': id},
    'kind': kind,
  });

  Project wearing({
    List<LayerEffect> onTrack = const [],
    List<LayerEffect> onRow = const [],
  }) {
    return createDefaultProject().withTracksOfEveryTimeline(
      (tracks) => [
        for (final (at, track) in tracks.indexed)
          if (at > 0)
            track
          else
            track.copyWith(
              effects: onTrack,
              cuts: [
                for (final (at, cut) in track.cuts.indexed)
                  if (at > 0)
                    cut
                  else
                    cut.copyWith(
                      layers: [
                        for (final (at, row) in cut.layers.indexed)
                          if (at > 0) row else row.copyWith(effects: onRow),
                      ],
                    ),
              ],
            ),
      ],
    );
  }

  test('🎯each kind once, the track\'s and a row\'s alike', () {
    final project = wearing(
      onTrack: [unread('a', 'glow2'), unread('b', 'haze')],
      onRow: [unread('c', 'glow2'), unread('d', 'mist')],
    );

    expect(unreadPartsOf(project), [
      (family: UnreadFamily.effect, kindWord: 'glow2'),
      (family: UnreadFamily.effect, kindWord: 'haze'),
      (family: UnreadFamily.effect, kindWord: 'mist'),
    ]);
  });

  test('a project of known kinds names none', () {
    expect(
      unreadPartsOf(
        wearing(
          onRow: [
            LayerEffect.defaults(
              id: const EffectId('b'),
              kind: EffectKind.blur,
            ),
          ],
        ),
      ),
      isEmpty,
    );
  });

  test('the notice names each by its family, in one line', () {
    expect(
      AppStrings.of(AppLanguage.en).unreadParts(const [
        (family: UnreadFamily.effect, kindWord: 'glow2'),
        (family: UnreadFamily.effect, kindWord: 'haze'),
      ]),
      'Kept as warnings — this version cannot read them: '
      'effect “glow2”, effect “haze”',
    );
  });
}
