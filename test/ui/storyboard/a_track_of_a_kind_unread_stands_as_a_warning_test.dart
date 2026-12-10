import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/storyboard_video_row_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_track_of_a_kind_unread.dart';
import '../../helpers/named_finders.dart';
import '../../helpers/storyboard_host.dart';

/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q3 「이름 + 경고 아이콘 행」 · -Q4 「제자리에 고정 — 지우기만 된다」): a
/// track of a kind this build has no word for stands on the conte's rail
/// as its V row alone, a warning — as a row of such a kind stands on the
/// timeline's.
void main() {
  testWidgets('🎯its V row wears the warning, and nothing on it is pressed: '
      'no fx switch, no pick of the track', (tester) async {
    final read = createDefaultProject();
    final project = read.withTracksOfEveryTimeline(
      (tracks) => [...tracks, aTrackOfAKindUnread(id: 'holo-track')],
    );
    final known = read.tracks.single.id;

    final session = await pumpStoryboardHost(tester, project);

    expect(
      find.byKey(const ValueKey<String>('storyboard-track-unread-holo-track')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey<String>('storyboard-track-unread-${known.value}')),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(
          const ValueKey<String>('storyboard-track-label-row-holo-track'),
        ),
        matching: find.text(storyboardVideoRowName(1)),
      ),
      findsOneWidget,
    );
    expect(find.named('storyboard-track-fx-${known.value}'), findsOneWidget);
    expect(find.named('storyboard-track-fx-holo-track'), findsNothing);

    await tester.tap(
      find.byKey(const ValueKey<String>('storyboard-track-select-holo-track')),
    );
    await tester.pumpAndSettle();

    expect(session.selectedTrackId, known);
  });
}
