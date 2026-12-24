import 'package:flutter/material.dart';

import '../session/camera_view_mode.dart';
import '../shortcuts/editor_action_icons.dart' show editorActionGlyph;
import '../shortcuts/editor_action_registry.dart' show EditorActionIds;
import '../text/app_strings.dart';
import '../widgets/app_icon_button.dart';

/// The CAMERA VIEW toggle that stands in a frame panel's transport
/// (R27 #1, unified across panels by R28 #1).
///
/// Camera view is a VIEW MODE, not a property of the timeline: the same
/// button therefore belongs on every panel that carries a transport. Every
/// entrance presses the one switch the project on screen holds — the camera
/// row's eye ([CameraViewMode], F-363) — so the state can never disagree
/// between panels.
///
/// [keyValue] distinguishes the mounts for finders; everything else about
/// the button — icon, sizing, lit color, tooltip wording — lives here so a
/// restyle lands on every panel at once.
class CameraViewToggleButton extends StatelessWidget {
  const CameraViewToggleButton({
    super.key,
    required this.view,
    required this.keyValue,
    this.size = AppIconButtonSize.bar,
  });

  final CameraViewMode view;
  final String keyValue;

  /// Its box: the transport's buttons' beside it.
  final AppIconButtonMetrics size;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: view.enabled,
    // R26 #42: the app's standard icon button — its accent IS the
    // on-state, so no hand-mixed color lives here.
    builder: (context, isOn, _) => AppIconButton(
      keyValue: keyValue,
      size: size,
      // ↩️「Camera view (on)」 and its twin stood here in English in
      // every language until I-40's round on the bar found them (10-09).
      tooltip: isOn
          ? AppText.strings.cameraViewOn
          : AppText.strings.cameraViewOff,
      shortcuts: const [EditorActionIds.cameraViewToggle],
      isSelected: isOn,
      onPressed: view.toggle,
      icon: editorActionGlyph(EditorActionIds.cameraViewToggle)!,
    ),
  );
}
