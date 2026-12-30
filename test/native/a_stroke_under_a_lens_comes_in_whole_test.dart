import 'package:flutter/widgets.dart' show Offset, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart' show GpuScreen;

import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/native/app_gpu_engine.dart'
    show debugAppGpuEngineDone;
import 'package:anicel/src/ui/playback/frame_picture_view.dart';

import '../helpers/a_canvas_standing_on_a_frame.dart';
import '../helpers/an_app_on_the_glass.dart';
import '../helpers/settle_async.dart';

/// 🚨★★★A STROKE ON A ROW UNDER A LENS BLUR IS ALL OF IT THERE, however the
/// pen lifts: nothing of it seen goes and comes back, and what is seen once
/// all has landed is the frame laid whole — come back to from another frame,
/// and laid anew. With the canvas seen beneath the window, and in the app's
/// own frames.
///
/// 🗣️유저 2026-12-30 (card a-stroke-under-a-lens-blur-misses-a-rectangle):
/// 「중간에 비어있는 사각형같은게 있어서 그 공간에 있어야할 획부분이 안보이게
/// 되」 · 「펜 떼도 남아있고 다른 프레임 갔다오면 채워져. 1프레임만 사각
/// 빈공간 생겻다가 사라질때가있고 펜 떼도 쭉 남아있을때도있음」 — 🔬Surface
/// Pro 11, 25 quick lines of a mouse: 7 left a hole, which stayed on the frame
/// stepped away from and back to.
///
/// What such a row's lens makes is on its way for turns of the app's, and
/// they go on between the lift and the build that hands its cel.
void main() {
  opensTheEnginesScreens();

  /// The line every act starts from, this far from the canvas's middle.
  const drawn = Offset(-200, 0);
  const beside = Offset(-200, 40);

  Future<void> allLands(AppOnTheGlass app) async {
    await app.frames(1);
    expect(
      await settleAsync(
        app.tester,
        () => nothingOnItsWay(app.tester),
        step: const Duration(milliseconds: 16),
      ),
      isTrue,
      reason: 'LIVENESS: what the frame waits for comes',
    );
    // Up once the GPU is through with it, and the frame that shows it.
    for (var turn = 0; turn < 2; turn += 1) {
      await app.tester.runAsync(debugAppGpuEngineDone);
      await app.frames(2);
    }
  }

  Future<void> aLine(
    AppOnTheGlass app,
    Offset from, {
    bool eachSeen = true,
  }) async {
    final pen = await app.aLine(from, eachSeen: eachSeen);
    await pen.up();
  }

  final acts = <String, Future<void> Function(AppOnTheGlass app)>{
    'a line': (app) async {
      await aLine(app, beside);
      await _turns(app);
    },
    'short lines one after another': (app) async {
      for (var line = 1; line < 7; line += 1) {
        await aLine(app, Offset(-200, line * 20), eachSeen: line.isOdd);
        // Some begun before the build that hands the last one's cel.
        if (line % 3 != 0) {
          await _turns(app, milliseconds: line * 6);
        }
        if (line.isEven) {
          await app.frames(1);
        }
      }
    },
    'a line undone as the pen lifts': (app) async {
      await aLine(app, beside);
      app.session.undo();
      await _turns(app);
    },
    'the lens\'s radius made another as the pen lifts': (app) async {
      await aLine(app, beside);
      _blurs(app, 6);
      await _turns(app);
    },
    'another frame as the pen lifts, and back at once': (app) async {
      await aLine(app, beside);
      await _turns(app);
      app.session.selectFrameIndex(1);
      await app.frames(1);
      app.session.selectFrameIndex(0);
      await app.frames(1);
      app.seen.clear();
    },
  };

  for (final beneath in const [true, false]) {
    final how = beneath ? 'beneath the window' : 'in the app\'s own frames';
    for (final MapEntry(key: said, value: act) in acts.entries) {
      testWidgets('$said, seen $how', (tester) async {
        final madeBefore = GpuScreen.debugMade;
        final app = await AppOnTheGlass.open(tester, beneath: beneath);
        _blurs(app, 4);
        await allLands(app);
        await aLine(app, drawn);
        await allLands(app);
        expect(app.seen.last, greaterThan(100), reason: '⛔premise: a line');
        expect(app.seesThrough, beneath, reason: '⛔premise: seen $how');

        app.seen.clear();
        await act(app);
        await allLands(app);
        final seen = [...app.seen];

        app.session.selectFrameIndex(1);
        await allLands(app);
        app.session.selectFrameIndex(0);
        await allLands(app);
        final comeBackTo = app.seen.last;

        // None of its pictures kept: it is laid whole.
        app.session.selectFrameIndex(1);
        await allLands(app);
        tester
            .widget<FramePictureView>(theFramesPicture())
            .run
            .pictures
            .store
            .letGoUnpinnedWhere((_) => true);
        app.session.selectFrameIndex(0);
        await allLands(app);
        final whole = app.seen.last;

        expect(goesAndComesBack(seen), isFalse, reason: '$seen');
        expect(seen.last, whole, reason: 'once all has landed: $seen');
        expect(comeBackTo, whole, reason: 'come back to');
        await tester.pumpWidget(const SizedBox());
        // A lay of the walk's on its way through its lens as the app goes is
        // let go of once it has ended.
        expect(
          await settleAsync(
            tester,
            () => GpuScreen.debugUnfreedSince(madeBefore).isEmpty,
          ),
          isTrue,
          reason: 'every screen is let go of',
        );
      });
    }
  }
}

/// The row drawn on blurs through a lens [radius] out, in place of any it had.
void _blurs(AppOnTheGlass app, double radius) {
  final lens = LayerEffect.defaults(
    id: const EffectId('lens'),
    kind: EffectKind.cameraLensBlur,
  );
  app.session.effectsAndFx.updateLayerEffects(app.session.activeLayer!.id, [
    lens.withParameter('blurRadius', EffectParameter(value: radius)),
  ]);
}

/// Turns of the app's gone by in real time, no frame drawn in them: what
/// runs apart ends, and is told of.
Future<void> _turns(AppOnTheGlass app, {int milliseconds = 60}) async {
  for (var turn = 0; turn < 6; turn += 1) {
    await app.tester.runAsync(
      () => Future<void>.delayed(Duration(milliseconds: milliseconds ~/ 6)),
    );
    turnThePumpedClock(app.tester);
  }
}
