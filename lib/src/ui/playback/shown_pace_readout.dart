import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/project_frame_rate.dart';
import '../../services/playback/shown_pace.dart';
import '../text/text_measure.dart';
import '../widgets/tick_layer.dart';
import 'canvas_playback_controller.dart';

/// What the readout writes first: the frames the run showed a second —
/// the project's own rate where it keeps its clock, its pace as a whole
/// frame where it falls behind, a dash where no run of its own plays
/// (I-208-Q1: 「정지 중 –/24 fps」). Then [shownPaceGoal]: `22/23.976 fps`.
///
/// 🗣️I-208-Q3 = 1 (유저 2026-12-10): 「목표는 프로젝트 값 그대로 · 따라가면
/// 같은 값」 — 「24일땐 24로보이고 23.976일때 23.976으로」, the decimals only
/// where the rate has them ([ProjectFrameRate.figure]). ↩️The goal was the
/// whole number the sheet counts ([ProjectFrameRate.countingBase]), and a
/// 23.976 run keeping its clock read 24/24.
String shownPaceFigure(
  double? perSecond, {
  required bool keepsItsClock,
  required ProjectFrameRate rate,
}) => switch (perSecond) {
  null => _none,
  _ when keepsItsClock => rate.figure,
  final pace => '${pace.round()}',
};

/// What the readout writes after [shownPaceFigure]: the frames the run is
/// to show a second, `/23.976 fps`.
String shownPaceGoal(ProjectFrameRate rate) => '/${rate.figure} fps';

/// Whether a run reading [perSecond] is behind its clock: the readout is
/// red then (I-208-Q1: 「목표에 못 미치면 빨강」) — told by the run's own
/// clock ([CanvasPlaybackController.keepsItsClock]), the one
/// [shownPaceFigure] reads.
bool shownPaceFallsShort(double? perSecond, {required bool keepsItsClock}) =>
    perSecond != null && !keepsItsClock;

const String _none = '–';

/// The run whose pace a bar writes ([ShownPaceReadout]): the panel's
/// playback and the scope its transport plays (`paceRunFor`).
typedef PaceRun = ({CanvasPlaybackController controller, PlaybackScope scope});

/// The frames a second a run of [scope] shows, as it plays — 🗣️I-208 (유저
/// 2026-12-09): 「재생시 실제 지금 갱신되는 fps를 어딘가에 표시하고싶음」 ·
/// Q1 b 「타임라인 · 콘티 막대, 컷 이름과 줌 % 사이 · 늘 보임」 (「타임라인 줌
/// 왼쪽이란 뜻이었음」) · Q2 a 「최근 1초의 장 수를 1/4초마다」. Its place is
/// always laid, as wide as the widest pace it writes ([shownPaceFigure]):
/// the words change, nothing beside them moves — ⛔없다가 생기는 UI. The
/// pace stands at its place's left and the goal at a place of its own
/// after it — 🗣️I-208-Q3 (유저 2026-12-10): 「왼쪽 숫자인 현재 재생fps는
/// 왼쪽정렬로. 그래야 23.976에서 22가 됬을때 자리가 갑자기 안바뀌니까」.
///
/// It reads the run's pace ([CanvasPlaybackController.shownPerSecond],
/// [ShownPace]) every [every] while a run of its [run]'s scope plays — the
/// play button's drop words' run (`PlaybackTransportControls`) — and
/// nothing on the run's frames: the controller notifies on every one, and
/// the readout rebuilds when what it writes changes. On a [TickLayer] of
/// its own, a changed pace lays out and paints itself alone.
///
/// No [run] keeps the place and writes the dash.
class ShownPaceReadout extends StatefulWidget {
  const ShownPaceReadout({
    super.key,
    required this.run,
    required this.rate,
    required this.style,
  });

  final PaceRun? run;
  final ProjectFrameRate rate;

  /// The words' style — the zoom readout's beside it.
  final TextStyle style;

  /// How often the pace is read while the run plays (I-208-Q2 a).
  static const Duration every = Duration(milliseconds: 250);

  @override
  State<ShownPaceReadout> createState() => _ShownPaceReadoutState();
}

class _ShownPaceReadoutState extends State<ShownPaceReadout> {
  Timer? _reading;
  double? _perSecond;
  bool _keeps = false;

  @override
  void initState() {
    super.initState();
    widget.run?.controller.addListener(_runMoved);
    _runMoved();
  }

  @override
  void didUpdateWidget(ShownPaceReadout oldWidget) {
    super.didUpdateWidget(oldWidget);
    final (was, now) = (oldWidget.run?.controller, widget.run?.controller);
    if (was != now) {
      was?.removeListener(_runMoved);
      now?.addListener(_runMoved);
    }
    _runMoved();
  }

  @override
  void dispose() {
    widget.run?.controller.removeListener(_runMoved);
    _reading?.cancel();
    super.dispose();
  }

  bool get _ownRunPlays => switch (widget.run) {
    final run? => run.controller.isPlaying && run.controller.scope == run.scope,
    null => false,
  };

  /// The controller moved — on every frame of a run: the reading starts as
  /// a run of its own does and ends with it, and nothing else is done here.
  void _runMoved() {
    final plays = _ownRunPlays;
    if (plays == (_reading != null)) {
      return;
    }
    _reading?.cancel();
    _reading = plays
        ? Timer.periodic(ShownPaceReadout.every, (_) => _read())
        : null;
    _read();
  }

  void _read() {
    final plays = _ownRunPlays;
    final controller = widget.run?.controller;
    final perSecond = plays ? controller!.shownPerSecond : null;
    final keeps = plays && controller!.keepsItsClock;
    final rate = widget.rate;
    String figure(double? pace, bool kept) =>
        shownPaceFigure(pace, keepsItsClock: kept, rate: rate);
    final same =
        figure(perSecond, keeps) == figure(_perSecond, _keeps) &&
        shownPaceFallsShort(perSecond, keepsItsClock: keeps) ==
            shownPaceFallsShort(_perSecond, keepsItsClock: _keeps);
    if (same || !mounted) {
      return;
    }
    setState(() {
      _perSecond = perSecond;
      _keeps = keeps;
    });
  }

  @override
  Widget build(BuildContext context) {
    final rate = widget.rate;
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final measure = TextMeasure(context, style);
    final goal = shownPaceGoal(rate);
    final wholeDigits = '${rate.countingBase}'.length;
    final figureWidth = measure
        .widest([
          ...everyDigitIn((d) => d * wholeDigits),
          rate.figure,
          shownPaceFigure(null, keepsItsClock: false, rate: rate),
        ])
        .ceilToDouble();
    final goalWidth = measure.size(goal).width.ceilToDouble();
    final height = measure.size(goal).height.ceilToDouble();
    final worn = shownPaceFallsShort(_perSecond, keepsItsClock: _keeps)
        ? style.copyWith(color: Theme.of(context).colorScheme.error)
        : style;
    Widget words(String text, String key) => Text(
      text,
      key: ValueKey<String>(key),
      maxLines: 1,
      softWrap: false,
      style: worn,
    );
    return SizedBox(
      width: figureWidth + goalWidth,
      height: height,
      child: TickLayer(
        child: Row(
          children: [
            SizedBox(
              width: figureWidth,
              child: Align(
                alignment: Alignment.centerLeft,
                child: words(
                  shownPaceFigure(
                    _perSecond,
                    keepsItsClock: _keeps,
                    rate: rate,
                  ),
                  'playback-shown-pace',
                ),
              ),
            ),
            SizedBox(
              width: goalWidth,
              child: words(goal, 'playback-shown-goal'),
            ),
          ],
        ),
      ),
    );
  }
}
