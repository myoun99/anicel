import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;

import '../../core/stopwatch_clock.dart';
import '../../models/project_frame_rate.dart';
import '../text/app_strings.dart';
import '../text/laid_out_glyph.dart' show laidOutGlyph;
import '../widgets/app_icon_button.dart';
import '../widgets/content_scrollbar.dart';
import '../widgets/panel_flyout.dart';

/// What the stopwatch counts in. 🗣️I-195-Q2 (유저 2026-12-08): 「Avid Pro
/// Tools 의 Big Counter 처럼」 — the option taken: 「단위를 고른다(秒+コマ ·
/// 프레임 수 · 타임코드), 기본은 秒+コマ」.
enum StopwatchUnit {
  secondsPlusFrames,
  frames,
  timecode;

  /// [count] frames as this unit says them, counted at [base].
  String say(int count, int base) => switch (this) {
    secondsPlusFrames => secondsPlusFramesLabel(count, base),
    frames => '$count',
    timecode => timecodeLabel(count, base),
  };

  /// How many figures short of its place [said] is, before and after it: the
  /// counter keeps the room of two for seconds and for frames, of three for
  /// a bare count, so a figure gained moves none of the others.
  ({int before, int after}) roomLeftBy(String said) {
    int short(int places, String figures) =>
        math.max(0, places - figures.length);
    switch (this) {
      case secondsPlusFrames:
        final [seconds, frames] = said.split('+');
        return (before: short(2, seconds), after: short(2, frames));
      case frames:
        return (before: short(3, said), after: 0);
      case timecode:
        return (before: 0, after: 0);
    }
  }
}

/// The stopwatch's ⋮: its units, the one it counts in current.
List<PanelFlyoutEntry> stopwatchUnitEntries(
  StopwatchUnit now,
  ValueChanged<StopwatchUnit> onChanged,
) {
  final strings = AppText.strings;
  return StopwatchUnit.values.asFlyoutChoices(
    current: now,
    keyPrefix: 'stopwatch-unit-',
    labelOf: (unit) => switch (unit) {
      StopwatchUnit.secondsPlusFrames =>
        strings.frameCountEntrySecondsPlusFrames,
      StopwatchUnit.frames => strings.frameCountEntryFrames,
      StopwatchUnit.timecode => strings.stopwatchTimecode,
    },
    onPicked: onChanged,
  );
}

/// 🗣️I-195 (유저 2026-12-05): 「스톱워치 패널? 콘티작업용? 최대한 심플하면서
/// 프로툴 방식 참고해서」 — THE STOPWATCH: one big counter in the unit picked
/// in its ⋮ ([StopwatchUnit], -Q2 「Avid Pro Tools 의 Big Counter 처럼」), as
/// big as the panel lets it, its run, lap and reset, the
/// laps it took, and 「블록에 적용」 (-Q1 「스톱워치 패널에 블록에 적용 버튼
/// 만들어서, 선택한 블록 전체 혹은 서있는 블록에 적용하도록」).
///
/// The counter reads the time as frames of the project's rate, exactly
/// ([ProjectFrameRate.frameAtElapsed]) — so what it shows, whichever way it
/// says them, is what a block given it holds.
class StopwatchPanel extends StatelessWidget {
  const StopwatchPanel({
    super.key,
    required this.clock,
    required this.rate,
    this.unit = StopwatchUnit.secondsPlusFrames,
    required this.gates,
    required this.canApply,
    required this.onApply,
  });

  final StopwatchClock clock;

  /// The project's rate, read as it is now.
  final ProjectFrameRate Function() rate;

  /// What the counter and its laps are said in.
  final StopwatchUnit unit;

  /// What [canApply] moves with.
  final Listenable gates;

  /// Whether 「블록에 적용」 has a block to put a length on.
  final bool Function() canApply;

  /// 「블록에 적용」: the frames the counter shows, put on the blocks.
  ///
  /// 🗣️-Q1/-Q3 (유저 2026-12-08: 「N코마와 똑같이 (컷 블록도 적용)」): the
  /// working panel's N commas ([ToolbarPanelContext.setComma]) — the
  /// selection's blocks, else the block it stands on, a cut's too.
  final ValueChanged<int> onApply;

  static const double _inset = 8;
  static const double _gap = 8;

  /// The least the counter's box is: a panel at its floor gives it this, and
  /// a larger one more ([_counterHeightIn]).
  static const double _counterLeast = 44;

  /// The laps a panel with the room shows before the counter takes it.
  static const int _lapsKept = 3;

  /// The buttons' row — room over a bar button's 24 for the device grid's
  /// rounding ([appIconButtonBoxOnGrid]).
  static const double _rowHeight = 28;

  /// One lap's row.
  static const double lapHeight = 20;

  /// The least the panel lays out in — the counter, its buttons and one
  /// lap; a dock shorter than this scrolls it
  /// ([EditorPanelTab.minContentHeight]).
  static const double minContentHeight =
      2 * _inset + _counterLeast + _gap + _rowHeight + _gap + lapHeight;

  /// The frames [clock] has run, at [rate].
  int _frames() => rate().frameAtElapsed(clock.elapsed);

  /// Whether there is a time to reset or to put on a block: one run, or
  /// one running. 🚨Running counts from its start — this row is built on
  /// the clock's news, and a run from nothing has none when its first
  /// frame passes, so a gate on the frames would stay dark until the stop.
  bool get _hasTime => clock.running || _frames() >= 1;

  /// The frames at the press — while it runs too, the time as it stands.
  /// A press inside a run's first frame has none to give.
  void _apply() {
    final frames = _frames();
    if (frames >= 1) {
      onApply(frames);
    }
  }

  /// How tall the counter stands in [room]: as its figures come out across
  /// the panel's width, and no taller than leaves the buttons and the laps
  /// theirs. 🗣️-Q2: 「패널 크기에 맞춰 커지는 큰 숫자」. ↩️It was 44 in every
  /// panel, its figures scaled down into a narrow one and never up.
  double _counterHeightIn(BoxConstraints room, TextStyle figures) {
    final whole = laidOutGlyph(switch (unit) {
      StopwatchUnit.secondsPlusFrames => '00+00',
      StopwatchUnit.frames => '000',
      StopwatchUnit.timecode => '00:00:00:00',
    }, figures);
    final free = room.maxHeight - 2 * _gap - _rowHeight;
    return (room.maxWidth * whole.height / whole.width).clamp(
      _counterLeast,
      math.max(_counterLeast, free - _lapsKept * lapHeight),
    );
  }

  @override
  Widget build(BuildContext context) {
    final figures = DefaultTextStyle.of(context).style.copyWith(
      fontSize: 40,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: const EdgeInsets.all(_inset),
      child: LayoutBuilder(
        builder: (context, room) => _column(
          counterHeight: _counterHeightIn(room, figures),
          figures: figures,
        ),
      ),
    );
  }

  Widget _column({
    required double counterHeight,
    required TextStyle figures,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      // 🚨THE ONE THING ON A PANEL THAT CHANGES EVERY FRAME, its own
      // boundary (panels-are-light-by-default: 「진짜로 매 프레임 변하는
      // 것은 명시적으로 옵트아웃」) — the rest of the panel stays still
      // while it runs.
      SizedBox(
        height: counterHeight,
        child: RepaintBoundary(
          child: _Counter(
            clock: clock,
            label: _counterLabel,
            unit: unit,
            figures: figures,
          ),
        ),
      ),
      const SizedBox(height: _gap),
      SizedBox(
        height: _rowHeight,
        child: ListenableBuilder(
          listenable: Listenable.merge([clock, gates]),
          builder: (context, _) => _buttons(),
        ),
      ),
      const SizedBox(height: _gap),
      // The laps' place, there before the first (⛔없다가 생기는 UI).
      Expanded(
        child: ListenableBuilder(
          listenable: clock,
          builder: (context, _) => _Laps(
            laps: [
              for (final lap in clock.laps) rate().frameAtElapsed(lap),
            ],
            label: _label,
          ),
        ),
      ),
    ],
  );

  Widget _buttons() {
    final strings = AppText.strings;
    return Row(
      children: [
        AppIconButton(
          keyValue: 'stopwatch-run-button',
          tooltip: clock.running
              ? strings.stopwatchStop
              : strings.stopwatchStart,
          icon: Icon(clock.running ? Icons.pause : Icons.play_arrow),
          onPressed: clock.startOrStop,
        ),
        AppIconButton(
          keyValue: 'stopwatch-lap-button',
          tooltip: strings.stopwatchLap,
          icon: const Icon(Icons.flag_outlined),
          onPressed: clock.running ? clock.lap : null,
        ),
        AppIconButton(
          keyValue: 'stopwatch-reset-button',
          tooltip: strings.stopwatchReset,
          icon: const Icon(Icons.restart_alt),
          onPressed: _hasTime ? clock.reset : null,
        ),
        const Spacer(),
        AppIconButton(
          keyValue: 'stopwatch-apply-button',
          tooltip: strings.stopwatchApply,
          icon: const Icon(Icons.timelapse_outlined),
          onPressed: _hasTime && canApply() ? _apply : null,
        ),
      ],
    );
  }

  String _counterLabel() => _label(_frames());

  String _label(int frames) => unit.say(frames, rate().countingBase);
}

/// The big counter: built again every frame while [clock] runs — and only
/// then, and only while its panel is on screen (a ticker stands still
/// offstage).
class _Counter extends StatefulWidget {
  const _Counter({
    required this.clock,
    required this.label,
    required this.unit,
    required this.figures,
  });

  final StopwatchClock clock;
  final String Function() label;
  final StopwatchUnit unit;
  final TextStyle figures;

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    widget.clock.addListener(_follow);
    _follow();
  }

  @override
  void didUpdateWidget(_Counter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.clock, widget.clock)) {
      oldWidget.clock.removeListener(_follow);
      widget.clock.addListener(_follow);
      _follow();
    }
  }

  /// The ticker running as the clock does — and the counter built again
  /// on a stop, a lap or a reset, which say where it stands.
  void _follow() {
    if (widget.clock.running && !_ticker.isActive) {
      _ticker.start();
    } else if (!widget.clock.running && _ticker.isActive) {
      _ticker.stop();
    }
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.clock.removeListener(_follow);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final said = widget.label();
    final (:before, :after) = widget.unit.roomLeftBy(said);
    return FittedBox(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _roomOf(before),
          Text(
            said,
            key: const ValueKey<String>('stopwatch-counter'),
            style: widget.figures,
          ),
          _roomOf(after),
        ],
      ),
    );
  }

  /// The room of [count] figures, none shown.
  Widget _roomOf(int count) => SizedBox(
    width: count * laidOutGlyph('0', widget.figures).width,
  );
}

/// The laps, newest first: each its number and its own length — the
/// frames since the lap before it, so they add up to where the last was
/// pressed.
class _Laps extends StatelessWidget {
  const _Laps({required this.laps, required this.label});

  /// The frame each lap was pressed at, oldest first.
  final List<int> laps;
  final String Function(int frames) label;

  @override
  Widget build(BuildContext context) => ContentScrollbar(
    builder: (context, controller) => ListView.builder(
      controller: controller,
      itemCount: laps.length,
      itemExtent: StopwatchPanel.lapHeight,
      itemBuilder: (context, row) {
        final n = laps.length - row;
        final before = n > 1 ? laps[n - 2] : 0;
        return Row(
          key: ValueKey<String>('stopwatch-lap-$n'),
          children: [
            SizedBox(width: 32, child: Text('$n')),
            Text(
              label(laps[n - 1] - before),
              style: const TextStyle(
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        );
      },
    ),
  );
}
