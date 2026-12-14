import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/dialogue_reading.dart';
import 'package:anicel/src/native/reading_draft.dart';

/// 🗣️I-217-Q1 (유저 2026-12-12 「앱이 초안 + 손으로 고침」): the engine
/// drafts how a dialogue line's kanji are read, for the timesheet to write
/// it in kana.
void main() {
  tearDown(releaseDialogueReader);

  test('a line comes back as its words, each kanji word with its reading', () {
    final words = draftDialogueReading('今日は良い天気ですね');
    expect(words.map((word) => word.surface).join(), '今日は良い天気ですね');
    expect(dialogueInKana(words), 'きょうはよいてんきですね');
    expect(
      words.where((word) => word.reading == null).map((w) => w.surface),
      ['は', 'です', 'ね'],
      reason: 'a word with no kanji is written as it is',
    );
  });

  test('katakana and signs stay as they are written', () {
    expect(dialogueInKana(draftDialogueReading('カメラ、回せ!')), 'カメラ、まわせ!');
  });

  test('an empty line has no words, and asks the engine nothing', () {
    expect(draftDialogueReading(''), isEmpty);
  });

  test('a long line is read whole, past the first answer\'s room', () {
    final line = List.filled(40, '猫').join();
    expect(dialogueInKana(draftDialogueReading(line)), contains('ねこ'));
    expect(draftDialogueReading(line).map((w) => w.surface).join(), line);
  });
}
