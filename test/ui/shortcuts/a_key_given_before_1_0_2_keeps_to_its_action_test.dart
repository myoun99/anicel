import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_activator_codec.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_presets.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/project_scratch_folder.dart';

/// 1.0.2 gave Shift+↑ · ↓ (and, under anicel's keys, Shift+W · S) to the
/// walk of the layers in a cel (F-761). A key somebody had given another
/// action by then presses that one still, and nothing warns of a clash they
/// did not make (관제 2027-01-01, card F-759).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const up = SingleActivator(LogicalKeyboardKey.arrowUp, shift: true);
  const down = SingleActivator(LogicalKeyboardKey.arrowDown, shift: true);
  const w = SingleActivator(LogicalKeyboardKey.keyW, shift: true);
  const given = EditorActionIds.onionSkinToggle;
  final saved = [singleActivatorToJson(up)];

  /// The bindings of an install whose shortcut file holds [document].
  Future<EditorShortcutBindings> opened(
    Map<String, Object?> document, {
    String? path,
  }) async {
    final folder = Directory.systemTemp.createTempSync('anicel-keys');
    deleteAfterSessionEnds(folder);
    final at = path ?? '${folder.path}/shortcut_overrides.json';
    if (path == null) {
      File(at).writeAsStringSync(
        jsonEncode({'version': ShortcutSettingsStore.version, ...document}),
      );
    }
    final bindings = EditorShortcutBindings(
      store: ShortcutSettingsStore(filePath: at),
    );
    addTearDown(bindings.dispose);
    await bindings.restore();
    return bindings;
  }

  /// The action [key] presses.
  String? pressedBy(EditorShortcutBindings bindings, SingleActivator key) {
    for (final MapEntry(key: form, :value) in bindings.shortcuts.entries) {
      final plain = form is SheetTurnedActivator ? form.timeline : form;
      if (plain is SingleActivator && activatorsEqual(plain, key)) {
        return (value as EditorActionIntent).actionId;
      }
    }
    return null;
  }

  for (final (name, document) in <(String, Map<String, Object?>)>[
    for (final preset in ShortcutPreset.values)
      (
        'recorded under ${preset.name}',
        {
          'command': 'ctrl',
          'preset': preset.name,
          'overrides': {
            preset.name: {given: saved},
          },
          'presets': const <Object?>[],
        },
      ),
    (
      'in a preset of their own',
      {
        'command': 'ctrl',
        'preset': 'mine',
        'overrides': const <String, Object?>{},
        'presets': [
          {
            'id': 'mine',
            'name': 'Mine',
            'base': 'anicel',
            'keys': {given: saved},
          },
        ],
      },
    ),
    (
      'recorded over a preset of their own',
      {
        'command': 'ctrl',
        'preset': 'mine',
        'overrides': {
          'mine': {given: saved},
        },
        'presets': [
          {
            'id': 'mine',
            'name': 'Mine',
            'base': 'tvpaint',
            'keys': const <String, Object?>{},
          },
        ],
      },
    ),
  ]) {
    test('🚨Shift+↑ given to another action $name before 1.0.2 presses it '
        'still, and clashes with nothing — then, and once it is saved', () async {
      final bindings = await opened(document);
      void expectTheirs(EditorShortcutBindings held) {
        expect(pressedBy(held, up), given);
        expect(held.conflictedActionIds, isEmpty);
        expect(held.holds(EditorActionIds.innerLayerUp, up), isFalse);
        expect(pressedBy(held, down), EditorActionIds.innerLayerDown);
        if (held.preset.base == ShortcutPreset.anicel) {
          expect(pressedBy(held, w), EditorActionIds.innerLayerUp);
        } else {
          expect(held.activatorsFor(EditorActionIds.innerLayerUp), isEmpty);
        }
      }

      expectTheirs(bindings);
      // Any key recorded since writes the file anew.
      bindings.setActivators(EditorActionIds.canvasRotateCcw, const []);
      await bindings.pendingPersist;
      expectTheirs(
        await opened(const {}, path: bindings.store!.filePath),
      );
    });
  }

  test('with no key of theirs given, both walks hold what they came with', () async {
    final bindings = await opened({
      'command': 'ctrl',
      'preset': 'clipStudio',
      'overrides': const <String, Object?>{},
      'presets': const <Object?>[],
    });
    expect(pressedBy(bindings, up), EditorActionIds.innerLayerUp);
    expect(pressedBy(bindings, down), EditorActionIds.innerLayerDown);
    expect(bindings.isOverridden(EditorActionIds.innerLayerUp), isFalse);
  });

  test('one of their keys given another action since clashes as any does '
      '(I-158), and still does when the file is read again', () async {
    final bindings = await opened({
      'command': 'ctrl',
      'preset': 'clipStudio',
      'overrides': const <String, Object?>{},
      'presets': const <Object?>[],
    });
    bindings.recordKey(given, up);
    await bindings.pendingPersist;
    final clashing = {given, EditorActionIds.innerLayerUp};
    expect(bindings.conflictedActionIds, clashing);
    final again = await opened(const {}, path: bindings.store!.filePath);
    expect(again.conflictedActionIds, clashing);
  });
}
