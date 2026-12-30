import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_frame_grid_settings.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/inbetween_mark.dart';
import 'package:anicel/src/models/se_dialogue_spacing.dart';
import 'package:anicel/src/models/se_line_type.dart';
import 'package:anicel/src/ui/dialogs/instance_edit_dialog.dart';
import 'package:anicel/src/ui/dialogs/instance_edit_preview.dart';
import 'package:anicel/src/ui/dialogs/instruction_event_dialog.dart';
import 'package:anicel/src/ui/dialogs/se_instance_dialog.dart';
import 'package:anicel/src/ui/timeline/timeline_row_cells_painter.dart';

import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/pasted_from_the_clipboard.dart';
import '../../helpers/text_finders.dart';

/// The preview's paper — the timeline's own row painter.
TimelineRowCellsPainter previewCellsOf(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.byKey(const ValueKey<String>('instance-preview-cells')),
            )
            .painter!
        as TimelineRowCellsPainter;

/// The number a window number [key] shows (`WindowNumber`).
String shownIn(WidgetTester tester, String key) => tester
    .widget<Text>(
      find.descendant(
        of: find.byKey(ValueKey<String>(key)),
        matching: find.anyText(),
      ),
    )
    .data!;

/// Opens [dialog] through a real route so pops deliver results.
Future<void> _openDialog<T>(
  WidgetTester tester,
  Widget dialog,
  void Function(T? result) onResult,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () async {
              onResult(
                await showDialog<T>(context: context, builder: (_) => dialog),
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
}

/// The instruction window's preview of an O.L, along [axis].
InstanceEditPreview _olPreview(Axis axis) => InstanceEditPreview.instruction(
  axis: axis,
  event: const InstructionEvent(instructionId: 'ol', length: 1),
  defById: CameraInstructionSet.standard.defById,
);

/// Enter as the platform hands it to [field]: the action that field asked
/// the keyboard for — `done` from a one-line field, `newline` from one
/// taking lines, which breaks the line there and submits nothing.
Future<void> _pressEnterIn(WidgetTester tester, String field) async {
  await tester.showKeyboard(find.byKey(ValueKey<String>(field)));
  final asked = tester.testTextInput.setClientArgs!['inputAction'] as String;
  await tester.testTextInput.receiveAction(
    TextInputAction.values.firstWhere((action) => '$action' == asked),
  );
  await tester.pumpAndSettle();
}

void main() {
  // 🗣️F-704 (유저 2026-12-13): 「se블록 편집창의 미리보기항목, 낡았기도 한데
  // 필요없어보이니 삭제」.
  testWidgets('SE dialog: shared shell keys, no preview, result round-trip', (
    tester,
  ) async {
    SeInstanceDialogResult? result;
    await _openDialog<SeInstanceDialogResult>(
      tester,
      const SeInstanceDialog(creating: true),
      (r) => result = r,
    );

    expect(
      find.byKey(const ValueKey<String>('instance-edit-dialog')),
      findsOneWidget,
    );
    expect(find.text('New SE'), findsOneWidget);
    // No delete on SE.
    expect(
      find.byKey(const ValueKey<String>('instance-edit-delete-button')),
      findsNothing,
    );
    expect(
      tester
          .widget<InstanceEditDialogShell>(find.byType(InstanceEditDialogShell))
          .preview,
      isNull,
      reason: 'F-704: the window shows no preview',
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('se-dialogue-field')),
      '그건 아니라고 생각해',
    );
    await tester.enterText(
      find.byKey(const ValueKey<String>('se-name-field')),
      '앨리스',
    );
    await tester.pump();

    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();
    expect(result!.seName, '앨리스');
    expect(result!.dialogue, '그건 아니라고 생각해');
    expect(result!.seTypes.own, SeLineType.on, reason: 'I-20: ON is the default');
  });

  testWidgets('SE dialog: OK keeps the line as typed, a space at the ends '
      'too (F-484)', (tester) async {
    SeInstanceDialogResult? result;
    await _openDialog<SeInstanceDialogResult>(
      tester,
      const SeInstanceDialog(creating: true),
      (r) => result = r,
    );
    final field = find.byKey(const ValueKey<String>('se-dialogue-field'));

    await tester.enterText(field, ' あ ');
    await tester.pump();

    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();
    expect(result!.dialogue, ' あ ', reason: 'each space a glyph\'s place');
  });

  testWidgets('SE dialog: the delivery is one of three pills, opens on the '
      'block\'s own and returns the one picked (I-20)', (tester) async {
    SeInstanceDialogResult? result;
    await _openDialog<SeInstanceDialogResult>(
      tester,
      SeInstanceDialog(initialSeTypes: SeLineTypes(own: SeLineType.mono)),
      (r) => result = r,
    );
    for (final type in SeLineType.values) {
      expect(
        find.byKey(ValueKey<String>('se-type-${type.name}')),
        findsOneWidget,
      );
    }
    await tester.tap(find.byKey(const ValueKey<String>('se-type-off')));
    await tester.pump();
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();
    expect(result!.seTypes.own, SeLineType.off);
  });

  // 🗣️F-496 ③ (유저 2026-10-28): 「대사 오프셋/글자별 코마 기능 …
  // 글자별 코마는 기본값 3코마, 오프셋은 기본값 0」.
  testWidgets('SE dialog: the offset and the frames a glyph open on the '
      'block\'s own, and come back on OK as typed', (tester) async {
    const opened = SeDialogueSpacing(offset: 1, komaPerGlyph: 2);
    SeInstanceDialogResult? result;
    await _openDialog<SeInstanceDialogResult>(
      tester,
      const SeInstanceDialog(initialDialogue: 'あいう', initialSpacing: opened),
      (r) => result = r,
    );
    const offset = 'se-dialogue-offset-field';
    const koma = 'se-koma-per-glyph-field';

    expect((shownIn(tester, offset), shownIn(tester, koma)), ('1', '2'));

    await typeOnThePadInSight(tester, offset, '4');
    await typeOnThePadInSight(tester, koma, '5');
    expect((shownIn(tester, offset), shownIn(tester, koma)), ('4', '5'));

    for (var step = 0; step < 5; step += 1) {
      await tester.tap(find.byKey(const ValueKey<String>('$koma-step-down')));
      await tester.pump();
    }
    const kept = SeDialogueSpacing(offset: 4, komaPerGlyph: 1);
    expect(
      shownIn(tester, koma),
      '1',
      reason: 'a koma per glyph moved under one shows the one it keeps',
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();
    expect(result!.spacing, kept);
  });

  testWidgets('SE dialog: a new block opens on the standard — from its '
      'first frame, three a glyph', (tester) async {
    SeInstanceDialogResult? result;
    await _openDialog<SeInstanceDialogResult>(
      tester,
      const SeInstanceDialog(creating: true),
      (r) => result = r,
    );
    expect(
      (
        shownIn(tester, 'se-dialogue-offset-field'),
        shownIn(tester, 'se-koma-per-glyph-field'),
      ),
      ('0', '3'),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();
    expect(result!.spacing, SeDialogueSpacing.standard);
  });

  testWidgets('SE dialog: the window opens with the keyboard on the '
      'dialogue', (tester) async {
    await _openDialog<SeInstanceDialogResult>(
      tester,
      const SeInstanceDialog(creating: true),
      (_) {},
    );
    final dialogue = tester.widget<EditableText>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('se-dialogue-field')),
        matching: find.byType(EditableText),
      ),
    );
    expect(dialogue.focusNode.hasFocus, isTrue);
  });

  testWidgets('SE dialog cancel pops nothing', (tester) async {
    SeInstanceDialogResult? result = const SeInstanceDialogResult(
      seName: 'sentinel',
      dialogue: 'sentinel',
    );
    await _openDialog<SeInstanceDialogResult>(
      tester,
      const SeInstanceDialog(),
      (r) => result = r,
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-cancel-button')),
    );
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  // 🗣️F-584 (유저 2026-11-12): 「se블록의 이름/대사는 1줄만 허용.
  // 엔터누르면 해당 편집창의 저장버튼 작동하도록」.
  for (final field in ['se-name-field', 'se-dialogue-field']) {
    testWidgets('SE dialog: Enter in $field is the window\'s primary '
        'button', (tester) async {
      SeInstanceDialogResult? result;
      await _openDialog<SeInstanceDialogResult>(
        tester,
        const SeInstanceDialog(initialSeName: '앨리스', initialDialogue: '응'),
        (r) => result = r,
      );

      await _pressEnterIn(tester, field);

      expect(
        find.byKey(const ValueKey<String>('instance-edit-dialog')),
        findsNothing,
      );
      expect(result!.seName, '앨리스');
      expect(result!.dialogue, '응');
    });
  }

  testWidgets('SE dialog: the dialogue is one line — a line break handed '
      'to it is not kept', (tester) async {
    SeInstanceDialogResult? result;
    await _openDialog<SeInstanceDialogResult>(
      tester,
      const SeInstanceDialog(creating: true),
      (r) => result = r,
    );

    await tester.enterText(
      find.byKey(const ValueKey<String>('se-dialogue-field')),
      '응\n그래',
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();

    expect(result!.dialogue, '응그래');
  });

  // 🐛F-584 (검증/서피스 2026-11-15, 서피스 프로 11): two lines copied on
  // Windows and pasted into the dialogue left a ⊠ where they broke, on the
  // field and on the block — the clipboard ends a line in CR LF, and the
  // one-line field let the CR through.
  testWidgets('SE dialog: two lines pasted from a Windows clipboard are one '
      'line too — no CR is left where they broke', (tester) async {
    SeInstanceDialogResult? result;
    await _openDialog<SeInstanceDialogResult>(
      tester,
      const SeInstanceDialog(creating: true),
      (r) => result = r,
    );

    await pasteInto(
      tester,
      find.byKey(const ValueKey<String>('se-dialogue-field')),
      windowsLines(['응', '그래']),
    );
    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();

    expect(result!.dialogue, '응그래');
  });

  for (final field in [
    'instruction-text-field',
    'instruction-value-a-field',
    'instruction-value-b-field',
  ]) {
    testWidgets('instruction dialog: Enter in $field is the window\'s '
        'primary button', (tester) async {
      InstructionEventDialogResult? result;
      await _openDialog<InstructionEventDialogResult>(
        tester,
        InstructionEventDialog(
          instructionSet: CameraInstructionSet.standard,
          initialInstructionId: 'ol',
          initialValueA: 'C',
        ),
        (r) => result = r,
      );

      await _pressEnterIn(tester, field);

      expect(
        find.byKey(const ValueKey<String>('instance-edit-dialog')),
        findsNothing,
      );
      expect(result!.instructionId, 'ol');
      expect(result!.valueA, 'C');
    });
  }

  testWidgets('instruction dialog: Enter submits nothing while the primary '
      'button is off', (tester) async {
    var popped = false;
    await _openDialog<InstructionEventDialogResult>(
      tester,
      InstructionEventDialog(
        instructionSet: CameraInstructionSet(defs: const []),
      ),
      (_) => popped = true,
    );

    await _pressEnterIn(tester, 'instruction-text-field');

    expect(
      find.byKey(const ValueKey<String>('instance-edit-dialog')),
      findsOneWidget,
    );
    expect(popped, isFalse);
  });

  testWidgets('instruction dialog: rides the shared shell and returns what '
      'it was handed; Delete shows when editing', (tester) async {
    InstructionEventDialogResult? result;
    await _openDialog<InstructionEventDialogResult>(
      tester,
      InstructionEventDialog(
        instructionSet: CameraInstructionSet.standard,
        initialInstructionId: 'ol',
        initialValueA: 'C',
        initialValueB: 'D',
        editing: true,
      ),
      (r) => result = r,
    );

    expect(
      find.byKey(const ValueKey<String>('instance-edit-dialog')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('instance-edit-delete-button')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey<String>('instance-edit-ok-button')),
    );
    await tester.pumpAndSettle();
    expect(result!.instructionId, 'ol');
    expect(result!.valueA, 'C');
    expect(result!.valueB, 'D');
  });

  testWidgets('preview grows koma with the available width and clamps at '
      'six', (tester) async {
    Future<int> cellCountAt(double width) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(width: width, child: _olPreview(Axis.horizontal)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return previewCellsOf(tester).frameEndIndexExclusive;
    }

    expect(await cellCountAt(100), 2);
    expect(await cellCountAt(150), 3);
    expect(await cellCountAt(500), 6);
  });

  testWidgets('preview flips to the vertical axis (X-sheet orientation)', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: Center(child: _olPreview(Axis.vertical))),
    );
    await tester.pumpAndSettle();

    final preview = tester.getSize(
      find.byKey(const ValueKey<String>('instance-edit-preview')),
    );
    expect(preview.height, greaterThan(preview.width));
    expect(previewCellsOf(tester).axis, Axis.vertical);
  });

  // 🚨The preview's paper was a widget twin of the rows that kept a box
  // round every koma (D32/D38 took it off the rows) and ignored the
  // block-frame-lines switch (유저 2026-09-24). It asks the row painter now:
  // one piece of paper, and the sheet's lines on it only where the switch
  // shows them.
  testWidgets('the preview\'s block is ONE piece of paper, crossed by the '
      'frame lines exactly where the switch shows them', (tester) async {
    addTearDown(
      () => AppFrameGridSettings.settings.value = const AppFrameGridSettings(),
    );
    for (final shown in [false, true]) {
      AppFrameGridSettings.settings.value = AppFrameGridSettings(
        blockFrameLines: shown,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(width: 500, child: _olPreview(Axis.horizontal)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final cells = previewCellsOf(tester);
      final koma = cells.frameEndIndexExclusive;
      final substrate = cells.substrateIn(0, koma);
      expect(substrate.paper, hasLength(1), reason: 'switch $shown');
      expect(
        substrate.paper.single.rect,
        cells.paperRectFor(0).expandToInclude(cells.paperRectFor(koma - 1)),
      );
      expect(
        substrate.lines,
        hasLength(shown ? koma - 1 : 0),
        reason: 'switch $shown: a line at each koma boundary inside the '
            'block, or none',
      );
    }
  });

  // 🗣️F-489 — the preview asks the row painter, so it wears the unnamed
  // mark the user picked as the rows do.
  testWidgets('the preview\'s rows wear the unnamed mark picked', (
    tester,
  ) async {
    addTearDown(
      () => AppFrameGridSettings.settings.value = const AppFrameGridSettings(),
    );
    for (final mark in InbetweenMark.values) {
      AppFrameGridSettings.settings.value = AppFrameGridSettings(
        unnamedMark: mark,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(width: 500, child: _olPreview(Axis.horizontal)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(previewCellsOf(tester).unnamedMark, mark);
    }
  });
}
