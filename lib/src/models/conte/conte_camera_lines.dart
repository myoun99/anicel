import 'dart:math' as math;

import '../camera_instruction.dart';
import '../camera_moves.dart';
import '../camera_work_marks.dart' show cameraKeyLabel;
import '../project_frame_rate.dart' show secondsPlusFramesLabel;

/// A stretch of a conte cell's frames as its ACTION column names it: the
/// [move] the camera makes there, as much of it as the cell holds — or
/// null where it stands still, FIX — and how many of the cell's frames it
/// lasts.
typedef ConteCameraStretch = ({CameraMove? move, int frames});

/// WHAT THE CAMERA DOES WHILE A CONTE CELL IS ON (I-93): the cut's frames
/// [from] to [to], in order, as each of [moves] ([cameraMovesRunTogether])
/// where it moves and a FIX where none does — a line each on the cell's
/// ACTION column ([conteCameraLine]). A cell no move reaches has none: its
/// FIX says nothing the blank does not.
///
/// 🗣️I-93 (유저 2026-10-12): 「콘티용지패널 내용란에 고정텍스트로 PAN이나
/// TU나 추가로 콘티엔 시간정보가 같은 칸내에선 없으니 FIX부분 도
/// 적어주도록 … PAN이나 TU가 되는지는 상담해서 정해진 모아트참고하는
/// 방식으로 정해진 규칙대로 통일하고, FIX부분은 추가로 카메라가
/// 멈춰있는부분(값이 동일해서 안움직이고 있거나 키가 없는 부분)을 FIX로
/// 표시하도록. 예를들어 1f부터 5f까지 키가 없고, 6f에 키가있고, 16f에
/// 작아지는 키가 있고, 24f가 컷의 끝이라면, FIX (0+5), PAN (0+11),
/// FIX (0+8) 이런식 … 편집할때마다 바뀌는. 각 FIX PAN 이런거마다
/// 개행되고」.
///
/// 🗣️I-93 (유저 2026-10-30): 「지금보면 FIX도 매 패널마다 적어주는데 그게
/// 아님. 카메라움직임 발생해서 그게 기록되고 그 다음에 픽스인부분이 있으면
/// 적어주는것임. 즉 패널중간에 움직이기 시작하면 해당패널에서 픽스적어주고,
/// PAN같은거적어줌. 패널내에서 끝나고 멈춰있는 카메라일때도 PAN같은거 적고
/// 다음 FIX. 패널에서 카메라 아무것도 안했으면 안적는다」 — and a cell after
/// a move that ends on the last frame of the one before it too, 🗣️I-93-Q2:
/// 「안 적는다 — 아무것도 안 한 패널은 언제나 빈칸」. ↩️Every cell wrote its
/// FIX, the whole cell long where the camera stood still.
///
/// ⚠️Mine: a move holds its frames from its first key to the frame before
/// the next move starts — and its end key too where no move starts there,
/// so the PAN from 6f to 16f is the user's 11 frames, and the stretches of
/// a cell a move reaches add up to the cell. Every frame of it no move
/// holds is FIX, a stretch to each run of them.
///
/// ⚠️Mine: a cell writes its own frames only — a move two cells share is a
/// stretch in each, as long as each holds it.
///
/// 🗣️F-622 (유저 2026-11-19): 「패널이 2개이상이면 … 1f-144f T.B가 두
/// 패널에 찍히는게아니라 첫번째패널은 1f-73f T.B (해당 길이) 두번째는
/// 74f-144f (해당길이) 이게 최소한임」 (and 「지시명 빠진건 그냥 줄임이야」)
/// — each stretch's move is the part of it its cell holds: from the move's
/// first key, or the cell's first frame where the move began before it,
/// to its last key, or the cell's last frame where it goes on past it.
/// ↩️Each cell named the move's own two keys (mine, I-93).
List<ConteCameraStretch> conteCameraStretches(
  List<CameraMove> moves, {
  required int from,
  required int to,
}) {
  final stretches = <ConteCameraStretch>[];
  void add(CameraMove? move, int start, int end) {
    if (end > start) {
      stretches.add((move: move, frames: end - start));
    }
  }

  var at = from;
  for (final (index, move) in moves.indexed) {
    final next = index + 1 < moves.length ? moves[index + 1] : null;
    final start = math.max(move.from, at);
    final end = math.min(next?.from == move.to ? move.to : move.to + 1, to);
    if (start >= end) {
      continue;
    }
    final held = (
      from: start,
      to: move.to < to ? move.to : to - 1,
      term: move.term,
      turning: move.turning,
    );
    add(null, at, start);
    add(held, start, end);
    at = end;
  }
  add(null, at, to);
  return stretches.any((stretch) => stretch.move != null)
      ? stretches
      : const [];
}

/// [stretch] as its line reads: the move it is ([cameraMoveLine]) — or the
/// glossary's FIX ([cameraFixTerm]) alone — each in the glossary [defById]
/// reads, so a term renamed there is written renamed, and how long it lasts
/// in seconds and frames ([secondsPlusFramesLabel]): `1f-5f T.U (0+5)`,
/// `A-B T.U (0+5)`, `FIX (0+5)`.
///
/// 🗣️I-93 (유저 2026-10-30): 「지금 T.U같은거 있으면 T.U만 적는데,
/// 컷ol처럼 이런거 대상도 적도록. 픽스는 예외. 1f-5f T.U 이런식.
/// 이름있으면 A-B T.U가 되겟고」.
///
/// ↩️Mine (I-93): a move two cells share named its own two keys in each,
/// though each wrote only the frames it holds. 🗣️F-622 took it back: each
/// names the part of it that it holds ([conteCameraStretches]).
String conteCameraLine(
  ConteCameraStretch stretch, {
  required CameraInstructionDef? Function(String id) defById,
  required Map<int, String> keys,
  required int framesPerSecond,
}) {
  final length = secondsPlusFramesLabel(stretch.frames, framesPerSecond);
  final move = stretch.move;
  if (move == null) {
    final fix = instructionTermName(cameraFixTerm, defById(cameraFixTerm));
    return '$fix ($length)';
  }
  return '${cameraMoveLine(move, defById: defById, keys: keys)} ($length)';
}

/// [move] by the two frames it runs between, each by what [keys] calls the
/// key on it ([cameraKeyLabels]) or as the frame it is, and its word in the
/// glossary [defById] reads: `A-B T.U`, `1f-5f T.U` — and `A~C T.U` where
/// another key stands between the two.
///
/// 🗣️유저 2026-12-25 (card each-path-of-the-camera-says-its-own-word):
/// 「고정텍스트 메모란만 지금처럼 같으면 생략. 대신 1f~21f T.U 이런식으로
/// 물결로 생략. 아닐땐 - 이 표시. 콘티용지패널 고정텍스트도 지금처럼
/// 같은키모임이면 하나로 함축해서」. A conte cell that holds a part of a move
/// asks it of the two frames it writes (F-622). ↩️A `-` whatever stood
/// between.
String cameraMoveLine(
  CameraMove move, {
  required CameraInstructionDef? Function(String id) defById,
  required Map<int, String> keys,
}) {
  String called(int frame) => cameraKeyLabel(keys[frame], frame);
  final passesAKey = keys.keys.any(
    (key) => key > move.from && key < move.to,
  );
  return '${called(move.from)}${passesAKey ? '~' : '-'}${called(move.to)} '
      '${cameraMoveWord(move, defById)}';
}

/// [move] as a timesheet page writes it: [cameraMoveLine] and no length, the
/// sheet's rows being its length. [wholeCut] follows it, in brackets, where
/// it is what the move that runs the cut's first frame to its last wears.
///
/// 🗣️F-542 (유저 2026-11-02): 「콘티용지패널엔 시간정보가 없어서 PAN (6+6)
/// 이렇게 지시명뒤에 시간 써두지만 타임시트엔 안쓰도록. 즉 A-B PAN 이렇게
/// 되도록. 대신 A랑 B 이렇게 처음이랑 끝 대상이 컷 처음/끝에 위치해있을때만
/// 끝에 괄호로 (全尺)라고 쓰도록」. ⚠️Mine: for the same reason a sheet writes
/// no FIX — 「콘티엔 시간정보가 같은 칸내에선 없으니」 is why a conte does.
String sheetCameraLine(
  CameraMove move, {
  required CameraInstructionDef? Function(String id) defById,
  required Map<int, String> keys,
  String? wholeCut,
}) {
  final line = cameraMoveLine(move, defById: defById, keys: keys);
  return wholeCut == null ? line : '$line ($wholeCut)';
}

/// Whether [move] runs the whole of a cut drawn for [drawnFrames] frames —
/// its first frame to its last, the のりしろ among them: the move a paper
/// writes (全尺) after ([sheetCameraLine]).
///
/// 🗣️F-622 (유저 2026-11-19): 「컷 양 끝에 걸쳐 키가 하나씩 있으면
/// 타임시트용지패널이랑 똑같이 대상-대상 T.B (全尺) … (全尺) 라는건 … 컷
/// 전체에 걸쳐있을때 … 패널마다가 아니라 컷 전체를 기준으로」 — the conte
/// asks the sheet's question of it, with the sheet's count.
bool cameraMoveRunsTheCut(CameraMove move, {required int drawnFrames}) =>
    move.from == 0 && move.to == drawnFrames - 1;

/// What a conte line writes between the two cuts an O.L joins: a cross,
/// as the conte draws an O.L across the line between two cut panels.
///
/// ⚠️Mine: 「컷이름사이에 ol처럼 보이는 특수문자 넣으면 좋고」 (I-93-Q1) —
/// `×`, which both of the app's typefaces carry, so the sheet and its PDF
/// print the same glyph.
const conteTransitionCross = '×';

/// A TRANSITION as its cut's ACTION column writes it: the cuts it joins,
/// crossed ([conteTransitionCross]), what it says ([InstructionEvent
/// .displayLabel] — the O.L's word, or a fade's term in the glossary
/// [defById] reads) and how long it lasts, whole — `c1 × c2 カットO.L (1+0)`.
/// A fade joins no cuts: `FO (0+12)`, and the end of its cut is its target
/// (`SheetFixedLines.writtenIn`, F-540).
///
/// 🗣️I-93-Q1 (유저 2026-10-30): 「앞 컷에만, 전체 길이로」 + 「대상도
/// 적어주는거 잊지말고. c1 c2 カットO.L (1+0) 이런식」. [event] is the one
/// its row names by its cuts (`transitionRowNamedByItsCuts`), as the sheet
/// prints it.
String conteTransitionLine(
  InstructionEvent event, {
  required CameraInstructionDef? Function(String id) defById,
  required int framesPerSecond,
}) {
  final length = secondsPlusFramesLabel(event.length, framesPerSecond);
  return '${sheetTransitionLine(event, defById: defById)} ($length)';
}

/// A transition as a timesheet page writes it: the cuts it joins and what it
/// says, and no length, as [sheetCameraLine] — `c1 × c2 カットO.L`. ⚠️Mine:
/// 「타임시트엔 안쓰도록」 was said of a camera's; the same reason holds here.
String sheetTransitionLine(
  InstructionEvent event, {
  required CameraInstructionDef? Function(String id) defById,
}) {
  final ends = [
    for (final end in [event.valueA, event.valueB])
      if (end != null && end.isNotEmpty) end,
  ];
  return [
    if (ends.isNotEmpty) ends.join(' $conteTransitionCross '),
    event.displayLabel(event.defIn(defById)),
  ].join(' ');
}
