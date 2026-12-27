import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpu_engine/gpu_engine.dart';

import 'package:anicel/src/native/out_of_flutters_hands.dart';

import '../helpers/a_shown_surface.dart';

/// A surface Flutter was handed is freed once Flutter reads it no more
/// ([outOfFluttersHands]): the frame that may still name its texture over,
/// AND Flutter's own word that it has let the texture go — Windows'
/// texture opens a surface's handle at its first paint, which the raster
/// may come to after the frame it was let go in has ended
/// (card a-conte-scrub-over-a-cut-ol-reset-the-gpu-driver-on-the-main-pc).
///
/// ⚠️What Flutter's word is on a platform is the adapter's
/// ([SharedTexture.unregister]) and no `flutter test` reaches it: here a
/// texture says when it is let go, and the law is what waits for it.
void main() {
  /// Whether [surface] was freed: one freed refuses every ask by name.
  bool freed(GpuSurface surface) {
    try {
      surface.laidSaid;
      return false;
    } on GpuRefused {
      return true;
    }
  }

  testWidgets('its texture is out of Flutter\'s hands at once, and it is '
      'freed when Flutter says it has let that go — not as the frame it '
      'went in ends', (tester) async {
    final texture = _Texture();
    final surface = shownSurfaceOf(4, 4);
    final going = surfacesGoing;

    var done = false;
    unawaited(
      outOfFluttersHands([texture], [surface]).then((_) => done = true),
    );
    expect(texture.unregistered, 1, reason: 'asked in the turn it goes');
    expect(surfacesGoing, going + 1, reason: 'counted on its way out');

    await tester.pump();
    await tester.pump();
    expect(freed(surface), isFalse, reason: 'Flutter may open it yet');
    expect(done, isFalse);
    expect(surfacesGoing, going + 1, reason: 'till it is freed');

    texture.letGo.complete();
    await tester.pump();
    expect(freed(surface), isTrue);
    expect(done, isTrue);
    expect(surfacesGoing, going, reason: 'freed: on its way no more');
  });

  testWidgets('let go by Flutter before the frame is over, it is freed as '
      'the frame ends — the frame is all a platform that tells nothing '
      'has', (tester) async {
    final texture = _Texture()..letGo.complete();
    final surface = shownSurfaceOf(4, 4);

    unawaited(outOfFluttersHands([texture], [surface]));
    await tester.idle();
    expect(freed(surface), isFalse, reason: 'a frame may still name it');

    await tester.pump();
    expect(freed(surface), isTrue);
  });

  testWidgets('a screen\'s surfaces are freed once Flutter has let every '
      'one of its textures go', (tester) async {
    final textures = [_Texture(), _Texture(), _Texture()];
    final surfaces = [for (final _ in textures) shownSurfaceOf(4, 4)];

    unawaited(outOfFluttersHands(textures, surfaces));
    expect([for (final texture in textures) texture.unregistered], [1, 1, 1]);
    await tester.pump();
    for (final texture in textures.take(2)) {
      texture.letGo.complete();
    }
    await tester.pump();
    expect(surfaces.map(freed), everyElement(isFalse));

    textures.last.letGo.complete();
    await tester.pump();
    expect(surfaces.map(freed), everyElement(isTrue));
  });

  testWidgets('with no surface to free it waits for no frame — a screen '
      'refused before its first was made', (tester) async {
    var done = false;
    unawaited(
      outOfFluttersHands(const [], const []).then((_) => done = true),
    );
    await tester.idle();
    expect(done, isTrue);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}

/// A texture that says when Flutter has let it go.
class _Texture implements SharedTexture {
  final Completer<void> letGo = Completer<void>();
  int unregistered = 0;

  @override
  int get id => 0;

  @override
  int get unread => 0;

  @override
  int? get firstReadIn => null;

  @override
  bool show(int slot) => true;

  @override
  Future<void> unregister() {
    unregistered += 1;
    return letGo.future;
  }
}
