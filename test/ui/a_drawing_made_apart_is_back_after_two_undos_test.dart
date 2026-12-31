import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart' show CelRead;
import 'package:anicel/src/ui/dialogs/link_window.dart' show LinkKind;
import 'package:anicel/src/ui/editor_command_actions.dart'
    show showConvertActiveCutToLinked;
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/storyboard/cut_link_window.dart';

import '../helpers/a_move_lands.dart';
import '../helpers/draw_on_current_frame.dart';
import '../helpers/key_chords.dart';
import '../helpers/wait_window.dart';

/// Card a-picture-written-over-is-kept-for-the-undo (관제 2026-12-31) in the
/// app whole: the link window's button, the re-link window's and Ctrl+Z.
/// The orders of it, one by one, are
/// `session/a_picture_laid_over_comes_back_test.dart`'s.
void main() {
  testWidgets('a linked cut parted, drawn on, linked again and parted again: '
      'two Ctrl+Z bring its drawing back', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1600, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(home: HomePage(initialProject: createDefaultProject())),
    );
    await tester.pumpAndSettle();
    final workspace = find.byType(EditorWorkspace);
    final s = tester.widget<EditorWorkspace>(workspace).session;
    final context = tester.element(workspace);

    drawOnCurrentFrame(s);
    final one = s.requireActiveCut.id;
    final row = s.activeLayer!.id;
    final cel = PictureId.first(s.activeLayer!.frames.last.id);
    s.cutVerbs.createLinkedCutFromActiveCut();
    final two = s.requireActiveCut.id;
    await tester.pumpAndSettle();
    final rows = {
      one: row,
      two: s.repository.requireProject().linkRegistry.counterpartIn(
        cutId: one,
        layerId: row,
        targetCutId: two,
      )!,
    };
    BrushFrameKey keyIn(CutId cut) =>
        s.brushFrameKeyForCut(s.cutById(cut)!, rows[cut]!, cel);

    /// How many tiles the cel shows in [cut]: the shared drawing one, what
    /// the second cut draws apart two.
    int tilesIn(CutId cut) =>
        s.renderCaches.brushFrameStore
            .bakedSurfaceOrNull(keyIn(cut), read: CelRead.look)
            ?.tiles
            .length ??
        0;

    Future<void> part() async {
      unawaited(
        showCutLinkWindow(context, session: s, cutId: two, kind: LinkKind.link),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('link-window-unlink')),
      );
      await tester.pump();
      await waitOutTheWaitWindow(tester);
      await tester.pumpAndSettle();
    }

    expect((tilesIn(one), tilesIn(two)), (1, 1), reason: '⛔premise: linked');
    await part();
    inkCel(
      s,
      keyIn(two),
      canvasSize: s.cutById(two)!.canvasSize,
      at: CanvasPoint(x: 600, y: 600),
      size: 4,
    );
    expect((tilesIn(one), tilesIn(two)), (1, 2), reason: '⛔premise: apart');

    s.selectCut(one);
    await theMoveLands(tester, s);
    await tester.pumpAndSettle();
    unawaited(showConvertActiveCutToLinked(context, s));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('convert-linked-cut-confirm-button')),
    );
    await tester.pumpAndSettle();
    expect((tilesIn(one), tilesIn(two)), (1, 1), reason: '⛔premise: again');
    await part();
    expect((tilesIn(one), tilesIn(two)), (1, 1));

    await pressCtrl(tester, LogicalKeyboardKey.keyZ);
    await pressCtrl(tester, LogicalKeyboardKey.keyZ);
    await tester.pumpAndSettle();

    expect((tilesIn(one), tilesIn(two)), (1, 2));
    await tester.pump(const Duration(seconds: 1));
  });
}
