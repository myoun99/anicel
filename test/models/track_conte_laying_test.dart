import 'dart:math' show Random;

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/attached_mode.dart';
import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_color.dart';
import 'package:anicel/src/models/layer_effect.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_link_registry.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/project_timeline.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_id.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_conte.dart';
import 'package:anicel/src/models/track_conte_laying.dart';
import 'package:anicel/src/models/track_id.dart';

import '../helpers/a_row_of_a_kind_unread.dart';
import '../helpers/attached_run.dart';

/// 🗣️F-343 (유저 2026-10-14): 「콘티행을 확실하게 글로벌행으로 해버리는거.
/// 즉 어느정도 컷마다 프레임 독립? 하면서 구조 자체는 글로벌기준으로 해서
/// 컷마다 구조 동일하게 되는거」 — and of how (10-12): 「비슷한 버튼의
/// 로직을 바꾸란게아니라 구조적으로 결과적으로 그렇게 되도록」.
///
/// A track keeps its conte's STRUCTURE, and every write lays every cut's
/// conte from it ([trackWithItsConteLaid]) after taking what the write did
/// to one cut's. Cuts a and b each carry a conte; `X` rides over it.
void main() {
  Layer conte(String cut, {List<LayerEffect> effects = const []}) => Layer(
    id: LayerId('$cut-conte'),
    name: 'Conte',
    kind: LayerKind.storyboard,
    effects: effects,
    frames: [Frame(id: FrameId('$cut-panel'), duration: 12)],
    timeline: {
      0: TimelineExposure.drawing(FrameId('$cut-panel'), length: 12),
    },
  );

  Layer rider(
    String cut,
    String suffix, {
    required String name,
    AttachedPlacement placement = AttachedPlacement.above,
    LayerId? folderId,
  }) => Layer(
    id: LayerId('$cut-$suffix'),
    name: name,
    kind: LayerKind.storyboard,
    attachedToLayerId: LayerId('$cut-conte'),
    attachedPlacement: placement,
    attachedMode: AttachedMode.free,
    folderId: folderId,
    frames: const [],
    timeline: const {},
  );

  Layer folder(String cut, String suffix, {required String name}) => Layer(
    id: LayerId('$cut-$suffix'),
    name: name,
    kind: LayerKind.folder,
    frames: const [],
    timeline: const {},
  );

  Layer cel(String cut) =>
      Layer(id: LayerId('$cut-cel'), name: 'A', frames: const []);

  Cut cutOf(String id, List<Layer> layers) => Cut(
    id: CutId(id),
    name: id,
    duration: 12,
    canvasSize: const CanvasSize(width: 640, height: 360),
    layers: layers,
  );

  Track trackOf(List<Cut> cuts) =>
      Track(id: const TrackId('t1'), name: 'V1', cuts: cuts);

  /// [track] as a write of it lays it, the last write having left [settled].
  Track write(Track track, {Track? settled}) => trackWithItsConteLaid(
    track,
    settledCut: (cutId) {
      for (final cut in settled?.cuts ?? const <Cut>[]) {
        if (cut.id == cutId) {
          return cut;
        }
      }
      return null;
    },
  );

  Cut cutIn(Track track, String id) =>
      track.cuts.firstWhere((cut) => cut.id == CutId(id));

  /// [cut]'s conte group bottom first, by name — a row the structure gave
  /// the cut marked `*`.
  List<String> conteOf(Track track, String cut) {
    final layers = cutIn(track, cut).layers;
    return [
      for (final row in attachedRun(LayerId('$cut-conte'), layers))
        '${isConteFill(row) ? '*' : ''}${row.name}',
    ];
  }

  Layer rowOf(Track track, String cut, String name) =>
      cutIn(track, cut).layers.firstWhere((layer) => layer.name == name);

  /// [track] with [cut]'s stack as [edit] leaves it — one verb's write.
  Track edited(
    Track track,
    String cut,
    List<Layer> Function(List<Layer> layers) edit,
  ) => track.copyWith(
    cuts: [
      for (final each in track.cuts)
        if (each.id == CutId(cut))
          each.copyWith(layers: edit(each.layers))
        else
          each,
    ],
  );

  List<Layer> renamed(List<Layer> layers, String from, String to) => [
    for (final layer in layers)
      if (layer.name == from) layer.copyWith(name: to) else layer,
  ];

  /// Cuts a and b, X riding over each conte, laid.
  Track twoCuts() => write(
    trackOf([
      cutOf('a', [cel('a'), conte('a'), rider('a', 'x', name: 'X')]),
      cutOf('b', [conte('b'), rider('b', 'x', name: 'X'), cel('b')]),
    ]),
  );

  group('a track written before it kept a structure', () {
    final legacy = trackOf([
      cutOf('a', [conte('a'), rider('a', 'x', name: 'X')]),
      cutOf('b', [
        rider('b', 'u', name: 'U', placement: AttachedPlacement.below),
        conte('b'),
        rider('b', 'p', name: 'P'),
        rider('b', 'q', name: 'Q'),
      ]),
    ]);

    test('lays every seat any cut has, worn as the first cut that has it '
        'wears it', () {
      final laid = write(legacy);

      expect(conteOf(laid, 'a'), ['*U', 'Conte', 'X', '*Q']);
      expect(
        conteOf(laid, 'b'),
        ['U', 'Conte', 'X', 'Q'],
        reason: 'P stands on X\'s seat, so it is X — and wears X\'s head',
      );
      expect(
        rowOf(laid, 'b', 'X').id,
        const LayerId('b-p'),
        reason: 'each cut keeps its own row',
      );
      expect(
        [for (final entry in laid.conte.above) entry.head.name],
        ['X', 'Q'],
      );
      expect([for (final entry in laid.conte.below) entry.head.name], ['U']);
      expect(laid.conte.base?.name, 'Conte');
    });

    test('a row shows in one colour in every cut: the first cut\'s that has '
        'it — and reads so from its file', () {
      const red = LayerColor(main: 0xFFFF0000, sub: 0xFFFFF000);
      final laid = write(
        edited(legacy, 'a', (layers) => [
          for (final layer in layers)
            if (layer.name == 'X') layer.copyWith(layerColor: red) else layer,
        ]),
      );

      for (final track in [laid, Track.fromJson(laid.toJson())]) {
        expect(
          [
            for (final (cut, row) in [('a', 'X'), ('b', 'X'), ('b', 'Q')])
              rowOf(track, cut, row).layerColor,
          ],
          [red, red, null],
        );
        expect(
          [for (final entry in track.conte.above) entry.head.layerColor],
          [red, null],
        );
      }
    });

    test('gives a cut the row it has none of empty, riding its own conte on '
        'its side, on the sheet as its head is, under an id the same every '
        'time', () {
      final laid = write(legacy);
      final q = rowOf(laid, 'a', 'Q');
      final u = rowOf(laid, 'a', 'U');

      expect(q.id, conteFillId(const ConteKey('b-q'), const CutId('a')));
      expect(q.conteKey, const ConteKey('b-q'));
      expect(q.attachedToLayerId, const LayerId('a-conte'));
      expect(q.attachedPlacement, AttachedPlacement.above);
      expect(q.attachedMode, AttachedMode.free, reason: 'the row it is of');
      expect(q.kind, LayerKind.storyboard);
      expect(q.frames, isEmpty);
      // Q22: the conte row's sheet switch is its head's — b's Q wears it.
      expect(q.onTimesheet, isTrue, reason: 'on the sheet, as b\'s Q is');
      final offTheSheet = write(
        edited(legacy, 'b', (layers) => [
          for (final layer in layers)
            if (layer.name == 'Q')
              layer.copyWith(onTimesheet: false)
            else
              layer,
        ]),
      );
      expect(
        rowOf(offTheSheet, 'a', 'Q').onTimesheet,
        isFalse,
        reason: 'and off it, as b\'s Q is',
      );
      expect(u.attachedPlacement, AttachedPlacement.below);
      expect(
        [for (final layer in cutIn(write(legacy), 'a').layers) layer.id],
        [for (final layer in cutIn(laid, 'a').layers) layer.id],
        reason: 'laid again from the same file, the same rows',
      );
    });
  });

  test('a row a write adds to one cut\'s conte is every cut\'s — on its side '
      'of the conte, where it stands', () {
    final before = twoCuts();
    // Each where the ＋ puts it: a row under the conte at the bottom of the
    // group, one over it at the top.
    final added = edited(
      before,
      'a',
      (layers) => [
        for (final layer in layers) ...[
          if (layer.id == const LayerId('a-conte'))
            rider(
              'a',
              'under',
              name: 'Under',
              placement: AttachedPlacement.below,
            ),
          layer,
        ],
        rider('a', 'n', name: 'N'),
      ],
    );

    final laid = write(added, settled: before);

    expect(conteOf(laid, 'a'), ['Under', 'Conte', 'X', 'N']);
    expect(conteOf(laid, 'b'), ['*Under', 'Conte', 'X', '*N']);
    expect(rowOf(laid, 'a', 'N').conteKey, const ConteKey('a-n'));
    expect(rowOf(laid, 'b', 'N').conteKey, const ConteKey('a-n'));
  });

  test('a row riding the conte APART from the rest of its group is its '
      'group\'s — gathered back to its seat with no second one given, the '
      'rows that stood inside the group stepping out on their side', () {
    final ink = Layer(id: const LayerId('b-ink'), name: 'Ink', frames: const []);
    final laid = write(
      trackOf([
        cutOf('a', [
          rider('a', 'u', name: 'U', placement: AttachedPlacement.below),
          conte('a'),
          rider('a', 'x', name: 'X'),
          rider('a', 'q', name: 'Q'),
        ]),
        cutOf('b', [
          rider('b', 'u', name: 'U', placement: AttachedPlacement.below),
          cel('b'),
          conte('b'),
          rider('b', 'x', name: 'X'),
          ink,
          rider('b', 'q', name: 'Q'),
        ]),
      ]),
    );

    expect(conteOf(laid, 'b'), ['U', 'Conte', 'X', 'Q']);
    expect(cutIn(laid, 'b').layers.where(isConteFill), isEmpty);
    expect(
      [for (final layer in cutIn(laid, 'b').layers) layer.id.value],
      ['b-cel', 'b-u', 'b-conte', 'b-x', 'b-q', 'b-ink'],
      reason: 'the cel under the conte, the ink over it',
    );
  });

  group('what a write changes of a row\'s head', () {
    test('is every cut\'s — whichever cut it was changed in', () {
      final before = twoCuts();

      final laid = write(
        edited(before, 'b', (layers) => renamed(layers, 'X', 'Y')),
        settled: before,
      );

      expect(conteOf(laid, 'a'), ['Conte', 'Y']);
      expect(laid.conte.above.single.head.name, 'Y');
    });

    test('changed in two cuts at once, is the first cut\'s', () {
      final before = twoCuts();
      final both = edited(
        edited(before, 'a', (layers) => renamed(layers, 'X', 'From a')),
        'b',
        (layers) => renamed(layers, 'X', 'From b'),
      );

      final laid = write(both, settled: before);

      expect(conteOf(laid, 'a'), ['Conte', 'From a']);
      expect(conteOf(laid, 'b'), ['Conte', 'From a']);
    });

    test('— the eye, and the conte\'s own fx by their shape, each cut '
        'keeping its own numbers', () {
      final radius = EffectKind.blur.parameters.first.id;
      LayerEffect blur(double value) => LayerEffect(
        id: const EffectId('blur'),
        kind: EffectKind.blur,
        parameters: {radius: EffectParameter(value: value)},
      );
      final before = write(
        trackOf([
          cutOf('a', [
            conte('a', effects: [blur(8)]),
            rider('a', 'x', name: 'X'),
          ]),
          cutOf('b', [
            conte('b', effects: [blur(3)]),
            rider('b', 'x', name: 'X'),
          ]),
        ]),
      );
      final changed = edited(
        before,
        'a',
        (layers) => [
          for (final layer in layers)
            switch (layer.name) {
              'X' => layer.copyWith(isVisible: false),
              'Conte' => layer.copyWith(
                effects: [blur(8).copyWith(enabled: false)],
              ),
              _ => layer,
            },
        ],
      );

      final laid = write(changed, settled: before);

      expect(rowOf(laid, 'b', 'X').isVisible, isFalse);
      final effect = rowOf(laid, 'b', 'Conte').effects.single;
      expect(effect.enabled, isFalse, reason: 'the shape is the head\'s');
      expect(
        effect.parameterOf(radius).value,
        3,
        reason: 'the numbers are each cut\'s own',
      );
    });
  });

  test('a re-ordering in one cut is every cut\'s — a row crossing the conte '
      'taking the other side there too', () {
    final before = write(
      trackOf([
        cutOf('a', [
          conte('a'),
          rider('a', 'x', name: 'X'),
          rider('a', 'q', name: 'Q'),
        ]),
        cutOf('b', [
          conte('b'),
          rider('b', 'x', name: 'X'),
          rider('b', 'q', name: 'Q'),
        ]),
      ]),
    );
    final swapped = edited(before, 'b', (layers) {
      final byName = {for (final layer in layers) layer.name: layer};
      return [byName['Conte']!, byName['Q']!, byName['X']!];
    });

    final laid = write(swapped, settled: before);
    expect(conteOf(laid, 'a'), ['Conte', 'Q', 'X']);

    final crossed = edited(laid, 'a', (layers) {
      final byName = {for (final layer in layers) layer.name: layer};
      return [
        byName['X']!.copyWith(attachedPlacement: AttachedPlacement.below),
        byName['Conte']!,
        byName['Q']!,
      ];
    });
    final relaid = write(crossed, settled: laid);

    expect(conteOf(relaid, 'b'), ['X', 'Conte', 'Q']);
    expect(rowOf(relaid, 'b', 'X').attachedPlacement, AttachedPlacement.below);
  });

  group('a row gone', () {
    test('from every cut is gone from the structure', () {
      final before = twoCuts();
      final gone = edited(
        edited(before, 'a', (layers) => [...layers]..removeLast()),
        'b',
        (layers) => [
          for (final layer in layers)
            if (layer.name != 'X') layer,
        ],
      );

      final laid = write(gone, settled: before);

      expect(conteOf(laid, 'a'), ['Conte']);
      expect(conteOf(laid, 'b'), ['Conte']);
      expect(laid.conte.entries, isEmpty);
    });

    test('from one cut alone is given back to it, empty: the other cuts '
        'still hold it', () {
      final before = twoCuts();

      final laid = write(
        edited(before, 'a', (layers) => [...layers]..removeLast()),
        settled: before,
      );

      expect(conteOf(laid, 'a'), ['Conte', '*X']);
      expect(conteOf(laid, 'b'), ['Conte', 'X']);
    });
  });

  group('a 공정 folder', () {
    /// Cut a's X filed into the folder F — one verb's write.
    Track filed(Track before) => edited(
      before,
      'a',
      (layers) => [
        cel('a'),
        conte('a'),
        rider('a', 'x', name: 'X', folderId: const LayerId('a-f')),
        folder('a', 'f', name: 'F'),
      ],
    );

    test('made in one cut is every cut\'s, filing the same rows', () {
      final before = twoCuts();

      final laid = write(filed(before), settled: before);

      expect(conteOf(laid, 'b'), ['Conte', 'X', '*F']);
      expect(
        rowOf(laid, 'b', 'X').folderId,
        conteFillId(const ConteKey('a-f'), const CutId('b')),
      );
      expect(laid.conte.above.first.parent, const ConteKey('a-f'));
    });

    test('left filing nothing is forgotten — the one a cut was given goes, '
        'and a cut\'s own steps out of the group', () {
      final before = write(
        trackOf([
          cutOf('a', [
            conte('a'),
            rider('a', 'x', name: 'X', folderId: const LayerId('a-f')),
            folder('a', 'f', name: 'F'),
          ]),
          cutOf('b', [
            conte('b'),
            rider('b', 'x', name: 'X', folderId: const LayerId('b-f')),
            folder('b', 'f', name: 'F'),
          ]),
          cutOf('c', [conte('c')]),
        ]),
      );
      expect(conteOf(before, 'c'), ['Conte', '*X', '*F'], reason: 'fixture');
      final emptied = edited(
        before,
        'a',
        (layers) => [
          for (final layer in layers)
            if (layer.name == 'X') layer.copyWith(folderId: null) else layer,
        ],
      );

      final laid = write(emptied, settled: before);

      expect(conteOf(laid, 'a'), ['Conte', 'X']);
      expect(conteOf(laid, 'b'), ['Conte', 'X']);
      expect(conteOf(laid, 'c'), ['Conte', '*X']);
      expect(rowOf(laid, 'b', 'X').folderId, isNull);
      expect(
        [for (final layer in cutIn(laid, 'b').layers) layer.id],
        [const LayerId('b-conte'), const LayerId('b-x'), const LayerId('b-f')],
        reason: 'b\'s own folder stands over the group, out of it',
      );
      expect(
        cutIn(laid, 'c').layers.where(isConteFill),
        everyElement(isNot(predicate<Layer>((layer) => layer.name == 'F'))),
      );
      expect(laid.conte.entries.where((entry) => entry.isFolder), isEmpty);
    });
  });

  test('a copy of a row in its cut is a row of its own — nothing a cut holds '
      'is dropped', () {
    final before = twoCuts();
    final copied = edited(
      before,
      'a',
      (layers) => [
        ...layers,
        rowOf(before, 'a', 'X').copyWith(id: const LayerId('a-copy')),
      ],
    );

    final laid = write(copied, settled: before);

    expect(conteOf(laid, 'a'), ['Conte', 'X', 'X']);
    expect(conteOf(laid, 'b'), ['Conte', 'X', '*X']);
    expect(rowOf(laid, 'a', 'X').conteKey, const ConteKey('a-x'));
    expect(laid.conte.above, hasLength(2));
  });

  group('a cut', () {
    test('without a conte is left alone (F-343-Q1)', () {
      final before = twoCuts();
      final plain = before.copyWith(
        cuts: [
          ...before.cuts,
          cutOf('c', [cel('c')]),
        ],
      );

      final laid = write(plain, settled: before);

      expect(identical(cutIn(laid, 'c'), plain.cuts.last), isTrue);
    });

    test('that gains a conte wears the structure — its head and its rows', () {
      final before = twoCuts();
      final named = write(
        edited(before, 'a', (layers) => renamed(layers, 'Conte', 'Story')),
        settled: before,
      );
      final gained = named.copyWith(
        cuts: [
          ...named.cuts,
          cutOf('c', [cel('c'), conte('c')]),
        ],
      );

      final laid = write(gained, settled: named);

      expect(conteOf(laid, 'c'), ['Story', '*X']);
    });

    test('with no conte left on the track, the structure goes', () {
      final before = twoCuts();
      final none = before.copyWith(
        cuts: [
          cutOf('a', [cel('a')]),
          cutOf('b', [cel('b')]),
        ],
      );

      expect(write(none, settled: before).conte, TrackConte.none);
    });

    // 🐛card the-contes-structure-outlives-the-last-cut-that-wore-it
    // (검증/메인PC 2026-12-24).
    test('nor does it outlive the last cut that wore it: the next conte is '
        'born as it is made', () {
      final before = write(
        trackOf([
          cutOf('a', [
            conte('a').copyWith(name: 'Story', isVisible: false),
            rider('a', 'x', name: 'X'),
          ]),
          cutOf('b', [cel('b')]),
        ]),
      );
      expect(before.conte.base?.name, 'Story', reason: '⛔premise');

      final gone = write(
        before.copyWith(cuts: [cutIn(before, 'b')]),
        settled: before,
      );
      expect(gone.conte, TrackConte.none);
      expect(identical(cutIn(gone, 'b'), cutIn(before, 'b')), isTrue);

      final made = write(
        edited(gone, 'b', (layers) => [...layers, conte('b')]),
        settled: gone,
      );
      expect(conteOf(made, 'b'), ['Conte']);
      expect(rowOf(made, 'b', 'Conte').isVisible, isTrue);

      // The cut put back, as its delete's undo does, wears what it wore.
      final back = write(
        gone.copyWith(cuts: before.cuts),
        settled: gone,
      );
      expect(back, before);

      // And with no cut left at all.
      expect(
        write(before.copyWith(cuts: const []), settled: before).conte,
        TrackConte.none,
      );
    });

    test('and a row that rode the last conte names no row of it any more', () {
      final before = write(
        trackOf([
          cutOf('a', [cel('a'), conte('a'), rider('a', 'x', name: 'X')]),
        ]),
      );
      expect(rowOf(before, 'a', 'X').conteKey, isNotNull, reason: '⛔전제');

      final after = write(
        edited(before, 'a', (layers) => [
          for (final layer in layers)
            if (layer.id != const LayerId('a-conte')) layer,
        ]),
        settled: before,
      );

      expect(rowOf(after, 'a', 'X').conteKey, isNull);
    });
  });

  group('a laid track', () {
    test('is handed back as the very track it is', () {
      final laid = twoCuts();

      expect(identical(write(laid, settled: laid), laid), isTrue);
    });

    test('reads back from its file as it was, and lays as itself', () {
      // A track as a file reads one back — its section rows filled in.
      Track filed(Track track) => Track.fromJson(track.toJson());
      final laid = write(
        filed(
          trackOf([
            cutOf('a', [
              rider('a', 'u', name: 'U', placement: AttachedPlacement.below),
              conte('a'),
              rider('a', 'x', name: 'X', folderId: const LayerId('a-f')),
              folder('a', 'f', name: 'F'),
            ]),
            cutOf('b', [conte('b')]),
          ]),
        ),
      );

      final read = filed(laid);

      expect(read, laid);
      expect(read.conte, laid.conte);
      final relaid = write(read);
      expect(identical(relaid, read), isTrue);
    });

    test('off the sheet, reads back off it — the head\'s, not the rows\' '
        '(I-89-Q22)', () {
      final laid = write(
        trackOf([
          cutOf('a', [conte('a').copyWith(onTimesheet: false)]),
          cutOf('b', [conte('b').copyWith(onTimesheet: false)]),
        ]),
      );
      expect(laid.conte.base?.onTimesheet, isFalse, reason: '⛔전제');

      final read = Track.fromJson(laid.toJson());

      expect(read.conte.base?.onTimesheet, isFalse);
    });
  });

  test('a row it gives takes the next free id when the cut holds one with '
      'its id already, outside its conte', () {
    final stray = Layer(
      id: conteFillId(const ConteKey('a-x'), const CutId('b')),
      name: 'Stray',
      frames: const [],
    );
    final track = trackOf([
      cutOf('a', [conte('a'), rider('a', 'x', name: 'X')]),
      cutOf('b', [stray, conte('b')]),
    ]);

    final laid = write(track);

    expect(conteOf(laid, 'b'), ['Conte', '*X']);
    expect(rowOf(laid, 'b', 'X').id, LayerId('${stray.id.value}~2'));
    expect(rowOf(laid, 'b', 'Stray'), same(stray));
  });

  test('and when a folder hung on the conte by hand has it', () {
    final given = conteFillId(const ConteKey('a-f'), const CutId('b'));
    final laid = write(
      trackOf([
        cutOf('a', [
          rider(
            'a',
            'x',
            name: 'X',
            placement: AttachedPlacement.below,
            folderId: const LayerId('a-f'),
          ),
          folder('a', 'f', name: 'F'),
          conte('a'),
        ]),
        cutOf('b', [
          conte('b'),
          folder('b', 'f', name: 'hung').copyWith(
            id: given,
            attachedToLayerId: const LayerId('b-conte'),
          ),
        ]),
      ]),
    );

    expect(rowOf(laid, 'b', 'hung').id, given);
    expect(rowOf(laid, 'b', 'F').id, LayerId('${given.value}~2'));
    expect(
      rowOf(laid, 'b', 'X').folderId,
      rowOf(laid, 'b', 'F').id,
    );
  });

  group('the rows it gives a 겸용 pair', () {
    LayerLinkMember use(String cut, String layer) => LayerLinkMember(
      trackId: const TrackId('t1'),
      cutId: CutId(cut),
      layerId: LayerId(layer),
    );

    /// Cuts a, b and c with a conte, X riding a's alone — b's and c's
    /// contes one layer: a 겸용 pair.
    Project film() => Project(
      id: const ProjectId('laying'),
      name: 'Laying',
      createdAt: DateTime.utc(2026, 10, 14),
      tracks: [
        trackOf([
          cutOf('a', [conte('a'), rider('a', 'x', name: 'X')]),
          cutOf('b', [conte('b')]),
          cutOf('c', [conte('c')]),
        ]),
      ],
      linkRegistry: LayerLinkRegistry(
        groups: [
          LayerLinkGroup(
            id: 'link-1',
            members: [use('b', 'b-conte'), use('c', 'c-conte')],
          ),
        ],
      ),
    );

    Project laidAgain(Project project, Project settled) =>
        projectWithItsContesLaid(
          project,
          settledCut: (cutId) =>
              settled.tracks.single.cuts.firstWhere((cut) => cut.id == cutId),
        );

    test('are one layer — the first cut\'s the canonical use', () {
      final laid = projectWithItsContesLaid(film(), settledCut: (_) => null);

      final given = [
        for (final cut in const ['b', 'c'])
          rowOf(laid.tracks.single, cut, 'X').id,
      ];
      final group = laid.linkRegistry.groupOf(
        cutId: const CutId('b'),
        layerId: given.first,
      );
      expect([for (final member in group!.members) member.layerId], given);
      expect(group.members.first.cutId, const CutId('b'));
      expect(
        laid.linkRegistry.groupOf(
          cutId: const CutId('a'),
          layerId: const LayerId('a-x'),
        ),
        isNull,
        reason: 'a holds its own row: nothing was given it',
      );
    });

    test('a row gone from them takes its link group with it', () {
      final laid = projectWithItsContesLaid(film(), settledCut: (_) => null);
      final track = laid.tracks.single;
      final gone = laid.copyWith(
        tracks: [
          track.copyWith(
            cuts: [
              for (final cut in track.cuts)
                cut.copyWith(
                  layers: [
                    for (final layer in cut.layers)
                      if (layer.name != 'X') layer,
                  ],
                ),
            ],
          ),
        ],
      );

      final relaid = laidAgain(gone, laid);

      expect(relaid.tracks.single.conte.entries, isEmpty, reason: '⛔전제');
      expect([for (final group in relaid.linkRegistry.groups) group.id], [
        'link-1',
      ]);
    });

    // I-150: the registry is the work's, and a write lays the open
    // timeline alone.
    test('🚨a closed timeline\'s rows keep their link group while the open '
        'one is laid, and opening it gives no row', () {
      final laid = projectWithItsContesLaid(film(), settledCut: (_) => null);
      final given = rowOf(laid.tracks.single, 'b', 'X').id;
      final other = Track(
        id: const TrackId('t2'),
        name: 'V1',
        cuts: [
          cutOf('d', [conte('d')]),
        ],
      );
      final otherOpen = laid.copyWith(
        timelines: [
          laid.timelines.single,
          ProjectTimeline(
            id: const TimelineId('other'),
            number: 2,
            tracks: [other],
          ),
        ],
        currentTimelineId: const TimelineId('other'),
      );

      final relaid = projectWithItsContesLaid(
        otherOpen,
        settledCut: (_) => null,
      );

      expect(
        relaid.linkRegistry.groupOf(cutId: const CutId('b'), layerId: given),
        isNotNull,
      );
      expect(
        conteFillsGiven(
          otherOpen,
          otherOpen.copyWith(currentTimelineId: firstProjectTimelineId),
        ),
        isEmpty,
      );
    });

    test('one of them gone with its cut leaves the other no link group of '
        'one', () {
      final laid = projectWithItsContesLaid(film(), settledCut: (_) => null);
      final track = laid.tracks.single;
      final given = rowOf(track, 'b', 'X').id;
      final gone = laid.copyWith(
        tracks: [
          track.copyWith(
            cuts: [
              for (final cut in track.cuts)
                if (cut.id != const CutId('c')) cut,
            ],
          ),
        ],
      );

      final relaid = laidAgain(gone, laid);

      expect(rowOf(relaid.tracks.single, 'b', 'X').id, given, reason: '⛔전제');
      expect(
        relaid.linkRegistry.groupOf(cutId: const CutId('b'), layerId: given),
        isNull,
        reason: 'a group of one links nothing',
      );
    });
  });

  // 🗣️F-424 (유저 2026-10-21): 「기존 레이어 콘티레이어 변경하고 언두하면
  // 색라벨도 돌아오도록」 — what a write's laying put on a row that joined a
  // conte is what that write's undo takes off (`RepositoryStepScope`).
  group('the heads a write puts on rows', () {
    Project projectOf(Track track) => Project(
      id: const ProjectId('heads'),
      name: 'Heads',
      createdAt: DateTime.utc(2026, 10, 21),
      tracks: [track],
    );

    /// Cuts a and b with a conte each, c with a cel and none — laid.
    Track threeCuts() => write(
      trackOf([
        ...twoCuts().cuts,
        cutOf('c', [cel('c')]),
      ]),
    );

    List<ConteHeadPut> putBy(Track before, Track written) => conteHeadsPut(
      projectOf(before),
      projectOf(written),
      projectOf(write(written, settled: before)),
    );

    test('a row made a cut\'s conte wears the track\'s head as laid — a head '
        'put on it, beside the one it wore of its own', () {
      final before = threeCuts();
      final written = edited(before, 'c', (layers) => [
        for (final layer in layers) layer.copyWith(kind: LayerKind.storyboard),
      ]);

      expect(
        [
          for (final put in putBy(before, written))
            (put.cutId, put.laid.name, put.own.name),
        ],
        [(const CutId('c'), 'Conte', 'A')],
      );
    });

    test('a head edit the laying carries to the other cuts puts none: those '
        'rows rode the conte, and the laying lays them back', () {
      final before = threeCuts();
      final written = edited(
        before,
        'a',
        (layers) => renamed(layers, 'Conte', 'Board'),
      );
      expect(
        rowOf(write(written, settled: before), 'b', 'Board').id,
        const LayerId('b-conte'),
        reason: '⛔전제: carried to cut b',
      );

      expect(putBy(before, written), isEmpty);
    });

    test('a row the write MADE is none of them — its undo takes the row, '
        'head and all', () {
      final before = threeCuts();
      final written = edited(
        before,
        'c',
        (layers) => [...layers, conte('c').copyWith(name: 'New')],
      );
      expect(
        rowOf(write(written, settled: before), 'c', 'Conte').id,
        const LayerId('c-conte'),
        reason: '⛔전제: born wearing the head',
      );

      expect(putBy(before, written), isEmpty);
    });
  });

  test('🎯a rider of a kind this build has no word for keeps its place in '
      'its cut, and no cut lacking it is given one (🗣️-Q3 12-10, card '
      'files-open-across-versions-from-the-public-release)', () {
    final hologram = aRowOfAKindUnread(
      id: 'a-holo',
      name: 'Hologram',
      told: {
        'attachedTo': {'value': 'a-conte'},
        'attachedPlacement': 'above',
      },
    );
    final laid = write(
      trackOf([
        cutOf('a', [cel('a'), conte('a'), hologram]),
        cutOf('b', [cel('b'), conte('b')]),
      ]),
    );

    expect(conteOf(laid, 'a'), ['Conte', 'Hologram']);
    expect(rowOf(laid, 'a', 'Hologram').kind, LayerKind.unread);
    expect(conteOf(laid, 'b'), ['Conte'], reason: 'a row of it is never made');
    final entry = laid.conte.above.single;
    expect(entry.kind, LayerKind.unread);
    expect(entry.unreadKind, 'hologram');
  });

  // 🔬a-cut-hand-still-walks-every-cut-of-a-long-film (검증/서피스,
  // 2026-12-24): one cut's gap written laid every conte of the track anew.
  group('the cuts a write left alone', () {
    test('🚨are read no more for it', () {
      final reads = _Reads();
      final first = write(
        trackOf([
          for (var i = 0; i < 300; i += 1)
            cutOf('c$i', [conte('c$i'), rider('c$i', 'x', name: 'X')]),
        ]),
      );
      final before = write(
        first.copyWith(
          cuts: [for (final cut in first.cuts) _CountedCut(cut, reads)],
        ),
        settled: first,
      );
      expect(before.cuts, everyElement(isA<_CountedCut>()), reason: '⛔전제');
      expect(
        reads.count,
        greaterThanOrEqualTo(300),
        reason: '⛔CONTROL: laid the first time, every cut is read',
      );
      reads.count = 0;

      final written = before.copyWith(
        cuts: [
          for (final cut in before.cuts)
            if (cut.id == const CutId('c150'))
              cut.copyWith(leadingGapFrames: 4)
            else
              cut,
        ],
      );

      expect(write(written, settled: before), same(written));
      expect(reads.count, lessThan(10));
    });

    test('⚔️lie as they would were every cut worked out — whatever the '
        'writes before', () {
      for (var seed = 0; seed < 40; seed += 1) {
        final random = Random(seed);
        var made = 0;
        Layer newRow(String cut) {
          made += 1;
          return rider(
            cut,
            'n$made',
            name: 'N$made',
            placement: random.nextBool()
                ? AttachedPlacement.above
                : AttachedPlacement.below,
          );
        }

        /// One thing a verb does to a cut's conte.
        Cut edited(Cut cut) {
          final id = cut.id.value;
          final layers = [...cut.layers];
          final riders = [
            for (final (at, layer) in layers.indexed)
              if (layer.attachedToLayerId != null) at,
          ];
          final at = riders.isEmpty
              ? null
              : riders[random.nextInt(riders.length)];
          switch (random.nextInt(7)) {
            case 0 when at != null:
              layers[at] = layers[at].copyWith(name: 'R${made += 1}');
            case 1 when at != null:
              layers.removeAt(at);
            case 2 when at != null:
              final row = layers.removeAt(at);
              layers.insert(random.nextInt(layers.length + 1), row);
            case 3 || 0 || 1 || 2:
              final base = layers.indexWhere(
                (layer) => layer.id == LayerId('$id-conte'),
              );
              if (base >= 0) {
                final row = newRow(id);
                layers.insert(
                  row.attachedPlacement == AttachedPlacement.above
                      ? base + 1
                      : base,
                  row,
                );
              }
            case 4:
              return cut.copyWith(
                leadingGapFrames: cut.leadingGapFrames + 1,
              );
            case 5:
              layers.removeWhere(
                (layer) =>
                    layer.id == LayerId('$id-conte') ||
                    layer.attachedToLayerId == LayerId('$id-conte'),
              );
            case 6 when !layers.any((l) => l.id == LayerId('$id-conte')):
              layers.add(conte(id));
          }
          return cut.copyWith(layers: layers);
        }

        final past = <Track>[];
        var track = write(
          trackOf([
            cutOf('a', [cel('a'), conte('a'), rider('a', 'x', name: 'X')]),
            cutOf('b', [conte('b'), rider('b', 'y', name: 'Y')]),
            cutOf('c', [cel('c')]),
            cutOf('d', [conte('d')]),
          ]),
        );
        for (var step = 0; step < 12; step += 1) {
          past.add(track);
          final then = past[random.nextInt(past.length)];
          final hands = 1 + random.nextInt(2);
          var written = track;
          for (var hand = 0; hand < hands; hand += 1) {
            final cuts = [...written.cuts];
            final at = random.nextInt(cuts.length);
            // A verb's edit, or a cut put back as it stood — an undo's.
            cuts[at] = random.nextInt(4) == 0
                ? cutIn(then, cuts[at].id.value)
                : edited(cuts[at]);
            written = written.copyWith(
              cuts: cuts,
              // …with the structure it stood in, now and then.
              conte: random.nextInt(8) == 0 ? then.conte : written.conte,
            );
          }

          final laid = write(written, settled: track);

          // Every cut made anew is known to no laying.
          final whole = write(
            written.copyWith(
              cuts: [for (final cut in written.cuts) cut.copyWith()],
            ),
            settled: track,
          );
          expect(laid, whole, reason: 'seed $seed, step $step');
          track = laid;
        }
      }
    });
  });
}

final class _Reads {
  int count = 0;
}

/// [of] as a cut that counts each read of its layers.
class _CountedCut extends Cut {
  _CountedCut(Cut of, this._reads)
    : super(
        id: of.id,
        name: of.name,
        duration: of.duration,
        canvasSize: of.canvasSize,
        layers: of.layers,
      );

  final _Reads _reads;

  @override
  List<Layer> get layers {
    _reads.count += 1;
    return super.layers;
  }
}
