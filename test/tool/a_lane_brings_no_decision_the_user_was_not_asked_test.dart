import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/decided_by_the_user.dart';

void main() {
  const diff = '''
diff --git a/lib/src/a.dart b/lib/src/a.dart
--- a/lib/src/a.dart
+++ b/lib/src/a.dart
@@ -3 +3,2 @@
-  /// ⚖️Mine: it stood here already
+/// ⚖️Mine: it stood here already
+/// ⚖️Mine, not the user's: a panel holds one frame
@@ -9 +10 @@
-/// Mine, not the user's: the way it was said
+/// A line that decides nothing
diff --git a/lib/src/b.dart b/lib/src/b.dart
--- /dev/null
+++ b/lib/src/b.dart
@@ -0,0 +1,2 @@
+/// Mine, not the user's: later
+/// ⚖️공통 2026-10-17: side by side
''';

  test('🚨a mark that is new is found, in every way it is written — and one '
      'that was there, moved or indented, is not', () {
    expect(newDecisionsIn(diff), [
      (
        file: 'lib/src/a.dart',
        line: "/// ⚖️Mine, not the user's: a panel holds one frame",
      ),
      (file: 'lib/src/b.dart', line: "/// Mine, not the user's: later"),
      (file: 'lib/src/b.dart', line: '/// ⚖️공통 2026-10-17: side by side'),
    ]);
    expect(newDecisionsIn(''), isEmpty);
  });

  test('a second of the same words in one file is new', () {
    expect(
      newDecisionsIn('''
--- a/lib/a.dart
+++ b/lib/a.dart
-/// ⚖️Mine
+/// ⚖️Mine
+/// ⚖️Mine
'''),
      hasLength(1),
    );
  });

  test('the cards are read off lines of their own', () {
    expect(
      cardsNamedIn('Hold one frame\n\nDecided: a-card-Q1\r\nDecided: b-Q2\n'
          'It says Decided: c-Q3 in passing\n'),
      {'a-card-Q1', 'b-Q2'},
    );
    expect(cardsNamedIn('Hold one frame'), isEmpty);
  });

  test('🚨only an answer on that very card is one', () {
    const card = 'a-card-Q1';
    expect(isAnswered(const [], card), isFalse);
    expect(isAnswered([{'id': card, 'at': '질문'}], card), isFalse);
    expect(isAnswered([{'id': card, 'answer': ' '}], card), isFalse);
    expect(isAnswered([{'id': 'a-card-Q2', 'answer': 'a'}], card), isFalse);
    expect(isAnswered([{'id': card, 'answer': 'a'}], card), isTrue);
  });

  test('what it says names the line and the way on', () {
    final said = wordsFor('work/x', newDecisionsIn(diff));
    expect(said, contains('lib/src/a.dart: /// ⚖️Mine, not the user'));
    expect(said, contains('지금 / 전 / 추천'));
    expect(said, contains('Decided: '));
  });

  test('🚨a lane is asked when it is called firm, and by every land', () {
    final lane = File('tool/lane.sh').readAsStringSync();
    String body(String name) {
      final from = lane.indexOf('\n$name() {');
      expect(from, isNonNegative, reason: name);
      return lane.substring(from, lane.indexOf('\n}', from));
    }

    // Of its own commits: a stopped land leaves it lying on other lanes'.
    expect(
      body('refuse_undecided'),
      contains(r'tool/decided_by_the_user.dart "$(own_base "work/$name")" '),
    );
    expect(body('cmd_firm'), contains('refuse_undecided "'));
    expect(body('cmd_land'), contains('refuse_undecided "'));
  });
}
