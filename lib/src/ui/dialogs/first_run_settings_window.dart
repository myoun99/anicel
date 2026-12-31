import 'package:flutter/material.dart';

import '../editor_session_manager.dart';
import '../layout/device_grid.dart';
import '../layout/device_grid_scroll_controller.dart';
import '../layout/seated_on_the_grid.dart';
import '../shortcuts/editor_action_icons.dart';
import '../shortcuts/editor_action_registry.dart';
import '../text/app_strings.dart';
import '../ui_scale.dart';
import '../widgets/app_window.dart';
import '../widgets/content_scrollbar.dart';
import '../widgets/settings_rows.dart';
import 'accent_settings_dialog.dart';
import 'display_settings_section.dart';
import 'input_settings_dialog.dart';
import 'language_settings_dialog.dart';
import 'pen_trial_canvas.dart';

/// Opens the first launch's settings window, and keeps the scale it was
/// closed on.
///
/// 🗣️유저 2026-10-29 (I-144): 「초기실행시 게임처럼 ui배율 강조색 커서
/// 골라서 정할수있게」 — and (Q3) 「그런 앱설정을 한 창에서 한번에
/// 보여주고(나중에 바꿀수있다고 알림) 그다음 사용통계창」, because
/// 「처음에 뜨는창을 최대한 줄이고 간략화하고싶어서」. Then: 「첫설정창에
/// 프로그램언어 표기언어도 넣자」 — the languages first, so the rest is
/// read in the one picked. And (I-146): 「추가로 화면모드 다크/라이트
/// 고를수있게」 — the palette's row too, above the accent as in
/// Preferences. ↩️I-143-Q8 had answered 「안 넣는다」 an hour and a half
/// before.
///
/// 🗣️유저 2026-12-19: 「터치묘화는 폰인데 펜있는지 뭐 그런거 알기힘드니까
/// 처음 앱 켰을때 뜨는 첫 설정창에 항목 넣자. 1핑거 드래그 조작 설정하는 그
/// 항목.」 — asked of every device, for none can say whether a pen will come.
///
/// 🗣️유저 2026-12-20 (the-first-run-window-tries-the-pen): 「딱 켰을때 필압
/// 안먹어서 윈탭으로 바꿔서 됫다는 얘기가 있었어서, 그부분 알기쉽게
/// 첫설정창에서 설정하게하려고 … 임시캔버스(창 닫으면 저장안하고 사라짐 …)
/// 둬서 필압같은거 제대로 먹히고있나 설정하는창」 — the pen's two settings,
/// and [paper] to try them on, with the brush in hand. The window's shape
/// is the one drawn for the user and settled: 「좋아 그렇게하자」.
///
/// The scale is written however the window closes: the one it shows on a
/// first launch is the device's default ([AppUiScale.firstRunStopFor]),
/// and a person who saw it and went on has chosen it. The accent and the
/// cursor are written as they are picked, like everywhere else.
Future<void> showFirstRunSettings(
  BuildContext context,
  EditorSessionManager session, {
  required PenTrialCanvas paper,
}) async {
  await showDialog<void>(
    context: context,
    builder: (context) =>
        FirstRunSettingsWindow(session: session, paper: paper),
  );
  session.setUiScale(AppUiScale.stop.value);
}

/// The settings a person picks before anything else — the very settings of
/// Preferences ▸ Language and ▸ Display and ▸ Input's pen and one-finger
/// drag — with paper beside them to try the pen on, and a line on where
/// they change later.
class FirstRunSettingsWindow extends StatelessWidget {
  const FirstRunSettingsWindow({
    super.key,
    required this.session,
    required this.paper,
  });

  final EditorSessionManager session;

  /// What the pen is tried on.
  final PenTrialCanvas paper;

  /// The settings, as wide as the window held them while it held them
  /// alone.
  static const double _rowsWidth = 456;

  /// The paper beside them, and how tall it stands where it is under them.
  static const double _paperWidth = 360;
  static const double _paperHeightUnder = 240;

  /// The settings' column: they, the room around them, and the lane they
  /// scroll in.
  static double _columnWidth(BuildContext context) =>
      AppWindow.defaultBodyPadding.horizontal +
      _rowsWidth +
      ContentScrollbar.laneIn(context);

  /// ⚠️The builder stands OUTSIDE the window: the window owns its dialog, so
  /// the room read is the app's, not the dialog's.
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, screen) {
      final column = _columnWidth(context);
      final both =
          column + _paperWidth + AppWindow.defaultBodyPadding.right;
      return AppWindow.hasRoomFor(both, screen)
          ? _window(context, both, _beside(context))
          : _window(context, column, _under(context));
    },
  );

  Widget _window(BuildContext context, double width, Widget body) {
    final strings = AppText.strings;
    void close() => Navigator.of(context).pop();
    return AppWindow(
      windowKey: const ValueKey<String>('first-run-settings'),
      title: strings.firstRunTitle,
      titleIcon: editorActionIcon(EditorActionIds.preferences),
      onClose: close,
      width: width,
      // The content's own lane, as Preferences scrolls (F-440).
      scrollBody: false,
      bodyPadding: EdgeInsets.zero,
      body: body,
      // 🗣️유저 (I-144-Q3): 「나중에 바꿀수있다고 알림」 — asked for by name.
      footerBetween: Text(
        strings.firstRunChangeLater,
        style: Theme.of(context).textTheme.bodySmall,
      ),
      actions: [
        AppWindowAction(
          label: strings.firstRunStart,
          actionKey: const ValueKey<String>('first-run-settings-start'),
          emphasis: AppWindowActionEmphasis.primary,
          onPressed: close,
        ),
      ],
    );
  }

  /// The paper at the settings' right, as tall as they are — as tall as the
  /// window has room for where they scroll.
  Widget _beside(BuildContext context) {
    final column = DeviceGrid.of(context).position(_columnWidth(context));
    final room = _roomAround(context);
    return Stack(
      children: [
        SizedBox(width: column, child: _scrolled(_rows())),
        Positioned(
          top: room.top,
          left: column,
          right: room.right,
          bottom: room.bottom,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: paper),
              _goes(context),
            ],
          ),
        ),
      ],
    );
  }

  /// The paper under the settings, where the window is too narrow for both.
  Widget _under(BuildContext context) => _scrolled(
    Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EndsOnTheGrid(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _rows(),
          ),
        ),
        SizedBox(height: _paperHeightUnder, child: paper),
        _goes(context),
      ],
    ),
  );

  /// [content] in the room a window leaves around one, and on the device
  /// grid wherever it is scrolled to: the paper may stand in it.
  Widget _scrolled(Widget content) => ContentScrollbar(
    builder: (context, controller) => SingleChildScrollView(
      controller: controller,
      primary: false,
      child: DeviceGridScrollBody(
        controller: controller,
        axisDirection: AxisDirection.down,
        child: Padding(padding: _roomAround(context), child: content),
      ),
    ),
  );

  static EdgeInsets _roomAround(BuildContext context) =>
      DeviceGrid.of(context).insets(AppWindow.defaultBodyPadding);

  Widget _rows() {
    final strings = AppText.strings;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LanguageSettingsSection(session: session),
        UiScaleRow(session: session),
        ColorModeRow(session: session),
        AccentSettingsRow(session: session),
        DrawingCursorRow(session: session),
        CursorHandRow(session: session),
        const Divider(height: 16),
        SettingsSectionHeading(label: strings.firstRunPenHeading),
        PenSettingsRows(session: session),
        // Last, as drawn. Every phone's first launch has the whole column
        // in sight, held either way: one opens at 70% or 60%
        // ([AppUiScale.firstRunStopFor]). ↩️Some hours under the languages,
        // for a phone held sideways at the 80% of before, which cut it off
        // (card the-first-window-hides-the-finger-row-on-a-small-phone-held-
        // sideways, 관제 2026-12-20).
        //
        // Under its heading, as Preferences has it: a 「1-finger drag」
        // alone does not say it is the canvas's.
        const Divider(height: 16),
        SettingsSectionHeading(label: strings.inputCanvasTouchHeading),
        OneFingerDragRow(session: session),
      ],
    );
  }

  /// 🗣️유저 2026-12-20: 「창 닫으면 사라진다고만 써두도록」 — the one line
  /// at the paper, asked for by name.
  Widget _goes(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 6),
    child: Text(
      AppText.strings.firstRunPaperGoes,
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}
