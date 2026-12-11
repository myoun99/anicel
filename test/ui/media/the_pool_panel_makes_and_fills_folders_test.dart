import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/media/media_pool_folder_doors.dart';
import 'package:anicel/src/ui/media/media_pool_panel.dart';

/// I-221 in the pool panel: a folder's line, what it holds stood in under
/// it and folded away by its twirl; 「새 폴더」 on the pool's empty space and
/// on a file's line — 🗣️「미디어풀 빈 공간이나 항목 클릭해도 폴더 생성
/// 존재하게」 — and a file's line let go on a folder's, in it.
void main() {
  const one = 'C:/pool/one.wav';
  const two = 'C:/pool/two.wav';

  Future<EditorSessionManager> pumpPool(WidgetTester tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject().copyWith(
        mediaAssets: [
          MediaAsset(path: one, name: 'one'),
          MediaAsset(path: two, name: 'two'),
        ],
      ),
    );
    addTearDown(session.dispose);
    final pool = session.mediaPool;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            height: 400,
            child: ListenableBuilder(
              listenable: session,
              builder: (context, _) => MediaPoolPanel(
                assets: pool.mediaAssets,
                folders: pool.mediaFolders,
                folderVerbs: MediaPoolFolderVerbs(
                  add: pool.addMediaFolder,
                  rename: pool.renameMediaFolder,
                  toggle: pool.toggleMediaFolderCollapsed,
                  move: pool.moveIntoMediaFolder,
                  delete: pool.deleteMediaFolder,
                  filesIn: pool.mediaAssetsInFolder,
                ),
                usesOf: (_) => const [],
                onRenameAsset: (_, _) {},
                onRelinkAsset: (_, _, _) {},
                onRemoveAsset: (_) {},
                onPromoteAsset: (_) async => false,
                onExportAssetWav: (_) async => false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  Finder key(String value) => find.byKey(ValueKey<String>(value));
  Finder fileLine(String path) => key('media-asset-row-$path');
  const folderLine = 'media-folder-row-media-folder-1';

  Future<void> rightClick(WidgetTester tester, Offset at) async {
    final gesture = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();
  }

  Future<void> pickNewFolder(WidgetTester tester) async {
    await tester.tap(key('media-menu-new-folder'));
    await tester.pumpAndSettle();
  }

  double leftOfName(WidgetTester tester, String path) =>
      tester.getTopLeft(find.text(path.split('/').last.split('.').first)).dx;

  testWidgets('the pool\'s empty space makes a folder at the top', (
    tester,
  ) async {
    final session = await pumpPool(tester);
    await rightClick(
      tester,
      tester.getBottomLeft(key('media-pool-empty-space')) +
          const Offset(20, -20),
    );
    await pickNewFolder(tester);

    expect(session.mediaPool.mediaFolders.single.name, 'Folder 1');
    expect(key(folderLine), findsOneWidget);
  });

  testWidgets('a file\'s line makes a folder holding it, the file stood in '
      'under the folder\'s line and folded away by its twirl', (tester) async {
    final session = await pumpPool(tester);
    final atTheTop = leftOfName(tester, one);
    await rightClick(tester, tester.getCenter(fileLine(one)));
    await pickNewFolder(tester);

    final folder = session.mediaPool.mediaFolders.single;
    expect(session.mediaPool.mediaAssets.first.folderId, folder.id);
    expect(
      tester.getTopLeft(fileLine(one)).dy,
      greaterThan(tester.getTopLeft(key(folderLine)).dy),
    );
    expect(leftOfName(tester, one), greaterThan(atTheTop));
    expect(leftOfName(tester, two), atTheTop);

    await tester.tap(key('media-folder-twirl-media-folder-1'));
    await tester.pumpAndSettle();
    expect(fileLine(one), findsNothing);
    expect(fileLine(two), findsOneWidget);
  });

  testWidgets('a file\'s line let go on a folder\'s goes in it', (
    tester,
  ) async {
    final session = await pumpPool(tester);
    session.mediaPool.addMediaFolder();
    await tester.pumpAndSettle();

    final drag = await tester.startGesture(
      tester.getCenter(find.text('two')),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(0, 8));
    await tester.pump();
    await drag.moveTo(tester.getCenter(key(folderLine)));
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();

    final folder = session.mediaPool.mediaFolders.single;
    expect(session.mediaPool.mediaAssets.last.folderId, folder.id);
    expect(session.mediaPool.mediaAssets.first.folderId, isNull);
  });
}
