import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../layout/device_grid.dart';
import '../text/app_strings.dart';
import 'dock_edge_splitter.dart';

/// A WINDOW'S PICTURE AND WHAT STANDS WITH IT — [rest], the list or the
/// numbers it is the picture of: side by side, the picture at the right. In
/// a window taller than it is wide they stand one over the other, and THE
/// PICTURE IS ABOVE.
///
/// 🗣️the-import-windows-list-is-narrow-on-an-upright-phone-Q1 (유저
/// 2026-12-24): 「미리보기만 반대로 위쪽으로. 앞으로 이렇게 공간부족해서
/// 미리보기옮길땐 위쪽이 규칙. 보통 프로들 그렇게하니까」. ↩️Side by side in
/// any window: an upright phone's list had room for three letters of a name.
class PreviewBesideOrAbove extends StatefulWidget {
  /// [window]'s size says how the two stand ([standsAbove]).
  PreviewBesideOrAbove({
    super.key,
    required Size window,
    required this.preview,
    required this.rest,
    required this.restWidth,
    required this.edge,
  }) : above = standsAbove(window);

  /// The two one over the other — for a window whose [standsAbove] answered
  /// yes, and which stands its parts its own way where it answers no.
  const PreviewBesideOrAbove.above({
    super.key,
    required this.preview,
    required this.rest,
  }) : above = true,
       restWidth = null,
       edge = null;

  /// Whether a window of this size has its picture above. ⛔Its own size,
  /// not the room the two are given: a keyboard that comes up takes height
  /// from that, and would turn them under the field being typed in.
  static bool standsAbove(Size window) => window.height > window.width;

  final bool above;
  final Widget preview;
  final Widget rest;

  /// Side by side, how wide [rest] is and what parts it from the picture.
  final double? restWidth;
  final Widget? edge;

  @override
  State<PreviewBesideOrAbove> createState() => _PreviewBesideOrAboveState();
}

class _PreviewBesideOrAboveState extends State<PreviewBesideOrAbove> {
  /// How tall the hand left what stands under the picture — null until it
  /// has, and [_restShare] of the room says.
  double? _restHeight;

  /// The drawing the user answered to: 11 to the list, 9 to the picture.
  static const double _restShare = 11 / 20;

  /// What each keeps from the hand. In a room too low for both, the rest
  /// has its own first: it is what a keyboard comes up to type in.
  static const double _leastRest = 120;
  static const double _leastPreview = 200;

  /// The lowest the picture is laid out: its pill, a line of the picture
  /// and its transport. Given less, its foot is cut.
  static const double _leastLaid = 120;

  double _restHeightIn(double room) =>
      _kept(_restHeight ?? room * _restShare, room);

  double _kept(double height, double room) {
    final least = math.min(_leastRest, room);
    return height.clamp(least, math.max(least, room - _leastPreview));
  }

  @override
  Widget build(BuildContext context) {
    final above = widget.above;
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = math.max(
          0.0,
          constraints.maxHeight - DockEdgeSplitter.thickness,
        );
        // One row of three either way, so a device that is turned keeps the
        // picture's page and the list's place.
        return Flex(
          direction: above ? Axis.vertical : Axis.horizontal,
          verticalDirection: VerticalDirection.up,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: above ? null : widget.restWidth,
              height: above
                  ? DeviceGrid.of(context).position(_restHeightIn(room))
                  : null,
              child: widget.rest,
            ),
            if (above) _grip(room) else ?widget.edge,
            Expanded(
              child: _CutAtTheFoot(
                least: above ? _leastLaid : 0,
                child: widget.preview,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _grip(double room) => DockEdgeSplitter(
    axis: Axis.horizontal,
    tooltip: AppText.strings.commonResize,
    onDragDelta: (delta) {
      final from = _restHeightIn(room);
      final to = _kept(from - delta, room);
      setState(() => _restHeight = to);
      return from - to;
    },
  );
}

/// [child] as tall as it is given, and never laid out under [least]: past
/// that its foot is cut.
class _CutAtTheFoot extends StatelessWidget {
  const _CutAtTheFoot({required this.least, required this.child});

  final double least;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, room) => ClipRect(
      child: OverflowBox(
        alignment: Alignment.topCenter,
        minHeight: math.max(least, room.maxHeight),
        maxHeight: math.max(least, room.maxHeight),
        child: child,
      ),
    ),
  );
}
