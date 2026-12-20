import 'cut_id.dart';
import 'layer_id.dart';
import 'timeline_row_address.dart';

/// Where the user stood when an edit was made — the cut, the row and the
/// frame, and nothing else (I-41, 유저 2026-09-24: 「컷·레이어·프레임만 —
/// 화면 확대·스크롤·선택범위·도구는 그대로」).
///
/// The row is the one each panel stands on. The timeline's is [layer]'s —
/// or its [lane], a row to stand on as any other is (R10 #19), null on the
/// layer's own row; the storyboard's is [rail], which names rows the cut
/// has none of.
///
/// 🗣️F-727 (유저 2026-12-20): 「fx의 변형헤더에 서서 fx 값 조절하고, 선 행
/// 그대로 다른곳으로 재생헤드 이동해서 언두 누르면 변형헤더에 서있는게 아니라
/// 해당 레이어에 서있음」. ↩️The layer stood for the whole row, so every walk
/// came off the lane onto it, and in the storyboard moved no row at all.
///
/// The history keeps one beside every entry, so an undo can walk there
/// before it takes the edit back.
typedef StandingPlace = ({
  CutId cut,
  LayerId? layer,
  String? lane,
  TimelineRowAddress? rail,
  int frame,
});
