import 'dart:io';
import 'dart:ui' as ui;

import 'package:anicel/src/services/media/image_viewer_document.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/media/package_picture.dart'
    show debugEngineFrameOf;
import 'package:anicel/src/services/media/viewer_document.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/film_gif.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/watched_engine_frames.dart';

/// An animation's pages are read on from the last one shown (card
/// a-long-gif-plays-slower-the-further-it-goes): ↩️each was read from the
/// file's first — page 150 of a GIF of 960×540 in 461 ms, where a page of it
/// is up for 80.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('anicel-pages'));
  tearDown(() => deleteTempQuietly(dir));

  /// A film of eight pages, open.
  Future<ViewerDocument> film() async {
    final file = File('${dir.path}${Platform.pathSeparator}film.gif')
      ..writeAsBytesSync(filmGif([0, 1, 2, 3, 4, 5, 6, 7]));
    return ImageViewerDocument.open(MediaFileBytes(file.path));
  }

  Future<List<int>> pixelsOf(
    ViewerDocument document,
    int page, {
    int width = filmGifWidth,
    int height = filmGifHeight,
  }) async {
    final image = await document.renderPage(page, width: width, height: height);
    final data = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    image.dispose();
    return data!.buffer.asUint8List();
  }

  test('🎯played through, each page is decoded once', () async {
    final document = await film();
    addTearDown(document.dispose);
    final watched = WatchedEngineFrames();

    for (var page = 0; page < 8; page += 1) {
      expect(await pixelsOf(document, page), filmGifPixels(page));
      expect(watched.decoded, page + 1);
    }
    expect(watched.inHand, 0);
  });

  test('a page before the last is read from the first again, and the ones '
      'after it on from there', () async {
    final document = await film();
    addTearDown(document.dispose);
    final watched = WatchedEngineFrames();

    expect(await pixelsOf(document, 5), filmGifPixels(5));
    expect(watched.decoded, 6);
    expect(await pixelsOf(document, 2), filmGifPixels(2));
    expect(watched.decoded, 9);
    expect(await pixelsOf(document, 3), filmGifPixels(3));
    expect(watched.decoded, 10);
    expect(watched.inHand, 0);
  });

  test('🚨asked for at another size it is read on all the same: the engine '
      'scales no animation, so a page is of the file\'s own', () async {
    final document = await film();
    addTearDown(document.dispose);
    final watched = WatchedEngineFrames();

    expect(await pixelsOf(document, 3), filmGifPixels(3));
    expect(
      await pixelsOf(document, 4, width: 3, height: 2),
      filmGifPixels(4),
    );
    expect(
      await pixelsOf(document, 5, width: 12, height: 8),
      filmGifPixels(5),
    );
    expect(watched.decoded, 6);
  });

  test('🚨pages asked for together are each the one asked for', () async {
    final document = await film();
    addTearDown(document.dispose);
    final watched = WatchedEngineFrames();

    expect(
      await Future.wait([
        for (final page in [0, 1, 2, 3, 1, 4]) pixelsOf(document, page),
      ]),
      [for (final page in [0, 1, 2, 3, 1, 4]) filmGifPixels(page)],
    );
    expect(watched.decoded, 4 + 2 + 3);
  });

  test('🚨a page the codec refuses is refused each time it is asked for, and '
      'the ones before it still come', () async {
    final document = await film();
    addTearDown(document.dispose);
    WatchedEngineFrames(refusedFrom: 4);

    await expectLater(pixelsOf(document, 5), throwsException);
    expect(await pixelsOf(document, 3), filmGifPixels(3));
    await expectLater(pixelsOf(document, 4), throwsException);
    expect(await pixelsOf(document, 0), filmGifPixels(0));
  });

  test('🚨a page refused once is asked of the file again, never answered with '
      'the one after it', () async {
    final document = await film();
    addTearDown(document.dispose);
    var asked = 0;
    // The engine's codec is past a frame it refuses.
    debugEngineFrameOf = (codec) async {
      final frame = await codec.getNextFrame();
      asked += 1;
      if (asked != 4) {
        return frame;
      }
      frame.image.dispose();
      throw Exception('Could not getPixels for frame 3');
    };
    addTearDown(() => debugEngineFrameOf = null);

    await expectLater(pixelsOf(document, 3), throwsException);
    expect(await pixelsOf(document, 3), filmGifPixels(3));
  });

  test('closed while a page is on its way, the page still comes', () async {
    final document = await film();
    Future<void>? closed;
    debugEngineFrameOf = (codec) async {
      final frame = await codec.getNextFrame();
      closed ??= document.dispose();
      return frame;
    };
    addTearDown(() => debugEngineFrameOf = null);

    expect(await pixelsOf(document, 6), filmGifPixels(6));
    await closed;
  });
}
