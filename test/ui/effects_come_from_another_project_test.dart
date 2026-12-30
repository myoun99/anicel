import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/effects_by_row.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/session/project_file_door.dart' show SaveAsked;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/model_vocabulary.dart';
import 'package:anicel/src/ui/timeline/timeline_bar_menus.dart';
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/an_effect_held.dart';
import '../helpers/temp_dir.dart';
import '../helpers/wait_window.dart';

/// 🗣️the-fx-system-grows-with-its-users-Q5 (유저 2026-12-29) = B: 「프로젝트
/// 파일을 열지 않고 그 안의 레이어를 골라 이펙트만 가져온다」.
void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('qa_fx_from_'));
  tearDown(() {
    FolderPicker.debugFilePicker = null;
    ProviderDocuments.debugReset();
    deleteTempQuietly(folder);
  });

  final soft = effectHeld(EffectKind.blur, const {'blurriness': 9});
  final tiles = effectHeld(EffectKind.mosaic);
  final loud = effectHeld(EffectKind.noiseRemoval);

  /// The default project with [soft] on its row A, [tiles] on its track and
  /// [loud] on its first S row.
  Project withEffects() {
    final base = createDefaultProject();
    final track = base.tracks.single;
    final cut = track.cuts.single;
    return base.copyWith(
      tracks: [
        track.copyWith(
          effects: [tiles],
          seLayers: [
            for (final row in track.seLayers)
              if (row == track.seLayers.first)
                row.copyWith(effects: [loud])
              else
                row,
          ],
          cuts: [
            cut.copyWith(
              layers: [
                for (final row in cut.layers)
                  if (row.kind.name == 'animation')
                    row.copyWith(effects: [soft, tiles])
                  else
                    row,
              ],
            ),
          ],
        ),
      ],
    );
  }

  Future<String> saved(WidgetTester tester, Project project) async {
    final path = '${folder.path.replaceAll(r'\', '/')}/other.anicel';
    final session = EditorSessionManager(initialProject: project);
    await tester.runAsync(
      () => session.projectDoor.saveProjectToFile(
        path,
        asked: SaveAsked.byAPerson,
      ),
    );
    session.dispose();
    return path;
  }

  testWidgets('its rows are read out of its document: the track\'s own, then '
      'each cut\'s', (tester) async {
    final project = withEffects();
    final path = await saved(tester, project);
    final read = await tester.runAsync(
      () => const AnicelFileService().projectIn(path),
    );
    final rows = effectsByRow(read!);
    final track = project.tracks.single;
    expect(
      [for (final row in rows) (row.cut, row.row)],
      [
        (null, track.name),
        (null, track.seLayers.first.name),
        for (final row in track.cuts.single.layers.reversed)
          if (row.effects.isNotEmpty) (track.cuts.single.name, row.name),
      ],
    );
    expect(rows.first.effects, [tiles]);
    expect(rows.last.effects, [soft, tiles]);

    final other = File('${folder.path}/not.anicel')..writeAsStringSync('no');
    await tester.runAsync(
      () => expectLater(
        const AnicelFileService().projectIn(other.path),
        throwsA(isA<Exception>()),
      ),
    );
  });

  test('of a cut the top row comes first, as its timeline shows them', () {
    final base = createDefaultProject();
    final track = base.tracks.single;
    final cut = track.cuts.single;
    final a = cut.layers.firstWhere((row) => row.kind.name == 'animation');
    final rows = effectsByRow(
      base.copyWith(
        tracks: [
          track.copyWith(
            cuts: [
              cut.copyWith(
                layers: [
                  a.copyWith(name: 'under', effects: [soft]),
                  a.copyWith(
                    id: const LayerId('over'),
                    name: 'over',
                    effects: [tiles],
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
    expect([for (final row in rows) row.row], ['over', 'under']);
  });

  group('the menu\'s row', () {
    late EditorSessionManager session;
    setUp(
      () => session = EditorSessionManager(
        initialProject: createDefaultProject(),
      ),
    );
    tearDown(() => session.dispose());

    /// Presses it, [picked] being what the person picks.
    Future<void> press(WidgetTester tester, String? picked) async {
      FolderPicker.debugFilePicker = ({
        required acceptedTypeGroups,
        required allowMultiple,
      }) async => [
        if (picked == null)
          const FolderGrant.cancelled()
        else
          FolderGrant.granted(path: picked, kind: GrantKind.file),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => TimelineBarMenus(
                session: session,
                panel: TimelineToolbarPanelContext(session),
              )
                  .effects(context)
                  .whereType<PanelFlyoutItem>()
                  .singleWhere((item) => item.keyValue == 'fx-presets')
                  .submenuBuilder!()
                  .whereType<PanelFlyoutItem>()
                  .singleWhere(
                    (item) => item.keyValue == 'effects-from-project',
                  )
                  .onSelected!(),
              child: const Text('press'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('press'));
      await tester.pump();
    }

    final window = find.byKey(
      const ValueKey<String>('effects-of-a-project-window'),
    );
    Finder row(int at) =>
        find.byKey(ValueKey<String>('effects-of-a-project-$at'));

    testWidgets('🚨lists the picked project\'s rows by cut, name and effects, '
        'and one pressed puts its effects on the row stood on — one undo', (
      tester,
    ) async {
      final project = withEffects();
      final cut = project.tracks.single.cuts.single;
      final a = cut.layers.lastWhere((row) => row.effects.isNotEmpty);
      await press(tester, await saved(tester, project));
      await settleBehindTheWaitWindow(tester, () => window.evaluate().isNotEmpty);
      await tester.pumpAndSettle();

      expect(
        find.text(
          '${cut.name} / ${a.name} — '
          '${effectNames([soft, tiles], AppText.language)}',
        ),
        findsWidgets,
      );
      expect(
        tester.widget<TextButton>(row(1)).onPressed,
        isNull,
        reason: 'a picture\'s row takes no sound effect',
      );
      await tester.tap(row(2));
      await tester.pumpAndSettle();

      expect(window, findsNothing);
      final put = session.activeLayer!.effects;
      expect([for (final effect in put) effect.kind], [
        EffectKind.blur,
        EffectKind.mosaic,
      ]);
      expect(put.first.parameterOf('blurriness').value, 9);
      expect(put.first.id, isNot(soft.id));
      session.undo();
      expect(session.activeLayer!.effects, isEmpty);
    });

    testWidgets('says of one with no effects that it has none, and of one '
        'that does not read that it does not', (tester) async {
      final bare = await saved(tester, createDefaultProject());
      final said = find.text(AppText.strings.projectHasNoEffects('other.anicel'));
      await press(tester, bare);
      await settleBehindTheWaitWindow(tester, () => said.evaluate().isNotEmpty);
      expect(said, findsOneWidget);
      expect(window, findsNothing);

      File(bare).writeAsStringSync('torn');
      final unread = find.text(AppText.strings.imUnreadable('other.anicel'));
      await tester.pumpWidget(const SizedBox());
      await press(tester, bare);
      await settleBehindTheWaitWindow(
        tester,
        () => unread.evaluate().isNotEmpty,
      );
      expect(unread, findsOneWidget);
      expect(session.activeLayer!.effects, isEmpty);
    });

    testWidgets('does nothing where the person backs out', (tester) async {
      await press(tester, null);
      await tester.pumpAndSettle();
      expect(window, findsNothing);
      expect(find.byType(Dialog), findsNothing);
      expect(session.activeLayer!.effects, isEmpty);
    });
  });
}
