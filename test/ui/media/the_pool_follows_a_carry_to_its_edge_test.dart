import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/media/media_drop_verdict.dart';
import 'package:anicel/src/ui/media/media_pool_carry_pan.dart';
import 'package:anicel/src/ui/media/media_pool_folder_doors.dart';
import 'package:anicel/src/ui/media/media_pool_panel.dart';
import 'package:anicel/src/ui/media/media_pool_view.dart';

/// 🗣️F-702 ⑦ (유저 2026-12-13, 관제 전달): 「드래그해서 다른곳 두려할때
/// 세로스크롤 발생도 안하네」 — the pool pans under a drag at its top or
/// bottom as the layer rail pans under a row's, per move
/// ([MediaPoolCarryPan]).
void main() {
  final paths = [for (var index = 0; index < 40; index += 1) 'C:/p/f$index'];

  late ValueNotifier<MediaPoolView> view;

  Future<EditorSessionManager> pumpPool(
    WidgetTester tester, {
    bool icons = false,
  }) async {
    view = ValueNotifier(MediaPoolView(icons: icons));
    addTearDown(view.dispose);
    final verdict = ValueNotifier<bool?>(null);
    addTearDown(verdict.dispose);
    final session = EditorSessionManager(
      initialProject: createDefaultProject().copyWith(
        mediaAssets: [
          for (final path in paths)
            MediaAsset(
              path: path,
              name: path.substring(5),
              kind: MediaAssetKind.image,
            ),
        ],
      ),
    );
    addTearDown(session.dispose);
    final pool = session.mediaPool;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 500,
              height: 320,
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
      ),
    );
    await tester.pumpAndSettle();
    return session;
  }

  Finder key(String value) => find.byKey(ValueKey<String>(value));
  Finder line(String path) => key('media-asset-row-$path');
  Finder box(String path) => key('media-pool-box-$path');
  Finder pan() => find.byType(MediaPoolCarryPan);

  /// How far the pool's view has scrolled down.
  double scrolled(WidgetTester tester) => tester
      .state<ScrollableState>(
        find.descendant(of: pan(), matching: find.byType(Scrollable)).first,
      )
      .position
      .pixels;

  /// A point [inFromTheFoot] above the foot of the pool's view.
  Offset nearTheFoot(WidgetTester tester, {double inFromTheFoot = 4}) {
    final rect = tester.getRect(pan());
    return Offset(rect.left + 60, rect.bottom - inFromTheFoot);
  }

  /// [from] pressed — picked, with [pick] — and dragged to [to], held.
  Future<TestGesture> dragFrom(
    WidgetTester tester,
    Finder from,
    Offset to, {
    bool pick = true,
  }) async {
    if (pick) {
      await tester.tapAt(
        tester.getCenter(from),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump(const Duration(milliseconds: 500));
    }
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

  /// [times] moves of the held [drag] where it is, a pixel aside and back.
  Future<void> reach(WidgetTester tester, TestGesture drag, int times) async {
    for (var index = 0; index < times; index += 1) {
      await drag.moveBy(Offset(index.isEven ? 1 : -1, 0));
      await tester.pump();
    }
  }

  testWidgets('a file carried to the foot of the list pans it down, per '
      'move — and held still there, it holds still', (tester) async {
    await pumpPool(tester);
    final drag = await dragFrom(tester, line(paths.first), nearTheFoot(tester));
    final reached = scrolled(tester);
    await reach(tester, drag, 3);
    expect(scrolled(tester), greaterThan(reached));

    final held = scrolled(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(scrolled(tester), held, reason: 'no move, no pan (H104)');
    await drag.up();
    await tester.pumpAndSettle();
  });

  testWidgets('the pan goes on once the line carried is scrolled out of the '
      'view, to the foot of the pool', (tester) async {
    await pumpPool(tester);
    final drag = await dragFrom(tester, line(paths.first), nearTheFoot(tester));
    await reach(tester, drag, 80);
    expect(line(paths.first), findsNothing, reason: 'premise: let go of');
    final position = tester
        .state<ScrollableState>(
          find.descendant(of: pan(), matching: find.byType(Scrollable)).first,
        )
        .position;
    expect(position.pixels, position.maxScrollExtent);
    await drag.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a carry that leaves the pool pans it no more', (tester) async {
    await pumpPool(tester);
    final drag = await dragFrom(tester, line(paths.first), nearTheFoot(tester));
    await drag.moveTo(nearTheFoot(tester, inFromTheFoot: -60));
    await tester.pump();
    final left = scrolled(tester);
    await reach(tester, drag, 3);
    expect(scrolled(tester), left);
    await drag.up();
    await tester.pumpAndSettle();
  });

  testWidgets('let go, the pool is carried no more: a drag that lifts '
      'nothing pans nothing', (tester) async {
    await pumpPool(tester);
    final carry = await dragFrom(
      tester,
      line(paths.first),
      tester.getCenter(line(paths[2])),
    );
    await carry.up();
    await tester.pumpAndSettle();
    final before = scrolled(tester);

    // The columns' drag is their sideways scroll: it lifts nothing.
    final cell = find
        .byWidgetPredicate(
          (widget) =>
              widget.key is ValueKey<String> &&
              (widget.key! as ValueKey<String>).value.startsWith(
                'media-pool-cell-',
              ),
        )
        .first;
    final drag = await dragFrom(
      tester,
      cell,
      nearTheFoot(tester),
      pick: false,
    );
    await reach(tester, drag, 3);
    expect(scrolled(tester), before);
    await drag.up();
    await tester.pumpAndSettle();
  });

  testWidgets('in the big pictures too', (tester) async {
    await pumpPool(tester, icons: true);
    final drag = await dragFrom(tester, box(paths.first), nearTheFoot(tester));
    final reached = scrolled(tester);
    await reach(tester, drag, 3);
    expect(scrolled(tester), greaterThan(reached));
    await drag.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a sweep of the picks pans the list as the rail\'s does', (
    tester,
  ) async {
    await pumpPool(tester);
    final drag = await dragFrom(
      tester,
      line(paths[1]),
      nearTheFoot(tester),
      pick: false,
    );
    final reached = scrolled(tester);
    await reach(tester, drag, 3);
    expect(scrolled(tester), greaterThan(reached));
    await drag.up();
    await tester.pumpAndSettle();
  });
}
