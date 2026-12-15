import 'dart:collection';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/camera_instruction.dart';
import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';

void main() {
  group('CameraInstructionDef', () {
    test('round-trips through json, color optional', () {
      const plain = CameraInstructionDef(
        id: 'fi',
        name: 'FI',
        iconKey: 'fade-in',
      );
      const colored = CameraInstructionDef(
        id: 'custom',
        name: 'ブレ',
        iconKey: 'shake',
        colorValue: 0xFFE05A4E,
      );

      expect(CameraInstructionDef.fromJson(plain.toJson()), plain);
      expect(CameraInstructionDef.fromJson(colored.toJson()), colored);
      expect(plain.toJson().containsKey('color'), isFalse);
    });

    test('markType defaults to bar and only non-bar serializes', () {
      const plain = CameraInstructionDef(
        id: 'pan',
        name: 'PAN',
        iconKey: 'pan',
      );
      const bowtie = CameraInstructionDef(
        id: 'ol',
        name: 'O.L',
        iconKey: 'overlap',
        markType: CameraInstructionMarkType.ol,
      );

      expect(plain.markType, CameraInstructionMarkType.bar);
      expect(plain.toJson().containsKey('markType'), isFalse);
      expect(bowtie.toJson()['markType'], 'ol');
      expect(CameraInstructionDef.fromJson(plain.toJson()), plain);
      expect(CameraInstructionDef.fromJson(bowtie.toJson()), bowtie);
      expect(plain, isNot(bowtie.copyWith(name: 'PAN')));

      // The fade wedges round-trip too.
      for (final wedge in [
        CameraInstructionMarkType.fi,
        CameraInstructionMarkType.fo,
      ]) {
        final def = plain.copyWith(markType: wedge);
        expect(def.toJson()['markType'], wedge.jsonValue);
        expect(CameraInstructionDef.fromJson(def.toJson()), def);
      }
    });

    test('unknown or absent markType json decodes to bar', () {
      final unknown = CameraInstructionDef.fromJson({
        'id': 'x',
        'name': 'X',
        'iconKey': 'pan',
        'markType': 'mystery',
      });
      expect(unknown.markType, CameraInstructionMarkType.bar);

      final absent = CameraInstructionDef.fromJson({
        'id': 'y',
        'name': 'Y',
        'iconKey': 'pan',
      });
      expect(absent.markType, CameraInstructionMarkType.bar);
    });

    test('copyWith keeps the id and can clear the color', () {
      const def = CameraInstructionDef(
        id: 'fi',
        name: 'FI',
        iconKey: 'fade-in',
        colorValue: 0xFF112233,
      );

      final renamed = def.copyWith(name: 'FADE IN');
      expect(renamed.id, 'fi');
      expect(renamed.name, 'FADE IN');
      expect(renamed.colorValue, 0xFF112233);

      final cleared = def.copyWith(colorValue: () => null);
      expect(cleared.colorValue, isNull);

      final marked = def.copyWith(markType: CameraInstructionMarkType.ol);
      expect(marked.markType, CameraInstructionMarkType.ol);
      expect(marked.copyWith(name: 'X').markType, CameraInstructionMarkType.ol);
    });
  });

  group('CameraInstructionSet', () {
    test('rejects duplicate ids', () {
      expect(
        () => CameraInstructionSet(
          defs: const [
            CameraInstructionDef(id: 'fi', name: 'FI', iconKey: 'fade-in'),
            CameraInstructionDef(id: 'fi', name: 'FI 2', iconKey: 'fade-in'),
          ],
        ),
        throwsArgumentError,
      );
    });

    test('standard seed carries the 撮ま! vocabulary', () {
      final ids = CameraInstructionSet.standard.defs
          .map((def) => def.id)
          .toList();
      expect(
        ids,
        containsAll([
          'fix', 'pan', 'sl', 'follow', //
          'tu', 'tb', 'qtu', 'qtb', //
          'fi', 'fo', 'wi', 'wo', 'ol', 'wipe', //
          'si', 'df', 'fog', 'blur',
        ]),
      );
      expect(CameraInstructionSet.standard.defById('ol')!.name, 'O.L');
      expect(CameraInstructionSet.standard.defById('missing'), isNull);
      // 🗣️I-225: PAN alone, and the turn off the list it is picked from.
      expect(ids, isNot(anyOf(contains('pan-up'), contains('pan-down'))));
      expect(ids, isNot(contains('rotate')));

      // The fades seed the sheet's wedge marks (wide where the screen is
      // covered), O.L the bowtie; every other term stays the straight
      // duration line. ↩️F-192: W.I and W.O wear their OWN wedges now —
      // the same shape on a white screen.
      for (final def in CameraInstructionSet.standard.defs) {
        expect(def.markType, switch (def.id) {
          'fi' => CameraInstructionMarkType.fi,
          'fo' => CameraInstructionMarkType.fo,
          'wi' => CameraInstructionMarkType.wi,
          'wo' => CameraInstructionMarkType.wo,
          'ol' => CameraInstructionMarkType.ol,
          _ => CameraInstructionMarkType.bar,
        }, reason: def.id);
      }
    });

    test('round-trips through json', () {
      final set = CameraInstructionSet(
        defs: const [
          CameraInstructionDef(id: 'fi', name: 'FI', iconKey: 'fade-in'),
          CameraInstructionDef(
            id: 'custom',
            name: 'メモリPAN',
            iconKey: 'pan',
            colorValue: 0xFF5B8DD9,
          ),
        ],
      );

      expect(CameraInstructionSet.fromJson(set.toJson()), set);
    });
  });

  group('InstructionEvent + coverage', () {
    test('round-trips through json, endpoint values optional', () {
      const bare = InstructionEvent(instructionId: 'fi', length: 12);
      const full = InstructionEvent(
        instructionId: 'pan',
        length: 24,
        text: 'メモリPAN',
        valueA: 'A',
        valueB: 'B',
      );

      expect(InstructionEvent.fromJson(bare.toJson()), bare);
      expect(InstructionEvent.fromJson(full.toJson()), full);
      expect(bare.toJson().containsKey('valueA'), isFalse);
      expect(bare.toJson().containsKey('text'), isFalse);
    });

    // 🗣️I-225-Q3 (유저 2026-12-15): 「이름 뒤 괄호, 시트 표기 언어로」.
    test('🎯a strength is written after what the block says — its term or '
        'its own words — in the words handed in, and not where none are', () {
      String words(InstructionStrength strength) => '<${strength.name}>';
      const df = ExposureInstruction(
        instructionId: 'df',
        strength: InstructionStrength.strong,
      );
      expect(labelOfWriting(df, null, strengthWords: words), 'df(<strong>)');
      expect(labelOfWriting(df, null), 'df');
      expect(
        labelOfWriting(
          const ExposureInstruction(
            instructionId: 'df',
            text: 'Bloom',
            strength: InstructionStrength.weak,
          ),
          null,
          strengthWords: words,
        ),
        'Bloom(<weak>)',
      );
      expect(
        labelOfWriting(
          const ExposureInstruction(instructionId: 'df'),
          null,
          strengthWords: words,
        ),
        'df',
      );
    });

    // 🗣️I-225 (유저 2026-12-14): 「세기도 추가 … 약/중/강 고를수있게」.
    test('🎯a strength round-trips through json; none writes no key, and a '
        'name it does not know reads as none', () {
      const strong = InstructionEvent(
        instructionId: 'df',
        length: 6,
        strength: InstructionStrength.strong,
      );
      expect(strong.toJson()['strength'], 'strong');
      expect(InstructionEvent.fromJson(strong.toJson()), strong);
      final weak = strong.copyWith(strength: () => InstructionStrength.weak);
      expect(strong, isNot(weak));
      expect(
        strong.writing,
        isNot(weak.writing),
        reason: 'what a block says, as its block keeps it',
      );
      const bare = InstructionEvent(instructionId: 'df', length: 6);
      expect(bare.toJson().containsKey('strength'), isFalse);
      expect(
        InstructionEvent.fromJson({...strong.toJson(), 'strength': 'loud'}),
        bare,
      );
      expect(
        const InstructionEvent(
          instructionId: null,
          length: 1,
          strength: InstructionStrength.weak,
        ).writing?.strength,
        InstructionStrength.weak,
        reason: 'a strength alone is still something the block says',
      );
      expect(
        strong.writing!.unnamed?.strength,
        InstructionStrength.strong,
        reason: 'a copy that leaves the ends keeps how strong it is',
      );
    });

    // I-72 (유저 2026-10-05): the memo a span carried fed one thing, the line
    // a new span wrote into the timesheet's memo band — deleted, remnants
    // and all.
    test('a span\'s memo is no longer read: a file that holds one opens '
        'without it, and saving writes none', () {
      final read = InstructionEvent.fromJson({
        'instructionId': 'ol',
        'length': 6,
        'valueA': 'C',
        'valueB': 'D',
        'memo': 'カットO.L',
      });
      expect(
        read,
        const InstructionEvent(
          instructionId: 'ol',
          length: 6,
          valueA: 'C',
          valueB: 'D',
        ),
      );
      expect(read.toJson().containsKey('memo'), isFalse);
    });

    test('displayLabel: free text wins, vocabulary name falls back', () {
      const def = CameraInstructionDef(id: 'pan', name: 'PAN', iconKey: 'pan');
      const withText = InstructionEvent(
        instructionId: 'pan',
        length: 4,
        text: 'メモリPAN',
      );
      const bare = InstructionEvent(instructionId: 'pan', length: 4);

      expect(withText.displayLabel(def), 'メモリPAN');
      expect(bare.displayLabel(def), 'PAN');
      expect(bare.displayLabel(null), 'pan');
    });

    // 🗣️I-72-block-without-instruction (유저 2026-10-05): 「디렉션 블록
    // 지시(기호) 없는상태 존재가능하도록. 없으면 아무 표시도 안함」.
    group('a span with no mark — 「(없음)」', () {
      const pan = CameraInstructionDef(
        id: 'pan',
        name: 'PAN',
        iconKey: 'pan',
        markType: CameraInstructionMarkType.fi,
      );
      CameraInstructionDef? lookup(String id) => id == 'pan' ? pan : null;
      const none = InstructionEvent(instructionId: null, length: 3);
      const named = InstructionEvent(
        instructionId: null,
        length: 3,
        text: 'FOLLOW',
        valueA: 'A',
      );

      test('draws no mark, where a dangling mark draws the plain line', () {
        expect(none.markIn(lookup), isNull);
        expect(
          const InstructionEvent(instructionId: 'gone', length: 3)
              .markIn(lookup),
          CameraInstructionMarkType.bar,
        );
        expect(
          const InstructionEvent(instructionId: 'pan', length: 3)
              .markIn(lookup),
          CameraInstructionMarkType.fi,
        );
        expect(none.defIn(lookup), isNull);
      });

      test('names no term — what it writes still shows', () {
        expect(none.displayLabel(null), '');
        expect(named.displayLabel(null), 'FOLLOW');
      });

      test('a span saying nothing writes no writing — its block holds none, '
          'the one way to say nothing', () {
        expect(none.writing, isNull);
        expect(named.writing?.instructionId, isNull);
        expect(named.writing?.text, 'FOLLOW');
        expect(InstructionEvent.of(null, length: 3), none);
      });

      test('round-trips through json with no instructionId key', () {
        expect(none.toJson(), {'length': 3});
        expect(InstructionEvent.fromJson(none.toJson()), none);
        expect(InstructionEvent.fromJson(named.toJson()), named);
        expect(named.writing!.toJson().containsKey('instructionId'), isFalse);
      });
    });

    test('coverage validation rejects overlap and bad spans', () {
      expect(
        () => validateInstructionCoverage(
          SplayTreeMap.of({
            0: const InstructionEvent(instructionId: 'fi', length: 4),
            3: const InstructionEvent(instructionId: 'pan', length: 2),
          }),
        ),
        throwsArgumentError,
      );
      expect(
        () => validateInstructionCoverage(
          SplayTreeMap.of({
            0: const InstructionEvent(instructionId: 'fi', length: 0),
          }),
        ),
        throwsArgumentError,
      );
      expect(
        () => validateInstructionCoverage(
          SplayTreeMap.of({
            -1: const InstructionEvent(instructionId: 'fi', length: 1),
          }),
        ),
        throwsArgumentError,
      );

      // Adjacent spans are fine.
      validateInstructionCoverage(
        SplayTreeMap.of({
          0: const InstructionEvent(instructionId: 'fi', length: 4),
          4: const InstructionEvent(instructionId: 'pan', length: 2),
        }),
      );
    });
  });

  group('Layer.instructions', () {
    Layer instructionLayer(Map<int, InstructionEvent> instructions) {
      return Layer(
        id: const LayerId('cam-1'),
        name: 'CAM 1',
        kind: LayerKind.instruction,
        frames: const [],
        timeline: const {},
        instructions: instructions,
      );
    }

    test('serializes only when present and round-trips', () {
      final empty = instructionLayer(const {});
      expect(empty.toJson().containsKey('instructions'), isFalse);
      expect(Layer.fromJson(empty.toJson()), empty);

      final withSpans = instructionLayer({
        2: const InstructionEvent(
          instructionId: 'pan',
          length: 10,
          valueA: 'A',
          valueB: 'B',
        ),
        14: const InstructionEvent(instructionId: 'fo', length: 6),
      });
      final restored = Layer.fromJson(withSpans.toJson());
      expect(restored, withSpans);
      expect(restored.instructions[2]!.valueB, 'B');
    });

    test('instructions never leak into cel layer json or equality', () {
      final cel = Layer(
        id: const LayerId('cel'),
        name: 'A',
        frames: [
          Frame(id: const FrameId('f1'), duration: 1),
        ],
        timeline: {0: const TimelineExposure.drawing(FrameId('f1'), length: 1)},
      );
      expect(cel.instructions, isEmpty);
      expect(cel.toJson().containsKey('instructions'), isFalse);
    });
  });

  group('Project.cameraInstructions', () {
    Project project({CameraInstructionSet? instructions}) {
      return Project(
        id: const ProjectId('p1'),
        name: 'P',
        tracks: const [],
        createdAt: DateTime.utc(2026, 7, 8),
        cameraInstructions: instructions,
      );
    }

    test('defaults to the standard seed, including json without the field', () {
      expect(project().cameraInstructions, CameraInstructionSet.standard);

      final json = project().toJson()..remove('cameraInstructions');
      expect(
        Project.fromJson(json).cameraInstructions,
        CameraInstructionSet.standard,
      );
    });

    test('a customized set round-trips', () {
      final custom = CameraInstructionSet(
        defs: [
          ...CameraInstructionSet.standard.defs,
          const CameraInstructionDef(
            id: 'custom-blur',
            name: 'ブレ',
            iconKey: 'shake',
          ),
        ],
      );
      final restored = Project.fromJson(project(instructions: custom).toJson());
      expect(restored.cameraInstructions, custom);
    });
  });
}
