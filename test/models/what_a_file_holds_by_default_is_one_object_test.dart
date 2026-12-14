import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/property_track.dart';
import 'package:anicel/src/models/se_dialogue_spacing.dart';
import 'package:anicel/src/models/se_line_type.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:flutter_test/flutter_test.dart';

/// Card a-cut-holds-four-thousand-objects-on-the-dart-heap (2026-11-30):
/// what most of a file's drawings and rows hold by default — an SE
/// delivery nobody chose, a dialogue spacing nobody set, a track that keys
/// nothing — was an object of its own for each, read back from the file.
/// Each is the one default now, as a model's empty collections are one
/// (frozen_collections.dart).
void main() {
  Frame read(Map<String, dynamic> more) => Frame.fromJson({
    'id': {'value': 'a'},
    'duration': 1,
    ...more,
  });

  test('a drawing that never chose a delivery or a spacing holds the one '
      'default of each, and one that chose holds its own', () {
    final plain = read(const {});
    expect(identical(plain.seTypes, SeLineTypes.allOn), isTrue);
    expect(identical(plain.seSpacing, SeDialogueSpacing.standard), isTrue);

    final chosen = read(const {'seType': 'off', 'seKomaPerGlyph': 2});
    expect(chosen.seTypes, SeLineTypes(own: SeLineType.off));
    expect(chosen.seTypes, isNot(SeLineTypes.allOn));
    expect(chosen.seSpacing, const SeDialogueSpacing(komaPerGlyph: 2));
  });

  // 12-03 (card a-drawing-is-three-objects-on-the-dart-heap): the three SE
  // fields are one, held only where one is chosen — so a drawing whose
  // fields went back to their defaults must be the drawing that never had
  // any, and each field must still be kept on its own.
  test('a drawing whose SE fields went back to their defaults is the one '
      'that never had any, and each field chosen alone is kept alone', () {
    final plain = read(const {});
    final back = plain
        .copyWith(
          seName: 'A',
          seTypes: SeLineTypes(own: SeLineType.off),
          seSpacing: const SeDialogueSpacing(komaPerGlyph: 2),
        )
        .copyWith(
          seName: null,
          seTypes: SeLineTypes.allOn,
          seSpacing: SeDialogueSpacing.standard,
        );
    expect(back, plain);
    expect(back.hashCode, plain.hashCode);
    expect(plain.debugHoldsRareFields, isFalse);
    expect(back.debugHoldsRareFields, isFalse);

    (String?, SeLineTypes, SeDialogueSpacing) fields(Frame drawing) =>
        (drawing.seName, drawing.seTypes, drawing.seSpacing);
    final named = read(const {'seName': 'A'});
    expect(fields(named), (
      'A',
      SeLineTypes.allOn,
      SeDialogueSpacing.standard,
    ));
    final delivered = read(const {'seType': 'off'});
    expect(fields(delivered), (
      null,
      SeLineTypes(own: SeLineType.off),
      SeDialogueSpacing.standard,
    ));
    final spaced = read(const {'seDialogueOffset': 2});
    expect(fields(spaced), (
      null,
      SeLineTypes.allOn,
      const SeDialogueSpacing(offset: 2),
    ));
    for (final chosen in [named, delivered, spaced]) {
      expect(chosen.debugHoldsRareFields, isTrue);
      expect(chosen, isNot(plain));
      expect(Frame.fromJson(chosen.toJson()), chosen);
    }
  });

  // I-185: the head's mark is held with them, not as a field of every
  // drawing — chosen, it is kept and written; taken back, the drawing is
  // the one that never chose.
  test('a drawing\'s head mark is kept and read back, and taken back it is '
      'the drawing that never chose one', () {
    final plain = read(const {});
    expect(plain.headMark, isNull);
    for (final mark in InbetweenMark.values) {
      final marked = plain.copyWith(headMark: mark);
      expect(marked.headMark, mark);
      expect(marked.debugHoldsRareFields, isTrue);
      expect(marked, isNot(plain));
      expect(Frame.fromJson(marked.toJson()), marked);
      expect(marked.seName, isNull, reason: 'its SE fields stay defaults');
      final back = marked.copyWith(headMark: null);
      expect(back, plain);
      expect(back.hashCode, plain.hashCode);
      expect(back.debugHoldsRareFields, isFalse);
    }
    expect(
      plain.copyWith(name: '3').copyWith(headMark: InbetweenMark.one).name,
      '3',
      reason: 'the mark leaves the name as it was',
    );
  });

  // I-217-Q2: a hand's reading is held with them too — kept and written
  // with the line it was written for; taken back, the drawing is the one
  // no hand read.
  test('a hand\'s reading is kept with its line and read back, and taken '
      'back it is the drawing no hand read', () {
    final plain = read(const {'name': '一人'});
    expect(plain.seReading, isNull);
    final handRead = plain.copyWith(
      seReading: (kana: 'ひとり', line: '一人'),
    );
    expect(handRead.seReading, (kana: 'ひとり', line: '一人'));
    expect(handRead.debugHoldsRareFields, isTrue);
    expect(handRead, isNot(plain));
    expect(Frame.fromJson(handRead.toJson()), handRead);
    expect(handRead.toJson(), containsPair('seReadingOf', '一人'));
    final back = handRead.copyWith(seReading: null);
    expect(back, plain);
    expect(back.hashCode, plain.hashCode);
    expect(back.debugHoldsRareFields, isFalse);
  });

  test('a delivery that is ON in every cut is the one default however it '
      'is made', () {
    expect(identical(SeLineTypes(), SeLineTypes.allOn), isTrue);
    expect(
      identical(
        SeLineTypes(own: SeLineType.off).withCut(null, SeLineType.on),
        SeLineTypes.allOn,
      ),
      isTrue,
    );
  });

  // 12-02: after the one read, a row's empty spans and empty timeline were
  // what a file still held most often twice over (249 maps in S5_BA).
  test('rows that show no block and store no span hold the one empty '
      'timeline and the one empty span map, and a row that shows a block '
      'holds its own', () {
    Layer row(String id, Map<int, TimelineExposure> timeline) => Layer(
      id: LayerId(id),
      name: id,
      frames: [Frame(id: FrameId(id), duration: 1)],
      timeline: timeline,
    );
    final first = row('a', const {});
    final second = row('b', const {});
    expect(identical(first.timeline, second.timeline), isTrue);
    expect(identical(first.instructions, second.instructions), isTrue);

    final shown = row('c', {
      0: const TimelineExposure.drawing(FrameId('c'), length: 1),
    });
    expect(shown.timeline.keys, [0]);
    expect(identical(shown.timeline, first.timeline), isFalse);
    expect(first.timeline, isEmpty, reason: 'the one empty map unwritten');
  });

  test('a track that keys nothing is the one empty track of its type, and '
      'a keyed one is its own', () {
    double number(Object? value) => (value! as num).toDouble();
    final none = PropertyTrack.fromJson<double>(null, number);
    expect(identical(none, PropertyTrack<double>.empty()), isTrue);
    expect(identical(none, PropertyTrack<double>()), isTrue);
    expect(identical(none, PropertyTrack<double>(keys: const {})), isTrue);
    expect(PropertyTrack<int>.empty().keys, isEmpty);
    expect(PropertyTrack<int>.empty(), isA<PropertyTrack<int>>());

    final keyed = none.withKey(3, 0.5);
    expect(keyed.keys.keys, [3]);
    expect(none.keys, isEmpty, reason: 'an edit is a new track');
    expect(identical(keyed, none), isFalse);
  });
}
