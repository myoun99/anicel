import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_frame_rate.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/native/windows_key_state.dart' show vkShift;
import 'package:anicel/src/services/input/modifier_keys.dart';
import 'package:anicel/src/ui/playback/canvas_playback_controller.dart';
import 'package:anicel/src/ui/playback/playback_actuation_gate.dart';
import 'package:anicel/src/ui/playback/playback_transport.dart';
import '../../helpers/fake_playback_transport.dart';

/// 🚨★★★ T28-c — 「재생 중 첫 작동은 정지이고, **정지일 뿐이다**」.
///
/// Both halves are load-bearing and each has its own test here: the
/// actuation STOPS, and the actuation does NOT also do its own job. A gate
/// that only did the first would be "stop and draw a stroke anyway", which
/// is the behaviour the user was describing when they said 「입력 일 안함」.
void main() {
  late CanvasPlaybackController controller;
  late PlaybackTransports transports;
  late int taps;

  CanvasPlaybackController build() => CanvasPlaybackController(
    resolveProject: () => Project(
      id: const ProjectId('p'),
      name: 'P',
      frameRate: const ProjectFrameRate.integer(10),
      createdAt: DateTime.utc(2026),
      tracks: [
        Track(
          id: const TrackId('t'),
          name: 'T',
          cuts: [
            Cut(
              id: const CutId('c'),
              name: 'c',
              layers: const [],
              duration: 8,
              canvasSize: const CanvasSize(width: 8, height: 8),
            ),
          ],
        ),
      ],
    ),
    resolveActiveCutId: () => const CutId('c'),
    resolveActiveTrackId: () => const TrackId('t'),
    resolveFrameRate: () => const ProjectFrameRate.integer(10),
  );

  Future<void> pumpGate(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlaybackActuationGate(
            transports: transports,
            // Focused on purpose: it puts the primary focus BELOW the gate,
            // which is the arrangement that proves the keyboard half cannot
            // work through the widget tree.
            child: Focus(
              autofocus: true,
              child: GestureDetector(
                onTap: () => taps += 1,
                child: const SizedBox.expand(
                  key: ValueKey<String>('work-surface'),
                  child: ColoredBox(color: Color(0xFF000000)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  setUp(() {
    controller = build();
    transports = PlaybackTransports()..add(controller);
    taps = 0;
  });

  tearDown(() {
    transports.dispose();
    controller.dispose();
  });

  group('the modifiers held, asked of the machine', () {
    late bool shift;
    late int asks;

    setUp(() {
      shift = false;
      asks = 0;
      ModifierKeys.debugWindowsKeyDown = (key) {
        asks += 1;
        return key == vkShift && shift;
      };
    });
    tearDown(() => ModifierKeys.debugWindowsKeyDown = null);

    /// A stroke's point, the hand's own.
    Future<TestGesture> pressed(WidgetTester tester) async {
      final hand = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey<String>('work-surface'))),
        kind: PointerDeviceKind.stylus,
      );
      addTearDown(hand.cancel);
      asks = 0;
      return hand;
    }

    testWidgets('🚨are not asked at the points of a stroke while nothing '
        'plays', (tester) async {
      await pumpGate(tester);
      final hand = await pressed(tester);
      for (var i = 0; i < 5; i += 1) {
        await hand.moveBy(const Offset(4, 0));
      }
      expect(asks, 0);
    });

    /// A pointer that only passes over, for the modifiers to be heard at.
    Future<TestGesture> hover(WidgetTester tester) async {
      final hand = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(hand.removePointer);
      await hand.addPointer(location: const Offset(10, 10));
      return hand;
    }

    testWidgets('as a run began are no press of it, let go while it plays — '
        'pressed while it does, they stop it', (tester) async {
      await pumpGate(tester);
      final hand = await hover(tester);
      shift = true;
      final other = FakePlaybackTransport();
      addTearDown(other.dispose);
      transports.add(other);
      other.play();
      await hand.moveTo(const Offset(20, 10));
      shift = false;
      await hand.moveTo(const Offset(30, 10));
      expect(other.isPlaying, isTrue, reason: 'held since before it');

      shift = true;
      await hand.moveTo(const Offset(40, 10));
      expect(other.isPlaying, isTrue, reason: 'not at its press');
      shift = false;
      await hand.moveTo(const Offset(50, 10));
      expect(other.isPlaying, isFalse, reason: 'let go with nothing after it');
      transports.remove(other);
    });

    testWidgets('and let go between two runs are no press of the second', (
      tester,
    ) async {
      await pumpGate(tester);
      final hand = await hover(tester);
      final other = FakePlaybackTransport();
      addTearDown(other.dispose);
      transports.add(other);
      other.play();
      shift = true;
      await hand.moveTo(const Offset(20, 10));
      other.stop();
      shift = false;
      await hand.moveTo(const Offset(30, 10));
      other.play();
      await hand.moveTo(const Offset(40, 10));
      expect(other.isPlaying, isTrue);
      transports.remove(other);
    });

    testWidgets('are heard of the transports the gate is handed next', (
      tester,
    ) async {
      await pumpGate(tester);
      final before = transports;
      transports = PlaybackTransports();
      addTearDown(before.dispose);
      await pumpGate(tester);
      final hand = await hover(tester);
      shift = true;
      final other = FakePlaybackTransport();
      addTearDown(other.dispose);
      transports.add(other);
      other.play();
      await hand.moveTo(const Offset(20, 10));
      shift = false;
      await hand.moveTo(const Offset(30, 10));
      expect(other.isPlaying, isTrue, reason: 'held since before it');
      transports.remove(other);
    });

    for (final (said, handed) in [
      ('built over', false),
      ('handed', true),
    ]) {
      testWidgets('as the gate is $said a run already going are no press of '
          'it, let go while it plays', (tester) async {
        if (handed) {
          await pumpGate(tester);
          final before = transports;
          transports = PlaybackTransports();
          addTearDown(before.dispose);
        }
        final other = FakePlaybackTransport();
        addTearDown(other.dispose);
        transports.add(other);
        other.play();
        shift = true;
        await pumpGate(tester);
        final hand = await hover(tester);
        await hand.moveTo(const Offset(20, 10));
        shift = false;
        await hand.moveTo(const Offset(30, 10));
        expect(other.isPlaying, isTrue);
        transports.remove(other);
      });
    }
  });

  testWidgets('stopped, the work surface does its own job', (tester) async {
    await pumpGate(tester);

    await tester.tap(find.byKey(const ValueKey<String>('work-surface')));
    await tester.pump();

    expect(taps, 1, reason: 'the gate is inert while nothing is playing');
    expect(controller.isPlaying, isFalse);
  });

  testWidgets('a pointer down while playing STOPS, and the surface never '
      'sees it', (tester) async {
    await pumpGate(tester);
    controller.attachTicker(const TestVSync());
    controller.play(scope: PlaybackScope.activeCut);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('work-surface')));
    await tester.pump();

    expect(controller.isPlaying, isFalse);
    expect(taps, 0, reason: '「뭘 하든 정지만. 입력 일 안함」');

    controller.detachTicker();
  });

  testWidgets('🚨whether a run plays is asked as a press comes, not as of the '
      'last frame', (tester) async {
    await pumpGate(tester);
    final surface = find.byKey(const ValueKey<String>('work-surface'));
    controller.attachTicker(const TestVSync());

    controller.play(scope: PlaybackScope.activeCut);
    await tester.tap(surface);
    expect(controller.isPlaying, isFalse, reason: 'right behind its start');
    expect(taps, 0);
    await tester.pump();

    controller.play(scope: PlaybackScope.activeCut);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    expect(controller.isPlaying, isFalse, reason: 'premise');
    await tester.tap(surface);
    expect(taps, 1, reason: 'right behind the key that stopped it');

    controller.detachTicker();
  });

  testWidgets('the fingers of the hand that stops a run are one press', (
    tester,
  ) async {
    await pumpGate(tester);
    final surface = find.byKey(const ValueKey<String>('work-surface'));
    controller.attachTicker(const TestVSync());
    controller.play(scope: PlaybackScope.activeCut);
    await tester.pump();

    final first = await tester.startGesture(tester.getCenter(surface));
    await tester.tapAt(tester.getCenter(surface) + const Offset(60, 0));
    await first.up();
    expect(controller.isPlaying, isFalse);
    expect(taps, 0);

    await tester.pump();
    await tester.tap(surface);
    expect(taps, 1, reason: 'and the next press is its own');

    controller.detachTicker();
  });

  /// ⚠️This asserts the STOP only, not that the key vanished from the focus
  /// tree — 실측: Flutter dispatches the key message to focus even when a
  /// [HardwareKeyboard] handler claims it, so no widget can make a key
  /// disappear from below. The CONSUMING half of the law is enforced where
  /// bound actuations actually arrive, in the editor's action funnel
  /// (`_consumedByPlayback`), and `home_page`'s own tests cover it.
  testWidgets('a key down while playing STOPS the transport', (tester) async {
    await pumpGate(tester);
    controller.attachTicker(const TestVSync());
    controller.play(scope: PlaybackScope.activeCut);
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pump();

    expect(controller.isPlaying, isFalse);

    controller.detachTicker();
  });

  testWidgets('⛔hover and plain movement are NOT actuations — '
      '「커서만 움직여도 재생이 죽으면 데스크톱에서 못 쓴다」', (tester) async {
    await pumpGate(tester);
    controller.attachTicker(const TestVSync());
    controller.play(scope: PlaybackScope.activeCut);
    await tester.pump();

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await tester.pump();
    await mouse.moveTo(tester.getCenter(find.byType(SizedBox)));
    await tester.pump();

    expect(
      controller.isPlaying,
      isTrue,
      reason: 'the cursor crossed the whole editor and playback survived',
    );

    controller.stop();
    controller.detachTicker();
  });

  group('D13: the navigation hole', () {
    final regionKey = GlobalKey(debugLabel: 'test-navigation-region');
    late int regionTaps;

    Future<void> pumpGateWithRegion(WidgetTester tester) async {
      regionTaps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlaybackActuationGate(
              transports: transports,
              navigationRegion: (key: regionKey, transport: controller),
              child: Column(
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () => taps += 1,
                      child: const SizedBox.expand(
                        key: ValueKey<String>('work-surface'),
                        child: ColoredBox(color: Color(0xFF000000)),
                      ),
                    ),
                  ),
                  SizedBox(
                    key: regionKey,
                    height: 200,
                    width: double.infinity,
                    child: GestureDetector(
                      key: const ValueKey<String>('nav-region'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => regionTaps += 1,
                      child: const ColoredBox(color: Color(0xFF222222)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('a press INSIDE the region NAVIGATES — playback keeps '
        'playing and the region does its own job', (tester) async {
      await pumpGateWithRegion(tester);
      controller.attachTicker(const TestVSync());
      controller.play(scope: PlaybackScope.activeCut);
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey<String>('nav-region')));
      await tester.pump();

      expect(
        controller.isPlaying,
        isTrue,
        reason: 'D13: pan/zoom keep working during playback — a canvas '
            'press is navigation, not an actuation to stop on',
      );
      expect(regionTaps, 1, reason: 'the press reached the canvas');

      controller.stop();
      controller.detachTicker();
    });

    testWidgets('a press OUTSIDE the region keeps the whole T28-c law: '
        'stop, and the surface never sees it', (tester) async {
      await pumpGateWithRegion(tester);
      controller.attachTicker(const TestVSync());
      controller.play(scope: PlaybackScope.activeCut);
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey<String>('work-surface')));
      await tester.pump();

      expect(controller.isPlaying, isFalse);
      expect(taps, 0, reason: '「뭘 하든 정지만. 입력 일 안함」 — unchanged '
          'everywhere the canvas is not');

      controller.detachTicker();
    });

    testWidgets('an opaque surface OVER the region keeps the stop law — '
        'the hit PATH decides, never the rectangle (the floating timeline '
        'overlaps the canvas panel\'s rect)', (tester) async {
      regionTaps = 0;
      var overlayTaps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlaybackActuationGate(
              transports: transports,
              navigationRegion: (key: regionKey, transport: controller),
              child: Stack(
                children: [
                  SizedBox.expand(
                    key: regionKey,
                    child: GestureDetector(
                      key: const ValueKey<String>('nav-region'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => regionTaps += 1,
                      child: const ColoredBox(color: Color(0xFF222222)),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 200,
                    child: GestureDetector(
                      key: const ValueKey<String>('floating-overlay'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => overlayTaps += 1,
                      child: const ColoredBox(color: Color(0xFF444444)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      controller.attachTicker(const TestVSync());
      controller.play(scope: PlaybackScope.activeCut);
      await tester.pump();

      // The overlay sits INSIDE the region's rectangle but on top of it:
      // a press there is the overlay's, so the gate must stop + consume.
      await tester.tap(
        find.byKey(const ValueKey<String>('floating-overlay')),
      );
      await tester.pump();

      expect(
        controller.isPlaying,
        isFalse,
        reason: 'a surface floating over the canvas keeps T28-c whole',
      );
      expect(overlayTaps, 0, reason: 'stopped AND consumed');
      expect(regionTaps, 0);

      controller.detachTicker();
    });

    testWidgets('a TRANSLUCENT surface over everything does not close the '
        'hole — the path CLAIM decides, not the first entry (the media '
        'drop target wraps the whole canvas tab in translucent MetaData)', (
      tester,
    ) async {
      regionTaps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PlaybackActuationGate(
              transports: transports,
              navigationRegion: (key: regionKey, transport: controller),
              child: Stack(
                children: [
                  SizedBox.expand(
                    key: regionKey,
                    child: GestureDetector(
                      key: const ValueKey<String>('nav-region'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => regionTaps += 1,
                      child: const ColoredBox(color: Color(0xFF222222)),
                    ),
                  ),
                  // A full-bleed DragTarget-shaped layer: translucent,
                  // claims nothing, joins every hit path first.
                  const Positioned.fill(
                    child: MetaData(
                      behavior: HitTestBehavior.translucent,
                      child: SizedBox.expand(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      controller.attachTicker(const TestVSync());
      controller.play(scope: PlaybackScope.activeCut);
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey<String>('nav-region')));
      await tester.pump();

      expect(
        controller.isPlaying,
        isTrue,
        reason: 'path.first is the translucent layer, but the press '
            'CLAIMED into the region — it must navigate',
      );
      expect(regionTaps, 1);

      controller.stop();
      controller.detachTicker();
    });

    testWidgets('while playing, semantic ACTIONS under the gate are inert '
        '— AbsorbPointer\'s other half, kept by the custom absorber', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpGateWithRegion(tester);
      final node = tester.getSemantics(
        find.byKey(const ValueKey<String>('work-surface')),
      );
      expect(node.areUserActionsBlocked, isFalse, reason: 'idle = inert gate');

      controller.attachTicker(const TestVSync());
      controller.play(scope: PlaybackScope.activeCut);
      await tester.pump();

      expect(
        tester
            .getSemantics(find.byKey(const ValueKey<String>('work-surface')))
            .areUserActionsBlocked,
        isTrue,
        reason: 'assistive-tech activations bypass pointer hit tests — '
            'blocking the actions is the only way T28-c holds for them',
      );

      controller.stop();
      await tester.pump();
      controller.detachTicker();
      handle.dispose();
    });

    testWidgets('a trackpad PAN-ZOOM outside the region stops playback — '
        'pinch/two-finger pan are actuations too (「휠/줌」)', (tester) async {
      await pumpGateWithRegion(tester);
      controller.attachTicker(const TestVSync());
      controller.play(scope: PlaybackScope.activeCut);
      await tester.pump();

      final gesture = await tester.createGesture(
        kind: PointerDeviceKind.trackpad,
      );
      await gesture.panZoomStart(
        tester.getCenter(find.byKey(const ValueKey<String>('work-surface'))),
      );
      await tester.pump();
      await gesture.panZoomEnd();
      await tester.pump();

      expect(
        controller.isPlaying,
        isFalse,
        reason: 'the old gate absorbed the pinch but never stopped — a '
            'consumed actuation with no stop breaks both T28-c halves',
      );

      controller.detachTicker();
    });

    testWidgets('idle, the region is nothing special — both surfaces do '
        'their jobs', (tester) async {
      await pumpGateWithRegion(tester);

      await tester.tap(find.byKey(const ValueKey<String>('nav-region')));
      await tester.tap(find.byKey(const ValueKey<String>('work-surface')));
      await tester.pump();

      expect(regionTaps, 1);
      expect(taps, 1);
      expect(controller.isPlaying, isFalse);
    });

    /// 🚨★★★THE HOLE BELONGS TO ITS OWN RUN. D13's promise that a stroke
    /// cannot leak through it rests on the canvas panel swapping its
    /// content during a canvas run. While a MEDIA VIEWER is the thing
    /// playing, the panel is showing the drawing surface, so an
    /// unconditional hole would draw.
    testWidgets('while somebody ELSE plays, the region is not a hole — '
        'the press stops and never lands', (tester) async {
      final viewer = FakePlaybackTransport();
      addTearDown(viewer.dispose);
      transports.add(viewer);
      await pumpGateWithRegion(tester);
      viewer.play();
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey<String>('nav-region')));
      await tester.pump();

      expect(viewer.isPlaying, isFalse, reason: 'the actuation stopped it');
      expect(
        regionTaps,
        0,
        reason: 'D13 is 「재생 중 팬·줌」 for the CANVAS run; with the '
            'drawing surface mounted, a hole here would draw a stroke',
      );
    });
  });

  /// 🚨★★★EXCLUSIVE PLAYBACK, BOTH DIRECTIONS (유저 2026-09-07
  /// `exclusive`). The canvas→viewer direction always worked because the
  /// viewer's button sits under this gate. This group is the direction
  /// that did not exist: the gate holding a `CanvasPlaybackController` by
  /// its concrete type could not hear a media viewer's own timer.
  group('every transport, not just the canvas', () {
    late FakePlaybackTransport viewer;

    setUp(() {
      viewer = FakePlaybackTransport();
      transports.add(viewer);
    });

    tearDown(() => viewer.dispose());

    testWidgets('a press while a NON-canvas transport plays stops it and is '
        'consumed', (tester) async {
      await pumpGate(tester);
      viewer.play();
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey<String>('work-surface')));
      await tester.pump();

      expect(viewer.isPlaying, isFalse);
      expect(taps, 0, reason: '「뭘 하든 정지만. 입력 일 안함」 — the law does '
          'not care WHICH transport is running');
    });

    testWidgets('a key down while a NON-canvas transport plays stops it', (
      tester,
    ) async {
      await pumpGate(tester);
      viewer.play();
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
      await tester.pump();

      expect(viewer.isPlaying, isFalse);
    });

    /// The second press is the law showing through, not a bug — 유저
    /// 2026-09-08 asked exactly this and said 「그대로 둠. 그게 직관적임」.
    testWidgets('the SECOND actuation does its job, whichever transport was '
        'the one playing', (tester) async {
      await pumpGate(tester);
      viewer.play();
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey<String>('work-surface')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('work-surface')));
      await tester.pump();

      expect(taps, 1);
    });

    testWidgets('a REMOVED transport no longer arms the gate — a closed '
        'viewer tab must not answer 「재생 중」 forever', (tester) async {
      await pumpGate(tester);
      viewer.play();
      await tester.pump();
      transports.remove(viewer);
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey<String>('work-surface')));
      await tester.pump();

      expect(taps, 1, reason: 'the gate is inert once nothing it knows plays');
      expect(viewer.stops, 0, reason: 'and it stops what it no longer holds');
    });

    testWidgets('the canvas keeps its own half of the law with a second '
        'transport registered', (tester) async {
      await pumpGate(tester);
      controller.attachTicker(const TestVSync());
      controller.play(scope: PlaybackScope.activeCut);
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey<String>('work-surface')));
      await tester.pump();

      expect(controller.isPlaying, isFalse);
      expect(taps, 0);

      controller.detachTicker();
    });
  });

  testWidgets('the SECOND actuation does its job — the gate is only in the '
      'way while playing', (tester) async {
    await pumpGate(tester);
    controller.attachTicker(const TestVSync());
    controller.play(scope: PlaybackScope.activeCut);
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey<String>('work-surface')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('work-surface')));
    await tester.pump();

    expect(taps, 1, reason: 'the first was consumed, the second was not');

    controller.detachTicker();
  });
}
