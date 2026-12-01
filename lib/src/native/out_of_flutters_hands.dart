import 'package:flutter/scheduler.dart';
import 'package:gpu_engine/gpu_engine.dart';

/// 🚨A SURFACE FLUTTER WAS HANDED IS FREED ONCE FLUTTER READS IT NO MORE:
/// [textures] are taken out of Flutter's hands now, and [surfaces] — what
/// they were registered to show — are freed once the frame that may still
/// name them is over AND Flutter has let each texture go
/// ([SharedTexture.unregister]). One law for every place a screen's
/// surfaces go: a screen freed, one half made and refused, a probe's.
///
/// 🔬Read in Flutter 3.47.4 (card a-conte-scrub-over-a-cut-ol-reset-the-
/// gpu-driver-on-the-main-pc, 2026-12-01): Windows' texture opens a
/// surface's shared handle at the texture's first paint, not as it is
/// registered (external_texture_d3d.cc, `handle != last_surface_handle_`),
/// and one unregistered is let go by a task on the raster thread, told by
/// its completion (flutter_windows_texture_registrar.cc,
/// `UnregisterTexture`). ↩️The surfaces were freed as the frame they were
/// let go in ended, which says nothing of the raster: one put up in a
/// frame the raster had not come to yet was closed under it. By that
/// source the open then fails, its picture not drawn — or, the handle's
/// value given to a surface made since, opens that one. ⚠️Read, never
/// seen happen: where it could is a screen opened and let go inside a
/// frame or two under a raster that runs behind — a cut's units as a
/// scrub crosses them.
///
/// The frame's end is waited for all the same: it is all a platform that
/// tells nothing has ([SharedTexture.unregister] says which). ⚠️Where
/// there is a surface to free: a screen refused before its first was made
/// has none a frame could name, and waits for no frame.
Future<void> outOfFluttersHands(
  Iterable<SharedTexture> textures,
  Iterable<GpuSurface> surfaces,
) async {
  final letGo = [for (final texture in textures) texture.unregister()];
  if (surfaces.isNotEmpty) {
    await SchedulerBinding.instance.endOfFrame;
  }
  await Future.wait(letGo);
  for (final surface in surfaces) {
    surface.free();
  }
}
