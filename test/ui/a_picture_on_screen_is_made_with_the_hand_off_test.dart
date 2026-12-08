import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuShown;
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/panel_pictures.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';

/// 🗣️card drawing-on-a-conte-layer-is-much-slower-in-the-conte-panel-than-
/// in-the-timeline (2026-12-04): a picture on screen is made and handed on
/// with the hand off — the hand asked again at every step of its making,
/// so one whose wait ended does not run on into a stroke begun meanwhile
/// and land in its first frames.
void main() {
  opensTheEnginesScreens();

  /// What a picture is let make in a turn of its own, and the engine let
  /// finish, before it is judged not made: a cut of the new project, 16
  /// pixels wide, on an idle engine.
  const aShotsTime = Duration(milliseconds: 500);

  Future<void> judged<T>(
    Future<T> making,
    _Hand hand, {
    required int asked,
    required void Function(T) free,
  }) async {
    var made = false;
    unawaited(making.then((_) => made = true));
    await Future<void>.delayed(aShotsTime);
    expect(made, isFalse, reason: 'nothing handed on while the hand is down');
    expect(hand.asked, asked, reason: '⛔전제: down at the ask it stopped at');
    hand.lift();
    free(await making);
  }

  testWidgets('a panel\'s frame is not asked of the engine while the hand '
      'is down after its read', (tester) async {
    await tester.runAsync(() async {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      final hand = _Hand(offFor: 1);
      await judged<GpuShown>(
        PanelPictures(
          session: s,
          giveWay: hand.wait,
        ).frame(s.requireActiveCut, 0, width: 16),
        hand,
        asked: 2,
        free: (shown) => shown.free(),
      );
    });
  });

  testWidgets('a panel\'s picture made is read back and handed on once the '
      'hand is off again', (tester) async {
    await tester.runAsync(() async {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      final hand = _Hand(offFor: 2);
      await judged<ui.Image>(
        PanelPictures(
          session: s,
          giveWay: hand.wait,
        ).render(s.requireActiveCut, 0, width: 16),
        hand,
        asked: 3,
        free: (image) => image.dispose(),
      );
    });
  });

  testWidgets('a big row\'s picture of its cel likewise: not asked of the '
      'engine with the hand down, nor handed on', (tester) async {
    await tester.runAsync(() async {
      final s = EditorSessionManager(initialProject: createDefaultProject());
      addTearDown(s.dispose);
      final cut = s.requireActiveCut;
      final row = s.layers.firstWhere((layer) => layer.kind.isDrawingCel);
      // A cel nothing was drawn on: what is pinned is when it is made.
      final cel = s.brushFrameKeyForCut(cut, row.id, const FrameId('empty'));
      for (final offFor in [1, 2]) {
        final hand = _Hand(offFor: offFor);
        await judged<ui.Image>(
          PanelPictures(
            session: s,
            giveWay: hand.wait,
          ).cel(cut, cel, 0, width: 16),
          hand,
          asked: offFor + 1,
          free: (image) => image.dispose(),
        );
      }
    });
  });
}

/// A hand off for the first [offFor] asks, and down from then on till it is
/// lifted.
final class _Hand {
  _Hand({required this.offFor});

  final int offFor;
  int asked = 0;
  final Completer<void> _lifted = Completer<void>();

  Future<void> wait() {
    asked += 1;
    return asked <= offFor ? Future<void>.value() : _lifted.future;
  }

  void lift() => _lifted.complete();
}
