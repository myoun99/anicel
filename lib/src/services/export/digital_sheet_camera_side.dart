import '../../models/camera_instruction.dart';
import '../../models/camera_moves.dart';
import '../../models/canvas_size.dart';
import '../../models/cut.dart';
import '../../models/layer.dart';
import '../camera_pose_resolver.dart';
import 'digital_sheet_spans.dart';
import 'digital_sheet_terms.dart';

/// A track of a digital sheet's camerawork field, by its name in the header.
typedef DigitalSheetCameraworkTrack = ({
  String name,
  Iterable<DigitalSheetFrame> frames,
});

/// The camerawork field of [cut]'s digital sheet — the XDTS's and the
/// TDTS's alike, in the order its printed sheet stands them (A5-4): the
/// camera row's moves ([_cameraFrames]), its screen changes ([transitions],
/// the track's row as it stands on the cut), then the direction rows
/// ([directions]).
///
/// 🗣️(유저가 맡김 2026-12-20, 판단 = 관제, 클튜 기준): 「카메라 움직임과
/// 전환도 쓴다」. ↩️The direction rows alone were written: a camera that
/// moved, and an F.O, printed on paper and reached no file.
///
/// 🗣️유저 2026-12-25 (「그렇게 하자」, to 「시트의 카메라란이 파일로 나간
/// 것이라 구간마다」): the camera's moves are the timesheet's CAM column gone
/// to a file, a move from each key to the next. ↩️Once to a move that runs on
/// through a key (2026-12-24).
///
/// The camera has its track where it moves, the transitions where one is on
/// the cut; a direction row has one whatever it says. [valuesOf] is what an
/// event writes on its first frame — nothing of it, null — and [written] one
/// of [digitalSheetTerms] as the format writes it.
List<DigitalSheetCameraworkTrack> digitalSheetCameraworks(
  Cut cut, {
  required CanvasSize cameraSize,
  required Layer? transitions,
  required List<Layer> directions,
  required int duration,
  required List<String>? Function(InstructionEvent event) valuesOf,
  required String Function(String term) written,
}) {
  DigitalSheetCameraworkTrack rowOf(Layer row) => (
    name: row.name,
    frames: digitalSheetSpanFrames(
      digitalSheetInstructionSpans(row, valuesOf),
      duration,
    ),
  );
  final camera = cut.layers.cameraLayer;
  final track = cut.camera.track;
  final moves = camera != null && camera.onTimesheet
      ? cameraMoves(track)
      : const <CameraMove>[];
  return [
    if (moves.isNotEmpty)
      (
        name: camera!.name,
        frames: _cameraFrames(
          cut,
          moves,
          cameraSize: cameraSize,
          written: written,
        ).where((frame) => frame.frame < duration),
      ),
    if (transitions != null && transitions.instructions.isNotEmpty)
      rowOf(transitions),
    for (final row in directions) rowOf(row),
  ];
}

/// [moves], [cut]'s camera's, as Clip Studio writes a camera folder's: over
/// each the Toei's word for it ([digitalSheetTermOfMove]) on its first frame
/// and `SYMBOL_HYPHEN` on the rest, the six numbers of where the camera
/// stands after it on every one — as it plays there, its eases with it
/// (관제 2026-12-19, Clip Studio's own file).
///
/// A move runs to the key it ends on; one that the next begins on hands it
/// that key's frame.
Iterable<DigitalSheetFrame> _cameraFrames(
  Cut cut,
  List<CameraMove> moves, {
  required CanvasSize cameraSize,
  required String Function(String term) written,
}) sync* {
  final starts = {for (final move in moves) move.from};
  for (final move in moves) {
    final end = starts.contains(move.to) ? move.to : move.to + 1;
    for (var frame = move.from; frame < end; frame += 1) {
      yield (
        frame: frame,
        values: [
          if (frame == move.from)
            written(digitalSheetTermOfMove(move))
          else
            xdtsHyphen,
          ..._numbersOn(frame, cut, cameraSize),
        ],
      );
    }
  }
}

/// Where [cut]'s camera stands on [frame], in a digital sheet's six numbers
/// and their order (`DigitalSheetCameraValue`): its centre on the canvas
/// from the top left, how large its frame is in percent — the larger the
/// farther back — its turn, clockwise, and the point of its frame it turns
/// about, which is its middle here as it is in Clip Studio.
List<String> _numbersOn(int frame, Cut cut, CanvasSize cameraSize) {
  final pose = resolveCameraPoseAt(
    camera: cut.camera,
    canvasSize: cut.canvasSize,
    frameIndex: frame,
  );
  return [
    pose.center.x,
    pose.center.y,
    pose.scale * 100,
    pose.rotationDegrees,
    cameraSize.width / 2,
    cameraSize.height / 2,
  ].map(_number).toList();
}

/// [value] as both programs write one, a decimal at the least (「486.9」,
/// 「100.0」) — to the thousandth: a tenth of a degree or of a percent is
/// farther than a camera read back may stand from the one written
/// (`cameraPosePlays`).
String _number(double value) =>
    value.toStringAsFixed(3).replaceFirst(RegExp(r'0{1,2}$'), '');
