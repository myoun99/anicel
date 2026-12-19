import 'dart:typed_data';

import 'package:anicel/src/models/brush_settings.dart';
import 'package:anicel/src/ui/brush/brush_stroke_preview_cache.dart';

/// The alpha of [settings]' swatch as a brush list shows it — baked on the
/// engine ([bakeBrushStrokeSample]) — a byte a pixel, row after row.
Future<Uint8List> swatchAlpha(
  BrushSettings settings,
  int width,
  int height,
) async {
  final rgba = await bakeBrushStrokeSample(settings, width, height);
  return Uint8List.fromList([
    for (var at = 3; at < rgba.length; at += 4) rgba[at],
  ]);
}
