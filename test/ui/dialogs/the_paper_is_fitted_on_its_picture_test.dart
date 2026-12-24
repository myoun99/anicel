import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/sheet_form_fitting.dart';
import 'package:anicel/src/models/sheet_paper.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/user_sheet_form.dart';
import 'package:anicel/src/native/lost_screen.dart';
import 'package:anicel/src/services/sheet_form_library.dart';
import 'package:anicel/src/services/sheet_form_library_service.dart';
import 'package:anicel/src/ui/dialogs/sheet_form_fit_overlay.dart';
import 'package:anicel/src/ui/dialogs/sheet_form_fitting_window.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:anicel/src/ui/widgets/panel_flyout.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/models/timesheet_info.dart';

import '../../helpers/a_company_paper.dart';
import '../../helpers/settle_async.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/the_file_itself.dart';

/// 🗣️I-197-Q4 (유저 2026-12-09): 「그림대로」 — 「서식 맞추기」: a company's
/// picture under our cells, its handles dragged onto its own, the bars
/// beside it lit by the handle held, and the page kept at the paper's
/// pixels.
void main() {
  late Directory room;
  late SheetFormLibrary papers;
  late String scan;

  setUp(() {
    room = Directory.systemTemp.createTempSync('anicel_paper_fit_');
    papers = SheetFormLibrary(
      service: SheetFormLibraryService(directoryPath: '${room.path}/forms'),
    );
    scan = '${room.path}/OO 스튜디오 타임시트.png';
    File(scan).writeAsBytesSync(
      img.encodePng(img.Image(width: 120, height: 170)),
    );
  });
  tearDown(() {
    papers.dispose();
    deleteTempQuietly(room);
  });

  /// The window open on [scan], fitted from [form] where given — asked
  /// [whileOpening] once it stands, its file still opening.
  Future<void> open(
    WidgetTester tester, {
    UserSheetForm? form,
    void Function()? whileOpening,
    Size screen = const Size(1400, 1000),
  }) async {
    await tester.binding.setSurfaceSize(screen);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showSheetFormFitting(
                context,
                papers: papers,
                fitting: (hold: theFileItself, notation: AppLanguage.ko),
                source: scan,
                sourceName: 'OO 스튜디오 타임시트',
                form: form,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    whileOpening?.call();
    expect(
      await settleAsync(tester, () => find.byKey(_picture).evaluate().isNotEmpty &&
          _pictureOf(tester) != null),
      isTrue,
      reason: 'the page is made the paper\'s picture',
    );
  }

  // 🗣️H92-Q1 「자리는 남기고 비운다」 · a-still-picture-preview-shows-no-
  // playbar-Q2 「빈 자리로 남긴다」. ↩️No turner stood while the file
  // opened: it came with the file, and the paper's place shrank under it.
  testWidgets('the page turner\'s place stands while the file opens, as '
      'tall as once it is open', (tester) async {
    final band = find.byKey(const ValueKey<String>('canvas-transport'));
    double? opening;
    await open(
      tester,
      whileOpening: () {
        expect(_pictureOf(tester), isNull, reason: '⛔premise: opening');
        expect(band, findsOneWidget);
        opening = tester.getSize(band).height;
      },
    );
    expect(tester.getSize(band).height, opening);
  });

  testWidgets('a new paper starts as the viewer\'s A3 sheet — its numbers '
      'beside the picture, the picture at the A3 paper\'s pixels', (
    tester,
  ) async {
    await open(tester);
    expect(_bar(tester, SheetFormNumber.left).value, 9);
    expect(_bar(tester, SheetFormNumber.top).value, 96);
    expect(_bar(tester, SheetFormNumber.actions).value, 7);
    expect(_bar(tester, SheetFormNumber.row).value, 4.25);
    final picture = _pictureOf(tester)!;
    final a3 = SheetPaper.timesheet.pixelSize;
    expect((picture.width, picture.height), (a3.width, a3.height));
  });

  // 🗣️the-import-windows-list-is-narrow-on-an-upright-phone-Q1 (유저
  // 2026-12-24): 「앞으로 이렇게 공간부족해서 미리보기옮길땐 위쪽이 규칙」.
  testWidgets('🎯an upright phone has the picture above its numbers', (
    tester,
  ) async {
    await open(tester, screen: const Size(412, 915));
    final picture = tester.getRect(
      find.byKey(const ValueKey<String>('canvas-transport')),
    );
    final name = tester.getRect(
      find.byKey(const ValueKey<String>('sheet-form-fitting-name')),
    );
    expect(name.top, greaterThan(picture.bottom));
    expect(picture.width, greaterThan(412 * 0.7));
  });

  testWidgets('a handle held lights the bars it moves, and only those; let '
      'go, every bar is grey again', (tester) async {
    await open(tester);
    final press = await tester.startGesture(
      tester.getCenter(_handle(SheetFormHandle.lastRow)),
    );
    await tester.pump();
    final lit = {
      for (final number in SheetFormNumber.values)
        if (_bar(tester, number).restingAccent == null) number,
    };
    expect(lit, SheetFormHandle.lastRow.changes);
    await press.up();
    await tester.pump();
    expect([
      for (final number in SheetFormNumber.values)
        if (_bar(tester, number).restingAccent == null) number,
    ], isEmpty);
  });

  testWidgets('a corner dragged moves the body on the picture by as much as '
      'the pointer went, read through the view', (tester) async {
    await open(tester);
    final before = tester.getCenter(_handle(SheetFormHandle.corner));
    final press = await tester.startGesture(before);
    // In two moves: each goes from the press, not from the last move.
    await press.moveBy(const Offset(15, 20));
    await tester.pump();
    await press.moveBy(const Offset(15, 20));
    await tester.pump();
    await press.up();
    await tester.pump();
    final after = tester.getCenter(_handle(SheetFormHandle.corner));
    expect(after.dx - before.dx, closeTo(30, 1));
    expect(after.dy - before.dy, closeTo(40, 1));
    expect(_bar(tester, SheetFormNumber.left).value, greaterThan(9));
    expect(_bar(tester, SheetFormNumber.top).value, greaterThan(96));
  });

  testWidgets('🗣️the sample cut is printed over the picture in the sheet\'s '
      'language, and follows the numbers (I-197-Q4: 「미리보기로 액션란 '
      'se란 카메라란같은곳에 써줘서 알기쉽게하기」)', (tester) async {
    await open(tester);
    SheetFormSamplePainter painter() =>
        tester.widget<CustomPaint>(find.byKey(_sample)).painter!
            as SheetFormSamplePainter;
    List<TimesheetColumn> cels() => [
      for (final column in painter().sheet.columns)
        if (column.kind == TimesheetColumnKind.cel) column,
    ];
    final se = painter().sheet.columns.firstWhere(
      (column) => column.kind == TimesheetColumnKind.se,
    );
    expect(se.cells[11].label, contains('대사'), reason: 'ko, as opened');

    _bar(tester, SheetFormNumber.cells).onChanged!(6);
    await tester.pump();
    expect(cels(), hasLength(6), reason: 'a column added is a column filled');

    // It paints: the values land on the paper as ink.
    final recorder = ui.PictureRecorder();
    final size = tester.getSize(find.byKey(_sample));
    painter().paint(Canvas(recorder), size);
    final inked = await tester.runAsync(() async {
      final image = await recorder.endRecording().toImage(
        size.width.ceil(),
        size.height.ceil(),
      );
      final bytes = (await image.toByteData())!;
      image.dispose();
      var count = 0;
      for (var at = 3; at < bytes.lengthInBytes; at += 4) {
        if (bytes.getUint8(at) != 0) {
          count += 1;
        }
      }
      return count;
    });
    expect(inked, greaterThan(0));
  });

  testWidgets('the screen standing again in a context made anew makes the '
      'page\'s picture again — the one made in the context that went draws '
      'empty', (tester) async {
    addTearDown(LostScreen.debugForget);
    await open(tester);
    final before = _pictureOf(tester);
    LostScreen.debugStandAgain((
      reason: 0x300E,
      seenAt: DateTime(2026, 12, 10, 7, 30),
      by: ScreenGoneBy.engine,
    ));
    expect(
      await settleAsync(
        tester,
        () => !identical(_pictureOf(tester), before) &&
            _pictureOf(tester) != null,
      ),
      isTrue,
      reason: 'a new picture, made in the new context',
    );
  });

  testWidgets('the memo\'s size handle, held, lights its bars and sizes it '
      'by as much as the pointer went', (tester) async {
    await open(tester);
    final width = _bar(tester, SheetFormNumber.memoWidth).value;
    final height = _bar(tester, SheetFormNumber.memoHeight).value;
    final press = await tester.startGesture(
      tester.getCenter(_handle(SheetFormHandle.memoSize)),
    );
    await tester.pump();
    expect({
      for (final number in SheetFormNumber.values)
        if (_bar(tester, number).restingAccent == null) number,
    }, SheetFormHandle.memoSize.changes);
    await press.moveBy(const Offset(30, 20));
    await tester.pump();
    await press.up();
    await tester.pump();
    expect(_bar(tester, SheetFormNumber.memoWidth).value, greaterThan(width));
    expect(
      _bar(tester, SheetFormNumber.memoHeight).value,
      greaterThan(height),
    );
  });

  testWidgets('the memo\'s place is outlined between its two handles', (
    tester,
  ) async {
    await open(tester);
    final lines = find.byWidgetPredicate(
      (widget) => widget is CustomPaint && widget.painter is SheetFormFitLines,
    );
    final origin = tester.getTopLeft(lines);
    final from = tester.getCenter(_handle(SheetFormHandle.memoCorner)) - origin;
    final to = tester.getCenter(_handle(SheetFormHandle.memoSize)) - origin;
    expect((to - from).distance, greaterThan(10), reason: 'a place of a size');
    bool near(Offset a, Offset b) => (a - b).distance < 0.5;
    expect(
      tester.renderObject(lines),
      paints..something(
        (method, arguments) =>
            method == #drawRect &&
            near((arguments.first as Rect).topLeft, from) &&
            near((arguments.first as Rect).bottomRight, to),
      ),
    );
  });

  testWidgets('🗣️a header box\'s edge, held, lights that box\'s width alone; '
      'a box takes the value picked; boxes are added and taken away '
      '(I-197-Q5: 「칸 경계를 끌어 맞추고 칸마다 들어갈 값을 고른다」)', (
    tester,
  ) async {
    await open(tester);
    Set<String> lit() => {
      for (final slider in tester.widgetList<FieldSlider>(
        find.byType(FieldSlider),
      ))
        if (slider.restingAccent == null)
          (slider.key! as ValueKey<String>).value,
    };
    final press = await tester.startGesture(
      tester.getCenter(find.byKey(const ValueKey('sheet-form-handle-box2'))),
    );
    await tester.pump();
    expect(lit(), {'sheet-form-fitting-info.2.width'});
    await press.up();
    await tester.pump();

    Finder fields() => find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          RegExp(
            r'^sheet-form-fitting-box\d+-field$',
          ).hasMatch((widget.key! as ValueKey<String>).value),
    );
    final boxes = fields().evaluate().length;
    expect(boxes, greaterThan(2), reason: 'the viewer\'s header, to start');

    final field = find.byKey(const ValueKey('sheet-form-fitting-box0-field'));
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('sheet-form-fitting-box0-none')),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<PanelFlyoutButton>(field).label,
      AppText.strings.sheetFieldNone,
      reason: 'a box may take none of our values',
    );
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sheet-form-fitting-box0-cut')));
    await tester.pumpAndSettle();
    expect(
      tester.widget<PanelFlyoutButton>(field).label,
      AppText.strings.sheetField(TimesheetHeaderField.cut),
    );

    final add = find.byKey(const ValueKey('sheet-form-fitting-box-add'));
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pump();
    expect(fields(), findsNWidgets(boxes + 1));
    expect(
      find.byKey(ValueKey('sheet-form-handle-box$boxes')),
      findsOneWidget,
      reason: 'a grip for the box added',
    );
    String label(int box) => tester
        .widget<PanelFlyoutButton>(
          find.byKey(ValueKey('sheet-form-fitting-box$box-field')),
        )
        .label;
    final third = label(2);
    final remove = find.byKey(const ValueKey('sheet-form-fitting-box1-remove'));
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pump();
    expect(fields(), findsNWidgets(boxes));
    expect(
      (label(0), label(1)),
      (AppText.strings.sheetField(TimesheetHeaderField.cut), third),
      reason: 'the second box taken away, the third closes up',
    );
  });

  testWidgets('where two handles stand at one point — the memo and the logo '
      'of a paper that has neither — a press takes the earlier', (
    tester,
  ) async {
    await open(tester, form: aCompanyPaper.form);
    expect(
      tester.getCenter(_handle(SheetFormHandle.memoCorner)),
      tester.getCenter(_handle(SheetFormHandle.logoSize)),
      reason: 'premise: one point',
    );
    final press = await tester.startGesture(
      tester.getCenter(_handle(SheetFormHandle.logoSize)),
    );
    await tester.pump();
    expect({
      for (final number in SheetFormNumber.values)
        if (_bar(tester, number).restingAccent == null) number,
    }, SheetFormHandle.memoCorner.changes);
    await press.up();
  });

  testWidgets('a press beside the handles moves the view, not the numbers', (
    tester,
  ) async {
    await open(tester);
    final before = tester.getCenter(_handle(SheetFormHandle.corner));
    final press = await tester.startGesture(before + const Offset(-60, -60));
    await press.moveBy(const Offset(30, 40));
    await press.up();
    await tester.pumpAndSettle();
    expect(_bar(tester, SheetFormNumber.left).value, 9);
    expect(_bar(tester, SheetFormNumber.top).value, 96);
  });

  testWidgets('saving keeps the paper on this device — its name, its '
      'numbers and the page at its paper\'s pixels', (tester) async {
    await open(tester);
    _bar(tester, SheetFormNumber.cells).onChanged!(6);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sheet-form-fitting-save-button')));
    expect(
      await settleAsync(tester, () => papers.forms.isNotEmpty),
      isTrue,
    );
    final kept = papers.forms.single;
    expect(kept.name, 'OO 스튜디오 타임시트');
    expect(kept.cellsColAmount, 6);
    final bytes = (await tester.runAsync(() => papers.pictureOf(kept)))!;
    final decoded = img.decodePng(bytes)!;
    final a3 = SheetPaper.timesheet.pixelSize;
    expect((decoded.width, decoded.height), (a3.width, a3.height));
    expect(find.byKey(_window), findsNothing, reason: 'the window closed');
  });

  testWidgets('a save that failed leaves the window standing, and may be '
      'asked for again', (tester) async {
    papers.dispose();
    papers = _FailsOnce(
      service: SheetFormLibraryService(directoryPath: '${room.path}/forms'),
    );
    await open(tester);
    final failed = <Object>[];
    Future<void> save() => runZonedGuarded(
      () => tester.tap(
        find.byKey(const ValueKey('sheet-form-fitting-save-button')),
      ),
      (error, _) => failed.add(error),
    )!;

    await save();
    expect(await settleAsync(tester, () => failed.isNotEmpty), isTrue);
    expect(failed, [isA<FileSystemException>()]);
    expect(find.byKey(_window), findsOneWidget);

    await save();
    expect(
      await settleAsync(tester, () => papers.forms.isNotEmpty),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(_window), findsNothing, reason: 'the window closed');
  });

  testWidgets('another paper format makes the page that paper\'s picture', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('sheet-form-fitting-paper')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sheet-form-fitting-paper-jisB4')));
    final b4 = const SheetPaper(SheetPaperFormat.jisB4, dpi: 150).pixelSize;
    expect(
      await settleAsync(
        tester,
        () => _pictureOf(tester)?.width == b4.width,
      ),
      isTrue,
    );
    expect(_pictureOf(tester)!.height, b4.height);
  });
}

/// A device whose disk is full as the first paper is kept.
class _FailsOnce extends SheetFormLibrary {
  _FailsOnce({required super.service});

  bool _failed = false;

  @override
  Future<UserSheetForm> keep(UserSheetForm form, {Uint8List? picture}) async {
    if (!_failed) {
      _failed = true;
      throw const FileSystemException('no room');
    }
    return super.keep(form, picture: picture);
  }
}

const _window = ValueKey<String>('sheet-form-fitting-window');
const _picture = ValueKey<String>('sheet-form-fitting-picture');

const _sample = ValueKey<String>('sheet-form-fitting-sample');

FieldSlider _bar(WidgetTester tester, SheetFormNumber number) =>
    tester.widget<FieldSlider>(
      find.byKey(ValueKey<String>('sheet-form-fitting-${number.key}')),
    );

Finder _handle(SheetFormHandle handle) =>
    find.byKey(ValueKey<String>('sheet-form-handle-${handle.name}'));

ui.Image? _pictureOf(WidgetTester tester) =>
    (tester.widget<CustomPaint>(find.byKey(_picture)).painter!
            as SheetFormPicturePainter)
        .picture;
