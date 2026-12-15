import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/dialogs/app_prompt_dialog.dart';
import 'package:anicel/src/ui/dialogs/dialog_verb.dart';
import 'package:anicel/src/ui/dialogs/rename_cut_dialog.dart';
import 'package:anicel/src/ui/widgets/app_window.dart';

/// 🚨ENTER IN A WINDOW'S TEXT FIELD IS THE WINDOW'S, NOT THE FIELD'S —
/// text-fields-share-one-set-of-habits-Q1 a (유저 2026-12-13: 「값을 돌려주는
/// 창만 Enter = 제출」): a window that hands back what was entered presses its
/// submit from any of its fields; a window that sets things up (the export
/// window) presses nothing.
///
/// 🔬Before it, each window wired Enter by hand, field by field: the rename,
/// marker, SE and instruction windows submitted, the form fitting and
/// instruction set windows' names did nothing, and a cut's scene moved the
/// keyboard on to its name.
void main() {
  Future<void> open(WidgetTester tester, Widget window) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => window,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Widget fields({bool multiline = false}) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AppWindowTextField(
        label: 'first',
        fieldKey: const ValueKey<String>('first'),
        controller: TextEditingController(),
      ),
      AppWindowTextField(
        label: 'second',
        fieldKey: const ValueKey<String>('second'),
        controller: TextEditingController(),
        multiline: multiline,
      ),
    ],
  );

  /// Enter, as the platform says it, in the field keyed [key].
  Future<void> enterIn(WidgetTester tester, String key, {
    TextInputAction action = TextInputAction.done,
  }) async {
    await tester.showKeyboard(find.byKey(ValueKey<String>(key)));
    await tester.testTextInput.receiveAction(action);
    await tester.pumpAndSettle();
  }

  testWidgets('🚨in a window that hands back what was entered, Enter in '
      'any of its fields presses the submit', (tester) async {
    var submitted = 0;
    await open(
      tester,
      Builder(
        builder: (context) => AppWindow(
          title: 'hands back',
          body: fields(),
          actions: submitActions(
            context,
            label: 'ok',
            onSubmit: () => submitted++,
          ),
        ),
      ),
    );

    await enterIn(tester, 'second');
    expect(submitted, 1);
    await enterIn(tester, 'first');
    expect(submitted, 2);
  });

  testWidgets('while the submit is off, Enter presses nothing', (
    tester,
  ) async {
    await open(
      tester,
      Builder(
        builder: (context) => AppWindow(
          title: 'off',
          body: fields(),
          actions: submitActions(context, label: 'ok', onSubmit: null),
        ),
      ),
    );

    await enterIn(tester, 'first');
    expect(tester.takeException(), isNull);
    expect(find.text('off'), findsOneWidget);
  });

  // ⛔An Enter the window stays open on leaves the keyboard in its field,
  // as the in-place field's does (F-353): a name left empty is told so,
  // and what is typed next goes in (🔬검증/서피스 12-15: it went nowhere
  // till the field was pressed again, in the new cut and the layer name
  // windows).
  testWidgets('an Enter the window stays open on leaves the keyboard in '
      'its field', (tester) async {
    await open(
      tester,
      const AppPromptDialog(
        title: 'name',
        initialValue: '',
        confirmLabel: 'ok',
        emptyError: 'empty',
        fieldKey: ValueKey<String>('name'),
      ),
    );

    await enterIn(tester, 'name');

    expect(find.text('empty'), findsOneWidget, reason: 'the premise');
    final field = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('name')),
        matching: find.byType(EditableText),
      ),
    );
    expect(field.focusNode.hasFocus, isTrue);
  });

  testWidgets('in a window that sets things up, Enter in a field presses '
      'nothing — not even its emphasized action', (tester) async {
    var started = 0;
    await open(
      tester,
      AppWindow(
        title: 'sets up',
        body: fields(),
        actions: [
          AppWindowAction(
            label: 'export',
            emphasis: AppWindowActionEmphasis.primary,
            onPressed: () => started++,
          ),
        ],
      ),
    );

    await enterIn(tester, 'second');
    expect(started, 0);
  });

  testWidgets('a field of many lines takes Enter as a line break', (
    tester,
  ) async {
    var submitted = 0;
    await open(
      tester,
      Builder(
        builder: (context) => AppWindow(
          title: 'notes',
          body: fields(multiline: true),
          actions: submitActions(
            context,
            label: 'ok',
            onSubmit: () => submitted++,
          ),
        ),
      ),
    );

    await enterIn(tester, 'second', action: TextInputAction.newline);
    expect(submitted, 0);
  });

  testWidgets('a cut\'s scene, the rename window\'s other field, renames '
      'on Enter', (tester) async {
    String? renamed;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async => renamed = await showDialog<String>(
                  context: context,
                  builder: (_) => RenameCutDialog(
                    initialName: 'C12',
                    initialScene: 'S1',
                    onSceneChanged: (_) {},
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await enterIn(tester, 'rename-cut-scene-field');
    expect(renamed, 'C12');
  });
}
