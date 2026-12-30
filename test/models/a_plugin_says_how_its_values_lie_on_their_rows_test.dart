import 'package:anicel/src/models/effect_layout.dart';
import 'package:anicel/src/models/fx_plugin_description.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️the-fx-system-grows-with-its-users-Q2 (유저 2026-12-29): 「손잡이는
/// 최대한 다양하게하고 sdk에서 플러그인만드는쪽에서 직접 고를수있게」 — a
/// plugin's description says what stands together, what a value is taken
/// hold of by and when it is read, in the form the app's effects do.
void main() {
  Map<String, Object?> number(String id, [Map<String, Object?> more = const {}])
      => {
        'id': id,
        'kind': 'number',
        'label': id,
        'default': 10,
        'min': 0,
        'max': 200,
        ...more,
      };

  Map<String, Object?> angle(String id, [Map<String, Object?> more = const {}])
      => {...number(id, more), 'kind': 'angle'};

  final mode = {
    'id': 'mode',
    'kind': 'menu',
    'label': 'Mode',
    'choices': [
      for (final word in ['one', 'two', 'three']) {'id': word, 'label': word},
    ],
    'default': 0,
  };

  Map<String, Object?> said(
    List<Map<String, Object?>> params, {
    Object? groups,
  }) => {
    'spec': FxPluginDescription.specVersion,
    'id': 'com.example.halo',
    'name': 'Halo',
    'vendor': 'Example',
    'version': '1.0',
    'can': ['gpu'],
    'groups': ?groups,
    'params': params,
  };

  FxPluginDescription plugin(
    List<Map<String, Object?>> params, {
    Object? groups,
  }) => FxPluginDescription.fromJson(said(params, groups: groups))!;

  test('its values stand together under the names it gives', () {
    final layout = plugin(
      [
        number('radius', {'group': 'shape'}),
        number('strength', {'group': 'light'}),
        number('alone'),
        angle('turn', {'group': 'shape'}),
      ],
      groups: [
        {'id': 'light', 'label': 'Light'},
        {'id': 'shape', 'label': 'Shape'},
      ],
    ).layout;
    expect([for (final part in layout.parts) (part.label, part.holds.join('+'))], [
      ('Light', 'strength'),
      ('Shape', 'radius+turn'),
    ]);
    expect(layout.partOf('turn')?.id, 'shape');
    expect(layout.partOf('alone'), isNull);
    expect(layout.parts.every((part) => part.ownWords), isTrue);
    expect(layout.partAt(layout.parts.first.lane)?.id, 'light');
  });

  test('a value is taken hold of by what it says, where that suits it', () {
    final layout = plugin([
      number('bar', {'look': 'slider'}),
      number('box', {'look': 'value'}),
      angle('straight', {'look': 'slider'}),
      number('noAngle', {'look': 'dial'}),
      angle('later', {'look': 'knob'}),
    ]).layout;
    expect(layout.looks, {
      'bar': EffectLook.slider,
      'box': EffectLook.value,
      'straight': EffectLook.slider,
    });
  });

  test('a value is read while the menu it names says one of its words', () {
    final layout = plugin([
      mode,
      number('soft', {
        'when': {
          'id': 'mode',
          'is': [1, 2],
        },
      }),
      number('always'),
    ]).layout;
    bool readsAt(String id, int word) =>
        layout.readsNow(id, (asked) => asked == 'mode' ? word.toDouble() : 9);
    expect([for (final word in [0, 1, 2]) readsAt('soft', word)], [
      false,
      true,
      true,
    ]);
    expect(readsAt('always', 0), isTrue);
  });

  test('🚨a word that cannot be read is as one not said, and never no '
      'plugin', () {
    for (final (why, params, groups)
        in <(String, List<Map<String, Object?>>, Object?)>[
          ('a group it does not name', [number('a', {'group': 'light'})], null),
          ('groups that are no list', [number('a')], 3),
          (
            'a group a lane could not hold',
            [number('a', {'group': 'li:ght'})],
            [
              {'id': 'li:ght', 'label': 'Light'},
            ],
          ),
          (
            'read by a number',
            [
              number('b'),
              number('a', {
                'when': {
                  'id': 'b',
                  'is': [1],
                },
              }),
            ],
            null,
          ),
          (
            'read by itself',
            [
              {
                ...mode,
                'when': {
                  'id': 'mode',
                  'is': [1],
                },
              },
            ],
            null,
          ),
          ('read by nothing', [number('a', {'when': 'mode'})], null),
        ]) {
      final read = plugin(params, groups: groups);
      expect(read.parameters, hasLength(params.length), reason: why);
      expect(read.layout.partOf('a'), isNull, reason: why);
      expect(read.layout.reads, isEmpty, reason: why);
    }
  });

  test('🚨what it says that is not read is told, by the value and the '
      'word', () {
    final some = plugin(
      [
        mode,
        number('soft', {
          'group': 'light',
          'look': 'dial',
          'when': {
            'id': 'mode',
            'is': [1],
          },
          'handle': 'size',
        }),
        angle('turn', {
          'group': 'none',
          'look': 'dial',
          'when': {
            'id': 'soft',
            'is': [1],
          },
          'handle': 'knob',
        }),
        number('far', {
          'handle': {'mark': 'size', 'of': 'acros'},
        }),
        number('wide', {
          'handle': {'mark': 'size', 'outline': 'oval'},
        }),
        number('tall', {
          'handle': {'mark': 'size', 'of': 'down', 'outline': 'box'},
        }),
        number('plain'),
      ],
      groups: [
        {'id': 'light', 'label': 'Light'},
      ],
    );
    expect(some.unreadWords, [
      'soft.look',
      'turn.handle',
      'turn.group',
      'turn.when',
      'far.handle',
      'wide.handle',
    ]);
    expect(plugin([mode, number('a')]).unreadWords, isEmpty);
  });

  test('a project keeps what it said, word for word', () {
    final whole = plugin(
      [
        mode,
        number('soft', {
          'group': 'light',
          'look': 'later',
          'when': {
            'id': 'mode',
            'is': [1],
          },
        }),
      ],
      groups: [
        {'id': 'light', 'label': 'Light', 'later': 'word'},
      ],
    );
    final kept = whole.toJson();
    expect(FxPluginDescription.fromJson(kept), whole);
    expect(kept['groups'], [
      {'id': 'light', 'label': 'Light', 'later': 'word'},
    ]);
    expect(
      (kept['params']! as List)[1],
      allOf(containsPair('group', 'light'), containsPair('look', 'later')),
    );
    // One that says none is written as it always was.
    expect(plugin([number('a')]).toJson(), isNot(contains('groups')));
  });
}
