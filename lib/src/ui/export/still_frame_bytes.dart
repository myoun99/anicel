import 'dart:typed_data';

import 'package:gpu_engine/gpu_engine.dart'
    show GpuMapped, GpuReadout, GpuShown, gpuColourOf;

import '../../core/on_a_worker.dart';
import '../../models/export_format_selection.dart' show defaultExportPngLevel;
import '../../services/media/png_writing.dart';
import '../../services/pdf/pdf_pressed_image.dart' show PressedPicture;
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
    overGroundOf(frame, groundArgb).take();

/// What is left of a frame's file once all it needs of the frame has been
/// asked of the engine: its bytes, read and pressed, or null to write none.
/// Called once, always — what was asked for is let go of by it.
///
/// 🚨A FRAME'S FILE WAITS FOR ITS BYTES HERE, AND THE NEXT FRAME IS MADE
/// MEANWHILE: the engine runs what it is asked in turn, so a frame let go of
/// once its bytes were asked for is let go of behind the pass that reads it
/// (`put_unwaited`, rust/src/kernels/export/abi.rs). ↩️Each encoder answered
/// once the bytes had come (card
/// an-exports-frames-take-the-gpus-memory-anew-each, 2026-12-30: 🔬144
/// frames of 2340 × 1654 as PNGs, the Surface, release: 21 ms of a frame's
/// 34 stood in that wait and in two copies on this isolate, with one press
/// of the four at work).
typedef StillPress = Future<List<int>?> Function();

/// [frame] as a PNG of four channels — its colour straight, or multiplied
/// by its alpha where [premultiplied] (I-214-Q1 = 1: 「알파 형식 공통」 — the
/// PNG spec's alpha is straight, and the file is laid as asked), its rows
/// under the filters the engine picks, deflated at zlib's [level] — with
/// the sRGB stamp every PNG this app hands out carries ([tagPngAsSrgb]).
///
/// Answers once [frame] is needed no more ([StillPress]); read and deflated
/// in an isolate of its own when asked: a run of frames would stall the
/// window's cancel.
Future<StillPress> rgbaPngOf(
  GpuShown frame, {
  int level = defaultExportPngLevel,
  bool premultiplied = false,
}) async {
  final size = (frame.width, frame.height);
  final filtered = premultiplied
      ? _pngRowsAsTheyAre(frame)
      : frame.export.pngRgba(frame, size.$1, size.$2);
  return () => filtered.lent(
    (rows) => onAnIsolateOfItsOwn(_pngOf(rows, size, level: level)),
  );
}

/// [frame]'s rows as a PNG's, under their filters, its colour as the frame
/// keeps it: multiplied by its alpha.
GpuReadout _pngRowsAsTheyAre(GpuShown frame) {
  final read = frame.export.read(frame);
  try {
    return frame.export.pngOf(read, frame.width, frame.height, pixelBytes: 4);
  } finally {
    read.free();
  }
}

/// [rows] under their filters as a PNG of four channels.
///
/// ⚠️Made out here, so what crosses to the worker is where the rows lie and
/// nothing of the frame they were read off (`onAWorkerReporting`'s 🚨).
Uint8List Function() _pngOf(
  GpuMapped rows,
  (int, int) size, {
  required int level,
}) =>
    () {
      final (width, height) = size;
      return tagPngAsSrgb(
        encodeStillPng(
          width: width,
          height: height,
          colourType: pngRgba,
          imageData: pngDeflated(
            rows.copyPngRows(width, height, 4),
            level: level,
          ),
        ),
      );
    };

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
/// Both deflated at zlib's [level] (I-214-Q1 = 1). Answers once [frame] is
/// needed no more ([StillPress]).
Future<StillPress> rgbPngOf(
  GpuShown frame,
  int groundArgb, {
  int level = defaultExportPngLevel,
}) async => _rgbPressed(
  frame,
  groundArgb,
  (filtered, pixels, size) =>
      _smallerPngOf(filtered, pixels, size, level: level),
);

/// [frame] over [groundArgb] as a PDF's page keeps it: the rows [rgbPngOf]
/// deflates into its PNG, no alpha at all. Answers once [frame] is needed no
/// more, as [StillPress] does.
Future<Future<PressedPicture> Function()> rgbRowsOf(
  GpuShown frame,
  int groundArgb,
) async => _rgbPressed(frame, groundArgb, _smallerPictureOf);

/// What [press] makes, in an isolate of its own, of [frame] over
/// [groundArgb]: its rows under the filters the engine picks, and as they
/// are.
Future<T> Function() _rgbPressed<T>(
  GpuShown frame,
  int groundArgb,
  T Function() Function(
    GpuMapped filtered,
    GpuMapped pixels,
    (int, int) size,
  )
  press,
) {
  final size = (frame.width, frame.height);
  final rgb = overGroundOf(frame, groundArgb);
  final filtered = frame.export.pngOf(rgb, size.$1, size.$2, pixelBytes: 3);
  return () async {
    try {
      return await filtered.lent(
        (rows) async =>
            onAnIsolateOfItsOwn(press(rows, await rgb.mapped(), size)),
      );
    } finally {
      rgb.free();
    }
  };
}

/// [_smallerRows] as a PNG of three channels.
///
/// ⚠️Made out here, as [_pngOf] is.
Uint8List Function() _smallerPngOf(
  GpuMapped filtered,
  GpuMapped pixels,
  (int, int) size, {
  required int level,
}) =>
    () => tagPngAsSrgb(
      encodeStillPng(
        width: size.$1,
        height: size.$2,
        colourType: pngRgb,
        imageData: _smallerRows(filtered, pixels, size, level: level),
      ),
    );

/// [_smallerRows] as a PDF's page keeps them.
///
/// ⚠️Made out here, as [_pngOf] is.
PressedPicture Function() _smallerPictureOf(
  GpuMapped filtered,
  GpuMapped pixels,
  (int, int) size,
) =>
    () => PressedPicture(
      width: size.$1,
      height: size.$2,
      colour: _smallerRows(
        filtered,
        pixels,
        size,
        level: defaultExportPngLevel,
      ),
    );

/// The smaller of [filtered] and [pixels], the same rows of a picture of
/// [size] and three bytes a pixel under their filters and as they are,
/// deflated.
Uint8List _smallerRows(
  GpuMapped filtered,
  GpuMapped pixels,
  (int, int) size, {
  required int level,
}) {
  final (width, height) = size;
  final underFilters = pngDeflated(
    filtered.copyPngRows(width, height, 3),
    level: level,
  );
  final asTheyAre = pngDeflated(
    pngUnfiltered(pixels.copy(), width * 3),
    level: level,
  );
  return underFilters.length <= asTheyAre.length ? underFilters : asTheyAre;
}

/// [frame] as a PDF's page keeps one that lets it through: its colour
/// straight ([straightOf]), and its alpha apart
/// ([PressedPicture.ofStraight]). Answers once [frame] is needed no more, as
/// [StillPress] does.
Future<Future<PressedPicture> Function()> straightRowsOf(
  GpuShown frame,
) async {
  final size = (frame.width, frame.height);
  final straight = frame.export.straight(frame, size.$1, size.$2);
  return () => straight.lent(
    (rows) => onAnIsolateOfItsOwn(_pressedStraight(rows, size)),
  );
}

/// ⚠️Made out here, as [_pngOf] is.
PressedPicture Function() _pressedStraight(GpuMapped rows, (int, int) size) =>
    () => PressedPicture.ofStraight(rows.copy(), size.$1, size.$2);

/// [frame] over [groundArgb] ([rgbOverGroundOf]), on the GPU: the ground
/// is the engine's colour of it, red its low byte.
GpuReadout overGroundOf(GpuShown frame, int groundArgb) =>
    frame.export.overGround(
      frame,
      frame.width,
      frame.height,
      gpuColourOf(groundArgb) & 0xFFFFFF,
    );
