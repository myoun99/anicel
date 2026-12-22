import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/material.dart' show MainAxisSize, Row, Text, TextStyle;

import '../../models/layer_process.dart';
import '../text/app_strings.dart';
import '../theme/app_theme.dart';
import '../timeline/layer_label_controls.dart' show layerStepLabel;
import '../widgets/app_icon_button.dart' show AppIconButtonSize;
import '../widgets/boolean_dot.dart';
import '../widgets/panel_flyout.dart' show PanelFlyoutRow;

/// The row the import window's label list has under its head: 「접미사 「sk」
/// 기억」. On, the letters [said] of the pressed row's name are kept in
/// [kept], and the correction picked next is known by them from then on.
///
/// 🗣️a-correction-is-known-by-more-than-one-suffix-Q1 (유저 2026-12-22:
/// 「추천대로」, of the drawing): a switch at the top of the list, always
/// there, dim on a row whose name has no suffix. The import window's list
/// alone — the rail's and the export window's labels have no file's name.
///
/// Letters a correction is known by already cannot be kept for another, as
/// 「색 라벨 설정」 refuses them; the row says whose they are in the words'
/// place, so it is one line whatever it says (「없다가 생기는 UI 금지」).
PanelFlyoutRow suffixMemoryRow({
  required ({String letters, LayerRevise? correction})? said,
  required ValueNotifier<String?> kept,
}) {
  final strings = AppText.strings;
  final words = switch (said) {
    null => strings.imKeepSuffix,
    (:final letters, correction: null) => strings.imKeepSuffixOf(letters),
    (:final letters, :final correction?) => strings.imSuffixIs(
      letters,
      layerStepLabel(correction),
    ),
  };
  final keeps = said?.correction == null ? said?.letters : null;
  return PanelFlyoutRow(
    keyValue: 'import-keep-suffix',
    listenable: kept,
    builder: (_) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        BooleanDotButton(
          keyValue: 'import-keep-suffix-switch',
          tooltip: words,
          size: AppIconButtonSize.dense,
          value: kept.value != null,
          onChanged: keeps == null
              ? null
              : (on) => kept.value = on ? keeps : null,
        ),
        Text(
          words,
          style: TextStyle(
            fontSize: 12,
            color: keeps == null ? AppColors.glyphDisabled : AppColors.text,
          ),
        ),
      ],
    ),
  );
}
