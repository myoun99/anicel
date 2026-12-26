import 'package:flutter/material.dart';

import '../layout/device_grid.dart';
import '../theme/app_theme.dart';
import '../theme/strip_ground.dart';
import '../timeline/axis_turn.dart' show alongBox;
import 'live_sheet.dart';
import 'still_raster.dart';

/// A PILL ON A STRIP — the plate one cluster of a strip's buttons stands on:
/// undo and its neighbours, the tools, the panels' buttons, the open
/// projects, the brush's values.
///
/// 🗣️F-750 (유저 2026-12-25, of the drawings on its card's Q2: 「띠는 가로
/// 만들고」): the clusters of the two side strips and of the top one are
/// told apart by the plates they lie on. ↩️By rules drawn between them
/// (R3 #15, I-147) on a strip of one colour.
///
/// 🚨ITS GROUND IS PAINTED AROUND ITS REGION, AND A SHEET LIES ON IT — a
/// canvas capsule's law (`CanvasCapsule`'s doc has the why): what a pointer
/// lights on its buttons is laid on the sheet, over the ground, and the
/// region keeps its one image. So each pill is a still region of its own,
/// and one that changes takes its own image and no other's. ↩️A whole strip
/// was one region, on the ground its dock painted.
class StripPill extends StatelessWidget {
  const StripPill({super.key, required this.debugLabel, required this.child});

  /// Its region's name ([StillRaster.debugLabel]).
  final String debugLabel;

  final Widget child;

  /// Round the buttons it holds, on every side of them.
  static const double pad = 2;

  /// Between two buttons in it.
  static const double buttonGap = 4;

  /// The room a row that is no button leaves at each end of it, clear of its
  /// round ones.
  static const double rowEnd = 8;

  /// Its short side: a strip's button and the [pad]s.
  static const double thickness = AppShapes.controlLarge + pad * 2;

  /// See [StripGround.gap] and [StripGround.margin].
  static double get gap => StripGround.worn.gap;
  static double get margin => StripGround.worn.margin;

  /// How wide a strip is — the side strips across, the top one down.
  static double get stripExtent => stripExtentOn(StripGround.worn);
  static double stripExtentOn(StripGround ground) =>
      ground.margin + thickness + ground.inner;

  /// How long a pill of [buttons] is.
  static double extentOf(int buttons) =>
      pad * 2 + buttons * (AppShapes.controlLarge + buttonGap) - buttonGap;

  /// How far [pills] run, each of so many buttons, one after another — one
  /// of none does not stand.
  static double runOf(List<int> pills) => pills
      .where((buttons) => buttons > 0)
      .fold(-gap, (run, buttons) => run + gap + extentOf(buttons));

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: StripGround.worn.pill,
      shape: AppShapes.pill,
    ),
    child: StillRaster(
      debugLabel: debugLabel,
      child: LiveSheet(
        child: Padding(
          // On the device's own pixels: a lit button is a circle, and two
          // pills a fraction apart read as two columns.
          padding: EdgeInsets.all(DeviceGrid.of(context).position(pad)),
          child: child,
        ),
      ),
    ),
  );
}

/// A [StripPill]'s buttons along [axis], [StripPill.buttonGap] apart.
class StripPillButtons extends StatelessWidget {
  const StripPillButtons({
    super.key,
    this.axis = Axis.horizontal,
    required this.children,
  });

  final Axis axis;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Flex(
    direction: axis,
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, button) in children.indexed) ...[
        if (i > 0) alongBox(axis, StripPill.buttonGap),
        button,
      ],
    ],
  );
}
