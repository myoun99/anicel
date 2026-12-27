import 'package:flutter/foundation.dart';

import '../core/build_stamp.dart';

/// One thing tried of the pen before it is everyone's: off as it comes,
/// thrown by the debug window's head and kept with the input's settings.
///
/// 🗣️관제 2026-12-26: 「스위치가 둘이면 넷의 짝을 유저의 PC 에서 바로 견줄 수
/// 있습니다」. ⏳Measured first; what each is to be then is 유저's to say, and
/// it leaves here.
enum PenTrial {
  /// Whether a pen's line goes by its tablet's own reports, where its driver
  /// says the pen some reports late (native/pen own_reports.rs).
  ///
  /// 🗣️유저 2026-12-26 (card a-real-pens-line-trails-more-than-a-mouses):
  /// 「우리는 그런거조차 극복해서 펜을 1자리ms대로 가고싶긴해. 뭐든 극한으로해서」.
  byItsReports,

  /// Whether the cursor goes along with a pen from the point it came down
  /// at, where Windows holds it for as long as a tap may yet come of it
  /// (native/pen cursor_along.rs; card
  /// the-brush-cursor-stands-at-a-strokes-first-point). Not seen yet over
  /// screens of several scales.
  cursorAlong,

  /// Whether Android hands the app a pen over the glass, or a mouse, as soon
  /// as it has it, and not once a frame.
  ///
  /// Android keeps what a pointer does back until the app's next frame
  /// begins, and hands it over as one
  /// (`ViewRootImpl.onBatchedInputEventPending`). Of a touch Flutter's view
  /// asks it not to, at each press
  /// (`View.requestUnbufferedDispatch(MotionEvent)`); that ends with the
  /// lift, and of a pointer that hovers it asks nothing. The other form of
  /// the call is of a whole class of devices and lasts till it is taken back:
  /// that is what the runner makes, on Android 11 and later — before it there
  /// is none. ⚠️Android's own word of it: more events to handle, and none of
  /// its resampling.
  ///
  /// 🔬검증/메인PC 2026-12-26 on a Galaxy Tab (card every-platforms-pen-is-
  /// read-as-near-to-the-tablet-as-it-lets-us): 250 points a second came as
  /// 120, the newest of each 4.5 ms old, and the brush's cursor went along
  /// at 75 — where on the glass they came as 250, and 1.1 ms old.
  hoverAtOnce,

  /// Whether iPadOS hands the app what a Pencil said since a frame began
  /// within that frame, and not with the next
  /// (`UIUpdateLink.wantsLowLatencyEventDispatch`, iPadOS 18 and later).
  ///
  /// ⚠️MAY MAKE THE LINE LATER: what comes within a frame comes after
  /// Flutter's own of it has begun, so a line drawn in Flutter's frames has it
  /// in the next. 관제 2026-12-26 (card every-platforms-pen-is-read-as-near-
  /// to-the-tablet-as-it-lets-us): off, apart from [pictureSooner], and
  /// thrown by 유저 on the iPad.
  pencilWithinTheFrame,

  /// Whether iPadOS shows what the app drew in a frame a beat of the screen
  /// sooner (`UIUpdateLink.wantsImmediatePresentation`, iPadOS 18 and
  /// later). ⚠️Apple's own word of it: a frame that takes long is late then.
  pictureSooner;

  /// Whether it is to be had in [build], this one's number, on the platform
  /// it is of. Those of 유저's own tablet and screens: in the builds made on
  /// this machine alone, which no release stamped. A tablet's is had only of
  /// a release, so its trial is to be had there.
  bool here({String build = buildNumber}) => switch (this) {
    byItsReports || cursorAlong =>
      build.isEmpty && defaultTargetPlatform == TargetPlatform.windows,
    hoverAtOnce => defaultTargetPlatform == TargetPlatform.android,
    pencilWithinTheFrame ||
    pictureSooner => defaultTargetPlatform == TargetPlatform.iOS,
  };
}

/// Which of [PenTrial]s are thrown.
@immutable
class PenTrials {
  const PenTrials([this.thrown = const {}]);

  /// As a settings file keeps them — none thrown where it keeps none.
  factory PenTrials.fromJson(Object? json) => switch (json) {
    final Map<String, dynamic> kept => PenTrials({
      for (final trial in PenTrial.values)
        if (kept[trial.name] == true) trial,
    }),
    _ => const PenTrials(),
  };

  final Set<PenTrial> thrown;

  /// Whether [trial] goes: never where it is not to be had — a settings file
  /// may be another build's, or another machine's.
  bool goes(PenTrial trial) => trial.here() && thrown.contains(trial);

  /// These with [trial] thrown the other way.
  PenTrials turned(PenTrial trial) => PenTrials(
    thrown.contains(trial)
        ? thrown.difference({trial})
        : thrown.union({trial}),
  );

  Map<String, dynamic> toJson() => {
    for (final trial in PenTrial.values) trial.name: thrown.contains(trial),
  };

  @override
  bool operator ==(Object other) =>
      other is PenTrials && setEquals(other.thrown, thrown);

  @override
  int get hashCode => Object.hashAllUnordered(thrown);
}
