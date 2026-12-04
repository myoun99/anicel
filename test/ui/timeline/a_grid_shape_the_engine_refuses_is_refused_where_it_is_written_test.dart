import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/ui/timeline/timeline_grid_tile_ops.dart';

/// The GPU engine's grid pass refuses a stream holding a shape it cannot
/// draw, whole, rather than draw a smaller one (`kernels/timeline/grid/
/// mod.rs`, `fault_in`) — and asks the writer to refuse first.
///
/// A corner past 64 pixels or below square (`MOST_RADIUS_Q9`): the corner
/// the box takes, its radius or half its narrower side where that is less.
/// A head's triangle (I-185) 8192 pixels or more across, or with a line
/// below none or past 64 pixels (`MOST_GRIP_SIDE_Q9`, `MOST_LINE_Q9`).
void main() {
  void fill(double width, double height, double radius) =>
      TimelineGridTileOpWriter().rrectFill(0, 0, width, height, radius, 15, 0);
  void ring(double width, double height, double radius) =>
      TimelineGridTileOpWriter().rrectRing(
        (
          x: 0,
          y: 0,
          width: width,
          height: height,
          radius: radius,
          cornerMask: 15,
        ),
        lineWidth: 1,
        openMask: 0,
        rgba: 0,
      );

  for (final (name, write) in [('fill', fill), ('ring', ring)]) {
    test('a $name\'s corner of 64 px is written, one past it is refused', () {
      write(128, 128, 64);
      expect(() => write(129, 129, 64 + 1 / 256), throwsArgumentError);
    });

    test('a $name\'s corner is the one its box takes', () {
      write(16, 16, 100);
      write(300, 16, 100);
      write(16, 300, 100);
      write(128, 300, 100);
      expect(() => write(129, 300, 100), throwsArgumentError);
      expect(() => write(300, 129, 100), throwsArgumentError);
    });

    test('a $name\'s corner below square is refused', () {
      write(16, 16, 0);
      expect(() => write(16, 16, -1 / 256), throwsArgumentError);
    });
  }

  void triangle(double width, double height, double line) =>
      TimelineGridTileOpWriter().triangleRing(
        Rect.fromLTWH(0, 0, width, height),
        lineWidth: line,
        rgba: 0,
      );

  test('a triangle under 8192 px is written, one of 8192 is refused', () {
    const under = 8192 - 1 / 256;
    triangle(under, 16, 1);
    triangle(16, under, 1);
    expect(() => triangle(8192, 16, 1), throwsArgumentError);
    expect(() => triangle(16, 8192, 1), throwsArgumentError);
  });

  test('a triangle\'s line of none to 64 px is written, past it or below '
      'none is refused', () {
    triangle(256, 128, 0);
    triangle(256, 128, 64);
    expect(() => triangle(256, 128, 64 + 1 / 256), throwsArgumentError);
    expect(() => triangle(256, 128, -1 / 256), throwsArgumentError);
  });
}
