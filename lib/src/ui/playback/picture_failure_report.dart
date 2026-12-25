import 'package:flutter/foundation.dart';

import '../../models/cut.dart' show Cut;
import '../../native/engine_refusals.dart' show FailureOfAPlace;
import '../../services/brush_frame_store.dart'
    show CelReadMiss, CelUnreadableNow;
import '../text/place_lines.dart' show cutNameWritten;

/// The frame of a cut a picture is made of.
typedef PicturedFrame = ({Cut cut, int frameIndex});

/// Reports what was [thrown] while [doing] a picture of cels to the
/// framework's error channel under [library] — the one door every maker of
/// such a picture says its failure by: a screen's, the walk's ahead of a
/// run, a move's and a storyboard panel's.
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
///
/// With the frame it is a picture [of], for the window of a refusal to name
/// ([FailureOfAPlace]) — null for one that is of no frame, a cel's own.
/// ⛔REQUIRED: a maker that said nothing would put up a window that reads as
/// if the frame on screen were the one refused.
void reportPictureFailure(
  (Object, StackTrace) thrown, {
  required String library,
  required String doing,
  required PicturedFrame? of,
}) {
  final (error, stack) = thrown;
  if (error is CelUnreadableNow && error.why == CelReadMiss.busy) {
    return;
  }
  final context = ErrorDescription(doing);
  FlutterError.reportError(
    of == null
        ? FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: library,
            context: context,
          )
        : FailureOfAPlace(
            exception: error,
            stack: stack,
            library: library,
            context: context,
            place: (of: cutNameWritten(of.cut.name), frame: of.frameIndex),
          ),
  );
}
