import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/services/brush_frame_store.dart'
    show CelKeptIn, CelReadMiss, CelUnreadableNow;
import 'package:anicel/src/ui/editor_session_manager.dart';

import 'a_cel_away_a_moment.dart';
import 'draw_on_current_frame.dart';

/// A picture drawn ahead that meets the cel [aCelAwayAMoment] put away
/// reddens no test — and whatever else goes wrong does.
void main() {
  testWidgets('the cel put away is expected away, and nothing else is', (
    tester,
  ) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    drawOnCurrentFrame(session);
    final away = aCelAwayAMoment(session, session.activeLayer!.id).key;

    void said(Object error) => FlutterError.reportError(
      FlutterErrorDetails(exception: error, library: 'a picture ahead'),
    );
    CelUnreadableNow gone(BrushFrameKey cel) => CelUnreadableNow(
      cel,
      why: CelReadMiss.gone,
      keptIn: CelKeptIn.runsRoom,
    );

    said(gone(away));
    expect(tester.takeException(), isNull);

    final another = BrushFrameKey(
      projectId: away.projectId,
      trackId: away.trackId,
      cutId: away.cutId,
      layerId: away.layerId,
      pictureId: const PictureId.first(FrameId('another')),
    );
    said(gone(another));
    expect(tester.takeException(), isA<CelUnreadableNow>());

    said(StateError('something else'));
    expect(tester.takeException(), isStateError);
  });
}
