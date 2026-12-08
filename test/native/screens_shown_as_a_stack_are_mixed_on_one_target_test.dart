import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/app_gpu_engine.dart';

import '../helpers/a_shown_surface.dart';

/// 🗣️유저 (card a-cut-change-remounts-every-timeline-row-Q2): 「한 화면에
/// 섞어 그린다(근본)」 — the two cuts of an O.L are shown on one target,
/// each from its one kept picture ([GpuScreen.showStack]). What a stack
/// lays is the engine's to pin (rust/src/kernels/composite/screen_tests.rs
/// and abi/tests.rs, every word of the C ABI); here, that each step the
/// binding spells reaches it: one screen through a stack is its canvas,
/// two mixed are neither alone and the second is cut to its box, a
/// checker lays its cells from its origin — and a freed screen in a stack
/// is refused by name.
void main() {
  const whole = (0, 0, 64, 48);
  const identity = [1.0, 0.0, 0.0, 0.0, 1.0, 0.0];
  const red = 0xFF0000FF;
  const blue = 0xFFFF0000;

  late GpuPool pool;
  setUp(() => pool = GpuPool(appGpuEngine, 1 << 30));
  tearDown(() => pool.free());

  /// A screen of the target's size, [colour] composed on it whole.
  Future<GpuScreen> screenOf(int colour) async {
    final plan = GpuPlan(appGpuEngine)..solid(colour, 0, 0, 64, 48);
    addTearDown(plan.free);
    final screen = GpuScreen(appGpuComposite, whole);
    addTearDown(screen.free);
    await screen.compose(pool, plan, whole);
    return screen;
  }

  /// What [draw] leaves on a target of [whole] holding nothing before.
  Future<List<int>> drawn(void Function(GpuSurface target) draw) async {
    final target = shownSurfaceOf(64, 48);
    addTearDown(target.free);
    draw(target);
    await appGpuEngine.done();
    return target.read();
  }

  /// The texel at ([x], [y]) of [texels], premultiplied RGBA.
  List<int> texel(List<int> texels, int x, int y) =>
      texels.sublist((y * 64 + x) * 4, (y * 64 + x) * 4 + 4);

  GpuShowScreen nearest(GpuScreen screen) => GpuShowScreen(
    screen,
    inverse: identity,
    sampling: GpuSampling.nearest,
  );

  test('one screen through a stack is its canvas', () async {
    final screen = await screenOf(red);

    final stacked = await drawn(
      (target) => GpuScreen.showStack(appGpuComposite, target, [
        nearest(screen),
      ], rect: whole),
    );

    expect(stacked, [for (var i = 0; i < 64 * 48; i++) ...[255, 0, 0, 255]]);
  });

  test('two screens mixed at a strength are neither alone, the second cut '
      'to its box', () async {
    final under = await screenOf(red);
    final over = await screenOf(blue);
    const box = ((8.0, 6.0), (40.0, 6.0), (40.0, 30.0), (8.0, 30.0));

    final mixed = await drawn(
      (target) => GpuScreen.showStack(appGpuComposite, target, [
        nearest(under),
        const GpuShowOpen(),
        nearest(over),
        const GpuShowWithin(box),
        const GpuShowClose(opacity: 32768),
      ], rect: whole),
    );

    final inside = texel(mixed, 20, 20);
    expect(inside, isNot([255, 0, 0, 255]), reason: 'not the first alone');
    expect(inside, isNot([0, 0, 255, 255]), reason: 'not the second alone');
    expect(inside[0], closeTo(128, 1), reason: 'half of each');
    expect(inside[2], closeTo(128, 1), reason: 'half of each');
    expect(texel(mixed, 50, 40), [255, 0, 0, 255], reason: 'past the box');
  });

  test('a checker, a quadrilateral of a colour and a solid lay what they '
      'say', () async {
    const box = ((0.0, 0.0), (32.0, 0.0), (32.0, 16.0), (0.0, 16.0));
    final laid = await drawn(
      (target) => GpuScreen.showStack(appGpuComposite, target, [
        const GpuShowQuad.checker(
          box,
          light: 0xFFFFFFFF,
          dark: 0xFFCCCCCC,
          cell: 8,
          origin: (0, 0),
        ),
        const GpuShowQuad.colour(
          ((0.0, 32.0), (16.0, 32.0), (16.0, 48.0), (0.0, 48.0)),
          blue,
        ),
        const GpuShowSolid(red, (48, 0, 64, 8)),
      ], rect: whole),
    );

    expect(texel(laid, 3, 3), [255, 255, 255, 255], reason: 'a light cell');
    expect(texel(laid, 11, 3), [0xCC, 0xCC, 0xCC, 255], reason: 'a dark one');
    expect(texel(laid, 11, 11), [255, 255, 255, 255], reason: 'light again');
    expect(texel(laid, 8, 40), [0, 0, 255, 255], reason: 'the colour');
    expect(texel(laid, 56, 4), [255, 0, 0, 255], reason: 'the solid');
    expect(texel(laid, 40, 40), [0, 0, 0, 0], reason: 'nothing elsewhere');
  });

  test('a freed screen in a stack is refused by name', () {
    final freed = GpuScreen(appGpuComposite, whole)..free();
    final target = shownSurfaceOf(64, 48);
    addTearDown(target.free);

    expect(
      () => GpuScreen.showStack(appGpuComposite, target, [
        nearest(freed),
      ], rect: whole),
      throwsA(
        isA<GpuRefused>().having(
          (refused) => refused.message,
          'message',
          'a screen was asked after it was freed',
        ),
      ),
    );
  });
}
