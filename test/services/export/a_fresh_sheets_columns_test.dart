import 'package:anicel/src/services/export/digital_sheet_columns.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️F-730 (유저 2026-12-20): 「지금 셀 갯수만큼만 딱 만들어지는데, TDTS 기본
/// 상태처럼 A셀만 있더라도 G셀까지 목록 존재하도록. CAM도 2까지 있고 SE도 2까지
/// 있음」 — the columns of a digital sheet's field: its rows, and the ones a
/// fresh sheet has beside them.
void main() {
  /// The cel columns of rows called [rows], over [letters]: each by its name,
  /// one with no row in parentheses.
  String cels(String rows, {String letters = 'A B C D E F G'}) => said(
    digitalSheetCelColumns(
      [...rows.split(' ').where((name) => name.isNotEmpty)],
      nameOf: (name) => name,
      letters: letters.split(' '),
    ),
  );

  String atLeast(String rows, String names) => said(
    digitalSheetColumnsAtLeast(
      [...rows.split(' ').where((name) => name.isNotEmpty)],
      nameOf: (name) => name,
      names: names.split(' '),
    ),
  );

  test('a block has its seven letters, the rows in their own', () {
    expect(cels(''), '(A) (B) (C) (D) (E) (F) (G)');
    expect(cels('A'), 'A (B) (C) (D) (E) (F) (G)');
    expect(cels('B D'), '(A) B (C) D (E) (F) (G)');
    expect(cels('A B C D E F G'), 'A B C D E F G');
    expect(cels('Ａ ｂ'), 'Ａ ｂ (C) (D) (E) (F) (G)', reason: 'in full width');
  });

  test('past the seventh it has as many as there are rows', () {
    expect(cels('A B C D E F G H I'), 'A B C D E F G H I');
    expect(cels('H'), 'H (A) (B) (C) (D) (E) (F) (G)');
  });

  test('a row of another name keeps its place among the rows', () {
    expect(cels('BG A C'), 'BG A (B) C (D) (E) (F) (G)');
    expect(cels('A1 B'), 'A1 (A) B (C) (D) (E) (F) (G)');
    // Rows out of order are the cut's order still.
    expect(cels('C A'), '(B) C A (D) (E) (F) (G)');
  });

  test('a letter added is written as the block\'s own are, small or capital',
      () {
    const small = 'a b c d e f g';
    expect(cels('', letters: small), '(a) (b) (c) (d) (e) (f) (g)');
    expect(cels('b', letters: small), '(a) b (c) (d) (e) (f) (g)');
    expect(cels('B', letters: small), '(A) B (C) (D) (E) (F) (G)');
    expect(cels('a'), 'a (b) (c) (d) (e) (f) (g)');
    // A row of no letter says nothing of how they are written.
    expect(cels('BG', letters: small), 'BG (a) (b) (c) (d) (e) (f) (g)');
  });

  test('a dialog or camerawork field has two, each by its place — no name '
      'twice', () {
    expect(atLeast('', 'S1 S2'), '(S1) (S2)');
    expect(atLeast('S1', 'S1 S2'), 'S1 (S2)');
    expect(atLeast('S2', 'S1 S2'), 'S2 (S1)');
    expect(atLeast('CAM', '1 2'), 'CAM (2)');
    expect(atLeast('Camera T CAM', '1 2'), 'Camera T CAM');
  });

  test('a place among the rows is the same place among the columns: right '
      'over the row under it', () {
    final columns = digitalSheetCelColumns(
      ['B', 'D'],
      nameOf: (name) => name,
      letters: 'A B C D E F G'.split(' '),
    );
    expect([for (var at = 0; at <= 2; at += 1) digitalSheetColumnAt(columns, at)],
        [0, 2, 4]);
  });
}

String said(List<DigitalSheetColumn<String>> columns) => [
  for (final (:name, :row) in columns)
    if (row == null) '($name)' else name,
].join(' ');
