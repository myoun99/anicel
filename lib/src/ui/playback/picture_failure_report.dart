import 'package:flutter/foundation.dart';

import '../../services/brush_frame_store.dart'
    show CelReadMiss, CelUnreadableNow;

/// Reports [error], thrown [doing] a picture of cels, to the framework's
/// error channel under [library] — the one door every maker of such a
/// picture says its failure by: a screen's, the walk's ahead of a run, a
/// move's and a storyboard panel's.
///
/// 🚨A CEL WHOSE FILE IS HELD THIS MOMENT IS NO REPORT
/// ([CelReadMiss.busy]): the app knows it, and says it as a value. The
/// store keeps which cels refused
/// ([BrushFrameStore.celsRefusedThisMoment]), the canvas's pill counts them
/// and the session reads them again till they read. 🔬검증/서피스 12-19
/// 00:58, a release with the run's room held: each frame asked for was one
/// more error in the log, eleven of them, of a thing that was going to read
/// (card an-edit-can-start-from-an-empty-cel-when-its-room-file-misses-a-
/// read).
///
/// ⛔ONE THAT IS GONE IS REPORTED STILL ([CelReadMiss.gone]): no read
/// brings it back, and a cel out of reach for good has to be diagnosable
/// (`PlaybackPrerenderScheduler`).
void reportPictureFailure(
  Object error,
  StackTrace stack, {
  required String library,
  required String doing,
}) {
  if (error is CelUnreadableNow && error.why == CelReadMiss.busy) {
    return;
  }
  FlutterError.reportError(
    FlutterErrorDetails(
      exception: error,
      stack: stack,
      library: library,
      context: ErrorDescription(doing),
    ),
  );
}
