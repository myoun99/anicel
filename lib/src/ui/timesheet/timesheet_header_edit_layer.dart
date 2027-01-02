import 'package:flutter/material.dart';

import '../../models/sheet_memo_side.dart';
import '../../models/canvas_viewport.dart';
import '../../models/timesheet_document.dart';
import '../../models/timesheet_info.dart' show TimesheetHeaderField;
import '../sheet/sheet_line.dart';
import '../sheet/sheet_presses.dart';
import '../sheet/sheet_text_edit_layer.dart';
import '../text/app_face.dart';
import 'timesheet_document_painter.dart';

/// Tap-to-edit on the sheet: each page's Direction memo band, and every
/// header box [headerCommits] gives a road — the timesheet's targets for
/// [SheetTextEditLayer], the one in-place editor the sheets share.
///
/// ⛔The other header boxes are printed, not edited. 유저 09-25: 「작품명/
/// 화수는 이제 타임시트패널같은곳에서 편집안하게. 작업자든 뭐든. 해당 설정은
/// 프로젝트 설정쪽에」 — the title and the episode are the work's, set in its
/// settings; the scene is the pen's until the conte groups cuts into
/// scenes. ↩️The scene is the cut's since (유저 2026-10-28, F-291:
/// 「타임시트용지패널에서 신 눌러서 편집할수있게하고 … 즉 컷마다 개별적임」).
///
/// 🗣️I-112 (유저 2026-10-19): 「타임시트 용지패널, 원화 이름 클릭해서
/// 변경가능하게. 변경한게 러프원화 스태프 이름에 연동? 아무튼 결과적으로
/// 그런느낌. 동기화되있는듯한?」 — the name box prints the cut's 러프원화
/// worker (F-291), so what is typed into it is that worker's name on the
/// cut: ONE name, which 컷 스태프 shows too. ↩️09-25 printed it unedited.
///
/// 🗣️I-112 (유저 2026-10-21): 「추가로 화수,타이틀,신,이름 등 다른
/// 변경가능한것도 변경가능하게. 타임은 안하는게 나을듯. 페이지도 자동이고.
/// 타이틀 바꾸면 다른곳에도 반영되는거 인지하고있음. 화수도 마찬가지.」 —
/// the episode and the title are typed into the work's own values, the
/// ones its settings show and every paper prints; the cut box is the cut's
/// name. ↩️09-25 kept the work's two in its settings alone. The page stays
/// counted.
///
/// 🗣️F-780 (유저 2027-01-01): 「타임시트용지패널 컷길이 칸도 눌러서
/// 바꿀수있게하자. 콘티용지패널이나 그런 컷길이 바꾸는거랑 법 통일하면서」 —
/// the length printed is a button, as on the conte's paper: it asks the
/// cut's length by the one window that does. ↩️10-21 (I-112) left it alone,
/// 「타임은 안하는게 나을듯」. ⛔Not typed in place: a length has a least it
/// may be, which the window says.
class TimesheetHeaderEditLayer extends StatelessWidget {
  const TimesheetHeaderEditLayer({
    super.key,
    required this.layout,
    required this.viewport,
    required this.onMemoCommitted,
    required this.headerCommits,
    required this.onLengthPressed,
  });

  final TimesheetDocumentLayout layout;

  /// The live panel viewport (the same transform the document painter
  /// applies).
  final CanvasViewport viewport;

  /// Commits the Direction memo edited on [side].
  final void Function(SheetMemoSide side, String memo) onMemoCommitted;

  /// Where the words typed into a header box land, by its field. A box
  /// with no road here prints only.
  final Map<TimesheetHeaderField, ValueChanged<String>> headerCommits;

  /// The cut's length pressed, on whichever page prints it.
  final VoidCallback onLengthPressed;

  @override
  Widget build(BuildContext context) {
    // The face the sheet prints in — the strata's painter reads the same
    // ambient style.
    final face = appFaceOf(DefaultTextStyle.of(context).style);
    return Stack(
      children: [
        // Under the words typed in place: with a field open, a press
        // anywhere else shuts it.
        Positioned.fill(
          child: SheetPresses(
            viewport: viewport,
            presses: [
              for (final page in layout.pageIndexes)
                if (layout.lengthPrintedOn(page, face: face)
                    case (:final words, :final box))
                  sheetButton(
                    'timesheet-length-of-p$page',
                    words,
                    within: box,
                    onPressed: onLengthPressed,
                  ),
            ],
          ),
        ),
        Positioned.fill(child: _typedInPlace(face)),
      ],
    );
  }

  Widget _typedInPlace(TextStyle face) {
    // Every paper page has a memo band; the first alone holds the memos
    // (F-740).
    return SheetTextEditLayer(
      viewport: viewport,
      fieldKey: 'timesheet-header-edit-field',
      barrierKey: 'timesheet-header-edit-barrier',
      targets: [
        for (final page in layout.pageIndexes) ...[
          if (TimesheetDocument.holdsMemos(page))
            for (final side in SheetMemoSide.values)
              SheetTextTarget(
                keyValue: switch (side) {
                  SheetMemoSide.left => 'timesheet-memo-edit-p$page',
                  SheetMemoSide.right => 'timesheet-memo-right-edit-p$page',
                },
                box: layout.memoEditBox(page, side, face: face),
                textRect: layout.memoWordsRect(page, side, face: face),
                text: layout.document.memoTextOf(page, side: side),
                style: TimesheetDocumentPainter.wordsStyle(
                  face,
                  fontSize: TimesheetDocumentPainter.memoSize,
                ),
                onCommitted: (memo) => onMemoCommitted(side, memo),
              ),
          for (final box in layout.headerFieldBoxes(page))
            if ((
                  headerCommits[box.field],
                  layout.typedHeaderValue(box.field),
                )
                case (final commit?, final printed?))
              SheetTextTarget(
                keyValue: 'timesheet-${box.field.name}-edit-p$page',
                box: box.rect,
                textRect: box.value,
                text: printed,
                style: TimesheetDocumentPainter.wordsStyle(
                  face,
                  fontSize: TimesheetDocumentPainter.headerValueSize,
                  bold: true,
                ),
                form: SheetTextForm.centredLine,
                onCommitted: commit,
              ),
        ],
      ],
    );
  }
}
