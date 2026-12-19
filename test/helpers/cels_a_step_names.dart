import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/services/cels_ahead.dart';
import 'package:anicel/src/services/command.dart';
import 'package:anicel/src/services/undo_surface_snapshot.dart';

/// The cels [step] names to the history ([ReadsCelsFirst.visitCels]) —
/// what it lets go of with a cel begun again (`HistoryManager.cutStepsOf`).
Set<BrushFrameKey> celsItNames(ReadsCelsFirst step) {
  final cels = <BrushFrameKey>{};
  step.visitCels(cels.add);
  return cels;
}

/// The cels [step]'s first read names — reads and writes alike — taken
/// the way [undo] says, reading none: what [celsItNames] must cover, as
/// the step's undo puts a picture on every cel its last run changed.
Set<BrushFrameKey> celsItsFirstReadNames(
  ReadsCelsFirst step, {
  required bool undo,
}) {
  final naming = _Naming();
  step.readCelsFirst(naming, undo: undo);
  return naming.named;
}

final class _Naming extends CelsReadFirst {
  final Set<BrushFrameKey> named = {};

  @override
  void read(BrushFrameKey key, void Function() read) => named.add(key);

  @override
  void wrote(BrushFrameKey key) => named.add(key);

  @override
  void readSnapshot(
    BrushFrameKey key,
    UndoSurfaceSnapshot? snapshot,
    BitmapSurface? Function() live,
  ) => named.add(key);
}
