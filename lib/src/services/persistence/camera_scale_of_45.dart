import '../../core/neighbour_pairs.dart';
import '../../models/canvas_point.dart';
import '../../models/canvas_size.dart';
import '../../models/key_value_spaces.dart';
import '../../models/property_track.dart';
import '../../models/transform_pose.dart' show uniformScale;
import '../import/camera_track.dart' show frameSizeWay;

/// How far off the edge of a camera's picture may play what it played, in its
/// pixels: as far as another tool's camera may (🗣️유저 2026-10-13,
/// `camera-import-keeps-the-files-eases-Q3`: 「1px 까지 허용」, of a quarter
/// of one, one, two and the file's own keys alone).
///
/// ↩️Half of one (관제 2026-12-23): 「움직이는 화면 가장자리의 반 픽셀은
/// 보이지 않지만, 유저가 찍지 않은 키가 타임라인에 생긴 것은 보입니다」 — and
/// the user had been asked that already. An eased zoom to 150% got a key at
/// half a pixel, and its one T.U on the timesheet became two (검증/서피스,
/// 2026-12-24).
const double _edgeWithin = 1;

/// The least a picture came out at — format 45's floor under an ease pulled
/// past nothing (its `CameraPose.minZoom`).
const double _leastPicture = 0.01;

/// A camera's Scale lane as its FRAME's size, of one that said its picture's
/// ([pictures], format 45's): each key where it stands and named as it is,
/// worth one over what it was — and what it showed on every frame between
/// two of them, within a pixel at the edge of [frame] ([_edgeWithin]).
///
/// The keys turned over say the same pictures, and the ways between them do
/// not: 100% to 200% passed 150% at its middle, and the frame's own size, as
/// straight from 100% to 50%, passes 133% — 107px off the edge of a 1920
/// one. So a way that no longer plays what it played is eased to, by the
/// ease nearest it, and only where none comes within the pixel does a key
/// stand between ([frameSizeWay]). One that still plays it keeps its
/// sides as they were laid.
///
/// ⛔Not a mark on the camera that its scale is joined the older way: the
/// graph, a handle, a pasted key and an export would each have to ask it, for
/// good, and nothing would tell a person why two cameras move apart.
PropertyTrack<CanvasPoint> frameScaleOfPictureScale(
  PropertyTrack<CanvasPoint> pictures, {
  required CanvasSize frame,
}) {
  final edge = frame.width > frame.height ? frame.width / 2 : frame.height / 2;
  final within = _edgeWithin / edge;
  double shown(int at) {
    final picture = _at(pictures, at);
    return 1 / (picture > _leastPicture ? picture : _leastPicture);
  }

  var sizes = PropertyTrack<CanvasPoint>(
    keys: {
      for (final MapEntry(key: at, value: key) in pictures.keys.entries)
        at: key.copyWith(value: uniformScale(shown(at))),
    },
  );
  bool plays((int, int) way) {
    final (from, to) = way;
    for (var at = from + 1; at < to; at += 1) {
      if ((_at(sizes, at) / shown(at) - 1).abs() > within) {
        return false;
      }
    }
    return true;
  }

  // Asked again of every way left as it was after each one laid: a smooth
  // key reads its speed off the keys beside it, which may be new.
  final asLaid = neighbourPairs(pictures.keys.keys.toList()).toList();
  for (
    var missed = asLaid.indexWhere((way) => !plays(way));
    missed >= 0;
    missed = asLaid.indexWhere((way) => !plays(way))
  ) {
    final (from, to) = asLaid.removeAt(missed);
    final frames = [for (var at = from; at <= to; at += 1) at];
    sizes = _withWay(
      sizes,
      frameSizeWay(frames, [
        for (final at in frames) uniformScale(shown(at)),
      ], within: within),
    );
  }
  return sizes;
}

/// [sizes], a camera's Scale lane as its FRAME's size, said as its picture's
/// — what [frameScaleOfPictureScale] takes, handed back: one over a size is
/// the other, and a way between two keys is fitted alike whichever of them
/// it was laid in.
PropertyTrack<CanvasPoint> pictureScaleOfFrameScale(
  PropertyTrack<CanvasPoint> sizes, {
  required CanvasSize frame,
}) => frameScaleOfPictureScale(sizes, frame: frame);

double _at(PropertyTrack<CanvasPoint> lane, int frame) => lane
    .resolveAt(
      frameIndex: frame,
      orElse: () => uniformScale(1),
      space: pointKeySpace,
    )
    .x;

/// [lane] with [way] laid between the two keys it runs from and to: they keep
/// all but the side it leaves or reaches them by.
PropertyTrack<CanvasPoint> _withWay(
  PropertyTrack<CanvasPoint> lane,
  PropertyTrack<CanvasPoint> way,
) {
  final from = way.keys.firstKey()!;
  final to = way.keys.lastKey()!;
  return PropertyTrack(
    keys: {
      ...lane.keys,
      ...way.keys,
      from: lane.keys[from]!.copyWith(outgoing: way.keys[from]!.outgoing),
      to: lane.keys[to]!.copyWith(incoming: way.keys[to]!.incoming),
    },
  );
}
