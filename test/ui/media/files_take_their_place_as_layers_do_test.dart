import 'package:flutter/gestures.dart' show PointerDeviceKind;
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
import 'package:anicel/src/ui/timeline/axis_turn.dart'
    show extentAlong, offsetAlong;

/// 🗣️F-702 ④ (유저 2026-12-12): 「레이어처럼 똑같은 법으로 파일끼리
/// 위치이동 가능하게도」 — -Q6 (12-13, 「각자 제 종류가 설 수 있는 가장
/// 가까운 자리로」) and -Q7 (「두 보기 다 — 아이콘 보기는 박스 사이
/// 세로선」).
void main() {
  const a = 'C:/p/a.png';
  const b = 'C:/p/b.png';
  const c = 'C:/p/c.png';
  const f1 = 'C:/p/f1.png';
  const f2 = 'C:/p/f2.png';
  const open = MediaFolderId('open');
  const shut = MediaFolderId('shut');

  late ValueNotifier<MediaPoolView> view;
  late ValueNotifier<bool?> verdict;

  MediaAsset file(String path, {MediaFolderId? folderId}) => MediaAsset(
    path: path,
    name: path.substring(5),
    kind: MediaAssetKind.image,
    folderId: folderId,
  );

  Future<EditorSessionManager> pumpPool(
    WidgetTester tester, {
    bool icons = false,
  }) async {
    view = ValueNotifier(MediaPoolView(icons: icons));
    addTearDown(view.dispose);
    verdict = ValueNotifier<bool?>(null);
    addTearDown(verdict.dispose);
    final session = EditorSessionManager(
      initialProject: createDefaultProject().copyWith(
        mediaAssets: [
          file(a),
          file(f1, folderId: open),
          file(b),
          file(f2, folderId: open),
          file(c),
        ],
        mediaFolders: const [
          MediaFolder(id: open, name: 'open'),
          MediaFolder(id: shut, name: 'shut', collapsed: true),
        ],
      ),
    );
    addTearDown(session.dispose);
    final pool = session.mediaPool;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 700,
            height: 700,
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
  Finder line(String path) => key('media-asset-row-$path');
  Finder folderLine(MediaFolderId id) => key('media-folder-row-${id.value}');
  Finder box(String path) => key('media-pool-box-$path');
  Finder folderBox(MediaFolderId id) => key('media-pool-folder-box-${id.value}');

  /// The drop target of what [at] finds — a line's name, a box.
  Finder takerOf(Finder at) => find
      .ancestor(of: at, matching: find.byType(MediaPoolDropBeside))
      .first;

  /// The point [part] of the way down [taker] (across, [across]).
  Offset partOf(
    WidgetTester tester,
    Finder taker,
    double part, {
    bool across = false,
  }) {
    final rect = tester.getRect(taker);
    final axis = across ? Axis.horizontal : Axis.vertical;
    return rect.topLeft +
        offsetAlong(
          axis,
          along: extentAlong(axis, rect.size) * part,
          across: 12,
        );
  }

  /// [from], picked and carried to [to] — held there.
  Future<TestGesture> carry(
    WidgetTester tester,
    Finder from,
    Offset to,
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
    await drag.moveTo(to);
    await tester.pump();
    return drag;
  }

  List<String> top(EditorSessionManager session) => [
    for (final asset in session.mediaPool.mediaAssets)
      if (asset.folderId == null) asset.path,
  ];

  List<String> inside(EditorSessionManager session, MediaFolderId id) => [
    for (final asset in session.mediaPool.mediaAssets)
      if (asset.folderId == id) asset.path,
  ];

  testWidgets('a file let go at a line\'s leading edge goes before it, at '
      'its trailing edge after it — the rail\'s caret marks which — as one '
      'step back', (tester) async {
    final session = await pumpPool(tester);

    final up = await carry(
      tester,
      line(c),
      partOf(tester, takerOf(line(a)), 0.15),
    );
    expect(verdict.value, isTrue);
    expect(key('media-pool-drop-before-file $a'), findsOneWidget);
    await up.up();
    await tester.pumpAndSettle();
    expect(top(session), [c, a, b]);

    final down = await carry(
      tester,
      line(c),
      partOf(tester, takerOf(line(b)), 0.85),
    );
    expect(key('media-pool-drop-after-file $b'), findsOneWidget);
    await down.up();
    await tester.pumpAndSettle();
    expect(top(session), [a, b, c]);

    session.historyManager.undo();
    await tester.pumpAndSettle();
    expect(top(session), [c, a, b], reason: 'one step');
  });

  testWidgets('the middle of a folder\'s line is the way in, lit as the '
      'rail\'s swallow; a file\'s middle is its nearer gap', (tester) async {
    final session = await pumpPool(tester);

    final into = await carry(
      tester,
      line(a),
      partOf(tester, takerOf(folderLine(shut)), 0.5),
    );
    final swallow = tester.widget<DecoratedBox>(
      key('media-pool-drop-into-folder shut'),
    );
    expect(
      (swallow.decoration as BoxDecoration).border,
      isNotNull,
      reason: 'framed as the rail\'s swallow',
    );
    await into.up();
    await tester.pumpAndSettle();
    expect(inside(session, shut), [a]);

    final beside = await carry(
      tester,
      line(c),
      partOf(tester, takerOf(line(b)), 0.45),
    );
    expect(key('media-pool-drop-before-file $b'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('media-pool-drop-into-file $b')),
        findsNothing);
    await beside.up();
    await tester.pumpAndSettle();
    expect(top(session), [c, b]);
  });

  testWidgets('each kind goes to the nearest place its kind may stand: '
      'files let go beside a folder first among the files, a folder let go '
      'beside a file last among the folders (-Q6)', (tester) async {
    final session = await pumpPool(tester);

    final files = await carry(
      tester,
      line(c),
      partOf(tester, takerOf(folderLine(shut)), 0.15),
    );
    expect(key('media-pool-drop-before-folder shut'), findsOneWidget);
    await files.up();
    await tester.pumpAndSettle();
    expect(top(session), [c, a, b]);
    expect(
      [for (final folder in session.mediaPool.mediaFolders) folder.id],
      [open, shut],
      reason: 'no folder moved',
    );

    final folder = await carry(
      tester,
      folderLine(open),
      partOf(tester, takerOf(line(a)), 0.85),
    );
    expect(key('media-pool-drop-after-file $a'), findsOneWidget);
    await folder.up();
    await tester.pumpAndSettle();
    expect(
      [for (final folder in session.mediaPool.mediaFolders) folder.id],
      [shut, open],
    );
    expect(top(session), [c, a, b], reason: 'no file moved');
  });

  testWidgets('past an open folder\'s line, its own lines under it, the '
      'gap is the first in the folder', (tester) async {
    final session = await pumpPool(tester);
    final drag = await carry(
      tester,
      line(c),
      partOf(tester, takerOf(folderLine(open)), 0.85),
    );
    expect(key('media-pool-drop-after-folder open'), findsOneWidget);
    await drag.up();
    await tester.pumpAndSettle();
    expect(inside(session, open), [c, f1, f2]);
    expect(top(session), [a, b]);

    // A folder let go there is first among the folders in it.
    final pool = session.mediaPool;
    final inner = pool.addMediaFolder(into: open);
    await tester.pumpAndSettle();
    final folder = await carry(
      tester,
      folderLine(shut),
      partOf(tester, takerOf(folderLine(open)), 0.85),
    );
    await folder.up();
    await tester.pumpAndSettle();
    expect([
      for (final each in pool.mediaFolders)
        if (each.folderId == open) each.id,
    ], [shut, inner]);
  });

  test('the session puts no folder in itself, and still moves the rest', () {
    final session = EditorSessionManager(
      initialProject: createDefaultProject().copyWith(
        mediaAssets: [file(a)],
        mediaFolders: const [
          MediaFolder(id: open, name: 'open'),
          MediaFolder(id: shut, name: 'shut'),
        ],
      ),
    );
    addTearDown(session.dispose);
    final pool = session.mediaPool;
    pool.moveMediaBeside(
      paths: {a},
      folders: {open, shut},
      gap: (into: open, besideFile: null, besideFolder: null, after: false),
    );
    expect(pool.mediaFolders.byId(open)!.folderId, isNull);
    expect(pool.mediaFolders.byId(shut)!.folderId, open);
    expect(pool.mediaAssets.single.folderId, open);
  });

  testWidgets('a folder is never let go in itself: the gap among its own '
      'lines takes nothing', (tester) async {
    final session = await pumpPool(tester);
    final drag = await carry(
      tester,
      folderLine(open),
      partOf(tester, takerOf(line(f2)), 0.15),
    );
    expect(verdict.value, isFalse);
    expect(key('media-pool-drop-before-file $f2'), findsNothing);
    await drag.up();
    await tester.pumpAndSettle();
    expect(session.mediaPool.mediaFolders.byId(open)!.folderId, isNull);
    expect(inside(session, open), [f1, f2]);
  });

  testWidgets('in the big pictures a box takes it across: its leading side '
      'before it, its trailing side after it, a line between boxes (-Q7)', (
    tester,
  ) async {
    final session = await pumpPool(tester, icons: true);

    final drag = await carry(
      tester,
      box(c),
      partOf(tester, takerOf(box(a)), 0.15, across: true),
    );
    final caret = key('media-pool-drop-before-file $a');
    expect(caret, findsOneWidget);
    expect(
      tester.getSize(caret).width,
      lessThan(tester.getSize(caret).height),
      reason: 'a line between boxes stands up',
    );
    await drag.up();
    await tester.pumpAndSettle();
    expect(top(session), [c, a, b]);

    final into = await carry(
      tester,
      box(a),
      partOf(tester, takerOf(folderBox(shut)), 0.5, across: true),
    );
    expect(key('media-pool-drop-into-folder shut'), findsOneWidget);
    await into.up();
    await tester.pumpAndSettle();
    expect(inside(session, shut), [a]);
  });
}
