import 'package:flutter/material.dart';

import '../input/control_press_claim.dart';
import 'drag_chip.dart';
import 'owning_draggable.dart';

/// What makes a BUTTON the thing one drags — a panel's tab, and a strip's
/// button: let go of inside it, the press is its click; taken out of it, the
/// press carries [data].
///
/// 🗣️F-750 ① (유저 2026-12-24): 「패널 움직이려고 할때, 버튼의 띠를
/// 드래그하는데, 그거 말고 그냥 버튼을 드래그하는 방식으로 … 다만 드래그
/// 시작은 … 드래그해서 버튼밖으로 나가야 드래그시작 … 버튼내에서 펜업까지
/// 일어나면 클릭 … 띠 이제 필요없어지니 삭제」 · 「패널 안의 탭도 똑같이
/// 바꿈」. ↩️A band along the button's edge was the one place that lifted it:
/// the tab's since R10-⑩, so that a stray drag tore no tab off mid-click, and
/// the strip buttons' since I-147-Q1 (유저 2026-10-30). Leaving the button is
/// what keeps a tremor a click now — a place, never a distance
/// ([OwningDraggable.stillOnTheThing]).
///
/// ★Put it INSIDE the press of the button, round the whole of its face. The
/// press takes the arena on the first movement, and this asks on the first
/// move too — deeper, so it is asked first and wins for every device; the
/// press fires from the raw lift either way ([ControlPressClaim]). Over
/// nothing that takes it, a button let go of changes nothing.
class LiftingButton<T extends Object> extends StatelessWidget {
  const LiftingButton({
    super.key,
    required this.data,
    required this.chip,
    required this.child,
    this.onLifted,
  });

  /// What the button carries.
  final T data;

  /// What hangs at the pointer while it is carried — the app's one chip
  /// ([DragChip]), a line for each thing that goes.
  final List<DragChipItem> chip;

  /// Told what is carried as a lift starts, and null as it ends — dropped
  /// or not.
  final ValueChanged<T?>? onLifted;

  /// The button's face, as large as the button.
  final Widget child;

  @override
  Widget build(BuildContext context) => OwningDraggable<T>(
    data: data,
    maxSimultaneousDrags: 1,
    // The whole button, its empty room too.
    hitTestBehavior: HitTestBehavior.opaque,
    // The button this is the face of: a strip's is left where its circle is.
    stillOnTheThing: (global) => pointerIsStillOnBox(
      context.findAncestorRenderObjectOfType<PressClaim>(),
      global,
    ),
    // The avatar origin IS the pointer, so drop regions can split
    // themselves into exact before/after halves from the drag offset.
    dragAnchorStrategy: pointerDragAnchorStrategy,
    feedback: DragChip(items: chip),
    onDragStarted: () => onLifted?.call(data),
    // onDragEnd covers completion AND cancellation.
    onDragEnd: (_) => onLifted?.call(null),
    child: child,
  );
}
