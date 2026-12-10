import '../models/project.dart';
import 'project_lookup.dart';

/// Which kind of element an [UnreadPart] is.
enum UnreadFamily { effect }

/// One kind of element this build has no word for, as a project holds it
/// (`LayerEffect.unread`) — what the open door names.
typedef UnreadPart = ({UnreadFamily family, String kindWord});

/// The kinds of [project]'s elements this build has no word for — each
/// once, as the project first names it: what the open door says as the
/// project opens, the elements kept where they stood as warnings
/// (🗣️유저 12-10, card files-open-across-versions-from-the-public-release
/// -Q3: 「신 파일이어도 열 수는 있고 못 불러온 항목만 빨간색/경고 아이콘」).
List<UnreadPart> unreadPartsOf(Project project) => List.unmodifiable({
  for (final effect in projectEffectsAnywhere(project))
    if (effect.unread case final unread?)
      (family: UnreadFamily.effect, kindWord: unread.kindWord),
});
