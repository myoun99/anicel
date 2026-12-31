import 'package:flutter/widgets.dart';

import '../../models/layer_id.dart';
import 'row_picture.dart' show rowPictureInset;

/// How a rail stands its rows' cels ON the row's one line — the layer
/// panel's (card layers-have-a-panel-of-their-own, 유저 2026-12-29: 「현재헤드
/// 모드는 … 프레임 이름까지. A2 이렇게」): a picture before the name, and the
/// cel's own name after the layer's.
///
/// ⛔Not a BIG row's picture (I-187), which stands under the line on the
/// timeline's rails: that one is the row's own switch, this the panel's.
///
/// [wordOf] is what is written after a layer's name now and [passes] whether
/// its cel's layers pass through it (`LayerBlendModeChip.passes`), both
/// asked again when [moves] says so; [pictureHeight] how tall the picture
/// stands, none at 0.
///
/// With [twoLines] the row's controls share its height in two: the blend
/// column's on the lower line, the rest on the upper — 🗣️유저 2026-12-29
/// (-Q11): 「그냥 큰 만큼 두줄로 나눠서 합성칸만 아래줄에 두는식으로 하면
/// 둘수있잖아. 세로길이가 길어지니까」.
typedef LayerRowCel = ({
  double pictureHeight,
  bool twoLines,
  String Function(LayerId layer) wordOf,
  bool Function(LayerId layer) passes,
  Listenable moves,
});

/// The slot a picture [height] tall stands in along the row: a 16:9 page's
/// width, whatever the cut's — so the names stand in one column.
double layerRowPictureSlot(double height) =>
    height <= 0 ? 0 : (height * 16 / 9).roundToDouble() + rowPictureInset;

/// How tall a row stands that shows a picture [height] tall — the rail's
/// [line] where it shows none or a lower one.
double layerRowExtentWith(double height, {required double line}) {
  final extent = height <= 0 ? 0.0 : height + rowPictureInset * 2;
  return extent > line ? extent : line;
}
