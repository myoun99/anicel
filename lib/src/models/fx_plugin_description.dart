import 'dart:convert';

import '../core/frozen_collections.dart';
import 'effect_handle.dart';
import 'effect_layout.dart';
import 'effect_parameter_spec.dart';
import 'fx_plugin_handles.dart';
import 'fx_plugin_layout.dart';

/// What an fx plugin says of itself — its description (the fx SDK's README,
/// github.com/myoun99/anicel-fx-sdk),
/// read STRICTLY: a description that is not whole is no plugin, because
/// what it declares is a lane, a key and a value of the project for good.
///
/// Its parameters ARE the app's own ([EffectParameterSpec]): 🗣️I-132-Q29
/// (유저 2026-10-29) — the kinds the app's effects have, keyed, graphed and
/// linked the same way — so the lanes, the keys and the values answer a
/// plugin's from the code they answer the app's from.
///
/// ⛔Nothing a description leaves out is made up here: a number or an angle
/// without its range, a menu without its words is refused, not given one.
final class FxPluginDescription {
  FxPluginDescription({
    required this.id,
    required this.name,
    required this.vendor,
    required this.version,
    required this.can,
    required this.parameters,
    this.shows = const {},
    this.groups = const [],
  });

  /// The spec version this app's host speaks: 2, a plugin a GPU kernel in
  /// WGSL (an-endless-plugin-stalls-the-app-Q4). ↩️1 was a WebAssembly
  /// module or a native build, which no host here reads any more.
  static const int specVersion = 2;

  /// The most a number or an angle the plugin reads may be: each crosses as
  /// a 32-bit float (`anicel_float`), and as near as Q.16 comes to it
  /// (`anicel_value`, ±32768).
  ///
  /// ↩️Below 2^15 till 1.0.2, a plugin reading integers alone
  /// (an-endless-plugin-stalls-the-app-Q15, 유저 2026-11-10).
  static const double _widest = 3.4028234663852886e38;

  /// Reverse-DNS, the plugin's for every version — what a project names it
  /// by.
  final String id;
  final String name;
  final String vendor;
  final String version;

  /// What the plugin can do (spec 2: `gpu`) — the list a later host offers
  /// more by, so an older plugin still runs.
  final List<String> can;

  /// Its parameters, in its order — the order of its values in a frame.
  final List<EffectParameterSpec> parameters;

  /// What each value says of how it is shown ([_shownBy]), by its id and as
  /// the description words it: kept word for word, so a project saved here
  /// keeps what only a later Anicel reads of it.
  final Map<String, Map<String, dynamic>> shows;

  /// The names its values stand together under, as the description words
  /// them ([shows]): each value says which it is of.
  final List<Map<String, dynamic>> groups;

  /// The marks its values are touched by on the picture.
  late final List<EffectHandle> handles = frozenList(
    fxPluginHandlesOf(parameters, shows),
  );

  /// How its values lie on their rows.
  late final EffectLayout layout = fxPluginLayoutOf(parameters, shows, groups);

  /// What the description says of how its values are shown that this app
  /// does not read, each as its maker finds it: `radius.handle`. A plugin is
  /// one without them, so nothing but this says that they are not there.
  late final List<String> unreadWords = frozenList([
    for (final MapEntry(key: id, value: said) in shows.entries)
      for (final word in said.keys)
        if (!_reads(word, id)) '$id.$word',
  ]);

  bool _reads(String word, String id) => switch (word) {
    'handle' => handles.any((handle) => handle.carries.contains(id)),
    'group' => layout.partOf(id) != null,
    'look' => layout.looks.containsKey(id),
    _ => layout.reads.containsKey(id),
  };

  /// The Anicel the description [json] says its plugin needs — the SDK's
  /// `anicel-fx pack` writes it, by what the plugin uses — or null where it
  /// says none, as a file packed before the command wrote one.
  ///
  /// Asked before the rest is read: a later Anicel's description may hold
  /// what this one knows no word for, and is then no whole one here. ⛔Not
  /// one of [toJson]'s: a project and the library keep a plugin this device
  /// has read.
  static String? anicelNeeded(Object? json) => switch (json) {
    {'anicel': final Object? version} => '$version',
    _ => null,
  };

  /// What the description [json] calls its plugin, whole or not: its name,
  /// or its id — null where it says neither. What an effect of a plugin
  /// this build cannot read goes by ([LayerEffect.unread]).
  static String? nameIn(Object? json) => switch (json) {
    {'name': final String name} when name.isNotEmpty => name,
    {'id': final String id} when id.isNotEmpty => id,
    _ => null,
  };

  /// [json] read as a description — null where it is not a whole one of
  /// [specVersion] that this app can run.
  static FxPluginDescription? fromJson(Object? json) {
    if (json case {
      'spec': specVersion,
      'id': final String id,
      'name': final String name,
      'vendor': final String vendor,
      'version': final String version,
      'can': final List<dynamic> can,
      'params': final List<dynamic> params,
    } when _isName(id)) {
      final canDo = can.whereType<String>().toList();
      if (canDo.length != can.length || !canDo.contains('gpu')) {
        return null;
      }
      final parameters = <EffectParameterSpec>[];
      final shows = <String, Map<String, dynamic>>{};
      for (final param in params) {
        final spec = _parameterOf(param);
        if (spec == null || parameters.any((seen) => seen.id == spec.id)) {
          return null;
        }
        parameters.add(spec);
        final words = param as Map<Object?, Object?>;
        final said = {for (final word in _shownBy) word: ?words[word]};
        if (said.isNotEmpty) {
          shows[spec.id] = said;
        }
      }
      return FxPluginDescription(
        id: id,
        name: name,
        vendor: vendor,
        version: version,
        can: frozenList(canDo),
        parameters: frozenList(parameters),
        shows: frozenMap(shows),
        groups: frozenList(_groupsOf(json['groups'])),
      );
    }
    return null;
  }

  /// The description as the plugin gave it — what a project keeps of a
  /// plugin, so a machine without it still shows its lanes, values and
  /// keys (🗣️I-132-Q28 「fx 줄은 남기고, 걸리지 않은 채
  /// 「플러그인 없음」으로 둔다」).
  Map<String, Object?> toJson() => {
    'spec': specVersion,
    'id': id,
    'name': name,
    'vendor': vendor,
    'version': version,
    'can': can,
    if (groups.isNotEmpty) 'groups': groups,
    'params': [
      for (final spec in parameters) {..._jsonOf(spec), ...?shows[spec.id]},
    ],
  };

  /// The description as one text — what tells two apart: an effect keeps
  /// its plugin's ([LayerEffect.plugin]), so a project read back must hold
  /// the effect it saved, and the composite's caches compare it.
  late final String _said = jsonEncode(toJson());

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FxPluginDescription && other._said == _said;

  @override
  int get hashCode => _said.hashCode;

  /// An id, a parameter's or a plugin's: letters, digits and `_ . -` —
  /// nothing a lane's address (`fx:<id>:<parameter>`) or a file name
  /// would read otherwise.
  static bool _isName(String name) =>
      RegExp(r'^[A-Za-z0-9_.\-]+$').hasMatch(name);

  /// The words beside a value that say how it is shown, and nothing of what
  /// it is: a description without them is as whole.
  static const List<String> _shownBy = ['handle', 'group', 'look', 'when'];

  /// The groups [json] names, each by an id a lane's address can hold.
  static Iterable<Map<String, dynamic>> _groupsOf(Object? json) => [
    if (json is List<dynamic>)
      for (final group in json.whereType<Map<String, dynamic>>())
        if (group['id'] case final String id when _isName(id)) group,
  ];

  static EffectParameterSpec? _parameterOf(Object? json) {
    if (json case final Map<Object?, Object?> fields && {
      'id': final String id,
      'kind': final String kind,
      'label': final String label,
    } when _isName(id)) {
      return _specOfKind(kind, id, label, fields);
    }
    return null;
  }

  /// The spec a parameter of [kind] describes with the rest of its
  /// [fields] — null where the fields its kind needs are not there, or not
  /// in range.
  static EffectParameterSpec? _specOfKind(
    String kind,
    String id,
    String label,
    Map<Object?, Object?> fields,
  ) => switch ((kind, fields)) {
    ('number' || 'angle', {
      'default': final num initial,
      'min': final num low,
      'max': final num high,
    })
        when low <= initial &&
            initial <= high &&
            -_widest <= low &&
            high <= _widest =>
      EffectParameterSpec(
        id: id,
        label: label,
        ownWords: true,
        defaultValue: initial.toDouble(),
        minimum: low.toDouble(),
        maximum: high.toDouble(),
        unit: switch ((kind, fields['unit'])) {
          ('angle', _) => EffectParameterUnit.degrees,
          (_, 'px') => EffectParameterUnit.pixels,
          _ => EffectParameterUnit.number,
        },
      ),
    ('color', {'default': [
      final num r,
      final num g,
      final num b,
      final num a,
    ]}) when [r, g, b, a].every((c) => 0 <= c && c <= 1) =>
      EffectParameterSpec.color(
        id: id,
        label: label,
        ownWords: true,
        defaultValue: _argbOf(r, g, b, a),
      ),
    ('point', _) => EffectParameterSpec.point(
      id: id,
      label: label,
      ownWords: true,
    ),
    ('checkbox', {'default': final bool on}) => EffectParameterSpec.flag(
      id: id,
      label: label,
      on: on,
      ownWords: true,
    ),
    ('menu', {
      'choices': final List<dynamic> words,
      'default': final int initial,
    }) =>
      _menuOf(id, label, words, initial),
    ('layer', _) => EffectParameterSpec.layer(
      id: id,
      label: label,
      ownWords: true,
    ),
    _ => null,
  };

  static EffectParameterSpec? _menuOf(
    String id,
    String label,
    List<dynamic> words,
    int initial,
  ) {
    final choices = <EffectChoice>[];
    for (final word in words) {
      if (word case {
        'id': final String choice,
        'label': final String said,
      } when _isName(choice)) {
        choices.add(EffectChoice(id: choice, label: said, ownWords: true));
      } else {
        return null;
      }
    }
    if (initial < 0 || initial >= choices.length) {
      return null;
    }
    return EffectParameterSpec.choice(
      id: id,
      label: label,
      ownWords: true,
      choices: frozenList(choices),
      defaultValue: initial,
    );
  }

  static int _argbOf(num r, num g, num b, num a) {
    int byte(num channel) => (channel * 255).round();
    return byte(a) << 24 | byte(r) << 16 | byte(g) << 8 | byte(b);
  }

  static Map<String, Object?> _jsonOf(EffectParameterSpec spec) {
    final head = {'id': spec.id, 'label': spec.label};
    return switch (spec.unit) {
      EffectParameterUnit.number ||
      EffectParameterUnit.pixels ||
      EffectParameterUnit.hertz ||
      EffectParameterUnit.decibels ||
      EffectParameterUnit.milliseconds ||
      EffectParameterUnit.ratio => {
        ...head,
        'kind': 'number',
        'default': spec.defaultValue,
        'min': spec.minimum,
        'max': spec.maximum,
        if (spec.unit == EffectParameterUnit.pixels) 'unit': 'px',
      },
      EffectParameterUnit.degrees => {
        ...head,
        'kind': 'angle',
        'default': spec.defaultValue,
        'min': spec.minimum,
        'max': spec.maximum,
      },
      EffectParameterUnit.color => {
        ...head,
        'kind': 'color',
        'default': channelsOf(spec.defaultValue.toInt()),
      },
      EffectParameterUnit.point => {...head, 'kind': 'point'},
      EffectParameterUnit.flag => {
        ...head,
        'kind': 'checkbox',
        'default': effectFlagIsOn(spec.defaultValue),
      },
      EffectParameterUnit.choice => {
        ...head,
        'kind': 'menu',
        'choices': [
          for (final choice in spec.choices)
            {'id': choice.id, 'label': choice.label},
        ],
        'default': spec.defaultValue.toInt(),
      },
      EffectParameterUnit.layer => {...head, 'kind': 'layer'},
      EffectParameterUnit.path ||
      EffectParameterUnit.curve ||
      EffectParameterUnit.strip ||
      EffectParameterUnit.mesh ||
      EffectParameterUnit.command =>
        throw ArgumentError.value(spec.unit, spec.id, 'no plugin declares one'),
    };
  }

  /// [argb] as the spec says a colour: r, g, b, a from 0 to 1 — a
  /// description's default, and a frame's value, which the engine hands a
  /// plugin as 16 bits a channel (`anicel_value`, kernels/plugin/abi.rs).
  static List<double> channelsOf(int argb) => [
    for (final shift in const [16, 8, 0, 24]) ((argb >> shift) & 0xFF) / 255,
  ];
}
