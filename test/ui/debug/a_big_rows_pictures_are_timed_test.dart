import '../../helpers/a_canvas_standing_on_a_frame.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/ui/debug/measurement_mode.dart';
import 'package:anicel/src/ui/debug/row_picture_steps.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/panel_pictures.dart';
import 'package:anicel/src/ui/session/session_row_button_presses.dart';
import 'package:anicel/src/ui/storyboard_cut_thumbnail_store.dart';

/// 🗣️F-639 ① (유저 2026-12-03): 「처음 펼칠 때 그림이 늦게 따라옴」 — the
/// debug window's ROWPIC line counts a big row's pictures where they are
/// made, from the press that stood the row big.
void main() {
  opensTheEnginesScreens();
  var now = 0;
  setUp(() {
    MeasurementMode.debugWindow.value = true;
    now = 0;
    RowPictureSteps.debugMicros = () => now;
  });
  tearDown(() {
    MeasurementMode.debugWindow.value = false;
    RowPictureSteps.debugMicros = null;
    RowPictureSteps.forget();
  });

  Cut cut() => Cut(
    id: const CutId('c'),
    name: 'C',
    duration: 12,
    canvasSize: const CanvasSize(width: 64, height: 36),
    layers: [
      Layer(
        id: const LayerId('a'),
        name: 'A',
        frames: [
          Frame(id: const FrameId('f1'), duration: 1),
          Frame(id: const FrameId('f2'), duration: 1),
        ],
      ),
    ],
  );

  BrushFrameKey celOf(String frame) => BrushFrameKey(
    projectId: const ProjectId('p'),
    trackId: const TrackId('t'),
    cutId: const CutId('c'),
    layerId: const LayerId('a'),
    pictureId: PictureId.first(FrameId(frame)),
  );

  testWidgets('a cel\'s picture is timed from its ask to its landing, each '
      'one since the row stood big', (tester) async {
    final store = StoryboardCutThumbnailStore(
      originalSize: () => const ui.Size(1920, 1080),
      render: (_, _, _, _) => throw StateError('no panel here'),
      renderCel: (_, _, _, _) async {
        now += 30000;
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(
          const Rect.fromLTWH(0, 0, 2, 2),
          Paint()..color = Colors.black,
        );
        final picture = recorder.endRecording();
        try {
          return await picture.toImage(2, 2);
        } finally {
          picture.dispose();
        }
      },
    );
    addTearDown(store.dispose);
    void paint() {
      for (final frame in ['f1', 'f2']) {
        store.celPictureFor(cut(), celOf(frame), 0, shownHeight: 48);
      }
    }

    RowPictureSteps.stoodBig();
    store.addListener(paint);
    addTearDown(() => store.removeListener(paint));
    await tester.runAsync(() async {
      paint();
      for (var wait = 0; store.pending; wait += 1) {
        if (wait == 400) {
          fail('the store never came to rest');
        }
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });

    expect(RowPictureSteps.madeMicros, [30000, 30000]);
    expect(
      RowPictureSteps.sinceBig,
      (
        landed: 2,
        lastMicros: 60000,
        makingMicros: 60000,
        waitedMicros: 0,
        first: (makingMicros: 30000, waitedMicros: 0, hydratedMicros: 0),
      ),
    );
  });

  testWidgets('a cel\'s picture tells what of its making was the wait for '
      'the hand, and what its movie\'s decode', (tester) async {
    await tester.runAsync(() async {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      final cut = s.requireActiveCut;
      final row = s.layers.firstWhere((layer) => layer.kind.isDrawingCel);
      // Each read of the clock a millisecond on, and the hand seven more.
      RowPictureSteps.debugMicros = () => now += 1000;
      RowPictureSteps.stoodBig();
      final askedAt = RowPictureSteps.nowMicros;
      // A cel nothing was drawn on: nothing of the decode or the engine is
      // what is pinned here.
      final cel = s.brushFrameKeyForCut(
        cut,
        row.id,
        const PictureId.first(FrameId('empty')),
      );
      final image = await PanelPictures(
        session: s,
        giveWay: () async => now += 7000,
      ).cel(cut, cel, 0, width: 16);
      image.dispose();
      RowPictureSteps.landed(askedAt);
    });

    final first = RowPictureSteps.sinceBig?.first;
    expect(first?.waitedMicros, 8000, reason: 'the hand, and a read');
    expect(first?.hydratedMicros, 1000, reason: 'a read: no movie here');
  });

  test('nothing is counted while the debug window is shut', () {
    MeasurementMode.debugWindow.value = false;
    RowPictureSteps.stoodBig();
    RowPictureSteps.waited(3000);
    RowPictureSteps.hydrated(2000);
    now = 5000;
    RowPictureSteps.landed(1000);
    expect(RowPictureSteps.picturesCounted, 0);
    expect(RowPictureSteps.madeMicros, isEmpty);
    expect(RowPictureSteps.sinceBig, isNull);

    MeasurementMode.debugWindow.value = true;
    RowPictureSteps.stoodBig();
    now = 9000;
    RowPictureSteps.landed(6000);
    expect(
      RowPictureSteps.sinceBig?.first,
      (makingMicros: 3000, waitedMicros: 0, hydratedMicros: 0),
      reason: 'the waits told while it was shut are none of it',
    );

    RowPictureSteps.waited(4000);
    RowPictureSteps.hydrated(1000);
    RowPictureSteps.forget();
    RowPictureSteps.stoodBig();
    now = 12000;
    RowPictureSteps.landed(10000);
    expect(
      RowPictureSteps.sinceBig?.first,
      (makingMicros: 2000, waitedMicros: 0, hydratedMicros: 0),
      reason: 'nor the waits told before a forget',
    );
  });

  test('a row pressed big starts the count again; pressed back, it does '
      'not', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    final row = s.layers.firstWhere((layer) => layer.kind.isDrawingCel).id;
    final presses = SessionRowButtonPresses(s);
    now = 1000;
    RowPictureSteps.stoodBig();
    now = 5000;
    RowPictureSteps.landed(1000);
    expect(RowPictureSteps.sinceBig, isNotNull, reason: '⛔전제: one landed');

    presses.toggleBigRow(row);
    expect(s.railView.bigRowIds.value, contains(row), reason: '⛔전제');
    expect(RowPictureSteps.sinceBig, isNull, reason: 'stood big: none since');

    now = 9000;
    RowPictureSteps.landed(6000);
    presses.toggleBigRow(row);
    expect(s.railView.bigRowIds.value, isNot(contains(row)), reason: '⛔전제');
    expect(
      RowPictureSteps.sinceBig,
      (
        landed: 1,
        lastMicros: 4000,
        makingMicros: 3000,
        waitedMicros: 0,
        first: (makingMicros: 3000, waitedMicros: 0, hydratedMicros: 0),
      ),
      reason: 'a row put back counts nothing of its own',
    );
  });
}
