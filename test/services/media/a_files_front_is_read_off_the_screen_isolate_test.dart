import 'dart:io';

import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/services/media/image_viewer_document.dart';
import 'package:anicel/src/services/media/media_byte_source.dart';
import 'package:anicel/src/services/media/media_facts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../helpers/foreign_wav.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_file_itself.dart';

/// 🗣️F-678 (검증/서피스 2026-12-12 — 유저 「임포트중인건지 모르겟음」): a
/// numbered run of TGAs Google Drive for desktop had not brought down froze
/// the import window about 12 s and the OS called the app not responding —
/// each picture's front was read on the screen's isolate, and a cloud
/// drive brings a file down INSIDE the read.
///
/// And the pool's line of a sound, whose decoder reads of the file as it
/// opens it: the user's app stood 0.56 s in one (2026-12-26, card a-sounds-
/// facts-are-read-on-the-screens-thread).
///
/// Every reader of a file's front reads it on a worker. A file asked
/// for on THIS isolate while one reads is the freeze come back:
/// `IOOverrides` reach this isolate alone, so a read on a worker never
/// meets [_refused], and the answer still being the file's says the worker
/// read the real one.
void main() {
  late Directory dir;
  late bool corpus;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('anicel-front-off-screen');
    corpus = debugWorkersRunHere;
    // The corpus runs every worker's job here; the road production takes
    // is the one under test.
    debugWorkersRunHere = false;
  });

  tearDown(() {
    debugWorkersRunHere = corpus;
    deleteTempQuietly(dir);
  });

  /// A 3×2 TGA — the file of the freeze, which no codec reads: its size is
  /// the front's to say.
  MediaFileBytes tga() {
    final file = File('${dir.path}${Platform.pathSeparator}A1.tga')
      ..writeAsBytesSync(
        img.encodeTga(img.Image(width: 3, height: 2, numChannels: 4)),
      );
    return MediaFileBytes(file.path);
  }

  /// A 5×4 PNG — a picture the codec reads, whose front is still read
  /// first, for whether it is a Photoshop document.
  MediaFileBytes png() {
    final file = File('${dir.path}${Platform.pathSeparator}A1.png')
      ..writeAsBytesSync(
        img.encodePng(img.Image(width: 5, height: 4, numChannels: 4)),
      );
    return MediaFileBytes(file.path);
  }

  /// [read] with every file asked for on this isolate refused.
  Future<T> offThisIsolate<T>(Future<T> Function() read) =>
      IOOverrides.runZoned(read, createFile: _refused);

  test('🚨the import window\'s rows: a run\'s picture asked its size alone '
      '(F-637)', () async {
    final source = tga();
    final size = await offThisIsolate(() => ImageViewerDocument.sizeOf(source));
    expect((size.width, size.height), (3, 2));
  });

  test('the import window\'s rows: a listed picture asked its size and how '
      'many pictures it holds', () async {
    final source = png();
    final facts = await offThisIsolate(
      () => ImageViewerDocument.factsOf(source),
    );
    expect((facts.size.width, facts.size.height, facts.pictures), (5, 4, 1));
  });

  test('the import window\'s preview: the picture a row shows, opened',
      () async {
    final source = png();
    final document = await offThisIsolate(
      () => ImageViewerDocument.open(source),
    );
    try {
      expect(document.pageCount, 1);
    } finally {
      await document.dispose();
    }
  });

  test('the media pool\'s lines: a sound asked its rate and its channels',
      () async {
    final file = File('${dir.path}${Platform.pathSeparator}S1.wav')
      ..writeAsBytesSync(
        foreignWav([
          ('fmt ', fmtChunk(channels: 2, rate: 44100)),
          ('data', List.filled(400, 0)),
        ]),
      );
    final held = await theFileItself(file.path);
    final facts = await offThisIsolate(
      () => readSoundFacts(file.path, (_) async => held),
    );
    expect(facts, (sampleRate: 44100, channels: 2));
  });
}

/// What a file asked for on this isolate is, while a file's front is read
/// ([main]'s note).
File _refused(String path) =>
    throw StateError('a file\'s front read on the screen\'s isolate: $path');
