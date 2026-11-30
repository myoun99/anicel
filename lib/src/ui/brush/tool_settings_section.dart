import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;

import '../../core/set_toggle.dart';
import '../widgets/content_scrollbar.dart';
import '../theme/app_theme.dart';
import '../widgets/field_slider.dart' show FieldSlider;
import '../widgets/rail_glyph_button.dart' show RailPlateButton;

/// THE shell a tool's settings section wears inside the tool settings panel.
///
/// 🚨ONE PLACE FOR THREE FACTS, because eight sections had written all three
/// by hand: the KEY the panel is found by, the INSET it is read at, and the
/// STYLE of the line that says which tool is showing. A ninth tool would have
/// copied whichever neighbour it was written beside, and two of the eight had
/// already drifted apart — one reached for `Padding` where the rest used a
/// list, and one wrote its heading in a different style.
///
/// ⛔[scrolls] IS NOT A LOOK, it is whether the content can outgrow the panel.
/// A section that cannot must not take a viewport, or it stretches to the
/// panel's full height and the panel ends up with two scrollers on one axis —
/// which the app forbids, because its scrollbars are always visible and the
/// user would be left guessing which one the wheel drives.
/// `EditorPanelBody.scrollable` says the same sentence one level up.
///
/// The heading's line and the gap under it ([_underTitle]) are the shell's:
/// every section's rows start the same distance below its name.
/// ↩️The gap belonged to [children] while the sections disagreed on what
/// came first (the shape fill put its polygon confirm between the two); the
/// confirm is an action at the end now (tool-settings-panel-tidy, 유저
/// 2026-10-10 「다 추천대로」), and the sections wrote 8 by hand where they
/// agreed.
class ToolSettingsSection extends StatelessWidget {
  const ToolSettingsSection({
    super.key,
    required this.tool,
    this.title,
    this.scrolls = true,
    this.controller,
    required this.children,
  });

  /// Names the section: `cut-stamp` keys it `tool-settings-cut-stamp`.
  ///
  /// ⚠️It is the SECTION's name, not the tool enum's — two tools share the
  /// cut piece and the shape fill has a section the plain fill does not.
  final String tool;

  /// The line that says which tool is showing. Null for a section whose
  /// first row already says it (the stamp names what it is holding).
  final String? title;

  /// See the class comment: a content question, not a style one.
  final bool scrolls;

  /// A controller the section's host keeps — one that brings a row into
  /// view from code (the transform tool's point in hand, F-586) — or null
  /// for the scrollbar's own ([ContentScrollbar.controller]). A section
  /// that does not scroll reads none.
  final ScrollController? controller;

  final List<Widget> children;

  /// The inset every tool's settings are read at.
  static const EdgeInsets inset = EdgeInsets.all(12);

  /// What a section spends across beside its rows where [context] lays it
  /// out: its [inset], and the lane of its bar where it [scrolls].
  static double chromeIn(BuildContext context, {bool scrolls = true}) =>
      inset.horizontal + (scrolls ? ContentScrollbar.laneIn(context) : 0);

  /// The space under a row — and across one, between its name and its
  /// control and between a pair's two cells. The brush's settings set the
  /// rhythm first, and every tool reads at it (tool-settings-panel-tidy, 유저
  /// 2026-10-10: 「줄 높이 하나」).
  static const double rowGap = 6;

  /// How tall a one-line row stands: a bar and the gap under it — a switch
  /// row's tile too.
  static const double rowHeight = FieldSlider.defaultHeight + rowGap;

  /// Between the tool's name and its first row.
  static const double _underTitle = 8;

  /// The key a section wears — the handle its tests find it by, and the one
  /// a section too empty to use the shell still has to wear.
  static Key keyFor(String tool) => ValueKey<String>('tool-settings-$tool');

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    final rows = <Widget>[
      if (title != null) ...[
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: _underTitle),
      ],
      ...children,
    ];
    if (scrolls) {
      // H35: the tool settings panel's content keeps its bar in view.
      return ContentScrollbar(
        controller: controller,
        builder: (context, controller) => ListView(
          key: keyFor(tool),
          controller: controller,
          padding: inset,
          children: rows,
        ),
      );
    }
    // A box shorter than the rows — a group the rail shows a part of
    // (tool-settings-rows-cut-off-under-the-variants-panel-Q1: 「보이는
    // 부분만큼만 쓴다」), or one dragged to its floor — cuts them from below,
    // and they come back as it grows. ⛔Not a scroller ([scrolls]).
    return ClipRect(
      key: keyFor(tool),
      child: OverflowBox(
        alignment: Alignment.topCenter,
        maxHeight: double.infinity,
        fit: OverflowBoxFit.deferToChild,
        child: Padding(
          padding: inset,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: rows,
          ),
        ),
      ),
    );
  }
}

/// A GROUP of settings inside a section, as the section lists its rows: its
/// header, and then [rows] — unless the group is folded.
///
/// 🗣️Every group folds (유저 2026-10-20, F-418-Q10 「모든 그룹 머리가
/// 접힌다」), from its header — each tool's its own ([ToolSettingsFolds]).
/// ↩️The brush's six folded too, until its settings showed the rows a
/// brush shows with no heads (I-141).
List<Widget> toolSettingsGroup(
  String label, {
  bool first = false,
  required ToolSettingsFold fold,
  required List<Widget> rows,
}) => [
  ToolSettingsGroupHeader(label, first: first, fold: fold),
  if (!fold.folded) ...rows,
];

/// The header of a GROUP of settings inside a section — the CSP category
/// rule: a small header over each group, a hairline separating it from the
/// group above — and what folds the group away and opens it again: a press
/// on it, on the app's one press law (`ControlPressClaim`), wearing the
/// export window's arrows.
///
/// 🚨A CLEAR PLATE, as a list's door is (`PanelFlyoutTrigger`): its hover
/// fills its shape under the words, on the sheet the panel stands on — and
/// the dock keeps its image (card an-ink-well-repaints-its-material-for-a-
/// hover-it-lays-no-ink-for, 2026-11-25). ↩️An [InkWell], whose highlight
/// had the panel's [Material] paint again, one image a hover — its hover a
/// square, where every corner of the app is [AppShapes]'.
///
/// The brush's settings wrote it (theirs went with I-141); the text tool's
/// are grouped the same way (글자 · 상자, the layout 유저 took on
/// 2026-10-06), so it stands beside the shell the sections share rather
/// than in the brush's own file.
class ToolSettingsGroupHeader extends StatelessWidget {
  const ToolSettingsGroupHeader(
    this.label, {
    super.key,
    this.first = false,
    required this.fold,
  });

  final String label;

  /// Whether nothing stands above it: the first group wears no hairline.
  final bool first;

  /// Whether the group is folded, and what folds it or opens it.
  final ToolSettingsFold fold;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dim = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : 8, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!first)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Divider(
                height: 1,
                thickness: 1,
                color: theme.colorScheme.outlineVariant,
              ),
            ),
          RailPlateButton(
            tooltip: '',
            onPressed: fold.onToggle,
            shape: AppShapes.container(AppShapes.wellRadius),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.labelSmall?.copyWith(color: dim),
                  ),
                ),
                Icon(
                  fold.folded ? Icons.chevron_right : Icons.expand_more,
                  size: 14,
                  color: dim,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Which groups of each tool are folded — each tool its own (F-418-Q10),
/// for as long as the app runs, as those tools' other settings are kept.
///
/// ↩️It said 「each tool that is not a brush」: a brush kept its folds
/// itself, until its settings lost their heads (I-141).
abstract final class ToolSettingsFolds {
  static final Map<String, ValueNotifier<Set<String>>> _byTool = {};

  static ValueNotifier<Set<String>> _of(String tool) =>
      _byTool.putIfAbsent(tool, () => ValueNotifier(const {}));

  /// [build]s a section of [tool] — again each time one of its groups folds
  /// or opens — handed each group's fold by its name.
  ///
  /// [tool] names the TOOL, not the section: the ruler shows a section per
  /// guide, and every guide's groups fold as the ruler's (「자는 도구마다」).
  static Widget listen(
    String tool,
    Widget Function(ToolSettingsFold Function(String group) foldOf) build,
  ) {
    final folds = _of(tool);
    return ValueListenableBuilder<Set<String>>(
      valueListenable: folds,
      builder: (context, folded, _) => build(
        (group) => (
          folded: folded.contains(group),
          onToggle: () => folds.value = toggledSet(folds.value, group),
        ),
      ),
    );
  }

  /// Every tool's groups open again — a test's fresh start.
  @visibleForTesting
  static void reset() => _byTool.clear();
}

/// Whether a group of settings is folded, and what folds it or opens it.
typedef ToolSettingsFold = ({bool folded, VoidCallback onToggle});

/// THE preview at the top of the tool settings panel — one box, one size,
/// whichever tool is showing.
///
/// 🚨★★★I-33 (유저 2026-09-16): 「도구 설정 패널에 **프리뷰 항목 신설**.
/// 잘라내기도구의 스탬프도 이거 재사용? … **아무튼 통일하고 필요없어지는
/// 잔재제거**. 프리뷰 항목은 일단 **스탬프도구, 브러시/지우개**의 도구설정에서
/// 비추게. 위치는 **도구 설정의 맨 위**. **「프리뷰」라는 텍스트는 필요없음.**
/// 세련되게」.
///
/// ⛔**NO LABEL**, and not only because the user said so: a box showing the
/// brush you are holding does not need a word telling you it is a preview
/// (⛔설명 문구 금지 is the same rule).
///
/// ⚠️It sits ABOVE the section rather than inside it, which is what makes it
/// stay put while the settings scroll — 「맨 위」. The stamp used to write
/// its own copy inside its list, and that copy scrolled away.
class ToolSettingsPreview extends StatelessWidget {
  const ToolSettingsPreview({super.key, required this.child});

  /// One height for every tool: the stamp's own 88, kept, because a held
  /// piece is the thing that most needs room and a stroke reads fine in it.
  static const double height = 88;

  /// How tall the slot stands: the box and the inset over it.
  static const double extent = _over + height;
  static const double _over = 12;

  /// The handle tests find the slot by — and the one that says a tool has
  /// NO preview when it is absent.
  static const Key slotKey = ValueKey<String>('tool-settings-preview');

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      key: slotKey,
      padding: const EdgeInsets.fromLTRB(12, _over, 12, 0),
      child: SizedBox(
        height: height,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: colorScheme.outlineVariant),
          ),
          child: child,
        ),
      ),
    );
  }
}
