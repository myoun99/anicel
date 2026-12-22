import 'dart:convert';
import 'dart:math' as math;

import '../../models/import/digital_sheet.dart';
import '../../models/inbetween_mark.dart';
import '../../models/layer.dart';
import '../../models/sheet_sources.dart' show SheetBook;
import '../../models/xdts_sheet_half.dart';
import '../export/digital_sheet_spans.dart' show xdtsHyphen;
import '../export/digital_sheet_terms.dart';
import '../export/tdts_builder.dart';
import '../export/xdts_builder.dart';

/// The sheets [content] holds, cut by cut, each its timetables in their
/// order — a TDTS's `timeSheets`, one a cut, whose tables are the tabs of its
/// window in the Toei's program; an XDTS's first table alone (XDTS Viewer and
/// OpenToonz read no other) — or null where it is neither file. What a sheet
/// lacks is read as not written; a table with no length is left out, and a
/// cut with no other.
///
/// [half] is the block an XDTS's cel field is, which the file does not say:
/// its name does where it wears a mark ([xdtsHalfNamed]) — null where
/// nothing says it ([DigitalSheet.eitherBlock]).
///
/// The words of both formats are the writers' own (`xdts_builder.dart` ·
/// `tdts_builder.dart` · `digital_sheet_terms.dart`): what one writes the
/// other reads.
List<List<DigitalSheet>>? readDigitalSheets(
  String content, {
  required XdtsSheetHalf? half,
}) {
  // A file another program wrote may open with a byte order mark.
  final text = content.startsWith('\uFEFF') ? content.substring(1) : content;
  final head = text.indexOf('\n');
  if (head < 0) {
    return null;
  }
  final identifier = text.substring(0, head).trim();
  if (identifier != xdtsFileIdentifier && identifier != tdtsFileIdentifier) {
    return null;
  }
  final Object? json;
  try {
    json = jsonDecode(text.substring(head + 1));
  } on FormatException {
    return null;
  }
  final body = _map(json);
  if (identifier == xdtsFileIdentifier) {
    final tables = _maps(body['timeTables']);
    return [
      if (tables.isNotEmpty)
        if (_sheetOf(_map(body['header']), tables.first, celBlocks: (
          action: half == XdtsSheetHalf.genga ? xdtsFieldCell : null,
          cell: half == XdtsSheetHalf.douga ? xdtsFieldCell : null,
          either: half == null ? xdtsFieldCell : null,
        )) case final sheet?)
          [sheet],
    ];
  }
  return [
    for (final sheet in _maps(body['timeSheets']))
      [
        for (final table in _maps(sheet['timeTables']))
          ?_sheetOf(_map(sheet['header']), table, celBlocks: (
            action: tdtsFieldAction,
            cell: tdtsFieldCell,
            either: null,
          )),
      ],
  ].where((tabs) => tabs.isNotEmpty).toList();
}

/// The block the XDTS file called [name] holds: the one its name is marked
/// for ([XdtsSheetHalf.nameMark]) — null where it wears no mark, as no other
/// program's does.
///
/// ↩️The ACTION block where it wore none (판단 = 관제, 유저가 맡김
/// 2026-12-20): a cut whose one A is a 동화 row had a second A made beside it.
/// The ACTION block is the first asked since 2026-12-22, not the only one
/// (`layCelColumns`).
XdtsSheetHalf? xdtsHalfNamed(String name) => XdtsSheetHalf.values
    .where((half) => name.toLowerCase().contains(half.nameMark))
    .firstOrNull;

/// The cut [table] is, under its sheet's [header] — null for one that runs
/// no frames. [celBlocks] are the fields its cel blocks stand in, null for
/// one the file has not.
DigitalSheet? _sheetOf(
  Map<String, dynamic> header,
  Map<String, dynamic> table, {
  required ({int? action, int? cell, int? either}) celBlocks,
}) {
  final duration = _int(table['duration']) ?? 0;
  if (duration < 1) {
    return null;
  }
  final names = {
    for (final heading in _maps(table['timeTableHeaders']))
      _int(heading['fieldId']): [
        for (final name in _list(heading['names'])) _words(name),
      ],
  };
  final tracks = {
    for (final field in _maps(table['fields']))
      _int(field['fieldId']): {
        for (final track in _maps(field['tracks']))
          _int(track['trackNo']): _writtenOn(track, duration),
      },
  };

  /// Field [id]'s rows, one a name of its heading and one a track past
  /// them — the row named as it is, its frames as they are written.
  List<({String name, List<_Written> written})> rowsOf(int id) {
    final named = names[id] ?? const [];
    final laid = tracks[id] ?? const {};
    final last = laid.keys.nonNulls.fold(
      named.length - 1,
      (last, track) => track > last ? track : last,
    );
    return [
      for (var row = 0; row <= last; row += 1)
        (
          name: row < named.length ? named[row] : '',
          written: laid[row] ?? const [],
        ),
    ];
  }

  List<DigitalSheetCelRow>? celRowsOf(int? id) => id == null
      ? null
      : [
          for (final (:name, :written) in rowsOf(id))
            (
              name: name,
              cels: [
                for (final cel in _celsOf(
                  _withMarksOf(name, written),
                  duration,
                ))
                  ?_celOnSheet(cel),
              ],
            ),
        ];

  return DigitalSheet(
    cut: _words(header['cut']),
    scene: _words(header['scene']),
    episode: _words(header['episode']),
    tab: _words(table['name']),
    duration: duration,
    action: celRowsOf(celBlocks.action),
    cell: celRowsOf(celBlocks.cell),
    eitherBlock: celRowsOf(celBlocks.either),
    dialogs: [
      for (final (:name, :written) in rowsOf(xdtsFieldDialog))
        (
          name: name,
          lines: [
            for (final span in _spansOf(written)) ?_lineOnSheet(_lineOf(span)),
          ],
        ),
    ],
    cameraworks: [
      for (final (:name, :written) in rowsOf(xdtsFieldCamerawork))
        (
          name: name,
          works: [
            for (final span in _spansOf(written))
              ?_cameraworkOnSheet(_cameraworkOf(span)),
          ],
        ),
    ],
    books: _booksOf(table),
    memo: _words(table['direction']),
  );
}

/// What a track writes on one frame: its values, and the ring beside them.
typedef _Written = ({int frame, List<String> values, InbetweenMark? ring});

/// What [track] writes up to the sheet's end, in frame order.
///
/// What stands before the first frame is read too: what it holds may run on
/// into the sheet ([_onSheet]).
List<_Written> _writtenOn(Map<String, dynamic> track, int duration) {
  final written = <_Written>[];
  for (final entry in _maps(track['frames'])) {
    final frame = _int(entry['frame']);
    final items = _maps(entry['data']);
    if (frame == null || frame >= duration || items.isEmpty) {
      continue;
    }
    written.add((
      frame: frame,
      values: [for (final value in _list(items.first['values'])) _words(value)],
      ring: _ringOf(items),
    ));
  }
  return written..sort((a, b) => a.frame.compareTo(b.frame));
}

/// What is [written] on the column called [name], a mark spelled as a cel of
/// it read as the mark: `ACK_1` on A is ○ and `ACK_2` ●, as the Toei's program
/// writes them where it writes A's cel 1 `A0001` — the CELL block's XDTS
/// (its own files, 검증/메인PC 2026-12-22).
List<_Written> _withMarksOf(String name, List<_Written> written) => [
  for (final (:frame, :values, :ring) in written)
    (
      frame: frame,
      values: switch (values.firstOrNull) {
        final value when value == '${name}CK_1' => const [xdtsTick1],
        final value when value == '${name}CK_2' => const [xdtsTick2],
        _ => values,
      },
      ring: ring,
    ),
];

/// The ring [items] draw around a number, in either spelling: the number
/// item's option, or the XDTS Viewer's item beside it ([xdtsCelMark1]).
InbetweenMark? _ringOf(List<Map<String, dynamic>> items) {
  final said = {
    for (final item in items) ...[
      ..._list(item['options']),
      if (_int(item['id']) != 0) ..._list(item['values']),
    ],
  };
  if (said.contains(xdtsOptionKeyframe) || said.contains(xdtsCelMark1)) {
    return InbetweenMark.one;
  }
  if (said.contains(xdtsOptionReferenceframe) || said.contains(xdtsCelMark2)) {
    return InbetweenMark.two;
  }
  return null;
}

/// The drawings [row] shows over a sheet of [duration] frames, as a sheet
/// our writers made of it reads back ([digitalSheetCelColumn]) — what tells
/// a row a sheet has nothing new for.
List<DigitalSheetCel> celsOnSheetOf(
  Layer row, {
  required int duration,
  required int playbackFrameCount,
  required InbetweenMark unnamedMark,
}) => _celsOf([
  for (final (:frame, :value, :ring) in digitalSheetCelColumn(
    row,
    duration: duration,
    playbackFrameCount: playbackFrameCount,
    unnamedMark: unnamedMark,
  ))
    (frame: frame, values: [value], ring: ring),
], duration);

/// The drawings a cel column's [written] values hold on it: a number to the
/// next, or to the empty cell, or to the sheet's end — a division mark
/// inside one is that drawing's, and one with none before it a drawing
/// wearing it.
List<DigitalSheetCel> _celsOf(List<_Written> written, int duration) {
  final cels = <DigitalSheetCel>[];
  ({int start, String? number, InbetweenMark? headMark})? held;
  var marks = <int, InbetweenMark>{};

  void close(int end) {
    if (held case (:final start, :final number, :final headMark)) {
      cels.add((
        start: start,
        length: end - start,
        number: number,
        headMark: headMark,
        marks: marks,
      ));
    }
    held = null;
    marks = {};
  }

  for (final (:frame, :values, :ring) in written) {
    final value = values.firstOrNull ?? '';
    final mark = switch (value) {
      xdtsTick1 => InbetweenMark.one,
      xdtsTick2 => InbetweenMark.two,
      _ => null,
    };
    if (value.isEmpty || value == xdtsHyphen) {
      continue;
    }
    if (mark != null && held != null) {
      marks[frame - held!.start] = mark;
      continue;
    }
    close(frame);
    if (value != xdtsNullCell) {
      held = (
        start: frame,
        number: mark == null ? value : null,
        headMark: mark ?? ring,
      );
    }
  }
  close(duration);
  return cels;
}

/// What the sheet has, from its first frame on, of a block of [length] that
/// starts at [start]: [rest], told where that starts, how long it is and how
/// many frames went before the sheet. Null where all of them did.
///
/// 🐛2026-12-22 (상담): a cel written at frame -3 was left out whole, and a row
/// with no other was blank. OpenToonz lays such a value on the first frame,
/// and says where it met one: 「Handle negative frame data (CSP export
/// anomaly)」 (`xdtsio.cpp`, `getCellFrameIdTrack`).
T? _onSheet<T>(
  int start,
  int length,
  T Function(int start, int length, int before) rest,
) {
  final before = math.max(0, -start);
  return before >= length ? null : rest(start + before, length - before, before);
}

DigitalSheetCel? _celOnSheet(DigitalSheetCel cel) => _onSheet(
  cel.start,
  cel.length,
  (start, length, before) => (
    start: start,
    length: length,
    number: cel.number,
    headMark: cel.headMark,
    marks: {
      for (final MapEntry(key: at, value: mark) in cel.marks.entries)
        if (at > before) at - before: mark,
    },
  ),
);

DigitalSheetLine? _lineOnSheet(DigitalSheetLine line) => _onSheet(
  line.start,
  line.length,
  (start, length, _) => (
    start: start,
    length: length,
    speaker: line.speaker,
    words: line.words,
  ),
);

/// The camera of [work] is where it stands on the frames that are left.
DigitalSheetCamerawork? _cameraworkOnSheet(DigitalSheetCamerawork work) =>
    _onSheet(
      work.start,
      work.length,
      (start, length, before) => (
        start: start,
        length: length,
        term: work.term,
        text: work.text,
        endA: work.endA,
        endB: work.endB,
        camera: work.camera?.sublist(before),
      ),
    );

/// One value of a dialog or camerawork track and the frames it lasts: its
/// own and the hyphens right after it.
typedef _Span = ({int start, List<List<String>> frames});

/// The spans [written] holds. A null cell is no span: what our files up to
/// 1.0.0 opened a gap with.
Iterable<_Span> _spansOf(List<_Written> written) sync* {
  _Span? span;
  for (final (:frame, :values, ring: _) in written) {
    final first = values.firstOrNull ?? '';
    final running = span != null && frame == span.start + span.frames.length;
    if (first == xdtsHyphen) {
      if (running) {
        span.frames.add(values);
      }
      continue;
    }
    if (span != null) {
      yield span;
      span = null;
    }
    if (first != xdtsNullCell && values.any((value) => value.isNotEmpty)) {
      span = (start: frame, frames: [values]);
    }
  }
  if (span != null) {
    yield span;
  }
}

/// [span] as a line: the speaker and the words, or the words alone where it
/// carries one value. A head with no words writes a mark
/// (`digitalSheetDialogSpans`), which is none.
DigitalSheetLine _lineOf(_Span span) {
  final values = span.frames.first;
  final words = values.length > 1 ? values[1] : values.first;
  return (
    start: span.start,
    length: span.frames.length,
    speaker: values.length > 1 ? values.first : '',
    words: words == xdtsTick1 || words == xdtsTick2 ? '' : words,
  );
}

/// `(A→B)` at the end of a writing, an end of it empty where none was named.
final RegExp _namedEnds = RegExp(r'\(([^()→]*)→([^()→]*)\)$');

/// [span] as a camerawork instruction: its first value the term — a TDTS's
/// by its place in the list ([digitalSheetTerms]) — with what else is
/// written in the value beside it, or after the term in the one value, as
/// our files up to 1.0.0 wrote 「PAN (A→B)」.
DigitalSheetCamerawork _cameraworkOf(_Span span) {
  final first = span.frames.first;
  final place = int.tryParse(first.first);
  final said = place != null && place >= 0 && place < digitalSheetTerms.length
      ? digitalSheetTerms[place]
      : first.first;
  final beside = first.length > 1 && double.tryParse(first[1]) == null
      ? first[1]
      : null;
  final writing = beside ?? said;
  final ends = _namedEnds.firstMatch(writing);
  final rest = writing.substring(0, ends?.start ?? writing.length).trim();
  String? named(int end) => switch (ends?.group(end)) {
    null || '' => null,
    final name => name,
  };
  return (
    start: span.start,
    length: span.frames.length,
    term: beside == null ? rest : said,
    text: beside == null ? '' : rest,
    endA: named(1),
    endB: named(2),
    camera: _cameraOn(span.frames),
  );
}

/// Where the camera stands on each of [frames] — null where one of them
/// does not carry the six numbers.
List<DigitalSheetCameraValue>? _cameraOn(List<List<String>> frames) {
  final stood = <DigitalSheetCameraValue>[];
  for (final values in frames) {
    final numbers = [
      for (final value in values.skip(1).take(6)) ?double.tryParse(value),
    ];
    if (numbers.length != 6 || numbers.any((number) => !number.isFinite)) {
      return null;
    }
    stood.add((
      x: numbers[0],
      y: numbers[1],
      scale: numbers[2],
      rotation: numbers[3],
      pivotX: numbers[4],
      pivotY: numbers[5],
    ));
  }
  return stood;
}

/// The ACTION block's books ([SheetBook]), as the TDTS's writer tags them.
List<SheetBook> _booksOf(Map<String, dynamic> table) => [
  for (final books in _maps(table['books']))
    if (_int(books['fieldId']) == tdtsFieldAction)
      for (final track in _maps(books['tracks']))
        if (_int(track['trackNo']) case final boundary?)
          for (final text in _list(track['texts']))
            (boundary: boundary, label: _words(text)),
];

/// The file is another program's, so nothing in it is taken on trust: what
/// is not of the kind asked for is read as not written.
List<Object?> _list(Object? json) => json is List ? json : const [];

Map<String, dynamic> _map(Object? json) =>
    json is Map<String, dynamic> ? json : const {};

List<Map<String, dynamic>> _maps(Object? json) => [
  for (final item in _list(json))
    if (item is Map<String, dynamic>) item,
];

int? _int(Object? json) => switch (json) {
  final int number => number,
  final double number when number.isFinite => number.toInt(),
  final String text => int.tryParse(text),
  _ => null,
};

String _words(Object? json) => switch (json) {
  final String text => text,
  final num number => '$number',
  _ => '',
};
