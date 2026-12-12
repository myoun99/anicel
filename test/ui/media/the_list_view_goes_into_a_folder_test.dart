import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/media_folder.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/media/media_drop_verdict.dart';
import 'package:anicel/src/ui/media/media_pool_folder_doors.dart';
import 'package:anicel/src/ui/media/media_pool_lines.dart';
import 'package:anicel/src/ui/media/media_pool_panel.dart';
import 'package:anicel/src/ui/media/media_pool_view.dart';

/// 🗣️F-702 (유저 2026-12-12): 「리스트보기에서도 똑같이 위에 폴더 줄 두도록
/// … 폴더 더블클릭하면 아이콘보기처럼 폴더 내부로 이동하니까 그거
/// 리스트보기에서도 통일」 — and 「파일 그랩시 리스트보기에서 다른 파일 위에
/// 올릴때 … 이름쪽행을 강조색」.
void main() {
  const one = 'C:/pool/one.wav';
  const two = 'C:/pool/two.wav';

  late ValueNotifier<MediaPoolView> view;
  late ValueNotifier<bool?> verdict;

  Future<EditorSessionManager> pumpPool(WidgetTester tester) async {
    view = ValueNotifier(const MediaPoolView());
    addTearDown(view.dispose);
    verdict = ValueNotifier<bool?>(null);
    addTearDown(verdict.dispose);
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
            width: 400,
            height: 600,
            child: MediaDropVerdictScope(
              verdict: verdict,
              child: ListenableBuilder(
                listenable: Listenable.merge([session, view]),
                builder: (context, _) => MediaPoolPanel(
                  picks: session.mediaPoolPicks,
                  assets: pool.mediaAssets,
                  folders: pool.mediaFolders,
                  folderVerbs: MediaPoolFolderVerbs(
                    add: pool.addMediaFolder,
                    rename: pool.renameMediaFolder,
                    toggle: pool.toggleMediaFolderCollapsed,
                    move: pool.moveIntoMediaFolder,
                    moveBeside: pool.moveMediaBeside,
                    delete: pool.deleteMediaFolder,
                    filesIn: pool.mediaAssetsInFolder,
                    holds: pool.mediaFolderHolds,
                  ),
                  view: view.value,
                  onView: (next) => view.value = next,
                  onOpenAsset: (_) {},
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
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  Finder key(String value) => find.byKey(ValueKey<String>(value));
  Finder row(String path) => key('media-asset-row-$path');
  Finder folderName(MediaFolderId id) => key('media-folder-name-${id.value}');
  Finder placeName(MediaFolderId? id) =>
      key('media-place-${id?.value ?? 'top'}');
  Finder cellsOf(String path) => find.byWidgetPredicate(
    (widget) =>
        widget.key is ValueKey<String> &&
        (widget.key! as ValueKey<String>).value.startsWith(
          'media-pool-cell-',
        ) &&
        (widget.key! as ValueKey<String>).value.endsWith('-$path'),
  );
  Finder takerOf(Finder what) =>
      find.ancestor(of: what, matching: find.byType(MediaPoolDropBeside));

  /// What lifts is picked (F-702-Q5) — and a press picks it.
  Future<void> pick(WidgetTester tester, Finder at) async {
    await tester.tapAt(tester.getCenter(at), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> doubleClick(WidgetTester tester, Finder at) async {
    await tester.tap(at);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(at);
    await tester.pumpAndSettle();
  }

  test('both views stand in the one place, and keep it across a switch', () {
    const folder = MediaFolderId('f');
    const list = MediaPoolView(inside: folder);
    expect(list.where, folder);
    expect(list.copyWith(icons: true).where, folder);
    expect(list.copyWith(icons: true).copyWith(icons: false).where, folder);
  });

  test('the lines standing in a folder are what it holds, from depth 0, its '
      'folders unfolded under it; a folder that is not there is the top', () {
    final assets = [
      MediaAsset(path: one, name: 'one', folderId: const MediaFolderId('a')),
      MediaAsset(path: two, name: 'two', folderId: const MediaFolderId('b')),
    ];
    const folders = [
      MediaFolder(id: MediaFolderId('a'), name: 'a'),
      MediaFolder(
        id: MediaFolderId('b'),
        name: 'b',
        folderId: MediaFolderId('a'),
      ),
    ];
    final inA = mediaPoolLines(
      assets,
      folders,
      place: const MediaFolderId('a'),
    );
    expect([for (final line in inA) (line.runtimeType, line.depth)], [
      (MediaPoolFolderLine, 0),
      (MediaPoolFileLine, 1),
      (MediaPoolFileLine, 0),
    ]);
    expect(
      (inA[1] as MediaPoolFileLine).asset.path,
      two,
      reason: 'b, unfolded, lays what it holds under it',
    );
    expect(
      mediaPoolLines(assets, folders, place: const MediaFolderId('gone')),
      hasLength(mediaPoolLines(assets, folders).length),
    );
  });

  testWidgets('the list stands under the place line; a double click on a '
      'folder\'s name goes in, its twirl still folds it where it stands', (
    tester,
  ) async {
    final session = await pumpPool(tester);
    final pool = session.mediaPool;
    final folder = pool.addMediaFolder(holdingFile: one);
    await tester.pumpAndSettle();
    expect(placeName(null), findsOneWidget);
    expect(row(one), findsOneWidget, reason: 'its folder is unfolded');
    expect(row(two), findsOneWidget);

    await tester.tap(key('media-folder-twirl-${folder.value}'));
    await tester.pumpAndSettle();
    expect(row(one), findsNothing, reason: 'folded where it stands');
    expect(view.value.inside, isNull);

    await doubleClick(tester, folderName(folder));
    expect(view.value.inside, folder);
    expect(row(one), findsOneWidget, reason: 'what it holds, folded or not');
    expect(row(two), findsNothing);
    expect(folderName(folder), findsNothing, reason: 'it is the place');
    expect(placeName(folder), findsOneWidget);

    await tester.tap(key('media-folder-up'));
    await tester.pumpAndSettle();
    expect(view.value.inside, isNull);
    expect(row(two), findsOneWidget);
  });

  testWidgets('what is let go on the list\'s empty space goes in the folder '
      'it stands in, as on the pictures\' own', (tester) async {
    final session = await pumpPool(tester);
    final pool = session.mediaPool;
    final here = pool.addMediaFolder(holdingFile: one);
    final away = pool.addMediaFolder(holdingFile: two);
    pool.moveIntoMediaFolder(folders: {away}, into: here);
    view.value = view.value.copyWith(inside: here);
    await tester.pumpAndSettle();
    expect(row(two), findsOneWidget, reason: 'in the folder inside here');

    await pick(tester, row(two));
    final drag = await tester.startGesture(
      tester.getCenter(row(two)),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(0, 8));
    await tester.pump();
    await drag.moveTo(
      tester.getBottomLeft(key('media-pool-empty-space')) +
          const Offset(20, -20),
    );
    await tester.pump();
    expect(verdict.value, isTrue);
    await drag.up();
    await tester.pumpAndSettle();
    expect(pool.mediaAssets.last.folderId, here);
  });

  // ↩️Till F-702 ④ the name lit whole and the file went in its folder
  // anywhere on it; a line now takes a drag as a layer row does — beside it,
  // at the nearer edge, its caret on the name.
  testWidgets('a file dragged over another file\'s line marks that line\'s '
      'name and is let go beside it, in its folder; the columns take '
      'nothing', (tester) async {
    final session = await pumpPool(tester);
    final pool = session.mediaPool;
    final folder = pool.addMediaFolder(holdingFile: one);
    await tester.pumpAndSettle();
    expect(takerOf(row(one)), findsOneWidget);
    expect(cellsOf(one), findsWidgets);
    expect(takerOf(cellsOf(one).first), findsNothing);

    await pick(tester, row(two));
    final drag = await tester.startGesture(
      tester.getCenter(row(two)),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(0, 8));
    await tester.pump();
    await drag.moveTo(tester.getCenter(row(one)));
    await tester.pump();
    expect(verdict.value, isTrue);
    expect(
      find.descendant(
        of: takerOf(row(one)),
        matching: key('media-pool-drop-after-file $one'),
      ),
      findsOneWidget,
    );
    await drag.up();
    await tester.pumpAndSettle();
    expect(pool.mediaAssets.last.folderId, folder);
  });
}
