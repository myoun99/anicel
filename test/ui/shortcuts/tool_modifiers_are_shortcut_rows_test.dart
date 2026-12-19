import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show SingleActivator;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart';
import 'package:anicel/src/ui/brush/temporary_tool.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_key_holds.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_activator_codec.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_presets.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_shelf.dart';
import 'package:anicel/src/ui/shortcuts/tool_modifier.dart';
import 'package:anicel/src/ui/shortcuts/tool_modifier_held.dart';

/// 🗣️F-714-Q1 ① (유저 2026-12-16): 「일단 그런 도구 수정자도 그냥 단축키에
/// 싹 등록하자. 애초에 단축키가 중복되서 발생한것으로 보이니까」 — and -Q4 a
/// (the same day): 「뜻마다 한 줄」. Each meaning a tool reads while it
/// drags is a row of the shortcut window, and the tools read the row.
void main() {
  EditorActionDefinition rowOf(ToolModifier meaning) =>
      editorActionDefinitions.singleWhere(
        (definition) => definition.toolModifier == meaning,
      );

  String keysOf(Iterable<SingleActivator> keys) =>
      keys.map(singleActivatorLabel).join(' · ');

  const shift = [SingleActivator(modifiersAlone, shift: true)];
  const control = [SingleActivator(modifiersAlone, control: true)];

  test('one row a meaning, under 캔버스 › 도구 › 도구 수정자, its keys '
      'modifiers alone — and never an intent', () {
    final bindings = EditorShortcutBindings();
    addTearDown(bindings.dispose);
    final dispatched = {
      for (final intent in bindings.shortcuts.values)
        (intent as EditorActionIntent).actionId,
    };
    for (final meaning in ToolModifier.values) {
      final row = rowOf(meaning);
      expect(row.shelf, ShortcutShelf.toolModifiers, reason: '$meaning');
      expect(row.shelf.path, [
        ShortcutShelf.canvas,
        ShortcutShelf.tools,
        ShortcutShelf.toolModifiers,
      ]);
      expect(row.defaultActivators.every(isModifiersAlone), isTrue);
      expect(row.dispatched, isFalse, reason: '$meaning');
      expect(dispatched, isNot(contains(row.id)), reason: '$meaning');
    }
  });

  test('each preset gives a meaning the key every tool read for it till '
      'then — but TVPaint, whose selections subtract by a mode of its '
      'tool panel, never a key: no key', () {
    const asTheyWere = {
      ToolModifier.constrain: 'Shift',
      ToolModifier.addToSelection: 'Shift',
      ToolModifier.subtractFromSelection: 'Alt',
      ToolModifier.farCorner: 'Alt',
      ToolModifier.fromCentre: 'Alt',
      ToolModifier.grabTextBox: 'Ctrl',
    };
    for (final preset in ShortcutPreset.values) {
      expect(
        {
          for (final meaning in ToolModifier.values)
            meaning: keysOf(presetActivators(preset, rowOf(meaning))),
        },
        {
          ...asTheyWere,
          if (preset == ShortcutPreset.tvpaint)
            ToolModifier.subtractFromSelection: '',
        },
        reason:
            '${preset.name} — under TVPaint the pan holds Alt, and the far '
            'corner and the centre keep it all the same: a key held before '
            'a press is the hold\'s, one pressed during it the tool\'s '
            '(-Q1 b), so neither takes it from the other',
      );
    }
  });

  test('two rows on one key clash only where one drag reads both in one '
      'moment — a hold, or a pressed action, and a tool modifier never', () {
    final bindings = EditorShortcutBindings()
      ..setPreset(ShortcutPreset.anicel);
    addTearDown(bindings.dispose);
    expect(
      bindings.conflictedActionIds,
      isEmpty,
      reason: 'Shift twice, Alt three times and the eyedropper\'s',
    );

    bindings.setActivators(EditorActionIds.fromCentreModifier, shift);
    expect(bindings.conflictedActionIds, {
      EditorActionIds.constrainModifier,
      EditorActionIds.fromCentreModifier,
    }, reason: 'a shape reads both at every move — the add on Shift too, '
        'clashing with neither');
    expect(bindings.keyClashes.single.holders, [
      EditorActionIds.constrainModifier,
      EditorActionIds.fromCentreModifier,
    ]);
    bindings
      ..setActivators(EditorActionIds.fromCentreModifier, [
        const SingleActivator(modifiersAlone, alt: true),
      ])
      ..setActivators(EditorActionIds.subtractFromSelectionModifier, shift);
    expect(bindings.conflictedActionIds, {
      EditorActionIds.constrainModifier,
      EditorActionIds.addToSelectionModifier,
      EditorActionIds.subtractFromSelectionModifier,
    }, reason: 'an outline reads the add and the subtract at its press, '
        'and the subtract with the trace\'s constraint as the hand comes '
        'up');

    bindings
      ..setActivators(EditorActionIds.subtractFromSelectionModifier, [
        const SingleActivator(modifiersAlone, alt: true),
      ])
      ..setActivators(EditorActionIds.farCornerModifier, control)
      ..setActivators(EditorActionIds.undo, shift);
    expect(
      bindings.conflictedActionIds,
      isEmpty,
      reason: 'the far corner beside the text box\'s grab on Ctrl, and a '
          'pressed action on Shift alone, which runs with nothing between',
    );
    bindings.setActivators(EditorActionIds.redo, shift);
    expect(bindings.conflictedActionIds, {
      EditorActionIds.undo,
      EditorActionIds.redo,
    }, reason: 'two pressed actions clash as ever');
  });

  test('with no shell around a canvas, a meaning holds the registry\'s '
      'keys', () {
    expect(ToolModifierKeys.bound, isNull, reason: 'premise');
    for (final meaning in ToolModifier.values) {
      expect(
        ToolModifierKeys.of(meaning),
        rowOf(meaning).defaultActivators,
      );
    }
  });

  group('held as the bindings say', () {
    late EditorShortcutBindings bindings;

    setUp(() {
      bindings = EditorShortcutBindings()..setPreset(ShortcutPreset.anicel);
      ToolModifierKeys.bound = bindings.activatorsFor;
    });
    tearDown(() {
      ToolModifierKeys.bound = null;
      bindings.dispose();
    });

    testWidgets('🚨rebound, the constraint is its new key and not Shift — '
        'with more held or not; the add keeps Shift', (tester) async {
      bindings.setActivators(EditorActionIds.constrainModifier, control);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      expect(ToolModifier.constrain.isHeld, isFalse);
      expect(ToolModifier.addToSelection.isHeld, isTrue);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      expect(ToolModifier.constrain.isHeld, isTrue);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      expect(ToolModifier.constrain.isHeld, isTrue, reason: 'more held');
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(ToolModifier.constrain.isHeld, isFalse);
    });

    testWidgets('a key of two modifiers is held with both; a row with no key '
        'never', (tester) async {
      bindings
        ..setActivators(EditorActionIds.farCornerModifier, const [
          SingleActivator(modifiersAlone, control: true, alt: true),
        ])
        ..setActivators(EditorActionIds.subtractFromSelectionModifier, []);

      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      expect(ToolModifier.farCorner.isHeld, isFalse, reason: 'Alt alone');
      expect(ToolModifier.subtractFromSelection.isHeld, isFalse);
      expect(ToolModifier.fromCentre.isHeld, isTrue, reason: 'Alt as was');
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      expect(ToolModifier.farCorner.isHeld, isTrue);
      expect(
        ToolModifier.fromCentre.isHeld,
        isTrue,
        reason: 'Alt with more held is held — as Alt was read till then',
      );
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    });

    testWidgets('⌘ is the Ctrl the registry writes, as the text box\'s grab '
        'always read it', (tester) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      expect(ToolModifier.grabTextBox.isHeld, isTrue);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      expect(ToolModifier.grabTextBox.isHeld, isFalse);
    });
  });

  testWidgets('the shell\'s held keys tell the tools the window\'s bindings, '
      'and take them back as they go — not the newer shell\'s', (
    tester,
  ) async {
    EditorKeyHolds holdsOver(EditorShortcutBindings bindings) {
      final tool = ValueNotifier(BrushToolState.defaults);
      addTearDown(tool.dispose);
      final strokeLive = ValueNotifier(false);
      addTearDown(strokeLive.dispose);
      return EditorKeyHolds(
        bindings: bindings,
        temporaryTool: TemporaryTool(
          memory: ToolHoldMemory(),
          current: () => tool.value,
          bring: (held) => tool.value = tool.value.copyWith(tool: held),
        ),
        strokeLive: strokeLive,
      );
    }

    final first = EditorShortcutBindings();
    final second = EditorShortcutBindings();
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    addTearDown(() => ToolModifierKeys.bound = null);

    final older = holdsOver(first);
    expect(ToolModifierKeys.bound, first.activatorsFor);
    final newer = holdsOver(second);
    older.dispose();
    expect(ToolModifierKeys.bound, second.activatorsFor);
    newer.dispose();
    expect(ToolModifierKeys.bound, isNull);
  });

  test('the table of what is read in one moment answers either way round, '
      'and a meaning with itself is no pair', () {
    for (final a in ToolModifier.values) {
      expect(toolModifiersReadTogether(a, a), isFalse, reason: '$a');
      for (final b in ToolModifier.values) {
        expect(
          toolModifiersReadTogether(a, b),
          toolModifiersReadTogether(b, a),
          reason: '$a · $b',
        );
      }
    }
  });
}
