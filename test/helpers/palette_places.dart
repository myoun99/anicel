import 'package:anicel/src/services/color_palette_file_service.dart';

/// [colors] as a palette's places, none of them named — null stays an
/// empty place.
List<PaletteColor?> placesOf(List<int?> colors) => [
  for (final color in colors)
    if (color == null) null else PaletteColor(color),
];
