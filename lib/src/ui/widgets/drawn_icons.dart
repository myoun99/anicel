import 'package:flutter/widgets.dart' show IconData;

/// THE APP'S OWN ICONS, by what each is a picture of. ⚠️Written by
/// `tool/icon_font/icon_font.dart` from the drawings beside it — ⛔not by
/// hand.
///
/// What an action's button wears is said in one place, and not here
/// (`editorActionIcon`, `editorActionGlyph`).
///
/// One whose parts take less than all of the ink is a list of them, the
/// faintest first (`LayeredGlyph`).
abstract final class DrawnIcons {
  static const String _family = 'Anicel Icons';
  static const IconData autoFrame =
      IconData(0xE000, fontFamily: _family);
  static const IconData cutOut =
      IconData(0xE001, fontFamily: _family);
  static const IconData cutOutWhole =
      IconData(0xE002, fontFamily: _family);
  static const IconData effects =
      IconData(0xE003, fontFamily: _family);
  static const IconData effectsMixed =
      IconData(0xE004, fontFamily: _family);
  static const IconData envelope =
      IconData(0xE005, fontFamily: _family);
  static const IconData eraser =
      IconData(0xE006, fontFamily: _family);
  static const IconData guide =
      IconData(0xE007, fontFamily: _family);
  static const IconData keepColour =
      IconData(0xE008, fontFamily: _family);
  static const List<({IconData icon, double ink})> onionSkin = [
    (icon: IconData(0xE009, fontFamily: _family), ink: 0.4),
    (icon: IconData(0xE00A, fontFamily: _family), ink: 0.65),
    (icon: IconData(0xE00B, fontFamily: _family), ink: 1.0),
  ];
  static const IconData panelBrushSizes =
      IconData(0xE00C, fontFamily: _family);
  static const IconData panelCanvas =
      IconData(0xE00D, fontFamily: _family);
  static const IconData panelColor =
      IconData(0xE00E, fontFamily: _family);
  static const List<({IconData icon, double ink})> panelColorPalette = [
    (icon: IconData(0xE00F, fontFamily: _family), ink: 0.45),
    (icon: IconData(0xE010, fontFamily: _family), ink: 0.7),
    (icon: IconData(0xE011, fontFamily: _family), ink: 1.0),
  ];
  static const IconData panelConte =
      IconData(0xE012, fontFamily: _family);
  static const IconData panelEffects =
      IconData(0xE013, fontFamily: _family);
  static const IconData panelEnvelope =
      IconData(0xE014, fontFamily: _family);
  static const IconData panelFinishing =
      IconData(0xE015, fontFamily: _family);
  static const IconData panelLayers =
      IconData(0xE016, fontFamily: _family);
  static const IconData panelMediaPool =
      IconData(0xE017, fontFamily: _family);
  static const List<({IconData icon, double ink})> panelOnionSkin = [
    (icon: IconData(0xE018, fontFamily: _family), ink: 0.4),
    (icon: IconData(0xE019, fontFamily: _family), ink: 0.65),
    (icon: IconData(0xE01A, fontFamily: _family), ink: 1.0),
  ];
  static const IconData panelStopwatch =
      IconData(0xE01B, fontFamily: _family);
  static const IconData panelStoryboard =
      IconData(0xE01C, fontFamily: _family);
  static const IconData panelTimeline =
      IconData(0xE01D, fontFamily: _family);
  static const IconData panelTimesheet =
      IconData(0xE01E, fontFamily: _family);
  static const IconData panelToolLibrary =
      IconData(0xE01F, fontFamily: _family);
  static const IconData panelToolSettings =
      IconData(0xE020, fontFamily: _family);
  static const IconData panelTools =
      IconData(0xE021, fontFamily: _family);
  static const IconData panelViewer =
      IconData(0xE022, fontFamily: _family);
  static const IconData panelViewerSub =
      IconData(0xE023, fontFamily: _family);
  static const IconData solo =
      IconData(0xE024, fontFamily: _family);
  static const IconData timesheet =
      IconData(0xE025, fontFamily: _family);
  static const IconData toolSettings =
      IconData(0xE026, fontFamily: _family);
  static const IconData tools =
      IconData(0xE027, fontFamily: _family);
  static const IconData transform =
      IconData(0xE028, fontFamily: _family);
}
