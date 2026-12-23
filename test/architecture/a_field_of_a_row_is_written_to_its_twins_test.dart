import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// 🗣️F-743 (유저 2026-12-22): 「겸용컷, 시트 올리기 내리기 버튼도 그냥
/// 동기화. 링크되있도록.」 — a row of a 겸용 cut is one row, so what is
/// written on it is written on its twins: a `LinkMirroredLayerFieldCommand`.
///
/// ⛔Three rail buttons — the sheet, the clip, the onion skin — wrote the one
/// row, and each had been a `LayerFieldCommand` since before 겸용, looking
/// like every other command. The matrix
/// (`a_row_of_a_linked_cut_is_one_row_test`) presses the buttons there are; a
/// command no button calls yet is seen here. One that writes the one row does
/// it for a reason of its own, written below.
void main() {
  const ledger = {
    // A track's rows', which have no twin: they are one over all its cuts.
    'lib/src/services/commands/update_layer_audio_clips_command.dart',
    'lib/src/services/commands/update_layer_se_sound_command.dart',
    // The keys a use of the row is timed with, each cut's own (F-278) — the
    // coordinator writes each twin's itself, what the two share alone.
    'lib/src/services/commands/update_layer_effects_command.dart',
    'lib/src/services/commands/update_layer_transform_command.dart',
    'lib/src/services/commands/update_layer_reference_fx_command.dart',
    // What a use shows of its file — where in it its block starts, trimmed
    // by the block's edge — goes with the block, each cut's own.
    'lib/src/services/commands/update_layer_reference_command.dart',
  };
  final writesOneRow = RegExp(r'extends LayerFieldCommand\b');

  test('a command that writes a field of a row writes it on its twins too, '
      'but for the reasons the ledger names', () {
    final files = dartFilesUnder('lib').toList();
    expect(
      files.where(
        (file) => file.readAsStringSync().contains(
          'extends LinkMirroredLayerFieldCommand',
        ),
      ),
      isNotEmpty,
      reason: '⛔the scan reads the commands it is about',
    );
    expectSetMatchesLedger(
      [
        for (final file in files)
          if (writesOneRow.hasMatch(file.readAsStringSync())) libPath(file),
      ],
      ledger,
      unledgered:
          'a row of a 겸용 cut is one row: write its field through '
          'LinkMirroredLayerFieldCommand — or say here why it is one cut\'s',
      paidOff: 'these write the twins now, or are gone — drop them here',
    );
  });
}
