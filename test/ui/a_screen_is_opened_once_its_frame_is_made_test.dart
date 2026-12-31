import 'dart:async';

import 'package:anicel/src/native/app_gpu_engine.dart';
import 'package:anicel/src/ui/engine_screen_texture.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🚨THE SURFACES OF A SCREEN ASKED FOR AS A FRAME IS LAID OUT ARE MADE ONCE
/// THAT FRAME IS (card a-frames-build-takes-a-fifth-of-a-second-under-the-
/// hand): the frame that crosses into a cut, or comes back to a project, is
/// not held up by them.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(openAppGpuEngine);

  late EngineScreenTexture screen;
  late List<({(int, int) size, SchedulerPhase asked})> opens;
  late int came;

  setUp(() {
    opens = [];
    came = 0;
    final opener = debugOpenEngineScreen;
    addTearDown(() => debugOpenEngineScreen = opener);
    debugOpenEngineScreen = (engine, width, height) {
      opens.add((
        size: (width, height),
        asked: SchedulerBinding.instance.schedulerPhase,
      ));
      return opener(engine, width, height);
    };
    screen = EngineScreenTexture(
      asks: () => true,
      opened: (_) => came += 1,
      letGo: () {},
      putUp: ({required behind}) {},
      sideStep: 64,
    )..start();
    addTearDown(() => screen.stop());
  });

  Widget laidOut(List<(int, int)> wanted) => LayoutBuilder(
    builder: (context, _) {
      for (final size in wanted) {
        screen.wanted = size;
        unawaited(screen.open());
      }
      return const SizedBox();
    },
  );

  Future<void> itComes(WidgetTester tester) async {
    for (var turn = 0; turn < 200 && came == 0; turn += 1) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
  }

  testWidgets('🎯it is opened after the frame that asks, with no frame more', (
    tester,
  ) async {
    await tester.pumpWidget(laidOut([(64, 64)]));
    expect(opens, [(size: (64, 64), asked: SchedulerPhase.idle)]);
    await itComes(tester);
    expect(came, 1);
    expect(screen.texture?.width, 64);
  });

  testWidgets('asked at two sizes in one frame, it is opened at the last', (
    tester,
  ) async {
    await tester.pumpWidget(laidOut([(64, 64), (128, 64)]));
    expect([for (final one in opens) one.size], [(128, 64)]);
    await itComes(tester);
    expect(screen.texture?.width, 128);
  });

  testWidgets('one let go before its frame is made is not opened', (
    tester,
  ) async {
    await tester.pumpWidget(
      LayoutBuilder(
        builder: (context, _) {
          screen.wanted = (64, 64);
          unawaited(screen.open());
          screen.stop();
          return const SizedBox();
        },
      ),
    );
    await tester.pump();
    expect(opens, isEmpty);
  });

  testWidgets('asked between frames, it is opened there and then', (
    tester,
  ) async {
    screen.wanted = (64, 64);
    unawaited(screen.open());
    expect(opens, hasLength(1));
    await itComes(tester);
    expect(came, 1);
  });
}
