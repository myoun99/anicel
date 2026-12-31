import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/brush_dab.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/brush_tip_shape.dart';
import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/services/brush_frame_editing_coordinator.dart';
import 'package:anicel/src/services/history_manager.dart';
import 'package:anicel/src/ui/brush/brush_canvas_panel.dart';
import 'package:anicel/src/ui/brush/brush_edit_cache_invalidation_sink.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/canvas_selection_commands.dart';

import '../../helpers/brush_canvas_fixture.dart';
import '../../helpers/steps_kept.dart';
import '../../helpers/wait_window.dart'
    show expectOneBar, watchTheBar, windowBehind;
import '../../helpers/surface_rgba_in_place.dart';

/// I-37 — EVERY CEL A FOLDER'S LIFT TOOK UP LANDS, each from the float the
/// layer hands back for it.
void main() {
  BrushDab dab(double x, double y) => BrushDab(
    center: CanvasPoint(x: x, y: y),
    color: 0xFFFF0000,
    size: 4,
    opacity: 1,
    flow: 1,
    hardness: 1,
    tipShape: BrushTipShape.square,
    pressure: 1,
    sequence: 0,
  );

  bool inked(
    BrushFrameEditingCoordinator coordinator,
    BrushFrameKey key,
    int x,
    int y,
  ) => (surfaceRgbaInPlace(coordinator.currentSurfaceOf(key), x, y) ?? 0) != 0;

  /// A panel stood on [keys]'s first cel, with [underfoot] the cels a
  /// folder's rows show at the playhead, each inked where [inkAt] puts it,
  /// and the box open over them all, moved right by 50 and turned by [turn]
  /// degrees.
  Future<({BrushFrameEditingCoordinator coordinator, CanvasSelectionCommands commands})>
  openOverAFolder(
    WidgetTester tester, {
    required List<BrushFrameKey> keys,
    required List<BrushFrameKey> underfoot,
    required Map<BrushFrameKey, double> inkAt,
    HistoryManager? history,
    double turn = 0,
  }) async {
    final coordinator = BrushCanvasFixture.createCoordinator(frameKeys: keys);
    for (final MapEntry(:key, value: at) in inkAt.entries) {
      coordinator.selectFrame(key);
      coordinator.commitSourceStroke(
        sourceDabs: [dab(at, at), dab(at + 10, at + 10)],
      );
    }
    coordinator.selectFrame(keys[0]);
    final commands = CanvasSelectionCommands();
    addTearDown(commands.dispose);
    final brush = ValueNotifier(
      BrushToolState.defaults.copyWith(tool: CanvasTool.move),
    );
    addTearDown(brush.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 800,
            height: 600,
            child: BrushCanvasPanel(
              coordinator: coordinator,
              availableFrameKeys: keys,
              cacheInvalidationSink: BrushEditCacheInvalidationSink(),
              brushToolState: brush,
              selectionCommands: commands,
              historyManager: history,
              transformCelsUnderfoot: () => [
                for (final key in underfoot) (key: key, live: false),
              ],
              // A composite behind the canvas — where a folder's rows show.
              viewportUnderlayBuilder: (context, viewport, painter, floats) =>
                  const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final MapEntry(:key, value: at) in inkAt.entries) {
      expect(
        inked(coordinator, key, at.round(), at.round()),
        isTrue,
        reason: '⛔fixture premise: every cel draws where the test reads',
      );
    }

    commands.beginTransform();
    await tester.pump();
    commands.editTransformValues(
      (now) => now.copyWith(tx: 50, rotationDegrees: turn),
    );
    await tester.pump();
    return (coordinator: coordinator, commands: commands);
  }

  /// Pinned on a host with NO history, where the session's own landings are
  /// the only ones: on a history host the transform's ladder walks the cels
  /// underfoot as well and would land a cel the session dropped all over
  /// again — through a fresh lift rather than the bytes its preview showed,
  /// which is a difference only a warp's last bit can see.
  testWidgets('a host with no history lands every cel a folder\'s lift took '
      'up', (tester) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final (:coordinator, :commands) = await openOverAFolder(
      tester,
      keys: keys,
      // Two cels standing for two rows of a folder, inked apart.
      underfoot: [keys[0], keys[1]],
      inkAt: {keys[0]: 30, keys[1]: 120},
    );
    await windowBehind(tester, () async => commands.applyTransform());
    await tester.pump();

    expect(
      (inked(coordinator, keys[0], 30, 30), inked(coordinator, keys[0], 80, 30)),
      (false, true),
      reason: 'the first cel landed where the box put it',
    );
    expect(
      (
        inked(coordinator, keys[1], 120, 120),
        inked(coordinator, keys[1], 170, 120),
      ),
      (false, true),
      reason: 'and so did the second',
    );
  });

  /// F-329 — the confirm of a band or a folder stood with every row's cel
  /// at the playhead lifted, and so nothing past them to work out ahead:
  /// each one was worked out waited, inside the step, the UI isolate held
  /// for the GPU the whole while. A cel the lift took up is worked out
  /// ahead as any other, under the window, and the step finds it made.
  testWidgets('every cel a folder\'s lift took up is worked out ahead of the '
      'step, and tells the bar a cel at a time', (tester) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final history = StepsKept();
    final (:coordinator, :commands) = await openOverAFolder(
      tester,
      keys: keys,
      underfoot: [keys[1], keys[2]],
      inkAt: {keys[0]: 30, keys[1]: 120, keys[2]: 200},
      history: history,
    );

    final told = watchTheBar(tester);
    expect(
      await windowBehind(tester, () async => commands.applyTransform()),
      isNotNull,
      reason: 'three cels: the window',
    );
    await tester.pump();

    expectOneBar(told, [1 / 3, 2 / 3, 1]);
    expect(history.derivesAtTheStep, [1, 1, 1]);
    expect(history.derivesAfterIt, [1, 1, 1], reason: 'none made twice');
    for (final (key, at) in [(keys[0], 30), (keys[1], 120), (keys[2], 200)]) {
      expect(
        (inked(coordinator, key, at, at), inked(coordinator, key, at + 50, at)),
        (false, true),
        reason: '$key landed where the box put it',
      );
    }
  });

  /// A turned box's floats land resampled: the work ahead lands the very
  /// resample the step lands — kept by the float's preview, not made again
  /// at each ask (`FloatResamplePreview.warped`) — so the step makes no
  /// landing of its own. A row past the live one whose landing its row
  /// already shows (`_LandingsShown.shownOn`) needs none made at all.
  testWidgets('a turned box makes no landing in the step — the live cel\'s '
      'worked out ahead with the resample the step lands', (tester) async {
    final keys = BrushCanvasFixture.createFrameKeys();
    final history = StepsKept();
    final (:commands, :coordinator) = await openOverAFolder(
      tester,
      keys: keys,
      underfoot: [keys[1], keys[2]],
      inkAt: {keys[0]: 30, keys[1]: 120, keys[2]: 200},
      history: history,
      turn: 30,
    );

    expect(
      await windowBehind(tester, () async => commands.applyTransform()),
      isNotNull,
      reason: 'three cels: the window',
    );
    await tester.pump();

    expect(
      history.derivesAfterIt,
      history.derivesAtTheStep,
      reason: 'the step made no landing of its own',
    );
    // ⚠️A row's count is the machine's clock's to say: its landing shown is
    // told (`_layOnceTold`), and one up by the work ahead needs none made.
    expect(
      history.derivesAtTheStep.first,
      1,
      reason: 'LIVENESS: the live cel, which shows no landing, worked out '
          'ahead',
    );
    expect(
      (
        inked(coordinator, keys[1], 120, 120),
        inked(coordinator, keys[1], 170, 120),
      ),
      (false, true),
      reason: 'a row\'s cel landed turned: its ink at the box\'s centre, '
          'which a turn leaves, moved right by 50',
    );
  });
}
