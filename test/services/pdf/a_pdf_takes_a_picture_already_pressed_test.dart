import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:anicel/src/services/media/png_writing.dart';
import 'package:anicel/src/services/pdf/pdf_pressed_image.dart';

import '../../helpers/pdf_content.dart';

void main() {
  Future<Uint8List> pageOf(PressedPicture picture) {
    final document = PdfDocument();
    final page = PdfPage(document, pageFormat: const PdfPageFormat(100, 80));
    page.getGraphics().drawImage(
      PdfPressedImage(document, picture),
      10,
      20,
      30,
      40,
    );
    return document.save();
  }

  /// Three pixels across and two down, each of its own colour and alpha.
  final straight = Uint8List.fromList([
    for (var i = 0; i < 6; i += 1) ...[i * 40, 255 - i * 9, 7 + i, i * 51],
  ]);

  test('🎯a picture pressed on its way lies in the file as it was: its colour, '
      'and its alpha as the mask it names', () async {
    final pdf = await pageOf(PressedPicture.ofStraight(straight, 3, 2));

    expect(pdfImageSizes(pdf), [(3, 2), (3, 2)]);
    expect(pdfMaskedImageCount(pdf), 1);
    final read = pdfPictureIn(pdf);
    expect((read.width, read.height), (3, 2));
    final pixels = pressedPixels(read);
    expect(pixels.colour, [
      for (var i = 0; i < 6; i += 1) ...straight.sublist(i * 4, i * 4 + 3),
    ]);
    expect(pixels.alpha, [for (var i = 0; i < 6; i += 1) straight[i * 4 + 3]]);
  });

  test('one that lets nothing through names no mask', () async {
    final picture = PressedPicture(
      width: 2,
      height: 2,
      colour: pngDeflated(
        pngUnfiltered(Uint8List.fromList([for (var i = 0; i < 12; i += 1) i]), 6),
      ),
    );
    final pdf = await pageOf(picture);

    expect(pdfMaskedImageCount(pdf), 0);
    expect(pdfImageSizes(pdf), [(2, 2)]);
    expect(
      pressedPixels(pdfPictureIn(pdf)).colour,
      [for (var i = 0; i < 12; i += 1) i],
    );
  });

  test('its bytes are taken as they are, not deflated again', () async {
    final picture = PressedPicture.ofStraight(straight, 3, 2);
    final read = pdfPictureIn(await pageOf(picture));

    expect(read.colour, picture.colour);
    expect(read.alpha, picture.alpha);
  });
}
