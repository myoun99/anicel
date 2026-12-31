@Tags(['impeller'])
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/models/export_format_selection.dart';
import 'package:anicel/src/services/import/cel_picture.dart';
import 'package:anicel/src/services/media/image_viewer_document.dart';
import 'package:anicel/src/services/media/package_picture.dart';
import 'package:anicel/src/services/media/still_file_writing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../helpers/a_picture_at_every_door.dart';
import '../../helpers/temp_dir.dart';

/// 🗣️유저 2026-12-06 (F-663): 「임포트되는파일 최대한 확장」. 🔬검증/서피스
/// 12-15, the Windows release 1111: every TIFF — the app's own LZW,
/// uncompressed and Deflate, and one System.Drawing wrote — refused at
/// each door with the engine's 「Could not decompress image.」. The engine
/// there describes a TIFF and its Impeller decodes none: the codec is made,
/// its first frame refused.
///
/// On the Impeller tester, as the release draws: 🔬12-15 it refuses these
/// TIFFs at the same frame with the same words on Windows (the Skia tester
/// decodes them), and at their description where no Windows Imaging
/// Component describes one. Either way each door reads the picture itself
/// ([byEngineElsePackage]). The pin every run makes of the frame's refusal
/// is in `a_picture_the_engine_refuses_is_read_by_the_app_test.dart`.
void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('anicel-release-engine');
  });

  tearDown(() {
    debugEngineFrameOf = null;
    deleteTempQuietly(dir);
  });

  final picture = fourByFour();

  for (final compression in [
    ExportTiffCompression.lzw,
    ExportTiffCompression.none,
    ExportTiffCompression.deflate,
  ]) {
    testWidgets('a ${compression.name} TIFF the app wrote reads at every '
        'door, its size and its pixels as it was written', (tester) async {
      final read = await readAtEveryDoor(
        tester,
        encodeTiff(picture, compression: compression),
        dir,
      );
      expect(read.importedRgba, picture.pixels);
      expect(read.viewedRgba, picture.pixels);
      expect(read.viewedFromBytesRgba, picture.pixels);
      expect(read.tipAlpha, tipAlphaOf(picture));
    });
  }

  testWidgets('⚠️what the engine reads stays its own: a PNG is decoded by it '
      'at every door that decodes one, and the import lays it as its file', (
    tester,
  ) async {
    var framesAsked = 0;
    debugEngineFrameOf = (codec) {
      framesAsked += 1;
      return codec.getNextFrame();
    };
    final read = await readAtEveryDoor(tester, _pngOf(picture), dir);
    expect(read.imported, FilePicture);
    expect(read.viewed, ImageViewerDocument);
    expect(read.viewedFromBytes, ImageViewerDocument);
    // The viewer's as it opens and the page it shows, from a file and from a
    // project, and the brush tip's.
    expect(framesAsked, 5);
    expect(read.importedRgba, picture.pixels);
    expect(read.viewedRgba, picture.pixels);
    expect(read.viewedFromBytesRgba, picture.pixels);
    expect(read.tipAlpha, tipAlphaOf(picture));
  });

  testWidgets('⛔a file no reader takes is still refused at every door', (
    tester,
  ) async {
    expect(
      await refusedAtEveryDoor(
        tester,
        Uint8List.fromList(List.filled(64, 0x2A)),
        dir,
      ),
      [true, true, true, true],
    );
  });
}

/// [picture] as a PNG, written by the image package.
Uint8List _pngOf(StillPixels picture) => img.encodePng(
  img.Image.fromBytes(
    width: picture.width,
    height: picture.height,
    bytes: picture.pixels.buffer,
    numChannels: 4,
  ),
);
