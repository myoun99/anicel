import '../../models/brush_frame_key.dart';
import '../../models/canvas_size.dart';
import '../brush_frame_store.dart';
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
  });

  final BrushFrameStore store;
  final List<(BrushFrameKey from, BrushFrameKey to)> given;
  final CanvasSize? Function(BrushFrameKey cel) paperOf;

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
  }

  @override
  void undo() {
    for (final laid in _laid.reversed) {
      laid.takeBack();
    }
  }
}
