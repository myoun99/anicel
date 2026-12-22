import 'package:anicel/src/models/app_ui_scale.dart';

/// Has the chrome drawn at [drawn] times the monitor's own ratio — whatever
/// stop that takes, on the ladder or off it ([AppUiScale.base]).
///
/// For a test about the GRID: it says the ratio it is about, and asks
/// nothing of what the settings call it. One about the setting writes
/// [AppUiScale.stop]. Give the scale back after either:
/// `AppUiScale.stop.value = AppUiScale.defaultStop`.
void drawChromeAt(double drawn) =>
    AppUiScale.stop.value = drawn / AppUiScale.base;
