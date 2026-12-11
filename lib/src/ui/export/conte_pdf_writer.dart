import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:gpu_engine/gpu_engine.dart' show GpuExport, GpuShown;
import 'package:pdf/pdf.dart';
import 'package:vector_math/vector_math_64.dart' show Matrix4;

import '../../core/contain_rect.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cel_photo.dart';
import '../../models/conte/conte_page_marks.dart';
import '../../models/conte/conte_sheet_layout.dart';
import '../../models/conte/conte_sheet_source.dart';
import '../../models/conte/conte_words.dart';
import '../../models/sheet_marks.dart';
import '../../services/font_file_reader.dart' show standaloneFontFace;
import '../../services/layer_pose_matrix.dart'
    show picturePlacement, placementMatrix;
import '../../services/pdf/pdf_whole_font.dart';
import '../conte/conte_fonts.dart';
import '../conte/conte_page_painter.dart' show conteWrappedLines;
import '../sheet_painting.dart'
    show
        SheetPictureOverInk,
        SheetTextStyle,
        pictureOutline,
        sheetInkPaperFromSurface,
        sheetWordsSize;
import '../text/canvas_letter_faces.dart';
import '../text/imported_fonts.dart' show LetterFaceFile;
import '../text/printed_letter_faces.dart';
import '../theme/app_theme.dart' show AppTypography;
import 'still_frame_bytes.dart' show rgbOverGroundOf, straightOf;

/// The conte sheet as ONE vector PDF.
///
/// It prints the page the panel prints: [contePageMarks], replayed. Rules
/// and fills are PDF vectors at their exact paper geometry, words are
/// embedded-font glyph runs, and only the pictures, the logo and the ink
/// are raster embeds.
///
/// ↩️It used to walk the layout itself — header, grid, frames, cut boxes,
/// cells, footer — beside the painter's own walk, under a heading that
/// called it 「painter mirrors」. Two walks of one page drift; one list of
/// marks cannot.
///
/// Text WRAPS once, in [conteWrappedLines]: the panel lays the paragraph
/// out in the very faces this file embeds, and the PDF prints those lines
/// verbatim. A break on screen IS a break on the page.
///
/// Fonts: the app's bundled faces ([AppTypography.bundledFiles] — BIZ
/// UDPGothic for Latin, kana and kanji; 나눔고딕 behind it for Hangul and
/// the keyboard's `~` ([AppTypography] says why); Noto Sans SC last, for what
/// neither has ([AppTypography.documentFallback] — the order the app's own
/// text resolves in)), both weights, per-run selection by glyph coverage so
/// mixed-script lines print whole. All are OFL (THIRD_PARTY.md).
///
/// 🗣️I-215 (유저 2026-12-10): 「폰트는 그냥 모든 텍스트에 적용되고」 — the
/// work's own family stands before them where its files may ride in a PDF
/// (I-215-Q1 「①은 글꼴 파일을 통째로 넣고, ②만 앱 글꼴 + 경고」): cut down to
/// the glyphs a page uses where its outlines are TrueType and its maker
/// allows it, carried whole where they are PostScript ([PdfWholeFont]) or
/// its maker forbids the cutting. One its maker keeps out of documents is
/// left out, and the words are set — measured and broken too — in the
/// app's faces, as the export window says beforehand.
class ContePdfFonts {
  ContePdfFonts._(this.faces, {this.family});

  /// The faces, in the order a line is resolved in — the work's family
  /// where it rides, then the app's own — each its regular and its bold,
  /// and whether it rides whole.
  final List<ContePdfFace> faces;

  /// The family the words are SET in — measured, broken and placed
  /// ([conteTextStyle]): the work's where it rides, null for the app's.
  final String? family;

  /// Loads the faces for EMBEDDING: the bundled OFL files (rootBundle) —
  /// the ones `pubspec.yaml` declares as the app's faces, which the engine
  /// measures the wrap in — and before them [family]'s own, read from
  /// [files], where they ride. The engine is waited for until it has the
  /// family, since the words are measured in it.
  static Future<ContePdfFonts> load({
    String? family,
    List<LetterFaceFile> files = const [],
  }) async {
    final app = await _appFaces();
    final own = family == null ? null : app[family] ?? await _ownFace(files);
    if (own == null) {
      return ContePdfFonts._(app.values.toList());
    }
    final arriving = CanvasLetterFaces.current.whenHere([family]);
    if (arriving != null) {
      await arriving;
    }
    return ContePdfFonts._([
      own,
      for (final MapEntry(key: name, value: face) in app.entries)
        if (name != family) face,
    ], family: family);
  }

  /// The app's faces by family, in the order the app's words resolve in.
  static Future<Map<String, ContePdfFace>> _appFaces() async {
    Future<ContePdfFace> face(({String regular, String bold}) files) async =>
        (
          regular: await rootBundle.load(files.regular),
          bold: await rootBundle.load(files.bold),
          whole: false,
        );
    return {
      AppTypography.bundledFamily: await face(AppTypography.bundledFiles),
      AppTypography.documentFallback.first: await face(
        AppTypography.bundledFallbackFiles,
      ),
      AppTypography.documentFallback.last: await face(
        AppTypography.chineseFiles,
      ),
    };
  }

  /// The face of the family set with [files], where it rides in a PDF
  /// ([ridesInPrint]) and each file it prints with can be read and carried
  /// — null where not.
  static Future<ContePdfFace?> _ownFace(List<LetterFaceFile> files) async {
    final picked = printedFaceFilesOf(files);
    if (picked == null || !ridesInPrint(files)) {
      return null;
    }
    final regular = await _carried(picked.regular);
    final bold = picked.bold.name == picked.regular.name
        ? regular
        : await _carried(picked.bold);
    if (regular == null || bold == null) {
      return null;
    }
    return (
      regular: regular,
      bold: bold,
      whole:
          picked.regular.facts.ridesOnlyWhole ||
          picked.bold.facts.ridesOnlyWhole,
    );
  }

  /// [file]'s face as a file of its own ([standaloneFontFace]), where a PDF
  /// can carry it.
  static Future<ByteData?> _carried(LetterFaceFile file) async {
    final bytes = await file.read();
    final face = bytes == null ? null : standaloneFontFace(bytes);
    if (face == null) {
      return null;
    }
    // ⚠️The package reads a font from the first byte of its buffer: a face
    // that is a view into a larger one — a project file's — is copied out.
    final data = ByteData.sublistView(
      face.offsetInBytes == 0 ? face : Uint8List.fromList(face),
    );
    return PdfWholeFont.carries(data) ? data : null;
  }
}

/// One face the PDF sets words in: its regular file and its bold — one
/// file twice for a family with one face — and whether it rides whole.
typedef ContePdfFace = ({ByteData regular, ByteData bold, bool whole});

/// A picture for the PDF as its file keeps it ([PdfImage]): four bytes a
/// pixel, its colour straight (premultiplied bytes would darken translucent
/// edges), the fourth made the image's alpha mask — or, where none of it
/// lets the page through ([alpha] false), three, and no mask.
class ContePdfPicture {
  const ContePdfPicture({
    required this.pixels,
    required this.width,
    required this.height,
    this.alpha = true,
  });

  final Uint8List pixels;
  final int width;
  final int height;
  final bool alpha;

  /// [frame] — made on the engine — read back once as the file keeps it:
  /// three bytes a pixel where every pixel is opaque ([GpuExport.opaque]),
  /// laid over a ground none of it shows ([rgbOverGroundOf]), and straight
  /// ([straightOf]) where one is not.
  ///
  /// ↩️It was read back as a picture and read again from that
  /// ([fromImage]), and every cell — on its opaque ground — carried an
  /// alpha mask of its own, until card conte-pdf-panels-read-back-twice.
  factory ContePdfPicture.ofFrame(GpuShown frame) {
    final (width, height) = (frame.width, frame.height);
    if (frame.export.opaque(frame, width, height)) {
      return ContePdfPicture(
        pixels: rgbOverGroundOf(frame, 0xFF000000),
        width: width,
        height: height,
        alpha: false,
      );
    }
    return ContePdfPicture(
      pixels: straightOf(frame),
      width: width,
      height: height,
    );
  }

  static Future<ContePdfPicture?> fromImage(ui.Image? image) async {
    if (image == null) {
      return null;
    }
    final data = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    if (data == null) {
      return null;
    }
    return ContePdfPicture(
      pixels: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      width: image.width,
      height: image.height,
    );
  }
}

/// Writes [pages] as one PDF document.
///
/// [pictures] maps a picture's key ([SheetPicture.key]) to the
/// pre-rendered cell composites and [images] a media asset path (the logo)
/// to its pixels;
/// absent entries print the page without them, like the panel does while
/// a render is pending. [inkPictures] maps a sheet-ink window's
/// [BrushFrameKey] to its composed raster (R5), drawn over the finished
/// page exactly like the panel (pen over paper), and [inkPhotos] to the
/// photos laid under it (I-97) — each drawn from its file in [images],
/// whole, so the page looked at closer shows the photo as far as its own
/// pixels go.
Future<Uint8List> writeContePdf({
  required ConteSheetSource source,
  required List<ContePageLayout> pages,
  required ContePdfFonts fonts,
  Map<SheetPictureKey, ContePdfPicture> pictures = const {},
  Map<String, ContePdfPicture> images = const {},
  Map<BrushFrameKey, ContePdfPicture> inkPictures = const {},
  Map<BrushFrameKey, List<CelPhoto>> inkPhotos = const {},
  List<SheetPictureOverInk> Function(ContePageLayout page)? picturesOverInkOf,
  required ConteWords words,
}) async {
  final document = PdfDocument();
  PdfImage embed(ContePdfPicture picture) => PdfImage(
    document,
    image: picture.pixels,
    width: picture.width,
    height: picture.height,
    alpha: picture.alpha,
  );
  // One font a file: a family with one face sets its bold in its regular.
  final made = Map<ByteData, PdfFont>.identity();
  PdfFont fontOf(ByteData bytes, {required bool whole}) => made[bytes] ??=
      whole || PdfWholeFont.outlinedInPostScript(bytes)
      ? PdfWholeFont(document, bytes)
      : PdfTtfFont(document, bytes);
  final writer = _ContePdfPageWriter(
    document: document,
    faces: [
      for (final face in fonts.faces)
        (
          regular: fontOf(face.regular, whole: face.whole),
          bold: fontOf(face.bold, whole: face.whole),
        ),
    ],
    style: conteTextStyleIn(fonts.family),
    pictures: {
      for (final entry in pictures.entries) entry.key: embed(entry.value),
    },
    images: {
      for (final entry in images.entries) entry.key: embed(entry.value),
    },
    inkPictures: {
      for (final entry in inkPictures.entries) entry.key: embed(entry.value),
    },
    inkPhotos: inkPhotos,
  );
  for (final page in pages) {
    writer.writePage(
      contePageMarks(page, source, words: words),
      ui.Size(page.metrics.pageWidth, page.metrics.pageHeight),
      picturesOverInk: picturesOverInkOf?.call(page) ?? const [],
    );
  }
  return document.save();
}

class _ContePdfPageWriter {
  _ContePdfPageWriter({
    required this.document,
    required this.faces,
    required this.style,
    required this.pictures,
    required this.images,
    required this.inkPictures,
    required this.inkPhotos,
  });

  final PdfDocument document;

  /// The faces, in the order a line is resolved in ([ContePdfFonts.faces]).
  final List<({PdfFont regular, PdfFont bold})> faces;

  /// The face the words are measured and broken in ([ContePdfFonts.family]).
  final SheetTextStyle style;
  final Map<SheetPictureKey, PdfImage> pictures;
  final Map<String, PdfImage> images;
  final Map<BrushFrameKey, PdfImage> inkPictures;
  final Map<BrushFrameKey, List<CelPhoto>> inkPhotos;

  late PdfGraphics _g;
  late double _pageHeight;

  /// The page's pictures and where each shows its cut's canvas — no ink on
  /// the paper shows there (F-216).
  List<SheetPictureOverInk> _overInk = const [];

  double _y(double top) => _pageHeight - top;

  void writePage(
    List<SheetMark> marks,
    ui.Size paper, {
    List<SheetPictureOverInk> picturesOverInk = const [],
  }) {
    _pageHeight = paper.height;
    _overInk = picturesOverInk;
    final pdfPage = PdfPage(
      document,
      pageFormat: PdfPageFormat(paper.width, paper.height),
    );
    _g = pdfPage.getGraphics();
    for (final mark in marks) {
      _print(mark);
    }
  }

  void _print(SheetMark mark) {
    switch (mark) {
      case SheetFill(:final rect, :final argb):
        _fillRect(rect, PdfColor.fromInt(argb));
      case SheetRule(:final rect, :final argb):
        // What the rule covers — the geometry the screen cuts on its grid,
        // printed exact (vectors need no pixel to hold).
        _fillRect(rect, PdfColor.fromInt(argb));
      case SheetWords():
        _words(mark);
      case SheetStroke():
        _stroke(mark);
      case SheetPicture(:final key, :final frame):
        final image = pictures[key];
        if (image != null && !frame.isEmpty) {
          _drawnIn(image, frame);
        }
      case SheetImage(:final assetPath, :final slot):
        final image = images[assetPath];
        if (image != null) {
          _contained(image, slot);
        }
      case SheetInk(:final key, :final placement):
        final image = inkPictures[key];
        final photos = inkPhotos[key] ?? const [];
        if (image != null || photos.isNotEmpty) {
          _clippedTo(image, photos, placement);
        }
    }
  }

  void _fillRect(ui.Rect rect, PdfColor color) {
    _g.setFillColor(color);
    _g.drawRect(rect.left, _y(rect.bottom), rect.width, rect.height);
    _g.fillPath();
  }

  /// A line, as the Canvas printer draws it — its alpha too: a PDF colour
  /// is RGB alone, and a stroke's opacity is a state of the page's own
  /// (a camera's trails, H47).
  void _stroke(SheetStroke stroke) {
    final points = stroke.points;
    if (points.length < 2) {
      return;
    }
    final color = PdfColor.fromInt(stroke.argb);
    final seeThrough = color.alpha < 1;
    if (seeThrough) {
      _g.saveContext();
      _g.setGraphicState(PdfGraphicState(strokeOpacity: color.alpha));
    }
    _g.setStrokeColor(color);
    _g.setLineWidth(stroke.width);
    _g.setLineJoin(PdfLineJoin.miter);
    _g.moveTo(points.first.dx, _y(points.first.dy));
    for (final point in points.skip(1)) {
      _g.lineTo(point.dx, _y(point.dy));
    }
    _g.strokePath(close: stroke.closed);
    if (seeThrough) {
      _g.restoreContext();
    }
  }

  void _contained(PdfImage image, ui.Rect slot) {
    if (slot.width <= 0 || slot.height <= 0) {
      return;
    }
    _drawnIn(
      image,
      containRect(
        ui.Size(image.width.toDouble(), image.height.toDouble()),
        slot,
      ),
    );
  }

  /// [image] filling [rect].
  void _drawnIn(PdfImage image, ui.Rect rect) =>
      _g.drawImage(image, rect.left, _y(rect.bottom), rect.width, rect.height);

  /// An ink raster where its [placement] lays it, over the [photos] laid on
  /// its surface (I-97), clipped to its window — the screen's
  /// `paintSheetInkWindow`, in PDF — and out of every picture over it where
  /// that shows its cut's canvas, exactly ([pictureOutline]): the ink's
  /// ring past that edge (`sheetInkApron`) never lies over the picture.
  /// Each picture cuts one more clip, and clips intersect.
  void _clippedTo(
    PdfImage? image,
    List<CelPhoto> photos,
    SheetInkPlacement placement,
  ) {
    final window = placement.window;
    _g.saveContext();
    _g.drawRect(window.left, _y(window.bottom), window.width, window.height);
    _g.clipPath();
    for (final over in _overInk) {
      final outline = pictureOutline(over);
      if (outline.length < 3 || !over.picture.slot.overlaps(window)) {
        continue;
      }
      _g.drawRect(window.left, _y(window.bottom), window.width, window.height);
      _g.moveTo(outline.first.dx, _y(outline.first.dy));
      for (final point in outline.skip(1)) {
        _g.lineTo(point.dx, _y(point.dy));
      }
      _g.closePath();
      _g.clipPath(evenOdd: true);
    }
    for (final photo in photos) {
      if (images[photo.reference.assetPath] case final file?) {
        _photo(file, photo, placement);
      }
    }
    if (image != null) {
      _drawnIn(image, placement.rasterRect(image.width, image.height));
    }
    _g.restoreContext();
  }

  /// [photo] from its [file], where its reference stands it on the surface
  /// [placement] lays on the page — the screen's `paintSheetPhotos`, in
  /// PDF: the page's flip, the surface onto the paper
  /// ([sheetInkPaperFromSurface]), the photo onto the surface
  /// ([picturePlacement]), its own picture upright in it.
  void _photo(PdfImage file, CelPhoto photo, SheetInkPlacement placement) {
    final reference = photo.reference;
    final picture = reference.pictureSize;
    _g.saveContext();
    _g.setTransform(
      Matrix4.identity()
        ..translateByDouble(0, _pageHeight, 0, 1)
        ..scaleByDouble(1, -1, 1, 1)
        ..multiply(sheetInkPaperFromSurface(placement))
        ..multiply(
          placementMatrix(picturePlacement(reference.pose, picture)),
        ),
    );
    // The picture's own space runs down; a PDF image's rows run up.
    _g.drawImage(
      file,
      0,
      picture.height.toDouble(),
      picture.width.toDouble(),
      -picture.height.toDouble(),
    );
    _g.restoreContext();
  }

  // ---- text ------------------------------------------------------------

  /// Splits [text] into per-font runs, the order the engine resolves the
  /// same line in: the work's face where it has the glyph, then the app's,
  /// then 나눔고딕, then Noto Sans SC; unknown-to-all stays on the first
  /// face (its notdef says honestly that the glyph is missing).
  List<({PdfFont font, String text})> _runsFor(
    String text, {
    required bool isBold,
  }) {
    final faces = this.faces
        .map((face) => isBold ? face.bold : face.regular)
        .toList();
    final runs = <({PdfFont font, String text})>[];
    final buffer = StringBuffer();
    PdfFont? current;
    for (final rune in text.runes) {
      final font = faces.firstWhere(
        (face) => face.isRuneSupported(rune),
        orElse: () => faces.first,
      );
      if (current != null && font != current && buffer.isNotEmpty) {
        runs.add((font: current, text: buffer.toString()));
        buffer.clear();
      }
      current = font;
      buffer.writeCharCode(rune);
    }
    if (current != null && buffer.isNotEmpty) {
      runs.add((font: current, text: buffer.toString()));
    }
    return runs;
  }

  double _runsWidth(List<({PdfFont font, String text})> runs, double size) {
    var width = 0.0;
    for (final run in runs) {
      width += run.font.stringMetrics(run.text).advanceWidth * size;
    }
    return width;
  }

  /// Lays [words] into their slot — the Canvas printer's words in PDF
  /// space: the SHARED lines ([conteWrappedLines], the panel's own layout
  /// read back), clipped to the slot, set where the mark says.
  void _words(SheetWords words) {
    if (words.printsNothing) {
      return;
    }
    final slot = words.slot;
    // The size and the breaks are the ENGINE's — the panel's measurement,
    // printed, never a second one from the embedded glyph runs.
    final size = sheetWordsSize(words, style);
    final lines = words.fit == SheetWordsFit.wrap
        ? conteWrappedLines(
            words.text,
            style(size, bold: words.bold, color: ui.Color(words.argb)),
            slot.width,
          )
        : [words.text];
    // The painter's line ([conteTextStyle]).
    final lineHeight = size * conteLineHeight;
    final totalHeight = lines.length * lineHeight;
    final top = words.v.place(slot.top, slot.height, totalHeight);
    final first = faces.first;
    final ascent = (words.bold ? first.bold : first.regular).ascent * size;

    _g.saveContext();
    if (words.turn != 0) {
      // Clockwise on the page about the slot's corner — the other way round
      // in PDF space, whose y runs up.
      final (x, y) = (slot.left, _y(slot.top));
      _g.setTransform(
        Matrix4.identity()
          ..translateByDouble(x, y, 0, 1)
          ..rotateZ(-words.turn)
          ..translateByDouble(-x, -y, 0, 1),
      );
    }
    _g.drawRect(slot.left, _y(slot.bottom), slot.width, slot.height);
    _g.clipPath();
    _g.setFillColor(PdfColor.fromInt(words.argb));
    for (var index = 0; index < lines.length; index += 1) {
      final runs = _runsFor(lines[index], isBold: words.bold);
      final width = _runsWidth(runs, size);
      var x = words.h.place(slot.left, slot.width, width);
      final baseline = _y(top + index * lineHeight + ascent);
      for (final run in runs) {
        _g.drawString(run.font, size, run.text, x, baseline);
        x += run.font.stringMetrics(run.text).advanceWidth * size;
      }
    }
    _g.restoreContext();
  }
}
