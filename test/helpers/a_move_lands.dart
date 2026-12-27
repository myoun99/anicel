import 'package:anicel/src/services/playback/frame_demand.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:flutter_test/flutter_test.dart';

import 'settle_async.dart';

/// Lends both clocks till the move of [session]'s playhead lands, and
/// pumps the frame it lands in: a canvas that stands goes to a frame with
/// its picture (`StandsWithItsPicture`, the-standing-canvas-composes-a-
/// frame-twice-before-its-picture-Q1 = B), made on the engine in real time
/// — which a pumped clock does not give it ([settleAsync]).
Future<void> theMoveLands(
  WidgetTester tester,
  EditorSessionManager session,
) async {
  expect(
    await settleAsync(
      tester,
      () => session.standsWithItsPicture.waitsFor.value == null,
    ),
    isTrue,
    reason: 'the move of the playhead lands once its picture is there',
  );
  await tester.pump();
}

/// Whether every picture a canvas standing on [frame] of the cut open shows
/// is there: a step to it lands at once.
bool pictureIsThere(EditorSessionManager session, int frame) {
  final pictures = session.playbackRig.framePictures;
  final standing = standingPicturesOf(
    session.activeCutOrNull!,
    frame,
    session.onionSkin.settings.value.placement,
  );
  final over = standing.over;
  return pictures.has(standing.frame) &&
      (over == null || pictures.has(over));
}
