import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/storyboard_video_row_name.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/timeline/layer_row_drag.dart'
    show LayerRowDragTarget;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_track_of_a_kind_unread.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/storyboard_host.dart';

/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q3 「이름 + 경고 아이콘 행」 · -Q4 「제자리에 고정 — 지우기만 된다」): a
/// track of a kind this build has no word for stands on the conte's rail
/// as its V row alone, a warning — as a row of such a kind stands on the
/// timeline's. Unlike that row it is not deleted either (-Q9 「지우기 없이
/// 고정」, 유저 12-11): nothing in this build deletes a track.
void main() {
  const holo = TrackId('holo-track');

  Finder keyed(String key) => find.byKey(ValueKey<String>(key));

  testWidgets('🎯its V row alone wears the warning, and nothing on it is '
      'pressed: no fx switch, no pick of the track, no drag', (tester) async {
    final read = createDefaultProject();
    final project = read.withTracksOfEveryTimeline(
      (tracks) => [...tracks, aTrackOfAKindUnread(id: holo.value)],
    );
    final known = read.tracks.single.id.value;

    final session = await pumpStoryboardHost(tester, project);

    expect(keyed('storyboard-track-unread-${holo.value}'), findsOneWidget);
    expect(keyed('storyboard-track-unread-$known'), findsNothing);
    expect(
      find.descendant(
        of: keyed('storyboard-track-label-row-${holo.value}'),
        matching: find.text(storyboardVideoRowName(1)),
      ),
      findsOneWidget,
    );
    // Its rows are in what its file wrote: none stands on the rail.
    for (final row in ['transition', 'camera']) {
      expect(keyed('storyboard-$row-label-$known'), findsOneWidget);
      expect(keyed('storyboard-$row-label-${holo.value}'), findsNothing);
    }
    expect(find.named('storyboard-track-fx-$known'), findsOneWidget);
    expect(find.named('storyboard-track-fx-${holo.value}'), findsNothing);
    // It still selects, as every row does (F-322); it does not move.
    bool moves(String track) => tester
        .widget<LayerRowDragTarget>(
          find.ancestor(
            of: keyed('storyboard-track-label-row-$track'),
            matching: find.byType(LayerRowDragTarget),
          ),
        )
        .canReorder;
    expect(moves(known), isTrue, reason: 'premise: two tracks');
    expect(moves(holo.value), isFalse);

    await tester.tap(keyed('storyboard-track-select-${holo.value}'));
    await tester.tap(
      find.named('storyboard-layer-type-button-v-${holo.value}'),
    );
    await tester.pumpAndSettle();

    expect(session.editingSession.selectedTrackId, isNot(holo));
  });

  test('a track of such a kind the session stood on is not the track it '
      'works on — the first it reads is', () {
    final read = createDefaultProject();
    final known = read.tracks.single;
    final session = EditorSessionManager(
      initialProject: read.withTracksOfEveryTimeline(
        (tracks) => [
          known.copyWith(cuts: const []),
          aTrackOfAKindUnread(id: holo.value),
        ],
      ),
    );
    addTearDown(session.dispose);

    session.editingSession.setSelectedTrackId(holo);

    expect(session.selectedTrackId, known.id);
  });
}
