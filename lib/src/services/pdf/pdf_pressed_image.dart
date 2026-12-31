import 'dart:typed_data';

import 'package:pdf/pdf.dart';
// The package writes its object model from behind this one door, as
// `pdf_whole_font.dart` says.
// ignore: implementation_imports
import 'package:pdf/src/priv.dart';

import '../media/colour_profile.dart' show readsTheColoursOf, toSrgbOf;
import '../media/jpeg_head.dart';
import '../media/media_byte_source.dart' show MediaByteSource;
import '../media/png_writing.dart';

/// A picture as a PDF's page keeps it, before there is a page to lay it on.
sealed class PdfPicture {
  const PdfPicture();

  /// It in [document], for its pages to draw.
  PdfImage into(PdfDocument document);
}

/// A JPEG file's picture laid in a PDF as the file keeps it, which is what a
/// PDF's own `DCTDecode` reads: no pixel of it is written anew.
///
/// ⛔Never the file whole: a PDF goes to other people, and a photo's file
/// says where it was taken ([jpegOfThePictureAlone]).
///
/// ↩️It was decoded and its pixels deflated: 🔬photos of 3840 × 2400 lay in
/// the file at 3.8, 4.0 and 5.7 times their own bytes (card
/// a-photo-in-a-contes-pdf-weighs-many-times-its-file, 2026-12-31).
final class JpegPicture extends PdfPicture {
  const JpegPicture._(this.bytes, this.orientation);

  /// [file] — a picture file's bytes — as one, or null where it is none, or
  /// where a reader of a PDF may show it apart from what the app shows:
  /// colours the app turns to sRGB's ([toSrgbOf]) or cannot read
  /// ([readsTheColoursOf]), channels that are not a JPEG's own
  /// ([isACommonJpeg]).
  static JpegPicture? of(Uint8List file) {
    if (!isACommonJpeg(file) ||
        !readsTheColoursOf(file) ||
        toSrgbOf(file) != null) {
      return null;
    }
    final picture = jpegOfThePictureAlone(file);
    return picture == null
        ? null
        : JpegPicture._(picture, jpegOrientationOf(file));
  }

  /// [of] the picture [source] holds — all of it read only where it begins
  /// as a JPEG does. Waits for the disk: a worker's.
  static JpegPicture? inSourceSync(MediaByteSource source) {
    final front = Uint8List(4);
    final landed = source.readIntoSync(front, 0, front.length);
    return startsLikeJpeg(Uint8List.sublistView(front, 0, landed))
        ? of(source.readSync())
        : null;
  }

  final Uint8List bytes;

  /// How its rows stand, 1 to 8 — said by the page, its file's own word of it
  /// left out with the rest.
  final int orientation;

  @override
  PdfImage into(PdfDocument document) => PdfImage.jpeg(
    document,
    image: bytes,
    orientation: PdfImageOrientation.values[orientation - 1],
  );
}

/// A picture as a PDF's page keeps it, pressed: its rows as a PNG's lie —
/// each led by its filter's byte — deflated ([pngDeflated]), its colour
/// three bytes a pixel and its alpha one.
///
/// A PDF reads such rows as they are (`/Predictor 15`), so what the engine
/// filters for a PNG of the same picture goes into a page unchanged.
final class PressedPicture extends PdfPicture {
  const PressedPicture({
    required this.width,
    required this.height,
    required this.colour,
    this.alpha,
  });

  /// [rgba] — straight, red first, row after row with nothing between —
  /// pressed here: its colour and its alpha apart, as a PDF's page keeps
  /// them, under no filter ([pngUnfiltered]).
  factory PressedPicture.ofStraight(Uint8List rgba, int width, int height) {
    final pixels = width * height;
    final colour = Uint8List(pixels * 3);
    final alpha = Uint8List(pixels);
    for (var i = 0; i < pixels; i += 1) {
      colour[i * 3] = rgba[i * 4];
      colour[i * 3 + 1] = rgba[i * 4 + 1];
      colour[i * 3 + 2] = rgba[i * 4 + 2];
      alpha[i] = rgba[i * 4 + 3];
    }
    return PressedPicture(
      width: width,
      height: height,
      colour: pngDeflated(pngUnfiltered(colour, width * 3)),
      alpha: pngDeflated(pngUnfiltered(alpha, width)),
    );
  }

  final int width;
  final int height;
  final Uint8List colour;

  /// Null where every pixel is opaque: the page keeps no mask of it.
  final Uint8List? alpha;

  @override
  PdfImage into(PdfDocument document) => PdfPressedImage(document, this);
}

/// A [PressedPicture] in a PDF, its bytes taken as they are.
///
/// ↩️The package's own [PdfImage] takes raw pixels, keeps them to the end
/// and presses every picture of the document one after another as it is
/// saved: 🔬80 panels of 1920 × 1080 stood 22 to 32 seconds in that last
/// step and held 1.6 GB (card
/// a-contes-pdf-holds-every-panel-raw-to-the-end, the Surface, 2026-12-31).
class PdfPressedImage extends PdfObjectStream implements PdfImage {
  factory PdfPressedImage(PdfDocument document, PressedPicture picture) {
    final image = PdfPressedImage._(
      document,
      picture,
      rows: picture.colour,
      channels: 3,
    );
    if (picture.alpha case final alpha?) {
      final mask = PdfPressedImage._(
        document,
        picture,
        rows: alpha,
        channels: 1,
      );
      image.params['/SMask'] = PdfIndirect(mask.objser, 0);
    }
    return image;
  }

  PdfPressedImage._(
    super.document,
    PressedPicture picture, {
    required Uint8List rows,
    required int channels,
  }) : width = picture.width,
       height = picture.height,
       super(type: '/XObject', isBinary: true) {
    params['/Subtype'] = const PdfName('/Image');
    params['/Width'] = PdfNum(width);
    params['/Height'] = PdfNum(height);
    params['/BitsPerComponent'] = const PdfNum(8);
    params['/ColorSpace'] = PdfName(
      channels == 3 ? '/DeviceRGB' : '/DeviceGray',
    );
    params['/Filter'] = const PdfName('/FlateDecode');
    params['/DecodeParms'] = PdfDict.values({
      '/Predictor': const PdfNum(15),
      '/Colors': PdfNum(channels),
      '/Columns': PdfNum(width),
    });
    buf.putBytes(rows);
  }

  @override
  final int width;

  @override
  final int height;

  @override
  PdfImageOrientation get orientation => PdfImageOrientation.topLeft;

  /// Led by a slash, as the package names an image: a page writes it as it
  /// is given.
  @override
  String get name => '/I$objser';
}
