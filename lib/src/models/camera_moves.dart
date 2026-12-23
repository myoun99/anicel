import '../core/neighbour_pairs.dart';
import 'camera_instruction.dart';
import 'camera_pose.dart' show CameraPose;
import 'canvas_point.dart';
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

/// THE CAMERA'S MOVES AS THE SHEET NAMES THEM (I-73 ⑤): each stretch
/// between two of [track]'s keys that moves, with its term.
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

/// [moves] as they are called once: one after another of one term — each
/// from the key the last came to — is one move, from the first's key to
/// the last's.
///
/// 🗣️I-232-Q1 (유저 2026-12-22): 「이어지면 생략할때 A->C PAN
/// 이런식으로」.
List<CameraMove> cameraMovesRunTogether(List<CameraMove> moves) {
  final run = <CameraMove>[];
  for (final move in moves) {
    final last = run.lastOrNull;
    final one = last == null ? null : _asOne(last, move);
    if (one == null) {
      run.add(move);
    } else {
      run.last = one;
    }
  }
  return run;
}

/// [first] and [next] called once, or null where they are two moves.
CameraMove? _asOne(CameraMove first, CameraMove next) =>
    first.to == next.from &&
        first.term == next.term &&
        first.turning == next.turning
    ? (from: first.from, to: next.to, term: next.term, turning: next.turning)
    : null;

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
