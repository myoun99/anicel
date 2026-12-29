import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/cel_pictures.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';

/// A picture has a name of its own ([PictureId], card
/// a-cel-holds-layers-of-its-own), and a cel's first one is the cel's: a
/// file spells it as it did when a cel WAS its picture.
void main() {
  final cels = [
    const FrameId('a'),
    const FrameId(''),
    FrameId.sheetPage(3),
    FrameId.envelopeBox('title'),
  ];

  test('it is spelled as its cel is, and read back', () {
    for (final cel in cels) {
      final picture = PictureId.first(cel);
      expect(picture.spelling, cel.spelling);
      expect(PictureId.read(picture.spelling), picture);
      expect(picture.cel, cel);
    }
  });

  test('two cels\' are two, and one\'s own is one', () {
    expect({for (final cel in cels) PictureId.first(cel)}, hasLength(4));
    expect({
      for (final word in ['a cel', 'a cel']) PictureId.first(FrameId('$word 2')),
    }, hasLength(1));
  });

  test('a copied cel holds its own in its place', () {
    const picture = PictureId.first(FrameId('a'));
    expect(picture.of(const FrameId('b')), const PictureId.first(FrameId('b')));
  });

  test('a cel holds it, shows it and is drawn on it', () {
    for (final cel in cels) {
      expect(
        picturesOf(Frame(id: cel, duration: 1)),
        [PictureId.first(cel)],
      );
      expect(pictureShownBy(cel), PictureId.first(cel));
      expect(pictureStoodOn(cel), PictureId.first(cel));
    }
  });
}
