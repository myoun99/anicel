import 'effect_parameter_spec.dart';

/// HOW AN EFFECT'S VALUES LIE ON ITS ROWS: which stand together under a
/// name of their own, how each is taken hold of, and when one is read at
/// all — what the values are is their specs' to say ([EffectParameterSpec]).
///
/// 🗣️the-fx-system-grows-with-its-users-Q2 (유저 2026-12-29): 「손잡이는
/// 최대한 다양하게하고 sdk에서 플러그인만드는쪽에서 직접 고를수있게」 — the
/// app's effects and a plugin's say it in the one form, as they do their
/// marks on the picture (`EffectHandle`), and one place reads both.
class EffectLayout {
  const EffectLayout({
    this.parts = const [],
    this.looks = const {},
    this.reads = const {},
  });

  /// Every value on a row of its own, looking as its unit does, read always.
  static const EffectLayout plain = EffectLayout();

  /// The values that stand together, in no order of their own: a part
  /// stands where the first of its values does.
  final List<EffectPart> parts;

  /// How a value is taken hold of, where not as its unit is.
  final Map<String, EffectLook> looks;

  /// The values that are read only while another says so.
  final Map<String, EffectReadWhen> reads;

  /// The part value [id] stands in — none for one that stands by itself.
  EffectPart? partOf(String id) {
    for (final part in parts) {
      if (part.holds.contains(id)) {
        return part;
      }
    }
    return null;
  }

  /// The part whose own row is [lane] ([EffectPart.lane]).
  EffectPart? partAt(String lane) {
    for (final part in parts) {
      if (part.lane == lane) {
        return part;
      }
    }
    return null;
  }

  /// Whether value [id] is read at all, where [number] says what each menu
  /// and checkbox stands on: one that is not changes nothing, however it is
  /// set.
  bool readsNow(String id, double Function(String id) number) =>
      switch (reads[id]) {
        null => true,
        (:final id, :final words) => words.contains(number(id).round()),
      };
}

/// When a value is read at all: while the menu or the checkbox [id] says one
/// of [words] — a checkbox's are 0 and 1. A circle's second radius is one
/// only while the circle has two.
typedef EffectReadWhen = ({String id, List<int> words});

/// Values of one effect that stand together on its rows, under [label] — a
/// row that folds, as the effect's own does over all of them.
class EffectPart {
  const EffectPart(
    this.id, {
    required this.label,
    required this.holds,
    this.called = const {},
    this.ownWords = false,
  });

  /// What its row's name is keyed by (`effectPart.<id>`).
  final String id;

  /// The English name — or its maker's own, which no table translates
  /// ([EffectChoice.ownWords]).
  final String label;
  final bool ownWords;

  /// The values that stand in it.
  final List<String> holds;

  /// What the ones whose own names say its name over are called on their
  /// rows, which stand right under it.
  final Map<String, EffectPartWord> called;

  /// Its row among the effect's lanes. ⛔No value's id, the app's or a
  /// plugin's, can hold the mark it opens with (`FxPluginDescription`).
  String get lane => '$_mark$id';

  static const String _mark = '@';

  /// Whether [lane] is the row of a part, whichever effect's.
  static bool isRowOf(String lane) => lane.startsWith(_mark);
}

/// A value's name without the name of the part it stands in
/// ([EffectPart.called]).
///
/// 🗣️F-774 (유저 2027-01-01): 「흐림맵이라는 접는 항목이 있는데, 이런것도
/// 펼치면」, drawn to the user with 「레이어 · 초점」 under it. Its rows stood
/// in behind a third line, and every one of them read 「흐림 …」.
///
/// ⛔The row's word and no more: wherever a value stands without its header
/// — a tooltip, an undo, an expression, a graph — it goes by its own name.
/// ⛔Words of their own, never a name cut short: a language puts the part's
/// name last (`Calque de la carte de flou`), or ties it on with a particle.
enum EffectPartWord {
  layer('Layer'),
  channel('Channel'),
  focalDistance('Focal Distance'),
  invert('Invert'),
  gain('Gain'),
  threshold('Threshold'),
  saturation('Saturation'),
  preserveColor('Preserve Color'),
  hue('Hue'),
  lightness('Lightness'),
  exposure('Exposure'),
  offset('Offset'),
  gammaCorrection('Gamma Correction'),
  cyan('Cyan'),
  magenta('Magenta'),
  yellow('Yellow'),
  black('Black'),
  outerEdge('Outer Edge'),
  innerEdge('Inner Edge');

  const EffectPartWord(this.label);

  final String label;
}

/// What a number or an angle is taken hold of by on its row.
enum EffectLook {
  /// A bar between its least and its most.
  slider,

  /// Its number alone, in a box.
  value,

  /// A dial that turns, its turns and degrees beside it.
  dial;

  /// Whether a value of [unit] can be taken hold of so.
  bool suits(EffectParameterUnit unit) => switch (this) {
    slider || value =>
      unit == EffectParameterUnit.number ||
          unit == EffectParameterUnit.pixels ||
          unit == EffectParameterUnit.degrees,
    dial => unit == EffectParameterUnit.degrees,
  };
}
