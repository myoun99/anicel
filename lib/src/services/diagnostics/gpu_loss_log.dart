import 'kept_log.dart';

/// What the app was doing when a graphics device went — written the moment
/// the app hears it, and kept across runs.
///
/// 🗣️H63 (관제 2026-11-18, the user's release app frozen on its last
/// picture twice while the conte played — NVIDIA, nvlddmkm 153): one forced
/// run of the same file on a copy did not reset the device, so the next real
/// reset is to leave its own evidence. The user goes on working as before;
/// when it happens again, this file says which device's work stopped, what
/// was playing where, and on what canvas.
///
/// The loss's own question ends in 「save and start again」, so the file is
/// one no launch resets ([KeptLog]).
abstract final class GpuLossLog {
  static const KeptLog _log = KeptLog('gpu-loss-log.txt');

  /// How many losses the file keeps, the newest last.
  static const int kept = KeptLog.kept;

  /// The line each loss starts with.
  static const String opening = KeptLog.opening;

  /// Where the log lives — test-redirected like every container path.
  static String logPath() => _log.path;

  /// Writes one loss: [title] after its time, the build, then [lines]
  /// ([KeptLog.write]).
  static void write(String title, List<String> lines) =>
      _log.write(title, lines);
}
