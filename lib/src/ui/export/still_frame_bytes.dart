import 'dart:typed_data';

import 'package:gpu_engine/gpu_engine.dart'
    show GpuReadout, GpuShown, gpuColourOf;

import '../../core/on_a_worker.dart';
import '../../core/rgba_premultiply.dart' show premultipliedRgbaCopy;
import '../../models/export_format_selection.dart' show defaultExportPngLevel;
import '../../services/media/png_writing.dart';
import 'png_srgb.dart';

/// What a still file's writer takes of a frame on the engine — turned
/// there into the bytes it writes and read back once (gpu-export-path ①):
/// the frame's colour straight where the file keeps alpha ([straightOf]),
/// laid over a ground where it does not ([rgbOverGroundOf]), and a PNG's
/// rows under their filters ([rgbaPngOf], [rgbPngOf]).
///
/// [frame] stays its maker's: nothing here frees it. Each is asked of the
/// export that made the frame ([GpuShown.export]) — its engine's,
/// whichever the app has by then.
///
/// ↩️Each writer read a picture back from Flutter and turned it on the CPU
/// — its colour unpremultiplied by Flutter (`rawStraightRgba`), laid over
/// the ground and filtered row by row by the app's own copies of the laws
/// the engine's passes keep (`over_ground.wgsl`, `png.wgsl`).
Future<Uint8List> straightOf(GpuShown frame) =>
    frame.export.straight(frame, frame.width, frame.height).take();

/// [frame] laid over [groundArgb] — a `Color`'s, A<<24|R<<16|G<<8|B, its
/// alpha unread — three bytes a pixel, red first, row after row with
/// nothing between.
Future<Uint8List> rgbOverGroundOf(GpuShown frame, int groundArgb) =>
    _overGround(frame, groundArgb).take();

/// What is left of a frame's file once all it needs of the frame has been
/// read off it: its bytes pressed, or null to write none.
typedef StillPress = Future<List<int>?> Function();

/// [frame] as a PNG of four channels — its colour straight, or multiplied
/// by its alpha where [premultiplied] (I-214-Q1 = 1: 「알파 형식 공통」 — the
/// PNG spec's alpha is straight, and the file is laid as asked), its rows
/// under the filters the engine picks, deflated at zlib's [level] — with
/// the sRGB stamp every PNG this app hands out carries ([tagPngAsSrgb]).
///
/// Answers once [frame] has been read; deflated in an isolate of its own
/// when asked: a run of frames would stall the window's cancel.
Future<StillPress> rgbaPngOf(
  GpuShown frame, {
  int level = defaultExportPngLevel,
  bool premultiplied = false,
}) async {
  final (width, height) = (frame.width, frame.height);
  final filtered = premultiplied
      ? frame.export.pngStraight(
          premultipliedRgbaCopy(await straightOf(frame)),
          width,
          height,
        )
      : frame.export.pngRgba(frame, width, height);
  return _pressedPng(
    await filtered.takePngRows(width, height, 4),
    width: width,
    height: height,
    level: level,
  );
}

/// [rows] under their filters as a PNG of four channels, deflated when
/// asked.
///
/// ⚠️Made out here, so what crosses to the worker is the rows and nothing of
/// the frame they were read off (`onAWorkerReporting`'s 🚨).
StillPress _pressedPng(
  Uint8List rows, {
  required int width,
  required int height,
  required int level,
}) =>
    () => onAnIsolateOfItsOwn(
      () => tagPngAsSrgb(
        encodeStillPng(
          width: width,
          height: height,
          colourType: pngRgba,
          imageData: pngDeflated(rows, level: level),
        ),
      ),
    );

/// [frame] over [groundArgb] as a PNG of three channels — colour type 2,
/// no alpha at all — with the sRGB stamp ([tagPngAsSrgb]): its rows
/// deflated twice — under the filters the engine picks, and unfiltered —
/// and the smaller kept.
///
/// 🗣️F-335 (유저 10-10): 「알파채널 아예없는걸 원하거든? RGBA가 아닌 RGB는
/// 그게 효율적이잖아」 → 「그렇게하자」.
///
/// ⚠️BOTH, because the guess loses to no filter at all on a picture of flat
/// colours and wins on gradients (measured 10-11 against the engine's RGBA
/// PNG of the same picture: a cel 2436×1678 — engine 812,659 B · filtered
/// 732,890 B · unfiltered 588,376 B; a page of lines and boxes the same
/// size — 2,814,565 B · 2,456,257 B · 1,858,095 B; a picture of gradients
/// 1920×1080 — engine 1,180,600 B, this 1,083,146 B). Kept to one, a cel or
/// a gradient each pays for the other's.
///
/// Both deflated at zlib's [level] (I-214-Q1 = 1). Answers once [frame] has
/// been read.
Future<StillPress> rgbPngOf(
  GpuShown frame,
  int groundArgb, {
  int level = defaultExportPngLevel,
}) async {
  final (width, height) = (frame.width, frame.height);
  final rgb = _overGround(frame, groundArgb);
  final Uint8List filtered;
  final Uint8List pixels;
  try {
    filtered = await frame.export
        .pngRgb(rgb, width, height)
        .takePngRows(width, height, 3);
    pixels = await rgb.copy();
  } finally {
    rgb.free();
  }
  return _smallerPng(filtered, pixels, (width, height), level: level);
}

/// The smaller of [filtered] and [pixels], the same rows of a picture of
/// [size] under their filters and as they are, as a PNG of three channels —
/// each deflated when asked.
///
/// ⚠️Made out here, as [_pressedPng] is.
StillPress _smallerPng(
  Uint8List filtered,
  Uint8List pixels,
  (int, int) size, {
  required int level,
}) =>
    () => onAnIsolateOfItsOwn(() {
      final (width, height) = size;
      final underFilters = pngDeflated(filtered, level: level);
      final asTheyAre = pngDeflated(
        pngUnfiltered(pixels, width * 3),
        level: level,
      );
      return tagPngAsSrgb(
        encodeStillPng(
          width: width,
          height: height,
          colourType: pngRgb,
          imageData: underFilters.length <= asTheyAre.length
              ? underFilters
              : asTheyAre,
        ),
      );
    });

/// [frame] over [groundArgb] ([rgbOverGroundOf]), on the GPU: the ground
/// is the engine's colour of it, red its low byte.
GpuReadout _overGround(GpuShown frame, int groundArgb) =>
    frame.export.overGround(
      frame,
      frame.width,
      frame.height,
      gpuColourOf(groundArgb) & 0xFFFFFF,
    );
