import 'dart:typed_data';

import '../../core/on_a_worker.dart';
import 'psd_picture.dart';
import 'psd_reader.dart';

/// The merged picture of the Photoshop document [bytes], as its file holds
/// it — what an image entry point that asks [looksLikePsdBytes] first reads
/// such a document as, rather than a PSD branch in each. Walked to, nothing
/// of it unpacked: an import lays it off its rows on a worker, as any
/// picture file's (`readFileRows`).
///
/// ↩️Till 2026-12-26 an import had it unpacked whole on a worker, brought
/// here, and cut into its tiles on the isolate that paints — 🔬0.10–0.15 s a
/// picture of 6000×4000 (Surface, test engine).
PsdPicture psdMergedPicture(Uint8List bytes) {
  final merged = readPsdDocument(bytes, withLayers: false).merged;
  if (merged == null) {
    // Photoshop only writes it when "Maximize Compatibility" is on. Naming
    // that is worth more than "could not open": the user can go and re-save
    // the file.
    throw const FormatException(
      'This Photoshop file was saved without a composite image.',
    );
  }
  return merged;
}

/// [psdMergedPicture]'s straight RGBA, whole: for the brush tip and the
/// media viewer (`StraightRgbaDocument.readPsd`), which keep it.
///
/// OFF the UI isolate. A layout PSD is routinely a hundred megabytes and
/// the walk over its channels is not fast; on the main isolate that is a
/// frozen window, and this app's bar is that a tablet must not stutter.
/// ↩️It was made a `ui.Image` for them too (`decodePsdCompositeImage`, 「the
/// bridge … to everything that already knows what to do with a `ui.Image`」)
/// until its last caller, the brush tip, read these bytes as they are (관제
/// 2026-11-11 18:47).
Future<({Uint8List rgba, int width, int height})> readPsdComposite(
  Uint8List bytes,
) => onAWorker(() {
  final merged = psdMergedPicture(bytes);
  return (
    rgba: merged.rgba(),
    width: merged.at.width,
    height: merged.at.height,
  );
});
