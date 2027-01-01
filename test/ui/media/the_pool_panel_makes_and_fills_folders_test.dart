import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/media_folder.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/widgets/drop_verdict.dart';
import 'package:anicel/src/ui/media/media_pool_folder_doors.dart';
import 'package:anicel/src/ui/media/media_pool_panel.dart';

List<String> _noUses(String path) => const [];

/// I-221 in the pool panel: a folder's line, what it holds stood in under
/// it and folded away by its twirl; 「새 폴더」 on the pool's empty space and
/// on a file's line — 🗣️「미디어풀 빈 공간이나 항목 클릭해도 폴더 생성
/// 존재하게」 — and a file's line let go on a folder's, in it.
void main() {
  const one = 'C:/pool/one.wav';
  const two = 'C:/pool/two.wav';

  // The workspace's channel: what the place under a dragged line says of
  // it, which the line's chip wears (F-372).
  late ValueNotifier<bool?> verdict;

  Future<EditorSessionManager> pumpPool(
    WidgetTester tester, {
    List<String> Function(String path) usesOf = _noUses,
  }) async {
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
            width: 320,
            height: 400,
            child: DropVerdictScope(
              verdict: verdict,
              child: ListenableBuilder(
                listenable: session,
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
                    filesIn: pool.mediaAssetsInFolder,
                    holds: pool.mediaFolderHolds,
                  ),
                  usesOf: usesOf,
                  onRenameAsset: (_, _) {},
                  onRelinkAsset: (_, _, _) {},
                  onRemove: (items) => pool.removeMedia(
                    paths: items.paths,
                    folders: items.folders,
                  ),
                  onPromoteAssets: (_) async => false,
                  onExportAssets: (_) {},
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

  /// A drag of the line [from] grabs, lifted and held over [over] — picked
  /// first, as what lifts is (F-702-Q5).
  Future<TestGesture> carry(
    WidgetTester tester,
    Finder from,
    Finder over,
  ) async {
    await tester.tapAt(tester.getCenter(from), kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 500));
    final drag = await tester.startGesture(
      tester.getCenter(from),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveBy(const Offset(0, 8));
    await tester.pump();
    await drag.moveTo(tester.getCenter(over));
    await tester.pump();
    return drag;
  }

  final ban = find.byKey(const ValueKey<String>('drag-chip-ban'));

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

    final drag = await carry(tester, find.text('two'), key(folderLine));
    expect(verdict.value, isTrue, reason: 'the folder takes it');
    expect(ban, findsNothing, reason: 'a drop that lands wears no ban');
    await drag.up();
    await tester.pumpAndSettle();

    final folder = session.mediaPool.mediaFolders.single;
    expect(session.mediaPool.mediaAssets.last.folderId, folder.id);
    expect(session.mediaPool.mediaAssets.first.folderId, isNull);
    expect(verdict.value, isNull, reason: 'the drag is over');
  });

  testWidgets('deleting a folder asks first where a file it takes is in use '
      '— cancel keeps both, confirm takes the file with it', (tester) async {
    final session = await pumpPool(
      tester,
      usesOf: (path) => path == one ? const ['cut 1 · A 3'] : const [],
    );
    final pool = session.mediaPool;
    final folder = pool.addMediaFolder(holdingFile: one);
    await tester.pumpAndSettle();
    Future<void> deleteIt() async {
      await rightClick(
        tester,
        tester.getCenter(key('media-folder-row-${folder.value}')),
      );
      await tester.tap(key('media-folder-menu-delete'));
      await tester.pumpAndSettle();
    }

    await deleteIt();
    expect(key('media-folder-delete-in-use-dialog'), findsOneWidget);
    await tester.tap(key('media-folder-delete-in-use-cancel-button'));
    await tester.pumpAndSettle();
    expect(pool.mediaFolders.byId(folder), isNotNull);
    expect([for (final asset in pool.mediaAssets) asset.path], [one, two]);

    await deleteIt();
    await tester.tap(key('media-folder-delete-in-use-confirm-button'));
    await tester.pumpAndSettle();
    expect(pool.mediaFolders.byId(folder), isNull);
    expect([for (final asset in pool.mediaAssets) asset.path], [two]);
  });

  testWidgets('a folder over a folder it holds wears the ban, and let go '
      'there it stays where it was', (tester) async {
    final session = await pumpPool(tester);
    final pool = session.mediaPool;
    final inner = pool.addMediaFolder();
    final outer = pool.addMediaFolder(holdingFolder: inner);
    await tester.pumpAndSettle();

    final drag = await carry(
      tester,
      key('media-folder-name-${outer.value}'),
      key('media-folder-row-${inner.value}'),
    );
    expect(verdict.value, isFalse);
    expect(ban, findsOneWidget, reason: 'impossible says so on the chip');
    await drag.up();
    await tester.pumpAndSettle();

    expect(pool.mediaFolders.byId(outer)!.folderId, isNull);
    expect(pool.mediaFolders.byId(inner)!.folderId, outer);
    expect(verdict.value, isNull, reason: 'the drag is over');
  });
}
