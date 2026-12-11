import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/conte/conte_page_marks.dart';
import 'package:anicel/src/models/conte/conte_sheet_layout.dart';
import 'package:anicel/src/models/conte/conte_sheet_source.dart';
import 'package:anicel/src/models/conte/conte_words_size.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/sheet_fixed_lines.dart';
import 'package:anicel/src/models/sheet_marks.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/ui/conte/conte_words_in.dart';

/// 🗣️I-215 (유저 2026-12-10): 「콘티용지패널의 용지서식설정쪽에서 내용/대사의
/// 글자 크기 … 변경가능하게 … 글자 크기는 내용이랑 대사만 적용하는
/// 동작이도록」 — a cell's ACTION and DIALOGUE words print at the work's size,
/// and every other word on the page at its own. The panel, the PNG and the
/// PDF all print these marks, so this is the size on every surface.
void main() {
  const action = 'ハヤト走る';
  const said = 'いくぞ';
  const camera = 'FIX (0+5)';

  ConteSheetSource sourceAt(double? size) => ConteSheetSource(
    cuts: [
      ConteCutSource(
        cutId: const CutId('A'),
        name: 'A',
        durationFrames: 24,
        cumulativeEndFrames: 24,
        cells: const [
          ConteCellSource(
            startFrame: 0,
            endFrameExclusive: 24,
            pictureFrame: 0,
            action: action,
            fixedLines: SheetFixedLines(camera: [camera]),
          ),
        ],
        dialogue: const [ConteDialogueLine(startFrame: 0, text: said)],
      ),
    ],
    wordsSize: size ?? conteCellTextSize,
  );

  /// Every word [source]'s one page prints.
  List<SheetWords> printed(ConteSheetSource source) => contePageMarks(
    layoutConteSheet(source).single,
    source,
    words: conteWordsIn(AppLanguage.ja),
  ).whereType<SheetWords>().toList();

  SheetWords saying(List<SheetWords> words, String text) =>
      words.singleWhere((each) => each.text.contains(text));

  test('the action and the dialogue print at the work\'s size, and no '
      'other word moves with it', () {
    final before = printed(sourceAt(null));
    final after = printed(sourceAt(12));

    expect(saying(before, action).size, conteCellTextSize);
    expect(saying(after, action).size, 12);
    expect(saying(before, said).size, conteCellTextSize);
    expect(saying(after, said).size, 12);

    // The fixed lines are the camera's, over the ACTION words — not the
    // words typed there.
    expect(saying(after, camera).size, conteCellTextSize);
    final others = [
      for (final words in after)
        if (!words.text.contains(action) && !words.text.contains(said))
          words.size,
    ];
    expect(others, [
      for (final words in before)
        if (!words.text.contains(action) && !words.text.contains(said))
          words.size,
    ], reason: 'every other word on the page keeps its size');
  });

  test('the work keeps its size, and says nothing of the one it starts '
      'with', () {
    const sized = TimesheetInfo(conteWordsSize: 11.5);
    expect(TimesheetInfo.fromJson(sized.toJson()).conteWordsSize, 11.5);
    expect(sized, isNot(TimesheetInfo.empty));
    expect(TimesheetInfo.empty.conteWordsSize, conteCellTextSize);
    expect(
      TimesheetInfo.empty.toJson().containsKey('conteWordsSize'),
      isFalse,
    );
  });
}
