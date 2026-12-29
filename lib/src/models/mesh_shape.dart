import '../core/collection_equality.dart';
import '../core/frozen_collections.dart';
import 'canvas_point.dart';
import 'drawn_value.dart';
import 'property_track_cut.dart' show sameNumber;

/// The handles of a grid of [columns] by [rows] cells, at its corners, and
/// how far each is [carried] from where it rests: as a share of the paper's
/// width and of its height, a row after another.
typedef MeshHandles = ({int columns, int rows, List<CanvasPoint> carried});

/// HOW A PICTURE IS CARRIED BY A MESH LAID OVER IT — fx Mesh Warp's
/// Distortion Mesh: as far, everywhere, as the handles of each grid it was
/// held by carry it, one grid's over another's.
///
/// 🚨ONE SHAPE, HOWEVER FINELY IT IS HELD: how many cells the mesh is shown in
/// (its Rows and Columns) is which handles a hand is given, no more. A shape
/// drawn by a few handles is drawn on by many, and by the few again, and the
/// one never undoes the other: each grid's own are kept as they are.
/// 🔬Held by the other grid alone instead — the shape's places at its corners,
/// a spline through those —, one handle of a mesh of 7 by 7 cells carried and
/// the mesh then given 14 by 14, the picture went as far as 4.8 % of the
/// handle's way off what it had been; given 8 by 8, 44 % of it.
///
/// 📐Between its handles a grid carries the picture as Catmull and Rom's
/// spline goes through them ("A Class of Local Interpolating Splines", 1974),
/// across and then down: one carried moves the two cells to either side of it
/// and none farther, the others stay, and all carried alike — aside, larger,
/// aslant — carry the picture so.
final class MeshShape implements DrawnValue {
  /// Of [grids], in any order, one of a size at the most.
  factory MeshShape(Iterable<MeshHandles> grids) => MeshShape._(
    frozenList(
      [
        for (final grid in grids)
          if (grid.carried.any((by) => by.x != 0 || by.y != 0)) grid,
      ]..sort(_finerLast),
    ),
  );

  const MeshShape._(this.grids);

  /// The picture as it is.
  static const MeshShape atRest = MeshShape._([]);

  /// How few cells a mesh is shown in, how many, and how many at first: After
  /// Effects' own (Adobe's help, 「up to 31 patches」).
  static const int leastCells = 1;
  static const int mostCells = 31;
  static const int firstCells = 7;

  /// The grids it is held by, one that carries nothing left out, by how many
  /// cells across and then down.
  final List<MeshHandles> grids;

  /// How many handles of them all are carried.
  int get carried => grids.fold(
    0,
    (many, grid) =>
        many + grid.carried.where((by) => by.x != 0 || by.y != 0).length,
  );

  static int _finerLast(MeshHandles one, MeshHandles other) =>
      one.columns == other.columns
      ? one.rows - other.rows
      : one.columns - other.columns;

  /// Where handle [index] of a grid of [columns] by [rows] rests, as a share
  /// of the paper.
  static CanvasPoint restOf(
    int index, {
    required int columns,
    required int rows,
  }) => CanvasPoint(
    x: index % (columns + 1) / columns,
    y: index ~/ (columns + 1) / rows,
  );

  /// This shape with handle [index] of the grid of [columns] by [rows] carried
  /// [by] more, a share of the paper.
  MeshShape carriedOn(
    int index, {
    required int columns,
    required int rows,
    required CanvasPoint by,
  }) {
    bool isIt(MeshHandles grid) => (grid.columns, grid.rows) == (columns, rows);
    final held = grids.where(isIt).firstOrNull ?? _still(columns, rows);
    return MeshShape([
      ...grids.where((grid) => !isIt(grid)),
      (
        columns: columns,
        rows: rows,
        carried: [
          for (final (at, was) in held.carried.indexed)
            if (at == index)
              CanvasPoint(x: was.x + by.x, y: was.y + by.y)
            else
              was,
        ],
      ),
    ]);
  }

  static MeshHandles _still(int columns, int rows) => (
    columns: columns,
    rows: rows,
    carried: [
      for (var at = 0; at < (columns + 1) * (rows + 1); at += 1)
        CanvasPoint(x: 0, y: 0),
    ],
  );

  /// Handle by handle of every grid either is held by.
  @override
  MeshShape towards(covariant MeshShape next, double t) {
    final both = {
      for (final grid in [...grids, ...next.grids]) (grid.columns, grid.rows),
    };
    return MeshShape([
      for (final (columns, rows) in both)
        (
          columns: columns,
          rows: rows,
          carried: [
            for (final (from, to) in _pairsOf(next, columns, rows))
              CanvasPoint.lerp(from, to, t),
          ],
        ),
    ]);
  }

  /// How far the handles of the grid of [columns] by [rows] are carried here
  /// and in [other].
  Iterable<(CanvasPoint, CanvasPoint)> _pairsOf(
    MeshShape other,
    int columns,
    int rows,
  ) {
    List<CanvasPoint> of(MeshShape shape) => shape.grids
        .firstWhere(
          (grid) => (grid.columns, grid.rows) == (columns, rows),
          orElse: () => _still(columns, rows),
        )
        .carried;
    final (here, there) = (of(this), of(other));
    return [for (final (at, by) in here.indexed) (by, there[at])];
  }

  @override
  bool isAbout(covariant MeshShape other) => listsMatch(
    grids,
    other.grids,
    (one, other) =>
        (one.columns, one.rows) == (other.columns, other.rows) &&
        listsMatch(
          one.carried,
          other.carried,
          (one, other) =>
              sameNumber(one.x, other.x) && sameNumber(one.y, other.y),
        ),
  );

  /// Of each grid how many cells across and down, and how far each handle is
  /// carried.
  @override
  List<List<num>> toJson() => [
    for (final (:columns, :rows, :carried) in grids)
      [
        columns,
        rows,
        for (final by in carried) ...[by.x, by.y],
      ],
  ];

  factory MeshShape.fromJson(Object? json) => MeshShape([
    for (final grid in json! as List<dynamic>)
      if ((grid as List<dynamic>).cast<num>() case [
        final columns,
        final rows,
        ...final told,
      ] when told.length == 2 * (columns + 1) * (rows + 1))
        (
          columns: columns.toInt(),
          rows: rows.toInt(),
          carried: [
            for (var at = 0; at + 1 < told.length; at += 2)
              CanvasPoint(x: told[at].toDouble(), y: told[at + 1].toDouble()),
          ],
        ),
  ]);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MeshShape &&
          listsMatch(
            grids,
            other.grids,
            (one, other) =>
                (one.columns, one.rows) == (other.columns, other.rows) &&
                listEquals(one.carried, other.carried),
          );

  @override
  int get hashCode => Object.hashAll([
    for (final (:columns, :rows, :carried) in grids)
      Object.hash(columns, rows, Object.hashAll(carried)),
  ]);

  @override
  String toString() => 'MeshShape($grids)';
}
