import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Pointer, Uint8;
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:gpu_engine/gpu_engine.dart'
    show GpuExport, GpuReadout, GpuShown;
import 'package:image/image.dart' as img;

import '../../core/on_a_worker.dart';
import '../../core/screens_turn.dart';
import '../../native/app_file.dart';
import '../../services/flutter_test_run.dart';
import '../../models/export_format_selection.dart';
import '../../models/project_frame_rate.dart';
import '../../native/qa_video_encoder.dart';
import '../../services/audio/conform_pcm_stream.dart';
import '../../services/media/media_byte_source.dart' show MediaFileBytes;
import 'gif_black_white_quantizer.dart';
import 'gif_octree_quantizer.dart';
import 'png_sequence_export_service.dart' show ExportWriteSummary;
import 'still_frame_bytes.dart' show straightOf;

/// Whether the app writes a movie in [container] itself, with no encoder of
/// the machine's — a GIF ([_GifFile]): no OS encoder and no ffmpeg is asked
/// for one, so every machine writes it.
bool writtenByTheApp(ExportVideoContainer container) =>
    container == ExportVideoContainer.gif;

/// The ABI v21 integers the native encoder speaks (native/video's export,
/// bound by `QaVideoEncoder`).
/// ⛔A movie the app writes itself has none: it is never handed over
/// ([writtenByTheApp]).
extension ExportVideoContainerAbi on ExportVideoContainer {
  int get abiValue => switch (this) {
    ExportVideoContainer.mp4 => 0,
    ExportVideoContainer.mov => 1,
    ExportVideoContainer.gif => throw StateError('the app writes a GIF'),
  };
}

extension ExportVideoCodecAbi on ExportVideoCodec {
  int get abiValue => switch (this) {
    ExportVideoCodec.h264 => 0,
    ExportVideoCodec.h265 => 1,
    ExportVideoCodec.proresProxy => 2,
    ExportVideoCodec.proresLt => 3,
    ExportVideoCodec.prores422 => 4,
    ExportVideoCodec.proresHq => 5,
    ExportVideoCodec.prores4444 => 6,
    ExportVideoCodec.gif => throw StateError('the app writes a GIF'),
  };

  /// The ffmpeg prores_ks profile index (proxy..4444).
  int get proresKsProfile => switch (this) {
    ExportVideoCodec.proresProxy => 0,
    ExportVideoCodec.proresLt => 1,
    ExportVideoCodec.prores422 => 2,
    ExportVideoCodec.proresHq => 3,
    ExportVideoCodec.prores4444 => 4,
    _ => 2,
  };
}

/// Injectable process launcher so tests can stand in for the real ffmpeg.
typedef VideoProcessStarter =
    Future<Process> Function(String executable, List<String> arguments);

Future<Process> _startProcess(String executable, List<String> arguments) =>
    Process.start(executable, arguments);

/// The mix's own past: [samples] frames of the sound just before the frames
/// the movie holds, interleaved as the mix is — or null where there is none
/// to hand, and silence goes there.
///
/// Asked once, by a writer that puts a frame of sound before the mix and
/// says in the movie to play from behind it ([QaVideoEncoder.audioLead] —
/// Windows'; 유저 2026-11-10, board
/// an-mp4-reopened-loses-its-first-9-ms-of-sound-Q2: 「무음, 범위 앞에 소리가
/// 있으면 그 소리」). A mix that starts in the middle of a wave comes back
/// closer behind its own past than behind silence (`export/windows.rs`,
/// `AUDIO_LEAD`).
typedef SoundBefore = Future<Int16List?> Function(int samples);

/// Resolves the OS encoder for this run; null keeps the ffmpeg path.
/// Widget tests must never bind a real encoder — same gate the audio
/// device uses.
typedef VideoEncoderResolver = QaVideoEncoder? Function();

QaVideoEncoder? _defaultEncoderResolver() =>
    underFlutterTest
    ? null
    : QaVideoEncoder.instance;

/// A video export failure with a user-presentable [message] (missing ffmpeg,
/// non-zero exit); the dialog shows it verbatim.
class VideoExportException implements Exception {
  const VideoExportException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Encodes rendered frames into an H.264/AAC MP4.
///
/// The OS encoder carries the run when it can (AUDIO-PRO R7): Media
/// Foundation on Windows, AVAssetWriter on Apple, NDK MediaCodec on
/// Android — hardware-backed, nothing to install, and the only path a
/// tablet has. RGBA goes straight in; no PNG encode, no pipe.
///
/// The ffmpeg pipe remains as the FALLBACK — Linux, an old binary, or an
/// OS whose encoder refuses the job. It must be installed and on PATH (or
/// injected via [executable]). Either path finalizes a playable partial
/// on cancel instead of leaving a corrupt file.
///
/// A GIF is neither's: the app writes it on every machine ([_GifFile]).
///
/// ONE loop walks the frames whichever of the two takes them
/// ([exportVideo]): the first frame that renders says how large the movie
/// is, the first sink that takes a job that size is opened with it
/// ([_openSink]), and every frame after goes into that sink.
class VideoExportService {
  const VideoExportService({
    this.executable = 'ffmpeg',
    this.processStarter = _startProcess,
    this.encoderResolver = _defaultEncoderResolver,
  });

  final String executable;
  final VideoProcessStarter processStarter;
  final VideoEncoderResolver encoderResolver;

  /// How many frames have been read back off the GPU (test hook) — a frame
  /// that is the picture before it is not ([_FramePixels]).
  @visibleForTesting
  static int debugReadbacks = 0;

  /// Builds the full ffmpeg argument list for the codec matrix (EX4):
  /// MP4 = libx264/libx265 (the confirmed software H.265), MOV = libx264
  /// or prores_ks with the profile per flavor — 4444 in 10-bit 4:4:4,
  /// with alpha when asked. ProRes carries PCM (the delivery convention);
  /// the H.26x containers carry AAC.
  ///
  /// Audio, when present, arrives as ONE finished WAV ([audioMixPath]) —
  /// already mixed by the same mixer that carries playback (EXPORT-AUDIO
  /// round); ffmpeg only transcodes it.
  ///
  /// The even-dimension pad H.264/H.265 require gains white pixels —
  /// TRANSPARENT ones under alpha, where a paper hairline would read as
  /// content. The rate goes out as ffmpeg's own fraction (`24000/1001`).
  ///
  /// The container is [outputFilePath]'s: ffmpeg muxes by the extension,
  /// which the export dialog names from the container it was given.
  ///
  /// The frames arrive RAW — [width]×[height] of RGBA, a frame after a
  /// frame with nothing between them, so the size is said here because the
  /// stream cannot say it. ↩️They arrived as PNGs (`image2pipe`): every
  /// frame was deflated here and inflated there for a picture that lives
  /// only as long as the pipe — a cost the OS encoder's road never paid
  /// (F-289, 유저 2026-10-05: 「비디오 출력하는데 너무 느린데? mp4도 느리고
  /// mov의 첫번째 코덱도 느렸음」).
  @visibleForTesting
  static List<String> buildFfmpegArguments({
    required ProjectFrameRate frameRate,
    required String outputFilePath,
    required int width,
    required int height,
    String? audioMixPath,
    ExportVideoCodec codec = ExportVideoCodec.h264,
    bool alpha = false,
    int bitrateBps = 0,
  }) {
    final keepAlpha = codec.supportsAlpha && alpha;
    final padFilter =
        'pad=ceil(iw/2)*2:ceil(ih/2)*2:color=${keepAlpha ? 'black@0.0' : 'white'}';
    final video = <String>[
      ..._videoCodecArguments(
        codec: codec,
        keepAlpha: keepAlpha,
        bitrateBps: bitrateBps,
      ),
      '-vf',
      padFilter,
    ];
    final audioCodec = codec.isProRes ? 'pcm_s16le' : 'aac';
    final args = <String>[
      '-y',
      '-f',
      'rawvideo',
      '-pixel_format',
      'rgba',
      '-video_size',
      '${width}x$height',
      '-framerate',
      frameRate.ffmpegRateArgument,
      '-i',
      '-',
    ];
    if (audioMixPath == null) {
      return args..addAll([...video, outputFilePath]);
    }
    return args..addAll([
      '-i',
      audioMixPath,
      '-map',
      '0:v',
      '-map',
      '1:a',
      ...video,
      '-c:a',
      audioCodec,
      '-shortest',
      outputFilePath,
    ]);
  }

  /// The codec's own half of the argument list: which encoder, which pixel
  /// format, and how the rate is asked for. ProRes carries its profile and
  /// the 10-bit 4:4:4 flavors (alpha only in 4444); the H.26x pair take a
  /// bitrate when one was asked for and a per-codec CRF otherwise.
  static List<String> _videoCodecArguments({
    required ExportVideoCodec codec,
    required bool keepAlpha,
    required int bitrateBps,
  }) => [
    if (codec.isProRes) ...[
      '-c:v',
      'prores_ks',
      '-profile:v',
      '${codec.proresKsProfile}',
      '-vendor',
      'apl0',
      '-pix_fmt',
      if (codec == ExportVideoCodec.prores4444)
        if (keepAlpha) 'yuva444p10le' else 'yuv444p10le'
      else
        'yuv422p10le',
    ] else ...[
      '-c:v',
      if (codec == ExportVideoCodec.h265) 'libx265' else 'libx264',
      '-pix_fmt',
      'yuv420p',
      if (bitrateBps > 0) ...[
        '-b:v',
        '$bitrateBps',
      ] else ...[
        '-crf',
        if (codec == ExportVideoCodec.h265) '20' else '18',
      ],
    ],
  ];

  /// Walks the [count] frames into the movie at [outputFilePath].
  ///
  /// Each frame is made on the engine and stays its maker's ([renderFrame]:
  /// the renderer holds one until the frame after the next is asked —
  /// `ExportFrameRenderer`'s held frames): the sink has asked the engine for
  /// what it writes of it before the next is asked, and lets go of none.
  ///
  /// 🚨THE NEXT FRAME IS MADE WHILE THE LAST ONE'S BYTES ARE ON THEIR WAY
  /// INTO THE FILE ([_FrameSink.asked]), one frame ahead and no more: the
  /// engine reads a frame in the turn it was asked in, and the sink takes
  /// the frames in their order. ↩️Each was read and written before the next
  /// was asked for, so the engine stood through every read's crossing and
  /// every write (card an-exports-frames-take-the-gpus-memory-anew-each,
  /// 2026-12-30).
  ///
  /// The movie is the size of the first frame that renders
  /// ([_firstRenderedFrame]), and every frame after it is held to that: a
  /// raw frame of another size would be read at this one by whichever sink
  /// has the run — its pixels sliding across every frame behind it, or
  /// bytes read past its end.
  ///
  /// ↩️Each sink walked the frames for itself, and the OS encoder's walk
  /// rendered the first frame to learn whether the OS would take the job —
  /// so a job it refused (every MOV on Windows) rendered that frame again
  /// for ffmpeg.
  Future<ExportWriteSummary> exportVideo({
    required int count,
    required Future<GpuShown?> Function(int index) renderFrame,
    required String outputFilePath,
    required ProjectFrameRate frameRate,
    String? audioMixPath,
    SoundBefore? soundBefore,
    ExportVideoContainer container = ExportVideoContainer.mp4,
    ExportVideoCodec codec = ExportVideoCodec.h264,
    bool alpha = false,
    int bitrateBps = 0,
    ExportGifSettings gif = const ExportGifSettings(),
    void Function(int completed, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (count <= 0) {
      return (written: 0, processed: 0);
    }
    final probe = await _firstRenderedFrame(
      count: count,
      renderFrame: renderFrame,
      onProgress: onProgress,
      isCancelled: isCancelled,
    );
    var processed = probe.processed;
    var index = probe.nextIndex;
    if (probe.cancelled) {
      return (written: 0, processed: processed);
    }
    final first = probe.frame;
    if (first == null) {
      // Nothing rendered at all: no frame says how large the movie is, so
      // there is no encoder to open.
      throw const VideoExportException('video export: nothing rendered');
    }
    final width = first.width;
    final height = first.height;
    final sink = await _openSink(
      width: width,
      height: height,
      outputFilePath: outputFilePath,
      frameRate: frameRate,
      audioMixPath: audioMixPath,
      soundBefore: soundBefore,
      container: container,
      codec: codec,
      alpha: alpha,
      bitrateBps: bitrateBps,
      gif: gif,
      isCancelled: isCancelled,
    );
    var abandoned = false;

    /// The frame last asked of the sink, on its way in.
    var going = Future<bool>.value(true);

    /// Ends a run that cannot go on: [why], or what the sink says of it —
    /// once nothing is on its way into it.
    Future<Never> giveUp([String? why]) async {
      abandoned = true;
      await _over(going);
      final said = await sink.abandon();
      throw VideoExportException(why ?? said);
    }

    /// [frame] on its way into the sink, behind the one before it — or
    /// false, and left out, where Cancel was heard before that one was in:
    /// its encoder may not have taken it, and is handed nothing more.
    Future<bool> put(GpuShown frame) async {
      final write = sink.asked(frame);
      if (!await going) {
        await giveUp();
      }
      if (isCancelled?.call() ?? false) {
        return false;
      }
      going = write()..ignore();
      return true;
    }

    var cancelled = false;
    try {
      going = sink.asked(first)()..ignore();
      while (index < count) {
        // Between the frame just taken and the next — so a press on Cancel
        // during it is heard at once.
        //
        // 🚨A frame that is the picture before it asks nothing of the
        // engine: the renderer hands it again and the sink puts in the
        // bytes it read then. So a run of them is nothing but this walk's
        // own loop, and a loop that waits for nothing lets nothing else in
        // — the bar would stand still and Cancel go unheard for the length
        // of the hold, where every frame used to wait on a raster and gave
        // the turn without meaning to.
        await theScreensTurn();
        if (isCancelled?.call() ?? false) {
          cancelled = true;
          break;
        }
        final frame = await renderFrame(index);
        index += 1;
        if (frame != null) {
          if (frame.width != width || frame.height != height) {
            await giveUp(
              'video export: frame $index is ${frame.width}x${frame.height} '
              'in a movie of ${width}x$height',
            );
          }
          if (!await put(frame)) {
            cancelled = true;
            break;
          }
        }
        processed += 1;
        onProgress?.call(processed, count);
      }
      if (!await going) {
        await giveUp();
      }
    } on Object {
      // ⛔A run ends ONE of two ways ([_FrameSink]) — and one a frame threw
      // in, made or taken (the engine refused it, or lost its device), is
      // abandoned too, the error going on as it was.
      if (!abandoned) {
        await _over(going);
        await sink.abandon();
      }
      rethrow;
    }
    await sink.finish(cancelled: cancelled);
    return (written: sink.written, processed: processed);
  }

  /// Ends with [going], however that does.
  static Future<void> _over(Future<bool> going) =>
      going.then<void>((_) {}, onError: (_) {});

  /// The FIRST frame that renders, and how far the run got finding it.
  ///
  /// ⚠️Its size is the geometry the encoder opens with, so the search
  /// cannot be skipped: a leading gap renders null and would open the
  /// encoder at nothing. A null [frame] with [cancelled] false means the
  /// whole range rendered nothing.
  Future<({GpuShown? frame, int nextIndex, int processed, bool cancelled})>
  _firstRenderedFrame({
    required int count,
    required Future<GpuShown?> Function(int index) renderFrame,
    required void Function(int completed, int total)? onProgress,
    required bool Function()? isCancelled,
  }) async {
    var processed = 0;
    var index = 0;
    while (index < count) {
      if (isCancelled?.call() ?? false) {
        return (
          frame: null,
          nextIndex: index,
          processed: processed,
          cancelled: true,
        );
      }
      final frame = await renderFrame(index);
      index += 1;
      processed += 1;
      onProgress?.call(processed, count);
      if (frame != null) {
        return (
          frame: frame,
          nextIndex: index,
          processed: processed,
          cancelled: false,
        );
      }
    }
    return (
      frame: null,
      nextIndex: index,
      processed: processed,
      cancelled: false,
    );
  }

  /// The first sink that takes a movie of [width]×[height]: the app's own
  /// writer for a movie it writes itself ([writtenByTheApp]), else the OS
  /// encoder when this machine has one and it accepts the job, the ffmpeg
  /// pipe otherwise.
  Future<_FrameSink> _openSink({
    required int width,
    required int height,
    required String outputFilePath,
    required ProjectFrameRate frameRate,
    required String? audioMixPath,
    required SoundBefore? soundBefore,
    required ExportVideoContainer container,
    required ExportVideoCodec codec,
    required bool alpha,
    required int bitrateBps,
    required ExportGifSettings gif,
    required bool Function()? isCancelled,
  }) async {
    if (writtenByTheApp(container)) {
      return _GifFile.open((
        path: outputFilePath,
        width: width,
        height: height,
        numerator: frameRate.numerator,
        denominator: frameRate.denominator,
        look: gif,
        alpha: alpha,
      ));
    }
    final encoder = encoderResolver();
    if (encoder != null && encoder.isSupported) {
      // The mix is the WAV the dialog wrote
      // ([ConformPcmStreamReader.overWav16]).
      final audio = audioMixPath == null
          ? null
          : ConformPcmStreamReader.overWav16(MediaFileBytes(audioMixPath));
      final sampleRate = audio?.sampleRate ?? 0;
      final channels = audio?.channels ?? 0;
      // 🔬Opened here it held the UI isolate 90 to 220 ms on Surface, the OS
      // finding and starting its H.264 encoder at 1920×1080 — the bar stood
      // still on the export's first moment (2026-12-19, card
      // the-export-sound-blocks-the-ui-isolate). The one writer is the
      // process's, not an isolate's, and takes its calls from any thread, so
      // the run writes into it from here — a trimmed piece is written whole
      // on a worker (`writeMovieSpan`).
      final opened = await onAWorker(
        () => encoder.open(
          path: outputFilePath,
          width: width,
          height: height,
          fpsNumerator: frameRate.numerator,
          fpsDenominator: frameRate.denominator,
          sampleRate: sampleRate,
          channels: channels,
          container: container.abiValue,
          codec: codec.abiValue,
          alpha: alpha,
          bitrateBps: bitrateBps,
        ),
      );
      if (opened) {
        return _OsEncoderFeed(
          encoder: encoder,
          audio: audio,
          soundBefore: soundBefore,
          frameRate: frameRate,
          isCancelled: isCancelled,
        );
      }
      // The OS could not take the job (an N-edition Windows with no codec
      // pack, MOV/ProRes on Windows, a refused format) — the ffmpeg pipe
      // below still can.
    }
    final Process process;
    try {
      process = await processStarter(
        executable,
        buildFfmpegArguments(
          frameRate: frameRate,
          outputFilePath: outputFilePath,
          width: width,
          height: height,
          audioMixPath: audioMixPath,
          codec: codec,
          alpha: alpha,
          bitrateBps: bitrateBps,
        ),
      );
    } on ProcessException {
      throw const VideoExportException(
        'ffmpeg not found — install FFmpeg and make sure it is on PATH.',
      );
    }
    return _FfmpegPipe(process);
  }

  /// Reads the process's stderr into [into], keeping only the TAIL: ffmpeg
  /// logs a lot and only the last lines explain a failure. Never throws —
  /// a stream that dies with the process must not replace the real error.
  static Future<void> _drainStderrTail(
    Process process, {
    required StringBuffer into,
  }) => process.stderr
      .transform(utf8.decoder)
      .forEach((chunk) {
        into.write(chunk);
        const cap = 4000;
        if (into.length > cap * 2) {
          final kept = into.toString();
          into
            ..clear()
            ..write(kept.substring(kept.length - cap));
        }
      })
      .catchError((Object _) {});

  /// The last three non-empty lines of [tail] — what a failed ffmpeg run
  /// says, without the hundred lines of banner in front of it.
  static String _lastLinesOf(StringBuffer tail) {
    final text = tail.toString().trim();
    if (text.isEmpty) {
      return 'no ffmpeg output';
    }
    return (text.split('\n')..removeWhere((line) => line.trim().isEmpty))
        .reversed
        .take(3)
        .toList()
        .reversed
        .join('\n');
  }
}

/// What a sink writes of the frame it took last, read off the GPU by
/// [_read] — the conversion its writer takes, made on the engine before the
/// readback (gpu-export-path ①⑶).
///
/// 🚨A FRAME THAT IS THE PICTURE BEFORE IT IS NOT READ BACK. The renderer
/// hands such a frame as the SAME frame (`ExportFrameRenderer`'s held
/// frames), and one frame is one set of bytes — so they go in again as
/// they were read. Nothing here decides that two pictures look alike.
///
/// ↩️Every frame was read back (F-289, measured 2026-10-07: 27 ms a frame
/// of 960×540 beside 5.5 ms for the OS encoder to take it — on a film
/// where four frames in five are the frame before them).
///
/// ⚠️A picture file's bytes are kept the same way, by the image sequence's
/// writer (`PngSequenceExportService`'s `_BytesBefore`, 2026-10-13). Two
/// are left apart until a third keeps something of the image before (the
/// rule of three) — that one makes them one.
class _FramePixels<T extends Object> {
  _FramePixels(this._read);

  /// 🚨Asks the engine for all it reads of the frame before it waits for any
  /// of it: the frame may be let go of behind that ([_FrameSink.asked]).
  final Future<T> Function(GpuShown frame) _read;

  GpuShown? _frame;
  Future<T>? _pixels;

  /// What was read of the frame last asked for; none before the first.
  Future<T>? get last => _pixels;

  /// What [_read] reads of [frame], asked for as this returns — and [frame]
  /// is known from here on, to know the next frame by. By its identity
  /// alone: it is its maker's, and nothing here reads it again or lets go
  /// of it.
  Future<T> of(GpuShown frame) {
    if (_pixels case final pixels? when identical(frame, _frame)) {
      return pixels;
    }
    VideoExportService.debugReadbacks += 1;
    final read = _read(frame)..ignore();
    _frame = frame;
    return _pixels = read;
  }
}

/// Where one run's frames go, once it is known how large they are: the OS
/// encoder ([_OsEncoderFeed]), the ffmpeg pipe ([_FfmpegPipe]), or the
/// app's own GIF ([_GifFile]).
///
/// A run ends ONE of two ways — [finish] or [abandon] — so nothing can ask
/// a sink to end a run that both failed and was cancelled.
abstract interface class _FrameSink {
  /// How many frames have gone in.
  int get written;

  /// Asks the engine for what it writes of [frame] — its maker's, let go of
  /// by nobody here and needed no more once this has answered — and answers
  /// what writes that: called in the frames' order, each once the one before
  /// it is in. False means the sink can take no more; the run is
  /// [abandon]ed.
  Future<bool> Function() asked(GpuShown frame);

  /// Ends a run that reached its end or was [cancelled]: the file is
  /// finalized, and a cancelled run keeps the playable partial it got to.
  /// Throws when the file did not come out and nobody cancelled.
  Future<void> finish({required bool cancelled});

  /// Ends a run that cannot go on, and answers what the sink has to say
  /// about it.
  Future<String> abandon();
}

/// What an OS-encoder run reads of a frame ([_FramePixels]) and how the
/// writer takes that from where it lies.
typedef _EncoderFeed = ({
  _FramePixels<GpuReadout> pixels,
  Future<bool> Function(Pointer<Uint8> lies) write,
});

/// [readout], once it is mapped — or refused, which it says as its bytes are
/// asked for ([GpuReadout.lies]).
Future<GpuReadout> _mapped(GpuReadout readout) async {
  await readout.mapping();
  return readout;
}

/// The A/V feed of one OS-encoder run: how many video frames have gone
/// in, and how much audio the timeline owes for them.
///
/// 🚨THE TWO CURSORS MOVE TOGETHER. The audio target is read from the
/// written frame count through the SAME `frameToSample` pairing the clock
/// uses, so A and V cannot come to disagree about where a frame sits.
class _OsEncoderFeed implements _FrameSink {
  _OsEncoderFeed({
    required this.encoder,
    required this.audio,
    required this.soundBefore,
    required this.frameRate,
    required this.isCancelled,
  });

  final QaVideoEncoder encoder;
  final ConformPcmStreamReader? audio;

  /// What the frame before [audio] holds, where the caller has it
  /// ([_fillTheLead]).
  final SoundBefore? soundBefore;
  final ProjectFrameRate frameRate;

  /// Whether the run was cancelled, asked while the encoder is waited for:
  /// a run that was stops feeding it there and is ended with what went in
  /// ([VideoExportService.exportVideo]).
  final bool Function()? isCancelled;

  @override
  int written = 0;
  int _audioCursor = 0;

  /// Exactly what the encoder takes, and how it is handed over: the GPU
  /// engine's NV12 where the writer takes it ([QaVideoEncoder.nv12Frame] —
  /// every H.26x writer, gpu-export-path ⑶), and otherwise the frame's own
  /// premultiplied rows, which the writer converts itself (ProRes).
  ///
  /// 🚨THE WRITER COPIES THEM FROM WHERE THE ENGINE MAPPED THEM, and nothing
  /// else copies them. ↩️They were copied out of the engine into a list,
  /// and out of the list for the writer to copy: 🔬4 to 5.5 ms of a frame's
  /// 8, on the isolate the window is drawn on (2340×1654 to an MP4, the
  /// Surface, release, 2026-12-30 — card a-movie-waits-for-each-frames-
  /// write-before-it-makes-the-next).
  late final _EncoderFeed _feed = switch (encoder.nv12Frame) {
    null => (
      pixels: _FramePixels((frame) => _mapped(frame.export.read(frame))),
      write: (lies) => encoder.writeFrame(lies, leaveOff: isCancelled),
    ),
    (:final width, :final height) => _nv12Feed(width, height),
  };

  /// The NV12 [QaVideoEncoder.nv12Frame] says, made on the engine and
  /// handed as made.
  _EncoderFeed _nv12Feed(int width, int height) {
    final stride = GpuExport.nv12RowBytes(width);
    return (
      pixels: _FramePixels(
        (frame) => _mapped(
          frame.export.nv12(
            frame,
            frame.width,
            frame.height,
            frameWidth: width,
            frameHeight: height,
            stride: stride,
          ),
        ),
      ),
      write: (lies) =>
          encoder.writeNv12At(lies, stride: stride, leaveOff: isCancelled),
    );
  }

  /// The picture the encoder was last handed: kept, as the next frame may
  /// be it again ([_FramePixels]), till one that is not is written or the
  /// run is over ([_letGo]).
  GpuReadout? _in;

  /// Writes [frame] and the audio that now owes for it. False means the
  /// encoder refused something and the run is over.
  @override
  Future<bool> Function() asked(GpuShown frame) {
    final pixels = _feed.pixels.of(frame);
    return () async => _write(await pixels);
  }

  Future<bool> _write(GpuReadout picture) async {
    if (!identical(picture, _in)) {
      _in?.free();
      _in = picture;
    }
    // Before the first frame, and so before any of its sound.
    if (written == 0 && !await _fillTheLead()) {
      return false;
    }
    if (!await _feed.write(picture.lies)) {
      return false;
    }
    written += 1;
    return _feedAudioUpTo(written);
  }

  /// Fills the frame the writer puts before the mix with the mix's own
  /// past ([soundBefore]). The writer's silence stays where the caller has
  /// none to hand, where the movie has no sound, and where the writer puts
  /// no frame ([QaVideoEncoder.audioLead]). False means the encoder refused
  /// what it was handed and the run is over.
  Future<bool> _fillTheLead() async {
    final before = soundBefore;
    final reader = audio;
    final samples = encoder.audioLead;
    if (before == null || reader == null || samples == 0) {
      return true;
    }
    final lead = await before(samples);
    return lead == null ||
        await encoder.writeLead(lead, lead.length ~/ reader.channels);
  }

  /// Frees what is mapped still: the picture last written, and one asked
  /// for behind it that never was — Cancel was heard, or the run went on it.
  void _letGo() {
    _in?.free();
    unawaited(
      _feed.pixels.last?.then((asked) {
        if (!identical(asked, _in)) {
          asked.free();
        }
      }),
    );
  }

  /// A CANCELLED run finalizes a playable partial — the pipe path's
  /// behavior, kept.
  @override
  Future<void> finish({required bool cancelled}) async {
    _letGo();
    if (!await encoder.finish() && !cancelled) {
      final detail = encoder.lastError;
      throw VideoExportException(
        detail.isEmpty ? 'video export: the MP4 failed to finalize' : detail,
      );
    }
  }

  /// A failed feed aborts the file.
  @override
  Future<String> abandon() async {
    _letGo();
    final detail = encoder.lastError;
    encoder.abort();
    return detail.isEmpty ? 'video export: the OS encoder failed' : detail;
  }

  Future<bool> _feedAudioUpTo(int frames) async {
    final reader = audio;
    if (reader == null) {
      return true;
    }
    final target = frameRate.frameToSample(frames, reader.sampleRate);
    while (_audioCursor < target) {
      // As the mix wrote them ([ConformPcmStreamReader.readInt16Window]).
      final window = reader.readInt16Window(
        _audioCursor,
        math.min(target - _audioCursor, 65536),
      );
      // ⚠️Untested (2026-09-05): the end-to-end encoder test's mix always
      // outlasts its frames, so the pad never fires and mutating it away
      // stays green. It needs a WAV shorter than the video.
      if (window.samples.isEmpty) {
        return _padSilenceTo(target, reader.channels);
      }
      final frameCount = window.samples.length ~/ reader.channels;
      if (!await encoder.writeAudio(
        window.samples,
        frameCount,
        leaveOff: isCancelled,
      )) {
        return false;
      }
      _audioCursor += frameCount;
    }
    return true;
  }

  /// Past the WAV's end (a cancelled mix, a rounding tail): pad with
  /// silence rather than starving the encoder.
  Future<bool> _padSilenceTo(int target, int channels) async {
    final missing = target - _audioCursor;
    if (!await encoder.writeAudio(
      Int16List(missing * channels),
      missing,
      leaveOff: isCancelled,
    )) {
      return false;
    }
    _audioCursor = target;
    return true;
  }
}

/// A GIF the app writes itself ([writtenByTheApp], I-152): its pictures are
/// cut to a palette of their own on a worker isolate, a picture at a time,
/// so the window goes on drawing — and Cancel is heard — while they are.
///
/// A picture HELD over frames goes in ONCE, shown as long as it is held:
/// the frame that is the picture before it is the same bytes
/// ([_FramePixels]), never two pictures found to look alike.
class _GifFile implements _FrameSink {
  _GifFile._(
    this._isolate,
    this._port,
    this._answers,
    this._requests, {
    required bool alpha,
  }) : _alpha = alpha;

  /// Starts the worker that writes [gif], and waits until it listens.
  static Future<_GifFile> open(_Gif gif) async {
    final port = ReceivePort();
    final isolate = await Isolate.spawn(
      _writeGif,
      (answers: port.sendPort, gif: gif),
      onError: port.sendPort,
      onExit: port.sendPort,
    );
    final answers = StreamIterator<Object?>(port);
    final listening = await answers.moveNext() ? answers.current : null;
    if (listening is! SendPort) {
      isolate.kill();
      port.close();
      throw const VideoExportException('GIF: the writer did not start');
    }
    return _GifFile._(isolate, port, answers, listening, alpha: gif.alpha);
  }

  final Isolate _isolate;
  final ReceivePort _port;
  final StreamIterator<Object?> _answers;
  final SendPort _requests;

  /// Whether the GIF keeps a clear colour ([_Gif.alpha]).
  final bool _alpha;

  /// A picture as the GIF takes it, from the engine: its colours with the
  /// alpha cut — at [_gifClearUnder] where the GIF keeps a clear colour,
  /// nowhere where it keeps none —, each pixel left whole in the colour it
  /// was laid with, and the pixels under the cut (over_ground.wgsl,
  /// clear.wgsl): three bytes and a bit a pixel.
  late final _FramePixels<_GifPixels> _pixels = _FramePixels((frame) async {
    final rgb = frame.export
        .overGround(
          frame,
          frame.width,
          frame.height,
          0,
          cut: _alpha ? _gifClearUnder : 0,
        )
        .take();
    final clear = _alpha
        ? frame.export
              .clear(frame, frame.width, frame.height, _gifClearUnder)
              .take()
        : null;
    // Together, so where both fail neither fails unheard.
    final read = await Future.wait([rgb, ?clear]);
    return _GifPixels(rgb: read.first, clear: read.elementAtOrNull(1));
  });

  /// The picture last sent: a frame that hands it again is that picture,
  /// held.
  _GifPixels? _sent;

  /// What the worker said when it could not go on.
  String? _complaint;

  @override
  int written = 0;

  /// [message] to the worker, and its answer: true when it did what was
  /// asked; anything else says why not — its error, or null once it has
  /// stopped.
  Future<bool> _ask(Object message) async {
    _requests.send(message);
    final answer = await _answers.moveNext() ? _answers.current : null;
    if (answer == true) {
      return true;
    }
    _complaint = 'GIF: ${answer ?? 'the writer stopped'}';
    return false;
  }

  @override
  Future<bool> Function() asked(GpuShown frame) {
    final pixels = _pixels.of(frame);
    return () async => _write(await pixels);
  }

  Future<bool> _write(_GifPixels pixels) async {
    if (!identical(pixels, _sent)) {
      _sent = pixels;
      final _GifPixels(:rgb, :clear) = pixels;
      final picture = (
        TransferableTypedData.fromList([rgb]),
        clear == null ? null : TransferableTypedData.fromList([clear]),
      );
      if (!await _ask((picture, written))) {
        return false;
      }
    }
    written += 1;
    return true;
  }

  /// A CANCELLED run writes the frames it got to, as a movie's other sinks
  /// finalize a playable partial.
  @override
  Future<void> finish({required bool cancelled}) async {
    final done = await _ask((null, written));
    _close();
    if (!done && !cancelled) {
      throw VideoExportException(_complaint!);
    }
  }

  @override
  Future<String> abandon() async {
    _close();
    return _complaint ?? 'GIF: the writer failed';
  }

  void _close() {
    _isolate.kill();
    _port.close();
  }
}

/// The GIF a [_GifFile] writes: where, how large, at what rate, what it is
/// asked of ([ExportGifSettings]), and whether it keeps a clear colour —
/// the format's channels ([ExportFormatSelection.wantsAlpha]).
typedef _Gif = ({
  String path,
  int width,
  int height,
  int numerator,
  int denominator,
  ExportGifSettings look,
  bool alpha,
});

/// What [_writeGif] is started with.
typedef _GifJob = ({SendPort answers, _Gif gif});

/// A picture of a GIF as the engine reads it back ([_GifFile._pixels]):
/// three bytes a pixel, and where the GIF keeps a clear colour a bit a
/// pixel for the clear ones — pixel i bit i % 8 of byte i ~/ 8.
///
/// 🚨AN OBJECT, BECAUSE A HELD FRAME IS TOLD BY IDENTITY
/// ([_GifFile._sent]). ↩️It was a record, and a record has no identity to
/// ask: compiled ahead of time `identical` said no to the very picture, so
/// a held frame was sent to the writer again (H108's measure found the
/// shape, 2026-11-30; the JIT the tests run in said yes).
final class _GifPixels {
  _GifPixels({required this.rgb, required this.clear});
  final Uint8List rgb;
  final Uint8List? clear;
}

/// [_GifPixels] on its way to [_writeGif].
typedef _GifPicture = (TransferableTypedData, TransferableTypedData?);

/// A pixel under half covered is the GIF's clear colour, the rest whole
/// (`_gifPictureWithClear`'s call).
const int _gifClearUnder = 128;

/// The shortest a GIF can show a picture as it was meant: browsers show a
/// delay of 0 or 1 hundredth as ten, so a picture the film holds for less
/// is let go and the next takes its time — the film keeps its length.
const int _gifShortestDelay = 2;

/// The worker of a [_GifFile]: takes a picture and the frame it starts on
/// — or no picture and the frame the film ends before, then writes the
/// file — and answers each with true, or why not.
Future<void> _writeGif(_GifJob job) async {
  final gif = job.gif;
  final requests = ReceivePort();
  job.answers.send(requests.sendPort);
  // Each picture comes with its palette ([_gifPictureOf]): the encoder
  // packs it as it is.
  final encoder = img.GifEncoder(repeat: _gifLoopCountOf(gif.look.plays));
  // A frame's start in hundredths of a second, as the GIF counts time: a
  // frame of 24 fps is 4.17, so the delays run 4 4 4 5 and add up.
  int hundredths(int frame) =>
      (frame * 100 * gif.denominator / gif.numerator).round();
  img.Image? held;
  var heldFrom = 0;
  await for (final request in requests) {
    final (picture, frame) = request as (_GifPicture?, int);
    final shown = held == null ? 0 : hundredths(frame) - hundredths(heldFrom);
    if (picture == null) {
      if (held != null) {
        encoder.addFrame(held, duration: math.max(shown, _gifShortestDelay));
      }
      final bytes = encoder.finish();
      if (bytes != null) {
        AppFile.writeAsBytesSync(
          gif.path,
          gif.look.plays == 1 ? _playedOnce(bytes) : bytes,
          flush: true,
        );
      }
      job.answers.send(bytes != null ? true : 'nothing to write');
      requests.close();
      return;
    }
    if (held == null) {
      heldFrom = frame;
    } else if (shown >= _gifShortestDelay) {
      encoder.addFrame(held, duration: shown);
      heldFrom = frame;
    }
    final (rgb, clear) = picture;
    held = _gifPictureOf(rgb.materialize(), clear?.materialize(), gif);
    job.answers.send(true);
  }
}

/// The loop count that plays a film [plays] times, zero forever: a player
/// plays a GIF once more than its count says — 1 is twice.
int _gifLoopCountOf(int plays) => plays == 0 ? 0 : plays - 1;

/// [bytes] with no loop block: a GIF without one plays once, where every
/// count it could say plays it more. The encoder writes the block right
/// after the 13 bytes of the header and the screen — it writes no table of
/// its own there.
Uint8List _playedOnce(Uint8List bytes) {
  const at = 13;
  const length = 19;
  if (bytes[at] != 0x21 || bytes[at + 1] != 0xFF) {
    throw StateError('no loop block where the encoder writes one');
  }
  return Uint8List.fromList([
    ...bytes.sublist(0, at),
    ...bytes.sublist(at + length),
  ]);
}

/// The picture of [colours] cut to [gif]'s palette ([ExportGifSettings]).
///
/// Where the GIF keeps a clear colour ([_Gif.alpha]) the pixels [clearBits]
/// marks — under half covered — are that colour ([_gifPictureWithClear]);
/// a movie the app writes is opaque otherwise, and the channel is left
/// out. ↩️The worker cut the alpha and parted the colours itself, from the
/// frame's straight RGBA: the engine does both before the readback
/// ([_GifFile._pixels]).
img.Image _gifPictureOf(ByteBuffer colours, ByteBuffer? clearBits, _Gif gif) {
  final rgb = colours.asUint8List();
  final count = gif.width * gif.height;
  final clear = Uint8List(count);
  var clearCount = 0;
  if (clearBits != null) {
    final bits = clearBits.asUint8List();
    for (var pixel = 0; pixel < count; pixel += 1) {
      if ((bits[pixel >> 3] >> (pixel & 7)) & 1 == 1) {
        clear[pixel] = 1;
        clearCount += 1;
      }
    }
  }
  if (clearCount > 0) {
    return _gifPictureWithClear(rgb, clear, count - clearCount, gif);
  }
  final picture = _rgbPicture(rgb, gif.width, gif.height);
  return img.ditherImage(
    picture,
    quantizer: _gifQuantizerOf(picture, gif.look, gif.look.colors),
    kernel: _gifKernelOf(gif.look.dither),
  );
}

/// [rgb]'s picture with its [clear] pixels a clear colour: the palette is
/// found among the [laid] others, one entry short — the clear one's.
///
/// ⚠️My call, not the user's: a GIF's pixel is clear or not, so a pixel
/// half covered or more is opaque in the colour it was laid with — no
/// matte to blend its edge into.
img.Image _gifPictureWithClear(
  Uint8List rgb,
  Uint8List clear,
  int laid,
  _Gif gif,
) {
  final count = clear.length;
  final among = Uint8List(laid * 3);
  for (var pixel = 0, target = 0; pixel < count; pixel += 1) {
    if (clear[pixel] == 0) {
      among.setRange(target, target + 3, rgb, pixel * 3);
      target += 3;
    }
  }
  final quantizer = _gifQuantizerOf(
    _rgbPicture(among, laid, 1),
    gif.look,
    gif.look.colors - 1,
  );
  // A clear pixel stands in a colour of the palette, so it carries no error
  // of its own into the laid ones beside it.
  final palette = quantizer.palette;
  final ground = [
    palette.getRed(0).toInt(),
    palette.getGreen(0).toInt(),
    palette.getBlue(0).toInt(),
  ];
  for (var pixel = 0; pixel < count; pixel += 1) {
    if (clear[pixel] == 1) {
      rgb.setAll(pixel * 3, ground);
    }
  }
  final indices = Uint8List.fromList(
    img
        .ditherImage(
          _rgbPicture(rgb, gif.width, gif.height),
          quantizer: quantizer,
          kernel: _gifKernelOf(gif.look.dither),
        )
        .toUint8List(),
  );
  final withClear = _paletteWithClear(quantizer);
  final clearIndex = withClear.numColors - 1;
  for (var pixel = 0; pixel < count; pixel += 1) {
    if (clear[pixel] == 1) {
      indices[pixel] = clearIndex;
    }
  }
  return img.Image.fromBytes(
    width: gif.width,
    height: gif.height,
    bytes: indices.buffer,
    numChannels: 1,
    palette: withClear,
  );
}

/// [quantizer]'s colours, and one more after them that is clear.
img.PaletteUint8 _paletteWithClear(img.Quantizer quantizer) {
  final palette = quantizer.palette;
  // A neural net's palette is 256 long whatever it learned: its colours
  // are the first of them.
  final used = quantizer is img.NeuralQuantizer
      ? quantizer.numColors
      : palette.numColors;
  final withClear = img.PaletteUint8(used + 1, 4);
  for (var index = 0; index < used; index += 1) {
    withClear.setRgba(
      index,
      palette.getRed(index),
      palette.getGreen(index),
      palette.getBlue(index),
      255,
    );
  }
  return withClear;
}

img.Image _rgbPicture(Uint8List rgb, int width, int height) =>
    img.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgb.buffer,
      numChannels: 3,
    );

/// The palette of at most [colors] that [look] finds in [picture].
img.Quantizer _gifQuantizerOf(
  img.Image picture,
  ExportGifSettings look,
  int colors,
) => switch (look.reduction) {
  ExportGifReduction.octree => GifOctreeQuantizer(picture, colors: colors),
  ExportGifReduction.neural => img.NeuralQuantizer(
    picture,
    numberOfColors: colors,
  ),
  ExportGifReduction.blackWhite => GifBlackWhiteQuantizer(),
};

img.DitherKernel _gifKernelOf(ExportGifDither dither) => switch (dither) {
  ExportGifDither.none => img.DitherKernel.none,
  ExportGifDither.floydSteinberg => img.DitherKernel.floydSteinberg,
  ExportGifDither.stucki => img.DitherKernel.stucki,
  ExportGifDither.atkinson => img.DitherKernel.atkinson,
};

/// One ffmpeg run fed through its stdin: raw frames in, the movie out when
/// the pipe closes.
class _FfmpegPipe implements _FrameSink {
  _FfmpegPipe(this._process) {
    _stderrDone = VideoExportService._drainStderrTail(
      _process,
      into: _stderrTail,
    );
    _stdoutDone = _process.stdout.drain<void>().catchError((Object _) {});
  }

  final Process _process;
  final StringBuffer _stderrTail = StringBuffer();
  late final Future<void> _stderrDone;
  late final Future<void> _stdoutDone;

  @override
  int written = 0;

  /// STRAIGHT alpha, as `rgba` means to ffmpeg — and as the PNGs this pipe
  /// used to carry held it, so a pixel the picture leaves part clear goes
  /// in with the colour it went in with before.
  final _FramePixels<Uint8List> _pixels = _FramePixels(straightOf);

  @override
  Future<bool> Function() asked(GpuShown frame) {
    final pixels = _pixels.of(frame);
    // Read before the pipe is asked anything: the engine refusing a frame
    // is no broken pipe.
    return () async => _write(await pixels);
  }

  Future<bool> _write(Uint8List rgba) async {
    try {
      _process.stdin.add(rgba);
      await _process.stdin.flush();
      written += 1;
      return true;
    } on Object {
      // ffmpeg died mid-stream (broken pipe); its stderr explains why.
      return false;
    }
  }

  @override
  Future<void> finish({required bool cancelled}) async {
    final ended = await _waitOut();
    // A cancelled run keeps whatever partial video ffmpeg finalized; only a
    // completed run that failed to encode is an error.
    if (!cancelled && (ended.exitCode != 0 || ended.pipeBroken)) {
      throw VideoExportException(_complaintAt(ended.exitCode));
    }
  }

  @override
  Future<String> abandon() async => _complaintAt((await _waitOut()).exitCode);

  /// Closes the pipe and waits ffmpeg out: how it exited, and whether the
  /// pipe was already gone when it was closed.
  Future<({int exitCode, bool pipeBroken})> _waitOut() async {
    var pipeBroken = false;
    try {
      await _process.stdin.close();
    } on Object {
      pipeBroken = true;
    }
    final exitCode = await _process.exitCode;
    await _stderrDone;
    await _stdoutDone;
    return (exitCode: exitCode, pipeBroken: pipeBroken);
  }

  String _complaintAt(int exitCode) =>
      'ffmpeg failed (exit $exitCode): '
      '${VideoExportService._lastLinesOf(_stderrTail)}';
}
