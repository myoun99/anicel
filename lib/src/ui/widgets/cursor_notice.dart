import 'dart:async';

import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// The app's shared "why nothing happened" channel (R26 #35/#13).
///
/// A refused action — drawing where no cel exists, switching to the
/// transform tool with nothing to transform — says so RIGHT WHERE the
/// user is looking, for about a second, and then disappears. Refusals
/// never open dialogs and never mutate anything.
///
/// The controller is UI-free on purpose: call sites just say what
/// happened, and whatever [CursorNoticeOverlay] is mounted renders it.
/// Re-skinning the notice later touches the overlay alone.
class CursorNoticeController extends ChangeNotifier {
  static const Duration defaultDuration = Duration(milliseconds: 1000);

  String? _message;
  int _revision = 0;
  Timer? _timer;

  /// The live message (null = nothing showing).
  String? get message => _message;

  /// Bumps on every [show] — lets a listener restart its animation even
  /// when the same message repeats.
  int get revision => _revision;

  void show(String message, {Duration duration = defaultDuration}) {
    _message = message;
    _revision += 1;
    _timer?.cancel();
    _timer = Timer(duration, clear);
    notifyListeners();
  }

  void clear() {
    _timer?.cancel();
    _timer = null;
    if (_message == null) {
      return;
    }
    _message = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// The app-wide notice channel. Static because refusals happen deep in
/// gesture code that has no business threading a controller upward —
/// the same reasoning as the panel-flash controller.
final CursorNoticeController cursorNotices = CursorNoticeController();

/// Renders [controller]'s live message next to the pointer.
///
/// Wraps the editor body: it tracks the pointer passively (a translucent
/// [Listener] plus [MouseRegion] hover, never a gesture-arena member) so
/// the notice can appear at the cursor even when the refusal came from a
/// keyboard shortcut — in that case the last known pointer position is
/// used, falling back to the center.
class CursorNoticeOverlay extends StatefulWidget {
  CursorNoticeOverlay({
    super.key,
    required this.child,
    CursorNoticeController? controller,
  }) : controller = controller ?? cursorNotices;

  final Widget child;
  final CursorNoticeController controller;

  @override
  State<CursorNoticeOverlay> createState() => _CursorNoticeOverlayState();
}

class _CursorNoticeOverlayState extends State<CursorNoticeOverlay> {
  Offset? _pointer;

  void _track(Offset position) => _pointer = position;

  @override
  void dispose() {
    // No overlay, nothing to show: dropping the live notice also cancels
    // its timer. The channel is app-wide (and outlives any one tree), so
    // a pending timer would otherwise trip the "timer still pending"
    // invariant every widget test enforces.
    widget.controller.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) => _track(event.localPosition),
      onPointerMove: (event) => _track(event.localPosition),
      child: MouseRegion(
        opaque: false,
        hitTestBehavior: HitTestBehavior.translucent,
        onHover: (event) => _track(event.localPosition),
        child: Stack(
          children: [
            widget.child,
            Positioned.fill(
              child: IgnorePointer(
                child: ListenableBuilder(
                  listenable: widget.controller,
                  builder: (context, _) {
                    final message = widget.controller.message;
                    if (message == null) {
                      return const SizedBox.shrink();
                    }
                    return CustomSingleChildLayout(
                      delegate: _CursorNoticePlace(_pointer),
                      child: _NoticePill(
                        key: ValueKey<int>(widget.controller.revision),
                        message: message,
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Where the notice stands of the pointer at [pointer] (the middle of the
/// overlay where none was heard): over it, centred on it, and below it
/// where there is no room above — kept inside the overlay's sides.
///
/// 🗣️a-stroke-on-a-frame-with-no-cel-vanishes-without-a-word-Q1 b (유저
/// 2026-12-18): 「펜 끝 위로」 — mouse, pen and finger alike, for the
/// second it stands. ↩️It stood below-right of the pointer (R26 #35), under
/// the hand that holds a pen in the right: on the Galaxy Tab a refused
/// stroke looked to vanish without a word (검증/메인PC 12-18 17:3x).
class _CursorNoticePlace extends SingleChildLayoutDelegate {
  const _CursorNoticePlace(this.pointer);

  /// How far the notice stands off the pointer, and off the overlay's
  /// edges.
  static const double gap = 18;
  static const double margin = 8;

  final Offset? pointer;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final at = pointer ?? size.center(Offset.zero);
    final above = at.dy - gap - childSize.height;
    final top = above >= margin ? above : at.dy + gap;
    final left = at.dx - childSize.width / 2;
    return Offset(
      _within(left, size.width - childSize.width),
      _within(top, size.height - childSize.height),
    );
  }

  /// [value] kept from [margin] to [most] less [margin] — at [margin] where
  /// there is no room between.
  static double _within(double value, double most) =>
      value.clamp(margin, (most - margin).clamp(margin, double.infinity));

  @override
  bool shouldRelayout(_CursorNoticePlace oldDelegate) =>
      oldDelegate.pointer != pointer;
}

class _NoticePill extends StatelessWidget {
  const _NoticePill({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      key: const ValueKey<String>('cursor-notice-fade'),
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 90),
      builder: (context, t, child) => Opacity(opacity: t, child: child),
      child: Container(
        key: const ValueKey<String>('cursor-notice-pill'),
        constraints: const BoxConstraints(maxWidth: 240),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: ShapeDecoration(
          color: colorScheme.inverseSurface.withValues(alpha: 0.92),
          shape: AppShapes.container(AppShapes.windowRadius),
          shadows: const [
            BoxShadow(
              color: Colors.black38,
              blurRadius: 6,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          message,
          style: TextStyle(fontSize: 12, color: colorScheme.onInverseSurface),
        ),
      ),
    );
  }
}
