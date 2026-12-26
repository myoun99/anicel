import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/stage_planes.dart';
import 'package:anicel/src/ui/canvas/paper_background.dart'
    show absentPlaneDark, absentPlaneLight;

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/an_app_on_the_glass.dart';
import '../helpers/panel_finders.dart' show visibleCanvasPoint;

/// 🚨★★★THE WINDOW LOOKS THE SAME WHICHEVER WAY THE CANVAS IS SEEN: put
/// together as the compositor does, what the app draws over the canvas seen
/// beneath it is, pixel for pixel, the app with the canvas in its own
/// frames — while a stroke is in hand, and once it landed.
///
/// 🗣️유저 2026-12-23 (card the-backdrop-is-black-while-the-canvas-is-seen-
/// beneath-the-window): 「줌인/아웃하면 페이스트보드 밖? 배경쪽이 밝아졋다가
/// 선 그리기 시작하면 다시 정상적으로 돌아와」 · 「최대한 둘 다 근본/구조적으로
/// 해결할것」. ⛔Never the picture alone: the canvas's picture was the same
/// both ways all along, and what showed through it was not (관제 the same
/// day, 「시험은 그림 표면이 아니라 합성된 결과로 견줍니다」).
void main() {
  opensTheEnginesScreens();

  const opaque = (argb: 0xFF26323A, none: false);
  final stages =
      <String, ({StagePlaneSetting backdrop, StagePlaneSetting board})>{
    'a dark one': (backdrop: (argb: 0xFF141517, none: false), board: opaque),
    'a light one': (backdrop: (argb: 0xFFEDE6D8, none: false), board: opaque),
    'a strong one': (backdrop: (argb: 0xFF1E8C46, none: false), board: opaque),
    'none': (backdrop: (argb: 0xFF141517, none: true), board: opaque),
    'a pasteboard seen through, on a colour': (
      backdrop: (argb: 0xFFC87832, none: false),
      board: (argb: 0x6626323A, none: false),
    ),
    'a pasteboard seen through, on none': (
      backdrop: (argb: 0xFF141517, none: true),
      board: (argb: 0x6626323A, none: false),
    ),
  };

  for (final ratio in const [1.0, 1.5]) {
    testWidgets('at a ratio of $ratio', (tester) async {
      // The shade the app lays past the camera's frame.
      late int shade;

      /// The window at each step of the way, by its name.
      Future<Map<String, ({Shot shot, Set<int> halfClear})>> photos({
        required bool beneath,
      }) async {
        final app = await AppOnTheGlass.open(
          tester,
          beneath: beneath,
          devicePixelRatio: ratio,
          forAPhoto: true,
        );
        // Out till the floor is seen past the pasteboard.
        for (var notch = 0; notch < 24; notch += 1) {
          await tester.sendEventToBinding(
            PointerScrollEvent(
              position: visibleCanvasPoint(tester),
              scrollDelta: const Offset(0, 100),
              kind: PointerDeviceKind.mouse,
            ),
          );
          await app.frames(1);
        }
        await app.inRealTime(4);

        final taken = <String, ({Shot shot, Set<int> halfClear})>{};
        Future<void> aStroke(String said) async {
          final pen = await app.aLine(
            Offset(-40, -30 + 5.0 * taken.length),
            step: const Offset(9, 3),
          );
          await app.frames(2);
          expect(
            app.beneathNow != null,
            beneath,
            reason: '⛔premise: $said, a stroke in hand',
          );
          taken['$said, a stroke in hand'] = await app.photo();
          await pen.up();
          await app.frames(4);
          taken['$said, landed'] = await app.photo();
        }

        final dim = app.session.cameraViewMode.dim.value;
        shade = (dim * 255).round() << 24;
        final planes = app.session.projectSettings;
        for (final MapEntry(key: said, value: stage) in stages.entries) {
          planes
            ..setProjectBackdrop(stage.backdrop)
            ..setPasteboard(stage.board);
          await app.inRealTime(3);
          await aStroke(said);
        }
        // The canvas's box another, and elsewhere: its corner's checker too
        // — from the very frame it is moved in.
        await tester.binding.setSurfaceSize(const Size(1420, 780));
        for (final frame in const ['first', 'second', 'third']) {
          await app.frames(1);
          taken['a window made smaller, its $frame frame'] = await app.photo();
        }
        await app.inRealTime(4);
        await aStroke('a window made smaller');
        await tester.pumpWidget(const SizedBox());
        return taken;
      }

      final inTheApp = await photos(beneath: false);
      final beneath = await photos(beneath: true);

      final other = <String, String>{};
      for (final MapEntry(key: said, value: (:shot, halfClear: _))
          in inTheApp.entries) {
        final shown = shot;
        final (shot: put, :halfClear) = beneath[said]!;
        expect(put.width, shown.width, reason: said);
        var (count, most) = (0, 0);
        (int, int)? first;
        for (var at = 0; at < shown.rgba.length; at += 1) {
          final apart = (shown.rgba[at] - put.rgba[at]).abs();
          // One a channel is a rounding: the app's blend and the engine's —
          // and where Flutter draws half clear over the canvas, how much of
          // it is seen through is rounded besides, once a thing drawn.
          if (apart > (halfClear.contains(at ~/ 4) ? 4 : 1)) {
            count += 1;
            most = apart > most ? apart : most;
            first ??= (at ~/ 4 % shown.width, at ~/ 4 ~/ shown.width);
          }
        }
        if (count > 0) {
          other[said] = '$count channels, $most the most, from $first on';
        }
      }
      expect(other, isEmpty);

      // And by what the stage is set to, for the two could be off alike: a
      // floor past the pasteboard as it was set, and one seen through the
      // pasteboard as the two make it — in hand and landed.
      const backdrop = 0xFFC87832;
      int through(int floor) => _over(0x6626323A, floor);
      for (final when in const ['a stroke in hand', 'landed']) {
        for (final (said, colour) in [
          ('a dark one', 0xFF141517),
          ('a light one', 0xFFEDE6D8),
          ('a strong one', 0xFF1E8C46),
          ('none', absentPlaneLight),
          ('none', absentPlaneDark),
          ('a pasteboard seen through, on a colour', backdrop),
          ('a pasteboard seen through, on a colour', through(backdrop)),
          ('a pasteboard seen through, on none', through(absentPlaneLight)),
          ('a pasteboard seen through, on none', through(absentPlaneDark)),
        ]) {
          for (final (way, taken) in [
            ('in the app', inTheApp),
            ('beneath', beneath),
          ]) {
            expect(
              _pixelsOf(taken['$said, $when']!.shot, _over(shade, colour)),
              greaterThan(100000),
              reason: '$said, $when, $way: ${colour.toRadixString(16)}',
            );
          }
        }
      }

      // LIVENESS: the floor is seen past the pasteboard, and through it.
      int apart(String one, String two) {
        final (a, b) = (inTheApp[one]!.shot.rgba, inTheApp[two]!.shot.rgba);
        var count = 0;
        for (var at = 0; at < a.length; at += 4) {
          count += a[at] == b[at] ? 0 : 1;
        }
        return count;
      }

      expect(
        apart('a dark one, landed', 'a light one, landed'),
        greaterThan(10000),
      );
      expect(
        apart(
          'a pasteboard seen through, on a colour, landed',
          'a pasteboard seen through, on none, landed',
        ),
        greaterThan(apart('none, landed', 'a light one, landed')),
        reason: 'through the pasteboard too',
      );
    });
  }
}

/// [top] over an opaque [floor], both 0xAARRGGBB.
int _over(int top, int floor) {
  final alpha = (top >> 24) / 255;
  var made = 0xFF;
  for (final shift in const [16, 8, 0]) {
    final (above, below) = (top >> shift & 0xFF, floor >> shift & 0xFF);
    made = made << 8 | (above * alpha + below * (1 - alpha)).round();
  }
  return made;
}

/// How many pixels of [shot] are [argb], a rounding a channel aside.
int _pixelsOf(Shot shot, int argb) {
  var count = 0;
  for (var at = 0; at < shot.rgba.length; at += 4) {
    final itIs = const [16, 8, 0].indexed.every(
      (one) =>
          (shot.rgba[at + one.$1] - (argb >> one.$2 & 0xFF)).abs() <= 1,
    );
    count += itIs ? 1 : 0;
  }
  return count;
}
