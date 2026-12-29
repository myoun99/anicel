import 'package:anicel/src/models/canvas_point.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/effect_handle.dart';
import 'package:anicel/src/models/fx_plugin_description.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/services/effect_handle_places.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️the-fx-system-grows-with-its-users (유저 2026-12-29): 「손잡이는 최대한
/// 다양하게하고 sdk에서 플러그인만드는쪽에서 직접 고를수있게」 — a plugin's
/// description says its marks in the form the app's effects say theirs.
void main() {
  Map<String, Object?> number(
    String id, {
    num at = 10,
    num most = 200,
    Object? handle,
    Object? when,
    String? unit,
  }) => {
    'id': id,
    'kind': 'number',
    'label': id,
    'default': at,
    'min': 0,
    'max': most,
    'unit': ?unit,
    'handle': ?handle,
    'when': ?when,
  };

  Map<String, Object?> angle(String id, {Object? handle}) => {
    'id': id,
    'kind': 'angle',
    'label': id,
    'default': 90,
    'min': 0,
    'max': 360,
    'handle': ?handle,
  };

  Map<String, Object?> point(String id, {Object? handle = 'point'}) => {
    'id': id,
    'kind': 'point',
    'label': id,
    'handle': ?handle,
  };

  Map<String, Object?> color(String id, String handle) => {
    'id': id,
    'kind': 'color',
    'label': id,
    'default': [1, 0.8, 0.4, 1],
    'handle': handle,
  };

  FxPluginDescription plugin(List<Map<String, Object?>> params) =>
      FxPluginDescription.fromJson({
        'spec': FxPluginDescription.specVersion,
        'id': 'com.example.halo',
        'name': 'Halo',
        'vendor': 'Example',
        'version': '1.0',
        'can': ['gpu'],
        'params': params,
      })!;

  /// Each mark of [of], what it carries, and where it stands: about what,
  /// which way.
  List<String> saidOf(FxPluginDescription of) => [
    for (final h in of.handles)
      '${h.mark.name} ${h.carries.join('+')}'
          ' about ${h.about} ${h.way.round()} past ${h.past.join('+')}',
  ];

  test('a word alone stands where most such marks do', () {
    final halo = plugin([
      point('center'),
      number('radius', handle: 'size'),
      number('tall', handle: 'size'),
      number('soft', handle: 'ring'),
      number('width', handle: 'lift'),
      angle('turn', handle: 'arm'),
      number('far', handle: 'arm'),
      number('rays', handle: 'corner'),
      number('strength', handle: 'bar'),
      color('tint', 'swatch'),
      color('key', 'pick'),
    ]);
    expect(saidOf(halo), [
      'point center about null 0 past ',
      'size radius about center 90 past ',
      'size tall about center 180 past ',
      'ring soft about center 225 past radius+tall',
      'lift width about center 0 past ',
      // The angle and the number, on one disc.
      'arm turn+far about center 0 past ',
      'corner rays about center 0 past radius+tall',
      'bar strength about null 180 past ',
      'swatch tint about center 180 past ',
      'pick key about null 180 past ',
    ]);
  });

  test('an object says the rest of where it stands', () {
    final halo = plugin([
      point('from', handle: null),
      angle('turn'),
      number(
        'far',
        handle: {
          'mark': 'arm',
          'turn': 'turn',
          'about': 'from',
          'per': 2,
          'rest': 5,
        },
      ),
      number('mode', at: 1, most: 3),
      number(
        'soft',
        handle: {'mark': 'ring', 'about': 'far', 'way': 0, 'follows': 'turn'},
        when: {
          'id': 'mode',
          'is': [1, 2],
        },
      ),
    ]);
    final [from, far, soft] = halo.handles;
    expect((from.mark, from.value), (EffectMark.point, 'from'));
    expect(far.carries, ['turn', 'far']);
    expect((far.about, far.per, far.rest), ('from', 2.0, 5.0));
    expect((soft.about, soft.follows), ('far', 'turn'));
    expect(soft.when?.words, [1, 2]);

    // Right by the turn of 90, 2 × 10 + 5 far; the ring 10 past that.
    final places = EffectHandlePlaces(
      halo.handles,
      number: (id) => const {'turn': 90.0, 'far': 10.0, 'soft': 10.0}[id] ?? 1,
      point: (id) => id == 'from' ? CanvasPoint(x: 100, y: 50) : null,
      paper: const CanvasSize(width: 400, height: 300),
    );
    final [_, end, edge] = [for (final place in places.shown()) place.at!];
    expect([end.x, end.y], [closeTo(125, 1e-9), closeTo(50, 1e-9)]);
    expect([edge.x, edge.y], [closeTo(135, 1e-9), closeTo(50, 1e-9)]);
  });

  test('🚨a handle that cannot be read is no mark, and never no plugin', () {
    for (final (why, handle) in <(String, Object)>[
      ('a word of no mark', 'halo'),
      ('a mark for another kind of value', 'swatch'),
      ('about a value it has not', {'mark': 'size', 'about': 'nowhere'}),
      ('turned by what is no angle', {'mark': 'size', 'follows': 'other'}),
      ('about itself', {'mark': 'size', 'about': 'radius'}),
      ('no word at all', 3),
    ]) {
      final read = plugin([number('other'), number('radius', handle: handle)]);
      expect(read.handles, isEmpty, reason: why);
      expect(read.parameters, hasLength(2), reason: why);
    }
    expect(
      saidOf(plugin([point('center', handle: 'halo')])),
      ['point center about null 0 past '],
      reason: 'a point is placed by its cross whatever it says',
    );
    // Two that each stand about the other.
    expect(
      plugin([
        number('a', handle: {'mark': 'size', 'about': 'b'}),
        number('b', handle: {'mark': 'size', 'about': 'a'}),
      ]).handles,
      isEmpty,
    );
  });

  test('a project keeps what it said, word for word', () {
    final said = plugin([
      point('center'),
      number(
        'radius',
        unit: 'px',
        handle: {'mark': 'size', 'later': 'word'},
        when: {
          'id': 'center',
          'is': [1],
        },
      ),
    ]);
    expect(FxPluginDescription.fromJson(said.toJson()), said);
    expect((said.toJson()['params']! as List)[1], containsPair('handle', {
      'mark': 'size',
      'later': 'word',
    }));
    expect(said.parameters[1].unit, EffectParameterUnit.pixels);
  });

  test('🚨a description that says none has its points\' crosses alone, and '
      'reads as it did', () {
    final plain = plugin([point('center', handle: null), number('radius')]);
    expect(saidOf(plain), ['point center about null 0 past ']);
    expect(plain.toJson()['params'], [
      {'id': 'center', 'label': 'center', 'kind': 'point'},
      {
        'id': 'radius',
        'label': 'radius',
        'kind': 'number',
        'default': 10,
        'min': 0,
        'max': 200,
      },
    ]);
  });

  test('every mark has a word a plugin may write', () {
    // The nine of the mock-up, in the SDK's words: once out, for good.
    expect([for (final mark in EffectMark.values) mark.name], [
      'point',
      'size',
      'arm',
      'ring',
      'lift',
      'corner',
      'bar',
      'swatch',
      'pick',
    ]);
  });
}
