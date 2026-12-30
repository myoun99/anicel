import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/kept_span.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/movie_clock.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/native/qa_audio_resampler.dart' show resampleAudio;
import 'package:anicel/src/services/audio/wav16_header.dart';
import 'package:anicel/src/services/import/media_import_planner.dart'
    show ImportDestination;
import 'package:anicel/src/services/media/animated_png_writer.dart'
    show animatedPngPressesAtOnce;
import 'package:anicel/src/services/pdf/pdf_render_service.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/import/import_file_settings.dart'
    show MovieParts;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/decode_audio_file.dart';
import '../../helpers/encoded_movie.dart';
import '../../helpers/every_frame_of.dart';
import '../../helpers/fake_pdf_document.dart';
import '../../helpers/film_gif.dart';
import '../../helpers/native_call_watch.dart';
import '../../helpers/os_video_codec.dart';
import '../../helpers/staged_carry.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/watched_engine_frames.dart';

/// 🗣️유저 2026-09-11: 「자를때 원본 전체만 안들어가고 자른것만 안으로
/// 들어가도록」 — answered 2026-09-23: Q1 「잘라낸 동영상으로 다시 인코딩」,
/// Q2 「조각을 가리킨다 — 원본 경로는 출처로만 남긴다」, and 「비디오든
/// 이미지든 오디오든 관계없이 법 하나로」.
///
/// One law, every kind: the kept span becomes a PIECE of its own, the pool
/// names the piece, and the original is only where it came from. What
/// differs by kind is how it is cut — and each pin here asks the piece for
/// exactly what was kept, no more and no less.
void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('anicel-pieces');
  });

  tearDown(() {
    PdfRenderService.debugResetForTests();
    deleteTempQuietly(tempDir);
  });

  EditorSessionManager session() {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    return s;
  }

  String inTemp(String name) => '${tempDir.path}${Platform.pathSeparator}$name';

  /// Three frames, one pixel each, black · white · black.
  Future<String> writeGif(String name) async {
    // [lzw] is the pixel's LZW code: 0x44 for palette 0, 0x4C for 1.
    List<int> frame(int lzw) => [
      0x21, 0xF9, 0x04, 0x00, 0x0A, 0x00, 0x00, 0x00, // graphic control
      0x2C, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, // image
      0x02, 0x02, lzw, 0x01, 0x00, // its one pixel
    ];
    final path = inTemp(name);
    await File(path).writeAsBytes([
      ...'GIF89a'.codeUnits,
      0x01, 0x00, 0x01, 0x00, 0x80, 0x00, 0x00, // 1×1, two colours
      0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF,
      ...frame(0x44), ...frame(0x4C), ...frame(0x44),
      0x3B,
    ]);
    return path;
  }

  /// The first pixel of every frame [png] holds, and how long each shows.
  Future<List<(int, Duration)>> framesOf(Uint8List png) async {
    final codec = await ui.instantiateImageCodec(png);
    final frames = <(int, Duration)>[];
    for (var i = 0; i < codec.frameCount; i += 1) {
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      frames.add((data!.getUint8(0), frame.duration));
      frame.image.dispose();
    }
    codec.dispose();
    return frames;
  }

  testWidgets("🗣️decoder-reads-skip-the-percent: a GIF's cut tells how far "
      'it has read the file (F-608-Q2), then how far its frames are pressed, '
      'up to the whole', (tester) async {
    final s = session();
    final gif = await tester.runAsync(() => writeGif('read.gif'));
    final heard = <double>[];

    await tester.runAsync(
      () => s.trimmedPieces.cut(
        gif!,
        MediaAssetKind.image,
        inFrame: 1,
        onProgress: heard.add,
      ),
    );

    // Two frames in a palette: each looked through, then each pressed.
    final read = heard.where((fraction) => fraction <= 0.1).toList();
    expect(read.last, 0.1, reason: 'the whole file read');
    expect(heard.sublist(read.length), [
      for (final step in [1, 2, 3, 4]) closeTo(0.1 + 0.9 * step / 4, 1e-9),
    ]);
  });

  testWidgets('🚨its frames are read a turn at a time and let go of — none '
      'past the span\'s end, and no more in hand than are pressed at once '
      '(card an-animated-picture-is-unrolled-whole-as-it-comes-in)', (
    tester,
  ) async {
    final s = session();
    final path = inTemp('film.gif');
    await tester.runAsync(
      () => File(path).writeAsBytes(
        filmGif([for (var n = 0; n < 12; n += 1) n]),
      ),
    );
    final watched = WatchedEngineFrames();

    final cut = await tester.runAsync(
      () => s.trimmedPieces.cut(
        path,
        MediaAssetKind.image,
        inFrame: 3,
        outFrame: 7,
      ),
    );

    expect(cut?.frames, 5);
    expect(watched.decoded, 16, reason: 'eight for a palette, eight to press');
    expect(watched.mostInHand, lessThanOrEqualTo(animatedPngPressesAtOnce));
    expect(watched.inHand, 0);
    final back = (await tester.runAsync(
      () => everyFrameOf(File(cut!.path).readAsBytesSync()),
    ))!;
    for (final (index, (:picture, :duration)) in back.indexed) {
      expect(
        await tester.runAsync(picture.straightRgba),
        filmGifPixels(3 + index),
      );
      expect(duration, const Duration(milliseconds: 100));
      picture.dispose();
    }
    expect(back, hasLength(5));
  });

  testWidgets('🎯a trimmed GIF is carried as an APNG of only the frames it '
      'keeps — the pool names the piece, the original only where it came '
      'from', (tester) async {
    final s = session();
    final gif = await tester.runAsync(() => writeGif('walk.gif'));

    final cut = await tester.runAsync(
      () => s.trimmedPieces.cut(gif!, MediaAssetKind.image, inFrame: 1),
    );

    expect(cut?.frames, 2, reason: 'the second and third frames');
    final piece = cut!.path;
    expect(mediaFileName(piece), 'walk_2-3.png');
    expect(
      piece.startsWith(s.mediaStagingStore.directoryPath),
      isTrue,
      reason: 'its address is in the room only this app writes to',
    );
    final frames = await tester.runAsync(
      () => framesOf(File(piece).readAsBytesSync()),
    );
    expect(
      frames,
      [(0xFF, const Duration(milliseconds: 100)), (0x00, const Duration(milliseconds: 100))],
      reason: 'white then black — the second and third, and nothing else',
    );

    await tester.runAsync(() async {
      final landed = await s.importDoors.importImageFile(
        path: piece,
        destination: ImportDestination.activeCutLayer,
        copyIntoProject: true,
        sourcePath: gif,
      );
      expect(landed, isTrue);
      s.trimmedPieces.secure(piece);
    });

    final project = s.repository.requireProject();
    final asset = project.mediaAssetByPath(normalizedMediaPath(piece))!;
    expect(asset.carried, isTrue);
    expect(asset.sourcePath, gif, reason: 'Q2: 원본 경로는 출처로만');
    expect(
      project.mediaAssetByPath(normalizedMediaPath(gif!)),
      isNull,
      reason: 'the original is not what the project carries',
    );
    expect(
      File(piece).existsSync(),
      isFalse,
      reason: 'the file the door read is gone — the staged copy is the only '
          'one (「사본 남으면 진짜 용서안할게」)',
    );
    expect(stagedCopyIn(s, piece), isNotNull);
    await tester.pumpAndSettle();
  });

  testWidgets('🎯a trimmed PDF is carried as a PDF of the kept pages, cut by '
      'the renderer from the original', (tester) async {
    final pdf = FakePdfDocument(pageSizes: List.filled(5, const ui.Size(8, 8)));
    PdfRenderService.debugOpenerOverride = (_) async => pdf;
    final asked = <(String, int, int)>[];
    PdfRenderService.debugPageSpanOverride = (source, first, count) async {
      asked.add((source.wholeFilePath!, first, count));
      return Uint8List.fromList('%PDF-kept'.codeUnits);
    };
    final s = session();
    final source = inTemp('conte.pdf');
    await tester.runAsync(() => File(source).writeAsBytes(const [0x25, 0x50]));

    final cut = await tester.runAsync(
      () => s.trimmedPieces.cut(
        source,
        MediaAssetKind.pdf,
        inFrame: 1,
        outFrame: 3,
      ),
    );

    expect(asked, [(source, 1, 3)], reason: 'pages 2 to 4, from the original');
    expect(cut?.frames, 3);
    final piece = cut!.path;
    expect(mediaFileName(piece), 'conte_2-4.pdf');
    expect(File(piece).readAsStringSync(), '%PDF-kept');
    await tester.pumpAndSettle();
  });

  testWidgets('🚨a piece taken out of the pool keeps its name while an undo '
      'can bring it back — the same span cut again is another piece',
      (tester) async {
    final s = session();
    final gif = await tester.runAsync(() => writeGif('walk.gif'));
    Future<String> cutAndCarry() async {
      final piece = (await tester.runAsync(
        () => s.trimmedPieces.cut(gif!, MediaAssetKind.image, inFrame: 1),
      ))!.path;
      await tester.runAsync(() async {
        final landed = await s.importDoors.importImageFile(
          path: piece,
          destination: ImportDestination.activeCutLayer,
          copyIntoProject: true,
          sourcePath: gif,
        );
        expect(landed, isTrue);
        s.trimmedPieces.secure(piece);
      });
      return piece;
    }

    final first = await cutAndCarry();
    expect(
      File(first).existsSync(),
      isFalse,
      reason: 'the premise: only its staged copy holds it now',
    );
    expect(s.mediaPool.removeMediaAsset(normalizedMediaPath(first)), isTrue);

    final again = await cutAndCarry();

    expect(
      mediaFileName(again),
      isNot(mediaFileName(first)),
      reason:
          'the pool had forgotten it and its file was let go of — only the '
          'room still says the name is taken',
    );
    await tester.pumpAndSettle();
  });

  testWidgets('🚨a piece whose import did not land leaves nothing behind',
      (tester) async {
    final s = session();
    final gif = await tester.runAsync(() => writeGif('walk.gif'));
    final piece = (await tester.runAsync(
      () => s.trimmedPieces.cut(gif!, MediaAssetKind.image, outFrame: 0),
    ))!.path;

    s.trimmedPieces.discard(piece);

    expect(File(piece).existsSync(), isFalse);
    expect(s.mediaStagingStore.holdsAnyCopyOf(piece), isFalse);
    await tester.pumpAndSettle();
  });

  testWidgets('🚨a piece whose bytes nothing holds is not let go of — '
      'staging skips a file it cannot open, and letting the piece go then '
      'would lose the only copy of its bytes', (tester) async {
    final s = session();
    final gif = await tester.runAsync(() => writeGif('walk.gif'));
    final piece = (await tester.runAsync(
      () => s.trimmedPieces.cut(gif!, MediaAssetKind.image, outFrame: 0),
    ))!.path;
    expect(
      s.mediaStagingStore.holdsAnyCopyOf(piece),
      isFalse,
      reason: 'the premise',
    );

    s.trimmedPieces.secure(piece);

    expect(File(piece).existsSync(), isTrue);
    await tester.pumpAndSettle();
  });

  group('with the engine', () {

    /// A stereo ramp, one sample a step, [seconds] long at 48kHz.
    String writeWav(String name, int seconds) {
      const rate = 48000;
      final samples = Int16List(rate * seconds * 2);
      for (var i = 0; i < samples.length; i += 1) {
        samples[i] = (i % 60000) - 30000;
      }
      final data = samples.buffer.asUint8List();
      final path = inTemp(name);
      File(path).writeAsBytesSync([
        ...wav16HeaderBytes(dataBytes: data.length, sampleRate: rate, channels: 2),
        ...data,
      ]);
      return path;
    }

    testWidgets('🎯a trimmed sound is carried as a WAV of exactly the '
        'samples its frames play', (tester) async {
      final s = session();
      final source = writeWav('line.wav', 2);
      final rate = s.projectSettings.projectFrameRate;

      final cut = await tester.runAsync(
        () => s.trimmedPieces.cut(
          source,
          MediaAssetKind.audio,
          inFrame: 6,
          outFrame: 17,
        ),
      );

      expect(cut?.frames, 12);
      final piece = cut!.path;
      expect(mediaFileName(piece), 'line_7-18.wav');
      final kept = decodeAudioFile(piece)!;
      final all = decodeAudioFile(source)!;
      final from = rate.frameToSample(6, 48000) * 2;
      final to = rate.frameToSample(18, 48000) * 2;
      expect(kept.sampleRate, 48000);
      expect(kept.channels, 2);
      expect(kept.samples.length, to - from, reason: 'frames 7..18, no more');
      expect(kept.samples.first, all.samples[from]);
      expect(kept.samples.last, all.samples[to - 1]);
      await tester.pumpAndSettle();
    });

    // 🗣️유저 11-24 (decoder-reads-skip-the-percent-Q3 「풀어 낸 프레임 ÷ 풀
    // 프레임」): a sound's cut decodes up to the span's end and no further,
    // so it tells the frames decoded of the frames to decode.
    testWidgets("🗣️a sound's cut tells the frames it has decoded of those "
        'to decode — the ones before the span too — up to the whole',
        (tester) async {
      final s = session();
      final source = writeWav('long.wav', 10);
      final heard = <double>[];

      final cut = await tester.runAsync(
        () => s.trimmedPieces.cut(
          source,
          MediaAssetKind.audio,
          inFrame: 120,
          outFrame: 149,
          onProgress: heard.add,
        ),
      );

      expect(cut, isNotNull);
      expect(heard.length, greaterThan(1), reason: 'told along the way');
      expect(heard.first, lessThan(0.9), reason: 'from before the span');
      for (var i = 1; i < heard.length; i += 1) {
        expect(heard[i], greaterThanOrEqualTo(heard[i - 1]), reason: '$heard');
      }
      expect(heard.last, 1);
      await tester.pumpAndSettle();
    });

    testWidgets('🚨a sound is cut in its OWN time — at 1001/1000 project frame '
        'f plays source time f / rate × 1001/1000, and the piece starts there '
        '(cut from the conform instead, it would be sped twice)', (
      tester,
    ) async {
      final s = EditorSessionManager(
        initialProject: createDefaultProject().copyWith(
          audioSpeedNumerator: 1001,
          audioSpeedDenominator: 1000,
        ),
      );
      addTearDown(s.dispose);
      final source = writeWav('line.wav', 2);
      final rate = s.projectSettings.projectFrameRate;

      final cut = await tester.runAsync(
        () => s.trimmedPieces.cut(
          source,
          MediaAssetKind.audio,
          inFrame: 24,
          outFrame: 35,
        ),
      );

      final kept = decodeAudioFile(cut!.path)!;
      final all = decodeAudioFile(source)!;
      // 24 project frames are 1.001 seconds of source: 48048 samples.
      int sampleAt(int frame) =>
          frame * rate.denominator * 1001 * 48000 ~/ (rate.numerator * 1000);
      expect(sampleAt(24), 48048, reason: 'the premise: a whole sample');
      expect(
        kept.samples.first,
        all.samples[sampleAt(24) * 2],
        reason: 'one second of project time is 1.001 seconds of source',
      );
      expect(kept.samples.length, (sampleAt(36) - sampleAt(24)) * 2);
      await tester.pumpAndSettle();
    });

    testWidgets('🚨a frame that starts between two samples starts where the '
        'MIXER starts it — rounded up, never a sample of the frame before '
        '(29.97: frame 1 begins at sample 1601.6)', (tester) async {
      const rate = ProjectFrameRate.ntsc(30);
      final s = EditorSessionManager(
        initialProject: createDefaultProject().copyWith(frameRate: rate),
      );
      addTearDown(s.dispose);
      final source = writeWav('line.wav', 1);

      final cut = await tester.runAsync(
        () => s.trimmedPieces.cut(
          source,
          MediaAssetKind.audio,
          inFrame: 1,
          outFrame: 3,
        ),
      );

      final kept = decodeAudioFile(cut!.path)!;
      final all = decodeAudioFile(source)!;
      expect(rate.frameToSample(1, 48000), 1602, reason: 'the premise');
      expect(
        kept.samples.first,
        all.samples[1602 * 2],
        reason: 'sample 1601 is still frame 0 — the mixer starts frame 1 at '
            '1602, and so does its piece',
      );
      expect(
        kept.samples.length,
        (rate.frameToSample(4, 48000) - 1602) * 2,
        reason: 'up to where the mixer starts frame 4',
      );
      await tester.pumpAndSettle();
    });

    testWidgets('🚨a sound that ends inside its last frame is carried as EVERY '
        'frame of the span — silence past its end — and the door keeps all of '
        'them', (tester) async {
      final s = session();
      final rate = s.projectSettings.projectFrameRate;
      // 53950 samples: 26.98 frames of sound at 24fps. Its last bucket ends
      // at 338 × 160 = 54080, past frame 27's end, and counts no frame.
      const rateHz = 48000;
      const long = 53950;
      final samples = Int16List(long * 2);
      for (var i = 0; i < samples.length; i += 1) {
        samples[i] = 5000;
      }
      final data = samples.buffer.asUint8List();
      final source = inTemp('tail.wav');
      File(source).writeAsBytesSync([
        ...wav16HeaderBytes(
          dataBytes: data.length,
          sampleRate: rateHz,
          channels: 2,
        ),
        ...data,
      ]);
      final peaks = await tester.runAsync(
        () => s.audioConformStore.ensurePeaksFor(normalizedMediaPath(source)),
      );
      expect(
        peaks!.durationFrames(rate),
        27,
        reason: 'the window counts the frames the samples reach, and no more',
      );
      final counted = peaks.durationFrames(rate);

      final cut = await tester.runAsync(
        () => s.trimmedPieces.cut(source, MediaAssetKind.audio, inFrame: 20),
      );

      expect(cut?.frames, counted - 20, reason: 'to the last frame it counts');
      final kept = decodeAudioFile(cut!.path)!;
      expect(
        kept.samples.length,
        (rate.frameToSample(counted, rateHz) -
                rate.frameToSample(20, rateHz)) *
            2,
        reason: 'every frame of the span, whole',
      );
      expect(kept.samples.last, 0.0, reason: 'silence past the sound\'s end');

      final start = s.activeCutGlobalStartFrame;
      await tester.runAsync(
        () => s.importDoors.importSoundFile(
          path: cut.path,
          copyIntoProject: true,
          outFrame: cut.frames - 1,
          sourcePath: source,
        ),
      );
      expect(
        s.activeTrack.seLayers.first.timeline[start]?.length,
        cut.frames,
        reason: 'the block is the span the window showed',
      );
      await tester.pumpAndSettle();
    });

    /// A watch over the engine calls of [test] — made on this isolate, where
    /// one that never returns stops every timer and held a CI shard to its
    /// 25-minute end (board `the-trimmed-movie-test-can-hang-on-windows-ci`).
    Future<NativeCallWatch> watched(WidgetTester tester, String test) async {
      final watch = (await tester.runAsync(() => NativeCallWatch.start(test)))!;
      addTearDown(watch.stop);
      return watch;
    }

    /// How far apart two neighbouring frames' reds are in [writeMovie] —
    /// and therefore how far a piece frame may drift and still be THAT
    /// frame rather than its neighbour (see [cutsWhatTheProjectShows]).
    const redStep = 30;

    /// Eight movie frames at [fps], each its own flat red, over a sound —
    /// the size and sound the other encoder fixtures use (the OS encoder
    /// turns tiny frames away). False where this run has no encoder.
    Future<bool> writeMovie(
      WidgetTester tester,
      String path,
      ({int numerator, int denominator}) fps,
    ) async =>
        await tester.runAsync(
          () => writeEncodedMovie(
            path,
            frames: 8,
            fps: fps,
            picture: (frame, _) =>
                (red: 20 + frame * redStep, green: 0, blue: 0),
            sound: (sample) => (sample * 37) % 20000 - 10000,
          ),
        ) ??
        false;

    /// Cuts IN 3 .. OUT 8 of such a movie in a project whose sounds play at
    /// [speed], holds the piece against what the project showed — the span
    /// and the frames the movie's own clock gives, at [pace] frames a
    /// second — and answers how many frames it kept; null when this run
    /// has no encoder to cut with, or no decoder to read it back. With a
    /// [pull] the piece is rewritten at the project's speed, its span
    /// counted on the clock that pull reads it on (F-588).
    Future<int?> cutsWhatTheProjectShows(
      WidgetTester tester, {
      required ({int numerator, int denominator}) fps,
      required ({int numerator, int denominator}) speed,
      required double pace,
      ({int numerator, int denominator}) pull = noPull,
    }) async {
      final watch = await watched(tester, 'a trimmed movie at $pace');
      final s = EditorSessionManager(
        initialProject: createDefaultProject().copyWith(
          audioSpeedNumerator: speed.numerator,
          audioSpeedDenominator: speed.denominator,
        ),
      );
      addTearDown(s.dispose);
      final rate = s.projectSettings.projectFrameRate;
      final source = inTemp('take3.mp4');
      watch.step('asking for the encoder and writing the take');
      if (!await writeMovie(tester, source, fps)) {
        return null;
      }

      watch.step('cutting the piece');
      final kept = await tester.runAsync(
        () => s.trimmedPieces.cut(
          source,
          MediaAssetKind.video,
          inFrame: 3,
          outFrame: 8,
          pull: pull,
        ),
      );

      final decoder = osVideoDecoderOrSkip();
      if (decoder == null) {
        return null;
      }
      watch.step('opening the take');
      final original = decoder.openDocument(source)!;
      final clock = movieClockFor(
        projectRate: rate,
        audioSpeed: pullsTogether(speed, pull),
        movie: original.info,
      );
      final span = KeptSpan(
        length: clock.projectFramesCovering(original.info.frameCount),
        inFrame: 3,
        outFrame: 8,
      );
      expect(kept?.frames, span.count, reason: 'what the placement keeps');
      watch.step('opening the piece');
      final cut = decoder.openDocument(kept!.path)!;
      try {
        expect(cut.info.frameCount, span.count);
        expect(
          cut.info.fpsNumerator / cut.info.fpsDenominator,
          closeTo(pace, 1e-3),
          reason: 'at the project\'s rate in the movie\'s own time — frame n '
              'is frame n',
        );
        for (var n = 0; n < span.count; n += 1) {
          final at = span.first + n;
          final movieFrame = clock.movieFrameAt(at);
          watch.step('reading frame $movieFrame of the take');
          final shown = decoder.frameOf(original, movieFrame)!;
          watch.step('reading frame $n of the piece');
          final piece = decoder.frameOf(cut, n)!;
          // ⚠️The question is WHICH frame, so the bound is half the step
          // between neighbouring reds: nearer than that is this frame and
          // no other. A neighbour would sit ~30 away.
          // 🪦The Apple engine landed a flat red 13 away here and it was
          // read as that encoder's noise (2026-09-24, first run on a Mac).
          // It was the writer's colour matrix — a loss that grows with the
          // red, 17 at red 200 — and it is pinned where it lives, by the
          // colour test below. The reds go into the reason so a failure
          // says which it is.
          expect(
            (piece[0] - shown[0]).abs(),
            lessThan(redStep ~/ 2),
            reason: 'piece frame $n is what project frame $at showed — '
                'red ${piece[0]} in the piece, ${shown[0]} in the take, '
                '${20 + movieFrame * redStep} written',
          );
        }
      } finally {
        watch.step('closing the take and the piece');
        decoder.closeDocument(original);
        decoder.closeDocument(cut);
      }
      watch.step('settling');
      await tester.pumpAndSettle();
      return span.count;
    }

    /// How far a flat red may move through ONE encode and one decode.
    ///
    /// ⚠️Measured, not chosen: Media Foundation brings every red of
    /// [writeMovie] back within 3 (2026-09-24). A writer and reader that
    /// disagree about the YCbCr matrix lose a share of the red instead —
    /// BT.709 in and BT.601 out keeps 0.9136 of it, 17 short at red 200 —
    /// and this bound is what tells that loss from a codec's noise.
    const colourSlack = 8;

    testWidgets('🚨a frame the app writes comes back the colour it was '
        'written — one encode and one decode, on every engine', (
      tester,
    ) async {
      final watch = await watched(tester, 'a frame comes back its colour');
      final source = inTemp('colours.mp4');
      watch.step('asking for the encoder and writing the take');
      if (!await writeMovie(tester, source, (numerator: 12, denominator: 1))) {
        return;
      }
      final decoder = osVideoDecoderOrSkip();
      if (decoder == null) {
        return;
      }
      watch.step('opening the take');
      final movie = decoder.openDocument(source)!;
      try {
        for (var frame = 0; frame < 8; frame += 1) {
          final written = 20 + frame * redStep;
          watch.step('reading frame $frame');
          final red = decoder.frameOf(movie, frame)![0];
          expect(
            (red - written).abs(),
            lessThan(colourSlack),
            reason: 'frame $frame was written red $written and came back '
                '$red — a loss that grows with the red is the writer and '
                'the reader using two matrices',
          );
        }
      } finally {
        watch.step('closing the take');
        decoder.closeDocument(movie);
      }
      watch.step('settling');
      await tester.pumpAndSettle();
    });

    testWidgets('🎯a trimmed movie is carried as an MP4 of the frames the '
        'project shows, one per project frame', (tester) async {
      final kept = await cutsWhatTheProjectShows(
        tester,
        fps: (numerator: 12, denominator: 1),
        speed: (numerator: 1, denominator: 1),
        pace: 24,
      );
      if (kept != null) {
        expect(kept, 6, reason: 'project frames 4..9 of a 12fps take');
      }
    });

    testWidgets('🚨with the 1001/1000 pull on, a 23.976 take in a 24 project '
        'is cut FRAME FOR FRAME — the piece runs at 24000/1001, and its span '
        'is the pulled clock\'s, not the wall clock\'s', (tester) async {
      final kept = await cutsWhatTheProjectShows(
        tester,
        fps: (numerator: 24000, denominator: 1001),
        speed: (numerator: 1001, denominator: 1000),
        pace: 24000 / 1001,
      );
      if (kept != null) {
        expect(
          kept,
          5,
          reason: 'its eight frames ARE project frames 0..7 (MovieClock: 「a '
              '23.976→24 change keeps every frame where it was」), so OUT 8 '
              'stops at 7 — without the pull they would cover nine, and each '
              'project frame would show the take\'s frame before',
        );
      }
    });

    // 🗣️F-588 (유저 2026-11-14: 「이 영상만」 — the movie carried in is
    // rewritten at the project's speed; the project keeps its own).
    group('a movie fitted to the project', () {
      const fitted = (numerator: 1001, denominator: 1000);
      const ntsc = (numerator: 24000, denominator: 1001);

      testWidgets('🎯a 23.976 take in a 24 project is rewritten FRAME FOR '
          'FRAME at 24 — its span counted on the clock its pull reads it on', (
        tester,
      ) async {
        final kept = await cutsWhatTheProjectShows(
          tester,
          fps: ntsc,
          speed: noPull,
          pull: fitted,
          pace: 24,
        );
        if (kept != null) {
          expect(
            kept,
            5,
            reason: 'its eight frames are the piece\'s frames 0..7, so OUT 8 '
                'stops at 7 — unfitted they would cover nine, and each '
                'project frame would show the take\'s frame before',
          );
        }
      });

      testWidgets('🎯its sound is pulled with its pictures — a sound that '
          'starts with the take\'s frame 484 starts with the piece\'s frame '
          '4, IN 480 (unpulled, 20 ms later)', (tester) async {
        final watch = await watched(tester, 'a fitted movie\'s sound');
        final s = session();
        final source = inTemp('long.mp4');
        const rate = 44100;
        const take = ProjectFrameRate.ntsc(24);
        final starts = take.frameToSample(484, rate);
        watch.step('asking for the encoder and writing the take');
        final written = await tester.runAsync(
          () => writeEncodedMovie(
              source,
              frames: 496,
              fps: ntsc,
              sampleRate: rate,
              sound: (sample) => sample < starts
                  ? 0
                  : (12000 * math.sin(2 * math.pi * 1000 * sample / rate))
                        .round(),
          ),
        );
        if (written != true) {
          return;
        }

        watch.step('cutting the piece');
        final cut = await tester.runAsync(
          () => s.trimmedPieces.cut(
            source,
            MediaAssetKind.video,
            inFrame: 480,
            outFrame: 487,
            pull: fitted,
          ),
        );

        expect(cut?.frames, 8);
        final heard = decodeAudioFile(cut!.path)!;
        expect(heard.sampleRate, rate);
        final onset = ProjectFrameRate.fps24.frameToSample(4, rate);
        var first = -1;
        for (var at = 0; at < heard.samples.length; at += heard.channels) {
          if (heard.samples[at].abs() > 0.2) {
            first = at ~/ heard.channels;
            break;
          }
        }
        expect(
          (first - onset).abs(),
          lessThan(300),
          reason: 'the sound begins at sample $first of the piece, its frame '
              '4 at $onset — read on the wall clock and not pulled, the '
              'piece would start at the take\'s sample '
              '${ProjectFrameRate.fps24.frameToSample(480, rate)} and the '
              'sound at the piece\'s '
              '${starts - ProjectFrameRate.fps24.frameToSample(480, rate)}',
        );
        watch.step('settling');
        await tester.pumpAndSettle();
      });

      testWidgets('🚨a sound\'s piece lasts what its pull leaves of it — '
          '12.5125 s of sound covers 300 frames of 24, not 301', (
        tester,
      ) async {
        final s = session();
        // 300 frames of 23.976 at 48 kHz.
        final samples = Int16List(600600 * 2);
        final data = samples.buffer.asUint8List();
        final source = inTemp('take.wav');
        File(source).writeAsBytesSync([
          ...wav16HeaderBytes(
            dataBytes: data.length,
            sampleRate: 48000,
            channels: 2,
          ),
          ...data,
        ]);

        final cut = await tester.runAsync(
          () => s.trimmedPieces.cut(
            source,
            MediaAssetKind.audio,
            pull: fitted,
          ),
        );

        expect(cut?.frames, 300, reason: 'unpulled, 300.3 frames make 301');
        await tester.pumpAndSettle();
      });

      testWidgets('🎯its sound alone is the take\'s sound played 0.1% faster '
          '— sample for sample the resampler\'s, and silence after', (
        tester,
      ) async {
        final watch = await watched(tester, 'a fitted movie\'s sound alone');
        final s = session();
        final source = inTemp('take.mp4');
        watch.step('asking for the encoder and writing the take');
        if (!await writeMovie(tester, source, ntsc)) {
          return;
        }

        watch.step('cutting its sound');
        final cut = await tester.runAsync(
          () => s.trimmedPieces.cut(
            source,
            MediaAssetKind.video,
            parts: MovieParts.sound,
            pull: fitted,
          ),
        );

        final kept = decodeAudioFile(cut!.path)!;
        final all = decodeAudioFile(source)!;
        final pulled = resampleAudio(
          samples: all.samples,
          channels: all.channels,
          inputRate: all.sampleRate * fitted.numerator,
          outputRate: all.sampleRate * fitted.denominator,
        );
        expect(
          pulled.length,
          lessThan(all.samples.length),
          reason: 'the premise: played faster, it lasts less',
        );
        var furthest = 0.0;
        for (var i = 0; i < pulled.length; i += 1) {
          final apart = (kept.samples[i] - pulled[i]).abs();
          furthest = apart > furthest ? apart : furthest;
        }
        expect(
          furthest,
          lessThanOrEqualTo(1 / 32768),
          reason: 'unpulled, the sound runs 0.1% behind — seven samples by '
              'the take\'s seventh frame',
        );
        expect(
          kept.samples.skip(pulled.length).every((sample) => sample == 0),
          isTrue,
        );
        watch.step('settling');
        await tester.pumpAndSettle();
      });
    });

    // 🗣️I-171-Q1 (유저 2026-11-14: 「그 부분만 새 파일로 품는다」 — 「소리만 =
    // WAV 로 떼어, 그림만 = 소리를 뺀 MP4, 자른 영상을 품는 길과 같은 코드」).
    group('a movie\'s part is a piece of its own', () {
      testWidgets('🎯its sound alone is a sound\'s piece — a WAV of the '
          'sound its frames play, whole when nothing is trimmed', (
        tester,
      ) async {
        final watch = await watched(tester, 'a movie\'s sound alone');
        final s = session();
        final source = inTemp('take.mp4');
        watch.step('asking for the encoder and writing the take');
        if (!await writeMovie(tester, source, (numerator: 12, denominator: 1))) {
          return;
        }

        watch.step('cutting its sound');
        final cut = await tester.runAsync(
          () => s.trimmedPieces.cut(
            source,
            MediaAssetKind.video,
            parts: MovieParts.sound,
          ),
        );

        expect(cut?.kind, MediaAssetKind.audio, reason: 'placed as a sound');
        final piece = cut!.path;
        expect(mediaFileName(piece), 'take_1-${cut.frames}.wav');
        final kept = decodeAudioFile(piece)!;
        final all = decodeAudioFile(source)!;
        expect(kept.sampleRate, all.sampleRate);
        expect(kept.channels, all.channels);
        final heard = all.samples.length;
        expect(kept.samples.length, greaterThanOrEqualTo(heard));
        var furthest = 0.0;
        for (var i = 0; i < heard; i += 1) {
          final apart = (kept.samples[i] - all.samples[i]).abs();
          furthest = apart > furthest ? apart : furthest;
        }
        expect(
          furthest,
          lessThanOrEqualTo(1 / 32768),
          reason: 'the movie\'s own sound, sample for sample, within the '
              'one 16-bit step a WAV holds it to',
        );
        expect(
          kept.samples.skip(heard).every((sample) => sample == 0),
          isTrue,
          reason: 'past the sound\'s end, the frames its window counts are '
              'silence',
        );
        watch.step('settling');
        await tester.pumpAndSettle();
      });

      testWidgets('🎯its picture alone is an MP4 of the frames the project '
          'shows, and no sound', (tester) async {
        final watch = await watched(tester, 'a movie\'s picture alone');
        final s = session();
        final source = inTemp('take.mp4');
        watch.step('asking for the encoder and writing the take');
        if (!await writeMovie(tester, source, (numerator: 24, denominator: 1))) {
          return;
        }

        watch.step('cutting its picture');
        final cut = await tester.runAsync(
          () => s.trimmedPieces.cut(
            source,
            MediaAssetKind.video,
            parts: MovieParts.picture,
          ),
        );

        expect(cut?.kind, MediaAssetKind.video);
        expect(mediaFileName(cut!.path), 'take_1-8.mp4');
        final decoder = osVideoDecoderOrSkip();
        if (decoder == null) {
          return;
        }
        watch.step('opening the piece');
        final piece = decoder.openDocument(cut.path)!;
        try {
          expect(piece.info.frameCount, 8);
        } finally {
          decoder.closeDocument(piece);
        }
        expect(
          decodeAudioFile(source),
          isNotNull,
          reason: 'the premise: the take has a sound',
        );
        expect(
          decodeAudioFile(cut.path),
          isNull,
          reason: 'the picture alone carries no sound',
        );
        watch.step('settling');
        await tester.pumpAndSettle();
      });
    });
  });
}
