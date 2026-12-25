import '../core/neighbour_pairs.dart';
import 'camera_instruction.dart';
import 'camera_pose.dart' show CameraPose;
import 'camera_work_marks.dart' show cameraKeyLabel;
import 'canvas_point.dart';
import 'key_range_move.dart' show transformKeyAgreedNames;
import 'transform_track.dart';

/// One stretch of a camera between two of its keys — from the key on
/// [from] to the next, on [to] — and the move it makes there, as the
/// glossary's id ([term]); [turning] where the turn changes along with it.
typedef CameraMove = ({int from, int to, String term, bool turning});

/// The id a turn alone is written under — a term no vocabulary need hold
/// (🗣️I-225-Q1 a: off the list a direction row picks from, on the sheet
/// still); one that does names it its way.
const cameraTurnTerm = 'rotate';

/// What a turn is written as where the vocabulary holds no [cameraTurnTerm]
/// (I-89: 「회전은 모아트기준대로」).
const cameraTurnWord = '回転';

/// The glossary's id for a camera standing still
/// (`CameraInstructionSet.standard`): what the conte writes beside a move,
/// where the same cell has none (I-93, `conteCameraStretches`).
const cameraFixTerm = 'fix';

/// What every key of a camera's [track] is called, by the frame it stands on
/// ([cameraKeyLabel]).
Map<int, String> cameraKeyLabels(TransformTrack track) {
  final names = transformKeyAgreedNames(track);
  return {
    for (final frame in track.keyedFrames)
      frame: cameraKeyLabel(names[frame], frame),
  };
}

/// THE CAMERA'S MOVES AS THE SHEET NAMES THEM (I-73 ⑤): each stretch
/// between two of [track]'s keys that moves, with its term. The canvas, the
/// camera rows, the timesheet's CAM column and the digital sheets write each;
/// a paper's fixed lines call those that run on one move
/// ([cameraMovesRunTogether]).
///
/// 🗣️유저 2026-10-08: 「이 선 중앙에 카메라 움직임에 따라 지시명도
/// 적을거거든? 상하좌우로만 움직이면 팬, 확대가 있으면 상화좌우 있더라도
/// T.U, 축소면 같은규칙으로 T.B 이렇게? … 이거는 타임시트패널에도 동일하게
/// 표기하게할거야. 지시로서」 — the picture growing is T.U, the camera's frame
/// shrinking ([CameraPose.scale]), and shrinking T.B, whatever moves with it;
/// the position alone is PAN. A stretch that does not move has no term, only
/// its line.
///
/// 🗣️I-89 (유저 2026-10-10): 「그리고 회전은 모아트기준대로 하자」 — the
/// turn alone is 回転, and a T.U · T.B · PAN the turn changes along with
/// is written after 回転 (「回転 T.B」, [cameraMoveWord]). ↩️「3. 회전도
/// PAN으로 인식하도록」(10-08): the turn was a PAN.
///
/// Judged by what PLAYS, not by the keys' numbers: the pose on the
/// stretch's first frame against the pose on its last before the next key.
/// A HOLD key freezes the camera until the next one, so the stretch after
/// it has no term though the next key holds another pose — it jumps there,
/// it does not move.
List<CameraMove> cameraMoves(TransformTrack track) {
  final keys = track.keyedFrames.toList(growable: false);
  return [
    for (final (from, to) in neighbourPairs(keys))
      if (_moveBetween(_poseAt(track, from), _poseAt(track, to - 1))
          case (:final term, :final turning))
        (from: from, to: to, term: term, turning: turning),
  ];
}

/// [moves], [track]'s, as they are called once: one after another of one
/// term — each from the key the last came to, and on the way it came
/// ([_goesOn]) — is one move, from the first's key to the last's.
///
/// 🗣️I-232-Q1 (유저 2026-12-22): 「이어지면 생략할때 A->C PAN
/// 이런식으로」, over the canvas — and wherever a move is written (유저
/// 2026-12-24, card a-zoom-saved-by-1-0-1-splits-in-two-on-the-timesheet-Q1:
/// 「이어지면 한 줄로」, whose words were 「방향이 바뀌거나 멈추면 거기서
/// 나뉩니다」): the timesheet, the conte, the camera rows and the digital
/// sheets. ↩️Those wrote a line to every two keys, one that a camera's path
/// was given as it opened or came in among them — and the canvas called a
/// pan there and back one. 🗣️유저 2026-12-24 「둘다 그렇게하자」, to a pan
/// that comes back and a turn that turns back being two on the canvas and
/// the timesheet alike, and a bent path one.
///
/// ↩️On a paper's fixed lines alone, the timesheet's memo and the conte's:
/// 🗣️유저 2026-12-25 (card each-path-of-the-camera-says-its-own-word),
/// 「타임시트의 카메라란도 전처럼 궤도마다 T.U같은거 쓰는데, 고정텍스트
/// 메모란만 지금처럼 같으면 생략 … 콘티용지패널 고정텍스트도 지금처럼
/// 같은키모임이면 하나로 함축해서」. Wherever the keys stand under the words,
/// each stretch between two of them wears its own.
List<CameraMove> cameraMovesRunTogether(
  List<CameraMove> moves,
  TransformTrack track,
) {
  final run = <CameraMove>[];
  for (final move in moves) {
    final last = run.lastOrNull;
    if (last != null && _runsOn(last, move, track)) {
      run.last = (
        from: last.from,
        to: move.to,
        term: move.term,
        turning: move.turning,
      );
    } else {
      run.add(move);
    }
  }
  return run;
}

/// Whether [next] is [first] going on.
bool _runsOn(CameraMove first, CameraMove next, TransformTrack track) =>
    first.to == next.from &&
    first.term == next.term &&
    first.turning == next.turning &&
    _goesOn(next, track);

/// Whether what [move]'s word names goes on, at the key it starts on, the
/// way it came to it: a pan's place, and the turn. A zoom's two ways are two
/// terms.
///
/// Judged by what PLAYS, the frame before the key and the frame after it: a
/// path that bends through its keys goes on, however far round it runs. ⚠️Mine,
/// where between the two a corner falls: another way where it is nearer a
/// quarter turn than straight on, so three keys laid by hand in a row are one
/// pan.
bool _goesOn(CameraMove move, TransformTrack track) {
  final [before, on, after] = [
    for (var frame = move.from - 1; frame <= move.from + 1; frame += 1)
      _poseAt(track, frame),
  ];
  if (move.term == 'pan') {
    final (inX, inY) = (
      on.center.x - before.center.x,
      on.center.y - before.center.y,
    );
    final (outX, outY) = (
      after.center.x - on.center.x,
      after.center.y - on.center.y,
    );
    if (inX * outX + inY * outY < (inX * outY - inY * outX).abs()) {
      return false;
    }
  }
  final turns = move.turning || move.term == cameraTurnTerm;
  return !turns ||
      (on.rotationDegrees - before.rotationDegrees) *
              (after.rotationDegrees - on.rotationDegrees) >=
          0;
}

/// What [move] is written as, in the glossary [defById] reads: its term's
/// name, after 回転's where the turn changes along with it — the camera
/// row's lane, the timesheet and the conte read this one word.
String cameraMoveWord(
  CameraMove move,
  CameraInstructionDef? Function(String id) defById,
) {
  String wordOf(String term) =>
      defById(term)?.name ?? (term == cameraTurnTerm ? cameraTurnWord : term);
  final word = wordOf(move.term);
  return move.turning ? '${wordOf(cameraTurnTerm)} $word' : word;
}

/// The glossary's id for the move from [from] to [to]
/// (`CameraInstructionSet.standard`): 'tu' where the frame shrinks, 'tb' where
/// it grows, 'pan' where only the position changes — each [turning]
/// where the turn changes too — and [cameraTurnTerm] where the turn alone
/// does; null where nothing does.
({String term, bool turning})? _moveBetween(
  TransformPose from,
  TransformPose to,
) {
  final turning = to.rotationDegrees != from.rotationDegrees;
  final term = to.scaleX < from.scaleX
      ? 'tu'
      : to.scaleX > from.scaleX
      ? 'tb'
      : to.center != from.center
      ? 'pan'
      : null;
  if (term == null) {
    return turning ? (term: cameraTurnTerm, turning: false) : null;
  }
  return (term: term, turning: turning);
}

/// [track] as it plays on [frame]. A lane with no key resolves to the same
/// rest on every frame, which is all a comparison of two frames needs.
TransformPose _poseAt(TransformTrack track, int frame) => track.resolveAt(
  frameIndex: frame,
  orElse: () => TransformPose(center: CanvasPoint(x: 0, y: 0)),
);
