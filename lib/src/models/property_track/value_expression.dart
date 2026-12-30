part of '../property_track.dart';

/// How the values of a track are the numbers its row SHOWS, one or more
/// ([apart]), and the value those make ([together]) — what an expression is
/// asked for, one at a time ([ValueExpression]).
typedef KeyValueParts<T> = ({
  List<double> Function(T value) apart,
  T Function(List<double> parts) together,
});

/// How a row of numbers goes from key to key, and the numbers its values are.
///
/// 🚨THE ONES THE ROW SHOWS: an opacity of 0.7 is 70, so what is written for
/// it adds and turns by what stands beside its name — as After Effects', whose
/// opacity and scale are per cents in an expression too.
typedef RowNumbers<T> = ({KeyValueSpace<T> space, KeyValueParts<T> parts});

/// What is done to a row of numbers met at [lane]: the row to stand there.
/// [rest] is what it is with no key, null where its holder does not say.
typedef RowOfNumbersEdit =
    PropertyTrack<T> Function<T extends Object>(
      String lane,
      PropertyTrack<T> row, {
      required T? rest,
      required RowNumbers<T> numbers,
      int firstPart,
    });

/// THE EXPRESSION A ROW'S VALUE GOES BY, over what its keys say
/// ([PropertyTrack.resolveAtTime]).
///
/// 🗣️유저 2026-12-29 (the-fx-system-grows-with-its-users-Q2): 「A 전부.」 — the
/// numbers in it can be keyed, each a row of its own ([keyed]).
///
/// A text this build cannot read is kept as it is, and the value goes by its
/// keys: one written in a newer build says something here nobody knows.
final class ValueExpression {
  ValueExpression(
    this.text, {
    this.keyed = const {},
    this.seed = 0,
    this.footing,
  });

  final String text;

  /// What its throws are drawn by, given it where it is made. ⛔Not made of
  /// the row it is on: a cut copied, or one kept alike, would be thrown
  /// anew, and a layer renamed or moved would change the picture. Rows of
  /// one cut that have the same — a layer copied beside its own — are told
  /// apart by what binds them ([ExpressionFooting.seed]).
  final int seed;

  /// The keys of its numbers, by the number's place among
  /// [Expression.numbers]; one that is not here is as it is written.
  final Map<int, PropertyTrack<double>> keyed;

  /// What it stands on, or null on a row that lies in no cut — a preset's,
  /// a clipboard's: there the value goes by its keys alone. The one write
  /// door lays it ([ProjectRepository]); it is no part of the file.
  final ExpressionFooting? footing;

  late final ({Expression? expression, ExpressionFault? fault}) _read =
      Expression.tryRead(text);

  /// What it says, or null where the text says nothing ([fault]).
  Expression? get expression => _read.expression;

  /// Why the text says nothing.
  ExpressionFault? get fault => _read.fault;

  /// The rows it asks for, by name.
  Set<String> get follows => expression?.follows ?? const {};

  ValueExpression copyWith({
    String? text,
    Map<int, PropertyTrack<double>>? keyed,
    int? seed,
    ExpressionFooting? Function()? footing,
  }) => ValueExpression(
    text ?? this.text,
    keyed: keyed ?? this.keyed,
    seed: seed ?? this.seed,
    footing: footing == null ? this.footing : footing(),
  );

  /// Whether [other] says what this does, wherever each stands.
  bool saysAs(ValueExpression other) =>
      copyWith(footing: () => null) == other.copyWith(footing: () => null);

  /// This with the rows it asks for called what [rowOf] calls them; itself
  /// where that is what they are called.
  ValueExpression naming(String Function(String row) rowOf) {
    final said = expression?.textFollowing(rowOf) ?? text;
    return said == text ? this : copyWith(text: said);
  }

  /// This with each row of keys its numbers have as [edit] leaves it — the
  /// row's frames moved or cut, its numbers' with them.
  ValueExpression withEachNumber(
    PropertyTrack<double> Function(PropertyTrack<double> keys) edit,
  ) => keyed.isEmpty
      ? this
      : copyWith(
          keyed: {
            for (final MapEntry(:key, :value) in keyed.entries)
              key: edit(value),
          },
        );

  /// What its number at [place] of [Expression.numbers] is at [time] — null
  /// where it has none there.
  double? numberAt(int place, double time) => switch (_written(place)) {
    final number? => _numberAt(place, number, time),
    null => null,
  };

  ExpressionNumber? _written(int place) =>
      expression?.numbers.elementAtOrNull(place);

  double _numberAt(int place, ExpressionNumber number, double time) =>
      keyed[place]?.resolveAtTime(
        time: time,
        orElse: () => number.value,
        space: const KeyValueSpace(
          lerp: _betweenNumbers,
          inverseLerp: _alongNumbers,
        ),
      ) ??
      number.value;

  /// The keys of its number at [place], none where it is as it is written —
  /// null where it has no number there.
  PropertyTrack<double>? keysOf(int place) => _written(place) == null
      ? null
      : keyed[place] ?? PropertyTrack<double>.empty();

  /// This with [keys] as those of its number at [place].
  ValueExpression withKeysOf(int place, PropertyTrack<double> keys) =>
      copyWith(
        keyed: {
          for (final MapEntry(:key, :value) in keyed.entries)
            if (key != place) key: value,
          if (keys.keys.isNotEmpty) place: keys,
        },
      );

  /// This with its number at [place] made [value] at [frame]: written so
  /// where it has no keys, a key there where it has.
  ValueExpression withNumber(int place, double value, {required int frame}) {
    final number = _written(place);
    if (number == null) {
      return this;
    }
    final keys = keyed[place];
    return keys == null
        ? copyWith(text: expression!.textWith(number, value))
        : withKeysOf(place, keys.withKey(frame, value));
  }

  /// This saying [text], each number of it that is one of its own — called
  /// alike, and as many of the name before it — with the keys that had.
  ValueExpression saying(String text) {
    final said = copyWith(text: text, keyed: const {});
    final was = _namesOf(expression);
    final now = _namesOf(said.expression);
    return said.copyWith(
      keyed: {
        for (final MapEntry(key: place, value: keys) in keyed.entries)
          if (now.indexOf(was[place]) case final at when at >= 0) at: keys,
      },
    );
  }

  /// What tells each number of [expression] from the others of it, in their
  /// order.
  static List<(String, int)> _namesOf(Expression? expression) {
    final met = <String, int>{};
    return [
      for (final ExpressionNumber(:name, :place)
          in expression?.numbers ?? const <ExpressionNumber>[])
        if (name ?? '${place!.word.name}(${place.place.name}'
            case final called)
          (called, met[called] = (met[called] ?? 0) + 1),
    ];
  }

  /// What [keys] come to at [time] by it, each part of the value asked of it
  /// by itself; a part it has no number for stays what the keys say.
  T _on<T>(
    PropertyTrack<T> keys, {
    required double time,
    required T Function() orElse,
    required KeyValueSpace<T> space,
  }) {
    final (expression, footing) = (this.expression, this.footing);
    final rest = footing?.rest;
    T said(double at) => keys._byKeys(
      time: at,
      orElse: rest is T ? () => rest : orElse,
      space: space,
    );
    final own = said(time);
    if (expression == null || footing == null) {
      return own;
    }
    final (space: _, :parts) = footing.numbers as RowNumbers<T>;
    double numberOf(ExpressionNumber number) =>
        _numberAt(expression.numbers.indexOf(number), number, time);
    return parts.together([
      for (final (part, ownPart) in parts.apart(own).indexed)
        expression.on(
              _PartOfARow(
                footing,
                time: time,
                part: part,
                keys: keys.keys.keys,
                own: (at) => parts.apart(said(at))[part],
              ),
              numberOf: keyed.isEmpty ? null : numberOf,
            ) ??
            ownPart,
    ]);
  }

  /// What a key of [keys] on [frame] holds for the row to SHOW [value] there
  /// by it, each number of it — and, of one the row does not show whatever is
  /// keyed, what its keys say there already: a row that follows another.
  ///
  /// 🚨A hand says what it sees. A value a wiggle carries 3 past its key,
  /// dragged by 10, was keyed at the 13 past it the hand had read off the
  /// row, and jumped by 3 more.
  T _heldToShow<T>(PropertyTrack<T> keys, int frame, T value) {
    final footing = this.footing;
    if (expression == null || footing == null) {
      return value;
    }
    final (:space, :parts) = footing.numbers as RowNumbers<T>;
    final time = frame.toDouble();
    List<double> shownBy(List<double> held) => parts.apart(
      keys
          .withKey(frame, parts.together(held))
          .resolveAtTime(time: time, orElse: () => value, space: space),
    );
    final asked = parts.apart(value);
    final first = shownBy(asked);
    // As far the other way: what is only added to is there at once.
    final other = [
      for (final (part, number) in asked.indexed) 2 * number - first[part],
    ];
    final second = shownBy(other);
    final own = parts.apart(
      keys._byKeys(time: time, orElse: () => value, space: space),
    );
    return parts.together([
      for (final (part, number) in asked.indexed)
        _numberToShow(
          number,
          at: (held: number, shown: first[part]),
          and: (held: other[part], shown: second[part]),
          own: own[part],
        ),
    ]);
  }

  /// What is held where [asked] is shown, of a number shown [at] one held
  /// [and] at another — along the line the two lie on; [own] where neither
  /// moves it.
  static double _numberToShow(
    double asked, {
    required ({double held, double shown}) at,
    required ({double held, double shown}) and,
    required double own,
  }) {
    final close = 1e-9 * (1 + asked.abs());
    final moved = and.shown - at.shown;
    if ((at.shown - asked).abs() <= close) {
      return at.held;
    }
    return moved.abs() <= close
        ? own
        : at.held + (asked - at.shown) * (and.held - at.held) / moved;
  }

  /// Beside the row's keys in its owner's own map, where a build that knows
  /// no expression reads past it: the keys alone are what it shows.
  Map<String, dynamic> toJson() => {
    'text': text,
    if (seed != 0) 'seed': seed,
    if (keyed.isNotEmpty)
      'numbers': {
        for (final MapEntry(:key, :value) in keyed.entries)
          '$key': value.toJson((number) => number),
      },
  };

  factory ValueExpression.fromJson(Map<String, dynamic> json) =>
      ValueExpression(
        json['text'] as String,
        seed: json['seed'] as int? ?? 0,
        keyed: {
          for (final MapEntry(:key, :value)
              in ((json['numbers'] as Map<String, dynamic>?) ?? const {})
                  .entries)
            int.parse(key): PropertyTrack.fromJson(
              value as List<dynamic>,
              (number) => (number! as num).toDouble(),
            ),
        },
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ValueExpression &&
          other.text == text &&
          other.seed == seed &&
          mapEquals(other.keyed, keyed) &&
          other.footing == footing;

  @override
  int get hashCode => Object.hash(text, seed, keyed.length, footing);

  @override
  String toString() => 'ValueExpression("$text")';
}

/// The expressions of [rows] by the word each row goes by in a file: a map
/// beside the rows' own, which says nothing where none has one.
Map<String, dynamic> expressionsToJson(
  Map<String, PropertyTrack<Object?>?> rows,
) => {
  for (final MapEntry(key: row, value: track) in rows.entries)
    if (track?.expression case final expression?) row: expression.toJson(),
};

double _betweenNumbers(double a, double b, double t) => a + (b - a) * t;

double _alongNumbers(double a, double b, double value) =>
    a == b ? 0 : (value - a) / (b - a);

/// What the expression of a row in a cut stands on: how long a frame is
/// there, what tells the row from another ([seed]) and the rows it follows.
///
/// ⚠️Part of the track, so part of what two of them are alike by: a followed
/// row that changes makes the row that follows it another, and whatever was
/// kept for it is made again.
final class ExpressionFooting {
  const ExpressionFooting({
    required this.framesPerSecond,
    required this.seed,
    required this.numbers,
    this.rest,
    this.rows = const {},
    this.firstPart = 0,
    this.firstFrame = 0,
  });

  final double framesPerSecond;
  final int seed;

  /// How the row's values are numbers, its [RowNumbers].
  ///
  /// ⛔Told here, by the one place that knows every row of numbers, and not
  /// by who asks the row for a value: an opacity held 0–1 shows per cents,
  /// and one of its many readers saying otherwise would wiggle it by
  /// another measure than the rest.
  final Object numbers;

  /// What the row is with no key, where what holds it says — a point in the
  /// middle of its paper; null leaves that to who asks.
  final Object? rest;
  final Map<String, FollowedRow> rows;

  /// Which part of a whole value the row's own first is — 1 for a
  /// position's Y told apart, which is thrown as it was and follows the Y
  /// it did.
  final int firstPart;

  /// The frame the row's own 0 is of the rows it stands among — a track's
  /// row seen from a cut's first frame ([from]).
  final int firstFrame;

  /// This, seen from [frame] on.
  ExpressionFooting from(int frame) => ExpressionFooting(
    framesPerSecond: framesPerSecond,
    seed: seed,
    numbers: numbers,
    rest: rest,
    rows: rows,
    firstPart: firstPart,
    firstFrame: firstFrame + frame,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExpressionFooting &&
          other.framesPerSecond == framesPerSecond &&
          other.seed == seed &&
          other.numbers == numbers &&
          other.rest == rest &&
          other.firstPart == firstPart &&
          other.firstFrame == firstFrame &&
          mapEquals(other.rows, rows);

  @override
  int get hashCode =>
      Object.hash(framesPerSecond, seed, firstPart, firstFrame, rows.length);
}

/// A row another follows: its numbers at a frame, its own expression asked.
final class FollowedRow {
  FollowedRow._(this._track, this._rest, this._partsAt);

  /// [track] as [space] reads it, the numbers of its values as [parts] says,
  /// [rest] where it has no key.
  static FollowedRow of<T>(
    PropertyTrack<T> track, {
    required T rest,
    required KeyValueSpace<T> space,
    required KeyValueParts<T> parts,
  }) => FollowedRow._(
    track,
    rest,
    (frame) => parts.apart(
      track.resolveAtTime(time: frame, orElse: () => rest, space: space),
    ),
  );

  final Object _track;
  final Object? _rest;
  final List<double> Function(double frame) _partsAt;

  /// Its number at [frame] for a follower's [part]: that part of its own, or
  /// the one it has — a size's two follow a turn's one.
  double at(double frame, int part) {
    final parts = _partsAt(frame);
    return parts[part < parts.length ? part : 0];
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FollowedRow && other._track == _track && other._rest == _rest;

  @override
  int get hashCode => Object.hash(_track, _rest);
}

/// One part of a row's value at one frame, as its expression asks for it.
final class _PartOfARow implements ExpressionScene {
  const _PartOfARow(
    this.footing, {
    required this.time,
    required this.part,
    required this.keys,
    required this.own,
  });

  final ExpressionFooting footing;

  /// The row's own time, its [keys]' and what [own] is asked at.
  final double time;
  final int part;
  final Iterable<int> keys;
  final double Function(double time) own;

  @override
  double get frame => time + footing.firstFrame;

  @override
  List<int> get keyFrames => [
    for (final key in keys) key + footing.firstFrame,
  ];

  @override
  double get framesPerSecond => footing.framesPerSecond;

  /// ⚠️The parts of one value are thrown apart: x and y wiggled alike would
  /// go to and fro along one line.
  @override
  int get seed => footing.seed + footing.firstPart + part;

  @override
  double valueAt(double frame) => own(frame - footing.firstFrame);

  @override
  double? followed(String row) =>
      footing.rows[row]?.at(frame, footing.firstPart + part);
}
