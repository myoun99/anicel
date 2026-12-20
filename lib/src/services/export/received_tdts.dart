import 'dart:convert';

import '../../core/json_text.dart';
import 'tdts_builder.dart' show tdtsFileIdentifier;

/// A sheet of a [ReceivedTdts]: the cut its header names, and its tabs by
/// name — a tab is one of its tables, each with a name, a worker and
/// directions of its own.
typedef ReceivedTdtsSheet = ({String cut, List<String> tabs});

/// A TDTS file handed over, which takes a sheet of ours as one more tab.
///
/// 🗣️I-231 (유저 2026-12-20): 「tdts에는 탭이라는게 있어서 거기서 LO공정떄의
/// 시트, LO연출떄의 시트등 버전을 나눌수있음 … 기존 tdts에서 새 탭으로서
/// 출력?」 — Q1 = 「받은 TDTS 에 새 탭으로 더하기. 탭이름은 고른라벨」.
///
/// 🚨What it holds stays as it was written, to the character: a tab is put
/// between its characters ([JsonText]), never by writing the file again.
final class ReceivedTdts {
  ReceivedTdts._(this._head, this._body, this._list, this._sheets);

  /// [content] as one, or null where it is no TDTS.
  static ReceivedTdts? read(String content) {
    final line = content.indexOf('\n');
    // A file another program wrote may open with a byte order mark.
    final identifier = line < 0
        ? ''
        : content.substring(0, line).replaceFirst('\uFEFF', '').trim();
    if (identifier != tdtsFileIdentifier) {
      return null;
    }
    final body = JsonText(content.substring(line + 1));
    final Object? json;
    try {
      json = jsonDecode(body.text);
    } on FormatException {
      return null;
    }
    if (json is! Map || json['timeSheets'] is! List) {
      return null;
    }
    final list = _membersOf(body, body.valueFrom(0))['timeSheets']!;
    final spans = body.elementsOf(list);
    return ReceivedTdts._(content.substring(0, line + 1), body, list, [
      for (final (index, sheet) in (json['timeSheets'] as List).indexed)
        if (sheet case {
          'header': final Map<String, dynamic> header,
          'timeTables': final List<dynamic> tables,
        })
          (
            cut: '${header['cut'] ?? ''}'.trim(),
            tabs: [
              for (final table in tables)
                switch (table) {
                  {'name': final String name} => name.trim(),
                  _ => '',
                },
            ],
            tables: _membersOf(body, spans[index])['timeTables']!,
          ),
    ]);
  }

  final String _head;
  final JsonText _body;

  /// Where its list of sheets stands in [_body].
  final JsonSpan _list;
  final List<({String cut, List<String> tabs, JsonSpan tables})> _sheets;

  List<ReceivedTdtsSheet> get sheets => [
    for (final (:cut, :tabs, tables: _) in _sheets) (cut: cut, tabs: tabs),
  ];

  /// The file with [timeSheets] of ours ([tdtsTimeSheet]) in it, each the
  /// tab called [tab] — by the name it has, where that is empty — of the
  /// sheet of its cut: a sheet more, at the end, where the file has none of
  /// it.
  ///
  /// A sheet that has a tab of the name already has it [replaced], or keeps
  /// it and takes ours by the name [claimed] answers of it and the ones
  /// taken.
  String withTab(
    String tab,
    List<Map<String, dynamic>> timeSheets, {
    required bool replaced,
    required String Function(String name, List<String> taken) claimed,
  }) {
    // Each piece with the characters it stands in the place of, last first:
    // a piece put in moves none of the ones still to come.
    final pieces = <({int start, int end, String text})>[];
    void putLast(JsonSpan list, List<String> more) {
      final (:at, :text) = _body.lastIn(list, more);
      pieces.add((start: at, end: at, text: text));
    }

    final added = <String>[];
    // One of the file's to one of ours: two cuts of one name have two.
    final free = [..._sheets];
    for (final ours in timeSheets) {
      final cut = '${(ours['header'] as Map)['cut']}'.trim();
      final sheet = free.where((sheet) => sheet.cut == cut).firstOrNull;
      free.remove(sheet);
      final table = (ours['timeTables'] as List).first as Map<String, dynamic>;
      final called = (tab.isEmpty ? '${table['name']}' : tab).trim();
      if (sheet == null) {
        added.add(
          jsonEncode({
            ...ours,
            'timeTables': [
              {...table, 'name': called},
            ],
          }),
        );
        continue;
      }
      final at = sheet.tabs.indexOf(called);
      if (at >= 0 && replaced) {
        final (:start, :end) = _body.elementsOf(sheet.tables)[at];
        pieces.add((
          start: start,
          end: end,
          text: jsonEncode({...table, 'name': called}),
        ));
        continue;
      }
      final name = at < 0 ? called : claimed(called, sheet.tabs);
      putLast(sheet.tables, [jsonEncode({...table, 'name': name})]);
    }
    if (added.isNotEmpty) {
      putLast(_list, added);
    }
    pieces.sort((a, b) => b.start.compareTo(a.start));
    var text = _body.text;
    for (final (:start, :end, text: piece) in pieces) {
      text = text.replaceRange(start, end, piece);
    }
    return '$_head$text';
  }

  static Map<String, JsonSpan> _membersOf(JsonText body, JsonSpan object) =>
      body.membersOf(object, decode: (key) => jsonDecode(key) as String);
}
