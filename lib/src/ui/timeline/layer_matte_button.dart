import 'dart:async' show unawaited;

import 'package:flutter/material.dart';

import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../../models/track_matte.dart';
import '../input/control_press_claim.dart';
import '../text/app_strings.dart';
import '../theme/app_theme.dart' show AppShapes;
import '../widgets/answered_drag_chip.dart';
import '../widgets/app_icon_button.dart';
import '../widgets/drag_chip.dart';
import '../widgets/drop_verdict.dart';
import '../widgets/owning_draggable.dart';
import '../widgets/panel_flyout.dart';
import '../widgets/rail_glyph_button.dart';
import 'berth_row.dart';
import 'layer_kind_icon.dart' show layerKindIcon;

/// What a row's matte button, its list and a drag out of it ask and do —
/// each asked at the event, of the row it stands for then.
typedef LayerMatteHands = ({
  /// What the row is shown through now — null for none.
  TrackMatte? Function(LayerId row) matteOf,

  /// The rows that can lend it their shape, as its cut's stack has them.
  List<Layer> Function(LayerId row) rowsFor,

  /// The rows a press on it acts on — what a drag from its button carries.
  List<Layer> Function(LayerId pressed) carried,

  /// Shown through [lent], or through none.
  void Function(LayerId pressed, LayerId? lent) pick,

  /// What of its matte cuts it.
  void Function(LayerId pressed, {bool? byLuminance, bool? inverted}) read,

  /// The row a drag from the button stands on and can be let go on — null
  /// for none.
  ValueChanged<LayerId?> over,
});

/// The hands of a button nothing presses — a row only drawn (the folded
/// panel's), which carries the column all the same.
final LayerMatteHands idleLayerMatteHands = (
  matteOf: (_) => null,
  rowsFor: (_) => const [],
  carried: (_) => const [],
  pick: (_, _) {},
  read: (_, {byLuminance, inverted}) {},
  over: (_) {},
);

/// The track matte's glyph: half of it there, half not.
const IconData layerMatteIcon = Icons.contrast;

/// A matte being drawn out of a row's button: the row it is for — settled as
/// it lifts ([OwningDraggable.onLift]), not as the button was built.
final class LayerMatteDrag {
  late LayerId row;
}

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
    required this.isOn,
    required this.hands,
    required this.size,
  });

  /// Addresses the surface: 'timeline' | 'xsheet'.
  final String keyPrefix;
  final Layer layer;

  /// Whether the row is shown through another now.
  final bool isOn;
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

  /// The chips at the pointer: every row the link is made for (F-706).
  List<DragChipItem> _carried() => [
    for (final row in widget.hands.carried(_drag.row))
      (icon: layerMatteIcon, label: row.name),
  ];

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final size = widget.size;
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
            onLift: () => _drag.row = _row,
            dragAnchorStrategy: pointerDragAnchorStrategy,
            feedback: AnsweredDragChip(
              items: _carried,
              verdict: DropVerdictScope.maybeOf(context),
            ),
            onDragStarted: () => _drawnOut = true,
            onDragEnd: (_) => _drawnOut = false,
            child: SizedBox(
              width: size.minWidth,
              height: size.height,
              child: Icon(
                layerMatteIcon,
                size: size.iconSize,
                color: widget.isOn
                    ? colorScheme.primary
                    : colorScheme.outline.withValues(alpha: 0.45),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
