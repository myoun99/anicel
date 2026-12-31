import 'dart:typed_data';

import 'package:anicel/src/models/bitmap_surface.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/media_asset.dart' show MediaFitMode;
import 'package:anicel/src/services/import/cel_picture.dart';
import 'package:anicel/src/services/import/image_frames.dart';
import 'package:anicel/src/services/import/raster_cel_import.dart';
import 'package:anicel/src/services/layer_pose_matrix.dart'
    show picturePlacement;
import 'package:anicel/src/services/media/package_picture.dart';
import 'package:anicel/src/services/photoshop/psd_writer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../helpers/every_frame_of.dart';
import '../../helpers/psd_fixture.dart';

/// What a numbered run reads of each of its pictures (F-679): the cel it
/// makes and what says it is another one again, off one read of its file —
/// each what the two reads it took before said.
void main() {
  tearDown(() => debugEngineFrameOf = null);

  /// A picture no two pixels of which are alike, its last one fully clear —
  /// with a colour under it, which no cel keeps.
  img.Image picture({int channels = 4, int width = 7, int height = 5}) {
    final made = img.Image(width: width, height: height, numChannels: channels);
    for (final pixel in made) {
      pixel.setRgba(pixel.x * 30 + 5, pixel.y * 40 + 9, 77, 255);
    }
    if (channels == 4) {
      made.setPixelRgba(width - 1, height - 1, 90, 80, 70, 0);
    }
    return made;
  }

  /// [tga] saying its first pixel is at the top.
  Uint8List fromTheTopDown(Uint8List tga) =>
      Uint8List.fromList(tga)..[17] |= 0x20;

  /// A JPEG three wide and two high whose EXIF stands it on its side, with a
  /// profile the app reads no colours by — so the engine is asked for it.
  Uint8List jpegOnItsSide() {
    final flat = picture(channels: 3, width: 3, height: 2);
    flat.exif.imageIfd.orientation = 6;
    final plain = img.encodeJpg(flat, quality: 100);
    final profile = [...'ICC_PROFILE'.codeUnits, 0, 1, 1, 1, 2, 3, 4];
    return Uint8List.fromList([
      ...plain.sublist(0, 2),
      ...[0xff, 0xe2, 0, profile.length + 2, ...profile],
      ...plain.sublist(2),
    ]);
  }

  void theEngineRefuses() => debugEngineFrameOf = (codec) =>
      Future.error(Exception('Could not decompress image.'));

  final readByTheApp = <String, Uint8List Function()>{
    'a TGA': () => img.encodeTga(picture()),
    'a TGA with no alpha': () => img.encodeTga(picture(channels: 3)),
    'a TGA from the top down': () => fromTheTopDown(img.encodeTga(picture())),
    'a BMP the engine refuses': () => img.encodeBmp(picture()),
    'a GIF of two the engine refuses': () => img.encodeGif(
      picture(channels: 3)..addFrame(img.Image(width: 7, height: 5)),
    ),
    'a JPEG on its side the engine refuses': jpegOnItsSide,
  };

  for (final MapEntry(key: name, value: file) in readByTheApp.entries) {
    testWidgets('$name: its still is the first of its frames', (tester) async {
      theEngineRefuses();
      await tester.runAsync(() async {
        final frames = await everyFrameOf(file());
        final still = (await decodeStillPicture(file()))!;
        final first = frames.first.picture;
        expect(still.size, first.size);
        expect(await still.straightRgba(), await first.straightRgba());
        expect(await printOf(still), await printOf(first));
      });
    });
  }

  /// [of] as Photoshop keeps it merged.
  Uint8List merged(img.Image of) => PsdBuilder(
    width: of.width,
    height: of.height,
  ).build(
    composite: (
      pixels: of.toUint8List(),
      width: of.width,
      height: of.height,
      channels: of.numChannels,
    ),
  );

  testWidgets('a Photoshop document is laid with the pixels it was written '
      'of', (tester) async {
    await tester.runAsync(() async {
      final drawn = picture(channels: 3);
      final still = (await decodeStillPicture(merged(drawn)))!;
      expect(still, isA<FilePicture>());
      expect(await still.straightRgba(), [
        for (final pixel in drawn) ...[
          for (final sample in [pixel.r, pixel.g, pixel.b]) sample.toInt(),
          255,
        ],
      ]);
    });
  });

  testWidgets('one kept with no merged picture is refused as it is read, '
      'before anything is laid', (tester) async {
    final layersAlone = buildPsd(width: 4, height: 4);
    await tester.runAsync(() async {
      await expectLater(decodeStillPicture(layersAlone), throwsFormatException);
      await expectLater(everyFrameOf(layersAlone), throwsFormatException);
    });
  });

  testWidgets('🎯a file the engine refuses crosses as its file, to be read '
      'where it is laid', (tester) async {
    await tester.runAsync(() async {
      expect(
        await decodeStillPicture(img.encodeTga(picture())),
        isA<FilePicture>(),
      );
    });
  });

  Map<(int, int), List<int>> tilesOf(BitmapSurface cel) => {
    for (final MapEntry(key: at, value: tile) in cel.tiles.entries)
      (at.x, at.y): tile.pixels,
  };

  for (final fit in MediaFitMode.values) {
    for (final (kind, file) in [
      ('PNG', () => img.encodePng(picture())),
      ('TGA', () => img.encodeTga(picture())),
      ('PSD', () => merged(picture(channels: 3))),
      ('GIF', () => img.encodeGif(picture(channels: 3))),
    ]) {
      testWidgets('a $kind laid ${fit.name} is laid and printed as each by '
          'itself', (tester) async {
        await tester.runAsync(() async {
          const canvas = CanvasSize(width: 300, height: 40);
          final still = (await decodeStillPicture(file()))!;
          final placement = picturePlacement(
            fitPose(picture: still.size, canvas: canvas, fit: fit),
            still.size,
          );
          final (:print, :cel) = await layAndPrintCelPicture(
            picture: still,
            canvas: canvas,
            placement: placement,
          );
          final alone = await layCelPicture(
            picture: still,
            canvas: canvas,
            placement: placement,
            whole: true,
          );
          expect(print, await printOf(still));
          expect(cel!.canvasSize, canvas);
          expect(cel.laidBounds, alone.laidBounds);
          expect(tilesOf(cel), isNotEmpty);
          expect(tilesOf(cel), tilesOf(alone));
          still.dispose();
        });
      });
    }
  }
}
