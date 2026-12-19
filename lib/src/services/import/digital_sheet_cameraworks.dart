import 'dart:collection';

import '../../models/camera_instruction.dart';
import '../../models/camera_moves.dart';
import '../../models/camera_pose.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_size.dart';
import '../../models/cut_camera.dart';
import '../../models/exposure_instruction.dart';
import '../../models/import/digital_sheet.dart';
import '../camera_pose_resolver.dart';
import '../export/digital_sheet_terms.dart';
import 'camera_track.dart';

/// Where a sheet's camerawork goes in a cut ([readCameraworks]).
typedef CameraworksRead = ({
  /// The camera it says — null where it says none, or what the cut's camera
  /// already plays: the cut keeps its own.
  CutCamera? camera,

  /// What is left for the direction rows, a column's at a time, the columns
  /// that say nothing left out.
  List<DirectionColumn> directions,

  /// What is the transition row's, on the sheet's own frames.
  SplayTreeMap<int, InstructionEvent> transitions,

  /// The vocabulary the words are read in ([DigitalSheetWords]).
  CameraInstructionSet vocabulary,
});

/// A camerawork column by its name: what it says, each by its first frame.
typedef DirectionColumn = ({
  String name,
  SplayTreeMap<int, InstructionEvent> spans,
});

/// What of the camera the six numbers of a sheet say.
enum _CameraSaid {
  /// None: the sheet writes no numbers, or the numbers of a camera nobody
  /// touched — 🗣️유저 2026-12-20: 「pan이라쓰고 카메라가 아니라 배경
  /// 움직이기 이런거일 가능성도 있으니 … 좌표값은 기본값인채로 … pan이지만
  /// 카메라 움직임은 아니다로도 해석가능하잖아」.
  nothing,

  /// It stands somewhere it was put.
  stands,
  moves,
}

/// [rows] read into what each of a cut's rows takes.
///
/// 🗣️유저 2026-12-19: 「카메라 지시는 PAN같은 카메라 지시면 카메라레이어에
/// 반영하는게 목표긴해」 · (판단 = 관제, 유저가 맡김 2026-12-20, 클튜 기준):
/// by a span's numbers — untouched ones are a direction alone; ones that
/// change are the camera's, keyed where the span starts and ends, and the
/// camera row writes its name itself ([cameraMoves]), so no direction says
/// it again but one whose words that name would lose; ones that stand
/// somewhere put the camera there and stay a direction. The five screen
/// changes are the transition row's — an O.L only where [neighbours] has
/// the cut it crosses into.
///
/// [canvas] and [camera] are the cut's, [frame] the project's camera frame;
/// [duration] is the sheet's.
CameraworksRead readCameraworks(
  List<DigitalSheetCameraRow> rows, {
  required int duration,
  required CanvasSize canvas,
  required CanvasSize frame,
  required CutCamera camera,
  required CameraInstructionSet vocabulary,
  required ({bool before, bool after}) neighbours,
}) {
  final words = DigitalSheetWords(vocabulary);
  final numbers = _CameraNumbers([
    for (final row in rows) ...row.works,
  ], canvas: canvas, frame: frame);
  final said = numbers.camera();
  final saidAlready =
      said == null ||
      numbers.byFrame.entries.every(
        (shown) => cameraPosePlays(
          resolveCameraPoseAt(
            camera: camera,
            canvasSize: canvas,
            frameIndex: shown.key,
          ),
          shown.value,
        ),
      );

  final moves = cameraMoves((saidAlready ? camera : said).track);

  /// Whether the camera moves over [work], and each move there is one that
  /// [writesIt].
  bool rowWrites(
    DigitalSheetCamerawork work,
    bool Function(CameraMove move) writesIt,
  ) {
    final over = moves.where(
      (move) =>
          move.from < work.start + work.length - 1 && move.to > work.start,
    );
    return numbers.of(work) == _CameraSaid.moves &&
        over.isNotEmpty &&
        over.every(writesIt);
  }

  final transitions = SplayTreeMap<int, InstructionEvent>();
  final directions = <DirectionColumn>[];
  for (final (:name, :works) in rows) {
    final spans = SplayTreeMap<int, InstructionEvent>();
    for (final work in works) {
      // The word our own sheets say the move by ([digitalSheetTermOfMove]).
      // ⚠️Asked before the word is read, which would take one we have no
      // term for into the vocabulary.
      if (_saysItsTermAlone(work) &&
          rowWrites(
            work,
            (move) => work.term == digitalSheetTermOfMove(move),
          )) {
        continue;
      }
      final writing = _writingOf(work, words);
      final event = InstructionEvent.of(writing, length: work.length);
      final def = event.defIn(words.vocabulary.defById);
      if (def != null &&
          cameraInstructionIsTransition(def) &&
          _hasItsCuts(def, work, duration: duration, neighbours: neighbours)) {
        transitions[work.start] = event;
      } else if (!rowWrites(
        work,
        (move) =>
            !move.turning &&
            writing == ExposureInstruction(instructionId: move.term),
      )) {
        spans[work.start] = event;
      }
    }
    if (works.isNotEmpty) {
      directions.add((name: name, spans: spans));
    }
  }
  return (
    camera: saidAlready ? null : said,
    directions: directions,
    transitions: transitions,
    vocabulary: words.vocabulary,
  );
}

bool _saysItsTermAlone(DigitalSheetCamerawork work) =>
    work.text.isEmpty && work.endA == null && work.endB == null;

/// What [work] writes, its ends with it.
ExposureInstruction _writingOf(
  DigitalSheetCamerawork work,
  DigitalSheetWords words,
) {
  final ExposureInstruction(:instructionId, :text, :strength) = words.read(
    work.term,
  );
  return ExposureInstruction(
    instructionId: instructionId,
    text: work.text.isEmpty ? text : work.text,
    valueA: work.endA,
    valueB: work.endB,
    strength: strength,
  );
}

/// Whether [work], a transition, has the cuts it is over: a fade its own,
/// an O.L the one on the side of the sheet it runs to.
bool _hasItsCuts(
  CameraInstructionDef def,
  DigitalSheetCamerawork work, {
  required int duration,
  required ({bool before, bool after}) neighbours,
}) =>
    def.markType != CameraInstructionMarkType.ol ||
    neighbours.before && work.start == 0 ||
    neighbours.after && work.start + work.length == duration;

/// The camera numbers a sheet's works carry.
class _CameraNumbers {
  _CameraNumbers(
    this.works, {
    required CanvasSize canvas,
    required CanvasSize frame,
  }) : _middle = defaultCameraPoseFor(canvas),
       _fromTheMiddle = works.any(
         (work) => work.camera?.any(_atZero) ?? false,
       ),
       _zoomAtItsOwnSize = _zoomOf(works, frame);

  final List<DigitalSheetCamerawork> works;

  /// Where a camera nobody touched stands.
  final CameraPose _middle;

  /// Whether the sheet counts from the middle of the canvas, not from its
  /// top left: 0 · 0 is the Toei's camera at rest (「0 · 0 이면 「안 적음」
  /// 으로 읽어야지 왼쪽 위로 옮기면 안 된다」, 관제 2026-12-19), where Clip
  /// Studio writes the middle's own place.
  final bool _fromTheMiddle;

  /// The zoom that shows here what the sheet's camera shows at 100% — 1
  /// where its frame is this project's, or it does not say how large its
  /// frame is ([_zoomOf]).
  final double _zoomAtItsOwnSize;

  /// A scale is of the frame of the program that wrote it, and the frame's
  /// size is in the numbers: Clip Studio turns a camera about its frame's
  /// own middle, so 960 · 540 is a frame of 1920 × 1080, which a project of
  /// 1280 × 720 looks at two thirds as close. ⚠️Only for a frame of this
  /// project's shape: a point moved by hand is no middle, and the Toei
  /// writes none (0 · 0).
  static double _zoomOf(
    List<DigitalSheetCamerawork> works,
    CanvasSize frame,
  ) {
    final middles = {
      for (final work in works)
        for (final value in work.camera ?? const <DigitalSheetCameraValue>[])
          (x: value.pivotX, y: value.pivotY),
    };
    if (middles.length != 1) {
      return 1;
    }
    final (:x, :y) = middles.single;
    final sameShape =
        x > 0 && y > 0 && (2 * x * frame.height / frame.width - 2 * y).abs() < 1;
    return sameShape ? frame.width / (2 * x) : 1;
  }

  static bool _atZero(DigitalSheetCameraValue value) =>
      value.x == 0 && value.y == 0;

  /// [value] as the app stands a camera: the frame the larger the farther
  /// back, its turn clockwise both, its scale of the sheet's own frame. The
  /// point it turns about is not asked — it moves no picture by itself.
  CameraPose _poseOf(DigitalSheetCameraValue value) => CameraPose(
    center: _fromTheMiddle
        ? CanvasPoint(
            x: _middle.center.x + value.x,
            y: _middle.center.y + value.y,
          )
        : CanvasPoint(x: value.x, y: value.y),
    zoom: value.scale > 0 ? 100 / value.scale : 1,
    rotationDegrees: value.rotation,
  );

  /// [value] as a camera of this project shows what the sheet's does.
  CameraPose _shownAs(DigitalSheetCameraValue value) {
    final pose = _poseOf(value);
    return pose.copyWith(zoom: pose.zoom * _zoomAtItsOwnSize);
  }

  _CameraSaid of(DigitalSheetCamerawork work) {
    final poses = [for (final value in work.camera ?? const []) _poseOf(value)];
    if (poses.every((pose) => pose == _middle)) {
      return _CameraSaid.nothing;
    }
    return poses.every((pose) => pose == poses.first)
        ? _CameraSaid.stands
        : _CameraSaid.moves;
  }

  /// The pose on each frame a work says one, the columns' first to say it
  /// winning — and on the frames between two of them the one before: the
  /// camera stands where it was left. Empty where no work says one.
  late final SplayTreeMap<int, CameraPose> byFrame = _byFrame();

  SplayTreeMap<int, CameraPose> _byFrame() {
    final shown = SplayTreeMap<int, CameraPose>();
    if (works.every((work) => of(work) == _CameraSaid.nothing)) {
      return shown;
    }
    for (final work in works) {
      // The middle written out is a place among others'; 0 · 0 · 100 · 0 is
      // nothing written.
      if (_fromTheMiddle && of(work) == _CameraSaid.nothing) {
        continue;
      }
      for (final (offset, value) in (work.camera ?? const []).indexed) {
        shown.putIfAbsent(work.start + offset, () => _shownAs(value));
      }
    }
    for (var frame = shown.firstKey()!; frame < shown.lastKey()!; frame += 1) {
      shown.putIfAbsent(frame + 1, () => shown[frame]!);
    }
    return shown;
  }

  /// The camera that plays [byFrame], each of its lanes keyed where a work
  /// moves it starts and ends — 🗣️(유저가 맡김 2026-12-20): 「시작과 끝에만
  /// 키」 — and where one way between two does not play it
  /// ([cutCameraOfFramePoses]). Null where no work says one.
  CutCamera? camera() {
    if (byFrame.isEmpty) {
      return null;
    }
    final starts = {for (final work in works) work.start};
    Iterable<int> keyedWhere(Object Function(CameraPose pose) lane) sync* {
      for (final work in works) {
        final end = work.start + work.length - 1;
        if (of(work) != _CameraSaid.moves) {
          continue;
        }
        final stood = {
          for (var frame = work.start; frame <= end; frame += 1)
            lane(byFrame[frame]!),
        };
        if (stood.length == 1) {
          continue;
        }
        yield work.start;
        // A way that runs on into the next work ends on its first frame.
        if (!starts.contains(end + 1)) {
          yield end;
        }
      }
    }

    return cutCameraOfFramePoses(
      byFrame,
      keyedOn: (
        position: keyedWhere((pose) => pose.center),
        zoom: keyedWhere((pose) => pose.zoom),
        rotation: keyedWhere((pose) => pose.rotationDegrees),
      ),
    );
  }
}
