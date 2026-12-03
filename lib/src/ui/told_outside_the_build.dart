import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/widgets.dart' show VoidCallback;

/// Runs [tell] now — or, where the app's frame is being built, laid out or
/// painted, once that frame is done: a listener told there that the build
/// does not hold would be asked to build mid-build (「setState() or
/// markNeedsBuild() called during build」), and a paint asked again would
/// be asked inside the paint.
///
/// 🚨Written once (F-641, 2026-12-03). It was written out by hand three
/// times before — the selection layer's word to its host (`_tellHost`),
/// the picture-up view's news (`PictureUpView._told`) and the frame
/// picture view's paint again (`_written`) — and the gradient's line on the
/// deck was the fourth.
void tellOutsideTheBuild(VoidCallback tell) {
  final binding = SchedulerBinding.instance;
  if (binding.schedulerPhase == SchedulerPhase.persistentCallbacks) {
    binding.addPostFrameCallback((_) => tell());
    return;
  }
  tell();
}
