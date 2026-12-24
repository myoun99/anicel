import 'package:gpu_engine/gpu_engine.dart' show GpuRefused;

import '../../models/import/import_warning.dart';
import '../dialogs/refused_frame_window.dart';
import '../dialogs/unread_cel_window.dart' show UnreadCelWay;
import '../text/place_lines.dart' show FramePlaceLabel, cutNameWritten;
import 'export_plan.dart' show ExportFrameTask;

/// What a run was making as the graphics device refused it: a frame [of] a
/// cut — or, where it is no [frame], the file called so.
typedef RefusedPlace = ({String of, int? frame});

/// [task]'s frame as it is named where it is refused: its cut, and where in
/// it — one of a gap, which other tracks may play over, by the cut it is
/// before.
RefusedPlace refusedPlaceOf(ExportFrameTask task) => (
  of: cutNameWritten(task.cut.name),
  frame: task.isGap ? null : task.frameIndex,
);

/// The frames one export met that the graphics device refused, its device
/// standing, and what the person said of them. One per export — the next
/// asks again.
///
/// 🚨ONE REFUSED FRAME IS NOT THE EXPORT'S END (card a-tall-wave-warp-is-
/// refused-by-the-engine-and-blanks-the-canvas, 1.0.2 — 관제: 「한 컷이
/// 거절돼도 나머지 컷은 내보내지고, 무엇을 못 했는지 말해야 합니다」). ↩️One
/// cut's effect asked for more than a page of tiles holds, and the film of
/// every cut ended at its first frame, the engine's words in the status bar.
///
/// By the law of a picture that would not read (`UnreadCelsOfARun`, 🗣️an-
/// export-goes-out-without-a-cel-it-could-not-read-a-moment-Q1 · Q2): said
/// as it is met, with the choice, and 「뺀 채로 내보내기」 pressed once leaves
/// the rest out unasked. ⛔Not one class with it: a picture that would not
/// read is left out of a frame that is made all the same, by what draws it;
/// a frame refused is not made at all.
class RefusedFramesOfARun {
  final List<RefusedPlace> _leftOut = [];

  /// How many were left out so far.
  int get count => _leftOut.length;

  /// Whether the person said to leave out what is refused.
  bool _leavesOut = false;

  /// [render] — a frame or a file of this export — or [without], what goes
  /// out in its place, where the device refused it and the person leaves it
  /// out: [ask] puts the window up with its two ways, unless this export
  /// leaves such frames out already.
  ///
  /// It stops with the refusal where the window went with neither pressed,
  /// and where the device is gone or a freed thing was asked of
  /// ([GpuRefused.ofTheJobItself]): what comes after would be refused too.
  Future<T> past<T>(
    Future<T> Function() render, {
    required RefusedPlace place,
    required Future<T> Function() without,
    required Future<void> Function(GpuRefused why, List<UnreadCelWay> ways)
    ask,
  }) async {
    while (true) {
      try {
        return await render();
      } on GpuRefused catch (why) {
        if (!why.ofTheJobItself || !await _answered(why, ask)) {
          rethrow;
        }
      }
      if (_leavesOut) {
        _leftOut.add(place);
        return without();
      }
    }
  }

  /// Whether the export goes on past [why]: the frame made again, or left
  /// out ([_leavesOut]).
  Future<bool> _answered(
    GpuRefused why,
    Future<void> Function(GpuRefused why, List<UnreadCelWay> ways) ask,
  ) async {
    if (_leavesOut) {
      return true;
    }
    var again = false;
    await ask(
      why,
      waysToExportPastARefusedFrame(
        drawAgain: () => again = true,
        leaveOut: () => _leavesOut = true,
      ),
    );
    return again || _leavesOut;
  }

  /// What the end says of what was left out, a line each — frames of one cut
  /// that follow one another on one line, each end as [framePlace] writes a
  /// frame's place: a cut whose effect is refused is refused at every frame.
  Set<ImportWarning> leftOutSaid(FramePlaceLabel framePlace) {
    final runs = <({String of, int? from, int? to})>[];
    for (final (:of, :frame) in _leftOut) {
      final last = runs.lastOrNull;
      final follows =
          last != null && last.of == of && frame != null && last.to == frame - 1;
      if (follows) {
        runs.last = (of: of, from: last.from, to: frame);
      } else {
        runs.add((of: of, from: frame, to: frame));
      }
    }
    return {
      for (final (:of, :from, :to) in runs)
        ImportWarning.frameLeftOutRefused(
          refusedPlaceLine(of, from: from, to: to, framePlace: framePlace),
        ),
    };
  }
}

/// [of], and the frames of it from [from] to [to] where it has any.
String refusedPlaceLine(
  String of, {
  required int? from,
  required int? to,
  required FramePlaceLabel framePlace,
}) => switch ((from, to)) {
  (final from?, final to?) when from != to =>
    '$of · ${framePlace(from)}–${framePlace(to)}',
  (final from?, _) => '$of · ${framePlace(from)}',
  _ => of,
};
