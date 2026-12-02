import 'package:flutter/material.dart';

import '../../models/app_frame_count_settings.dart';
import '../../models/frame.dart' show InbetweenMark;
import '../editor_session_manager.dart';
import '../shortcuts/editor_action_registry.dart' show markToggleActionOf;
import '../shortcuts/editor_shortcut_scope.dart';
import '../text/app_strings.dart';
import '../widgets/app_window.dart';
import '../widgets/frame_count_field.dart';
import '../widgets/pill_strip.dart';
import 'inbetween_mark_icon.dart';

/// The mark a count window picks beside its count, and the hook that hears
/// a pick (`showMarkEveryDialog`).
typedef FrameCountMarkPick = ({
  InbetweenMark picked,
  ValueChanged<InbetweenMark> onPicked,
});

/// A count of frames, asked in a window and popped as frames — null when
/// it closes without one. Every window that asks for a count of frames
/// asks with [FrameCountField] (I-24); one that lays a mark picks it
/// beside the count ([mark]).
Future<int?> askFrameCount(
  BuildContext context,
  EditorSessionManager session, {
  required String keyPrefix,
  required String title,
  required IconData titleIcon,
  String? field,
  int? initialCount,
  FrameCountMarkPick? mark,
}) => showDialog<int>(
  context: context,
  builder: (context) => _FrameCountWindow(
    keyPrefix: keyPrefix,
    title: title,
    titleIcon: titleIcon,
    field: field,
    initialCount: initialCount,
    framesPerSecond: session.projectSettings.projectFrameRate.countingBase,
    // 🗣️I-24-open-entry-Q1 (유저 2026-10-01): 「마지막에 쓴 방식으로 연다」
    // — the entry last switched to, kept as an app setting so a restart
    // keeps it too.
    entry: AppFrameCountSettings.settings.value.lastEntry,
    onEntryChanged: session.appSettings.rememberFrameCountEntry,
    mark: mark,
  ),
);

/// The count window: the count given as frames or as seconds+frames
/// ([FrameCountField], I-24), popped as frames.
class _FrameCountWindow extends StatefulWidget {
  const _FrameCountWindow({
    required this.keyPrefix,
    required this.title,
    required this.titleIcon,
    required this.field,
    required this.framesPerSecond,
    required this.entry,
    required this.onEntryChanged,
    required this.initialCount,
    required this.mark,
  });

  /// `<keyPrefix>-dialog`, `<keyPrefix>-apply`, and the field's own.
  final String keyPrefix;
  final String title;
  final IconData titleIcon;
  final String? field;
  final int framesPerSecond;

  /// The count the window opens on — the length already there
  /// (I-24-open-entry: 「길이 설정도 기존 길이 띄워둔다」); null opens it
  /// showing none, which applies nothing until a number is given.
  final int? initialCount;

  /// The entry the window opens on.
  final FrameCountEntry entry;
  final ValueChanged<FrameCountEntry> onEntryChanged;

  /// The mark it picks beside the count — null for a window that lays none.
  final FrameCountMarkPick? mark;

  @override
  State<_FrameCountWindow> createState() => _FrameCountWindowState();
}

class _FrameCountWindowState extends State<_FrameCountWindow> {
  late int? _count = widget.initialCount;
  late InbetweenMark? _mark = widget.mark?.picked;

  void _apply() => Navigator.of(context).pop(_count);

  void _pick(InbetweenMark mark) {
    setState(() => _mark = mark);
    widget.mark?.onPicked(mark);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    final mark = _mark;
    return AppWindow(
      windowKey: ValueKey<String>('${widget.keyPrefix}-dialog'),
      title: widget.title,
      titleIcon: widget.titleIcon,
      onClose: () => Navigator.of(context).pop(),
      width: 300,
      body: FrameCountField(
        keyPrefix: widget.keyPrefix,
        label: widget.field,
        framesPerSecond: widget.framesPerSecond,
        count: _count,
        onChanged: (count) => setState(() => _count = count),
        initialEntry: widget.entry,
        onEntryChanged: widget.onEntryChanged,
        beside: mark == null
            ? null
            : PillStrip(
                items: [
                  for (final each in InbetweenMark.values)
                    PillItem(
                      keyValue: '${widget.keyPrefix}-mark-${each.name}',
                      label: editorActionLabel(markToggleActionOf(each)),
                      icon: inbetweenMarkIcon(each),
                      selected: each == mark,
                      onTap: () => _pick(each),
                    ),
                ],
              ),
      ),
      actions: [
        AppWindowAction(
          label: strings.commonCancel,
          onPressed: () => Navigator.of(context).pop(),
        ),
        AppWindowAction(
          label: strings.commonApply,
          actionKey: ValueKey<String>('${widget.keyPrefix}-apply'),
          emphasis: AppWindowActionEmphasis.primary,
          // Enter applies, as it did while the count was a typed field —
          // the window opens with the keyboard on Apply, as every window
          // opens on its yes (AppWindow.opensOnItsYes, F-638). ↩️It asked
          // for that here itself (F-479).
          onPressed: _apply,
        ),
      ],
    );
  }
}
