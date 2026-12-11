import 'package:flutter/material.dart';

import '../../services/canvas_read_source.dart';
import '../text/app_strings.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/pill_strip.dart';
import 'tool_setting_rows.dart';

/// What a tool or a view reads — 「참조: 표시 | 레이어」 ([CanvasReadSource]) —
/// and, under it, the layers that answer reads now.
///
/// 🗣️I-213-Q2 (유저 2026-12-10): 「이름도 스포이트같은거랑 통일해서 표시 /
/// 레이어 이렇게」 — the finishing panel's checks ask what they look at in
/// the very row the eyedropper, the fill and the whole cut ask theirs:
/// ⛔ONE ROW, not a second spelling of its answers.
class ReadSourceRow extends StatelessWidget {
  const ReadSourceRow({
    super.key,
    required this.tool,
    required this.source,
    required this.onChanged,
    required this.readLayerNames,
  });

  /// The section's name: `eyedropper` keys `eyedropper-source-segments`.
  final String tool;
  final CanvasReadSource source;
  final ValueChanged<CanvasReadSource>? onChanged;

  /// The layers [source] reads now; null = every visible layer.
  final List<String>? readLayerNames;

  static String _label(CanvasReadSource source) => switch (source) {
    CanvasReadSource.display => AppText.strings.brDisplay,
    CanvasReadSource.layer => AppText.strings.tlLayer,
  };

  /// What its answers need across ([PillStrip.evenWidthIn]).
  static double widthIn(BuildContext context) => PillStrip.evenWidthIn(
    context,
    [for (final offer in CanvasReadSource.values) _label(offer)],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final handler = onChanged;
    final names = readLayerNames;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Selection shows through COLOR only — no check glyphs (the
        // program's selection style).
        //
        // ↩️It stood one answer per line under its name, because three
        // answers side by side folded 「References」 onto four lines
        // (measured, 2026-09-24). It is a choice row like every other now —
        // its name in the name column, the answers sharing the control
        // column, a long word ellipsising (tool-settings-panel-tidy, 유저
        // 2026-10-10: 「채우기 참조는 왜 세로로 버튼이 있는건지도
        // 모르겠고」).
        ToolSettingRow(
          label: AppText.strings.toolReadSource,
          child: PillStrip.even(
            key: ValueKey<String>('$tool-source-segments'),
            items: [
              for (final offer in CanvasReadSource.values)
                PillItem(
                  keyValue: '$tool-source-${offer.name}',
                  label: _label(offer),
                  selected: offer == source,
                  onTap: handler == null ? null : () => handler(offer),
                ),
            ],
          ),
        ),
        // What the answer reads right now, under the answers.
        ToolSettingRow(
          label: '',
          child: EllipsisText(
            names == null
                ? AppText.strings.toolReadsEveryVisibleLayer
                : names.isEmpty
                ? '—'
                : names.join(' · '),
            key: ValueKey<String>('$tool-reads'),
            maxLines: 1,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}
