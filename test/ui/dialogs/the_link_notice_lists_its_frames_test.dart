import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/dialogs/frame_name_conflict_dialog.dart';
import 'package:anicel/src/ui/text/app_strings.dart';

import '../../helpers/text_finders.dart';

/// 🗣️I-18 (유저): 「이제 링크프레임이나 링크레이어 발동할때 뜨는 안내메시지를
/// 단일 변경만 대응하는게 아니라 복수 대응을 기본으로. 대상의 프레임을
/// 리스트로서 보여주도록」.
void main() {
  const list = ValueKey<String>('app-notice-details-list');

  Future<void> pump(
    WidgetTester tester,
    List<String> targets, {
    LinkSubject subject = LinkSubject.frames,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FrameNameConflictDialog(targets: targets, subject: subject),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the frames the link takes are listed, OPEN — which ones is '
      'what the window asks about', (tester) async {
    const targets = ['1 · A · 3', '1 · A · 4'];
    await pump(tester, targets);

    expect(find.byKey(list), findsOneWidget, reason: 'open with the window');
    for (final line in targets) {
      expect(
        find.descendant(of: find.byKey(list), matching: find.text(line)),
        findsOneWidget,
        reason: line,
      );
    }
    expect(
      find.text('${AppText.strings.frameNameConflictListHeading} (2)'),
      findsOneWidget,
    );
  });

  for (final (subject, :title, :body, :heading) in [
    (
      LinkSubject.frames,
      title: 'Frame name already exists',
      body: AppText.strings.frameNameConflictBody,
      heading: 'Frames to link',
    ),
    (
      LinkSubject.pastedFrames,
      title: 'Frame name already exists',
      body: AppText.strings.linkedPasteConflictBody,
      heading: 'Frames to link',
    ),
    (
      LinkSubject.keys,
      title: 'Key name already exists',
      body: AppText.strings.keyNameConflictBody,
      heading: 'Rows the keys are on',
    ),
  ]) {
    testWidgets('of ${subject.name} it speaks their own words', (tester) async {
      await pump(tester, const ['1 · V1'], subject: subject);

      for (final words in [title, body, '$heading (1)']) {
        expect(find.text(words), findsOneWidget, reason: words);
      }
    });
  }

  testWidgets('an offer handed no name taken asks nothing, and takes neither '
      'answer', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final took = <String>[];

    await offerLink<String>(
      tester.element(find.byType(Scaffold)),
      null,
      onConflict: (
        subject: (_) => LinkSubject.frames,
        lines: (_) => const ['1 · A · 2'],
        join: (_) => took.add('join'),
        decline: () => took.add('decline'),
      ),
    );
    await tester.pump();

    expect(find.byType(FrameNameConflictDialog), findsNothing);
    expect(took, isEmpty);
  });

  testWidgets('one frame is a list of one', (tester) async {
    await pump(tester, const ['1 · A · 2']);

    expect(
      find.descendant(of: find.byKey(list), matching: find.anyText()),
      findsOneWidget,
    );
  });
}
