import 'dart:ui' show Offset;

import 'package:anicel/src/models/sheet_marks.dart';

/// The corners of what a camera move's [words] cover, about: the slot they
/// are written in has a quarter of their width to spare on either side.
List<Offset> moveWordsWritten(SheetWords words) {
  final right = Offset.fromDirection(words.turn);
  final down = Offset(-right.dy, right.dx) * words.slot.height;
  final from = words.slot.topLeft + right * (words.slot.width / 6);
  final to = from + right * (words.slot.width * 2 / 3);
  return [from, to, to + down, from + down];
}
