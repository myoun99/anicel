// THE INSTRUCTION VOCABULARY EDITOR: DELETE DROPS A DEF, ADD OPENS THE DEF
// WINDOW AND A NAMED DEF JOINS THE SET, SAVE POPS THE EDITED SET, CANCEL
// POPS NOTHING.
//
// No test named this dialog (audit 2026-09-03). These pins drive it as a
// user does, through the keys it gives its rows and buttons.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/ui/dialogs/instruction_set_editor_dialog.dart';
import 'package:anicel/src/ui/text/app_strings.dart' show AppText;
import 'package:anicel/src/ui/timeline/instruction_icon_palette.dart'
    show instructionIconPalette;

void main() {
  CameraInstructionSet initial() => CameraInstructionSet(
    defs: const [
      CameraInstructionDef(id: 'pan', name: 'PAN', iconKey: 'note'),
      CameraInstructionDef(id: 'zoom', name: 'ZOOM', iconKey: 'note'),
    ],
  );

  Future<List<CameraInstructionSet?>> open(
    WidgetTester tester, {
    CameraInstructionSet? set,
  }) async {
    final results = <CameraInstructionSet?>[];
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                results.add(
                  await showDialog<CameraInstructionSet>(
                    context: context,
                    builder: (context) => InstructionSetEditorDialog(
                      initialSet: set ?? initial(),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('instruction-set-dialog')),
      findsOneWidget,
    );
    return results;
  }

  testWidgets('delete drops the def and save pops the edited set', (
    tester,
  ) async {
    final results = await open(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-def-delete-pan')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('instruction-def-row-pan')),
      findsNothing,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-set-save-button')),
    );
    await tester.pumpAndSettle();
    expect(results.single!.defs.map((def) => def.id), ['zoom']);
  });

  testWidgets('add opens the def window and a named def joins the set', (
    tester,
  ) async {
    final results = await open(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-def-add-button')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('instruction-def-dialog')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('instruction-def-name-field')),
      'TRACK',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-def-save-button')),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('instruction-def-row-custom-1')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-set-save-button')),
    );
    await tester.pumpAndSettle();
    final added = results.single!.defs.firstWhere(
      (def) => def.id == 'custom-1',
    );
    expect(added.name, 'TRACK');
  });

  Finder defWindow() =>
      find.byKey(const ValueKey<String>('instruction-def-dialog'));
  Finder nameField() =>
      find.byKey(const ValueKey<String>('instruction-def-name-field'));
  Future<void> tapKey(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey<String>(key)));
    await tester.pumpAndSettle();
  }

  // card an-empty-direction-mark-name-closes-the-window-with-save-lit
  // (검증/서피스 12-15): Enter on an empty name shut the window, Save lit,
  // and nothing came of it — a name is asked here as every name is.
  testWidgets('🎯an empty name is refused as every name is: Enter and Save '
      'keep the window up with its warning, and nothing joins', (
    tester,
  ) async {
    final results = await open(tester);
    await tapKey(tester, 'instruction-def-add-button');
    await tester.enterText(nameField(), '   ');
    // Enter in the field, as the platform hands it to a text field.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(defWindow(), findsOneWidget, reason: 'Enter kept it up');
    expect(find.text(AppText.strings.instructionDefNameEmpty), findsOneWidget);
    await tapKey(tester, 'instruction-def-save-button');
    expect(defWindow(), findsOneWidget, reason: 'Save kept it up');

    await tapKey(tester, 'instruction-def-cancel-button');
    await tapKey(tester, 'instruction-set-save-button');
    expect(results.single!.defs.map((def) => def.id), ['pan', 'zoom']);
  });

  testWidgets('a def renamed to nothing is refused too, and keeps its name', (
    tester,
  ) async {
    final results = await open(tester);
    await tapKey(tester, 'instruction-def-edit-pan');
    await tester.enterText(nameField(), '');
    await tapKey(tester, 'instruction-def-save-button');
    expect(defWindow(), findsOneWidget);
    expect(find.text(AppText.strings.instructionDefNameEmpty), findsOneWidget);

    await tapKey(tester, 'instruction-def-cancel-button');
    await tapKey(tester, 'instruction-set-save-button');
    expect(results.single!.defs.first.name, 'PAN');
  });

  testWidgets('the icon, tint and mark picked under the name are saved with '
      'it', (tester) async {
    final results = await open(tester);
    final icon = instructionIconPalette.keys.firstWhere((k) => k != 'note');
    final tint = instructionColorPalette.first;
    await tapKey(tester, 'instruction-def-add-button');
    await tapKey(tester, 'instruction-icon-$icon');
    await tapKey(tester, 'instruction-color-${tint.toRadixString(16)}');
    await tapKey(
      tester,
      'instruction-mark-${CameraInstructionMarkType.fi.jsonValue}',
    );
    await tester.enterText(nameField(), 'TRACK');
    await tapKey(tester, 'instruction-def-save-button');
    await tapKey(tester, 'instruction-set-save-button');

    final added = results.single!.defs.last;
    expect(
      (added.name, added.iconKey, added.colorValue, added.markType),
      ('TRACK', icon, tint, CameraInstructionMarkType.fi),
    );
  });

  // 검증/메인PC (12-16, ae30b03f4): the edit window filled from the def —
  // its name, icon, tint and mark — was outside every pin, each def here
  // wearing the default looks. A def of looks of its own, one of the four
  // changed: the other three are as they were.
  group('🎯edited, a def is the one it was but for what was changed', () {
    final icon = instructionIconPalette.keys.firstWhere((k) => k != 'note');
    final tint = instructionColorPalette.last;
    final dressed = CameraInstructionDef(
      id: 'track',
      name: 'TRACK',
      iconKey: icon,
      colorValue: tint,
      markType: CameraInstructionMarkType.fo,
    );
    (String, String, int?, CameraInstructionMarkType) looksOf(
      CameraInstructionDef def,
    ) => (def.name, def.iconKey, def.colorValue, def.markType);

    Future<CameraInstructionDef> editedBy(
      WidgetTester tester,
      Future<void> Function() change,
    ) async {
      final results = await open(
        tester,
        set: CameraInstructionSet(defs: [dressed]),
      );
      await tapKey(tester, 'instruction-def-edit-track');
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: nameField(),
                matching: find.byType(EditableText),
                matchRoot: true,
              ),
            )
            .controller
            .text,
        'TRACK',
        reason: 'the window opens on its name',
      );
      await change();
      await tapKey(tester, 'instruction-def-save-button');
      await tapKey(tester, 'instruction-set-save-button');
      return results.single!.defs.single;
    }

    testWidgets('nothing changed', (tester) async {
      expect(looksOf(await editedBy(tester, () async {})), looksOf(dressed));
    });

    testWidgets('its name', (tester) async {
      final edited = await editedBy(
        tester,
        () => tester.enterText(nameField(), 'TRUCK'),
      );
      expect(looksOf(edited), ('TRUCK', icon, tint, dressed.markType));
    });

    testWidgets('its icon', (tester) async {
      final edited = await editedBy(
        tester,
        () => tapKey(tester, 'instruction-icon-note'),
      );
      expect(looksOf(edited), ('TRACK', 'note', tint, dressed.markType));
    });

    testWidgets('its tint', (tester) async {
      final other = instructionColorPalette.first;
      final edited = await editedBy(
        tester,
        () => tapKey(tester, 'instruction-color-${other.toRadixString(16)}'),
      );
      expect(looksOf(edited), ('TRACK', icon, other, dressed.markType));
    });

    testWidgets('its mark', (tester) async {
      final edited = await editedBy(
        tester,
        () => tapKey(
          tester,
          'instruction-mark-${CameraInstructionMarkType.wi.jsonValue}',
        ),
      );
      expect(looksOf(edited), (
        'TRACK',
        icon,
        tint,
        CameraInstructionMarkType.wi,
      ));
    });
  });

  testWidgets('cancel pops nothing', (tester) async {
    final results = await open(tester);
    await tester.tap(
      find.byKey(const ValueKey<String>('instruction-set-cancel-button')),
    );
    await tester.pumpAndSettle();
    expect(results, [null]);
  });
}
