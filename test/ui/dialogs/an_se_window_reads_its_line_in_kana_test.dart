import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/services/dialogue_reader.dart';
import 'package:anicel/src/ui/dialogs/se_instance_dialog.dart';

const _dialogue = ValueKey<String>('se-dialogue-field');
const _reading = ValueKey<String>('se-reading-field');
const _old = ValueKey<String>('se-reading-old');
const _toDraft = ValueKey<String>('se-reading-to-draft');

/// Opens [dialog] through a real route so pops deliver results.
Future<void> _open(
  WidgetTester tester,
  SeInstanceDialog dialog,
  void Function(SeInstanceDialogResult? result) onResult,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () async => onResult(
              await showDialog<SeInstanceDialogResult>(
                context: context,
                builder: (_) => dialog,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

String _shown(WidgetTester tester, ValueKey<String> key) =>
    tester.widget<TextField>(find.byKey(key)).controller!.text;

String _warning(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(_old)).data!;

bool _offersTheDraft(WidgetTester tester) =>
    tester.widget<TextButton>(find.byKey(_toDraft)).onPressed != null;

Future<void> _ok(WidgetTester tester) async {
  await tester.tap(
    find.byKey(const ValueKey<String>('instance-edit-ok-button')),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a line no hand read shows its draft and follows the line as '
      'it is typed, and OK keeps no reading (I-217-Q2)', (tester) async {
    SeInstanceDialogResult? result;
    await _open(
      tester,
      const SeInstanceDialog(initialDialogue: '今日は良い天気ですね'),
      (r) => result = r,
    );
    expect(_shown(tester, _reading), 'きょうはよいてんきですね');
    expect(DialogueReader.debugHolders, 1, reason: 'it reads as it is typed');
    expect(_warning(tester), isEmpty);
    expect(_offersTheDraft(tester), isFalse, reason: 'it is the draft');

    await tester.enterText(find.byKey(_dialogue), 'カメラ、回せ!');
    await tester.pump();
    expect(_shown(tester, _reading), 'カメラ、まわせ!');

    await _ok(tester);
    expect(result!.reading, isNull, reason: 'a draft is not kept');
    expect(DialogueReader.debugHolders, 0, reason: 'closed, it lets go');
  });

  // Card the-dialogue-dictionary-is-unpacked-while-the-screen-is-built: the
  // first letter typed unpacked it, 0.50 s in the user's app (2026-12-26).
  testWidgets('a window with no line yet has the dictionary made ready for '
      'the one to be typed', (tester) async {
    final drafted = DialogueReader.debugDraftedHere;
    await _open(tester, const SeInstanceDialog(initialDialogue: ''), (_) {});
    // The corpus runs a worker's job here.
    expect(DialogueReader.debugDraftedHere, drafted + 1);
    await _ok(tester);
  });

  testWidgets('🚨the draft follows every space typed in the line, where it '
      'is typed (F-707)', (tester) async {
    // 🗣️F-707 (유저 2026-12-14): 「se블록 편집창의 읽기, 원본(대사)에서
    // 띄어쓰기 같은거 넣은거 다 동기화되있도록」. The line is one line: a
    // break typed never reaches it (the engine keeps one all the same).
    await _open(
      tester,
      const SeInstanceDialog(initialDialogue: '今日は良い天気'),
      (_) {},
    );
    for (final (line, kana) in [
      ('今日は 良い天気', 'きょうは よいてんき'),
      ('今日は 良い天気 ', 'きょうは よいてんき '),
      (' 今日は  良い天気', ' きょうは  よいてんき'),
      ('今日は　良い天気', 'きょうは　よいてんき'),
    ]) {
      await tester.enterText(find.byKey(_dialogue), line);
      await tester.pump();
      expect(_shown(tester, _reading), kana, reason: line);
    }
  });

  testWidgets('🚨a hand puts the reading right and it is kept with the line; '
      'the line changed after, it stays — said old — until the draft is '
      'taken back (I-217-Q2)', (tester) async {
    SeInstanceDialogResult? result;
    await _open(
      tester,
      const SeInstanceDialog(initialDialogue: '一人'),
      (r) => result = r,
    );
    await tester.enterText(find.byKey(_reading), 'ひとり');
    await tester.pump();
    expect(_warning(tester), isEmpty, reason: 'written for this line');
    expect(_offersTheDraft(tester), isTrue);

    await tester.enterText(find.byKey(_dialogue), '一人で');
    await tester.pump();
    expect(_shown(tester, _reading), 'ひとり', reason: 'a hand\'s, not drafted');
    expect(_warning(tester), isNotEmpty);

    await tester.tap(find.byKey(_toDraft));
    await tester.pump();
    expect(_shown(tester, _reading), isNot('ひとり'));
    expect(_shown(tester, _reading), endsWith('で'));
    expect(_warning(tester), isEmpty);
    expect(_offersTheDraft(tester), isFalse);

    await tester.enterText(find.byKey(_reading), 'ひとりで');
    await tester.pump();
    await _ok(tester);
    expect(result!.reading, (kana: 'ひとりで', line: '一人で'));
  });

  testWidgets('a window opened on a hand\'s reading shows it — and says it is '
      'old where the line moved on since', (tester) async {
    SeInstanceDialogResult? result;
    await _open(
      tester,
      const SeInstanceDialog(
        initialDialogue: '二人',
        initialReading: (kana: 'ひとり', line: '一人'),
      ),
      (r) => result = r,
    );
    expect(_shown(tester, _reading), 'ひとり');
    expect(_warning(tester), isNotEmpty);
    await _ok(tester);
    expect(
      result!.reading,
      (kana: 'ひとり', line: '一人'),
      reason: 'kept as it was, old, until a hand takes the draft back',
    );
  });
}
