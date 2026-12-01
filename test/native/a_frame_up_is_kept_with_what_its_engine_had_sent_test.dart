import 'dart:async';
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/screen_texture.dart';
import 'package:anicel/src/ui/debug/debug_window.dart' show submitsIn;

/// 🚨A SCREEN'S FRAME THAT WENT UP IS KEPT, AMONG THE LONGEST, WITH WHAT ITS
/// ENGINE HAD SENT THE GPU THEN (`ScreenTexture.longestUps`): the debug
/// window names the submits of the longest frame by it, read after the
/// frame is gone.
///
/// 🗣️관제 2026-12-01 (cards the-first-stroke-on-a-cel-just-moved-to-
/// stalls-a-fifth-of-a-second · a-transform-box-that-ended-keeps-its-
/// mask-and-pictures-alive): 「최악값이 새로 서는 순간 engine
/// .unfinishedSubmits 를 한 번 찍어 디버그 창 한 줄」.
///
/// ⛔A SCREEN ON AN ENGINE OF THE TEST'S OWN, HANDED IT AS THE APP'S ARE
/// (`_AlternatedTextures.open`): what a test tells a screen went up
/// (`debugWentUp`) says nothing of what the screen asks its engine, and a
/// widget test's screens are opened with none (flutter_test_config.dart,
/// `_screenOnASurface`).
void main() {
  late GpuEngine engine;
  late GpuPool pool;
  late Pointer<Uint8> tile;

  setUp(() {
    ScreenTexture.debugForgetUps();
    engine = GpuEngine.onFirstAdapter();
    pool = GpuPool(engine, 1 << 30);
    tile = calloc<Uint8>(gpuTileBytes);
  });
  tearDown(() {
    ScreenTexture.debugForgetUps();
    calloc.free(tile);
    pool.free();
    engine.close();
  });

  /// A frame of [screen]'s whose draw is work of the engine's — a body on
  /// its thread that submits — put up.
  Future<void> aFrameOf(ScreenTexture screen) async {
    final up = Completer<void>();
    screen.putUp = ({required behind}) => up.complete();
    screen.present(
      (_) => pool.store(pool.cel(), [tile], (tile) => tile),
    );
    await up.future;
  }

  test('the longest frame a screen put up names submits of its engine, as '
      'the engine tells them', () async {
    final surface = ScreenTexture.surfaceOf(engine, 4, 4);
    final screen = ScreenTexture.debugOnSurface(
      surface,
      done: engine.done,
      engine: engine,
    );
    addTearDown(() async {
      await screen.free();
      surface.free();
    });
    expect(ScreenTexture.longestUps.all, isEmpty, reason: '⛔premise');
    final before = DateTime.now().microsecondsSinceEpoch;

    await aFrameOf(screen);

    final longest = ScreenTexture.longestUps.all.single;
    expect(longest.micros, ScreenTexture.upMicros.last.finish);
    expect(longest.what.up, ScreenTexture.upMicros.last);
    expect(
      longest.what.atMicros,
      inInclusiveRange(before, DateTime.now().microsecondsSinceEpoch),
    );
    expect(
      submitsIn(longest.what.submits),
      isNotEmpty,
      reason: 'the frame was drawn by a submit of its engine: '
          '「${longest.what.submits}」',
    );
    expect(
      longest.what.submits,
      engine.unfinishedSubmits,
      reason: 'as the engine tells them — nothing was submitted since',
    );
  });

  test('a screen handed no engine keeps its longest frame with none', () async {
    final surface = ScreenTexture.surfaceOf(engine, 4, 4);
    final screen = ScreenTexture.debugOnSurface(surface, done: engine.done);
    addTearDown(() async {
      await screen.free();
      surface.free();
    });

    await aFrameOf(screen);

    expect(ScreenTexture.longestUps.all.single.what.submits, isEmpty);
  });

  test('a frame that goes up after its engine was closed is kept with '
      'none, and goes up — an engine let go of is asked nothing', () async {
    // The app lets go of an engine it lost while a frame of a screen of
    // its waits to go up — with the other pictures of its canvas
    // (`PicturesUpTogether`), turns after its own done was heard.
    final itsOwn = GpuEngine.onFirstAdapter();
    final surface = ScreenTexture.surfaceOf(engine, 4, 4);
    final screen = ScreenTexture.debugOnSurface(
      surface,
      done: () async {
        await engine.done();
        itsOwn.close();
        return null;
      },
      engine: itsOwn,
    );
    addTearDown(() async {
      await screen.free();
      surface.free();
    });

    await aFrameOf(screen);

    expect(itsOwn.isClosed, isTrue, reason: '⛔premise');
    expect(ScreenTexture.longestUps.all.single.what.submits, isEmpty);
  });
}
