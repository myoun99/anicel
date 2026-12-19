import '../../models/camera_instruction.dart' show InstructionEvent;
import '../../models/layer.dart';

/// What a frame a span lasts through writes.
const String xdtsHyphen = 'SYMBOL_HYPHEN';

/// One span a digital sheet's dialog or camerawork track writes: where it
/// starts, where it ends, and the values its first frame carries.
typedef DigitalSheetSpan = ({int start, int endExclusive, List<String> values});

/// A frame of a digital sheet's dialog or camerawork track, as it is written.
typedef DigitalSheetFrame = ({int frame, List<String> values});

/// The frames [spans] write in a digital sheet's dialog and camerawork
/// fields — the XDTS's and the TDTS's alike (`tdts_builder.dart`): each
/// span's values at its start and `SYMBOL_HYPHEN` on every frame after it,
/// to its end inside the sheet; spans starting at or past [duration] are
/// dropped.
///
/// 🗣️I-161-Q3 (유저 2026-11-05): 「일단 데이터로서 내보낼수있는건 다
/// 내보내고싶음」 — so the dialog and camerawork fields take the shape
/// `xdtsio`'s spec gives them: 「When the line lasts for multiple frames,
/// specify the character string "SYMBOL_HYPHEN" up to the end frame」 —
/// and the TDTS samples write it the same (a-timesheet-exports-as-tdts-Q1).
/// ↩️Their value was written at the start alone.
///
/// [spans] must arrive in start order and is walked LAZILY: the `return`
/// stops the producer as well, so a label nobody writes is never derived.
Iterable<DigitalSheetFrame> digitalSheetSpanFrames(
  Iterable<DigitalSheetSpan> spans,
  int duration,
) sync* {
  for (final span in spans) {
    if (span.start >= duration) {
      return;
    }
    yield (frame: span.start, values: span.values);
    final end = span.endExclusive < duration ? span.endExclusive : duration;
    for (var frame = span.start + 1; frame < end; frame += 1) {
      yield (frame: frame, values: const [xdtsHyphen]);
    }
  }
}

/// An instruction row's spans as a digital sheet writes them — the XDTS's
/// and the TDTS's alike (`tdts_builder.dart`): each event's, from its start
/// for its length, with the values [valuesOf] writes of it; an event it
/// writes nothing of (null) is no span.
Iterable<DigitalSheetSpan> digitalSheetInstructionSpans(
  Layer layer,
  List<String>? Function(InstructionEvent event) valuesOf,
) sync* {
  for (final MapEntry(key: start, value: event)
      in layer.instructions.entries) {
    if (valuesOf(event) case final values?) {
      yield (start: start, endExclusive: start + event.length, values: values);
    }
  }
}
