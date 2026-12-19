import 'package:flutter/material.dart';

import '../editor_session_manager.dart';
import '../../models/app_accents.dart';
import '../theme/app_theme.dart' show AppColors, AppShapes;
import '../text/app_strings.dart';
import '../widgets/settings_rows.dart';
import '../widgets/face_ink_well.dart';
import '../input/control_press_claim.dart';

/// A compact swatch palette (hue sweep + the historical teal first), then
/// white and black.
///
/// 🗣️I-198 (유저 2026-12-07): 「앱 강조색, 흰색, 검정색도 추가」. What is
/// written on the accent picks its ink by the text-on-ground law
/// (`AppColors.onAccent`), so the two ends read as every hue does.
const List<Color> _presetAccents = [
  AppAccentSettings.defaultAccent,
  Color(0xFF5B9BD5),
  Color(0xFF7E6BD9),
  Color(0xFFC85C9E),
  Color(0xFFD96A5B),
  Color(0xFFD9A45B),
  Color(0xFF9BBF4E),
  Color(0xFF4EBF7E),
  Color(0xFFFFFFFF),
  Color(0xFF000000),
];

/// The accent (UI-R22 #5) — selection, playhead, active toggles — picked
/// from the palette. Applies and persists at once.
///
/// 🗣️F-480 (유저 2026-10-26): 「강조색상 탭, 이게 화면이랑 같이 안있고
/// 독립적으로 있는게 의문임. 화면탭에 넣도록」 — a row of the display tab
/// ([SettingsRow]), the palette where its control stands. ↩️A tab of its
/// own: the colour and its name over the palette.
class AccentSettingsRow extends StatelessWidget {
  const AccentSettingsRow({super.key, required this.session});

  final EditorSessionManager session;

  static const String _keyPrefix = 'settings-accent1';

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final strings = AppText.strings;
    return ValueListenableBuilder<AppAccentSettings>(
      valueListenable: AppColors.accentSettings,
      builder: (context, settings, _) {
        void pick(Color preset) =>
            session.setAccentSettings(settings.copyWith(accent: preset));
        final palette = Row(
          mainAxisSize: MainAxisSize.min,
          spacing: _gap,
          children: [
            for (final preset in _presetAccents)
              ControlPressClaim(
                onPressed: () => pick(preset),
                child: FaceInkWell(
                  key: ValueKey<String>(
                    '$_keyPrefix-preset-'
                    '${preset.toARGB32().toRadixString(16)}',
                  ),
                  edge: AppShapes.container(
                    AppShapes.wellRadius,
                    side: BorderSide(
                      color: preset == settings.accent
                          ? colorScheme.onSurface
                          : colorScheme.outlineVariant,
                      width: preset == settings.accent ? 2 : 1,
                    ),
                  ),
                  fill: preset,
                  onTap: silentPress(() => pick(preset)),
                  child: const SizedBox.square(dimension: _swatch),
                ),
              ),
          ],
        );
        SettingsRow row(String label, Widget control) =>
            SettingsRow(label: label, help: strings.accent1Help, control: control);
        return LayoutBuilder(
          builder: (context, constraints) =>
              constraints.maxWidth >= _besideItsName
              ? row(strings.prefsAccent, palette)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    row(strings.prefsAccent, const SizedBox.shrink()),
                    row('', palette),
                  ],
                ),
        );
      },
    );
  }

  static const double _swatch = 24;
  static const double _gap = 6;

  /// The narrowest row that holds the palette beside its name: one that
  /// leaves the name room for its longest word — アクセントカラー, 97 in the
  /// app's face. In a narrower one the palette takes a row of its own
  /// under it. A phone 375 wide left the name 67, and broke its words.
  static final double _besideItsName =
      _presetAccents.length * (_swatch + _gap) - _gap + 16 + 100;
}
