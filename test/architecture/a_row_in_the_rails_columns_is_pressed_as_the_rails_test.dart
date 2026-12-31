import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 🚨F-760 (유저 2027-01-01): 「분명 버튼에서 시작된 조작은 그 버튼것이라고
/// … 레이어패널 전혀 그거 안지켜져있는데. 왜 타임라인거 그대로 안쓰는건지
/// 도대체.」 — the layer panel's lines wore the rail's buttons without the
/// shell the rail's rows are pressed in, and nothing said so.
///
/// Whatever lays cells in the rail's columns is pressed through
/// `railRowPresses`, or is written here with why it is no row.
void main() {
  const lays = [
    'layerRailLeadingCells(',
    'layerRailTrailingCells(',
    'LayerRowOnTwoLines(',
  ];

  // The columns' own files, and what stands in them that is no row of a rail.
  const noRows = {
    'lib/src/ui/timeline/layer_rail_columns.dart': 'where they are defined',
    'lib/src/ui/timeline/layer_row_on_two_lines.dart':
        'where they are defined',
    'lib/src/ui/timeline/timeline_layer_controls_header.dart':
        'the heads of the columns: 「레이어 쪽 버튼은 탭다운, 헤더쪽은 '
        '손떼면」 (유저 2026-08-30)',
    'lib/src/ui/export/export_cels_board.dart':
        'the export window\'s list: a window\'s buttons, let go',
  };

  test('🚨a row laid in the rail\'s columns is pressed through the one shell '
      'of the rail\'s rows', () {
    final laid = <String>[];
    final bare = <String>[];
    for (final file in Directory('lib/src').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final path = file.path.replaceAll(r'\', '/');
      final source = file.readAsStringSync();
      if (!lays.any(source.contains)) continue;
      laid.add(path);
      if (noRows.containsKey(path)) continue;
      if (!source.contains('railRowPresses(')) bare.add(path);
    }
    expect(bare, isEmpty);
    expect(laid, containsAll(noRows.keys), reason: 'a line here gone stale');
    expect(
      laid.length - noRows.length,
      greaterThanOrEqualTo(4),
      reason: 'the timeline\'s, its lanes, the conte\'s and the layer panel\'s',
    );
  });
}
