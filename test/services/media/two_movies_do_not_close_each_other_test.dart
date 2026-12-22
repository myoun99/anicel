import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/native/qa_video_decoder.dart';

import '../../helpers/encoded_movie.dart';
import '../../helpers/os_video_codec.dart';
import '../../helpers/project_scratch_folder.dart';

/// 🚨★★★**EVERY MOVIE THAT IS OPEN STAYS OPEN.**
///
/// The media viewer plays a movie. The placement window scrubs one. A movie
/// kept as a reference decodes where the canvas stands, the playback warmer
/// fills the frames ahead of it, and export walks a whole cut. They used to
/// share ONE native document: the second open silently closed the first —
/// the import preview said so in a comment and treated it as a property to
/// live with — and the fix after that was a handle the decoder could put
/// BACK, at a measured ~111ms per switch.
///
/// ⛔A price per switch is not a price you pay once. Two of those callers
/// interleaving frame by frame paid it per frame, which is a stutter with
/// nothing on screen to explain it. The document is a native handle now, so
/// 「whose movie is loaded」 is not a question anything asks.
void main() {
  tearDown(QaVideoDecoder.instance.close);

  /// Two movies that LOOK DIFFERENT.
  ///
  /// 🚨★★★**THE FIRST DRAFT COPIED ONE FIXTURE TWICE AND MEASURED NOTHING.**
  /// With identical bytes, reading the wrong movie returns the right
  /// picture — so the mutation that removes the re-open passed every
  /// assertion. The whole question here is 「did I get MY movie back」, and
  /// it cannot be asked of two files that are the same movie.
  ///
  /// So they are encoded here, with the app's own encoder, in colours no
  /// comparison can confuse.
  Future<({String first, String second})?> twoMovies() async {
    final directory = Directory.systemTemp.createTempSync('qa_two');
    deleteAfterSessionEnds(directory);

    Future<String?> write(String name, int red, int blue) async {
      final path = '${directory.path}${Platform.pathSeparator}$name';
      return await writeEncodedMovie(
            path,
            frames: 8,
            picture: (frame, _) =>
                (red: red, green: (frame * 30) & 0xFF, blue: blue),
          )
          ? path
          : null;
    }

    return switch ((
      await write('red.mp4', 230, 20),
      await write('blue.mp4', 20, 230),
    )) {
      (final first?, final second?) => (first: first, second: second),
      _ => null,
    };
  }

  test('the instrument first: the two movies do NOT look alike', () async {
    // ★The premise every assertion below stands on, checked before them.
    // The first draft of this file copied one fixture twice, and every test
    // passed with the product code turned off — because reading the wrong
    // movie gave back the right picture.
    final decoder = osVideoDecoderOrSkip();
    if (decoder == null) {
      return;
    }
    final movies = await twoMovies();
    if (movies == null) {
      return;
    }
    final red = Uint8List.fromList(
      decoder.frameOf(decoder.openDocument(movies.first)!, 2)!,
    );
    final blue = Uint8List.fromList(
      decoder.frameOf(decoder.openDocument(movies.second)!, 2)!,
    );
    expect(
      red,
      isNot(orderedEquals(blue)),
      reason: 'if these are the same picture, nothing below is measuring '
          'anything',
    );
  });

  test('a second movie does not blind the first — both keep answering', () async {
    final decoder = osVideoDecoderOrSkip();
    if (decoder == null) {
      return;
    }
    final movies = await twoMovies();
    if (movies == null) {
      return; // no encoder here — the fixtures cannot be made
    }

    final viewer = decoder.openDocument(movies.first);
    expect(viewer, isNotNull, reason: decoder.lastError);
    expect(decoder.frameOf(viewer!, 0), isNotNull);

    // The placement window opens ITS movie — the exact act that used to
    // take the viewer's away.
    final preview = decoder.openDocument(movies.second);
    expect(preview, isNotNull, reason: decoder.lastError);
    expect(decoder.frameOf(preview!, 0), isNotNull);

    expect(
      decoder.frameOf(viewer, 1),
      isNotNull,
      reason: 'the viewer must still read its own movie after the window '
          'opened another',
    );
    // And back the other way, so the rule is not 「whoever was first」.
    expect(decoder.frameOf(preview, 1), isNotNull);
    expect(
      viewer.handle,
      isNot(preview.handle),
      reason: 'two documents, two handles — that IS the law',
    );
  });

  test('the same frame reads the same either side of a switch', () async {
    // ⚠️Not just 「non-null」: a document that had been put back on the wrong
    // frame, or read out of the OTHER movie, would pass the test above.
    final decoder = osVideoDecoderOrSkip();
    if (decoder == null) {
      return;
    }
    final movies = await twoMovies();
    if (movies == null) {
      return;
    }
    final viewer = decoder.openDocument(movies.first)!;
    final wanted = Uint8List.fromList(decoder.frameOf(viewer, 3)!);

    final preview = decoder.openDocument(movies.second)!;
    decoder.frameOf(preview, 7);

    expect(
      decoder.frameOf(viewer, 3),
      orderedEquals(wanted),
      reason: 'frame 3 of the viewer\'s movie is frame 3 whatever the '
          'placement window did in between',
    );
  });

  test('reading one movie, then the other, then back — each answers with '
      'ITS OWN picture every time', () async {
    // 🚨The interleave the app actually does now: the canvas stands on one
    // movie while the warmer fills another's frames. Alternating used to
    // mean a re-open per frame; what a test can still see is that neither
    // side ever answers with the other's picture.
    final decoder = osVideoDecoderOrSkip();
    if (decoder == null) {
      return;
    }
    final movies = await twoMovies();
    if (movies == null) {
      return;
    }
    final first = decoder.openDocument(movies.first)!;
    final second = decoder.openDocument(movies.second)!;
    final red = Uint8List.fromList(decoder.frameOf(first, 0)!);
    final blue = Uint8List.fromList(decoder.frameOf(second, 0)!);

    for (var round = 0; round < 3; round += 1) {
      expect(decoder.frameOf(first, 0), orderedEquals(red));
      expect(decoder.frameOf(second, 0), orderedEquals(blue));
    }
  });

  test('closing one document leaves the other reading', () async {
    // ⛔A bare close from one consumer took the other's movie with it. Each
    // handle is its own document now, so a dispose over here cannot be felt
    // over there.
    final decoder = osVideoDecoderOrSkip();
    if (decoder == null) {
      return;
    }
    final movies = await twoMovies();
    if (movies == null) {
      return;
    }
    final viewer = decoder.openDocument(movies.first)!;
    final preview = decoder.openDocument(movies.second)!;
    final wanted = Uint8List.fromList(decoder.frameOf(viewer, 1)!);

    // ⚠️The one closed is the SECOND, and the one that must go on reading is
    // the first: closing 「whichever document came first」 would be right for
    // half the pairs in the app and wrong for the other half, and a test
    // that disposes the first document cannot tell those apart.
    decoder.closeDocument(preview);

    expect(
      decoder.frameOf(viewer, 1),
      orderedEquals(wanted),
      reason: 'somebody else\'s dispose is not an event this document has',
    );
    expect(
      decoder.frameOf(preview, 0),
      isNull,
      reason: 'and the closed one IS closed — a handle nothing holds any '
          'more reads nothing',
    );
  });

  test('every movie asked for opens, past eight — and a close hands its '
      'place back', () async {
    // 🗣️유저 12-10 (a-session-opens-at-most-eight-movies-Q1 = 2, and its
    // note 「칸 늘리는게 근본해결」): no count of places refuses an open —
    // the session holds the movies of the cuts being looked at, so the
    // count is what they show. ↩️Eight places till then, and the ninth was
    // refused 「too many movies are open at once」: an import said it would
    // not open and a placed movie drew as blank paper.
    final decoder = osVideoDecoderOrSkip();
    if (decoder == null) {
      return;
    }
    final movies = await twoMovies();
    if (movies == null) {
      return;
    }
    final open = <QaVideoDocument>[];
    for (var i = 0; i < 8; i += 1) {
      final document = decoder.openDocument(movies.first);
      expect(document, isNotNull, reason: decoder.lastError);
      open.add(document!);
    }
    final ninth = decoder.openDocument(movies.second);
    expect(ninth, isNotNull, reason: 'the ninth: ${decoder.lastError}');
    open.add(ninth!);
    expect(
      {for (final document in open) document.handle},
      hasLength(9),
      reason: 'each its own place',
    );
    // ⚠️Its OWN movie: a ninth handed a place another movie still holds
    // would read that one's pictures, which a handle that is merely there
    // cannot tell.
    expect(
      decoder.frameOf(ninth, 0),
      isNot(orderedEquals(decoder.frameOf(open.first, 0)!)),
      reason: 'the ninth reads the movie it opened',
    );

    // A place let go is the first taken again, so there are only ever as
    // many as were open at once.
    final lent = open.removeAt(3);
    decoder.closeDocument(lent);
    final after = decoder.openDocument(movies.second);
    expect(after?.handle, lent.handle, reason: 'the closed place is taken');
    expect(decoder.frameOf(after!, 0), isNotNull);
  });
}
