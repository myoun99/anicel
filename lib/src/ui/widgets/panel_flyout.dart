import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderMetaData;

import '../input/held_press.dart';
import '../input/hit_path.dart';
import '../shortcuts/editor_shortcut_bindings.dart';
import '../shortcuts/editor_shortcut_scope.dart';
import '../text/text_measure.dart';
import '../text/vertical_writing_text.dart';
import '../timeline/axis_turn.dart' show alongBox;
import '../theme/app_theme.dart';
import '../theme/disabled_ink.dart';
import '../input/control_press_claim.dart';
import 'app_icon_button.dart';
import 'boolean_dot.dart';
import 'ellipsis_text.dart';
import 'keyboard_press.dart';
import 'press_outside_closes.dart';
import 'rail_glyph_button.dart';
import 'rows_built_as_seen.dart';
import 'swatch_dot.dart';

/// One entry of a [showPanelFlyout] list.
///
/// The app's shared popup-list vocabulary (the FieldSlider of menus): every
/// toolbar menu, legend bulk flyout and split-button dropdown builds from
/// these entries so they all read alike.
sealed class PanelFlyoutEntry {
  const PanelFlyoutEntry();
}

/// Section caption. It is not chosen — and it can carry ONE command at its
/// end ([action]), for what is done to the list rather than to a row of it:
/// the ＋ of a list things are brought into (the text tool's faces, 유저
/// 2026-10-06, the drawing taken: 「글꼴 ＋」 over the list of faces).
class PanelFlyoutHeader extends PanelFlyoutEntry {
  const PanelFlyoutHeader(this.label, {this.action});

  final String label;

  /// Pressed, it closes the list and runs — as a row's own command does
  /// ([PanelFlyoutRowAction]). Top level only: a submenu draws none.
  final PanelFlyoutRowAction? action;
}

/// Thin separator between groups.
class PanelFlyoutDivider extends PanelFlyoutEntry {
  const PanelFlyoutDivider();
}

/// A row of CONTROLS rather than a command — the knobs a panel keeps out
/// of its pill (rotate, flip, the surface colours).
///
/// It is deliberately part of THIS vocabulary rather than a popover of its
/// own: R6 spent a round pulling every hand-rolled popup back into this
/// one shell, and a panel that grew its own settings surface would undo
/// that on the day it was written.
///
/// A row is never selectable, so turning a knob does not close the flyout
/// — choosing a command is what closes it, and a knob is not a choice.
class PanelFlyoutRow extends PanelFlyoutEntry {
  const PanelFlyoutRow({
    required this.keyValue,
    required this.builder,
    this.listenable,
    this.label,
    this.height = 32,
  });

  final String keyValue;

  /// Optional caption to the left of the controls, for a knob whose own
  /// glyph does not say what it is.
  final String? label;

  /// Built LAZILY and rebuilt on [listenable], which is the whole reason
  /// this is a builder and not a widget.
  ///
  /// 🚨 A flyout is an overlay route: its entries are built once, when it
  /// opens, and nothing in the host's own rebuilds reaches them. That is
  /// fine for a command — a command has no state to show — but a knob
  /// that cannot show its own state is a knob nobody can read. Rotate the
  /// view from inside the list and the accent would still sit on the
  /// button it was on when the list opened.
  final WidgetBuilder builder;

  /// What the controls in this row are ABOUT. Null for a row whose
  /// contents cannot change while the list is open.
  final Listenable? listenable;

  final double height;
}

/// Rows that change while the list is OPEN — a list edited in place: each
/// row with its own command, and at the foot a control with one command of
/// its own (what to put in, and the putting in).
///
/// 🗣️F-391 (유저 2026-10-17): 「이런 스냅 숫자 적는거 … 리스트팝오버형식으로?
/// 추가/삭제 할수있게?」 — the zoom snaps, each with its −, and the number to
/// put in under them (F-391-Q1 a, the answer recommended and built first).
///
/// ★A KIND OF ITS OWN BECAUSE A LIST IS BUILT ONCE. Its entries are laid
/// out when it opens, so a row's command there closes the list and the next
/// open shows what it did. Here [rows] is read again whenever [listenable]
/// says, so a change shows where it was made — and every command runs AT
/// ONCE and leaves the list open, for the next row and the one after.
///
/// Its rows are not chosen: a press on one does nothing, its command is all
/// it does. Top level only: a level beside the list is laid out once, at
/// the height it opened with.
class PanelFlyoutLiveRows extends PanelFlyoutEntry {
  const PanelFlyoutLiveRows({
    required this.keyValue,
    required this.listenable,
    required this.rows,
    this.foot,
  });

  final String keyValue;

  /// What the rows are a reading of.
  final Listenable listenable;

  /// The rows as they stand — read again at every change of [listenable].
  final List<PanelFlyoutItem> Function() rows;

  /// The foot as it stands — read with the rows, since whether its command
  /// can run is a reading too (a number already in the list puts in
  /// nothing).
  final PanelFlyoutLiveFoot Function()? foot;
}

/// The foot of [PanelFlyoutLiveRows]: [control] where a row's words stand,
/// and [action] where every row's command does.
class PanelFlyoutLiveFoot {
  const PanelFlyoutLiveFoot({required this.control, required this.action});

  final WidgetBuilder control;
  final PanelFlyoutRowAction action;
}

/// A small command a row can carry at its end, beside what choosing the row
/// does — the delete of one item in a list of items.
///
/// 🗣️유저 2026-10-06, of the text tool's 「선택된 텍스트」 list: 「거기서 다른
/// 텍스트 선택할수있게 리스트 고르는. 팝오버로 리스트 고를수있게하고 …
/// 그리고 옆에 삭제버튼 있고」 — and of the layout drawn from it, with a
/// delete on every row of the list: 「1 ok」. The list is this app's one
/// picker (F-230), so the button is the picker's to draw.
/// ➕A row can carry several (I-107-Q3, 유저 2026-10-18: the shortcut
/// presets' rename and duplicate beside their delete — 「a + 이름 바꾸기」,
/// 「프리셋 복제버튼도 추가」). ↩️A row carried ONE until then.
///
/// It closes the list, as choosing a row does, and runs after — and it is
/// pressed INSTEAD of the row: a press on it chooses nothing. In a list
/// that shows its change while open ([PanelFlyoutLiveRows]) it runs at once
/// and the list stays.
class PanelFlyoutRowAction {
  const PanelFlyoutRowAction({
    required this.keyValue,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.does = PanelFlyoutActionDoes.other,
    this.enabled = true,
  });

  final String keyValue;
  final IconData icon;
  final String tooltip;

  /// Runs AFTER the flyout closes — at once in [PanelFlyoutLiveRows].
  final VoidCallback onPressed;

  /// What the command does to the list — which is what colours its glyph.
  final PanelFlyoutActionDoes does;

  /// Whether it can run now. Dim where it cannot, and in its place: the
  /// last zoom snap cannot be taken away (F-391), and its − stays where
  /// every row's stands.
  final bool enabled;

  /// The glyph's colour: the two the app keeps for these two acts wherever
  /// they appear (`AppColors.addGlyph`, `AppColors.deleteGlyph` — 유저
  /// 2026-08-12: 「+버튼은 강조색이라는 공통규칙있는데, 딜리트는 지금처럼
  /// 빨간색 공통규칙두자」), and the row's own ink for any other — a reset's
  /// lit by the button itself, as every reset's is ([AppIconButton.resets]).
  Color? get glyphColor => switch (does) {
    PanelFlyoutActionDoes.adds => AppColors.addGlyph(enabled: enabled),
    PanelFlyoutActionDoes.deletes => AppColors.deleteGlyph(enabled: enabled),
    PanelFlyoutActionDoes.resets || PanelFlyoutActionDoes.other => null,
  };
}

/// What a flyout's small command does to the list it stands in: brings one
/// more into it, takes one away, puts one back as it was made, or something
/// else. One of the four — a command is never both a plus and a delete.
enum PanelFlyoutActionDoes { adds, deletes, resets, other }

/// The KNOB a command row carries at its end: the value its command runs
/// with, turned without running it.
///
/// 🗣️I-13 (유저 2026-09-11, of 2치화's cut): 「임계값 유저가 설정할수있게
/// 해당 팝오버 내에서 설정하게한다던가 하고싶은데. 버튼 안에 공간을 두개로
/// 나눠서. 뭐 임계값 슬라이더라던가 텍스트 드래그 ui라던가 재사용해서?」 —
/// the row is split in two: its name runs the command and closes the list,
/// the knob turns and does neither. The list is this app's one picker, so
/// the knob went INTO its row rather than beside the list.
class PanelFlyoutKnob {
  const PanelFlyoutKnob({
    required this.builder,
    this.listenable,
    this.width = 96,
  });

  /// Built lazily and rebuilt on [listenable] — [PanelFlyoutRow.builder]'s
  /// reason, the same one: a list is built once, when it opens, and a knob
  /// that cannot show its own turn is a knob nobody can read.
  final WidgetBuilder builder;

  /// What the knob is ABOUT.
  final Listenable? listenable;

  /// ⚠️FIXED, and the box answers for the knob: the list sizes itself by its
  /// rows' intrinsic widths, which a bar laid out through a LayoutBuilder
  /// cannot answer (the dialogs shield theirs the same way).
  final double width;
}

/// A colour row's leading dot ([PanelFlyoutItem.swatch]): its [color], or
/// — null — the dot's place kept with nothing drawn in it (a colour label's
/// 「라벨 없음」, F-665: 「버튼은 있지만 그림 없게」).
///
/// A list about a PAIR of colours has two places in every row
/// ([PanelFlyoutSwatch.pair]), each colour in its own of the two — so a row
/// of one of them stands under the rows of both.
final class PanelFlyoutSwatch {
  const PanelFlyoutSwatch(this.color) : second = null, isPair = false;
  const PanelFlyoutSwatch.pair(this.color, this.second) : isPair = true;

  final Color? color;
  final Color? second;
  final bool isPair;
}

/// A selectable command.
class PanelFlyoutItem extends PanelFlyoutEntry {
  const PanelFlyoutItem({
    required this.keyValue,
    required this.label,
    this.icon,
    this.iconFlipY = false,
    this.glyph,
    this.ink,
    this.swatch,
    this.checked,
    this.selected = false,
    this.danger = false,
    this.resets = false,
    this.enabled = true,
    this.onSelected,
    this.submenuBuilder,
    this.onSubmenuDismissed,
    this.shortcuts = const [],
    this.actions = const [],
    this.warning,
    this.knob,
    this.readout,
  }) : assert(
         (icon == null && glyph == null) || swatch == null,
         'a row has ONE leading mark: a glyph or a colour, not both',
       ),
       assert(icon == null || glyph == null, 'a row has ONE glyph');

  /// The value this row's command runs with, turned at the row's end
  /// ([PanelFlyoutKnob]) — on every level ([_rowFace]): a knob runs nothing,
  /// so it closes no route, where [actions] close the list.
  ///
  /// ↩️Top-level rows only until 🗣️I-188-Q5 (유저 2026-12-03: 「셋 다
  /// 넣는다」) put the colour edit list one level down.
  final PanelFlyoutKnob? knob;

  /// The value the row's command opens on, READ at the row's end — read
  /// only: a press on it is a press on the row, which runs the command.
  /// A [knob] is turned in place and runs nothing; this is only read.
  ///
  /// 🗣️F-633-Q1 (유저 2026-12-01, of the cut button's end line): 「보인다 —
  /// 줄 끝에 읽기 전용 숫자」 · 「표시방식은 지금대로 초+코마 표시버튼의
  /// 상태를 따름. 아무튼 읽기전용」 — the list's one place for it, not the
  /// end line row's own (관제 12-01: 「공용 위젯에 넣는다」).
  final String? readout;

  /// What a person should know before choosing this row, written under its
  /// name in the warning colour — the row is as tall as the sentence needs.
  ///
  /// 🗣️유저 2026-10-06, of a font its maker does not let ride in a project:
  /// 「글꼴 고를때든 도구 설정에서 해당 글꼴에 이 글꼴은 편집하는 문서에
  /// 넣도록 허용되지않아서 다른 기기에서 열면 바뀐다 이런식으로 적어두자」 —
  /// written AT the row it is about, where the choice is made.
  ///
  /// ⚠️A warning, and only one: 「UI 에 설명 문구 금지 — 경고는 예외」. What
  /// a row does is its name's to say. Top-level rows only.
  final String? warning;

  /// The small commands at the row's end, in this order
  /// ([PanelFlyoutRowAction]) — on every level ([_rowFace]). Pressed one
  /// level down, it closes the top list's route, as a row picked there does.
  ///
  /// ↩️Top-level rows only until 🗣️I-224-Q1 (유저 2026-12-16: 「리스트안
  /// 리스트식으로 ae처럼」) put the Fx list's device plugins, each with its
  /// delete, one level down.
  final List<PanelFlyoutRowAction> actions;

  /// Widget key string — menu items that replaced toolbar buttons reuse the
  /// retired button's key string so tests only gain a menu-open tap.
  final String keyValue;

  final String label;
  final IconData? icon;

  /// Mirrors [icon] vertically.
  ///
  /// For the ONE case the rail already solved this way: an attach arrow
  /// points down-right natively, and the above-placement one is that same
  /// glyph flipped ([LayerAttachArrowCell]). A separate up-arrow glyph would
  /// be a second vocabulary for a distinction the rail makes by flipping.
  final bool iconFlipY;

  /// A glyph the icon font does not draw as it stands — the fill's bucket
  /// pouring left (F-645, `FillGlyphIcon`) — inked as [icon] is: the row's
  /// [IconTheme] carries [_inkFor]'s ink and the glyph's size.
  final Widget? glyph;

  /// The colour of [icon] or [glyph] where it is the row's own — the block
  /// marker's, the colour its caret picked (I-186) — on the pill that draws
  /// the row as its button and in a menu that lists it alike. A dark row
  /// greys it as its peers ([_inkFor]).
  ///
  /// 🗣️I-186 (유저 2026-12-08, on the latest code): 「블록 우클릭시 있는
  /// 블록마커버튼의 아이콘 색이 없는데 이건 어쩔수없는 한계인지? 프레임알약의
  /// 마커랑 통일한거맞나? 정해진 색 보이도록」 — ↩️the colour rode beside the
  /// row, on the pill's button alone, and a press menu listing the same row
  /// drew the glyph as its peers.
  final Color? ink;

  /// A filled circle in the leading slot, in ITS OWN colour — for rows whose
  /// subject IS a colour (the layer mark picker).
  ///
  /// It cannot be expressed as [icon]: a glyph is inked by [_inkFor], which
  /// is how a flyout says enabled / destructive / current, and a swatch that
  /// obeyed that would stop being the colour it is naming. So the leading
  /// slot takes either a glyph the list may tint or a colour it may not.
  final PanelFlyoutSwatch? swatch;

  /// A SECOND level, anchored to this row and opened by hovering it.
  ///
  /// 🚨★★★유저 설계(I-4): 「위에서부터 콘티,레이아웃,러프원화,원화,동화,시아게
  /// 가 있고, 거기 **호버하면 추가로 앵커팝오버로 수정라벨이 뜨도록**. 즉 축으로
  /// 서 2가지가 존재하도록」 — the second axis exists so that it is NOT all on
  /// screen at once. Flattening the two into one list defeats the reason
  /// there are two.
  ///
  /// ⚠️A row that has one takes no tap of its own: choosing happens in the
  /// child — unless it has a press of its own as well ([splits]). Built
  /// lazily, like the top-level list.
  final List<PanelFlyoutEntry> Function()? submenuBuilder;

  /// Whether the row is SPLIT: a press of its own ([onSelected]) and a
  /// second level ([submenuBuilder]) both — a pill's button with its caret
  /// (`StrapIconButton`), listed in a menu. Its body runs the press as any
  /// row does; its ▸ end opens the level, as the caret opens the pill's.
  ///
  /// 🗣️F-670-Q1 (유저 2026-12-09): 「최종적으로 우클릭에서 칸 나누자. 마커
  /// 버튼 왼쪽이 마커 찎는거고 오른쪽 누르면 리스트열려서 찍을 색 고르게?
  /// 프레임알약이랑 완전통일이란느낌」 — the block marker's row in a press
  /// menu opened its list wherever it was pressed, so the menu could pick
  /// the colour and never lay the marker.
  bool get splits => onSelected != null && submenuBuilder != null;

  /// Told when the level [submenuBuilder] opened closes with nothing chosen
  /// in it — the pointer gone to another row, or the list closed — as
  /// [showPanelFlyout] tells its `onDismissed` of the list.
  ///
  /// 🗣️I-164 (유저 2026-11-05): 「그 색 편집 앵커창 나가면 사라짐. 즉
  /// 체크해제됨」 — the colour edit list's preview ends with the list's
  /// window, and since I-188-Q5 (「셋 다 넣는다」) that window can be a level.
  final VoidCallback? onSubmenuDismissed;

  /// A toggle's state, as the app's one boolean ([BooleanDot]) whether it
  /// is on or off; null means the item is not a toggle.
  ///
  /// ⛔A TOGGLE, not a selection. Which of several things is CURRENT is
  /// [selected] — see there for why the two may not share a glyph.
  final bool? checked;

  /// This row is the one currently in force — the open panel in an overflow
  /// list, the bound gesture in a picker.
  ///
  /// ★It reads as COLOUR and nothing else, and it may not grow the row.
  /// 유저 (R11-①): 「어차피 선택하면 ui적으로 색 바뀌니까 그거로 충분해」 —
  /// the standing rule that selection is never a check glyph, because a mark
  /// that appears on selection changes the row's width and makes the list
  /// twitch as you move through it.
  final bool selected;

  /// Destructive styling (delete commands).
  final bool danger;

  /// The row puts something back to its default — lit in the accent while
  /// [enabled] ([resetWearsAccent], I-176), so it is [enabled] only where
  /// choosing it would change something (F-583).
  final bool resets;

  final bool enabled;

  /// Runs AFTER the flyout closes.
  final VoidCallback? onSelected;

  /// The registry actions this row presses. Their LIVE keys sit at the
  /// row's right end, dim and right-aligned — 「저장 Ctrl+S」.
  ///
  /// 🗣️유저 2026-09-13 (I-19-menu-keys, 1번): 「중간에 점 두는게아니라
  /// 저장 Ctrl+S 이런식으로. 단축키 텍스트는 흐린색. 단축키 텍스트
  /// 오른쪽정렬」. The same keys a button shows in its tooltip, spelled
  /// by the same function ([shortcutKeys]).
  final List<String> shortcuts;
}

/// One [PanelFlyoutItem] per value, keyed `'$keyPrefix${value.name}'` —
/// the enum spelling of [PanelFlyoutValueChoices.asFlyoutValueChoices],
/// whose key is the value's own name — wearing [iconOf]'s glyph where a
/// value has a face.
///
/// An extension on the values because they ARE the subject:
/// `BrushBlendMode.values.asFlyoutChoices(…)` reads as what it builds.
extension PanelFlyoutChoices<T extends Enum> on Iterable<T> {
  List<PanelFlyoutEntry> asFlyoutChoices({
    required T current,
    required String keyPrefix,
    required String Function(T value) labelOf,
    required ValueChanged<T> onPicked,
    IconData Function(T value)? iconOf,
  }) => asFlyoutValueChoices(
    current: current,
    choiceOf: (value) => PanelFlyoutChoice(
      key: '$keyPrefix${value.name}',
      label: labelOf(value),
      icon: iconOf?.call(value),
    ),
    onPicked: onPicked,
  );
}

/// ONE row for a way of looking that is one of two: it reads the other
/// way, and a press turns to it — keyed [keyValue] whichever it reads.
///
/// 🗣️F-691 (유저 2026-12-10): 「팔레트패널이면 작게/카드 이런 전환, 이거
/// 버튼 두개로 할 이유가 없잖아. 버튼 하나로 하고 누를때마다 바뀌게하고 이름
/// 바뀌게하면 되잖아. 다른곳도 확인해서 적용」 — ↩️two rows, the way in force
/// ticked. It reads where a press goes, as the timeline's ⇄ X-sheet button
/// reads 「X시트로 보기」 on the timeline (`TimelineOrientationToggle`): a
/// row that read the way in force would say one thing and do the other.
///
/// Of two, as the record says: with more, a row could name where a press
/// goes and not what else there is — the colour panel's four views
/// (F-684-Q1) are a list (F-691-Q1).
extension PanelFlyoutSwitch<T> on (T, T) {
  /// [faceOf] is what a way reads as: its words, and its glyph if it has
  /// one.
  PanelFlyoutItem asFlyoutSwitch({
    required String keyValue,
    required T now,
    required ({String label, IconData? icon}) Function(T way) faceOf,
    required ValueChanged<T> onSwitched,
    bool enabled = true,
  }) {
    final other = now == $1 ? $2 : $1;
    final face = faceOf(other);
    return PanelFlyoutItem(
      keyValue: keyValue,
      label: face.label,
      icon: face.icon,
      enabled: enabled,
      onSelected: () => onSwitched(other),
    );
  }
}

/// How a picker shows one value: the key its row is found by, the words it
/// reads, and the glyph it wears when it has one.
class PanelFlyoutChoice {
  const PanelFlyoutChoice({
    required this.key,
    required this.label,
    this.icon,
    this.shortcuts = const [],
    this.enabled = true,
    this.warning,
  });

  final String key;
  final String label;
  final IconData? icon;

  /// The actions picking this value is ([PanelFlyoutItem.shortcuts]) — a
  /// value that is a row of the shortcut list prints that row's key.
  final List<String> shortcuts;

  /// False keeps the value's row in the list, off ([PanelFlyoutItem.enabled])
  /// — an export codec this build cannot write.
  final bool enabled;

  /// [PanelFlyoutItem.warning]: what to know before picking it — why an
  /// export codec cannot be written here.
  final String? warning;
}

/// One [PanelFlyoutItem] per value, the one equal to [current] marked as
/// current (none, when [current] is not among them), and a pick reported
/// through [onPicked].
///
/// ★THE VALUE PICKER, WRITTEN ONCE. Six lists spelled this loop out — the
/// brush's tip rotation and dual blend, the strip's blend, the onion skin's
/// step and colour mode, a row's blend — and the clone ratchet named the
/// pair that made the count rise. What differs between them is the label and
/// what a pick writes, which is exactly what the parameters are.
///
/// Any value, not only an enum's (F-230, 유저 2026-09-29: 「선택하는 ui가
/// 구식 ui 쓰는곳있는데 … 공용화된 ui 통일적용. 다른곳도 확인해서」): an audio
/// device's name, a cut, an instruction definition are picked from the same
/// list — [choiceOf] names each one's key and words, and its glyph if any.
///
/// 🚨CURRENT IS [PanelFlyoutItem.selected], NEVER [PanelFlyoutItem.checked].
/// All six copies said `checked`, which drew a check glyph on the current
/// row — the mark 「선택 표시는 색상만」 forbids and the one that widens
/// the row it lands on. `checked` is a toggle's field; none of these is one.
extension PanelFlyoutValueChoices<T> on Iterable<T> {
  List<PanelFlyoutEntry> asFlyoutValueChoices({
    required T? current,
    required PanelFlyoutChoice Function(T value) choiceOf,
    required ValueChanged<T> onPicked,
  }) => [
    for (final value in this)
      if (choiceOf(value) case final choice)
        PanelFlyoutItem(
          keyValue: choice.key,
          label: choice.label,
          icon: choice.icon,
          shortcuts: choice.shortcuts,
          selected: value == current,
          enabled: choice.enabled,
          warning: choice.warning,
          onSelected: () => onPicked(value),
        ),
  ];
}

/// Every row among [entries] as the menu would show them right now — a
/// second level's rows after the row that opens it.
Iterable<PanelFlyoutItem> flyoutRowsOf(List<PanelFlyoutEntry> entries) sync* {
  for (final entry in entries.whereType<PanelFlyoutItem>()) {
    yield entry;
    if (entry.submenuBuilder case final under?) {
      yield* flyoutRowsOf(under());
    }
  }
}

/// Presses the row of [rows] that IS [actionId] — the one that names it
/// ([PanelFlyoutItem.shortcuts]) — where the menu would let it be pressed.
///
/// 🗣️I-40 (유저 2026-09-18): 「버튼 전수감사해서 숏컷리스트에 등록 … 뭐든
/// 모든 버튼」. ★A KEY AND ITS MENU ROW ARE ONE PRESS: the rows are built the
/// way the menu builds them and the key runs the row's own `onSelected` — so
/// a row that is dim does nothing by key either, and a row given its
/// action's name is reachable by key with nothing more written. ⛔Not a
/// second call to what the row calls: 저장 had one in the shell, and two
/// roads to one verb are what drift apart.
void pressFlyoutRow(Iterable<PanelFlyoutItem> rows, String actionId) {
  final row = rows
      .where((row) => row.shortcuts.contains(actionId))
      .firstOrNull;
  if (row != null && row.enabled) {
    row.onSelected?.call();
  }
}

/// [row] as a BUTTON — one press, one gate, one name, one glyph and one key
/// for the button and the row a menu lists, as a timeline pill's button and
/// its press menu row are (`PillButton`, 🗣️I-188). A row that draws its own
/// glyph wears it, an icon otherwise; [keyValue] is the button's where it is
/// not the row's.
///
/// A row that runs as it is pressed runs so, and a row with a knob opens a
/// window of that one row — its name runs it, its bar at its end — whose
/// going unchosen is [onWindowClosed]'s (🗣️I-191, 유저 2026-12-03: 「버튼
/// 쭉 나열하되, 추가 조작이 필요한항목만 눌러서 추가 팝오버 띄우도록」).
/// A row that runs nothing and has a second level opens it, under the
/// button.
///
/// [accent] colours the glyph as an add (「＋가 있는 모든 곳, 공통적으로」);
/// the row a menu lists never wears it — there a leading glyph is one of the
/// menu's peers (`add_glyph_accent_test`).
Widget flyoutRowButton(
  PanelFlyoutItem row, {
  String? keyValue,
  AppIconButtonSize size = AppIconButtonSize.bar,
  bool accent = false,
  VoidCallback? onWindowClosed,
}) => Builder(
  builder: (button) => AppIconButton(
    keyValue: keyValue ?? row.keyValue,
    shortcuts: row.shortcuts,
    tooltip: row.label,
    size: size,
    icon:
        row.glyph ??
        Icon(
          row.icon,
          color: accent ? AppColors.addGlyph(enabled: row.enabled) : null,
        ),
    onPressed: switch ((row.enabled, row.knob, row.submenuBuilder)) {
      (false, _, _) => null,
      (true, null, final list?) when row.onSelected == null =>
        () => showPanelFlyout(
          button,
          entries: list(),
          onDismissed: row.onSubmenuDismissed,
        ),
      (true, null, _) => row.onSelected,
      (true, _, _) => () => showPanelFlyout(
        button,
        entries: [row],
        onDismissed: onWindowClosed,
      ),
    },
  ),
);

/// Shows the shared flyout anchored under [anchorContext]'s widget and runs
/// the picked item's [PanelFlyoutItem.onSelected] after the menu closes.
///
/// [anchorRect] narrows the anchor to a rect INSIDE that widget, in its
/// local coordinates. PAINTED affordances (the timeline's run-edge property
/// tags) have no box of their own to anchor on, and this keeps them on the
/// one shared popup shell instead of growing a surface-local copy.
///
/// When the space below the anchor can't fit the list, the flyout opens
/// UPWARD instead (its bottom hugging the anchor's top) — a button's list
/// keeps its order (UI-R6 #1, 유저 2026-07-16: 순서 바뀌면 헷갈림);
/// Material's default merely clamped the menu, which read as the list
/// growing bottom-up. A press menu turns over instead ([showPressMenu]).
Future<void> showPanelFlyout(
  BuildContext anchorContext, {
  required List<PanelFlyoutEntry> entries,
  Rect? anchorRect,
  // Told when the list closes with nothing chosen — no row, no row-end
  // command.
  VoidCallback? onDismissed,
}) async {
  final chose = await _showFlyout(
    anchorContext,
    entries: entries,
    anchorRect: anchorRect,
  );
  if (chose == false) {
    onDismissed?.call();
  }
}

/// THE PRESS MENU (🗣️I-188): the shared flyout opened at the hand — where
/// the press [held] came down, in [context]'s box — rather than under a
/// button.
///
/// 🗣️I-188-Q6 (유저 2026-12-03, 「뒤집는걸로 하자」): opened UPWARD it turns
/// over — its groups and the rows in each, the whole list — so its first
/// rows, the shared pill's, stand by the hand whichever way it opens. Its
/// order was by how near the hand a row should be (Q2: 「공용알약쪽을
/// 위로」, the buttons used most), and kept as drawn an upward list put
/// them furthest; turned over, the DISTANCE from the hand stays the same.
/// The keys walk the rows as they stand. ⛔Not a button's list: it opens
/// under its button, and keeps its order (UI-R6 #1).
///
/// 🗣️I-188 ② (유저 2026-12-03): 「꾹누른채로 띄우면 호버할때 버튼들
/// 호버되고, 떼면 뗀 자리가 버튼이면 바로 버튼발동」 — the press goes on
/// ([HeldPress]): moved, it lights the row under it as a hover does;
/// let go on a row, it is a click there — the click's own code, the row's
/// press and its gate; let go anywhere else, the list stays up, and is
/// answered as any list is. ⛔No distance and no time decide it: only where
/// the hand comes up. So no row is under the hand as it opens — the list
/// stands beside the press ([_besideTheHand]), never over it.
///
/// 🗣️I-188 (유저 2026-12-03, Q7 「모든 우클릭 메뉴에 같은 규칙으로」):
/// [onClosed] runs when the list is done — a row chosen or none, the row's
/// work over (its window too, when it opens one). What it lets go is the
/// opener's to say; this list only says when.
Future<void> showPressMenu(
  BuildContext context, {
  required List<PanelFlyoutEntry> entries,
  required HeldPress held,
  VoidCallback? onClosed,
}) async {
  // Where the list is opened from — what is done once nothing stands over
  // it again.
  final openedOn = onClosed == null ? null : ModalRoute.of(context);
  final chose = await _showFlyout(
    context,
    entries: entries,
    anchorRect: held.at & Size.zero,
    hand: held,
  );
  if (chose != null && onClosed != null) {
    _onceNothingStandsOver(openedOn, onClosed);
  }
}

/// Test seam: how many shared flyouts hold the notifiers their rows hear —
/// one from its showing till its last row is gone after it closed
/// ([_Pointing.letGoOnceTheRowsAre]).
@visibleForTesting
int get debugFlyoutsHeld => _Pointing._held;

/// The shared flyout at [anchorRect] in [anchorContext]'s box, followed by
/// [hand] where a press opened it — answering, once its row's press has
/// run, whether a row was chosen: null where the list did not open.
Future<bool?> _showFlyout(
  BuildContext anchorContext, {
  required List<PanelFlyoutEntry> entries,
  Rect? anchorRect,
  HeldPress? hand,
}) async {
  // A list with nothing in it does not open. A caller's list is built when
  // its button is pressed, and can be empty on the day the thing it lists
  // is — Material's menu asserts on one.
  if (entries.isEmpty) {
    return null;
  }
  final button = anchorContext.findRenderObject()! as RenderBox;
  // 🚨A flyout is a ROUTE, so its rows are not under the editor's
  // shortcut scope: the bindings are read where the menu was opened and
  // handed to every row, both levels.
  final bindings = EditorShortcutScope.peek(anchorContext);
  final anchor = anchorRect ?? (Offset.zero & button.size);
  final overlay =
      Navigator.of(anchorContext).overlay!.context.findRenderObject()!
          as RenderBox;
  // The entry heights are fixed (32/24/6 + the menu's 8+8 padding), so the
  // flyout's height is known before layout.
  final estimatedHeight = entries.fold(
    2 * _listPadding,
    (sum, entry) => sum + _entryHeight(entry),
  );
  final anchorTopLeft = button.localToGlobal(anchor.topLeft, ancestor: overlay);
  final anchorBottomLeft = button.localToGlobal(
    anchor.bottomLeft,
    ancestor: overlay,
  );
  final spaceBelow = overlay.size.height - anchorBottomLeft.dy;
  final openUpward =
      estimatedHeight > spaceBelow && anchorTopLeft.dy > spaceBelow;
  final menuAnchorRect = openUpward
      ? Rect.fromLTWH(
          anchorTopLeft.dx,
          anchorTopLeft.dy - estimatedHeight,
          anchor.width,
          estimatedHeight,
        )
      : Rect.fromPoints(
          anchorBottomLeft,
          button.localToGlobal(anchor.bottomRight, ancestor: overlay),
        );
  final position = RelativeRect.fromRect(
    hand == null ? menuAnchorRect : _besideTheHand(menuAnchorRect, overlay),
    Offset.zero & overlay.size,
  );
  final shown = hand != null && openUpward
      ? entries.reversed.toList()
      : entries;
  // The row the held press is over, lit as a hover lights it, and the one a
  // mouse hovers — a row both are over is lit once, by the hover.
  final pointing = _Pointing();

  // 🚨★★★THE SUBMENU IS AN OVERLAY THE HOVER MOVES, NOT A STACK OF ROUTES.
  //
  // ⛔The first attempt opened each child with `showMenu` again. A menu is a
  // ROUTE: hovering the next stage pushed another one on top instead of
  // replacing it, hovering a row with no child left the last one standing,
  // and every route positions itself from scratch so they overlapped rather
  // than sitting flush. 유저 2026-08-27: 「**전혀 갱신안되고있음.** 추가팝오버도
  // 기존 팝오버에 딱 붙어서 열리는게아니라 뭔가 **겹쳐있음**」.
  //
  // One notifier says which row is pointed at and one entry draws beside it,
  // so pointing somewhere else REPLACES the child and pointing at a plain
  // row clears it — which is the behaviour a submenu has everywhere.
  //
  // ★THE OPEN LEVELS ARE A LIST, one per depth — a child's row may open a
  // child of its own (the cut button's 색 라벨: the cut menu, then the
  // stages, then a stage's corrections — 유저 2026-09-26, the label list 「그대로
  // 사용」). Pointing at a row keeps the levels above it and replaces
  // everything below, which is the one-level rule above said for any depth.
  final open = ValueNotifier<List<_OpenSubmenu>>(const []);
  final overlayState = Navigator.of(anchorContext).overlay!;
  PanelFlyoutItem? pickedInSubmenu;
  // The command at a row's end that was pressed, if one was: it closed the
  // list with no row chosen, and runs in the chosen row's place.
  PanelFlyoutRowAction? pressedAction;
  void pressAction(PanelFlyoutRowAction action) {
    pressedAction = action;
    unawaited(Navigator.of(anchorContext).maybePop());
  }

  // The one of those pressed one level down or deeper, if it was.
  PanelFlyoutRowAction? pressedInSubmenu;

  // A level gone with nothing chosen in it — no row, no row-end command, as
  // the list's own close is told ([showPanelFlyout]) — tells its row
  // ([PanelFlyoutItem.onSubmenuDismissed]) — by its row, so the same row
  // pointed at again is the level still up.
  var shownLevels = const <_OpenSubmenu>[];
  void tellTheLevelsGone() {
    final owners = {for (final level in open.value) level.owner};
    if (pickedInSubmenu == null && pressedInSubmenu == null) {
      for (final level in shownLevels) {
        if (!owners.contains(level.owner)) {
          level.onDismissed?.call();
        }
      }
    }
    shownLevels = open.value;
  }

  open.addListener(tellTheLevelsGone);

  final submenuEntry = OverlayEntry(
    builder: (context) => ValueListenableBuilder<List<_OpenSubmenu>>(
      valueListenable: open,
      builder: (context, levels, _) => levels.isEmpty
          ? const SizedBox.shrink()
          : Stack(
              children: [
                for (var index = 0; index < levels.length; index += 1)
                  _SubmenuLayer(
                    request: levels[index],
                    depth: index + 1,
                    open: open,
                    pointing: pointing,
                    bindings: bindings,
                    onPicked: (item) {
                      pickedInSubmenu = item;
                      open.value = const [];
                      // The parent list goes with it: the level you
                      // answered is not a level you want to be left
                      // staring at.
                      unawaited(Navigator.of(anchorContext).maybePop());
                    },
                    // A row's command one level down closes the list as a
                    // pick there does — its levels with it, answered — and
                    // runs in the chosen row's place.
                    onAction: (action) {
                      pressedInSubmenu = action;
                      pressAction(action);
                    },
                  ),
              ],
            ),
    ),
  );

  PopupMenuItem<PanelFlyoutItem> commandRow(PanelFlyoutItem entry) =>
      _commandRow(entry, (
        open: open,
        pointing: pointing,
        bindings: bindings,
        onAction: pressAction,
      ));
  // What of the list the window shows at once, at the most: Material lays
  // its menu this far inside the overlay.
  final listWindow =
      overlay.size.height -
      2 * _SubmenuLayer._screenMargin -
      MediaQuery.paddingOf(anchorContext).vertical;

  final menuFuture = showMenu<PanelFlyoutItem>(
    context: anchorContext,
    position: position,
    // Instant open/close (R4 #2): the whole list appears in one frame.
    popUpAnimationStyle: instantMenuAnimation,
    constraints: _MenuWidth.rows,
    items: [
      // F-712: the list closes on a press outside it the moment the press
      // comes down — a drag as much as a click.
      const _PressOutsideEntry(),
      for (final (:run, :above) in _runsOf(shown))
        switch (run.first) {
          PanelFlyoutHeader(:final label, :final action) =>
            PopupMenuItem<PanelFlyoutItem>(
              // By its command's key, where it carries one: the seat a test
              // — and a person — finds the ＋ in.
              key: action == null
                  ? null
                  : ValueKey<String>('${action.keyValue}-header'),
              enabled: false,
              height: _headerHeight,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 10,
                        color: AppColors.textDim,
                      ),
                    ),
                  ),
                  if (action != null)
                    // A header is no command, so its row is disabled — and a
                    // disabled row dims what it holds, which a button that
                    // IS live must not be ([_ControlsAtFullStrength]).
                    _ControlsAtFullStrength(
                      child: _actionButton(action, onAction: pressAction),
                    ),
                ],
              ),
            ),
          PanelFlyoutDivider() =>
            const PopupMenuDivider(height: 6)
                as PopupMenuEntry<PanelFlyoutItem>,
          // `enabled: false` is what keeps a knob from doubling as a
          // command: the row itself takes no tap and never closes the
          // list. The CHILD still gets the pointer — a disabled
          // PopupMenuItem only drops its own handler, and its
          // GestureDetector hit-tests children before itself.
          final PanelFlyoutRow entry =>
            PopupMenuItem<PanelFlyoutItem>(
              key: ValueKey<String>(entry.keyValue),
              enabled: false,
              height: entry.height,
              child: _knobsBody(entry),
            ),
          // Disabled for the reason a knob row is: the rows take no tap and
          // never close the list — their commands do the work, at once.
          PanelFlyoutLiveRows(
            :final keyValue,
            :final listenable,
            :final rows,
            :final foot,
          ) =>
            PopupMenuItem<PanelFlyoutItem>(
              key: ValueKey<String>(keyValue),
              enabled: false,
              height: flyoutRowHeight,
              padding: EdgeInsets.zero,
              child: _ControlsAtFullStrength(
                child: ListenableBuilder(
                  listenable: listenable,
                  builder: (context, _) => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final row in rows())
                        _HoverReporter(
                          // By the row's own key: a row taken away takes its
                          // state with it, not its neighbour's.
                          key: ValueKey<String>(row.keyValue),
                          entry: row,
                          open: open,
                          pointing: pointing,
                          depth: 0,
                          child: flyoutRowSurface(
                            _itemBody(
                              row,
                              bindings: bindings,
                              onAction: _runAtOnce,
                            ),
                          ),
                        ),
                      if (foot?.call() case final shown?)
                        flyoutRowSurface(
                          Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: shown.control(context),
                                ),
                              ),
                              const SizedBox(width: 8),
                              _actionButton(
                                shown.action,
                                onAction: _runAtOnce,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          // A run of command rows is built where it shows; one with a
          // warning is as tall as its sentence, and stands alone.
          final PanelFlyoutItem item when item.warning != null => commandRow(
            item,
          ),
          PanelFlyoutItem() => _RunOfRows(
            [
              for (final entry in run) entry as PanelFlyoutItem,
            ],
            above: above,
            whole: estimatedHeight,
            window: listWindow,
            bindings: bindings,
            rowOf: commandRow,
          ),
        },
    ],
  );

  // ⚠️INSERTED AFTER THE MENU IS UP, and that ordering is the whole reason
  // this is not one line. An overlay entry goes ABOVE the entries that exist
  // when it is inserted — insert it before `showMenu` and the menu route
  // covers the child. One frame is enough for the route to be there.
  var closed = false;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!closed) {
      overlayState.insert(submenuEntry);
    }
  });
  if (hand != null) {
    hand.follow(
      onMove: (event) => pointing.pointAt(_rowUnder(event)),
      onLift: (lift) {
        pointing.pointAt(null);
        final row = lift == null ? null : _rowUnder(lift);
        if (lift != null && row != null) {
          // After the lift is done with: the click is a press of its own.
          scheduleMicrotask(() => _clickAt(lift, hand.down));
        }
      },
    );
  }
  final selected = await menuFuture;
  closed = true;
  hand?.letGo();
  // The levels go with the list.
  open.value = const [];
  if (submenuEntry.mounted) {
    submenuEntry.remove();
  }
  pointing.letGoOnceTheRowsAre(also: open.dispose);
  final action = pressedAction;
  // The child's pick wins: it is the more specific answer, and reaching it
  // popped the parent route with no value of its own.
  final picked = pickedInSubmenu ?? selected;
  if (action != null) {
    action.onPressed();
  } else {
    picked?.onSelected?.call();
  }
  return action != null || picked != null;
}

/// What a row of an open list tells of itself to the list: the levels open
/// beside it, where the pointer is, the keys its command answers to, and a
/// press on the row's own action.
typedef _ListOfRows = ({
  ValueNotifier<List<_OpenSubmenu>> open,
  _Pointing pointing,
  EditorShortcutBindings? bindings,
  ValueChanged<PanelFlyoutRowAction> onAction,
});

/// A command row of the top [list] as Material's menu takes it.
PopupMenuItem<PanelFlyoutItem> _commandRow(
  PanelFlyoutItem entry,
  _ListOfRows list,
) => PopupMenuItem<PanelFlyoutItem>(
  key: ValueKey<String>(entry.keyValue),
  value: entry,
  // 🚨★★★A ROW WITH A SUBMENU TAKES NO SELECTION — its tap OPENS
  // the child, exactly as hovering does.
  //
  // 유저 2026-08-27 talked themselves through both shapes: first
  // 「레이아웃 › 버튼 클릭하면 레이아웃 아가리로서 작동하도록」, then
  // 「**아니다 그러면 호버없는 터치에서 불가능하니까 하지말자.**
  // 추가팝오버 있는거 클릭하면 **그냥 호버랑 같은기능** 되도록」 —
  // a finger has no hover, so if the tap picked 소재 the child
  // would be unreachable on a tablet. 소재 lives inside the child,
  // where a finger can get to it.
  //
  // A SPLIT row ([PanelFlyoutItem.splits]) takes it on its body,
  // on the body's own ink ([_pickedOnItsOwnInk]); its ▸ end is the
  // opener ([_HoverReporter]). 🗣️F-682 (유저 2026-12-10): 「실행쪽
  // 버튼에 호버해도 상세표시쪽 버튼도 호버색 바뀌는데, 호버한
  // 버튼만 제대로 심플하게 호버색되도록」 — this item's ink lay
  // over the whole row, its ▸ end with it.
  enabled: entry.enabled && entry.submenuBuilder == null,
  height: flyoutRowHeight,
  // ⛔The row pads itself, from the INSIDE. `PopupMenuItem`'s own
  // padding would sit outside the ink, so a lit row would stop
  // short of the menu's edge — and on a submenu row, where the ink
  // is this widget's rather than Material's, the hit area would
  // stop there too (유저 2026-08-29: 「버튼이 작은거같은데」).
  padding: EdgeInsets.zero,
  // EVERY row reports where the pointer is, including the ones
  // with no child: entering a plain row is what CLOSES an open
  // submenu, which is the half that was missing.
  child: _undimmedIfSplit(
    entry,
    _HoverReporter(
      entry: entry,
      open: list.open,
      pointing: list.pointing,
      depth: 0,
      child: _warnedBelow(
        entry,
        _topRowBody(
          entry,
          _rowFace(
            entry,
            bindings: list.bindings,
            onAction: list.onAction,
          ),
        ),
      ),
    ),
  ),
);

/// What Material's menu keeps above its first row and under its last.
const double _listPadding = 8;

/// [entries] as the list lays them, each with how much of the list stands
/// above it: command rows of one height that follow one another are one run
/// ([_RunOfRows]), and every other entry stands alone.
List<({List<PanelFlyoutEntry> run, double above})> _runsOf(
  List<PanelFlyoutEntry> entries,
) {
  bool runs(PanelFlyoutEntry entry) =>
      entry is PanelFlyoutItem && entry.warning == null;
  final all = <({List<PanelFlyoutEntry> run, double above})>[];
  var above = _listPadding;
  for (final entry in entries) {
    if (runs(entry) && all.isNotEmpty && runs(all.last.run.first)) {
      all.last.run.add(entry);
    } else {
      all.add((run: [entry], above: above));
    }
    above += _entryHeight(entry);
  }
  return all;
}

/// Command rows that follow one another in the top list, built where the
/// list shows them ([RowsBuiltAsSeen]) — a list longer than the window
/// opens showing its selected row.
class _RunOfRows extends PopupMenuEntry<PanelFlyoutItem> {
  const _RunOfRows(
    this.rows, {
    required this.above,
    required this.whole,
    required this.window,
    required this.bindings,
    required this.rowOf,
  });

  final List<PanelFlyoutItem> rows;
  final double above;
  final double whole;
  final double window;
  final EditorShortcutBindings? bindings;
  final Widget Function(PanelFlyoutItem entry) rowOf;

  @override
  double get height => rows.length * flyoutRowHeight;

  @override
  bool represents(PanelFlyoutItem? value) => rows.contains(value);

  /// The rows none of the others is wider than: of those that carry the
  /// same beside their names, the one of the longest name. A row with a
  /// mark or a knob of its caller's own is asked itself.
  Iterable<int> _widest(BuildContext context) {
    final alike = <Object, List<int>>{};
    for (final (index, row) in rows.indexed) {
      final its = row.glyph != null || row.knob != null
          ? index
          : (
              row.icon != null,
              row.swatch?.isPair,
              row.readout,
              shortcutKeys(bindings, row.shortcuts),
              row.checked != null,
              row.actions.length,
              row.submenuBuilder != null,
              row.splits,
            );
      (alike[its] ??= []).add(index);
    }
    final measure = TextMeasure(
      context,
      (PopupMenuTheme.of(context).labelTextStyle?.resolve(const {}) ??
              Theme.of(context).textTheme.labelLarge)
          ?.copyWith(fontSize: _rowFontSize),
    );
    return [
      for (final its in alike.values)
        its[measure.widestOf([for (final at in its) rows[at].label])],
    ];
  }

  @override
  State<_RunOfRows> createState() => _RunOfRowsState();
}

class _RunOfRowsState extends State<_RunOfRows> {
  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    final selected = rows.indexWhere((row) => row.selected);
    return RowsBuiltAsSeen(
      count: rows.length,
      extent: flyoutRowHeight,
      above: widget.above,
      whole: widget.whole,
      window: widget.window,
      shows: selected < 0 ? null : selected,
      widest: widget._widest,
      builder: (context, index) => widget.rowOf(rows[index]),
    );
  }
}

/// [anchor] — the press, a rect no wider than a point — moved a hair off the
/// hand, on the side the list grows to: a list stands on the side of its
/// anchor away from the window's nearer edge (Material's own rule), so the
/// hand is beside it, never over a row, however tall it stands.
Rect _besideTheHand(Rect anchor, RenderBox overlay) {
  final growsLeft = anchor.left > overlay.size.width - anchor.right;
  return anchor.translate(growsLeft ? -_offTheHand : _offTheHand, 0);
}

/// How far a press menu stands off the hand.
const double _offTheHand = 2;

/// [then], once nothing a chosen row opened stands over [route], the place
/// the list was opened from — at once where it opened nothing. A row's work
/// can go on in a window of its own (a delete that asks first, ● every n's
/// count), and that work reads what the list was opened on when it is
/// answered.
void _onceNothingStandsOver(ModalRoute<Object?>? route, VoidCallback then) {
  if (route == null || !route.isActive || route.isCurrent) {
    then();
    return;
  }
  WidgetsBinding.instance.addPostFrameCallback(
    (_) => _onceNothingStandsOver(route, then),
  );
}

/// The row a press at [event] is over, at any level of the list — none
/// where it is over no row.
_PointedRow? _rowUnder(PointerEvent event) {
  for (final target in hitPathInView(event.position, event.viewId)) {
    if (target is RenderMetaData && target.metaData is _PointedRow) {
      return target.metaData as _PointedRow;
    }
  }
  return null;
}

/// A click at [lift] by the hand of [down]: the row there answers it as it
/// answers any click — its own press, its own gate.
void _clickAt(PointerEvent lift, PointerDownEvent down) {
  final binding = GestureBinding.instance;
  binding.handlePointerEvent(
    PointerDownEvent(
      pointer: down.pointer,
      kind: down.kind,
      device: down.device,
      position: lift.position,
      buttons: kPrimaryButton,
      viewId: lift.viewId,
    ),
  );
  binding.handlePointerEvent(
    PointerUpEvent(
      pointer: down.pointer,
      kind: down.kind,
      device: down.device,
      position: lift.position,
      viewId: lift.viewId,
    ),
  );
}

/// The row a held press is over and the one a mouse hovers, for the list
/// they are over ([showPressMenu]).
class _Pointing {
  _Pointing() {
    _held += 1;
  }

  /// The key of the row the held press is over.
  final held = ValueNotifier<String?>(null);

  /// The key of the row a mouse hovers.
  final hovered = ValueNotifier<String?>(null);

  void pointAt(_PointedRow? row) {
    held.value = row?.key;
    row?.point();
  }

  /// How many rows of the list stand now ([_StandsInTheList]) — each hears
  /// these, and tells them where a hover goes.
  int _rowsStanding = 0;

  /// What is let go once the list is closed and no row of it stands
  /// ([letGoOnceTheRowsAre]) — null till then.
  VoidCallback? _onceTheRowsAreGone;

  /// 🚨THE LIST'S NOTIFIERS GO WITH ITS LAST ROW, NOT WITH ITS ANSWER
  /// (a-closed-panel-menu-kills-the-debug-apps-mouse, 저장 2026-12-13): these
  /// — and [also] — are let go once the list is closed and none of its rows
  /// stands. A pick closes the list, and its rows stand till the frame after;
  /// a mouse leaving one meanwhile tells it ([MouseRegion.onExit] fires
  /// while a region stands, never as it goes). ↩️They were let go as the
  /// list answered: that write went to a notifier let go, and in a debug
  /// app it threw inside the mouse tracker's update, which then took no
  /// pointer again.
  void letGoOnceTheRowsAre({required VoidCallback also}) {
    _onceTheRowsAreGone = () {
      held.dispose();
      hovered.dispose();
      also();
      _held -= 1;
    };
    _letGoIfNoRowStands();
  }

  /// How many lists hold their notifiers ([debugFlyoutsHeld]).
  static int _held = 0;

  void _rowStands() => _rowsStanding += 1;

  void _rowGone() {
    _rowsStanding -= 1;
    _letGoIfNoRowStands();
  }

  void _letGoIfNoRowStands() {
    final letGo = _onceTheRowsAreGone;
    if (letGo != null && _rowsStanding == 0) {
      _onceTheRowsAreGone = null;
      letGo();
    }
  }
}

/// A row of a list ([_HoverReporter]), counted as standing by its
/// [pointing] for as long as it does ([_Pointing.letGoOnceTheRowsAre]).
class _StandsInTheList extends StatefulWidget {
  const _StandsInTheList({required this.pointing, required this.child});

  final _Pointing pointing;
  final Widget child;

  @override
  State<_StandsInTheList> createState() => _StandsInTheListState();
}

class _StandsInTheListState extends State<_StandsInTheList> {
  // The pointing it stands in, as it came: a row stands in one list.
  late final _Pointing _pointing;

  @override
  void initState() {
    super.initState();
    _pointing = widget.pointing.._rowStands();
  }

  @override
  void dispose() {
    _pointing._rowGone();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A row as a held press finds it under the hand ([_rowUnder]).
class _PointedRow {
  const _PointedRow({required this.key, required this.point});

  final String key;

  /// What pointing at it does — the hover's own report.
  final VoidCallback point;
}

/// 🚨★★★ONE ROW'S METRICS, AND BOTH LEVELS READ THEM.
///
/// The parent list and the submenu draw the same row, so a height typed
/// into one and not the other is a drift waiting to happen — 32 was written
/// twice already, once as `PopupMenuItem.height` and once as the overlay's
/// own constant.
///
/// ⚠️The padding lives HERE rather than on `PopupMenuItem` because the row's
/// INK has to reach the menu's edge: a row that pads itself from the outside
/// lights only the part inside the padding, which is exactly what 유저
/// 2026-08-29 reported — 「호버색이 다른 용지처럼 전면 흰색되는게 아니라
/// 작게 글자만큼만 흰 배경 생기고 버튼 취급? 인식도 그 안에서만 되」.
const double flyoutRowHeight = 32;

/// How tall one entry draws. ⛔ONE table: the route-based parent list and
/// the overlay-based submenu both lay out from it, and a submenu that
/// measured itself would drift from the list it hangs off.
double _entryHeight(PanelFlyoutEntry entry) => switch (entry) {
  PanelFlyoutHeader() => _headerHeight,
  PanelFlyoutDivider() => 6.0,
  PanelFlyoutRow(:final height) => height,
  // As many rows as stand when the list opens — and all this sum is asked
  // is whether the list opens upward.
  PanelFlyoutLiveRows(:final rows, :final foot) =>
    flyoutRowHeight * (rows().length + (foot == null ? 0 : 1)),
  // ⚠️A row with a warning is as tall as its sentence turns out to need,
  // which is not known before it is laid out: two lines of it are counted
  // here. Only the top-level list draws one, and all that list asks of
  // this sum is whether it opens upward.
  PanelFlyoutItem(:final warning) =>
    flyoutRowHeight + (warning == null ? 0 : 2 * _warningLineHeight + 6),
};

/// A caption's row — tall enough for the one small command it can carry.
const double _headerHeight = 24;

/// One line of a row's warning: 11 px letters, as every warning in the app
/// is written (`errorStyle`).
const double _warningLineHeight = 14;

/// [row] with [entry]'s warning written under it, in the row's own gutters
/// — [row] itself where there is none.
Widget _warnedBelow(PanelFlyoutItem entry, Widget row) {
  final warning = entry.warning;
  if (warning == null) {
    return row;
  }
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      row,
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _MenuWidth.warningReach),
        child: Padding(
          padding: flyoutRowPadding.copyWith(bottom: 6),
          child: Text(
            warning,
            style: TextStyle(
              fontSize: 11,
              height: _warningLineHeight / 11,
              color: AppColors.danger,
            ),
          ),
        ),
      ),
    ],
  );
}

/// A row of controls ([PanelFlyoutRow]) as either level draws it: its
/// caption, where it has one, and its controls.
Widget _knobsBody(PanelFlyoutRow entry) => Row(
  children: [
    if (entry.label case final label?) ...[
      Text(label, style: TextStyle(fontSize: 11, color: AppColors.textDim)),
      const SizedBox(width: 8),
    ],
    Flexible(
      // 🗣️THE PAGE TURNER'S LAW, as the pill keeps it for the very controls
      // a row here holds once they fold: a row too wide for the list shows
      // all of it, smaller — never one that runs off it. ⚠️Where it fits,
      // nothing is scaled. ↩️At twice the OS text size the view's row ran
      // 73px past the list (`canvas-settings-view-row-runs-over-at-2x`).
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: _liveControls(entry.builder, entry.listenable),
      ),
    ),
  ],
);

/// [builder]'s controls, rebuilt on [listenable] where there is one, and at
/// full strength in a row the list has disabled — a knobs row's, and a
/// command row's knob.
Widget _liveControls(WidgetBuilder builder, Listenable? listenable) =>
    _ControlsAtFullStrength(
      child: listenable == null
          ? Builder(builder: builder)
          : ListenableBuilder(
              listenable: listenable,
              builder: (context, _) => builder(context),
            ),
    );

/// [row] with [entry]'s knob at its end ([PanelFlyoutKnob]) — [row] itself
/// where there is none.
///
/// 🚨★★A PRESS ON THE KNOB IS THE KNOB'S (CLAUDE.md: 「컨트롤 위에서 시작한
/// 제스처는 그 컨트롤의 것이다」). The row is one tap over its whole width,
/// and a bar takes no tap of its own — it answers one from its drag
/// recogniser, which stands down when the pointer lifts unmoved — so a
/// click on the bar would fall through to the row and run the command. The
/// knob's column holds a silent tap BELOW the row's, and the deepest tap
/// wins the arena's sweep: the row-end command's face wins it the same way
/// ([silentPress]). Opaque over the row's height, so a press beside the bar
/// in its own column is not the command's either.
Widget _knobbed(PanelFlyoutItem entry, Widget row) {
  final knob = entry.knob;
  if (knob == null) {
    return row;
  }
  return Row(
    children: [
      Expanded(child: row),
      const SizedBox(width: 8),
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () {},
        child: SizedBox(
          width: knob.width,
          height: flyoutRowHeight,
          child: Center(child: _liveControls(knob.builder, knob.listenable)),
        ),
      ),
    ],
  );
}

/// A command row's face — its body and its knob ([_knobbed]) on the row's
/// surface — as EVERY level draws it: the top list and each level beside it.
///
/// 🗣️I-188-Q5 (유저 2026-12-03): 「셋 다 넣는다」 — the press menu's 색 편집 ▸
/// opens the colour edit list one level down. ↩️A level down drew the body
/// alone, and the list's bars and preview rings were not on it.
Widget _rowFace(
  PanelFlyoutItem entry, {
  required EditorShortcutBindings? bindings,
  ValueChanged<PanelFlyoutRowAction>? onAction,
}) => flyoutRowSurface(
  _knobbed(
    entry,
    _itemBody(
      entry,
      bindings: bindings,
      hasSubmenu: entry.submenuBuilder != null && !entry.splits,
      onAction: onAction,
    ),
  ),
);

/// How large a row's name is written.
const double _rowFontSize = 12;

const EdgeInsets flyoutRowPadding = EdgeInsets.symmetric(horizontal: 16);

/// A row laid out so its ink and its hit area are the WHOLE row.
Widget flyoutRowSurface(Widget body) => SizedBox(
  height: flyoutRowHeight,
  child: Padding(padding: flyoutRowPadding, child: body),
);

/// What the pointer is currently on, and where that row is on screen.
class _OpenSubmenu {
  const _OpenSubmenu({
    required this.owner,
    required this.anchor,
    required this.entries,
    required this.onDismissed,
  });

  /// WHICH row opened it. The parent stays lit while its child is up (유저
  /// 2026-08-29: 「겹으로 들어가면 들어간 위치. 즉 **부모 버튼도 흰색인채로
  /// 유지**하도록」), and hover alone cannot say that — the pointer has left
  /// the parent by then.
  final String owner;

  /// The parent ROW's rect in overlay coordinates. The child is drawn flush
  /// against its right edge — 유저: 「기존 팝오버에 **딱 붙어서** 열리는게
  /// 아니라 뭔가 겹쳐있음」.
  final Rect anchor;

  final List<PanelFlyoutEntry> entries;

  /// Its row's [PanelFlyoutItem.onSubmenuDismissed].
  final VoidCallback? onDismissed;
}

/// 🚨★★★EVERY ROW REPORTS THE POINTER, INCLUDING THE PLAIN ONES.
///
/// 유저 2026-08-27: 「**호버한것마다 팝오버 갱신**하고 없으면 팝오버 열게
/// 없는곳에 호버하면 **사라지고** 해야하는데 **전혀 갱신안되고있음**」.
///
/// ⛔That is why a plain row sets the notifier to null rather than ignoring
/// the pointer: closing the child is not the child's job, it is the job of
/// whatever you pointed at next. A row that stayed silent left the last
/// submenu standing over a stage nobody was looking at.
class _HoverReporter extends StatelessWidget {
  const _HoverReporter({
    super.key,
    required this.entry,
    required this.open,
    required this.pointing,
    required this.depth,
    required this.child,
  });

  final PanelFlyoutItem entry;
  final ValueNotifier<List<_OpenSubmenu>> open;

  /// What the list's held press and its hover are over ([showPressMenu]):
  /// a held press over this row points at it as a hover does — the same
  /// report, and the same light.
  final _Pointing pointing;

  /// How deep the row's OWN list is: 0 for the top list, 1 for the first
  /// child, and so on. Pointing at it keeps the [depth] levels above it.
  final int depth;
  final Widget child;

  /// What pointing at this row does — at a split row's body, [opens] is
  /// false: the body is a press, and pointing at it closes the levels below
  /// as a plain row does.
  void _report(BuildContext context, {bool opens = true}) {
    final builder = opens ? _levelOpened : null;
    if (builder == null) {
      open.value = _levelsAbove;
      return;
    }
    final box = context.findRenderObject() as RenderBox?;
    final overlay =
        Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) {
      return;
    }
    // 🚨THE MENU'S OUTER EDGE, NOT THIS ROW'S CONTENT EDGE. A row sits
    // inside the menu's horizontal padding, so anchoring to the row put the
    // child a dozen pixels INSIDE the parent — measured, and it is exactly
    // 「기존 팝오버에 딱 붙어서 열리는게아니라 뭔가 겹쳐있음」.
    //
    // The nearest [Material] IS the menu surface, so its right edge is what
    // «beside the parent» means.
    RenderBox? surface;
    context.visitAncestorElements((element) {
      if (element.widget is Material) {
        surface = element.renderObject as RenderBox?;
        return false;
      }
      return true;
    });
    final rowTop = box.localToGlobal(Offset.zero, ancestor: overlay);
    final rowBottom = box.localToGlobal(
      box.size.bottomRight(Offset.zero),
      ancestor: overlay,
    );
    final menu = surface;
    final right = menu == null
        ? rowBottom.dx
        : menu
              .localToGlobal(
                menu.size.bottomRight(Offset.zero),
                ancestor: overlay,
              )
              .dx;
    final left = menu == null
        ? rowTop.dx
        : menu.localToGlobal(Offset.zero, ancestor: overlay).dx;
    open.value = [
      ..._levelsAbove,
      _OpenSubmenu(
        owner: entry.keyValue,
        anchor: Rect.fromLTRB(left, rowTop.dy, right, rowBottom.dy),
        entries: builder(),
        onDismissed: entry.onSubmenuDismissed,
      ),
    ];
  }

  /// The level pointing at this row opens — none for a dark split row, whose
  /// ▸ end goes dark with its body as the pill's caret does with its button
  /// (`StrapIconButton`).
  List<PanelFlyoutEntry> Function()? get _levelOpened =>
      entry.splits && !entry.enabled ? null : entry.submenuBuilder;

  /// The levels this row's own list hangs under — they stay open while it is
  /// pointed at; everything deeper is this row's to replace or clear.
  List<_OpenSubmenu> get _levelsAbove => open.value.take(depth).toList();

  @override
  Widget build(BuildContext context) =>
      _StandsInTheList(pointing: pointing, child: _row(context));

  /// The row as a hover and a held press find it.
  Widget _row(BuildContext context) => switch (entry) {
    PanelFlyoutItem(submenuBuilder: null) => _pointedAt(
      context,
      key: entry.keyValue,
      child: _litWhileHeldOver(child),
    ),
    // 🗣️F-682 (유저 2026-12-10): 「호버한 버튼만 제대로 심플하게
    // 호버색되도록」 — a SPLIT row is pointed at by halves, as the pill's
    // button and its caret are hovered apart (`StrapIconButton`): its body
    // lights itself and opens nothing, its ▸ end opens the level and is lit
    // while it is up. ↩️The row was one region, so a hover on the body
    // opened the level and lit the ▸ end with it.
    PanelFlyoutItem(splits: true) => Row(
      children: [
        Expanded(
          child: _pointedAt(
            context,
            key: entry.keyValue,
            opens: false,
            child: _litWhileHeldOver(child),
          ),
        ),
        _pointedAt(
          context,
          key: '${entry.keyValue}-opener',
          child: entry.enabled
              ? _opening(context, _opener(entry))
              : _opener(entry),
        ),
      ],
    ),
    _ => _pointedAt(
      context,
      key: entry.keyValue,
      child: _opening(context, child),
    ),
  };

  /// [child] as the hover and a held press find it, under [key]: entering
  /// it reports it ([_report]) — and leaving it, if nothing else took the
  /// hover meanwhile, clears it.
  Widget _pointedAt(
    BuildContext context, {
    required String key,
    bool opens = true,
    required Widget child,
  }) => MouseRegion(
    onEnter: (_) {
      pointing.hovered.value = key;
      _report(context, opens: opens);
    },
    onExit: (_) {
      if (pointing.hovered.value == key) {
        pointing.hovered.value = null;
      }
    },
    child: MetaData(
      metaData: _PointedRow(
        key: key,
        point: () => _report(context, opens: opens),
      ),
      child: child,
    ),
  );

  /// A plain row: Material's own InkWell lights it under a hover, and a held
  /// press with no hover — a finger's — lights it the same.
  Widget _litWhileHeldOver(Widget row) => ListenableBuilder(
    listenable: Listenable.merge([pointing.held, pointing.hovered]),
    builder: (context, row) => ColoredBox(
      color:
          entry.enabled &&
              pointing.held.value == entry.keyValue &&
              pointing.hovered.value != entry.keyValue
          ? Theme.of(context).hoverColor
          : const Color(0x00000000),
      child: row,
    ),
    child: row,
  );

  /// A row that opens a level of its own — or a split row's ▸ end — lit
  /// while that level is up, however it came to be pointed at.
  Widget _opening(BuildContext context, Widget row) {
    // 🚨★★★THE SAME LIT ROW THE OTHERS GET. 유저 2026-08-28: 「콘티나 미술
    // 이런 겹이 있는곳에 호버해도 **동일하게 바탕 흰색으로 하는거** 있잖아.
    // **통일**해서 적용하고」.
    //
    // ⛔A submenu row is `enabled: false` — it must not pop the menu, or a
    // finger tapping a stage would close the list instead of opening the
    // child. Disabling drops Material's InkWell with it, which is why these
    // rows sat dead under the pointer. Putting the InkWell back INSIDE the
    // row restores the highlight without restoring the pop: a disabled
    // PopupMenuItem still hit-tests its child first (the note further up
    // this file says so, for the knob rows).
    //
    // ⚠️[row] is already the WHOLE row ([flyoutRowSurface]) — the ink and
    // the hit area are the row, not the text inside it.
    //
    // A finger has no hover, so a tap does the same thing. ⛔Not a second
    // behaviour — the same call, reached the only way a finger can.
    return ControlPressClaim(
      onPressed: () => _report(context),
      child: InkWell(
        mouseCursor: AppCursors.press,
        onTap: silentPress(() => _report(context)),
        // 🚨And it STAYS lit while its child is up. Hover cannot say this:
        // by the time the submenu is open the pointer has moved off the
        // parent, so Material's highlight has already faded (유저
        // 2026-08-29: 「부모 버튼도 흰색인채로 유지하도록」).
        child: ValueListenableBuilder<List<_OpenSubmenu>>(
          valueListenable: open,
          builder: (context, levels, row) => ColoredBox(
            // Lit while its child is up at ANY depth: a stage stays lit
            // while one of its corrections is pointed at.
            color: levels.any((level) => level.owner == entry.keyValue)
                // The same wash Material's own hover lays down, so the two
                // states are one appearance rather than two that resemble
                // each other.
                ? Theme.of(context).hoverColor
                : const Color(0x00000000),
            child: row,
          ),
          child: row,
        ),
      ),
    );
  }
}

/// [child], a row that picks [item] on its own ink: every row of a level,
/// and a split row's body in the top list ([_topRowBody]) — whose ink must
/// stop short of its ▸ end, as the list's own item's would not.
Widget _pickedOnItsOwnInk(
  PanelFlyoutItem item, {
  Key? key,
  required void Function(BuildContext row) onPicked,
  required Widget child,
}) => Builder(
  builder: (row) => ControlPressClaim(
    onPressed: item.enabled ? () => onPicked(row) : null,
    child: InkWell(
      mouseCursor: AppCursors.press,
      key: key,
      onTap: silentPress(item.enabled ? () => onPicked(row) : null),
      child: child,
    ),
  ),
);

/// [face], a row of the top list: a split row's body picks it on its own
/// ink and closes the list with it, as the list's item does for a plain
/// row.
Widget _topRowBody(PanelFlyoutItem entry, Widget face) => entry.splits
    ? _pickedOnItsOwnInk(
        entry,
        onPicked: (row) => Navigator.of(row).pop(entry),
        child: face,
      )
    : face;

/// [row] at full strength where it is a split row's: the list's item is
/// disabled under it ([_pickedOnItsOwnInk]), and a disabled item dims what
/// it holds ([_ControlsAtFullStrength]) — its dark look is its ink's
/// ([_inkFor]), not the item's.
Widget _undimmedIfSplit(PanelFlyoutItem entry, Widget row) =>
    entry.splits ? _ControlsAtFullStrength(child: row) : row;

/// A split row's ▸ end ([PanelFlyoutItem.splits]) — the pill's caret, in a
/// menu: the glyph a row with a level wears ([_itemBody]), standing in a
/// square of the row's own height.
Widget _opener(PanelFlyoutItem entry) => SizedBox.square(
  key: ValueKey<String>('${entry.keyValue}-opener'),
  dimension: flyoutRowHeight,
  child: Icon(Icons.chevron_right, size: 14, color: _inkFor(entry)),
);

/// The child popover — ONE overlay the hover moves, not a route per stage.
class _SubmenuLayer extends StatelessWidget {
  const _SubmenuLayer({
    required this.request,
    required this.depth,
    required this.open,
    required this.pointing,
    required this.bindings,
    required this.onPicked,
    required this.onAction,
  });

  final _OpenSubmenu request;

  /// Which open level this is: 1 beside the top list, 2 beside that, …
  final int depth;

  /// What the list's held press and its hover are over.
  final _Pointing pointing;

  /// Every open level — this one's rows write theirs into it.
  final ValueNotifier<List<_OpenSubmenu>> open;
  final EditorShortcutBindings? bindings;
  final ValueChanged<PanelFlyoutItem> onPicked;

  /// A row's command pressed on this level ([PanelFlyoutItem.actions]).
  final ValueChanged<PanelFlyoutRowAction> onAction;

  /// How far a level stays inside the window — the PARENT's inset.
  ///
  /// The parent list is Material's menu, which lays itself out 8px inside
  /// the overlay (`_kMenuScreenPadding`, private to `popup_menu.dart`) and
  /// scrolls inside that. The child keeps the same 8, so both levels stop
  /// at one line.
  static const double _screenMargin = 8;

  @override
  Widget build(BuildContext context) {
    final overlaySize = MediaQuery.sizeOf(context);
    // 🚨★★★**EVERY KIND, NOT ONLY THE ITEMS.** This read
    // `whereType<PanelFlyoutItem>()` and a divider handed to a submenu was
    // dropped without a sound — found in F-146 ① the moment a drawer needed
    // one to separate the panel switchboard from the layout choices. The
    // heights are the parent's own table ([showPanelFlyout]), so the two
    // levels cannot disagree about how tall a row is.
    //
    // A row of controls is the parent list's own, body and all
    // ([_knobsBody]). ↩️It was refused here while the parent drew it inline,
    // and the Fx button's settings (유저 2026-12-20: 「fx버튼안에 fx설정버튼」)
    // are a level of them.
    //
    // ⛔[PanelFlyoutLiveRows] stays out, loudly: its rows come and go, and
    // this level is laid out at the height it opened with. No caller passes
    // one.
    assert(
      !request.entries.any((entry) => entry is PanelFlyoutLiveRows),
      'a submenu cannot draw a PanelFlyoutLiveRows — put it on the top level',
    );
    // ⛔Nor a header's command: a header here is drawn as its label alone.
    // Nor a row's warning: this level lays out from the table of fixed
    // heights, and a sentence is as tall as it turns out. No caller passes
    // either. A ROW's commands it draws ([onAction]).
    assert(
      !request.entries.any(
        (entry) => switch (entry) {
          PanelFlyoutItem(:final warning) => warning != null,
          PanelFlyoutHeader(:final action) => action != null,
          _ => false,
        },
      ),
      'a submenu draws no header command and no warning — put them on the '
      'top level',
    );
    final height =
        request.entries.fold(16.0, (sum, entry) => sum + _entryHeight(entry));
    // 🚨A DRAWER TALLER THAN THE WINDOW SCROLLS, the way the parent list
    // (Material's menu) always has: it stops [_screenMargin] short of the
    // edges and scrolls inside, and the app's scroll behaviour puts ITS bar
    // on it for as long as it overflows (`AppScrollBehavior` — presence is
    // the signal). This level had no scrollable at all, so a list taller
    // than the window ran off it: at 800×600 the panels drawer's last row
    // centred at y=632, and a tap there landed on nothing
    // (a-flyout-taller-than-the-screen-runs-off-it).
    final shown = height.clamp(
      0.0,
      (overlaySize.height - 2 * _screenMargin).clamp(0.0, double.infinity),
    );
    final top = (request.anchor.top - 8).clamp(
      _screenMargin,
      (overlaySize.height - shown - _screenMargin).clamp(
        _screenMargin,
        double.infinity,
      ),
    );
    return _BesideItsRow(
      anchor: request.anchor,
      top: top,
      height: shown,
      child: Material(
        // ⛔THE SHARED popup surface, not a colour of its own. Naming
        // `AppColors.surface` here is exactly what let the child and its
        // parent drift apart — 유저: 「겹이랑 팝오버랑 색이 다르거든?」.
        color: AppPopupSurface.color,
        elevation: AppPopupSurface.elevation,
        shape: AppPopupSurface.shape,
        // The padding scrolls WITH the rows, as the parent's does
        // (`SingleChildScrollView.padding` there too).
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final entry in request.entries)
                switch (entry) {
                  PanelFlyoutHeader(:final label) => Container(
                    height: _headerHeight,
                    padding: flyoutRowPadding,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 10,
                        color: AppColors.textDim,
                      ),
                    ),
                  ),
                  PanelFlyoutDivider() => const Divider(height: 6),
                  PanelFlyoutRow(:final keyValue, :final height) => Container(
                    key: ValueKey<String>(keyValue),
                    height: height,
                    padding: flyoutRowPadding,
                    child: _knobsBody(entry),
                  ),
                  PanelFlyoutLiveRows() => const SizedBox.shrink(),
                  // ★THE PARENT LIST'S REPORTER, one level down: a row here
                  // with a child of its own opens it beside this level, and
                  // a plain row closes whatever this level had open.
                  final PanelFlyoutItem item => _HoverReporter(
                    entry: item,
                    open: open,
                    pointing: pointing,
                    depth: depth,
                    child: item.submenuBuilder != null && !item.splits
                        ? KeyedSubtree(
                            key: ValueKey<String>(item.keyValue),
                            child: _rowFace(
                              item,
                              bindings: bindings,
                              onAction: onAction,
                            ),
                          )
                        : _pickedOnItsOwnInk(
                            item,
                            key: ValueKey<String>(item.keyValue),
                            onPicked: (_) => onPicked(item),
                            // ⛔The SAME row surface and the SAME body the
                            // parent list draws — a submenu that laid
                            // itself out would drift from the list it
                            // belongs to.
                            child: _rowFace(
                              item,
                              bindings: bindings,
                              onAction: onAction,
                            ),
                          ),
                  ),
                },
            ],
          ),
        ),
      ),
    );
  }
}

/// A level [height] tall, as wide as its longest row ([_MenuWidth]), standing
/// where [_BesideItsRowLayout] puts it once that width is known.
class _BesideItsRow extends StatelessWidget {
  const _BesideItsRow({
    required this.anchor,
    required this.top,
    required this.height,
    required this.child,
  });

  final Rect anchor;
  final double top;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: CustomSingleChildLayout(
      delegate: _BesideItsRowLayout(anchor: anchor, top: top),
      child: SizedBox(
        height: height,
        child: ConstrainedBox(
          constraints: _MenuWidth.rows,
          child: IntrinsicWidth(stepWidth: _MenuWidth.step, child: child),
        ),
      ),
    ),
  );
}

/// Where a level stands once its width is known: flush against the parent's
/// right edge, its first row level with the row that opened it — and folded
/// back to the parent's LEFT when there is no room, which is what every
/// submenu does at a screen edge. Where neither side has room it stays
/// inside the window, over the list: a level as wide as its words can be
/// wider than either side, and folded past the left edge it stood off the
/// window (the panels drawer at 800×600, 10-29).
class _BesideItsRowLayout extends SingleChildLayoutDelegate {
  const _BesideItsRowLayout({required this.anchor, required this.top});

  final Rect anchor;
  final double top;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        maxWidth: (constraints.maxWidth - 2 * _SubmenuLayer._screenMargin)
            .clamp(0.0, double.infinity),
        maxHeight: constraints.maxHeight,
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    const margin = _SubmenuLayer._screenMargin;
    final last = size.width - margin - childSize.width;
    final beside = anchor.right <= last
        ? anchor.right
        : anchor.left - childSize.width;
    return Offset(
      beside.clamp(margin, last.clamp(margin, double.infinity)),
      top,
    );
  }

  @override
  bool shouldRelayout(_BesideItsRowLayout oldDelegate) =>
      oldDelegate.anchor != anchor || oldDelegate.top != top;
}

/// 🗣️fr-zh-strings-fall-back-to-english-Q2 (권고 a — 「가장 긴 줄만큼, 창
/// 안에서」): a menu is as wide as its longest row, and the window is its
/// only bound. Material's 280 cut 「Keyboard shortcuts  Ctrl+Alt+Shift+K」
/// in English, Japanese and French alike, and the submenu's fixed 200 cut
/// four rows of the panels drawer in English — neither number was anyone's
/// choice (guide-shot census 2026-10-29: 20 English labels cut, 39 French).
///
/// Both levels round as Material's list does (`_kMenuWidthStep` ·
/// `_kMenuMinWidth`, private to `popup_menu.dart`), so the two cannot
/// disagree about how wide a row is.
abstract final class _MenuWidth {
  static const double step = 56;
  static const BoxConstraints rows = BoxConstraints(minWidth: 2 * step);

  /// How far a warning's sentence may widen its list — Material's old cap
  /// (`_kMenuMaxWidth`): a warned row wraps where it always has, in the two
  /// lines [_entryHeight] counts, instead of stretching the list to one.
  static const double warningReach = 5 * step;
}

Widget _itemBody(
  PanelFlyoutItem entry, {
  required EditorShortcutBindings? bindings,
  bool hasSubmenu = false,
  ValueChanged<PanelFlyoutRowAction>? onAction,
}) => Row(
  children: [
    ..._leadingMark(entry),
    Expanded(
      child: EllipsisText(
        entry.label,
        // ONE line, ending in an ellipsis where the row ends: a row is one
        // line tall, and a label can be a caller's own words — a text's
        // letters (R9-rest: 「이름은 그냥 텍스트 글자대로」) — as long as
        // they like. (No `softWrap: false` beside it: the last line
        // an ellipsis ends is filled to its edge either way — measured.)
        maxLines: 1,
        style: TextStyle(fontSize: _rowFontSize, color: _inkFor(entry)),
      ),
    ),
    if (entry.readout case final readout?) ...[
      const SizedBox(width: 8),
      Text(
        readout,
        key: ValueKey<String>('${entry.keyValue}-readout'),
        style: TextStyle(fontSize: 12, color: _inkFor(entry)),
      ),
    ],
    // The key at the right end, dim — no dot leaders (I-19-menu-keys).
    ShortcutKeysText(
      actionIds: entry.shortcuts,
      bindings: bindings,
      enabled: entry.enabled,
    ),
    // A TOGGLE wears the app's one boolean (guide-sym ⑥⑧), off as well as
    // on: the ring keeps its place and only the dot changes. ↩️It was a
    // check that appeared when on — the mark 「선택 표시는 색상만」 names,
    // on a row that widened as it turned on.
    if (entry.checked case final on?) ...[
      const SizedBox(width: 8),
      BooleanDot(value: on, enabled: entry.enabled, size: 14),
    ],
    // The row's own commands, at its end: each pressed INSTEAD of the row.
    if (onAction != null && entry.actions.isNotEmpty) ...[
      const SizedBox(width: 8),
      for (final action in entry.actions)
        _actionButton(action, onAction: onAction),
    ],
    // The one glyph a submenu row wears: it says there is another level,
    // which the row cannot say with colour the way «selected» does.
    if (hasSubmenu) ...[
      const SizedBox(width: 4),
      Icon(Icons.chevron_right, size: 14, color: _inkFor(entry)),
    ],
  ],
);

/// The small command a row — or a header — carries at its end, as the
/// button it is.
Widget _actionButton(
  PanelFlyoutRowAction action, {
  required ValueChanged<PanelFlyoutRowAction> onAction,
}) => AppIconButton(
  keyValue: action.keyValue,
  tooltip: action.tooltip,
  size: AppIconButtonSize.dense,
  icon: Icon(action.icon, color: action.glyphColor),
  onPressed: action.enabled ? () => onAction(action) : null,
  resets: action.does == PanelFlyoutActionDoes.resets,
);

/// What a command in [PanelFlyoutLiveRows] does when pressed: its work, now
/// — the list it stands in shows the change and stays open.
void _runAtOnce(PanelFlyoutRowAction action) => action.onPressed();

/// What a row wears before its label: its swatch, or else its glyph, and
/// the gap after either — nothing at all for a row with neither.
List<Widget> _leadingMark(PanelFlyoutItem entry) => [
  if (entry.swatch case final swatch?) ...[
    for (final (place, color) in [
      swatch.color,
      if (swatch.isPair) swatch.second,
    ].indexed) ...[
      if (place > 0) const SizedBox(width: SwatchDot.pairGap),
      switch (color) {
        final color? => SwatchDot(color),
        null => const SizedBox.square(dimension: SwatchDot.listExtent),
      },
    ],
    const SizedBox(width: 8),
  ] else if (entry.glyph case final glyph?) ...[
    IconTheme.merge(
      data: IconThemeData(size: 16, color: _glyphInkFor(entry)),
      child: glyph,
    ),
    const SizedBox(width: 8),
  ] else if (entry.icon != null) ...[
    Transform.flip(
      flipY: entry.iconFlipY,
      child: Icon(entry.icon, size: 16, color: _glyphInkFor(entry)),
    ),
    const SizedBox(width: 8),
  ],
];

/// The ink of [entry]'s glyph: its own colour while it is live
/// ([PanelFlyoutItem.ink]), else the row's.
Color _glyphInkFor(PanelFlyoutItem entry) =>
    entry.enabled ? entry.ink ?? _inkFor(entry) : _inkFor(entry);

/// One row's ink. Disabled dims, destructive reddens, CURRENT accents —
/// and that is the whole way a flyout says "this one", because selection
/// is colour and never a glyph (see [PanelFlyoutItem.selected]) — and a
/// reset that would change something accents too.
Color _inkFor(PanelFlyoutItem entry) {
  if (!entry.enabled) {
    return AppColors.textDim.withValues(alpha: 0.5);
  }
  if (entry.danger) {
    return AppColors.danger;
  }
  return entry.selected ||
          resetWearsAccent(resets: entry.resets, live: entry.enabled)
      ? AppColors.accent
      : AppColors.text;
}

/// A flyout trigger that is NOT a chip: a `⋮`, a glyph, a composed label —
/// whatever the host already draws — with the tap, the ink, the tooltip and
/// the hit area supplied from here.
///
/// 🐛유저, R6 #4: 「규격들이 다 제각각임. 텍스트사이즈도 다 다르고 이상함.」
/// [PanelFlyoutButton] only ever fitted the hosts that wanted a bordered
/// word, so every host that wanted an icon reached past it for a raw
/// `PopupMenuButton` — and inherited Material's row height instead of the
/// app's. Four of them did, and they landed on three different heights (48,
/// 34, and a hand-rolled 32). The shared list was never the hard part; the
/// missing piece was a way to OPEN it without a label.
///
/// It carries no border and no padding of its own beyond [padding], because
/// the things it wraps already look like themselves.
///
/// ⛔And for the same reason there is deliberately no `enabled`.
/// [PanelFlyoutButton] has one because it draws its own label and border and
/// can therefore DIM itself; this widget draws nothing, so all it could do
/// is swallow the tap while the host's child went on looking live — a
/// control that is shut without saying so, which is the exact thing 유저
/// R4 #12 rejected (잠궜는데 바꿀 수 있으면 잠금이 아니잖아). A host that
/// needs a shut state owns the appearance of one.
///
/// 🚨A CLEAR PLATE, the list's door every [PanelFlyoutButton] is
/// ([RailFlyoutTrigger]): its hover fills its shape under [child], laid on
/// the sheet where one is ([LiveSheet]) — and the region it stands in
/// keeps its image (card an-ink-well-repaints-its-material-for-a-hover-it-
/// lays-no-ink-for, 2026-11-24). ↩️A [Material] and an [InkWell], whose
/// highlight had the Material paint again: a pointer passing over a panel
/// header's `⋮` took the dock's image again.
class PanelFlyoutTrigger extends StatefulWidget {
  const PanelFlyoutTrigger({
    super.key,
    required this.child,
    required this.entriesBuilder,
    this.tooltip,
    this.padding = const EdgeInsets.all(8),
  });

  /// What the host draws — an `Icon`, a `Row`, a `Chip`.
  final Widget child;

  final List<PanelFlyoutEntry> Function() entriesBuilder;

  final String? tooltip;

  /// Grows the HIT AREA around [child]. A 16px glyph is not a target.
  ///
  /// The default is `PopupMenuButton`'s own, which is what all four hosts
  /// were getting before they moved here — 8 around a 16px glyph is the
  /// 32px target the panel headers are built on. A host that already sizes
  /// its own child (the tab overflow's fixed-width slot) passes zero.
  final EdgeInsetsGeometry padding;

  @override
  State<PanelFlyoutTrigger> createState() => _PanelFlyoutTriggerState();
}

class _PanelFlyoutTriggerState extends State<PanelFlyoutTrigger>
    with KeyboardPress {
  @override
  VoidCallback? get keyboardPress =>
      () => showPanelFlyout(context, entries: widget.entriesBuilder());

  @override
  Widget build(BuildContext context) => keyboardReaches(
    RailFlyoutTrigger(
      tooltip: widget.tooltip ?? '',
      entriesBuilder: widget.entriesBuilder,
      focus: keyboardFocus,
      // The app's superellipse, the corner the ink took (no circular
      // corner — `app_shapes_coverage_test`).
      shape: AppShapes.container(AppShapes.wellRadius),
      child: Padding(padding: widget.padding, child: widget.child),
    ),
  );
}

/// [PanelFlyoutTrigger] for a rail's PLATE — the layer row's mark and take
/// ([RailPlateButton]): ONE render object around the plate, the claim too,
/// instead of a tooltip, a portal, a [Material], a physical model and an
/// [InkWell] of their own — ~45 elements a plate, mounted anew for every
/// row on every cut switch (I-57 ①, measured on the user's project).
///
/// The ink is not lost: the plate is opaque, and the ink was drawn on the
/// [Material] UNDER it. A screen reader's activation opens the list too —
/// the face carries the real opener, as a [RailGlyphButton]'s node does.
///
/// A CLEAR plate — the blend chip, a [PanelFlyoutChip] — showed its hover
/// ink, so it hands the face its shape ([shape]): the chip's edge, which
/// the face draws with its inside the ground (Q12).
///
/// ★It IS the plate button, opening its list from where it stands — the
/// rail's, and every panel's and window's ([PanelFlyoutButton]).
/// ↩️It was a widget that built one — an element more on every mark, take
/// and blend chip of every rail row, paid on every panel reopen (card
/// frame-panels-build-in-one-frame, 2026-10-25).
class RailFlyoutTrigger extends RailPlateButton {
  const RailFlyoutTrigger({
    super.key,
    super.name,
    required super.tooltip,
    required this.entriesBuilder,
    required super.child,
    super.semanticLabel,
    super.shape,
    super.focus,
    this.enabled = true,
    this.onOpen,
  }) : super(onPressed: null);

  final List<PanelFlyoutEntry> Function() entriesBuilder;

  /// What else the press does, before its list is up — null for a plate that
  /// opens its list and no more.
  final VoidCallback? onOpen;

  /// False = a dead plate: it opens nothing ([PanelFlyoutButton.enabled]).
  final bool enabled;

  @override
  VoidCallback? pressIn(BuildContext context) => enabled
      ? () {
          onOpen?.call();
          unawaited(showPanelFlyout(context, entries: entriesBuilder()));
        }
      : null;
}

/// A labeled flyout trigger ('Layer', 'Frame', 'Cut'): compact bordered
/// chip that opens [showPanelFlyout] with lazily built entries.
///
/// ↩️It wore a caret (▼) after its label, behind a switch that dropped it
/// (R28 #2). 유저 2026-10-18: 「그리고 합성모드 옆에 밑화살표 텍스트? 이거
/// 필요없으니 제거하자. 다른데도 마찬가지 확인해서 법 통일」 — the border
/// already says the button opens something, so no button that opens a list
/// wears one (law-패널), and there is no switch left to put it back with.
/// The chip is its label and its padding, as the x-sheet's blend chip — the
/// one that had already dropped it — always was.
class PanelFlyoutButton extends StatefulWidget {
  const PanelFlyoutButton({
    super.key,
    required this.label,
    required this.entriesBuilder,
    this.tooltip,
    this.fontSize = 12,
    this.labelColor,
    this.fill,
    this.fontWeight,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    this.expand = false,
    this.axis = Axis.horizontal,
    this.enabled = true,
    this.icon,
  });

  /// A glyph before the label — what the picked value wears in the list,
  /// so the button shows the same thing (an instruction's kind).
  final IconData? icon;

  /// False = the button says what it holds and refuses to open.
  ///
  /// 유저, R4 #12: 잠궜는데 바꿀 수 있으면 잠금이 아니잖아. A control behind a
  /// lock has to LOOK shut, not merely be labelled shut — so the ink, the
  /// edge and a [fill] dim together and the tap stops resolving.
  final bool enabled;

  /// Which way the button READS. Vertical writes its label down the
  /// button through the shared vertical-writing table — the x-sheet's
  /// 28px columns have no other way to carry a word.
  final Axis axis;

  final String label;
  final List<PanelFlyoutEntry> Function() entriesBuilder;
  final String? tooltip;

  final double fontSize;

  /// Null = the standard button ink; callers pass a color to carry state
  /// (the layer rail accents a non-normal mode).
  final Color? labelColor;

  /// The button's ground. Null = clear, its edge the hairline; a colour = a
  /// plate of that colour, which is its own edge (the export dialog's label
  /// picker wears the picked label's colour — 유저: 「그냥 원화작감이라고
  /// 심플하게 텍스트 두고, 버튼 색만 색라벨 색 그대로」). The caller passes an
  /// ink that reads on it as [labelColor].
  final Color? fill;

  final FontWeight? fontWeight;
  final EdgeInsetsGeometry padding;

  /// Fill the parent's width and CENTER the label instead of hugging it —
  /// how a fixed-width rail column keeps its button centered in the slot.
  final bool expand;

  /// How wide this button stands holding [label] where [context] lays text
  /// out — what a row keeps for the widest of its choices, so a pick moves
  /// nothing beside it (`ExportModuleRow.buttons`).
  double widthHolding(BuildContext context, String label) =>
      _chipHolding(label).widthIn(context);

  /// What this button shows holding [label].
  PanelFlyoutChip _chipHolding(String label) => PanelFlyoutChip(
    label: label,
    icon: icon,
    fontSize: fontSize,
    labelColor: labelColor,
    fill: fill,
    fontWeight: fontWeight,
    padding: padding,
    expand: expand,
    axis: axis,
    enabled: enabled,
  );

  @override
  State<PanelFlyoutButton> createState() => _PanelFlyoutButtonState();
}

/// The button's press: the rail's plate face around its chip
/// ([RailFlyoutTrigger]), where the keyboard reaches it.
///
/// 🗣️a-live-dock-frame-costs-a-whole-draw-Q12 (유저 2026-11-08, 2: 「호버 ·
/// 포커스를 테두리 안쪽 채움의 색으로 그리고, 넷도 채우기 둘로」): the face
/// draws the chip's edge by fills, its inside the ground the button stands
/// on with the hover and the focus over that.
/// ↩️It was a [Material], a claim and an [InkWell] around the chip, whose
/// hover was ink on the ground behind the chip's stroked edge.
class _PanelFlyoutButtonState extends State<PanelFlyoutButton>
    with KeyboardPress {
  @override
  VoidCallback? get keyboardPress => widget.enabled
      ? () => showPanelFlyout(context, entries: widget.entriesBuilder())
      : null;

  @override
  Widget build(BuildContext context) => keyboardReaches(
    RailFlyoutTrigger(
      tooltip: widget.tooltip ?? '',
      entriesBuilder: widget.entriesBuilder,
      enabled: widget.enabled,
      focus: keyboardFocus,
      shape: PanelFlyoutChip.faceOf(
        fill: widget.fill,
        enabled: widget.enabled,
      ),
      child: widget._chipHolding(widget.label),
    ),
  );
}

/// What a [PanelFlyoutButton] SHOWS — its edge (or its ground) and its
/// label — without the press: the one picture of a list's labelled door,
/// whichever press wears it. The panels' [PanelFlyoutButton] presses it
/// through an [InkWell]; a rail row's blend chip through the rail's plate
/// face ([RailFlyoutTrigger], I-57 ①), so the chip a row shows and the one
/// the brush panel shows are drawn by this one widget.
class PanelFlyoutChip extends StatelessWidget {
  const PanelFlyoutChip({
    super.key,
    required this.label,
    this.icon,
    this.fontSize = 12,
    this.labelColor,
    this.fill,
    this.fontWeight,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    this.expand = false,
    this.axis = Axis.horizontal,
    this.enabled = true,
  });

  /// The chip's face, as the press that wears it draws it
  /// ([RailPlateButton.shape]): a clear chip's edge — the hairline, dimmed
  /// with the chip — whose inside is the ground it stands on; a plate's
  /// outline alone, its ground its own ([fill]).
  static RoundedSuperellipseBorder faceOf({Color? fill, bool enabled = true}) =>
      AppShapes.container(
        AppShapes.wellRadius,
        side: fill != null
            ? BorderSide.none
            : BorderSide(
                color: enabled
                    ? AppColors.hairline
                    : AppColors.hairline.withValues(alpha: 0.5),
              ),
      );

  /// [PanelFlyoutButton.label].
  final String label;

  /// [PanelFlyoutButton.icon].
  final IconData? icon;

  /// [PanelFlyoutButton.fontSize].
  final double fontSize;

  /// [PanelFlyoutButton.labelColor].
  final Color? labelColor;

  /// [PanelFlyoutButton.fill].
  final Color? fill;

  /// [PanelFlyoutButton.fontWeight].
  final FontWeight? fontWeight;

  /// [PanelFlyoutButton.padding].
  final EdgeInsetsGeometry padding;

  /// [PanelFlyoutButton.expand].
  final bool expand;

  /// [PanelFlyoutButton.axis].
  final Axis axis;

  /// [PanelFlyoutButton.enabled].
  final bool enabled;

  /// A glyph's side, and the room between it and the words.
  static const double _glyphSide = 16;
  static const double _glyphGap = 6;

  TextStyle get _labelStyle {
    final ink = labelColor ?? AppColors.text;
    return TextStyle(
      fontSize: fontSize,
      color: enabled ? ink : ink.withValues(alpha: 0.4),
      fontWeight: fontWeight,
    );
  }

  /// How wide the chip stands where [context] lays text out: its padding,
  /// its glyph and its words, whole — a chip written across, as a row lays
  /// one.
  double widthIn(BuildContext context) {
    assert(axis == Axis.horizontal, 'a chip written down is its column');
    final words = TextMeasure(
      context,
      DefaultTextStyle.of(context).style.merge(_labelStyle),
    ).size(label).width;
    final glyph = icon == null
        ? 0.0
        : _glyphSide + (label.isEmpty ? 0 : _glyphGap);
    return padding.resolve(Directionality.of(context)).horizontal +
        glyph +
        words;
  }

  @override
  Widget build(BuildContext context) {
    final vertical = axis == Axis.vertical;
    final labelStyle = _labelStyle;
    final text = vertical
        ? VerticalWritingText(text: label, style: labelStyle)
        : EllipsisText(
            label,
            maxLines: 1,
            softWrap: false,
            textAlign: expand ? TextAlign.center : TextAlign.start,
            style: labelStyle,
          );
    final glyph = icon;
    // A label alone is not put in a Flex: outside one it ellipsises in a
    // slot narrower than itself instead of overflowing it (the export
    // dialog's label and take pickers share one row so).
    final line = glyph == null && !expand
        ? text
        : Flex(
            direction: axis,
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (glyph != null) ...[
                Icon(glyph, size: _glyphSide, color: labelStyle.color),
                // A glyph with no words stands where they would (F-497).
                if (label.isNotEmpty) alongBox(axis, _glyphGap),
              ],
              if (expand) Flexible(child: text) else text,
            ],
          );
    final ground = fill;
    final body = Padding(padding: padding, child: line);
    // A plate is a control that IS its ground, so the whole of it dims
    // ([dimmedIfDisabled]); a clear chip's edge is the press's ([faceOf]).
    return ground == null
        ? body
        : DecoratedBox(
            decoration: ShapeDecoration(
              color: dimmedIfDisabled(ground, enabled: enabled),
              shape: faceOf(fill: ground),
            ),
            child: body,
          );
  }
}

/// The list's [PressOutsideCloses], as an entry of no height: the list's
/// page is Flutter's ([showMenu]), and its entries are the one part of it
/// the flyout builds.
class _PressOutsideEntry extends PopupMenuEntry<PanelFlyoutItem> {
  const _PressOutsideEntry();

  @override
  double get height => 0;

  @override
  bool represents(PanelFlyoutItem? value) => false;

  @override
  State<_PressOutsideEntry> createState() => _PressOutsideEntryState();
}

class _PressOutsideEntryState extends State<_PressOutsideEntry> {
  @override
  Widget build(BuildContext context) =>
      const PressOutsideCloses(
        keyPrefix: 'flyout',
        child: SizedBox.shrink(),
      );
}

/// A flyout control row's CONTENTS, drawn as if the row were enabled.
///
/// 🚨유저 2026-09-10: 「의도는 아닌데 나쁘지않아서 그대로둘까생각중이기도한데
/// 한번 그냥 흐리지않게 해보자. 보고확인하게」.
///
/// The row is `enabled: false` so a knob never doubles as a command (the
/// decision on the [PanelFlyoutRow] case in [showPanelFlyout]'s list), and a
/// disabled `PopupMenuItem` does one more thing nobody asked for: it DIMS
/// what it holds. It merges an IconTheme with opacity 0.38 (0.5 in dark
/// mode), and its M3 label style turns inherited text `onSurface` at 0.38.
/// So every control in the canvas pill's settings rows — the rotate/flip
/// accents included — was drawn at 38% as a side effect of the command
/// trick (traced 2026-09-10: the IconTheme sits forty ancestors above the
/// rotate icon). This undoes exactly those two: icon opacity back to 1,
/// inherited text back to M3's ENABLED label colour (`onSurface`). The row
/// is still disabled as a command.
///
/// ↩️The user is judging this look on the device. To go back to the dimmed
/// one, return [child] directly from [build].
class _ControlsAtFullStrength extends StatelessWidget {
  const _ControlsAtFullStrength({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => IconTheme.merge(
    data: const IconThemeData(opacity: 1.0),
    child: DefaultTextStyle.merge(
      style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
      child: child,
    ),
  );
}
