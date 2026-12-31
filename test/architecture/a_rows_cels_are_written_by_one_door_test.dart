import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';
import '../helpers/source_ledger.dart';

/// 🚨A ROW'S CELS ARE WRITTEN BY ONE DOOR (`UpdateLayerTimelineCommand`; card
/// inner-layers-are-proven-from-every-side, 관제 2027-01-01: 「그 문을 안
/// 지나고 셀을 쓰면 빨개지는 구조 시험까지면 이 갈래가 닫힙니다」).
///
/// Rows linked with each other show one bank of cels, and a step may write
/// two of them. The one door hands every member the bank, and lays each
/// write on it as the one before left it. ↩️Each write laid the bank as it
/// was read before the step: a picture carried, pasted or made on two such
/// rows was gone with the second, in 1.0.1 too.
void main() {
  /// How many lines of code hold [written], by each file of lib that
  /// [holds] says is asked.
  Map<String, int> linesWriting(
    Pattern written, {
    bool Function(String code)? holds,
  }) {
    final lines = <String, int>{};
    for (final file in dartFilesUnder('lib')) {
      final code = codeOfLines(file.readAsStringSync());
      final count = code.split('\n').where((line) => line.contains(written));
      if (count.isNotEmpty && (holds?.call(code) ?? true)) {
        lines[libPath(file)] = count.length;
      }
    }
    return lines;
  }

  test('🚨a row read before is written whole by the one door alone', () {
    expectCountsMatchLedger(
      linesWriting('.replaceLayer('),
      const {
        // The row and each linked with it, done and undone.
        'lib/src/services/commands/update_layer_timeline_command.dart': 4,
      },
      grew:
          'a row is written whole beside the one door: hand its before and '
          'after to UpdateLayerTimelineCommand',
      paidOff: 'a write of a row went: lower the ledger',
    );
  });

  test('🚨a write of one row that names its cels says why it is no edit of '
      'the bank', () {
    expectCountsMatchLedger(
      linesWriting(
        RegExp(r'\bframes:'),
        // The repository's write of a row, and those of the project it goes
        // through.
        holds: RegExp(r'\bupdateLayers?(Anywhere)?\(').hasMatch,
      ),
      const {
        // Every linked row's at once: a new cut's fresh panel joins the bank
        // of each, and its undo hands back what each held.
        'lib/src/services/commands/create_linked_cut_command.dart': 3,
        // The pictures of a file let go of, cel by cel, as the row stands.
        'lib/src/services/commands/rasterize_layer_reference_command.dart': 2,
        // Every linked row's at once, each worked out for itself.
        'lib/src/services/commands/update_layer_kind_command.dart': 1,
        // The repository's own, on the row as it stands.
        'lib/src/services/project_repository.dart': 1,
        // One cel by its name, in each row that shows it.
        'lib/src/services/project_tree_editor.dart': 1,
      },
      grew:
          'a row\'s cels are written beside the one door: hand its before '
          'and after to UpdateLayerTimelineCommand',
      paidOff: 'a write of a row\'s cels went: lower the ledger',
    );
  });

  test('🚨pictures trade by one write, every cut\'s at once', () {
    expectCountsMatchLedger(
      linesWriting('MoveCelPicturesCommand('),
      const {
        // The command itself.
        'lib/src/services/commands/move_cel_pictures_command.dart': 1,
        // `pictureMoveCommand`, which asks that no cel gives to two.
        'lib/src/ui/session/block_move_commands.dart': 1,
      },
      grew:
          'pictures trade beside BlockMoveCommands.pictureMoveCommand, which '
          'asks of linked rows as one',
      paidOff: 'a trade of pictures went: lower the ledger',
    );
  });
}
