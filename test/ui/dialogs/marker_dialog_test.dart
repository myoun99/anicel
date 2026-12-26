import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/ruler_marker.dart';
import 'package:anicel/src/ui/dialogs/marker_dialog.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/theme/ruler_marker_palette.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';
import 'package:anicel/src/ui/widgets/swatch_dot.dart';

import '../../helpers/number_pad_keyboard.dart';
import '../../helpers/text_finders.dart';

/// 🗣️I-169 — a ruler marker's window. What was told of it and taken
/// (2026-11-13): a one-line text, six colours, a length in frames, and
/// 삭제 / 취소 / 확인 — Enter is 확인, as in an SE block's window (F-584).
/// And of the length (I-169-Q4): 「구간 정하는건 마커 편집창에서만
/// 하도록하고」.
///
/// 🗣️I-202 (유저 2026-12-08) — a block marker's is the same window: 「마커
/// 편집창 열리게. 마커 이름이랑 색만 있도록 … 이는 룰러마커에도 동일 … 통일」.
void main() {
  const text = ValueKey<String>('ruler-marker-text-field');
  const length = 'ruler-marker-length-field';
  const ok = ValueKey<String>('instance-edit-ok-button');
  const cancel = ValueKey<String>('instance-edit-cancel-button');
  const delete = ValueKey<String>('instance-edit-delete-button');

  /// Opens the window on [note] — running [length] frames, where it runs
  /// any — through a real route, and says what it popped: `(true, result)`
  /// once it has closed.
  Future<(bool, MarkerDialogResult?) Function()> open(
    WidgetTester tester,
    MarkerNote note, {
    int? length = 1,
    bool editing = false,
    String keyPrefix = 'ruler-marker',
  }) async {
    var closed = false;
    MarkerDialogResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () async {
                result = await showDialog<MarkerDialogResult>(
                  context: context,
                  builder: (_) => MarkerDialog(
                    keyPrefix: keyPrefix,
                    note: note,
                    length: length,
                    editing: editing,
                  ),
                );
                closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return () => (closed, result);
  }

  /// The colours' strip — the length's field holds a strip of its own (the
  /// way a count is typed).
  PillStrip colours(WidgetTester tester, {String prefix = 'ruler-marker'}) =>
      tester.widget<PillStrip>(
        find.ancestor(
          of: find.byKey(ValueKey<String>('$prefix-color-yellow')),
          matching: find.byType(PillStrip),
        ),
      );

  PillItem pill(WidgetTester tester, RulerMarkerColor color) =>
      colours(tester).items.singleWhere(
        (item) => item.keyValue == 'ruler-marker-color-${color.name}',
      );

  String shown(WidgetTester tester, String key) => tester
      .widget<Text>(
        find.descendant(
          of: find.byKey(ValueKey<String>(key)),
          matching: find.anyText(),
        ),
      )
      .data!;

  testWidgets('opens on the marker as it stands — its text, its colour lit '
      'among the six, its length — and hands it back unchanged on 확인', (
    tester,
  ) async {
    const note = (text: '口パク', color: RulerMarkerColor.sky);
    final popped = await open(tester, note, length: 4, editing: true);

    expect(find.text(AppText.strings.rulerMarkerEditTitle), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(text)).controller!.text, '口パク');
    expect(shown(tester, length), '4');
    final strip = colours(tester);
    expect(
      [for (final item in strip.items) item.keyValue],
      [
        for (final color in RulerMarkerColor.values)
          'ruler-marker-color-${color.name}',
      ],
      reason: 'ONE strip of the six, in the order they are filed',
    );
    expect(
      [
        for (final item in strip.items)
          if (item.selected) item.keyValue,
      ],
      ['ruler-marker-color-sky'],
    );
    for (final color in RulerMarkerColor.values) {
      final swatch = pill(tester, color).leading! as SwatchDot;
      expect(
        swatch.color,
        rulerMarkerRibbon(color),
        reason: 'each pill wears its ribbon\'s colour before its name',
      );
    }

    await tester.tap(find.byKey(ok));
    await tester.pumpAndSettle();
    expect(popped().$2?.note, note);
    expect(popped().$2?.length, 4);
  });

  testWidgets('🚨Enter in the text is the window\'s 확인, and hands back '
      'the text as typed — a space is a glyph\'s place', (tester) async {
    final popped = await open(tester, (
      text: '',
      color: RulerMarkerColor.yellow,
    ));
    expect(find.text(AppText.strings.rulerMarkerNewTitle), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byKey(text)).autofocus,
      isTrue,
      reason: 'the window opens with the keyboard on the text',
    );
    expect(tester.widget<TextField>(find.byKey(text)).maxLines, 1);

    await tester.enterText(find.byKey(text), ' A パート ');
    await tester.showKeyboard(find.byKey(text));
    final asked = tester.testTextInput.setClientArgs!['inputAction'] as String;
    await tester.testTextInput.receiveAction(
      TextInputAction.values.firstWhere((action) => '$action' == asked),
    );
    await tester.pumpAndSettle();

    expect(
      popped(),
      isA<(bool, MarkerDialogResult?)>().having(
        (answer) => answer.$1,
        'closed',
        isTrue,
      ),
    );
    expect(popped().$2?.note, (
      text: ' A パート ',
      color: RulerMarkerColor.yellow,
    ));
    expect(popped().$2?.length, 1, reason: 'a frame long — a new one');
  });

  testWidgets('the colour picked and the length typed come back — and a '
      'marker runs a frame at least', (tester) async {
    final popped = await open(tester, (
      text: 'x',
      color: RulerMarkerColor.yellow,
    ));

    await tester.tap(
      find.byKey(const ValueKey<String>('ruler-marker-color-violet')),
    );
    await tester.pump();
    expect(pill(tester, RulerMarkerColor.violet).selected, isTrue);
    expect(pill(tester, RulerMarkerColor.yellow).selected, isFalse);

    await typeOnThePad(tester, length, '6');
    expect(shown(tester, length), '6');
    await typeOnThePad(tester, length, '0');
    expect(
      shown(tester, length),
      '1',
      reason: 'a marker of no frames is the marker that stands on one',
    );
    await typeOnThePad(tester, length, '6');

    await tester.tap(find.byKey(ok));
    await tester.pumpAndSettle();
    expect(popped().$2?.note, (text: 'x', color: RulerMarkerColor.violet));
    expect(popped().$2?.length, 6);
  });

  testWidgets('삭제 is offered on a marker that stands, and takes it off; a '
      'new one is offered none', (tester) async {
    final popped = await open(tester, (
      text: 'x',
      color: RulerMarkerColor.yellow,
    ), editing: true);
    await tester.tap(find.byKey(delete));
    await tester.pumpAndSettle();
    final (closed, result) = popped();
    expect(closed, isTrue);
    expect(result, isNotNull);
    expect(result!.note, isNull, reason: 'the answer that takes it off');

    await open(tester, (text: '', color: RulerMarkerColor.yellow));
    expect(find.byKey(delete), findsNothing);
  });

  testWidgets('취소 hands back nothing', (tester) async {
    final popped = await open(tester, (
      text: 'x',
      color: RulerMarkerColor.yellow,
    ), editing: true);
    await tester.enterText(find.byKey(text), 'changed');
    await tester.tap(find.byKey(cancel));
    await tester.pumpAndSettle();
    expect(popped(), (true, null));
  });

  testWidgets('🗣️I-202: a marker that runs no frames of its own — a '
      'block\'s — is asked its words and its colour only, in the same '
      'window, and hands back no length', (tester) async {
    const prefix = 'block-marker';
    final popped = await open(
      tester,
      (text: 'A', color: RulerMarkerColor.pink),
      length: null,
      editing: true,
      keyPrefix: prefix,
    );

    expect(find.text(AppText.strings.rulerMarkerEditTitle), findsOneWidget);
    expect(find.text(AppText.strings.rulerMarkerTextLabel), findsOneWidget);
    expect(find.text(AppText.strings.rulerMarkerColorLabel), findsOneWidget);
    expect(
      find.text(AppText.strings.rulerMarkerLengthLabel),
      findsNothing,
      reason: 'a block marker stands on one cell (I-186)',
    );
    expect(
      [
        for (final item in colours(tester, prefix: prefix).items)
          if (item.selected) item.keyValue,
      ],
      ['$prefix-color-pink'],
    );
    expect(find.byKey(delete), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('$prefix-text-field')),
      'B',
    );
    await tester.tap(find.byKey(const ValueKey<String>('$prefix-color-sky')));
    await tester.pump();
    await tester.tap(find.byKey(ok));
    await tester.pumpAndSettle();
    expect(popped().$2?.note, (text: 'B', color: RulerMarkerColor.sky));
    expect(popped().$2?.length, isNull);
  });
}
