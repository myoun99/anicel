import 'app_language.dart';
import 'canvas_point.dart';
import 'frame.dart' show Frame, drawingHeadOf, unnamedDrawingMark;
import 'inbetween_mark.dart';
import 'layer.dart' show Layer, laneIsWrittenHeld, lastCelShownFirstIn;

/// The head ring (I-185) a cel number's drawing number wears: its [mark],
/// round the run of the letters' text from [start] to [end].
typedef CelNumberRing = ({InbetweenMark mark, int start, int end});

/// What a cel number writes, where and in what ink apart ([CelNumberLetters]):
/// its [text], the [ring] its drawing's number wears in it, and the notation
/// the sheet's hold word written after it is in — null where the row is no
/// 止め ([celNumberWriting]).
typedef CelNumberWriting = ({
  String text,
  CelNumberRing? ring,
  AppLanguage? holdIn,
});

/// What a CEL NUMBER fx writes at one frame (I-65): [text] in [color], the
/// middle of its letters' box at [center] on the row's paper, [scale] times
/// the text tool's letter size along each axis. The row's placement lays it
/// where the row lies, so it moves with the picture (I-65-Q2 a: 「그림과
/// 함께 움직인다」). The drawing's number wears its [ring] in [text], and
/// the sheet's hold word in [holdIn] is written after it (F-735).
class CelNumberLetters {
  CelNumberLetters({
    required this.text,
    required this.color,
    required this.center,
    required this.scale,
    this.ring,
    this.holdIn,
  });

  final String text;

  /// Opaque ARGB.
  final int color;
  final CanvasPoint center;
  final CanvasPoint scale;
  final CelNumberRing? ring;
  final AppLanguage? holdIn;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CelNumberLetters &&
          other.text == text &&
          other.color == color &&
          other.center == center &&
          other.scale == scale &&
          other.ring == ring &&
          other.holdIn == holdIn;

  @override
  int get hashCode => Object.hash(text, color, center, scale, ring, holdIn);

  @override
  String toString() =>
      'CelNumberLetters($text, ${color.toRadixString(16)}, $center, $scale'
      '${ring == null ? '' : ', $ring'}'
      '${holdIn == null ? '' : ', held in ${holdIn!.name}'})';
}

/// What the last of a row's cels writes after its number (F-735).
///
/// 🗣️F-735 (유저 2026-12-20): 「셀번호 fx, 마지막장이면 캔버스에서 표시되는
/// 텍스트 마지막에 end 적기. 즉 A25end 이런식」 — the mark a cel's paper
/// wears, written as it is in every notation.
const String celNumberEndWord = 'end';

/// What a cel number writes over [drawing] on [row]: the row's name and the
/// drawing's number run together — 「A」 and 「1」 write 「A1」 — the
/// drawing's number as its block's head says it ([drawingHeadOf]): an
/// unnamed animation drawing writes the in-between mark its head wears —
/// its hand's (I-185), else 「A●」 until another is picked — and an unnamed
/// drawing of any other kind, or none, nothing after the row's name.
///
/// 🗣️I-65-Q1 a (유저 2026-10-24): 「레이어 이름 + 셀 번호(A1) — 이름 없는
/// 그림은 A●」. The mark is the unnamed head's, `unnamedDrawingMark`: the
/// one Preferences ▸ Display picks since F-489, ● to begin with. ↩️「A○」
/// from F-469 (10-25 「기본마크, 앞으로 마크1 사용」) to F-489.
///
/// 🗣️F-735 (유저 2026-12-20), as the head says it on every surface: 「이름
/// 있는 블록에 마크붙여서 이름에 동그라미나 삼각형 추가가능하니 그거 인식해서
/// 텍스트 표기하도록」 — the number wears its head ring; 「마지막장이면 …
/// A25end」 — the row's last cel ([lastCelShownFirstIn]) writes
/// [celNumberEndWord] after it; and 「타임시트에서 해당 컷에서 해당 셀이
/// 1장밖에 없고 처음 인덱스에 있다면 토메 라고 표기하는데 … 맨 처음 텍스트
/// 마지막에 토메라고 적기. 타임시트에서 적는거랑 동일하게」 — a row the sheet
/// writes 止め on ([laneIsWrittenHeld]) writes the sheet's hold
/// word after its cel, in the notation picked now.
///
/// ⚖️The held cel is its row's last too, and writes the hold word alone: the
/// sheet writes 1止め, and no end (mine, 2026-12-22 — card F-735-Q1).
CelNumberWriting celNumberWriting({
  required Layer row,
  required Frame? drawing,
}) {
  final head = drawingHeadOf(
    drawing?.name,
    kind: row.kind,
    unnamedMark: unnamedDrawingMark,
    headMark: drawing?.headMark,
  );
  final number = head.mark?.glyph ?? head.word;
  final last = drawing != null && drawing.id == lastCelShownFirstIn(row);
  final held = last && laneIsWrittenHeld(row.timeline.entries);
  return (
    text: '${row.name}$number${last && !held ? celNumberEndWord : ''}',
    ring: switch (head.ring) {
      final mark? => (
        mark: mark,
        start: row.name.length,
        end: row.name.length + number.length,
      ),
      null => null,
    },
    holdIn: held ? AppLanguageSettings.settings.value.notationLanguage : null,
  );
}

/// What a cel number reads as it writes besides its row and its drawing
/// ([celNumberWriting]): the unnamed head's mark and the notation. A tree
/// kept with its letters is laid anew once either is picked anew.
(InbetweenMark, AppLanguage) celNumberReadsNow() => (
  unnamedDrawingMark,
  AppLanguageSettings.settings.value.notationLanguage,
);
