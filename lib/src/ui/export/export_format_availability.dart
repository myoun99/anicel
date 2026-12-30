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
/// the answer arrives — honest at every moment), and a pick already on
/// one of them stays ([videoAnswer]).
///
/// 🚨Asked on a worker: the answer is awaited, but the program is started by
/// the thread that asks, and it stands till the system has it running. ↩️Run
/// here till 2026-12-27 — the user's app stood 1.18 s as the export window
/// opened, 12-26 (card the-export-window-starts-a-program-on-the-screens-
/// thread).
///
/// 🚨So is the system after an H.265 encoder ([_looksForAnEncoder]). 🔬Asked
/// here till 2026-12-28, the first ask of a run stood the app 0.1 s on
/// Surface and on the main PC, any later one a millisecond (card
/// the-export-window-asks-the-codecs-on-the-screens-thread).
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
        if (encoder == null || !encoder.isSupported) {
          _osPairs[(container, codec)] = false;
        } else if (_looksForAnEncoder(codec)) {
          unawaited(
            _hear(
              onAWorker(_takes(encoder, container, codec)),
              (takes) => _osPairs[(container, codec)] = takes,
            ),
          );
        } else {
          _osPairs[(container, codec)] = encoder.probe(
            container: container.abiValue,
            codec: codec.abiValue,
          );
        }
      }
    }
    unawaited(
      _hear(
        ffmpegCheck?.call() ?? onAWorker(_ffmpegAnswers),
        (present) => _ffmpegPresent = present,
      ),
    );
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

  /// Whether the OS encoder takes each pair; one it has not answered yet is
  /// not here.
  final Map<(ExportVideoContainer, ExportVideoCodec), bool> _osPairs = {};
  bool? _ffmpegPresent;
  bool _disposed = false;

  /// How many times this isolate asked the machine what takes it time to
  /// answer: ffmpeg started to see whether it is there, an H.265 encoder
  /// looked for — none a worker did.
  @visibleForTesting
  static int debugAskedHere = 0;

  /// Whether the OS has to look for an encoder of [codec] to answer: H.265,
  /// which Windows lists its encoders for and Android makes one of. Every
  /// other pair is a law of the platform's, told at once (`probe` in
  /// native/video's export).
  static bool _looksForAnEncoder(ExportVideoCodec codec) =>
      codec == ExportVideoCodec.h265;

  static bool Function() _takes(
    QaVideoEncoder encoder,
    ExportVideoContainer container,
    ExportVideoCodec codec,
  ) => () {
    debugAskedHere += 1;
    return encoder.probe(
      container: container.abiValue,
      codec: codec.abiValue,
    );
  };

  static Future<bool> _ffmpegAnswers() async {
    debugAskedHere += 1;
    try {
      final result = await Process.run('ffmpeg', const ['-version']);
      return result.exitCode == 0;
    } on Object {
      return false;
    }
  }

  Future<void> _hear(Future<bool> asked, void Function(bool) keep) async {
    final answer = await asked;
    if (_disposed) {
      return;
    }
    keep(answer);
    notifyListeners();
  }

  /// Whether this machine writes the pair — null while nothing that could
  /// has said it does and something has not answered yet.
  bool? videoAnswer(ExportVideoContainer container, ExportVideoCodec codec) {
    if (writtenByTheApp(container)) {
      return true;
    }
    final answers = [_osPairs[(container, codec)], _ffmpegPresent];
    if (answers.contains(true)) {
      return true;
    }
    return answers.contains(null) ? null : false;
  }

  /// Why a pair is off; null while it is on.
  String? videoBlockedReason(
    ExportVideoContainer container,
    ExportVideoCodec codec,
  ) => switch (videoAnswer(container, codec)) {
    true => null,
    false => AppText.strings.exNeedsFfmpeg,
    null => AppText.strings.exCheckingEncoders,
  };

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
