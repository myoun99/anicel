import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/bitmap_surface.dart' show defaultCelTileSize;
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/native/engine_refusals.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/canvas/refused_frame_pill.dart';
import 'package:anicel/src/ui/dialogs/app_confirm_dialog.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/place_lines.dart' show cutNameWritten;
import 'package:flutter/foundation.dart' show PlatformDispatcher;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuRefused, GpuSurface;

import '../../helpers/a_cut_the_engine_refuses.dart';
import '../../helpers/cels_parked_cold.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/a_shown_surface.dart';

/// 🚨card a-tall-wave-warp-is-refused-by-the-engine-and-blanks-the-canvas
/// (1.0.2, 검증/서피스): 「알림이 한 번 뜬 뒤로는 앱이 말없이 앞 그림에
/// 멈춘다」 — a frame the graphics device refuses is said on the canvas for
/// as long as the canvas stands on it, whatever notice was put up before.
void main() {
  const cels = ['bad', 'good'];
  const pill = ValueKey<String>('refused-frame-pill');
  const words = ValueKey<String>('refused-frame-pill-words');

  /// The default project on [refusedCanvas]: one row of two cels under
  /// [readsAllOfIt], the first of ink too far apart for it.
  Project fixture() {
    final base = createDefaultProject();
    final track = base.tracks.first;
    final cut = track.cuts.first;
    final row = cut.layers.firstWhere(layerAcceptsBrushInput);
    return base.copyWith(
      tracks: [
        track.copyWith(
          cuts: [
            cut.copyWith(
              canvasSize: refusedCanvas,
              layers: [
                for (final layer in cut.layers)
                  if (layer.id == row.id)
                    layer.copyWith(
                      effects: [readsAllOfIt],
                      frames: [
                        for (final id in cels)
                          Frame(id: FrameId(id), duration: 1),
                      ],
                      timeline: {
                        for (final (at, id) in cels.indexed)
                          at: TimelineExposure.drawing(FrameId(id), length: 1),
                      },
                    )
                  else
                    layer,
              ],
            ),
          ],
        ),
      ],
    );
  }

  testWidgets('🚨a frame the engine refuses is said on the canvas, by its why, '
      'as long as it stands there — and drawn again where it is asked for', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(EngineRefusals.debugForget);
    // Its screens hear the engine's done, as the app's own do: why a frame
    // did not show comes to the screen it was shown on.
    final opener = debugOpenEngineScreen;
    addTearDown(() => debugOpenEngineScreen = opener);
    final surfaces = <GpuSurface>[];
    addTearDown(() => surfaces.forEach(_free));
    debugOpenEngineScreen = (engine, width, height) async {
      final surface = shownSurfaceOf(width, height);
      surfaces.add(surface);
      return ScreenTexture.debugOnSurface(
        surface,
        id: 7,
        nextId: 8,
        done: engine.done,
        engine: engine,
      );
    };
    // What the app reports, whoever asked for the frame: the canvas, or the
    // walk that makes frames ahead of a play.
    final reported = <Object>[];
    final was = FlutterError.onError;
    final wasUncaught = PlatformDispatcher.instance.onError;
    FlutterError.onError = (details) => reported.add(details.exception);
    EngineRefusals.install();
    try {
      await tester.pumpWidget(
        MaterialApp(home: HomePage(initialProject: fixture())),
      );
      await tester.pump();
      final session = tester
          .widget<EditorWorkspace>(find.byType(EditorWorkspace))
          .session;
      final row = session.layers.firstWhere((l) => l.frames.length == 2);
      parkCold(session.renderCaches.brushFrameStore, {
        session.brushFrameKeyForCut(
          session.requireActiveCut,
          row.id,
          const PictureId.first(FrameId('bad')),
        ): inkTooFarApart(defaultCelTileSize),
      });
      Future<void> standsOn(int frame, {required bool refused}) async {
        session.selectFrameIndex(frame);
        expect(
          await settleAsync(
            tester,
            () => find.byKey(pill).evaluate().isNotEmpty == refused,
          ),
          isTrue,
          reason: 'at $frame',
        );
      }

      session.selectLayer(row.id);
      await standsOn(1, refused: false);
      await standsOn(0, refused: true);
      // The notice of it, once a run, names the frame that was refused.
      final notice = find.byKey(const ValueKey<String>('gpu-refused-notice'));
      expect(await settleAsync(tester, () => notice.evaluate().isNotEmpty), isTrue);
      expect(
        find.descendant(
          of: notice,
          matching: find.textContaining(
            '${cutNameWritten(session.requireActiveCut.name)} · '
            '${session.framePlaceLabel(0)}',
          ),
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey<String>('app-notice-close')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<Text>(find.byKey(words)).data,
        AppText.strings.refusedFrameHeading,
      );
      expect(reported, isNotEmpty);
      expect(
        reported,
        everyElement(
          isA<GpuRefused>().having((why) => why.ofMoreThanAPage, 'why', isTrue),
        ),
        reason: 'one cause, whoever hears it: the frame\'s own, not that it '
            'was shown with nothing laid',
      );

      // Pressed, it says why — the way on, and no restart.
      await tester.tap(find.byKey(words));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(AppText.strings.gpuTooLargeNotice), findsOneWidget);

      // Drawn again, it is refused again, and the warning stands.
      final before = reported.length;
      final again = find.byKey(
        const ValueKey<String>('refused-frame-draw-again'),
      );
      await tester.tap(again);
      expect(
        await settleAsync(tester, () => reported.length > before),
        isTrue,
        reason: 'asked of the engine again',
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump();
      expect(again, findsNothing, reason: 'the window went');
      await standsOn(0, refused: true);

      // Another frame is none of it, and back on it, it is said once more.
      await standsOn(1, refused: false);
      await standsOn(0, refused: true);
      await tester.pumpWidget(const SizedBox());
    } finally {
      FlutterError.onError = was;
      PlatformDispatcher.instance.onError = wasUncaught;
    }
  });

  testWidgets('a frame and its ghosts refused are one warning, and drawn '
      'again all of them', (tester) async {
    final again = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RefusedFrameWarning([
            for (final each in ['frame', 'ghost'])
              (why: GpuRefused('no room'), again: () => again.add(each)),
          ]),
        ),
      ),
    );
    await tester.tap(find.byKey(words));
    await tester.pumpAndSettle();
    expect(find.text(AppText.strings.refusedFrameWhy), findsOneWidget);
    expect(
      find.byType(DetailsDisclosure),
      findsNothing,
      reason: 'over the frame it is of: no list to open',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('refused-frame-draw-again')),
    );
    await tester.pumpAndSettle();
    expect(again, ['frame', 'ghost']);
  });
}

void _free(GpuSurface surface) => surface.free();
