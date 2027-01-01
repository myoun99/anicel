import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/first_unused.dart';
import '../../services/input/modifier_keys.dart';
import '../../services/shortcuts/program_keymap.dart';
import '../debug/key_trace.dart';
import 'brush_actions.dart';
import 'editor_action_registry.dart';
import 'focused_text_field.dart';
import 'held_key_repeats.dart';
import 'keyboard_board.dart';
import 'lone_modifiers.dart';
import 'panel_actions.dart';
import 'sheet_arrow.dart';
import 'shortcut_activator_codec.dart';
import 'shortcut_presets.dart';
import 'shortcut_settings_store.dart';
import 'touch_shortcuts.dart';

/// The layout an install opens on ([EditorShortcutBindings.preset]).
const ShortcutLayout _startingPreset = ShortcutPreset.clipStudio;

/// A key two or more actions hold, and its holders in the registry's order
/// ([EditorShortcutBindings.keyClashes]).
typedef KeyClash = ({SingleActivator key, List<String> holders});

/// The LIVE shortcut bindings: the keys of the preset in use merged with the
/// user's persisted overrides. Notifies on every change so the app-level
/// Shortcuts map, the menu labels and the settings dialog all rebuild
/// from one source.
class EditorShortcutBindings extends ChangeNotifier {
  EditorShortcutBindings({
    this.store,
  });

  /// Null disables persistence (tests, and FLUTTER_TEST runs).
  final ShortcutSettingsStore? store;

  /// Modifiers pressed alone on the shell's road ([LoneModifiers]): heard
  /// at every key and pointer event, app-wide, by the held keys' listener
  /// (`EditorKeyHolds`) — that runs before any key reaches a focus — and
  /// read by a pressed action's key that is modifiers alone, at the key-up
  /// it was found at ([ModifiersLetGoActivator]).
  final LoneModifiers lone = LoneModifiers();

  /// Every action a key can be put on: the registry's, then the workspace's
  /// panels ([setPanelActions]) and the brush library's ([setBrushActions])
  /// as they stand.
  List<EditorActionDefinition> get definitions => _definitions;
  List<EditorActionDefinition> _definitions = editorActionsHere();
  Map<String, EditorActionDefinition> _definitionsById = {
    for (final definition in editorActionsHere()) definition.id: definition,
  };

  List<EditorActionDefinition> _panelActions = const [];
  List<EditorActionDefinition> _brushActions = const [];

  /// The brush library's rows (I-56, `brushActionsOf`) — the last of the
  /// list, changing with the library. Notifies when they are other rows.
  ///
  /// ⚠️What was recorded for a brush that is not among [actions] stays where
  /// it is and presses nothing ([isBrushActionId]).
  void setBrushActions(List<EditorActionDefinition> actions) {
    if (!_sameRows(_brushActions, actions)) {
      _brushActions = actions;
      _relist();
    }
  }

  /// The workspace's panels as rows (I-40, `panelActionsOf`) — right after
  /// the registry's, whose last category they continue. The same law as the
  /// brushes' ([isPanelActionId]).
  void setPanelActions(List<EditorActionDefinition> actions) {
    if (!_sameRows(_panelActions, actions)) {
      _panelActions = actions;
      _relist();
    }
  }

  /// Whether [rows] are the rows already [held]. What these are made from
  /// tells of every change — a group folded shut in its panel, a panel shown
  /// or hidden — and everything that shows a key listens here: rows that
  /// are what they were tell nobody.
  static bool _sameRows(
    List<EditorActionDefinition> held,
    List<EditorActionDefinition> rows,
  ) =>
      held.length == rows.length &&
      Iterable<int>.generate(rows.length).every(
        (i) =>
            held[i].id == rows[i].id &&
            held[i].label == rows[i].label &&
            held[i].brushPress == rows[i].brushPress,
      );

  void _relist() {
    _definitions = [
      ...editorActionsHere(),
      ..._panelActions,
      ..._brushActions,
    ];
    _definitionsById = {
      for (final definition in _definitions) definition.id: definition,
    };
    notifyListeners();
  }

  /// The layout the keys start from (I-63): a preset the app ships, or one
  /// of the user's ([userPresets], I-107).
  ///
  /// 🗣️I-63-Q5 (유저 2026-10-09): an install opens on 「클립 스튜디오
  /// 기반」. ↩️It opened on [ShortcutPreset.anicel] until that answer; the
  /// first words (유저 2026-10-03: 「기본값은 일반으로」) named a preset that
  /// became the two programs' ones.
  /// ⚠️Only the shortcut file tells a device in use from a new install, and
  /// a device whose keys were never changed has none — it opens here too, as
  /// the question said it would.
  ShortcutLayout get preset => _preset;
  ShortcutLayout _preset = _startingPreset;

  /// The presets the user made, in the order they were made (I-107).
  List<UserShortcutPreset> get userPresets => _userPresets;
  List<UserShortcutPreset> _userPresets = const [];

  /// What the user recorded, PER PRESET: a key recorded while one layout is
  /// in use is a change to that layout, and stays with it — a preset of the
  /// user's keeps its own ([UserShortcutPreset.recorded]).
  ///
  /// 🗣️I-63-Q6 (유저 2026-10-09): 「프리셋마다 따로 — 기록한 키는 그
  /// 프리셋의 것」. One set over
  /// every preset would carry a repair made for one program's layout (a key
  /// moved off a clash that only that layout has) into the others.
  final Map<ShortcutPreset, Map<String, List<SingleActivator>>>
  _overridesByPreset = {
    for (final preset in ShortcutPreset.values) preset: {},
  };

  /// What was recorded while [layout] was in use.
  Map<String, List<SingleActivator>> _recordedUnder(ShortcutLayout layout) =>
      switch (layout) {
        ShortcutPreset() => _overridesByPreset[layout]!,
        UserShortcutPreset(:final recorded) => recorded,
      };

  Map<String, List<SingleActivator>> get _overrides => _recordedUnder(_preset);

  /// Starts from [preset]'s keys, under whatever was recorded while it was
  /// last in use. Persists and notifies.
  void setPreset(ShortcutLayout preset) {
    if (preset == _preset) {
      return;
    }
    _preset = preset;
    _persist();
    notifyListeners();
  }

  EditorActionDefinition? definitionFor(String actionId) =>
      _definitionsById[actionId];

  /// Whether a saved entry for [actionId] is kept: an action there is, or a
  /// brush the library — a panel the workspace — may yet tell of.
  bool keeps(String actionId) =>
      definitionFor(actionId) != null ||
      isBrushActionId(actionId) ||
      isPanelActionId(actionId);

  /// The keys the preset in use was made with for [actionId].
  List<SingleActivator> defaultActivatorsFor(String actionId) =>
      _madeKeys(_preset, actionId);

  /// The keys [layout] was made with for [actionId]: its own, or the ones
  /// the preset it stands on ships the action with ([presetActivators]) as
  /// THIS platform presses them — the command modifier written as Ctrl is ⌘
  /// on a Mac or an iPad ([platformActivator]).
  List<SingleActivator> _madeKeys(ShortcutLayout layout, String actionId) {
    if (layout.ownKeys[actionId] case final own?) {
      return own;
    }
    final definition = definitionFor(actionId);
    return [
      if (definition != null)
        for (final activator in presetActivators(layout.base, definition))
          platformActivator(activator),
    ];
  }

  /// The action's LIVE activators (override or defaults). An override may
  /// be an empty list = the action is deliberately unbound.
  List<SingleActivator> activatorsFor(String actionId) =>
      _heldUnder(_preset, actionId);

  /// What [actionId] holds under [layout]: what was recorded while it was in
  /// use, or what it was made with.
  List<SingleActivator> _heldUnder(ShortcutLayout layout, String actionId) =>
      _recordedUnder(layout)[actionId] ?? _madeKeys(layout, actionId);

  /// The first live activator — what menu items show as their shortcut
  /// label; null while unbound.
  SingleActivator? primaryActivatorFor(String actionId) {
    final activators = activatorsFor(actionId);
    return activators.isEmpty ? null : activators.first;
  }

  /// Whether [event] presses a view-ZOOM action through its live keys —
  /// the question the playback gate asks for R6q3.
  bool zoomsViewOn(KeyEvent event) {
    for (final definition in definitions) {
      if (definition.zoomsView && presses(definition.id, event)) {
        return true;
      }
    }
    return false;
  }

  /// Whether [event] presses [actionId] through one of its live keys, in
  /// any of the forms [_pressedBy] names.
  ///
  /// ★THE ONE ANSWER to 「does this key press that action」: the app-level
  /// [shortcuts] map is built from the same forms, and the held keys and the
  /// playback gate ask here — so a key a layout types differently presses
  /// all three or none of them.
  ///
  /// 🚨With the modifiers AS HELD ([ModifierKeys.keyboard]): a held view
  /// key is asked again whenever they change, and on Windows a pen's move
  /// lets go of Shift in the engine's record with the key still down —
  /// Shift+Space turned into the pan under a pen (I-61). At a key that
  /// presses anything the two agree: the engine syncs to Windows first.
  ///
  /// [keyboard] stands in for the keys as held where some of the modifiers
  /// are left out — a hold is pressed with more of them held
  /// (`EditorKeyHolds`).
  bool presses(String actionId, KeyEvent event, {HardwareKeyboard? keyboard}) {
    late final held = _keysHeldAsTheyAre();
    final here = _keysOnThisMachine();
    for (final activator in activatorsFor(actionId)) {
      for (final form in _pressedBy(actionId, activator, () => held, here)) {
        if (form.accepts(event, keyboard ?? ModifierKeys.keyboard)) {
          return true;
        }
      }
    }
    return false;
  }

  /// Every action's live keys in the forms they are pressed in on [board]
  /// under [platform] — the forms [presses] asks one action's of, on the
  /// machine's board, for every action at once: what the shortcut window's
  /// keyboard drawing asks of the key-down each of its keys sends
  /// (`BoardReading`), so a key a layout types differently is coloured
  /// where it presses and nowhere else.
  ///
  /// 🚨[board] is the drawing's — the one looked at; the app's own keys
  /// are pressed on the machine's ([KeyboardBoard.ofThisMachine], 관제
  /// 2026-12-13: 「그림은 고른 배열로, 단축키 맵은 실제 배열로 법에 묻기」).
  Map<String, List<ShortcutActivator>> pressedForms({
    required KeyboardBoard? board,
    required TargetPlatform platform,
  }) {
    final held = _keysHeldAsTheyAre();
    final on = (board: board, platform: platform);
    return {
      for (final definition in definitions)
        definition.id: [
          for (final activator in activatorsFor(definition.id))
            ..._pressedBy(definition.id, activator, () => held, on),
        ],
    };
  }

  /// [activator]'s forms for [actionId] ([_formsOf]), and its forms under
  /// the OTHER command key ([otherCommandOf]) where no action holds that
  /// key as it is ([held]: every [activatorKey] some action holds).
  ///
  /// 🗣️H65 (유저 2026-11-21): 「아이패드에서 키보드 블루투스로 연결해서 쓰는데
  /// 일반키보드거든? 윈도우 기준 키보드?」, then 「뭐 설정안해도 먹히는게
  /// 편해서」 — H65-Q1 「both」: a command is pressed with Ctrl or with ⌘ on
  /// every device, and written as the device writes it
  /// ([singleActivatorLabel]). ⛔The keyboard is not asked: iPadOS tells an
  /// app nothing of a keyboard's layout — GameController shows every
  /// keyboard as one (`GCKeyboard.coalesced`), its one keyboard category is
  /// `GCProductCategoryKeyboard` (Apple's documentation, read 2026-11-21).
  /// ★A key held AS IT IS wins: ⌃K recorded on a Mac presses its own action
  /// and not the one ⌘K is — the way to give Ctrl+K a job of its own there.
  Iterable<ShortcutActivator> _pressedBy(
    String actionId,
    SingleActivator activator,
    Set<String> Function() held,
    _KeysOn on,
  ) sync* {
    yield* _formsOf(actionId, activator, on);
    final other = otherCommandOf(activator);
    if (other != null && !held().contains(activatorKey(other))) {
      yield* _formsOf(actionId, other, on);
    }
  }

  /// Every key some action holds, as it is ([activatorKey]).
  Set<String> _keysHeldAsTheyAre() => {
    for (final definition in definitions)
      for (final activator in activatorsFor(definition.id))
        activatorKey(activator),
  };

  /// How the sheet in front of the user turns the arrows (F-241) — the
  /// shell hands its flip HUD in. Null reads every arrow as the timeline
  /// does.
  SheetArrowTurn? sheet;

  /// The sheet's direction keys as the bindings stand: every key bound bare
  /// to a move that walks a way — not its one-frame step — in the order the
  /// move lists them (F-261, [SheetKeys]).
  SheetKeys get sheetKeys {
    final keysByArrow = {
      for (final arrow in SheetArrow.values) arrow: <LogicalKeyboardKey>[],
    };
    for (final definition in definitions) {
      if (definition.sheetMove case (:final arrow, fine: false)) {
        keysByArrow[arrow]!.addAll([
          for (final activator in activatorsFor(definition.id))
            if (!activator.shift &&
                !activator.control &&
                !activator.alt &&
                !activator.meta)
              activator.trigger,
        ]);
      }
    }
    return SheetKeys(keysByArrow);
  }

  /// [activator]'s pressable forms for [actionId]: a DIRECTION key of a move
  /// on the sheet ([EditorActionDefinition.sheetMove]) is matched turned,
  /// and a key that is modifiers alone is a HELD action's as they go down
  /// ([ModifiersDownActivator]) and a pressed one's as they are let go
  /// alone ([ModifiersLetGoActivator]).
  ///
  /// 🗣️F-603-Q1 (유저 2026-11-16): 「뗐을 때 — 그 사이에 다른 키나 클릭이
  /// 없었으면 발동」 — Ctrl+Z goes through Ctrl alone on its way, and only
  /// a Ctrl let go with nothing after it presses what Ctrl alone is.
  Iterable<ShortcutActivator> _formsOf(
    String actionId,
    SingleActivator activator,
    _KeysOn on,
  ) {
    if (isModifiersAlone(activator)) {
      return [
        if (definitionFor(actionId)?.hold ?? false)
          ModifiersDownActivator(activator)
        else
          ModifiersLetGoActivator(activator, lone),
      ];
    }
    final place = _turnOf(actionId, activator);
    return place == null
        ? pressableForms(activator, board: on.board, platform: on.platform)
        : [SheetTurnedActivator(activator, () => sheet, place.keys)];
  }

  /// Where [activator] of [actionId] turns: its key's place among the
  /// direction keys, or null when it does not turn.
  ({SheetKeys keys, SheetArrow arrow, int set})? _turnOf(
    String actionId,
    SingleActivator activator,
  ) {
    if (definitionFor(actionId)?.sheetMove == null) {
      return null;
    }
    final keys = sheetKeys;
    final place = keys.placeOf(activator.trigger);
    return place == null
        ? null
        : (keys: keys, arrow: place.arrow, set: place.set);
  }

  /// [activator] as it reads on the sheet in front of the user — a turned
  /// key shows the key that presses it HERE (유저 F-241: 「단축키 바뀐
  /// 상황에서 그에맞게 텍스트 내용도 변경」).
  SingleActivator shownActivatorFor(
    String actionId,
    SingleActivator activator,
  ) {
    final turn = sheet;
    final place = _turnOf(actionId, activator);
    if (turn == null || place == null) {
      return activator;
    }
    final shown = turn.sheetArrowFor(place.arrow);
    return _withTrigger(activator, place.keys.keyAt(shown, place.set));
  }

  /// [pressed], recorded for [actionId] on the sheet in front of the user,
  /// as it is kept: a turned key is kept as the timeline reads it, so it
  /// turns again on the other sheet.
  SingleActivator keptActivatorFor(
    String actionId,
    SingleActivator pressed,
  ) {
    final turn = sheet;
    final place = _turnOf(actionId, pressed);
    if (turn == null || place == null) {
      return pressed;
    }
    final kept = turn.timelineArrowFor(place.arrow);
    return _withTrigger(pressed, place.keys.keyAt(kept, place.set));
  }

  static SingleActivator _withTrigger(
    SingleActivator activator,
    LogicalKeyboardKey trigger,
  ) => SingleActivator(
    trigger,
    control: activator.control,
    shift: activator.shift,
    alt: activator.alt,
    meta: activator.meta,
  );

  bool isOverridden(String actionId) => _overrides.containsKey(actionId);

  bool isTouchOverridden(String actionId) =>
      _touchOverrides.containsKey(actionId);

  /// The app-level Shortcuts map: every live activator → the action's
  /// intent, as the keys stand and on the keyboard the machine has NOW.
  /// 🚨Asked at the key that comes ([EditorShortcutManager.keys]), never
  /// kept: the board is another once another language is chosen, and
  /// nothing tells the app so.
  ///
  /// On a conflict (one activator bound to several actions) the
  /// LAST registry entry wins here; [conflictedActionIds] surfaces the
  /// clash to the settings dialog.
  Map<ShortcutActivator, Intent> get shortcuts {
    final map = <ShortcutActivator, Intent>{};
    final held = _keysHeldAsTheyAre();
    final here = _keysOnThisMachine();
    for (final definition in definitions) {
      // A HELD action is taken on the way past (EditorKeyHolds), and a tool
      // modifier read by the tools (`ToolModifierHeld`) — neither is
      // dispatched as an intent.
      if (!definition.dispatched) {
        continue;
      }
      for (final activator in activatorsFor(definition.id)) {
        for (final form in _pressedBy(
          definition.id,
          activator,
          () => held,
          here,
        )) {
          map[form] = EditorActionIntent(definition.id);
        }
      }
    }
    return map;
  }

  /// Action ids whose activators collide with another action's (the
  /// settings dialog highlights them).
  Set<String> get conflictedActionIds => _conflictedIds(_keyboardKeysOf);

  /// Every key actions CLASH on ([_clashing]), with those holders in the
  /// registry's order — what the settings window names beside its warning
  /// (I-158).
  List<KeyClash> get keyClashes => [
    for (final MapEntry(key: at, value: holders)
        in _holdersByKey(_keyboardKeysOf).entries)
      if (_clashing(holders) case final clashing when clashing.isNotEmpty)
        (
          key: activatorsFor(
            clashing.first,
          ).firstWhere((activator) => activatorKey(activator) == at),
          holders: clashing,
        ),
  ];

  Iterable<String> _keyboardKeysOf(String actionId) =>
      activatorsFor(actionId).map(activatorKey);

  /// Every action id that CLASHES with another on one of its [keysOf] keys
  /// ([_clashing]).
  Set<String> _conflictedIds<K>(
    Iterable<K> Function(String actionId) keysOf,
  ) => {
    for (final ids in _holdersByKey(keysOf).values) ..._clashing(ids),
  };

  /// Those of [holders] — the actions holding one key — that clash with
  /// another of them ([EditorActionDefinition.clashesOnOneKeyWith]): a tool
  /// modifier sharing its key with a hold is none (F-714-Q4).
  List<String> _clashing(List<String> holders) => [
    for (final id in holders)
      if (holders.any((other) => other != id && _clash(id, other))) id,
  ];

  bool _clash(String a, String b) {
    final first = definitionFor(a);
    final second = definitionFor(b);
    return first == null ||
        second == null ||
        first.clashesOnOneKeyWith(second);
  }

  /// Each of the [keysOf] keys and the actions holding it — the key→actions
  /// inversion every conflict query is.
  Map<K, List<String>> _holdersByKey<K>(
    Iterable<K> Function(String actionId) keysOf,
  ) {
    final byKey = <K, List<String>>{};
    for (final definition in definitions) {
      for (final key in keysOf(definition.id)) {
        byKey.putIfAbsent(key, () => []).add(definition.id);
      }
    }
    return byKey;
  }

  /// Replaces [actionId]'s activators; a value equal to the defaults
  /// clears the override. Persists and notifies.
  void setActivators(String actionId, List<SingleActivator> activators) {
    _record(actionId, activators);
    _persist();
    notifyListeners();
  }

  /// Whether [actionId] holds [key] — the same key as a clash counts it
  /// ([activatorKey]): what the shortcut window asks to find the actions of
  /// a key (I-168), to name who still holds a clashed one (I-158), and to
  /// give a key to one action alone.
  bool holds(String actionId, SingleActivator key) {
    final at = activatorKey(key);
    return activatorsFor(
      actionId,
    ).any((activator) => activatorKey(activator) == at);
  }

  /// [key] recorded on [actionId]: in [replacing]'s place where that names
  /// one of its keys, after its keys where it is null — and each key held
  /// once ([activatorKey]), so a key it already holds adds nothing.
  ///
  /// 🗣️I-204 (유저 2026-12-09): 「단축키 설정 두개이상 가능하게. 기존
  /// 단축키 버튼은 새롭게 추가하는거고, 기존 단축키 변경은 해당 키 알약
  /// 눌러서 바꿀수있게」. ↩️A recorded key replaced every key the action
  /// held.
  void recordKey(
    String actionId,
    SingleActivator key, {
    SingleActivator? replacing,
  }) {
    if (replacing == null && holds(actionId, key)) {
      return;
    }
    final at = activatorKey(key);
    final out = replacing == null ? null : activatorKey(replacing);
    final keys = [
      for (final held in activatorsFor(actionId))
        if (activatorKey(held) == out)
          key
        else if (activatorKey(held) != at)
          held,
    ];
    setActivators(actionId, [
      ...keys,
      if (!keys.any((held) => activatorKey(held) == at)) key,
    ]);
  }

  /// [key] on [actionId] alone: taken off every other action that holds it,
  /// and put on [actionId] where it was not. Persists and notifies once.
  ///
  /// 🗣️I-158 (유저 2026-11-04): 「펜(Y)이런식으로 이 텍스트를 버튼으로
  /// 만들어서, 이걸로 할당하는 기능 … 그거 버튼누르면 올가미채우기의 키가
  /// 사라지는식으로」 — the other holders keep the rest of their keys.
  void giveKeyTo(String actionId, SingleActivator key) {
    final at = activatorKey(key);
    for (final definition in definitions) {
      final keys = activatorsFor(definition.id);
      final held = holds(definition.id, key);
      if (definition.id == actionId) {
        if (!held) {
          _record(actionId, [...keys, key]);
        }
      } else if (held) {
        _record(definition.id, [
          for (final activator in keys)
            if (activatorKey(activator) != at) activator,
        ]);
      }
    }
    _persist();
    notifyListeners();
  }

  /// [activators] recorded for [actionId] — no override where they are its
  /// defaults.
  void _record(String actionId, List<SingleActivator> activators) {
    if (_sameKeys(activators, defaultActivatorsFor(actionId))) {
      _overrides.remove(actionId);
    } else {
      _overrides[actionId] = List.unmodifiable(activators);
    }
  }

  static bool _sameKeys(List<SingleActivator> a, List<SingleActivator> b) =>
      a.length == b.length &&
      Iterable<int>.generate(a.length).every(
        (i) => activatorsEqual(a[i], b[i]),
      );

  /// [preset] copied — what it was made with and what was recorded over that
  /// — into a new preset of the user's named [name], which comes into use:
  /// the layout in use by the ＋ of the window's list (I-107-Q1), any of the
  /// list's by its row's duplicate (I-107-Q3).
  UserShortcutPreset duplicatePreset(ShortcutLayout preset, String name) =>
      _add(name, preset.base, keysOf(preset));

  /// What [preset] presses over its base's: what it was made with, and
  /// what was recorded over that — what a duplicate of it holds, and a
  /// file of it (I-142).
  Map<String, List<SingleActivator>> keysOf(ShortcutLayout preset) => {
    ...preset.ownKeys,
    ..._recordedUnder(preset),
  };

  /// [preset] under [name]. Saves and notifies.
  void renamePreset(UserShortcutPreset preset, String name) {
    preset.name = name;
    _persist();
    notifyListeners();
  }

  /// [keys] over [base]'s as a new preset of the user's named [name], which
  /// comes into use. Persists and notifies.
  UserShortcutPreset _add(
    String name,
    ShortcutPreset base,
    Map<String, List<SingleActivator>> keys,
  ) {
    final preset = UserShortcutPreset(
      id: _unusedId(),
      name: name,
      base: base,
      keys: keys,
    );
    _userPresets = List.unmodifiable([..._userPresets, preset]);
    _preset = preset;
    _persist();
    notifyListeners();
    return preset;
  }

  /// An id none of the user's presets has.
  String _unusedId() => firstUnusedName(
    {for (final preset in _userPresets) preset.id},
    (index) => 'user-$index',
    firstIndex: _userPresets.length + 1,
  );

  /// Takes [preset] off the list, and what was recorded under it with it.
  /// ⚠️MY READING — not said: one deleted while it is in use leaves the
  /// preset it stood on in use.
  void deletePreset(UserShortcutPreset preset) {
    if (!_userPresets.contains(preset)) {
      return;
    }
    _userPresets = List.unmodifiable([
      for (final kept in _userPresets)
        if (kept != preset) kept,
    ]);
    if (_preset == preset) {
      _preset = preset.base;
    }
    _persist();
    notifyListeners();
  }

  /// A new preset of the user's named [name], made of [keymaps] — files of
  /// the program whose preset is [base].
  ///
  /// The presets' law ([ProgramKeys]) with the files as the program: an
  /// action they give keys takes those and no other, and every other action
  /// keeps what it holds, less any key they gave another.
  /// ⚠️MY READING of 「파일이 말하지 않은 동작은 그대로」: what an action
  /// holds is what it holds in the layout in use where that stands on the
  /// same program's preset — CLIP STUDIO's two files may come in one after
  /// the other, and the second builds on the first — and otherwise what it
  /// holds in that program's preset, as the user has it.
  UserShortcutPreset presetOfFiles(
    String name,
    ShortcutPreset base,
    List<ProgramKeymap> keymaps,
  ) {
    final law = ProgramKeys({
      for (final MapEntry(key: actionId, value: keys)
          in fileKeysOf(keymaps).entries)
        actionId: [for (final key in keys) platformActivator(key)],
    });
    final from = _preset.base == base ? _preset : base;
    final made = <String, List<SingleActivator>>{};
    for (final actionId in {
      for (final definition in definitions) definition.id,
      ...from.ownKeys.keys,
      ..._recordedUnder(from).keys,
    }) {
      final keys = law.of(actionId, _heldUnder(from, actionId));
      if (!_sameKeys(keys, _madeKeys(base, actionId))) {
        made[actionId] = List.unmodifiable(keys);
      }
    }
    return _add(name, base, made);
  }

  void resetAction(String actionId) {
    final removedKeys = _overrides.remove(actionId) != null;
    final removedTouch = _touchOverrides.remove(actionId) != null;
    if (removedKeys || removedTouch) {
      _persist();
      notifyListeners();
    }
  }

  /// Whether [resetPreset] would change anything on [preset] — a key
  /// recorded while it was in use. Its reset is out where it would not
  /// (F-583).
  bool resetChanges(ShortcutLayout preset) =>
      _recordedUnder(preset).isNotEmpty;

  /// [preset] back to the keys it was made with — the ones the app ships
  /// it with, or a preset of the user's its own: what was recorded while it
  /// was in use goes, and every other preset keeps what it holds.
  ///
  /// 🗣️a-built-in-preset-resets-from-its-row-Q1 a (유저 2026-12-13, through
  /// 관제): its KEYS alone — a touch gesture is no preset's, and goes back
  /// by its own action's reset ([resetAction]). ↩️The window's one reset, of
  /// the preset in use, took every touch gesture back with the keys till
  /// then: a leftover of R11-⑨'s days, when one set held every key.
  void resetPreset(ShortcutLayout preset) {
    final recorded = _recordedUnder(preset);
    if (recorded.isEmpty) {
      return;
    }
    recorded.clear();
    _persist();
    notifyListeners();
  }

  // --- Touch gestures (R11-⑨) ----------------------------------------------
  //
  // Every registry action may bind ONE multi-finger gesture, mirroring the
  // key overrides: registry default + persisted user override, an explicit
  // null override = deliberately unbound.

  final Map<String, TouchGesture?> _touchOverrides = {};

  /// The action's LIVE touch gesture (override or registry default).
  TouchGesture? touchGestureFor(String actionId) {
    if (_touchOverrides.containsKey(actionId)) {
      return _touchOverrides[actionId];
    }
    return TouchGesture.fromName(definitionFor(actionId)?.defaultTouchGesture);
  }

  /// The dispatch lookup for a fired gesture; null while unbound. On a
  /// conflict the LAST registry entry wins (keyboard parity);
  /// [touchConflictedActionIds] surfaces the clash to the dialog.
  String? actionIdForTouchGesture(TouchGesture gesture) {
    String? actionId;
    for (final definition in definitions) {
      if (touchGestureFor(definition.id) == gesture) {
        actionId = definition.id;
      }
    }
    return actionId;
  }

  /// Action ids whose touch gesture collides with another action's.
  Set<String> get touchConflictedActionIds => _conflictedIds((actionId) {
    final gesture = touchGestureFor(actionId);
    return gesture == null ? const <TouchGesture>[] : [gesture];
  });

  /// Binds (or with null, unbinds) [actionId]'s touch gesture; a value
  /// equal to the registry default clears the override.
  void setTouchGesture(String actionId, TouchGesture? gesture) {
    final defaultGesture = TouchGesture.fromName(
      definitionFor(actionId)?.defaultTouchGesture,
    );
    if (gesture == defaultGesture) {
      _touchOverrides.remove(actionId);
    } else {
      _touchOverrides[actionId] = gesture;
    }
    _persist();
    notifyListeners();
  }

  /// Loads the persisted preset and overrides, as
  /// [shortcutSettingsFromPayload] reads them — or, where the file holds
  /// none, the keys an install opens on: [_startingPreset], nothing
  /// recorded. With no [store] (a test), what is held stays.
  ///
  /// 🗣️I-142-Q3 (유저 2026-10-29): 「전부 갈아끼운다」 — a settings file
  /// that put the keys back at their defaults puts them back here.
  /// ↩️Nothing read kept the keys as they were (10-29).
  Future<void> restore() async {
    final store = this.store;
    if (store == null) {
      return;
    }
    final saved = shortcutSettingsFromPayload(
      await store.load(),
      keeps: keeps,
    );
    _userPresets = List.unmodifiable(saved?.userPresets ?? const []);
    _preset = saved?.inUse ?? _startingPreset;
    for (final MapEntry(key: preset, value: overrides)
        in _overridesByPreset.entries) {
      overrides
        ..clear()
        ..addAll(saved?.recorded[preset] ?? const {});
    }
    _touchOverrides
      ..clear()
      ..addAll(saved?.touch ?? const {});
    notifyListeners();
  }

  Future<void> _pendingPersist = Future<void>.value();

  /// Resolves once the file holds the last overrides written — awaited by
  /// tests and available for a shutdown flush. The writes keep their order
  /// ([saveVersionedSettings]), so the last one written is the one kept.
  Future<void> get pendingPersist => _pendingPersist;

  void _persist() {
    final store = this.store;
    if (store == null) {
      return;
    }
    _pendingPersist = store.save(
      shortcutSettingsPayload(
        inUse: _preset,
        recorded: {
          for (final layout in [...ShortcutPreset.values, ..._userPresets])
            layout: _recordedUnder(layout),
        },
        userPresets: _userPresets,
        touch: _touchOverrides,
      ),
    );
  }
}

/// Where the shortcuts' keys are asked of: a keyboard's board, and the
/// platform that names its keys.
typedef _KeysOn = ({KeyboardBoard? board, TargetPlatform platform});

/// The keys of the machine the app runs on — its board where the OS says
/// one ([KeyboardBoard.ofThisMachine]).
_KeysOn _keysOnThisMachine() =>
    (board: KeyboardBoard.ofThisMachine(), platform: defaultTargetPlatform);

/// Every form in which [activator] can be pressed on [board], [platform]
/// naming its keys.
///
/// 🚨★★A KEY IS THE CHARACTER IT TYPES (a-key-is-the-character-it-types).
/// 🗣️유저 2026-09-13 (I-19): 「일본어 키보드나 한국어 상태등 키보드가 영어가
/// 아닐때도 대응하도록」. A binding like `=` names a character, but a
/// [SingleActivator] matches a logical KEY — the key the platform names,
/// which on Windows is its virtual key's US meaning, whatever the layout
/// prints on it (🔬measured on JIS, [KeyCap.heard]): JIS's ^ key arrives
/// as `quote`, its @ as `backquote`, its ; as `equal`. ↩️Till 12-13
/// this read 「Windows names a printable key by what it types UNSHIFTED」 — true
/// of US alone: on JIS, `^` and Ctrl+`@` (CLIP STUDIO's turn right and
/// straighten) pressed nothing (card
/// on-windows-a-jis-symbol-key-is-named-by-its-us-twin, pressed on the
/// Surface). So on a known board a binding naming a character is pressed
/// where the board types it:
///  * on its own key — unless the board's key of that name types another
///    character (JIS's `equal` key types ;, and is no `=`);
///  * on the board's key of the character ([KeyboardBoard.capTyping]), as
///    [platform] names it, with the binding's modifiers — under Ctrl too,
///    where no character arrives;
///  * with no Shift of its own, on the key the board types it on under
///    Shift ([KeyboardBoard.capShifting]) — JIS's `=` is Shift+-.
/// ⚠️Where no board is known ([KeyboardBoard.ofWindows]: a 101/102-key
/// keyboard under a layout not the US one; every platform but Windows,
/// which names a key by its layout's character already): its own key, and
/// the character TYPED under Shift ([ShiftTypedActivator]) — a form a
/// known board keeps too, for a layout it guesses wrong.
///
/// ⛔ONLY UNDER SHIFT for a typed form, and ONLY THE BOARD'S ONE KEY of a
/// character — not a preference. A plain [CharacterActivator] would answer
/// every key that types the character with no Shift: the number pad's `.`
/// would step a frame the way `.` does, JIS's ろ would press what ¥ is
/// bound to — which nobody asked for. A second key typing a character is
/// a key of its own.
///
/// ⚠️Only one printed character that is not a letter names one: a letter
/// key reports its own letter on every layout already.
/// ⚠️A binding with Shift of its own names a KEY — Shift+. is the `>` key
/// — and takes no typed form: on a layout that types `.` under Shift, the
/// `.` it types belongs to a binding that names `.`.
/// ⚠️A key bound explicitly beats another binding's typed form: those are
/// unkeyed ([ShiftTypedActivator], [ShiftedOnBoardActivator]), and the
/// Shortcuts manager tries keyed activators before unkeyed ones.
Iterable<ShortcutActivator> pressableForms(
  SingleActivator activator, {
  KeyboardBoard? board,
  TargetPlatform? platform,
}) sync* {
  final on = platform ?? defaultTargetPlatform;
  final character = characterNamedBy(activator.trigger);
  final own = board?.capHeardAs(activator.trigger, on);
  if (character == null || own == null || own.types == character) {
    yield activator;
  }
  if (character == null) {
    return;
  }
  if (board?.capTyping(character)?.heardOn(on) case final key?
      when key != activator.trigger) {
    yield _onKey(activator, key, shift: activator.shift);
  }
  if (activator.shift) {
    return;
  }
  if (board?.capShifting(character)?.heardOn(on) case final key?) {
    yield ShiftedOnBoardActivator(_onKey(activator, key, shift: true));
  }
  yield ShiftTypedActivator(
    CharacterActivator(
      character,
      control: activator.control,
      alt: activator.alt,
      meta: activator.meta,
    ),
  );
}

/// [activator]'s modifiers on [key], with [shift] held or not.
SingleActivator _onKey(
  SingleActivator activator,
  LogicalKeyboardKey key, {
  required bool shift,
}) => SingleActivator(
  key,
  control: activator.control,
  shift: shift,
  alt: activator.alt,
  meta: activator.meta,
);

/// [timeline] — a direction key written as the timeline reads it — pressed
/// on whichever sheet is up: the key that arrives is turned by [turn] to its
/// set's key for the way it reads before it is matched (F-241,
/// `SheetArrowTurn`; F-261, [SheetKeys]). Null turns nothing.
class SheetTurnedActivator extends ShortcutActivator {
  const SheetTurnedActivator(this.timeline, this.turn, this.keys);

  final SingleActivator timeline;
  final SheetArrowTurn? Function() turn;
  final SheetKeys keys;

  /// The keys of [timeline]'s set — the only ones that can turn into it.
  @override
  Iterable<LogicalKeyboardKey> get triggers =>
      keys.setOf(keys.placeOf(timeline.trigger)!.set);

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) {
    final pressed = keys.placeOf(event.logicalKey);
    if (pressed == null) {
      return false;
    }
    final read = turn()?.timelineArrowFor(pressed.arrow) ?? pressed.arrow;
    return timeline.accepts(
      _withKey(event, keys.keyAt(read, pressed.set)),
      state,
    );
  }

  static KeyEvent _withKey(KeyEvent event, LogicalKeyboardKey key) =>
      switch (event) {
        KeyDownEvent() => KeyDownEvent(
          physicalKey: event.physicalKey,
          logicalKey: key,
          character: event.character,
          timeStamp: event.timeStamp,
          synthesized: event.synthesized,
          deviceType: event.deviceType,
        ),
        KeyRepeatEvent() => KeyRepeatEvent(
          physicalKey: event.physicalKey,
          logicalKey: key,
          character: event.character,
          timeStamp: event.timeStamp,
          deviceType: event.deviceType,
        ),
        _ => KeyUpEvent(
          physicalKey: event.physicalKey,
          logicalKey: key,
          timeStamp: event.timeStamp,
          synthesized: event.synthesized,
          deviceType: event.deviceType,
        ),
      };

  @override
  String debugDescribeKeys() =>
      'sheet-turned ${timeline.debugDescribeKeys()}';
}

/// [typed]'s character reached with Shift held — the form [pressableForms]
/// adds for a layout that puts that character on Shift.
class ShiftTypedActivator extends ShortcutActivator {
  const ShiftTypedActivator(this.typed);

  final CharacterActivator typed;

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      state.isShiftPressed && typed.accepts(event, state);

  @override
  String debugDescribeKeys() => 'Shift-typed ${typed.debugDescribeKeys()}';
}
/// [key] — the key a known board types a binding's character on under
/// Shift ([pressableForms]) — tried as a typed form is: after every key
/// bound explicitly (no [triggers]), so a binding of that very key wins.
class ShiftedOnBoardActivator extends ShortcutActivator {
  const ShiftedOnBoardActivator(this.key);

  final SingleActivator key;

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      key.accepts(event, state);

  @override
  String debugDescribeKeys() => 'board-shifted ${key.debugDescribeKeys()}';
}

/// [alone] — a key that is modifiers alone ([modifiersAlone]) — pressed: one
/// of its modifiers going down with every one of them held, and no other
/// (F-603).
class ModifiersDownActivator extends ShortcutActivator {
  const ModifiersDownActivator(this.alone);

  final SingleActivator alone;

  @override
  Iterable<LogicalKeyboardKey> get triggers => modifierKeysOf(alone);

  /// ⚠️A modifier's key-down may be one the engine made up — a held key's
  /// repeat, after a pen's move let go of it (`modifierHeld`): the
  /// modifiers it is matched with are the held ones, so it presses what is
  /// held all the same.
  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) =>
      event is KeyDownEvent &&
      triggers.contains(event.logicalKey) &&
      state.isControlPressed == alone.control &&
      state.isShiftPressed == alone.shift &&
      state.isAltPressed == alone.alt &&
      state.isMetaPressed == alone.meta;

  @override
  String debugDescribeKeys() => 'held alone ${alone.debugDescribeKeys()}';
}

/// [alone] — a key that is modifiers alone ([modifiersAlone]) — pressed: its
/// modifiers pressed alone and let go, at the key-up [lone] found that at
/// (🗣️F-603-Q1: 「뗐을 때 — 그 사이에 다른 키나 클릭이 없었으면 발동」).
///
/// ⚠️A release found at no key-up — dropped under a pen's move, and found
/// at the pen's next event — presses nothing: a pointer's event reaches no
/// shortcut. While something plays, the gate eats the key-up it stopped at
/// (`PlaybackActuationGate`), and this is never asked.
class ModifiersLetGoActivator extends ShortcutActivator {
  const ModifiersLetGoActivator(this.alone, this.lone);

  final SingleActivator alone;
  final LoneModifiers lone;

  @override
  Iterable<LogicalKeyboardKey> get triggers => modifierKeysOf(alone);

  @override
  bool accepts(KeyEvent event, HardwareKeyboard state) {
    final pressed = lone.pressedAt(event);
    return event is KeyUpEvent &&
        pressed != null &&
        activatorsEqual(pressed, alone);
  }

  @override
  String debugDescribeKeys() => 'let go alone ${alone.debugDescribeKeys()}';
}

/// The app-level ShortcutManager, and what it leaves to a text field.
///
/// A focused field keeps two kinds of key: every BARE key (typing 'b' into a
/// rename dialog never switches tools) and every key the field's own text
/// shortcuts bind (Ctrl+C, ⌘Z …). Any other modified key still resolves
/// here while a field has focus — Ctrl+S saves from inside a rename box.
class EditorShortcutManager extends ShortcutManager {
  EditorShortcutManager({
    required this.keys,
    this.onHoldKey,
    this.switches = _none,
  });

  static bool _none(Intent intent) => false;

  /// What each key is bound to, asked anew at every key.
  ///
  /// 🚨NOT A MAP HANDED IN (card a-key-stops-answering-once-the-keyboard-
  /// language-changes). ↩️Till 1.0.2 it was one, made as the keys' layer was
  /// built — in the forms of the keyboard of that moment
  /// ([pressableForms]) — and the machine's keyboard goes by the language
  /// chosen. 🗣️유저 2026-12-24, JIS's ^ and every other board's = on one
  /// action: 「일본어키보드로 전환해서 버튼누르면 작동하고, 영어키보드나
  /// 한국어키보드등으로 전환해서 키보드의 같은버튼누르면 작동안함」. ⛔Nor one
  /// made again as the language changes: whoever listens for that is one
  /// more thing that can miss it.
  final Map<ShortcutActivator, Intent> Function() keys;

  @override
  Map<ShortcutActivator, Intent> get shortcuts => keys();

  /// The held keys (I-15, `EditorKeyHolds.engage`) — taken on THIS road,
  /// after the text-field guard, so a focused field keeps its space bar the
  /// same way it keeps its letters.
  final KeyEventResult Function(KeyEvent event)? onHoldKey;

  /// Whether what an intent runs is a switch, pressed once however long its
  /// key is held ([EditorActionDefinition.switches]).
  final bool Function(Intent intent) switches;

  /// The key event the action running now was bound for — null where no
  /// key runs one: a button, a menu.
  static KeyEvent? _actingFor;

  /// Whether the action running now runs for a key held — a repeat of it
  /// ([HeldKeyRepeats]), not a press. 🗣️the-standing-canvas-composes-a-
  /// frame-twice-before-its-picture-Q4 = 1: a step pressed is lined up, a
  /// step repeated is not (`StandsWithItsPicture.inTurn`).
  static bool get actsForARepeat => _actingFor is KeyRepeatEvent;

  @override
  KeyEventResult handleKeypress(BuildContext context, KeyEvent event) {
    // F-241: every answer goes to the input inspector's `bind` line.
    if (_fieldKeeps(event)) {
      KeyTrace.answered(event, 'kept by the focused text field');
      return KeyEventResult.ignored;
    }
    final held = onHoldKey?.call(event) ?? KeyEventResult.ignored;
    if (held == KeyEventResult.handled) {
      KeyTrace.answered(event, 'held');
      return held;
    }
    // A key held repeats by the app's clock, on every device alike: the
    // OS's repeats of it — none on an iPad — are said already.
    if (HeldKeyRepeats.isTheOsRepeatOfTheKeyHeld(event)) {
      KeyTrace.answered(event, 'repeated by the app (handled)');
      return KeyEventResult.handled;
    }
    if (event is KeyRepeatEvent && !HeldKeyRepeats.isOurs(event)) {
      KeyTrace.answered(event, 'an OS repeat of no key held (ignored)');
      return KeyEventResult.ignored;
    }
    HeldKeyRepeats.heard(event);
    final intent = _intentFor(event);
    final result = _run(event, intent);
    if (event is KeyDownEvent && result == KeyEventResult.handled) {
      HeldKeyRepeats.hold(
        event,
        intent != null && switches(intent)
            ? null
            : (repeat) =>
                  context.mounted &&
                  handleKeypress(context, repeat) == KeyEventResult.handled,
      );
    }
    return result;
  }

  /// Runs [intent], the shortcut [event] presses if any, and tells the
  /// inspector.
  KeyEventResult _run(KeyEvent event, Intent? intent) {
    final before = _actingFor;
    _actingFor = event;
    final KeyEventResult result;
    try {
      result = _invoke(intent);
    } finally {
      _actingFor = before;
    }
    if (event is! KeyUpEvent) {
      KeyTrace.answered(
        event,
        '${intent is EditorActionIntent ? intent.actionId : 'no binding'}'
        ' (${result.name})',
      );
    }
    return result;
  }

  /// The intent [event] presses: Flutter's own search
  /// (`ShortcutManager._find`) — the bindings whose triggers hold its key,
  /// then those that read any key, each in order — with the modifiers AS
  /// HELD ([ModifierKeys.keyboard]), as [EditorShortcutBindings.presses]
  /// asks.
  ///
  /// 🚨🗣️F-661 (유저 2026-12-07): 「스트로크중 어떨때는 컨트롤z 꾹눌러서 여러
  /// 언두 가능한데, 어떤때는 안되서 한번한번씩 눌러야함 … 원인불명」. ↩️This
  /// was Flutter's manager, which reads the engine's record — and on
  /// Windows a pen in range lets go of Ctrl there at each move it makes
  /// ([ModifierKeys]). A key the engine sends comes after the record is put
  /// back in step with Windows, so it matched; a repeat of the app's own
  /// ([HeldKeyRepeats]) comes with nothing, was read as a bare Z, pressed
  /// nothing and stopped. ⛔Not the repeat's alone: every key this manager
  /// hears is matched the one way.
  Intent? _intentFor(KeyEvent event) {
    final keyboard = ModifierKeys.keyboard;
    final key = event.logicalKey;
    final bindings = shortcuts.entries;
    final ofItsKey = bindings.where(
      (binding) => binding.key.triggers?.contains(key) ?? false,
    );
    final ofAnyKey = bindings.where((binding) => binding.key.triggers == null);
    return ofItsKey
        .followedBy(ofAnyKey)
        .where((binding) => binding.key.accepts(event, keyboard))
        .firstOrNull
        ?.value;
  }

  /// Runs [intent] where the focus is, as Flutter's own manager runs what
  /// it finds (`ShortcutManager.handleKeypress`).
  KeyEventResult _invoke(Intent? intent) {
    final focus = primaryFocus?.context;
    if (intent != null && focus != null) {
      final action = Actions.maybeFind<Intent>(focus, intent: intent);
      if (action != null) {
        final (enabled, result) = Actions.of(
          focus,
        ).invokeActionIfEnabled(action, intent, focus);
        if (enabled) {
          return action.toKeyEventResult(intent, result);
        }
      }
    }
    return modal
        ? KeyEventResult.skipRemainingHandlers
        : KeyEventResult.ignored;
  }

  /// Whether the text field that has focus keeps [event] for itself.
  ///
  /// 🚨I-19 (2026-09-13). Modified keys used to pass straight through, on
  /// the premise that 「the ones the field itself owns (Ctrl+Z) are consumed
  /// below us」. They never were: the platform's text shortcuts are mounted
  /// by the APP, above this manager, and a key climbs from the field — so it
  /// reaches this manager first. 🧪Measured: with Ctrl+C bound here, Ctrl+C
  /// in a focused TextField fired the binding, and so did Ctrl+V, Ctrl+X,
  /// Ctrl+Z and a Mac's ⌘C. Binding Ctrl+C to the timeline's copy would
  /// have made a rename box copy a FRAME.
  ///
  /// ★So the field's own path is asked: a key that another shortcut table
  /// between the field and the app binds belongs to that table — the text
  /// system's, in each platform's own modifier — and stands down here. The
  /// premise is made true rather than assumed.
  ///
  /// ⚠️With the modifiers as held, as every match here ([_intentFor]):
  /// those tables are run by managers that read the engine's record, and
  /// at a key the engine sends it has just put that record in step with
  /// Windows — the two say the same. A repeat of the app's own reaches no
  /// table but this manager, and under a pen the record calls its Ctrl+S a
  /// bare S (F-661). ↩️It read the record till then, to say what those
  /// tables will do.
  ///
  /// 🚨IN EITHER COMMAND KEY (H65-Q1 「both」, `_pressedBy`): the app's
  /// ⌘C is pressed by Ctrl+C too, so a Ctrl+C typed into a rename box on an
  /// iPad — whose text table binds ⌘C alone — would copy a FRAME. A key
  /// whose other command form a table binds is the field's as well; the
  /// field leaves it to the platform, as it always did a key it binds.
  bool _fieldKeeps(KeyEvent event) {
    final focusContext = focusedTextField();
    if (focusContext == null) {
      return false;
    }
    final keyboard = ModifierKeys.keyboard;
    if (!keyboard.isControlPressed && !keyboard.isMetaPressed) {
      return true;
    }
    var bound = false;
    focusContext.visitAncestorElements((element) {
      final widget = element.widget;
      bound =
          widget is Shortcuts &&
          !identical(widget.manager, this) &&
          widget.shortcuts.keys.any(
            (activator) =>
                activator.accepts(event, keyboard) ||
                activator is SingleActivator &&
                    (otherCommandOf(activator)?.accepts(event, keyboard) ??
                        false),
          );
      return !bound;
    });
    return bound;
  }
}
