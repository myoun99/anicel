import 'package:flutter/material.dart';

import '../../models/app_frame_count_settings.dart';
import '../../models/app_frame_grid_settings.dart';
import '../editor_session_manager.dart';
import '../session/storyboard_cursor.dart' show CommaTargetKind;
import '../shortcuts/editor_action_registry.dart';
import '../shortcuts/editor_shortcut_scope.dart' show editorActionLabel;
import '../text/app_strings.dart';
import 'frame_count_window.dart';
import 'toolbar_panel_context.dart';

// The frame pill's two windows — the N commas' and the ● every n koma's.
// ↩️They stood in `timeline_action_toolbar.dart`; the pill's buttons are
// rows now (`TimelinePillButtons`, 🗣️I-188), which that file builds from, so
// the windows they open came here.

/// The N-comma input (UI-R17 #7): asks for an exposure count and applies
/// it to the selection (or the current block). Shared by the toolbar's N
/// button and the digit-5 shortcut.
///
/// B8: the count lands where the 1–4 presses land — on [panel], the panel
/// the button was pressed in. ↩️The digit shortcut passed none and kept the
/// session's cut-local verb; a key presses the button of the panel being
/// worked in now (유저 2026-09-24), so every caller names its panel and the
/// third dispatch that stood here is gone (F-283).
Future<void> showTimelineCommaCountDialog(
  BuildContext context,
  EditorSessionManager session, {
  required ToolbarPanelContext panel,
}) async {
  final target = panel.commaTarget;
  if (target == null) {
    return;
  }
  // 🗣️I-24-open-entry (유저 2026-10-01): 「노출 길이 설정 (프레임), 노출
  // 길이 설정 (컷) 이렇게 하자 … 길이 설정도 기존 길이 띄워둔다」 — what the
  // press will re-time, read off the ladder the press itself takes.
  final shown = session.storyboardCursor.commaTargetShown(target);
  final strings = AppText.strings;
  final comma = await askFrameCount(
    context,
    session,
    keyPrefix: 'set-comma-n',
    title: strings.windowTitleOn(
      strings.setLengthAction,
      _commaTargetNoun(shown.kinds),
    ),
    titleIcon: Icons.timelapse_outlined,
    initialCount: shown.length,
  );
  if (comma != null && comma >= 1) {
    panel.setComma(comma);
  }
}

/// 🗣️I-58 (유저 2026-10-01): 「버튼누르면 창 열려서 숫자만 입력가능한창.
/// 3적고 확인누르면 현재 블록에서 헤더부터 시작해서 3코마마다 점 찍음」 — the
/// mark every n koma, pressed on [panel] as the N commas are. With no band
/// it counts from the playhead's cell, and it toggles as the mark's button
/// does (F-402 — `LayerMarks.markEvery`).
///
/// The window picks the mark — ○ or ● — opening on the one picked last:
/// 🗣️I-130-Q2 (유저 2026-10-25 「창에서 마크를 고른다」 — 간격 숫자 옆에
/// ○ / ● 고르기(지난번 고른 것 기억). 자동 추가 버튼은 하나 그대로). Before
/// any pick, on the mark an unnamed drawing wears (F-489-Q1 「둘 다
/// 따라간다」). And on the count applied last, 3 before any
/// (`AppFrameCountSettings.lastEveryCount`, F-518).
Future<void> showMarkEveryDialog(
  BuildContext context,
  EditorSessionManager session, {
  required ToolbarPanelContext panel,
}) async {
  final strings = AppText.strings;
  var mark =
      AppFrameCountSettings.settings.value.lastEveryMark ??
      AppFrameGridSettings.settings.value.unnamedMark;
  final every = await askFrameCount(
    context,
    session,
    keyPrefix: 'mark-every',
    // The marks go down frame blocks alone ([LayerMarks.markEvery]).
    title: strings.windowTitleOn(
      editorActionLabel(EditorActionIds.frameMarkEvery),
      strings.tlFrame,
    ),
    titleIcon: markEveryIcon,
    // The interval is the one number the title does not say.
    field: strings.markEveryField,
    initialCount: AppFrameCountSettings.settings.value.lastEveryCount,
    mark: (
      picked: mark,
      onPicked: (picked) {
        mark = picked;
        session.appSettings.setFrameCountSettings(
          AppFrameCountSettings.settings.value.copyWith(lastEveryMark: picked),
        );
      },
    ),
  );
  if (every != null && every >= 1) {
    session.appSettings.setFrameCountSettings(
      AppFrameCountSettings.settings.value.copyWith(lastEveryCount: every),
    );
    panel.markEvery(every, mark);
  }
}

/// The ● every n koma's glyph — its button's and its window's title.
const markEveryIcon = Icons.linear_scale;

/// What a comma window names in its title's brackets: the kinds it
/// re-times, together where it re-times several.
String _commaTargetNoun(List<CommaTargetKind> kinds) {
  final strings = AppText.strings;
  return [
    for (final kind in kinds)
      switch (kind) {
        CommaTargetKind.cut => strings.tlCut,
        CommaTargetKind.frame => strings.tlFrame,
        CommaTargetKind.se => strings.tlKindSe,
        CommaTargetKind.transition => strings.tlKindTransition,
      },
  ].join(' · ');
}
