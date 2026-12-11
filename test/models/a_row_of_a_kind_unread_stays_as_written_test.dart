import 'package:anicel/src/models/attached_placement.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/track_conte.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️유저 12-10 (card files-open-across-versions-from-the-public-release
/// -Q3): 「모르는 종류의 레이어는 이름 + 경고 아이콘 행으로 그 자리에 남고
/// 내용은 안 그린다」 · -Q4 「제자리에 고정 — 지우기만 된다」 · -Q6 「빈
/// 프레임처럼 다룬다 — 덮으면 모르는 칸은 버린다」. ↩️A row of a kind, and a
/// timeline entry of a type, this build has no word for refused the whole
/// file.
void main() {
  Map<String, dynamic> hologram() => {
    'id': {'value': 'holo'},
    'name': 'Hologram 1',
    'kind': 'hologram',
    'frames': [
      {'beam': 3},
    ],
    'timeline': [
      {
        'index': 0,
        'exposure': {'type': 'beam', 'length': 4},
      },
    ],
    'isVisible': false,
    'future': {'deep': true},
    'folderId': {'value': 'fold'},
    'conteKey': 'k-holo',
    'attachedTo': {'value': 'base'},
    'attachedPlacement': 'below',
  };

  group('a row of a kind this build has no word for', () {
    test('🎯reads as the unread kind, told only its id, name and where it '
        'stands, holding nothing it could draw', () {
      final row = Layer.fromJson(hologram());

      expect(row.kind, LayerKind.unread);
      expect(row.unread, isNotNull);
      expect(row.id, const LayerId('holo'));
      expect(row.name, 'Hologram 1');
      expect(row.folderId, const LayerId('fold'));
      expect(row.conteKey, const ConteKey('k-holo'));
      expect(row.attachedToLayerId, const LayerId('base'));
      expect(row.attachedPlacement, AttachedPlacement.below);
      expect(row.frames, isEmpty);
      expect(row.timeline, isEmpty);
      expect(row.kind.composites, isFalse);
    });

    test('🎯goes back into a file as the file wrote it', () {
      final row = Layer.fromJson(hologram());

      expect(row.toJson(), hologram());
      expect(Layer.fromJson(row.toJson()), row);
    });

    test('🎯what this build lays of where it stands is written as laid — '
        'a folder it leaves takes its key with it', () {
      final row = Layer.fromJson(hologram());

      expect(
        row
            .copyWith(
              folderId: const LayerId('other'),
              attachedPlacement: AttachedPlacement.above,
            )
            .toJson(),
        {
          ...hologram(),
          'folderId': {'value': 'other'},
          'attachedPlacement': 'above',
        },
      );
      expect(
        row.copyWith(folderId: null).toJson(),
        isNot(contains('folderId')),
      );
    });

    test('a row is made of it by no word of this build\'s: the kind takes '
        'no new name, turns into nothing and is offered by no list', () {
      expect(LayerKind.unread.takesANewName, isFalse);
      expect(LayerKind.unread.isFixed, isTrue);
      expect(LayerKind.unread.reordersInCut, isFalse);
      expect(LayerKind.unread.isClipboardCopyable, isFalse);
      expect(LayerKind.unread.linksIntoLinkedCut, isFalse);
      expect(LayerKind.known, isNot(contains(LayerKind.unread)));
      for (final kind in LayerKind.known) {
        expect(kind.takesANewName, !kind.isTrackFixture, reason: '$kind');
      }
      expect(
        () => Layer(
          id: const LayerId('x'),
          name: 'x',
          frames: const [],
          kind: LayerKind.unread,
        ),
        throwsArgumentError,
        reason: 'an unread row is made only of what its file wrote',
      );
    });

    test('a cut holding one says so, and one holding none does not', () {
      Cut holding(List<Layer> layers) =>
          Cut(
            id: const CutId('c'),
            name: 'C',
            layers: layers,
            duration: 8,
            canvasSize: const CanvasSize(width: 64, height: 64),
          );
      final plain = Layer(id: const LayerId('a'), name: 'A', frames: const []);

      expect(
        holding([plain, Layer.fromJson(hologram())]).holdsUnreadRows,
        isTrue,
      );
      expect(holding([plain]).holdsUnreadRows, isFalse);
    });
  });

  group('a conte entry of a kind this build has no word for', () {
    test('🎯keeps its word, and goes back so', () {
      final head = ConteHead.of(
        Layer(id: const LayerId('a'), name: 'A', frames: const []),
      );
      final json = {
        ...ConteEntry(key: const ConteKey('k'), head: head).toJson(),
        'kind': 'hologram',
      };
      final entry = ConteEntry.fromJson(json);

      expect(entry.kind, LayerKind.unread);
      expect(entry.unreadKind, 'hologram');
      expect(entry.toJson(), json);
      expect(ConteEntry.fromJson(entry.toJson()), entry);
    });
  });

  group('a timeline entry of a type this build has no word for', () {
    final drawn = Frame(id: const FrameId('f1'), duration: 2);
    Map<String, dynamic> rowWith(List<Map<String, dynamic>> unread) {
      final json = Layer(
        id: const LayerId('a'),
        name: 'A',
        frames: [drawn],
        timeline: {0: const TimelineExposure.drawing(FrameId('f1'), length: 2)},
      ).toJson();
      return {
        ...json,
        'timeline': [...json['timeline'] as List<dynamic>, ...unread],
      };
    }

    final cue = {
      'index': 4,
      'exposure': {'type': 'cue', 'length': 2, 'at': 'x'},
    };

    test('🎯is kept apart as its file wrote it, the frames empty to this '
        'build, and written back', () {
      final row = Layer.fromJson(rowWith([cue]));

      expect(row.kind, LayerKind.animation);
      expect(row.timeline.keys, [0]);
      expect(row.unreadEntries.single.index, 4);
      expect(row.unreadEntries.single.length, 2);
      expect(row.toJson(), rowWith([cue]));
      expect(Layer.fromJson(row.toJson()), row);
    });

    test('🎯an entry laid over a frame of it takes its place — one beside '
        'it does not', () {
      final row = Layer.fromJson(rowWith([cue]));
      TimelineExposure held(int length) =>
          TimelineExposure.drawing(const FrameId('f1'), length: length);

      expect(
        row.copyWith(timeline: {...row.timeline, 2: held(2)}).unreadEntries,
        hasLength(1),
        reason: 'frames 2–3 end where it starts',
      );
      expect(
        row.copyWith(timeline: {...row.timeline, 5: held(1)}).unreadEntries,
        isEmpty,
        reason: 'frame 5 is its second',
      );
      final covered = row.copyWith(timeline: {...row.timeline, 3: held(2)});
      expect(
        (covered.toJson()['timeline'] as List<dynamic>).length,
        2,
        reason: 'the covered one is written no more',
      );
    });

    test('one that says no length covers its first frame alone', () {
      final row = Layer.fromJson(
        rowWith([
          {
            'index': 4,
            'exposure': {'type': 'cue'},
          },
        ]),
      );

      expect(row.unreadEntries.single.length, 1);
      expect(
        row
            .copyWith(
              timeline: {
                ...row.timeline,
                5: const TimelineExposure.drawing(FrameId('f1'), length: 1),
              },
            )
            .unreadEntries,
        hasLength(1),
      );
    });

    test('two entries at one frame are still refused', () {
      expect(
        () => Layer.fromJson(
          rowWith([
            {
              'index': 0,
              'exposure': {'type': 'cue'},
            },
          ]),
        ),
        throwsFormatException,
      );
    });
  });
}
