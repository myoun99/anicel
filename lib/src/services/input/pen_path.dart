import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';

import '../../models/app_input_settings.dart' show AppInput;
import '../../models/pen_trials.dart';
import '../../native/qa_pen_points.dart';
import '../../native/runners_pen_trials.dart';

/// 🚨★★★**EVERY POINT THE OS SAW GOES INTO THE LINE, EACH AT ITS OWN TIME**
/// (H56) — whatever the frames are doing.
///
/// 🗣️유저 2026-11-14: 「선 빠르게그으면 곡선이아니라 각져져서 포인트끼리
/// 이어지는거 살짝 남아있는데 … 점이 들어오는 길이 이상하지 않냐는거야」 →
/// 「플랫폼 구분없이 통합해결 … 그쪽을원하는데」. An embedder hands Flutter
/// one point a message — the newest — and the points the OS merged into it
/// while the thread that takes the messages was busy are gone by then
/// (none of the five embedders asks for them, Flutter 3.47.4). A line drawn
/// from the messages joined what was left with long straight steps
/// whenever the UI's thread was slow, and read its speed off the time the
/// message was HANDLED.
///
/// So the ONE way a line takes its points: [arrived] pairs each datum, as
/// it comes in, with the points the platform's reader wrote for its message
/// ([QaPenPoints] — every reader writes the same book), and [eventsOf]
/// hands a line those points as the datum's own event made over at each:
/// its place, its time, its pressure. Everything a line reads off an event
/// — the pressure's law, the lean's, the speed, the stabilizer's time —
/// reads each point as it read the event, because each point IS an event
/// now. Where no reader wrote a message's points the event is its own one
/// point, as it always was: there is no second way in.
///
/// ⛔What reads one point of a move — where a press is, where a handle is
/// dragged to — reads the event: the newest point is the datum's own, in
/// the shape the embedder hands it (관제 2026-11-14, H56: 「마지막 점보다
/// 많이 읽는 곳만 큐로」).
abstract final class PenPath {
  /// Each datum's points as they came in, by the event made of it.
  static final Expando<List<OsPoint>> _points = Expando<List<OsPoint>>(
    'the points the OS saw',
  );

  /// The point an event was made over at ([drivenOf], [isByReport]).
  static final Expando<OsPoint> _madeAt = Expando<OsPoint>(
    'the point an event was made at',
  );

  /// Pairs [event], made of [datum] at [ratio] physical pixels a logical
  /// one, with the points the platform's reader wrote for its message — a
  /// contact of the datum's own kind's (H61: on Windows the cursor that
  /// follows a pen writes its own on the pen's pixels).
  /// Every datum a message makes, as it comes in — ahead of every gate,
  /// so a datum kept out still takes its message's points out of the book.
  static void arrived(PointerEvent event, ui.PointerData datum, double ratio) {
    if (!_pairs(datum)) {
      return;
    }
    QaPenPoints.start();
    final settings = AppInput.settings.value;
    QaPenPoints.byReports = settings.penGoesByItsReports;
    final trials = settings.penTrials;
    QaPenPoints.cursorAlong = trials.goes(PenTrial.cursorAlong);
    RunnersPenTrials.turn(trials);
    final points = QaPenPoints.take(
      datum.kind,
      datum.physicalX,
      datum.physicalY,
      datum.timeStamp,
    );
    if (points == null || points.isEmpty) {
      return;
    }
    _points[event] = [
      for (final point in points)
        (
          x: point.x / ratio,
          y: point.y / ratio,
          at: point.at,
          pressure: point.pressure,
          tilt: point.tilt,
          orientation: point.orientation,
          driven: point.driven,
          byReport: point.byReport,
        ),
    ];
  }

  /// Whether [datum] is what a message of a contact makes, whose points are
  /// written for it.
  ///
  /// 🚨NOT THE HOVER THE ENGINE MAKES UP AHEAD OF A PRESS (card a-stroke-
  /// that-ends-where-it-landed-loses-its-way-in-a-stall, 🔬검증/메인PC on a
  /// Galaxy Tab, 2026-12-25): to bring the pointer where it is
  /// pressed (pointer_data_packet_converter.cc, `synthesized`), of the
  /// press's own message — the press's points are the press's. ↩️The hover
  /// took them, and the press what ended on its pixel next: the lift's.
  /// ⛔But the move it makes up ahead of a lift does: the line goes the way
  /// the lift's points go, and the lift after it is where they end.
  static bool _pairs(ui.PointerData datum) => switch (datum.change) {
    ui.PointerChange.hover =>
      !datum.synthesized &&
          (datum.signalKind ?? ui.PointerSignalKind.none) ==
              ui.PointerSignalKind.none,
    ui.PointerChange.down ||
    ui.PointerChange.move ||
    ui.PointerChange.up => true,
    _ => false,
  };

  /// The points [event] stands for, the oldest first, each [event] made
  /// over at it — in [event]'s own frame — and [event] alone where no
  /// reader wrote its message's.
  static List<PointerEvent> eventsOf(PointerEvent event) {
    final original = event.original ?? event;
    final points = _points[original];
    if (points == null) {
      return [event];
    }
    final made = <PointerEvent>[];
    var before = original.position - original.delta;
    for (final point in points) {
      final at = _at(original, point, before);
      _madeAt[at] = point;
      made.add(at.transformed(event.transform));
      before = at.position;
    }
    return made;
  }

  /// What the tablet driver's packet said of the pen at the point [event]
  /// was made at — its pressure, and its lean and twist where the device
  /// declares them — or null. A pen's point and a mouse's carry one where
  /// the platform's reader paired it with the driver: on Windows, the
  /// Wintab packet that put the cursor there (native/pen wintab.rs), one
  /// law for a pen the OS reads and one it hands over as a mouse.
  ///
  /// ↩️A mouse's alone (e3816f34f – H61, 2026-11-18): a pen the OS reads
  /// (Windows Ink on) took the driver's NEWEST packet at every point the
  /// app read of it, and every point of a message the busy thread merged
  /// had the same — the stroke's pressure went in steps.
  /// ↩️The pressure alone (pen-points-are-taken-off-the-ui-thread,
  /// 2026-11-18): the lean and the twist were still the newest packet's.
  static DriverReading? drivenOf(PointerEvent event) =>
      _madeAt[event.original ?? event]?.driven;

  /// Whether the point [event] was made at is where a report of its tablet's
  /// own has the pen, whose time is not its driver's.
  static bool isByReport(PointerEvent event) =>
      _madeAt[event.original ?? event]?.byReport ?? false;

  /// [original] made over at [point], moved from [before].
  static PointerEvent _at(
    PointerEvent original,
    OsPoint point,
    Offset before,
  ) {
    final position = Offset(point.x, point.y);
    final pressure = point.pressure;
    return original.copyWith(
      position: position,
      delta: position - before,
      timeStamp: point.at,
      pressure: pressure == null
          ? null
          : original.pressureMin +
                pressure * (original.pressureMax - original.pressureMin),
      tilt: point.tilt,
      orientation: point.orientation,
    );
  }
}
