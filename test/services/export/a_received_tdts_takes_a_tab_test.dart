import 'dart:convert';

import 'package:anicel/src/services/export/received_tdts.dart';
import 'package:anicel/src/services/export/tdts_builder.dart'
    show tdtsFileIdentifier, tdtsSheetsCalled;
import 'package:flutter_test/flutter_test.dart';

/// 🗣️I-231-Q1 (유저 2026-12-20): 「받은 TDTS 에 새 탭으로 더하기. 탭이름은
/// 고른라벨. LO연출 이런식으로」 — and 「원래 탭은 한 글자도 안 바뀌고」 of
/// its card: the file handed over is another hand's work.
void main() {
  // A file as another program might space it: indented its own way, an
  // escape, a slash escaped, a number spelled out, words of no key of ours,
  // and brackets inside its writing.
  const received = '$tdtsFileIdentifier\n'
      '{\n'
      '  "timeSheets": [\n'
      '    { "header": {"cut": "12", "note": "a ] } \\" \\u3042 \\/"},\n'
      '      "timeTables": [\n'
      '        {"name": "LO", "duration": 24.0, "theirs": [1, [2, 3], {}]}\n'
      '      ]\n'
      '    },\n'
      '    { "timeTables": [ {"name":"LO"}, {"name":"LO 演出"} ] ,\n'
      '      "header" : { "cut" : " 57 " } }\n'
      '  ],\n'
      '  "version": 11\n'
      '}\n';

  Map<String, dynamic> ours(String cut, {int duration = 12}) => {
    'free': <Object>[],
    'header': {'cut': cut},
    'timeTables': [
      {'name': cut, 'duration': duration},
    ],
  };

  String withTab(
    String tab,
    List<Map<String, dynamic>> sheets, {
    bool replaced = false,
    String file = received,
  }) => ReceivedTdts.read(file)!.withTabs(
    tdtsSheetsCalled(tab, sheets),
    replaced: replaced,
    claimed: (name, taken) => '$name of ${taken.length + 1}',
  );

  /// The sheets of [file] as `cut: its tabs`.
  List<String> tabsOf(String file) => [
    for (final (:cut, :tabs) in ReceivedTdts.read(file)!.sheets)
      '$cut: ${tabs.join(' · ')}',
  ];

  /// What [after] has that [before] had not, if it is [before] with one
  /// piece put in — null for any other change.
  String? putInTo(String before, String after) {
    var head = 0;
    while (head < before.length && before[head] == after[head]) {
      head += 1;
    }
    final tail = before.substring(head);
    return after.endsWith(tail)
        ? after.substring(head, after.length - tail.length)
        : null;
  }

  test('it reads the cuts and the tabs a file has', () {
    expect(tabsOf(received), ['12: LO', '57: LO · LO 演出']);
  });

  test('a file of another kind, or one that will not read, is none', () {
    for (final other in [
      '',
      'exchangeDigitalTimeSheet Save Data\n{"timeSheets":[]}',
      '$tdtsFileIdentifier\n{"timeSheets":[',
      '$tdtsFileIdentifier\n{"version":11}',
      '$tdtsFileIdentifier\n[]',
    ]) {
      expect(ReceivedTdts.read(other), isNull, reason: other);
    }
    expect(ReceivedTdts.read('\uFEFF$received'), isNotNull);
    expect(
      ReceivedTdts.read(received.replaceAll('\n', '\r\n')),
      isNotNull,
    );
  });

  test('🎯our sheet is one more tab of the sheet of its cut, by the name it '
      'is given — and not a character of the file is another', () {
    final after = withTab('LO 演出', [ours('12')]);
    expect(tabsOf(after), ['12: LO · LO 演出', '57: LO · LO 演出']);
    final put = putInTo(received, after);
    expect(put, isNotNull, reason: 'one piece, and the rest as it was');
    expect(put, startsWith(',\n        {'), reason: 'spaced as its own are');
    expect(jsonDecode(put!.replaceFirst(',', '')), {
      'name': 'LO 演出',
      'duration': 12,
    });
  });

  test('every cut of a 겸용 group goes on its own sheet, whatever the order '
      'it is handed in', () {
    for (final sheets in [
      [ours('12'), ours('57')],
      [ours('57'), ours('12')],
    ]) {
      expect(
        tabsOf(withTab('原画', sheets)),
        ['12: LO · 原画', '57: LO · LO 演出 · 原画'],
      );
    }
  });

  test('a cut the file has no sheet of is a sheet more, at its end', () {
    final after = withTab('原画', [ours('58'), ours('12'), ours('59')]);
    expect(
      tabsOf(after),
      ['12: LO · 原画', '57: LO · LO 演出', '58: 原画', '59: 原画'],
    );
    expect((jsonDecode(after.split('\n').skip(1).join('\n')) as Map)['version'],
        11);
  });

  test('🎯where a tab of the name stands already it is replaced, or kept '
      'beside ours by another name', () {
    final replaced = withTab('LO', [ours('57', duration: 9)], replaced: true);
    expect(tabsOf(replaced), ['12: LO', '57: LO · LO 演出']);
    expect(
      replaced,
      received.replaceFirst(
        '{"name":"LO"}',
        jsonEncode({'name': 'LO', 'duration': 9}),
      ),
    );
    expect(
      tabsOf(withTab('LO', [ours('57')])),
      ['12: LO', '57: LO · LO 演出 · LO of 3'],
    );
    // Replacing where there is none to replace is adding.
    expect(
      tabsOf(withTab('LO 演出', [ours('12')], replaced: true)),
      ['12: LO · LO 演出', '57: LO · LO 演出'],
    );
  });

  test('a sheet of no tab, and a file of no sheet, take the first', () {
    const bare = '$tdtsFileIdentifier\n'
        '{"timeSheets":[{"header":{"cut":"12"},"timeTables":[ ]}]}';
    expect(tabsOf(withTab('LO', [ours('12')], file: bare)), ['12: LO']);
    const empty = '$tdtsFileIdentifier\n{"timeSheets":[],"version":11}';
    expect(
      tabsOf(withTab('LO', [ours('1'), ours('2')], file: empty)),
      ['1: LO', '2: LO'],
    );
  });

  test('two cuts of one name take two sheets', () {
    const twice = '$tdtsFileIdentifier\n{"timeSheets":['
        '{"header":{"cut":"12"},"timeTables":[{"name":"LO"}]}]}';
    expect(
      tabsOf(
        withTab('LO', [ours('12'), ours('12')], file: twice, replaced: true),
      ),
      ['12: LO', '12: LO'],
    );
  });
}
