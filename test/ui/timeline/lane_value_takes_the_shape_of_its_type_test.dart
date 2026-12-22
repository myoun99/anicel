import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../helpers/boolean_dot_probe.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/mask_outline.dart';
import 'package:anicel/src/models/timeline_row_address.dart';
import 'package:anicel/src/ui/timeline/effect_lane_policy.dart';
import 'package:anicel/src/ui/timeline/property_lane_model.dart';
import 'package:anicel/src/ui/timeline/se_name_tag_lane_editing.dart'
    show parseArgbInput;
import 'package:anicel/src/ui/widgets/color_swatch_button.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart'
    show PanelFlyoutButton, PanelFlyoutChip, flyoutRowsOf;
import 'package:anicel/src/ui/timeline/se_name_tag_lane_policy.dart';
import 'package:anicel/src/ui/timeline/timeline_current_row.dart';
import 'package:anicel/src/ui/timeline/timeline_grid_metrics.dart';
import 'package:anicel/src/ui/timeline/timeline_lane_rows.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:anicel/src/ui/widgets/icon_button_box.dart' show FaceGround;

/// **F-22 — a flag is a button, not a word you type.**
///
/// 유저 2026-08-24: 「fx의 멤버 편집, **타입에 따라 확실하게 나누기. 지금 싹 다
/// 텍스트임.** … **Bold같은 불리언 타입은 그냥 누르면 전환되는 버튼**이도록」
///
/// The KIND lives on the LANE, because only the provider knows that
/// `name-tag:bold` is a flag — a switch on lane ids inside the row widget
/// would be a second place to keep that.
void main() {
  test('the flags say they are flags, and nothing else does', () {
    expect(
      seNameTagLaneValueKind(seNameTagBoldLaneId),
      PropertyLaneValueKind.boolean,
    );
    expect(
      seNameTagLaneValueKind(seNameTagShowLineLaneId),
      PropertyLaneValueKind.boolean,
    );
    for (final laneId in [seNameTagSizeLaneId, seNameTagTrackingLaneId]) {
      expect(
        seNameTagLaneValueKind(laneId),
        PropertyLaneValueKind.number,
        reason: laneId,
      );
    }
  });

  test(
    '🚨the three inks say they are colours, and only the box may be none',
    () {
      // 유저 2026-08-26: 「아직도 멤버의 색부분이 텍스트편집임. **색버튼으로**」.
      //
      // ⚠️They were numbers on purpose for a round, and the reason was real: a
      // colour circle cannot say `none`, which the box colour IS when the
      // アフレコ box is off. `Q-f22-none` put that to the user and the answer
      // was 1번 — the shared picker grows a 「없음」 row instead.
      for (final laneId in [
        seNameTagNameInkLaneId,
        seNameTagBoxColorLaneId,
        seNameTagLineInkLaneId,
      ]) {
        expect(
          seNameTagLaneValueKind(laneId),
          PropertyLaneValueKind.color,
          reason: laneId,
        );
      }
      expect(
        seNameTagLaneColorCanBeNone(seNameTagBoxColorLaneId),
        isTrue,
        reason: 'the box behind the name is the one that can be turned off',
      );
      for (final laneId in [seNameTagNameInkLaneId, seNameTagLineInkLaneId]) {
        expect(
          seNameTagLaneColorCanBeNone(laneId),
          isFalse,
          reason: '$laneId — ink with no colour would be invisible text',
        );
      }
    },
  );

  test('🚨a colour prints in the form its own parser reads back', () {
    // ⛔ONE SPELLING. The label a row prints and the text a swatch commits
    // go through the same function, so a round trip is the identity —
    // which is the whole reason the swatch can replace a text box at all.
    for (final argb in [0xFF123456, 0xFF000000, 0xFFFFFFFF]) {
      expect(parseArgbInput(formatLaneColorValue(argb)), argb);
    }
    expect(formatLaneColorValue(null), 'none');
    expect(
      parseArgbInput('none'),
      isNull,
      reason: 'and 「없음」 survives the trip as the absence it is',
    );
  });

  testWidgets('a flag lane draws a toggle, and one tap flips it', (
    tester,
  ) async {
    final commits = <({String laneId, String input})>[];
    final layer = Layer(
      id: const LayerId('nt-se'),
      name: 'SE',
      kind: LayerKind.se,
      frames: const [],
    );
    const lane = PropertyLaneRow(
      laneId: seNameTagBoldLaneId,
      label: 'Bold',
      keyMarks: {},
      valueKind: PropertyLaneValueKind.boolean,
      valueLabel: _off,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 40,
            child: TimelineLaneControlsRow(
              layer: layer,
              lane: lane,
              metrics: TimelineGridMetrics.defaults,
              laneEdit: PropertyLaneEditCallbacks(
                onToggleKeyAt: (_, _, _) {},
                onSetValue: (_, row, _, input) =>
                    commits.add((laneId: row.laneId, input: input)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final toggle = find.byKey(
      const ValueKey<String>('timeline-lane-toggle-nt-se-name-tag:bold'),
    );
    expect(
      toggle,
      findsOneWidget,
      reason: 'the value cell IS the control for a flag',
    );
    expect(
      find.byKey(
        const ValueKey<String>('timeline-lane-value-nt-se-name-tag:bold'),
      ),
      findsNothing,
      reason: 'and it is not ALSO the text readout — one cell, one control',
    );
    expect(
      tester.booleanDotIn(toggle).value,
      isFalse,
      reason:
          'drawn as the app\'s one boolean, reading the lane — 유저 named '
          'this very cell (guide-sym ⑥⑧: 「네임태그fx의 bold랑 쇼 '
          '다이얼로그」)',
    );

    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(
      commits,
      [(laneId: seNameTagBoldLaneId, input: 'on')],
      reason:
          'off flips to on, in the one word the parser already takes — '
          'nobody has to type it',
    );
  });

  testWidgets('fx-masks-and-mattes — a command lane is its button: pressed '
      'it asks, and its word wears the accent while what it asked for is '
      'waited on; a readout is words alone', (tester) async {
    final mask = LayerEffect(
      id: const EffectId('mask'),
      kind: EffectKind.mask,
      drawn: MaskShape.polygon,
    );
    final layer = Layer(
      id: const LayerId('a'),
      name: 'A',
      frames: const [],
      effects: [mask],
    );
    final waits = ValueNotifier<bool>(false);
    addTearDown(waits.dispose);
    final pressed = <(LayerId, String)>[];
    final typed = <String>[];

    Future<void> pumpLane(String id) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 40,
              child: TimelineLaneControlsRow(
                layer: layer,
                lane: effectPropertyLanes(
                  [mask],
                  isExpanded: (_) => true,
                ).singleWhere((lane) => lane.laneId == effectLaneId(mask.id, id)),
                metrics: TimelineGridMetrics.defaults,
                laneEdit: PropertyLaneEditCallbacks(
                  onToggleKeyAt: (_, _, _) {},
                  onSetValue: (_, _, _, input) => typed.add(input),
                  command: (
                    changes: waits,
                    isOn: (_, _) => waits.value,
                    toggle: (layer, lane) {
                      pressed.add((layer.id, lane.laneId));
                      waits.value = !waits.value;
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pumpLane(maskDrawId);
    final button = find.byKey(
      ValueKey<String>('timeline-lane-command-a-${effectLaneId(mask.id, maskDrawId)}'),
    );
    Color? word() => tester
        .widget<PanelFlyoutChip>(
          find.descendant(of: button, matching: find.byType(PanelFlyoutChip)),
        )
        .labelColor;
    expect(word(), isNull);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(pressed, [(layer.id, effectLaneId(mask.id, maskDrawId))]);
    expect(word(), AppColors.accent);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(word(), isNull, reason: 'pressed again, it lets go');

    await pumpLane(maskPathId);
    expect(find.byType(PanelFlyoutChip), findsNothing);
    final readout = find.byKey(
      ValueKey<String>(
        'timeline-lane-value-a-${effectLaneId(mask.id, maskPathId)}',
      ),
    );
    expect(readout, findsOneWidget);
    await tester.tap(readout, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsNothing);
    expect((pressed.length, typed.length), (2, 0));
  });

  testWidgets('🚨a colour lane draws the shared swatch, and 「없음」 is '
      'reachable only where absence is a value', (tester) async {
    // The half the user could see: the cell used to be a text box holding
    // `#202020`, so choosing a colour meant typing six hex digits.
    final commits = <({String laneId, String input})>[];
    final layer = Layer(
      id: const LayerId('nt-se'),
      name: 'SE',
      kind: LayerKind.se,
      frames: const [],
    );

    Future<void> pumpLane(PropertyLaneRow lane) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 600,
              height: 40,
              child: TimelineLaneControlsRow(
                layer: layer,
                lane: lane,
                metrics: TimelineGridMetrics.defaults,
                laneEdit: PropertyLaneEditCallbacks(
                  onToggleKeyAt: (_, _, _) {},
                  onSetValue: (_, row, _, input) =>
                      commits.add((laneId: row.laneId, input: input)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    const boxLane = PropertyLaneRow(
      laneId: seNameTagBoxColorLaneId,
      label: 'Box Colour',
      keyMarks: {},
      valueKind: PropertyLaneValueKind.color,
      colorCanBeNone: true,
      valueLabel: _boxColor,
    );
    await pumpLane(boxLane);

    final swatch = find.byType(ColorSwatchButton);
    expect(
      swatch,
      findsOneWidget,
      reason: 'the value cell IS the swatch — 유저 「색버튼으로」',
    );
    expect(
      tester.widget<ColorSwatchButton>(swatch).color,
      0xFF202020,
      reason: 'and it wears the colour the lane is actually on',
    );
    expect(
      find.byKey(
        const ValueKey<String>('timeline-lane-value-nt-se-name-tag:box-color'),
      ),
      findsNothing,
      reason: 'not ALSO the text readout — one cell, one control',
    );
    expect(
      tester.widget<ColorSwatchButton>(swatch).onNone,
      isNotNull,
      reason:
          '`Q-f22-none` 답 1번 — the box can be turned off, and this is '
          'the only way back to that now the text cell is gone',
    );

    // ⛔THE OTHER TWO MUST NOT OFFER IT. Ink with no colour is invisible
    // text, and a picker that offers 「없음」 everywhere is how a state
    // nobody asked for gets typed into a file.
    const inkLane = PropertyLaneRow(
      laneId: seNameTagNameInkLaneId,
      label: 'Name Ink',
      keyMarks: {},
      valueKind: PropertyLaneValueKind.color,
      valueLabel: _boxColor,
    );
    await pumpLane(inkLane);
    expect(
      tester.widget<ColorSwatchButton>(find.byType(ColorSwatchButton)).onNone,
      isNull,
    );
    expect(commits, isEmpty, reason: 'drawing a swatch commits nothing');
  });

  testWidgets('🚨a menu lane draws the shared list, and a pick keys its word '
      '(I-132-Q6 「값이 메뉴」)', (tester) async {
    final commits = <({String laneId, String input})>[];
    final layer = Layer(
      id: const LayerId('cel'),
      name: 'A',
      kind: LayerKind.animation,
      frames: const [],
    );
    const lane = PropertyLaneRow(
      laneId: 'fx:k:keyOperation',
      label: 'Key Operation',
      keyMarks: {},
      valueKind: PropertyLaneValueKind.choice,
      choices: ['Key Colors', 'Keep Colors'],
      valueLabel: _keyColors,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 40,
            child: TimelineLaneControlsRow(
              layer: layer,
              lane: lane,
              metrics: TimelineGridMetrics.defaults,
              laneEdit: PropertyLaneEditCallbacks(
                onToggleKeyAt: (_, _, _) {},
                onSetValue: (_, row, _, input) =>
                    commits.add((laneId: row.laneId, input: input)),
              ),
              // Stood on, so its plate is the wash you see the panel through.
              currentRowHooks: TimelineCurrentRowHooks(
                currentRow: ValueNotifier(
                  const LaneRowAddress(LayerId('cel'), 'fx:k:keyOperation'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final button = find.byKey(
      const ValueKey<String>('timeline-lane-choice-cel-fx:k:keyOperation'),
    );
    expect(button, findsOneWidget, reason: 'the value cell IS the list');
    expect(tester.widget<PanelFlyoutButton>(button).label, 'Key Colors');
    expect(
      find.byKey(
        const ValueKey<String>('timeline-lane-value-cel-fx:k:keyOperation'),
      ),
      findsNothing,
      reason: 'not ALSO a number box — one cell, one control',
    );
    // 🗣️a-live-dock-frame-costs-a-whole-draw-Q12: the list stands on the
    // lane's plate over the panel, and fills its inside with that.
    final plate =
        (tester
                    .widget<Container>(
                      find.byKey(
                        const ValueKey<String>(
                          'timeline-lane-label-cel-fx:k:keyOperation',
                        ),
                      ),
                    )
                    .decoration!
                as BoxDecoration)
            .color!;
    expect(plate.a, lessThan(1), reason: 'a plate the panel shows through');
    expect(
      FaceGround.of(tester.element(button)),
      isSameColorAs(Color.alphaBlend(plate, AppColors.surface)),
    );

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const ValueKey<String>('timeline-lane-choice-cel-fx:k:keyOperation-1'),
      ),
    );
    await tester.pumpAndSettle();
    expect(commits, [(laneId: 'fx:k:keyOperation', input: 'Keep Colors')]);
  });

  testWidgets('a row\'s menu holds and writes the row, not its name — two '
      'rows may share one (I-132-Q16 a)', (tester) async {
    final commits = <String>[];
    final layer = Layer(
      id: const LayerId('cel'),
      name: 'A',
      kind: LayerKind.animation,
      frames: const [],
    );
    const lane = PropertyLaneRow(
      laneId: 'fx:lens:blurMapLayer',
      label: 'Blur Map Layer',
      keyMarks: {},
      valueKind: PropertyLaneValueKind.choice,
      choices: ['None', 'Same', 'Same'],
      choiceValues: ['', 'a', 'b'],
      choiceHeld: 'b',
      valueLabel: _same,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 40,
            child: TimelineLaneControlsRow(
              layer: layer,
              lane: lane,
              metrics: TimelineGridMetrics.defaults,
              laneEdit: PropertyLaneEditCallbacks(
                onToggleKeyAt: (_, _, _) {},
                onSetValue: (_, _, _, input) => commits.add(input),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final button = find.byKey(
      const ValueKey<String>('timeline-lane-choice-cel-fx:lens:blurMapLayer'),
    );
    final entries = tester.widget<PanelFlyoutButton>(button).entriesBuilder();
    expect(
      [for (final row in flyoutRowsOf(entries)) row.selected],
      [false, false, true],
      reason: 'the second of the two of one name is the one held',
    );

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(
        const ValueKey<String>(
          'timeline-lane-choice-cel-fx:lens:blurMapLayer-1',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(commits, ['a']);
  });
}

String _same(int frameIndex) => 'Same';

String _keyColors(int frameIndex) => 'Key Colors';

String _off(int frameIndex) => 'off';

String _boxColor(int frameIndex) => '#202020';
