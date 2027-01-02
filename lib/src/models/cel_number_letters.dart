import 'app_language.dart';
import 'canvas_point.dart';
import 'cels_of_a_bank.dart' show numberedCelsOfItsBank;
import 'frame.dart' show Frame, drawingHeadNow;
import 'inbetween_mark.dart';
import 'layer.dart' show Layer;

/// The head ring (I-185) a cel number's drawing number wears: its [mark],
/// round the run of the letters' text from [start] to [end].
typedef CelNumberRing = ({InbetweenMark mark, int start, int end});

/// The word written on the line under the last number of a row's cels
/// ([celNumberWriting]): the sheet's hold word in the notation [holdIn], of
/// the only cel there is; [celNumberEndWord] where that is null.
typedef CelNumberLastWord = ({AppLanguage? holdIn});

/// What a cel number writes, where and in what ink apart ([CelNumberLetters]):
/// its [text], the [ring] its drawing's number wears in it, and the word
/// [under] it — null under a number that is not the last.
typedef CelNumberWriting = ({
  String text,
  CelNumberRing? ring,
  CelNumberLastWord? under,
});

/// What a CEL NUMBER fx writes at one frame (I-65): [text] in [color], the
/// middle of its letters' box at [center] on the row's paper, [scale] times
/// the text tool's letter size along each axis. The row's placement lays it
/// where the row lies, so it moves with the picture (I-65-Q2 a: 「그림과
/// 함께 움직인다」). The drawing's number wears its [ring] in [text]
/// (F-735), and the last one's word stands on the line [under] it (F-781).
class CelNumberLetters {
  CelNumberLetters({
    required this.text,
    required this.color,
    required this.center,
    required this.scale,
    this.ring,
    this.under,
  });

  final String text;

  /// Opaque ARGB.
  final int color;
  final CanvasPoint center;
  final CanvasPoint scale;
  final CelNumberRing? ring;
  final CelNumberLastWord? under;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CelNumberLetters &&
          other.text == text &&
          other.color == color &&
          other.center == center &&
          other.scale == scale &&
          other.ring == ring &&
          other.under == under;

  @override
  int get hashCode => Object.hash(text, color, center, scale, ring, under);

  @override
  String toString() =>
      'CelNumberLetters($text, ${color.toRadixString(16)}, $center, $scale'
      '${ring == null ? '' : ', $ring'}'
      '${under == null ? '' : ', $under'})';
}

/// What the last of a row's numbers writes under it (F-735, F-781) — the
/// mark a cel's paper wears, written as it is in every notation.
const String celNumberEndWord = 'end';

/// What a cel number writes over [drawing] on [row]: the row's name and the
/// drawing's number run together — 「A」 and 「1」 write 「A1」 — the
/// drawing's number as its block's head says it ([drawingHeadNow]), and
/// nothing after the row's name for a drawing of a kind that goes unnamed
/// without being an in-between. Null — nothing at all, its row's name
/// neither — where the head is the in-between mark.
///
/// 🗣️F-742 (유저 2026-12-22): 「셀번호 fx에 블록인데 이름없거나 다른마크거나
/// 해서 동화마크인 경우 화면에 안찍히게. 수동으로 동화마크 지정했더라도」 —
/// asked of the head, as the sheet asks it, so the mark of itself and the
/// hand's are one answer. ⛔Nor the number before it carried on. ↩️It wrote
/// the mark, 「A●」 (I-65-Q1 a, 유저 2026-10-24: 「이름 없는 그림은 A●」).
///
/// 🗣️I-65-Q1 a (유저 2026-10-24): 「레이어 이름 + 셀 번호(A1)」.
///
/// 🗣️F-735 (유저 2026-12-20), as the head says it on every surface: 「이름
/// 있는 블록에 마크붙여서 이름에 동그라미나 삼각형 추가가능하니 그거 인식해서
/// 텍스트 표기하도록」 — the number wears its head ring.
///
/// 🗣️F-781 (유저 2027-01-01): 「업계에서는 셀의 마지막 번호에 end를
/// 붙이는거고, 셀이 겸용컷 통틀어서 한장밖에 없을때만 첫장에 토메라고
/// 쓰는것임 … 겸용컷 통틀어서 마지막인 번호에 붙이도록. 순서는 출력되는
/// 순서기준으로 마지막. 그리고 end나 토메 이런건 개행해서 붙이도록」 — the
/// last of the row's numbers in all its 겸용 cuts ([numberedCelsOfItsBank])
/// has a word [CelNumberWriting.under] it, the same in each of them: the
/// sheet's hold word, in the notation picked now, where it is the only one,
/// and [celNumberEndWord] else.
///
/// ↩️Two questions of one cut answered both (F-735, 유저 2026-12-20: 「마지막장이면
/// … A25end」 · 「타임시트에서 적는거랑 동일하게」): `end` ran on after the cel
/// the lane showed last for the first time, whatever its number, and the hold
/// word was written where the cut's own sheet wrote 止め
/// (`laneIsWrittenHeld`), which stays the sheet's.
///
/// 🗣️F-735-Q1 a (유저 2026-12-22): 「토메만 (A1止め)」 — the only cel is the
/// last too, and writes the hold word alone.
CelNumberWriting? celNumberWriting({
  required Layer row,
  required Frame? drawing,
}) {
  final head = drawingHeadNow(drawing, kind: row.kind);
  if (head.mark != null) {
    return null;
  }
  final number = head.word;
  final numbered = numberedCelsOfItsBank(row);
  final last = drawing != null && numbered.lastOrNull?.id == drawing.id;
  return (
    text: '${row.name}$number',
    ring: switch (head.ring) {
      final mark? => (
        mark: mark,
        start: row.name.length,
        end: row.name.length + number.length,
      ),
      null => null,
    },
    under: last
        ? (holdIn: numbered.length == 1 ? celNumberReadsNow() : null)
        : null,
  );
}

/// What a cel number reads as it writes besides its row and its drawing
/// ([celNumberWriting]): the notation. A tree kept with its letters is laid
/// anew once it is picked anew.
AppLanguage celNumberReadsNow() =>
    AppLanguageSettings.settings.value.notationLanguage;
