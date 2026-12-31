import 'dart:typed_data';

import 'package:pdf/pdf.dart';
// The package writes its object model from behind this one door, as
// `pdf_whole_font.dart` says.
// ignore: implementation_imports
import 'package:pdf/src/priv.dart';

import '../media/png_writing.dart';

/// A picture as a PDF's page keeps it, pressed: its rows as a PNG's lie —
/// each led by its filter's byte — deflated ([pngDeflated]), its colour
/// three bytes a pixel and its alpha one.
///
/// A PDF reads such rows as they are (`/Predictor 15`), so what the engine
/// filters for a PNG of the same picture goes into a page unchanged.
class PressedPicture {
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
