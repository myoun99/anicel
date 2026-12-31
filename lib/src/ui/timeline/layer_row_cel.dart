import 'row_picture.dart' show rowPictureInset;

/// How a rail stands its rows' cels ON the row's one line — the layer
/// panel's (card layers-have-a-panel-of-their-own): a picture before the
/// name, [pictureHeight] tall, none at 0.
///
/// ↩️The cel's name was written after the layer's (유저 2026-12-29: 「현재헤드
/// 모드는 … 프레임 이름까지. A2 이렇게」) until 🗣️F-763 (유저 2027-01-01): 「행
/// 박스는 행 이름 그대로 보이게만 하면되」 — the cel has a line of its own under
/// the row, in either view.
///
/// ⛔Not a BIG row's picture (I-187), which stands under the line on the
/// timeline's rails: that one is the row's own switch, this the panel's.
///
/// With [twoLines] the row's controls share its height in two
/// (`LayerRowOnTwoLines`).
typedef LayerRowCel = ({double pictureHeight, bool twoLines});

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
