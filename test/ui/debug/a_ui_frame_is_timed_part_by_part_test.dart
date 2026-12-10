import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/debug/frame_stats.dart';
import 'package:anicel/src/ui/debug/ui_frame_parts.dart';

/// The test binding wearing the production mixin (`AnicelBinding`).
class _TimedBinding extends AutomatedTestWidgetsFlutterBinding
    with UiFrameTimed {}

/// The test's clock, in microseconds, moved on by what a frame does.
int _now = 0;

/// A box whose build, layout and paint each take what it is told.
class _Costly extends LeafRenderObjectWidget {
  const _Costly({required this.build, required this.layout, required this.paint});

  final int build;
  final int layout;
  final int paint;

  @override
  RenderObject createRenderObject(BuildContext context) {
    _now += build;
    return _CostlyBox(layout, paint);
  }
}

class _CostlyBox extends RenderBox {
  _CostlyBox(this.layoutCost, this.paintCost);

  final int layoutCost;
  final int paintCost;

  @override
  void performLayout() {
    _now += layoutCost;
    size = constraints.biggest;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    _now += paintCost;
  }
}

/// A widget whose state takes [cost] to let go of — in the tree finalized,
/// the scene's part of a frame.
class _Leaving extends StatefulWidget {
  const _Leaving(this.cost);

  final int cost;

  @override
  State<_Leaving> createState() => _LeavingState();
}

class _LeavingState extends State<_Leaving> {
  @override
  void dispose() {
    _now += widget.cost;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

/// 🔬A frame of the UI's thread is timed part by part — the callbacks it
/// begins with, its build, layout, paint, the scene handed on and what ran
/// after it — and the longest is kept, for the debug window to say under
/// Flutter's longest builds (card the-start-of-every-stroke-stalls-on-the-
/// galaxy-tab: a first stroke's frame held the UI's thread 59 ms on a
/// Galaxy Tab, and nothing said on what).
void main() {
  _TimedBinding();

  setUp(() {
    _now = 0;
    UiFrameClock.debugMicros = () => _now;
    UiFrameClock.longest.forget();
  });

  tearDown(() => UiFrameClock.debugMicros = null);

  testWidgets('each part of a frame is the time it took', (tester) async {
    SchedulerBinding.instance.scheduleFrameCallback((_) => _now += 1000);
    SchedulerBinding.instance.addPostFrameCallback((_) => _now += 2000);
    await tester.pumpWidget(
      const _Costly(build: 3000, layout: 5000, paint: 7000),
    );

    final kept = UiFrameClock.longest.all.single;
    expect(kept.what.parts, (
      begin: 1000,
      build: 3000,
      layout: 5000,
      paint: 7000,
      scene: 0,
      after: 2000,
    ));
    expect(kept.micros, 16000, reason: 'the build Flutter times: no after');
  });

  testWidgets('what the tree let go of as it was finalized is the scene\'s',
      (tester) async {
    await tester.pumpWidget(const _Leaving(4000));
    UiFrameClock.longest.forget();
    await tester.pumpWidget(const SizedBox());

    final kept = UiFrameClock.longest.all.single;
    expect(kept.what.parts.scene, 4000);
    expect(kept.micros, 4000, reason: 'the scene is in the build Flutter times');
  });

  testWidgets('the longest frame is the one kept', (tester) async {
    await tester.pumpWidget(
      const _Costly(build: 0, layout: 9000, paint: 0),
    );
    await tester.pumpWidget(
      const SizedBox(child: _Costly(build: 0, layout: 1000, paint: 0)),
    );

    expect(UiFrameClock.longest.all.single.what.parts.layout, 9000);
  });

  testWidgets('the window says the longest in a row there whatever was '
      'told, and forgets it with the longest builds', (tester) async {
    expect(uiLongestRow(null), ' longest —');
    SchedulerBinding.instance.addPostFrameCallback((_) => _now += 2000);
    await tester.pumpWidget(
      const _Costly(build: 3000, layout: 5000, paint: 7000),
    );

    expect(
      uiLongestRow(UiFrameClock.longest.all.single),
      ' longest 15  begin 0  build 3  layout 5  paint 7  scene 0  after 2',
    );

    FrameStats.forgetTheLongest();

    expect(UiFrameClock.longest.all, isEmpty);
  });

  // The order is the law: the last mixin's `drawFrame` stands over every
  // other, and one that does not draw a frame is timed under it. No
  // compiler holds the app's binding to it.
  test('the app\'s binding wears it last among its mixins', () {
    final source = File(
      'lib/src/ui/ui_scale_binding.dart',
    ).readAsStringSync().replaceAll('\r\n', '\n');
    expect(source, contains('        LostScreenFrames,\n        UiFrameTimed {'));
  });
}
