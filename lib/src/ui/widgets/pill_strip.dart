import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../input/control_press_claim.dart';
import '../text/text_measure.dart';
import '../theme/app_theme.dart';
import 'app_tooltip.dart';
import 'ellipsis_text.dart';
import 'face_ink_well.dart';
import 'field_slider.dart' show FieldSlider;
import 'own_width_row.dart';

const _pillPadding = EdgeInsets.symmetric(horizontal: 7, vertical: 2);

/// A share of an even strip's: its word stands in the middle of it, so the
/// sides only keep a long word off the hairline — 「없음」 fits a quarter
/// of the brush's narrow column with them.
const _sharePadding = EdgeInsets.symmetric(horizontal: 3);

/// A glyph pill's glyph — a settings box's own size of mark.
const double _glyphSize = 16;

/// What stands between a pill's [Pill.leading] mark and its word.
const double _leadingGap = 5;

/// One segment of a [PillStrip].
class PillItem {
  const PillItem({
    required this.keyValue,
    required this.label,
    required this.selected,
    this.onTap,
    this.tooltip,
    this.otherLabel,
    this.tone,
    this.icon,
    this.leading,
  });

  /// A mark set before the word — the key window's sides each wear the
  /// half of the key's mark that kind draws (I-89 ②). Null, on every other
  /// pill, sets the word alone.
  final Widget? leading;

  /// Tests reach for `ValueKey<String>(keyValue)`, so the key is part of
  /// the row's contract.
  final String keyValue;
  final String label;

  /// What the pill shows in place of its [label], which then names it to a
  /// screen reader and a tooltip — the selection modes, drawn as the glyphs
  /// they always were.
  final IconData? icon;
  final bool selected;

  /// What a chosen pill is tinted with, where that is not the app's accent:
  /// a choice that puts a mark of its own colour somewhere else wears that
  /// colour, so the two read as one (the export window's laid direction and
  /// the 「D」 on the drawing). Null — every other pill — is the accent.
  final Color? tone;

  /// Null = offered but refused: the pill keeps its place and loses its
  /// tap (「없다가 생기는 UI 금지」).
  final VoidCallback? onTap;
  final String? tooltip;

  /// What the pill says in its other state, when a press changes its word
  /// ([TogglePill]).
  final String? otherLabel;
}

/// 🚨THE ONE GROUPED-CHOICE CONTROL (유저 2026-09-09: 「여러개중 하나
/// 선택한다거나 … 복수선택한다거나 그룹으로 묶여있는 선택은 이 ui 사용하도록
/// 공용화. 출력쪽말고 다른쪽도 마찬가지로」): joined pills in one outline, the
/// chosen ones tinted accent. Whether the group is single- or multi-select
/// is the CALLER's rule — the strip only shows which are on — so 선택(하나)
/// and 이름 지정(여럿) wear one look. Selection is colour alone.
///
/// The export window had it first (I-12); every grouped choice in the app
/// wears it now (board `pill-group-everywhere`) — ⛔no `SegmentedButton`,
/// no chip row of its own (`test/architecture/grouped_choices_are_one_pill_strip_test.dart`).
///
/// ⚠️Laid along [axis]. Across, it needs a BOUNDED width to give width up
/// in ([OwnWidthRow]): it shrinks instead of overflowing a narrow column — as
/// a child of a `Row`, wrap it in `Flexible` yourself; under `Align`,
/// `Wrap` or a `Column` it is fine. Down, the pills stand one per line at
/// the strip's full width, for answers too long to sit side by side in a
/// panel's width.
class PillStrip extends StatelessWidget {
  const PillStrip({
    super.key,
    required this.items,
    this.axis = Axis.horizontal,
  }) : _even = false;

  /// THE STRIP OF A SETTINGS ROW: its pills share the width it is given
  /// EVENLY, at a settings bar's height ([FieldSlider.defaultHeight]) — so
  /// every choice of a tool's settings is the size of its boxes, and two
  /// strips of two answers split their row at the same place.
  ///
  /// 🗣️tool-settings-panel-tidy (유저 2026-10-10): 「텍스트도구나 도형의
  /// 선/채움이런거 설정끼리 사각형 박스 크기가 다 달라서 정돈된느낌
  /// 하나도안들어. X값Y값 크기 통일한것처럼 이런부분 다 통일해서」.
  const PillStrip.even({super.key, required this.items})
    : axis = Axis.horizontal,
      _even = true;

  final List<PillItem> items;
  final Axis axis;

  /// Whether the pills share the strip's width evenly ([PillStrip.even]).
  final bool _even;

  /// The width a strip of [labels] laid across takes with every word whole
  /// — what a box that sizes itself to its pills must give it. (An even
  /// strip's pills share what they are given: [PillStrip.even] has no
  /// width of its own to ask.)
  ///
  /// 🗣️F-486 (유저 2026-10-27): 「출력창 셀 탭, 콘티같은거 일본어에서 빈
  /// 버튼되는데 아마 길어서 문제생기는듯. 일단 출력창 버튼들 자동맞춤해서
  /// 글자에 맞게 되도록」 — the Cels list's rules stood 168 wide in every
  /// language, and its strip of four kinds gave 「絵コンテ」 22 of its 43 px.
  ///
  /// ⚠️It reads what [build] lays out — the outline, each pill's padding and
  /// hairline, the word in the pill's style — and
  /// `test/ui/widgets/a_strip_measures_as_it_lays_out_test.dart` holds the
  /// two together to the pixel in every language.
  static double naturalWidthIn(BuildContext context, List<String> labels) {
    final theme = Theme.of(context);
    final words = TextMeasure(
      context,
      DefaultTextStyle.of(context).style.merge(Pill._wordStyleOf(theme)),
    );
    var width = _outlineOf(theme).dimensions.horizontal;
    for (final (index, label) in labels.indexed) {
      width +=
          _pillPadding.horizontal +
          (index == 0 ? 0 : Pill._hairlineOf(theme).width) +
          words.size(label).width;
    }
    return width;
  }

  /// The least width an EVEN strip of [labels] lays every answer READABLE
  /// at ([PillStrip.even]): its pills share the width evenly, so each share
  /// holds the widest answer's least ([TextMeasure.readableWidthOf] — the
  /// word, or its first letter cut) with its padding — and, but for the
  /// first, the hairline before it — and the strip its box's edge. [glyphs]
  /// where its pills show glyphs for their words ([PillItem.icon]).
  ///
  /// 🗣️tool-settings-segments-overlap-at-the-narrowest-Q1 (유저 2026-11-17):
  /// 「도구 설정이 든 레일은 설정 칸이 서는 폭보다 좁아지지 않게 한다」 — the
  /// width the tool settings' least width reads its control column by. And
  /// Q2 (11-18): 「단추마다 첫 글자는 보이는 폭」. ↩️It was every word whole,
  /// which took the rail to 536 in French for one long answer.
  ///
  /// ⚠️It reads what [build] lays out, as [naturalWidthIn] does, and
  /// `test/ui/widgets/a_strip_measures_as_it_lays_out_test.dart` holds the
  /// two together in every language.
  static double evenWidthIn(
    BuildContext context,
    List<String> labels, {
    bool glyphs = false,
  }) {
    final theme = Theme.of(context);
    final words = TextMeasure(
      context,
      DefaultTextStyle.of(context).style.merge(Pill._wordStyleOf(theme)),
    );
    var share = 0.0;
    for (final (index, label) in labels.indexed) {
      final face = glyphs ? _glyphSize : words.readableWidthOf(label);
      final before = index == 0 ? 0.0 : Pill._hairlineOf(theme).width;
      share = math.max(share, face + _sharePadding.horizontal + before);
    }
    final edge = FieldSlider.frameOf(FieldSlider.defaultHeight, enabled: true)
        .edge
        .dimensions
        .horizontal;
    return edge + labels.length * share;
  }

  /// The outline an across or down strip stands in.
  static RoundedSuperellipseBorder _outlineOf(ThemeData theme) =>
      AppShapes.container(
        AppShapes.wellRadius,
        side: BorderSide(color: theme.dividerColor),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pills = [
      for (var i = 0; i < items.length; i += 1) _pill(items[i], first: i == 0),
    ];
    // A settings row's strip wears the box's face — the ground and the
    // hairline a bar and a number box stand in, dimmed as a dead bar's is
    // when no answer takes a press — so the grid's controls read as one
    // kind of box.
    final frame = _even
        ? FieldSlider.frameOf(
            FieldSlider.defaultHeight,
            enabled: items.any((item) => item.onTap != null),
          )
        : null;
    final edge = frame?.edge ?? _outlineOf(theme);
    // Each pill's hover and choice are its share of the strip's inside
    // ([FaceInkWell.share]): nothing is clipped to the strip's corners.
    final strip = SharedFace(
      edge: edge,
      fill: frame?.color,
      child: Padding(
        padding: edge.dimensions,
        // Down, each pill is one line tall at the strip's full width.
        child: _even
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (final pill in pills) Expanded(child: pill)],
              )
            : axis == Axis.horizontal
            ? OwnWidthRow(rest: RestOfTheRow.everyones, children: pills)
            : Column(mainAxisSize: MainAxisSize.min, children: pills),
      ),
    );
    return _even
        ? SizedBox(height: FieldSlider.defaultHeight, child: strip)
        : strip;
  }

  Widget _pill(PillItem item, {required bool first}) {
    final Widget pill = Pill(
      key: ValueKey<String>(item.keyValue),
      label: item.label,
      otherLabel: item.otherLabel,
      selected: item.selected,
      onTap: item.onTap,
      leadingHairline: !first,
      axis: axis,
      tone: item.tone,
      icon: item.icon,
      fills: _even,
      leading: item.leading,
    );
    final tooltip = item.tooltip ?? (item.icon == null ? null : item.label);
    return tooltip == null ? pill : AppTooltip(message: tooltip, child: pill);
  }
}

/// One drawn segment of a [PillStrip] — the widget a test reaches through
/// the item's key to read `selected`, `label` and `onTap`.
class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.leadingHairline,
    this.axis = Axis.horizontal,
    this.otherLabel,
    this.tone,
    this.icon,
    this.fills = false,
    this.leading,
  });

  /// [PillItem.leading].
  final Widget? leading;

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  /// Shown in place of [label] ([PillItem.icon]).
  final IconData? icon;

  /// Whether the pill is a share of its strip rather than as wide as its
  /// word ([PillStrip.even]) — its word then sits in the middle of it.
  final bool fills;

  /// The tint of the pill while it is chosen ([PillItem.tone]); null is the
  /// app's accent.
  final Color? tone;

  /// Every segment but the first draws the hairline that separates it
  /// from the one before — on its left across, on its top down.
  final bool leadingHairline;
  final Axis axis;

  /// The word of the pill's other state, held invisible under [label]: the
  /// pill keeps ONE width whichever word it says, so a press that flips it
  /// does not pull its edge out from under the pointer and the next press
  /// lands where this one did (「자리는 항상 예약하고 내용만 바꾼다」).
  final String? otherLabel;

  /// The line between a pill and the one before it.
  static BorderSide _hairlineOf(ThemeData theme) =>
      BorderSide(color: theme.dividerColor);

  /// The style a pill sets its word in.
  static TextStyle? _wordStyleOf(ThemeData theme) => theme.textTheme.labelSmall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = tone ?? theme.colorScheme.primary;
    final hairline = _hairlineOf(theme);
    return ControlPressClaim(
      onPressed: onTap,
      child: FaceInkWell.share(
        fill: selected ? accent.withValues(alpha: 0.14) : null,
        onTap: silentPress(onTap),
        // 🚨A PILL'S WORD IS PAINTED IN ITS PILL ALONE (board
        // tool-settings-segments-overlap-at-the-narrowest, 2026-11-17): a
        // word of one letter — 「1」 · 「2」 · 「3」 — cannot be cut, so in a
        // pill narrower than it no line ran over and nothing clipped it,
        // and it was painted past its pill: at the tool settings' least
        // width the brush's edge strip had none, and its letters stood on
        // one another and past the strip.
        child: ClipRect(
          child: Container(
            padding: fills ? _sharePadding : _pillPadding,
            decoration: BoxDecoration(
              border: !leadingHairline
                  ? null
                  : axis == Axis.horizontal
                  ? Border(left: hairline)
                  : Border(top: hairline),
            ),
            // Down, a pill takes the whole width the strip is given and
            // sets its word in the middle, as it sits in a pill only as wide
            // as its word — one alignment does both; and so does a pill
            // that is a share of an even strip, or of a strip it fills
            // ([OwnWidthRow]). 🚨One line tall all the same (`heightFactor`):
            // a strip in a tall room — a header graph's tools — stood as
            // tall as the room and laid its buttons over the graph's keys.
            child: Align(heightFactor: 1, child: _face(theme, accent)),
          ),
        ),
      ),
    );
  }

  /// What the pill shows: its glyph, or its word — with its other word held
  /// under it for the width, and its [leading] mark before it.
  Widget _face(ThemeData theme, Color accent) {
    // A selected pill reads selected even when it takes no tap —
    // 「커스텀」 is a state the delta puts the row in, not a button.
    Color inkFor({bool shown = true}) => !shown
        ? Colors.transparent
        : selected
        ? accent
        : onTap == null
        ? theme.disabledColor
        : theme.colorScheme.onSurface;
    Text word(String text, {bool shown = true}) => EllipsisText(
      text,
      maxLines: 1,
      style: _wordStyleOf(theme)?.copyWith(color: inkFor(shown: shown)),
    );
    final other = otherLabel;
    final glyph = icon;
    if (glyph != null) {
      return Semantics(
        label: label,
        child: Icon(glyph, size: _glyphSize, color: inkFor()),
      );
    }
    final words = other == null
        ? word(label)
        : Stack(
            alignment: Alignment.center,
            children: [
              // Held for its width only: set in no colour and never read
              // out. ⛔Not an `Opacity` or a `Visibility`: the one is a
              // compositing boundary a panel cannot bake across, the other
              // takes the slot away.
              ExcludeSemantics(child: word(other, shown: false)),
              word(label),
            ],
          );
    final mark = leading;
    return mark == null
        ? words
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              mark,
              const SizedBox(width: _leadingGap),
              // The word gives width up, as a pill's word alone does
              // ([OwnWidthRow]); the mark keeps its own.
              Flexible(child: words),
            ],
          );
  }
}

/// 🚨A YES/NO IS ONE PILL (유저 2026-09-25: 「SE 빈칸 이런 불리언값 있잖아.
/// 이런거 누르면 강조색/칠함, 다시누르면 일반색/비움 이렇게 텍스트도
/// 바뀌게하면 알기쉬울거같은데. 공용ui로서 해도 될듯?」): lit with its ON
/// word while on, plain with its OFF word while off, so the word says the
/// state as plainly as the colour does. It is a strip of one, so it wears
/// the grouped choices' outline.
///
/// ⚠️Where it stands and where the ring ([BooleanDot]) stands — every
/// other yes/no row, by the user's 2026-09-23 「진짜 불리언값 모든곳에
/// 적용」 — is board decision `pill-group-booleans-Q1`.
class TogglePill extends StatelessWidget {
  const TogglePill({
    super.key,
    required this.keyValue,
    required this.on,
    required this.words,
    required this.onChanged,
  });

  /// The pill is keyed `ValueKey<String>(keyValue)`, as a strip's pill is.
  final String keyValue;
  final bool on;

  /// What the pill says in each state.
  final ({String on, String off}) words;

  /// Null = refused: the pill keeps its place and its word, and loses its
  /// tap.
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    return PillStrip(
      items: [
        PillItem(
          keyValue: keyValue,
          label: on ? words.on : words.off,
          otherLabel: on ? words.off : words.on,
          selected: on,
          onTap: onChanged == null ? null : () => onChanged(!on),
        ),
      ],
    );
  }
}
