import 'package:anicel/src/services/import/cel_picture.dart';
import 'package:anicel/src/services/import/image_frames.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/film_gif.dart';
import '../../helpers/watched_engine_frames.dart';

/// A picture file's frames are read as each is asked for, and none kept
/// (card an-animated-picture-is-unrolled-whole-as-it-comes-in): ↩️every door
/// had them all decoded into a list first — 300 frames of 960×540 took the
/// app from 1,342 to 3,087 MB.
void main() {
  final film = filmGif([0, 1, 2, 3, 4, 5]);

  Future<List<int>> pixelsAt(ImageFrames frames, int index) async {
    final (:picture, duration: _) = await frames.at(index);
    final pixels = await picture.straightRgba();
    picture.dispose();
    return pixels;
  }

  test('🎯opening reads the first alone, and each after it is read as it is '
      'asked for', () async {
    final watched = WatchedEngineFrames();
    final frames = await openImageFrames(film);
    addTearDown(frames.dispose);

    expect(frames.count, 6);
    expect(watched.decoded, 1);
    expect(await pixelsAt(frames, 0), filmGifPixels(0));
    expect(watched.decoded, 1, reason: 'the one it opened with');
    expect(await pixelsAt(frames, 1), filmGifPixels(1));
    expect(watched.decoded, 2);
    expect(await pixelsAt(frames, 4), filmGifPixels(4));
    expect(watched.decoded, 5, reason: 'past the third and the fourth');
    expect(watched.inHand, 0);
    expect(watched.mostInHand, 1);
  });

  test('one before the last asked for is read from the first again', () async {
    final watched = WatchedEngineFrames();
    final frames = await openImageFrames(film);
    addTearDown(frames.dispose);

    expect(await pixelsAt(frames, 3), filmGifPixels(3));
    expect(watched.decoded, 4);
    expect(await pixelsAt(frames, 1), filmGifPixels(1));
    expect(watched.decoded, 6);
    expect(await pixelsAt(frames, 1), filmGifPixels(1));
    expect(await pixelsAt(frames, 0), filmGifPixels(0));
    expect(watched.inHand, 0);
  });

  test('🚨asked for together, each is the one asked for', () async {
    final watched = WatchedEngineFrames();
    final frames = await openImageFrames(film);
    addTearDown(frames.dispose);

    expect(
      await Future.wait([
        for (var index = 0; index < 6; index += 1) pixelsAt(frames, index),
      ]),
      [for (var n = 0; n < 6; n += 1) filmGifPixels(n)],
    );
    expect(watched.decoded, 6, reason: 'none of them twice');
  });

  test('how long each is up comes with it', () async {
    final frames = await openImageFrames(
      filmGif([0, 1, 2], longUp: (index) => Duration(milliseconds: 40 + index * 30)),
    );
    addTearDown(frames.dispose);

    final longs = <int>[];
    for (var index = 0; index < 3; index += 1) {
      final (:picture, :duration) = await frames.at(index);
      picture.dispose();
      longs.add(duration.inMilliseconds);
    }
    expect(longs, [40, 70, 100]);
  });

  test('let go of before anything is asked of it, it leaves no picture',
      () async {
    final watched = WatchedEngineFrames();
    (await openImageFrames(film)).dispose();

    expect(watched.decoded, 1);
    expect(watched.inHand, 0);
  });

  group('a frame the codec refuses', () {
    test('🎯is the app\'s to read, and so is every one after it', () async {
      final watched = WatchedEngineFrames(refusedFrom: 3);
      final frames = await openImageFrames(film);
      addTearDown(frames.dispose);

      for (var n = 0; n < 6; n += 1) {
        final (:picture, :duration) = await frames.at(n);
        expect(picture, n < 3 ? isA<EnginePicture>() : isA<PixelsPicture>());
        expect(await picture.straightRgba(), filmGifPixels(n));
        expect(duration, const Duration(milliseconds: 100));
        picture.dispose();
      }
      expect(watched.decoded, 3);
      expect(watched.inHand, 0);
      expect(
        (await frames.at(5)).picture,
        same((await frames.at(5)).picture),
        reason: 'the app read its file once',
      );
    });

    test('as its file opens has the whole file read by the app', () async {
      WatchedEngineFrames(refusedFrom: 0);
      final frames = await openImageFrames(film);
      addTearDown(frames.dispose);

      expect(frames.count, 6);
      expect(await pixelsAt(frames, 5), filmGifPixels(5));
    });

    test('🚨and the app reads none of either is refused — a file that breaks '
        'off gives no fewer frames than it said, unsaid', () async {
      final frames = await openImageFrames(filmGifBrokenOff([0, 1, 2]));
      addTearDown(frames.dispose);

      expect(frames.count, 3, reason: 'premise: what the file says');
      expect(await pixelsAt(frames, 1), filmGifPixels(1));
      await expectLater(frames.at(2), throwsFormatException);
    });
  });
}
