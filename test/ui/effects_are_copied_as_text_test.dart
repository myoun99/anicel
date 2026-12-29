import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/services/clipboard/copy_in_words.dart';
import 'package:anicel/src/services/clipboard/effects_in_words.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/model_vocabulary.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart'
    show effectGroupLaneId;
import 'package:anicel/src/ui/timeline/toolbar_panel_context.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_move_lands.dart';
import '../helpers/an_effect_held.dart';
import '../helpers/os_clipboard_stand_in.dart';
import '../helpers/settle_async.dart';

/// 🗣️the-fx-system-grows-with-its-users-Q5 (유저 2026-12-29) = B:
/// 「이펙트를 복사하면 기기의 클립보드에도 글로 담긴다. 그 글을 메신저나
/// 메일로 보내고, 받은 사람은 복사해서 앱에 붙이면 끝이다」 — by the pill's
/// one copy and its one paste.
void main() {
  late OsClipboardStandIn clipboard;
  setUp(() => clipboard = standInForTheOsClipboard());

  Future<EditorSessionManager> pump(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1700, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    await tester.pumpWidget(const MaterialApp(home: HomePage()));
    await tester.pumpAndSettle();
    final session = tester
        .widget<EditorWorkspace>(find.byType(EditorWorkspace))
        .session;
    await theMoveLands(tester, session);
    return session;
  }

  ToolbarPanelContext pillOf(WidgetTester tester, EditorSessionManager s) =>
      TimelineToolbarPanelContext(
        s,
        waitIn: tester.element(find.byType(EditorWorkspace)),
      );

  Future<void> paste(WidgetTester tester, EditorSessionManager session) async {
    pillOf(tester, session).pasteIndependentPress!();
    await tester.pumpAndSettle();
  }

  /// The row stood on takes [kinds], and they are what the pill copies.
  void copyEffects(EditorSessionManager session, List<EffectKind> kinds) {
    kinds.forEach(session.effectsAndFx.addEffectToActiveLayer);
    final row = session.activeLayer!;
    final rows = <TimelineRowAddress>[
      for (final effect in row.effects)
        LaneRowAddress(row.id, effectGroupLaneId(effect.id)),
    ];
    session.rowSelectionVerbs.beginRowSelection(rows.first);
    session.rowSelection.value = rows;
    TimelineToolbarPanelContext(session).copyFrame();
  }

  Future<void> leaveAndComeBack(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await lendBothClocks(tester, rounds: 5);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
  }

  List<EffectKind> kindsOf(EditorSessionManager session) => [
    for (final effect in session.activeLayer!.effects) effect.kind,
  ];

  const both = [EffectKind.blur, EffectKind.mosaic];
  final sent = effectsInWords('from a friend', [
    effectHeld(EffectKind.glow),
    effectHeld(EffectKind.blur, const {'blurriness': 7}),
  ]);

  testWidgets('🚨effects copied go out in words as the app leaves the front, '
      'by their names — and are still what a paste here puts down', (
    tester,
  ) async {
    final session = await pump(tester);
    copyEffects(session, both);
    expect(clipboard.wordsGivenOut, isNull, reason: 'nobody can ask yet');
    await leaveAndComeBack(tester);

    final words = clipboard.wordsGivenOut!;
    expect(
      words,
      startsWith([
        for (final kind in both) kind.labelFor(AppText.language),
      ].join(' · ')),
    );
    expect(effectsHeldBy(readCopyInWords(words)!), session.activeLayer!.effects);

    clipboard.wordsGivenOut = null;
    session.rowSelection.value = const [];
    await paste(tester, session);
    expect(kindsOf(session), [...both, ...both]);
    expect(clipboard.timesRead, 0, reason: 'they are in hand');
    await leaveAndComeBack(tester);
    expect(clipboard.wordsGivenOut, isNull, reason: 'they are there already');
  });

  testWidgets('🚨words copied elsewhere that hold effects are pasted onto the '
      'row stood on, one undo — and read as they are pasted, once', (
    tester,
  ) async {
    final session = await pump(tester);
    expect(pillOf(tester, session).canPasteIndependentFrame, isFalse);
    session.cutClipboard.copy();
    expect(session.cutClipboard.holdsCuts, isTrue, reason: '⛔premise');

    clipboard.textCopiedElsewhere('이거 써 봐: $sent');
    expect(pillOf(tester, session).canPasteIndependentFrame, isTrue);
    expect(clipboard.timesRead, 0, reason: 'the iPad asks before one may');

    await paste(tester, session);
    expect(kindsOf(session), [EffectKind.glow, EffectKind.blur]);
    expect(session.cutClipboard.holdsCuts, isFalse, reason: 'one hand');
    expect(
      session.activeLayer!.effects.last.parameterOf('blurriness').value,
      7,
    );
    session.historyManager.undo();
    expect(kindsOf(session), isEmpty);
    session.historyManager.redo();

    await paste(tester, session);
    expect(kindsOf(session), hasLength(4));
    expect(clipboard.timesRead, 1);
    await leaveAndComeBack(tester);
    expect(clipboard.wordsGivenOut, isNull, reason: 'they came from there');
  });

  testWidgets('of a picture copied with words beside it the picture is what '
      'is pasted', (tester) async {
    final session = await pump(tester);
    clipboard.copiedElsewhere(Uint8List(1), words: sent);
    expect(pillOf(tester, session).mayPasteWords, isFalse);
    expect(pillOf(tester, session).pastesOutsidePicture, isTrue);
  });

  testWidgets('words that hold none leave the hand what it had, and with '
      'nothing in it that is said', (tester) async {
    final session = await pump(tester);
    clipboard.textCopiedElsewhere();
    await paste(tester, session);
    expect(find.text(AppText.strings.clipboardHoldsNoCopy), findsOneWidget);
    expect(kindsOf(session), isEmpty);
    expect(pillOf(tester, session).canPasteIndependentFrame, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    copyEffects(session, both);
    clipboard.textCopiedElsewhere();
    session.rowSelection.value = const [];
    await paste(tester, session);
    expect(find.text(AppText.strings.clipboardHoldsNoCopy), findsNothing);
    expect(kindsOf(session), [...both, ...both]);
  });

  testWidgets('🚨whichever was copied last is pasted: effects copied here '
      'after words elsewhere, and words after those', (tester) async {
    final session = await pump(tester);
    clipboard.textCopiedElsewhere(sent);
    copyEffects(session, both);
    session.rowSelection.value = const [];
    await paste(tester, session);
    expect(clipboard.timesRead, 0);
    expect(kindsOf(session), [...both, ...both]);

    clipboard.textCopiedElsewhere(sent);
    await paste(tester, session);
    expect(kindsOf(session), [
      ...both,
      ...both,
      EffectKind.glow,
      EffectKind.blur,
    ]);
  });
}
