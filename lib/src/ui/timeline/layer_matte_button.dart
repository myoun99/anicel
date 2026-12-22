import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../input/control_press_claim.dart';
import '../text/app_strings.dart';
import '../theme/app_theme.dart' show AppShapes;
import '../widgets/app_icon_button.dart';
import '../widgets/drag_link.dart';
import '../widgets/drop_verdict.dart';
import '../widgets/owning_draggable.dart';
import '../widgets/panel_flyout.dart';
import '../widgets/rail_glyph_button.dart';
import 'berth_row.dart';
import 'layer_kind_icon.dart' show layerKindIcon;
import 'layer_matte_entrance.dart';
import 'layer_matte_link.dart';

/// The track matte's glyph: half of it there, half not.
const IconData layerMatteIcon = Icons.contrast;

/// The list a row's matte button opens: no matte, the rows that can lend
/// one, how it cuts and which side of it stays.
///
/// 🗣️fx-masks-and-mattes-Q4 (유저 2026-12-19): 「그림대로 만든다」, and
/// 「ae처럼 그 마스크버튼 안에 스샷에있는 마스크 알파 에서 루미넌스? 로
/// 바꾸는버튼이나 매트 반전버튼 두면 좋을듯?」: the last two, out while the
/// row has no matte to read.
///
/// The matte's own row is told by its colour, as the current one of every
/// list is ([PanelFlyoutItem.selected]). ⛔Not by the dot the drawing gave
/// each: the dot is a toggle's.
List<PanelFlyoutEntry> layerMatteEntries(
  LayerId row, {
  required String keyPrefix,
  required LayerMatteHands hands,
}) {
  final strings = AppText.strings;
  final matte = hands.matteOf(row);
  final rows = hands.rowsFor(row);
  final key = '$keyPrefix-layer-matte';
  return [
    PanelFlyoutHeader(strings.railMatte),
    ...<Layer?>[null, ...rows].asFlyoutValueChoices(
      current: matte == null ? null : rows.byId(matte.row),
      choiceOf: (lent) => lent == null
          ? PanelFlyoutChoice(key: '$key-none', label: strings.commonNone)
          : PanelFlyoutChoice(
              key: '$key-row-${lent.id}',
              label: lent.name,
              icon: layerKindIcon(lent.kind),
            ),
      onPicked: (lent) => hands.pick(row, lent?.id),
    ),
    const PanelFlyoutDivider(),
    (false, true).asFlyoutSwitch(
      keyValue: '$key-luminance',
      now: matte?.byLuminance ?? false,
      faceOf: (byLuminance) => byLuminance
          ? (
              label: strings.railMatteByLuminance,
              icon: Icons.wb_sunny_outlined,
            )
          : (label: strings.railMatteByAlpha, icon: Icons.opacity),
      enabled: matte != null,
      onSwitched: (byLuminance) => hands.read(row, byLuminance: byLuminance),
    ),
    PanelFlyoutItem(
      keyValue: '$key-inverted',
      label: strings.railMatteInverted,
      checked: matte?.inverted ?? false,
      enabled: matte != null,
      onSelected: () => hands.read(row, inverted: !matte!.inverted),
    ),
  ];
}

/// A row's TRACK MATTE button ([Layer.matte]): let go of inside, it opens
/// the list ([layerMatteEntries]); drawn out of, it links the row to the row
/// it is let go on (`LayerMatteEntrance`).
///
/// 🗣️유저 2026-12-19: 「ae는 버튼 드래그해서 다른 행에 두는식으로 마스크
/// 연결 가능하잖아. 그거도 두고싶음. 즉 드래그랑 일반 클릭(버튼 안에서 손
/// 떼면?) 이렇게 두가지로」 — the one button of a rail row that waits for the
/// lift ([PressFireScope] has why).
class LayerMatteButton extends StatefulWidget {
  const LayerMatteButton({
    super.key,
    required this.keyPrefix,
    required this.layer,
    required this.face,
    required this.hands,
    required this.size,
  });

  /// Addresses the surface: 'timeline' | 'xsheet'.
  final String keyPrefix;
  final Layer layer;

  /// The matte the row is shown through now — null for none.
  final LayerMatteFace? face;
  final LayerMatteHands hands;
  final AppIconButtonBox size;

  @override
  State<LayerMatteButton> createState() => _LayerMatteButtonState();
}

class _LayerMatteButtonState extends State<LayerMatteButton> {
  final LayerMatteDrag _drag = LayerMatteDrag();

  /// Whether the press became a drag: one brought back and let go inside
  /// the button is no press, however it ends (a palette's place, I-131).
  bool _drawnOut = false;

  LayerId get _row => layerIdNow(context, widget.layer.id);

  void _open() {
    if (_drawnOut) {
      return;
    }
    unawaited(
      showPanelFlyout(
        context,
        entries: layerMatteEntries(
          _row,
          keyPrefix: widget.keyPrefix,
          hands: widget.hands,
        ),
      ),
    );
  }

  /// The drag lifts out of the box at [button]: its lines are drawn from
  /// here.
  void _lift(BuildContext button) {
    _drag.row = _row;
    final rows = LayerMatteEntrance.maybeOf(button);
    final box = button.findRenderObject();
    if (rows == null || box is! RenderBox) {
      return;
    }
    _drag
      ..moved = rows.rowsMoved
      ..from = rows.buttonsOf(
        [for (final row in widget.hands.carried(_drag.row)) row.id],
        pressed: _drag.row,
        button: box.localToGlobal(box.size.center(Offset.zero)),
      );
  }

  /// The glyph — the half that is there on the other side while the matte is
  /// inverted.
  ///
  /// 🗣️F-734 (유저 2026-12-20): 「트랙매트 반전시 버튼 아이콘도
  /// 반전(강조색부분이 왼쪽인데, 오른쪽으로 둔다던가? 아니면 진짜 반전?)으로
  /// 바꼈으면좋겟음」 — one picture either way: the disc is half filled.
  Widget _glyph(ColorScheme colorScheme) {
    final face = widget.face;
    final icon = Icon(
      layerMatteIcon,
      size: widget.size.iconSize,
      color: face != null
          ? colorScheme.primary
          : colorScheme.outline.withValues(alpha: 0.45),
    );
    return face?.inverted ?? false
        ? Transform.flip(flipX: true, child: icon)
        : icon;
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final verdict = DropVerdictScope.maybeOf(context);
    return PressFireScope(
      fireOn: PressFire.upInside,
      // The drag INSIDE the claim, as a palette's place carries its colour:
      // the deeper recogniser is offered the first move first, and the claim
      // still fires from the raw lift.
      child: RailPlateButton(
        name: '${widget.keyPrefix}-layer-matte-${widget.layer.id}',
        tooltip: AppText.strings.railMatte,
        onPressed: _open,
        shape: AppShapes.control(size.height),
        child: Builder(
          builder: (button) => OwningDraggable<LayerMatteDrag>(
            hitTestBehavior: HitTestBehavior.opaque,
            // A button is stood on — a press of it opens its list — so the
            // drag starts as the pointer leaves it (F-138).
            stillOnTheThing: (global) => pointerIsStillOn(button, global),
            data: _drag,
            onLift: () => _lift(button),
            dragAnchorStrategy: pointerDragAnchorStrategy,
            // Built as the drag lifts, so what it lifted is settled.
            feedback: Builder(
              builder: (_) => DragLink(
                from: _drag.from,
                moved: _drag.moved,
                verdict: verdict,
              ),
            ),
            onDragStarted: () => _drawnOut = true,
            onDragEnd: (_) => _drawnOut = false,
            child: SizedBox(
              width: size.minWidth,
              height: size.height,
              child: _glyph(Theme.of(context).colorScheme),
            ),
          ),
        ),
      ),
    );
  }
}
