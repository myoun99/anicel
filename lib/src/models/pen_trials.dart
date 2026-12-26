import 'package:flutter/foundation.dart';

import '../core/build_stamp.dart';

/// What is tried of the pen on 유저's own machine before anyone else has it:
/// each off as it comes, thrown by the debug window's head and kept with the
/// input's settings.
///
/// 🗣️관제 2026-12-26: 「스위치가 둘이면 넷의 짝을 유저의 PC 에서 바로 견줄 수
/// 있습니다」. ⏳Measured by 유저's own hand first; what each is to be then is
/// 유저's to say, and it leaves here.
@immutable
class PenTrials {
  const PenTrials({this.byItsReports = false, this.cursorAlong = false});

  /// As a settings file keeps them — none thrown where it keeps none.
  factory PenTrials.fromJson(Object? json) => switch (json) {
    final Map<String, dynamic> kept => PenTrials(
      byItsReports: kept['byItsReports'] == true,
      cursorAlong: kept['cursorAlong'] == true,
    ),
    _ => const PenTrials(),
  };

  /// Whether a pen's line goes by its tablet's own reports, where its driver
  /// says the pen some reports late (native/pen own_reports.rs).
  ///
  /// 🗣️유저 2026-12-26 (card a-real-pens-line-trails-more-than-a-mouses):
  /// 「우리는 그런거조차 극복해서 펜을 1자리ms대로 가고싶긴해. 뭐든 극한으로해서」.
  final bool byItsReports;

  /// Whether the cursor goes along with a pen from the point it came down
  /// at, where Windows holds it for as long as a tap may yet come of it
  /// (native/pen cursor_along.rs; card
  /// the-brush-cursor-stands-at-a-strokes-first-point). Not seen yet over
  /// screens of several scales.
  final bool cursorAlong;

  /// Whether they are to be had in [build], this one's number: in those made
  /// on this machine alone, which no release stamped, and on Windows, which
  /// does so with a pen.
  static bool here({String build = buildNumber}) =>
      build.isEmpty && defaultTargetPlatform == TargetPlatform.windows;

  /// Those that go: none where they are not to be [here] — a settings file
  /// may be another build's, or another machine's.
  PenTrials get going => here() ? this : const PenTrials();

  PenTrials copyWith({bool? byItsReports, bool? cursorAlong}) => PenTrials(
    byItsReports: byItsReports ?? this.byItsReports,
    cursorAlong: cursorAlong ?? this.cursorAlong,
  );

  Map<String, dynamic> toJson() => {
    'byItsReports': byItsReports,
    'cursorAlong': cursorAlong,
  };

  @override
  bool operator ==(Object other) =>
      other is PenTrials &&
      other.byItsReports == byItsReports &&
      other.cursorAlong == cursorAlong;

  @override
  int get hashCode => Object.hash(byItsReports, cursorAlong);
}
