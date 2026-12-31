import 'dart:io';
import 'dart:typed_data';

import '../../core/on_a_worker.dart';
import '../../core/progress_share.dart';
import '../../models/kept_span.dart';
import '../../models/media_asset.dart';
import '../../models/movie_clock.dart' show ProjectClock;
import '../../models/project_frame_rate.dart';
import '../../native/app_file.dart';
import '../../services/audio/audio_peaks_extractor.dart' show AudioPeaks;
import '../../services/audio/sound_span.dart';
import '../../services/import/image_frames.dart';
import '../../services/media/animated_png_writer.dart';
import '../../services/media/media_byte_source.dart';
import '../../services/media/movie_span.dart';
import '../../services/pdf/pdf_render_service.dart';
import '../../services/persistence/media_staging_store.dart';
import '../import/import_file_settings.dart' show MovieParts;
import 'session_roles.dart';

/// The IN/OUT the window chose for a file — what a [KeptSpan] is made of
/// once the file's own length is known (OUT null for its last frame).
typedef _Trim = ({int inFrame, int? outFrame});

/// Where a file a piece is cut from is read: its bytes, held while it is
/// cut, and its sound as a conform of those bytes measures it — the one
/// wait the window and the sound's door both take.
typedef PieceReading = ({
  HoldMediaBytes hold,
  Future<AudioPeaks?> Function(String path) soundPeaks,
});

/// 🚨★★★**A TRIMMED FILE THAT IS CARRIED BRINGS ONLY ITS SPAN.**
///
/// 유저 2026-09-11: 「자를때 원본 전체만 안들어가고 자른것만 안으로
/// 들어가도록」, answered 2026-09-23 — Q1 「잘라낸 동영상으로 다시 인코딩」,
/// Q2 「조각을 가리킨다 — 원본 경로는 출처로만 남긴다」, and 「비디오든
/// 이미지든 오디오든 관계없이 법 하나로」.
///
/// So the span becomes a PIECE, a file of its own made from the kept frames
/// ([cut]), and the piece — not the original — is what the project carries
/// and what the pool names; the original is only where it came from. Every
/// kind, one law; only how a kind is cut differs:
///  * a movie → MP4 of the frames the project shows, at its pace
///    ([writeMovieSpan]) — without its sound when it brings its picture
///    alone, and a sound's piece when it brings its sound alone (I-171-Q1)
///  * a sound → WAV of the span in its own time ([soundSpanAsWav])
///  * a PDF → the kept pages as a PDF ([PdfRenderService.pagesKept])
///  * an animated image → APNG of the kept frames ([writeAnimatedPng])
///
/// 🚨The span is measured the way the kind's DOOR measures the file — a
/// movie on the sound's clock, a sound off its conform's peaks, a PDF by its
/// pages, an animation by its frames — so the piece keeps exactly what the
/// untrimmed file would have kept under the same IN/OUT, and what the
/// window showed.
///
/// ⚠️The piece's ADDRESS is in the staging room, where nothing but this app
/// writes, and while it is being imported a real file stands there — the
/// doors read files, and a piece read through them is imported exactly
/// like any untrimmed carried file — the door holds its bytes as it holds
/// every carried file's, and [secure] lets that file go: afterwards the
/// address is what a voice take's is — a name in the pool, bytes in the
/// store, and no second copy anywhere.
class TrimmedPieces {
  TrimmedPieces({
    required MediaStagingStore staging,
    required ProjectAccess project,
    required ProjectFrameRate Function() frameRate,
    required PieceReading reading,
  }) : _staging = staging,
       _project = project,
       _frameRate = frameRate,
       _reading = reading;

  final MediaStagingStore _staging;
  final ProjectAccess _project;
  final ProjectFrameRate Function() _frameRate;

  /// Where this project reads a file.
  final PieceReading _reading;

  /// Cuts [source]'s kept span — [inFrame] .. [outFrame], null running to
  /// its end — into its piece, and answers the piece's address, with a real
  /// file standing at it for the doors to read until [secure], and how many
  /// frames it keeps; null when this build cannot cut a file of that
  /// [kind].
  ///
  /// ⚠️[frames] is what places it. A sound's length is otherwise read off
  /// its waveform, a bucket at a time, which can come out a frame long — and
  /// the block is exactly the span that was kept.
  ///
  /// [onProgress] hears how far a movie's piece is ([writeMovieSpan]) — the
  /// one kind whose cut takes long enough to stand behind a wait at 0%
  /// (F-494). The other kinds cut in one call and say nothing until done.
  ///
  /// [parts] is what of a MOVIE the piece holds (🗣️I-171-Q1, 유저
  /// 2026-11-14: 「그 부분만 새 파일로 품는다」): its sound alone is a sound's
  /// piece, a WAV, cut as a sound file's is — the sound's clock measures a
  /// movie's span too — and its picture alone an MP4 with no sound. The
  /// piece's [kind] says which: what it is placed and registered as.
  ///
  /// [pull] rewrites a movie's piece at the project's speed, [inFrame] and
  /// [outFrame] counted on the clock it is read on (🗣️F-588, [framePullOf]):
  /// its pictures frame for frame, its sound pulled with them — a sound's
  /// piece of it as well.
  ///
  /// [source] is read by [from] — where this project reads it, unless
  /// another project's copy of it is what the piece is cut from: a file its
  /// pool carries, brought in as a new project (I-156-Q5).
  Future<({String path, int frames, MediaAssetKind kind})?> cut(
    String source,
    MediaAssetKind kind, {
    int inFrame = 0,
    int? outFrame,
    MovieParts parts = MovieParts.pictureAndSound,
    ({int numerator, int denominator}) pull = noPull,
    PieceReading? from,
    void Function(double fraction)? onProgress,
  }) async {
    final reading = from ?? _reading;
    final pieceKind = pieceKindOf(kind, parts);
    // ⚠️Named with the piece's extension already: the OS encoder picks its
    // container from it, and refuses a name that has none.
    final work =
        '${_staging.directoryPath}/${_uniqueName('cutting')}.'
        '${_extensionOf(pieceKind)}';
    Directory(_staging.directoryPath).createSync(recursive: true);
    final trim = (inFrame: inFrame, outFrame: outFrame);
    HeldMediaBytes? held;
    try {
      final bytes = (held = await reading.hold(source)).source;
      final kept = switch (pieceKind) {
        MediaAssetKind.video => await _movie(
          bytes,
          work,
          trim,
          onProgress,
          withSound: parts == MovieParts.pictureAndSound,
          pull: pull,
        ),
        MediaAssetKind.audio => await _sound(
          bytes,
          await reading.soundPeaks(normalizedMediaPath(source)),
          work,
          trim,
          pull,
          onProgress,
        ),
        MediaAssetKind.pdf => await _pages(bytes, work, trim, onProgress),
        MediaAssetKind.image => await _frames(bytes, work, trim, onProgress),
      };
      if (kept == null) {
        _deleteIfThere(work);
        return null;
      }
      final address = '${_staging.directoryPath}/'
          '${_pieceName(source, pieceKind, kept)}';
      File(work).renameSync(address);
      return (path: address, frames: kept.count, kind: pieceKind);
    } on Object {
      _deleteIfThere(work);
      return null;
    } finally {
      held?.release();
    }
  }

  /// What the piece of a [kind] file bringing [parts] is ([cut]): a movie's
  /// sound alone is a sound's piece; every other piece is its file's kind.
  static MediaAssetKind pieceKindOf(MediaAssetKind kind, MovieParts parts) =>
      kind == MediaAssetKind.video && parts == MovieParts.sound
      ? MediaAssetKind.audio
      : kind;

  /// Lets go of the file the doors read, once its bytes are held: the door
  /// that placed the piece held them before it landed, as it holds every
  /// carried file's (`MediaPool.holdCarriedBytes`), and the staged
  /// copy is then the only one left.
  ///
  /// ⚠️Only once they ARE held. Staging SKIPS a file it cannot open rather
  /// than throw — one unreadable file must not cost a folder import the
  /// rest — and a piece let go of after a skip would take the only copy of
  /// its bytes with it. Left standing, it is carried the way any carried
  /// file nothing staged is: the save reads it where it is.
  ///
  /// 🪦It staged the bytes itself until the doors did (2026-09-23): a
  /// second answer to 「who holds a placed file's bytes」, and the later
  /// one — it ran after the landing had recorded the piece.
  void secure(String piece) {
    // The carry the landing recorded — a piece's path is fresh, so the pool
    // names exactly one.
    final carry = _project.repository
        .requireProject()
        .mediaAssetByPath(piece)
        ?.carry;
    if (carry != null && _staging.find(carry) != null) {
      _deleteIfThere(piece);
    }
  }

  /// Lets go of a piece whose import did not land.
  void discard(String piece) => _deleteIfThere(piece);

  Future<KeptSpan?> _movie(
    MediaByteSource source,
    String work,
    _Trim trim,
    void Function(double fraction)? onProgress, {
    required bool withSound,
    required ({int numerator, int denominator}) pull,
  }) async {
    final clock = _clock();
    final written = await onAWorkerReporting(
      onProgress,
      (report) => writeMovieSpan(
        source,
        work,
        trim: trim,
        clock: clock,
        withSound: withSound,
        pull: pull,
        onProgress: report,
      ),
    );
    return written.kept;
  }

  Future<KeptSpan?> _sound(
    MediaByteSource source,
    AudioPeaks? peaks,
    String work,
    _Trim trim,
    ({int numerator, int denominator}) pull,
    void Function(double fraction)? onProgress,
  ) async {
    if (peaks == null) {
      return null;
    }
    final clock = _clock();
    final kept = KeptSpan(
      length: peaks.durationFrames(clock.rate, pull: pull),
      inFrame: trim.inFrame,
      outFrame: trim.outFrame,
    );
    final written = await onAWorkerReporting(onProgress, (report) {
      final wav = soundSpanAsWav(
        source,
        kept,
        clock,
        pull: pull,
        onProgress: report,
      );
      if (wav != null) {
        AppFile.writeAsBytesSync(work, wav, flush: true);
      }
      return wav != null;
    });
    return written ? kept : null;
  }

  Future<KeptSpan?> _pages(
    MediaByteSource source,
    String work,
    _Trim trim,
    void Function(double fraction)? onProgress,
  ) async {
    final piece = await PdfRenderService.pagesKept(
      source,
      (pages) => pages < 1
          ? null
          : KeptSpan(
              length: pages,
              inFrame: trim.inFrame,
              outFrame: trim.outFrame,
            ),
      onRead: onProgress,
    );
    if (piece == null) {
      return null;
    }
    await _writtenApart(work, piece.bytes);
    return piece.kept;
  }

  /// [bytes] written to [work] by a worker, down to the disk itself.
  ///
  /// ↩️Written here, with the thread the app is drawn on waiting for the
  /// disk to have them (card sound-export-trim-and-sheets-use-the-disk-on-
  /// the-screens-thread, 2026-12-27).
  static Future<void> _writtenApart(String work, Uint8List bytes) =>
      onAWorker(() => AppFile.writeAsBytesSync(work, bytes, flush: true));

  /// ⚠️[onProgress] hears the file read in (F-608-Q2) as its first tenth,
  /// and its frames' pressing as the rest ([writeAnimatedPng]). ↩️The read
  /// was the whole of it till 2026-12-30, and the bar stood full through the
  /// pressing: 🔬36 s of a GIF of 300 frames of 960×540 (검증/서피스 12-19,
  /// the Surface).
  Future<KeptSpan?> _frames(
    MediaByteSource source,
    String work,
    _Trim trim,
    void Function(double fraction)? onProgress,
  ) async {
    void Function(double fraction)? told(double from, double to) =>
        onProgress == null
        ? null
        : (fraction) => onProgress(runShare(fraction, from: from, to: to));
    const read = 0.1;
    final frames = await openImageFrames(
      await source.read(onRead: told(0, read)),
    );
    try {
      if (frames.count == 0) {
        return null;
      }
      final kept = KeptSpan(
        length: frames.count,
        inFrame: trim.inFrame,
        outFrame: trim.outFrame,
      );
      await writeAnimatedPng(
        work,
        count: kept.count,
        frameAt: (index) => _framePixels(frames, kept.first + index),
        onProgress: told(read, 1),
      );
      return kept;
    } finally {
      frames.dispose();
    }
  }

  /// The [index]th of [frames] as its pixels, its picture let go of.
  static Future<AnimatedPngFrame> _framePixels(
    ImageFrames frames,
    int index,
  ) async {
    final (:picture, :duration) = await frames.at(index);
    try {
      return (
        rgba: await picture.straightRgba(),
        width: picture.width,
        height: picture.height,
        duration: duration,
      );
    } finally {
      picture.dispose();
    }
  }

  /// The project's rate and the speed its sounds play at — how a timed
  /// source's frames fall on the project's.
  ProjectClock _clock() => (
    rate: _frameRate(),
    speed: _project.repository.requireProject().audioSpeed,
  );

  /// `<name>_<in>-<out>.<ext>`, 1-based like the window's own IN/OUT, and
  /// free — of the pool, of the store, and of the room.
  String _pieceName(String source, MediaAssetKind kind, KeptSpan kept) {
    final file = mediaFileName(source);
    final dot = file.lastIndexOf('.');
    final stem = dot <= 0 ? file : file.substring(0, dot);
    final base = '${stem}_${kept.first + 1}-${kept.last + 1}';
    final extension = _extensionOf(kind);
    final taken = {
      for (final asset in _project.repository.requireProject().mediaAssets)
        mediaFileName(asset.path),
    };
    for (var copy = 1; ; copy += 1) {
      final name = copy == 1 ? '$base.$extension' : '${base}_$copy.$extension';
      final address = '${_staging.directoryPath}/$name';
      if (!taken.contains(name) &&
          !_staging.holdsAnyCopyOf(address) &&
          !File(address).existsSync()) {
        return name;
      }
    }
  }

  /// What a piece of [kind] is written as.
  static String _extensionOf(MediaAssetKind kind) => switch (kind) {
    MediaAssetKind.video => 'mp4',
    MediaAssetKind.audio => 'wav',
    MediaAssetKind.pdf => 'pdf',
    MediaAssetKind.image => 'png',
  };

  /// A name nothing else in the room could be using.
  String _uniqueName(String what) =>
      '.$what-${DateTime.now().microsecondsSinceEpoch}';

  static void _deleteIfThere(String path) {
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // Never written, or already gone.
    }
  }
}
