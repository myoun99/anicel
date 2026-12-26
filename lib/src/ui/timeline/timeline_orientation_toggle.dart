import 'package:flutter/material.dart';

import '../shortcuts/editor_action_icons.dart' show editorActionGlyph;
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../text/app_strings.dart';
import '../widgets/app_icon_button.dart';
import 'timeline_orientation.dart';

/// The timeline's ⇄ X-sheet, on its panel's sill beside the fold's button
/// (I-228-Q2, 유저 2026-12-24: 「오른쪽의 재생속도/x시트전환을 문턱
/// 오른쪽정렬」 — `FramePanelSill`). ↩️It was the last button of the bar's
/// view cluster.
///
/// R26 #42's standard button, in the size every sill's are.
class TimelineOrientationToggle extends StatelessWidget {
  const TimelineOrientationToggle({
    super.key,
    required this.orientation,
    required this.onChanged,
  });

  final TimelineOrientation orientation;
  final ValueChanged<TimelineOrientation> onChanged;

  @override
  Widget build(BuildContext context) => AppIconButton(
    keyValue: 'timeline-orientation-toggle-button',
    size: AppIconButtonSize.dense,
    // ↩️「Show X-sheet」 and 「Show timeline」 stood here in English in every
    // language until I-40 (10-09).
    tooltip: orientation == TimelineOrientation.horizontal
        ? AppText.strings.tlShowXSheet
        : AppText.strings.tlShowTimeline,
    shortcuts: const [EditorActionIds.timelineOrientationToggle],
    onPressed: () => onChanged(orientation.toggled),
    icon: editorActionGlyph(EditorActionIds.timelineOrientationToggle)!,
  );
}
