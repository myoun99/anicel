import 'package:flutter/widgets.dart' show SingleActivator;

import '../../models/layer_effect.dart' show EffectKind;
import '../../services/persistence/settings_file.dart';
import '../../services/persistence/versioned_settings_file.dart';

import '../../services/persistence/app_support_path.dart';
import 'editor_action_registry.dart'
    show EditorActionIds, addEffectActionId, editorActionDefinitions;
import 'shortcut_activator_codec.dart';
import 'shortcut_presets.dart';
import 'touch_shortcuts.dart' show TouchGesture;

/// Loads and saves the user's shortcut settings: the preset in use, the keys
/// recorded under each preset ({preset: {actionId: [activator json]}}), the
/// presets the user made (I-107: [{id, name, base, keys}] — a build before
/// them passes the list over) and the touch gestures. Editor/app state like
/// the workspace layout: an
/// app-support JSON file; missing or corrupt files simply yield no overrides
/// (the registry defaults win).
class ShortcutSettingsStore {
  ShortcutSettingsStore({String? filePath})
    : filePath = filePath ?? defaultShortcutSettingsFilePath();

  final String filePath;

  /// Its document's name in a settings file ([shortcutPresetSettingsFile]):
  /// its file's in the settings room. ⚠️Spelled out again below on purpose —
  /// the room's scan reads the store's call as written
  /// (`settings_live_in_one_room_test`); a test holds the two together.
  static const String fileName = 'shortcut_overrides.json';

  static String defaultShortcutSettingsFilePath() =>
      appSettingsFilePath('shortcut_overrides.json');

  /// ↩️1 held ONE set of overrides ({actionId: […]}) — there was one layout,
  /// the registry's. 2 (I-63) holds a set per preset and the preset in use.
  static const int version = 2;

  /// The saved payload in THIS version's shape; null when
  /// missing/corrupt/newer.
  Future<Map<String, Object?>?> load() => loadVersionedSettings(
    filePath: filePath,
    version: version,
    fromJson: _inThisShape,
  );

  /// A version 1 document's overrides were recorded over the registry's own
  /// keys, which is the anicel preset — so that is whose they are now, and a
  /// key somebody recorded before the presets still presses what it did.
  static Map<String, Object?> _inThisShape(Map<String, dynamic> json) =>
      (json['version'] as int? ?? 0) >= version
      ? json
      : {
          ...json,
          'overrides': {ShortcutPreset.anicel.name: json['overrides']},
        };

  Future<void> save(Map<String, Object?> payload) => saveVersionedSettings(
    filePath: filePath,
    version: version,
    json: payload,
  );
}

/// The payload [ShortcutSettingsStore.save] writes: the layout [inUse], what
/// was [recorded] under each layout, the [userPresets] and the [touch]
/// gestures.
Map<String, Object?> shortcutSettingsPayload({
  required ShortcutLayout inUse,
  required Map<ShortcutLayout, Map<String, List<SingleActivator>>> recorded,
  required List<UserShortcutPreset> userPresets,
  required Map<String, TouchGesture?> touch,
}) => {
  _command: _commandHere(),
  _keyed: _keyedSinceTheRelease,
  'preset': inUse.id,
  'overrides': {
    for (final MapEntry(key: layout, value: keys) in recorded.entries)
      layout.id: _keysToJson(keys),
  },
  'presets': [for (final preset in userPresets) _presetJson(preset)],
  'touch': {
    for (final entry in touch.entries) entry.key: entry.value?.name,
  },
};

/// The actions that came with keys of their own after a public release — by
/// when people had given keys of theirs to others.
const List<String> _keyedSinceTheRelease = [
  // 1.0.2 (F-761).
  EditorActionIds.innerLayerUp,
  EditorActionIds.innerLayerDown,
];

/// Where a shortcut document names those of [_keyedSinceTheRelease] the
/// build that wrote it had.
const String _keyed = 'keyed';

/// What the actions of [_keyedSinceTheRelease] that the writer of [document]
/// knew nothing of hold over [base]'s keys, where the person had [given] one
/// of those to another action: the rest.
///
/// 🚨A key somebody gave an action presses it still, and who never uses what
/// came later sees nothing of it (관제 2027-01-01, card F-759). ↩️Both held
/// it, and the later in the registry won: a Shift+↑ recorded under 1.0.1
/// could walk the layers in a cel. ⚠️Asked of a document once: written by
/// this build it names them, and a key given since clashes as any does
/// (I-158).
Map<String, List<SingleActivator>> _lessWhatWasGiven(
  ShortcutPreset base,
  Map<String, List<SingleActivator>> given, {
  required Map<String, Object?>? document,
}) {
  final known = document?[_keyed];
  final law = ProgramKeys(given);
  final less = <String, List<SingleActivator>>{};
  for (final action in editorActionDefinitions) {
    if (!_keyedSinceTheRelease.contains(action.id) ||
        given.containsKey(action.id) ||
        known is List && known.contains(action.id)) {
      continue;
    }
    final ships = [
      for (final key in presetActivators(base, action)) platformActivator(key),
    ];
    final left = law.of(action.id, ships);
    if (left.length < ships.length) {
      less[action.id] = left;
    }
  }
  return less;
}

/// Where a shortcut document names the command key its keys were pressed
/// under ([pressedHere]).
const String _command = 'command';

/// The command key a document written HERE names.
String _commandHere() => commandIsMeta() ? 'meta' : 'ctrl';

/// How the keys a saved shortcut [document] holds are pressed HERE.
///
/// 🗣️I-142-Q8 (유저 2026-10-29): 「기기가 바뀌면 Ctrl 과 ⌘ 를 바꿔
/// 읽는다」. A document names the command key its keys were pressed under,
/// and read where the command key is the other one, each key's Ctrl and ⌘
/// trade places — as a registry default is read on each device
/// ([platformActivator]): a Ctrl+K recorded on a PC is ⌘K on a Mac.
/// ⚠️A key pressed with both trades both — the cost the question named.
/// A document that names no command key is read as pressed.
SingleActivator Function(SingleActivator) pressedHere(
  Map<String, Object?>? document,
) => switch (document?[_command]) {
  'ctrl' when commandIsMeta() => commandSwapped,
  'meta' when !commandIsMeta() => commandSwapped,
  _ => _asPressed,
};

SingleActivator _asPressed(SingleActivator activator) => activator;

/// What [payload] — [shortcutSettingsPayload]'s — holds, each key as it is
/// pressed here ([pressedHere]); null where it holds no overrides. Unknown
/// action ids ([keeps]) and malformed entries are dropped, and a preset no
/// build knows reads as the registry's own — an app update or a corrupt
/// file never breaks the bindings.
({
  List<UserShortcutPreset> userPresets,
  ShortcutLayout inUse,
  Map<ShortcutPreset, Map<String, List<SingleActivator>>> recorded,
  Map<String, TouchGesture?> touch,
})?
shortcutSettingsFromPayload(
  Map<String, Object?>? payload, {
  required bool Function(String actionId) keeps,
}) {
  final byPreset = payload?['overrides'];
  if (byPreset is! Map) {
    return null;
  }
  final pressed = pressedHere(payload);
  final userPresets = [
    if (payload?['presets'] case final List saved)
      for (final json in saved)
        ?_userPresetFromJson(
          json,
          recordedById: byPreset,
          keeps: keeps,
          document: payload,
        ),
  ];
  final inUse = payload?['preset'];
  return (
    userPresets: userPresets,
    inUse:
        userPresets.where((preset) => preset.id == inUse).firstOrNull ??
        _shippedPresetNamed(inUse),
    recorded: {
      for (final preset in ShortcutPreset.values)
        preset: switch (_shortcutKeysFromJson(
          byPreset[preset.name],
          keeps,
          pressed,
        )) {
          final held => {
            ..._lessWhatWasGiven(preset, held, document: payload),
            ...held,
          },
        },
    },
    touch: _touchGesturesFromJson(payload?['touch'], keeps),
  );
}

/// A preset of the user's as the settings write it ([_userPresetFromJson]
/// reads it back).
Map<String, Object?> _presetJson(UserShortcutPreset preset) => {
  'id': preset.id,
  'name': preset.name,
  'base': preset.base.name,
  'keys': _keysToJson(preset.ownKeys),
};

/// [preset] alone as a settings file (I-142), named [name] and pressing
/// [keys] over its [ShortcutLayout.base]'s: the shortcut store's own
/// document, holding it as one of the user's — what was recorded over it
/// among its own keys, so the file holds no overrides.
String shortcutPresetSettingsFile(
  ShortcutLayout preset, {
  required String name,
  required Map<String, List<SingleActivator>> keys,
}) => encodeSettingsFile({
  ShortcutSettingsStore.fileName: versionedSettingsDocument(
    ShortcutSettingsStore.version,
    {
      _command: _commandHere(),
      _keyed: _keyedSinceTheRelease,
      'presets': [
        _presetJson(
          UserShortcutPreset(
            id: preset.id,
            name: name,
            base: preset.base,
            keys: keys,
          ),
        ),
      ],
    },
  ),
});

/// The presets [file] holds — an action [keeps] declines dropped; null
/// where it holds none this build reads.
List<UserShortcutPreset>? shortcutPresetsInSettingsFile(
  SettingsFile file, {
  required bool Function(String actionId) keeps,
}) => readStoreDocument(
  file,
  ShortcutSettingsStore.fileName,
  version: ShortcutSettingsStore.version,
  read: (json) {
    final lifted = ShortcutSettingsStore._inThisShape(json);
    return [
      for (final preset in lifted['presets']! as List<dynamic>)
        ?_userPresetFromJson(
          preset,
          recordedById: const {},
          keeps: keeps,
          document: lifted,
        ),
    ];
  },
);

Map<String, Object?> _keysToJson(Map<String, List<SingleActivator>> keys) => {
  for (final MapEntry(key: actionId, value: activators) in keys.entries)
    actionId: [
      for (final activator in activators) singleActivatorToJson(activator),
    ],
};

/// The preset the app ships that a settings file names.
///
/// ⚠️NOT the preset an install with no file opens on (the bindings' first
/// value, Clip Studio's since I-63-Q5). A file that names no preset this
/// build knows was written over the registry's keys: before the presets,
/// or by a build whose preset this one lacks.
ShortcutPreset _shippedPresetNamed(Object? name) =>
    ShortcutPreset.named(name) ?? ShortcutPreset.anicel;

/// One of the user's presets out of its saved [json], with what was
/// recorded under it out of [recordedById], each key as [document] has it
/// pressed here ([pressedHere]); null where [json] is none. An action
/// [keeps] declines is dropped.
UserShortcutPreset? _userPresetFromJson(
  Object? json, {
  required Map<Object?, Object?> recordedById,
  required bool Function(String actionId) keeps,
  required Map<String, Object?>? document,
}) {
  final pressed = pressedHere(document);
  if (json case {
    'id': final String id,
    'name': final String name,
    'base': final Object? base,
    'keys': final Object? keys,
  }) {
    final own = _shortcutKeysFromJson(keys, keeps, pressed);
    final recorded = _shortcutKeysFromJson(recordedById[id], keeps, pressed);
    final standsOn = _shippedPresetNamed(base);
    return UserShortcutPreset(
      id: id,
      name: name,
      base: standsOn,
      keys: own,
      recorded: {
        ..._lessWhatWasGiven(
          standsOn,
          {...own, ...recorded},
          document: document,
        ),
        ...recorded,
      },
    );
  }
  return null;
}

/// One layout's keys out of their saved [json], each as it is [pressed]
/// here ([pressedHere]) — an action [keeps] declines and a malformed entry
/// dropped.
Map<String, List<SingleActivator>> _shortcutKeysFromJson(
  Object? json,
  bool Function(String actionId) keeps,
  SingleActivator Function(SingleActivator) pressed,
) => {
  for (final (actionId, listJson) in _keptEntries(json, keeps))
    if (listJson is List)
      actionId: List.unmodifiable([
        for (final activatorJson in listJson)
          if (singleActivatorFromJson(activatorJson) case final activator?)
            pressed(activator),
      ]),
};

/// The touch gestures out of their saved [json]: a gesture by its name, or
/// null for an action deliberately unbound — an action [keeps] declines
/// and a name no gesture has dropped.
Map<String, TouchGesture?> _touchGesturesFromJson(
  Object? json,
  bool Function(String actionId) keeps,
) => {
  for (final (actionId, name) in _keptEntries(json, keeps))
    if (name == null)
      actionId: null
    else if (name is String)
      actionId: ?TouchGesture.fromName(name),
};

/// The entries of a saved {actionId: …} [json] whose action [keeps] takes,
/// each by the id this build names its action ([_actionIdNow]).
Iterable<(String, Object?)> _keptEntries(
  Object? json,
  bool Function(String actionId) keeps,
) => [
  if (json is Map)
    for (final MapEntry(:key, :value) in json.entries)
      if (key is String && keeps(_actionIdNow(key)))
        (_actionIdNow(key), value),
];

/// The id this build names the action a public release saved as [saved].
///
/// 🗣️fx-color-key-opacity-Q1 (유저 2026-12-18): 「열되 컬러키만 경고로」
/// renamed the colour key's word (`EffectKind.colorKey`), and the action
/// that adds one with it — 1.0.0 saved its keys as `effect-add-colorKey`.
/// 🗣️유저 2026-12-09 (card files-open-across-versions-from-the-public-
/// release): 「파일 호환은 프로들 하는방식대로」 — a key 1.0.0 recorded
/// presses here what it pressed there, where unread it would be dropped
/// with no word.
String _actionIdNow(String saved) => switch (saved) {
  'effect-add-colorKey' => addEffectActionId(EffectKind.colorKey),
  _ => saved,
};
