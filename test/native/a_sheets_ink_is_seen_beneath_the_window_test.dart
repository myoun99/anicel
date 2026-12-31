import 'dart:math' as math;
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kTertiaryButton;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/app_input_settings.dart';
import 'package:anicel/src/models/camera_pose.dart';
import 'package:anicel/src/native/beneath_the_window.dart' show PlaceBeneath;
import 'package:anicel/src/ui/brush/brush_tool_state.dart' show CanvasTool;
import 'package:anicel/src/ui/editor_workspace.dart';
import 'package:anicel/src/ui/panels/editor_panel_tabs.dart';
import 'package:anicel/src/ui/playback/frame_picture_view.dart'
    show LiveCelScreen, PaperUnderInkBoundary;

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/an_app_on_the_glass.dart';

/// 🚨★★★A SHEET'S HANDWRITING IS SEEN BENEATH THE WINDOW AS A CANVAS'S
/// STROKE IS, AND LOOKS AS IN THE APP'S OWN FRAMES: on the timesheet, the
/// conte and the cut envelope alike, the picture seen there is the ink over
/// the sheet's paper, pixel for pixel what the app draws.
///
/// 🔬검증/맥 2026-12-30 (card handwriting-on-a-sheets-paper-is-seen-in-the-
/// apps-frames): of the steps drawn on an iPad's timesheet 0 of 95 were seen
/// beneath the window, on a conte's paper 1 of 47.
void main() {
  opensTheEnginesScreens();

  /// More of the app's frames than a picture takes to come to rest and have
  /// its paper taken.
  const rest = 20;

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

  for (final (tab, prefix, along) in const [
    (EditorWorkspace.timesheetTabId, 'timesheet', Alignment.center),
    // Off the picture, which takes the pen for its cut's cel.
    (EditorWorkspace.conteTabId, 'conte', Alignment(0.6, 0)),
    (EditorWorkspace.envelopeTabId, 'envelope', Alignment.center),
  ]) {
    testWidgets('🎯the $prefix', (tester) async {
      Future<Map<String, Photo>> photos({required bool beneath}) async {
        final app = await aSheetDrawnOn(
          tester,
          tab: tab,
          prefix: prefix,
          beneath: beneath,
        );
        final at = onItsInk(tester, prefix, along);
        final taken = <String, Photo>{};
        final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
        await pen.addPointer(location: at);
        await pen.moveTo(at + const Offset(1, 0));
        await app.inRealTime(rest);
        taken['at rest'] = await app.photo();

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
        time += const Duration(seconds: 1);
        await pen.down(at, timeStamp: time);
        for (var move = 0; move < 4; move += 1) {
          time += const Duration(milliseconds: 16);
          await pen.moveBy(const Offset(3, 1), timeStamp: time);
          await tester.idle();
        }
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
      await app.inRealTime(rest);
      final (:place, :width, :pixels) = app.beneathNow!;
      expect(
        Rect.fromLTWH(
          place.x.toDouble(),
          place.y.toDouble(),
          width.toDouble(),
          pixels.length / 4 / width,
        ).contains(on),
        isTrue,
        reason: '$said: the pen is on the picture beneath',
      );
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
      final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
      await pen.addPointer(location: at);
      await pen.moveTo(at + const Offset(1, 0));
      await app.inRealTime(rest);

      Future<void> twice(String said) async {
        await app.frames(3);
        taken['$said, at once'] = await app.photo();
        final before = app.putBeneath;
        await app.inRealTime(rest);
        taken['$said, at rest'] = await app.photo();
        expect(
          app.putBeneath > before,
          beneath,
          reason: '$said: beneath again, with the paper as it is now',
        );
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

  testWidgets('🎯paper that changes as a picture of it is taken is taken '
      'again', (tester) async {
    final app = await aSheetDrawnOn(
      tester,
      tab: EditorWorkspace.timesheetTabId,
      prefix: 'timesheet',
      beneath: true,
    );
    final at = onItsInk(tester, 'timesheet', Alignment.center);
    final pen = await tester.createGesture(kind: PointerDeviceKind.stylus);
    await pen.addPointer(location: at);
    addTearDown(pen.removePointer);
    await pen.moveTo(at + const Offset(1, 0));
    await app.inRealTime(rest);
    var frame = 3;
    Future<void> change() async {
      app.session.selectFrameIndex(frame += 1);
      app.session.createDrawingAtCurrentFrame();
      await app.frames(1);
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
      await app.inRealTime(rest);
      expect(app.putBeneath, greaterThan(before), reason: '$since frames on');
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}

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
