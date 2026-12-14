import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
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

  testWidgets('a surface holds it while it shows', (tester) async {
    final before = DialogueReader.debugLetGoes;
    await tester.pumpWidget(
      const DialogueReaderHold(child: SizedBox.shrink()),
    );
    expect(DialogueReader.debugHolders, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(DialogueReader.debugHolders, 0);
    expect(DialogueReader.debugLetGoes, before + 1);
  });
}
