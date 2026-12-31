// 🗣️I-63 (유저 2026-10-07): 「tvp기반,클튜기반,anicel 이렇게 세개 두고싶음」,
// and how a program's keys become a preset (I-63-Q3): 「초안대로 — 그
// 프로그램을 최대한 닮게」 = 「공식 키가 있는 줄은 그 프로그램의 키로, 없는
// 줄은 anicel 의 키 그대로. 키가 부딪히면 그 프로그램의 뜻을 따른다」 —
// ↩️and F-417 (유저 2026-10-20) turned the rows a program does not name to the
// other program's keys: 「클튜에서 확인안된것들은 tvp기반, tvp에서
// 확인안된건 클튜기반으로」 — and a row neither names, or one whose every
// key the preset's own program took, has none (F-417-Q1 · Q2, 10-21:
// 「키 없이 둔다」 both).
//
// A PRESET IS THE KEYS THE SHORTCUT WINDOW STARTS FROM: the bindings read
// their defaults through the one in use, keep what was recorded under each
// apart, and the window picks between them.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/brush_blend_mode.dart';
import 'package:anicel/src/models/canvas_shape_kind.dart';
import 'package:anicel/src/models/layer_effect.dart' show EffectKind;
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/ui/brush/brush_tool_state.dart'
    show CanvasTool, canvasToolRailGroup, canvasToolShapes;
import 'package:anicel/src/ui/brush/tool_press.dart';
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/home_page.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_activator_codec.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_presets.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_dialog.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_store.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';

import '../../guide_shots/guide_shortcut_table.dart';
import '../../helpers/app_shortcuts.dart';
import '../../helpers/project_scratch_folder.dart';

EditorActionDefinition definitionOf(String id) =>
    editorActionDefinitions.singleWhere((definition) => definition.id == id);

/// [keys] as the window writes them on a PC — 'Ctrl+Y', 'F2'.
List<String> written(Iterable<SingleActivator> keys) => [
  for (final key in keys) singleActivatorLabel(key, TargetPlatform.windows),
];

List<String> keysOf(ShortcutPreset preset, String actionId) =>
    written(presetActivators(preset, definitionOf(actionId)));

final lassoCutId = toolActionIdFor(
  const ShapeTilePress(CanvasTool.cut, CanvasShapeKind.lasso),
);
final lassoSelectId = toolActionIdFor(
  const ShapeTilePress(CanvasTool.select, CanvasShapeKind.lasso),
);

void main() {
  group('a preset\'s keys', () {
    test('anicel is the registry, row for row', () {
      for (final definition in editorActionDefinitions) {
        expect(
          written(presetActivators(ShortcutPreset.anicel, definition)),
          written(definition.defaultActivators),
          reason: definition.id,
        );
      }
    });

    test('⛔fixture premise: the registry\'s keys the rows below move', () {
      const anicel = ShortcutPreset.anicel;
      expect(keysOf(anicel, EditorActionIds.toolFill), isEmpty);
      expect(keysOf(anicel, EditorActionIds.toolFillBucket), ['F']);
      expect(keysOf(anicel, EditorActionIds.toolGuide), ['G']);
      expect(keysOf(anicel, EditorActionIds.layerUp), ['↑', 'W']);
      expect(keysOf(anicel, EditorActionIds.innerLayerUp), [
        'Shift+↑',
        'Shift+W',
      ]);
      expect(keysOf(anicel, EditorActionIds.onionSkinToggle), ['T']);
      expect(keysOf(anicel, lassoCutId), ['C']);
      expect(keysOf(anicel, EditorActionIds.editDelete), ['Delete']);
      expect(keysOf(anicel, EditorActionIds.editClearPixels), ['Backspace']);
      expect(keysOf(anicel, EditorActionIds.canvasPanHold), ['Space']);
      expect(keysOf(anicel, EditorActionIds.eyedropperHold), ['Alt']);
      expect(keysOf(anicel, EditorActionIds.toolEyedropper), ['I']);
    });

    test('an action the program names takes the program\'s keys and no '
        'other', () {
      const clipStudio = ShortcutPreset.clipStudio;
      expect(keysOf(clipStudio, EditorActionIds.toolFill), ['G']);
      expect(keysOf(clipStudio, EditorActionIds.eyedropperHold), ['Alt']);
      // U is Figure and Ruler both in the program: the same command — the
      // shape tool — before the similar one (I-69).
      expect(keysOf(clipStudio, EditorActionIds.toolShape), ['U']);
      expect(keysOf(clipStudio, EditorActionIds.toolGuide), isEmpty);
      expect(keysOf(clipStudio, EditorActionIds.toolSelect), ['M']);
      expect(keysOf(clipStudio, EditorActionIds.toolText), ['T']);
      expect(keysOf(clipStudio, EditorActionIds.toolBrush), ['B', 'P']);
      // 🗣️the-clip-studio-keys-move-layers-on-the-arrows (유저 12-14): the
      // program's key for 「위 레이어」 and the arrows — W · S stay off.
      expect(keysOf(clipStudio, EditorActionIds.layerUp), ['Alt+]', '↑']);
      expect(keysOf(clipStudio, EditorActionIds.layerDown), ['Alt+[', '↓']);
      expect(keysOf(clipStudio, EditorActionIds.innerLayerUp), ['Shift+↑']);
      expect(keysOf(clipStudio, EditorActionIds.innerLayerDown), ['Shift+↓']);
      // ← · → are TVPaint's, which the program does not name (F-417).
      expect(keysOf(clipStudio, EditorActionIds.framePrevious), ['←']);
      expect(keysOf(clipStudio, EditorActionIds.frameNext), ['→']);
      expect(keysOf(clipStudio, EditorActionIds.redo), [
        'Ctrl+Y',
        'Ctrl+Shift+Z',
      ]);
      expect(keysOf(clipStudio, EditorActionIds.editCut), ['Ctrl+X', 'F2']);
      expect(keysOf(clipStudio, EditorActionIds.editCopy), ['Ctrl+C', 'F3']);
      expect(keysOf(clipStudio, EditorActionIds.editPasteIndependent), [
        'Ctrl+V',
        'F4',
      ]);
      expect(keysOf(clipStudio, EditorActionIds.canvasRotateCcw), ['-']);
      expect(keysOf(clipStudio, EditorActionIds.canvasRotateCw), ['^']);
      expect(keysOf(clipStudio, EditorActionIds.canvasZoomIn), [
        'Ctrl+Numpad Add',
        'Ctrl+;',
      ]);
      expect(keysOf(clipStudio, EditorActionIds.canvasZoomOut), [
        'Ctrl+Numpad Subtract',
        'Ctrl+-',
      ]);
      expect(keysOf(clipStudio, EditorActionIds.fileSaveAs), [
        'Alt+Shift+S',
        'Ctrl+Shift+S',
        'Ctrl+Alt+S',
      ]);
      expect(keysOf(clipStudio, EditorActionIds.toolTransformFree), [
        'Ctrl+Shift+T',
      ]);
      expect(keysOf(clipStudio, blendModeActionId(BrushBlendMode.erase)), [
        'C',
      ]);
      // ➕Read again on 10-10: the rows the app has gained an action for.
      expect(keysOf(clipStudio, EditorActionIds.fileNew), ['Ctrl+N']);
      expect(keysOf(clipStudio, EditorActionIds.fileOpen), ['Ctrl+O']);
      expect(keysOf(clipStudio, EditorActionIds.preferences), ['Ctrl+K']);
      expect(keysOf(clipStudio, EditorActionIds.keyboardShortcuts), [
        'Ctrl+Alt+Shift+K',
      ]);
      expect(keysOf(clipStudio, EditorActionIds.canvasFit), ['Ctrl+0']);
      expect(keysOf(clipStudio, EditorActionIds.canvasResetView), [
        'Ctrl+Alt+0',
      ]);
      expect(keysOf(clipStudio, EditorActionIds.canvasStraighten), ['Ctrl+@']);
      expect(keysOf(clipStudio, EditorActionIds.layerAdd), ['Ctrl+Shift+N']);
      expect(keysOf(clipStudio, addLayerKindActionId(LayerKind.folder)), [
        'Ctrl+G',
      ]);
      // ➕10-11: the Select tool's 선택 반전, an action since I-40's round
      // of the tool settings.
      expect(keysOf(clipStudio, EditorActionIds.selectionInvert), [
        'Ctrl+Shift+I',
        'Shift+F7',
      ]);
      // ➕12-13, read a third time: the merges and Hue/Saturation/
      // Luminosity ship with keys after all.
      expect(keysOf(clipStudio, EditorActionIds.editMerge), [
        'Alt+Shift+E',
        'Ctrl+E',
      ]);
      expect(
        keysOf(clipStudio, addEffectActionId(EffectKind.hueSaturation)),
        ['Ctrl+U'],
      );
    });

    test('↩️🚨F-417: an action Clip Studio does not name takes TVPaint\'s '
        'keys — the moves along the film, A and D no more', () {
      const clipStudio = ShortcutPreset.clipStudio;
      expect(keysOf(clipStudio, EditorActionIds.drawingPrevious), ['Ctrl+←']);
      expect(keysOf(clipStudio, EditorActionIds.drawingNext), ['Ctrl+→']);
      expect(keysOf(clipStudio, EditorActionIds.framePrevious), ['←']);
      expect(keysOf(clipStudio, EditorActionIds.frameNext), ['→']);
      expect(keysOf(clipStudio, EditorActionIds.onionSkinToggle), ['Ctrl+L']);
    });

    test('🚨F-417: an action TVPaint does not name takes Clip Studio\'s '
        'keys', () {
      const tvpaint = ShortcutPreset.tvpaint;
      expect(keysOf(tvpaint, EditorActionIds.toolSelect), ['M']);
      expect(keysOf(tvpaint, addLayerKindActionId(LayerKind.folder)), [
        'Ctrl+G',
      ]);
      expect(keysOf(tvpaint, EditorActionIds.selectionInvert), [
        'Ctrl+Shift+I',
        'Shift+F7',
      ]);
    });

    test('🚨F-417-Q1 「키 없이 둔다」: an action neither program names has no '
        'key under either program\'s preset — anicel\'s keys are anicel\'s', () {
      for (final preset in [
        ShortcutPreset.clipStudio,
        ShortcutPreset.tvpaint,
      ]) {
        expect(keysOf(preset, EditorActionIds.timelineComma3), isEmpty);
        expect(keysOf(preset, EditorActionIds.toolCutStamp), isEmpty);
        expect(keysOf(preset, EditorActionIds.editInstance), isEmpty);
        expect(keysOf(preset, EditorActionIds.voiceRecordToggle), isEmpty);
        expect(
          keysOf(preset, blendModeActionId(BrushBlendMode.multiply)),
          isEmpty,
        );
        expect(keysOf(preset, lassoSelectId), isEmpty);
      }
      expect(
        keysOf(ShortcutPreset.anicel, EditorActionIds.timelineComma3),
        ['3'],
        reason: '⛔전제: the registry has a key for it',
      );
    });

    test('🚨F-417-Q2 「키 없이 둔다」: a row of the other program\'s whose '
        'every key the preset\'s own program took has none', () {
      const clipStudio = ShortcutPreset.clipStudio;
      // Space — TVPaint's play — is Clip Studio's hand; I — TVPaint's new
      // frame — its eyedropper; F2 — TVPaint's Color blend — its cut; B —
      // TVPaint's cut tool — its brush; [ and ] — TVPaint's flips — its
      // brush size (I-149).
      expect(keysOf(clipStudio, EditorActionIds.canvasFlipHorizontal), isEmpty);
      expect(keysOf(clipStudio, EditorActionIds.canvasFlipVertical), isEmpty);
      expect(keysOf(clipStudio, EditorActionIds.playbackToggle), isEmpty);
      expect(keysOf(clipStudio, EditorActionIds.frameNewDrawing), isEmpty);
      expect(
        keysOf(clipStudio, blendModeActionId(BrushBlendMode.color)),
        isEmpty,
      );
      expect(keysOf(clipStudio, EditorActionIds.toolCut), isEmpty);
      // Clip Studio's eyedropper on Alt and its shape on U meet TVPaint's
      // pan (F-603) and undo.
      const tvpaint = ShortcutPreset.tvpaint;
      expect(keysOf(tvpaint, EditorActionIds.eyedropperHold), isEmpty);
      expect(keysOf(tvpaint, EditorActionIds.toolShape), isEmpty);
      // F8 — TVPaint's Lighten — is a key Clip Studio left free.
      expect(keysOf(clipStudio, blendModeActionId(BrushBlendMode.lighten)), [
        'F8',
      ]);
    });

    test('where one program key stood on several rows of the table it is on '
        'one: the same command before a similar one, the rail tool before '
        'its tiles', () {
      const clipStudio = ShortcutPreset.clipStudio;
      // Delete — the pill's 삭제, as under anicel's (🗣️the-clip-studio-
      // keys-move-layers-on-the-arrows, 유저 12-14); the program's Erase
      // (픽셀 비우기) keeps its other three.
      expect(keysOf(clipStudio, EditorActionIds.editClearPixels), [
        'Backspace',
        'Ctrl+Delete',
        'Ctrl+Backspace',
      ]);
      expect(
        keysOf(clipStudio, EditorActionIds.editDelete),
        ['Delete', 'Shift+F5'],
        reason: 'TVPaint\'s row, as Clip Studio names none (F-417)',
      );
      // Ctrl+B — the pill's linked paste, as under anicel's (same day).
      expect(keysOf(clipStudio, EditorActionIds.editPasteLinked), ['Ctrl+B']);
      // Ctrl+T — Scale/Rotate is the normal transform.
      expect(keysOf(clipStudio, EditorActionIds.toolTransformNormal), [
        'Ctrl+T',
      ]);
      expect(keysOf(clipStudio, EditorActionIds.toolTransform), isEmpty);
      // G · M · U — 「도구 버튼 하나에만 준다」: no tile has its rail tool's.
      for (final verb in [
        CanvasTool.fillShape,
        CanvasTool.select,
        CanvasTool.shape,
      ]) {
        for (final shape in canvasToolShapes(verb)) {
          final tile = toolActionIdFor(ShapeTilePress(verb, shape));
          expect(
            keysOf(clipStudio, tile),
            isNot(anyOf(contains('G'), contains('M'), contains('U'))),
            reason: '$tile leaves its tool\'s key to the rail',
          );
        }
      }
    });

    test('TVPaint\'s preset is the program\'s own keymap (I-63-Q2)', () {
      const tvpaint = ShortcutPreset.tvpaint;
      expect(keysOf(tvpaint, EditorActionIds.framePrevious), ['←']);
      expect(keysOf(tvpaint, EditorActionIds.frameNext), ['→']);
      expect(keysOf(tvpaint, EditorActionIds.drawingPrevious), ['Ctrl+←']);
      expect(keysOf(tvpaint, EditorActionIds.drawingNext), ['Ctrl+→']);
      expect(keysOf(tvpaint, EditorActionIds.layerUp), ['↑']);
      expect(keysOf(tvpaint, EditorActionIds.layerDown), ['↓']);
      expect(keysOf(tvpaint, EditorActionIds.innerLayerUp), ['Shift+↑']);
      expect(keysOf(tvpaint, EditorActionIds.innerLayerDown), ['Shift+↓']);
      expect(keysOf(tvpaint, EditorActionIds.playbackToggle), ['Space']);
      expect(keysOf(tvpaint, EditorActionIds.undo), ['Ctrl+Z', 'U']);
      expect(keysOf(tvpaint, EditorActionIds.redo), ['Ctrl+Y', 'Shift+U']);
      expect(keysOf(tvpaint, EditorActionIds.canvasZoomIn), ['>']);
      expect(keysOf(tvpaint, EditorActionIds.canvasZoomOut), ['<']);
      expect(keysOf(tvpaint, EditorActionIds.canvasFit), [
        'Shift+V',
        'Shift+F11',
      ]);
      expect(keysOf(tvpaint, EditorActionIds.preferences), ['Shift+D']);
      expect(keysOf(tvpaint, EditorActionIds.toolEyedropper), [';']);
      expect(
        keysOf(
          tvpaint,
          shapeTileActionId(CanvasTool.shape, CanvasShapeKind.rect),
        ),
        ['R'],
      );
      expect(
        keysOf(
          tvpaint,
          shapeTileActionId(CanvasTool.fillShape, CanvasShapeKind.rect),
        ),
        ['Shift+R'],
      );
      expect(
        keysOf(
          tvpaint,
          shapeTileActionId(CanvasTool.shape, CanvasShapeKind.line),
        ),
        ['L'],
      );
      expect(keysOf(tvpaint, blendModeActionId(BrushBlendMode.color)), ['F2']);
      expect(keysOf(tvpaint, blendModeActionId(BrushBlendMode.lighten)), [
        'F8',
      ]);
    });

    test('a TVPaint key goes to the nearest command the app has, and leaves '
        'the row that held it', () {
      const tvpaint = ShortcutPreset.tvpaint;
      // Del is the pill's 삭제, as under anicel's (🗣️the-clip-studio-keys-
      // move-layers-on-the-arrows, 유저 12-14) — ↩️it was the program's
      // second Cut — and Ctrl+B its linked paste.
      expect(keysOf(tvpaint, EditorActionIds.editCut), ['Ctrl+X']);
      expect(keysOf(tvpaint, EditorActionIds.editDelete), [
        'Delete',
        'Shift+F5',
      ]);
      expect(keysOf(tvpaint, EditorActionIds.editPasteLinked), ['Ctrl+B']);
      expect(keysOf(tvpaint, EditorActionIds.editClearPixels), [
        'Backspace',
        'Shift+K',
      ]);
      // F is the bucket itself; the fill button takes Clip Studio's G, as
      // TVPaint names it none (F-417).
      expect(keysOf(tvpaint, EditorActionIds.toolFillBucket), ['F']);
      expect(keysOf(tvpaint, EditorActionIds.toolFill), ['G']);
      // Space plays; the view pans on Alt held (F-603).
      expect(keysOf(tvpaint, EditorActionIds.canvasPanHold), ['Alt']);
    });

    test('a TVPaint key that names a command the app lacks takes the key '
        'from no action', () {
      // E steps a tool option there: Clip Studio's eraser keeps it.
      // ↩️V — a selection mode there — was the cut stamp's own here until
      // F-417-Q1 left a row neither program names without a key.
      expect(keysOf(ShortcutPreset.tvpaint, EditorActionIds.toolEraser), [
        'E',
      ]);
    });

    test('Add Frame and Add Layer ship with TVPaint\'s keys, and each '
        'program\'s preset with its own (I-63-Q4)', () {
      (String, String) keysOn(ShortcutPreset preset) => (
        keysOf(preset, EditorActionIds.frameNewDrawing).join(' '),
        keysOf(preset, EditorActionIds.layerAdd).join(' '),
      );
      // I is the eyedropper here: Shift+I, TVPaint's key for the next frame.
      expect(keysOn(ShortcutPreset.anicel), ('Shift+I', 'Ctrl+N'));
      expect(keysOn(ShortcutPreset.tvpaint), ('I', 'Ctrl+N'));
      // The program has no animation keys, and TVPaint's I is the
      // eyedropper's here: Add Frame has none (F-417-Q2). ↩️It kept anicel's
      // Shift+I until then.
      expect(keysOn(ShortcutPreset.clipStudio), ('', 'Ctrl+Shift+N'));
    });

    test('the view\'s turn is held on Shift+Space — Clip Studio\'s own key, '
        'which anicel took (I-88-Q1 「Anicel 배치도 Shift+Space」) — and on '
        'TVPaint\'s own Ctrl+Alt held under TVPaint (F-603-Q2 「Ctrl+Alt 로 '
        '— TVPaint 그대로」)', () {
      String turn(ShortcutPreset preset) =>
          keysOf(preset, EditorActionIds.canvasRotateHold).join(' ');
      expect(turn(ShortcutPreset.anicel), 'Shift+Space');
      expect(turn(ShortcutPreset.clipStudio), 'Shift+Space');
      // ↩️Clip Studio's Shift+Space till a key could be modifiers alone.
      expect(turn(ShortcutPreset.tvpaint), 'Ctrl+Alt');
    });

    test('🗣️I-119-Q6 「모든 프리셋 직선 V로, 스탬프는 겹치면 비워두고」: the '
        'line is held on V under every preset, and nothing else holds V '
        'there', () {
      for (final preset in ShortcutPreset.values) {
        expect(
          keysOf(preset, EditorActionIds.canvasLineHold),
          ['V'],
          reason: preset.name,
        );
        expect(
          [
            for (final definition in editorActionDefinitions)
              if (keysOf(preset, definition.id).contains('V')) definition.id,
          ],
          [EditorActionIds.canvasLineHold],
          reason: preset.name,
        );
      }
      // ↩️The stamp's from I-53 「스탬프를 v로」: given up, no other key.
      expect(
        keysOf(ShortcutPreset.anicel, EditorActionIds.toolCutStamp),
        isEmpty,
      );
    });

    for (final preset in ShortcutPreset.values) {
      test('${preset.name} ships with no two actions on one key', () {
        final bindings = EditorShortcutBindings()..setPreset(preset);
        addTearDown(bindings.dispose);
        expect(bindings.conflictedActionIds, isEmpty);
      });

      test('${preset.name} has rows only for actions the registry has', () {
        final registry = {
          for (final definition in editorActionDefinitions) definition.id,
        };
        expect(
          presetRows(preset).keys.where((id) => !registry.contains(id)),
          isEmpty,
        );
      });
    }

    test('⛔fixture premise: the program\'s preset does name actions', () {
      expect(presetRows(ShortcutPreset.clipStudio), isNotEmpty);
      expect(presetRows(ShortcutPreset.tvpaint), isNotEmpty);
      expect(presetRows(ShortcutPreset.anicel), isEmpty);
    });

    test('a settings file\'s word finds its preset, and a word no build '
        'knows finds none', () {
      for (final preset in ShortcutPreset.values) {
        expect(ShortcutPreset.named(preset.name), preset);
      }
      expect(ShortcutPreset.named('no-such-preset'), isNull);
      expect(ShortcutPreset.named(null), isNull);
      expect(ShortcutPreset.named(3), isNull);
    });
  });

  group('the bindings', () {
    /// The action a bare or modified key dispatches, or null.
    String? actionOn(EditorShortcutBindings bindings, SingleActivator key) {
      for (final MapEntry(key: form, value: intent)
          in bindings.shortcuts.entries) {
        if (form is SingleActivator && activatorsEqual(form, key)) {
          return (intent as EditorActionIntent).actionId;
        }
      }
      return null;
    }

    const g = SingleActivator(LogicalKeyboardKey.keyG);
    const f = SingleActivator(LogicalKeyboardKey.keyF);

    test('open on Clip Studio (I-63-Q5), and read their keys through the '
        'preset in use', () {
      final bindings = EditorShortcutBindings();
      addTearDown(bindings.dispose);
      expect(bindings.preset, ShortcutPreset.clipStudio);
      expect(actionOn(bindings, g), EditorActionIds.toolFill);
      expect(
        actionOn(bindings, f),
        EditorActionIds.toolFillBucket,
        reason: 'F is TVPaint\'s bucket there, as Clip Studio names it none '
            '(F-417)',
      );
      expect(
        written(bindings.activatorsFor(EditorActionIds.toolFill)),
        ['G'],
      );
      expect(
        written(bindings.defaultActivatorsFor(EditorActionIds.toolFill)),
        ['G'],
      );

      var told = 0;
      bindings.addListener(() => told += 1);
      bindings.setPreset(ShortcutPreset.anicel);

      expect(bindings.preset, ShortcutPreset.anicel);
      expect(told, 1);
      expect(actionOn(bindings, f), EditorActionIds.toolFillBucket);
      expect(actionOn(bindings, g), EditorActionIds.toolGuide);

      bindings.setPreset(ShortcutPreset.anicel);
      expect(told, 1, reason: 'the preset already in use changes nothing');
    });

    test('the held pan stays a hold under a preset that names its key', () {
      final bindings = EditorShortcutBindings()
        ..setPreset(ShortcutPreset.clipStudio);
      addTearDown(bindings.dispose);
      expect(
        written(bindings.activatorsFor(EditorActionIds.canvasPanHold)),
        ['Space'],
      );
      expect(
        actionOn(bindings, const SingleActivator(LogicalKeyboardKey.space)),
        isNull,
        reason: 'a hold is never an intent in the map',
      );
    });

    test('a preset\'s command key is ⌘ on a Mac, as the registry\'s is', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final bindings = EditorShortcutBindings()
        ..setPreset(ShortcutPreset.clipStudio);
      addTearDown(bindings.dispose);
      final zoomIn = bindings.activatorsFor(EditorActionIds.canvasZoomIn);
      expect(zoomIn, hasLength(2));
      for (final key in zoomIn) {
        expect(key.meta, isTrue);
        expect(key.control, isFalse);
      }
      debugDefaultTargetPlatformOverride = null;
    });

    test('what is recorded under a preset stays with that preset', () {
      final bindings = EditorShortcutBindings()
        ..setPreset(ShortcutPreset.anicel);
      addTearDown(bindings.dispose);
      const recordedOnAnicel = SingleActivator(
        LogicalKeyboardKey.keyU,
        control: true,
        alt: true,
      );
      bindings.setActivators(EditorActionIds.undo, const [recordedOnAnicel]);
      expect(bindings.isOverridden(EditorActionIds.undo), isTrue);

      bindings.setPreset(ShortcutPreset.clipStudio);
      expect(bindings.isOverridden(EditorActionIds.undo), isFalse);
      expect(written(bindings.activatorsFor(EditorActionIds.undo)), ['Ctrl+Z']);

      bindings.setActivators(EditorActionIds.toolFill, const [
        SingleActivator(LogicalKeyboardKey.keyK),
      ]);
      expect(written(bindings.activatorsFor(EditorActionIds.toolFill)), ['K']);

      bindings.setPreset(ShortcutPreset.anicel);
      expect(
        written(bindings.activatorsFor(EditorActionIds.undo)),
        ['Ctrl+Alt+U'],
        reason: 'the recording waited on its own preset',
      );
      // 🗣️F-560: the fill tool ships no key of its own on Anicel.
      expect(
        written(bindings.activatorsFor(EditorActionIds.toolFill)),
        isEmpty,
        reason: 'the other preset\'s recording did not come along',
      );
      expect(bindings.isOverridden(EditorActionIds.toolFill), isFalse);
    });

    test('a key equal to the PRESET\'s own clears the recording — the '
        'registry\'s key is a recording there', () {
      final bindings = EditorShortcutBindings()
        ..setPreset(ShortcutPreset.clipStudio);
      addTearDown(bindings.dispose);

      bindings.setActivators(EditorActionIds.toolFill, const [f]);
      expect(bindings.isOverridden(EditorActionIds.toolFill), isTrue);
      expect(written(bindings.activatorsFor(EditorActionIds.toolFill)), ['F']);

      bindings.setActivators(EditorActionIds.toolFill, const [g]);
      expect(bindings.isOverridden(EditorActionIds.toolFill), isFalse);
    });

    test('a preset\'s reset puts back that preset and leaves the other\'s '
        'recordings', () {
      final bindings = EditorShortcutBindings()
        ..setPreset(ShortcutPreset.anicel);
      addTearDown(bindings.dispose);
      bindings.setActivators(EditorActionIds.undo, const [
        SingleActivator(LogicalKeyboardKey.keyU, control: true),
      ]);
      bindings.setPreset(ShortcutPreset.clipStudio);
      bindings.setActivators(EditorActionIds.toolFill, const [f]);

      bindings.resetPreset(ShortcutPreset.clipStudio);
      expect(written(bindings.activatorsFor(EditorActionIds.toolFill)), ['G']);

      bindings.setPreset(ShortcutPreset.anicel);
      expect(written(bindings.activatorsFor(EditorActionIds.undo)), ['Ctrl+U']);
    });

    group('on disk', () {
      late String path;

      setUp(() async {
        final directory = await Directory.systemTemp.createTemp('presets-test');
        deleteAfterSessionEnds(directory);
        path = '${directory.path}/overrides.json';
      });

      Future<EditorShortcutBindings> restored() async {
        final bindings = EditorShortcutBindings(
          store: ShortcutSettingsStore(filePath: path),
        );
        addTearDown(bindings.dispose);
        await bindings.restore();
        return bindings;
      }

      test('the preset in use and each preset\'s recordings come '
          'back', () async {
        final bindings = EditorShortcutBindings(
          store: ShortcutSettingsStore(filePath: path),
        );
        addTearDown(bindings.dispose);
        bindings.setPreset(ShortcutPreset.anicel);
        bindings.setActivators(EditorActionIds.undo, const [
          SingleActivator(LogicalKeyboardKey.keyU, control: true),
        ]);
        bindings.setPreset(ShortcutPreset.clipStudio);
        bindings.setActivators(EditorActionIds.toolFill, const [f]);
        await bindings.pendingPersist;

        final saved =
            jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
        expect(saved['version'], 2);
        expect(saved['preset'], 'clipStudio');
        expect((saved['overrides'] as Map).keys, [
          'anicel',
          'clipStudio',
          'tvpaint',
        ]);
        expect((saved['overrides'] as Map)['anicel'], {
          EditorActionIds.undo: [
            {'key': LogicalKeyboardKey.keyU.keyId, 'ctrl': true},
          ],
        });

        final again = await restored();
        expect(again.preset, ShortcutPreset.clipStudio);
        expect(written(again.activatorsFor(EditorActionIds.toolFill)), ['F']);
        expect(written(again.activatorsFor(EditorActionIds.undo)), ['Ctrl+Z']);
        again.setPreset(ShortcutPreset.anicel);
        expect(written(again.activatorsFor(EditorActionIds.undo)), ['Ctrl+U']);
        expect(written(again.activatorsFor(EditorActionIds.toolFill)), isEmpty);
        expect(again.isOverridden(EditorActionIds.toolFill), isFalse);
      });

      test('switching the preset alone is saved', () async {
        final bindings = EditorShortcutBindings(
          store: ShortcutSettingsStore(filePath: path),
        );
        addTearDown(bindings.dispose);
        bindings.setPreset(ShortcutPreset.tvpaint);
        await bindings.pendingPersist;
        expect((await restored()).preset, ShortcutPreset.tvpaint);
      });

      test('an install with no file opens on Clip Studio (I-63-Q5)', () async {
        expect(File(path).existsSync(), isFalse, reason: '⛔fixture premise');
        expect((await restored()).preset, ShortcutPreset.clipStudio);
      });

      test('↩️a file from before the presets: its recordings are anicel\'s, '
          'and anicel is in use', () async {
        File(path).writeAsStringSync(
          '{"version":1,"overrides":{"edit-undo":'
          '[{"key":${LogicalKeyboardKey.keyW.keyId},"ctrl":true}]},'
          '"touch":{"edit-redo":"twoFingerTap"}}',
        );
        final bindings = await restored();
        expect(bindings.preset, ShortcutPreset.anicel);
        expect(
          written(bindings.activatorsFor(EditorActionIds.undo)),
          ['Ctrl+W'],
        );
        expect(bindings.isTouchOverridden(EditorActionIds.redo), isTrue);
        bindings.setPreset(ShortcutPreset.clipStudio);
        expect(
          written(bindings.activatorsFor(EditorActionIds.undo)),
          ['Ctrl+Z'],
          reason: 'recorded over the registry\'s keys, not over this preset',
        );
      });

      test('a preset no build knows reads as anicel, and a preset\'s '
          'recordings that are not a table read as none', () async {
        File(path).writeAsStringSync(
          '{"version":2,"preset":"no-such-preset","overrides":'
          '{"anicel":7,"clipStudio":{"tool-fill":'
          '[{"key":${LogicalKeyboardKey.keyK.keyId}}],"no-such-action":[],'
          '"edit-undo":5}}}',
        );
        final bindings = await restored();
        expect(bindings.preset, ShortcutPreset.anicel);
        expect(bindings.isOverridden(EditorActionIds.undo), isFalse);
        bindings.setPreset(ShortcutPreset.clipStudio);
        expect(
          written(bindings.activatorsFor(EditorActionIds.toolFill)),
          ['K'],
        );
        // An action no build knows, and one whose keys are not a list.
        expect(bindings.isOverridden('no-such-action'), isFalse);
        expect(bindings.isOverridden(EditorActionIds.undo), isFalse);
      });

      test('a restore replaces what was recorded before it — on every '
          'preset', () async {
        File(path).writeAsStringSync(
          '{"version":2,"preset":"anicel","overrides":{}}',
        );
        final bindings = EditorShortcutBindings(
          store: ShortcutSettingsStore(filePath: path),
        );
        addTearDown(bindings.dispose);
        // Recorded in memory only: `File(path)` is rewritten below before
        // the restore reads it.
        bindings.setPreset(ShortcutPreset.anicel);
        bindings.setActivators(EditorActionIds.undo, const [f]);
        bindings.setPreset(ShortcutPreset.clipStudio);
        bindings.setActivators(EditorActionIds.toolFill, const [f]);
        await bindings.pendingPersist;
        File(path).writeAsStringSync(
          '{"version":2,"preset":"anicel","overrides":{}}',
        );

        await bindings.restore();
        expect(bindings.preset, ShortcutPreset.anicel);
        expect(bindings.isOverridden(EditorActionIds.undo), isFalse);
        bindings.setPreset(ShortcutPreset.clipStudio);
        expect(bindings.isOverridden(EditorActionIds.toolFill), isFalse);
      });
    });
  });

  group('the shortcut window', () {
    Future<EditorShortcutBindings> pump(WidgetTester tester) async {
      final bindings = EditorShortcutBindings();
      addTearDown(bindings.dispose);
      await tester.binding.setSurfaceSize(const Size(900, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ShortcutSettingsDialog(bindings: bindings)),
        ),
      );
      await tester.pump();
      return bindings;
    }

    final presetButton = find.byKey(const ValueKey<String>('shortcut-preset'));

    /// The preset list's rows as its button builds them.
    Map<ShortcutPreset, PanelFlyoutItem> rows(WidgetTester tester) {
      final items = tester
          .widget<PanelFlyoutButton>(presetButton)
          .entriesBuilder()
          .whereType<PanelFlyoutItem>();
      return {
        for (final preset in ShortcutPreset.values)
          preset: items.singleWhere(
            (item) => item.keyValue == 'shortcut-preset-${preset.name}',
          ),
      };
    }

    bool chosen(WidgetTester tester, ShortcutPreset preset) =>
        rows(tester)[preset]!.selected;

    /// Picks [preset] the way a hand does: the list's button, then its row.
    Future<void> pick(WidgetTester tester, ShortcutPreset preset) async {
      await tester.tap(presetButton);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(ValueKey<String>('shortcut-preset-${preset.name}')),
      );
      await tester.pumpAndSettle();
    }

    /// The key chips on [actionId]'s row, as written.
    List<String> chipsOf(WidgetTester tester, String actionId) {
      final row = find.ancestor(
        of: find.byKey(ValueKey<String>('shortcut-record-$actionId')),
        matching: find.byType(Row),
      );
      return [
        for (final chip in tester.widgetList<ActionChip>(
          find.descendant(of: row.first, matching: find.byType(ActionChip)),
        ))
          (chip.label as Text).data!,
      ];
    }

    // 🗣️유저 2026-10-12 (I-93): 「이런 프리셋 변경은 특히 앱 통틀어서 리스트
    // 팝오버로 구현하도록」. ↩️The presets were a pill strip until then.
    testWidgets('offers every preset in one list, the one in use marked and '
        'named on its button', (tester) async {
      await pump(tester);
      expect(
        find.byKey(const ValueKey<String>('shortcut-preset-anicel')),
        findsNothing,
        reason: 'the presets are a list, not pills on the window',
      );
      for (final preset in ShortcutPreset.values) {
        expect(
          chosen(tester, preset),
          preset == ShortcutPreset.clipStudio,
          reason: preset.name,
        );
      }
      expect(
        tester.widget<PanelFlyoutButton>(presetButton).label,
        ShortcutPreset.clipStudio.label,
      );
      expect(
        rows(tester)[ShortcutPreset.tvpaint]!.label,
        ShortcutPreset.tvpaint.label,
      );
    });

    testWidgets('a row reads in the program language — the app\'s own name '
        'in every one', (tester) async {
      final before = AppText.settings.value;
      AppText.settings.value = const AppLanguageSettings(
        programLanguage: AppLanguage.ko,
        notationLanguage: AppLanguage.ko,
      );
      addTearDown(() => AppText.settings.value = before);
      await pump(tester);
      expect(
        rows(tester).map((preset, row) => MapEntry(preset, row.label)),
        {
          ShortcutPreset.anicel: 'Anicel',
          ShortcutPreset.clipStudio: '클립 스튜디오 기반',
          ShortcutPreset.tvpaint: 'TVPaint 기반',
        },
      );
      expect(
        tester.widget<PanelFlyoutButton>(presetButton).label,
        '클립 스튜디오 기반',
        reason: 'the button names the preset in use as its row does',
      );
    });

    testWidgets('a row puts its preset in use, and the rows show its keys', (
      tester,
    ) async {
      final bindings = await pump(tester);
      await tester.enterText(
        find.byKey(const ValueKey<String>('shortcut-search-field')),
        definitionOf(EditorActionIds.toolFill).label,
      );
      await tester.pump();
      expect(chipsOf(tester, EditorActionIds.toolFill), ['G']);

      await pick(tester, ShortcutPreset.anicel);

      expect(bindings.preset, ShortcutPreset.anicel);
      expect(chosen(tester, ShortcutPreset.anicel), isTrue);
      expect(chosen(tester, ShortcutPreset.clipStudio), isFalse);
      expect(chipsOf(tester, EditorActionIds.toolFill), isEmpty);

      await pick(tester, ShortcutPreset.tvpaint);
      expect(bindings.preset, ShortcutPreset.tvpaint);
      expect(
        chipsOf(tester, EditorActionIds.toolFill),
        ['G'],
        reason: 'F is the bucket\'s there, and G Clip Studio\'s fill (F-417)',
      );

      await pick(tester, ShortcutPreset.clipStudio);
      expect(bindings.preset, ShortcutPreset.clipStudio);
      expect(chipsOf(tester, EditorActionIds.toolFill), ['G']);
    });
  });

  group('the app', () {
    testWidgets('opens on Clip Studio\'s keys (I-63-Q5): G takes up the fill '
        'tool', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: HomePage()));
      await tester.pumpAndSettle();
      CanvasTool railTool() => canvasToolRailGroup(
        tester
            .widget<EditorWorkspace>(find.byType(EditorWorkspace))
            .brushTool!
            .value
            .tool,
      );
      expect(appShortcuts(tester).preset, ShortcutPreset.clipStudio);
      expect(railTool(), isNot(CanvasTool.fill), reason: '⛔fixture premise');

      await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
      await tester.pump();
      expect(railTool(), CanvasTool.fill);
    });
  });

  group('the words', () {
    test('every preset but the app\'s own has a name in every language', () {
      for (final language in AppLanguage.values) {
        if (language == AppLanguage.en) {
          continue;
        }
        final strings = AppStrings.of(language);
        for (final preset in ShortcutPreset.values) {
          final name = strings.shortcutPresetName(preset.name, '');
          expect(
            name.isNotEmpty,
            preset != ShortcutPreset.anicel,
            reason: '${language.name} · ${preset.name}',
          );
        }
      }
    });
  });

  group('the guide\'s shortcut page', () {
    /// The action [label] names on [page]'s row for it.
    String actionOn(String page, String label) {
      final row = page
          .split('\n')
          .singleWhere((line) => line.startsWith('| $label |'));
      return RegExp('data-k="([^"]+)"').firstMatch(row)!.group(1)!;
    }

    /// The keys [preset] ships for [action] in the guide's keymap, each as
    /// a PC and as a Mac spell it; empty when it ships none.
    List<List<String>> keysOf(String action, ShortcutPreset preset) {
      final keys = shortcutKeymap()['keys']! as Map<String, Object?>;
      final presets =
          (keys[action] ?? const <String, Object?>{}) as Map<String, Object?>;
      return (presets[preset.name] ?? const <List<String>>[])
          as List<List<String>>;
    }

    test('the keymap speaks every language the app does: a page whose '
        'language it left out shows no key at all', () {
      final keymap = shortcutKeymap();
      final names = keymap['names']! as Map<String, Map<String, String>>;
      final or = keymap['or']! as Map<String, String>;
      final languages = [for (final it in AppLanguage.values) it.name];
      expect(names.keys, unorderedEquals(languages));
      expect(or.keys, unorderedEquals(languages));
      for (final said in names.values) {
        expect(said.keys, [for (final it in ShortcutPreset.values) it.name]);
      }
    });

    test('the keymap holds every preset\'s keys for an action', () {
      final page = shortcutTableMarkdown(AppLanguage.ko);
      final fill = actionOn(page, '채우기 도구');
      expect(keysOf(fill, ShortcutPreset.anicel), isEmpty);
      expect(keysOf(fill, ShortcutPreset.clipStudio), [
        ['G', 'G'],
      ]);
      expect(keysOf(fill, ShortcutPreset.tvpaint), [
        ['G', 'G'],
      ]);
      final onion = actionOn(page, '어니언 스킨 켜기/끄기');
      expect(
        keysOf(onion, ShortcutPreset.anicel),
        anyElement(equals(['T', 'T'])),
      );
      // I-31: the list's first twelve take F1–F12 in its order — Clip
      // Studio's since brush-fidelity-Q5, where linear burn and subtract
      // stand before screen. ↩️It was F8 in the list before them.
      final screen = actionOn(
        shortcutTableMarkdown(AppLanguage.en),
        'Blend: Screen',
      );
      expect(keysOf(screen, ShortcutPreset.anicel), [
        ['F10', 'F10'],
      ]);
      // A preset that puts no key on an action has nothing under it.
      expect(keysOf(screen, ShortcutPreset.clipStudio), isEmpty);
      // A key that is another one on a Mac is written both ways, the PC's
      // first.
      final saveAs = actionOn(page, '다른 이름으로 저장');
      expect(
        keysOf(saveAs, ShortcutPreset.clipStudio),
        anyElement(equals(['Alt+Shift+S', '⌥⇧S'])),
      );
    });

    test('⛔fixture premise: the page names actions once, one table a '
        'group, never a key', () {
      final page = shortcutTableMarkdown(AppLanguage.en);
      expect('\n## '.allMatches(page), isEmpty);
      expect('\n### Canvas › Tools\n'.allMatches(page), hasLength(1));
      expect(page, isNot(contains('<kbd')));
      expect(actionOn(page, 'Blend: Screen'), isNotEmpty);
    });
  });
}
