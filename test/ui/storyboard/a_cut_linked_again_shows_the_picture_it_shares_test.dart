import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart';
import 'package:anicel/src/ui/storyboard_panel.dart';

import '../../helpers/home_page_probes.dart' show showStoryboardPanel;
import '../../helpers/poll_until.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/the_tree_goes_first.dart';
import '../../helpers/two_linked_cuts.dart';

/// A cut parted keeps the ids of its cels, so linked again it shows other
/// pictures under them, and no stroke said so (card
/// a-cuts-thumbnail-stays-old-after-it-is-linked-again, 검증/메인PC
/// 2027-01-01): its small picture stayed the one it had, and after an undo
/// the one it had been linked to — as if what was drawn were lost.
void main() {
  Future<ui.Image> tiny() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 2, 2), Paint());
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(2, 2);
    } finally {
      picture.dispose();
    }
  }

  testWidgets('🎯linked again, a cut\'s panel and its cel are drawn anew — '
      'and again once that is taken back', (tester) async {
    final film = TwoLinkedCuts();
    final panels = <int>[];
    final cels = <int>[];
    final store = StoryboardCutThumbnailStore(
      originalSize: () => const ui.Size(1920, 1080),
      render: (_, _, _, _) {
        panels.add(film.shown().$2);
        return tiny();
      },
      renderCel: (_, _, _, _) {
        cels.add(film.shown().$2);
        return tiny();
      },
      bankOf: film.s.renderCaches.pictureBankOf,
      invalidationHub: film.s.renderCaches.cacheInvalidationHub,
    );
    addTearDown(store.dispose);

    /// What the second cut's two pictures were made of, asked till none is
    /// left to make. ⚠️Whether one is, is read as they are asked for: a
    /// picture that lands lets go of what else was asked (`ShownRasters.
    /// want`), and the store then waits for nothing, the other unmade.
    Future<(int, int)> shows() async {
      bool asksForMore() {
        final cut = film.cutOf(film.two);
        store
          ..thumbnailFor(cut, 0, shownHeight: 72)
          ..celPictureFor(cut, film.inTwo, 0, shownHeight: 72);
        return store.pending;
      }

      expect(
        await tester.runAsync(() => pollUntil(() => !asksForMore())),
        isTrue,
      );
      return (panels.last, cels.last);
    }

    const shared = (TwoLinkedCuts.shared, TwoLinkedCuts.shared);
    const own = (TwoLinkedCuts.drawnApart, TwoLinkedCuts.drawnApart);
    film.drawApart();
    expect(await shows(), own, reason: '⛔premise');

    film.linkAgain();
    expect(film.shown().$2, TwoLinkedCuts.shared, reason: '⛔premise: linked');
    expect(await shows(), shared);

    film.s.undo();
    expect(film.shown().$2, TwoLinkedCuts.drawnApart, reason: '⛔premise');
    expect(await shows(), own);

    final drawn = (panels.length, cels.length);
    await shows();
    expect((panels.length, cels.length), drawn, reason: 'and then it rests');
  });

  testWidgets('the app\'s own pictures ask whose a row\'s are', (
    tester,
  ) async {
    final film = TwoLinkedCuts();
    theTreesScreensGo(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(initialProject: film.s.repository.requireProject()),
      ),
    );
    await tester.pumpAndSettle();
    await showStoryboardPanel(tester);
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    final pictures = tester
        .widget<StoryboardPanel>(find.byType(StoryboardPanel))
        .thumbnails!;
    final madeOf = pictures.madeOf;
    // The same cut, as another instance: an edit's.
    Cut second() => session.cutById(film.two)!.copyWith();
    final linked = madeOf(second());
    expect(madeOf(second()), linked, reason: '⛔premise: by what it holds');

    session.repository.updateProject(
      (project) => project.copyWith(linkRegistry: LayerLinkRegistry.empty),
    );
    expect(madeOf(second()), isNot(linked));
    // A picture on its way as the panel goes keeps the screen it is laid on.
    expect(await settleAsync(tester, () => !pictures.pending()), isTrue);
  });
}
