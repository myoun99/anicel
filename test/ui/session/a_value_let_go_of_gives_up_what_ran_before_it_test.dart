import 'dart:async';
import 'dart:typed_data';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/bitmap_tile.dart';
import 'package:anicel/src/models/composite_tree.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/pasteboard_bounds.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/playback/frame_demand.dart'
    show FrameGhosts;
import 'package:anicel/src/ui/canvas/canvas_layer_stack_view.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/playback/stacked_frame_picture.dart';
import 'package:anicel/src/ui/timeline/timeline_drag_preview.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_plugin_that_shifts.dart';
import '../../helpers/poll_until.dart';

/// 🗣️관제 2026-12-31 (card a-tamabokes-radius-dragged-shows-its-last-picture-
/// seconds-late): 「끄는 동안은 도는 것을 끝내고, 값이 정해진 순간(손을 뗌 ·
/// 숫자 입력 · 되돌리기)에는 앞의 실행을 멈추는 것」 — by the hands the session
/// knows: what moves a frame ([EditorSessionManager.playbackRig]
/// `framesInFlight`), a value dragged and a row's opacity slider.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (hand, holds, letsGo) in <
    (
      String,
      void Function(EditorSessionManager session),
      void Function(EditorSessionManager session),
    )
  >[
    (
      'a value dragged',
      (session) => session.dragPreview.value = LaneEditPreview.row(
        row: session.activeLayer!,
      ),
      (session) => session.dragPreview.value = null,
    ),
    (
      'a row\'s opacity slider',
      (session) => session.opacityVerbs.dragPreview.value = (
        layerIds: {session.activeLayer!.id},
        opacity: 0.5,
      ),
      (session) => session.opacityVerbs.dragPreview.value = null,
    ),
  ]) {
    test('🎯$hand: a frame nobody waits for any more runs on while it is in '
        'hand, and is given up as it is let go of', () async {
      final session = EditorSessionManager(
        initialProject: createDefaultProject(),
      );
      addTearDown(session.dispose);
      final cut = session.requireActiveCut;
      final at = session.brushFrameKeyForCut(
        cut,
        session.activeLayer!.id,
        const PictureId.first(FrameId('f')),
      );
      final answers = <Completer<void>>[];
      ShiftingFxPlugin aRunner(int by) => ShiftingFxPlugin(
        by: by,
        answersOnce: () => (answers..add(Completer<void>())).last.future,
      );
      List<CompositeNode<CanvasStackRow>> through(ShiftingFxPlugin runner) => [
        CompositeLeaf<CanvasStackRow>(
          CanvasLayerImageRequest(
            frameKey: at,
            opacity: 1,
            effects: [
              ResolvedLayerEffect(
                kind: EffectKind.plugin,
                plugin: shiftingFxPluginDescription,
                values: const [],
                run: fxPluginRunOf(runner),
              ),
            ],
          ),
        ),
      ];
      final pictures = session.playbackRig.framePictures;
      const side = defaultCelTileSize;
      StackedFrame frameOf(List<CompositeNode<CanvasStackRow>> nodes) =>
          stackedFrameOf(
        nodes,
        page: (
          canvasSize: cut.canvasSize,
          pasteboardReach: PasteboardReach.none,
          paintPaper: true,
          paperBackground: ProjectBackground.defaultBackground,
          look: null,
        ),
        surfaceOf: (_) => BitmapSurface(
          canvasSize: cut.canvasSize,
          tileSize: side,
          tiles: {
            TileCoord(x: 0, y: 0): BitmapTile(
              size: side,
              pixels: Uint8List(side * side * 4)
                ..fillRange(0, side * side * 4, 255),
            ),
          },
        ),
      );
      var left = false;
      Future<Object?> lay(ShiftingFxPlugin runner, {required bool onPaper}) {
        final nodes = through(runner);
        final key = pictures.keyOfStack(nodes, (
          cut: cut,
          frameIndex: 0,
          paintPaper: onPaper,
          ghosts: FrameGhosts.none,
        ));
        // As a screen asks for what it shows, a hand on a value or not.
        return pictures.store.lay(
          key,
          frameOf(nodes),
          shownNow: true,
          gone: () => left,
        );
      }

      final one = aRunner(1);
      final first = lay(one, onPaper: true);
      await pollUntil(() => answers.length == 1);
      left = true;

      holds(session);
      expect(session.playbackRig.framesInFlight(), isTrue, reason: '⛔premise');
      pictures.giveUpWhatNobodyWaitsFor();
      answers[0].complete();
      expect(await first, isNotNull, reason: 'in hand, it runs to its end');
      expect(one.givenUp, 0);

      left = false;
      final two = aRunner(2);
      final second = lay(two, onPaper: false);
      await pollUntil(() => answers.length == 2);
      left = true;
      letsGo(session);
      answers[1].complete();
      expect(await second, isNull);
      expect(two.givenUp, 1);
    });
  }
}
