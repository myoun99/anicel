/// A word of a dialogue line as the reader cut it (I-217): what is written,
/// and — where it holds a kanji the dictionary knows — how it is read, in
/// hiragana.
typedef DialogueWord = ({String surface, String? reading});

/// A dialogue's reading written by a hand (I-217-Q2): the kana line, and
/// the dialogue it was written for.
///
/// 🗣️I-217-Q2 (유저 2026-12-12 → a 「읽기 줄을 통째로」): the SE window's
/// reading field holds the draft's kana line, and a hand puts right what
/// it got wrong like any line of text; the line it put right is kept with
/// the dialogue, and a dialogue no hand read is drafted again whenever it
/// is written. Written for another [line] than the dialogue's now, it is
/// still the one the timesheet writes — the window says it is old and
/// offers the draft back. [line] is the dialogue as a drawing keeps it,
/// trimmed.
typedef SeReading = ({String kana, String line});

/// Whether [hand] was written for another line than [line] — a dialogue
/// changed after its reading was put right. The ends' spaces are no change:
/// a drawing keeps its dialogue trimmed.
bool seReadingIsOld(SeReading? hand, String line) =>
    hand != null && hand.line != line.trim();

/// [words] as the timesheet writes them — in kana: each kanji word its
/// reading, every other word as it is written.
///
/// 🗣️I-217 (유저 2026-12-10): 「타임시트에 대사는 히라가나, 가타카나로만
/// 써야하고 콘티용지엔 한자로 쓰는데」.
String dialogueInKana(List<DialogueWord> words) =>
    words.map((word) => word.reading ?? word.surface).join();
