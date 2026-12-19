import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_presets.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_store.dart';
import 'package:anicel/src/ui/shortcuts/touch_shortcuts.dart';
import 'package:flutter_test/flutter_test.dart';

/// The id 1.0.0 saved a key to add a colour key under (build 1111's head,
/// 995947b75: `'effect-add-${kind.jsonValue}'`, the word `colorKey`).
const _saved = 'effect-add-colorKey';

/// 🗣️fx-color-key-opacity-Q1 (유저 2026-12-18) renamed the colour key's
/// word, and with it the action that adds one; 🗣️유저 2026-12-09 (card
/// files-open-across-versions-from-the-public-release): 「파일 호환은
/// 프로들 하는방식대로」 — a key 1.0.0 recorded to add one adds one here.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a key and a gesture 1.0.0 recorded to add a colour key add one '
      'here, wherever the file holds them', () {
    final now = addEffectActionId(EffectKind.colorKey);
    expect(now, isNot(_saved), reason: '⛔premise: the action was renamed');
    const pressed = [
      {'key': 107},
    ];
    final bindings = EditorShortcutBindings();
    addTearDown(bindings.dispose);

    final read = shortcutSettingsFromPayload({
      'version': ShortcutSettingsStore.version,
      'command': 'ctrl',
      'preset': 'mine',
      'overrides': {
        'clipStudio': {_saved: pressed},
        'mine': {_saved: pressed},
      },
      'presets': [
        {
          'id': 'mine',
          'name': 'Mine',
          'base': 'tvpaint',
          'keys': {_saved: pressed},
        },
      ],
      'touch': {_saved: 'fourFingerTap'},
    }, keeps: bindings.keeps)!;

    final mine = read.userPresets.single;
    final held = {
      'recorded': read.recorded[ShortcutPreset.clipStudio]!,
      'a preset of the user\'s': mine.ownKeys,
      'recorded under it': mine.recorded,
    };
    for (final MapEntry(key: where, value: keys) in held.entries) {
      expect(keys.keys, [now], reason: where);
      expect(keys[now], hasLength(1), reason: where);
    }
    expect(read.touch, {now: TouchGesture.fourFingerTap});
  });
}
