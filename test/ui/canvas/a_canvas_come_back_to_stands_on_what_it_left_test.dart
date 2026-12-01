import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_shown_surface.dart';
import '../../helpers/settle_async.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';

/// 🗣️유저 2026-12-01 (card a-dark-grey-frame-shows-for-a-moment-on-coming-
/// back-to-a-tab, Q1): 「떠날 때의 캔버스 그림 한 장을 쥐고 있다가 돌아오면
/// 그 위에 선다」. 🔬검증/서피스 12-01 03:44: coming back to the canvas's tab,
/// a dark grey frame showed in front of it for 80-110 ms. A tab holds only
/// the content of the one it shows: the canvas's panel was taken down whole
/// as another tab was picked, and built anew as its own was again — and the
/// screen of the new one shows nothing till the first frame it opens a
/// texture for and draws is up, the stage's floor showing through.
///
/// The canvas here is taken down and built again as a tab does it: the
/// same session, the panel's content gone from the tree and back.
void main() {
  opensTheEnginesScreens();

  final cut = Cut(
    id: const CutId('a'),
    name: 'a',
    duration: 24,
    canvasSize: const CanvasSize(width: 320, height: 180),
    layers: [
      Layer(
        id: const LayerId('row'),
        name: 'A',
        frames: [
          Frame(id: const FrameId('cel'), duration: 1, strokes: const []),
        ],
        timeline: {
          0: const TimelineExposure.drawing(FrameId('cel'), length: 24),
        },
      ),
    ],
  );

  EditorSessionManager aSession([String id = 'p']) => EditorSessionManager(
    initialProject: Project(
      id: ProjectId(id),
      name: 'P',
      createdAt: DateTime.utc(2026),
      tracks: [
        Track(id: const TrackId('t'), name: 'T', cuts: [cut]),
      ],
    ),
  );

  /// The screens freed so far, of all the app has opened
  /// ([ScreenTexture.lossLine]).
  int freedInAll() => int.parse(
    RegExp(r' opened=\d+ freed=(\d+) in-2s ')
        .firstMatch(ScreenTexture.lossLine)![1]!,
  );

  /// The textures screens were laid with since the test began or this was
  /// cleared — through the one seam every screen is laid by
  /// ([debugLayerOfScreen]), at the paint that lays it.
  final laid = <int>{};
  final layerOfScreen = debugLayerOfScreen;
  setUp(() {
    laid.clear();
    debugLayerOfScreen =
        ({required rect, required textureId, required filterQuality}) {
          laid.add(textureId);
          return layerOfScreen(
            rect: rect,
            textureId: textureId,
            filterQuality: filterQuality,
          );
        };
  });
  tearDown(() => debugLayerOfScreen = layerOfScreen);

  /// Lends both clocks till a screen has been laid since [laid] was last
  /// cleared: the canvas's frame is up.
  Future<void> theFrameIsUp(WidgetTester tester) async {
    await tester.pumpAndSettle();
    expect(
      await settleAsync(tester, () => laid.isNotEmpty),
      isTrue,
      reason: 'LIVENESS: the canvas\'s frame is up on its screen',
    );
  }

  /// The canvas of the session [on] holds, on the window — made again per
  /// project as the editor's is (`_CanvasAreaKey`) — and where it holds
  /// none, nothing of a canvas in the tree at all, as another tab's content
  /// is there instead. Its frame up once it shows.
  Future<void> theCanvasOf(
    WidgetTester tester,
    ValueNotifier<EditorSessionManager?> on,
  ) async {
    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final cameraView = ValueNotifier<bool>(false);
    final cameraDim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(cameraView.dispose);
    addTearDown(cameraDim.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<EditorSessionManager?>(
            valueListenable: on,
            builder: (context, session, _) => session == null
                ? const SizedBox.expand()
                : EditorCanvasArea(
                    key: GlobalObjectKey(session),
                    session: session,
                    brushToolState: brushTool,
                    cameraViewEnabled: cameraView,
                    cameraDimOpacity: cameraDim,
                  ),
          ),
        ),
      ),
    );
    await theFrameIsUp(tester);
  }

  /// A few of the app's frames with [on] as it is.
  Future<void> framesGoBy(WidgetTester tester) async {
    for (var frame = 0; frame < 3; frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  testWidgets('🚨the canvas come back to from another tab shows the '
      'picture it left as it went, at its first paint', (tester) async {
    final session = aSession();
    addTearDown(session.dispose);
    final on = ValueNotifier<EditorSessionManager?>(session);
    addTearDown(on.dispose);
    await theCanvasOf(tester, on);
    final left = {...laid};

    on.value = null;
    await framesGoBy(tester);
    expect(
      find.byType(EditorCanvasArea),
      findsNothing,
      reason: '⛔premise: another tab shows',
    );

    laid.clear();
    on.value = session;
    await tester.pump();
    expect(
      (laid.isNotEmpty, left.containsAll(laid)),
      (true, true),
      reason: 'the first frame the canvas is back in lays the picture it '
          'left — no frame of the floor before it: (laid any, all left)',
    );
    expect(
      await settleAsync(tester, () => !left.containsAll(laid)),
      isTrue,
      reason: 'and its own frame comes up after: what it left is stood on, '
          'never drawn on',
    );
  });

  testWidgets('🚨the canvas of a project come back to from another '
      'project\'s shows the picture it left, at its first paint — and the '
      'other\'s never shows it', (tester) async {
    final first = aSession('first');
    final second = aSession('second');
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    final on = ValueNotifier<EditorSessionManager?>(first);
    addTearDown(on.dispose);
    await theCanvasOf(tester, on);
    final left = {...laid};

    laid.clear();
    on.value = second;
    await tester.pump();
    expect(
      laid.intersection(left),
      isEmpty,
      reason: 'the other project\'s canvas stands on nothing the first left',
    );
    await theFrameIsUp(tester);

    laid.clear();
    on.value = first;
    await tester.pump();
    expect(
      (laid.isNotEmpty, left.containsAll(laid)),
      (true, true),
      reason: 'the first frame its canvas is back in lays the picture it '
          'left: (laid any, all left)',
    );
  });

  testWidgets('🚨the picture kept while the canvas is away is let go of as '
      'its project is closed', (tester) async {
    final before = ScreenTexture.liveBytes;
    final session = aSession();
    final on = ValueNotifier<EditorSessionManager?>(session);
    addTearDown(on.dispose);
    await theCanvasOf(tester, on);
    final open = ScreenTexture.liveBytes;
    expect(open, greaterThan(before), reason: 'LIVENESS: a screen is open');

    on.value = null;
    await framesGoBy(tester);
    expect(
      ScreenTexture.liveBytes,
      open,
      reason: 'while another tab shows, the canvas\'s picture is kept — '
          'what its screen shows; a screen of a test is one surface',
    );

    final freedBefore = freedInAll();
    session.dispose();
    await tester.pump();
    expect(
      (ScreenTexture.liveBytes, freedInAll() - freedBefore),
      (before, 1),
      reason: 'its project closed, nothing of it is held: (bytes, freed)',
    );
  });

  testWidgets('🚨closed as its canvas shows, the project holds nothing of '
      'it once the canvas is gone', (tester) async {
    final before = ScreenTexture.liveBytes;
    final session = aSession();
    final on = ValueNotifier<EditorSessionManager?>(session);
    addTearDown(on.dispose);
    await theCanvasOf(tester, on);

    session.dispose();
    on.value = null;
    await framesGoBy(tester);
    expect(
      ScreenTexture.liveBytes,
      before,
      reason: 'what the canvas left as it went is freed: its project let '
          'go of what it held first',
    );
  });

  testWidgets('🚨three projects\' canvases gone through, the window keeps '
      'one picture — never two (유저 Q2: 「창 전체에 한 장만」)', (tester) async {
    final before = ScreenTexture.liveBytes;
    final [first, second, third] = [
      for (final id in ['first', 'second', 'third']) aSession(id),
    ];
    for (final session in [first, second, third]) {
      addTearDown(session.dispose);
    }
    final on = ValueNotifier<EditorSessionManager?>(first);
    addTearDown(on.dispose);
    await theCanvasOf(tester, on);
    final aScreen = ScreenTexture.liveBytes - before;

    for (final (shown, held) in [(second, 2), (third, 2), (first, 2)]) {
      laid.clear();
      on.value = shown;
      await theFrameIsUp(tester);
      await framesGoBy(tester);
      expect(
        ScreenTexture.liveBytes - before,
        held * aScreen,
        reason: 'the canvas shown and one kept — a screen of a test is one '
            'surface',
      );
    }
  });

  testWidgets('🚨a canvas panel built again tells its owner\'s place it is '
      'back: what no screen of it took is freed after that frame', (
    tester,
  ) async {
    final before = ScreenTexture.liveBytes;
    final leftUp = PicturesLeftUp();
    addTearDown(leftUp.dispose);
    final surface = shownSurfaceOf(4, 4);
    addTearDown(surface.free);
    leftUp
      ..left(ScreenTexture.debugOnSurface(surface)..present((_) {}))
      ..wentAway();
    tester.binding.scheduleFrame();
    await tester.pump();
    expect(
      ScreenTexture.liveBytes - before,
      4 * 4 * 4,
      reason: '⛔premise: kept while the canvas is away',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: BrushCanvasPanel(
          coordinator: null,
          availableFrameKeys: const [],
          cacheInvalidationSink: BrushEditCacheInvalidationSink(),
          contentOverride: (context, viewport) => const SizedBox.expand(),
          picturesLeftUp: leftUp,
        ),
      ),
    );
    expect(ScreenTexture.liveBytes, before);
  });
}
