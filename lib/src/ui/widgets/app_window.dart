import 'dart:math' as math;

import 'app_tooltip.dart';
import 'app_icon_button.dart';
import 'ellipsis_text.dart';
import 'owning_axis_grip.dart';
import 'press_outside_closes.dart';
import 'settings_rows.dart' show settingsHelpTooltip;
import 'package:flutter/gestures.dart' show DragGestureRecognizer;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart'
    show
        BoxHitTestResult,
        ChildLayoutHelper,
        ContainerBoxParentData,
        ContainerRenderObjectMixin,
        RenderBoxContainerDefaultsMixin,
        RenderProxyBox;
import 'package:flutter/services.dart' show TextInputFormatter;

import '../layout/device_grid.dart';
import '../layout/device_grid_scroll_controller.dart';
import '../layout/seated_on_the_grid.dart';

import '../theme/app_theme.dart';
import '../input/control_press_claim.dart';
import '../text/typed_text.dart';

/// One tab in an [AppWindow]'s strip. The window renders the strip; the
/// caller owns which one is selected, so Export's domains and Preferences'
/// sections drive the SAME widget rather than two look-alikes.
class AppWindowTab {
  const AppWindowTab({
    required this.label,
    required this.onSelected,
    this.tabKey,
    this.enabled = true,
  });

  final String label;
  final VoidCallback onSelected;
  final Key? tabKey;
  final bool enabled;
}

/// A footer action. The footer divides its width EVENLY among these — a
/// window never right-aligns a small pair against dead space, at any width.
class AppWindowAction {
  const AppWindowAction({
    required this.label,
    required this.onPressed,
    this.actionKey,
    this.emphasis = AppWindowActionEmphasis.quiet,
    this.tooltip,
    this.autofocus = false,
    this.resets = false,
    this.onPressedAt,
    this.enters = false,
  });

  final String label;

  /// Null disables the button (nothing selected yet, name still empty) —
  /// unless [onPressedAt] presses it.
  final VoidCallback? onPressed;

  /// Pressed with the button's own context, for a press that opens
  /// something AT the button: the import window's 「파일 추가」 opens the
  /// open entrance's list over it (I-189-Q1, 유저 2026-12-04: 「「파일 열기
  /// ▸」 둘째 단」 — the menu's list, by the same code). Where it is set it
  /// is the press, and [onPressed] is not asked.
  final void Function(BuildContext button)? onPressedAt;
  final Key? actionKey;
  final AppWindowActionEmphasis emphasis;

  /// The consequence, for an action whose label cannot hold it.
  ///
  /// ⚠️ A SECOND line of defence, never the only one. A pen hovering an
  /// iPad does raise a tooltip — but a finger never does, and nor does an
  /// older tablet. So the label still has to carry the verb on its own;
  /// this carries the detail that would not fit, for the pointer that
  /// happens to be there.
  final String? tooltip;

  /// Whether the window opens with the keyboard on this action, so Enter
  /// presses it with no Tab first (F-479).
  final bool autofocus;

  /// The action puts something back to its default: its word in the accent
  /// while it can be pressed ([resetWearsAccent], I-176), so [onPressed] is
  /// null where it would change nothing (F-583).
  final bool resets;

  /// 🗣️Whether Enter in any of the window's text fields presses it — the
  /// submit of a window that hands back what was entered
  /// (text-fields-share-one-set-of-habits-Q1 a, 유저 12-13: 「값을 돌려주는
  /// 창만 Enter = 제출」). A window that sets things up, the export window,
  /// has none: Enter in its fields starts nothing ([AppWindowTextField]).
  final bool enters;

  /// This action, opening its window with the keyboard on it.
  AppWindowAction get focused => AppWindowAction(
    label: label,
    onPressed: onPressed,
    actionKey: actionKey,
    emphasis: emphasis,
    tooltip: tooltip,
    autofocus: true,
    resets: resets,
    onPressedAt: onPressedAt,
    enters: enters,
  );
}

enum AppWindowActionEmphasis {
  /// The confirm action — accent fill. At most one per window.
  primary,

  /// Cancel/close — filled, but in the raised surface.
  quiet,

  /// Delete and friends — quiet fill, danger ink.
  danger,

  /// Another way to confirm, beside [primary] — the quiet well washed with
  /// the accent, its word bold. 🗣️유저 2026-11-17 (card 「파일마다 배치
  /// 기본값」-Q6 「시안대로」): 시안 ③'s 「모두 적용」 between 취소 and 적용.
  second,
}

/// The app's ONE window shell.
///
/// Chrome, top to bottom: a title bar (a window is a floating panel, and
/// should read as one — ↩️as tall and coloured as a panel's header row
/// was, I-212), an optional tab strip with an accent underline, the body,
/// and a footer whose actions split the full width evenly.
///
/// Every dialog in the app is expected to be this widget with a different
/// [body] — a redesign lands here and nowhere else. Call sites keep their
/// own action keys ([AppWindowAction.actionKey]) so existing tests and
/// muscle memory survive the move.
class AppWindow extends StatelessWidget {
  const AppWindow({
    super.key,
    required this.title,
    required this.body,
    this.titleIcon,
    this.windowKey,
    this.tabs = const <AppWindowTab>[],
    this.selectedTab = 0,
    this.actions = const <AppWindowAction>[],
    this.leadingActions = const <AppWindowAction>[],
    this.footerBetween,
    this.footerBetweenLeast = 0,
    this.footerNote,
    this.onClose,
    this.titleGrip,
    this.width,
    this.minWidth = 264,
    this.maxWidth = 720,
    this.height,
    this.scrollBody = true,
    this.bodyPadding = defaultBodyPadding,
    this.opensOnItsYes = true,
  });

  /// The room around a body that does not say otherwise — and around the
  /// content of one that scrolls in a lane of its own (Preferences).
  static const EdgeInsets defaultBodyPadding = EdgeInsets.fromLTRB(
    12,
    14,
    12,
    12,
  );

  final String title;
  final IconData? titleIcon;
  final Widget body;

  /// Identifies the surface for tests; the shell's own chrome carries no
  /// key so two windows never collide.
  final Key? windowKey;

  final List<AppWindowTab> tabs;
  final int selectedTab;

  /// Left to right. The confirm action goes last, the way the platform
  /// reads. The window opens with the keyboard on the one that does what
  /// it asks ([opensOnItsYes]).
  final List<AppWindowAction> actions;

  /// Whether the window opens with the keyboard on its yes — its one
  /// [AppWindowActionEmphasis.primary] action, or its one way out — so
  /// Enter presses it with no Tab first ([_openingOnItsYes]).
  ///
  /// 🗣️F-638 (유저 2026-12-03): 「편집버튼 편집창, 바로 포커스가 적용에
  /// 가있어서 엔터로 바로 적용가능하게. 예를들어 연필버튼눌러서 수동편집열고
  /// 키보드로 21 - 엔터 - 엔터 하면 최종적으로 적용버튼 눌려서 적용되는 흐름
  /// 되도록. 다른 모든 창 이걸 기본으로. 그때 말한 닫기창만 예외인건 그대로.」
  /// — every window, by this one default. ↩️Only the confirm windows opened
  /// so (F-479), and a window that wanted it put it on its action itself.
  ///
  /// A field the body focuses keeps the keyboard: the body is built before
  /// the footer, and the first focus asked for in the window is the one it
  /// takes — Enter in the field is the field's.
  ///
  /// False opens on nothing: an answer that must be a press, never an Enter
  /// meant for whatever stood there a moment before (I-70-Q6, the usage
  /// statistics question).
  final bool opensOnItsYes;

  /// [actions] as the footer lays them: on its yes when the window opens
  /// on it ([opensOnItsYes]).
  List<AppWindowAction> get _laidActions =>
      opensOnItsYes ? _openingOnItsYes(actions) : actions;

  /// Actions that hold the footer's LEFT end. With them the footer is a
  /// SPREAD: these at the left and [actions] at the right, each at its own
  /// width, and [footerBetween] filling what lies between — on two rows
  /// where one does not hold them ([_SpreadFooter]).
  ///
  /// 🗣️F-289 (유저 2026-10-06), of the export window's footer: 「큐에 추가를
  /// 왼쪽정렬로 왼쪽에 붙이고, 내보내기는 지금위치로하고 그 왼쪽에 붙여서
  /// 위치 지정하고 출력합니다라는 텍스트. 오른쪽정렬로해서 내보내기에
  /// 붙어있도록」. ⚠️A window handed none keeps the even split: a small pair
  /// right-aligned against dead space is still what a window does not do,
  /// and these two ends were named by the user for a window as wide as the
  /// screen.
  final List<AppWindowAction> leadingActions;

  /// What fills a spread footer between its two ends ([leadingActions]) —
  /// and, with no [leadingActions], stands at the footer's left with
  /// [actions] at its right: a line the window says beside its one answer
  /// (the first launch's window, as drawn and settled — 🗣️유저 2026-12-20,
  /// the-first-run-window-tries-the-pen: 「좋아 그렇게하자」).
  final Widget? footerBetween;

  /// The least width [footerBetween] says its words in: where the ends
  /// leave it less, it stands on a row of its own above them, the
  /// footer's whole width ([_SpreadFooter]). ⛔Asked of the window's width
  /// and never of what it says now: a sentence that comes would move the
  /// buttons under the hand.
  final double footerBetweenLeast;

  /// Whether the footer is a SPREAD ([leadingActions], [footerBetween]).
  bool get _spreads => leadingActions.isNotEmpty || footerBetween != null;

  /// A status line ABOVE the action row (export progress, a warning).
  /// It gets its own row because the actions own the footer's full width —
  /// there is no leftover strip beside them to put it in.
  final Widget? footerNote;

  /// Null hides the close button (a window that must be answered).
  final VoidCallback? onClose;

  /// Moves the window by its title bar ([OwningAxisGrip]'s `configure`) — a
  /// window its HOST places ([FloatingAppWindow]) rather than the dialog
  /// route, which centres it inside its inset. Null for a window the route
  /// places.
  final void Function(DragGestureRecognizer recognizer)? titleGrip;

  /// A fixed width, or null to size between [minWidth] and [maxWidth].
  ///
  /// A fixed width is the LEAST the window takes: it widens to what its
  /// footer's actions need to say their words on one line each — the widest
  /// one's, times their count, since the footer splits evenly — as far as
  /// the screen leaves it room ([_WideEnoughForItsWords]).
  final double? width;
  final double minWidth;
  final double maxWidth;
  final double? height;

  /// Whether the body scrolls when it outgrows the window. Off for bodies
  /// that scroll internally (lists, the Export zones).
  final bool scrollBody;
  final EdgeInsetsGeometry bodyPadding;

  static const double titleBarHeight = 32;
  static const double tabBarHeight = 30;

  /// The share of the app screen, by AREA, that a window sized by
  /// [screenShare] takes.
  ///
  /// 🗣️F-337-Q2 (유저 2026-10-13): 「높이같은걸 고정픽셀로 생각하지 않고
  /// 그냥 앱 기준 비율로 생각해서 앱 화면의 절반은 좀 작은거같고 2/3정도
  /// 면적으로. 일단 그렇게만 해보고 판단」 — so no height floor in pixels
  /// either. ↩️A half (F-337-Q1, 유저 2026-10-13: 「면적얘기야」) until then.
  static const double screenAreaShare = 2 / 3;

  /// A window that takes [screenAreaShare] of the app [screen] by AREA —
  /// each side at its square root of the screen's — as the [width] and
  /// [height] to hand it. Never less than [least], what the window's own
  /// columns lay out at, and never more than the room the dialog leaves it
  /// ([_roomLeft]): a screen too small for the least gives all the room it
  /// has.
  ///
  /// 🗣️F-337 (유저 2026-10-10): 「익스포트/임포트 창이 너무 큼. 앱 화면의
  /// 절반정도로」, by area. ↩️Both windows took all the room the dialog
  /// leaves: the export window (유저 2026-09-16: 「그냥 출력 공용창 크기
  /// 자체를 더 크게 키우는게 날거같기도? … 어차피 창은 이제 비율기준이니까
  /// 앱 전체 채워도 문제는없잖아」), and the import window as it did
  /// (F-282-Q7, 유저 2026-10-09: 「출력창과 같은 법 — 화면이 남긴 자리
  /// 전체」).
  ///
  /// [sides] takes a part of each side of that share, for a window the user
  /// sized against it — the shortcut window (F-644). The least and the room
  /// still bound what is left.
  static Size screenShare(
    BoxConstraints screen, {
    Size least = Size.zero,
    ({double width, double height}) sides = (width: 1, height: 1),
  }) {
    final room = _roomLeft(screen);
    final scale = math.sqrt(screenAreaShare);
    double side(double whole, double atLeast, double atMost) =>
        math.min(atMost, math.max(whole * scale, atLeast));
    return Size(
      side(screen.maxWidth * sides.width, least.width, room.width),
      side(screen.maxHeight * sides.height, least.height, room.height),
    );
  }

  /// Whether [screen] leaves a window room to stand [width] wide.
  static bool hasRoomFor(double width, BoxConstraints screen) =>
      width <= _roomLeft(screen).width;

  /// The room the dialog leaves a window: [screen] less the dialog's own
  /// inset.
  ///
  /// ⚠️The window sits in a Material `Dialog`, whose own insetPadding is 40
  /// a side horizontally and 24 vertically: ask for more than this and the
  /// window overflows its dialog.
  static Size _roomLeft(BoxConstraints screen) => Size(
    screen.maxWidth - _roomSideInset,
    screen.maxHeight - _roomVerticalInset,
  );
  static const double _roomSideInset = 80;
  static const double _roomVerticalInset = 64;

  /// What Enter in a text field of the window [context] is in presses — its
  /// [AppWindowAction.enters] action's press, null where it has none or
  /// the action cannot be pressed now.
  static VoidCallback? enterOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WindowEnter>()?.press;

  @override
  Widget build(BuildContext context) {
    final body = _WindowEnter(
      press: actions.where((action) => action.enters).firstOrNull?.onPressed,
      child: Padding(
        padding: DeviceGrid.of(
          context,
        ).insets(bodyPadding.resolve(Directionality.of(context))),
        child: this.body,
      ),
    );
    // F-712: every window closes on a press outside it the moment the press
    // comes down, a drag as much as a click.
    return PressOutsideCloses(
      keyPrefix: 'window',
      child: _dialog(context, body),
    );
  }

  /// 🚨On whole device pixels, in and around it ([DeviceGrid]): a window
  /// may hold a canvas, and one between two device rows draws a line at
  /// every edge of its tiles ([SeatsItsWindow]).
  Widget _dialog(BuildContext context, Widget body) {
    final theme = Theme.of(context);
    final inset = theme.dialogTheme.insetPadding;
    return SeatsItsWindow(
      child: Dialog(
        key: windowKey,
        // A window the hand places stands where it was put, not inside the
        // route's inset ([titleGrip]).
        insetPadding: titleGrip == null
            ? inset == null
                  ? null
                  : DeviceGrid.of(context).insets(inset)
            : EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: CentredOnTheGrid(child: _surface(context, theme, body)),
      ),
    );
  }

  Widget _surface(BuildContext context, ThemeData theme, Widget body) =>
      ConstrainedBox(
        constraints: switch (width) {
          final least? => BoxConstraints(minWidth: least),
          null => BoxConstraints(minWidth: minWidth, maxWidth: maxWidth),
        },
        child: _WideEnoughForItsWords(
          widens: width != null,
          child: SizedBox(
            height: height,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _LendsNoWidth(child: _titleBar(context, theme)),
                if (tabs.isNotEmpty)
                  _LendsNoWidth(child: _tabBar(context, theme)),
                if (height != null)
                  Expanded(
                    child: _LendsNoWidth(
                      child: scrollBody ? _scrolled(body) : body,
                    ),
                  )
                else if (scrollBody)
                  Flexible(child: _LendsNoWidth(child: _scrolled(body)))
                else
                  Flexible(child: _LendsNoWidth(child: body)),
                if (actions.isNotEmpty || _spreads || footerNote != null)
                  _footer(theme),
              ],
            ),
          ),
        ),
      );


  Widget _scrolled(Widget body) => _ScrolledBody(child: body);

  Widget _titleBar(BuildContext context, ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return Container(
      height: DeviceGrid.of(context).position(titleBarHeight),
      padding: EdgeInsets.only(left: 10, right: onClose == null ? 10 : 4),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        border: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      ),
      child: Row(
        children: [
          if (titleIcon != null) ...[
            Icon(titleIcon, size: 14, color: AppColors.accent),
            const SizedBox(width: 8),
          ],
          Expanded(child: _titleHandle(title, theme)),
          if (onClose != null)
            AppIconButton(
              keyValue: 'app-window-close',
              tooltip: MaterialLocalizations.of(context).closeButtonLabel,
              size: AppIconButtonSize.micro,
              icon: const Icon(Icons.close),
              onPressed: onClose,
            ),
        ],
      ),
    );
  }

  /// The title — and, for a window the hand places, what moves it: the
  /// bar's own gesture, the whole of the bar but its close button.
  Widget _titleHandle(String title, ThemeData theme) {
    final text = EllipsisText(
      title,
      maxLines: 1,
      style: theme.textTheme.labelMedium?.copyWith(
        color: theme.colorScheme.onSurface,
        fontWeight: FontWeight.w500,
      ),
    );
    final titleGrip = this.titleGrip;
    if (titleGrip == null) {
      return text;
    }
    return OwningAxisGrip(
      key: const ValueKey<String>('app-window-title-drag'),
      axis: null,
      configure: titleGrip,
      child: Align(alignment: Alignment.centerLeft, child: text),
    );
  }

  /// The tabs, on one row where the window holds them and on as many as it
  /// takes where it does not: the strip never decides the window's width
  /// (Preferences has seven, one of them long), and no tab is ever out of
  /// reach. Each row is [tabBarHeight] tall, so the body under them stands
  /// on the device's grid however many there are.
  ///
  /// 🗣️Stacked, as a footer whose ends do not fit is ([_SpreadFooter],
  /// 유저 2026-12-03: 「두 줄로 쌓기」). ↩️One row that scrolled sideways,
  /// until 12-24: a press that begins on a control is the control's, and
  /// the row was tabs from end to end, so a finger had nowhere to begin —
  /// on an upright phone at 100% the 「메모리」 tab could not be opened
  /// (card a-window-s-tabs-past-the-right-edge-cannot-be-reached-by-finger).
  Widget _tabBar(BuildContext context, ThemeData theme) {
    final line = BorderSide(color: theme.colorScheme.outlineVariant);
    final row = DeviceGrid.of(context).position(tabBarHeight);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(border: Border(bottom: line)),
      child: Wrap(
        runSpacing: line.width,
        children: [
          for (var i = 0; i < tabs.length; i++)
            SizedBox(height: row - line.width, child: _tab(theme, tabs[i], i)),
        ],
      ),
    );
  }

  Widget _tab(ThemeData theme, AppWindowTab tab, int index) {
    final selected = index == selectedTab;
    final accent = theme.colorScheme.primary;
    final style = theme.textTheme.labelMedium!;
    return ControlPressClaim(onPressed: !tab.enabled || selected ? null : tab.onSelected, child: InkWell(
      mouseCursor: AppCursors.press,
      key: tab.tabKey,
      onTap: silentPress(!tab.enabled || selected ? null : tab.onSelected),
      child: Container(
        padding: const EdgeInsets.fromLTRB(11, 0, 11, 6),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              width: 2,
              color: selected ? accent : Colors.transparent,
            ),
          ),
        ),
        // As wide as its word, in a row that says how wide it may be.
        child: Align(
          alignment: Alignment.bottomCenter,
          widthFactor: 1,
          child: Text(
            tab.label,
            strutStyle: AppTypography.oneLineOf(style),
            style: style.copyWith(
              color: selected
                  ? accent
                  : tab.enabled
                  ? theme.colorScheme.onSurfaceVariant
                  : theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
              fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
            ),
          ),
        ),
      ),
    ));
  }

  Widget _footer(ThemeData theme) {
    final footerNote = this.footerNote;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (footerNote != null) ...[
            _LendsNoWidth(child: footerNote),
            if (actions.isNotEmpty) const SizedBox(height: 8),
          ],
          if (_spreads)
            _spreadActions()
          else if (actions.isNotEmpty)
            Row(
              children: [
                for (final (i, action) in _laidActions.indexed) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(child: AppWindowActionButton(action)),
                ],
              ],
            ),
        ],
      ),
    );
  }

  /// The spread footer ([leadingActions]): the left end, what lies between,
  /// the right end — on one row where they fit, on two where they do not
  /// ([_SpreadFooter]).
  Widget _spreadActions() => _SpreadFooter(
    leading: leadingActions.length,
    betweenLeast: footerBetweenLeast,
    children: [
      for (final action in leadingActions) AppWindowActionButton(action),
      footerBetween ?? const SizedBox.shrink(),
      for (final action in _laidActions) AppWindowActionButton(action),
    ],
  );
}

/// A window's body that scrolls when it outgrows it, landed on whole device
/// pixels wherever it is scrolled to ([DeviceGridScrollBody]).
class _ScrolledBody extends StatefulWidget {
  const _ScrolledBody({required this.child});

  final Widget child;

  @override
  State<_ScrolledBody> createState() => _ScrolledBodyState();
}

class _ScrolledBodyState extends State<_ScrolledBody> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: _controller,
    child: DeviceGridScrollBody(
      controller: _controller,
      axisDirection: AxisDirection.down,
      child: widget.child,
    ),
  );
}

/// [actions] with the window opening on the one that does what it asks —
/// its emphasized action, or its only way out — so Enter presses it with
/// no Tab first ([AppWindow.opensOnItsYes]).
///
/// 🗣️F-479-Q1 (유저 2026-10-27): 「「삭제」 — 창이 묻는 일을 하는 강조
/// 버튼」 (Clip Studio's confirm windows open the same way) — the cost
/// they took: a stray Enter deletes. ⚠️A window with none emphasized opens
/// on nothing: a choice among equals, or a question whose yes throws work
/// away — that one wears [AppWindowActionEmphasis.danger]
/// (`ConfirmChoice.emphasis`) and is never opened on (F-479-Q2, 유저
/// 2026-10-27: 「닫기 창은 「저장」을 강조 버튼으로 — Enter = 저장하고
/// 닫기」 — the file-replace and media-remove windows open on none, and the
/// exit gate opens on its Save, the answer that keeps the work). F-638
/// (유저 2026-12-03): 「그때 말한 닫기창만 예외인건 그대로」 — that stands,
/// for every window now. ↩️It was the confirm windows' alone
/// (`AppConfirmDialog`).
List<AppWindowAction> _openingOnItsYes(List<AppWindowAction> actions) {
  final emphasized = [
    for (final action in actions)
      if (action.emphasis == AppWindowActionEmphasis.primary) action,
  ];
  final yes = switch ((emphasized, actions)) {
    ([final one], _) || (_, [final one]) => one,
    _ => null,
  };
  return [
    for (final action in actions)
      if (identical(action, yes)) action.focused else action,
  ];
}

/// the-movie-rate-window-buttons-overflow-their-words (검증 2026-11-26,
/// 윈도 · 일본어): the movie rate window's four answers, split evenly over
/// the width its count gave it, broke onto two and three lines. A window
/// handed a width takes at least that, and as much more as its footer's
/// actions need to say their words on one line ([AppWindow.width]) — what
/// the footer alone asks: nothing else in the window lends its width
/// ([_LendsNoWidth]), or a sentence on one line would be the window's
/// width. A window sized between its least and most stands as it did.
class _WideEnoughForItsWords extends StatelessWidget {
  const _WideEnoughForItsWords({required this.widens, required this.child});

  final bool widens;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      widens ? IntrinsicWidth(child: child) : child;
}

/// A part of a window that asks no width of it ([_WideEnoughForItsWords]):
/// laid out at whatever width the window takes, it says none of its own —
/// nor a height for one, which the column asks of its parts as it weighs
/// its width: what it holds is never asked, so a LayoutBuilder in a body
/// (the export window's) is never asked what it cannot say.
class _LendsNoWidth extends SingleChildRenderObjectWidget {
  const _LendsNoWidth({required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLendsNoWidth();
}

class _RenderLendsNoWidth extends RenderProxyBox {
  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  double computeMinIntrinsicHeight(double width) => 0;

  @override
  double computeMaxIntrinsicHeight(double width) => 0;
}

/// the-import-window-footer-overflows-on-a-phone (저장 2026-12-03, 폰 420 ·
/// 한국어): a spread footer's two ends ran off a phone on one row — the
/// window widens to say its words ([_WideEnoughForItsWords]) only as far as
/// the screen lets it — and the import window's 「임포트」 was cut away.
///
/// 🗣️-Q1 (유저 2026-12-03): 「두 줄로 쌓기」, 「행/열 느낌 유지하면서 줄
/// 쌓도록.」 Where the ends do not fit one row, the left end takes the top
/// row and the right end the bottom one, each from the side it held, and
/// the buttons of both rows stand in the same columns: as many as the
/// longer end has, splitting the width evenly, as a footer with no ends
/// splits it. The cells no button takes are what lies between. ⚠️Where the
/// ends fit, the row is as it was.
///
/// 🗣️-Q2 (유저 2026-12-04), of that and of each end at its own width:
/// 「같은 칸에 줄 맞춤」 — 「첫번째 사진대로 맞음. 파일추가랑 취소랑
/// 세로로 정렬된느낌」. ⛔So the two rows are never laid at the buttons'
/// own widths: the columns are what the note asked for.
///
/// 🚨What lies between is never left less than it says its words in
/// ([betweenLeast]): it stands above the ends then, on a row of its own as
/// tall as theirs (card the-export-windows-result-is-one-letter-on-an-
/// upright-phone, 저장 · 공통 2026-12-24) — 🔬on a phone 360 wide, upright
/// at 100%, the export window's two buttons leave it 101 to 148px, for a
/// sentence of 218 to 433.
///
/// ⚠️Laid out by a render object, not a [LayoutBuilder]: the window asks
/// its footer how wide it is on one row ([_WideEnoughForItsWords]), which a
/// LayoutBuilder cannot say.
class _SpreadFooter extends MultiChildRenderObjectWidget {
  const _SpreadFooter({
    required this.leading,
    required this.betweenLeast,
    required super.children,
  });

  /// How many of the children are the left end. The one after them is
  /// what lies between, and the rest are the right end.
  final int leading;

  /// The least width of what lies between ([AppWindow.footerBetweenLeast]).
  final double betweenLeast;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSpreadFooter(leading, betweenLeast);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSpreadFooter renderObject,
  ) => renderObject
    ..leading = leading
    ..betweenLeast = betweenLeast;
}

class _SpreadFooterParentData extends ContainerBoxParentData<RenderBox> {}

/// Where one child of a spread footer stands: its row, its left edge and
/// its width.
typedef _Cell = ({RenderBox child, int row, double x, double width});

class _RenderSpreadFooter extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SpreadFooterParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SpreadFooterParentData> {
  _RenderSpreadFooter(this._leading, this._betweenLeast);

  static const double _gap = 8;

  int get leading => _leading;
  int _leading;
  set leading(int value) {
    if (value == _leading) return;
    _leading = value;
    markNeedsLayout();
  }

  double get betweenLeast => _betweenLeast;
  double _betweenLeast;
  set betweenLeast(double value) {
    if (value == _betweenLeast) return;
    _betweenLeast = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SpreadFooterParentData) {
      child.parentData = _SpreadFooterParentData();
    }
  }

  ({List<RenderBox> left, RenderBox between, List<RenderBox> right})
  get _ends {
    final all = getChildrenAsList();
    return (
      left: all.sublist(0, _leading),
      between: all[_leading],
      right: all.sublist(_leading + 1),
    );
  }

  static double _said(RenderBox button) =>
      button.getMaxIntrinsicWidth(double.infinity);

  /// How wide the footer is on one row: every button at its own width with
  /// a gap on its inner side, and what lies between at none.
  double get _oneRow {
    final (:left, between: _, :right) = _ends;
    return [...left, ...right].fold(0.0, (sum, b) => sum + _said(b) + _gap);
  }

  /// The one thing the window asks of its footer ([_WideEnoughForItsWords])
  /// — no height, nor a least width: it asks none of the rest of itself
  /// ([_LendsNoWidth]).
  @override
  double computeMaxIntrinsicWidth(double height) => _oneRow;

  @override
  void performLayout() {
    final width = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : _oneRow;
    final cells = _cellsIn(width);
    final sizes = [
      for (final cell in cells)
        ChildLayoutHelper.layoutChild(
          cell.child,
          BoxConstraints.tightFor(
            width: cell.width,
          ).copyWith(maxHeight: constraints.maxHeight),
        ),
    ];
    // Every row as tall as the tallest: what stands on a row of its own
    // may say a line more later.
    final tall = sizes.fold(0.0, (most, size) => math.max(most, size.height));
    for (final (i, cell) in cells.indexed) {
      (cell.child.parentData! as _SpreadFooterParentData).offset = Offset(
        cell.x,
        cell.row * (tall + _gap) + (tall - sizes[i].height) / 2,
      );
    }
    final last = cells.fold(0, (last, cell) => math.max(last, cell.row));
    size = constraints.constrain(Size(width, last * (tall + _gap) + tall));
  }

  /// Where each child stands in [width]: the ends on one row where they
  /// fit and on two where they do not — and above them what lies between,
  /// where they leave it less than its least.
  List<_Cell> _cellsIn(double width) {
    final cells = _oneRow <= width ? _onOneRow(width) : _onTwoRows(width);
    final between = _ends.between;
    if (cells.any(
      (cell) => cell.child == between && cell.width >= _betweenLeast,
    )) {
      return cells;
    }
    return [
      (child: between, row: 0, x: 0, width: width),
      for (final (:child, :row, :x, width: held) in cells)
        if (child != between) (child: child, row: row + 1, x: x, width: held),
    ];
  }

  /// One row: the left end from the left, the right end from the right,
  /// each button at its own width, and what lies between takes the rest.
  List<_Cell> _onOneRow(double width) {
    final (:left, :between, :right) = _ends;
    final cells = <_Cell>[];
    var from = 0.0;
    for (final button in left) {
      cells.add((child: button, row: 0, x: from, width: _said(button)));
      from += _said(button) + _gap;
    }
    var to = width;
    for (final button in right.reversed) {
      to -= _said(button);
      cells.add((child: button, row: 0, x: to, width: _said(button)));
      to -= _gap;
    }
    cells.add(
      (child: between, row: 0, x: from, width: math.max(0.0, to - from)),
    );
    return cells;
  }

  /// Two rows of the same columns: the left end in the top row's first,
  /// the right end in the bottom row's last, and what lies between in the
  /// cells left over — after the left end, or before the right end.
  List<_Cell> _onTwoRows(double width) {
    final (:left, :between, :right) = _ends;
    final columns = math.max(left.length, right.length);
    final column = math.max(0.0, (width - (columns - 1) * _gap) / columns);
    double at(int index) => index * (column + _gap);
    final firstRight = columns - right.length;
    return [
      for (final (i, button) in left.indexed)
        (child: button, row: 0, x: at(i), width: column),
      for (final (j, button) in right.indexed)
        (child: button, row: 1, x: at(firstRight + j), width: column),
      if (left.length < columns)
        (
          child: between,
          row: 0,
          x: at(left.length),
          width: width - at(left.length),
        )
      else
        (
          child: between,
          row: 1,
          x: 0,
          width: math.max(0.0, at(firstRight) - _gap),
        ),
    ];
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

/// One [AppWindowAction] as a window's footer draws it — public for the
/// one status line that is itself an action, the import window's 「경고
/// N가지」 (F-370-Q1): the same button, not one drawn to look like it.
class AppWindowActionButton extends StatelessWidget {
  const AppWindowActionButton(this.action, {super.key});

  final AppWindowAction action;

  @override
  Widget build(BuildContext context) => action.autofocus
      ? _OpensOnIt(builder: (node) => _built(context, node))
      : _built(context, null);

  Widget _built(BuildContext context, FocusNode? focusNode) {
    final hint = action.tooltip;
    final at = action.onPressedAt;
    final pressed = at == null ? action.onPressed : () => at(context);
    final button = _body(Theme.of(context).colorScheme, focusNode, pressed);
    return hint == null ? button : AppTooltip(message: hint, child: button);
  }

  /// What a [AppWindowActionEmphasis.second] action is filled with: the
  /// quiet action's well with the accent laid over it at 22% — 시안 ③'s
  /// `color-mix(accent 22%, backdrop)`.
  static Color secondFill(ColorScheme colorScheme) => Color.alphaBlend(
    AppColors.accent.withValues(alpha: 0.22),
    colorScheme.surfaceContainerLowest,
  );

  Widget _body(
    ColorScheme colorScheme,
    FocusNode? focusNode,
    VoidCallback? pressed,
  ) {
    final label = Text(action.label);
    return switch (action.emphasis) {
      AppWindowActionEmphasis.primary => FilledButton(
        key: action.actionKey,
        onPressed: pressed,
        focusNode: focusNode,
        child: label,
      ),
      // These two carry no border, so with one chrome fill they would be
      // invisible rectangles on the window body. A quiet action reads as a
      // well sunk into the surface — the same level every field already uses
      // — which also puts it a step BELOW the confirm rather than beside it.
      AppWindowActionEmphasis.quiet => ControlPressClaim(onPressed: pressed, child: TextButton(
        key: action.actionKey,
        onPressed: silentPress(pressed),
        focusNode: focusNode,
        style: TextButton.styleFrom(
          backgroundColor: colorScheme.surfaceContainerLowest,
          foregroundColor:
              resetWearsAccent(
                resets: action.resets,
                live: pressed != null,
              )
              ? AppColors.accent
              : null,
        ),
        child: label,
      )),
      AppWindowActionEmphasis.second => ControlPressClaim(onPressed: pressed, child: TextButton(
        key: action.actionKey,
        onPressed: silentPress(pressed),
        focusNode: focusNode,
        style: TextButton.styleFrom(
          backgroundColor: secondFill(colorScheme),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
        child: label,
      )),
      AppWindowActionEmphasis.danger => ControlPressClaim(onPressed: pressed, child: TextButton(
        key: action.actionKey,
        onPressed: silentPress(pressed),
        focusNode: focusNode,
        style: TextButton.styleFrom(
          backgroundColor: colorScheme.surfaceContainerLowest,
          foregroundColor: colorScheme.error,
        ),
        child: label,
      )),
    };
  }
}

/// The button [builder] makes with the focus node it is handed, given the
/// keyboard as its window opens — unless something in the window asked for
/// it first ([AppWindow.opensOnItsYes]).
///
/// 🚨Asked for after the frame it is built in, and once more after that
/// frame's own callbacks: a field asks only then (`EditableText`'s
/// autofocus), so the button's `autofocus` — asked for as it is built —
/// took the keyboard from every window's field (measured 12-03 on the
/// lane: a window with a field and an Apply opened on Apply). Asked last,
/// it is the window's scope's to give only if nothing took it
/// ([FocusScopeNode.autofocus]).
class _OpensOnIt extends StatefulWidget {
  const _OpensOnIt({required this.builder});

  final Widget Function(FocusNode node) builder;

  @override
  State<_OpensOnIt> createState() => _OpensOnItState();
}

class _OpensOnItState extends State<_OpensOnIt> {
  final FocusNode _node = FocusNode(debugLabel: 'the window\'s yes');

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => Future.microtask(() {
        if (mounted) {
          FocusScope.of(context).autofocus(_node);
        }
      }),
    );
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_node);
}

/// A labelled row in an [AppWindow] body: an 11px cap above the control,
/// never a floating label inside it (a floated label eats the field's own
/// height and reads as a placeholder half the time).
class AppWindowField extends StatelessWidget {
  const AppWindowField({
    super.key,
    required this.label,
    required this.child,
    this.help,
    this.emphasized = false,
  });

  /// Null stands the control alone, where the window's title already says
  /// what it takes (I-24-open-entry: 「안써도 이미 헤더랑 버튼에서
  /// 설명됨」).
  final String? label;
  final Widget child;

  /// What the field means, as a tooltip on its cap — the settings rows' law
  /// ([settingsHelpTooltip], F-2: the explanation is a tooltip, never a
  /// line of the window). Null where the cap says it on its own.
  ///
  /// 🗣️F-366 (유저 2026-10-16): 「로빙이 애초에 뭐지? 이런거 설명은 항목
  /// 헤더에 툴팁 띄워줬으면. 도착 출발 경로 이런거에도」.
  final String? help;

  /// The field the window is really about (the name being typed) — its cap
  /// takes the accent.
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    if (label == null) {
      return child;
    }
    final theme = Theme.of(context);
    final cap = theme.textTheme.labelSmall!;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 5),
          child: Align(
            alignment: Alignment.centerLeft,
            child: settingsHelpTooltip(
              help,
              Text(
                label,
                strutStyle: AppTypography.oneLineOf(cap),
                style: cap.copyWith(
                  color: emphasized
                      ? AppColors.accent
                      : theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// What Enter in the window's text fields presses ([AppWindow.enterOf]).
class _WindowEnter extends InheritedWidget {
  const _WindowEnter({required this.press, required super.child});

  final VoidCallback? press;

  @override
  bool updateShouldNotify(_WindowEnter oldWidget) => press != oldWidget.press;
}

/// A window's text field, under its cap ([AppWindowField]): typed by the
/// one law ([typedText]), and Enter in it presses the window's
/// [AppWindowAction.enters] action where the window has one — every field
/// of the window alike, none wired to the submit by hand
/// (text-fields-share-one-set-of-habits-Q1 a). A field of many lines takes
/// Enter as a line break.
class AppWindowTextField extends StatelessWidget {
  const AppWindowTextField({
    super.key,
    required this.label,
    required this.controller,
    this.fieldKey,
    this.emphasized = false,
    this.autofocus = false,
    this.enabled = true,
    this.hint,
    this.errorText,
    this.multiline = false,
    this.onChanged,
    this.onEnter,
    this.trailing,
    this.focusNode,
    this.selectAllOnFocus,
    this.keyboardType,
    this.formatters = const [],
    this.prefixText,
    this.style,
    this.textAlign = TextAlign.start,
    this.lit = false,
  });

  /// The cap; null stands the field alone ([AppWindowField.label]).
  final String? label;
  final TextEditingController? controller;
  final Key? fieldKey;
  final bool emphasized;
  final bool autofocus;
  final bool enabled;
  final String? hint;
  final String? errorText;

  /// Notes and dialogue: eight to twelve lines, Enter a line break.
  final bool multiline;
  final ValueChanged<String>? onChanged;

  /// What Enter does here in place of the window's press.
  final VoidCallback? onEnter;

  /// What stands at the field's right, as wide as it is — a file name's
  /// extension.
  final Widget? trailing;

  final FocusNode? focusNode;

  /// Whether all of the text is selected as the field is given the keyboard
  /// by no press; null as the platform has it.
  final bool? selectAllOnFocus;

  /// What a number's field has besides (`NumberPadField`): its keyboard, what
  /// it takes of what is typed ([typedText]), what stands before it in the
  /// box, and how it is written.
  final TextInputType? keyboardType;
  final List<TextInputFormatter> formatters;
  final String? prefixText;
  final TextStyle? style;
  final TextAlign textAlign;

  /// Whether the box is drawn as one the keyboard is on, with it elsewhere.
  final bool lit;

  @override
  Widget build(BuildContext context) {
    final press = onEnter ?? AppWindow.enterOf(context);
    final field = TextField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      selectAllOnFocus: selectAllOnFocus,
      autofocus: autofocus,
      enabled: enabled,
      minLines: multiline ? 8 : 1,
      maxLines: multiline ? 12 : 1,
      keyboardType: multiline ? TextInputType.multiline : keyboardType,
      style: style,
      textAlign: textAlign,
      decoration: InputDecoration(
        hintText: hint,
        errorText: errorText,
        prefixText: prefixText,
        enabledBorder: lit
            ? Theme.of(context).inputDecorationTheme.focusedBorder
            : null,
      ),
      onChanged: onChanged,
      // ⛔Enter does not let go of the keyboard — the in-place field's law
      // ([InlineEditField], F-353). A stock field lets go of it on Enter,
      // and a window Enter left open kept no field that typed: a name left
      // empty was told so, and what was typed next went nowhere till the
      // field was pressed again (🔬검증/서피스 12-15, the new cut and the
      // layer name windows). Closed, the window takes the field with it.
      onEditingComplete: () {},
      onSubmitted: press == null ? null : (_) => press(),
      inputFormatters: typedText(formatters),
    );
    final trailing = this.trailing;
    return AppWindowField(
      label: label,
      emphasized: emphasized,
      child: trailing == null
          ? field
          : Row(
              children: [
                Expanded(child: field),
                const SizedBox(width: 8),
                IntrinsicWidth(child: trailing),
              ],
            ),
    );
  }
}
