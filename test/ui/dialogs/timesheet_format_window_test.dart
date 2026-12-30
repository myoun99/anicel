import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/timesheet_info.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/ui/dialogs/timesheet_format_window.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:anicel/src/ui/widgets/pill_strip.dart';

import '../../helpers/the_sheet_paper_list.dart';
import '../../helpers/ime_draft.dart';
import '../../helpers/number_box.dart';
import '../../helpers/number_pad_keyboard.dart';

const _bar = ValueKey<String>('timesheet-format-stretch-line-action');
const _threshold = ValueKey<String>(
  'timesheet-format-stretch-line-action-threshold',
);
const _cellBar = ValueKey<String>('timesheet-format-stretch-line-cell');
const _cellThreshold = ValueKey<String>(
  'timesheet-format-stretch-line-cell-threshold',
);
const _save = ValueKey<String>('timesheet-format-save-button');

/// Opens the window on [initial] — and, when given, on the cut [sheet] the
/// sheet shows — handing the saved format's info to [onResult] and the
/// whole format to [onFormat].
Future<void> _openWindow(
  WidgetTester tester,
  TimesheetInfo initial,
  void Function(TimesheetInfo? result) onResult, {
  ({
    TimesheetSheetKind kind,
    ({int action, int cel}) celRows,
    int fps,
    String words,
    bool? fixedText,
  })?
  sheet,
  void Function(TimesheetFormat? format)? onFormat,
}) async {
  // Tall enough that the window's body has nothing to scroll.
  await tester.binding.setSurfaceSize(const Size(800, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () async {
              final format = await showDialog<TimesheetFormat>(
                context: context,
                builder: (_) =>
                    TimesheetFormatWindow(initialInfo: initial, sheet: sheet),
              );
              onResult(format?.info);
              onFormat?.call(format);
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

Future<void> _press(WidgetTester tester, ValueKey<String> key) async {
  final finder = find.byKey(key);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Pill _pill(WidgetTester tester, ValueKey<String> key) =>
    tester.widget<Pill>(find.byKey(key));



ValueKey<String> _box(TimesheetHeaderField field) =>
    ValueKey<String>('timesheet-format-visible-${field.name}');

void main() {
  testWidgets('🚨saving does not WIPE what this window does not edit', (
    tester,
  ) async {
    // The submit built a fresh `TimesheetInfo` from the fields on screen,
    // so every field the window does not show — `staff`, `logoAssetPath` —
    // came back at its default. Opening this window and pressing save
    // deleted the production staff and the logo, and nothing said so.
    // The work's own words live in the work's settings since 09-25, which
    // leaves this window even more to not show.
    final before = const TimesheetInfo(
      title: 'T',
      episode: 'E',
      logoAssetPath: 'logo.png',
    ).withStaffName(const LayerMark(process: LayerProcess.conte), '콘티');
    TimesheetInfo? after;
    await _openWindow(tester, before, (r) => after = r);

    await _press(tester, _save);

    expect(after, before);
  });

  testWidgets('the header boxes are ONE strip of the export window\'s pills, '
      'several on at once: a pill reads its box, a press flips only that '
      'box, and the save carries them', (tester) async {
    // 유저 09-25: 「화수나 신 컷 이런건 여러개 동시적용가능한것들이니까」.
    TimesheetInfo? result;
    await _openWindow(
      tester,
      const TimesheetInfo(hiddenFields: {TimesheetHeaderField.cut}),
      (r) => result = r,
    );
    for (final field in TimesheetHeaderField.values) {
      expect(
        _pill(tester, _box(field)).selected,
        field != TimesheetHeaderField.cut,
        reason: '${field.name} is lit exactly while it is shown',
      );
    }

    await _press(tester, _box(TimesheetHeaderField.scene));
    await _press(tester, _box(TimesheetHeaderField.cut));
    expect(_pill(tester, _box(TimesheetHeaderField.scene)).selected, isFalse);
    expect(_pill(tester, _box(TimesheetHeaderField.cut)).selected, isTrue);
    expect(
      _pill(tester, _box(TimesheetHeaderField.episode)).selected,
      isTrue,
      reason: 'a press flips its own box and leaves the others lit',
    );

    await _press(tester, _save);
    expect(result!.hiddenFields, {TimesheetHeaderField.scene});
  });

  testWidgets('each yes/no is one pill that says its state: the ACTION '
      'stretch line flips, and the save carries N', (
    tester,
  ) async {
    final strings = AppText.strings;
    TimesheetInfo? result;
    await _openWindow(tester, TimesheetInfo.empty, (r) => result = r);

    // Default: the ACTION line off (F-430 「액션은 늘림선 기본 없음」).
    expect(_pill(tester, _bar).selected, isFalse);
    expect(_pill(tester, _bar).label, strings.sheetStretchLineOff);

    await _press(tester, _bar);
    expect(_pill(tester, _bar).selected, isTrue);
    expect(_pill(tester, _bar).label, strings.sheetStretchLineOn);
    await typeInTheBox(tester, _threshold.value, '4');

    await _press(tester, _save);
    expect(result!.exposureBarThreshold, 4);
  });

  // 🐛F-355: a 全角 IME's draft is not changed under it — N reads its
  // numerals half-width, the save pressed before the IME commits.
  testWidgets('N typed as a 全角 draft is saved', (tester) async {
    TimesheetInfo? result;
    await _openWindow(tester, TimesheetInfo.empty, (r) => result = r);
    await _press(tester, _bar);

    await draftInTheBox(tester, _threshold.value, '６');
    await _press(tester, _save);

    expect(result!.exposureBarThreshold, 6);
  });

  testWidgets('N the IME commits shows half-width, digits alone', (
    tester,
  ) async {
    await _openWindow(tester, TimesheetInfo.empty, (_) {});
    await _press(tester, _bar);

    await draftInTheBox(tester, _threshold.value, '６ａ');
    await commitDraft(tester, '６ａ');

    expect(
      theBoxsNumber(tester, _threshold.value),
      '6',
    );
  });

  testWidgets('N keeps its place while the bar is off — it refuses typing '
      'instead of leaving, and takes it again once the bar is on', (
    tester,
  ) async {
    // 「없다가 생기는 UI 금지」: the field used to appear only with the bar.
    await _openWindow(tester, TimesheetInfo.empty, (_) {});
    final spot = tester.getRect(find.byKey(_threshold));
    expect(theBoxIsLive(tester, _threshold.value), isFalse);
    await tester.tap(
      find.byKey(ValueKey<String>('${_threshold.value}-edit')),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();
    expect(theNumberPadsNumber, findsNothing, reason: 'an N off opens no pad');

    await _press(tester, _bar);
    expect(theBoxIsLive(tester, _threshold.value), isTrue);
    expect(
      tester.getRect(find.byKey(_threshold)),
      spot,
      reason: 'the bar\'s pill changed its word without moving N',
    );
  });

  testWidgets('switching the bar off clears the threshold; garbage N falls '
      'back to the industry default', (tester) async {
    TimesheetInfo? result;
    await _openWindow(
      tester,
      const TimesheetInfo(exposureBarThreshold: 4),
      (r) => result = r,
    );

    // Pre-filled from the initial info.
    expect(_pill(tester, _bar).selected, isTrue);
    expect(
      theBoxsNumber(tester, _threshold.value),
      '4',
    );
    await _press(tester, _bar);
    await _press(tester, _save);
    expect(result!.exposureBarThreshold, isNull);

    // Garbage N → default 3.
    TimesheetInfo? second;
    await _openWindow(tester, TimesheetInfo.empty, (r) => second = r);
    await _press(tester, _bar);
    await typeInTheBox(tester, _threshold.value, 'abc');
    await _press(tester, _save);
    expect(
      second!.exposureBarThreshold,
      TimesheetInfo.defaultExposureBarThreshold,
    );
  });

  // F-430: 「액션란이랑 셀란 늘림선 따로따로 적용가능하게 나누고, 액션은
  // 늘림선 기본 없음 … 셀란은 기본 있음, 1코마」.
  testWidgets('the CELL block has a stretch line of its own: on at N 1 by '
      'default, and each block\'s pill and N leave the other\'s alone', (
    tester,
  ) async {
    final strings = AppText.strings;
    TimesheetInfo? result;
    await _openWindow(tester, TimesheetInfo.empty, (r) => result = r);

    expect(_pill(tester, _cellBar).selected, isTrue);
    expect(_pill(tester, _cellBar).label, strings.sheetStretchLineOn);
    expect(
      theBoxsNumber(tester, _cellThreshold.value),
      '1',
    );

    await _press(tester, _bar);
    expect(_pill(tester, _cellBar).selected, isTrue);
    await typeInTheBox(tester, _cellThreshold.value, '2');
    expect(
      theBoxsNumber(tester, _threshold.value),
      '${TimesheetInfo.defaultExposureBarThreshold}',
    );
    await _press(tester, _save);
    expect(result!.exposureBarThreshold, 3);
    expect(result!.cellExposureBarThreshold, 2);

    TimesheetInfo? second;
    await _openWindow(tester, TimesheetInfo.empty, (r) => second = r);
    await _press(tester, _cellBar);
    expect(_pill(tester, _cellBar).label, strings.sheetStretchLineOff);
    expect(_pill(tester, _bar).selected, isFalse);
    await _press(tester, _save);
    expect(second!.cellExposureBarThreshold, isNull);
    expect(second!.exposureBarThreshold, isNull);

    TimesheetInfo? third;
    await _openWindow(tester, TimesheetInfo.empty, (r) => third = r);
    await typeInTheBox(tester, _cellThreshold.value, 'abc');
    await _press(tester, _save);
    expect(
      third!.cellExposureBarThreshold,
      TimesheetInfo.defaultCellExposureBarThreshold,
      reason: 'garbage N falls back to the CELL line\'s own default',
    );
  });

  // The paper the cut on the sheet prints on (timesheet-sheet-kind-scope-Q1
  // 「컷마다 따로」), and the paper its cel columns do not fit refused
  // (timesheet-sheet-capacity-Q1 「3초 시트로 고정(6초 끔)」).
  group('the fixed text', () {
    const work = ValueKey<String>('timesheet-format-fixed-text');
    const button = 'timesheet-format-cut-fixed-text';
    const cutButton = ValueKey<String>(button);

    ({
      TimesheetSheetKind kind,
      ({int action, int cel}) celRows,
      int fps,
      String words,
      bool? fixedText,
    })
    keeping(bool? fixedText) => (
      kind: TimesheetSheetKind.sixSeconds,
      celRows: (action: 3, cel: 0),
      fps: 24,
      words: 'c1',
      fixedText: fixedText,
    );

    PanelFlyoutButton shown(WidgetTester tester) =>
        tester.widget<PanelFlyoutButton>(find.byKey(cutButton));

    testWidgets('🎯the work\'s is written unless taken out, and saved', (
      tester,
    ) async {
      TimesheetFormat? format;
      await _openWindow(
        tester,
        TimesheetInfo.empty,
        (_) {},
        sheet: keeping(null),
        onFormat: (saved) => format = saved,
      );
      await _press(tester, work);
      await _press(tester, _save);
      expect(format!.info.sheetFixedText, isFalse);
      expect(format!.cutFixedText, isNull, reason: 'none was picked');
    });

    testWidgets('it opens as the work keeps it, and saves that untouched', (
      tester,
    ) async {
      TimesheetFormat? format;
      await _openWindow(
        tester,
        TimesheetInfo.empty.copyWith(sheetFixedText: false),
        (_) {},
        sheet: keeping(null),
        onFormat: (saved) => format = saved,
      );
      await _press(tester, _save);
      expect(format!.info.sheetFixedText, isFalse);
    });

    testWidgets('🎯the cut\'s shows what it keeps and goes out as picked, the '
        'format\'s among them', (tester) async {
      TimesheetFormat? format;
      await _openWindow(
        tester,
        TimesheetInfo.empty,
        (_) {},
        sheet: keeping(false),
        onFormat: (saved) => format = saved,
      );
      final strings = AppText.strings;
      expect(find.text('c1'), findsOneWidget);
      expect(shown(tester).label, strings.conteOutlineOff);

      await _press(tester, cutButton);
      await _press(tester, const ValueKey<String>('$button-format'));
      expect(shown(tester).label, strings.conteCameraRoomAsSheet);
      await _press(tester, _save);
      expect(format!.cutFixedText, (to: null));
    });

    testWidgets('in the gap there is no cut to set it for', (tester) async {
      await _openWindow(tester, TimesheetInfo.empty, (_) {});
      expect(shown(tester).enabled, isFalse);
      expect(find.text(AppText.strings.noCutSelected), findsOneWidget);
    });
  });

  group('the paper', () {
    const three = TimesheetSheetKind.threeSeconds;
    const six = TimesheetSheetKind.sixSeconds;

    // 🗣️F-647 ② (유저 2026-12-04): 「시트 길이랑 뷰어용지랑 다른항목인데,
    // 애초에 서식을 고른다는거에서 같은 항목이니 … 리스트팝오버로 뜨도록.
    // 우리앱은 Anicel 3초 Anicel 6초 이런식?」.
    testWidgets('🎯the papers are one list — ours by the app\'s name, then '
        'the XDTS Viewer\'s — and its button names the one the sheet prints '
        'on', (tester) async {
      await _openWindow(
        tester,
        TimesheetInfo.empty,
        (_) {},
        sheet: (
          kind: six,
          celRows: (action: 3, cel: 0),
          fps: 24,
          words: 'c1',
          fixedText: null,
        ),
      );
      for (final kind in TimesheetSheetKind.values) {
        expect(
          find.byKey(
            ValueKey<String>('timesheet-format-paper-${kind.jsonValue}'),
          ),
          findsNothing,
          reason: 'no pill of its own: $kind is a row of the list',
        );
      }
      expect(
        [
          for (final row in flyoutRowsOf(
            sheetPaperList(tester).entriesBuilder(),
          ))
            row.label,
        ],
        // 🗣️F-647-Q1: each beside its paper and dpi — the viewer's on its
        // own format, ours on the timesheet's A3.
        [
          'Anicel 3 sec (A3 150dpi)',
          'Anicel 6 sec (A3 150dpi)',
          'XDTS Viewer A3 6 sec (A3 150dpi)',
          'XDTS Viewer B4 3 sec (B4 150dpi)',
          'XDTS Viewer B4 6 sec (B4 150dpi)',
          'XDTS Viewer Ponoc 6 sec (B4 150dpi)',
          // I-197-Q4: under them the company papers — none kept here — and
          // the row that brings one in.
          'Load a paper…',
        ],
      );
      expect(sheetPaperList(tester).label, 'Anicel 6 sec (A3 150dpi)');

      await pickSheetPaper(tester, three);
      expect(sheetPaperList(tester).label, 'Anicel 3 sec (A3 150dpi)');
    });

    testWidgets('both offered while the 6-second strip holds the cut\'s cel '
        'columns; the one picked goes out with the save', (tester) async {
      TimesheetFormat? format;
      await _openWindow(
        tester,
        TimesheetInfo.empty,
        (_) {},
        sheet: (
          kind: six,
          celRows: (action: 3, cel: 0),
          fps: 24,
          words: 'c1',
          fixedText: null,
        ),
        onFormat: (saved) => format = saved,
      );
      expect(sheetPaperRow(tester, six).selected, isTrue);
      expect(sheetPaperRow(tester, three).selected, isFalse);

      await pickSheetPaper(tester, three);
      expect(sheetPaperRow(tester, three).selected, isTrue);
      expect(sheetPaperRow(tester, six).selected, isFalse);
      await _press(tester, _save);
      expect(format!.kind, three);
    });

    // Its wider block's columns, whichever block that is.
    for (final (block, rows) in [
      ('ACTION', (action: 9, cel: 2)),
      ('CELL', (action: 2, cel: 9)),
    ]) {
      testWidgets('a cut whose $block block outgrows the 6-second strip prints '
          'on the 3-second sheet — 6초 keeps its row, off, and says why '
          '(I-162-Q3)', (tester) async {
        TimesheetFormat? format;
        await _openWindow(
          tester,
          TimesheetInfo.empty,
          (_) {},
          sheet: (
            kind: six,
            celRows: rows,
            fps: 24,
            words: 'c1',
            fixedText: null,
          ),
          onFormat: (saved) => format = saved,
        );
        expect(sheetPaperRow(tester, three).selected, isTrue);
        expect(sheetPaperRow(tester, six).selected, isFalse);
        expect(sheetPaperRow(tester, six).enabled, isFalse);
        expect(sheetPaperRow(tester, three).enabled, isTrue);
        expect(
          sheetPaperRow(tester, six).warning,
          'A 6 sec block holds 8 columns — this cut has 9',
        );
        for (final kind in TimesheetSheetKind.values) {
          if (kind != six) {
            expect(sheetPaperRow(tester, kind).warning, isNull, reason: '$kind');
          }
        }

        await _press(tester, _save);
        expect(
          format!.kind,
          six,
          reason: 'what the cut chose, for when its cel layers fit again',
        );
      });
    }

    testWidgets('in the gap there is no cut to set: the list keeps its place '
        'and does not open', (tester) async {
      TimesheetFormat? format;
      await _openWindow(
        tester,
        TimesheetInfo.empty,
        (_) {},
        onFormat: (saved) => format = saved,
      );
      expect(sheetPaperList(tester).enabled, isFalse);
      for (final kind in TimesheetSheetKind.values) {
        expect(sheetPaperRow(tester, kind).warning, isNull, reason: '$kind');
      }

      await _press(tester, _save);
      expect(format!.kind, isNull);
    });

    // I-162: the XDTS Viewer's four sheets, one choice with ours.
    const xdts = [
      TimesheetSheetKind.xdtsA3SixSeconds,
      TimesheetSheetKind.xdtsB4ThreeSeconds,
      TimesheetSheetKind.xdtsB4SixSeconds,
      TimesheetSheetKind.xdtsPonocSixSeconds,
    ];

    testWidgets('the XDTS Viewer\'s sheets stand in the same list, however '
        'many cel columns the cut carries — one marked with ours, and the '
        'one picked goes out with the save', (tester) async {
      TimesheetFormat? format;
      await _openWindow(
        tester,
        TimesheetInfo.empty,
        (_) {},
        sheet: (
          kind: six,
          celRows: (action: 30, cel: 0),
          fps: 24,
          words: 'c1',
          fixedText: null,
        ),
        onFormat: (saved) => format = saved,
      );
      for (final kind in xdts) {
        expect(sheetPaperRow(tester, kind).enabled, isTrue, reason: '$kind');
        expect(sheetPaperRow(tester, kind).selected, isFalse, reason: '$kind');
        expect(sheetPaperRow(tester, kind).warning, isNull, reason: '$kind');
      }
      expect(sheetPaperRow(tester, three).selected, isTrue);

      await pickSheetPaper(tester, TimesheetSheetKind.xdtsB4SixSeconds);
      for (final kind in TimesheetSheetKind.values) {
        expect(
          sheetPaperRow(tester, kind).selected,
          kind == TimesheetSheetKind.xdtsB4SixSeconds,
          reason: '$kind',
        );
      }
      await _press(tester, _save);
      expect(format!.kind, TimesheetSheetKind.xdtsB4SixSeconds);
    });

    testWidgets('off the viewer\'s 24 a second the XDTS sheets keep their '
        'rows, off, and say why, and a cut that chose one prints on the '
        '6-second sheet (I-162-Q3)', (tester) async {
      TimesheetFormat? format;
      await _openWindow(
        tester,
        TimesheetInfo.empty,
        (_) {},
        sheet: (
          kind: TimesheetSheetKind.xdtsA3SixSeconds,
          celRows: (action: 3, cel: 0),
          fps: 30,
          words: 'c1',
          fixedText: null,
        ),
        onFormat: (saved) => format = saved,
      );
      for (final kind in xdts) {
        expect(sheetPaperRow(tester, kind).enabled, isFalse, reason: '$kind');
        expect(sheetPaperRow(tester, kind).selected, isFalse, reason: '$kind');
        expect(
          sheetPaperRow(tester, kind).warning,
          'The XDTS Viewer counts 24 frames a second — 24 fps projects only',
          reason: '$kind',
        );
      }
      expect(sheetPaperRow(tester, six).selected, isTrue);
      expect(sheetPaperRow(tester, six).warning, isNull);
      expect(sheetPaperRow(tester, three).warning, isNull);

      await _press(tester, _save);
      expect(
        format!.kind,
        TimesheetSheetKind.xdtsA3SixSeconds,
        reason: 'what the cut chose, for when the project counts 24 again',
      );
    });
  });

  // 🗣️유저 2026-12-29: 「우리서식에도 로고 찍을수있게는 하되 딱히 없는걸
  // 기본값으로」.
  testWidgets('the logo is off until it is put in among the header boxes, '
      'and is saved', (tester) async {
    const logo = ValueKey<String>('timesheet-format-visible-logo');
    TimesheetInfo? saved;
    await _openWindow(tester, TimesheetInfo.empty, (info) => saved = info);
    expect(_pill(tester, logo).selected, isFalse);
    await _press(tester, logo);
    expect(_pill(tester, logo).selected, isTrue);
    await _press(tester, _save);
    expect(saved, TimesheetInfo.empty.copyWith(sheetLogo: true));

    await _openWindow(tester, saved!, (info) => saved = info);
    expect(_pill(tester, logo).selected, isTrue);
    await _press(tester, logo);
    await _press(tester, _save);
    expect(saved, TimesheetInfo.empty);
  });

  // 🗣️F-576 (유저 2026-11-09): 「타임시트서식에 북 이름 생략? 이런식으로
  // 옵션만들도록. 기본값은 on」.
  group('the book names', () {
    const shortened = ValueKey<String>('timesheet-format-book-names-shortened');

    testWidgets('🎯they are shortened unless taken off, and taken off is '
        'saved', (tester) async {
      TimesheetInfo? saved;
      await _openWindow(tester, TimesheetInfo.empty, (info) => saved = info);
      await _press(tester, shortened);
      await _press(tester, _save);
      expect(saved!.sheetBookNamesShortened, isFalse);
    });

    testWidgets('it opens as the work keeps it, and saves that untouched', (
      tester,
    ) async {
      TimesheetInfo? saved;
      await _openWindow(
        tester,
        TimesheetInfo.empty.copyWith(sheetBookNamesShortened: false),
        (info) => saved = info,
      );
      await _press(tester, _save);
      expect(saved!.sheetBookNamesShortened, isFalse);
    });
  });
}
