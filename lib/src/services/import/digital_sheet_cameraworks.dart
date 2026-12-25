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

/// The cut a sheet's cameraworks are read for.
typedef CameraworkCut = ({
  CanvasSize canvas,
  CutCamera camera,

  /// The project's camera frame.
  CanvasSize frame,

  /// Whether its track has a cut beside it, for an O.L to cross into.
  ({bool before, bool after}) neighbours,
});

/// [rows] read into what each of a cut's rows takes.
///
/// 🗣️유저 2026-12-19: 「카메라 지시는 PAN같은 카메라 지시면 카메라레이어에
/// 반영하는게 목표긴해」 · (판단 = 관제, 유저가 맡김 2026-12-20, 클튜 기준):
/// by a span's numbers — untouched ones are a direction alone; ones that
/// change are the camera's, keyed where the span starts and ends, and the
/// camera row writes its name itself ([cameraMoves]), so no direction says
/// it again but one whose words that name would lose; ones that stand
/// somewhere put the camera there and stay a direction. The five screen
/// changes are the transition row's — an O.L only where there is the cut it
/// crosses into, and of two over one another the first column's: a track goes
/// through one at a time. What the transition row does not take is a direction
/// of its own column. 🐛2026-12-22 (상담): an F.O and a W.O of two columns
/// over the same frames threw, the sheet half laid — and of two that started
/// together the first was gone with no word.
///
/// [duration] is the sheet's.
CameraworksRead readCameraworks(
  List<DigitalSheetCameraRow> rows, {
  required int duration,
  required CameraworkCut cut,
  required CameraInstructionSet vocabulary,
}) {
  final CameraworkCut(:canvas, :camera, :frame, :neighbours) = cut;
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
          _hasItsCuts(def, work, duration: duration, neighbours: neighbours) &&
          !transitions.entries.any(
            (other) =>
                other.key < work.start + work.length &&
                work.start < other.key + other.value.length,
          )) {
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
    // A PAN UP's word is its text here, and what stands beside it follows.
    text: work.text.isEmpty ? text : [?text, work.text].join(' '),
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

/// What a sheet's six numbers are counted from, and what it is here.
///
/// 🔎Both programs write where the camera's middle is in pixels, and neither
/// writes how large the canvas is (관제 2026-12-19): Clip Studio counts from
/// the canvas's top left, its margins in, so a camera nobody touched stands
/// on the canvas's middle (432 · 324 of 864 × 648); the Toei counts from the
/// camera at rest, 0 · 0.
final class _SheetCanvas {
  const _SheetCanvas._(
    this._rest,
    this._middle, {
    this.spread = 1,
    this.near = 1,
  });

  /// Read off the [works] a sheet writes, for a cut whose camera rests on
  /// [middle] and a project that looks through [frame].
  ///
  /// The canvas is the cut's own where the sheet shows its camera at rest on
  /// [middle], and where it shows no rest at all — the sheet of the pictures
  /// it is laid with. ⚠️A camera at rest on another middle is of another
  /// canvas: its places are taken from there and as far apart as its frame
  /// is larger or smaller than this one's, or a PAN nobody gave numbers
  /// would put the camera off this canvas's middle (🗣️유저 2026-12-20:
  /// 「좌표가 기본값인채로 안바뀌니까」 is no camera move).
  ///
  /// Such a rest is looked for where a work starts and ends alone: a pan
  /// across the canvas goes by places that look like one.
  factory _SheetCanvas.of(
    List<DigitalSheetCamerawork> works, {
    required CanvasPoint middle,
    required CanvasSize frame,
  }) {
    final stood = [for (final work in works) ?work.camera];
    final values = stood.expand((values) => values);
    if (values.any((value) => value.x == 0 && value.y == 0)) {
      return _SheetCanvas._(CanvasPoint(x: 0, y: 0), middle);
    }
    final size = _frameSizeFactor(values, frame);
    bool asDrawn(DigitalSheetCameraValue value) =>
        value.scale == 100 && value.rotation == 0;
    final rest = values.any(
      (value) =>
          asDrawn(value) && value.x == middle.x && value.y == middle.y,
    )
        ? null
        : stood
              .expand((values) => [values.first, values.last])
              .where((value) => asDrawn(value) && _isAMiddle(value))
              .firstOrNull;
    return rest == null
        ? _SheetCanvas._(middle, middle, near: size)
        : _SheetCanvas._(
            CanvasPoint(x: rest.x, y: rest.y),
            middle,
            spread: size,
          );
  }

  /// The camera at rest as the sheet writes it, and here.
  final CanvasPoint _rest;
  final CanvasPoint _middle;

  /// Whether a camera at rest is one nothing was written of: the Toei's 0 · 0,
  /// where Clip Studio writes the middle's own place.
  bool get restIsUnwritten => _rest.x == 0 && _rest.y == 0;

  /// How far apart here two places a pixel apart there are: another
  /// canvas's pictures are as large as its frame.
  final double spread;

  /// How many times as near a camera here stands to show what the sheet's
  /// shows, of the same pictures: a frame of 1920 × 1080 sees as much of them
  /// as one of 1280 × 720 at two thirds of its size.
  final double near;

  /// [value]'s place here.
  CanvasPoint placeOf(DigitalSheetCameraValue value) => _rest == _middle
      ? CanvasPoint(x: value.x, y: value.y)
      : CanvasPoint(
          x: _middle.x + (value.x - _rest.x) * spread,
          y: _middle.y + (value.y - _rest.y) * spread,
        );

  /// How many times as large [frame] is as the sheet's: Clip Studio turns a
  /// camera about its frame's own middle, so 960 · 540 is a frame of 1920 ×
  /// 1080. ⚠️1 for a frame of another shape than this project's: a point
  /// moved by hand is no middle, and the Toei writes none (0 · 0).
  static double _frameSizeFactor(
    Iterable<DigitalSheetCameraValue> values,
    CanvasSize frame,
  ) {
    final middles = {
      for (final value in values) (x: value.pivotX, y: value.pivotY),
    };
    if (middles.length != 1) {
      return 1;
    }
    final (:x, :y) = middles.single;
    final sameShape =
        x > 0 && y > 0 && (2 * x * frame.height / frame.width - 2 * y).abs() < 1;
    return sameShape ? frame.width / (2 * x) : 1;
  }

  /// Whether [value]'s place can be a canvas's middle. ⚠️A guess: no sheet
  /// writes how large its canvas is (관제 2026-12-20), so one is known by its
  /// middle alone — the canvas is whole pixels, and the frame with a margin
  /// in its proportion, as Clip Studio lays one.
  static bool _isAMiddle(DigitalSheetCameraValue value) =>
      value.pivotX > 0 &&
      value.pivotY > 0 &&
      value.x >= value.pivotX &&
      (value.x * 2) % 1 == 0 &&
      (value.y * 2) % 1 == 0 &&
      (value.x * value.pivotY / value.pivotX - value.y).abs() < 1;
}

/// The camera numbers a sheet's works carry.
class _CameraNumbers {
  _CameraNumbers(
    this.works, {
    required CanvasSize canvas,
    required CanvasSize frame,
  }) : _middle = defaultCameraPoseFor(canvas),
       _canvas = _SheetCanvas.of(
         works,
         middle: defaultCameraPoseFor(canvas).center,
         frame: frame,
       );

  final List<DigitalSheetCamerawork> works;

  /// Where a camera nobody touched stands.
  final CameraPose _middle;

  /// What the numbers are counted from.
  final _SheetCanvas _canvas;

  /// [value] as the app stands a camera: the frame's middle, its size and
  /// its turn, clockwise, are both's — its size of the sheet's own frame. The
  /// point it turns about is not asked — it moves no picture by itself.
  CameraPose _poseOf(DigitalSheetCameraValue value) => CameraPose(
    center: _canvas.placeOf(value),
    scale: value.scale > 0 ? value.scale / 100 : 1,
    rotationDegrees: value.rotation,
  );

  /// [value] as a camera of this project shows what the sheet's does.
  CameraPose _shownAs(DigitalSheetCameraValue value) {
    final pose = _poseOf(value);
    return pose.copyWith(scale: pose.scale / _canvas.near);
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
      if (_canvas.restIsUnwritten && of(work) == _CameraSaid.nothing) {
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
  /// moves it starts and ends — 🗣️유저 2026-12-20: 「해당 지시의 시작과 끝에만
  /// 두는거 ok … 중간에 이징 걸려있다면 우리식으로 … tvp나 클튜 임포트하듯이 법
  /// 통일」 — and where one way between two does not play it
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
        scale: keyedWhere((pose) => pose.scale),
        rotation: keyedWhere((pose) => pose.rotationDegrees),
      ),
    );
  }
}
