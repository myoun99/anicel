// THERE ARE TWO KINDS OF VALUE BAR, AND THE VARIANT DECIDES WHICH.
//
// 유저 2026-09-09: 「슬라이더는 2개로 두자. 스텝퍼 적용 미적용 규칙. **초소형
// 변형은 기본적으로 빼도록**」 — after measuring that putting the +/− pair on
// literally every bar shortened twelve tests' worth of tracks, the timeline's
// inline slots included.
//
// ⛔The rule lives in the widget, not at the call sites: a per-site flag is
// how two kinds stop being two kinds.
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/app_theme.dart' show AppColors;
import 'package:anicel/src/ui/widgets/field_slider.dart';

import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/number_pad_keyboard.dart';

void main() {
  Future<void> pump(WidgetTester tester, Widget slider) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(child: SizedBox(width: 200, child: slider)),
      ),
    ),
  );

  final up = find.byKey(const ValueKey<String>('field-slider-step-up'));
  final down = find.byKey(const ValueKey<String>('field-slider-step-down'));
  // 🗣️tool-settings-panel-tidy (유저 2026-10-10): 막대에도 연필을
  // 「달도록」 — the pencil is the pair's companion, by the same rule.
  final pencil = find.byKey(const ValueKey<String>('field-slider-type'));

  testWidgets('a LABELLED bar carries the pair', (tester) async {
    await pump(
      tester,
      FieldSlider(
        value: 0.5,
        min: 0,
        max: 1,
        divisions: 100,
        displayScale: 100,
        label: 'Size',
        unit: '%',
        onChanged: (_) {},
      ),
    );
    expect(up, findsOneWidget);
    expect(down, findsOneWidget);
    expect(pencil, findsOneWidget);
  });

  testWidgets('the MICRO variant does not — that is the whole rule', (
    tester,
  ) async {
    await pump(
      tester,
      FieldSlider(
        value: 0.5,
        min: 0,
        max: 1,
        divisions: 100,
        displayScale: 100,
        unit: '%',
        onChanged: (_) {},
      ),
    );
    expect(up, findsNothing);
    expect(down, findsNothing);
    expect(pencil, findsNothing);
  });

  testWidgets('🗣️a bar of few values wears none and ends where the others do '
      '— counted by what a drag lands on, whatever it steps by', (
    tester,
  ) async {
    // 🗣️a-bar-of-ten-steps-wears-no-buttons (유저 2026-12-20): 「수가
    // 많아봐야 10정도까진데, 그정도면 드래그로 세부조절하기 쉬우니까 한걸음
    // 올리기 내리기랑 연필버튼 필요없어보임. 앞으로의 기준」.
    FieldSlider bar({
      double min = 0,
      required double max,
      int? divisions,
      double displayScale = 1,
      List<double>? stops,
      bool enabled = true,
    }) => FieldSlider(
      value: min,
      min: min,
      max: max,
      divisions: divisions,
      displayScale: displayScale,
      stops: stops,
      label: 'Gap',
      onChanged: enabled ? (_) {} : null,
    );
    Future<({int hands, double track})> worn(FieldSlider bar) async {
      await pump(tester, bar);
      return (
        hands: [up, down, pencil].where((hand) => hand.evaluate().isNotEmpty)
            .length,
        track: tester.getSize(find.byType(FieldSliderTrack)).width,
      );
    }

    final many = await worn(bar(max: 100, divisions: 100));
    expect(many.hands, 3);
    for (final (few, said) in [
      (bar(max: 4, divisions: 4), 'five notches'),
      (bar(max: 4, divisions: 4, enabled: false), 'and none while it is dead'),
      (bar(min: 1, max: 12, divisions: 11), 'a sheet\'s twelve columns'),
      (bar(min: 2, max: 16, divisions: 7), 'a mirror\'s lines, by twos'),
      (bar(max: 1), 'the eleven tenths it writes, notches or none'),
    ]) {
      expect(await worn(few), (hands: 0, track: many.track), reason: said);
    }
    for (final (wearing, said) in [
      (bar(min: 2, max: 16, divisions: 14), 'a guide\'s fifteen lines'),
      (bar(max: 1, displayScale: 100), 'it writes tenths of a per cent'),
      (bar(max: 100, stops: [0, 50, 100]), 'three stops, a drag between them'),
    ]) {
      expect(await worn(wearing), many, reason: said);
    }
  });

  testWidgets('a bar of few values asks as much room as one of many that '
      'says the same', (tester) async {
    late BuildContext context;
    await pump(
      tester,
      Builder(
        builder: (built) {
          context = built;
          return const SizedBox.shrink();
        },
      ),
    );
    double narrowest(int divisions) => FieldSlider(
      value: 0,
      min: 0,
      max: 8,
      divisions: divisions,
      label: 'Gap',
      valueTextBuilder: (_, _) => 'off',
      onChanged: (_) {},
    ).narrowestIn(context);

    expect(narrowest(8), narrowest(800));
  });

  testWidgets('a bar of few values is set by the drag and stepped by the '
      'wheel as it was', (tester) async {
    var value = 4.0;
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => FieldSlider(
          value: value,
          min: 0,
          max: 8,
          divisions: 8,
          label: 'Gap',
          onChanged: (next) => setState(() => value = next),
        ),
      ),
    );
    final track = tester.getRect(find.byType(FieldSliderTrack));
    await tester.tapAt(Offset(track.right - 2, track.center.dy));
    await tester.pump();
    expect(value, 8);
    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(pointer.hover(track.center));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 20)));
    await tester.pump();
    expect(value, 7, reason: 'one notch of the wheel, one value');
  });

  /// A bar stood 20 thick in a 200-tall slot — the canvas's brush pill's
  /// (I-34): its number alone, so [label] names it to a screen reader only.
  Future<void> pumpStood(WidgetTester tester, {String? label}) =>
      tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 20,
                height: 200,
                child: FieldSlider(
                  value: 0.5,
                  min: 0,
                  max: 1,
                  divisions: 100,
                  displayScale: 100,
                  label: label,
                  unit: '%',
                  height: 20,
                  axis: Axis.vertical,
                  nameInside: false,
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        ),
      );

  testWidgets('a STOOD-UP bar carries them too, under it and turned with it '
      '— − then +, then the pencil; its micro variant stays bare', (
    tester,
  ) async {
    // ↩️It did not (pinned 2026-10-08): the only stood bar was the x-sheet's
    // turned rail, whose row has no room across. The canvas's brush pill
    // (I-34, drawn and taken 2026-10-18) stands the brush's bars up with
    // their hands under them; the rail's bar is the micro variant, and the
    // variant is what keeps it bare.
    await pumpStood(tester, label: 'Size');
    expect(find.text('50%'), findsOneWidget, reason: '⛔LIVENESS');
    expect(find.text('Size'), findsNothing, reason: 'the number alone');
    final bar = tester.getRect(find.byType(FieldSlider));
    final minus = tester.getRect(down);
    final plus = tester.getRect(up);
    final pen = tester.getRect(pencil);
    expect(minus.right, plus.left, reason: '− then +, side by side');
    expect((minus.left, plus.right), (bar.left, bar.right));
    expect((minus.width, plus.width), (10.0, 10.0));
    expect(pen.top, greaterThan(plus.bottom));
    expect(
      (pen.left, pen.right, pen.bottom),
      (bar.left, bar.right, bar.bottom),
    );
    // The number at the foot of its track, where a lying bar writes it at
    // its right end.
    expect(
      tester.getRect(find.text('50%')).center.dy,
      greaterThan((bar.top + minus.top) / 2),
    );

    await pumpStood(tester);
    expect(find.text('50%'), findsOneWidget, reason: '⛔LIVENESS');
    expect(up, findsNothing);
    expect(down, findsNothing);
    expect(pencil, findsNothing);
  });

  testWidgets('a stood bar\'s pencil opens the number pad as a lying bar\'s '
      'does', (tester) async {
    // ↩️It was typed in turned, as it writes — its field in the bar; the
    // field is the pad's top now (I-134), which lies as any window does.
    await pumpStood(tester, label: 'Size');
    await tester.tap(pencil);
    await tester.pump();
    expect(theNumberPadsNumber, findsOneWidget);
  });

  testWidgets('a stood bar\'s ± stand inside their cells (유저 2026-10-18: '
      '「더 작게해도되니까 안에 들어가도록하자」)', (tester) async {
    await pumpStood(tester, label: 'Size');
    for (final cell in [down, up]) {
      final glyph = tester.glyphRectOf(cell);
      final room = tester.getRect(cell);
      expect(glyph.width, lessThan(room.width));
      expect(room.contains(glyph.topLeft), isTrue);
      expect(
        room.contains(glyph.bottomRight - const Offset(0.01, 0.01)),
        isTrue,
      );
    }
  });

  testWidgets('a name a bar does not write takes no room in it', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (built) {
            context = built;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    double narrowest(String label) => FieldSlider(
      value: 0.5,
      min: 0,
      max: 1,
      label: label,
      unit: '%',
      height: 20,
      axis: Axis.vertical,
      nameInside: false,
      onChanged: (_) {},
    ).narrowestIn(context);

    expect(narrowest('A much longer name than the number'), narrowest('S'));
  });

  testWidgets('a DISABLED bar keeps the slot — the row must not resize when '
      'the control comes alive', (tester) async {
    Future<double> widthWith(bool enabled) async {
      await pump(
        tester,
        FieldSlider(
          value: 0.5,
          min: 0,
          max: 1,
          divisions: 100,
          displayScale: 100,
          label: 'Size',
          unit: '%',
          onChanged: enabled ? (_) {} : null,
        ),
      );
      return tester.getSize(find.byType(FieldSlider)).width;
    }

    expect(up, findsNothing, reason: 'nothing pumped yet');
    expect(await widthWith(false), await widthWith(true));
    expect(up, findsOneWidget);
  });

  testWidgets('🚨ONE NOTCH IS ONE WHEEL NOTCH (유저 확정)', (tester) async {
    // The buttons call the slider's own step, so there is no second
    // definition of "a step" to drift from the wheel's.
    var value = 0.5;
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => FieldSlider(
          value: value,
          min: 0,
          max: 1,
          divisions: 100,
          label: 'Size',
          unit: '%',
          displayScale: 100,
          onChanged: (next) => setState(() => value = next),
        ),
      ),
    );
    await tester.tap(up);
    await tester.pump();
    expect(value, closeTo(0.51, 1e-9), reason: 'one division up');
    await tester.tap(down);
    await tester.pump();
    await tester.tap(down);
    await tester.pump();
    expect(value, closeTo(0.49, 1e-9), reason: 'and back down, twice');
  });

  // 🗣️F-748 (유저 2026-12-23): 「연타하면 … 씹히거나 느리게 반응」. ↩️Each
  // press counted from the value the bar was built with, so those that
  // landed before the frame did were one.
  testWidgets('presses and notches inside one frame each step on from the '
      'one before, each a whole edit', (tester) async {
    var value = 0.5;
    final ends = <double>[];
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => FieldSlider(
          value: value,
          min: 0,
          max: 1,
          divisions: 100,
          label: 'Size',
          unit: '%',
          displayScale: 100,
          onChanged: (next) => setState(() => value = next),
          onChangeEnd: ends.add,
        ),
      ),
    );
    await tester.tap(up);
    await tester.tap(up);
    await tester.tap(up);
    await tester.tap(down);
    expect(ends, [0.51, 0.52, 0.53, 0.52]);
    await tester.pump();
    expect(find.text('52%'), findsOneWidget);

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(find.byType(FieldSlider))),
    );
    ends.clear();
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -20)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -20)));
    expect(ends, [0.53, 0.54]);
  });

  testWidgets('a frame later the bar counts from its host again, whatever '
      'the host made of the step', (tester) async {
    final heard = <double>[];
    await pump(
      tester,
      FieldSlider(
        value: 0.5,
        min: 0,
        max: 1,
        divisions: 100,
        label: 'Size',
        unit: '%',
        displayScale: 100,
        // It keeps its own value and builds nothing for the step.
        onChanged: heard.add,
      ),
    );
    await tester.tap(up);
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();
    await tester.tap(up);
    expect(heard, [0.51, 0.51]);
  });

  testWidgets('🚨a bar with STOPS steps to the next stop either way, from '
      'wherever it stands — the wheel the same (F-325)', (tester) async {
    // 유저 2026-10-09: 「브러시 사이즈의 + -버튼인 한걸음 조정 버튼, 툴 사이즈
    // 패널의 프리셋을 그대로 따름」.
    var value = 3.3;
    final ends = <double>[];
    late StateSetter hold;
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          hold = setState;
          return FieldSlider(
            value: value,
            min: 1,
            max: 20,
            stops: const [1, 2, 5, 10, 20],
            scale: FieldSliderScale.exponential,
            label: 'Size',
            unit: ' px',
            onChanged: (next) => setState(() => value = next),
            onChangeEnd: ends.add,
          );
        },
      ),
    );
    Future<void> press(Finder button) async {
      await tester.tap(button);
      await tester.pump();
    }

    await press(up);
    expect(value, 5, reason: 'between two stops, up is the one above');
    await press(up);
    expect(value, 10, reason: 'on a stop, up is the next');
    await press(down);
    await press(down);
    expect(value, 2);
    await press(down);
    await press(down);
    expect(value, 1, reason: 'and below the first there is nothing to step to');
    expect(
      ends,
      [5, 10, 5, 2, 1],
      reason: 'each step a complete edit, as along the track — and the step '
          'to nowhere tells nothing',
    );

    // A value set off a stop, where the bar writes it as the stop, stands
    // on it: the press must show. (↩️A drag left such values too, until
    // the bar held what it hands over — F-488.)
    hold(() => value = 10.03);
    await tester.pump();
    expect(find.text('10.0 px'), findsOneWidget, reason: '⛔LIVENESS');
    await press(down);
    expect(value, 5, reason: 'the stop it reads as is not the next one');
    hold(() => value = 9.96);
    await tester.pump();
    await press(up);
    expect(value, 20, reason: 'nor from under it');

    final pointer = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      pointer.hover(tester.getCenter(find.byType(FieldSlider))),
    );
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 20)));
    await tester.pump();
    expect(value, 10, reason: 'one wheel notch is the − — the same step');
  });

  testWidgets('a bar whose stops are somebody\'s says whose, under each of '
      'its ±\'s own words — and a bar that steps its own notch says its own '
      'words alone', (tester) async {
    for (final (stops, follow) in const [
      ([2.0, 5.0], 'Follows the rack.'),
      (null, null),
    ]) {
      await pump(
        tester,
        FieldSlider(
          value: 5,
          min: 1,
          max: 20,
          label: 'Size',
          stops: stops,
          stopsFollow: follow,
          onChanged: (_) {},
        ),
      );
      final words = AppText.strings;
      for (final (cell, own) in [(up, words.stepUp), (down, words.stepDown)]) {
        expect(
          tester.appIconButton(cell).tooltip,
          follow == null ? own : '$own\n$follow',
        );
      }
    }
  });

  testWidgets('a stop past the bar\'s range lands on its end, as a step '
      'along the track does — the rack\'s 0.7 is under the brush\'s floor', (
    tester,
  ) async {
    final changes = <double>[];
    Future<void> stepFrom(double value, Finder button) async {
      await pump(
        tester,
        FieldSlider(
          value: value,
          min: 1,
          max: 20,
          stops: const [0.7, 1, 30],
          scale: FieldSliderScale.exponential,
          label: 'Size',
          unit: ' px',
          onChanged: changes.add,
        ),
      );
      await tester.tap(button);
      await tester.pump();
    }

    await stepFrom(1.5, down);
    await stepFrom(1, down);
    await stepFrom(15, up);
    expect(changes, [1, 1, 20]);
  });

  /// A bar a host keeps, telling each change and each end.
  Future<({List<double> changes, List<double> ends})> pumpKept(
    WidgetTester tester,
  ) async {
    final changes = <double>[];
    final ends = <double>[];
    var value = 0.5;
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => FieldSlider(
          value: value,
          min: 0,
          max: 1,
          divisions: 100,
          label: 'Size',
          unit: '%',
          displayScale: 100,
          onChanged: (next) => setState(() {
            value = next;
            changes.add(next);
          }),
          onChangeEnd: ends.add,
        ),
      ),
    );
    return (changes: changes, ends: ends);
  }

  final field = find.byKey(const ValueKey<String>('field-slider-type-input'));

  testWidgets('its PENCIL opens the number pad on the number alone, and the '
      'bar wears the typed frame while it is open', (tester) async {
    await pumpKept(tester);
    await tester.tap(pencil);
    await tester.pump();
    // 🗣️유저 2026-10-11: 「X같은 글자 없애고 전면텍스트박스로 … %나 도같은
    // 단위도 텍스트편집창에서 없도록」 — the pad's top holds the number alone.
    expect(tester.widget<Text>(theNumberPadsNumber).data, '50');
    expect(field, findsNothing, reason: 'no keyboard until it is pressed');
    final frame = tester
        .widget<FieldSliderTrack>(find.byType(FieldSliderTrack))
        .frame;
    expect((frame.shape as OutlinedBorder).side.color, AppColors.accent);

    await openThePadsKeyboard(tester);
    final typed = tester.widget<TextField>(field);
    expect(typed.controller!.text, '50');
    expect(
      typed.controller!.selection,
      const TextSelection(baseOffset: 0, extentOffset: 2),
    );
  });

  testWidgets('a typed number is held to the range and handed over as ONE '
      'complete edit, as a step is', (tester) async {
    final seen = await pumpKept(tester);
    await tester.tap(pencil);
    await tester.pump();
    await openThePadsKeyboard(tester);
    await tester.enterText(field, '150');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(seen.changes, [1.0], reason: 'held to the top of the range');
    expect(seen.ends, [1.0]);
    expect(field, findsNothing, reason: 'the bar stands again');

    await tester.tap(pencil);
    await tester.pump();
    await openThePadsKeyboard(tester);
    await tester.enterText(field, '25');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(seen.changes.last, closeTo(0.25, 1e-9));
    expect(seen.ends.length, 2);
  });

  testWidgets('an EXPONENTIAL bar typed below its range holds to its bottom '
      '— a negative is not its top', (tester) async {
    // A log scale has no place for a number under zero: unheld, it read as
    // the far end of the bar.
    final changes = <double>[];
    await pump(
      tester,
      FieldSlider(
        value: 1,
        min: 0.2,
        max: 4,
        scale: FieldSliderScale.exponential,
        label: 'Gamma',
        onChanged: changes.add,
      ),
    );
    await tester.tap(pencil);
    await tester.pump();
    await openThePadsKeyboard(tester);
    await tester.enterText(field, '-2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(changes, [0.2]);
  });

  testWidgets('Escape abandons the typing and changes nothing', (
    tester,
  ) async {
    final seen = await pumpKept(tester);
    await tester.tap(pencil);
    await tester.pump();
    await openThePadsKeyboard(tester);
    await tester.enterText(field, '80');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(field, findsNothing);
    expect(seen.changes, isEmpty);
    expect(seen.ends, isEmpty);
  });
}
