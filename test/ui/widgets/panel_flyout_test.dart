import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/text/vertical_writing_text.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/theme/disabled_ink.dart';
import 'package:anicel/src/ui/widgets/command_pill.dart';
import 'package:anicel/src/ui/widgets/boolean_dot.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:anicel/src/ui/widgets/swatch_dot.dart';
import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/boolean_dot_probe.dart';
import '../../helpers/text_finders.dart';

void main() {
  Widget harness(Widget child) {
    return MaterialApp(
      theme: buildAppTheme(),
      home: Scaffold(body: Center(child: child)),
    );
  }

  testWidgets('PanelFlyoutButton opens entries and runs onSelected after '
      'the menu closes', (tester) async {
    var picked = 0;
    await tester.pumpWidget(
      harness(
        PanelFlyoutButton(
          key: const ValueKey<String>('flyout-under-test'),
          label: 'Test',
          entriesBuilder: () => [
            const PanelFlyoutHeader('Section'),
            PanelFlyoutItem(
              keyValue: 'flyout-item-a',
              label: 'Pick me',
              icon: Icons.check,
              onSelected: () => picked += 1,
            ),
            const PanelFlyoutDivider(),
            const PanelFlyoutItem(
              keyValue: 'flyout-item-disabled',
              label: 'Disabled',
              enabled: false,
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey<String>('flyout-under-test')));
    await tester.pumpAndSettle();
    expect(find.text('Section'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('flyout-item-a')), findsOneWidget);
    expect(
      tester
          .widget<PopupMenuItem<PanelFlyoutItem>>(
            find.byKey(const ValueKey<String>('flyout-item-disabled')),
          )
          .enabled,
      isFalse,
    );

    await tester.tap(find.byKey(const ValueKey<String>('flyout-item-a')));
    await tester.pumpAndSettle();
    expect(picked, 1);
    expect(find.byKey(const ValueKey<String>('flyout-item-a')), findsNothing);
  });

  /// The chip's own plate — the [ShapeDecoration] it draws its edge with.
  ShapeDecoration plateOf(WidgetTester tester) => tester
      .widgetList<DecoratedBox>(
        find.descendant(
          of: find.byType(PanelFlyoutButton),
          matching: find.byType(DecoratedBox),
        ),
      )
      .map((box) => box.decoration)
      .whereType<ShapeDecoration>()
      .single;

  testWidgets('🚨a list button wears no ▼ — its border already says it '
      'opens (law-패널, 유저 2026-10-18 「이거 필요없으니 제거하자. 다른데도 '
      '마찬가지 확인해서 법 통일」), and its word sits in even padding', (
    tester,
  ) async {
    for (final axis in Axis.values) {
      await tester.pumpWidget(
        harness(
          PanelFlyoutButton(
            label: 'Multiply',
            axis: axis,
            entriesBuilder: () => const [],
          ),
        ),
      );
      final button = find.byType(PanelFlyoutButton);
      expect(
        find.descendant(of: button, matching: find.byType(Icon)),
        findsNothing,
        reason: '$axis',
      );
      final chip = tester.getRect(button);
      final word = tester.getRect(
        find.descendant(
          of: button,
          matching: find.byWidgetPredicate(
            (widget) => widget is Text || widget is VerticalWritingText,
          ),
        ),
      );
      expect(word.left - chip.left, chip.right - word.right, reason: '$axis');
      expect(word.top - chip.top, chip.bottom - word.bottom, reason: '$axis');
    }
  });

  testWidgets('a plate is its own edge, and a shut one dims whole', (
    tester,
  ) async {
    const plate = Color(0xFFCC3344);
    for (final enabled in [true, false]) {
      await tester.pumpWidget(
        harness(
          PanelFlyoutButton(
            label: 'Key',
            fill: plate,
            enabled: enabled,
            entriesBuilder: () => const [],
          ),
        ),
      );
      final decoration = plateOf(tester);
      expect(
        decoration.color,
        enabled ? plate : plate.withValues(alpha: disabledInkOpacity),
      );
      expect(
        (decoration.shape as OutlinedBorder).side,
        BorderSide.none,
        reason: 'a coloured plate draws no hairline around itself',
      );
    }
    // A clear chip has no plate: its edge is the press's face, which fills
    // its inside with the ground it stands on (Q12).
    for (final enabled in [true, false]) {
      await tester.pumpWidget(
        harness(
          PanelFlyoutButton(
            label: 'Key',
            enabled: enabled,
            entriesBuilder: () => const [],
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(PanelFlyoutButton),
          matching: find.byType(DecoratedBox),
        ),
        findsNothing,
      );
      expect(
        tester
            .widget<RailFlyoutTrigger>(find.byType(RailFlyoutTrigger))
            .shape
            ?.side
            .color,
        enabled
            ? AppColors.hairline
            : AppColors.hairline.withValues(alpha: 0.5),
      );
    }
  });

  testWidgets('a label alone ellipsises in a slot narrower than itself '
      'instead of overflowing it — the export dialog\'s two pickers share '
      'one row so', (tester) async {
    await tester.pumpWidget(
      harness(
        SizedBox(
          width: 60,
          child: Align(
            alignment: Alignment.centerLeft,
            child: PanelFlyoutButton(
              label: 'A label far longer than its slot',
              entriesBuilder: () => const [],
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(PanelFlyoutButton)).width, 60);
  });

  testWidgets('a swatch row keeps ITS OWN colour where a glyph would be '
      'tinted — a list may ink a symbol, never a colour it is naming', (
    tester,
  ) async {
    const swatch = PanelFlyoutSwatch(Color(0xFFCC3344));
    await tester.pumpWidget(
      harness(
        PanelFlyoutTrigger(
          key: const ValueKey<String>('swatch-trigger'),
          entriesBuilder: () => const [
            PanelFlyoutItem(
              keyValue: 'swatch-live',
              label: 'Red',
              swatch: swatch,
            ),
            PanelFlyoutItem(
              keyValue: 'swatch-dimmed',
              label: 'Red',
              swatch: swatch,
              enabled: false,
            ),
          ],
          child: const Icon(Icons.circle, size: 16),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('swatch-trigger')));
    await tester.pumpAndSettle();

    Color swatchOf(String key) {
      final box = tester.widget<Container>(
        find.descendant(
          of: find.byKey(ValueKey<String>(key)),
          matching: find.byType(Container),
        ),
      );
      return (box.decoration! as BoxDecoration).color!;
    }

    Color? labelOf(String key) => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(ValueKey<String>(key)),
            matching: find.anyText(),
          ),
        )
        .style
        ?.color;

    expect(swatchOf('swatch-live'), swatch.color);
    // The disabled row DIMS — and the dimming reaches the label and stops
    // there. A swatch drawn through the row's ink would name a colour the
    // layer will not get.
    expect(labelOf('swatch-dimmed'), isNot(labelOf('swatch-live')));
    expect(swatchOf('swatch-dimmed'), swatch.color);
  });

  testWidgets('a list about a pair of colours keeps two places in every row: '
      'each colour in its own, the words in one line', (tester) async {
    const left = Color(0xFFCC3344);
    const right = Color(0xFF3344CC);
    await tester.pumpWidget(
      harness(
        PanelFlyoutTrigger(
          key: const ValueKey<String>('pair-trigger'),
          entriesBuilder: () => const [
            PanelFlyoutItem(
              keyValue: 'both',
              label: 'Pair',
              swatch: PanelFlyoutSwatch.pair(left, right),
            ),
            PanelFlyoutItem(
              keyValue: 'left',
              label: 'Pair',
              swatch: PanelFlyoutSwatch.pair(left, null),
            ),
            PanelFlyoutItem(
              keyValue: 'right',
              label: 'Pair',
              swatch: PanelFlyoutSwatch.pair(null, right),
            ),
            PanelFlyoutItem(
              keyValue: 'neither',
              label: 'Pair',
              swatch: PanelFlyoutSwatch.pair(null, null),
            ),
          ],
          child: const Icon(Icons.circle, size: 16),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('pair-trigger')));
    await tester.pumpAndSettle();

    Finder inRow(String key, Finder matching) => find.descendant(
      of: find.byKey(ValueKey<String>(key)),
      matching: matching,
    );
    List<(Color, double)> dots(String key) => [
      for (final dot in inRow(key, find.byType(SwatchDot)).evaluate())
        (
          (dot.widget as SwatchDot).color,
          tester.getTopLeft(find.byWidget(dot.widget)).dx,
        ),
    ];
    final [(one, atOne), (other, atOther)] = dots('both');
    expect([one, other], [left, right]);
    expect(atOther - atOne, SwatchDot.listExtent + SwatchDot.pairGap);
    expect(dots('left'), [(left, atOne)]);
    expect(dots('right'), [(right, atOther)]);
    expect(dots('neither'), isEmpty);
    expect({
      for (final key in ['both', 'left', 'right', 'neither'])
        tester.getTopLeft(inRow(key, find.anyText())).dx,
    }, hasLength(1));
  });

  testWidgets('PanelFlyoutTrigger opens the shared list from an arbitrary '
      'child — R6 #4: the four raw PopupMenuButtons had no other door', (
    tester,
  ) async {
    var picked = 0;
    await tester.pumpWidget(
      harness(
        PanelFlyoutTrigger(
          key: const ValueKey<String>('trigger-under-test'),
          tooltip: 'Options',
          entriesBuilder: () => [
            PanelFlyoutItem(
              keyValue: 'trigger-item-a',
              label: 'Pick me',
              onSelected: () => picked += 1,
            ),
          ],
          child: const Icon(Icons.more_vert, size: 16),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey<String>('trigger-under-test')));
    await tester.pumpAndSettle();
    final row = tester.widget<PopupMenuItem<PanelFlyoutItem>>(
      find.byKey(const ValueKey<String>('trigger-item-a')),
    );
    expect(
      row.height,
      32,
      reason:
          'the point of the migration: rows come from the shared list, not '
          'from whatever Material picks (48 in two of the four hosts)',
    );

    await tester.tap(find.byKey(const ValueKey<String>('trigger-item-a')));
    await tester.pumpAndSettle();
    expect(picked, 1);
  });

  testWidgets('a RESET row accents while it would change something and '
      'dims while it would not (I-176, F-583)', (tester) async {
    await tester.pumpWidget(
      harness(
        PanelFlyoutButton(
          key: const ValueKey<String>('flyout-under-test'),
          label: 'Test',
          entriesBuilder: () => const [
            PanelFlyoutItem(
              keyValue: 'flyout-item-lit',
              label: 'Lit',
              icon: Icons.restart_alt,
              resets: true,
            ),
            PanelFlyoutItem(
              keyValue: 'flyout-item-out',
              label: 'Out',
              icon: Icons.restart_alt,
              resets: true,
              enabled: false,
            ),
            PanelFlyoutItem(
              keyValue: 'flyout-item-plain',
              label: 'Plain',
              icon: Icons.restart_alt,
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('flyout-under-test')));
    await tester.pumpAndSettle();

    Color? inkOf(String key) => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(ValueKey<String>(key)),
            matching: find.anyText(),
          ),
        )
        .style
        ?.color;
    expect(inkOf('flyout-item-lit'), AppColors.accent);
    expect(inkOf('flyout-item-out'), isNot(AppColors.accent));
    expect(inkOf('flyout-item-plain'), AppColors.text);
  });

  testWidgets('a row\'s RESET command lights while it can be pressed, and '
      'only a reset does (I-176, F-583)', (tester) async {
    PanelFlyoutRowAction command(String key, PanelFlyoutActionDoes does, {
      bool enabled = true,
    }) => PanelFlyoutRowAction(
      keyValue: key,
      icon: Icons.restart_alt,
      tooltip: '',
      does: does,
      enabled: enabled,
      onPressed: () {},
    );
    await tester.pumpWidget(
      harness(
        PanelFlyoutButton(
          key: const ValueKey<String>('flyout-under-test'),
          label: 'Test',
          entriesBuilder: () => [
            PanelFlyoutItem(
              keyValue: 'flyout-item',
              label: 'Row',
              actions: [
                command('lit', PanelFlyoutActionDoes.resets),
                command('out', PanelFlyoutActionDoes.resets, enabled: false),
                command('plain', PanelFlyoutActionDoes.other),
              ],
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('flyout-under-test')));
    await tester.pumpAndSettle();

    Color? inkOf(String key) =>
        tester.glyphInkOf(find.byKey(ValueKey<String>(key)));
    expect(inkOf('lit'), AppColors.accent);
    expect(inkOf('out'), isNot(AppColors.accent));
    expect(inkOf('plain'), isNot(AppColors.accent));
  });

  testWidgets('a SELECTED row accents and grows no glyph — 유저 R11-①: '
      '어차피 선택하면 ui적으로 색 바뀌니까 그거로 충분해', (tester) async {
    // The overflow tab list tinted its active glyph and had to keep doing
    // so through the migration. A check would have been the M3 habit the
    // rule exists to refuse, and it would widen the row besides.
    await tester.pumpWidget(
      harness(
        PanelFlyoutButton(
          key: const ValueKey<String>('flyout-under-test'),
          label: 'Test',
          entriesBuilder: () => const [
            PanelFlyoutItem(
              keyValue: 'flyout-item-current',
              label: 'Current',
              icon: Icons.layers,
              selected: true,
            ),
            PanelFlyoutItem(
              keyValue: 'flyout-item-other',
              label: 'Other',
              icon: Icons.layers,
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('flyout-under-test')));
    await tester.pumpAndSettle();

    Text labelOf(String key) => tester.widget<Text>(
      find.descendant(
        of: find.byKey(ValueKey<String>(key)),
        matching: find.anyText(),
      ),
    );
    expect(labelOf('flyout-item-current').style?.color, AppColors.accent);
    expect(labelOf('flyout-item-other').style?.color, AppColors.text);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey<String>('flyout-item-current')),
        matching: find.byType(BooleanDot),
      ),
      findsNothing,
      reason: 'selection is colour, and the ring is a TOGGLE\'s mark — '
          'the current row is not a toggle',
    );
  });

  testWidgets('🚨a TOGGLE wears the app\'s one boolean, on AND off — the '
      'ring keeps its place and only the dot changes (guide-sym ⑥⑧)', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        PanelFlyoutButton(
          key: const ValueKey<String>('flyout-under-test'),
          label: 'Test',
          entriesBuilder: () => const [
            PanelFlyoutItem(keyValue: 'on', label: 'Row', checked: true),
            PanelFlyoutItem(keyValue: 'off', label: 'Row', checked: false),
            PanelFlyoutItem(keyValue: 'plain', label: 'Row'),
          ],
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey<String>('flyout-under-test')));
    await tester.pumpAndSettle();

    Finder row(String key) => find.byKey(ValueKey<String>(key));
    expect(tester.booleanDotIn(row('on')).value, isTrue);
    expect(tester.booleanDotIn(row('off')).value, isFalse);
    expect(
      find.descendant(of: row('plain'), matching: find.byType(BooleanDot)),
      findsNothing,
      reason: 'a null `checked` is not a toggle, so it has no ring',
    );
    expect(
      find.byIcon(Icons.check),
      findsNothing,
      reason: 'a check mark is what 「선택 표시는 색상만」 names',
    );

    // ⛔THE ROW DOES NOT WIDEN AS IT TURNS ON. The mark used to appear only
    // when on, so the ON row's label was the mark's width shorter.
    Size labelOf(String key) => tester.getSize(
      find.descendant(of: row(key), matching: find.text('Row')),
    );
    expect(labelOf('on'), labelOf('off'));
  });

  testWidgets('StrapIconButton: the body fires the primary action, the top '
      'band opens the flyout', (tester) async {
    var primary = 0;
    var variant = 0;
    await tester.pumpWidget(
      harness(
        StrapIconButton(
          buttonKey: 'strap-main',
          menuKey: 'strap-menu',
          icon: Icons.add,
          tooltip: 'Add',
          accent: true,
          onPressed: () => primary += 1,
          entriesBuilder: () => [
            PanelFlyoutItem(
              keyValue: 'strap-variant',
              label: 'Variant',
              onSelected: () => variant += 1,
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey<String>('strap-main')));
    await tester.pumpAndSettle();
    expect(primary, 1);
    expect(variant, 0);

    await tester.tap(find.byKey(const ValueKey<String>('strap-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('strap-variant')));
    await tester.pumpAndSettle();
    expect(primary, 1);
    expect(variant, 1);
  });

  testWidgets('StrapIconButton: the opener is its own target beside the '
      'button, and a tap there never runs the action', (tester) async {
    // 🚨T27 (유저 확정 2026-08-14): 「옛날처럼 +버튼 오른쪽에 펼치기아이콘으로
    // 버튼 했었잖아. 그거 그대로하자.」
    //
    // ⛔This used to assert the opposite geometry — an 8px band ON the
    // button's top edge — reasoning that a band costs no WIDTH so the price
    // should be paid in height instead. The price it actually charged was
    // that nobody could find it, and since the `＋` makes only an animation
    // layer, every other KIND was unreachable for a first-time user.
    //
    // What still has to hold is the part that was never about geometry: the
    // two targets do not overlap, so a tap aimed at the variants cannot run
    // the ADD.
    var primary = 0;
    await tester.pumpWidget(
      harness(
        StrapIconButton(
          buttonKey: 'strap-main',
          menuKey: 'strap-menu',
          icon: Icons.add,
          tooltip: 'Add',
          onPressed: () => primary += 1,
          entriesBuilder: () => [
            const PanelFlyoutItem(keyValue: 'strap-variant', label: 'Variant'),
          ],
        ),
      ),
    );

    final body = tester.getRect(
      find.byKey(const ValueKey<String>('strap-main')),
    );
    final opener = tester.getRect(
      find.byKey(const ValueKey<String>('strap-menu')),
    );
    expect(
      opener.left,
      greaterThanOrEqualTo(body.right - 1),
      reason: 'beside it, on the right',
    );
    expect(
      opener.width,
      lessThan(body.width),
      reason: 'a second door onto that button, not a second button',
    );

    // Aimed at the opener's far side from the body — the corner a stray tap
    // would be most likely to miss into — and it still opens the menu.
    await tester.tapAt(Offset(opener.right - 1, opener.center.dy));
    await tester.pumpAndSettle();
    expect(primary, 0);
    expect(
      find.byKey(const ValueKey<String>('strap-variant')),
      findsOneWidget,
    );
  });

  testWidgets('StrapIconButton fits inside the pill — the band comes out of '
      'the body, not out of thin air', (tester) async {
    // The bug this pins: the first version pushed the body BELOW the band's
    // 8px and aligned it in what was left — 24px of button in a 20px box.
    // A `Stack` neither clips nor complains, so it shipped as a silent 4px
    // spill. The pill is exactly the command bar's content height, so there
    // is no margin above to borrow.
    await tester.pumpWidget(
      harness(
        CommandPill(
          head: PillNameCell(
            keyValue: 'pill-head',
            label: '레이어',
            entriesBuilder: () => const [],
          ),
          children: [
            const PillDivider(),
            StrapIconButton(
              buttonKey: 'strap-main',
              menuKey: 'strap-menu',
              icon: Icons.add,
              tooltip: 'Add',
              onPressed: () {},
              entriesBuilder: () => const [],
            ),
          ],
        ),
      ),
    );

    final pill = tester.getRect(find.byType(CommandPill));
    final body = tester.getRect(find.byKey(const ValueKey<String>('strap-main')));
    final band = tester.getRect(find.byKey(const ValueKey<String>('strap-menu')));

    expect(pill.height, CommandPill.height);
    expect(body.top, greaterThanOrEqualTo(pill.top - 0.01));
    expect(body.bottom, lessThanOrEqualTo(pill.bottom + 0.01));
    // The band lies over the body's top edge rather than beside it — that is
    // the whole point of moving the menu off the horizontal axis.
    expect(band.top, moreOrLessEquals(pill.top, epsilon: 0.01));
    expect(band.bottom, greaterThan(body.top));
  });

  testWidgets('a dead button\'s caret is shut, to a press and to a key — and '
      'opens where it may open alone', (tester) async {
    for (final alone in [false, true]) {
      await tester.pumpWidget(
        harness(
          StrapIconButton(
            buttonKey: 'strap-main',
            menuKey: 'strap-menu',
            opensAlone: alone,
            icon: Icons.add,
            tooltip: 'Add',
            onPressed: null,
            entriesBuilder: () => [
              const PanelFlyoutItem(
                keyValue: 'strap-variant',
                label: 'Variant',
              ),
            ],
          ),
        ),
      );
      final opened = find.byKey(const ValueKey<String>('strap-variant'));
      final shown = alone ? findsOneWidget : findsNothing;

      await tester.tap(find.byKey(const ValueKey<String>('strap-menu')));
      await tester.pumpAndSettle();
      expect(opened, shown, reason: 'a press, alone: $alone');
      if (alone) {
        await tester.tapAt(const Offset(1, 1));
        await tester.pumpAndSettle();
        expect(opened, findsNothing);
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(opened, shown, reason: 'a key, alone: $alone');
    }
  });

  testWidgets('StrapIconButton without entries wears no band at all', (
    tester,
  ) async {
    // 「띠가 있으면 고를 게 있다」 — the frame pill's `＋` makes one thing in
    // the place you are standing, so its absence is the signal.
    await tester.pumpWidget(
      harness(
        StrapIconButton(
          buttonKey: 'strap-main',
          icon: Icons.add,
          tooltip: 'Add',
          onPressed: () {},
        ),
      ),
    );
    expect(find.byKey(const ValueKey<String>('strap-menu')), findsNothing);
  });

  testWidgets('CommandPill: the name cell is the noun and opens its menu', (
    tester,
  ) async {
    await tester.pumpWidget(
      harness(
        CommandPill(
          head: PillNameCell(
            keyValue: 'pill-head',
            label: '레이어',
            entriesBuilder: () => [
              const PanelFlyoutItem(keyValue: 'pill-entry', label: 'Rename'),
            ],
          ),
          children: const [PillDivider()],
        ),
      ),
    );

    expect(find.text('레이어'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey<String>('pill-head')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('pill-entry')), findsOneWidget);
  });

  // F-391: a list edited while open is as tall as the rows it opens with —
  // which is all the list asks of its height: whether to open upward.
  testWidgets('a list taller than the room under its button opens above it '
      '— a live list counted by its rows', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final rows = ValueNotifier<int>(10);
    addTearDown(rows.dispose);
    const button = ValueKey<String>('flyout-under-test');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 20,
                // Room under it for a few rows, not for ten.
                bottom: 150,
                child: PanelFlyoutButton(
                  key: button,
                  label: 'Test',
                  entriesBuilder: () => [
                    PanelFlyoutLiveRows(
                      keyValue: 'flyout-live',
                      listenable: rows,
                      rows: () => [
                        for (var row = 0; row < rows.value; row += 1)
                          PanelFlyoutItem(
                            keyValue: 'flyout-live-$row',
                            label: 'Row $row',
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();

    expect(
      tester
          .getRect(find.byKey(const ValueKey<String>('flyout-live-9')))
          .bottom,
      lessThanOrEqualTo(tester.getRect(find.byKey(button)).top),
    );
  });
}
