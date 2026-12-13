import 'package:flutter/material.dart';

/// 선택 반전's glyph: the reversal ([Icons.invert_colors]) inside [wall] —
/// the canvas whole for the canvas's own inside, its corners alone for past
/// it (I-165 · I-108's two walls).
class InvertGlyph extends StatelessWidget {
  const InvertGlyph({super.key, required this.wall});

  final IconData wall;

  @override
  Widget build(BuildContext context) {
    final size = IconTheme.of(context).size ?? 24;
    return Stack(
      alignment: Alignment.center,
      children: [
        Icon(wall),
        Icon(Icons.invert_colors, size: size / 2),
      ],
    );
  }
}
