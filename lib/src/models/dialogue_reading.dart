/// A word of a dialogue line as the reader cut it (I-217): what is written,
/// and — where it holds a kanji the dictionary knows — how it is read, in
/// hiragana.
typedef DialogueWord = ({String surface, String? reading});

/// [words] as the timesheet writes them — in kana: each kanji word its
/// reading, every other word as it is written.
///
/// 🗣️I-217 (유저 2026-12-10): 「타임시트에 대사는 히라가나, 가타카나로만
/// 써야하고 콘티용지엔 한자로 쓰는데」.
String dialogueInKana(List<DialogueWord> words) =>
    words.map((word) => word.reading ?? word.surface).join();
