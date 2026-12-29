import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/services/import/import_bundles.dart';
import 'package:anicel/src/services/persistence/folder_grant.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_dialog.dart';
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/menu/opened_files_door.dart';
import 'package:anicel/src/ui/open_projects.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show buildAppTheme;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/solid_png_fixture.dart';
import '../../helpers/temp_dir.dart';

/// A BUNDLE'S LINE READS IN EVERY LANGUAGE, as narrow as the list gets.
///
/// 🐛검증/메인PC · 검증/서피스 2026-12-24 on I-233: 「Nouveau projet」 ran 8.9 px
/// past the name's cell and left the number no room; 「c001」 was 「c…」 after
/// 「新規プロジェクト」 on the widest window; and where a folder goes was cut
/// short in every language, naming the folder its own line names. And a run
/// in one: 「A1–A3 (3장)」 was two pixels short, as far in as it stands.
void main() {
  late Directory temp;
  setUpAll(loadTheAppFaces);
  setUp(() => temp = Directory.systemTemp.createTempSync('anicel-bundle-line'));
  tearDown(() => deleteTempQuietly(temp));

  for (final language in AppLanguage.values) {
    // The widest list and the narrowest — and an upright phone's, which has
    // the window's whole width under the picture (the-import-windows-list-
    // is-narrow-on-an-upright-phone-Q1).
    for (final Size(width: wide, height: tall) in const [
      Size(1024, 900),
      Size(2400, 900),
      Size(412, 915),
    ]) {
      testWidgets('${language.name}, $wide wide', (tester) async {
        AppText.settings.value = AppLanguageSettings(programLanguage: language);
        addTearDown(() => AppText.settings.value = const AppLanguageSettings());
        await tester.runAsync(() async {
          for (final name in ['c001', 'c002', 'background']) {
            final at = Directory('${temp.path}/$name')..createSync();
            for (final picture in ['A1', 'A2', 'A3']) {
              await writeSolidPng(at, '$picture.png');
            }
          }
        });
        final sorted = await sortOpened(
          await handedPaths([
            for (final name in ['c001', 'c002', 'background'])
              '${temp.path}/$name',
          ]),
        );
        final projects = OpenProjects(
          first: createDefaultProject(),
          openSession: (project) => EditorSessionManager(
            initialProject: project,
          ),
          letGo: (session) => session.dispose(),
        );
        addTearDown(projects.dispose);
        tester.view.physicalSize = Size(wide, tall);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildAppTheme(),
            home: Scaffold(
              body: ImportDialog(
                session: projects.active,
                picked: intoTheImportWindow(sorted),
                folders: foldersIntoTheImportWindow(sorted),
                projects: projects,
              ),
            ),
          ),
        );
        await settleLoadedPages(tester);

        ImportFileTable table() =>
            tester.widget<ImportFileTable>(find.byType(ImportFileTable));
        final bundles = [
          for (final row in table().rows)
            if (row.bundle != null) row.path,
        ];
        for (final (index, kind) in [
          ImportBundleKind.newProject,
          ImportBundleKind.media,
          ImportBundleKind.folder,
        ].indexed) {
          table().bundles!.kind.onPick([bundles[index]], kind);
          await tester.pump();
        }
        // The widest a size of four digits a side is written.
        Future<void> opened() async {
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
        }

        table().bundles!.onSize([bundles.first]);
        await opened();
        for (final side in ['width', 'height']) {
          await tester.enterText(
            find.byKey(ValueKey<String>('import-bundle-size-$side-field')),
            '8888',
          );
        }
        await tester.pump();
        await tester.tap(
          find.byKey(const ValueKey<String>('import-bundle-size-apply')),
        );
        await opened();
        expect(
          table().rows.firstWhere((row) => row.bundle != null).bundle!.into,
          contains('8888×8888'),
        );

        List<String> cutShort(Finder within) => [
          for (final at in find
              .descendant(
                of: within,
                matching: find.byWidgetPredicate((it) => it is RichText),
                matchRoot: true,
              )
              .evaluate())
            if (at.renderObject case final RenderParagraph said
                when said.didExceedMaxLines)
              said.text.toPlainText(),
        ];
        final runs = [
          for (final row in table().rows)
            if (row.inBundle != null) row.path,
        ];
        // One of a run each, and the pictures of the pool's as they are.
        expect(runs, hasLength(1 + 3 + 1));
        for (final run in runs) {
          expect(
            cutShort(find.byKey(ValueKey<String>('import-name-$run'))),
            isEmpty,
          );
        }
        for (final bundle in bundles) {
          final name = find.byKey(
            ValueKey<String>('import-bundle-name-$bundle'),
          );
          final into = find.byKey(
            ValueKey<String>('import-bundle-into-$bundle'),
          );
          expect(cutShort(name), isEmpty);
          expect(cutShort(into), isEmpty);
          expect(
            tester.getRect(name).right,
            lessThan(
              tester
                  .getRect(
                    find.byKey(
                      ValueKey<String>('import-bundle-count-$bundle'),
                    ),
                  )
                  .right,
            ),
          );
        }
      });
    }
  }
}
