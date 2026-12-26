import 'package:flutter/widgets.dart';

import '../widgets/strip_pill.dart';
import 'device_grid.dart';
import 'device_grid_safe_area.dart';

/// How tall the editor's top strip stands, before the device grid lands it
/// (`HomePage` — the window-origin chain's second link).
double get topStripHeight => StripPill.stripExtent;

/// The least a project's tab stands in on the top strip — what the strip
/// keeps for its projects however narrow the window is.
const double projectTabMinWidth = 96;

/// The most one stands in, however long its project's name is.
const double projectTabMaxWidth = 200;

/// Where the editor's top strip ends on the screen under [context]: below
/// the inset the editor's safe area keeps over it ([deviceGridInsetsOf]) —
/// a phone's or a tablet's status bar — and its own height, landed on the
/// grid as the editor lands it. What an overlay laid over the whole app
/// stands below, so the strip's buttons stay its own (`DebugWindowHost`).
double topStripBottomOf(BuildContext context) =>
    deviceGridInsetsOf(context).top +
    DeviceGrid.of(context).position(topStripHeight);
