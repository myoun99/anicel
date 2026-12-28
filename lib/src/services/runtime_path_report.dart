import 'dart:io';

import '../native/qa_tablet_bridge.dart';
import '../core/sync_image_upload.dart';
import '../native/qa_video_encoder.dart';
import 'pdf/pdf_render_service.dart';

/// One runtime-selected implementation path, reported to the user
/// (Preferences > System).
///
/// The app resolves several subsystems at runtime — OS codec stacks vs
/// the ffmpeg fallback, the Wintab sidecar vs plain OS pointer events.
/// Each resolution is
/// GRACEFUL (absence falls back, never crashes), which also means it is
/// SILENT — this report is where the silence becomes visible, with
/// searchable technology names so a curious user can look them up.
///
/// Adding a future switchable path = adding one entry in
/// [collectRuntimePathReport]. Keep every entry honest: report what IS
/// loaded right now, not what the build hoped for.
class RuntimePathEntry {
  const RuntimePathEntry({
    required this.key,
    required this.subsystem,
    required this.activeKey,
    required this.activeWords,
    this.host = '',
    required this.isPrimary,
    required this.detail,
  });

  /// What the row and its state are looked up by in the string tables
  /// (`AppStrings.runtimePathName` · `runtimePathActive` ·
  /// `runtimePathDetail`), which hold every language but this file's.
  final String key;
  final String activeKey;

  /// What part of the app this path serves ('PDF renderer').
  final String subsystem;

  /// The implementation in use RIGHT NOW ('PDFium (pdfrx, chromium
  /// prebuilt)'), with `{host}` where the operating system's own is named.
  final String activeWords;

  /// The operating system's own name for it (`_HostOs`): one word in every
  /// language, and what a reader would search for.
  final String host;

  /// [words] — [activeWords], or a table's for them — with [host] in it.
  String activeIn(String words) => words.replaceAll('{host}', host);

  String get active => activeIn(activeWords);

  /// False when a fallback path is engaged — the UI tints these so a
  /// packaging problem is a visible state, not a mystery slowdown.
  final bool isPrimary;

  /// One or two sentences of context with searchable terms (what the
  /// subsystem does, what the alternative path is).
  final String detail;
}

/// Collects the live report. Each check reads the SAME singletons the
/// app's hot paths use, so what this says is what actually runs.
List<RuntimePathEntry> collectRuntimePathReport() {
  final entries = <RuntimePathEntry>[];

  // 🪦A 「Raster engine」 row named the C engine (`qa_engine`) against its
  // Dart fallback — brush strokes, flood fill, brush blend modes, tile
  // composites, bounds scans — until each of them went to the GPU engine,
  // the brush last (C ABI 80, 2026-11-12). The GPU engine ships with the app
  // and has no other path, so it has no row, as the note below says.

  // 🪦An 「Audio engine」 row named the C's playback mixer (and its
  // sample-rate conversion), until the conversion and the voice take's
  // denoiser, and then the mixer with the device it plays through, moved
  // into the GPU engine's library (connection-round-checklist H,
  // 2026-11-08). None has another path there — no fallback to report — so
  // none has a row, as the fx plugin host has none: this report lists what
  // is chosen at run time.

  // --- Audio import decoder: bundled decoders + the OS codec stack.
  //
  // 🪦This used to say absence "drops the importer to the ffmpeg conform
  // fallback", and print `ffmpeg fallback` on the panel. There is no such
  // path: the EXPORT-AUDIO round took ffmpeg out of every audio path, and
  // the only two places in `lib/` that start a process are both video
  // export. Naming a fallback that is gone is worse than naming none — it
  // reads as "something still works".
  //
  // ↩️It said 「none — audio does not conform」 where the C engine was not
  // built, until the connection round moved the decoder into the GPU
  // engine's library (connection-round-checklist H, 2026-11-08), which
  // ships with the app: the row stays for the OS stage it names, which is
  // the host's.
  entries.add(
    RuntimePathEntry(
      key: 'audioImport',
      subsystem: 'Audio import decoder',
      activeKey: 'native',
      activeWords:
          'Native (symphonia WAV/FLAC/MP3/OGG/AAC-LC/ALAC, '
          '{host} for the rest)',
      host: _HostOs.current.audioCodec,
      isPrimary: true,
      detail:
          'Audio files decode ONCE at import (conform). Bundled '
          'decoders read WAV/FLAC/MP3/OGG and a movie\'s AAC-LC and ALAC; '
          'what none of them reads (HE-AAC, WMA) goes through the '
          'operating system codec stack.',
    ),
  );

  // --- Video export encoder: the OS encoder is the primary path since
  // AUDIO-PRO R7; ffmpeg is fallback-only.
  final video = QaVideoEncoder.instance;
  final videoSupported = video.isSupported;
  entries.add(
    RuntimePathEntry(
      key: 'videoExport',
      subsystem: 'Video export encoder',
      activeKey: videoSupported ? 'os' : 'ffmpeg',
      activeWords: videoSupported
          ? '{host} (H.264/AAC MP4)'
          : 'ffmpeg fallback',
      host: _HostOs.current.videoEncoder,
      isPrimary: videoSupported,
      detail:
          'MP4 export renders through the operating system\'s own '
          'hardware-capable encoder; ffmpeg is the fallback for '
          'platforms without one (e.g. Linux).',
    ),
  );

  // --- PDF renderer: PDFium via pdfrx's native assets. UNLIKE the rows
  // above there is no fallback implementation at all — absence means PDF
  // import/viewing are disabled outright, which is exactly why it must
  // be visible here.
  final pdfAvailable = PdfRenderService.availability;
  entries.add(
    RuntimePathEntry(
      key: 'pdf',
      subsystem: 'PDF renderer',
      activeKey: pdfAvailable ?? false ? 'pdfium' : 'none',
      activeWords: pdfAvailable ?? false
          ? 'PDFium (pdfrx, chromium prebuilt)'
          : 'Not loaded — PDF import and viewing are disabled',
      isPrimary: pdfAvailable ?? false,
      detail:
          'PDF pages rasterize through PDFium (Chromium\'s PDF engine), '
          'bundled at build time. There is no substitute path: without '
          'it the importer and the media viewer state the absence '
          'instead of degrading.',
    ),
  );

  // --- Tile picture upload: which road a tile's bytes take to become its
  // picture INSIDE the frame that needs it — they always do, on either.
  entries.add(
    RuntimePathEntry(
      key: 'tileUpload',
      subsystem: 'Tile picture upload',
      activeKey: pictureOfUploads ? 'upload' : 'draw',
      activeWords: pictureOfUploads
          ? 'Synchronous upload (Impeller, decodeImageFromPixelsSync)'
          : 'Synchronous draw (Skia, a picture rasterized in the call)',
      isPrimary: pictureOfUploads,
      detail:
          'An edit produces new tile pixels, and the canvas can only '
          'draw a picture of them. Impeller uploads the bytes as they '
          'are; Skia draws them into a picture instead — the same bytes '
          'either way, inside the same frame. Impeller is the default '
          'everywhere as of Flutter 3.47, so the draw road is the test '
          'runner\'s, and this row says which one the engine took.',
    ),
  );

  // --- Pen tablet driver (Windows-only sidecar): pressure/tilt straight
  // from the Wintab driver; everywhere else the OS pointer stream
  // carries pen input.
  final tablet = QaTabletBridge.instanceOrNull;
  final tabletAvailable = tablet != null && tablet.available;
  entries.add(
    RuntimePathEntry(
      key: 'penTablet',
      subsystem: 'Pen tablet driver',
      activeKey: tabletAvailable
          ? 'wintab'
          : Platform.isWindows
          ? 'noWintab'
          : 'os',
      activeWords: tabletAvailable
          ? 'Wintab sidecar + OS pointer events'
          : Platform.isWindows
          ? 'OS pointer events only (Windows Ink) — no Wintab driver '
                'detected'
          : 'OS pointer events (platform standard)',
      // Off-Windows there IS no sidecar to miss — the OS stream is the
      // primary path there, not a degraded one.
      isPrimary: tabletAvailable || !Platform.isWindows,
      detail:
          'On Windows a Wacom-style Wintab driver can report pressure '
          'the pointer stream misses (hover barrel buttons, finer '
          'pressure curves); whether it is USED follows Preferences > '
          'Input > Tablet service.',
    ),
  );

  return entries;
}

/// The host operating system as the report classifies it, with the names
/// of the codec stack and the video encoder it hands the two OS-named rows.
///
/// ONE classification for both rows: the audio codec and the video
/// encoder used to each carry their own copy of this ladder, which is
/// where a Linux arm could have been added to one and not the other.
enum _HostOs {
  windows(audioCodec: 'Media Foundation', videoEncoder: 'Media Foundation'),
  apple(audioCodec: 'AudioToolbox', videoEncoder: 'AVAssetWriter'),
  android(audioCodec: 'MediaCodec', videoEncoder: 'MediaCodec (NDK)'),
  other(audioCodec: 'OS codecs', videoEncoder: 'OS encoder');

  const _HostOs({required this.audioCodec, required this.videoEncoder});

  final String audioCodec;
  final String videoEncoder;

  static _HostOs get current {
    if (Platform.isWindows) {
      return windows;
    }
    if (Platform.isMacOS || Platform.isIOS) {
      return apple;
    }
    if (Platform.isAndroid) {
      return android;
    }
    return other;
  }
}
