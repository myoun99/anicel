import 'package:flutter/material.dart';

import 'editor_action_registry.dart';
import 'editor_shortcut_bindings.dart';

/// THE SHELL'S KEY ROAD: the bindings a key is read against, the held keys
/// (I-15 — 「이동」 on Space, the eyedropper's Alt) and the funnel a bound
/// key runs into.
typedef EditorKeyRoad = ({
  EditorShortcutBindings bindings,
  KeyEventResult Function(KeyEvent event) onHoldKey,
  void Function(String actionId) invoke,
});

/// The bound keys over [child]: the bindings' map through
/// [EditorShortcutManager] — a held key first, bare letters standing down
/// while a text field has focus — and every key it binds into the road's
/// funnel, which [admits].
///
/// 🗣️ONE for the shell and a window over it (I-127, 유저 2026-10-25: 「도구
/// 단축키 통해서 변경하든 변경가능하게 … 물론 언두도 가능」): a dialog's route
/// is no child of the shell, so a key pressed in it never reaches the
/// shell's layer — the window lays the same one round itself.
class EditorKeyFunnel extends StatelessWidget {
  const EditorKeyFunnel({
    super.key,
    required this.road,
    this.enabled = true,
    this.admits,
    required this.child,
  });

  final EditorKeyRoad road;

  /// False stands every key and hold down — the window takes none while
  /// it runs: a bound key stops here and runs nothing, and goes on to none
  /// of the window's own keys either (I-153-Q2: an export under way moves
  /// no list).
  final bool enabled;

  /// Which bound actions reach the funnel; null lets every one through.
  final bool Function(String actionId)? admits;

  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: road.bindings,
    builder: (context, child) => Shortcuts.manager(
      manager: EditorShortcutManager(
        shortcuts: road.bindings.shortcuts,
        onHoldKey: enabled ? road.onHoldKey : null,
      ),
      child: Actions(
        actions: {
          EditorActionIntent: _TheRoad(
            takes: (actionId) =>
                !enabled || (admits?.call(actionId) ?? true),
            runs: enabled ? road.invoke : (_) {},
          ),
        },
        child: child!,
      ),
    ),
    child: child,
  );
}

/// The funnel's one action: a bound key [takes] stops here and [runs]; one
/// it does not is no action here, and the key goes on as if nothing bound
/// it — to the app's own keys, Enter pressing the button the keyboard is
/// on. The held keys are not this road's
/// ([EditorKeyRoad.onHoldKey]) and go first: 🗣️-Q1 = move (유저
/// 2026-12-17 「Space 는 이동 — Enter 만 버튼」) — with the keyboard on a
/// button, Space held is the pan and the button is pressed by Enter;
/// F-450-Q1's 「Space 로 눌린다」 gives way where the editor's keys are laid.
///
/// 🔬a-focused-button-is-not-pressed-by-enter-or-space (검증/서피스 12-17,
/// F-718 ③): with the keyboard on the export window's 出力, Enter pressed
/// nothing. Enter is 확정, an action the window does not admit, and the
/// action answered every key it was bound to as taken — so the key stopped
/// here, did nothing, and never reached the button. 🗣️F-450 · F-450-Q1
/// (유저 2026-10-23: 「통일 — 아이콘 버튼도 Enter · Space 로 눌린다」) and
/// F-479 (the window opens with the keyboard on its yes, 「엔터로 닫기
/// 눌러지게」) say the button is pressed. 「A key of the editor's panels
/// stands behind the window」 (I-127) was never that it is eaten.
final class _TheRoad extends Action<EditorActionIntent> {
  _TheRoad({required this.takes, required this.runs});

  final bool Function(String actionId) takes;
  final void Function(String actionId) runs;

  @override
  bool isEnabled(EditorActionIntent intent) => takes(intent.actionId);

  @override
  Object? invoke(EditorActionIntent intent) {
    runs(intent.actionId);
    return null;
  }
}
