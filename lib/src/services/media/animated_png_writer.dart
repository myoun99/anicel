import 'dart:io' show FileMode, Platform;
import 'dart:isolate' show TransferableTypedData;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart' show GpuExport;

import '../../core/each_as_it_lands.dart';
import '../../core/on_a_worker.dart';
import '../../core/progress_share.dart';
import '../../core/turns.dart';
import '../../core/worker_count.dart';
import '../../native/app_file.dart';
import '../../native/app_gpu_engine.dart' show appGpuExportKernels;
import 'png_writing.dart';

/// One picture of an animation: straight RGBA, top-down, row after row, and
/// how long it stays up.
typedef AnimatedPngFrame = ({
  Uint8List rgba,
  int width,
  int height,
  Duration duration,
});

/// Writes the animated PNG of [count] frames to [path], every one as large
/// as the first — the piece a trimmed animated image is carried as.
///
/// 🗣️유저 2026-09-23: 「비디오든 이미지든 오디오든 관계없이 법 하나로」 —
/// a trimmed file that is carried brings only its span. For a moving
/// picture the span has to come back as a moving picture this app READS,
/// frame for frame and delay for delay, whatever it was made from (a GIF,
/// an animated WebP). APNG is the one such format it can also WRITE without
/// losing a pixel: lossless, any colour, straight alpha — measured to decode
/// frame for frame with its delays through the engine's own codec.
///
/// Every frame is written whole (no sub-rectangles, no blending), so each
/// one stands on its own exactly as it was decoded.
///
/// 🚨A FRAME IS IN HAND WHILE IT IS PRESSED, AND NO LONGER: [frameAt] is
/// asked for each as its turn comes, [animatedPngPressesAtOnce] of them side
/// by side, in their order — and all of them once more first where they fit
/// a palette ([_coloursOfThemAll]). ↩️The frames came in one list, went to a
/// worker in one message and were deflated there one after another: 🔬36 s
/// for 300 of 960×540 (검증/서피스 12-19, the Surface; card an-animated-
/// picture-is-unrolled-whole-as-it-comes-in).
///
/// ⚠️INDEXED WHEN IT CAN BE. A GIF is at most 256 colours a frame, and its
/// trimmed span is usually far fewer in all; written as RGBA it would come
/// back several times the size of the file it was cut from — the opposite
/// of why it was cut. When every frame together uses 256 colours or fewer
/// the file is a palette (with per-entry alpha), its rows under no filter.
/// Only past that is it RGBA.
///
/// 🚨AN RGBA FRAME'S ROWS GO UNDER THEIR FILTERS ON THE ENGINE
/// (`GpuExport.pngStraight`, `png.wgsl` — the law every PNG this app writes
/// is filtered by), its wait the engine thread's; a worker copies them from
/// where they lie and deflates them. ↩️Till 2026-11-16 the worker filtered
/// them itself, five filters tried on every row in Dart — width × height ×
/// 4 bytes for each kept frame (card
/// the-trimmed-apng-filters-its-rows-in-dart).
///
/// [onProgress] hears the frames looked through for a palette and those
/// pressed, as 0–1 of them together: twice over where they fit one, and as
/// far as the look went where they do not.
Future<void> writeAnimatedPng(
  String path, {
  required int count,
  required Future<AnimatedPngFrame> Function(int index) frameAt,
  void Function(double fraction)? onProgress,
}) async {
  if (count < 1) {
    throw ArgumentError.value(count, 'count', 'an animation needs a frame');
  }
  var looked = 0;
  final colours = await _coloursOfThemAll(
    count,
    frameAt,
    onLooked: () {
      looked += 1;
      onProgress?.call(doneShare(looked, 2 * count));
    },
  );
  final export = colours == null ? await appGpuExportKernels.ready : null;
  late ({int width, int height}) size;
  final pressed = List<TransferableTypedData?>.filled(count, null);
  var done = 0;
  await Turns(animatedPngPressesAtOnce).eachAsItLands<int, TransferableTypedData>(
    [for (var index = 0; index < count; index += 1) index],
    decoded: (index) async {
      final frame = await frameAt(index);
      size = (width: frame.width, height: frame.height);
      return export == null
          ? _indexedPressed(frame, colours!, index)
          : _rgbaPressed(frame, export, index);
    },
    landed: (index, chunks) async {
      pressed[index] = chunks;
      done += 1;
      onProgress?.call(doneShare(looked + done, looked + count));
      return false;
    },
  );
  await _writtenDown(
    path,
    _headOf(size, frames: count, colours: colours),
    pressed.cast(),
  );
}

/// How many frames are pressed side by side ([writeAnimatedPng]). Settable
/// for a measurement.
@visibleForTesting
int animatedPngPressesAtOnce = workersFor(
  Platform.numberOfProcessors,
  ceiling: workerSeats,
);

/// [frame]'s chunks, its rows filtered on [export] and deflated on a worker.
Future<TransferableTypedData> _rgbaPressed(
  AnimatedPngFrame frame,
  GpuExport export,
  int index,
) {
  final (rgba: _, :width, :height, duration: _) = frame;
  final stands = _standingOf(frame, index);
  return export
      .pngStraight(frame.rgba, width, height)
      .lent(
        (rows) => onAWorker(
          () => _chunksOf(
            stands,
            pngDeflated(rows.copyPngRows(width, height, 4)),
            index,
          ),
        ),
      );
}

/// [frame]'s chunks, its pixels the places of their colours in [colours],
/// deflated on a worker.
Future<TransferableTypedData> _indexedPressed(
  AnimatedPngFrame frame,
  List<int> colours,
  int index,
) => onAWorker(
  () => _chunksOf(
    _standingOf(frame, index),
    pngDeflated(pngUnfiltered(_placesOf(frame.rgba, colours), frame.width)),
    index,
  ),
);

/// The number of the [index]th frame's fcTL. The first frame's data is the
/// picture's IDAT, which has none; each after it takes two, its own fcTL's
/// and its data's.
int _sequenceOf(int index) => index == 0 ? 0 : index * 2 - 1;

/// How [frame], the [index]th, stands: its fcTL.
Uint8List _standingOf(AnimatedPngFrame frame, int index) => pngChunk('fcTL', [
  ...pngUint32(_sequenceOf(index)),
  ...pngUint32(frame.width),
  ...pngUint32(frame.height),
  ...pngUint32(0), // x offset
  ...pngUint32(0), // y offset
  ..._delay(frame.duration),
  0, // dispose: none — the next frame covers the canvas whole
  0, // blend: source — no frame leans on the one before it
]);

/// The [index]th frame as the file holds it: how it [stands] ([_standingOf]),
/// then [data], its rows deflated.
TransferableTypedData _chunksOf(Uint8List stands, Uint8List data, int index) =>
    TransferableTypedData.fromList([
      stands,
      if (index == 0)
        pngChunk('IDAT', data)
      else
        pngChunk('fdAT', data, sequence: _sequenceOf(index) + 1),
    ]);

/// What comes before the frames of a file of [frames] of them — a palette's
/// entries leading them, where it is of [colours]; RGBA where of none.
Uint8List _headOf(
  ({int width, int height}) size, {
  required int frames,
  required List<int>? colours,
}) {
  final out = BytesBuilder(copy: false)
    ..add(pngSignature)
    ..add(
      pngHeader(
        width: size.width,
        height: size.height,
        colourType: colours == null ? pngRgba : pngIndexed,
      ),
    )
    ..add(pngChunk('acTL', [...pngUint32(frames), ...pngUint32(0)]));
  if (colours != null) {
    out
      ..add(
        pngChunk('PLTE', [
          for (final colour in colours) ...[
            colour >> 24 & 0xFF,
            colour >> 16 & 0xFF,
            colour >> 8 & 0xFF,
          ],
        ]),
      )
      ..add(pngChunk('tRNS', [for (final colour in colours) colour & 0xFF]));
  }
  return out.takeBytes();
}

/// [head] and [frames] after it, down to the disk at [path] — on a worker,
/// which takes the frames' bytes over: none is copied on the way.
Future<void> _writtenDown(
  String path,
  Uint8List head,
  List<TransferableTypedData> frames,
) => onAWorker(() {
  final file = AppFile.openSync(path, mode: FileMode.write);
  try {
    file.writeFromSync(head);
    for (final frame in frames) {
      file.writeFromSync(frame.materialize().asUint8List());
    }
    file
      ..writeFromSync(pngChunk('IEND', const []))
      ..flushSync();
  } finally {
    file.closeSync();
  }
});

/// Every colour the [count] frames use, in the order they first come, as a
/// PNG palette holds them — or null past 256, where no more is read. Each
/// frame looked through is told to [onLooked].
Future<List<int>?> _coloursOfThemAll(
  int count,
  Future<AnimatedPngFrame> Function(int index) frameAt, {
  required void Function() onLooked,
}) async {
  final each = List<List<int>>.filled(count, const []);
  final all = <int>{};
  final past = await Turns(animatedPngPressesAtOnce)
      .eachAsItLands<int, List<int>?>(
        [for (var index = 0; index < count; index += 1) index],
        decoded: (index) async {
          final (:rgba, width: _, height: _, duration: _) = await frameAt(
            index,
          );
          return _coloursOfOne(rgba);
        },
        landed: (index, colours) async {
          each[index] = colours ?? const [];
          all.addAll(each[index]);
          onLooked();
          return colours == null || all.length > _mostColours;
        },
      );
  return past ? null : <int>{for (final colours in each) ...colours}.toList();
}

/// [_coloursOf] on a worker — handed [rgba] alone: a closure made in
/// [_coloursOfThemAll] would carry its scope over, the frames' reader in it.
Future<List<int>?> _coloursOfOne(Uint8List rgba) =>
    onAWorker(() => _coloursOf(rgba));

/// The most colours a PNG's palette holds.
const _mostColours = 256;

/// The colours of [rgba], in the order they first come — or null past
/// [_mostColours].
List<int>? _coloursOf(Uint8List rgba) {
  final pixels = ByteData.sublistView(rgba);
  final colours = <int>{};
  int? last;
  for (var at = 0; at + 3 < rgba.length; at += 4) {
    final colour = pixels.getUint32(at);
    if (colour == last) {
      continue;
    }
    last = colour;
    if (colours.add(colour) && colours.length > _mostColours) {
      return null;
    }
  }
  return colours.toList();
}

/// [rgba]'s pixels as the places of their colours in [colours], one byte
/// each.
Uint8List _placesOf(Uint8List rgba, List<int> colours) {
  final placeOf = {
    for (final (place, colour) in colours.indexed) colour: place,
  };
  final pixels = ByteData.sublistView(rgba);
  final places = Uint8List(rgba.length ~/ 4);
  int? last;
  var place = 0;
  for (var at = 0; at < places.length; at += 1) {
    final colour = pixels.getUint32(at * 4);
    if (colour != last) {
      last = colour;
      place = placeOf[colour]!;
    }
    places[at] = place;
  }
  return places;
}

/// A frame's delay as fcTL's fraction: milliseconds over a thousand, or —
/// past what sixteen bits of milliseconds can say — whole hundredths.
List<int> _delay(Duration duration) {
  final milliseconds = duration.inMilliseconds;
  if (milliseconds <= 0xFFFF) {
    return [..._u16(milliseconds), ..._u16(1000)];
  }
  final hundredths = (milliseconds / 10).round();
  return [..._u16(hundredths > 0xFFFF ? 0xFFFF : hundredths), ..._u16(100)];
}

Uint8List _u16(int value) =>
    (ByteData(2)..setUint16(0, value)).buffer.asUint8List();
