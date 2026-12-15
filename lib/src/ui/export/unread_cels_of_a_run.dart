import '../../models/brush_frame_key.dart';
import '../dialogs/unread_cel_window.dart';

/// The pictures one export met that would not read, and what the person
/// said of them: [leftOut], which its files go without and its end notice
/// names. One per export — the next asks again.
///
/// 🗣️an-export-goes-out-without-a-cel-it-could-not-read-a-moment-Q2 (유저
/// 12-16 「추천대로」 = b): 「뺀 채로 내보내기」 pressed once leaves every
/// picture that does not read out of the rest of that export without
/// asking — a working copy the app set aside goes with every picture it
/// held, and asking of each stopped the export as many times.
class UnreadCelsOfARun {
  /// The pictures this export's files go without.
  final Set<BrushFrameKey> leftOut = {};

  /// Whether the person said to leave out what does not read (-Q2).
  bool _leavesOut = false;

  /// [cel] would not read as a frame was made: [ask] puts the window up
  /// with its two ways — unless this export already leaves such pictures
  /// out, when [cel] joins [leftOut] unasked. Answers whether the frame is
  /// made again: false only where the window went with neither pressed
  /// (its export torn down), and the export stops.
  Future<bool> met(
    BrushFrameKey cel, {
    required Future<void> Function(List<UnreadCelWay> ways) ask,
    required Future<bool> Function() readAgain,
  }) async {
    if (_leavesOut) {
      leftOut.add(cel);
      return true;
    }
    var read = false;
    await ask(
      waysToExportPastAnUnreadCel(
        readAgain: () async => read = await readAgain(),
        leaveOut: () {
          leftOut.add(cel);
          _leavesOut = true;
        },
      ),
    );
    return read || leftOut.contains(cel);
  }
}
