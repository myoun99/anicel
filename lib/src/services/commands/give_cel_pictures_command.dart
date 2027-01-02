import '../../models/brush_frame_cache_invalidation.dart';
import '../../models/brush_frame_key.dart';
import '../../models/canvas_size.dart';
import '../brush_frame_store.dart';
import '../cache_invalidation_executor.dart';
import '../command.dart';

/// Pictures given to other cels, one to as many as ask for it ([given]): the
/// last of them takes it ([BrushFrameStore.carryCels]), the others a copy of
/// it ([BrushFrameStore.copyCel]). [paperOf] is the paper a cel lies on where
/// it is given.
class GiveCelPicturesCommand implements Command {
  GiveCelPicturesCommand({
    required this.store,
    required this.given,
    required this.paperOf,
    required this.cacheInvalidationSink,
  });

  final BrushFrameStore store;
  final List<(BrushFrameKey from, BrushFrameKey to)> given;
  final CanvasSize? Function(BrushFrameKey cel) paperOf;

  /// Told of every cel given a picture or relieved of one: the step leaves
  /// the document as it was, and nothing else says what shows a cel to look
  /// again. ↩️Nothing did, and the canvas and the small pictures stood as
  /// they were after an undo till the playhead left the frame (검증/메인PC
  /// 2027-01-02).
  final CacheInvalidationSink cacheInvalidationSink;

  @override
  String get description => 'Give ${given.length} cel picture(s)';

  List<CelsLaid> _laid = const [];

  @override
  void execute() {
    final takes = {for (final (from, to) in given) from: to};
    _laid = [
      for (final (from, to) in given)
        if (takes[from] != to) store.copyCel(from, to, canvasSize: paperOf(to)),
      store.carryCels([
        for (final MapEntry(key: from, value: to) in takes.entries) (from, to),
      ], paperOf: paperOf),
    ];
    _tell();
  }

  @override
  void undo() {
    for (final laid in _laid.reversed) {
      laid.takeBack();
    }
    _tell();
  }

  void _tell() {
    for (final (_, to) in given) {
      cacheInvalidationSink.invalidateBrushFrame(
        BrushFrameCacheInvalidation.wholeFrame(to),
      );
    }
  }
}
