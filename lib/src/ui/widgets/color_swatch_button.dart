import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../input/control_press_claim.dart';

import '../color/color_status_bar.dart' show ColorStatusBar;
import '../canvas/lent_eyedropper.dart';
import '../color/color_wheel_panel.dart' show ColorWheel;
import '../shortcuts/editor_action_icons.dart' show editorActionIcon;
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../text/app_strings.dart';
import '../text/text_measure.dart';
import '../theme/app_theme.dart';
import 'anchored_popup.dart';
import 'app_icon_button.dart' show AppIconButton;
import 'field_slider.dart';
import 'icon_button_box.dart' show AppIconButtonSize, resetWearsAccent;
import 'pill_strip.dart' show TogglePill;
import 'rail_glyph_button.dart' show RailPlateButton;
import '../repaint_props.dart';

/// The ONE color-picking control (R28 #9): a round swatch that opens the
/// shared color wheel in the shared anchored sub-window.
///
/// The user's spec: "색만 동그랗게 아이콘마냥 있고 버튼누르면 컬러휠같은
/// ui떠서 색 고를수있게." Anywhere the app needs a color chosen, it mounts
/// THIS — so the picker's look and its window behaviour are defined once.
///
/// [onChanged] fires live while the wheel is dragged; the popup keeps its
/// own working color, so the caller may rebuild underneath freely.
class ColorSwatchButton extends StatelessWidget {
  const ColorSwatchButton({
    super.key,
    required this.keyValue,
    required this.color,
    required this.onChanged,
    this.currentColorOf,
    this.defaultColor,
    this.onNone,
    this.none = false,
    this.mixed = false,
    this.keepsAlpha = false,
    this.onSettled,
    this.tooltip,
    this.hostRow,
  });

  /// Widget key string for the trigger ('canvas-paper-color-button').
  final String keyValue;

  /// The colour on the swatch, or null for 「없음」 — a real value where the
  /// host says it is one (the アフレコ box turned off), never a placeholder
  /// for 「not loaded yet」.
  final int? color;
  final ValueChanged<int> onChanged;

  /// The colour 「현재 색 반영」 copies in — the tool's own.
  ///
  /// A callback rather than a value: it is read at the moment the popup
  /// opens, which is the only moment it means anything, and that saves
  /// every host rebuilding its swatch each time the brush colour moves.
  ///
  /// ⚠️NULL where there is no tool colour to copy — a timeline member lane
  /// is nowhere near the brush, nor is a palette's place. The button is not
  /// shown there; its ROW keeps its seat, so the wheel does not move up to
  /// fill the gap (F-640, 유저 2026-12-03: 「이 컬러휠창 쓰는 다른곳도
  /// 마찬가지임. 도구설정에서 필요한거만 보이고 사라지듯이」). ↩️It kept its
  /// own seat, dead, until then (⛔없다가 생기는 UI 금지 — the window is
  /// built once per host, so nothing pops in while it is open).
  final int Function()? currentColorOf;

  /// The colour 「초기화」 puts back: the host's own default, read where the
  /// host keeps it — 🗣️I-193 (유저 2026-12-04): 「캔버스알약에서 캔버스용지색/
  /// 페이스트보드색/배경색 바꾸는 컬러휠창에 현재색반영 오른쪽에 리셋버튼 추가.
  /// 색 기본상태로 초기화하는것」. The default state is the colour THERE: a
  /// plane that was absent comes back.
  ///
  /// Null where the host has no default to go back to — the button is not
  /// shown, as 「현재 색 반영」 is not where there is no tool colour (F-640).
  final int? defaultColor;

  /// What 「없음」 does, or null where absence is not a value here.
  ///
  /// 🚨`Q-f22-none`, 유저 답 **1번**: the box behind a name can be turned
  /// off, and the only way back to that used to be typing the word `none`
  /// into a text cell. The row is in the SHARED window rather than beside
  /// the one swatch that needs it, so the picker stays one picker.
  /// ↩️「없음이 가능한 자리에서만 눌리고, 아닌 데서는 회색으로 죽어 있음」
  /// until F-640 (유저 2026-12-03): where absence is no value the button is
  /// not shown at all.
  final VoidCallback? onNone;

  /// 🚨F-114 (유저 2026-09-15): the plane this colour paints is ABSENT —
  /// 「없음버튼 누르면 없는상태」. The face shows the slash while [color] stays
  /// the kept colour a pick or the opacity bar starts from. A host whose
  /// absence IS a null colour (the アフレコ box) leaves this false.
  final bool none;

  /// Whether [color] is only ONE of the colours this stands for — the
  /// letters a text setting speaks for, set in several (R9-rest, 유저
  /// 2026-10-06: 「섞인 값은 「—」로 보입니다」). The face wears a dash, and
  /// the window opens on [color], which is where a pick starts from.
  final bool mixed;

  /// The window closed: whatever [onChanged] was handed while it was open
  /// has come to rest.
  ///
  /// [onChanged] fires for every colour the wheel passes, and the window
  /// has no other way to say a pick is over — a host that files what was
  /// picked as ONE step (the text tool) lands it here. Null for a host that
  /// keeps every colour as it comes.
  final VoidCallback? onSettled;

  /// Whether the host keeps ALPHA — the canvas's paper, pasteboard and
  /// backdrop (F-114: 「불투명도는 체크무늬는 안되고 진짜 불투명도를
  /// 낮추는행위」). The window's opacity bar is there for it and a pick keeps
  /// the bar's alpha; everywhere else the bar is not shown (F-640 — ↩️its
  /// seat stayed, dead, until then) and a pick is opaque.
  final bool keepsAlpha;

  final String? tooltip;

  /// A row of the host's own, under the opacity row — the pasteboard's size
  /// and whether it is there, in its window (I-109). Null in every other
  /// window, which is then the window it always was.
  final Widget? hostRow;
  /// The swatch's width and height — what a row reserves for it.
  static const double diameter = 18;

  /// 🚨A CLEAR PLATE, as a list's door is ([PanelFlyoutTrigger]): its
  /// hover fills its shape under the swatch, laid on the sheet where one is
  /// ([LiveSheet]) — and the region it stands in keeps its image (card
  /// an-ink-well-repaints-its-material-for-a-hover-it-lays-no-ink-for,
  /// 2026-11-25). ↩️A [Material] and an [InkWell], whose highlight had the
  /// Material paint again: a pointer onto the canvas pill's paper,
  /// pasteboard or backdrop swatch took the pill's image again, one each.
  /// The press is the plate's: its own, scroll included, as a claim's is.
  @override
  Widget build(BuildContext context) => Builder(
    builder: (anchorContext) => RailPlateButton(
      key: ValueKey<String>(keyValue),
      tooltip: tooltip ?? '',
      onPressed: () => _open(anchorContext),
      // The app's superellipse, round as the swatch (no circular corner —
      // `app_shapes_coverage_test`).
      shape: AppShapes.container(diameter / 2),
      child: SizedBox(
        width: diameter,
        height: diameter,
        child: CustomPaint(
          painter: _SwatchPainter(color: none ? null : color, mixed: mixed),
        ),
      ),
    ),
  );

  void _open(BuildContext anchorContext) => unawaited(
    showColorPickerPopup(
      anchorContext,
      color: color,
      onChanged: onChanged,
      currentColorOf: currentColorOf,
      defaultColor: defaultColor,
      onNone: onNone,
      none: none,
      keepsAlpha: keepsAlpha,
      hostRow: hostRow,
    ).then((_) => onSettled?.call()),
  );
}

/// The swatch face: the colour, the 「없음」 diagonal, or the dash of
/// several colours at once.
///
/// ⛔A slash rather than an empty circle. Absence and 「a very dark colour」
/// are one glyph apart on this app's surfaces, and the box colour's default
/// is dark — an unfilled circle would have read as 「#202020」 to the eye.
class _SwatchPainter extends CustomPainter with RepaintOnProps {
  const _SwatchPainter({required this.color, this.mixed = false});

  final int? color;

  /// Several colours at once: the face shows none of them.
  final bool mixed;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final shown = mixed ? null : color;
    final fill = Paint()..style = PaintingStyle.fill;
    if (shown != null) {
      fill.color = Color(shown);
      canvas.drawCircle(centre, radius, fill);
    }
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = AppColors.hairline;
    canvas.drawCircle(centre, radius - 0.5, edge);
    if (shown != null) {
      return;
    }
    final inset = radius * 0.7071; // cos 45°, so the ends meet the circle
    final mark = edge..color = AppColors.textDim;
    if (mixed) {
      // The 「—」 every mixed value in the app reads as, level in the ring.
      canvas.drawLine(
        centre - Offset(inset * 0.7, 0),
        centre + Offset(inset * 0.7, 0),
        mark,
      );
      return;
    }
    // The 「no colour」 slash, corner to corner inside the ring.
    canvas.drawLine(
      centre + Offset(-inset, inset),
      centre + Offset(inset, -inset),
      mark,
    );
  }

  @override
  Object get props => (color, mixed);
}

/// Opens the shared color picker anchored to [anchorContext]'s widget.
///
/// [lead] stands at the left of the window's top row — a palette place's
/// name and its rename (F-640, 유저 2026-12-03: 「더블클릭으로 색 편집 컬러휠
/// 열면 왼쪽위에 이름이랑 편집버튼」). Null in every other window.
Future<void> showColorPickerPopup(
  BuildContext anchorContext, {
  required int? color,
  required ValueChanged<int> onChanged,
  int Function()? currentColorOf,
  int? defaultColor,
  VoidCallback? onNone,
  bool none = false,
  bool keepsAlpha = false,
  Widget? lead,
  Widget? hostRow,
}) {
  return showAnchoredPopup<void>(
    anchorContext,
    label: 'color-picker-popup',
    // Widened from 216 for the readout: R/G/B at three fixed digits each
    // plus the hex is 246 wide, and the bar keeps those cells fixed on
    // purpose (a readout that reflows while you drag cannot be watched).
    // So the WINDOW gives way, not the numbers — and under a larger OS text
    // size the readout needs more than 248, so it gives way further. The
    // top row's words are given way to by the same law: 「현재 색 반영」 and
    // 「초기화」 beside it (I-193) on one line each.
    width: [
      248.0,
      ColorStatusBar.naturalWidthIn(anchorContext),
      _ColorPickerBodyState._actionsWidthIn(
        anchorContext,
        useCurrent: currentColorOf != null,
        reset: defaultColor != null,
      ),
    ].reduce(math.max),
    // The wheel, the action row above it and the readout below it. Grown
    // by the readout's own height when it arrived, so the wheel keeps the
    // 180 it was drawn at.
    height:
        252 +
        (_noneRowShows(keepsAlpha: keepsAlpha, onNone: onNone)
            ? _noneRowHeight
            : 0) +
        (hostRow == null ? 0 : _noneRowHeight) +
        ColorStatusBar.heightIn(anchorContext),
    passesBy: LentEyedropper.reaches,
    builder: (context, _) => _ColorPickerBody(
      initialColor: color,
      onChanged: onChanged,
      currentColorOf: currentColorOf,
      defaultColor: defaultColor,
      onNone: onNone,
      none: none,
      keepsAlpha: keepsAlpha,
      lead: lead,
      hostRow: hostRow,
    ),
  ).whenComplete(LentEyedropper.putDown);
}

/// The 「없음」 row's own height, counted into the window so the wheel keeps
/// the 180 it was drawn at rather than being squeezed by a row below it —
/// and a host's row under it ([ColorSwatchButton.hostRow]) as tall.
const double _noneRowHeight = 28;

/// Whether the opacity and 「없음」 row holds anything: the bar where the
/// host keeps alpha, the button where absence is a value.
bool _noneRowShows({required bool keepsAlpha, required VoidCallback? onNone}) =>
    keepsAlpha || onNone != null;

/// The top row's seat: one line of its words, or the rename beside a
/// palette place's name — grown under the OS text size
/// (text-scale-fixed-height-bars, 유저 2026-09-18), so the wheel stands at
/// one height whatever the row holds.
double _headHeightIn(BuildContext context) =>
    AppIconButtonSize.micro.height +
    TextMeasure(
      context,
      AnchoredPopupText.title,
    ).lineGrowthOf(TextMeasure.everyScript);

class _ColorPickerBody extends StatefulWidget {
  const _ColorPickerBody({
    required this.initialColor,
    required this.onChanged,
    required this.currentColorOf,
    required this.defaultColor,
    required this.onNone,
    required this.none,
    required this.keepsAlpha,
    required this.lead,
    required this.hostRow,
  });

  final int? initialColor;
  final ValueChanged<int> onChanged;
  final int Function()? currentColorOf;
  final int? defaultColor;
  final VoidCallback? onNone;
  final bool none;
  final bool keepsAlpha;
  final Widget? lead;
  final Widget? hostRow;

  @override
  State<_ColorPickerBody> createState() => _ColorPickerBodyState();
}

class _ColorPickerBodyState extends State<_ColorPickerBody> {
  /// The wheel's own colour. A swatch opened on 「없음」 has none, so the
  /// wheel starts where the app's other pickers start rather than on a
  /// colour nobody chose.
  late HSVColor _hsv = HSVColor.fromColor(
    Color(widget.initialColor ?? 0xFF808080),
  );

  /// The alpha every colour this window emits carries: the kept colour's
  /// own where the host keeps alpha, opaque everywhere else.
  late int _alpha = _alphaOf(widget.initialColor ?? 0xFFFFFFFF);

  /// Whether the window still reads the plane as absent. The host's none
  /// goes the moment this window emits a colour, but the window was built
  /// with the value it opened on, so it keeps its own.
  late bool _none = widget.none;

  void _apply(HSVColor next) {
    setState(() {
      _hsv = next;
      _none = false;
    });
    _emit();
  }

  void _setOpacity(double opacity) {
    setState(() {
      _alpha = (opacity * 255).round();
      _none = false;
    });
    _emit();
  }

  /// The host's default, colour and opacity both, and the plane there
  /// ([ColorSwatchButton.defaultColor]).
  void _reset(int argb) {
    setState(() {
      _hsv = HSVColor.fromColor(Color(argb));
      _alpha = _alphaOf(argb);
      _none = false;
    });
    _emit();
  }

  /// Whether 「초기화」 would change anything: the plane absent, or another
  /// colour than [argb] shown — what it can be pressed for, and lit for
  /// ([resetWearsAccent], I-176).
  bool _wouldReset(int argb) =>
      _none ||
      _emitted !=
          HSVColor.fromColor(
            Color(argb),
          ).toColor().withAlpha(_alphaOf(argb)).toARGB32();

  /// The alpha [argb] keeps in this window: its own where the host keeps
  /// alpha, opaque everywhere else.
  int _alphaOf(int argb) => widget.keepsAlpha ? argb >>> 24 : 0xFF;

  // Opaque unless the host keeps alpha. This read 「Opaque: these are
  // surfaces (paper, pasteboard), never stencils」 until F-114 (유저
  // 2026-09-15) put a REAL opacity on those very surfaces: the canvas's
  // three planes keep the bar's alpha, and every other host is still a
  // surface that must not turn into a stencil.
  int get _emitted => _hsv.toColor().withAlpha(_alpha).toARGB32();

  void _emit() => widget.onChanged(_emitted);

  @override
  Widget build(BuildContext context) {
    final currentColorOf = widget.currentColorOf;
    // ⛔No `Material` of its own (R4 #8). It drew elevation 8 where the two
    // other anchored windows drew 6 — one window in three costumes, until a
    // fourth arrived with none.
    // 🚨F-23 (유저 2026-08-24): 「지금 캔버스패널 색 선택시 왼쪽위에
    // **캔버스라고 써있거나 하는데, 그거 그냥 제거. 안뜨도록.** 오른쪽에도
    // **선택된 색 보여주는것도 어차피 버튼자체가 색 보여주는거니까 겹치니
    // 삭제.** 대신 해당 위치에 **현재 색 반영** 이라는 버튼 추가 … 그리고
    // 아래에 컬러 패널처럼 **hex나 RGB있는거 그대로 로직 재사용**」.
    //
    // ⛔The title and the preview both said something the trigger already
    // says — you pressed a swatch of this colour, so the window naming it
    // and echoing it were two labels for what your finger is still on.
    //
    // ★The header ROW stays and only its contents change, which is the
    // standing rule: the wheel must not jump up the window when there is
    // nothing to put above it.
    //
    // 🚨THE READOUT IS NOT INSIDE THE MARGIN (유저 2026-08-26: 「공통
    // 색선택창, 바탕색이나 **아래 디자인**이나 전체적으로 컬러휠패널이랑
    // **너무다름. 최대한 통일화**」). [ColorStatusBar] paints its own
    // background and a top border because it is a FOOTER — that is how
    // `ColorPickerPanel` mounts it, edge to edge under the picker. Wrapped
    // in the window's margin it became a floating grey patch with a stray
    // line over it, which is exactly the difference the user was pointing
    // at. So the margin belongs to the content above it, and the bar spans
    // the window like it spans the panel.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: AnchoredPopupText.bodyPadding.copyWith(bottom: 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: _headHeightIn(context),
                // Each stands in an Align, which hands it no more than the
                // row has: 「Use current color」 nearly fills 248 alone, so
                // the window widens for it and 「초기화」 together
                // ([_actionsWidthIn]).
                child: Row(
                  children: [
                    if (widget.lead case final lead?) ...[
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: lead,
                        ),
                      ),
                      // The name keeps all the row but these.
                      ..._actions(currentColorOf),
                    ] else
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: _actions(currentColorOf),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: AnchoredPopupText.titleGap),
              SizedBox(
                height: 180,
                child: ColorWheel(
                  key: const ValueKey<String>('color-picker-wheel'),
                  hsv: _hsv,
                  onChanged: _apply,
                ),
              ),
              if (_noneRowShows(
                keepsAlpha: widget.keepsAlpha,
                onNone: widget.onNone,
              ))
                SizedBox(height: _noneRowHeight, child: _noneRow()),
              if (widget.hostRow case final row?)
                SizedBox(height: _noneRowHeight, child: row),
            ],
          ),
        ),
        // The colour window's own readout, unchanged — 「그대로 로직
        // 재사용」. Typing a hex or a channel here moves the wheel,
        // because both write the same colour.
        ColorStatusBar(
          key: const ValueKey<String>('color-picker-status'),
          color: _hsv.toColor().toARGB32(),
          onColorChanged: (argb) => _apply(HSVColor.fromColor(Color(argb))),
        ),
      ],
    );
  }

  /// 🚨A ROW OF ITS OWN, UNDER THE WHEEL — which is what `Q-f22-none` 답 1번
  /// actually says: 「색상환과 「현재 색 반영」이 있는 그 창 **아래**에
  /// 「없음」 버튼이 **한 줄 더** 생깁니다」.
  ///
  /// ⛔It spent one CI run beside 「현재 색 반영」 instead, because that read
  /// as the tidier layout. The window overflowed by 100px and the striped
  /// overflow bar went up in twelve tests — 「Use current color」 alone very
  /// nearly fills 248. **The drawn design was right and the tidier one was
  /// not mine to substitute** ([[build-what-was-drawn]]).
  ///
  /// 🗣️F-640 (유저 2026-12-03): 「색 편집 컬러휠창, 불투명도랑 있음버튼 이
  /// 창에선 쓸모없으니 그냥 안보이게. 이 컬러휠창 쓰는 다른곳도 마찬가지임.
  /// 도구설정에서 필요한거만 보이고 사라지듯이」. So the bar shows where the
  /// host keeps alpha and the button where absence is a value; with neither,
  /// the row is not there and the window is that much shorter. Still ONE
  /// window: what it shows is what its host already hands it — no flag of
  /// its own.
  ///
  /// ↩️THE SEAT IS ALWAYS THERE, live or dead (유저 2026-08-26: 「none버튼
  /// 신설해서 **캔버스알약쪽이랑 멤버쪽에 존재하도록**」, and 없다가 생기는
  /// UI 금지) — until F-640 above. The window is one window; a row that
  /// appears only on member lanes would make it two.
  ///
  /// 🚨F-114 (유저 2026-09-15) puts the OPACITY bar in this row: 「버튼 있는
  /// 열에서, 왼쪽정렬로 불투명도 슬라이더가 존재하고, 오른쪽에 공간 남겨놔서
  /// 거기다가 없음버튼. 없음버튼누르면 불투명도쪽 비활성화시킴. 불투명도쪽
  /// 조절은 가능해서 조절하면 활성화색되면서 조절」. So 「없음」 no longer
  /// closes the window: it dims the bar in place, the bar stays draggable, and
  /// a drag lights it and brings the plane back. ↩️The bar's seat was dead
  /// where the host keeps no alpha, the way the button's was where none is
  /// no value — until F-640 above.
  ///
  /// 🗣️F-425 (유저 2026-10-21): 「없음버튼 누르면 없음인데, 애초에 있는
  /// 상태는 글자 있음, 강조색으로. 즉 누를때마다 토글이란느낌. 기존에
  /// 누를때마다 글자색이나 색 변경하는거 버튼 있으니 공용/통일」. So the
  /// button is the shared yes/no [TogglePill]: lit 「있음」 while the plane
  /// is there, plain 「없음」 once it is not, and a press on 「없음」 brings
  /// the plane back in the colour and opacity this window holds — the ones
  /// it was before.
  Widget _noneRow() {
    final onNone = widget.onNone;
    final keepsAlpha = widget.keepsAlpha;
    return Row(
      children: [
        if (keepsAlpha)
          Expanded(
            child: FieldSlider.opacity(
              key: const ValueKey<String>('color-picker-opacity'),
              value: _alpha / 255,
              onChanged: _setOpacity,
              restingAccent: _none ? AppColors.textDim : null,
            ),
          )
        else
          // The button alone keeps the right, where it stands beside the bar.
          const Spacer(),
        if (onNone != null) ...[
          if (keepsAlpha) const SizedBox(width: 8),
          TogglePill(
            keyValue: 'color-picker-none',
            on: !_none,
            words: (
              on: AppText.strings.colorPresent,
              off: AppText.strings.colorNone,
            ),
            onChanged: (present) {
              if (present) {
                setState(() => _none = false);
                _emit();
              } else {
                onNone();
                setState(() => _none = true);
              }
            },
          ),
        ],
      ],
    );
  }

  /// 스포이트, in every colour window ([LentEyedropper], I-235-Q1): lit while it is the tool in hand, and a
  /// press again puts it down. Dim where no canvas is there to pick from.
  Widget _eyedropper() => ValueListenableBuilder<bool>(
    valueListenable: LentEyedropper.out,
    builder: (context, out, _) => AppIconButton(
      keyValue: 'color-picker-eyedropper',
      tooltip: AppText.strings.toolEyedropper,
      icon: Icon(editorActionIcon(EditorActionIds.toolEyedropper)),
      size: AppIconButtonSize.micro,
      isSelected: out,
      onPressed: !LentEyedropper.canLend
          ? null
          : out
          ? LentEyedropper.putDown
          : () => LentEyedropper.takeUp(
              (argb) => _apply(HSVColor.fromColor(Color(argb))),
            ),
    ),
  );

  /// The top row's buttons, left to right: 스포이트, 「현재 색 반영」 where
  /// there is a tool colour, and 「초기화」 right of it where the host has a default
  /// (🗣️I-193 「현재색반영 오른쪽에 리셋버튼」).
  List<Widget> _actions(int Function()? currentColorOf) => [
    _eyedropper(),
    if (currentColorOf != null)
      _action(
        keyValue: 'color-picker-use-current',
        label: AppText.strings.colorUseCurrent,
        onPressed: () => _apply(HSVColor.fromColor(Color(currentColorOf()))),
      ),
    if (widget.defaultColor case final argb?)
      _action(
        keyValue: 'color-picker-reset',
        label: AppText.strings.commonReset,
        resets: true,
        onPressed: _wouldReset(argb) ? () => _reset(argb) : null,
      ),
  ];

  /// The top row's words laid out in full on one line each, the eyedropper
  /// and the window's margins included — what the window must at least give them
  /// ([showColorPickerPopup]).
  static double _actionsWidthIn(
    BuildContext context, {
    required bool useCurrent,
    required bool reset,
  }) {
    // In the face a TextButton resolves for itself, as the comma button
    // reads it: the theme's, else M3's labelLarge (a theme that names none
    // still draws it, letter spacing and all).
    final face =
        TextButtonTheme.of(context).style?.textStyle?.resolve(const {}) ??
        Theme.of(context).textTheme.labelLarge;
    final words = TextMeasure(context, face ?? const TextStyle());
    return AnchoredPopupText.bodyPadding.horizontal +
        AppIconButtonSize.micro.maxWidth +
        [
          if (useCurrent) AppText.strings.colorUseCurrent,
          if (reset) AppText.strings.commonReset,
        ].fold(
          0.0,
          (sum, label) =>
              sum + words.size(label).width + _actionPadding.horizontal,
        );
  }

  static const EdgeInsets _actionPadding = EdgeInsets.symmetric(
    horizontal: 8,
  );

  /// A word button of the window's — lit by the reset law where it
  /// [resets] ([resetWearsAccent], I-176), dim and taking no press where
  /// [onPressed] is null.
  Widget _action({
    required String keyValue,
    required String label,
    required VoidCallback? onPressed,
    bool resets = false,
  }) {
    return ControlPressClaim(
      onPressed: onPressed,
      child: TextButton(
        key: ValueKey<String>(keyValue),
        onPressed: silentPress(onPressed),
        style: TextButton.styleFrom(
          foregroundColor:
              resetWearsAccent(resets: resets, live: onPressed != null)
              ? AppColors.accent
              : null,
          minimumSize: Size.zero,
          padding: _actionPadding,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Text(label),
      ),
    );
  }
}
