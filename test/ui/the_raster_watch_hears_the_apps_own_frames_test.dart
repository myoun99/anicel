import 'dart:async';
import 'dart:io';
import 'dart:ui' show FrameTiming;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/native/lost_screen.dart';
import 'package:anicel/src/ui/look_only_frames.dart';
import 'package:anicel/src/ui/lost_screen_frames.dart';
import 'package:anicel/src/ui/raster_watch.dart';

/// The test binding with the PRODUCTION mixins that decide whether a frame
/// is drawn, in the order the app's binding wears them (`AnicelBinding`):
/// `flutter_test`'s own draws every frame it begins, and a watch that counted
/// frames begun would go green under it.
class _WatchedBinding extends AutomatedTestWidgetsFlutterBinding
    with RasterWatchFrames, LookOnlyFrames, LostScreenFrames {}

/// [RasterWatch] is fed by the app's own frames once `main` installs it:
/// each frame DRAWN is one handed over, and what the engine says drawn is
/// heard (board a-real-gpu-reset-went-unheard-on-the-main-pc).
void main() {
  final binding = _WatchedBinding();

  /// A frame of the app's, built. ⚠️The test binding draws a frame only
  /// where one was asked for, and a test's body starts with none: a bare
  /// pump builds nothing.
  Future<void> built(WidgetTester tester) async {
    tester.binding.scheduleFrame();
    await tester.pump();
  }

  /// As the engine says frames drawn: a batch, a timing each.
  void saidDrawn(WidgetTester tester, List<int> frames) =>
      tester.binding.platformDispatcher.onReportTimings!([
        for (final frame in frames)
          FrameTiming(
            vsyncStart: 0,
            buildStart: 0,
            buildFinish: 0,
            rasterStart: 0,
            rasterFinish: 0,
            rasterFinishWallTime: 0,
            frameNumber: frame,
          ),
      ]);

  test('main installs it before the app is run', () {
    final source = File('lib/main.dart').readAsStringSync();
    final (installed, run) = (
      source.indexOf('RasterWatch.install();'),
      source.indexOf('runApp('),
    );
    expect(installed, isNonNegative, reason: 'main installs it');
    expect(installed, lessThan(run), reason: 'from the first frame');
  });

  // The order is the law: a mixin's `drawFrame` stands over the ones listed
  // before it, and the watch's is to stand under every one that may not
  // draw. No compiler holds the app's binding to it.
  test('the app\'s binding wears the watch first among its mixins', () {
    final source = File(
      'lib/src/ui/ui_scale_binding.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    expect(
      source,
      contains(
        'class AnicelBinding extends WidgetsFlutterBinding\n'
        '    with\n'
        '        RasterWatchFrames,\n',
      ),
    );
  });

  testWidgets('a frame built is one handed over, and what the engine says '
      'drawn — the newest of a batch, in whatever order — is what the '
      'raster thread is back from', (tester) async {
    RasterWatch.install();
    addTearDown(RasterWatch.debugForget);
    final frame = tester.binding.platformDispatcher.frameData.frameNumber;

    await built(tester);
    expect(
      RasterWatch.handedOverAt,
      isNot(DateTime(0)),
      reason: 'LIVENESS — a frame was built, and handed over',
    );
    saidDrawn(tester, [frame]);
    await tester.binding.delayed(RasterWatch.patience * 2);
    expect(RasterWatch.stood.value, isNull, reason: 'said drawn');

    RasterWatch.handedOver(frame + 9);
    saidDrawn(tester, [frame + 3, frame + 9, frame + 5]);
    await tester.binding.delayed(RasterWatch.patience * 2);
    expect(RasterWatch.stood.value, isNull, reason: 'the newest of them');

    await built(tester);
    await tester.binding.delayed(RasterWatch.patience);
    expect(
      RasterWatch.stood.value?.handedOver,
      frame,
      reason: 'handed over, and never said drawn',
    );
  });

  // 검증 (2026-11-23, board a-frame-handed-over-after-the-loss-word-is-not-
  // said-drawn): the screen said gone, and ten seconds on the watch wrote
  // that the raster thread stood — of frames the app itself did not draw.
  testWidgets('a frame begun and not drawn — the screen gone, or asked for '
      'only to look — is no frame handed over', (tester) async {
    RasterWatch.install();
    addTearDown(RasterWatch.debugForget);
    addTearDown(LostScreen.debugForget);
    await built(tester);
    final frame = tester.binding.platformDispatcher.frameData.frameNumber;
    saidDrawn(tester, [frame]);
    final handedOverAt = RasterWatch.handedOverAt;
    expect(handedOverAt, isNot(DateTime(0)), reason: '⛔premise: heard');

    askOnlyToLook(binding.scheduleFrame);
    await tester.pump();
    expect(
      RasterWatch.handedOverAt,
      handedOverAt,
      reason: 'asked only to look, and not drawn',
    );

    LostScreen.debugGo();
    await built(tester);
    await built(tester);
    expect(RasterWatch.handedOverAt, handedOverAt, reason: 'the screen went');
    await tester.binding.delayed(RasterWatch.patience * 2);
    expect(RasterWatch.stood.value, isNull, reason: 'no raster thread waited');
  });

  testWidgets('forgotten, it hears no frame and no word of one — a test '
      'leaves the next no wait of its frames — till it is installed again', (
    tester,
  ) async {
    RasterWatch.install();
    addTearDown(RasterWatch.debugForget);
    final frame = tester.binding.platformDispatcher.frameData.frameNumber;
    RasterWatch.debugForget();

    // The binding says the frame all the same: what it was asked once is
    // asked for good.
    await built(tester);
    expect(RasterWatch.handedOverAt, DateTime(0), reason: 'no frame heard');
    saidDrawn(tester, [frame + 50]);

    RasterWatch.install();
    await built(tester);
    await tester.binding.delayed(RasterWatch.patience);
    expect(
      RasterWatch.stood.value?.handedOver,
      frame,
      reason: 'installed again, a frame is heard',
    );
    expect(
      RasterWatch.stood.value?.drawn,
      -1,
      reason: 'what was said drawn while it was forgotten was not heard',
    );
  });

  // 🗣️관제 2026-12-01 17:18 (board
  // the-screen-stands-again-but-the-apps-own-pictures-do-not): what a
  // screen that stood again asks, for the loss file.
  group('the first frame handed over once it is asked for', () {
    /// What [RasterWatch.theNextFrameHandedOver] answered, once it has.
    List<FrameSaidDrawn> asked() {
      final answers = <FrameSaidDrawn>[];
      unawaited(RasterWatch.theNextFrameHandedOver().then(answers.add));
      return answers;
    }

    /// The frame a test's tree is taken down in is one handed over too,
    /// and nothing says it drawn: the watch is forgotten before it.
    void leave() => RasterWatch.debugForget();

    testWidgets('is answered when the engine says it drawn — by its own '
        'word of a batch, with when the app handed it over', (tester) async {
      RasterWatch.install();
      addTearDown(RasterWatch.debugForget);
      addTearDown(() => RasterWatch.debugClockOverride = null);
      final frame = tester.binding.platformDispatcher.frameData.frameNumber;
      await built(tester);
      saidDrawn(tester, [frame]);

      final answers = asked();
      saidDrawn(tester, [frame + 5]);
      await tester.pump();
      expect(answers, isEmpty, reason: 'no frame was handed over since');

      final first = DateTime(2026, 12, 1, 16, 22, 8, 650);
      RasterWatch.debugClockOverride = () => first;
      await built(tester);
      RasterWatch.debugClockOverride = () => DateTime(2026, 12, 1, 16, 22, 9);
      RasterWatch.handedOver(frame + 1);
      await tester.pump();
      expect(answers, isEmpty, reason: 'handed over, and not said drawn');

      saidDrawn(tester, [frame + 2, frame, frame + 1]);
      await tester.pump();
      expect(answers, hasLength(1));
      expect(answers.single.frame, frame, reason: 'the first since');
      expect(answers.single.handedOverAt, first);
      expect(
        answers.single.said.frameNumber,
        frame,
        reason: 'its own word, in whatever order the batch came',
      );

      saidDrawn(tester, [frame + 3]);
      await tester.pump();
      expect(answers, hasLength(1), reason: 'answered once, and let go');
      leave();
    });

    testWidgets('where the engine says nothing of it — a newer frame was '
        'handed over before the raster thread took it up — is answered by '
        'the oldest later word', (tester) async {
      RasterWatch.install();
      addTearDown(RasterWatch.debugForget);
      final frame = tester.binding.platformDispatcher.frameData.frameNumber;

      final answers = asked();
      RasterWatch.handedOver(frame + 3);
      saidDrawn(tester, [frame + 2]);
      await tester.pump();
      expect(answers, isEmpty, reason: 'a word of a frame before it');

      saidDrawn(tester, [frame + 6, frame + 4]);
      await tester.pump();
      expect(answers.single.frame, frame + 3);
      expect(answers.single.said.frameNumber, frame + 4);
      leave();
    });

    testWidgets('is never answered where nothing is heard, nor once the '
        'watch was forgotten — a test leaves the next none to answer', (
      tester,
    ) async {
      addTearDown(RasterWatch.debugForget);
      final frame = tester.binding.platformDispatcher.frameData.frameNumber;

      final unheard = asked();
      RasterWatch.install();
      RasterWatch.handedOver(frame + 1);
      saidDrawn(tester, [frame + 1]);
      await tester.pump();
      expect(unheard, isEmpty, reason: 'asked while nothing was heard');

      final forgotten = asked();
      RasterWatch.debugForget();
      RasterWatch.install();
      RasterWatch.handedOver(frame + 2);
      saidDrawn(tester, [frame + 2]);
      await tester.pump();
      expect(forgotten, isEmpty, reason: 'forgotten with the watch');

      final heard = asked();
      RasterWatch.handedOver(frame + 3);
      saidDrawn(tester, [frame + 3]);
      await tester.pump();
      expect(heard, hasLength(1), reason: 'LIVENESS — asked while heard');
      leave();
    });
  });
}
