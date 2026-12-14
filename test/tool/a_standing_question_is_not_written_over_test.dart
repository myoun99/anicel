import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/board_model.dart';
import '../../tool/board_say.dart';
import '../helpers/project_scratch_folder.dart';

/// 🚨A QUESTION WAITING ON THE USER IS NOT WRITTEN OVER (2026-12-14).
///
/// Two sessions numbered a question on release-train-after-launch the
/// same: 보드/인프라's -Q5 (00:54, how to check the Linux build) and 관제's
/// -Q5 an hour later (01:06, whether to hold build 1110). The second line
/// merged onto the first — one card, the later title and options — so the
/// user answered one question and the other was gone without a word.
///
/// ⚠️Asked through [sayToRecords]: `board_say` and the server's `/say` both
/// run it, so what one refuses the other cannot let through.
void main() {
  const asked = '{"kind":"decision","id":"W-Q1","of":"W","at":"질문",'
      '"title":"앞 물음","where":"거기","why":"막혔다","options":['
      '{"key":"1","label":"A"},{"key":"2","label":"B"}],"recommend":"1",'
      '"ts":"2026-12-14T00:54:00"}';
  const raisedAgain = '{"kind":"decision","id":"W-Q1","of":"W","at":"질문",'
      '"title":"뒤 물음","where":"저기","why":"딴 일","options":['
      '{"key":"x","label":"X"},{"key":"y","label":"Y"}],"recommend":"x"}';
  final now = DateTime(2026, 12, 14, 1, 6);

  File board(List<String> lines) {
    final d = Directory.systemTemp.createTempSync('standing');
    deleteAfterSessionEnds(d);
    return File('${d.path}/board.jsonl')
      ..writeAsStringSync(lines.map((l) => '$l\n').join());
  }

  BoardCard card(File records, String id) =>
      readBoard(records).firstWhere((c) => c.id == id);

  test('🚨options raised on an id where a question waits are refused — and '
      'the first question stands as it was', () {
    final records = board([
      '{"kind":"item","id":"W","at":"하는 중","title":"일","ts":"2026-12-14T00:00:00"}',
      asked,
    ]);
    final said = sayToRecords(records, [raisedAgain], now);
    expect(said.refusal, contains('답을 기다리는 질문이 이미 서 있습니다'));
    expect(said.refusal, contains('「앞 물음」'));
    expect(card(records, 'W-Q1').title, '앞 물음');
  });

  test('the refusal names the next number free — counting answered ones', () {
    final records = board([
      asked,
      '{"kind":"decision","id":"W-Q2","of":"W","at":"질문","title":"끝난 물음",'
          '"options":[{"key":"1","label":"A"}],"ts":"2026-12-13T00:00:00"}',
      '{"kind":"decision","id":"W-Q2","answer":"1","ts":"2026-12-13T01:00:00"}',
    ]);
    expect(
      sayToRecords(records, [raisedAgain], now).refusal,
      contains('**W-Q3**'),
    );
  });

  test('⛔`정정` changes the question on purpose', () {
    final records = board([asked]);
    final said = sayToRecords(
      records,
      [raisedAgain.replaceFirst('"at":"질문"', '"at":"정정"')],
      now,
    );
    expect(said.refusal, isNull);
    expect(card(records, 'W-Q1').title, '뒤 물음');
  });

  test('⛔a line that brings no options raises nothing — a note on a '
      'waiting question goes through', () {
    final records = board([asked]);
    expect(
      sayToRecords(records, ['{"id":"W-Q1","note":"덧붙임"}'], now).refusal,
      isNull,
    );
  });

  test('⛔a question written before its options takes them', () {
    final records = board([
      '{"kind":"decision","id":"W-Q1","at":"질문","title":"앞 물음",'
          '"ts":"2026-12-14T00:54:00"}',
    ]);
    expect(sayToRecords(records, [raisedAgain], now).refusal, isNull);
  });

  test('a new number raises its question as ever', () {
    final records = board([asked]);
    expect(
      sayToRecords(
        records,
        [raisedAgain.replaceFirst('"id":"W-Q1"', '"id":"W-Q2"')],
        now,
      ).refusal,
      isNull,
    );
  });
}
