import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/tile_coord.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/cel_photo_fixture.dart';
import '../../helpers/cel_text_fixture.dart';

/// Two cels of a file are one picture where every pixel is — what the rows
/// two 겸용 cuts held apart are joined by as a file opens (F-744): a picture
/// taken for another's would be let go of, unasked.
void main() {
  final near = TileCoord(x: 0, y: 0);
  final far = TileCoord(x: 1, y: 2);
  const ink = [200, 0, 0, 255];

  BitmapSurface inked({
    List<int> colour = ink,
    int x = 1,
    bool second = false,
  }) => drawingOf({
    near: tileOf({(x, 1): colour}),
    if (second) far: tileOf({(3, 3): ink}),
  });

  AnicelCelBlob blob(BitmapSurface picture, String frame) =>
      AnicelCelBlob.ofSurface(
        BrushFrameKey(
          projectId: celTextTestKey.projectId,
          trackId: celTextTestKey.trackId,
          cutId: celTextTestKey.cutId,
          layerId: celTextTestKey.layerId,
          pictureId: PictureId.first(FrameId(frame)),
        ),
        picture,
      );

  bool same(BitmapSurface a, BitmapSurface b) {
    final (one, other) = (blob(a, 'one'), blob(b, 'other'));
    final said = one.holdsThePictureOf(other);
    expect(other.holdsThePictureOf(one), said, reason: 'asked either way');
    return said;
  }

  test('the same pixels under another cel\'s name are the same picture', () {
    expect(same(inked(), inked()), isTrue);
    expect(same(inked(second: true), inked(second: true)), isTrue);
    expect(same(drawingOf(const {}), drawingOf(const {})), isTrue);
  });

  test('another colour, another place, a tile more or a tile elsewhere is '
      'another picture', () {
    expect(same(inked(), inked(colour: const [200, 0, 1, 255])), isFalse);
    expect(same(inked(), inked(x: 2)), isFalse);
    expect(same(inked(), inked(second: true)), isFalse);
    expect(
      same(
        drawingOf({near: tileOf({(1, 1): ink})}),
        drawingOf({far: tileOf({(1, 1): ink})}),
      ),
      isFalse,
    );
  });

  test('on another canvas it is another picture', () {
    expect(
      same(
        inked(),
        BitmapSurface(
          canvasSize: const CanvasSize(
            width: 3 * celTextTestTileSize,
            height: 4 * celTextTestTileSize,
          ),
          tileSize: celTextTestTileSize,
          tiles: {near: tileOf({(1, 1): ink})},
        ),
      ),
      isFalse,
    );
  });

  test('pressed as another is one that was named anew from it, and no other '
      '— the same picture pressed on its own is not', () {
    final one = blob(inked(), 'one');
    final renamed = one.named(blob(inked(), 'other').key);
    expect(renamed.key, isNot(one.key), reason: '⛔premise');

    expect(renamed.isPressedAs(one), isTrue);
    expect(one.isPressedAs(renamed), isTrue);
    expect(blob(inked(), 'other').isPressedAs(one), isFalse);
    expect(blob(inked(x: 2), 'one').isPressedAs(one), isFalse);
  });

  test('a cel with a text or a photo on it is no other\'s: what it says is '
      'more than its pixels', () {
    final texted = inked().withTexts([
      textOf(1, plate: {near: tileOf({(5, 5): ink})}),
    ]);
    final pictured = inked().withPhotos([photoOf(1)]);
    for (final picture in [texted, pictured]) {
      expect(same(picture, picture), isFalse);
      expect(same(picture, inked()), isFalse);
    }
  });
}
