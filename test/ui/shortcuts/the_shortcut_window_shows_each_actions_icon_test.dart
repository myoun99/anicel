// 🗣️the-shortcut-window-shows-each-actions-icon (유저 2026-12-14): 「키보드
// 호버하면 툴팁뜨는것에 아이콘+이름 … 아래 목록의 브러시 툴 쪽도
// 브러시아이콘+브러시 툴」 — and 관제 (12-14 01:14): ONE place says an
// action's icon (`editor_action_icons.dart`), its button and the shortcut
// window reading it alike (`an_actions_button_reads_its_icon_test.dart`).
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_icons.dart';
import 'package:anicel/src/ui/shortcuts/editor_action_registry.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_bindings.dart';
import 'package:anicel/src/ui/shortcuts/editor_shortcut_scope.dart'
    show actionLabelOf;
import 'package:anicel/src/ui/shortcuts/keyboard_board.dart';
import 'package:anicel/src/ui/shortcuts/panel_actions.dart';
import 'package:anicel/src/ui/shortcuts/shortcut_settings_dialog.dart';

const brush = EditorActionIds.toolBrush;
const fill = EditorActionIds.toolFill;
const save = EditorActionIds.fileSave;

/// One no button of the app wears an icon for: the list keeps its room.
const bare = EditorActionIds.framePrevious;

void main() {
  test('every action the table gives a face is the registry\'s, given one '
      'once', () {
    final faced = actionIdsWithAFace;
    expect(faced, isNotEmpty, reason: '⛔premise: the table says faces');
    expect(
      faced.toSet().difference({
        for (final definition in editorActionDefinitions) definition.id,
      }),
      isEmpty,
    );
    expect(faced.length, faced.toSet().length);
    expect(editorActionGlyph(bare), isNull, reason: '⛔premise: $bare');
  });

  // 🗣️-Q1 a (유저 2026-12-14): 「둘 다 ✓」 — the rail's ⏎ and the box
  // pill's ✓ were one action's two faces; the scan holds both to the table.
  test('확정 wears ✓', () {
    expect(editorActionIcon(EditorActionIds.confirm), Icons.check);
  });

  group('the shortcut window', () {
    tearDown(() => KeyboardBoard.debugOfThisMachine = null);

    Future<EditorShortcutBindings> pump(WidgetTester tester) async {
      KeyboardBoard.debugOfThisMachine = KeyboardBoard.us;
      final bindings = EditorShortcutBindings();
      addTearDown(bindings.dispose);
      await tester.binding.setSurfaceSize(const Size(1600, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: ShortcutSettingsDialog(bindings: bindings)),
        ),
      );
      await tester.pump();
      return bindings;
    }

    final search = find.byKey(const ValueKey<String>('shortcut-search-field'));
    Finder rowOf(String id) => find.byKey(ValueKey<String>('shortcut-row-$id'));
    Finder slotIn(String id) => find.descendant(
      of: rowOf(id),
      matching: find.byType(ActionIconSlot),
    );

    Future<void> seek(
      WidgetTester tester,
      EditorShortcutBindings bindings,
      String id,
    ) async {
      await tester.enterText(
        search,
        actionLabelOf(bindings.definitionFor(id)!),
      );
      await tester.pump();
      expect(rowOf(id), findsOneWidget, reason: '⛔premise: $id is listed');
    }

    testWidgets('a row wears its action\'s icon before its name — the brush '
        'tool the brush — and a row whose action has none keeps its room', (
      tester,
    ) async {
      final bindings = await pump(tester);
      await seek(tester, bindings, brush);
      expect(
        find.descendant(
          of: slotIn(brush),
          matching: find.byIcon(editorActionIcon(brush)!),
        ),
        findsOneWidget,
      );
      final name = find.descendant(
        of: rowOf(brush),
        matching: find.text(actionLabelOf(bindings.definitionFor(brush)!)),
      );
      expect(
        tester.getTopRight(slotIn(brush)).dx,
        lessThanOrEqualTo(tester.getTopLeft(name).dx),
        reason: 'the icon stands before the name',
      );
      final room = tester.getSize(slotIn(brush));

      await seek(tester, bindings, bare);
      expect(
        find.descendant(of: slotIn(bare), matching: find.byType(Icon)),
        findsNothing,
      );
      expect(tester.getSize(slotIn(bare)), room);
    });

    testWidgets('a face drawn of more than one glyph shows in its row too — '
        'the fill tool\'s bucket', (tester) async {
      final bindings = await pump(tester);
      await seek(tester, bindings, fill);
      expect(
        find.descendant(
          of: slotIn(fill),
          matching: find.byWidget(editorActionGlyph(fill)!),
        ),
        findsOneWidget,
      );
    });

    // 🗣️-Q2 a (유저 2026-12-14): 「탭 아이콘을 메뉴 줄과 단축키 창에」.
    testWidgets('a panel\'s row wears its tab\'s icon, as the workspace told '
        'of it', (tester) async {
      const timesheet = 'panel-timesheet';
      final bindings = await pump(tester);
      bindings.setPanelActions(
        panelActionsOf(const [
          (
            tabId: 'timesheet',
            label: 'Timesheet',
            icon: Icon(Icons.table_chart_outlined),
            visible: true,
          ),
        ]),
      );
      await tester.pump();
      await seek(tester, bindings, timesheet);
      expect(
        find.descendant(
          of: slotIn(timesheet),
          matching: find.byIcon(Icons.table_chart_outlined),
        ),
        findsOneWidget,
      );
    });

    testWidgets('a key\'s hover says each action it presses with its icon '
        'before its name, in the words\' colour', (tester) async {
      final bindings = await pump(tester);
      bindings
        ..setActivators(brush, const [SingleActivator(LogicalKeyboardKey.f9)])
        ..setActivators(save, const [SingleActivator(LogicalKeyboardKey.f9)]);
      await tester.pump();

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(
        location: tester.getCenter(
          find.byKey(const ValueKey<String>('shortcut-keycap-F9')),
        ),
      );
      addTearDown(mouse.removePointer);
      await tester.pump();
      for (var i = 0; i < 10; i += 1) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      Finder lineSaying(String id) => find.byWidgetPredicate(
        (widget) =>
            widget is RichText &&
            widget.text.toPlainText().contains(
              actionLabelOf(bindings.definitionFor(id)!),
            ) &&
            widget.text.toPlainText().contains('\n'),
      );
      final said = lineSaying(brush);
      expect(said, findsOneWidget);
      expect(
        tester.widget(lineSaying(save)),
        tester.widget(said),
        reason: 'one window, both names',
      );
      final icons = find.descendant(of: said, matching: find.byType(Icon));
      expect(
        [for (final icon in tester.widgetList<Icon>(icons)) icon.icon],
        unorderedEquals([editorActionIcon(brush), editorActionIcon(save)]),
      );
      final words = tester.widget<RichText>(said).text.style!;
      expect(IconTheme.of(tester.element(icons.first)).color, words.color);
      expect(IconTheme.of(tester.element(icons.first)).size, words.fontSize);
    });
  });
}
