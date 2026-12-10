import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../input/control_press_claim.dart' show ControlPressClaim;
import '../shortcuts/editor_shortcut_scope.dart' show ShortcutTooltip;
import '../text/app_strings.dart' show AppText;
import '../theme/app_theme.dart' show AppColors, AppCursors, SuperellipseFace;
import '../theme/disabled_ink.dart';
import '../theme/text_on_ground.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/field_slider.dart' show FieldSlider;
import '../widgets/flip_glyph.dart';
import '../widgets/icon_button_box.dart' show resetWearsAccent;
import '../widgets/pill_strip.dart';
import '../widgets/value_box_row.dart';
import 'tool_settings_section.dart' show ToolSettingsSection;

/// 🚨★★THE GRID every tool's settings stand in.
///
/// 🗣️tool-settings-panel-tidy (유저 2026-10-10): 「특히 변형도구는 그냥
/// 이름이랑 숫자의 나열일뿐이고 정돈된 행과 열이라는 아름다움이 안느껴짐」 →
/// 「다 추천대로」 → 「도형닫기 선택반전 이 버튼 전혀 공용화된 느낌이 안들어.
/// 채우기 참조는 왜 세로로 버튼이 있는건지도 모르겠고 텍스트도구나 도형의
/// 선/채움이런거 설정끼리 사각형 박스 크기가 다 달라서 정돈된느낌 하나도안들어.
/// X값Y값 크기 통일한것처럼 이런부분 다 통일해서 정돈된 행/열 느낌 나도록」.
///
/// A row stands in THREE columns: its NAME; its CONTROL — a box, a bar's
/// track, a strip, a pair — which every row fills edge to edge; and the
/// END, where a value's hands stand — its ± and its pencil, a bar's and
/// a box's alike — and the brush's curve buttons after them.
/// The columns are worked out from the width the row is given, so every row
/// of a panel stands in the same three, and every control is one height:
/// a settings bar's ([FieldSlider.defaultHeight]).
abstract final class ToolSettingColumns {
  /// The name column: a share of the row, between a floor and a ceiling. A
  /// name longer than it ellipsises — the rail's rule for names.
  static double nameIn(double rowWidth) =>
      (rowWidth * _nameShare).clamp(_nameFloor, _nameCeiling);

  static const double _nameShare = 0.3;
  static const double _nameFloor = 64;
  static const double _nameCeiling = 112;

  /// Between the name and the control, and between two cells of a control.
  static const double gap = ToolSettingsSection.rowGap;

  /// The least row that leaves [control] to its control column beside an
  /// [end] column — the name column's law ([nameIn]) read backwards.
  ///
  /// 🗣️tool-settings-segments-overlap-at-the-narrowest-Q1 (유저 2026-11-17):
  /// 「도구 설정이 든 레일은 설정 칸이 서는 폭보다 좁아지지 않게 한다」 —
  /// 「좁을 때의 모양은 지금과 같다」: the name keeps its share at that width
  /// too, so the row is wider than its floor's name alone would make it.
  static double rowFor({required double control, required double end}) {
    final rest = gap + control + end;
    // The name is its share held between a floor and a ceiling, so the
    // rest of the row is the least of those three answers that holds.
    return math.min(
      math.max(rest / (1 - _nameShare), rest + _nameFloor),
      rest + _nameCeiling,
    );
  }

  /// The least width a panel lays its rows in so that the widest of its
  /// [controls] stands whole — [chrome] being what the panel spends across
  /// beside its rows (its inset, its scrollbar's lane).
  static double panelFor({
    required double chrome,
    required Iterable<double> controls,
    double end = FieldSlider.handsReach,
  }) => chrome + rowFor(control: controls.fold(0.0, math.max), end: end);
}

/// How wide the END column stands in the rows under it — a value's hands
/// ([FieldSlider.handsReach]) unless a panel puts more there (the brush's
/// pressure-curve buttons).
class ToolSettingEnd extends InheritedWidget {
  const ToolSettingEnd({super.key, required this.width, required super.child});

  final double width;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ToolSettingEnd>()?.width ??
      FieldSlider.handsReach;

  @override
  bool updateShouldNotify(ToolSettingEnd oldWidget) =>
      oldWidget.width != width;
}

/// What a tool's settings stand on: how wide the grid's END column is
/// ([ToolSettingEnd]), and how the app's one boolean row
/// (`SettingsSwitchRow`) reads in the grid — named as every other row is,
/// one row tall, its ring where the boxes end, short of the end column.
///
/// 🗣️tool-settings-panel-tidy (유저 2026-10-10 「다 추천대로」 — 「켜고 끄는
/// 줄도 같은 높이와 같은 글자」). A switch row's name is a list tile's TITLE,
/// a size above the name every other row writes and a tile taller than
/// them; on this surface it is set as they are. ONE PLACE for the end
/// column's width, so a surface that puts more there (the brush's curve
/// buttons) moves its rings with it.
class ToolSettingSurface extends StatelessWidget {
  const ToolSettingSurface({
    super.key,
    this.end = FieldSlider.handsReach,
    required this.child,
  });

  /// The end column's width ([ToolSettingEnd.width]).
  final double end;
  final Widget child;

  @override
  Widget build(BuildContext context) => ToolSettingEnd(
    width: end,
    child: ListTileTheme(
      // A control's height and the gap under it, as every row of the grid
      // stands: the ring and the name in the middle of the control's band,
      // level with a bar's.
      data: ListTileThemeData(
        dense: false,
        titleTextStyle: Theme.of(context).textTheme.labelSmall,
        minTileHeight: FieldSlider.defaultHeight,
        minVerticalPadding: 0,
        contentPadding: EdgeInsets.only(
          right: end,
          bottom: ToolSettingsSection.rowGap,
        ),
      ),
      child: child,
    ),
  );
}

enum _Lay { fill, atEnd, bar }

/// ONE ROW of a tool's settings: its name, its control in the control
/// column, and the end column kept ([ToolSettingColumns]).
class ToolSettingRow extends StatelessWidget {
  /// A control that FILLS the control column — a box, a strip, a list.
  const ToolSettingRow({
    super.key,
    required this.label,
    required this.child,
    this.labelEnd,
  }) : _lay = _Lay.fill,
       labelLit = false,
       trailing = null;

  /// A control that stands at the END of the control column — a swatch,
  /// a tip — its edge on the edge every box keeps.
  const ToolSettingRow.atEnd({
    super.key,
    required this.label,
    required this.child,
  }) : _lay = _Lay.atEnd,
       labelLit = false,
       labelEnd = null,
       trailing = null;

  /// A VALUE WITH HANDS — a bar ([FieldSlider.cell]) or a number box
  /// (`DragValueLabel.box`): it fills the control column, its hands (± and
  /// pencil) stand in the end column, and [trailing] after them where the
  /// panel's end column has room (the brush's curve buttons).
  const ToolSettingRow.bar({
    super.key,
    required this.label,
    required Widget bar,
    this.labelEnd,
    this.trailing,
    this.labelLit = false,
  }) : child = bar,
       _lay = _Lay.bar;

  /// TWO cells side by side, half the control column each — the flips, a
  /// vanishing point's reading and its buttons. Two values with hands stand
  /// so only where they have the fx rail's room ([ToolSettingValuePair]).
  ToolSettingRow.pair({
    super.key,
    required this.label,
    required Widget first,
    required Widget second,
    this.labelEnd,
  }) : child = Row(
         children: [
           Expanded(child: first),
           const SizedBox(width: ToolSettingColumns.gap),
           Expanded(child: second),
         ],
       ),
       _lay = _Lay.fill,
       labelLit = false,
       trailing = null;

  /// The row's name. Empty for a row that continues the one above it (the
  /// actions, a readout under its control).
  final String label;

  /// What stands at the end of the name's cell — the scale row's chain.
  final Widget? labelEnd;

  /// Whether the row's name reads in the accent — the one of a list of
  /// like rows that is in hand (the transform tool's warp point, F-586).
  /// Colour alone, as every selection is told.
  final bool labelLit;

  final Widget child;
  final Widget? trailing;
  final _Lay _lay;

  @override
  Widget build(BuildContext context) {
    final end = ToolSettingEnd.of(context);
    final named = Theme.of(context).textTheme.labelSmall;
    final style = labelLit ? named?.copyWith(color: AppColors.accent) : named;
    return Padding(
      padding: const EdgeInsets.only(bottom: ToolSettingsSection.rowGap),
      child: LayoutBuilder(
        // A control smaller than a bar (a swatch) stands in a bar's band.
        builder: (context, box) => ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: FieldSlider.defaultHeight,
          ),
          child: Row(
            children: [
              SizedBox(
                width: ToolSettingColumns.nameIn(box.maxWidth),
                child: Row(
                  children: [
                    Expanded(
                      child: EllipsisText(
                        label,
                        maxLines: 1,
                        style: style,
                      ),
                    ),
                    ?labelEnd,
                  ],
                ),
              ),
              const SizedBox(width: ToolSettingColumns.gap),
              ..._controlAndEnd(end),
            ],
          ),
        ),
      ),
    );
  }

  /// The control column and the end column, [end] wide, as this row lays
  /// them.
  List<Widget> _controlAndEnd(double end) => switch (_lay) {
    _Lay.fill => [Expanded(child: child), SizedBox(width: end)],
    _Lay.atEnd => [
      Expanded(
        child: Align(alignment: Alignment.centerRight, child: child),
      ),
      SizedBox(width: end),
    ],
    // The value's hands take the end column's first reach, so the value
    // ends where every other control does.
    _Lay.bar => [
      Expanded(child: child),
      SizedBox(
        width: end - FieldSlider.handsReach,
        child: Align(alignment: Alignment.centerRight, child: trailing),
      ),
    ],
  };
}

/// A setting of TWO NUMBERS — an X and a Y, a mesh's columns and rows —
/// side by side on its name's line where the panel gives the pair the fx
/// rail's room ([ValueBoxRow.pairExtentIn]), by the rail's own row
/// ([ValueBoxRow]); [first] on its name's line and [second] under it where
/// it does not.
///
/// 🗣️F-668 (유저 2026-12-08): 「x랑 y값 조절하는곳 fx같은거 그대로 법
/// 통일해서 사용 — 예를들어 변형도구의 x랑 y 바꾸는거, 해당 영역에서
/// 좌우공간 있으면 fx처럼 X Y 같은열에 표시한다던가. 없으면 지금처럼
/// 한줄마다」. ↩️Every pair stood a line a box, its second line nameless.
class ToolSettingValuePair extends StatelessWidget {
  const ToolSettingValuePair({
    super.key,
    required this.label,
    required this.first,
    required this.second,
    this.labelEnd,
    this.labelLit = false,
  });

  /// The setting's name, on [first]'s line.
  final String label;

  /// Each a number box with its hands (`DragValueLabel.box`).
  final Widget first;
  final Widget second;

  /// [ToolSettingRow.labelEnd].
  final Widget? labelEnd;

  /// [ToolSettingRow.labelLit].
  final bool labelLit;

  /// What a value row gives its value across a row [rowWidth] wide, with
  /// an end column [end] wide: the control column and the end's first
  /// reach, where its hands stand ([ToolSettingRow.bar]).
  static double valueIn(double rowWidth, {required double end}) =>
      rowWidth -
      ToolSettingColumns.nameIn(rowWidth) -
      ToolSettingColumns.gap -
      end +
      FieldSlider.handsReach;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final room = valueIn(box.maxWidth, end: ToolSettingEnd.of(context));
      if (room >= ValueBoxRow.pairExtentIn(context)) {
        return ToolSettingRow.bar(
          label: label,
          labelEnd: labelEnd,
          labelLit: labelLit,
          bar: ValueBoxRow(boxes: [first, second]),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          ToolSettingRow.bar(
            label: label,
            labelEnd: labelEnd,
            labelLit: labelLit,
            bar: first,
          ),
          ToolSettingRow.bar(label: '', bar: second),
        ],
      );
    },
  );
}

/// A setting that is ONE OF A FEW ANSWERS: the app's one grouped choice
/// laid EVEN across the control column ([PillStrip.even]) — the answer it
/// is at lit, each answer taking a press or refusing it as [onPick] says.
///
/// ONE ROW FOR EVERY TOOL'S SETTINGS — the text tool's, the shape tool's,
/// the brush's edge, the reading tools' source. ↩️Its strip stood at the end
/// of the line as wide as its words, so no two choices were the same size
/// (유저 2026-10-10: 「사각형 박스 크기가 다 달라서 정돈된느낌 하나도안들어」).
class ToolSettingChoiceRow<T> extends StatelessWidget {
  const ToolSettingChoiceRow({
    super.key,
    required this.tool,
    required this.name,
    required this.label,
    required this.answers,
    required this.current,
    required this.onPick,
  });

  /// What the strip and its pills are keyed by: `<tool>-<name>`, and
  /// `<tool>-<name>-<key>` for each answer.
  final String tool;
  final String name;
  final String label;
  final List<({T value, String key, String label})> answers;

  /// The answer the setting is at — null where it is at none of them, and
  /// no pill is lit.
  final T? current;

  /// What a press on [answer] does; null where that answer is refused —
  /// the pill keeps its place and loses its tap.
  final VoidCallback? Function(T answer) onPick;

  /// How wide the control column has to be for [answers] to read
  /// ([PillStrip.evenWidthIn]).
  static double widthIn<T>(
    BuildContext context,
    List<({T value, String key, String label})> answers,
  ) => PillStrip.evenWidthIn(context, [
    for (final answer in answers) answer.label,
  ]);

  @override
  Widget build(BuildContext context) => ToolSettingRow(
    label: label,
    child: PillStrip.even(
      key: ValueKey<String>('$tool-$name'),
      items: [
        for (final answer in answers)
          PillItem(
            keyValue: '$tool-$name-${answer.key}',
            label: answer.label,
            selected: answer.value == current,
            onTap: onPick(answer.value),
          ),
      ],
    ),
  );
}

/// A tool's ACTIONS — the buttons that do something rather than set
/// something — at the end of its settings, in the CONTROL column: a line's
/// buttons share it evenly, so two of them stand under X and under Y.
///
/// 🗣️tool-settings-panel-tidy (유저 2026-10-10): 「동작 버튼은 맨 아래 한
/// 줄 — 같은 높이, 같은 폭. 결정하는 버튼(적용)만 채운 모양」 — and then
/// 「도형닫기 선택반전 이 버튼 전혀 공용화된 느낌이 안들어」: they wear the
/// box's face now ([ToolSettingAction]). A line holds what fits side by
/// side; an action whose name will not share one (the stamp's 「원래 위치에
/// 붙여넣기」) stands on a line of its own above.
class ToolSettingActions extends StatelessWidget {
  const ToolSettingActions({super.key, required this.lines});

  /// Top to bottom, each line's buttons left to right.
  final List<List<Widget>> lines;

  /// What stands between the settings and the actions.
  static const double _above = 6;

  /// 🗣️F-478-Q1 (유저 2026-10-27): 「없앤다 — 그 모양 · 모드에 필요할 때만
  /// 있다」 — an action the tool's mode does not need is not handed in, and
  /// a block left with no line takes no room.
  @override
  Widget build(BuildContext context) => lines.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(top: _above),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final line in lines)
                ToolSettingRow(
                  label: '',
                  child: Row(
                    children: [
                      for (final (i, action) in line.indexed) ...[
                        if (i > 0)
                          const SizedBox(width: ToolSettingColumns.gap),
                        Expanded(child: action),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        );
}

/// One button of [ToolSettingActions], in the BOX's face: a settings bar's
/// frame and height ([FieldSlider.frameOf]), its words in the bar's style.
/// [decides] fills it with the accent — the action the others lead up to
/// (적용).
///
/// The press is the button's ([ControlPressClaim]): a drag that starts on
/// it never scrolls the panel. ↩️They were Material buttons — outlined and
/// filled, 34px against the boxes' 24 — the transform tool's firing from
/// the tap a scroll could take.
class ToolSettingAction extends StatefulWidget {
  const ToolSettingAction({
    super.key,
    required this.keyValue,
    required this.label,
    required this.onPressed,
    this.shortcuts = const [],
    this.decides = false,
    this.resets = false,
  }) : glyph = null,
       isSelected = false;

  /// The same button showing a [glyph], its [label] the tooltip.
  const ToolSettingAction.glyph({
    super.key,
    required this.keyValue,
    required this.label,
    required Widget this.glyph,
    required this.onPressed,
    this.shortcuts = const [],
  }) : decides = false,
       isSelected = false,
       resets = false;

  /// The flip, in the view pill's own glyphs: the one button every panel
  /// flips by, [horizontal] or up and down, [isSelected] where the flip stays
  /// on what the panel poses.
  ///
  /// 🗣️F-527 (유저 2026-11-01): 「잘라내기도구 스탬프의 좌우반전, 변형도구의
  /// 좌우반전같은거 버튼재사용. 그러고 스탬프는 원본이 아니란 상태를
  /// 보여줄필요가있으니 적용중이면 강조색」. ↩️The stamp's two were switches.
  ToolSettingAction.flip({
    super.key,
    required this.keyValue,
    required bool horizontal,
    required this.onPressed,
    this.shortcuts = const [],
    this.isSelected = false,
  }) : label = horizontal
           ? AppText.strings.trFlipHorizontal
           : AppText.strings.trFlipVertical,
       glyph = flipGlyph(horizontal: horizontal),
       decides = false,
       resets = false;

  final String keyValue;
  final String label;
  final Widget? glyph;
  final VoidCallback? onPressed;
  final bool decides;

  /// Whether what it switches is on — shown by the accent alone.
  final bool isSelected;

  /// It puts what the panel poses back to its default — the accent ground
  /// while it can be pressed ([resetWearsAccent], I-176), so it can be
  /// pressed only where that would change something (F-583).
  final bool resets;

  /// The actions it is the button of (I-40) — its panel binds them to the
  /// same press (`PanelKeysBinding`), and their live keys join its tooltip
  /// ([ShortcutTooltip]). A worded button wears a tooltip only for them:
  /// its name is on its face.
  final List<String> shortcuts;

  @override
  State<ToolSettingAction> createState() => _ToolSettingActionState();
}

class _ToolSettingActionState extends State<ToolSettingAction> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final live = widget.onPressed != null;
    final ground =
        widget.decides ||
            widget.isSelected ||
            resetWearsAccent(resets: widget.resets, live: live)
        ? AppColors.accent
        : AppColors.surface;
    final hovered = live && _hovering;
    final shown = hovered ? Color.lerp(ground, Colors.white, 0.08)! : ground;
    final frame = FieldSlider.frameOf(
      FieldSlider.defaultHeight,
      enabled: live,
    );
    final ink = dimmedIfDisabled(textOnColor(ground), enabled: live);
    final glyph = widget.glyph;
    final face = glyph != null
        ? IconTheme.merge(
            data: IconThemeData(color: ink, size: _glyphSize),
            child: glyph,
          )
        : EllipsisText(
            widget.label,
            maxLines: 1,
            style: Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(color: ink),
          );
    final button = ControlPressClaim(
      onPressed: widget.onPressed,
      child: MouseRegion(
        cursor: AppCursors.pressWhen(live: live),
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: Semantics(
          button: true,
          enabled: live,
          child: DecoratedBox(
            key: ValueKey<String>(widget.keyValue),
            // The frame's hairline, on the button's own ground.
            decoration: SuperellipseFace(
              color: dimmedIfDisabled(shown, enabled: live),
              edge: frame.edge,
            ),
            child: SizedBox(
              height: FieldSlider.defaultHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: FieldSlider.inset,
                ),
                child: Center(child: face),
              ),
            ),
          ),
        ),
      ),
    );
    return glyph == null && widget.shortcuts.isEmpty
        ? button
        : ShortcutTooltip(
            label: widget.label,
            shortcuts: widget.shortcuts,
            child: button,
          );
  }

  /// A glyph button's glyph — a settings box's own size of mark.
  static const double _glyphSize = 16;
}
