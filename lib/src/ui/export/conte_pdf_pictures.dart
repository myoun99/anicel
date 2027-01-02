import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart' show GpuExport, GpuShown;

import '../../core/landing_line.dart';
import '../../core/on_a_worker.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cel_photo.dart';
import '../../models/sheet_marks.dart' show SheetPictureKey;
import '../../services/media/media_byte_source.dart'
    show HoldMediaBytes, MediaByteSource, readOnHeldBytes;
import '../../services/pdf/pdf_pressed_image.dart';
import '../sheet/sheet_image_cache.dart' show readSheetImage;
import 'png_sequence_export_service.dart';
import 'sheet_ink_picture.dart';
import 'still_frame_bytes.dart';

/// The pictures of a conte's PDF on their way into it: each pressed on a
/// worker as it is read, beside the making of the next — as a run of
/// pictures presses its files ([PngSequenceExportService.pressesInLine]) —
/// and kept pressed till the document is written.
///
/// ↩️They were kept raw to the end and pressed one after another by the
/// document's own save (card a-contes-pdf-holds-every-panel-raw-to-the-end).
class ContePdfPictures {
  /// Test seam: [pressed] — how straight pixels become a page's picture, a
  /// worker's job unless a test holds one back.
  ContePdfPictures({@visibleForTesting this.pressed = _pressedOnAWorker});

  final Future<PressedPicture> Function(Uint8List rgba, int width, int height)
  pressed;

  final LandingLine _line = PngSequenceExportService.pressesInLine();
  final Set<Object> _taken = {};

  /// The cells' composites, by each picture's key ([SheetPicture.key]).
  final Map<SheetPictureKey, PressedPicture> cells = {};

  /// Each page's ink, by where the page stands in the document, and where on
  /// its paper that lies; and the photos laid on a window's surface (I-97).
  final Map<int, PressedPicture> ink = {};
  final Map<int, ui.Rect> inkOnPaper = {};
  final Map<BrushFrameKey, List<CelPhoto>> inkPhotos = {};

  /// The media images the pages print, by asset path.
  final Map<String, PdfPicture> images = {};

  /// Whether what [key] names was taken: a picture is made once, however
  /// many cells print it, and a run made again past one that would not read
  /// goes on from there.
  bool has(Object key) => _taken.contains(key);

  /// [frame] — made on the engine — read back once as the file keeps it:
  /// three bytes a pixel where every pixel is opaque ([GpuExport.opaque]),
  /// laid over a ground none of it shows ([rgbRowsOf]), and straight
  /// ([straightRowsOf]) where one is not. Needed no more once this ends.
  ///
  /// ↩️It was read back as a picture and read again from that, and every
  /// cell — on its opaque ground — carried an alpha mask of its own, until
  /// card conte-pdf-panels-read-back-twice.
  Future<void> takeCell(SheetPictureKey key, GpuShown frame) async {
    final (width, height) = (frame.width, frame.height);
    final press = await frame.export.opaque(frame, width, height)
        ? await rgbRowsOf(frame, 0xFF000000)
        : await straightRowsOf(frame);
    await _put(cells, key, width * height * 4, press());
  }

  /// The ink of the page that stands at [page] of the document, as its
  /// windows show it ([SheetInkPaper]), and its photos.
  ///
  /// ↩️Each window's surface went in by itself, the whole body's size of it
  /// for the band a row shows, and the paper showed between two rows.
  /// ↩️↩️Its pixels were premultiplied, uploaded and read back straight.
  Future<void> takeInk(int page, SheetInkPaper paper) async {
    inkPhotos.addAll(paper.photos);
    _taken.add(page);
    if (paper.hasInk) {
      inkOnPaper[page] = paper.onPaper;
      final rgba = paper.pixels;
      await _put(
        ink,
        page,
        rgba.length,
        pressed(rgba, paper.width, paper.height),
      );
    }
  }

  /// The picture of the file at [path], as [hold] answers for it: as the file
  /// keeps it where a page may keep it so ([JpegPicture]), its pixels —
  /// whole: a PDF is looked at closer than the page it prints — where not.
  /// Nothing where the app cannot read it ([readSheetImage]).
  Future<void> takeFile(HoldMediaBytes hold, String path) async {
    if (await _jpegAt(hold, path) case final jpeg?) {
      images[path] = jpeg;
      return;
    }
    final image = await readSheetImage(hold, path, null);
    if (image == null) {
      return;
    }
    try {
      final read = (await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      ))!;
      final rgba = read.buffer.asUint8List(
        read.offsetInBytes,
        read.lengthInBytes,
      );
      final press = pressed(rgba, image.width, image.height);
      await _put(images, path, rgba.length, press);
    } finally {
      image.dispose();
    }
  }

  /// The JPEG at [path] as a page keeps it, or null where none is, or one the
  /// app itself cannot read: its box is printed empty, as on the panel.
  static Future<JpegPicture?> _jpegAt(HoldMediaBytes hold, String path) async {
    try {
      final jpeg = await readOnHeldBytes(hold, path, _jpegIn);
      if (jpeg == null) {
        return null;
      }
      // Decoded no larger than it takes to know.
      final shown = await readSheetImage(hold, path, 1);
      shown?.dispose();
      return shown == null ? null : jpeg;
    } on Object {
      return null;
    }
  }

  static Future<JpegPicture?> _jpegIn(MediaByteSource source) =>
      onAWorker(() => JpegPicture.inSourceSync(source));

  /// Ends once every picture taken is in its map. Throws what stopped one.
  Future<void> allIn() => _line.allIn();

  /// [pressed] on its way into [into], [held] bytes till it is there. Ends
  /// once there is room to make another like it.
  Future<void> _put<K extends Object>(
    Map<K, PdfPicture> into,
    K key,
    int held,
    Future<PressedPicture> pressed,
  ) async {
    // Told in its turn, which may be some pictures away.
    pressed.ignore();
    _taken.add(key);
    _line.add(held, () async => into[key] = await pressed);
    await _line.roomFor(held);
  }

  /// ⚠️Made out here, so what crosses to the worker is the pixels and
  /// nothing of the run they are of (`onAWorkerReporting`'s 🚨).
  static Future<PressedPicture> _pressedOnAWorker(
    Uint8List rgba,
    int width,
    int height,
  ) => onAWorker(() => PressedPicture.ofStraight(rgba, width, height));
}
