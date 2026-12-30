import 'effect_handle.dart';
import 'effect_parameter_spec.dart';

/// THE MARKS A PLUGIN'S DESCRIPTION SAYS its values are touched by on the
/// picture: `handle` beside a value, by a mark's word ([EffectMark.name]) or
/// by an object that says more of where it stands — the app's own effects'
/// very form ([EffectHandle]).
///
/// 🗣️the-fx-system-grows-with-its-users (유저 2026-12-29): 「손잡이는 최대한
/// 다양하게하고 sdk에서 플러그인만드는쪽에서 직접 고를수있게」.
///
/// ```json
/// {"id": "radius", "kind": "number", …, "handle": "size"}
/// {"id": "soft", "kind": "number", …,
///  "handle": {"mark": "ring", "about": "center", "past": ["radius"]}}
/// ```
///
/// A word alone stands where most such marks do: about the plugin's first
/// point; a second size down where the first is to the right; a ring past
/// every size; an angle and a number that both say `arm` on one disc. ⛔A
/// point needs no word: its cross is how every point is placed.
///
/// ⛔A handle this app cannot read is no mark, and never no plugin: what it
/// says is of the picture's edges, not of the project — its value is still
/// keyed on its row. The window that installs the plugin says which
/// (`FxPluginDescription.unreadWords`).
List<EffectHandle> fxPluginHandlesOf(
  List<EffectParameterSpec> parameters,
  Map<String, Map<String, dynamic>> says,
) {
  final said = {
    for (final spec in parameters)
      spec: ?_wordsOf(spec, says[spec.id]),
  };
  final read = said.entries
      .map((entry) => _handleOf(entry.key, entry.value, said))
      .nonNulls
      .where((handle) => _isOfItsValues(handle, parameters))
      .toList();
  return [
    for (final handle in read)
      if (!_standsByItself(handle, read)) handle,
  ];
}

typedef _Said = Map<EffectParameterSpec, Map<String, dynamic>>;

/// What value [spec] [says] of its handle.
Map<String, dynamic>? _wordsOf(
  EffectParameterSpec spec,
  Map<String, dynamic>? says,
) {
  final words = switch (says?['handle']) {
    final String mark => {'mark': mark},
    final Map<String, dynamic> more => more,
    _ => null,
  };
  return spec.unit == EffectParameterUnit.point
      ? {...?words, 'mark': EffectMark.point.name}
      : words;
}

EffectHandle? _handleOf(
  EffectParameterSpec spec,
  Map<String, dynamic> words,
  _Said said,
) {
  final mark = _markOf(words);
  if (mark == null || !mark.carries(spec.unit) || !_isWorded(words)) {
    return null;
  }
  final isArm = mark == EffectMark.arm;
  final turns = isArm && spec.unit == EffectParameterUnit.degrees;
  final alike = _sayingAlike(said, mark, turns: isArm ? turns : null);
  final other = isArm
      ? _sayingAlike(said, mark, turns: !turns).firstOrNull?.id
      : null;
  if (turns && other != null && !words.containsKey('about')) {
    // The number that says the same arm carries it.
    return null;
  }
  final stands = _standOf(mark, second: alike.indexOf(spec).isOdd);
  return EffectHandle(
    mark,
    value: turns ? null : spec.id,
    turn: turns ? spec.id : _nameIn(words, 'turn') ?? other,
    about: _nameIn(words, 'about') ?? _firstPointOf(mark, said),
    way: _numberIn(words, 'way') ?? stands.way,
    follows: _nameIn(words, 'follows'),
    between: _nameIn(words, 'between'),
    past: switch (words['past']) {
      final List<dynamic> names => [...names.whereType<String>()],
      _ when mark == EffectMark.ring || mark == EffectMark.corner => [
        for (final size in _sayingAlike(said, EffectMark.size)) size.id,
      ],
      _ => const [],
    },
    rest: _numberIn(words, 'rest') ?? (turns ? _armAlone : 0),
    per: switch (_numberIn(words, 'per')) {
      null || 0 => 1,
      final per => per,
    },
    of: EffectScale.values.asNameMap()[words['of']] ?? EffectScale.pixel,
    outline:
        EffectOutline.values.asNameMap()[words['outline']] ?? stands.outline,
  );
}

/// How long the line of an arm that carries an angle alone is.
const double _armAlone = 80;

/// Which way a mark a word alone names lies, and what is drawn beside it.
({double way, EffectOutline outline}) _standOf(
  EffectMark mark, {
  required bool second,
}) => switch (mark) {
  EffectMark.size => (way: second ? 180 : 90, outline: EffectOutline.ellipse),
  EffectMark.ring => (way: second ? 45 : 225, outline: EffectOutline.ellipse),
  EffectMark.arm || EffectMark.lift => (way: 0, outline: EffectOutline.line),
  EffectMark.corner => (way: 0, outline: EffectOutline.star),
  EffectMark.point => (way: 0, outline: EffectOutline.none),
  EffectMark.bar ||
  EffectMark.swatch ||
  EffectMark.pick => (way: 180, outline: EffectOutline.none),
};

/// Whether what [words] says its mark is a part of, and is drawn with, are
/// words of the app's.
bool _isWorded(Map<String, dynamic> words) =>
    _isOneOf(EffectScale.values, words['of']) &&
    _isOneOf(EffectOutline.values, words['outline']);

bool _isOneOf(List<Enum> values, Object? word) =>
    word == null || values.asNameMap().containsKey(word);

EffectMark? _markOf(Map<String, dynamic> words) =>
    EffectMark.values.asNameMap()[words['mark']];

String? _nameIn(Map<String, dynamic> words, String key) => switch (words[key]) {
  final String name => name,
  _ => null,
};

double? _numberIn(Map<String, dynamic> words, String key) =>
    switch (words[key]) {
      final num number when number.isFinite => number.toDouble(),
      _ => null,
    };

/// The values that say [mark], in the description's order — of angles alone,
/// or of the rest, where [turns] says which.
List<EffectParameterSpec> _sayingAlike(
  _Said said,
  EffectMark mark, {
  bool? turns,
}) => [
  for (final MapEntry(key: spec, value: words) in said.entries)
    if (_markOf(words) == mark &&
        (turns == null || turns == (spec.unit == EffectParameterUnit.degrees)))
      spec,
];

/// The point a mark of a word alone is about — none for a point's own cross,
/// and none for a bar and a colour to take, which stand under the picture.
String? _firstPointOf(EffectMark mark, _Said said) => switch (mark) {
  EffectMark.point || EffectMark.bar || EffectMark.pick => null,
  _ => _sayingAlike(said, EffectMark.point).firstOrNull?.id,
};

/// Whether every value [handle] names is one of [specs], of the kind it
/// needs there.
bool _isOfItsValues(EffectHandle handle, List<EffectParameterSpec> specs) {
  final units = {for (final spec in specs) spec.id: spec.unit};
  return handle.standsBy.every(units.containsKey) &&
      [?handle.turn, ?handle.follows].every(
        (id) => units[id] == EffectParameterUnit.degrees,
      );
}

/// Whether what [handle] stands by leads back to it — two marks that each
/// stand about the other stand nowhere.
bool _standsByItself(EffectHandle handle, List<EffectHandle> all) {
  final seen = <EffectHandle>{};
  final asked = [handle];
  while (asked.isNotEmpty) {
    final names = asked.removeLast().standsBy;
    for (final other in all) {
      if (other.mark.reaches && other.carries.any(names.contains)) {
        if (identical(other, handle)) {
          return true;
        }
        if (seen.add(other)) {
          asked.add(other);
        }
      }
    }
  }
  return false;
}
