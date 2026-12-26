import 'package:flutter/material.dart';

import '../../core/display_filter.dart' show PictureLanding;
import '../../models/app_accents.dart';
import '../../models/app_camera_look_settings.dart';
import '../../models/app_canvas_scrollbar_settings.dart';
import '../../models/app_frame_grid_settings.dart';
import '../../models/app_input_settings.dart';
import '../../models/inbetween_mark.dart';
import '../editor_session_manager.dart';
import '../shortcuts/editor_action_registry.dart' show markToggleActionOf;
import '../shortcuts/editor_shortcut_scope.dart' show editorActionLabel;
import '../text/app_strings.dart';
import '../theme/app_theme.dart' show AppColors;
import '../timeline/inbetween_mark_icon.dart';
import '../ui_scale.dart';
import '../widgets/panel_flyout.dart';
import '../widgets/settings_rows.dart';
import 'accent_settings_dialog.dart';

/// Preferences ▸ Display: the interface scale (R11), the palette (I-143),
/// whether the strips have a ground (F-750-Q2), the accent colour, the cursor the drawing tools wear (I-54), whether the
/// frame lines cross a block's paper (유저 2026-09-24), which mark a block
/// with no name wears (F-489), how a picture shot through the camera lands
/// (F-652-Q2), and whether the canvas wears its scroll bars (유저
/// 2026-12-24) — each a row of the one shape ([SettingsRow]).
///
/// A LADDER, not a slider (유저 확정 2026-08-21: "배율을 사다리로"). The
/// stops are [AppUiScale.ladder]'s — a continuous control would multiply
/// the monitor's ratio into an unbounded set of effective ratios, none of
/// which any pin could name.
/// 🗣️F-480 (유저 2026-10-26): 「화면탭의 UI크기 이런거 그냥 리스트팝오버로
/// 하면 깔끔하잖아」 — the stops are a list now. ↩️A strip of pills under a
/// heading (board pill-group-everywhere), the cursor's too.
///
/// ⛔The document views do not follow it. The canvas, the media viewer,
/// the conte, the cut envelope and the timesheet keep their own zoom;
/// that is a decision the user drew by KIND, and it lives at
/// `CanvasZoomScale`, not here.
class DisplaySettingsSection extends StatelessWidget {
  const DisplaySettingsSection({super.key, required this.session});

  final EditorSessionManager session;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        UiScaleRow(session: session),
        ColorModeRow(session: session),
        StripGroundRow(session: session),
        AccentSettingsRow(session: session),
        DrawingCursorRow(session: session),
        CursorHandRow(session: session),
        ValueListenableBuilder<AppFrameGridSettings>(
          valueListenable: AppFrameGridSettings.settings,
          builder: (context, grid, _) => _frameGridRows(grid),
        ),
        CameraLookRow(session: session),
        CanvasScrollbarsRow(session: session),
      ],
    );
  }

  /// The rows of how the frame grid draws ([AppFrameGridSettings]): the
  /// lines inside a block, and the mark an unnamed block wears (F-489).
  Widget _frameGridRows(AppFrameGridSettings grid) {
    final strings = AppText.strings;
    void pick(AppFrameGridSettings next) =>
        session.appSettings.setFrameGridSettings(next);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsSwitchRow(
          tileKey: const ValueKey<String>('settings-block-frame-lines'),
          label: strings.blockFrameLinesLabel,
          value: grid.blockFrameLines,
          onChanged: (shown) => pick(grid.copyWith(blockFrameLines: shown)),
        ),
        settingsEnumPickerRow(
          keyValue: 'settings-unnamed-mark',
          label: strings.unnamedMarkLabel,
          value: grid.unnamedMark,
          values: InbetweenMark.values,
          labelOf: (mark) => editorActionLabel(markToggleActionOf(mark)),
          iconOf: inbetweenMarkIcon,
          onPicked: (mark) => pick(grid.copyWith(unnamedMark: mark)),
        ),
      ],
    );
  }

}

/// How a picture shot through the camera lands ([AppCameraLookSettings]):
/// smooth, or on the pixels.
///
/// 🗣️F-652-Q2 (유저 2026-12-05): 「환경설정 → 화면」 — 「프로젝트적인
/// 설정이 아니고 앱 전체에 걸친 설정이란 인식이라 여기로」.
class CameraLookRow extends StatelessWidget {
  const CameraLookRow({super.key, required this.session});

  final EditorSessionManager session;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<AppCameraLookSettings>(
        valueListenable: AppCameraLookSettings.settings,
        builder: (context, look, _) => settingsEnumPickerRow(
          keyValue: 'settings-camera-look',
          label: AppText.strings.cameraLookLabel,
          value: look.landing,
          values: PictureLanding.values,
          labelOf: labelOf,
          onPicked: (landing) => session.appSettings.setCameraLookSettings(
            look.copyWith(landing: landing),
          ),
        ),
      );

  /// [landing]'s words — this row's, and every export tab's
  /// 「카메라 품질」 (F-652-Q3).
  static String labelOf(PictureLanding landing) => switch (landing) {
    PictureLanding.fitted => AppText.strings.cameraLookFitted,
    PictureLanding.smooth => AppText.strings.cameraLookSmooth,
  };
}

/// Whether the canvas wears its scroll bars ([AppCanvasScrollbarSettings]).
class CanvasScrollbarsRow extends StatelessWidget {
  const CanvasScrollbarsRow({super.key, required this.session});

  final EditorSessionManager session;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<AppCanvasScrollbarSettings>(
        valueListenable: AppCanvasScrollbarSettings.settings,
        builder: (context, bars, _) => SettingsSwitchRow(
          tileKey: const ValueKey<String>('settings-canvas-scrollbars'),
          label: AppText.strings.canvasScrollbarsLabel,
          value: bars.shown,
          onChanged: (shown) => session.appSettings.setCanvasScrollbarSettings(
            bars.copyWith(shown: shown),
          ),
        ),
      );
}

/// The interface scale's row (R11): [AppUiScale.ladder] as a list. Here
/// and in the first launch's window (I-144) — one row, wherever it stands.
class UiScaleRow extends StatelessWidget {
  const UiScaleRow({super.key, required this.session});

  final EditorSessionManager session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: AppUiScale.stop,
    builder: (context, scale, _) => SettingsPickerRow(
      pickerKey: const ValueKey<String>('settings-ui-scale'),
      label: AppText.strings.uiScaleLabel,
      picked: AppUiScale.label(scale),
      entriesBuilder: () => AppUiScale.ladder.asFlyoutValueChoices(
        current: scale,
        choiceOf: (stop) => PanelFlyoutChoice(
          // Keyed by the PERCENTAGE rather than the index: a stop
          // added or removed later must not silently move another
          // stop's key onto a different number.
          key: 'ui-scale-stop-${(stop * 100).round()}',
          label: AppUiScale.label(stop),
        ),
        onPicked: session.setUiScale,
      ),
    ),
  );
}

/// Which palette the chrome wears — dark or light (I-143). One row of the
/// shape the first launch's window borrows its rows in (I-144).
class ColorModeRow extends StatelessWidget {
  const ColorModeRow({super.key, required this.session});

  final EditorSessionManager session;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<AppAccentSettings>(
        valueListenable: AppColors.accentSettings,
        builder: (context, settings, _) => settingsEnumPickerRow(
          keyValue: 'settings-color-mode',
          label: AppText.strings.colorModeLabel,
          value: settings.mode,
          values: AppColorMode.values,
          labelOf: _labelOf,
          onPicked: (mode) =>
              session.setAccentSettings(settings.copyWith(mode: mode)),
        ),
      );

  static String _labelOf(AppColorMode mode) => switch (mode) {
    AppColorMode.dark => AppText.strings.colorModeDark,
    AppColorMode.light => AppText.strings.colorModeLight,
  };
}

/// Whether the strips have a ground of their own under their pills (F-750-Q2)
/// — beside the palette it is part of the look of, and as live: the user is
/// trying the two.
class StripGroundRow extends StatelessWidget {
  const StripGroundRow({super.key, required this.session});

  final EditorSessionManager session;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<AppAccentSettings>(
        valueListenable: AppColors.accentSettings,
        builder: (context, settings, _) => SettingsSwitchRow(
          tileKey: const ValueKey<String>('settings-strip-ground'),
          label: AppText.strings.stripGroundLabel,
          value: settings.stripGround,
          onChanged: (ground) => session.setAccentSettings(
            settings.copyWith(stripGround: ground),
          ),
        ),
      );
}

/// The cursor the drawing tools wear (I-54). Here and in the first
/// launch's window (I-144).
class DrawingCursorRow extends StatelessWidget {
  const DrawingCursorRow({super.key, required this.session});

  final EditorSessionManager session;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<AppInputSettings>(
        valueListenable: AppInput.settings,
        builder: (context, input, _) => settingsEnumPickerRow(
          keyValue: 'settings-drawing-cursor',
          label: AppText.strings.drawingCursorLabel,
          value: input.drawingCursor,
          values: DrawingCursor.values,
          labelOf: _labelOf,
          onPicked: (cursor) => session.setInputSettings(
            input.copyWith(drawingCursor: cursor),
          ),
        ),
      );

  static String _labelOf(DrawingCursor cursor) => switch (cursor) {
    DrawingCursor.brush => AppText.strings.drawingCursorBrush,
    DrawingCursor.pen => AppText.strings.drawingCursorPen,
    DrawingCursor.crosshair => AppText.strings.drawingCursorCrosshair,
    DrawingCursor.none => AppText.strings.commonNone,
  };
}

/// The hand the tools are held in (I-192) — beside the cursor they wear,
/// wherever that row stands. 🗣️유저 2026-12-03: 「커서설정쪽에 왼손잡이용 커서
/// 방향 반전 넣고싶음」.
class CursorHandRow extends StatelessWidget {
  const CursorHandRow({super.key, required this.session});

  final EditorSessionManager session;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<AppInputSettings>(
        valueListenable: AppInput.settings,
        builder: (context, input, _) => settingsEnumPickerRow(
          keyValue: 'settings-cursor-hand',
          label: AppText.strings.cursorHandLabel,
          value: input.cursorHand,
          values: CursorHand.values,
          labelOf: _labelOf,
          onPicked: (hand) =>
              session.setInputSettings(input.copyWith(cursorHand: hand)),
        ),
      );

  static String _labelOf(CursorHand hand) => switch (hand) {
    CursorHand.right => AppText.strings.cursorHandRight,
    CursorHand.left => AppText.strings.cursorHandLeft,
  };
}
