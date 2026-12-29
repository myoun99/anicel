import 'effect_parameter_spec.dart';

/// THE NINE MARKS AN EFFECT'S VALUES ARE TOUCHED BY ON THE PICTURE, each by
/// the word a plugin's description writes ([name]).
///
/// 🗣️the-fx-system-grows-with-its-users-Q1 (유저 2026-12-29): 「캔버스에서
/// 최대한 조작하게하고싶어서」 · 「손잡이는 최대한 다양하게하고 sdk에서
/// 플러그인만드는쪽에서 직접 고를수있게」 — the app's effects and a plugin's
/// say theirs in the one form ([EffectHandle]), and one place reads both
/// ([EffectHandlePlaces]).
enum EffectMark {
  /// A cross, where a point stands.
  point,

  /// A square at the end of a length — a width, a radius.
  size,

  /// A disc at the end of a line — a way, how far along it, or both at once.
  arm,

  /// A diamond on a dashed line — how softly an edge ends, how far past one
  /// something goes.
  ring,

  /// A pill at the end of a line — a strength, a height, a thickness.
  lift,

  /// A disc with a hole: carried round, it says how many there are.
  corner,

  /// A bar — a share of a whole, which has no place of its own.
  bar,

  /// A colour, where it is worn: a press opens the colour window.
  swatch,

  /// A colour that is one of the picture's: carried onto it, and it goes
  /// back where it was.
  pick;

  /// Whether it stands somewhere by a way and a distance from what it is
  /// about ([EffectHandle.about]), and a line of the picture shows it.
  bool get reaches => switch (this) {
    size || arm || ring || lift || corner => true,
    point || bar || swatch || pick => false,
  };

  /// Whether a value of [unit] can be on it — an angle on a length too: how
  /// wide a lens sees is one.
  bool carries(EffectParameterUnit unit) => switch (this) {
    point => unit == EffectParameterUnit.point,
    swatch || pick => unit == EffectParameterUnit.color,
    size || arm || ring || lift || corner || bar =>
      unit == EffectParameterUnit.number ||
          unit == EffectParameterUnit.pixels ||
          unit == EffectParameterUnit.degrees,
  };
}

/// What is drawn of the picture beside a mark, for the hand to see what it
/// takes.
enum EffectOutline {
  /// Nothing.
  none,

  /// The line from what the mark stands about to the mark.
  line,

  /// The ellipse the lengths about one place make — a circle of one.
  ellipse,

  /// The box they make, that place its middle.
  box,

  /// The box they make, that place its upper left corner — one cell of a
  /// grid.
  cell,

  /// The star of as many corners as its [EffectMark.corner] says.
  star,
}

/// What a mark's [EffectHandle.per] is a part of: a pixel, or the paper —
/// a twirl's radius is a percent of its longer side.
enum EffectScale { pixel, across, down, longer, shorter }

/// When a value is read at all: while the menu or the checkbox [id] says one
/// of [words] — a checkbox's are 0 and 1. A circle's second radius is one
/// only while the circle has two.
typedef EffectReadWhen = ({String id, List<int> words});

/// ONE MARK of an effect's on the picture, and the values it carries — by
/// their ids, so the values' own rows and keys are what a drag writes.
///
/// 📐Every mark but the point, the bar and the two colours stands the same
/// way: a WAY and a DISTANCE from what it is about. The way is [way]
/// degrees, clockwise from straight up as After Effects' dials are, turned
/// on by the angle [follows] and by the one it carries ([turn]); the
/// distance [rest] pixels, then what the lengths it stands [past] come to,
/// then its own [value], [per] of [of] a unit. A drag is that read
/// backwards ([EffectHandlePlaces.carried]).
class EffectHandle {
  /// A mark in its own words — a plugin's description's, the app's effects'
  /// through the names below.
  const EffectHandle(
    this.mark, {
    this.value,
    this.turn,
    this.about,
    this.way = 0,
    this.follows,
    this.between,
    this.past = const [],
    this.rest = 0,
    this.per = 1,
    this.of = EffectScale.pixel,
    this.outline = EffectOutline.none,
    this.when,
  }) : assert(value != null || turn != null, 'a mark carries a value');

  /// A cross where the point [id] stands — a line from it to the point
  /// [joins], where it is one end of something.
  const EffectHandle.point(String id, {String? joins, EffectReadWhen? when})
    : this(
        EffectMark.point,
        value: id,
        about: joins,
        outline: joins == null ? EffectOutline.none : EffectOutline.line,
        when: when,
      );

  /// A square as far from [about] as the length [id] is, to the right or
  /// [way] else — or half a step back from the first of the [between]
  /// corners, where a star's inner ones stand.
  const EffectHandle.size(
    String id, {
    String? about,
    double way = 90,
    String? follows,
    String? between,
    double per = 1,
    EffectScale of = EffectScale.pixel,
    EffectOutline outline = EffectOutline.ellipse,
    EffectReadWhen? when,
  }) : this(
         EffectMark.size,
         value: id,
         about: about,
         way: way,
         follows: follows,
         between: between,
         per: per,
         of: of,
         outline: outline,
         when: when,
       );

  /// A disc at the end of a line from [about] that points where the angle
  /// [turn] says and is as long as the length [reach] is — [rest] long where
  /// it carries the angle alone.
  const EffectHandle.arm({
    String? turn,
    String? reach,
    String? about,
    double way = 0,
    double rest = 0,
    double per = 1,
  }) : this(
         EffectMark.arm,
         value: reach,
         turn: turn,
         about: about,
         way: way,
         rest: rest,
         per: per,
         outline: EffectOutline.line,
       );

  /// A diamond on a dashed line [id] past the lengths [past].
  const EffectHandle.ring(
    String id, {
    String? about,
    double way = 225,
    String? follows,
    List<String> past = const [],
    double rest = 0,
    EffectOutline outline = EffectOutline.ellipse,
    EffectReadWhen? when,
  }) : this(
         EffectMark.ring,
         value: id,
         about: about,
         way: way,
         follows: follows,
         past: past,
         rest: rest,
         outline: outline,
         when: when,
       );

  /// A pill over [about], as high as [id] is.
  const EffectHandle.lift(
    String id, {
    String? about,
    double way = 0,
    String? follows,
    List<String> past = const [],
    double per = 1,
    EffectScale of = EffectScale.pixel,
    EffectReadWhen? when,
  }) : this(
         EffectMark.lift,
         value: id,
         about: about,
         way: way,
         follows: follows,
         past: past,
         per: per,
         of: of,
         outline: EffectOutline.line,
         when: when,
       );

  /// A disc at the next of the [id] corners round [about], as far out as
  /// the lengths [past] — the first of them the way it [follows].
  const EffectHandle.corner(
    String id, {
    required String about,
    required String follows,
    required List<String> past,
  }) : this(
         EffectMark.corner,
         value: id,
         about: about,
         follows: follows,
         past: past,
         outline: EffectOutline.star,
       );

  /// A bar as full as [id] is, under [about] — under the picture where it
  /// is about nothing.
  const EffectHandle.bar(String id, {String? about})
    : this(EffectMark.bar, value: id, about: about, way: 180);

  /// The colour [id] beside [about], [way] from it — under the picture where
  /// it is about nothing.
  const EffectHandle.swatch(
    String id, {
    String? about,
    double way = 180,
    String? follows,
    EffectReadWhen? when,
  }) : this(
         EffectMark.swatch,
         value: id,
         about: about,
         way: way,
         follows: follows,
         when: when,
       );

  /// The colour [id], taken off the picture.
  const EffectHandle.pick(String id)
    : this(EffectMark.pick, value: id, way: 180);

  final EffectMark mark;

  /// The value it carries — an arm's length, null for one that only turns.
  final String? value;

  /// The angle an arm carries; null for every other mark.
  final String? turn;

  /// What it stands about: a point's id, or a value's another mark carries —
  /// a shadow's softness is about the end of its distance. Null stands for
  /// the middle of the paper, and for a bar and a swatch no place at all; a
  /// point's own is the one its line goes to.
  final String? about;

  /// Which way it lies, and what turns that on ([follows]) — half a step of
  /// so many corners back where it is [between] them.
  final double way;
  final String? follows;
  final String? between;

  /// How far it stands before its own [value]: [rest] pixels and what the
  /// lengths [past] come to.
  final List<String> past;
  final double rest;

  /// How far one of its value is: [per] of [of].
  final double per;
  final EffectScale of;

  final EffectOutline outline;

  /// When the value it carries is read at all — always, where null. A value
  /// that is not is on no mark: carried, it would change nothing.
  final EffectReadWhen? when;

  /// The values it carries, the angle before the length.
  List<String> get carries => [?turn, ?value];

  /// The values whose own marks or points it stands by.
  List<String> get standsBy => [?about, ?follows, ?between, ...past];
}
