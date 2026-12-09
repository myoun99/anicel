import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/project_frame_rate.dart';
import '../../services/playback/shown_pace.dart';
import '../text/text_measure.dart';
import '../widgets/tick_layer.dart';
import 'canvas_playback_controller.dart';

/// What the readout writes: the frames the run showed a second over the
/// frames it is to show, `22/24 fps` — a dash for the first where no run of
/// its own plays (I-208-Q1: 「정지 중 –/24 fps」).
///
/// The goal is the rate as the bar counts it ([ProjectFrameRate
/// .countingBase]) — 24 for 23.976, as the sheet counts it — and a pace
/// shown is a whole frame, so a 23.976 run that keeps time reads 24/24.
String shownPaceWords(double? perSecond, ProjectFrameRate rate) {
  final shown = perSecond == null ? _none : '${perSecond.round()}';
  return '$shown/${rate.countingBase} fps';
}

/// Whether [perSecond] falls short of [rate]: the readout is red then
/// (I-208-Q1: 「목표에 못 미치면 빨강」), as a whole frame is written.
bool shownPaceFallsShort(double? perSecond, ProjectFrameRate rate) =>
    perSecond != null && perSecond.round() < rate.countingBase;

const String _none = '–';

/// The run whose pace a bar writes ([ShownPaceReadout]): the panel's
/// playback and the scope its transport plays (`paceRunFor`).
typedef PaceRun = ({CanvasPlaybackController controller, PlaybackScope scope});

/// The frames a second a run of [scope] shows, as it plays — 🗣️I-208 (유저
/// 2026-12-09): 「재생시 실제 지금 갱신되는 fps를 어딘가에 표시하고싶음」 ·
/// Q1 b 「타임라인 · 콘티 막대, 컷 이름과 줌 % 사이 · 늘 보임」 (「타임라인 줌
/// 왼쪽이란 뜻이었음」) · Q2 a 「최근 1초의 장 수를 1/4초마다」. Its place is
/// always laid, as wide as the widest pace it writes ([shownPaceWords]):
/// the words change, nothing beside them moves — ⛔없다가 생기는 UI.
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
    final perSecond = _ownRunPlays
        ? widget.run!.controller.shownPerSecond
        : null;
    final rate = widget.rate;
    final same =
        shownPaceWords(perSecond, rate) == shownPaceWords(_perSecond, rate) &&
        shownPaceFallsShort(perSecond, rate) ==
            shownPaceFallsShort(_perSecond, rate);
    if (same || !mounted) {
      return;
    }
    setState(() => _perSecond = perSecond);
  }

  @override
  Widget build(BuildContext context) {
    final rate = widget.rate;
    final style = DefaultTextStyle.of(context).style.merge(widget.style);
    final measure = TextMeasure(context, style);
    final goal = '${rate.countingBase}';
    final width = measure
        .widest([
          ...everyDigitIn((d) => '${d * goal.length}/$goal fps'),
          shownPaceWords(null, rate),
        ])
        .ceilToDouble();
    final height = measure.size(goal).height.ceilToDouble();
    final short = shownPaceFallsShort(_perSecond, rate);
    return SizedBox(
      width: width,
      height: height,
      child: TickLayer(
        child: Align(
          alignment: Alignment.centerRight,
          child: Text(
            shownPaceWords(_perSecond, rate),
            key: const ValueKey<String>('playback-shown-pace'),
            maxLines: 1,
            softWrap: false,
            style: short
                ? style.copyWith(color: Theme.of(context).colorScheme.error)
                : style,
          ),
        ),
      ),
    );
  }
}
