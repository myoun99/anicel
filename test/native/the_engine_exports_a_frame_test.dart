import 'dart:async';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/frame_shots.dart' show frameOfRows, pictureOfLaid;

/// The app converts a frame as the screen shows it through the package's
/// Dart (gpu-export-path ①): each conversion takes the numbers Dart hands
/// it where it names them, and a readout's rows land where they are asked.
/// That each call is its pass is the crate's to pin
/// (rust/src/kernels/export/abi/tests.rs) — here, what Dart hands it.
void main() {
  late GpuPool pool;
  late GpuComposite composite;
  late GpuExport export;
  const red = 0xFF0000FF;
  // A pixel at (1, 4) half there, and (2, 0) and (0, 3) not at all: bits
  // 13, 2 and 9 of the picture's 15, across its first two bytes.
  const half = 0x800000FF;
  const unpainted = [(2, 0), (0, 3)];

  setUpAll(() {
    composite = GpuComposite(appGpuEngine);
    export = GpuExport(appGpuEngine);
  });
  tearDownAll(() {
    export.free();
    composite.free();
  });
  setUp(() => pool = GpuPool(appGpuEngine, 1 << 30));
  tearDown(() => pool.free());

  /// A shot's surface showing a picture of [width] × [height] 1:1, as the
  /// canvas shows a frame — its pixel (x, y) [colour], straight RGBA8,
  /// A<<24|B<<16|G<<8|R, or nothing where that is null —: [onto], or one of
  /// its own.
  GpuSurface surfaceOf(
    int width,
    int height,
    int? Function(int, int) colour, {
    GpuSurface? onto,
  }) {
    final plan = GpuPlan(appGpuEngine);
    addTearDown(plan.free);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final pixel = colour(x, y);
        if (pixel != null) {
          plan.solid(pixel, x, y, x + 1, y + 1);
        }
      }
    }
    final whole = (0, 0, width, height);
    final screen = GpuScreen(composite, whole);
    addTearDown(screen.free);
    unawaited(screen.compose(pool, plan, whole));
    final surface =
        onto ?? ScreenTexture.surfaceOfAShot(appGpuEngine, width, height);
    if (onto == null) {
      addTearDown(surface.free);
    }
    GpuScreen.showStack(composite, surface, [
      GpuShowScreen(
        screen,
        inverse: const [1, 0, 0, 0, 1, 0],
        sampling: GpuSampling.nearest,
      ),
    ], rects: [whole]);
    return surface;
  }

  /// [surfaceOf]'s picture, as the export's conversions read it.
  GpuShown frameOf(int width, int height, int? Function(int, int) colour) {
    final frame = export.shot(
      surfaceOf(width, height, colour),
      width,
      height,
    );
    addTearDown(frame.free);
    return frame;
  }

  /// Colours no two pixels of 3 × 5 share — red 10 + 40x, green 10 + 40y,
  /// blue 200 — but for [half] and [unpainted].
  int? colours(int x, int y) {
    if ((x, y) == (1, 4)) {
      return half;
    }
    if (unpainted.contains((x, y))) {
      return null;
    }
    return 0xFF000000 | 200 << 16 | (10 + 40 * y) << 8 | (10 + 40 * x);
  }

  /// 3 × 5 of [colours].
  GpuShown mixed() => frameOf(3, 5, colours);

  /// All of [readout]'s bytes, mapped and copied out as one row; it is
  /// freed.
  Future<Uint8List> readAll(GpuReadout readout) {
    addTearDown(readout.free);
    return readout.copy();
  }

  // Red's numbers by the law (nv12.wgsl): Y 82, Cb 90, Cr 240; past the
  // picture, white's: Y 235, no colour. Each number its own, so two put in
  // each other's place is a frame the picture does not fit.
  test('nv12 takes the picture, the frame and its rows where it names '
      'them', () async {
    final frame = frameOf(3, 5, (_, _) => red);
    final bytes = await readAll(
      export.nv12(frame, 3, 5, frameWidth: 4, frameHeight: 6, stride: 8),
    );

    expect(bytes.length, 8 * 6 * 3 ~/ 2);
    for (var y = 0; y < 6; y++) {
      for (var x = 0; x < 8; x++) {
        final inside = x < 3 && y < 5;
        expect(bytes[y * 8 + x], inside ? 82 : 235, reason: 'Y ($x, $y)');
      }
    }
    for (var y = 0; y < 6; y += 2) {
      for (var x = 0; x < 8; x += 2) {
        final at = 6 * 8 + y ~/ 2 * 8 + x;
        final colour = x < 3 && y < 5 ? [90, 240] : [128, 128];
        expect(bytes.sublist(at, at + 2), colour, reason: 'CbCr ($x, $y)');
      }
    }
  });

  test('over the ground, red is its low byte and no rows have bytes '
      'between', () async {
    final bytes = await readAll(export.overGround(mixed(), 3, 5, 0xC86432));

    expect(bytes.length, 3 * 5 * 3);
    for (var y = 0; y < 5; y++) {
      for (var x = 0; x < 3; x++) {
        final at = (y * 3 + x) * 3;
        final colour = bytes.sublist(at, at + 3);
        final own = [10 + 40 * x, 10 + 40 * y, 200];
        if (unpainted.contains((x, y))) {
          expect(colour, [0x32, 0x64, 0xC8], reason: '($x, $y)');
        } else if ((x, y) != (1, 4)) {
          expect(colour, own, reason: '($x, $y)');
        }
      }
    }
    final shade = bytes[(4 * 3 + 1) * 3];
    expect(shade, inExclusiveRange(0x32, 255), reason: 'no cut: its shade');
  });

  // 128 is not under a cut of 128, and is under one of 129.
  test('a cut lays a pixel whole or clear, never its shade', () async {
    const at = (4 * 3 + 1) * 3;
    final whole = await readAll(
      export.overGround(mixed(), 3, 5, 0xC86432, cut: 128),
    );
    final clear = await readAll(
      export.overGround(mixed(), 3, 5, 0xC86432, cut: 129),
    );

    expect(whole.sublist(at, at + 3), [255, 0, 0]);
    expect(clear.sublist(at, at + 3), [0x32, 0x64, 0xC8]);
  });

  test('clear bits run low bit first, row after row with nothing '
      'between', () async {
    final frame = mixed();

    expect(await readAll(export.clear(frame, 3, 5, 129)), [
      1 << 2,
      1 << 1 | 1 << 5,
      0,
      0,
    ]);
    expect(
      await readAll(export.clear(frame, 3, 5, 128)),
      [1 << 2, 1 << 1, 0, 0],
    );
  });

  test('a picture is opaque only where every pixel is', () async {
    final whole = frameOf(3, 5, (_, _) => red);
    expect(await export.opaque(whole, 3, 5), isTrue);
    expect(await export.opaque(mixed(), 3, 5), isFalse);
  });

  // Red's first row is least under Sub — its first pixel, then nothing —
  // and every row below it under Up, all nothing (png.wgsl).
  test("a PNG's rows are a filter's byte, the row and a word's "
      'filling', () async {
    final frame = frameOf(3, 5, (_, _) => red);
    final rgba = await readAll(export.pngRgba(frame, 3, 5));
    final rgb = export.overGround(frame, 3, 5, 0);
    addTearDown(rgb.free);
    final threes = await readAll(export.pngOf(rgb, 3, 5, pixelBytes: 3));

    expect(GpuExport.pngRowBytes(3, 4), 16);
    expect(rgba.length, 5 * 16);
    expect(rgba.sublist(0, 16), [1, 255, 0, 0, 255, ...List.filled(11, 0)]);
    expect(rgba.sublist(16), [
      for (var row = 1; row < 5; row++) ...[2, ...List.filled(15, 0)],
    ]);
    expect(GpuExport.pngRowBytes(3, 3), 12);
    expect(threes.length, 5 * 12);
    expect(threes.sublist(0, 12), [1, 255, 0, 0, ...List.filled(8, 0)]);
    expect(threes.sublist(12), [
      for (var row = 1; row < 5; row++) ...[2, ...List.filled(11, 0)],
    ]);
  });

  // The half there pixel is red at its alpha, not its shade of red; the
  // pixels nothing painted, nothing.
  test('straight, a pixel is red first at its own alpha, row after row with '
      'nothing between', () async {
    final bytes = await readAll(export.straight(mixed(), 3, 5));

    expect(bytes.length, 3 * 5 * 4);
    for (var y = 0; y < 5; y++) {
      for (var x = 0; x < 3; x++) {
        final at = (y * 3 + x) * 4;
        expect(bytes.sublist(at, at + 4), switch ((x, y)) {
          (1, 4) => [255, 0, 0, 128],
          final pixel when unpainted.contains(pixel) => [0, 0, 0, 0],
          _ => [10 + 40 * x, 10 + 40 * y, 200, 255],
        }, reason: '($x, $y)');
      }
    }
  });

  // Two pixels of each of three rows from the second row's second pixel,
  // into rows of 7: each of the five numbers its own.
  test('rows are copied from where they are asked to where they '
      'go', () async {
    final frame = mixed();
    final whole = await readAll(export.overGround(frame, 3, 5, 0xC86432));
    final readout = export.overGround(frame, 3, 5, 0xC86432);
    addTearDown(readout.free);
    await readout.mapping();

    final copied = using((arena) {
      final dst = arena<Uint8>(20)..asTypedList(20).fillRange(0, 20, 0xEE);
      readout.rows(
        dst,
        offset: 12,
        stride: 9,
        rowBytes: 6,
        rows: 3,
        dstStride: 7,
      );
      return Uint8List.fromList(dst.asTypedList(20));
    });

    for (var row = 0; row < 3; row++) {
      final from = 12 + row * 9;
      expect(
        copied.sublist(row * 7, row * 7 + 6),
        whole.sublist(from, from + 6),
        reason: 'row $row',
      );
    }
    expect([copied[6], copied[13]], [0xEE, 0xEE], reason: 'between rows');
  });

  test('a readout copies no rows before it is mapped or past its '
      'bytes', () async {
    final readout = export.overGround(mixed(), 3, 5, 0);
    addTearDown(readout.free);
    await using((arena) async {
      final dst = arena<Uint8>(45);
      void rows(int offset) => readout.rows(
        dst,
        offset: offset,
        stride: 9,
        rowBytes: 9,
        rows: 5,
        dstStride: 9,
      );

      expect(
        () => rows(0),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'a readout is mapped before its rows are read',
          ),
        ),
      );
      await readout.mapping();
      rows(0);
      expect(
        () => rows(1),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            '5 rows of 9 from 1, 9 apart, reach past the 45 bytes read out',
          ),
        ),
      );
    });
  });

  // 🗣️유저: 「멈칫은 최대한 근본적으로 해결되면 좋겠어」 — a panel's picture
  // and an export's frame are read while the hand goes on (card the-
  // export-windows-image-tab-stands-the-app-a-third-of-a-second).
  test('🚨a readout is taken while the engine\'s thread stands still — '
      'the isolate that asked goes on, and has its bytes once it '
      'may', () async {
    final frame = mixed();
    final whole = await export.straight(frame, 3, 5).take();
    final readout = export.straight(frame, 3, 5);
    final rows = export.pngRgba(frame, 3, 5);
    final waits = debugWaitsHere;
    final stand = appGpuEngine.debugStandHold();

    var taken = 0;
    final asked = [readout.take(), rows.takePngRows(3, 5, 4)];
    for (final read in asked) {
      unawaited(read.whenComplete(() => taken += 1));
    }
    await Future<void>.delayed(Duration.zero);

    expect(taken, 0, reason: 'LIVENESS: its thread stood still');
    expect(stand.letGo(), isTrue, reason: 'a wait for its thread');
    expect(await asked.first, whole);
    expect((await asked.last).length, 5 * 13, reason: 'the rows alone');
    expect(debugWaitsHere, waits, reason: 'a wait for the GPU here');
  });

  // A shot's surface is the last shot's of its size (`GpuEngine
  // .surfaceOfAShot`), as that left it: a frame shown on it covers all of
  // it, and leaves clear what the frame leaves clear.
  test('a frame shot on the surface of the last holds nothing of it', () async {
    int idle() {
      appGpuEngine.givePicturesBackPast(1 << 62);
      return appGpuEngine.idlePictureBytes;
    }

    Future<Uint8List> shot(int? Function(int, int) colour) async {
      final surface = ScreenTexture.surfaceOfAShot(appGpuEngine, 3, 5);
      final frame = export.shot(
        surfaceOf(3, 5, colour, onto: surface),
        3,
        5,
      );
      surface.free();
      addTearDown(frame.free);
      return readAll(export.straight(frame, 3, 5));
    }

    await shot((_, _) => red);
    final kept = idle();
    final taken = ScreenTexture.surfaceOfAShot(appGpuEngine, 3, 5);
    expect(kept - idle(), 3 * 5 * 4, reason: '⛔premise: the last one\'s');
    taken.free();

    expect(await shot(colours), await readAll(export.straight(mixed(), 3, 5)));
  });

  // ↩️Each verb threw where it was asked till 2026-12-29, for it waited
  // there for the engine's thread to say so.
  test('a picture its surface does not hold is no frame: what asks '
      'whether it stands is told, and what reads it', () async {
    final frame = export.shot(surfaceOf(3, 5, (_, _) => red), 3, 6);
    addTearDown(frame.free);
    final why = throwsA(
      isA<GpuRefused>().having(
        (error) => error.message,
        'message',
        'a 3x6 picture is not in a 3x5 surface',
      ),
    );

    await expectLater(frame.standing(), why);
    await expectLater(export.straight(frame, 3, 6).take(), why);
  });

  test('🚨a frame is made, laid, converted and freed with no wait for the '
      'engine\'s thread', () async {
    final surface = surfaceOf(3, 5, colours);
    Future<List<Uint8List>> asked() {
      final below = export.stack(3, 5, ground: red);
      final shown = export.shot(surface, 3, 5);
      final white = export.upload(
        Uint8List.fromList(List.filled(3 * 5 * 4, 255)),
        3,
        5,
      );
      final cover = export.cover(
        Uint8List.fromList(List.generate(15, (at) => at * 17)),
        3,
        5,
      );
      export
        ..lay(below, shown, opacity: 40000)
        ..lay(below, white, cover: cover, within: (0, 1, 3, 4));
      final frame = export.stack(
        3,
        5,
        ground: 0x400000FF,
        laid: [below.whole, (frame: shown, strength: 30000)],
      );
      final rgb = export.overGround(frame, 3, 5, 0);
      final taken = [
        export.read(frame).take(),
        export.straight(frame, 3, 5).take(),
        export.clear(frame, 3, 5, 9).take(),
        export.pngRgba(frame, 3, 5).takePngRows(3, 5, 4),
        export.pngOf(rgb, 3, 5, pixelBytes: 3).takePngRows(3, 5, 3),
        export
            .nv12(frame, 3, 5, frameWidth: 4, frameHeight: 6, stride: 4)
            .take(),
      ];
      for (final made in [frame, below, shown, white]) {
        made.free();
      }
      cover.free();
      rgb.free();
      return Future.wait(taken);
    }

    // The passes compiled, by the first asked.
    final want = await asked();
    final waits = debugWaitsHere;
    final stand = appGpuEngine.debugStandHold();
    final standing = asked();

    expect(stand.letGo(), isTrue, reason: 'a wait for its thread');
    expect(await standing, want);
    expect(debugWaitsHere, waits, reason: 'a wait for the GPU here');
  });

  test('a frame a conversion refuses is refused as it is read, by why', () {
    expect(
      export.nv12(
        frameOf(3, 5, (_, _) => red),
        3,
        5,
        frameWidth: 3,
        frameHeight: 6,
        stride: 8,
      ).take(),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          "an encoder's frame is even and not empty, not 3x6",
        ),
      ),
    );
  });

  // A frame's last picture made on the engine (gpu-export-path ①⑵): what
  // Dart hands the lay pass lands where it names it. Its law is the
  // crate's to pin (rust/src/kernels/export/lay_tests.rs).
  group('a frame laid', () {
    const white = 0xFFFFFFFF;

    GpuShown blank(int width, int height) {
      final frame = export.stack(width, height, ground: white);
      addTearDown(frame.free);
      return frame;
    }

    /// A picture of [width] × [height] red pixels.
    GpuShown reds(int width, int height) {
      final picture = export.upload(
        Uint8List.fromList([
          for (var at = 0; at < width * height; at++) ...[255, 0, 0, 255],
        ]),
        width,
        height,
      );
      addTearDown(picture.free);
      return picture;
    }

    /// [frame]'s pixels over black, three bytes each.
    Future<List<List<int>>> pixelsOf(
      GpuShown frame,
      int width,
      int height,
    ) async {
      final rgb = await readAll(export.overGround(frame, width, height, 0));
      return [
        for (var at = 0; at < rgb.length; at += 3) rgb.sublist(at, at + 3),
      ];
    }

    test('a picture lands where Dart stands it, on the ground', () async {
      final frame = blank(4, 3);

      export.lay(frame, reds(2, 1), x: 1, y: 2);

      expect(await pixelsOf(frame, 4, 3), [
        for (var at = 0; at < 12; at++)
          if (at == 9 || at == 10) [255, 0, 0] else [255, 255, 255],
      ]);
    });

    // Red over white at half — 32768 of 65535: green and blue 127
    // (lay_tests.rs).
    test('a strength and a cover are handed where Dart names '
        'them', () async {
      final covered = blank(3, 1);
      final cover = export.cover(Uint8List.fromList([0, 128, 255]), 3, 1);
      addTearDown(cover.free);
      final halved = blank(3, 1);

      export
        ..lay(covered, reds(3, 1), cover: cover)
        ..lay(halved, reds(3, 1), opacity: 32768);

      expect(await pixelsOf(covered, 3, 1), [
        [255, 255, 255],
        [255, 127, 127],
        [255, 0, 0],
      ]);
      expect(await pixelsOf(halved, 3, 1), [
        for (var at = 0; at < 3; at++) [255, 127, 127],
      ]);
    });

    // Red over white over a black ground, the red at half — green and blue
    // 127, as above —: the order and the strengths are Dart's.
    test('a frame is made of the pictures Dart names, bottom up, each at '
        'its strength', () async {
      final whites = blank(3, 1);
      final made = export.stack(
        3,
        1,
        ground: 0xFF000000,
        laid: [whites.whole, (frame: reds(3, 1), strength: 32768)],
      );
      addTearDown(made.free);

      expect(await pixelsOf(made, 3, 1), [
        for (var at = 0; at < 3; at++) [255, 127, 127],
      ]);
    });

    test('a frame is laid within the pixels Dart names, and read back as '
        'it lies', () async {
      final frame = blank(3, 2);

      export.lay(frame, reds(3, 2), within: (1, 1, 3, 2));

      expect(await readAll(export.read(frame)), [
        for (var at = 0; at < 6; at++)
          if (at >= 4) ...[255, 0, 0, 255] else ...[255, 255, 255, 255],
      ]);
    });

    // Red over white, as the lays above: a shot takes its ground, its cover
    // and the pixels it lies within where Dart names each.
    test('a shot is laid over the ground, under the cover and within the '
        'pixels Dart names', () async {
      final surface = surfaceOf(3, 2, (_, _) => red);
      final cover = export.cover(
        Uint8List.fromList([255, 128, 0, 0, 255, 128]),
        3,
        2,
      );
      addTearDown(cover.free);

      final bare = export.shot(surface, 3, 2);
      final cut = export.shot(
        surface,
        3,
        2,
        ground: white,
        cover: cover,
        within: (1, 0, 3, 2),
      );
      addTearDown(bare.free);
      addTearDown(cut.free);

      expect(await readAll(export.read(bare)), [
        for (var at = 0; at < 6; at++) ...[255, 0, 0, 255],
      ]);
      expect(await pixelsOf(cut, 3, 2), [
        [255, 255, 255],
        [255, 127, 127],
        [255, 255, 255],
        [255, 255, 255],
        [255, 0, 0],
        [255, 127, 127],
      ]);
    });

    // What a panel and a preview are handed of a frame made on the engine
    // (`pictureOfLaid`): its width across, as it was laid.
    test('a frame laid is a picture of its own width and height', () async {
      final frame = blank(3, 2);
      export.lay(frame, reds(3, 2), within: (2, 1, 3, 2));

      final picture = await pictureOfLaid(frame);
      addTearDown(picture.dispose);
      final data = await picture.toByteData();

      expect((picture.width, picture.height), (3, 2));
      expect(data!.getUint32((1 * 3 + 2) * 4), red);
      expect(data.getUint32(2 * 4), white);
    });

    test('a cover of another size refuses the frame it is laid on, and '
        'says why', () async {
      final cover = export.cover(Uint8List.fromList([255, 255, 255]), 3, 1);
      addTearDown(cover.free);
      final frame = blank(3, 2);
      await frame.standing();
      export.lay(frame, reds(3, 2), cover: cover);

      await expectLater(
        frame.standing(),
        throwsA(
          isA<GpuRefused>().having(
            (error) => error.message,
            'message',
            "a 3x1 cover is not a 3x2 frame's",
          ),
        ),
      );
    });

    test('a frame of rows that are not its own is not handed on', () {
      expect(
        frameOfRows(export, Uint8List(15), 2, 2),
        throwsA(isA<GpuRefused>()),
      );
    });

    test('a picture of too few bytes is refused, and says why', () async {
      final short = export.upload(Uint8List(15), 2, 2);
      addTearDown(short.free);

      await expectLater(
        short.standing(),
        throwsA(
          isA<GpuRefused>().having(
            (error) => error.message,
            'message',
            'a 2x2 picture is 16 bytes, not 15',
          ),
        ),
      );
    });
  });
}
