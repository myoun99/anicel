import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/media_asset.dart' show mediaFileNameParts;
import 'package:anicel/src/ui/import/import_file_table.dart';
import 'package:anicel/src/ui/session/row_span_selection.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/app_tooltip.dart';
import 'package:anicel/src/ui/widgets/boolean_dot.dart';
import '../../helpers/boolean_dot_probe.dart';
import '../../helpers/text_finders.dart';

/// The import window's file list: one row per file, one COLUMN per
/// question. Nothing named it (2026-09-05).
///
/// 🚨The window used to hold ONE answer for the whole batch, which meant
/// the answer was wrong for at least one file most of the time. Here the
/// cell shows what THIS file will do, and pressing it offers only the
/// answers this file can give — an impossible one is SHOWN and dim, so the
/// row says what is impossible instead of hiding that it was ever asked.
///
/// And a column's header is a button too: it applies one answer to every
/// row, because setting twenty files one at a time is not a feature.
void main() {
  ImportFileRow row(String file, {String resolution = '1920×1080'}) {
    final parts = mediaFileNameParts('/in/$file');
    return ImportFileRow(
      path: '/in/$file',
      name: parts.name,
      extension: parts.extension,
      modified: '09-05',
      size: '1 MB',
      resolution: resolution,
    );
  }

  /// One question with three answers, where 'b.png' cannot say "carry" and
  /// the question is meaningless for 'c.wav'.
  ({
    ImportColumn<Object?> column,
    List<({List<String> paths, Object? value})> picks,
  })
  question({bool onlyOneAnswer = false}) {
    final picks = <({List<String> paths, Object? value})>[];
    return (
      column: ImportColumn<Object?>(
        id: 'mode',
        label: 'Mode',
        values: const ['carry', 'reference', 'skip'],
        labelOf: (value) => value! as String,
        valueOf: (path) => path.endsWith('b.png') ? 'reference' : 'carry',
        appliesTo: (path) => !path.endsWith('c.wav'),
        enabledFor: (path, value) => onlyOneAnswer
            ? (!path.endsWith('b.png') || value == 'reference')
            : !(path.endsWith('b.png') && value == 'carry'),
        onPick: (paths, value) =>
            picks.add((paths: paths.toList(), value: value)),
      ),
      picks: picks,
    );
  }

  Future<
    ({
      List<({List<String> paths, Object? value})> picks,
      List<String> taps,
      RowSpanSelection<String> picked,
    })
  >
  pumpTable(
    WidgetTester tester, {
    List<String> selected = const [],
    bool enabled = true,
    bool onlyOneAnswer = false,
    List<ImportFileRow>? rows,
    List<ImportColumn<Object?>> extra = const [],
    ImportTableMetrics? metrics,
    double? width = 640,
    double textScale = 1,
  }) async {
    final q = question(onlyOneAnswer: onlyOneAnswer);
    final taps = <String>[];
    final picked = RowSpanSelection<String>(ValueNotifier(selected));
    addTearDown(picked.rows.dispose);
    final shownRows =
        rows ?? [row('a.png'), row('b.png'), row('c.wav', resolution: '—')];
    final columns = [q.column, ...extra];
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: app!,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: Builder(
              builder: (context) => SizedBox(
                // null = the narrowest the table may be laid out.
                width:
                    width ??
                    ImportTableMetrics.of(
                      context,
                      rows: shownRows,
                      columns: columns,
                    ).minimumWidth,
                height: 300,
                child: ImportFileTable(
                  rows: shownRows,
                  columns: columns,
                  metrics: metrics,
                  picked: picked,
                  standing: null,
                  enabled: enabled,
                  onStand: taps.add,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (picks: q.picks, taps: taps, picked: picked);
  }

  Finder cell(String id, String file) =>
      find.byKey(ValueKey<String>('import-cell-$id-/in/$file'));

  /// A word is whole when its box is as wide as its one line and as tall as
  /// that line — a cut is a box smaller than what it holds.
  void expectWhole(WidgetTester tester, Finder word, String reason) {
    final render = tester.renderObject<RenderBox>(word);
    expect(
      render.size.width,
      greaterThanOrEqualTo(render.getMaxIntrinsicWidth(double.infinity) - 0.5),
      reason: '$reason — its width',
    );
    expect(
      render.size.height,
      greaterThanOrEqualTo(
        render.getMinIntrinsicHeight(render.size.width) - 0.5,
      ),
      reason: '$reason — its height',
    );
  }

  testWidgets('every file gets a row, and each row shows its OWN answer', (
    tester,
  ) async {
    await pumpTable(tester);

    expect(find.text('.png'), findsNWidgets(2));
    expect(find.text('.wav'), findsOneWidget);
    expect(find.text('carry'), findsOneWidget, reason: 'a.png only');
    expect(find.text('reference'), findsOneWidget, reason: 'b.png only');
  });

  testWidgets('⛔a file the question is MEANINGLESS for shows a dash — not '
      'a value nobody chose', (tester) async {
    await pumpTable(tester);

    expect(tester.widget<Text>(cell('mode', 'c.wav')).data, '—');
    for (final file in ['a.png', 'b.png']) {
      expect(tester.widget(cell('mode', file)), isNot(isA<Text>()));
    }
  });

  testWidgets('🚨the column HEADER applies one answer to every row — '
      'setting twenty files one at a time is not a feature', (tester) async {
    final table = await pumpTable(tester);

    await tester.tap(find.text('Mode'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('import-option-mode-reference')),
    );
    await tester.pumpAndSettle();

    expect(table.picks, hasLength(1));
    expect(table.picks.single.value, 'reference');
    expect(
      table.picks.single.paths.length,
      greaterThan(1),
      reason: 'the header speaks for the batch',
    );
  });

  testWidgets('🚨an impossible answer is SHOWN and dim rather than hidden — '
      'the row says what it cannot do instead of hiding that it was ever '
      'asked', (tester) async {
    final table = await pumpTable(tester);

    await tester.tap(cell('mode', 'b.png'));
    await tester.pumpAndSettle();

    final carry = find.byKey(const ValueKey<String>('import-option-mode-carry'));
    expect(carry, findsOneWidget, reason: 'offered, not hidden');

    final before = table.picks.length;
    await tester.tap(carry);
    await tester.pumpAndSettle();

    expect(table.picks.length, before, reason: 'and inert');
  });

  testWidgets('🚨a cell with only ONE possible answer does not open at all '
      '— a menu of one is a menu that wastes a press', (tester) async {
    final table = await pumpTable(tester, onlyOneAnswer: true);

    await tester.tap(cell('mode', 'b.png'), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(table.picks, isEmpty);
    expect(
      find.text('skip'),
      findsNothing,
      reason: 'no popup opened — "skip" lives only inside one',
    );
  });

  testWidgets('a row press reports which file it was', (tester) async {
    final table = await pumpTable(tester);

    await tester.tap(find.byKey(const ValueKey<String>('import-name-/in/a.png')));
    await tester.pumpAndSettle();

    expect(table.taps, ['/in/a.png']);
  });

  testWidgets('⛔a DISABLED table takes no press at all — a running import '
      'must not be re-answered under itself', (tester) async {
    final table = await pumpTable(tester, enabled: false);

    await tester.tap(
      find.byKey(const ValueKey<String>('import-name-/in/a.png')),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();

    expect(table.taps, isEmpty);
  });

  group('the table is laid out once, for the header and the rows alike '
      '(유저 2026-09-11: 「열끼리 길이 어긋났거든? 크기랑 실제 크기 쪽이랑 '
      '규격이 달라. 이름은 표시도안되고」)', () {
    testWidgets('🚨the header sits OVER its cells — the size header ends '
        'where the sizes end, and a question\'s header is centred over its '
        'chips', (tester) async {
      await pumpTable(tester);

      final sizeHeader = tester.getRect(find.text(AppText.strings.imSize));
      final sizeValue = tester.getRect(find.text('1 MB').first);
      expect(
        sizeHeader.right,
        moreOrLessEquals(sizeValue.right, epsilon: 0.5),
        reason: 'the header and the rows are laid out in one box, beside '
            'the same scrollbar lane',
      );
      final resolutionHeader = tester.getRect(
        find.text(AppText.strings.imResolution),
      );
      final resolutionValue = tester.getRect(find.text('1920×1080').first);
      expect(
        resolutionHeader.right,
        moreOrLessEquals(resolutionValue.right, epsilon: 0.5),
      );

      final modeHeader = tester.getCenter(find.text('Mode'));
      final modeCell = tester.getCenter(cell('mode', 'a.png'));
      expect(modeHeader.dx, moreOrLessEquals(modeCell.dx, epsilon: 0.5));

      final modifiedHeader = tester.getRect(find.text(AppText.strings.imModified));
      final modifiedValue = tester.getRect(find.text('09-05').first);
      expect(
        modifiedHeader.left,
        moreOrLessEquals(modifiedValue.left, epsilon: 0.5),
      );
    });

    testWidgets('🚨the resolution keeps its room while the sizes come in — '
        'one arriving moves nothing beside it (F-375: the room is kept and '
        'only what is in it changes)', (tester) async {
      Future<(Rect, double)> laidOutWith(String resolution) async {
        final rows = [row('a.png', resolution: resolution)];
        await pumpTable(tester, rows: rows);
        return (
          tester.getRect(find.text(AppText.strings.imSize)),
          ImportTableMetrics.of(
            tester.element(find.byType(ImportFileTable)),
            rows: rows,
            columns: const [],
          ).minimumWidth,
        );
      }

      final reading = await laidOutWith('');
      // The largest canvas the app makes a side, then five digits a side.
      expect(await laidOutWith('16384×16384'), reading);
      expect(await laidOutWith('99999×99999'), reading);
    });

    testWidgets('🚨the name is READ — at the narrowest the table may be, a '
        'long name still has its readable room, and its extension is never '
        'the part cut away', (tester) async {
      const long = 'background_street_night_rain_version_final.png';
      await pumpTable(tester, rows: [row(long)], width: null);

      final name = tester.getSize(
        find.byKey(const ValueKey<String>('import-name-/in/$long')),
      );
      final extension = tester.getSize(find.text('.png'));
      // The room is stated here, not read back from the table: a floor the
      // test takes from the code it guards moves with that code.
      const readableRoom = 120.0;
      expect(
        name.width + extension.width,
        greaterThanOrEqualTo(readableRoom - 0.5),
        reason: 'the fixed columns used to leave the name 20px',
      );
      expect(find.text('.png'), findsOneWidget);
    });

    testWidgets('🚨a chip is never cut — the row is as tall as what it '
        'holds', (tester) async {
      await pumpTable(tester);

      final chip = tester.getRect(cell('mode', 'a.png'));
      final word = tester.getRect(
        find.descendant(of: cell('mode', 'a.png'), matching: find.text('carry')),
      );
      final line = tester.getRect(
        find.byKey(const ValueKey<String>('import-row-a.png')),
      );
      expect(word.top, greaterThanOrEqualTo(chip.top));
      expect(word.bottom, lessThanOrEqualTo(chip.bottom));
      expect(chip.top, greaterThanOrEqualTo(line.top));
      expect(chip.bottom, lessThanOrEqualTo(line.bottom));
      // Boxes nest even when squeezed — a word pressed into 6px still sits
      // inside its chip. A cut is a box shorter than what it holds needs.
      for (final box in [
        find.descendant(of: cell('mode', 'a.png'), matching: find.text('carry')),
        cell('mode', 'a.png'),
      ]) {
        final render = tester.renderObject<RenderBox>(box);
        expect(
          render.size.height,
          greaterThanOrEqualTo(
            render.getMinIntrinsicHeight(render.size.width) - 0.5,
          ),
        );
      }
    });

    testWidgets('🚨no word is cut — a column, a row and a popup are each '
        'measured in the words they show, at the size those words are '
        'read', (tester) async {
      // Room for the narrowest table at ×2: the row switch's slot (F-595 ②)
      // took it past the test's own 800px screen.
      tester.view.physicalSize = const Size(1200, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final long = ImportColumn<Object?>(
        id: 'long',
        label: 'A long question',
        style: ImportColumnStyle.toggle,
        values: const [false, true],
        labelOf: (value) => value == true ? 'On' : 'Off',
        valueOf: (path) => true,
        appliesTo: (path) => true,
        enabledFor: (path, value) => true,
        onPick: (paths, value) {},
      );
      for (final scale in const [1.0, 2.0]) {
        await pumpTable(tester, extra: [long], width: null, textScale: scale);

        for (final word in [
          AppText.strings.imModified,
          AppText.strings.imSize,
          AppText.strings.imResolution,
          'Mode',
          'A long question',
          'carry',
          'reference',
          '09-05',
          '1 MB',
          '1920×1080',
          'On',
        ]) {
          expectWhole(tester, find.text(word).first, '"$word" at ×$scale');
        }

        await tester.tap(find.text('Mode'));
        await tester.pumpAndSettle();
        for (final answer in const ['carry', 'reference', 'skip']) {
          expectWhole(
            tester,
            find.descendant(
              of: find.byKey(ValueKey<String>('import-option-mode-$answer')),
              matching: find.text(answer),
            ),
            'the popup\'s "$answer" at ×$scale',
          );
        }
        await tester.tap(
          find.byKey(const ValueKey<String>('import-option-mode-skip')),
        );
        await tester.pumpAndSettle();
      }
    });

    testWidgets('the narrowest width grows with the questions asked, and '
        'the preferred one is wider still', (tester) async {
      late double one;
      late double two;
      late double preferred;
      final rows = [row('a.png')];
      final q = question();
      final second = question().column;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              one = ImportTableMetrics.of(
                context,
                rows: rows,
                columns: [q.column],
              ).minimumWidth;
              two = ImportTableMetrics.of(
                context,
                rows: rows,
                columns: [q.column, second],
              ).minimumWidth;
              preferred = ImportTableMetrics.of(
                context,
                rows: rows,
                columns: [q.column],
              ).preferredWidth;
              return const SizedBox();
            },
          ),
        ),
      );
      expect(two, greaterThan(one));
      expect(
        preferred - one,
        moreOrLessEquals(
          ImportFileTable.namePreferredWidth - ImportFileTable.nameMinWidth,
        ),
      );
    });
  });

  group('a column that keeps a room is as wide whatever its rows say, and '
      'a longer word is cut and says its whole on a hover (🗣️F-582, 유저 '
      '2026-11-10: 「해당 옵션행은 고정길이로 둬서 길어지면 … 생략. 풀네임은 '
      '호버해서 툴팁으로 알도록」)', () {
    tearDown(SummonedTooltip.dismiss);

    const room = 'A0001–A9999 (9999)';
    const long =
        'background_street_night_0001–background_street_night_0240 (240)';

    /// A question whose rows say a word of their own, as a run's span is.
    ImportColumn<Object?> span(
      String word, {
      List<String>? keepsRoomFor = const [room],
    }) =>
        ImportColumn<Object?>(
          id: 'span',
          label: 'Span',
          values: const ['all'],
          labelOf: (value) => 'All',
          wordOf: (path, value) => word,
          keepsRoomFor: keepsRoomFor,
          valueOf: (path) => 'all',
          appliesTo: (path) => true,
          enabledFor: (path, value) => true,
          onPick: (paths, value) {},
        );

    /// The table with the column saying [word], in room enough for every
    /// column and a name.
    Future<void> pumpSaying(WidgetTester tester, String word) => pumpTable(
      tester,
      rows: [row('a.png')],
      extra: [span(word)],
      width: 900,
    );

    Finder wordOfTheCell() => find.descendant(
      of: cell('span', 'a.png'),
      matching: find.anyRichText(),
    );

    bool isCut(WidgetTester tester) =>
        tester.renderObject<RenderParagraph>(wordOfTheCell()).didExceedMaxLines;

    Future<void> hover(WidgetTester tester, Finder finder) async {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await tester.pump();
      await mouse.moveTo(tester.getCenter(finder));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }

    testWidgets('🚨the table is no wider for a long word and no narrower '
        'for a short one — nothing beside the column moves', (tester) async {
      final rows = [row('a.png')];
      double narrowest(ImportColumn<Object?> column) =>
          ImportTableMetrics.of(
            tester.element(find.byType(ImportFileTable)),
            rows: rows,
            columns: [column],
          ).minimumWidth;
      Future<(Rect, double, double)> laidOutSaying(String word) async {
        await pumpSaying(tester, word);
        return (
          tester.getRect(find.text(AppText.strings.imSize)),
          narrowest(span(word)),
          ImportTableMetrics.of(
            tester.element(find.byType(ImportFileTable)),
            rows: rows,
            columns: [span(word)],
          ).preferredWidth,
        );
      }

      final kept = await laidOutSaying(room);
      expect(await laidOutSaying('A1'), kept);
      expect(await laidOutSaying(long), kept);

      // ⛔전제: the same words do move a column that keeps no room — it is
      // as wide as the widest word a row says.
      expect(narrowest(span('A1', keepsRoomFor: null)), lessThan(kept.$2));
      expect(narrowest(span(long, keepsRoomFor: null)), greaterThan(kept.$2));
    });

    testWidgets('a table handed what it measures is laid out by that', (
      tester,
    ) async {
      final rows = [row('a.png')];
      Future<double> besideIt({ImportTableMetrics? metrics}) async {
        await pumpTable(
          tester,
          rows: rows,
          extra: [span('A1', keepsRoomFor: null)],
          metrics: metrics,
          width: 900,
        );
        return tester.getRect(find.text(AppText.strings.imSize)).left;
      }

      final own = await besideIt();
      final handed = ImportTableMetrics.of(
        tester.element(find.byType(ImportFileTable)),
        rows: rows,
        columns: [
          question().column,
          span(long, keepsRoomFor: null),
        ],
      );
      expect(await besideIt(metrics: handed), lessThan(own));
    });

    // 🗣️F-582-Q1 (유저 2026-11-10: 「넣을 곳도 같은 법으로」): a place's word
    // takes more than one shape, and which is the widest is the language's.
    testWidgets('🚨a room of several words is the widest of them, in '
        'whatever order they are kept', (tester) async {
      await pumpSaying(tester, room);
      double narrowest(List<String> kept) => ImportTableMetrics.of(
        tester.element(find.byType(ImportFileTable)),
        rows: [row('a.png')],
        columns: [span('A1', keepsRoomFor: kept)],
      ).minimumWidth;
      final widest = narrowest(const [room]);

      expect(narrowest(const [room, 'A1–A2 (2)']), widest);
      expect(narrowest(const ['A1–A2 (2)', room]), widest);
      expect(
        narrowest(const ['A1–A2 (2)']),
        lessThan(widest),
        reason: '⛔전제: the shorter one alone is a narrower room',
      );
    });

    testWidgets('🚨a word longer than the room is cut, and says its whole '
        'on a hover', (tester) async {
      await pumpSaying(tester, long);

      expect(isCut(tester), isTrue);
      await hover(tester, wordOfTheCell());
      expect(SummonedTooltip.debugShownMessage, long);
    });

    for (final word in const ['A1', room]) {
      testWidgets('a word the room holds is whole and says nothing — the '
          'room\'s own word with it: "$word"', (tester) async {
        await pumpSaying(tester, word);

        expect(isCut(tester), isFalse);
        await hover(tester, wordOfTheCell());
        expect(SummonedTooltip.debugTarget, isNull);
      });
    }

    testWidgets('🚨a cut word wears the chip the room\'s own word would — '
        'the column\'s gap stays around it', (tester) async {
      await pumpSaying(tester, room);
      final whole = tester.getRect(cell('span', 'a.png'));
      await pumpSaying(tester, long);

      expect(tester.getRect(cell('span', 'a.png')), whole);
    });

    testWidgets('⛔a column that keeps no room cuts nothing — it is laid '
        'out for the word', (tester) async {
      await pumpTable(
        tester,
        rows: [row('a.png')],
        extra: [span(long, keepsRoomFor: null)],
        width: null,
      );

      expect(isCut(tester), isFalse);
    });
  });

  group('an on/off question is a switch', () {
    ({ImportColumn<Object?> column, List<Object?> picks}) toggle({
      bool locked = false,
    }) {
      final picks = <Object?>[];
      return (
        column: ImportColumn<Object?>(
          id: 'bake',
          label: 'Bake',
          style: ImportColumnStyle.toggle,
          values: const [false, true],
          labelOf: (value) => value == true ? 'On' : 'Off',
          valueOf: (path) => path.endsWith('b.png'),
          appliesTo: (path) => !path.endsWith('c.wav'),
          enabledFor: (path, value) => !locked || value == true,
          onPick: (paths, value) => picks.add(value),
        ),
        picks: picks,
      );
    }

    testWidgets('pressing the switch answers the OTHER value for that row', (
      tester,
    ) async {
      final t = toggle();
      await pumpTable(tester, extra: [t.column], width: null);

      expect(
        find.byType(BooleanDot),
        findsNWidgets(2),
        reason: 'c.wav is a dash',
      );
      await tester.tap(cell('bake', 'a.png'));
      await tester.pumpAndSettle();
      await tester.tap(cell('bake', 'b.png'));
      await tester.pumpAndSettle();

      expect(t.picks, [true, false]);
    });

    testWidgets('a switch the context decided shows its answer and takes no '
        'press', (tester) async {
      final t = toggle(locked: true);
      await pumpTable(tester, extra: [t.column], width: null);

      await tester.tap(cell('bake', 'b.png'), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(t.picks, isEmpty);
      expect(
        tester.booleanDotIn(cell('bake', 'b.png')).enabled,
        isFalse,
        reason: 'shown disabled, not hidden',
      );
    });
  });

  testWidgets('⛔the keys are the column\'s id, not its label — a label '
      'changes with the language', (tester) async {
    await pumpTable(tester);

    expect(cell('mode', 'a.png'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('import-column-mode')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('import-cell-Mode-/in/a.png')),
      findsNothing,
    );
  });
}
