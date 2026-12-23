import '../../helpers/a_canvas_standing_on_a_frame.dart';
import '../../helpers/a_move_lands.dart';
import '../../helpers/name_tags_laid.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_background.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/editor_canvas_area.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';

/// 🗣️유저 2026-12-01 (card a-conte-scrub-over-a-cut-ol-reset-the-gpu-driver-
/// on-the-main-pc): 「콘티패널에서 스크럽하다가 초반 컷ol부분 스크럽되니
/// 발생했어. 이 ol부분 자주 무겁거나 튕기는거같은데」 · 「코드보고도 원인
/// 진단가능하다고 생각하니 그런부분 알아서 해줘」.
///
/// An O.L lays its two cuts on the editing canvas: the one stood on, and
/// its partner over it on the same screen (a-cut-change-remounts-every-
/// timeline-row-Q2, 유저 「한 화면에 섞어 그린다(근본)」), its picture a guest
/// of that screen keyed by its cut. Where the frame passes the cut's end
/// inside the O.L the two change places. ↩️The partner was a screen of its
/// own: 🔬it opened one the size of the canvas there and let one go, at
/// every crossing (this file as a probe, and 공통's whole-app run, 12-01:
/// three surfaces of 4608×3584, 198 MB each way), until the unit that came
/// took the texture the one that went left up (`EngineScreenTexture.took`)
/// — and entering the O.L still opened it.
void main() {
  opensTheEnginesScreens();

  Cut cut(String id) => Cut(
    id: CutId(id),
    name: id,
    duration: 24,
    canvasSize: const CanvasSize(width: 320, height: 180),
    layers: [
      Layer(
        id: LayerId('row-$id'),
        name: 'A',
        frames: [Frame(id: FrameId('cel-$id'), duration: 1)],
        timeline: {
          0: TimelineExposure.drawing(FrameId('cel-$id'), length: 24),
        },
      ),
    ],
  );

  /// The screens freed so far, of all the app has opened
  /// ([ScreenTexture.lossLine]).
  int freedInAll() => int.parse(
    RegExp(r' opened=\d+ freed=(\d+) opened-at=')
        .firstMatch(ScreenTexture.lossLine)![1]!,
  );

  testWidgets('🚨a scrub over the cut\'s end inside an O.L — the cut stood on '
      'and its partner changing places — opens no screen and frees none, '
      'either way', (tester) async {
    final session = EditorSessionManager(
      initialProject: Project(
        id: const ProjectId('p'),
        name: 'P',
        createdAt: DateTime.utc(2026),
        tracks: [
          Track(
            id: const TrackId('t'),
            name: 'T',
            cuts: [cut('a'), cut('b')],
          ),
        ],
      ),
    );
    addTearDown(session.dispose);
    session.projectSettings.setProjectBackground(
      const ProjectBackground.color(0xFF00FF00),
    );
    // Over the cuts' meeting at 24: frames 18 to 29.
    session.transitions.updateTransitionInstructions({
      18: const InstructionEvent(instructionId: 'ol', length: 12),
    });
    session.selectFrameIndex(10);

    final opener = debugOpenEngineScreen;
    addTearDown(() => debugOpenEngineScreen = opener);
    var opened = 0;
    debugOpenEngineScreen = (engine, width, height) {
      opened += 1;
      return opener(engine, width, height);
    };

    final brushTool = ValueNotifier<BrushToolState>(BrushToolState.defaults);
    final cameraView = ValueNotifier<bool>(false);
    final cameraDim = ValueNotifier<double>(0.5);
    addTearDown(brushTool.dispose);
    addTearDown(cameraView.dispose);
    addTearDown(cameraDim.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditorCanvasArea(
            session: session,
            brushToolState: brushTool,
            cameraViewEnabled: cameraView,
            cameraDimOpacity: cameraDim,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    int partners() => theTrackStacksPictures().evaluate().length;

    /// Scrubs to [global] and lets its frames go by: the frame the move
    /// lands in, and the ones a screen let go of is freed after.
    Future<void> scrubTo(int global) async {
      session.frameScrub.scrubGlobalFrame(global);
      await theMoveLands(tester, session);
      for (var frame = 0; frame < 3; frame += 1) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    expect(partners(), 0, reason: '⛔premise: outside the O.L, no partner');
    final outside = opened;
    await scrubTo(23);
    expect(session.activeCutId, const CutId('a'), reason: '⛔premise');
    expect(partners(), 1, reason: '⛔premise: in the O.L, the partner is on');
    expect(
      opened - outside,
      0,
      reason: 'the partner is laid on the screen of the cut stood on: '
          'entering the O.L opens none',
    );

    var (openedBefore, freedBefore) = (opened, freedInAll());
    await scrubTo(24);
    expect(
      session.activeCutId,
      const CutId('b'),
      reason: '⛔premise: the cut stood on passed to the other',
    );
    expect(partners(), 1, reason: '⛔premise: still in the O.L');
    expect(
      (opened - openedBefore, freedInAll() - freedBefore),
      (0, 0),
      reason: 'the cut stood on and its partner change places on the one '
          'screen: (opened, freed)',
    );

    (openedBefore, freedBefore) = (opened, freedInAll());
    await scrubTo(23);
    expect(session.activeCutId, const CutId('a'), reason: '⛔premise');
    expect(
      (opened - openedBefore, freedInAll() - freedBefore),
      (0, 0),
      reason: 'and back over it: (opened, freed)',
    );

    session.frameScrub.commitFrameScrub();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });
}
