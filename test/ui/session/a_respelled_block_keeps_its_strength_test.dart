import 'package:anicel/src/models/exposure_instruction.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/ui/session/what_a_copy_brings.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️I-225 (유저 2026-12-14): 「세기도 추가 … 약/중/강 고를수있게」 — a
/// block copied into a project whose vocabulary spells its term another
/// way says it that way, as strong as it was.
void main() {
  test('🎯a copy respelled into another vocabulary keeps how strong its '
      'effect is', () {
    const exposure = TimelineExposure.drawing(
      FrameId('a'),
      length: 3,
      instruction: ExposureInstruction(
        instructionId: 'df',
        text: 'DF',
        valueA: 'A',
        valueB: 'B',
        strength: InstructionStrength.medium,
      ),
    );

    final respelled = respelledExposure(exposure, {'df': 'their-df'});

    expect(
      respelled.instruction,
      const ExposureInstruction(
        instructionId: 'their-df',
        text: 'DF',
        valueA: 'A',
        valueB: 'B',
        strength: InstructionStrength.medium,
      ),
    );
  });
}
