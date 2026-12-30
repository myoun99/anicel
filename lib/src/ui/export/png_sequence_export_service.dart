import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart' show GpuShown;

import '../../core/path_names.dart';
import '../../core/worker_count.dart';
import 'still_frame_bytes.dart';

/// What one export run did: [processed] tasks were attempted (fewer than the
/// plan when cancelled) and [written] files hit the disk ([renderImage]
/// returning `null` skips the file, e.g. empty cels).
typedef ExportWriteSummary = ({int written, int processed});

/// Asks the engine for what a frame's file needs of it, and answers the
/// rest of the work ([StillPress]) — which asks nothing of the frame: its
/// maker may let it go by then.
typedef ExportImageEncoder = Future<StillPress> Function(GpuShown frame);

/// Streams rendered frames to disk: a frame rendered at a time, a few read
/// off the engine and pressed at once beside it ([pressesAtOnce]), and the
/// files written one after another in the run's order ([_FilesInLine])
/// — so a full-resolution sequence never lives in memory at once. The bytes
/// of the one before are kept until the next is in, to know it by
/// ([_BytesBefore]).
///
/// ↩️A frame was rendered, read, pressed AND written before the next was
/// asked for (card `a-run-of-pictures-is-pressed-one-at-a-time`): the
/// engine and this isolate stood idle while the one worker pressed.
class PngSequenceExportService {
  const PngSequenceExportService();

  /// How many files of a run are read and pressed at once — the machine's
  /// workers,
  /// at most [_pressesCeiling]. Settable for a measurement.
  @visibleForTesting
  static int pressesAtOnce = workersFor(
    Platform.numberOfProcessors,
    ceiling: _pressesCeiling,
  );

  static const _pressesCeiling = 4;

  /// How many bytes of frames read off the engine may wait to be pressed and
  /// written: past that a file waits for the ones before it, however few
  /// they are. Four of an A4 page at 200 dpi are 62 MB; of an A3 page at
  /// 350 dpi, 95 MB each, it is two at once — a tablet has other use for the
  /// rest. Settable for a test.
  @visibleForTesting
  static int mostHeld = 256 << 20;

  /// How many frames every run has encoded (test hook) — a file whose frame
  /// is the one before, handed again, encodes none.
  @visibleForTesting
  static int debugEncodes = 0;

  /// [encoderFor] names the encoder of each file whose bytes are not the
  /// default's — the engine PNG + the sRGB tag ([rgbaPngOf]) — (JPG, a PNG
  /// without alpha, the stills the engine has no writer for, a PSD of its
  /// picture's rows). It is asked a FILE: one run writes files of more
  /// than one format (the Cels tab's cels beside its sheets and
  /// envelopes). A null encoder is the default; a null encode RESULT skips
  /// the file like a null render does.
  ///
  /// ⚠️[renderImage]'s frame is its maker's, held till the frame after it
  /// is asked (`ExportFrameRenderer`, `FramesOfPictures`): the run asks the
  /// engine for what it writes of each before it asks the next, and frees
  /// none.
  ///
  /// [onFile] hears the path of each file as it is written, and [onProgress]
  /// how many are done with. A run that is cancelled, or that a frame or a
  /// file stops, ends once every file whose frame was made by then is in —
  /// none is written after it has answered. A file that fails is the
  /// last: none after it in the run is written.
  ///
  /// 🚨A FILE WHOSE FRAME IS THE ONE BEFORE IT, HANDED AGAIN, IS THE BYTES
  /// BEFORE IT: the frame before itself (a run's frame made of what the
  /// frame before it was made of, `ExportFrameRenderer.stillRun`), under
  /// the same encoder, is neither read back nor encoded again. A video's
  /// frames go to their encoder the same way (`VideoExportService`).
  Future<ExportWriteSummary> exportImages({
    required int count,
    required Future<GpuShown?> Function(int index) renderImage,
    required String Function(int index) fileNameFor,
    required String directoryPath,
    ExportImageEncoder? Function(int index)? encoderFor,
    void Function(int completed, int total)? onProgress,
    void Function(String path)? onFile,
    bool Function()? isCancelled,
  }) async {
    var written = 0;
    var processed = 0;
    final before = _BytesBefore();
    final line = _FilesInLine(atOnce: pressesAtOnce, mostHeld: mostHeld);
    try {
      for (var index = 0; index < count; index += 1) {
        if (isCancelled?.call() ?? false) {
          break;
        }
        final frame = await renderImage(index);
        final held = frame == null ? 0 : frame.width * frame.height * 4;
        await line.roomFor(held);
        final pressed = frame == null
            ? null
            : await before.of(frame, encoderFor?.call(index));
        line.add(held, () async {
          if (await pressed?.call() case final bytes?) {
            final path = await _write(bytes, directoryPath, fileNameFor(index));
            onFile?.call(path);
            written += 1;
          }
          processed += 1;
          onProgress?.call(processed, count);
        });
      }
    } finally {
      await line.allIn();
    }
    return (written: written, processed: processed);
  }

  /// Writes [bytes] as [name] in [directory], and answers the path it was
  /// written at. The folders [name] carries
  /// are made — a cel filed under its cut and its layer — and [directory]
  /// is the caller's, standing: a lone file's is the folder its save window
  /// answered in, around which nothing is made or looked for (H112-Q5: on
  /// macOS that answer is all the sandbox lets the app touch).
  Future<String> _write(
    List<int> bytes,
    String directory,
    String name,
  ) async {
    final file = File('$directory${Platform.pathSeparator}$name');
    if (fileNameOfPath(name) != name) {
      await file.parent.create(recursive: true);
    }
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }
}

/// The files of a run whose frames are needed no more: read and pressed
/// beside each other, and written one after another, in the run's order.
final class _FilesInLine {
  _FilesInLine({required this.atOnce, required this.mostHeld});

  final int atOnce;
  final int mostHeld;

  final Queue<({Future<void> landed, int held})> _line = Queue();
  int _held = 0;
  Future<void> _last = Future.value();

  /// Ends once another file, whose frame is [held] bytes as it is read, may
  /// be pressed beside those in line. Throws what stopped one of them.
  Future<void> roomFor(int held) async {
    while (_line.isNotEmpty &&
        (_line.length >= atOnce || _held + held > mostHeld)) {
      await _first();
    }
  }

  /// [land], run once every file before this one is in — and not at all
  /// where one of them failed.
  void add(int held, Future<void> Function() land) {
    // Told to whoever asks it ([_first]), whenever that is.
    final landed = _last.then((_) => land())..ignore();
    _last = landed;
    _held += held;
    _line.add((landed: landed, held: held));
  }

  /// Ends once no file is in line. Throws what stopped the run.
  Future<void> allIn() async {
    while (_line.isNotEmpty) {
      await _first();
    }
  }

  Future<void> _first() async {
    final (:landed, :held) = _line.removeFirst();
    await landed;
    _held -= held;
  }
}

/// The file of the frame before, being pressed or pressed, and that frame
/// and its encoder — kept to know the next by.
///
/// ⚠️A video's frames keep their pixels the same way (`VideoExportService`'s
/// `_FramePixels`). Two are left apart until a third keeps something of the
/// frame before (the rule of three) — that one makes them one.
final class _BytesBefore {
  GpuShown? _frame;
  ExportImageEncoder? _encode;
  Future<List<int>?>? _bytes;

  /// [frame]'s file bytes as [encode] writes them, or null to write none —
  /// the bytes before, when [frame] is the frame before handed again and
  /// [encode] the encoder before. Answers once [frame] is needed no more
  /// ([StillPress]), the press begun by then.
  Future<StillPress> of(GpuShown frame, ExportImageEncoder? encode) async {
    if (!identical(frame, _frame) || !identical(encode, _encode)) {
      _frame = frame;
      _encode = encode;
      _bytes = null;
      PngSequenceExportService.debugEncodes += 1;
      final press = await (encode ?? rgbaPngOf)(frame);
      // Told in its file's turn, which may be some files away.
      _bytes = press()..ignore();
    }
    final bytes = _bytes!;
    return () => bytes;
  }
}
