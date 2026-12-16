import 'package:flutter/widgets.dart' show SingleActivator;

import '../../services/input/modifier_keys.dart';
import 'editor_action_registry.dart';
import 'shortcut_activator_codec.dart' show isModifiersAlone;
import 'tool_modifier.dart';

/// Whether [ToolModifier] is held now — what every tool asks of its
/// meaning, in place of the key it once asked itself (F-714-Q4 a).
extension ToolModifierHeld on ToolModifier {
  /// One of the keys its row holds ([ToolModifierKeys]) is held: each of
  /// that key's modifiers, as [ModifierKeys] says — with more held or not,
  /// as the key alone always was: the subtract's held with the add's is
  /// their intersect. A row with no key is never held.
  bool get isHeld => ToolModifierKeys.of(this).any(_heldNow);
}

/// The keys each tool modifier's row holds: the shell's bindings', which
/// the shell's held keys tell ([bound] — `EditorKeyHolds`), or with none
/// told the registry's own — a canvas with no shell around it.
abstract final class ToolModifierKeys {
  /// The bindings' keys of an action, while a shell holds them.
  static List<SingleActivator> Function(String actionId)? bound;

  /// The keys [modifier]'s row holds.
  static List<SingleActivator> of(ToolModifier modifier) {
    final row = _rows[modifier]!;
    return bound?.call(row.id) ?? row.defaultActivators;
  }
}

final Map<ToolModifier, EditorActionDefinition> _rows = {
  for (final definition in editorActionDefinitions)
    ?definition.toolModifier: definition,
};

/// [key], a key of modifiers alone, held now. ⌘ stands for Ctrl where the
/// registry writes Ctrl (`ModifierKeys.isControlOrCommandPressed`), as the
/// text box's grab always read it.
bool _heldNow(SingleActivator key) =>
    isModifiersAlone(key) &&
    (!key.control || ModifierKeys.isControlOrCommandPressed) &&
    (!key.shift || ModifierKeys.isShiftPressed) &&
    (!key.alt || ModifierKeys.isAltPressed) &&
    (!key.meta || ModifierKeys.isMetaPressed);
