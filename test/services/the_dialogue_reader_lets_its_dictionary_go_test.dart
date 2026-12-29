import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/core/on_a_worker.dart';
import 'package:anicel/src/services/dialogue_reader.dart';
import 'package:anicel/src/ui/widgets/dialogue_reader_hold.dart';

/// The engine's dictionary is 28 MB while held (I-217): it is let go when
/// no surface holds it, and a line read before is not read again.
void main() {
  test('a read outside every hold lets the dictionary go at once, and a '
      'line read before asks the engine nothing', () {
    final before = DialogueReader.debugLetGoes;
    expect(DialogueReader.kanaDraftOf('三匹の猫'), 'さんひきのねこ');
    expect(DialogueReader.debugLetGoes, before + 1);
    expect(DialogueReader.kanaDraftOf('三匹の猫'), 'さんひきのねこ');
    expect(DialogueReader.debugLetGoes, before + 1, reason: 'kept');
    expect(DialogueReader.kanaDraftOf(''), isEmpty);
    expect(DialogueReader.debugLetGoes, before + 1, reason: 'nothing read');
  });

  test('🚨a hold keeps it over many lines, and the last let-go lets it go',
      () {
    final before = DialogueReader.debugLetGoes;
    DialogueReader.hold();
    DialogueReader.hold();
    DialogueReader.kanaDraftOf('回せ');
    DialogueReader.kanaDraftOf('天気');
    DialogueReader.letGo();
    expect(DialogueReader.debugLetGoes, before);
    DialogueReader.letGo();
    expect(DialogueReader.debugLetGoes, before + 1);
    expect(DialogueReader.debugHolders, 0);
  });

  test('a hold no line was read under has no dictionary to let go', () {
    final before = DialogueReader.debugLetGoes;
    DialogueReader.hold();
    DialogueReader.letGo();
    expect(DialogueReader.debugLetGoes, before);
  });

  // Card the-dialogue-dictionary-is-unpacked-while-the-screen-is-built: the
  // user's app stood 0.50 s as it unpacked the dictionary in a build
  // (2026-12-26).
  test('lines drafted ahead are drafted on a worker, and asked of nobody as '
      'they are shown', () async {
    final corpus = debugWorkersRunHere;
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = corpus);
    final here = DialogueReader.debugDraftedHere;
    final letGoes = DialogueReader.debugLetGoes;
    final released = DialogueReader.debugReleasedHere;

    await DialogueReader.draftAhead(['赤い車', '', '青い空', '赤い車']);

    expect(DialogueReader.debugLetGoes, letGoes + 1, reason: 'none holds it');
    expect(DialogueReader.debugReleasedHere, released);
    expect(DialogueReader.kanaDraftOf('赤い車'), 'あかいくるま');
    expect(DialogueReader.kanaDraftOf('青い空'), 'あおいそら');
    expect(DialogueReader.debugDraftedHere, here);

    await DialogueReader.draftAhead(['赤い車', '']);
    expect(
      DialogueReader.debugLetGoes,
      letGoes + 1,
      reason: 'nothing to draft: nothing unpacked',
    );
  });

  test('a window that is typed in has the dictionary made ready on a worker, '
      'and lets it go as it closes', () async {
    final corpus = debugWorkersRunHere;
    debugWorkersRunHere = false;
    addTearDown(() => debugWorkersRunHere = corpus);
    final here = DialogueReader.debugDraftedHere;
    final letGoes = DialogueReader.debugLetGoes;
    final released = DialogueReader.debugReleasedHere;

    DialogueReader.hold();
    await DialogueReader.makeReady();
    expect(DialogueReader.debugDraftedHere, here);
    expect(DialogueReader.debugLetGoes, letGoes, reason: 'held');
    DialogueReader.letGo();
    expect(DialogueReader.debugLetGoes, letGoes + 1);
    // 0.49 s of the user's app, given back where its screen is built.
    expect(DialogueReader.debugReleasedHere, released);
  });

  testWidgets('a surface holds it while it shows', (tester) async {
    final before = DialogueReader.debugLetGoes;
    await tester.pumpWidget(
      const DialogueReaderHold(child: SizedBox.shrink()),
    );
    expect(DialogueReader.debugHolders, 1);
    DialogueReader.kanaDraftOf('雨');
    expect(DialogueReader.debugLetGoes, before);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(DialogueReader.debugHolders, 0);
    expect(DialogueReader.debugLetGoes, before + 1);
  });
}
