import 'dart:async';
import 'dart:math' as math;

import '../widgets/app_icon_button.dart';
import '../widgets/app_tooltip.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/brush_group.dart';
import '../../services/input/modifier_keys.dart';
import '../brush/brush_press.dart';
import '../brush/brush_tool_state.dart';
import '../brush/tool_library_panel.dart' show subToolTilesOf;
import '../brush/tool_press.dart';
import '../dialogs/app_confirm_dialog.dart';
import '../dialogs/app_prompt_dialog.dart';
import '../dialogs/dialog_verb.dart';
import '../dialogs/preset_file_doors.dart' show handPresetFileToUser;
import '../input/control_press_claim.dart'
    show ControlPressClaim, silentPress;
import '../timeline/layer_label_controls.dart' show layerLaneToggleSlotWidth;
import '../timeline/layer_rail_columns.dart' show LayerFoldTwirl;
import '../widgets/panel_flyout.dart';
import 'brush_actions.dart';
import 'editor_action_icons.dart';
import 'editor_action_registry.dart';
import 'editor_shortcut_bindings.dart';
import 'editor_shortcut_scope.dart';
import 'keyboard_board.dart';
import 'lone_modifiers.dart';
import 'shortcut_activator_codec.dart';
import 'shortcut_clash_names.dart';
import 'shortcut_keyboard.dart';
import 'shortcut_presets.dart';
import 'shortcut_settings_store.dart' show shortcutPresetSettingsFile;
import 'shortcut_shelf.dart';
import 'touch_shortcuts.dart';
import '../text/app_strings.dart';
import '../widgets/app_window.dart';
import '../widgets/content_scrollbar.dart';
import '../widgets/drag_chip.dart';
import '../widgets/ellipsis_text.dart';
import '../widgets/overflow_scrollers.dart';
import '../widgets/owning_draggable.dart';
import '../widgets/pill_strip.dart';
import '../widgets/settings_rows.dart' show settingsHelpTooltip;
import '../theme/app_theme.dart';
import '../text/text_measure.dart';
import '../text/typed_text.dart';

/// The Keyboard Shortcuts editor (Edit menu): a searchable action list
/// shelved by where each key's button stands ([ShortcutShelf]),
/// click-to-record capture, conflict highlighting and per-action / preset
/// resets — the PS/CSP settings-page convention.
class ShortcutSettingsDialog extends StatefulWidget {
  const ShortcutSettingsDialog({super.key, required this.bindings});

  final EditorShortcutBindings bindings;

  @override
  State<ShortcutSettingsDialog> createState() => _ShortcutSettingsDialogState();
}

class _ShortcutSettingsDialogState extends State<ShortcutSettingsDialog> {
  final TextEditingController _search = TextEditingController();

  /// What the next key pressed is for (null = nothing): a row's new key, or
  /// the key the list is searched by. While set, a key-event listener
  /// captures the next key ([_onRecordKey]).
  ///
  /// 🗣️I-168 (유저 2026-11-10): 「동작검색 말고 단축키검색도 생성. 키보드
  /// 단축키 지정하는거 재사용해서 버튼누르고 단축키입력하면 그 키의 단축키
  /// 보이게. 리셋버튼으로 리셋」 — ONE recording, two answers to it.
  _Recording? _recording;
  final FocusNode _recordFocus = FocusNode(debugLabel: 'shortcut-record');

  /// The key the list is searched by ([_recording] took it, or a key of the
  /// drawing was pressed), or null: the list shows the actions it presses.
  SingleActivator? _sought;

  /// The keyboard drawn — the machine's (Q5 a), or the one switched to.
  ///
  /// ⚠️MY READING: where the OS does not say, the program language's
  /// ([KeyboardBoard.ofLanguage]) — and a switch lasts while the window is
  /// open, so the next opening follows the keyboard again.
  KeyboardBoard get _board => _switchedTo ?? _machines;
  KeyboardBoard? _switchedTo;

  /// The machine's, as the last key found it ([_onAnyKey]): another once
  /// another language is chosen, which nothing tells the app.
  KeyboardBoard _machines = _machinesNow();

  static KeyboardBoard _machinesNow() =>
      KeyboardBoard.ofThisMachine() ??
      KeyboardBoard.ofLanguage(AppText.language);

  /// The modifiers held in the drawing — pressed on it; the keyboard's own
  /// held ones join them ([_held]).
  Held _drawnHeld = Held.none;

  /// What is held as the drawing shows it: the drawing's, and the
  /// keyboard's (🗣️-Q4: 「Ctrl · Shift · Alt 를 누르는 동안 그 조합」).
  Held get _held => _drawnHeld.or(
    Held(
      control: ModifierKeys.isControlPressed,
      shift: ModifierKeys.isShiftPressed,
      alt: ModifierKeys.isAltPressed,
      meta: ModifierKeys.isMetaPressed,
    ),
  );

  /// What is held as the drawing shows it now ([_held], read when a key
  /// goes down or up anywhere, or a modifier of the drawing is pressed) —
  /// what its caps are drawn with, and what a press or a drop on one
  /// means: the drawing alone listens to it.
  ///
  /// 🚨F-722 (유저 2026-12-18): 「쉬프트누른채로 키보드 그림 위에 호버하니
  /// 렉이 엄청심함」 — a held key's repeats rebuilt the whole window, each:
  /// 🔬2934 widgets, ~100 ms in the test VM, while the held modifiers had not
  /// changed. ↩️Every key event was the window's `setState`. Now a change
  /// of what is held tells the drawing alone, and a repeat tells nothing.
  late final ValueNotifier<Held> _shownHeld = ValueNotifier(_held);

  void _showHeld() => _shownHeld.value = _held;

  /// The shelf the list shows — picked in the left column (Q4 a).
  ShortcutShelf _picked = ShortcutShelf.tools;

  /// What each key of the drawing presses, as the bindings stand on the
  /// board drawn — made again when either changes. A cap carries the
  /// key-down it sends, so one reading answers every modifier held.
  BoardReading? _reading;
  BoardReading get _boardReading => _reading ??= BoardReading(
    widget.bindings,
    defaultTargetPlatform,
    _board,
  );

  /// Where the key the list is searched by is on the drawing, or null.
  KeyPress? get _soughtPress => switch (_sought) {
    null => null,
    final key => _board.placeOf(key, defaultTargetPlatform),
  };

  /// What the window does with its presets, on its bindings.
  _PresetVerbs get _presets => _PresetVerbs(widget.bindings);

  @override
  void initState() {
    super.initState();
    widget.bindings.addListener(_onBindingsChanged);
    HardwareKeyboard.instance.addHandler(_onAnyKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onAnyKey);
    widget.bindings.removeListener(_onBindingsChanged);
    _shownHeld.dispose();
    _search.dispose();
    _recordFocus.dispose();
    super.dispose();
  }

  void _onBindingsChanged() {
    if (mounted) {
      setState(() => _reading = null);
    }
  }

  /// Any key, anywhere: the drawing shows the modifiers as they are held
  /// now, on the keyboard the machine has now. Nothing is taken.
  bool _onAnyKey(KeyEvent event) {
    _showHeld();
    final machines = _machinesNow();
    if (machines != _machines) {
      setState(() {
        _machines = machines;
        _reading = null;
      });
    }
    return false;
  }

  /// A key of the drawing pressed: a modifier is held or let go; any other
  /// searches the list by it, and pressed again lets it go.
  void _pressCap(KeyCap cap) {
    if (cap.modifier case final modifier?) {
      _drawnHeld = _drawnHeld.set(modifier, down: !_drawnHeld.has(modifier));
      _showHeld();
      return;
    }
    final held = _shownHeld.value;
    final key = cap.pressedWith(held, defaultTargetPlatform);
    setState(() {
      _seek(_soughtPress == (cap, held) ? null : key);
    });
  }

  /// [actionId] dropped on [cap]: the key it is with what is held, one
  /// more of the action's (the row's ⌨'s law, I-204) — and the list
  /// searched by it, the action among what it shows.
  void _dropOn(KeyCap cap, String actionId) {
    final key = cap.pressedWith(_shownHeld.value, defaultTargetPlatform);
    if (key == null) {
      return;
    }
    final bindings = widget.bindings;
    bindings.recordKey(actionId, bindings.keptActivatorFor(actionId, key));
    setState(() {
      _search.clear();
      _seek(key);
    });
  }

  /// Lets go of the search by words and by key at once.
  void _clearFilter() => setState(() {
    _search.clear();
    _sought = null;
  });

  void _startRecording(_Recording recording) {
    _lone = LoneModifiers();
    setState(() => _recording = recording);
    _recordFocus.requestFocus();
  }

  /// What [actionId]'s row is recording, or null where it records nothing.
  _ForAction? _recordsFor(String actionId) => switch (_recording) {
    final _ForAction recording when recording.actionId == actionId =>
      recording,
    _ => null,
  };

  /// Takes every key off [actionId] — its own default too, which then
  /// stays off until the row is reset. A recording under way for it ends:
  /// the answer to 「which key?」 was 「none」.
  ///
  /// 🗣️F-318 (유저 2026-10-08): 「단축키 할당 해제 버튼같은게 없음」. The
  /// bindings have always held 「no key」 as a recorded answer (an empty
  /// list, written to the file and read back); nothing in the window
  /// recorded it — a key could only be replaced by another.
  void _unassign(String actionId) {
    if (_recordsFor(actionId) != null) {
      setState(() => _recording = null);
    }
    widget.bindings.setActivators(actionId, const []);
  }

  /// Modifiers pressed alone while a key is recorded ([LoneModifiers]): a
  /// key that is modifiers alone, taken as the first of them is let go —
  /// all of them held as the last went down. A fresh one for each
  /// recording: the window hears no key between.
  ///
  /// 🗣️F-603 (유저 2026-11-16): 「단축키등록시 alt나 컨트롤키를 눌러도
  /// 단축키등록안됨. 다 가능하게」. ↩️A modifier pressed alone only ever
  /// waited for the key it modifies till then: a key could not be one.
  /// 🗣️F-603-Q1, the same day: a pressed action takes one too, pressed as
  /// its modifiers are let go with nothing between (「뗐을 때」). ↩️Only a
  /// held row took one till that answer.
  LoneModifiers _lone = LoneModifiers();

  KeyEventResult _onRecordKey(FocusNode node, KeyEvent event) {
    final recording = _recording;
    final key = event.logicalKey;
    if (recording == null) {
      return KeyEventResult.ignored;
    }
    final alone = _lone.hearKey(event);
    if (alone != null) {
      _take(recording, alone);
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) {
      return event is KeyUpEvent && isModifierKey(key)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.escape) {
      setState(() => _recording = null);
      return KeyEventResult.handled;
    }
    // A modifier waits — for the key it modifies, or to be let go alone.
    if (isModifierKey(key)) {
      return KeyEventResult.handled;
    }
    // ⚠️MY READING (F-714-Q4 a): a tool modifier's row takes modifiers
    // alone — a tool asks whether they are held, and a key past them would
    // stand on the row reading nothing. The row waits on.
    if (recording case _ForAction(:final actionId)
        when widget.bindings.definitionFor(actionId)?.toolModifier != null) {
      return KeyEventResult.handled;
    }
    // 🚨Recorded by the character it types on the machine's keyboard
    // (`KeyboardBoard.nameOf`): JIS's ^ key is `caret`, not the `quote`
    // Windows hands it as — the key its own law presses it on
    // (`pressableForms`), and the key a US machine reads the file as.
    _take(
      recording,
      SingleActivator(
        KeyboardBoard.ofThisMachine()?.nameOf(key, defaultTargetPlatform) ??
            key,
        control: ModifierKeys.isControlPressed,
        shift: ModifierKeys.isShiftPressed,
        alt: ModifierKeys.isAltPressed,
        meta: ModifierKeys.isMetaPressed,
      ),
    );
    return KeyEventResult.handled;
  }

  /// [pressed] is the key [recording] waited for.
  void _take(_Recording recording, SingleActivator pressed) {
    switch (recording) {
      case _ForAction(:final actionId, :final replacing):
        widget.bindings.recordKey(
          actionId,
          // An arrow for a move on the sheet is kept as the timeline reads
          // it (F-241), so it turns again on the other sheet.
          widget.bindings.keptActivatorFor(actionId, pressed),
          replacing: replacing,
        );
        setState(() => _recording = null);
      case _ForSearch():
        setState(() {
          _recording = null;
          _seek(pressed);
        });
    }
  }

  /// The DISPLAYED wording, which is what the user is typing against — a
  /// search that only matched the English registry would find nothing in
  /// any other language.
  String _labelOf(EditorActionDefinition definition) =>
      actionLabelOf(definition);

  String _shelfName(ShortcutShelf shelf) =>
      AppText.strings.shortcutShelfName(shelf.name, shelf.label);

  String get _query => _search.text.trim().toLowerCase();

  /// Whether [definition] answers [query] — by its own name, or by the name
  /// of any shelf it stands on: a search for 「알약」 finds every pill's rows.
  bool _matches(EditorActionDefinition definition, String query) =>
      query.isEmpty ||
      _labelOf(definition).toLowerCase().contains(query) ||
      definition.shelf.path.any(
        (shelf) => _shelfName(shelf).toLowerCase().contains(query),
      );

  /// Whether [definition] holds the key the list is searched by — the key
  /// as its row would record it (`keptActivatorFor`), so an arrow is found
  /// on whichever sheet it was pressed — or is pressed by it where it
  /// stands on the drawing ([BoardReading]: = typed under Shift presses
  /// the = binding on JIS), or no key is sought.
  bool _holdsSought(EditorActionDefinition definition) {
    final key = _sought;
    if (key == null) {
      return true;
    }
    final bindings = widget.bindings;
    if (bindings.holds(
      definition.id,
      bindings.keptActivatorFor(definition.id, key),
    )) {
      return true;
    }
    final press = _soughtPress;
    return press != null && _boardReading.at(press).contains(definition);
  }

  /// Whether [definition] is found: by its words ([_matches]) and by the
  /// sought key ([_holdsSought]) — ⚠️MY READING (I-168-Q1's why): the two
  /// searches together leave what answers both.
  bool _found(EditorActionDefinition definition, String query) =>
      _matches(definition, query) && _holdsSought(definition);

  /// The brush BUNDLES standing open — a brush group's, named by its title
  /// row's action; a root section's, by [_rootBundleOf]. A paint tool has
  /// its own brush bundles (F-319): the brush tool's Inks and the eraser's
  /// Inks are two.
  ///
  /// 🗣️I-56-Q1 (유저 2026-10-01), the answer picked: 「브러시 그룹마다 접히는
  /// 묶음」 = 「다른 카테고리는 지금 그대로, 브러시는 그룹마다 한 묶음으로 기본
  /// 접힘 — 그룹 줄 자체(그룹 키)는 묶음 제목 줄에 둔다. 검색하면 맞는 묶음이
  /// 펼쳐진다」. So none is open when the window opens; a search lists what
  /// it finds, brushes too, each with where it stands (Q4 a).
  /// ↩️Every shelf folded the same way, shut when the window opened (유저
  /// 2026-10-08, menu-rows-and-panels-are-shortcut-rows: 「단축키 많으니까
  /// 항목은 기본적으로 접을수있게」), till the-shortcut-window-reads-like-the-
  /// pros-Q4 a (유저 2026-12-13) put the places and their shelves in a column
  /// of their own: what folds in the list is a tool's own shelf, under its
  /// tool's row, open as the drawing approved showed it ([_shutShelves]).
  final Set<String> _openBundles = {};

  /// The tools' own shelves the list has folded shut — open till their
  /// heading is pressed, as the drawing approved showed them (Q4 a).
  final Set<String> _shutShelves = {};

  /// The fold [shelf]'s heading carries, and its name in what stands red.
  static String _shelfBundleOf(ShortcutShelf shelf) => 'shelf-${shelf.name}';

  /// The root section's bundle in [tool]'s library: the brushes of no
  /// group. ⚠️Its title is a word and not a row — the root is not a group
  /// and has no press.
  static String _rootBundleOf(CanvasTool tool) => '${tool.name}-root';

  /// The bundle [definition] stands in, or null for every other action.
  String? _bundleOf(EditorActionDefinition definition) =>
      switch (definition.brushPress) {
        BrushGroupPress(:final tool, :final group) => brushGroupActionId(
          tool,
          group,
        ),
        BrushPresetPress(:final tool, group: final group?) =>
          brushGroupActionId(tool, group),
        BrushPresetPress(:final tool) => _rootBundleOf(tool),
        null => null,
      };

  /// Whether [definition] is a brush of a root section — one that stands
  /// under the section's word, which is no row of its own.
  bool _isLoose(EditorActionDefinition definition) =>
      switch (definition.brushPress) {
        BrushPresetPress(group: null) => true,
        _ => false,
      };

  /// The bundles [definition] stands in — every shelf above it and, a brush
  /// title or a brush, its own.
  Iterable<String> _foldsOver(EditorActionDefinition definition) => [
    for (final shelf in definition.shelf.path) _shelfBundleOf(shelf),
    ?_bundleOf(definition),
  ];

  /// What stands red: every action a clash takes in — keys or touch alike —
  /// and every bundle over it, a brush group's title row among them (it is
  /// named by the bundle it folds), and every shelf it stands on.
  ///
  /// 🗣️F-522 (유저 2026-11-01): 「할당 충돌하면 해당 들어있는 항목 다
  /// 빨간강조색으로. 어디 들어있는건지 안보임. 패널 안 빨간강조색만들고 미디어
  /// 빨간강조색만들고 이런식」 — a clash on a shelf the list does not show
  /// stands red in the column of places all the same.
  Set<String> _clashed() {
    final bindings = widget.bindings;
    final clashing = {
      ...bindings.conflictedActionIds,
      ...bindings.touchConflictedActionIds,
    };
    return {
      for (final definition in bindings.definitions)
        if (clashing.contains(definition.id)) ...{
          definition.id,
          ..._foldsOver(definition),
        },
    };
  }

  void _toggleBundle(String bundle) => setState(() {
    if (!_openBundles.remove(bundle)) {
      _openBundles.add(bundle);
    }
  });

  void _toggleShelf(String fold) => setState(() {
    if (!_shutShelves.remove(fold)) {
      _shutShelves.add(fold);
    }
  });

  /// 🗣️I-56-Q1 「검색하면 맞는 묶음이 펼쳐진다」: every fold over what the
  /// search finds opens, and stands open once the search lets go — the
  /// twirl folds it again like any other. Searched, the list lists what it
  /// finds itself (Q4 a); these are the folds it comes back to.
  void _openFoundBundles() {
    final query = _query;
    if (query.isEmpty && _sought == null) {
      return;
    }
    for (final definition in widget.bindings.definitions) {
      if (_found(definition, query)) {
        _shutShelves.removeAll(_foldsOver(definition));
        if (_bundleOf(definition) case final bundle?) {
          _openBundles.add(bundle);
        }
      }
    }
  }

  /// The list searched by [key] — or, null, by no key — and what it finds
  /// opened ([_openFoundBundles]).
  void _seek(SingleActivator? key) {
    _sought = key;
    _openFoundBundles();
  }

  /// Whether the list is searched — by words, by a key, or both.
  bool get _searching => _query.isNotEmpty || _sought != null;

  /// The list's rows: what the search finds, each with where it stands —
  /// or, searching for nothing, the picked shelf's ([_shelfRows]).
  List<Widget> _rows(ThemeData theme) =>
      _searching ? _foundRows(theme) : _shelfRows(theme, _picked);

  /// What the search finds ([_found]) — a brush group's brushes too, where
  /// its title is found by its words — shelf by shelf in the column's
  /// order, each with the shelves it stands on under its name (🗣️Q4: 「검색
  /// · 키로 찾은 줄마다 「타임라인 · 콘티 › 레이어 머리」처럼 자리를 함께
  /// 적는다」).
  List<Widget> _foundRows(ThemeData theme) {
    final bindings = widget.bindings;
    final query = _query;
    final clashed = _clashed();
    final titlesFound = {
      for (final definition in bindings.definitions)
        if (definition.brushPress is BrushGroupPress &&
            _matches(definition, query))
          definition.id,
    };
    return [
      for (final shelf in ShortcutShelf.values)
        for (final definition in bindings.definitions)
          if (definition.shelf == shelf &&
              (_found(definition, query) ||
                  (titlesFound.contains(_bundleOf(definition)) &&
                      _holdsSought(definition))))
            _actionRow(definition, 0, clashed, path: _pathOf(definition)),
    ];
  }

  /// Where [definition] stands: its shelves from the place down, and a
  /// brush's group — or its root section's word.
  String _pathOf(EditorActionDefinition definition) {
    final bundle = switch (definition.brushPress) {
      BrushPresetPress(:final tool, :final group) =>
        group == null
            ? brushRootSectionLabel
            : switch (widget.bindings.definitionFor(
                brushGroupActionId(tool, group),
              )) {
                final title? => actionLabelOf(title),
                null => null,
              },
      _ => null,
    };
    return [
      for (final shelf in definition.shelf.path) _shelfName(shelf),
      ?bundle,
    ].join(' › ');
  }

  /// [picked]'s rows: each tool's row, and a step in under it what is the
  /// tool's — its tiles in the tool library's order, then the shelf that
  /// names it, under its heading — before the next tool's; and the shelves
  /// that name no tool after the rows ([_ShelfLister]).
  List<Widget> _shelfRows(ThemeData theme, ShortcutShelf picked) =>
      (_ShelfLister(this, theme)..shelve(picked, 0)).rows;

  /// Whether [shelf]'s heading stands open — every one does till pressed.
  bool _shelfOpen(ShortcutShelf shelf) =>
      !_shutShelves.contains(_shelfBundleOf(shelf));

  /// [definition]'s row, [depth] steps in — under its name, where it
  /// stands, when [path] is given.
  Widget _actionRow(
    EditorActionDefinition definition,
    int depth,
    Set<String> clashed, {
    String? path,
  }) {
    final bindings = widget.bindings;
    final bundle = path == null ? _bundleOf(definition) : null;
    return _ActionRow(
      key: ValueKey<String>('shortcut-row-${definition.id}'),
      bindings: bindings,
      definition: definition,
      conflicted: bindings.conflictedActionIds.contains(definition.id),
      touchConflicted: bindings.touchConflictedActionIds.contains(
        definition.id,
      ),
      red: clashed.contains(definition.id),
      recording: _recordsFor(definition.id),
      depth: depth,
      path: path,
      bundle: bundle,
      bundleOpen: bundle != null && _openBundles.contains(bundle),
      onToggleBundle: bundle == null ? null : () => _toggleBundle(bundle),
      onRecord: () => _startRecording(_ForAction(definition.id)),
      onRecordOver: (key) =>
          _startRecording(_ForAction(definition.id, replacing: key)),
      onUnassign: () => _unassign(definition.id),
    );
  }

  /// A tool's own shelf's heading in the list, [depth] steps in and
  /// carrying its fold as a brush bundle's title does — in the clash's
  /// [red] where one stands under it.
  Widget _shelfHeading(
    ThemeData theme,
    ShortcutShelf shelf,
    int depth, {
    required bool red,
  }) {
    final fold = _shelfBundleOf(shelf);
    return Padding(
      key: ValueKey<String>('shortcut-shelf-${shelf.name}'),
      padding: EdgeInsets.only(left: depth * _step, top: 2, bottom: 2),
      child: _foldRow(
        () => _toggleShelf(fold),
        Row(
          children: [
            _twirl(fold, open: _shelfOpen(shelf)),
            ..._face(null),
            Expanded(
              child: Text(
                _shelfName(shelf),
                style: _wordsIn(theme, theme.textTheme.labelLarge, red: red),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _rootTitleRow(
    ThemeData theme,
    String bundle,
    int depth, {
    required bool red,
  }) => Padding(
    key: ValueKey<String>('shortcut-row-$bundle'),
    padding: EdgeInsets.only(left: depth * _step, top: 2, bottom: 2),
    child: _foldRow(
      () => _toggleBundle(bundle),
      Row(
        children: [
          _twirl(bundle, open: _openBundles.contains(bundle)),
          ..._face(null),
          Expanded(
            child: Text(
              brushRootSectionLabel,
              style: _wordsIn(theme, theme.textTheme.bodyMedium, red: red),
            ),
          ),
        ],
      ),
    ),
  );

  /// The column of places (Q4 a): each place's name by its colour's mark,
  /// and under it its shelves, each with how many actions stand on it —
  /// the one the list shows in the accent while nothing is searched.
  /// Pressed, a shelf is the list's, and the search lets go.
  Widget _places(ThemeData theme) {
    final clashed = _clashed();
    final definitions = widget.bindings.definitions;
    return ContentScrollbar(
      builder: (context, controller) => ListView(
        key: const ValueKey<String>('shortcut-place-list'),
        controller: controller,
        children: [
          for (final place in ShortcutShelf.places) ...[
            _placeHeading(theme, place, red: clashed.contains(
              _shelfBundleOf(place),
            )),
            for (final shelf in place.shelves)
              _ShelfPick(
                keyValue: 'shortcut-shelf-pick-${shelf.name}',
                label: _shelfName(shelf),
                count: definitions
                    .where((each) => each.shelf.path.contains(shelf))
                    .length,
                picked: !_searching && _picked == shelf,
                red: clashed.contains(_shelfBundleOf(shelf)),
                onPressed: () => setState(() {
                  _picked = shelf;
                  _search.clear();
                  _sought = null;
                }),
              ),
          ],
        ],
      ),
    );
  }

  Widget _placeHeading(
    ThemeData theme,
    ShortcutShelf place, {
    required bool red,
  }) => Padding(
    key: ValueKey<String>('shortcut-place-${place.name}'),
    padding: const EdgeInsets.fromLTRB(6, 8, 6, 3),
    child: Row(
      children: [
        DecoratedBox(
          decoration: ShapeDecoration(
            color: placeColoursOf(place).dot,
            shape: const CircleBorder(),
          ),
          child: const SizedBox.square(dimension: 8),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            _shelfName(place),
            style: _wordsIn(
              theme,
              theme.textTheme.labelLarge,
              red: red,
              color: theme.colorScheme.primary,
            ),
          ),
        ),
      ],
    ),
  );

  /// The list's heading: the picked shelf's place › name — or what is
  /// searched for and how many it finds — and the press that lets the
  /// search go, its place laid while nothing is searched.
  Widget _listHeading(ThemeData theme, int found) {
    final strings = AppText.strings;
    final sought = _sought;
    final words = _search.text.trim();
    final heading = _searching
        ? strings.shortcutFound(
            [
              if (words.isNotEmpty) '“$words”',
              if (sought != null)
                strings.shortcutSoughtKey(keyLabelHere(sought)),
            ].join(' · '),
            found,
          )
        : [for (final shelf in _picked.path) _shelfName(shelf)].join(' › ');
    return SizedBox(
      height: _listHeadingHeight,
      child: Row(
        children: [
          // While the next key is the one sought, the line says so (I-168):
          // what the list will be searched by comes from that key.
          Expanded(
            child: _recording is _ForSearch
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: _recordingHint(
                      theme,
                      'shortcut-search-by-key-hint',
                      inset: false,
                    ),
                  )
                : EllipsisText(
                    heading,
                    key: const ValueKey<String>('shortcut-list-heading'),
                    maxLines: 1,
                    style: theme.textTheme.bodySmall,
                  ),
          ),
          Visibility.maintain(
            visible: _searching,
            child: ControlPressClaim(
              onPressed: _searching ? _clearFilter : null,
              child: TextButton(
                key: const ValueKey<String>('shortcut-filter-clear'),
                onPressed: silentPress(_searching ? _clearFilter : null),
                child: Text(strings.shortcutFilterClear),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The line over the keyboard: the preset, the search by words, the
  /// search by key and the boards.
  ///
  /// 🗣️the-shortcut-window-reads-like-the-pros-Q4 a (유저 2026-12-13): the
  /// drawing approved has them on one line, as the window stands on a 1920
  /// × 1080 screen. ⚠️MY READING: where the window is narrower than the
  /// keyboard at its full size — and the keyboard shrinks to fit — the line
  /// is two: the preset and the boards, then the two searches. One line
  /// left the French field nothing on the least window (관제 · 공통
  /// 2026-12-13: 「창 너비 · 검색 줄 너비를 언어 다섯 모두에서」).
  Widget _head(BuildContext context) {
    final bindings = widget.bindings;
    // 🗣️I-63: the preset the keys below start from — from a list, as every
    // preset is picked (유저 2026-10-12, I-93: 「이런 프리셋 변경은 특히 앱
    // 통틀어서 리스트 팝오버로」).
    final preset = PanelFlyoutButton(
      key: const ValueKey<String>('shortcut-preset'),
      label: _PresetVerbs.nameOf(bindings.preset),
      entriesBuilder: () => _presets.entries(context),
    );
    // 🗣️I-168-Q1 (유저 2026-11-11): 「검색 칸 오른쪽, 같은 줄」 — the
    // search by key stands beside the search by words.
    final searches = [
      Expanded(
        child: TextField(
          key: const ValueKey<String>('shortcut-search-field'),
          controller: _search,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search, size: 18),
            hintText: AppText.strings.shortcutSearch,
            isDense: true,
          ),
          onChanged: (_) => setState(_openFoundBundles),
          inputFormatters: typedText(),
        ),
      ),
      const SizedBox(width: _headGap),
      _KeySearch(
        sought: _sought,
        recording: _recording is _ForSearch,
        onRecord: () => _startRecording(const _ForSearch()),
        onClear: () => setState(() => _sought = null),
      ),
    ];
    return LayoutBuilder(
      builder: (context, room) =>
          room.maxWidth >= ShortcutKeyboard.fullSize.width
          ? Row(
              children: [
                preset,
                const SizedBox(width: _headGap),
                ...searches,
                const SizedBox(width: _headGap),
                _boardSwitch(),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _presetAndBoards(context, preset),
                const SizedBox(height: 8),
                Row(children: searches),
              ],
            ),
    );
  }

  /// The line of [preset] and the boards, over the searches where the
  /// window is narrower than the keyboard at its full size.
  ///
  /// 🗣️the-shortcut-windows-heading-overflows-in-a-narrow-app (found
  /// 2026-12-15 by 저장 during two-chips-fold-a-shortcut-name-into-three-
  /// lines; the user's law there, -Q3 b 「창의 최소 폭을 줄들이 서는 폭으로」,
  /// and -Q2 b's name floor and sideways scroll): the line overflowed a
  /// window 320 wide (the app 400) — Clip Studio's name whole beside the
  /// boards, 9.9 px past it in English, 2.8 in French. It is laid as a row of
  /// the list is: the preset's name cut with … down to [rowNameFloor], and
  /// the line scrolling sideways in its own lane below its least
  /// ([_headingLeast]), as the list does ([_ActionList]).
  /// ⚠️MY READING: that least is no term of the window's ([_leastWidth]):
  /// with the body's padding it came to 282 at most against the window's
  /// 520 (measured 2026-12-15, every preset and language), so a screen with
  /// the room never squeezes it — the pin at 878 says so if that changes.
  Widget _presetAndBoards(BuildContext context, PanelFlyoutButton preset) =>
      OverflowScrollers(
        minWidth: _headingLeast(context, preset),
        child: Row(
          children: [
            // The preset's room is what the boards leave; its name is cut
            // where that room ends.
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: preset,
              ),
            ),
            const SizedBox(width: _headGap),
            _boardSwitch(),
          ],
        ),
      );

  /// Between two things on the line over the keyboard.
  static const double _headGap = 8;

  /// The least width the line of [preset] and the boards is laid out at,
  /// where [context] lays it out: the preset's name whole or at its floor
  /// ([rowNameFloor]), whichever is narrower, and the boards whole.
  static double _headingLeast(
    BuildContext context,
    PanelFlyoutButton preset,
  ) =>
      math.min(
        preset.widthHolding(context, preset.label),
        preset.widthHolding(context, '') + rowNameFloor,
      ) +
      _headGap +
      PillStrip.naturalWidthIn(context, [
        for (final board in KeyboardBoard.values) _boardLabel(board),
      ]);

  /// What [board]'s pill says.
  static String _boardLabel(KeyboardBoard board) =>
      board.shortName ?? AppText.strings.shortcutBoardKorean;

  /// The drawing's head: the board drawn, and the others to switch to
  /// (Q5 a).
  Widget _boardSwitch() => PillStrip(
    items: [
      for (final board in KeyboardBoard.values)
        PillItem(
          keyValue: 'shortcut-board-pick-${board.name}',
          label: _boardLabel(board),
          selected: _board == board,
          onTap: () => setState(() {
            _switchedTo = board;
            _reading = null;
          }),
        ),
    ],
  );

  /// What [cap] shows with [held] held.
  CapLook _lookOf(KeyCap cap, Held held) {
    final press = (cap, held);
    final reading = _boardReading;
    return (
      holders: reading.at(press),
      clash: reading.clashesAt(press),
      sought: _soughtPress == press,
      held: cap.modifier != null && held.has(cap.modifier!),
      reaches: cap.reachesOn(defaultTargetPlatform),
    );
  }

  /// Sized as the import and export windows are: its share of the app
  /// screen by area ([AppWindow.screenShare], F-337), and never smaller than
  /// the 520 × 520 it stood at. 🗣️F-580 (유저 2026-11-10): 「키보드 단축키 창
  /// 좀 더 커도될듯. 너무작음」. ↩️520 × 520 whatever the screen. The
  /// LayoutBuilder stands OUTSIDE the window, as the import window's does:
  /// the screen it shares is the app's, not the dialog's.
  ///
  /// 🗣️F-644 (유저 2026-12-03): 「키보드 단축키 창 너무 크니 이 창만 좀 더
  /// 작게. 가로는 지금의 절반이 되고, 세로는 지금의 2/3가 되도록」 — half
  /// that share's width and two thirds of its height, this window alone; the
  /// 520 × 520 its columns lay out at still holds.
  ///
  /// 🗣️two-chips-fold-a-shortcut-name-into-three-lines-Q3 b (유저 2026-12-15
  /// 「결정대로 추천대로하고」): 「창의 최소 폭을 줄들이 서는 폭으로 — 이름 64 를
  /// 지키는 만큼 창이 넓다」 — never narrower than what every row the list
  /// can show needs ([_leastWidth]), so where the screen has that room the
  /// list never scrolls sideways; where it has not, it does ([_ActionList]).
  /// The least is asked on every build, as the share is: a preset switched
  /// or a wider key recorded while the window is open widens it there and
  /// then. ↩️F-580 · F-644's 「520 × 520 … still holds」: 520 is the least
  /// only where no row needs more — the card measured a Clip Studio preset's
  /// rows at 34 px of name in it, and wanted 568.
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, screen) => _window(
      context,
      AppWindow.screenShare(
        screen,
        least: Size(_leastWidth(context), _leastWindow.height),
        sides: (width: 1 / 2, height: 2 / 3),
      ),
    ),
  );

  /// The 520 × 520 the window stood at (F-580).
  static const Size _leastWindow = Size(520, 520);

  /// The window's least width: [_leastWindow]'s, or what its rows need —
  /// the widest row the list can show ([_everyRow]), its name at its
  /// floor, beside the column of places, in the window's own body padding.
  double _leastWidth(BuildContext context) => math.max(
    _leastWindow.width,
    AppWindow.defaultBodyPadding.horizontal +
        _placesWidth +
        _columnsGap +
        _ActionList.leastWidthOf(context, _everyRow(Theme.of(context))),
  );

  /// Every row the list can show: each shelf's in the column of places,
  /// every fold open. A found row stands no wider than its shelf's — no
  /// step in, no twirl ([_actionRow]).
  List<Widget> _everyRow(ThemeData theme) {
    final lister = _ShelfLister(this, theme, unfolded: true);
    for (final place in ShortcutShelf.places) {
      for (final shelf in place.shelves) {
        lister.shelve(shelf, 0);
      }
    }
    return lister.rows;
  }

  Widget _window(BuildContext context, Size room) {
    final theme = Theme.of(context);
    final bindings = widget.bindings;
    final conflicted = bindings.conflictedActionIds;
    final rows = _rows(theme);

    return AppWindow(
      windowKey: const ValueKey<String>('shortcut-settings-dialog'),
      title: AppText.strings.shortcutTitle,
      titleIcon: Icons.keyboard_outlined,
      onClose: () => Navigator.of(context).pop(),
      width: room.width,
      height: room.height,
      scrollBody: false,
      body: Focus(
        focusNode: _recordFocus,
        onKeyEvent: _onRecordKey,
        child: SizedBox.expand(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _head(context),
              const SizedBox(height: 8),
              ValueListenableBuilder<Held>(
                valueListenable: _shownHeld,
                builder: (context, held, _) => ShortcutKeyboard(
                  board: _board,
                  lookOf: (cap) => _lookOf(cap, held),
                  onPress: _pressCap,
                  onDrop: _dropOn,
                ),
              ),
              // 🗣️F-318 (유저 2026-10-08): 「동일한 단축키 있을때 빨간
              // 경고메시지가 영어로 뜨고」 — the table has had the sentence
              // in every language since the window was localised
              // (`shortcutConflictBanner`); this line went on writing the
              // English one itself.
              //
              // ⛔Its PLACE is always there (「없다가 생기는 UI 금지」): laid
              // out in the program language whether or not a key clashes,
              // and shown when one does. ↩️It was mounted on the clash, and
              // the list under it jumped down a line — two, in the
              // languages the sentence wraps in.
              //
              // 🗣️I-158: who clashes stands beside it ([ShortcutClashNames]),
              // on a half of its own: the sentence wraps the same whatever
              // the names are, so the list under it never moves.
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Visibility.maintain(
                  visible: conflicted.isNotEmpty,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          AppText.strings.shortcutConflictBanner,
                          key: const ValueKey<String>(
                            'shortcut-conflict-banner',
                          ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SizedBox(
                          height: _clashNamesHeight,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: ShortcutClashNames(bindings: bindings),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // 🗣️Q4 a: two columns — the places and their shelves on the
              // left, the shelf picked (or what the search finds) on the
              // right.
              Expanded(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(color: AppColors.hairline),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(width: _placesWidth, child: _places(theme)),
                        const SizedBox(width: _columnsGap),
                        Expanded(
                          child: _ActionList(
                            heading: _listHeading(theme, rows.length),
                            rows: rows,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      // 🗣️the-shortcut-window-reads-like-the-pros-Q3 a (유저 2026-12-13,
      // through 관제): the reset is on the preset list's rows alone
      // ([_PresetVerbs.entries]). ↩️The foot held one 「현재 프리셋 초기화」
      // till then (F-522), the preset in use's.
      actions: [
        AppWindowAction(
          label: AppText.strings.commonClose,
          actionKey: const ValueKey<String>('shortcut-close-button'),
          emphasis: AppWindowActionEmphasis.primary,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}

/// What the window does with its presets — the list its preset button opens,
/// and what each of its rows does.
///
/// ↩️Methods of the window's State until F-522 took it past six hundred
/// lines.
final class _PresetVerbs {
  const _PresetVerbs(this.bindings);

  final EditorShortcutBindings bindings;

  /// A preset's name: one the app ships in the program language — the app's
  /// own name in every one — and the user's as it was given.
  static String nameOf(ShortcutLayout preset) => switch (preset) {
    ShortcutPreset() => AppText.strings.shortcutPresetName(
      preset.name,
      preset.label,
    ),
    UserShortcutPreset(:final name) => name,
  };

  /// The presets, as they are when the list OPENS: the three the app ships,
  /// then the user's own.
  ///
  /// 🗣️I-107-Q1 (유저 2026-10-18): 「프리셋 리스트 추가/삭제 가능하게해서
  /// 사용자 입맛대로 추가해서 설정가능하고」 — in the font list's shape: the
  /// ＋ on the heading, a delete at the end of each row that can go.
  /// 🗣️I-107-Q3 (유저 2026-10-18): 「a + 이름 바꾸기」 · 「프리셋
  /// 복제버튼도 추가」 — a rename beside the delete, and a duplicate on every
  /// row.
  List<PanelFlyoutEntry> entries(BuildContext context) {
    final strings = AppText.strings;
    return [
      PanelFlyoutHeader(
        strings.shortcutPresets,
        action: PanelFlyoutRowAction(
          keyValue: 'shortcut-preset-add',
          icon: Icons.add,
          tooltip: strings.shortcutPresetNew,
          does: PanelFlyoutActionDoes.adds,
          onPressed: () => unawaited(
            _duplicatePreset(
              context,
              bindings.preset,
              title: strings.shortcutPresetNew,
            ),
          ),
        ),
      ),
      for (final preset in ShortcutPreset.values) _presetRow(context, preset),
      if (bindings.userPresets.isNotEmpty) const PanelFlyoutDivider(),
      for (final preset in bindings.userPresets) _presetRow(context, preset),
    ];
  }

  /// [preset]'s row: picked, it comes into use, and its buttons
  /// ([_actionsOf]) beside it.
  PanelFlyoutItem _presetRow(BuildContext context, ShortcutLayout preset) {
    final key = 'shortcut-preset-${preset.id}';
    return PanelFlyoutItem(
      keyValue: key,
      label: nameOf(preset),
      selected: preset == bindings.preset,
      onSelected: () => bindings.setPreset(preset),
      actions: _actionsOf(context, preset, key),
    );
  }

  /// The buttons on [preset]'s row, keyed under its row's [key]: every row
  /// has its duplicate, its export and its reset, and the user's own their
  /// rename and delete beside them.
  List<PanelFlyoutRowAction> _actionsOf(
    BuildContext context,
    ShortcutLayout preset,
    String key,
  ) {
    final strings = AppText.strings;
    return [
      if (preset is UserShortcutPreset)
        PanelFlyoutRowAction(
          keyValue: '$key-rename',
          icon: Icons.drive_file_rename_outline,
          tooltip: strings.shortcutPresetRename,
          onPressed: () => unawaited(_renamePreset(context, preset)),
        ),
      PanelFlyoutRowAction(
        keyValue: '$key-duplicate',
        icon: Icons.content_copy,
        tooltip: strings.shortcutPresetDuplicate,
        does: PanelFlyoutActionDoes.adds,
        onPressed: () => unawaited(
          _duplicatePreset(
            context,
            preset,
            title: strings.shortcutPresetDuplicate,
          ),
        ),
      ),
      // I-142-Q1 · Q4 (유저 2026-10-29): 「주인 자리에서 내보내고」 ·
      // 「프리셋 하나」 — every row's, a shipped one's too: what comes back
      // in through 「파일 열기」 is a new preset of the user's either way.
      PanelFlyoutRowAction(
        keyValue: '$key-export',
        icon: Icons.upload_file_outlined,
        tooltip: strings.shortcutPresetExport,
        onPressed: () => unawaited(_exportPreset(context, preset)),
      ),
      // 🗣️a-built-in-preset-resets-from-its-row (유저 2026-12-13): 「기본
      // 프리셋은 목록에서 리셋버튼 만들고싶어. 프리셋 출력 오른쪽에」 —
      // and -Q2 b: a preset of the user's has it too, back to the keys it
      // was made with. Out where nothing was recorded over it (F-583), in
      // the accent of every reset where something was (I-176-Q1).
      PanelFlyoutRowAction(
        keyValue: '$key-reset',
        icon: Icons.restart_alt,
        tooltip: strings.shortcutResetPreset,
        does: PanelFlyoutActionDoes.resets,
        enabled: bindings.resetChanges(preset),
        onPressed: () => unawaited(_resetPreset(context, preset)),
      ),
      if (preset is UserShortcutPreset)
        PanelFlyoutRowAction(
          keyValue: '$key-delete',
          icon: Icons.delete_outline,
          tooltip: strings.shortcutPresetDelete,
          does: PanelFlyoutActionDoes.deletes,
          onPressed: () => unawaited(_deletePreset(context, preset)),
        ),
    ];
  }

  /// [preset] copied into a new preset under the name the user gives — the
  /// ＋'s copy of the layout in use, and a row's duplicate.
  Future<void> _duplicatePreset(
    BuildContext context,
    ShortcutLayout preset, {
    required String title,
  }) => askThenCommit<String>(
    context,
    dialog: (_) => AppPromptDialog.keyed(
      keyPrefix: 'shortcut-preset-copy',
      title: title,
      titleIcon: Icons.content_copy,
      fieldLabel: AppText.strings.commonNameField,
      initialValue: AppText.strings.copyNamed(nameOf(preset)),
      confirmLabel: AppText.strings.commonSave,
      emptyError: AppText.strings.shortcutPresetNameEmpty,
    ),
    commit: (name) => bindings.duplicatePreset(preset, name),
  );

  /// [preset] written as a shortcut file of its own (I-142), under the name
  /// its row shows.
  Future<void> _exportPreset(BuildContext context, ShortcutLayout preset) {
    final name = nameOf(preset);
    return handPresetFileToUser(
      context,
      name: name,
      kind: AppText.strings.presetKindShortcuts,
      contents: () => shortcutPresetSettingsFile(
        preset,
        name: name,
        keys: bindings.keysOf(preset),
      ),
    );
  }

  Future<void> _renamePreset(
    BuildContext context,
    UserShortcutPreset preset,
  ) => askThenCommit<String>(
    context,
    dialog: (_) => AppPromptDialog.keyed(
      keyPrefix: 'shortcut-preset-rename',
      title: AppText.strings.shortcutPresetRename,
      titleIcon: Icons.drive_file_rename_outline,
      fieldLabel: AppText.strings.commonNameField,
      initialValue: preset.name,
      confirmLabel: AppText.strings.commonRename,
      emptyError: AppText.strings.shortcutPresetNameEmpty,
    ),
    commit: (name) => bindings.renamePreset(preset, name),
  );

  /// A preset of the user's deleted, once the user says so — it holds a
  /// whole layout of keys.
  Future<void> _deletePreset(
    BuildContext context,
    UserShortcutPreset preset,
  ) => confirmThenCommit(
    context,
    dialog: (context) => confirmWindow(
      context,
      ConfirmQuestion(
        keys: confirmDialogKeys('shortcut-preset-delete'),
        title: AppText.strings.shortcutPresetDelete,
        titleIcon: Icons.delete_outline,
        message: AppText.strings.shortcutPresetDeleteBody(preset.name),
      ),
      accept: ConfirmChoice(AppText.strings.commonDelete),
    ),
    commit: () => bindings.deletePreset(preset),
  );

  /// [preset] back as it was made, once the user says so — it can hold a
  /// whole layout of recorded keys.
  ///
  /// 🗣️F-522 (유저 2026-11-01): 「… 누르면 초기화하겟냐고 메시지창
  /// 띄우기」. ↩️「모두 초기화」 fired on the press, and said more than it
  /// did: what was recorded under another preset has always stayed with it.
  Future<void> _resetPreset(BuildContext context, ShortcutLayout preset) =>
      confirmThenCommit(
        context,
        dialog: (context) => confirmWindow(
          context,
          ConfirmQuestion(
            keys: confirmDialogKeys('shortcut-preset-reset'),
            title: AppText.strings.shortcutResetPreset,
            titleIcon: Icons.restart_alt,
            message: AppText.strings.shortcutResetPresetBody(nameOf(preset)),
          ),
          accept: ConfirmChoice(AppText.strings.commonReset),
        ),
        commit: () => bindings.resetPreset(preset),
      );
}

/// One step of the list's depth: the twirl's own width, so a row's words
/// start where the words of the row it folds under do.
const double _step = layerLaneToggleSlotWidth;

/// The clash's names' line, as tall with a pair as with the list's button
/// or with nothing in it.
const double _clashNamesHeight = 28;

/// The column of places' width (Q4 a: the drawing approved, 176 of 784).
const double _placesWidth = 176;

/// Between the column of places and the list.
const double _columnsGap = 8;

/// The list's heading's line, as tall with its button as without.
const double _listHeadingHeight = 28;

/// The rows of a shelf picked in the column of places, laid one shelf at a
/// time ([_ShortcutSettingsDialogState._shelfRows]).
final class _ShelfLister {
  _ShelfLister(this.window, this.theme, {this.unfolded = false})
    : clashed = window._clashed() {
    for (final definition in window.widget.bindings.definitions) {
      (_byShelf[definition.shelf] ??= []).add(definition);
    }
  }

  final _ShortcutSettingsDialogState window;
  final ThemeData theme;

  /// Whether every fold is laid open, whatever the window holds shut — the
  /// rows the window is as wide as ([_ShortcutSettingsDialogState._everyRow]).
  final bool unfolded;
  final Set<String> clashed;
  final rows = <Widget>[];
  final _byShelf = <ShortcutShelf, List<EditorActionDefinition>>{};

  /// The root sections whose word already stands — one a paint tool.
  final _rootsTitled = <String>{};

  /// [definition]'s row, [depth] steps in — under its root section's word,
  /// the first of that section's laid, and shut in its bundle unless that
  /// stands open.
  void put(EditorActionDefinition definition, int depth) {
    final bundle = window._bundleOf(definition);
    if (bundle != null &&
        window._isLoose(definition) &&
        _rootsTitled.add(bundle)) {
      rows.add(
        window._rootTitleRow(
          theme,
          bundle,
          depth,
          red: clashed.contains(bundle),
        ),
      );
    }
    if (bundle == null ||
        definition.brushPress is BrushGroupPress ||
        unfolded ||
        window._openBundles.contains(bundle)) {
      rows.add(window._actionRow(definition, depth, clashed));
    }
  }

  /// [shelf]'s rows, [depth] steps in.
  ///
  /// 🗣️F-580: a tool's row, and a step in under it what is the tool's.
  /// ↩️「세부 도구」 held every tool's tiles and the tool library's shelves
  /// together (F-560).
  void shelve(ShortcutShelf shelf, int depth) {
    final shelfRows = _byShelf[shelf] ?? const <EditorActionDefinition>[];
    final tiles = {
      for (final definition in shelfRows)
        if (definition.toolPress case final SubToolPress press)
          press: definition,
    };
    for (final definition in shelfRows) {
      if (definition.toolPress is SubToolPress) {
        continue;
      }
      put(definition, depth);
      if (definition.toolPress case RailToolPress(:final group)) {
        for (final tile in subToolTilesOf(group)) {
          if (tiles[tile.press] case final tileRow?) {
            put(tileRow, depth + 1);
          }
        }
        // Its heading's twirl in the step its tiles stand in, so its words
        // start where theirs do.
        for (final each in shelf.shelves) {
          if (each.tool == group) {
            _shelveUnder(each, depth);
          }
        }
      }
    }
    // The shelves that name no tool, after the rows: rows after an open
    // shelf's rows would read as that shelf's.
    for (final each in shelf.shelves) {
      if (each.tool == null) {
        _shelveUnder(each, depth);
      }
    }
  }

  void _shelveUnder(ShortcutShelf shelf, int depth) {
    final fold = _ShortcutSettingsDialogState._shelfBundleOf(shelf);
    rows.add(
      window._shelfHeading(theme, shelf, depth, red: clashed.contains(fold)),
    );
    if (unfolded || window._shelfOpen(shelf)) {
      shelve(shelf, depth + 1);
    }
  }
}

/// A shelf in the column of places: its name and how many actions stand
/// on it, in the accent while the list shows it — the selection is colour
/// alone.
class _ShelfPick extends StatelessWidget {
  const _ShelfPick({
    required this.keyValue,
    required this.label,
    required this.count,
    required this.picked,
    required this.red,
    required this.onPressed,
  });

  final String keyValue;
  final String label;
  final int count;
  final bool picked;
  final bool red;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final words = _wordsIn(
      theme,
      theme.textTheme.bodySmall,
      red: red,
      color: picked ? theme.colorScheme.primary : null,
    );
    final shape = AppShapes.container(AppShapes.wellRadius);
    return ControlPressClaim(
      onPressed: onPressed,
      child: InkWell(
        key: ValueKey<String>(keyValue),
        mouseCursor: AppCursors.press,
        customBorder: shape,
        onTap: silentPress(onPressed),
        // The pick is a colour (선택 표시는 색상만), laid on the ink the
        // press draws its hover on.
        child: Ink(
          decoration: ShapeDecoration(
            color: picked
                ? theme.colorScheme.primary.withValues(alpha: 0.22)
                : Colors.transparent,
            shape: shape,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 6, 4),
            child: Row(
              children: [
                Expanded(child: Text(label, style: words)),
                Text(
                  '$count',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColors.textDim,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// [style] as a row writes it: in the banner's red where a clash stands
/// ([_ShortcutSettingsDialogState._clashed]), in [color] everywhere else.
TextStyle? _wordsIn(
  ThemeData theme,
  TextStyle? style, {
  required bool red,
  Color? color,
}) => style?.copyWith(color: red ? theme.colorScheme.error : color);

/// A row that folds, pressed anywhere on itself — [toggle] — its twirl
/// first, left of its words, and only showing.
///
/// 🗣️유저 2026-10-09 (shortcut-presets-anicel-and-clip-studio): 「항목 접게
/// 만든거 좋은데 펼치는거랑 스크롤바랑 겹치는건지 안열림. 그냥 그 줄 누르면
/// 열리도록. 그러고 접기펼치기버튼은 항목 글자 왼쪽에 두도록. 다만 물론
/// 누르는건 그 항목 전체니까 접기펼치기 위젯은 그냥 보이기만할뿐인것임」.
/// ↩️The twirl was the press, at the row's far edge where the layer rail
/// keeps its own (F-29) — and that edge is where the list's scrollbar
/// runs. A control ON the row (a brush group's record · unassign · reset
/// · touch) keeps its own press: the deepest claim wins.
Widget _foldRow(VoidCallback toggle, Widget row) => ControlPressClaim(
  onPressed: toggle,
  child: InkWell(
    mouseCursor: AppCursors.press,
    onTap: silentPress(toggle),
    child: row,
  ),
);

/// The fold of [bundle] — the app's one twirl, showing it ([_foldRow] is
/// the press).
Widget _twirl(String bundle, {required bool open}) => LayerFoldTwirl(
  name: 'shortcut-bundle-$bundle',
  expanded: open,
  across: 24,
  onToggle: null,
);

/// What stands before a line's words: [action]'s face in its room and a
/// gap — the room alone on a heading, so every line's words start where
/// those of the line it folds under do.
///
/// 🗣️the-shortcut-window-shows-each-actions-icon (유저 2026-12-14):
/// 「아래 목록의 브러시 툴 쪽도 브러시아이콘+브러시 툴」.
List<Widget> _face(EditorActionDefinition? action) => [
  ActionIconSlot(action, size: _faceSize),
  const SizedBox(width: _faceGap),
];

const double _faceSize = 18;
const double _faceGap = 6;

/// How wide [_face] stands.
const double _faceRoom = _faceSize + _faceGap;

/// What a recording writes while it waits for its key — a row's, or the
/// search's (I-168): the one sentence, in the program language — [inset]
/// from what stands beside it on a row.
Widget _recordingHint(
  ThemeData theme,
  String keyValue, {
  bool inset = true,
}) => Padding(
  padding: EdgeInsets.symmetric(horizontal: inset ? 8 : 0),
  child: Text(
    AppText.strings.shortcutRecordingHint,
    key: ValueKey<String>(keyValue),
    style: theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.primary,
    ),
  ),
);

/// A row's key as the window shows it — red where it clashes — pressed to
/// record another in its place (🗣️I-204: 「기존 단축키 변경은 해당 키 알약 눌러서
/// 바꿀수있게」).
class _KeyPill extends StatelessWidget {
  const _KeyPill({
    required this.keyValue,
    required this.label,
    required this.red,
    required this.onPressed,
  });

  final String keyValue;
  final String label;
  final bool red;
  final VoidCallback onPressed;

  /// How much wider a pill stands than its label: a compact chip's
  /// paddings and edge in the app's theme — 34 whatever the label
  /// (measured 2026-12-15), as the import table keeps its chips' own.
  static const double chrome = 34;

  /// How wide a pill showing [label] stands, measured by [measure].
  static double widthOf(TextMeasure measure, String label) =>
      measure.size(label).width + chrome;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppTooltip(
      message: AppText.strings.shortcutRecordOver,
      child: ControlPressClaim(
        onPressed: onPressed,
        child: ActionChip(
          key: ValueKey<String>(keyValue),
          label: Text(label, style: theme.textTheme.labelSmall),
          visualDensity: VisualDensity.compact,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          backgroundColor: red ? theme.colorScheme.errorContainer : null,
          onPressed: silentPress(onPressed),
        ),
      ),
    );
  }
}

/// The ⌨ that starts a row's recording: its new key. ↩️The key the list
/// is searched by too (I-168: 「키보드 단축키 지정하는거 재사용해서」), till
/// that became the search's chip ([_KeySearch], -Q6 a).
Widget _recordButton({
  required String keyValue,
  required String tooltip,
  required VoidCallback onPressed,
}) => AppIconButton(
  keyValue: keyValue,
  tooltip: tooltip,
  icon: const Icon(Icons.keyboard),
  onPressed: onPressed,
);

/// What the next key pressed is for ([_ShortcutSettingsDialogState]).
sealed class _Recording {
  const _Recording();
}

/// [actionId]'s new key — one more ([replacing] null, the row's ⌨) or one
/// in [replacing]'s place (its pill pressed, I-204).
final class _ForAction extends _Recording {
  const _ForAction(this.actionId, {this.replacing});

  final String actionId;
  final SingleActivator? replacing;
}

/// The key the list is searched by (I-168).
final class _ForSearch extends _Recording {
  const _ForSearch();
}

/// The search by key beside the search by words (I-168): ONE chip — ⌨
/// and 「단축키 검색」 while no key is sought, pressed to take the next key
/// as the one sought, and the list keeps the actions that hold it; the
/// key sought and ✕ once one is, pressed to let it go.
///
/// 🗣️the-shortcut-window-reads-like-the-pros-Q6 a (유저 2026-12-16,
/// 「시안대로 칩 하나」): the drawing approved (-Q4 a) has this one chip.
/// ↩️I-168's ⌨ (a tooltip and no words), a ↺ that let the key go (「리셋
/// 버튼으로 리셋」) and a slot the key stood in — kept from before the
/// drawing, unasked, when the window was built to it (저장, 12-13).
///
/// ⛔Its PLACE is always the same ([width]), whatever it says (「없다가
/// 생기는 UI 금지」 — the search field beside it keeps its width): words or
/// a key longer than that are shrunk to fit it. The recording's hint
/// stands in the list's heading ([_ShortcutSettingsDialogState.
/// _listHeading]), a line that is always there. ↩️The hint and the key
/// shared the slot, laid as wide as the hint — the French one took 301 of
/// the line, and with the keyboard's boards beside it (Q4 a) the search
/// field came to 68.
class _KeySearch extends StatelessWidget {
  const _KeySearch({
    required this.sought,
    required this.recording,
    required this.onRecord,
    required this.onClear,
  });

  final SingleActivator? sought;
  final bool recording;
  final VoidCallback onRecord;
  final VoidCallback onClear;

  /// The chip's place: Ctrl+Shift+Alt+K with its ✕ at its own size, 179.4
  /// in the app's faces, which holds the words of every language but the
  /// French (en 162.1 · ja 153.6 · ko 108.4 · zh 107.5; fr 211.6, shrunk —
  /// measured 2026-12-16).
  static const double width = 180;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final key = recording ? null : sought;
    final onPressed = key == null ? onRecord : onClear;
    final words = theme.textTheme.labelSmall;
    return SizedBox(
      width: width,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: width),
          child: settingsHelpTooltip(
            key == null ? null : AppText.strings.shortcutSearchByKeyClear,
            ControlPressClaim(
              onPressed: onPressed,
              child: ActionChip(
                key: const ValueKey<String>('shortcut-search-by-key'),
                avatar: const Icon(Icons.keyboard, size: 16),
                label: key == null
                    ? Text(AppText.strings.shortcutSearchByKey, style: words)
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            keyLabelHere(key),
                            key: const ValueKey<String>(
                              'shortcut-search-by-key-sought',
                            ),
                            style: words,
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.close, size: 12),
                        ],
                      ),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                // The key sought wears the accent's wash — a state shown
                // by colour alone, as a picked pill is.
                backgroundColor: key == null
                    ? null
                    : theme.colorScheme.primaryContainer,
                onPressed: silentPress(onPressed),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The window's rows, in a scrollbar lane of their own.
///
/// 🗣️F-590 (유저 2026-11-15): 「키보드 단축키 창, 스크롤바랑 내부
/// 리셋버튼이랑 겹치니 스크롤바 확실하게 공간 주도록」 — H35's law
/// ([ContentScrollbar]), as Preferences keeps its content's lane (F-440):
/// reserved beside the rows, and there whether they overflow or not.
/// ↩️The list scrolled under the app root's bar, laid OVER its end edge
/// while it overflowed — and a row ends flush with that edge, in its reset
/// button (measured: 0px between them, under an 8px bar).
///
/// 🗣️two-chips-fold-a-shortcut-name-into-three-lines-Q2 b (유저 2026-12-15
/// 「제안대로하자.」): 「그래도 모자라는 아주 작은 창(앱 약 400 px)에선 목록이
/// 옆으로 스크롤」 — the list is laid out no narrower than its widest row
/// stands whole in ([_ActionRow.leastWith]) and scrolls sideways at that
/// width, the import window's law for its table (「이름은 표시도안되고」,
/// 유저 2026-09-11) — its lane along the bottom only while it does.
/// ⚠️MY READING: its [heading] is the list's, laid over the rows' width
/// and scrolled with them, as the import table's header is — on its own it
/// overflowed that window, its button wider than the list (French, 22 px).
/// 🗣️-Q3 b (유저 2026-12-15): the window is as wide as its rows need where
/// the screen has the room ([_ShortcutSettingsDialogState._leastWidth]), so
/// this scroll is for the screen that has not.
class _ActionList extends StatelessWidget {
  const _ActionList({required this.heading, required this.rows});

  final Widget heading;
  final List<Widget> rows;

  /// The least width a list of [rows] is laid out at, where [context] lays
  /// it out: its widest row's ([_ActionRow.leastWith]) and its lane.
  static double leastWidthOf(BuildContext context, Iterable<Widget> rows) {
    final measure = TextMeasure(
      context,
      Theme.of(context).textTheme.labelSmall,
    );
    // A glyph narrower than its box: an icon button stands at its least.
    final button = appIconButtonBoxOnGrid(
      context,
      AppIconButtonSize.bar,
    ).minWidth;
    final widest = rows.whereType<_ActionRow>().fold(
      0.0,
      (widest, row) =>
          math.max(widest, row.leastWith(measure, buttonWidth: button)),
    );
    return widest + ContentScrollbar.laneIn(context);
  }

  @override
  Widget build(BuildContext context) {
    return OverflowScrollers(
      minWidth: leastWidthOf(context, rows),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          heading,
          Expanded(
            child: ContentScrollbar(
              builder: (context, controller) => ListView(
                key: const ValueKey<String>('shortcut-action-list'),
                controller: controller,
                children: rows,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One action's row: its name, its keys and touch gesture, and its record ·
/// unassign · reset buttons — a brush group's title folding its bundle.
///
/// ↩️A method of the window's State until 2026-10-10, when the shelves
/// (Q1) took the State past six hundred lines.
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    super.key,
    required this.bindings,
    required this.definition,
    required this.conflicted,
    required this.touchConflicted,
    required this.red,
    required this.recording,
    required this.depth,
    required this.onRecord,
    required this.onRecordOver,
    required this.onUnassign,
    this.path,
    this.bundle,
    this.bundleOpen = false,
    this.onToggleBundle,
  });

  /// Where it stands, written under its name — a found row's (Q4).
  final String? path;

  final EditorShortcutBindings bindings;
  final EditorActionDefinition definition;
  final bool conflicted;
  final bool touchConflicted;

  /// Whether its name stands red: a clash is on it, or, a group's title,
  /// on what it folds.
  final bool red;

  /// What this row is recording, or null.
  final _ForAction? recording;

  /// How many steps its shelf stands in ([ShortcutShelf.path]).
  final int depth;
  final VoidCallback onRecord;

  /// Records a key in the place of one of the row's — its pill pressed.
  final ValueChanged<SingleActivator> onRecordOver;
  final VoidCallback onUnassign;

  /// The brush bundle it stands in, or null; a group's title folds it.
  final String? bundle;
  final bool bundleOpen;
  final VoidCallback? onToggleBundle;

  /// How much of a row its keys and its touch gesture may take before they
  /// wrap — the name and the row's buttons keep the rest.
  ///
  /// ⚠️NOT the approved drawing's 42% (-Q4 a): that box holds the keys
  /// alone, its hand standing beside it, while this one holds the touch
  /// gesture too (F-318). 0.42 of it put the gesture on a line of its own
  /// under two keys — a shape the drawing never shows (card two-chips-
  /// fold-a-shortcut-name-into-three-lines, measured in all five languages
  /// on the least window, 2026-12-13).
  static const double _keysShare = 0.6;

  /// The keys' box in a row [row] wide whose name and keys share [room]:
  /// their share of the row, and never into the name's floor.
  static double _keysIn({required double row, required double room}) =>
      math.max(
        0,
        // The share was measured on rows with no face: its room comes off
        // the row before the keys take theirs.
        math.min((row - _faceRoom) * _keysShare, room - rowNameFloor),
      );

  /// What stands after a pill on its line.
  static const double _pillGap = 4;

  /// The touch gesture's hand, alone while none is set, and how far its
  /// trigger reaches past what it shows on either side.
  static const double _touchGlyph = 18;
  static const double _touchInset = 4;

  /// How much wider the gesture's chip stands than its word: a pill's
  /// chrome ([_KeyPill.chrome]) and the hand before the word (measured
  /// 2026-12-15).
  static const double _touchChipChrome = 50;

  /// The record · unassign · reset buttons at the row's end.
  static const int _buttons = 3;

  /// How wide the touch gesture's trigger stands, showing [touch].
  static double _touchWidthOf(TextMeasure measure, TouchGesture? touch) =>
      2 * _touchInset +
      switch (touch) {
        null => _touchGlyph,
        final gesture => measure.size(gesture.label).width + _touchChipChrome,
      };

  bool get _titlesBundle => definition.brushPress is BrushGroupPress;

  /// How many steps in the row stands: its shelf's [depth], and a brush a
  /// step in from its bundle's title — each row's words where the words of
  /// the row it folds under start.
  int get _steps => bundle != null && !_titlesBundle ? depth + 1 : depth;

  /// The bundle this row's twirl folds — a brush group's title's — or null.
  String? get _folds => bundle != null && _titlesBundle ? bundle : null;

  /// [activator] as its pill says it.
  String _keyLabel(SingleActivator activator) =>
      keyLabelHere(bindings.shownActivatorFor(definition.id, activator));

  /// The least width the row stands whole in, its buttons [buttonWidth]
  /// each: its steps in, its twirl and face, its name's floor, its keys
  /// wrapped as narrow as the widest of them — a pill or the gesture — and
  /// its buttons; and a row whose share holds that widest ([_keysIn]).
  /// ⚠️A recording's hint is not counted: it is words, and wraps.
  double leastWith(TextMeasure measure, {required double buttonWidth}) {
    final widestKey = [
      _touchWidthOf(measure, bindings.touchGestureFor(definition.id)),
      for (final activator in bindings.activatorsFor(definition.id))
        _KeyPill.widthOf(measure, _keyLabel(activator)) + _pillGap,
    ].reduce(math.max);
    final beside =
        (_folds == null ? 0 : _step) +
        _faceRoom +
        rowNameFloor +
        widestKey +
        _buttons * buttonWidth;
    return _steps * _step +
        math.max(beside, _faceRoom + widestKey / _keysShare);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final activators = bindings.activatorsFor(definition.id);
    final touchGesture = bindings.touchGestureFor(definition.id);

    // The keys recorded on the row and its touch gesture — what stands
    // between its name and its buttons.
    // 🗣️I-204: a pill pressed records the key in its place, and the ⌨ one
    // more after them — the hint stands where the key will.
    final replacing = recording?.replacing;
    final keys = <Widget>[
      for (final activator in activators)
        if (replacing != null && activatorsEqual(activator, replacing))
          _recordingHint(theme, 'shortcut-recording-hint')
        else
          Padding(
            padding: const EdgeInsets.only(right: _pillGap),
            child: _KeyPill(
              keyValue: 'shortcut-key-${definition.id}-'
                  '${singleActivatorLabel(activator)}',
              label: _keyLabel(activator),
              red: conflicted,
              onPressed: () => onRecordOver(activator),
            ),
          ),
      if (recording != null && replacing == null)
        _recordingHint(theme, 'shortcut-recording-hint'),
      // The TOUCH binding (R11-⑨): one multi-finger gesture per
      // action, picked from the fixed vocabulary — same custom feel
      // as the key bindings, same conflict highlighting.
      // R6 #4: the shared flyout. These rows carried no `height`, so
      // they came out at Material's 48 beside the app's 32.
      //
      // ✅The sentinel is gone with the migration: a flyout item carries
      // a CALLBACK rather than a value, so "None" simply passes null and
      // no longer has to be told apart from a dismissal.
      PanelFlyoutTrigger(
        key: ValueKey<String>('shortcut-touch-${definition.id}'),
        tooltip: AppText.strings.shortcutTouch,
        padding: const EdgeInsets.symmetric(horizontal: _touchInset),
        entriesBuilder: () =>
            <TouchGesture?>[null, ...TouchGesture.values]
                .asFlyoutValueChoices(
                  current: touchGesture,
                  choiceOf: (gesture) => PanelFlyoutChoice(
                    key:
                        'shortcut-touch-${definition.id}-'
                        '${gesture?.name ?? 'none'}',
                    label: gesture?.label ?? AppText.strings.commonNone,
                  ),
                  onPicked: (gesture) => bindings.setTouchGesture(
                    definition.id,
                    gesture,
                  ),
                ),
        child: touchGesture == null
            ? Icon(
                Icons.touch_app_outlined,
                size: _touchGlyph,
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.5,
                ),
              )
            : Chip(
                label: Text(
                  touchGesture.label,
                  style: theme.textTheme.labelSmall,
                ),
                avatar: const Icon(Icons.touch_app_outlined, size: 14),
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: touchConflicted
                    ? theme.colorScheme.errorContainer
                    : null,
              ),
      ),
    ];

    final folds = _folds;
    return Padding(
      padding: EdgeInsets.only(left: _steps * _step, top: 2, bottom: 2),
      // 🗣️F-318: the row gained a button, and a row with several keys
      // and a touch gesture was already within a few pixels of its
      // width. The keys and the gesture take what they need up to
      // [_keysShare] of the row and WRAP past it — the name keeps the
      // rest, and no row overflows whatever is recorded on it.
      // ↩️「the name keeps the rest」 — down to nothing: a 440 window left
      // names 2 px, and at 320 the rows overflowed (measured 2026-12-15).
      // 🗣️two-chips-fold-a-shortcut-name-into-three-lines-Q2 b (유저
      // 2026-12-15 「제안대로하자.」): 「더 좁아지면 키 상자가 먼저 더 접히고
      // 이름은 64 px(약 한자 5 · 영문 10자) + … 를 지킨다」 — the keys take no
      // more than leaves the name its floor ([_keysIn], [rowNameFloor]),
      // and the list scrolls sideways where even their widest cannot stand
      // beside it ([_ActionList]).
      child: LayoutBuilder(
        builder: (context, constraints) {
          final row = Row(
            children: [
              if (folds != null) _twirl(folds, open: bundleOpen),
              ..._face(definition),
              // The name's and the keys' room, exactly what the twirl, the
              // face and the buttons leave.
              Expanded(
                child: LayoutBuilder(
                  builder: (context, room) => Row(
                    children: [
                      Expanded(child: _grip(theme)),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: _keysIn(
                            row: constraints.maxWidth,
                            room: room.maxWidth,
                          ),
                        ),
                        child: Wrap(
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          runSpacing: 2,
                          children: keys,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _recordButton(
                keyValue: 'shortcut-record-${definition.id}',
                tooltip: AppText.strings.shortcutRecordNew,
                onPressed: onRecord,
              ),
              // Dead on a row with no key: there is nothing to take off.
              AppIconButton(
                keyValue: 'shortcut-unassign-${definition.id}',
                tooltip: AppText.strings.shortcutUnassign,
                icon: const Icon(Icons.backspace_outlined),
                onPressed: activators.isEmpty
                    ? null
                    : onUnassign,
              ),
              AppIconButton(
                keyValue: 'shortcut-reset-${definition.id}',
                tooltip: AppText.strings.shortcutResetToDefault,
                icon: const Icon(Icons.restart_alt),
                onPressed:
                    bindings.isOverridden(definition.id) ||
                        bindings.isTouchOverridden(definition.id)
                    ? () => bindings.resetAction(definition.id)
                    : null,
                resets: true,
              ),
            ],
          );
          return folds == null ? row : _foldRow(onToggleBundle!, row);
        },
      ),
    );
  }

  /// The row's name — and, a found row's, where it stands under it.
  ///
  /// 🗣️Q2 a: 「목록에서 동작을 키 위로 끌어 놓아 지정」 — the name is the
  /// grip: a drag that starts on it is the row's (control_press_claim.dart),
  /// and it drops on a key of the drawing.
  Widget _grip(ThemeData theme) {
    // 🗣️-Q4 a: in the approved drawing a row's name is ONE line, cut where
    // its room ends, as its path is — the keys wrap, the name does not
    // (card two-chips-fold-a-shortcut-name-into-three-lines: two keys
    // folded 「カンバス表示を右に回転」 into three lines).
    final name = EllipsisText(
      actionLabelOf(definition),
      maxLines: 1,
      style: _wordsIn(theme, theme.textTheme.bodyMedium, red: red),
    );
    final where = path;
    return OwningDraggable<String>(
      data: definition.id,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: DragChip(
        items: [
          (
            icon:
                definition.icon ??
                editorActionIcon(definition.id) ??
                Icons.keyboard_outlined,
            label: actionLabelOf(definition),
          ),
        ],
      ),
      child: where == null
          ? name
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                name,
                EllipsisText(
                  where,
                  maxLines: 1,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppColors.textDim,
                  ),
                ),
              ],
            ),
    );
  }
}
