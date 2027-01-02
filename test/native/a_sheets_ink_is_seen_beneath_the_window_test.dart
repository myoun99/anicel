import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kTertiaryButton;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuScreen;

import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/app_language.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/models/sheet_memo_side.dart';
import 'package:anicel/src/native/beneath_the_window.dart' show PlaceBeneath;
import 'package:anicel/src/ui/brush/brush_tool_state.dart' show CanvasTool;
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart'
    show FramePictureView, LiveCelScreen, PaperUnderInkBoundary;

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/an_app_on_the_glass.dart';
import '../helpers/settle_async.dart';

/// 🚨★★★A SHEET'S HANDWRITING IS SEEN BENEATH THE WINDOW AS A CANVAS'S
/// STROKE IS, AND LOOKS AS IN THE APP'S OWN FRAMES: on the timesheet, the
/// conte and the cut envelope alike, the picture seen there is the ink over
/// the sheet's paper, pixel for pixel what the app draws — and so is a
/// conte's own picture, drawn into on its page: 🗣️유저 2027-01-01 (F-778)
/// 「콘티용지패널에서 그림칸안에 그릴때, 일반 캔버스에서 그릴때보다
/// 느린거같은데 … 그만큼 동일하게 빨라야할거같은데.」
///
/// 🔬검증/맥 2026-12-30 (card handwriting-on-a-sheets-paper-is-seen-in-the-
/// apps-frames): of the steps drawn on an iPad's timesheet 0 of 95 were seen
/// beneath the window, on a conte's paper 1 of 47.
void main() {
  opensTheEnginesScreens();

  /// More of the app's frames than a picture takes to come to rest, the
  /// engine through with each at once.
  const rest = 20;

  /// The app's frames till a picture [isUp] beneath the window, where it is
  /// seen [beneath] — and a few more, so that what comes after finds it at
  /// rest; [rest] of them where it is not.
  ///
  /// ⚠️Till it is there, not for so many frames: what is put there has its
  /// paper drawn, read back and laid first, which takes the real time the
  /// machine gives it. ↩️Twenty frames, and on a machine busy with the other
  /// tests a stroke began before its picture was there (2027-01-01).
  Future<void> till(
    AppOnTheGlass app, {
    required bool beneath,
    required bool Function() isUp,
  }) async {
    for (var round = 0; beneath && round < 500 && !isUp(); round += 1) {
      await app.inRealTime(1);
    }
    expect(!beneath || isUp(), isTrue, reason: '⛔premise: it comes to rest');
    await app.inRealTime(beneath ? 3 : rest);
  }

  /// Whether what is seen beneath is over [at], and elsewhere than [was].
  bool Function() anotherOver(
    AppOnTheGlass app,
    Offset at, {
    required PlaceBeneath? was,
  }) => () => switch (app.beneathNow) {
    final now? => now.place != was && _rectOf(now).contains(at),
    null => false,
  };

  /// The app with [tab]'s sheet up and its brush on.
  Future<AppOnTheGlass> aSheetDrawnOn(
    WidgetTester tester, {
    required String tab,
    required String prefix,
    required bool beneath,
  }) async {
    final app = await AppOnTheGlass.open(
      tester,
      beneath: beneath,
      forAPhoto: true,
    );
    // A conte's cell with no block takes the pen then (`_refusalFor`).
    final settings = AppInput.settings.value;
    addTearDown(() => AppInput.settings.value = settings);
    AppInput.settings.value = settings.copyWith(autoCreateFrameOnDraw: true);
    tester
        .widgetList<EditorPanelTabs>(find.byType(EditorPanelTabs))
        .firstWhere((host) => host.tabs.any((shown) => shown.id == tab))
        .onTabSelected(tab);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(ValueKey<String>('$prefix-brush-toggle-button')),
    );
    await tester.pumpAndSettle();
    await app.inRealTime(4);
    // The canvas's picture is there till the pen comes over another.
    await till(app, beneath: beneath, isUp: () => app.beneathNow != null);
    return app;
  }

  /// The place [along] the first window of [prefix]'s ink that is on screen.
  Offset onItsInk(WidgetTester tester, String prefix, Alignment along) {
    final window = _windowsOfInk(prefix);
    expect(window, findsWidgets, reason: '⛔premise: $prefix shows its ink');
    final shown = _shownInk(prefix);
    return along.withinRect(
      tester.getRect(shown).intersect(tester.getRect(window.first)),
    );
  }

  /// Has the sheets print their words in [language]: other paper, and no
  /// edit, which would land the stroke in hand
  /// (`HistoryManager.onBeforeAnEdit`).
  void printsIn(AppOnTheGlass app, AppLanguage language) {
    final settings = app.session.languageSettings;
    settings.value = settings.value.copyWith(notationLanguage: language);
  }

  /// The middle of the first picture of the conte's page.
  Offset onItsPicture(WidgetTester tester) {
    final picture = find.byWidgetPredicate(
      (widget) => widget is FramePictureView && widget.print != null,
    );
    expect(picture, findsWidgets, reason: '⛔premise: a picture is live');
    return tester.getCenter(picture.first);
  }

  for (final (said, tab, prefix, along) in const [
    ('timesheet', EditorWorkspace.timesheetTabId, 'timesheet', Alignment.center),
    // Off the picture, which takes the pen for its cut's cel.
    ('conte', EditorWorkspace.conteTabId, 'conte', Alignment(0.6, 0)),
    ('conte\'s picture', EditorWorkspace.conteTabId, 'conte', null),
    ('envelope', EditorWorkspace.envelopeTabId, 'envelope', Alignment.center),
  ]) {
    testWidgets('🎯the $said', (tester) async {
      Future<Map<String, Photo>> photos({required bool beneath}) async {
        final app = await aSheetDrawnOn(
          tester,
          tab: tab,
          prefix: prefix,
          beneath: beneath,
        );
        final at = along == null
            ? onItsPicture(tester)
            : onItsInk(tester, prefix, along);
        final taken = <String, Photo>{};
        final was = app.beneathNow?.place;
        final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
        await pen.addPointer(location: at);
        await pen.moveTo(at + const Offset(1, 0));
        await till(
          app,
          beneath: beneath,
          isUp: anotherOver(app, at, was: was),
        );
        taken['at rest'] = await app.photo();

        // ↩️It came back into the app's frames and went beneath again, and
        // so on for as long as nobody did anything: a stroke begun meanwhile
        // was seen in the app's frames (2027-01-01).
        final up = app.putBeneath;
        await app.inRealTime(2 * rest);
        expect(app.putBeneath, up, reason: 'left alone, it stays');

        final before = app.putBeneath;
        var time = const Duration(seconds: 1);
        await pen.down(at, timeStamp: time);
        for (var move = 0; move < 4; move += 1) {
          time += const Duration(milliseconds: 16);
          await pen.moveBy(const Offset(3, 1), timeStamp: time);
          await tester.idle();
        }
        expect(
          app.putBeneath > before,
          beneath,
          reason: 'a stroke is seen in no frame of the app\'s',
        );
        await app.frames(2);
        taken['a stroke in hand'] = await app.photo();
        await pen.up();
        await app.frames(4);
        taken['landed'] = await app.photo();
        await app.inRealTime(rest);
        taken['at rest again'] = await app.photo();

        app.tool = app.tool.copyWith(tool: CanvasTool.eraser, size: 12);
        await app.inRealTime(rest);
        final beforeErasing = app.putBeneath;
        time += const Duration(seconds: 1);
        await pen.down(at, timeStamp: time);
        for (var move = 0; move < 4; move += 1) {
          time += const Duration(milliseconds: 16);
          await pen.moveBy(const Offset(3, 1), timeStamp: time);
          await tester.idle();
        }
        expect(
          app.putBeneath > beforeErasing,
          beneath,
          reason: 'nor is the next, once it landed',
        );
        await app.frames(2);
        taken['an eraser in hand'] = await app.photo();
        await pen.up();
        await app.inRealTime(rest);
        taken['erased'] = await app.photo();
        await pen.removePointer();
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        return taken;
      }

      final inTheApp = await photos(beneath: false);
      final underIt = await photos(beneath: true);
      for (final said in inTheApp.keys) {
        final (:whole, :halfClear) = _apart(inTheApp[said]!, underIt[said]!);
        expect(whole, 0, reason: said);
        // The panel's rounded corners, a few pixels each: its paper lies in
        // the app's picture too, under the hole, and is seen there twice.
        expect(halfClear, lessThan(40), reason: said);
      }
      expect(
        _apart(inTheApp['at rest']!, inTheApp['a stroke in hand']!).whole,
        greaterThan(10),
        reason: '⛔premise: the stroke is in the photo',
      );
      expect(
        _apart(inTheApp['at rest again']!, inTheApp['an eraser in hand']!).whole,
        greaterThan(5),
        reason: '⛔premise: the eraser is in the photo',
      );
    });
  }

  // 🗣️관제 2027-01-01: that it comes, and that no picture on the way is
  // without the line, is this test's; how soon it comes is a device's to say
  // (card F-778's four places).
  for (final (said, tab, prefix, along) in const [
    ('a sheet', EditorWorkspace.timesheetTabId, 'timesheet', Alignment.center),
    ("a conte's picture", EditorWorkspace.conteTabId, 'conte', null),
  ]) {
    testWidgets('🎯a stroke begun as the pen comes over $said is seen in '
        'every picture on the way beneath, and there', (tester) async {
      final madeBefore = GpuScreen.debugMade;
      final app = await aSheetDrawnOn(
        tester,
        tab: tab,
        prefix: prefix,
        beneath: true,
      );
      final at = along == null
          ? onItsPicture(tester)
          : onItsInk(tester, prefix, along);
      final begun = Rect.fromCenter(center: at, width: 3, height: 3);
      final was = app.beneathNow?.place;
      final isUp = anotherOver(app, at, was: was);
      final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
      await pen.addPointer(location: at);
      addTearDown(pen.removePointer);
      await pen.moveTo(at);
      await app.frames(1);
      final bare = await app.photo();
      var time = const Duration(seconds: 1);
      await pen.down(at, timeStamp: time);
      var (onTheWay, there) = (0, 0);
      for (var move = 0; move < 500 && there < 4; move += 1) {
        time += const Duration(milliseconds: 16);
        // To and fro, for as long as it takes.
        await pen.moveBy(Offset(move % 24 < 12 ? 3 : -3, 1), timeStamp: time);
        await app.inRealTime(1);
        // The brush's ring is over where it began till it is this far.
        if (move < 4) {
          continue;
        }
        isUp() ? there += 1 : onTheWay += 1;
        expect(
          _apart(bare, await app.photo(), within: begun).whole,
          greaterThan(0),
          reason: 'gone at move $move, ${isUp() ? 'beneath' : 'on the way'}',
        );
      }
      expect(there, 4, reason: 'it goes beneath with the line in the hand');

      if (along != null) {
        // Its words in another language meanwhile, and back, the paper is
        // taken again with the pen still down.
        final language = app.session.languageSettings.value.notationLanguage;
        expect(language, isNot(AppLanguage.en), reason: '⛔premise');
        addTearDown(() => printsIn(app, language));
        for (final other in [AppLanguage.en, language]) {
          printsIn(app, other);
          await app.frames(3);
          final changed = app.putBeneath;
          for (
            var move = 0;
            move < 500 && app.putBeneath < changed + 4;
            move += 1
          ) {
            time += const Duration(milliseconds: 16);
            await pen.moveBy(
              Offset(move % 24 < 12 ? 3 : -3, 0),
              timeStamp: time,
            );
            await app.inRealTime(1);
          }
          expect(
            app.putBeneath,
            greaterThanOrEqualTo(changed + 4),
            reason: 'with the paper as it is now',
          );
        }
      }
      await pen.up();
      for (var frame = 0; frame < 4; frame += 1) {
        await app.frames(1);
        expect(
          _apart(bare, await app.photo(), within: begun).whole,
          greaterThan(0),
          reason: 'gone ${frame + 1} frames after the pen lifted',
        );
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      // A panel's shot of the page drawn on may be on its way still, and
      // holds the picture it is taken of till it is through.
      await settleAsync(
        tester,
        () => GpuScreen.debugUnfreedSince(madeBefore).isEmpty,
      );
    });
  }

  // 🗣️유저: 「남긴다 — 거둬 간 자리까지 그린 획을 그대로 착지」, 「하나하나가
  // 소중하니까」 — and 2027-01-02, that the line ends where the other hand
  // pressed (card a-stroke-is-lost-when-a-layer-or-a-row-is-added-under-it-
  // Q1, a).
  testWidgets('🚨an edit under the pen, which changes the paper, takes none of '
      'the ink a stroke on a sheet has laid, and ends it', (tester) async {
    final app = await aSheetDrawnOn(
      tester,
      tab: EditorWorkspace.timesheetTabId,
      prefix: 'timesheet',
      beneath: true,
    );
    final cut = app.session.activeCutOrNull!.id;
    void note(String said) => app.session.cutVerbs.updateCutNote(
      cutId: cut,
      side: SheetMemoSide.left,
      note: said,
    );
    const moved = Offset(36, 12);
    Rect spot(Offset at) => Rect.fromCenter(center: at, width: 3, height: 3);
    final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
    final beside = onItsInk(tester, 'timesheet', const Alignment(-0.8, 0));
    await pen.addPointer(location: beside);
    addTearDown(pen.removePointer);
    await pen.moveTo(beside);
    await app.inRealTime(rest);
    final bare = await app.photo();
    note('again');
    await app.inRealTime(rest);
    final noted = await app.photo();
    expect(
      _apart(bare, noted).whole,
      greaterThan(0),
      reason: '⛔premise: the paper shows the edit',
    );
    // ⛔premise: a line of it somewhere that the edit leaves as it was.
    final at = [0.0, 0.3, 0.6, -0.3, -0.6]
        .map((down) => onItsInk(tester, 'timesheet', Alignment(-0.2, down)))
        .firstWhere(
          (at) => [0.0, 1.0, 1.9].every(
            (far) =>
                _apart(bare, noted, within: spot(at + moved * far)).whole == 0,
          ),
        );
    final laid = {
      'where it began': spot(at),
      'where it had gone to': spot(at + moved),
    };
    note('');
    await app.inRealTime(rest);

    var time = const Duration(seconds: 1);
    await pen.moveTo(at);
    await pen.down(at, timeStamp: time);
    Future<void> goesOn() async {
      for (var move = 0; move < 12; move += 1) {
        time += const Duration(milliseconds: 16);
        await pen.moveBy(moved / 12, timeStamp: time);
        await app.inRealTime(1);
      }
    }

    Future<void> standsThere(String when) async {
      final now = await app.photo();
      for (final MapEntry(key: where, value: place) in laid.entries) {
        expect(
          _apart(bare, now, within: place).whole,
          greaterThan(0),
          reason: '$when: $where',
        );
      }
    }

    await goesOn();
    note('again');
    await app.frames(3);
    await goesOn();
    await standsThere('the pen still down');
    await pen.up();
    for (var frame = 0; frame < 4; frame += 1) {
      await app.frames(1);
      await standsThere('${frame + 1} frames after the pen lifted');
    }
    await pen.moveTo(beside);
    await app.inRealTime(rest);
    await standsThere('at rest');
    expect(
      _apart(bare, await app.photo(), within: spot(at + moved * 1.9)).whole,
      0,
      reason: 'no ink past the edit',
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('a conte\'s ink over a picture\'s pasteboard stays in the '
      'app\'s frames: a live picture is in no picture of the paper', (
    tester,
  ) async {
    final app = await aSheetDrawnOn(
      tester,
      tab: EditorWorkspace.conteTabId,
      prefix: 'conte',
      beneath: true,
    );
    final centre = app.session.camera.cameraPoseAtCurrentFrame.center;
    app.session.camera.setCameraKeyframeAtCurrentFrame(
      CameraPose(center: centre, scale: 2),
    );
    await app.frames(4);
    final at = onItsInk(tester, 'conte', const Alignment(0.6, 0));
    final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
    await pen.addPointer(location: at);
    addTearDown(pen.removePointer);
    await pen.moveTo(at + const Offset(1, 0));
    await app.inRealTime(rest);
    final before = app.putBeneath;
    var time = const Duration(seconds: 1);
    await pen.down(at, timeStamp: time);
    for (var move = 0; move < 4; move += 1) {
      time += const Duration(milliseconds: 16);
      await pen.moveBy(const Offset(3, 1), timeStamp: time);
      await tester.idle();
    }
    expect(app.putBeneath, before);
    await pen.up();
    // The pictures of the cut the camera moved in are made in real time.
    await app.inRealTime(rest);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('🎯the place beneath is the picture\'s the pen came over last, '
      'the canvas\'s and a sheet\'s', (tester) async {
    final app = await aSheetDrawnOn(
      tester,
      tab: EditorWorkspace.timesheetTabId,
      prefix: 'timesheet',
      beneath: true,
    );
    final onSheet = onItsInk(tester, 'timesheet', Alignment.center);
    PlaceBeneath? was;
    // The canvas lies under the panels as well, the sheet's among them.
    final canvas = tester.getRect(theFramesPicture());
    final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
    await pen.addPointer(location: canvas.center);
    addTearDown(pen.removePointer);

    /// The picture beneath the window, where the pen came over [on] and
    /// stayed, holds that place — and a step drawn there goes beneath.
    var time = const Duration(seconds: 1);
    Future<PlaceBeneath> comesOver(Offset on, String said) async {
      await pen.moveTo(on);
      await till(app, beneath: true, isUp: anotherOver(app, on, was: was));
      final place = was = app.beneathNow!.place;
      final before = app.putBeneath;
      time += const Duration(seconds: 1);
      await pen.down(on, timeStamp: time);
      for (var move = 0; move < 4; move += 1) {
        time += const Duration(milliseconds: 16);
        await pen.moveBy(const Offset(3, 1), timeStamp: time);
        await tester.idle();
      }
      expect(app.putBeneath, greaterThan(before), reason: said);
      expect(app.beneathNow!.place, place, reason: '$said: there still');
      await pen.up();
      await app.frames(4);
      return place;
    }

    final theCanvas = await comesOver(canvas.center, 'the canvas');
    final theSheet = await comesOver(onSheet, 'the sheet');
    expect(theSheet, isNot(theCanvas), reason: 'one place, of two pictures');
    expect(await comesOver(canvas.center, 'the canvas again'), theCanvas);
    expect(await comesOver(onSheet, 'the sheet again'), theSheet);

    // The sheet carried till its ink, cut at its panel's edge, goes on under
    // the canvas's middle.
    final ink = tester.getRect(_shownInk('timesheet').first);
    final way = ink.center.dx > canvas.center.dx
        ? canvas.center.dx - 20 - ink.left
        : canvas.center.dx + 20 - ink.right;
    final hand = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kTertiaryButton,
      pointer: 7,
    );
    await hand.down(onSheet);
    for (var move = 0; move < 8; move += 1) {
      await hand.moveBy(Offset(way / 8, 0));
      await app.frames(1);
    }
    await hand.up();
    await app.frames(2);
    final carried = tester.getRect(_shownInk('timesheet').first);
    expect(carried.contains(canvas.center), isTrue, reason: '⛔premise');
    expect(
      await comesOver(canvas.center, 'the canvas beside the sheet'),
      theCanvas,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('🎯paper that changes under the pen, and a sheet moved under it, '
      'are seen as the app draws them', (tester) async {
    late Rect sheet;
    Future<Map<String, Photo>> photos({required bool beneath}) async {
      final app = await aSheetDrawnOn(
        tester,
        tab: EditorWorkspace.timesheetTabId,
        prefix: 'timesheet',
        beneath: beneath,
      );
      final at = onItsInk(tester, 'timesheet', Alignment.center);
      final taken = <String, Photo>{};
      final was = app.beneathNow?.place;
      final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
      await pen.addPointer(location: at);
      await pen.moveTo(at + const Offset(1, 0));
      await till(app, beneath: beneath, isUp: anotherOver(app, at, was: was));

      Future<void> twice(String said) async {
        await app.frames(3);
        taken['$said, at once'] = await app.photo();
        // Beneath again, with the paper as it is now.
        final before = app.putBeneath;
        await till(
          app,
          beneath: beneath,
          isUp: () => app.putBeneath > before,
        );
        taken['$said, at rest'] = await app.photo();
      }

      app.session.selectFrameIndex(3);
      app.session.createDrawingAtCurrentFrame();
      await twice('another drawing written on the paper');

      final wheel = TestPointer(7, PointerDeviceKind.mouse)..hover(at);
      await tester.sendEventToBinding(wheel.scroll(const Offset(0, 40)));
      // What lies under the ink was taken for where it stood.
      for (var on = 1; on <= 3; on += 1) {
        await app.frames(1);
        taken['the sheet scrolled, $on frames on'] = await app.photo();
      }
      await twice('the sheet scrolled');

      // And carried till its ink begins above the panel, where no paper is
      // laid.
      final hand = await tester.createGesture(
        kind: PointerDeviceKind.mouse,
        buttons: kTertiaryButton,
        pointer: 7,
      );
      await hand.down(at);
      for (var move = 0; move < 6; move += 1) {
        await hand.moveBy(const Offset(-10, -20));
        await app.frames(1);
      }
      await hand.up();
      await app.frames(1);
      expect(
        tester.getRect(_shownInk('timesheet').first).top,
        lessThan(tester.getRect(find.byType(PaperUnderInkBoundary).first).top),
        reason: '⛔premise',
      );
      await twice('the sheet carried past its head');

      // The window on a screen of finer pixels, the sheet standing as it did.
      tester.view.devicePixelRatio = 1.25;
      sheet = tester.getRect(find.byType(PaperUnderInkBoundary).first);
      sheet = Rect.fromLTRB(
        sheet.left * 1.25,
        sheet.top * 1.25,
        sheet.right * 1.25,
        sheet.bottom * 1.25,
      );
      await app.frames(1);
      taken['pixels of another size, a frame on'] = await app.photo();
      await twice('pixels of another size');

      // The mouse that scrolled goes as well: a brush's ring is drawn where one
      // comes, and there still, the next app's would be come already.
      await tester.sendEventToBinding(wheel.removePointer());
      await pen.removePointer();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      return taken;
    }

    final inTheApp = await photos(beneath: false);
    final underIt = await photos(beneath: true);
    for (final said in inTheApp.keys) {
      final (:whole, :halfClear) = _apart(
        inTheApp[said]!,
        underIt[said]!,
        // The brushes' swatches are drawn again for such pixels as well, in
        // real time of their own.
        within:
            said.startsWith('pixels of another size') &&
                !said.endsWith('at rest')
            ? sheet
            : null,
      );
      expect(whole, 0, reason: said);
      expect(halfClear, lessThan(40), reason: said);
    }
    for (final scrolled in ['1 frames on', '2 frames on', 'at rest']) {
      expect(
        _apart(
          inTheApp['another drawing written on the paper, at rest']!,
          inTheApp['the sheet scrolled, $scrolled']!,
        ).whole,
        greaterThan(100),
        reason: '⛔premise: the sheet scrolled, $scrolled',
      );
    }
  });

  for (final drawing in [false, true]) {
    testWidgets('🎯paper that changes as a picture of it is taken is taken '
        'again${drawing ? ', a stroke in hand' : ''}', (tester) async {
      final app = await aSheetDrawnOn(
        tester,
        tab: EditorWorkspace.timesheetTabId,
        prefix: 'timesheet',
        beneath: true,
      );
      final at = onItsInk(tester, 'timesheet', Alignment.center);
      final was = app.beneathNow?.place;
      final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
      await pen.addPointer(location: at);
      addTearDown(pen.removePointer);
      await pen.moveTo(at + const Offset(1, 0));
      await till(app, beneath: true, isUp: anotherOver(app, at, was: was));
      final language = app.session.languageSettings.value.notationLanguage;
      addTearDown(() => printsIn(app, language));
      var (changes, moved) = (language.index, 0);
      var time = const Duration(seconds: 1);
      Future<void> change() async {
        const languages = AppLanguage.values;
        printsIn(app, languages[(changes += 1) % languages.length]);
        await app.frames(1);
      }

      if (drawing) {
        await pen.down(at, timeStamp: time);
      }

      // As long after a change as the next may come: one of them comes as the
      // picture is taken — which stays so while no real time goes by, past the
      // rest the change begins.
      for (var since = 0; since < 10; since += 1) {
        await change();
        await app.inRealTime(since);
        await change();
        await app.frames(rest);
        final before = app.putBeneath;
        if (drawing) {
          for (var move = 0; move < 500 && app.putBeneath == before; move += 1) {
            time += const Duration(milliseconds: 16);
            // To and fro, for as long as it takes.
            await pen.moveBy(
              Offset((moved += 1) % 24 < 12 ? 3 : -3, 0),
              timeStamp: time,
            );
            await app.inRealTime(1);
          }
          expect(
            app.putBeneath,
            greaterThan(before),
            reason: 'the pen still down, changed again after $since',
          );
        } else {
          await till(app, beneath: true, isUp: () => app.putBeneath > before);
        }
      }
      if (drawing) {
        await pen.up();
        await app.inRealTime(rest);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }
}

/// What the picture beneath the window covers of it.
Rect _rectOf(({Uint8List pixels, PlaceBeneath place, int width}) picture) =>
    Rect.fromLTWH(
      picture.place.x.toDouble(),
      picture.place.y.toDouble(),
      picture.width.toDouble(),
      picture.pixels.length / 4 / picture.width,
    );

/// The windows of [prefix]'s ink that are on screen.
Finder _windowsOfInk(String prefix) => find.byWidgetPredicate(
  (widget) => switch (widget.key) {
    ValueKey<String>(:final value) => value.startsWith('$prefix-ink-shown-'),
    _ => false,
  },
);

/// The screen of the first of them.
Finder _shownInk(String prefix) => find.descendant(
  of: _windowsOfInk(prefix).first,
  matching: find.byType(LiveCelScreen),
);

/// How many pixels of [one] and [other] differ by more than a rounding of the
/// app's blend and the engine's: those Flutter drew half clear over what lies
/// beneath, and the others.
({int whole, int halfClear}) _apart(Photo one, Photo other, {Rect? within}) {
  final (a, b) = (one.shot.rgba, other.shot.rgba);
  expect(b.length, a.length);
  var (whole, halfClear) = (0, 0);
  for (var at = 0; at < a.length; at += 4) {
    var apart = 0;
    for (var channel = at; channel < at + 4; channel += 1) {
      apart = math.max(apart, (a[channel] - b[channel]).abs());
    }
    if (apart <= 1 ||
        within != null &&
            !within.contains(
              Offset(
                (at ~/ 4 % one.shot.width).toDouble(),
                (at ~/ 4 ~/ one.shot.width).toDouble(),
              ),
            )) {
      continue;
    }
    if (other.halfClear.contains(at ~/ 4)) {
      halfClear += 1;
    } else {
      whole += 1;
    }
  }
  return (whole: whole, halfClear: halfClear);
}

/// A window as the compositor puts it together ([AppOnTheGlass.photo]).
typedef Photo = ({Shot shot, Set<int> halfClear});
