import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/models/se_dialogue_spacing.dart';
import 'package:anicel/src/models/se_line_type.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';

/// I-217-Q2: the reading a hand wrote in the SE window is written with the
/// line, in the same one edit — and taken back with it.
void main() {
  test('🚨a hand\'s reading lands with its line in one step', () {
    final s = EditorSessionManager(initialProject: createDefaultProject());
    addTearDown(s.dispose);
    s.selectLayer(s.activeTrack.seLayers.first.id);
    s.selectFrameIndex(0);
    s.seEntries.createSeEntryAtCurrentFrame(name: '', lengthFrames: 6);
    s.seEntries.updateSelectedSeEntry(
      dialogue: '一人',
      fields: (
        seName: null,
        seTypes: SeLineTypes.allOn,
        spacing: SeDialogueSpacing.standard,
        reading: (kana: 'ひとり', line: '一人'),
      ),
    );
    final line = s.activeTrack.seLayers.first.frames.single;
    expect(line.name, '一人');
    expect(line.seReading, (kana: 'ひとり', line: '一人'));

    s.undo();
    final back = s.activeTrack.seLayers.first.frames.single;
    expect(back.name, isNull);
    expect(back.seReading, isNull, reason: 'one step for both');
  });
}
