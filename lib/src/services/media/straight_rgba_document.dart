import 'dart:typed_data';
import 'dart:ui' as ui;

import '../photoshop/psd_image.dart';
import '../straight_rgba_image.dart';
import 'package_picture.dart';
import 'viewer_document.dart';

/// A picture the app reads itself, as a page: read once and kept as the
/// straight RGBA its reader gives back, rendered at the size asked — a
/// premultiplied copy each time, as a movie frame is, on a worker
/// ([decodeStraightRgbaImageOnAWorker]). A Photoshop document's composite
/// ([readPsd]), or a picture the engine's codec refused ([readByPackage]).
///
/// ⚠️There is no smaller read. Each reader takes the whole file and
/// answers with the picture at its own size, which is the price every
/// entry point already pays for such a file ([readPsdComposite],
/// [readPictureByPackage]); what this keeps is that one buffer, where the
/// platform codec's document keeps the encoded file
/// ([ImageViewerDocument]).
///
/// ↩️It was the Photoshop document's alone (`PsdCompositeDocument`) until
/// the pictures the engine refuses came to the viewer (F-663, 2026-12-08).
final class StraightRgbaDocument implements ViewerDocument {
  StraightRgbaDocument._(this._rgba, this._width, this._height);

  /// Reads the composite out of [bytes] — a file that begins like a
  /// Photoshop document ([looksLikePsdBytes]).
  static Future<StraightRgbaDocument> readPsd(Uint8List bytes) async {
    final composite = await readPsdComposite(bytes);
    return StraightRgbaDocument._(
      composite.rgba,
      composite.width,
      composite.height,
    );
  }

  /// Reads the first picture out of [bytes] through the image package — a
  /// file the engine's codec refused.
  static Future<StraightRgbaDocument> readByPackage(Uint8List bytes) async {
    final picture = await readPictureByPackage(bytes);
    return StraightRgbaDocument._(picture.rgba, picture.width, picture.height);
  }

  final Uint8List _rgba;
  final int _width;
  final int _height;

  @override
  int get pageCount => 1;

  @override
  double? get framesPerSecond => null;

  @override
  ui.Size pageSize(int pageIndex) =>
      ui.Size(_width.toDouble(), _height.toDouble());

  @override
  bool get drawnAtAnySize => false;

  @override
  Future<ui.Image> renderPage(
    int pageIndex, {
    required int width,
    required int height,
  }) => decodeStraightRgbaImageOnAWorker(
    rgba: _rgba,
    width: _width,
    height: _height,
    targetWidth: width,
    targetHeight: height,
  );

  /// The composite is already the page at its own size, as bytes — the
  /// box is copied straight out of it.
  @override
  Future<Uint8List> readRegionRgba(
    int pageIndex,
    ({int left, int top, int width, int height}) box,
  ) async => cropStraightRgba(_rgba, sourceWidth: _width, box: box);

  @override
  Future<void> dispose() async {}
}
