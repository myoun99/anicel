import 'dart:typed_data';

import '../../core/on_a_worker.dart';
import '../media/media_byte_source.dart';
import '../persistence/worker_file_reads.dart';
import 'audio_peaks_extractor.dart' show AudioPeaks;
import 'conform_pcm_codec.dart';
import 'wav16_header.dart';

/// Length past which a conform's PCM stays ON DISK and playback streams
/// windows of it (AUDIO-PRO R6). Two stereo minutes resident is 23 MB; a
/// guide dialogue track is easily fifteen times that, which on a tablet is
/// the whole memory budget. Under the threshold nothing changes —
/// residency is a policy the mixer never sees.
const int conformStreamingThresholdSeconds = 120;

/// Whether a conform of [frames] at [sampleRate] stays on disk rather than
/// in memory: past the threshold, when it is [onDisk] to be read from — a
/// memory-only conform (nowhere to write it yet) has nothing to stream from
/// and stays resident.
///
/// 🚨★★★**ASKED WHERE THE PCM IS MADE.** The store used to drop the samples
/// of a long conform once the worker had handed them over — after the
/// worker had decoded a reopened conform whole and carried every sample
/// across, only for them to be thrown away. The pipeline asks this before
/// it holds any of them, and the store keeps what it is given.
bool conformStaysOnDisk({
  required int frames,
  required int sampleRate,
  required bool onDisk,
}) =>
    onDisk &&
    sampleRate > 0 &&
    frames > sampleRate * conformStreamingThresholdSeconds;

/// [job] — whatever reads the conforms of [readers] — on a worker: a read of
/// the project file like any other where one of them lies in it, which a
/// save that puts another file in its place waits for
/// ([WorkerFileReads.replacing]).
///
/// ⚠️[job] is a closure of a function of its own ([onAWorker]). And what it
/// read of a reader the store has let go of meanwhile may be another's
/// bytes: a save moved them (`ConformsInTheFile`). The asker keeps it only
/// while the store still answers that very reader
/// (`AudioConformStore.streamReaderFor`), as a cel's bytes are kept only
/// while its ref is.
Future<T> onAWorkerReading<T>(
  Iterable<MediaByteSource> conforms,
  T Function() job,
) {
  for (final conform in conforms) {
    if (MediaArchiveBytes.within(conform) case final entry?) {
      // The project's own file, whichever of them it is: a conform lies in
      // no other archive.
      return WorkerFileReads.run(entry.archivePath, job);
    }
  }
  return onAWorker(job);
}

/// Windowed access to a conform (AUDIO-PRO R6).
///
/// A resident conform costs 4 bytes per sample per channel — 23 MB per
/// stereo minute, which on a tablet turns one long dialogue track into
/// the app's whole memory budget. Past a length threshold the PCM stays
/// out of memory and playback reads a sliding WINDOW of it; this reader is
/// the other half of that.
///
/// 🚨★★★**IT READS A [MediaByteSource], NOT A FILE, AND THAT IS THE WHOLE
/// POINT.** A conform lives in three places — plain in the app container,
/// framed (compressed) in the app container, and inside the `.anicel` the
/// project travels as — and all three are already a [MediaByteSource].
/// Handing this one the source instead of a path is what makes those three
/// the SAME code rather than three readers that have to agree about int16
/// scaling forever.
///
/// 🚨★★★**AND THE HEADER IS PARSED BY [ConformHeader], NOT HERE.** This
/// class used to carry its own copy of the WAV chunk walk, and said so:
/// 「The chunk walk mirrors [decodeConform]: order not assumed, unknown
/// chunks skipped」. Two spellings of one law, and this repo's own log says
/// what those do — the failure would be one path opening a conform the
/// other refuses, which a round-trip test cannot see because each path
/// agrees with itself. A fixed header removed the walk from both.
///
/// ⛔It holds no OS handle. That is deliberate, not an oversight: the old
/// reader kept a `RandomAccessFile` open for its whole life, and on
/// Windows that made the cache collector's deletes fail — so the biggest
/// entries survived the emptying that existed to reclaim them. Reads go
/// through [MediaByteSource.readIntoSync], which opens and closes around
/// each one. The cost is tens of microseconds against a read measured in
/// megabytes, and there is nothing left to close.
///
/// Reads are synchronous and run on the CONTROL side — a worker's, for
/// every move of a streaming window (long-sound-windows-are-read-on-the-
/// ui-isolate, 11-15) — never the audio callback: the realtime thread only
/// ever touches memory the C side already owns. ↩️The schedule refresh and
/// the scrubber's re-centre read on the thread that draws.
///
/// 🚨**WHICH IS WHAT MAKES COMPRESSION SAFE HERE** (유저 2026-08-30:
/// 「재생시 압축해제때문에 오디오가 싱크 안맞으면 절대 안되니 그부분만
/// 철저히」). A framed window costs a decompression of the blocks it lands
/// in — a 30-second stereo window is ~5.8MB across twelve 512KB blocks,
/// about 10ms at the measured 600 MB/s. That is spent on the control side
/// building the NEXT window, half a window ahead of the playhead; the
/// callback plays a `Float32List` that was already materialised. A late
/// window would be silence, never a slip: the schedule's
/// `source_start`/`length` describe what actually came back, so a short
/// read shortens the source rather than shifting it.
///
/// ⛔The window size is the deadline. Halving `aheadSeconds` would halve
/// the margin this stands on.
class ConformPcmStreamReader {
  ConformPcmStreamReader._(
    this.source, {
    required ({int channels, int sampleRate, int frames}) layout,
    required int dataOffset,
    this.header,
  }) : channels = layout.channels,
       sampleRate = layout.sampleRate,
       length = layout.frames,
       _dataOffset = dataOffset;

  /// The conform's bytes, where they lie.
  final MediaByteSource source;

  /// Whether it reads the very bytes [other] does, where they lie.
  bool readsWhere(ConformPcmStreamReader other) => source == other.source;

  /// Where the samples start — after whichever header the file wears.
  final int _dataOffset;

  final int channels;
  final int sampleRate;

  /// Samples per channel.
  final int length;

  /// A conform's own header — what it was rendered at and of which source
  /// ([over]); null over a WAV ([overWav16]).
  final ConformHeader? header;

  /// Opens the conform at [path] — framed or not, decided by its name.
  ///
  /// The convenience the callers that hold a path want; [over] is the one
  /// that does the work.
  static ConformPcmStreamReader? open(String path) =>
      over(mediaAppFileSource(path));

  /// Parses [source]'s header, or returns null when it is not a conform
  /// this project wrote — a caller falling back to the resident path,
  /// never a crash.
  static ConformPcmStreamReader? over(MediaByteSource source) =>
      _over(source, ConformHeader.length, (head) {
        final header = ConformHeader.parse(head);
        return (
          channels: header.channels,
          sampleRate: header.sampleRate,
          frames: header.frames,
          header: header,
        );
      });

  /// A WAV this app wrote ([readWav16Header]) — the export's mix, which the
  /// OS encoder streams into the movie: the same interleaved 16-bit samples
  /// a conform holds, after another header.
  ///
  /// 🪦The mix was opened with [open] from 08-30, when a conform stopped
  /// being a WAV — so it came back null, and every movie the OS encoder
  /// made went out without its sound (09-25).
  static ConformPcmStreamReader? overWav16(MediaByteSource source) =>
      _over(source, wav16HeaderLength, (head) {
        final wav = readWav16Header(head);
        if (wav == null || wav.channels <= 0) {
          return null;
        }
        return (
          channels: wav.channels,
          sampleRate: wav.sampleRate,
          frames: wav.dataBytes ~/ (2 * wav.channels),
          header: null,
        );
      });

  /// A reader over [source] once its first [headLength] bytes say what it
  /// holds ([layoutOf], null for 「not this kind of file」), or null.
  static ConformPcmStreamReader? _over(
    MediaByteSource source,
    int headLength,
    ({int channels, int sampleRate, int frames, ConformHeader? header})?
    Function(Uint8List head)
    layoutOf,
  ) {
    try {
      final head = Uint8List(headLength);
      if (source.readIntoSync(head, 0, head.length) < head.length) {
        return null;
      }
      final layout = layoutOf(head);
      // ⛔The file has to actually HOLD what the header claims. A restore
      // killed mid-write leaves a short file, and reading windows out of
      // one would serve silence from beyond the end rather than saying the
      // conform is unusable — which is what makes rebuilding it the
      // caller's automatic answer.
      if (layout == null ||
          source.lengthSync() <
              headLength + layout.frames * 2 * layout.channels) {
        return null;
      }
      return ConformPcmStreamReader._(
        source,
        layout: (
          channels: layout.channels,
          sampleRate: layout.sampleRate,
          frames: layout.frames,
        ),
        dataOffset: headLength,
        header: layout.header,
      );
    } on Object {
      // A source that will not read, or a framed entry no engine here can
      // decompress: the caller falls back exactly as for a foreign file.
      return null;
    }
  }

  /// The waveform's peaks the conform was made with, read from behind its
  /// PCM — none of which is read ([ConformHeader.peaksFrom]); null over a
  /// WAV ([overWav16]), which holds none. Throws [ConformFormatException]
  /// where they do not read whole.
  AudioPeaks? peaks() {
    final header = this.header;
    if (header == null) {
      return null;
    }
    final bytes = Uint8List(header.peaksBytes);
    if (source.readIntoSync(bytes, header.peaksOffset, bytes.length) <
        bytes.length) {
      throw const ConformFormatException('the peaks do not read whole');
    }
    return header.peaksFrom(bytes);
  }

  /// [startSample] and [sampleCount] CLAMPED into the file: where a window
  /// asked for there starts, and how many samples per channel it holds when
  /// it lands whole ([readWindow]).
  ({int start, int count}) windowAt(int startSample, int sampleCount) {
    final start = startSample.clamp(0, length);
    return (start: start, count: sampleCount.clamp(0, length - start));
  }

  /// Reads [sampleCount] samples per channel starting at [startSample],
  /// interleaved float32 — into the list [place] makes for that many floats
  /// when it makes one (a buffer of the output device's own, which plays
  /// them where they lie), a new one otherwise. The window is CLAMPED into
  /// the file; asking past either end yields the samples that exist
  /// (possibly empty) — the schedule's source_start/length describe what
  /// came back.
  ///
  /// 🚨IN PLACE: the 16-bit samples land in the upper half of the float
  /// list's own bytes and widen there ([conformPcmToFloat32]), so a window
  /// costs no memory but its own. ↩️They were read into a byte list of
  /// their own and widened into a new float list — 18MB of garbage for a
  /// 32-second stereo window, at every streaming advance
  /// (streaming-advance-reads-on-the-ui-thread, 10-15).
  ({int startSample, Float32List samples}) readWindow(
    int startSample,
    int sampleCount, {
    Float32List? Function(int floats)? place,
  }) {
    Float32List? out;
    // The float list's upper half, where its 16-bit samples land.
    Int16List upperHalf(int floats) {
      final made = out = place?.call(floats) ?? Float32List(floats);
      return Int16List.view(
        made.buffer,
        made.offsetInBytes + floats * 2,
        floats,
      );
    }

    final (:start, samples: pcm) = _int16Into(
      startSample,
      sampleCount,
      upperHalf,
    );
    final into = out;
    if (into == null || pcm.isEmpty) {
      return (startSample: start, samples: Float32List(0));
    }
    // 🔑Through the codec's own converter, so the streamed path and the
    // resident decode cannot land the same audio at two levels.
    conformPcmToFloat32(
      Uint8List.view(pcm.buffer, pcm.offsetInBytes, pcm.lengthInBytes),
      pcm.length,
      into: into,
    );
    return (
      startSample: start,
      samples: pcm.length == into.length
          ? into
          : Float32List.sublistView(into, 0, pcm.length),
    );
  }

  /// The same window as [readWindow], as the 16-bit samples the file holds
  /// — for a writer that hands them on as 16-bit (an export's encoder, the
  /// tail of a mix put before a movie's).
  ///
  /// ↩️Each read the window as floats and narrowed it back
  /// (`int16PcmOf`): an exact round trip ([conformPcmToFloat32]'s
  /// 「bit-exactly」), every sample twice, for nothing (card
  /// `the-export-sound-blocks-the-ui-isolate`, the CPU census — 관제
  /// 2026-11-13). In the platform's byte order, as [conformPcmToFloat32]'s
  /// view reads them.
  ({int startSample, Int16List samples}) readInt16Window(
    int startSample,
    int sampleCount,
  ) {
    final (:start, :samples) = _int16Into(
      startSample,
      sampleCount,
      Int16List.new,
    );
    return (startSample: start, samples: samples);
  }

  /// The window [startSample] .. + [sampleCount], CLAMPED into the file
  /// ([windowAt]), read as the 16-bit samples the file holds into the list
  /// [place] makes for that many — the part of it that landed: shorter
  /// where the file ends short of its header, empty where it will not read
  /// (a file replaced mid-run, a drive gone: silence for this window, and
  /// the next refresh tries again). [place] is not asked for an empty
  /// window.
  ///
  /// ⚠️It throws nothing, so its askers tell by the length ([windowAt]) —
  /// and say it: a run by the sounds it plays without
  /// (`AudioStreamingWindow.upload`), an export by what it left out
  /// (`writeExportAudioMixWav`).
  ({int start, Int16List samples}) _int16Into(
    int startSample,
    int sampleCount,
    Int16List Function(int samples) place,
  ) {
    final (:start, :count) = windowAt(startSample, sampleCount);
    if (count == 0) {
      return (start: start, samples: Int16List(0));
    }
    try {
      final out = place(count * channels);
      final read = source.readIntoSync(
        Uint8List.view(out.buffer, out.offsetInBytes, out.lengthInBytes),
        _dataOffset + start * 2 * channels,
        out.lengthInBytes,
      );
      final landed = read ~/ (2 * channels) * channels;
      return (
        start: start,
        samples: landed == out.length
            ? out
            : Int16List.sublistView(out, 0, landed),
      );
    } on Object {
      return (start: start, samples: Int16List(0));
    }
  }
}
