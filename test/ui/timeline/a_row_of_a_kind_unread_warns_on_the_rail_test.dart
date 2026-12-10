import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/ui/editor_command_actions.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/timeline_host.dart';

/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release):
/// -Q3 「이름 + 경고 아이콘 행」 — a row of a kind this build has no word for
/// stands on the rail, its name read as a hidden row's, its warning lit
/// after it; -Q6 — a row holding cells of a type it has none for wears the
/// warning alone; -Q5 「막고 이유를 알린다」 — a 겸용, copy or duplicate of
/// a cut holding one stands down and says why.
void main() {
  final born = createDefaultProject();
  final cut = born.tracks.single.cuts.single;
  final drawn = cut.layers.firstWhere(
    (row) => row.kind == LayerKind.animation,
  );
  final hologram = Layer.fromJson({
    'id': {'value': 'holo'},
    'name': 'Hologram 1',
    'kind': 'hologram',
  });
  final drawnJson = drawn.toJson();
  final cued = Layer.fromJson({
    ...drawnJson,
    'timeline': [
      ...drawnJson['timeline'] as List<dynamic>,
      {
        'index': 90,
        'exposure': {'type': 'cue'},
      },
    ],
  });

  Project projectOf(List<Layer> layers) => born.copyWith(
    tracks: [
      born.tracks.single.copyWith(cuts: [cut.copyWith(layers: layers)]),
    ],
  );

  Finder warningOf(LayerId id) =>
      find.byKey(ValueKey<String>('layer-unread-${id.value}'));

  testWidgets('🎯the unread row wears its warning, its name dimmed; the row '
      'of unread cells its warning alone; a known row none', (tester) async {
    final session = await pumpTimelineHost(
      tester,
      projectOf([
        for (final row in cut.layers)
          if (row.id == drawn.id) cued else row,
        hologram,
      ]),
    );
    final error = Theme.of(
      tester.element(find.byType(Scaffold).first),
    ).colorScheme.error;

    expect(tester.widget<Icon>(warningOf(hologram.id)).color, error);
    expect(tester.widget<Icon>(warningOf(drawn.id)).color, error);
    for (final row in cut.layers.where((row) => row.id != drawn.id)) {
      expect(warningOf(row.id), findsNothing, reason: row.name);
    }
    Color? inkOf(String name) => tester
        .widget<RichText>(find.text(name, findRichText: true).first)
        .text
        .style
        ?.color;
    expect(inkOf('Hologram 1')?.a, closeTo(AppColors.offAlpha, 0.01));
    expect(inkOf(drawn.name)?.a, isNot(closeTo(AppColors.offAlpha, 0.01)));
    expect(session.activeCutOrNull, isNotNull);
  });

  testWidgets('🎯a duplicate or a 겸용 of a cut holding one stands down and '
      'says why', (tester) async {
    final session = EditorSessionManager(
      initialProject: projectOf([...cut.layers, hologram]),
    );
    addTearDown(session.dispose);
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (built) {
            context = built;
            return const SizedBox();
          },
        ),
      ),
    );
    final notice = find.byKey(
      const ValueKey<String>('unread-rows-make-no-copy-notice'),
    );
    int cuts() =>
        session.repository.requireProject().tracks.single.cuts.length;

    StoryboardToolbarPanelContext(session, waitIn: context).duplicate();
    await tester.pumpAndSettle();
    expect(notice, findsOneWidget);
    expect(cuts(), 1);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();

    StoryboardToolbarPanelContext(session, waitIn: context).copyFrame();
    await tester.pumpAndSettle();
    expect(notice, findsOneWidget);
    expect(session.cutClipboard.holdsCuts, isFalse);
    Navigator.of(context).pop();
    await tester.pumpAndSettle();

    final converting = showConvertActiveCutToLinked(context, session);
    await tester.pumpAndSettle();
    expect(notice, findsOneWidget);
    Navigator.of(context).pop();
    await converting;
  });
}
