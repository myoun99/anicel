import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/app_ui_scale.dart';
import 'package:anicel/src/native/qa_pen_ledger.dart';
import 'package:anicel/src/native/qa_pen_points.dart';
import 'package:anicel/src/services/input/pen_path.dart';
import 'package:anicel/src/ui/debug/input_inspector.dart';

/// 📮The first Mac's word on the app (2026-12-19, card
/// a-mac-pens-lines-come-out-jagged): 「描線がガタガタする」, from a machine
/// nobody here has. The debug window's copy takes the newest stroke's every
/// point, so its user can hand over whether they came merged, or cut to
/// whole pixels.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => InputInspector.visible.value = true);
  tearDown(() {
    QaPenPoints.debugTake = null;
    QaPenLedger.debugForce = null;
    InputInspector.reset();
    AppUiScale.stop.value = AppUiScale.defaultStop;
  });

  const pen = PointerDeviceKind.mouse;
  Duration at(double ms) => Duration(microseconds: (ms * 1000).round());
  PointerEvent down(double ms, Offset where, {int pointer = 7}) =>
      PointerDownEvent(
        timeStamp: at(ms),
        kind: pen,
        pointer: pointer,
        position: where,
      );
  PointerEvent move(double ms, Offset where, {int pointer = 7}) =>
      PointerMoveEvent(
        timeStamp: at(ms),
        kind: pen,
        pointer: pointer,
        position: where,
      );

  test('each point in its order, where it was to the thousandth, with the '
      'pressure the platform wrote down', () {
    QaPenLedger.debugForce = (stamp) => stamp == at(104.5)
        ? (state: PenLedgerState.measured, value: 0.25)
        : null;
    InputInspector.record(down(100, const Offset(10.125, 20.5)));
    InputInspector.record(move(104.5, const Offset(11.0625, 21.333)));
    InputInspector.record(
      PointerUpEvent(
        timeStamp: at(109),
        kind: pen,
        pointer: 7,
        position: const Offset(12, 22),
      ),
    );
    expect(InputInspector.strokeLines(), [
      'stroke mouse 3 points in 9.00 ms strays=- whole=0/2',
      '0.00 10.125 20.500 1.000 - 0',
      '4.50 11.063 21.333 1.000 0.250 1',
      '9.00 12.000 22.000 0.000 - 2',
    ]);
  });

  test('a message of several points is written a line each, and each says '
      'which it came with', () {
    OsPoint point(double ms, double x) => (
      x: x,
      y: 5,
      at: at(ms),
      pressure: null,
      tilt: null,
      orientation: null,
      driven: null,
      byReport: false,
    );
    QaPenPoints.debugTake = (_, _, _, _) => [point(1, 1.5), point(2, 2.5)];
    final event = move(2, const Offset(2.5, 5));
    InputInspector.record(down(0, const Offset(0.5, 5)));
    PenPath.arrived(
      event,
      const ui.PointerData(change: ui.PointerChange.move),
      1,
    );
    InputInspector.record(event);
    expect(InputInspector.strokeLines().skip(1), [
      '0.00 0.500 5.000 1.000 - 0',
      '1.00 1.500 5.000 1.000 - 1',
      '2.00 2.500 5.000 1.000 - 1',
    ]);
  });

  // F-749: on a device nobody here has, whether its pen's places come cut
  // to the pixel — of the screen, whatever a logical one is of it: the
  // view's ratio of them at the UI scale drawn at.
  test('a stroke that is up says how its places lie in the screen\'s own '
      'pixels, and the next one of its own', () {
    double ratio() =>
        ui.PlatformDispatcher.instance.implicitView!.devicePixelRatio *
        AppUiScale.drawn;
    expect(ratio(), isNot(1), reason: '⛔premise');
    Offset pixel(double x, double y) => Offset(x, y) / ratio();
    void draw(double from, double Function(int n) y) {
      InputInspector.record(down(from, pixel(100, y(0))));
      for (var n = 1; n < 12; n += 1) {
        InputInspector.record(move(from + n, pixel(100.0 + n, y(n))));
      }
    }

    void lift(double ms) => InputInspector.record(
      PointerUpEvent(
        timeStamp: at(ms),
        kind: pen,
        pointer: 7,
        position: pixel(500.5, 500),
      ),
    );
    draw(0, (n) => 40);
    expect(InputInspector.liesSaid(), 'strays=- whole=-', reason: 'drawn yet');
    lift(12);
    expect(InputInspector.liesSaid(), 'strays=0.00px whole=12/12');
    // A quarter either side of the curve, which leans 41/231 of that the
    // other way.
    draw(100, (n) => n.isEven ? 40.25 : 40.75);
    lift(112);
    expect(InputInspector.liesSaid(), 'strays=0.29px whole=0/12');
    draw(200, (n) => 40);
    expect(InputInspector.liesSaid(), 'strays=- whole=-');
    lift(212);
    expect(InputInspector.liesSaid(), 'strays=0.00px whole=12/12');
    // F-611: an iPhone's whole pixels at the scale a phone starts at.
    AppUiScale.stop.value = AppUiScale.phoneStop;
    draw(300, (n) => 40);
    lift(312);
    expect(InputInspector.liesSaid(), 'strays=0.00px whole=12/12');
    InputInspector.clear();
    expect(InputInspector.liesSaid(), 'strays=- whole=-');
  });

  test('it is the newest stroke, and a second finger is no part of it', () {
    InputInspector.record(down(0, Offset.zero));
    InputInspector.record(move(5, const Offset(5, 5)));
    InputInspector.record(down(50, const Offset(30, 30), pointer: 8));
    InputInspector.record(move(55, const Offset(6, 6)));
    InputInspector.record(move(56, const Offset(31, 31), pointer: 8));
    expect(InputInspector.strokeLines(), [
      'stroke mouse 2 points in 6.00 ms strays=- whole=-',
      '0.00 30.000 30.000 1.000 - 0',
      '6.00 31.000 31.000 1.000 - 1',
    ]);
    InputInspector.clear();
    expect(InputInspector.strokeLines(), ['stroke -']);
  });
}
