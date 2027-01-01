import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/playback/audio_level_meter.dart';
import 'package:anicel/src/ui/repaint_props.dart';
import 'package:anicel/src/ui/theme/app_theme.dart';
import 'package:anicel/src/ui/timeline/frame_ruler_view.dart';
import 'package:anicel/src/ui/widgets/drag_value_label.dart';
import 'package:anicel/src/ui/widgets/field_slider.dart';
import 'package:anicel/src/ui/widgets/transport_bar.dart';

import '../../helpers/app_faces.dart';
import '../../helpers/app_icon_button_probe.dart';
import '../../helpers/text_finders.dart';
import '../../helpers/words_cut_off.dart';
import '../../helpers/number_pad_keyboard.dart';

/// The shared transport. Two things are pinned here, because every surface
/// that runs in time relies on them without re-testing them:
///
///  * the SHAPE the user drew (F-289, 2026-10-06) — the seek track across
///    the top, the readout · the buttons · the sound under it, and IN/OUT
///    in a third row only where a span is handed;
///  * the ARITHMETIC — where a press lands, which handle it takes, and what
///    the range does when the two ends meet.
void main() {
  const barWidth = 420.0;

  /// The rulers counting frames — what a bar is mounted under unless a
  /// test says otherwise.
  final framesView = ValueNotifier<FrameRulerView>(FrameRulerView.frames);
  tearDownAll(framesView.dispose);

  /// A sound that is not playing, and the peaks of a device saying nothing.
  final standing = ValueNotifier<int?>(null);
  tearDownAll(standing.dispose);
  ({double left, double right}) silent() => (left: 0, right: 0);

  ValueKey<String> k(String suffix) => ValueKey<String>('transport-$suffix');

  /// Mounts the bar at a known width, so a pixel is a frame the test can
  /// compute rather than guess.
  Future<void> pump(
    WidgetTester tester, {
    required int frameCount,
    int currentFrame = 0,
    bool playing = false,
    ValueChanged<int>? onSeek = _ignoreFrame,
    ValueChanged<int>? onStep = _ignoreFrame,
    VoidCallback? onPlayPause = _ignore,
    TransportRange? range,
    TransportSound? sound,
    double width = barWidth,
    ThemeData? theme,
    ValueListenable<FrameRulerView>? rulerView,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: TransportBar(
                frameCount: frameCount,
                framesPerSecond: 24,
                rulerView: rulerView ?? framesView,
                currentFrame: currentFrame,
                playing: playing,
                onSeek: onSeek,
                onStep: onStep,
                onPlayPause: onPlayPause,
                range: range,
                sound: sound,
              ),
            ),
          ),
        ),
      ),
    );
  }

  TransportRange span(
    int inFrame,
    int outFrame, [
    void Function(int, int)? onChanged = _ignoreRange,
  ]) => TransportRange(
    inFrame: inFrame,
    outFrame: outFrame,
    onChanged: onChanged,
  );

  Offset along(WidgetTester tester, String track, double fraction) {
    final rect = tester.getRect(find.byKey(k(track)));
    return Offset(rect.left + rect.width * fraction, rect.center.dy);
  }

  /// Every rectangle [track]'s painter draws, with its colour — as the
  /// 32-bit ARGB a screen shows: a paint hands its colour back through the
  /// engine's floats, which no longer equal the doubles it was given.
  List<({Rect rect, int color})> drawn(WidgetTester tester, String track) {
    final paint = tester.widget<CustomPaint>(
      find.descendant(
        of: find.byKey(k(track)),
        matching: find.byType(CustomPaint),
      ),
    );
    final canvas = TestRecordingCanvas();
    paint.painter!.paint(canvas, tester.getSize(find.byKey(k(track))));
    return [
      for (final call in canvas.invocations)
        if (call.invocation.memberName == #drawRect)
          (
            rect: call.invocation.positionalArguments[0] as Rect,
            color: (call.invocation.positionalArguments[1] as Paint).color
                .toARGB32(),
          ),
    ];
  }

  final washArgb = TransportBar.rangeWash.toARGB32();

  group('the rows', () {
    testWidgets('the seek track runs the bar\'s width, over the readout, the '
        'buttons and the sound', (tester) async {
      await pump(tester, frameCount: 96, currentFrame: 36);
      final bar = tester.getRect(find.byType(TransportBar));
      final track = tester.getRect(find.byKey(k('track')));
      final readout = tester.getRect(find.byKey(k('position')));
      final first = tester.getRect(find.byKey(k('first')));
      final play = tester.getRect(find.byKey(k('play')));
      final last = tester.getRect(find.byKey(k('last')));
      final mute = tester.getRect(find.byKey(k('mute')));
      final volume = tester.getRect(find.byKey(k('volume')));
      final meter = tester.getRect(find.byType(AudioLevelMeter));

      expect(track.left, bar.left + 8);
      expect(track.right, bar.right - 8);
      for (final under in [readout, first, play, last, mute, volume, meter]) {
        expect(under.top, greaterThanOrEqualTo(track.bottom));
      }
      expect(readout.left, bar.left + 8, reason: 'the readout leads the row');
      expect(readout.right, lessThan(first.left));
      expect(
        play.center.dx,
        moreOrLessEquals(bar.center.dx, epsilon: 0.5),
        reason: 'the buttons hold the middle',
      );
      expect(mute.left, greaterThan(last.right));
      expect(meter.left, greaterThan(volume.right));
      expect(meter.right, bar.right - 8, reason: 'the sound ends the row');
    });

    testWidgets('IN and OUT stand in a third row, and only where a span is '
        'handed', (tester) async {
      await pump(tester, frameCount: 96);
      expect(find.byKey(k('range')), findsNothing);
      expect(find.byKey(k('in')), findsNothing);
      expect(find.byKey(k('out')), findsNothing);

      await pump(tester, frameCount: 96, range: span(0, 95));
      final play = tester.getRect(find.byKey(k('play')));
      final range = tester.getRect(find.byKey(k('range')));
      final inValue = tester.getRect(find.byKey(k('in')));
      final outValue = tester.getRect(find.byKey(k('out')));
      expect(range.top, greaterThan(play.bottom));
      expect(inValue.right, lessThan(range.left));
      expect(outValue.left, greaterThan(range.right));
    });

    testWidgets('IN and OUT stand at their own size — each end holds its '
        'word, its number and the number\'s hands without shrinking them', (
      tester,
    ) async {
      await pump(tester, frameCount: 96, range: span(0, 95));
      for (final end in const ['in', 'out']) {
        final number = find.byKey(k(end));
        expect(
          tester.getRect(number).width,
          moreOrLessEquals(tester.getSize(number).width),
          reason: '$end: drawn as wide as it is laid out',
        );
      }
    });

    testWidgets('the bar stands as tall as it says, with the range and '
        'without', (tester) async {
      await pump(tester, frameCount: 96);
      final context = tester.element(find.byType(TransportBar));
      expect(
        tester.getSize(find.byType(TransportBar)).height,
        TransportBar.heightIn(context, range: false),
      );

      await pump(tester, frameCount: 96, range: span(0, 95));
      expect(
        tester.getSize(find.byType(TransportBar)).height,
        TransportBar.heightIn(context, range: true),
      );
      expect(
        TransportBar.heightIn(context, range: true),
        greaterThan(TransportBar.heightIn(context, range: false)),
      );
    });

    testWidgets('🚨under a bigger OS text size the row of buttons grows with '
        'its words — none is cut off, and the bar still stands as tall as '
        'it says', (tester) async {
      // text-scale-fixed-height-bars (유저 2026-09-18, 「막대가 글자 크기를
      // 따라 자란다」), in the app's own face: the test font's lines are
      // other heights. A book's page turner stands in this row's height
      // (F-383).
      await loadTheAppFaces();
      final theme = ThemeData(fontFamily: AppTypography.bundledFamily);
      await pump(tester, frameCount: 96, range: span(0, 95), theme: theme);
      final atOne = TransportBar.buttonRowHeightIn(
        tester.element(find.byType(TransportBar)),
      );

      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, frameCount: 96, range: span(0, 95), theme: theme);
      final bar = find.byType(TransportBar);
      final context = tester.element(bar);
      expect(TransportBar.buttonRowHeightIn(context), greaterThan(atOne));
      expect(wordsCutOff(bar), isEmpty);
      expect(
        tester.getSize(bar).height,
        TransportBar.heightIn(context, range: true),
      );
    });

    testWidgets('a surface names its own keys, so two bars share none', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                for (final prefix in ['main', 'sub'])
                  SizedBox(
                    width: barWidth,
                    child: TransportBar(
                      keyPrefix: prefix,
                      frameCount: 10,
                      framesPerSecond: 24,
                      rulerView: framesView,
                      currentFrame: 0,
                      playing: false,
                      onSeek: _ignoreFrame,
                      onStep: _ignoreFrame,
                      onPlayPause: _ignore,
                      range: span(0, 9),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      for (final suffix in [
        'track',
        'position',
        'first',
        'step-back',
        'play',
        'step-forward',
        'last',
        'mute',
        'volume',
        'range',
        'in',
        'out',
      ]) {
        expect(find.byKey(ValueKey<String>('main-$suffix')), findsOneWidget);
        expect(find.byKey(ValueKey<String>('sub-$suffix')), findsOneWidget);
        expect(find.byKey(k(suffix)), findsNothing);
      }
    });
  });

  group('readout', () {
    testWidgets('counts from one', (tester) async {
      await pump(tester, frameCount: 96, currentFrame: 36);
      expect(find.text('37 / 96'), findsOneWidget);
    });

    // 🗣️H92 (유저 2026-11-26) 「이미지면 아래 재생바 안뜨게」 · Q1 「자리는
    // 남기고 비운다」. ↩️A still showed `1 / 1` over controls standing off.
    testWidgets('a still is the bar\'s height, rows and all, with nothing in '
        'it', (tester) async {
      for (final range in [null, span(0, 0)]) {
        await pump(tester, frameCount: 2, range: range);
        final moving = tester.getSize(find.byType(TransportBar)).height;
        expect(find.byKey(k('track')), findsOneWidget, reason: '⛔premise');

        await pump(tester, frameCount: 1, range: range);
        expect(
          tester.getSize(find.byType(TransportBar)).height,
          moving,
          reason: 'range: $range',
        );
        expect(find.byKey(k('still')), findsOneWidget);
        for (final suffix in [
          'track',
          'position',
          'first',
          'step-back',
          'play',
          'step-forward',
          'last',
          'mute',
          'volume',
          'in',
          'out',
          'range',
        ]) {
          expect(find.byKey(k(suffix)), findsNothing, reason: suffix);
        }
        expect(find.byType(AudioLevelMeter), findsNothing);
      }
    });

    // 🗣️F-71-Q1 (유저 2026-11-05) 「타임라인 룰러 선택을 따른다」.
    testWidgets('it follows the rulers: frames, then the seconds display — '
        'the place as the ruler writes it over its frame, the length as a '
        'block writes its own — and back, as the choice is made', (
      tester,
    ) async {
      final view = ValueNotifier<FrameRulerView>(FrameRulerView.frames);
      addTearDown(view.dispose);
      await pump(tester, frameCount: 298, currentFrame: 108, rulerView: view);
      expect(find.text('109 / 298'), findsOneWidget);

      view.value = FrameRulerView.secondsPlusFrames;
      await tester.pump();
      expect(
        find.text('4+13 / 12+10'),
        findsOneWidget,
        reason: 'frame 108 is the 13th of second 4 at 24 a second; 298 '
            'frames run 12 seconds and 10',
      );

      view.value = FrameRulerView.pages;
      await tester.pump();
      expect(
        find.text('109 / 298'),
        findsOneWidget,
        reason: 'the page view writes a place as the frames view does',
      );
    });

    testWidgets('a place on a second\'s last frame is not a length: frame 24 '
        'of the first second reads 0+24, and 24 frames long reads 1+0', (
      tester,
    ) async {
      final view = ValueNotifier<FrameRulerView>(
        FrameRulerView.secondsPlusFrames,
      );
      addTearDown(view.dispose);
      await pump(tester, frameCount: 24, currentFrame: 23, rulerView: view);
      expect(find.text('0+24 / 1+0'), findsOneWidget);
    });
  });

  group('the seek track', () {
    testWidgets('a press seeks there — once', (tester) async {
      final seeks = <int>[];
      await pump(tester, frameCount: 100, onSeek: seeks.add);
      final gesture = await tester.startGesture(along(tester, 'track', 0.5));
      expect(seeks, [50], reason: 'under the finger, before it lets go');
      await gesture.up();
      await tester.pump();
      expect(
        seeks,
        [50],
        reason: 'the drag the release starts lands where the press did',
      );
      // A press is a seek of its own: the playhead may have left that frame
      // since the last one landed on it.
      await tester.tapAt(along(tester, 'track', 0.5));
      expect(seeks, [50, 50]);
    });

    testWidgets('and keeps seeking while the finger moves', (tester) async {
      final seeks = <int>[];
      await pump(tester, frameCount: 101, onSeek: seeks.add);
      final gesture = await tester.startGesture(along(tester, 'track', 0.2));
      await gesture.moveTo(along(tester, 'track', 0.8));
      await gesture.up();
      await tester.pump();
      expect(seeks.first, 20);
      expect(seeks.last, 80);
    });

    testWidgets('it carries no handle: a press at the span\'s end seeks', (
      tester,
    ) async {
      final seeks = <int>[];
      int? movedIn;
      await pump(
        tester,
        frameCount: 100,
        onSeek: seeks.add,
        range: span(0, 99, (start, _) => movedIn = start),
      );
      final gesture = await tester.startGesture(along(tester, 'track', 0.01));
      await gesture.moveTo(along(tester, 'track', 0.25));
      await gesture.up();
      await tester.pump();
      expect(seeks.last, 25);
      expect(movedIn, isNull, reason: 'the handles are the range row\'s');
    });

    testWidgets('the span that is kept is washed on it, between its ends', (
      tester,
    ) async {
      await pump(tester, frameCount: 101, range: span(25, 75));
      final track = tester.getSize(find.byKey(k('track')));
      final wash = drawn(
        tester,
        'track',
      ).where((rect) => rect.color == washArgb).toList();
      expect(wash, hasLength(1));
      expect(wash.single.rect.left, moreOrLessEquals(track.width * 0.25));
      expect(wash.single.rect.right, moreOrLessEquals(track.width * 0.75));
    });

    testWidgets('a span that can act on nothing is not washed on it', (
      tester,
    ) async {
      await pump(tester, frameCount: 101, range: span(25, 75, null));
      expect(
        drawn(tester, 'track').where((r) => r.color == washArgb),
        isEmpty,
      );
    });

    /// The seconds' ticks [drawn] on the seek track — the short marks at
    /// its foot.
    List<Rect> ticks(WidgetTester tester) => [
      for (final rect in drawn(tester, 'track'))
        if (rect.color == AppColors.hairlineStrong.toARGB32() &&
            rect.rect.height == 4)
          rect.rect,
    ];

    // 🗣️F-71-Q6 (유저 2026-11-05) 「초마다 짧은 눈금」.
    testWidgets('a tick stands at its foot where each second begins', (
      tester,
    ) async {
      // Ten seconds at 24 a second: frames 0..240.
      await pump(tester, frameCount: 241);
      final track = tester.getSize(find.byKey(k('track')));
      final marks = ticks(tester);
      expect(
        [for (final mark in marks) mark.left],
        [
          for (var second = 1; second < 10; second += 1)
            moreOrLessEquals(track.width * second * 24 / 240),
        ],
        reason: 'none on the track\'s two ends',
      );
      for (final mark in marks) {
        expect(mark.bottom, track.height - 1, reason: 'inside the hairline');
      }
    });

    testWidgets('a long source ticks fewer seconds, as the timeline rules '
        'its second lines (I-22 「겹칠때 생략」)', (tester) async {
      // Ten minutes: a second is two thirds of a pixel across the track, so
      // marks stand ten seconds apart — the timeline's rung at that width.
      await pump(tester, frameCount: 24 * 600 + 1);
      final track = tester.getSize(find.byKey(k('track')));
      final marks = ticks(tester);
      expect(marks, hasLength(59));
      expect(marks.first.left, moreOrLessEquals(track.width / 60));
    });

    testWidgets('a source shorter than a second has no tick', (tester) async {
      await pump(tester, frameCount: 24);
      expect(ticks(tester), isEmpty);
    });

    testWidgets('a track that may not seek stands off', (tester) async {
      List<int> inks() => [
        for (final rect in drawn(tester, 'track')) rect.color,
      ];
      await pump(tester, frameCount: 10, currentFrame: 4, onSeek: null);
      final off = inks();
      await pump(tester, frameCount: 10, currentFrame: 4);
      expect(inks(), isNot(off), reason: 'a track that seeks is drawn live');
    });
  });

  group('the buttons', () {
    testWidgets('play reports and shows the pause glyph while running', (
      tester,
    ) async {
      var pressed = 0;
      await pump(tester, frameCount: 10, onPlayPause: () => pressed += 1);
      expect(find.railIcon(Icons.play_arrow), findsOneWidget);
      await tester.tap(find.byKey(k('play')));
      expect(pressed, 1);

      await pump(tester, frameCount: 10, playing: true);
      expect(find.railIcon(Icons.pause), findsOneWidget);
    });

    testWidgets('with nothing to play, play stays where it is and is off', (
      tester,
    ) async {
      await pump(tester, frameCount: 10, onPlayPause: null);
      expect(tester.appIconButton(find.byKey(k('play'))).onPressed, isNull);
    });

    testWidgets('🗣️F-617: a step is told as a step, one frame either way — '
        'the surface counts it from where its playhead lands', (tester) async {
      final steps = <int>[];
      await pump(tester, frameCount: 10, currentFrame: 4, onStep: steps.add);
      await tester.tap(find.byKey(k('step-back')));
      await tester.tap(find.byKey(k('step-forward')));
      await tester.tap(find.byKey(k('step-forward')));
      expect(steps, [-1, 1, 1]);
    });

    testWidgets('the end buttons stop at the span that is kept', (
      tester,
    ) async {
      var seeked = -1;
      await pump(
        tester,
        frameCount: 100,
        currentFrame: 40,
        onSeek: (frame) => seeked = frame,
        range: span(10, 80),
      );
      await tester.tap(find.byKey(k('first')));
      expect(seeked, 10);
      await tester.tap(find.byKey(k('last')));
      expect(seeked, 80);
    });

    testWidgets('with no span — or one that cannot act — they go to the '
        'source\'s own ends', (tester) async {
      var seeked = -1;
      for (final range in [null, span(10, 80, null)]) {
        await pump(
          tester,
          frameCount: 100,
          currentFrame: 40,
          onSeek: (frame) => seeked = frame,
          range: range,
        );
        await tester.tap(find.byKey(k('first')));
        expect(seeked, 0);
        await tester.tap(find.byKey(k('last')));
        expect(seeked, 99);
      }
    });

    testWidgets('a bar that may not seek leaves all four where they are, '
        'off', (tester) async {
      await pump(
        tester,
        frameCount: 10,
        currentFrame: 5,
        onSeek: null,
        onStep: null,
      );
      for (final suffix in ['first', 'step-back', 'step-forward', 'last']) {
        expect(
          tester.appIconButton(find.byKey(k(suffix))).onPressed,
          isNull,
          reason: suffix,
        );
      }
    });
  });

  group('the sound', () {
    /// What the level meter's bars stand at, left and right.
    (double, double) bars(WidgetTester tester) {
      final painter =
          tester
                  .widget<CustomPaint>(
                    find.descendant(
                      of: find.byType(AudioLevelMeter),
                      matching: find.byType(CustomPaint),
                    ),
                  )
                  .painter!
              as RepaintOnProps;
      final (left, right, _) = painter.props as (double, double, Axis);
      return (left, right);
    }

    // 🗣️F-71-Q3 (유저 2026-11-05) 「재생 줄 소리 칸에」.
    testWidgets('the level meter stands after the bar, reads the device at '
        'each frame the sound plays, and is silent while it stands', (
      tester,
    ) async {
      final played = ValueNotifier<int?>(null);
      addTearDown(played.dispose);
      await pump(
        tester,
        frameCount: 10,
        sound: TransportSound(
          level: 1,
          muted: false,
          onLevelChanged: (_) {},
          onLevelSettled: (_) {},
          onMuteToggled: () {},
          played: played,
          peaks: () => (left: 0.5, right: 0.25),
        ),
      );
      expect(
        tester.getRect(find.byType(AudioLevelMeter)).left,
        greaterThan(tester.getRect(find.byKey(k('volume'))).right),
      );
      expect(bars(tester), (0.0, 0.0), reason: 'standing: silent');

      played.value = 3;
      await tester.pump();
      expect(bars(tester), (0.5, 0.25), reason: 'playing: the device');

      played.value = null;
      await tester.pump();
      expect(bars(tester), (0.0, 0.0), reason: 'stopped: silent again');
    });

    testWidgets('with no sound the meter keeps its seat, and reads nothing', (
      tester,
    ) async {
      await pump(tester, frameCount: 10);
      expect(
        tester.widget<AudioLevelMeter>(find.byType(AudioLevelMeter)).frames,
        isNull,
      );
      expect(bars(tester), (0.0, 0.0));
    });

    testWidgets('with no sound the cell stays where it is, off', (
      tester,
    ) async {
      await pump(tester, frameCount: 10);
      expect(tester.appIconButton(find.byKey(k('mute'))).onPressed, isNull);
      expect(
        tester.widget<FieldSlider>(find.byKey(k('volume'))).onChanged,
        isNull,
      );
    });

    testWidgets('the speaker reports, and wears the off glyph while muted', (
      tester,
    ) async {
      var toggles = 0;
      TransportSound sound({required bool muted}) => TransportSound(
        level: 0.7,
        muted: muted,
        onLevelChanged: (_) {},
        onLevelSettled: (_) {},
        onMuteToggled: () => toggles += 1,
        played: standing,
        peaks: silent,
      );
      await pump(tester, frameCount: 10, sound: sound(muted: false));
      expect(find.railIcon(Icons.volume_up), findsOneWidget);
      expect(
        tester.widget<FieldSlider>(find.byKey(k('volume'))).restingAccent,
        isNull,
      );
      await tester.tap(find.byKey(k('mute')));
      expect(toggles, 1);

      await pump(tester, frameCount: 10, sound: sound(muted: true));
      expect(find.railIcon(Icons.volume_off_outlined), findsOneWidget);
      final bar = tester.widget<FieldSlider>(find.byKey(k('volume')));
      expect(bar.value, 0.7, reason: 'muting keeps the level');
      expect(bar.restingAccent, AppColors.textDim, reason: 'and greys it');
    });

    testWidgets('the bar reports each step under the hand, and once where '
        'it is let go', (tester) async {
      final steps = <double>[];
      final settled = <double>[];
      await pump(
        tester,
        frameCount: 10,
        sound: TransportSound(
          level: 1,
          muted: false,
          onLevelChanged: steps.add,
          onLevelSettled: settled.add,
          onMuteToggled: () {},
          played: standing,
          peaks: silent,
        ),
      );
      final bar = tester.getRect(find.byKey(k('volume')));
      final gesture = await tester.startGesture(
        Offset(bar.left + bar.width * 0.75, bar.center.dy),
      );
      await gesture.moveTo(Offset(bar.left + bar.width * 0.25, bar.center.dy));
      await gesture.up();
      await tester.pump();
      expect(steps, isNotEmpty);
      expect(steps.last, moreOrLessEquals(0.25, epsilon: 0.02));
      expect(settled, hasLength(1));
      expect(settled.single, moreOrLessEquals(0.25, epsilon: 0.02));
    });
  });

  group('the range row', () {
    testWidgets('a press ON the in handle drags it, and seeks nothing', (
      tester,
    ) async {
      var seeked = -1;
      int? movedIn;
      await pump(
        tester,
        frameCount: 100,
        onSeek: (frame) => seeked = frame,
        range: span(0, 99, (start, _) => movedIn = start),
      );
      final gesture = await tester.startGesture(along(tester, 'range', 0.01));
      await gesture.moveTo(along(tester, 'range', 0.25));
      await gesture.up();
      await tester.pump();
      expect(movedIn, 25);
      expect(seeked, -1, reason: 'the range row never seeks');
    });

    testWidgets('the out handle stops at in rather than crossing it', (
      tester,
    ) async {
      int? movedIn;
      int? movedOut;
      await pump(
        tester,
        frameCount: 100,
        range: span(50, 99, (start, end) {
          movedIn = start;
          movedOut = end;
        }),
      );
      final gesture = await tester.startGesture(along(tester, 'range', 0.99));
      await gesture.moveTo(along(tester, 'range', 0.1));
      await gesture.up();
      await tester.pump();
      expect(movedIn, 50);
      expect(movedOut, 50);
    });

    testWidgets('a press away from both handles moves neither', (
      tester,
    ) async {
      final moves = <(int, int)>[];
      await pump(
        tester,
        frameCount: 101,
        range: span(10, 90, (start, end) => moves.add((start, end))),
      );
      final gesture = await tester.startGesture(along(tester, 'range', 0.5));
      await gesture.moveTo(along(tester, 'range', 0.7));
      await gesture.up();
      await tester.pump();
      expect(moves, isEmpty);
    });

    testWidgets('two handles on one frame part the way the hand goes', (
      tester,
    ) async {
      final moves = <(int, int)>[];
      Future<void> pull(double to) async {
        moves.clear();
        await pump(
          tester,
          frameCount: 101,
          range: span(50, 50, (start, end) => moves.add((start, end))),
        );
        final gesture = await tester.startGesture(along(tester, 'range', 0.5));
        await gesture.moveTo(along(tester, 'range', to));
        await gesture.up();
        await tester.pump();
      }

      await pull(0.2);
      expect(moves.last, (20, 50), reason: 'leftwards is IN');
      await pull(0.8);
      expect(moves.last, (50, 80), reason: 'rightwards is OUT');
    });

    testWidgets('each handle is the playhead\'s hairline, in the accent', (
      tester,
    ) async {
      await pump(
        tester,
        frameCount: 101,
        currentFrame: 50,
        range: span(25, 75),
      );
      final handles = drawn(
        tester,
        'range',
      ).where((rect) => rect.color == AppColors.accent.toARGB32()).toList();
      final playhead = drawn(
        tester,
        'track',
      ).where((rect) => rect.color == AppColors.text.toARGB32()).toList();
      expect(handles, hasLength(2));
      expect(playhead, hasLength(1));
      for (final handle in handles) {
        expect(handle.rect.width, playhead.single.rect.width);
        expect(handle.rect.width, 1);
      }
      final range = tester.getSize(find.byKey(k('range')));
      expect(handles.first.rect.left, moreOrLessEquals(range.width * 0.25));
      expect(handles.last.rect.right, moreOrLessEquals(range.width * 0.75));
    });

    testWidgets('a typed IN is one-based and lands inside the source', (
      tester,
    ) async {
      int? movedIn;
      await pump(
        tester,
        frameCount: 100,
        range: span(0, 40, (start, _) => movedIn = start),
      );
      await tester.tap(find.byKey(k('in-edit')));
      await tester.pump();
      expect(
        thePadsLitKeys(tester),
        (minus: false, point: false),
        reason: 'a frame is typed in digits alone',
      );
      await openThePadsKeyboard(tester);
      await tester.enterText(find.byKey(k('in-input')), '13');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(movedIn, 12);
    });

    testWidgets('a typed IN past OUT is pulled back to it', (tester) async {
      int? movedIn;
      await pump(
        tester,
        frameCount: 100,
        range: span(0, 40, (start, _) => movedIn = start),
      );
      await tester.tap(find.byKey(k('in-edit')));
      await tester.pump();
      await openThePadsKeyboard(tester);
      await tester.enterText(find.byKey(k('in-input')), '99');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(movedIn, 40);
    });

    testWidgets('a typed OUT before IN is pulled forward to it', (
      tester,
    ) async {
      int? movedOut;
      await pump(
        tester,
        frameCount: 100,
        range: span(30, 99, (_, end) => movedOut = end),
      );
      await tester.tap(find.byKey(k('out-edit')));
      await tester.pump();
      await openThePadsKeyboard(tester);
      await tester.enterText(find.byKey(k('out-input')), '5');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(movedOut, 30);
    });

    /// 🗣️tool-settings-panel-tidy (유저 2026-10-10): 「숫자 뒤에 ±와 연필」.
    testWidgets('IN\'s and OUT\'s ± step them a frame, held to the span', (
      tester,
    ) async {
      final moves = <(int, int)>[];
      await pump(
        tester,
        frameCount: 100,
        range: span(10, 40, (start, end) => moves.add((start, end))),
      );
      await tester.tap(find.byKey(k('in-step-up')));
      await tester.pump();
      await tester.tap(find.byKey(k('out-step-down')));
      await tester.pump();
      expect(moves, [(11, 40), (10, 39)]);
    });

    testWidgets('a span that can act on nothing keeps its row, off', (
      tester,
    ) async {
      await pump(tester, frameCount: 100, range: span(0, 99, null));
      for (final suffix in ['in', 'out']) {
        final readout = tester.widget<DragValueLabel>(
          find.ancestor(
            of: find.byKey(k(suffix)),
            matching: find.byType(DragValueLabel),
          ),
        );
        expect(readout.enabled, isFalse, reason: suffix);
      }
      expect(find.byKey(k('range')), findsOneWidget);
      // Nothing to report to: a pull on a handle is taken and goes nowhere.
      await tester.dragFrom(along(tester, 'range', 0.01), const Offset(80, 0));
      expect(tester.takeException(), isNull);
      expect(
        drawn(
          tester,
          'range',
        ).where((r) => r.color == AppColors.accent.toARGB32()),
        isEmpty,
        reason: 'the handles wear the accent only while they can move',
      );
    });
  });

  group('narrow', () {
    testWidgets('at its minimum width the bar lays out without running over', (
      tester,
    ) async {
      await pump(tester, frameCount: 96, range: span(0, 95));
      final minimum = TransportBar.minimumWidthIn(
        tester.element(find.byType(TransportBar)),
      );
      await pump(tester, frameCount: 96, range: span(0, 95), width: minimum);
      expect(tester.takeException(), isNull);
      expect(find.byKey(k('play')), findsOneWidget);
      expect(find.byKey(k('in')), findsOneWidget);
    });

    // 검증/서피스 2026-12-24, a film of 1500 cuts: 「1305 / 00」.
    testWidgets('🚨IN and OUT of a long film stand on one line, at the minimum '
        'width too', (tester) async {
      double tallest() => [
        for (final suffix in ['in', 'out'])
          tester
              .getSize(
                find.descendant(
                  of: find.byKey(k(suffix)),
                  matching: find.anyText(),
                ),
              )
              .height,
      ].reduce(math.max);
      await pump(tester, frameCount: 96, range: span(0, 95));
      final oneLine = tallest();
      final minimum = TransportBar.minimumWidthIn(
        tester.element(find.byType(TransportBar)),
      );
      for (final width in [barWidth, minimum]) {
        await pump(
          tester,
          frameCount: 130500,
          range: span(0, 130499),
          width: width,
        );
        expect(find.text('000001'), findsOneWidget);
        expect(find.text('130500'), findsOneWidget);
        expect(tallest(), oneLine, reason: '$width wide');
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('narrower than its buttons, the play row scales rather than '
        'overflow', (tester) async {
      await pump(tester, frameCount: 96, width: 90);
      expect(tester.takeException(), isNull);
      final bar = tester.getRect(find.byType(TransportBar));
      final first = tester.getRect(find.byKey(k('first')));
      final last = tester.getRect(find.byKey(k('last')));
      expect(first.left, greaterThanOrEqualTo(bar.left));
      expect(last.right, lessThanOrEqualTo(bar.right));
    });
  });
}

void _ignore() {}

void _ignoreFrame(int frame) {}

void _ignoreRange(int inFrame, int outFrame) {}
