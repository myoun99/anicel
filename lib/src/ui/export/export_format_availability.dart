import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/on_a_worker.dart';
import '../../services/flutter_test_run.dart';
import '../../models/export_format_selection.dart';
import '../../native/qa_video_encoder.dart';
import '../text/app_strings.dart';
import 'video_export_service.dart'
    show ExportVideoCodecAbi, ExportVideoContainerAbi, writtenByTheApp;

/// What movies THIS machine can write (EX4): the OS encoder's probe per
/// container/codec pair, ffmpeg's presence as the fallback answer. The
/// format picker grays what cannot run and says why — nothing in the
/// lineup fails only at Export. Every still is written wherever the app
/// runs: the engine's PNG and JPG (`QaImageEncoder`), the rest in Dart
/// (`still_file_writing.dart`, `psd_writer.dart`). ↩️A still could stand off
/// — JPG on a machine without the C engine's encoder — until the
/// connection round (connection-round-checklist H, 관제 2026-11-08 08:23).
///
/// The ffmpeg check is one `-version` run, async; until it lands the
/// pairs the OS cannot take stay pessimistically off (they pop in when
/// the answer arrives — honest at every moment).
///
/// 🚨Asked on a worker: the answer is awaited, but the program is started by
/// the thread that asks, and it stands till the system has it running. ↩️Run
/// here till 2026-12-27 — the user's app stood 1.18 s as the export window
/// opened, 12-26 (card the-export-window-starts-a-program-on-the-screens-
/// thread).
class ExportFormatAvailability extends ChangeNotifier {
  ExportFormatAvailability({
    QaVideoEncoder? Function()? encoderResolver,
    Future<bool> Function()? ffmpegCheck,
  }) {
    final resolve =
        encoderResolver ??
        () => underFlutterTest
            ? null
            : QaVideoEncoder.instance;
    final encoder = resolve();
    for (final container in ExportVideoContainer.values) {
      if (writtenByTheApp(container)) {
        continue;
      }
      for (final codec in ExportVideoCodec.codecsFor(container)) {
        _osPairs[(container, codec)] =
            encoder != null &&
            encoder.isSupported &&
            encoder.probe(
              container: container.abiValue,
              codec: codec.abiValue,
            );
      }
    }
    unawaited(_checkFfmpeg(ffmpegCheck ?? () => onAWorker(_ffmpegAnswers)));
  }

  /// Every pair allowed, immediately — the widget-test default (the fake
  /// ffmpeg carries the actual run there).
  ExportFormatAvailability.permissive() : _ffmpegPresent = true {
    for (final container in ExportVideoContainer.values) {
      for (final codec in ExportVideoCodec.codecsFor(container)) {
        _osPairs[(container, codec)] = true;
      }
    }
  }

  final Map<(ExportVideoContainer, ExportVideoCodec), bool> _osPairs = {};
  bool? _ffmpegPresent;
  bool _disposed = false;

  /// How many times this isolate started ffmpeg to see whether it is there
  /// — none a worker did.
  @visibleForTesting
  static int debugStartedHere = 0;

  static Future<bool> _ffmpegAnswers() async {
    debugStartedHere += 1;
    try {
      final result = await Process.run('ffmpeg', const ['-version']);
      return result.exitCode == 0;
    } on Object {
      return false;
    }
  }

  Future<void> _checkFfmpeg(Future<bool> Function() check) async {
    final present = await check();
    if (_disposed) {
      return;
    }
    _ffmpegPresent = present;
    notifyListeners();
  }

  bool get ffmpegKnown => _ffmpegPresent != null;
  bool get ffmpegPresent => _ffmpegPresent ?? false;

  bool videoAllowed(ExportVideoContainer container, ExportVideoCodec codec) =>
      writtenByTheApp(container) ||
      (_osPairs[(container, codec)] ?? false) ||
      ffmpegPresent;

  /// Why a pair is off; null while it is on.
  String? videoBlockedReason(
    ExportVideoContainer container,
    ExportVideoCodec codec,
  ) {
    if (videoAllowed(container, codec)) {
      return null;
    }
    return ffmpegKnown
        ? AppText.strings.exNeedsFfmpeg
        : AppText.strings.exCheckingEncoders;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
