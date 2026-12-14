import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/media_folder.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/media/media_drop_verdict.dart';
import 'package:anicel/src/ui/media/media_pool_folder_doors.dart';
import 'package:anicel/src/ui/media/media_pool_panel.dart';
import 'package:anicel/src/ui/media/media_pool_view.dart';

/// 🗣️I-221-Q1 (유저 2026-12-12, B: 「폴더 타일 + 들어가기(프리미어처럼)」):
/// in the big pictures a folder is a box the size of a file's, a double
/// click on it shows only what it holds, and the line over them names
/// where they stand (the pool › a folder) beside the way up.
void main() {
  const one = 'C:/pool/one.wav';
  const two = 'C:/pool/two.wav';

  late ValueNotifier<MediaPoolView> view;
  late ValueNotifier<bool?> verdict;
  late List<String> opened;

  Future<EditorSessionManager> pumpPool(WidgetTester tester) async {
    view = ValueNotifier(const MediaPoolView(icons: true));
    addTearDown(view.dispose);
    verdict = ValueNotifier<bool?>(null);
    addTearDown(verdict.dispose);
    opened = [];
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
                // The workspace's wiring: the view a press asks for is the
                // view drawn.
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
                  onOpenAsset: (asset) => opened.add(asset.path),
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
  Finder box(String path) => key('media-pool-box-$path');
  Finder folderBox(MediaFolderId id) =>
      key('media-pool-folder-box-${id.value}');
  Finder placeName(MediaFolderId? id) =>
      key('media-place-${id?.value ?? 'top'}');

  Future<void> doubleClick(WidgetTester tester, Finder at) async {
    await tester.tap(at);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(at);
    await tester.pumpAndSettle();
  }

  Future<void> rightClick(WidgetTester tester, Offset at) async {
    final gesture = await tester.startGesture(
      at,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// A drag of what [from] grabs, lifted and held over [over].
  Future<TestGesture> carry(
    WidgetTester tester,
    Finder from,
    Finder over,
  ) async {
    // F-702-Q5: what is picked lifts — and a press picks it.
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

  // ↩️The list stood at the top of the pool wherever the pictures stood
  // until F-702 (유저 2026-12-12) gave it the place too — both views stand
  // in the one place (the_list_view_goes_into_a_folder_test).
  test('out to the top writes null, and a view inside a folder is not the '
      'view at the top', () {
    const folder = MediaFolderId('f');
    const inside = MediaPoolView(icons: true, inside: folder);
    expect(inside.where, folder);
    expect(inside.copyWith(inside: null), const MediaPoolView(icons: true));
    expect(inside, isNot(const MediaPoolView(icons: true)));
  });

  testWidgets('a folder is a box the size of a file\'s, and a double click '
      'on it shows only what it holds — the place line naming it', (
    tester,
  ) async {
    final session = await pumpPool(tester);
    final folder = session.mediaPool.addMediaFolder(holdingFile: one);
    await tester.pumpAndSettle();

    expect(folderBox(folder), findsOneWidget);
    expect(box(one), findsNothing, reason: 'it is in the folder');
    expect(box(two), findsOneWidget);
    expect(tester.getSize(folderBox(folder)), tester.getSize(box(two)));
    expect(placeName(null), findsOneWidget);
    final line = tester.getRect(placeName(null)).center.dy;

    await doubleClick(tester, folderBox(folder));
    expect(view.value.inside, folder);
    expect(box(one), findsOneWidget);
    expect(box(two), findsNothing);
    expect(folderBox(folder), findsNothing);
    expect(placeName(folder), findsOneWidget);
    expect(tester.getRect(placeName(folder)).center.dy, line);
    expect(
      tester.widget(placeName(folder)),
      isNot(isA<TextButton>()),
      reason: 'where they stand is named, not pressed',
    );
    expect(tester.widget(placeName(null)), isA<TextButton>());
    expect(
      tester.getCenter(placeName(null)).dx,
      lessThan(tester.getCenter(placeName(folder)).dx),
      reason: 'the pool first, then the folder',
    );
  });

  testWidgets('the way up and each name of the place line go back out — '
      'a folder\'s name under its box goes in, as its box does', (
    tester,
  ) async {
    final session = await pumpPool(tester);
    final pool = session.mediaPool;
    final outer = pool.addMediaFolder();
    final inner = pool.addMediaFolder();
    pool.moveIntoMediaFolder(folders: {inner}, into: outer);
    view.value = view.value.copyWith(inside: inner);
    await tester.pumpAndSettle();
    final across = [
      for (final at in [null, outer, inner])
        tester.getCenter(placeName(at)).dx,
    ];
    expect(across, [...across]..sort(), reason: 'the pool › outer › inner');

    await tester.tap(key('media-folder-up'));
    await tester.pumpAndSettle();
    expect(view.value.inside, outer);
    await tester.tap(key('media-folder-up'));
    await tester.pumpAndSettle();
    expect(view.value.inside, isNull);
    await tester.tap(key('media-folder-up'));
    await tester.pumpAndSettle();
    expect(view.value.inside, isNull, reason: 'no way up from the top');

    await doubleClick(tester, key('media-folder-name-${outer.value}'));
    expect(view.value.inside, outer);
    await doubleClick(tester, key('media-folder-name-${inner.value}'));
    expect(view.value.inside, inner);
    await tester.tap(placeName(outer));
    await tester.pumpAndSettle();
    expect(view.value.inside, outer);
    await tester.tap(placeName(null));
    await tester.pumpAndSettle();
    expect(view.value.inside, isNull);
  });

  testWidgets('pictures standing in a folder that goes stand at the top', (
    tester,
  ) async {
    final session = await pumpPool(tester);
    final folder = session.mediaPool.addMediaFolder();
    view.value = view.value.copyWith(inside: folder);
    await tester.pumpAndSettle();
    expect(box(one), findsNothing);

    session.mediaPool.deleteMediaFolder(folder);
    await tester.pumpAndSettle();
    expect(box(one), findsOneWidget);
    expect(box(two), findsOneWidget);
    expect(placeName(folder), findsNothing);
    expect(placeName(null), findsOneWidget);
  });

  testWidgets('what is made or let go on the empty space goes in the folder '
      'the pictures stand in; let go on the pool\'s name, to the top', (
    tester,
  ) async {
    final session = await pumpPool(tester);
    final pool = session.mediaPool;
    final here = pool.addMediaFolder(holdingFile: one);
    view.value = view.value.copyWith(inside: here);
    await tester.pumpAndSettle();

    await rightClick(
      tester,
      tester.getBottomLeft(key('media-pool-empty-space')) +
          const Offset(20, -20),
    );
    await tester.tap(key('media-menu-new-folder'));
    await tester.pumpAndSettle();
    final made = pool.mediaFolders.last;
    expect(made.folderId, here);
    expect(folderBox(made.id), findsOneWidget);

    final drag = await carry(tester, box(one), placeName(null));
    expect(verdict.value, isTrue, reason: 'the pool\'s name takes it');
    await drag.up();
    await tester.pumpAndSettle();
    expect(pool.mediaAssets.first.folderId, isNull);
    expect(box(one), findsNothing, reason: 'it went out of here');

    final back = await carry(tester, folderBox(made.id), placeName(null));
    await back.up();
    await tester.pumpAndSettle();
    expect(pool.mediaFolders.byId(made.id)!.folderId, isNull);
  });

  testWidgets('a file let go on a folder\'s box goes in it; a folder\'s box '
      'opens its menu as its line does; a file\'s box opens it on a double '
      'click as its name does', (tester) async {
    final session = await pumpPool(tester);
    final pool = session.mediaPool;
    final folder = pool.addMediaFolder();
    await tester.pumpAndSettle();

    final drag = await carry(tester, box(two), folderBox(folder));
    expect(verdict.value, isTrue);
    await drag.up();
    await tester.pumpAndSettle();
    expect(pool.mediaAssets.last.folderId, folder);

    await rightClick(tester, tester.getCenter(folderBox(folder)));
    expect(key('media-folder-menu-rename'), findsOneWidget);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    await doubleClick(tester, box(one));
    expect(opened, [one]);
  });
}
