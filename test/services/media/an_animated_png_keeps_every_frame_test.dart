import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:anicel/src/services/media/animated_png_writer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuReadout;

import '../../helpers/animated_png.dart';
import '../../helpers/png_chunks.dart';
import '../../helpers/temp_dir.dart';

/// The piece a trimmed animated image is carried as (유저 2026-09-23: 「비디오든
/// 이미지든 오디오든 관계없이 법 하나로」). What it has to promise is that the
/// app reads back EXACTLY what was cut — every pixel, every delay — through
/// the same codec that shows it.
void main() {
  const width = 5;
  const height = 3;

  Uint8List frameOf(int Function(int x, int y) colourAt) {
    final rgba = Uint8List(width * height * 4);
    final data = ByteData.sublistView(rgba);
    for (var y = 0; y < height; y += 1) {
      for (var x = 0; x < width; x += 1) {
        data.setUint32((y * width + x) * 4, colourAt(x, y));
      }
    }
    return rgba;
  }

  Future<List<({Uint8List rgba, Duration duration})>> decoded(
    Uint8List png,
  ) async {
    final codec = await ui.instantiateImageCodec(png);
    final frames = <({Uint8List rgba, Duration duration})>[];
    for (var i = 0; i < codec.frameCount; i += 1) {
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      frames.add((rgba: data!.buffer.asUint8List(), duration: frame.duration));
      frame.image.dispose();
    }
    codec.dispose();
    return frames;
  }

  test('🎯a few colours come back frame for frame, delay for delay — and as a '
      'PALETTE, so the piece is not bigger than what it was cut from', () async {
    final frames = [
      (
        rgba: frameOf((x, y) => x.isEven ? 0xFF0000FF : 0x00000000),
        duration: const Duration(milliseconds: 40),
      ),
      (
        rgba: frameOf((x, y) => y == 1 ? 0x00FF0080 : 0xFF0000FF),
        duration: const Duration(milliseconds: 100),
      ),
      (
        rgba: frameOf((x, y) => 0x0000FFFF),
        duration: const Duration(milliseconds: 250),
      ),
    ];

    final png = await animatedPngOf(
      width: width,
      height: height,
      frames: frames,
    );
    final back = await decoded(png);

    expect(pngColourTypeOf(png), 3, reason: 'four colours fit a palette');
    expect(
      pngRowFiltersOf(png, stride: width),
      List.filled(height, 0),
      reason: 'palette rows unfiltered — the PNG spec\'s own advice',
    );
    expect(back, hasLength(3));
    for (var i = 0; i < frames.length; i += 1) {
      expect(back[i].rgba, frames[i].rgba, reason: 'frame $i pixels');
      expect(back[i].duration, frames[i].duration, reason: 'frame $i delay');
    }
  });

  test('🚨past 256 colours it is RGBA — and still every pixel', () async {
    final frames = [
      for (var f = 0; f < 20; f += 1)
        (
          rgba: frameOf(
            (x, y) =>
                ((f * 13 + x * 7) & 0xFF) << 24 |
                ((y * 31 + f) & 0xFF) << 16 |
                ((x * y + f * 3) & 0xFF) << 8 |
                0xFF,
          ),
          duration: const Duration(milliseconds: 50),
        ),
    ];

    final png = await animatedPngOf(
      width: width,
      height: height,
      frames: frames,
    );
    final back = await decoded(png);

    expect(pngColourTypeOf(png), 6, reason: 'the frames use more than 256');
    expect(
      pngRowFiltersOf(png, stride: width * 4),
      contains(isNot(0)),
      reason: 'its rows under the filters the engine picks',
    );
    expect(back, hasLength(frames.length));
    for (var i = 0; i < frames.length; i += 1) {
      expect(back[i].rgba, frames[i].rgba, reason: 'frame $i pixels');
    }
  });

  /// Twenty frames of 300 colours among them — past a palette —, each pixel
  /// its own: an alpha from 1 up, red whole or none, a colour the codec's
  /// premultiplied round trip hands back exact.
  List<TimedPixels> pastAPalette() => [
    for (var f = 0; f < 20; f += 1)
      (
        rgba: frameOf((x, y) {
          final index = (f * height + y) * width + x;
          final red = index < 255 ? 0xFF000000 : 0;
          return red | (1 + index % 255);
        }),
        duration: const Duration(milliseconds: 50),
      ),
  ];

  test('🚨an RGBA frame keeps an alpha that is not whole — straight, as it '
      'was handed in, not a frame\'s premultiplied colour', () async {
    final frames = pastAPalette();

    final png = await animatedPngOf(
      width: width,
      height: height,
      frames: frames,
    );
    final back = await decoded(png);

    expect(pngColourTypeOf(png), 6, reason: '⛔premise: past 256 colours');
    for (var i = 0; i < frames.length; i += 1) {
      expect(back[i].rgba, frames[i].rgba, reason: 'frame $i pixels');
    }
  });

  test('🚨an RGBA frame\'s rows are waited for on the engine\'s thread, '
      'frame by frame — the isolate that asked goes on meanwhile', () async {
    var waits = 0;
    GpuReadout.debugBeforeMapping = () => waits += 1;
    addTearDown(() => GpuReadout.debugBeforeMapping = null);

    await animatedPngOf(
      width: width,
      height: height,
      frames: pastAPalette(),
    );

    expect(waits, 20);
  });

  test('🚨its chunks are numbered one after another — the engine\'s codec '
      'reads one that is not, and another program refuses it', () async {
    final png = await animatedPngOf(
      width: width,
      height: height,
      frames: pastAPalette(),
    );

    expect([
      for (final (:type, :data) in pngChunksOf(png))
        if (type == 'fcTL' || type == 'fdAT')
          (type, ByteData.sublistView(data).getUint32(0)),
    ], [
      ('fcTL', 0),
      for (var f = 1; f < 20; f += 1) ...[
        ('fcTL', f * 2 - 1),
        ('fdAT', f * 2),
      ],
    ]);
  });

  test('🚨a delay longer than sixteen bits of milliseconds is still that '
      'long', () async {
    final frames = [
      (
        rgba: frameOf((x, y) => 0xFFFFFFFF),
        duration: const Duration(seconds: 90),
      ),
      (
        rgba: frameOf((x, y) => 0x000000FF),
        duration: const Duration(milliseconds: 20),
      ),
    ];

    final back = await decoded(
      await animatedPngOf(width: width, height: height, frames: frames),
    );

    expect(back[0].duration, const Duration(seconds: 90));
    expect(back[1].duration, const Duration(milliseconds: 20));
  });

  // ↩️Every frame was handed over in one list and pressed one after another
  // in one worker (card an-animated-picture-is-unrolled-whole-as-it-comes-in).
  group('frames are asked for as their turns to be pressed come', () {
    final turns = animatedPngPressesAtOnce;
    tearDown(() => animatedPngPressesAtOnce = turns);

    const count = 20;

    /// The file of [count] frames, frame `f` of 300 pixels [colourAt] them,
    /// [atOnce] pressed side by side, every other one of them slower to come
    /// — the places asked for, the most asked for together each time the
    /// frames are gone through, and what was told.
    Future<
      ({Uint8List png, List<int> asked, List<int> most, List<double> told})
    >
    pressed(int Function(int f, int at) colourAt, {required int atOnce}) async {
      animatedPngPressesAtOnce = atOnce;
      final folder = Directory.systemTemp.createTempSync('pressed');
      addTearDown(() => deleteTempQuietly(folder));
      final path = '${folder.path}${Platform.pathSeparator}a.png';
      final asked = <int>[];
      final told = <double>[];
      final most = <int>[];
      var together = 0;
      await writeAnimatedPng(
        path,
        count: count,
        frameAt: (index) async {
          asked.add(index);
          if (index == 0) {
            most.add(0);
          }
          together += 1;
          most.last = math.max(most.last, together);
          await Future<void>.delayed(Duration(milliseconds: index.isEven ? 9 : 0));
          together -= 1;
          final pixels = ByteData(300 * 4);
          for (var at = 0; at < 300; at += 1) {
            pixels.setUint32(at * 4, colourAt(index, at));
          }
          return (
            rgba: pixels.buffer.asUint8List(),
            width: 20,
            height: 15,
            duration: Duration(milliseconds: 40 + index * 10),
          );
        },
        onProgress: told.add,
      );
      return (
        png: File(path).readAsBytesSync(),
        asked: asked,
        most: most,
        told: told,
      );
    }

    final inOrder = [for (var f = 0; f < count; f += 1) f];

    test('🎯past a palette, side by side and no more than that — the file the '
        'same as one after another', () async {
      // Its first frame alone is of 300 colours: the look for a palette ends
      // there.
      int colourAt(int f, int at) => (at * 0x01010000 + f * 0x700) | 0xFF;

      final beside = await pressed(colourAt, atOnce: 3);
      final alone = await pressed(colourAt, atOnce: 1);

      expect(pngColourTypeOf(beside.png), 6, reason: 'premise');
      expect(beside.most, [3, 3]);
      expect(alone.most, [1, 1]);
      expect(beside.png, alone.png);
      expect(alone.asked, [0, ...inOrder]);
      expect(alone.told, [
        1 / (2 * count),
        for (final f in inOrder) (1 + f + 1) / (1 + count),
      ], reason: 'one looked through, then each pressed');
    });

    test('🎯and in a palette, its colours in the order they first come '
        'whichever frame is read first', () async {
      // Ten colours a frame, none of another's.
      int colourAt(int f, int at) => (f * 0x0A000000 + at % 10 * 0x90000) | 0xFF;

      final beside = await pressed(colourAt, atOnce: 3);
      final alone = await pressed(colourAt, atOnce: 1);

      expect(pngColourTypeOf(beside.png), 3, reason: 'premise');
      expect(beside.most, [3, 3]);
      expect(beside.png, alone.png);
      expect(alone.asked, [...inOrder, ...inOrder]);
      expect(alone.told, [
        for (var step = 1; step <= 2 * count; step += 1) step / (2 * count),
      ], reason: 'each looked through, then each pressed');
    });
  });
}
