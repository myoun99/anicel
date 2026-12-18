import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../models/attached_layer_resolve.dart' show AttachGroups;
import '../../models/layer.dart';
import '../../models/layer_id.dart';
import '../input/panel_pan.dart';
import 'rail_eyes.dart';
import 'rail_stand.dart';
import 'stylus_glide_stop.dart';
import 'timeline_beat_lines.dart';

/// The chrome both timeline grids wrap their whole tree in — the grid law,
/// the stylus glide stop, the no-overscroll scroll configuration, the
/// canvas's pan and the rows' eyes, in that order. The rail grid and the
/// x-sheet each spelled
/// the first three (the audit's clone scan, 2026-09-06); the storyboard
/// publishes the law and the clamp alone because it has no glide to stop.
///
/// PEN-9: a stylus approach stops a coasting fling — mid-glide the
/// viewports ignore-pointer their children, so without the stop a pen
/// landing right after a touch fling scrolls instead of selecting.
///
/// 🚨D43-2 재개: the grid's ground is stated ONCE, here, above both the
/// beat-line overlay and every row that covers it — see [TimelineGridLaw].
/// A row that paints over the overlay owes the grid a redraw, and it
/// cannot do that correctly without knowing what it is painting on.
class TimelineGridShell extends StatelessWidget {
  const TimelineGridShell({
    super.key,
    required this.ground,
    required this.framesPerSecond,
    required this.seLinesRead,
    required this.activeLayer,
    required this.controllers,
    required this.layers,
    required this.attachGroups,
    required this.child,
  });

  /// The host's own Material colour under the overlay ([TimelineGridLaw]).
  final Color ground;

  /// The counting fps — which boundaries are SECOND boundaries.
  final int framesPerSecond;

  /// Whether the SE blocks show their lines in kana — the project's
  /// (`Project.seLinesRead`, I-223).
  final bool seLinesRead;

  /// The layer stood on, handed down to the grid's rows ([RailStand]).
  final ValueListenable<LayerId?> activeLayer;

  /// The grid's own scroll controllers ([StylusGlideStop.controllers]).
  final List<ScrollController> controllers;

  /// The grid's stack, whose eyes it hands down ([RailEyes]) — to its rail
  /// and to its frame rows alike: a hidden row's blocks wear the eye its
  /// rail shows (I-129), a folder above hiding it included (F-185).
  final List<Layer> layers;

  /// [layers]' attach groups, worked out in the model order — the sides
  /// whose eyes a base's fold halves dim by ([RailEyes.forLayers]); the
  /// grids hold a display order.
  final AttachGroups attachGroups;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TimelineGridLaw(
      ground: ground,
      framesPerSecond: framesPerSecond,
      seLinesRead: seLinesRead,
      child: StylusGlideStop(
        controllers: controllers,
        // PEN-12 #7: no overscroll stretch/glow — the painterized ruler
        // and rails mirror the offset and cannot stretch with the cells,
        // so Android's stretch tore the two apart at the edges. A hard
        // clamp matches the desktop feel everywhere.
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(
            context,
          ).copyWith(overscroll: false),
          // R26 #34: the canvas's pan — Space held, a button 「손바닥」 —
          // moves the grid too ([PanelPanDriver]).
          //
          // 🚨UNDER the clamp, not over it: the driver hands the grid its
          // devices with the finger gated (R26-rest-Q2), and a configuration
          // below it read from up here took the ungated ones back — a finger
          // set to 「없음」 still scrolled both grids (found by F-351's pin).
          child: PanelPanDriver(
            controllers: controllers,
            child: RailStand<LayerId>(
              stood: activeLayer,
              child: RailEyes.forLayers(
                layers,
                stack: layers,
                groups: attachGroups,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
