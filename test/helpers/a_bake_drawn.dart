import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/services/cut_frame_composite_plan.dart'
    show CutApart;
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/export/export_frame_renderer.dart';

/// [cut] whole and where it stands, as a bake draws what it draws of one
/// ([CutApart]).
CutApart asItStands(Cut cut) => (cut: cut, of: cut, space: (_) => null);

/// A frame's wall: its pixels row by row, straight as the engine reads
/// them, [width] to a row, the first at canvas ([left], [top]) — clear past
/// what the bake draws, where the frame's world stops.
typedef WallDrawn = ({List<int> rgba, int width, int left, int top});

/// What [cut] of [s] shows on [frame], drawn as a bake draws it.
Future<WallDrawn> wallDrawn(
  WidgetTester tester,
  EditorSessionManager s,
  Cut cut,
  int frame,
) async {
  final wall = s.pasteboardOf(cut.canvasSize);
  final (wide, high) = (
    wall.rightExclusive - wall.left,
    wall.bottomExclusive - wall.top,
  );
  final rgba = await tester.runAsync(() async {
    final renderer = ExportFrameRenderer(
      session: s,
      ground: const Color(0x00000000),
    );
    try {
      final rgba = List.filled(wide * high * 4, 0);
      final shot = await renderer.frameOver(
        asItStands(cut),
        frame,
        wall.rect,
      );
      if (shot == null) {
        return rgba;
      }
      final (frame: shown, :over) = shot;
      try {
        final drawn = await shown.export
            .straight(shown, shown.width, shown.height)
            .take();
        final (x, y) = (over.left.toInt(), over.top.toInt());
        for (var row = 0; row < shown.height; row += 1) {
          final at = ((y - wall.top + row) * wide + x - wall.left) * 4;
          rgba.setRange(
            at,
            at + shown.width * 4,
            drawn,
            row * shown.width * 4,
          );
        }
        return rgba;
      } finally {
        shown.free();
      }
    } finally {
      renderer.dispose();
    }
  });
  return (rgba: rgba!, width: wide, left: wall.left, top: wall.top);
}
