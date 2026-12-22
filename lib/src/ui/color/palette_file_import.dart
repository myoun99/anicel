import 'package:flutter/foundation.dart';

import '../../services/color_palette_file_service.dart';
import '../dialogs/preset_file_doors.dart' show PresetShelf, presetShelf;
import '../text/app_strings.dart';

/// The palettes [palettes] holds (I-142), as a preset file reaches them:
/// what it brings goes over them ([ColorPaletteState.withBrought]), handed
/// to [change].
PresetShelf paletteShelf(
  ValueListenable<ColorPaletteState> palettes,
  ValueChanged<ColorPaletteState> change,
) => presetShelf(
  ColorPaletteFileService.fileName,
  read: palettesInSettingsFile,
  keep: (brought) {
    change(palettes.value.withBrought(brought));
    return [
      for (final palette in brought)
        AppText.strings.paletteBrought(palette.name),
    ];
  },
);
