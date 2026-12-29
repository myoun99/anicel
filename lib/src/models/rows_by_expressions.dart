import '../core/drawn_numbers.dart';
import '../core/mapped_or_same.dart';
import 'camera_pose.dart';
import 'cut.dart';
import 'cut_camera.dart';
import 'property_track.dart';
import 'rows_of_numbers.dart';
import 'track.dart';
import 'transform_track.dart';

/// THE ROWS THAT GO BY AN EXPRESSION, GIVEN WHAT THEY STAND ON — which row
/// each name in one means, where a row rests, how long a frame is
/// ([ExpressionFooting]). Whoever asks a row's value then asks the row alone
/// ([PropertyTrack.resolveAtTime]).
///
/// Rows follow within the frames they share: a cut's layers and its camera
/// one another, a track's own rows and its effects one another.

/// The name the camera's rows go by among a cut's.
const String cameraRowsName = 'camera';

/// The name a track's own effects go by among its rows.
const String trackRowsName = 'track';

/// [cut] with each row of it that goes by an expression standing on what it
/// asks for; itself where none does, or each does already.
///
/// [framesPerSecond]: the work's — or null for the cut a write bound, rows
/// of it since shown otherwise (a drag's), by the one it was given then.
Cut cutWithItsExpressionsBound(
  Cut cut, {
  required double? framesPerSecond,
}) {
  Cut edited(RowOfNumbersEdit Function(String owner) editOf) {
    final camera = transformWithRowsOfNumbers(
      cut.camera.track,
      editOf(cameraRowsName),
      rest: TransformPose.ofCamera(defaultCameraPoseFor(cut.canvasSize)),
    );
    final layers = mappedOrSame(
      cut.layers,
      (layer) => layer.withRowsOfNumbers(
        editOf(layer.id.value),
        paper: cut.canvasSize,
      ),
    );
    final cameraStays = identical(camera, cut.camera.track);
    return cameraStays && identical(layers, cut.layers)
        ? cut
        : cut.copyWith(
            camera: cameraStays ? cut.camera : CutCamera.fromTrack(camera),
            layers: layers,
          );
  }

  final met = _expressionsIn(edited);
  final bySecond =
      framesPerSecond ??
      met.map((each) => each.footing?.framesPerSecond).nonNulls.firstOrNull;
  return met.isEmpty || bySecond == null
      ? cut
      : _bound(edited, framesPerSecond: bySecond);
}

/// [track]'s own rows — its S rows, its effects, its burn-in — as
/// [cutWithItsExpressionsBound] leaves a cut's.
Track trackWithItsExpressionsBound(
  Track track, {
  required double framesPerSecond,
}) {
  Track edited(RowOfNumbersEdit Function(String owner) editOf) {
    final own = editOf(trackRowsName);
    final seLayers = mappedOrSame(
      track.seLayers,
      (layer) => layer.withRowsOfNumbers(editOf(layer.id.value)),
    );
    final effects = effectsWithRowsOfNumbers(track.effects, own, paper: null);
    final burnIn = track.burnIn;
    final tag = tagWithRowsOfNumbers(burnIn.tag, own);
    final pose = transformWithRowsOfNumbers(burnIn.pose, own, rest: null);
    final burnInStays =
        identical(tag, burnIn.tag) && identical(pose, burnIn.pose);
    return identical(seLayers, track.seLayers) &&
            identical(effects, track.effects) &&
            burnInStays
        ? track
        : track.copyWith(
            seLayers: seLayers,
            effects: effects,
            burnIn: burnInStays
                ? burnIn
                : burnIn.copyWith(tag: tag, pose: pose),
          );
  }

  return _expressionsIn(edited).isEmpty
      ? track
      : _bound(edited, framesPerSecond: framesPerSecond);
}

/// The expressions of the rows [edited] walks.
List<ValueExpression> _expressionsIn(
  Object Function(RowOfNumbersEdit Function(String owner)) edited,
) {
  final met = <ValueExpression>[];
  edited(
    (_) => <T extends Object>(
      lane,
      row, {
      required rest,
      required space,
      firstPart = 0,
    }) {
      if (row.expression case final expression?) {
        met.add(expression);
      }
      return row;
    },
  );
  return met;
}

/// What [edited] walks, each row of it that has an expression bound: the
/// rows met first, all of them, then each bound on the others.
H _bound<H>(
  H Function(RowOfNumbersEdit Function(String owner)) edited, {
  required double framesPerSecond,
}) {
  final rows = _RowsMet(framesPerSecond);
  edited(
    (owner) => <T extends Object>(
      lane,
      row, {
      required rest,
      required space,
      firstPart = 0,
    }) {
      rows.meet('$owner/$lane', row, rest, space, firstPart);
      return row;
    },
  );
  return edited(
    (owner) => <T extends Object>(
      lane,
      row, {
      required rest,
      required space,
      firstPart = 0,
    }) => rows.boundAt('$owner/$lane') as PropertyTrack<T>,
  );
}

/// A row met, as the rows that follow it are given it.
final class _RowMet<T extends Object> {
  _RowMet(this.track, this.rest, this.space, this.firstPart);

  final PropertyTrack<T> track;
  final T? rest;
  final KeyValueSpace<T> space;
  final int firstPart;

  /// [bound] — this row's own — as one that follows it reads it, or null
  /// where nobody can say what it is.
  FollowedRow? followed(PropertyTrack<Object> bound) {
    final rest = this.rest ?? track.keys.values.firstOrNull?.value;
    return rest == null
        ? null
        : FollowedRow.of<T>(
            bound as PropertyTrack<T>,
            rest: rest,
            space: space,
          );
  }
}

/// Every row that may be followed, by its layer's name and its own.
final class _RowsMet {
  _RowsMet(this.framesPerSecond);

  final double framesPerSecond;
  final Map<String, _RowMet> _rows = {};
  final Map<String, PropertyTrack<Object>> _boundRows = {};

  /// The rows with an expression, by what it is thrown by, in the order met.
  final Map<int, Set<String>> _alikeThrown = {};

  /// A position's X and Y told apart are thrown as the one row they were.
  static String _thrownAs(String name) =>
      name.replaceFirst(RegExp(r'(?<=/|:)position-[xy]$'), 'position');

  void meet<T extends Object>(
    String name,
    PropertyTrack<T> row,
    T? rest,
    KeyValueSpace<T> space,
    int firstPart,
  ) {
    _rows[name] = _RowMet<T>(row, rest, space, firstPart);
    if (row.expression case final expression?) {
      (_alikeThrown[expression.seed] ??= {}).add(_thrownAs(name));
    }
  }

  /// The row at [name] on what its expression asks for.
  PropertyTrack<Object> boundAt(String name) =>
      _boundRows[name] ??= _bind(name, _rows[name]!);

  PropertyTrack<Object> _bind(String name, _RowMet row) {
    final expression = row.track.expression;
    if (expression == null) {
      return row.track;
    }
    final footing = ExpressionFooting(
      framesPerSecond: framesPerSecond,
      seed: _seedOf(name, expression),
      rest: row.rest,
      firstPart: row.firstPart,
      rows: {
        for (final said in expression.follows)
          said: ?_followedFrom(name, said),
      },
    );
    return row.track.withExpression(
      footing == expression.footing
          ? expression
          : expression.copyWith(footing: () => footing),
    );
  }

  FollowedRow? _followedFrom(String name, String said) {
    final other = _nameIn(name, said);
    // ⛔Two that would ask for each other: neither gets the other, whichever
    // was written last.
    return !_rows.containsKey(other) || _reaches(other, name)
        ? null
        : _rows[other]!.followed(boundAt(other));
  }

  /// [said] in an expression of the row at [name], whole.
  static String _nameIn(String name, String said) => said.contains('/')
      ? said
      : '${name.substring(0, name.indexOf('/'))}/$said';

  /// Whether the row at [from] asks for the one at [to], itself or through
  /// those it follows.
  bool _reaches(String from, String to) {
    final seen = <String>{};
    final left = [from];
    while (left.isNotEmpty) {
      final name = left.removeLast();
      if (name == to) {
        return true;
      }
      if (seen.add(name)) {
        left.addAll([
          for (final said
              in _rows[name]?.track.expression?.follows ?? const <String>{})
            _nameIn(name, said),
        ]);
      }
    }
    return false;
  }

  /// What [expression] on the row at [name] is thrown by: its own, and how
  /// many rows met before it have the same.
  int _seedOf(String name, ValueExpression expression) => drawnNumbers(
    expression.seed,
    _alikeThrown[expression.seed]!.toList().indexOf(_thrownAs(name)),
    0,
  ).$1;
}
