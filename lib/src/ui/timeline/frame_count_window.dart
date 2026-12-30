import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/app_frame_count_settings.dart';
import '../../models/frame.dart' show InbetweenMark;
import '../../models/project_frame_rate.dart' show countNumbersOf;
import '../editor_session_manager.dart';
import '../shortcuts/editor_action_registry.dart' show markToggleActionOf;
import '../shortcuts/editor_shortcut_scope.dart';
import '../text/app_strings.dart';
import '../widgets/app_window.dart';
import '../dialogs/dialog_verb.dart' show submitActions;
import '../widgets/frame_count_field.dart';
import '../widgets/pill_strip.dart';
import '../widgets/typed_numbers.dart';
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
/// beside the count ([mark]), and one whose count has a floor says it
/// ([least]).
Future<int?> askFrameCount(
  BuildContext context,
  EditorSessionManager session, {
  required String keyPrefix,
  required String title,
  required IconData titleIcon,
  String? field,
  int? initialCount,
  int least = 0,
  FrameCountMarkPick? mark,
}) => showDialog<int>(
  context: context,
  builder: (context) => _FrameCountWindow(
    keyPrefix: keyPrefix,
    title: title,
    titleIcon: titleIcon,
    field: field,
    initialCount: initialCount,
    least: least,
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
    required this.least,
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

  /// The fewest frames it pops: a number moved stops there, and one typed
  /// short of it is that many once applied — its digits come one at a time,
  /// and the first of a dozen is one.
  final int least;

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
  late FrameCountEntry _entry = widget.entry;

  void _apply() => Navigator.of(context).pop(switch (_count) {
    null => null,
    final count => math.max(count, widget.least),
  });

  void _pick(InbetweenMark mark) {
    setState(() => _mark = mark);
    widget.mark?.onPicked(mark);
  }

  void _enterAs(FrameCountEntry entry) {
    setState(() => _entry = entry);
    widget.onEntryChanged(entry);
  }

  /// The count's number or numbers as its field shows them
  /// ([FrameCountField]). The koma after seconds typed anew starts at none:
  /// 「60누르고 엔터누르면 60+0되고」.
  List<TypedNumber> _numbers() => [
    for (final (index, number) in countNumbersOf(
      _count,
      inSeconds: _entry == FrameCountEntry.secondsPlusFrames,
      countingBase: widget.framesPerSecond,
    ).indexed)
      (
        keyValue: '${widget.keyPrefix}${number.keySuffix}-field',
        onTyped: (typed) => setState(() => _count = number.countOf(typed)),
        startsAt: index == 0 ? null : 0,
        keyboard: null,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final strings = AppText.strings;
    final mark = _mark;
    return TypedNumbers(
      numbers: _numbers,
      onEnter: _apply,
      child: AppWindow(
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
          onChanged: (count) =>
              setState(() => _count = math.max(count, widget.least)),
          initialEntry: _entry,
          onEntryChanged: _enterAs,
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
        // Enter applies, as it did while the count was a typed field — the
        // window opens with the keyboard on Apply, as every window opens on
        // its yes (AppWindow.opensOnItsYes, F-638). ↩️It asked for that here
        // itself (F-479).
        actions: submitActions(
          context,
          label: strings.commonApply,
          keys: (
            cancel: null,
            submit: ValueKey<String>('${widget.keyPrefix}-apply'),
          ),
          onSubmit: _apply,
        ),
      ),
    );
  }
}
