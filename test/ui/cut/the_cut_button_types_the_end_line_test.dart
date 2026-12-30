import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/ui/cut_command_group.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart'
    show EditorActionIds;
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart'
    show editorActionLabel;
import 'package:anicel/src/ui/storyboard_playhead_mapping.dart'
    show seekStoryboardGlobalFrame;
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/ui/timeline/timeline_frame_range_policy.dart'
    show timelineDurationLabel;
import 'package:anicel/src/ui/widgets/frame_count_field.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart' show PanelFlyoutItem;

import '../../helpers/number_pad_keyboard.dart';

/// 🗣️F-633 (유저 2026-12-01): 「컷버튼의 엔드라인 조정버튼, 이건 리스트안
/// 바로적용버튼이 아니라 확실하게 버튼으로 해서 변경창 띄워서 변경하게하도록.
/// N코마로 설정 창 최대한 재사용하면서.」 ↩️H105 put the end line in the
/// menu's row as a number box, dragged, stepped or typed and applied there.
///
/// 🗣️H105 (유저 2026-11-30): 「엔드라인을 숫자로 직접 변경할수있게. 컷 버튼
/// 안」. The cut button's menu holds a button that asks for the active
/// cut's end line in the N commas' count window, opening on where it
/// stands, and what an Apply writes is the line's own drag on the cut's
/// end: one undo.
void main() {
  const window = 'cut-end-line';

  Future<EditorSessionManager> openTheCutMenu(WidgetTester tester) async {
    final session = EditorSessionManager(
      initialProject: createDefaultProject(),
    );
    addTearDown(session.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: CutCommandGroup(session: session)),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('cut-menu-button')));
    await tester.pumpAndSettle();
    return session;
  }

  /// The menu's end line button pressed, its window open on the frames
  /// entry — the app remembers the entry last used (I-24-open-entry-Q1).
  Future<void> openTheWindow(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('cut-end-line-button')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('$window-entry-frames')),
    );
    await tester.pump();
  }

  Future<void> apply(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey<String>('$window-apply')));
    await tester.pumpAndSettle();
  }

  testWidgets('🎯the menu holds no number of its own — a button that opens '
      'the N commas\' count window', (tester) async {
    await openTheCutMenu(tester);
    expect(find.byKey(const ValueKey<String>(window)), findsNothing);

    await openTheWindow(tester);

    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('$window-dialog')),
        matching: find.byType(FrameCountField),
      ),
      findsOneWidget,
    );
  });

  testWidgets('🎯the row reads the end line at its end — the bare count, or '
      'under the ruler\'s seconds view its seconds+koma — and a press on '
      'the number opens the window (F-633-Q1)', (tester) async {
    final session = await openTheCutMenu(tester);
    final duration = session.activeCutOrNull!.duration;
    final fps = session.projectSettings.projectFrameRate.countingBase;
    const readout = ValueKey<String>('cut-end-line-button-readout');
    String? read() => tester.widget<Text>(find.byKey(readout)).data;

    expect(read(), '$duration');

    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    session.panelViews.rulerView.value = FrameRulerView.secondsPlusFrames;
    await tester.tap(find.byKey(const ValueKey<String>('cut-menu-button')));
    await tester.pumpAndSettle();

    expect(
      read(),
      timelineDurationLabel(duration, showSeconds: true, countingBase: fps),
    );
    expect(read(), isNot('$duration'), reason: '⛔전제: the two read apart');

    await tester.tap(find.byKey(readout));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('$window-dialog')),
      findsOneWidget,
    );
  });

  testWidgets('🎯the window opens on the frame the active cut ends after; a '
      'frame applied there is where it ends — one undo takes it back', (
    tester,
  ) async {
    final session = await openTheCutMenu(tester);
    final cut = session.activeCutOrNull!.id;
    final before = session.activeCutOrNull!.duration;
    final steps = session.historyManager.undoCount;

    await openTheWindow(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('$window-field')),
        matching: find.text('$before'),
      ),
      findsOneWidget,
    );
    await typeOnThePad(tester, '$window-field', '${before + 6}');
    expect(
      session.cutById(cut)!.duration,
      before,
      reason: 'nothing written before Apply',
    );
    await apply(tester);

    expect(session.cutById(cut)!.duration, before + 6);
    expect(session.historyManager.undoCount, steps + 1);
    expect(session.dragPreview.value, isNull, reason: 'no drag left open');

    session.undo();
    await tester.pump();
    expect(session.cutById(cut)!.duration, before);
  });

  testWidgets('a frame applied shorter takes the end in; where it stands '
      'changes nothing; Cancel writes nothing', (tester) async {
    final session = await openTheCutMenu(tester);
    final cut = session.activeCutOrNull!.id;
    final before = session.activeCutOrNull!.duration;
    final steps = session.historyManager.undoCount;

    await openTheWindow(tester);
    await apply(tester);
    expect(session.historyManager.undoCount, steps, reason: 'nothing moved');

    await tester.tap(find.byKey(const ValueKey<String>('cut-menu-button')));
    await tester.pumpAndSettle();
    await openTheWindow(tester);
    await typeOnThePad(tester, '$window-field', '${before + 9}');
    await tester.tap(find.text(AppText.strings.commonCancel).last);
    await tester.pumpAndSettle();
    expect(session.cutById(cut)!.duration, before, reason: 'cancelled');

    await tester.tap(find.byKey(const ValueKey<String>('cut-menu-button')));
    await tester.pumpAndSettle();
    await openTheWindow(tester);
    await typeOnThePad(tester, '$window-field', '${before - 4}');
    await apply(tester);
    expect(session.cutById(cut)!.duration, before - 4);
  });

  testWidgets('a count of 0 applied is the shortest the cut may be, one step '
      '— the window goes no lower (F-756)', (tester) async {
    final session = await openTheCutMenu(tester);
    final cut = session.activeCutOrNull!.id;
    expect(session.activeCutOrNull!.duration, greaterThan(1));
    final steps = session.historyManager.undoCount;

    await openTheWindow(tester);
    await typeOnThePad(tester, '$window-field', '0');
    await apply(tester);

    expect(session.cutById(cut)!.duration, 1);
    expect(session.historyManager.undoCount, steps + 1);
  });

  testWidgets('with no cut active — the playhead parked in a gap — the '
      'button is dark, in its place, and opens nothing', (tester) async {
    final session = await openTheCutMenu(tester);
    final past = session.activeCutOrNull!.duration + 12;
    seekStoryboardGlobalFrame(session, past);
    expect(session.activeCutOrNull, isNull, reason: '⛔전제: in the gap');
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('cut-menu-button')));
    await tester.pumpAndSettle();

    final button = find.byKey(const ValueKey<String>('cut-end-line-button'));
    expect(button, findsOneWidget, reason: 'in its place');
    expect(
      find.byKey(const ValueKey<String>('cut-end-line-button-readout')),
      findsNothing,
      reason: 'no cut, no end line to read',
    );
    expect(
      tester.widget<PopupMenuItem<PanelFlyoutItem>>(button).enabled,
      isFalse,
      reason: 'dark',
    );
    await tester.tap(button, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('$window-dialog')),
      findsNothing,
    );
  });

  testWidgets('🎯given as its seconds and its koma (I-24), it sets where the '
      'cut ends', (tester) async {
    final session = await openTheCutMenu(tester);
    final cut = session.activeCutOrNull!.id;
    final fps = session.projectSettings.projectFrameRate.countingBase;

    await openTheWindow(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('$window-entry-seconds')),
    );
    await tester.pump();
    await typeOnThePad(tester, '$window-seconds-field', '2');
    await typeOnThePad(tester, '$window-koma-field', '5');
    await apply(tester);

    expect(session.cutById(cut)!.duration, 2 * fps + 5);
  });

  // 🗣️call-the-cut-end-the-cut-length (유저 2026-12-02): 「엔드라인의 호칭
  // 자체도 컷 길이로 하고 그 ui를 부르는 말만 엔드라인으로 … 컷 길이로
  // 통일하는게 유저입장에서 알기쉬우니」. ↩️The row, its window and the
  // shortcut list said 「엔드라인」.
  testWidgets('🎯the row, its window and the shortcut list call it the cut '
      'length, in every language', (tester) async {
    addTearDown(() => AppText.settings.value = const AppLanguageSettings());
    const named = {
      AppLanguage.en: 'Cut length',
      AppLanguage.ja: 'カット尺',
      AppLanguage.ko: '컷 길이',
      AppLanguage.fr: 'Durée du plan',
      AppLanguage.zhHans: '镜头时长',
      AppLanguage.zhHant: '鏡頭時長',
    };
    expect(named.keys.toList(), AppLanguage.values, reason: 'every language');
    for (final MapEntry(key: language, value: name) in named.entries) {
      AppText.settings.value = AppLanguageSettings(programLanguage: language);
      expect(
        editorActionLabel(EditorActionIds.cutEndLine),
        name,
        reason: '${language.name}: the shortcut list',
      );
      await openTheCutMenu(tester);
      final row = find.byKey(const ValueKey<String>('cut-end-line-button'));
      expect(
        find.descendant(of: row, matching: find.text(name)),
        findsOneWidget,
        reason: '${language.name}: the row',
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('$window-dialog')),
          matching: find.text(name),
        ),
        findsOneWidget,
        reason: '${language.name}: the window\'s title',
      );
      // The tree taken down, its window with it, for the next language.
      await tester.pumpWidget(const SizedBox());
    }
  });
}
