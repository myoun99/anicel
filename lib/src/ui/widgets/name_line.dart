import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A NAME ON ONE LINE, in whatever room there is: [lead] before it at
/// [leadWidth], [tail] after it at its own width, and the name the rest —
/// each in the middle of the line's height.
///
/// 🗣️F-723 (유저 2026-12-19, the brush library: 「더 줄일수있게 …
/// 줄어들면 공간줄어들고 이름줄어들고 ...되도록 … 최대한 줄게」): nothing
/// here has a floor of its own, so a line may be as narrow as its lead and
/// narrower. The tail gives way with the name: it takes no more than half
/// of what the lead leaves, so a key never stands where its name is gone.
/// ↩️A `Row` laid the tail out at its own width first, and the line had to
/// be wide enough for the longest key there is.
///
/// ⚠️Laid out by a delegate, not a [LayoutBuilder]: a library holds a line
/// a brush, and each would be built again at every step of a panel's edge.
class NameLine extends StatelessWidget {
  const NameLine({
    super.key,
    this.lead,
    this.leadWidth = 0,
    required this.name,
    this.tail,
  });

  final Widget? lead;
  final double leadWidth;
  final Widget name;
  final Widget? tail;

  @override
  Widget build(BuildContext context) => CustomMultiChildLayout(
    delegate: _NameLineLayout(leadWidth: lead == null ? 0 : leadWidth),
    children: [
      if (lead case final lead?) LayoutId(id: _Part.lead, child: lead),
      LayoutId(id: _Part.name, child: name),
      if (tail case final tail?) LayoutId(id: _Part.tail, child: tail),
    ],
  );
}

enum _Part { lead, name, tail }

class _NameLineLayout extends MultiChildLayoutDelegate {
  _NameLineLayout({required this.leadWidth});

  final double leadWidth;

  @override
  void performLayout(Size size) {
    final lead = math.min(leadWidth, size.width);
    if (hasChild(_Part.lead)) {
      _place(_Part.lead, size, left: 0, width: lead);
    }
    final rest = size.width - lead;
    final tail = hasChild(_Part.tail)
        ? layoutChild(
            _Part.tail,
            BoxConstraints(maxWidth: rest / 2, maxHeight: size.height),
          )
        : Size.zero;
    final name = rest - tail.width;
    _place(_Part.name, size, left: lead, width: name);
    if (hasChild(_Part.tail)) {
      positionChild(
        _Part.tail,
        Offset(lead + name, (size.height - tail.height) / 2),
      );
    }
  }

  /// [part], [width] wide from [left].
  void _place(
    _Part part,
    Size size, {
    required double left,
    required double width,
  }) {
    final laid = layoutChild(
      part,
      BoxConstraints(
        minWidth: width,
        maxWidth: width,
        maxHeight: size.height,
      ),
    );
    positionChild(part, Offset(left, (size.height - laid.height) / 2));
  }

  @override
  bool shouldRelayout(_NameLineLayout oldDelegate) =>
      oldDelegate.leadWidth != leadWidth;
}
