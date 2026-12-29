import 'effect_layout.dart';
import 'effect_parameter_spec.dart';

/// HOW A PLUGIN'S DESCRIPTION SAYS its values lie on their rows, in the app's
/// own effects' very form ([EffectLayout]): `groups` over its values, and
/// beside a value its `group`, its `look` and `when` it is read.
///
/// ```json
/// "groups": [{"id": "light", "label": "Light"}],
/// "params": [
///   {"id": "mode", "kind": "menu", …},
///   {"id": "strength", "kind": "number", …, "group": "light",
///    "look": "value", "when": {"id": "mode", "is": [1]}}
/// ]
/// ```
///
/// ⛔A word this app cannot read is as one not said, and never no plugin:
/// it is of how a value is shown, not of the project. The window that
/// installs the plugin says which (`FxPluginDescription.unreadWords`).
EffectLayout fxPluginLayoutOf(
  List<EffectParameterSpec> parameters,
  Map<String, Map<String, dynamic>> says,
  List<Map<String, dynamic>> groups,
) => EffectLayout(
  parts: [
    for (final group in groups)
      if (group case {'id': final String id, 'label': final String label})
        EffectPart(
          id,
          label: label,
          ownWords: true,
          holds: [
            for (final spec in parameters)
              if (says[spec.id]?['group'] == id) spec.id,
          ],
        ),
  ],
  looks: {
    for (final spec in parameters)
      spec.id: ?_lookOf(spec, says[spec.id]?['look']),
  },
  reads: {
    for (final spec in parameters)
      spec.id: ?_whenOf(spec, says[spec.id]?['when'], parameters),
  },
);

EffectLook? _lookOf(EffectParameterSpec spec, Object? word) =>
    switch (EffectLook.values.asNameMap()[word]) {
      final look? when look.suits(spec.unit) => look,
      _ => null,
    };

/// When [spec] is read, where another value of the plugin — a menu or a
/// checkbox — is what says so.
EffectReadWhen? _whenOf(
  EffectParameterSpec spec,
  Object? when,
  List<EffectParameterSpec> parameters,
) {
  if (when case {'id': final String id, 'is': final List<dynamic> words}) {
    final asked = parameters.where((each) => each.id == id).firstOrNull;
    if (asked != null && asked != spec && asked.holds) {
      return (id: id, words: [...words.whereType<int>()]);
    }
  }
  return null;
}
