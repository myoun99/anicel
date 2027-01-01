import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kPrimaryButton, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/models/timeline_selection_kind.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/media/media_asset_kind_icon.dart'
    show mediaFolderIcon;
import 'package:anicel/src/ui/widgets/drop_verdict.dart';
import 'package:anicel/src/ui/widgets/answered_drag_chip.dart';
import 'package:anicel/src/ui/media/media_pool_folder_doors.dart';
import 'package:anicel/src/ui/media/media_pool_icons.dart';
import 'package:anicel/src/ui/media/media_pool_panel.dart';
import 'package:anicel/src/ui/media/media_pool_picks.dart';
import 'package:anicel/src/ui/media/media_pool_view.dart';
import 'package:anicel/src/ui/timeline/timeline_cell_style.dart'
    show timelineRowSelectionBandDecoration;

import '../../helpers/text_finders.dart';

/// 🗣️F-702 ① (유저 2026-12-12): 「프리미어처럼 파일항목 누르면 선택된상태.
/// 약간 우리 타임라인이랑 똑같이. 드래그해서 여러개 선택, 쉬프트로 범위 선택,
/// 선택상태에서 이동」 · ⑥ 「파일항목이 아닌 곳 클릭하면 풀리게」 — and the
/// answers: -Q2 「파일 항목이 아닌 곳 어디든」, -Q5 「추천대로 레일처럼」
/// (a drag from a file not picked sweeps, from a pick carries the picks).
void main() {
  const one = 'C:/pool/one.png';
  const two = 'C:/pool/two.png';
  const three = 'C:/pool/three.png';
  const four = 'C:/pool/four.png';
  const pool = [one, two, three, four];

  late ValueNotifier<MediaPoolView> view;
  late ValueNotifier<bool?> verdict;
  late List<List<String>> exported;
  late List<Set<String>> carried;
  late List<List<String>> placed;
  late List<Set<String>> readAgain;

  Future<EditorSessionManager> pumpPool(
    WidgetTester tester, {
    bool icons = false,
    double width = 400,
    List<String> paths = pool,
    Set<String> missing = const {},
    Iterable<String> Function(String path)? usesOf,
  }) async {
    view = ValueNotifier(MediaPoolView(icons: icons));
    addTearDown(view.dispose);
    verdict = ValueNotifier<bool?>(null);
    exported = [];
    carried = [];
    placed = [];
    readAgain = [];
    addTearDown(verdict.dispose);
    final session = EditorSessionManager(
      initialProject: createDefaultProject().copyWith(
        mediaAssets: [
          for (final path in paths)
            MediaAsset(
              path: path,
              name: path.split('/').last.split('.').first,
              kind: MediaAssetKind.image,
            ),
        ],
      ),
    );
    addTearDown(session.dispose);
    final verbs = session.mediaPool;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(
                key: ValueKey<String>('elsewhere'),
                width: 100,
                height: 600,
              ),
              SizedBox(
                width: width,
                height: 600,
                child: DropVerdictScope(
                  verdict: verdict,
                  child: ListenableBuilder(
                    listenable: Listenable.merge([session, view]),
                    builder: (context, _) => MediaPoolPanel(
                      assets: verbs.mediaAssets,
                      picks: session.mediaPoolPicks,
                      folders: verbs.mediaFolders,
                      folderVerbs: MediaPoolFolderVerbs(
                        add: verbs.addMediaFolder,
                        rename: verbs.renameMediaFolder,
                        toggle: verbs.toggleMediaFolderCollapsed,
                        move: verbs.moveIntoMediaFolder,
                        moveBeside: verbs.moveMediaBeside,
                        filesIn: verbs.mediaAssetsInFolder,
                        holds: verbs.mediaFolderHolds,
                      ),
                      view: view.value,
                      onView: (next) => view.value = next,
                      onOpenAsset: (_) {},
                      missingPaths: missing,
                      usesOf: usesOf ?? (_) => const [],
                      onRenameAsset: (_, _) {},
                      onRelinkAsset: (_, _, _) {},
                      onRemove: (items) => verbs.removeMedia(
                        paths: items.paths,
                        folders: items.folders,
                      ),
                      onPromoteAssets: (paths) async {
                        carried.add(paths);
                        return true;
                      },
                      onPlaceAssets: placed.add,
                      onReadAgain: readAgain.add,
                      readsAgain: (paths) => paths.difference(missing),
                      onExportAssets: (files) =>
                          exported.add([for (final file in files) file.path]),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  Finder key(String value) => find.byKey(ValueKey<String>(value));
  Finder line(String path) => key('media-asset-row-$path');
  Finder box(String path) => key('media-pool-box-$path');
  List<MediaPoolItem> picked(EditorSessionManager session) =>
      session.mediaPoolPicks.items.value;
  List<MediaPoolItem> files(List<String> paths) => [
    for (final path in paths) MediaPoolFileItem(path),
  ];

  Future<void> click(
    WidgetTester tester,
    Finder at, {
    bool shift = false,
  }) async {
    if (shift) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    }
    await tester.tapAt(tester.getCenter(at), kind: PointerDeviceKind.mouse);
    if (shift) {
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    }
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// A mouse drag from [from] to [to], held there.
  Future<TestGesture> drag(WidgetTester tester, Finder from, Offset to) async {
    final hand = await tester.startGesture(
      tester.getCenter(from),
      kind: PointerDeviceKind.mouse,
    );
    await hand.moveBy(const Offset(0, 4));
    await tester.pump();
    await hand.moveTo(to);
    await tester.pump();
    return hand;
  }

  bool wearsTheBand(WidgetTester tester, Finder what) => tester
      .widgetList<DecoratedBox>(
        find.ancestor(of: what, matching: find.byType(DecoratedBox)),
      )
      .any(
        (box) =>
            box.position == DecorationPosition.foreground &&
            box.decoration == timelineRowSelectionBandDecoration,
      );

  testWidgets('a press picks the file it lands on, alone, and it wears the '
      'rail\'s band; Shift picks the run from the file pressed last; a '
      'click on a pick among others leaves it alone', (tester) async {
    final session = await pumpPool(tester);
    expect(picked(session), isEmpty);

    final down = await tester.startGesture(
      tester.getCenter(line(one)),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    expect(picked(session), files([one]), reason: 'on the press, as a rail');
    await down.up();
    await tester.pump(const Duration(milliseconds: 500));
    expect(picked(session), files([one]));
    expect(wearsTheBand(tester, line(one)), isTrue);
    expect(wearsTheBand(tester, line(two)), isFalse);

    await click(tester, line(three), shift: true);
    expect(picked(session), files([one, two, three]));
    expect(wearsTheBand(tester, line(two)), isTrue);

    await click(tester, line(two));
    expect(picked(session), files([two]));
    await click(tester, line(four), shift: true);
    expect(picked(session), files([two, three, four]), reason: 'from two');
  });

  /// The press menu's [row], pressed on what [at] draws.
  Future<void> menuRow(WidgetTester tester, Finder at, String row) async {
    await tester.tapAt(
      tester.getCenter(at),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is PopupMenuEntry<Object?> &&
            widget.key == ValueKey<String>(row),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> poolOf(EditorSessionManager session) => [
    for (final asset in session.mediaPool.mediaAssets) asset.path,
  ];

  testWidgets('🗣️F-574: 품기 · 배치 · 다시 읽기 on a pick take every pick, in '
      'the pool\'s order; on another file, that file alone', (tester) async {
    await pumpPool(tester, missing: {two});
    await click(tester, line(three));
    await click(tester, line(one), shift: true);

    await menuRow(tester, line(two), 'media-asset-menu-promote');
    expect(carried.removeLast(), {one, two, three});
    await menuRow(tester, line(two), 'media-asset-menu-place');
    expect(placed.removeLast(), [one, two, three]);
    await menuRow(tester, line(two), 'media-asset-menu-read-again');
    expect(
      readAgain.removeLast(),
      {one, three},
      reason: 'those that are there, though the one pressed is not',
    );

    await menuRow(tester, line(four), 'media-asset-menu-promote');
    expect(carried.removeLast(), {four});
    await menuRow(tester, line(four), 'media-asset-menu-place');
    expect(placed.removeLast(), [four]);
    await menuRow(tester, line(four), 'media-asset-menu-read-again');
    expect(readAgain.removeLast(), {four});

    // Dark: there is no file to take in.
    await click(tester, line(two));
    await menuRow(tester, line(two), 'media-asset-menu-promote');
    expect(carried, isEmpty);
  });

  testWidgets('a picked folder\'s files are carried and read again with the '
      'rest, and are no files to place (Q10)', (tester) async {
    final session = await pumpPool(tester);
    final folder = session.mediaPool.addMediaFolder(holdingFile: two);
    session.mediaPool.toggleMediaFolderCollapsed(folder);
    await tester.pumpAndSettle();
    await click(tester, line(one));
    await click(tester, key('media-folder-row-${folder.value}'), shift: true);

    await menuRow(tester, line(one), 'media-asset-menu-promote');
    expect(carried.single, {one, two});
    await menuRow(tester, line(one), 'media-asset-menu-place');
    expect(placed.single, [one]);
  });

  testWidgets('🗣️F-574: 삭제 on a pick takes every pick — one question with '
      'the uses of them all, one step back', (tester) async {
    final session = await pumpPool(
      tester,
      usesOf: (path) => path == two ? const [] : ['cut 1 · $path'],
    );
    await click(tester, line(one));
    await click(tester, line(three), shift: true);

    await menuRow(tester, line(two), 'media-asset-menu-remove');
    expect(key('media-remove-in-use-dialog'), findsOneWidget);
    await tester.tap(key('media-remove-in-use-cancel-button'));
    await tester.pumpAndSettle();
    expect(poolOf(session), pool, reason: 'cancelled');

    await menuRow(tester, line(two), 'media-asset-menu-remove');
    await tester.tap(key('media-remove-in-use-confirm-button'));
    await tester.pumpAndSettle();
    expect(poolOf(session), [four]);
    session.undo();
    expect(poolOf(session), pool);
  });

  testWidgets('a folder and files picked together go together, by the '
      'folder\'s own row too', (tester) async {
    final session = await pumpPool(tester);
    final folder = session.mediaPool.addMediaFolder(holdingFile: two);
    await tester.pumpAndSettle();
    final row = key('media-folder-row-${folder.value}');
    await click(tester, row);
    await click(tester, line(one), shift: true);

    await menuRow(tester, row, 'media-folder-menu-delete');
    expect(poolOf(session), [three, four]);
    expect(session.mediaPool.mediaFolders, isEmpty);
    session.undo();
    expect(poolOf(session), pool);
    expect(session.mediaPool.mediaFolders, hasLength(1));
  });

  testWidgets('새 폴더 on a pick holds every pick (F-563\'s law of the '
      'layer folder)', (tester) async {
    final session = await pumpPool(tester);
    await click(tester, line(one));
    await click(tester, line(three), shift: true);

    await menuRow(tester, line(two), 'media-menu-new-folder');
    final folder = session.mediaPool.mediaFolders.single.id;
    expect(
      [
        for (final asset in session.mediaPool.mediaAssets)
          if (asset.folderId == folder) asset.path,
      ],
      [one, two, three],
    );
    session.undo();
    expect(session.mediaPool.mediaFolders, isEmpty);
  });

  testWidgets('🗣️12-29: 내보내기 on a pick writes out every pick, a picked '
      'folder\'s files among them; on another file, that file alone', (
    tester,
  ) async {
    final session = await pumpPool(tester);
    Future<void> export(String path) =>
        menuRow(tester, line(path), 'media-asset-menu-export');

    await click(tester, line(one));
    await click(tester, line(three), shift: true);
    await export(two);
    expect(exported.removeLast(), [one, two, three]);

    await export(four);
    expect(exported.removeLast(), [four]);

    // Shut, so that the folder is picked and no line of what it holds.
    final folder = session.mediaPool.addMediaFolder(holdingFile: four);
    session.mediaPool.toggleMediaFolderCollapsed(folder);
    await tester.pumpAndSettle();
    session.mediaPoolPicks.press(MediaPoolFolderItem(folder));
    await tester.pumpAndSettle();
    await click(tester, line(two), shift: true);
    final picks = picked(session);
    expect(picks, contains(MediaPoolFolderItem(folder)), reason: '⛔premise');
    expect(
      picks,
      isNot(contains(const MediaPoolFileItem(four))),
      reason: '⛔premise',
    );
    await export(two);
    expect(exported.removeLast(), contains(four));
  });

  testWidgets('a drag from a file not picked sweeps the files it crosses '
      'and lifts nothing; one from a pick carries every pick into the '
      'folder it is let go on', (tester) async {
    final session = await pumpPool(tester);
    final hand = await drag(tester, line(one), tester.getCenter(line(three)));
    expect(find.byType(AnsweredDragChip), findsNothing, reason: 'no lift');
    expect(picked(session), files([one, two, three]));
    await hand.up();
    await tester.pumpAndSettle();
    expect(picked(session), files([one, two, three]), reason: 'it stays');

    final folder = session.mediaPool.addMediaFolder();
    await tester.pumpAndSettle();
    final carry = await drag(
      tester,
      line(two),
      tester.getCenter(key('media-folder-name-${folder.value}')),
    );
    expect(find.byType(AnsweredDragChip), findsOneWidget, reason: 'lifted');
    expect(verdict.value, isTrue);
    await carry.up();
    await tester.pumpAndSettle();
    expect(
      {
        for (final asset in session.mediaPool.mediaAssets)
          if (asset.folderId == folder) asset.path,
      },
      {one, two, three},
    );
  });

  /// The names on the chips a held drag hangs at the pointer, top first.
  List<String> chipNames(WidgetTester tester) {
    final names = <String>[];
    for (var index = 0; ; index += 1) {
      final chip = find.descendant(
        of: find.byType(AnsweredDragChip),
        matching: key('drag-chip-$index'),
      );
      if (chip.evaluate().isEmpty) {
        return names;
      }
      names.add(
        tester
            .widget<Text>(find.descendant(of: chip, matching: find.anyText()))
            .data!,
      );
    }
  }

  // 🗣️F-706 (유저 2026-12-14): 「미디어풀, 리스트보기든 아이콘보기든 여러개
  // 선택하고 그랩하면 그랩ui에서 선택한것들 전부 보여야하는데 하나만 보임」.
  for (final icons in const [false, true]) {
    testWidgets('🎯a drag from a pick hangs a chip for every pick it '
        'carries, in the pool\'s order — not the one pressed first '
        '(${icons ? 'icon' : 'list'} view)', (tester) async {
      final session = await pumpPool(tester, icons: icons, width: 340);
      Finder at(String path) => icons ? box(path) : line(path);
      await click(tester, at(two));
      await click(tester, at(four), shift: true);
      expect(picked(session), files([two, three, four]), reason: '⛔premise');

      final hand = await drag(tester, at(three), tester.getCenter(key('elsewhere')));
      expect(chipNames(tester), ['two', 'three', 'four']);
      await hand.up();
      await tester.pumpAndSettle();
    });
  }

  testWidgets('a folder among the picks hangs its own chip — the folder\'s '
      'glyph and its name', (tester) async {
    final session = await pumpPool(tester);
    final folder = session.mediaPool.addMediaFolder();
    await tester.pumpAndSettle();
    final name = session.mediaPool.mediaFolders
        .singleWhere((each) => each.id == folder)
        .name;
    await click(tester, key('media-folder-name-${folder.value}'));
    await click(tester, line(one), shift: true);
    expect(picked(session).first, MediaPoolFolderItem(folder), reason: '⛔premise');

    final hand = await drag(tester, line(one), tester.getCenter(key('elsewhere')));
    expect(chipNames(tester), [name, 'one']);
    expect(
      tester
          .widget<Icon>(
            find.descendant(of: key('drag-chip-0'), matching: find.byType(Icon)),
          )
          .icon,
      mediaFolderIcon,
    );
    await hand.up();
    await tester.pumpAndSettle();
  });

  testWidgets('in the icon view a sweep picks in reading order — along a '
      'row of boxes, then the next', (tester) async {
    // Two boxes a row: one two / three four.
    final session = await pumpPool(tester, icons: true, width: 340);
    expect(
      tester.getCenter(box(two)).dy,
      tester.getCenter(box(one)).dy,
      reason: 'premise: two a row',
    );
    expect(
      tester.getCenter(box(three)).dy,
      greaterThan(tester.getCenter(box(two)).dy),
    );

    final hand = await drag(tester, box(two), tester.getCenter(box(three)));
    expect(picked(session), files([two, three]));
    await hand.moveTo(tester.getCenter(box(one)));
    await tester.pump();
    expect(picked(session), files([one, two]), reason: 'back past itself');
    await hand.moveTo(tester.getCenter(box(four)));
    await tester.pump();
    expect(picked(session), files([two, three, four]), reason: 'row two');
    await hand.moveTo(tester.getCenter(box(three)));
    await tester.pump();
    expect(picked(session), files([two, three]));
    await hand.moveTo(tester.getBottomRight(box(four)) + const Offset(0, 60));
    await tester.pump();
    expect(
      picked(session),
      files([two, three, four]),
      reason: 'under the last row: the last box',
    );
    await hand.up();
    await tester.pumpAndSettle();
    expect(wearsTheBand(tester, box(four)), isTrue);
  });

  testWidgets('a press on no file lets the picks go — the pool\'s empty '
      'space, between its boxes, outside the pool — and a press on a '
      'control in it, or in its press menu, keeps them', (tester) async {
    final session = await pumpPool(tester, icons: true, width: 340);
    await click(tester, box(one));
    await click(
      tester,
      key('media-pool-empty-space'),
    );
    expect(picked(session), isEmpty, reason: 'the empty space');

    await click(tester, box(one));
    final gap = Offset(
      (tester.getTopRight(box(one)).dx + tester.getTopLeft(box(two)).dx) / 2,
      tester.getCenter(box(one)).dy,
    );
    await tester.tapAt(gap, kind: PointerDeviceKind.mouse);
    await tester.pump(const Duration(milliseconds: 500));
    expect(picked(session), isEmpty, reason: 'between two boxes');

    await click(tester, box(one));
    await click(tester, key('elsewhere'));
    expect(picked(session), isEmpty, reason: 'outside the pool');

    await click(tester, box(one));
    await click(tester, key('media-folder-up'));
    expect(picked(session), files([one]), reason: 'a control of the pool');

    final menu = await tester.startGesture(
      tester.getCenter(box(one)),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await menu.up();
    await tester.pumpAndSettle();
    expect(key('media-asset-menu-rename'), findsOneWidget, reason: 'premise');
    expect(picked(session), files([one]), reason: 'a right press picks not');
    await tester.tapAt(
      tester.getCenter(key('elsewhere')),
      kind: PointerDeviceKind.mouse,
      buttons: kPrimaryButton,
    );
    await tester.pumpAndSettle();
    expect(
      picked(session),
      files([one]),
      reason: 'the press that closes its menu is the menu\'s',
    );
  });

  testWidgets('a press on the list\'s bars keeps the picks — a control\'s '
      'press is the control\'s', (tester) async {
    final session = await pumpPool(tester, width: 260);
    await click(tester, line(one));
    await click(tester, key('media-pool-list-across-lane'));
    expect(picked(session), files([one]));
  });

  testWidgets('a sweep in an icon view scrolled down reaches the boxes '
      'under the pointer', (tester) async {
    final many = [for (var index = 0; index < 12; index += 1) 'C:/m/$index'];
    final session = await pumpPool(
      tester,
      icons: true,
      width: 340,
      paths: [...pool, ...many],
    );
    final grid = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(MediaPoolIcons),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    grid.position.jumpTo(grid.position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(
      grid.position.pixels,
      greaterThan(300),
      reason: 'premise: scrolled well down',
    );
    expect(picked(session), isEmpty);

    final hand = await drag(
      tester,
      box(many[9]),
      tester.getCenter(box(many.last)),
    );
    expect(picked(session), files(many.sublist(9)));
    await hand.up();
    await tester.pumpAndSettle();
  });

  testWidgets('the picks are one kind of selection: picking lets the '
      'rail\'s rows go, and a selection beginning anywhere lets the picks '
      'go', (tester) async {
    final session = await pumpPool(tester);
    session.rowSelection.value = [const LayerRowAddress(LayerId('a'))];
    await click(tester, line(one));
    expect(session.rowSelection.value, isEmpty);
    expect(picked(session), files([one]));

    session.claimSelection(TimelineSelectionKind.rows);
    expect(picked(session), isEmpty);
  });
}
