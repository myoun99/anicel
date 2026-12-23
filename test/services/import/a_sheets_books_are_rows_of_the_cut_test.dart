import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/import/digital_sheet.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/sheet_sources.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/services/import/digital_sheet_rows.dart';
import 'package:flutter_test/flutter_test.dart';

/// THE BOOKS A SHEET MARKS STAND IN THE CUT AS 美術 ROWS, each over the
/// column it is marked over (card a-digital-timesheet-comes-in-and-goes-
/// out-whole).
void main() {
  Layer row(
    String name, {
    LayerKind kind = LayerKind.animation,
    LayerProcess process = LayerProcess.key,
    String? picture,
  }) => Layer(
    id: LayerId('row-$name-${picture ?? ''}'),
    name: name,
    kind: kind,
    mark: LayerMark(process: process),
    frames: [
      if (picture != null)
        Frame(id: FrameId('$name-$picture'), duration: 1, name: picture),
    ],
    timeline: {
      if (picture != null)
        0: TimelineExposure.drawing(FrameId('$name-$picture'), length: 24),
    },
  );

  Layer book(String name, {String? picture}) => row(
    name,
    kind: LayerKind.image,
    process: LayerProcess.art,
    picture: picture,
  );

  List<Layer> laid(
    List<SheetBook> books,
    List<Layer> layers, {
    Set<LayerId> pictured = const {},
  }) {
    var made = 0;
    return layBooks(
      DigitalSheet(
        cut: '',
        duration: 24,
        books: books,
        action: const <DigitalSheetCelRow>[
          (name: 'A', cels: []),
          (name: 'B', cels: []),
          (name: 'C', cels: []),
        ],
      ),
      marked: sheetBooksOf(layers),
      on: (
        layers: layers,
        brought: const {},
        holdsAPicture: (row, _) => pictured.contains(row),
        spokenFor: const {},
      ),
      nextLayerId: () => LayerId('made-${made += 1}'),
    );
  }

  List<String> named(List<Layer> rows) => [for (final row in rows) row.name];

  test('🎯a tag is a row a book, over the column it is marked over', () {
    final rows = laid(
      const [(boundary: 1, label: 'BOOK1,2,boo1'), (boundary: 3, label: 'BG')],
      [row('A'), row('B'), row('C')],
    );
    expect(named(rows), ['A', 'BOOK1', 'BOOK2', 'boo1', 'B', 'C', 'BG']);
    expect(
      [
        for (final row in rows)
          if (layerMarksSheetBook(row)) row.name,
      ],
      ['BOOK1', 'BOOK2', 'boo1', 'BG'],
      reason: 'and the cut\'s own sheet marks them as it was told',
    );
    expect(sheetBooksOf(rows).map((marked) => marked.boundary), [1, 3]);
  });

  // 🐛2026-12-22 (상담): it went over the first.
  test('🎯before the first column, it is under that one\'s row — or the first '
      'there is', () {
    const first = [(boundary: 0, label: 'BOOK')];
    expect(named(laid(first, [row('A'), row('B')])), ['BOOK', 'A', 'B']);
    expect(named(laid(first, [row('B'), row('C')])), ['BOOK', 'B', 'C']);
  });

  test('over a column the cut has no row for, it stands on the nearest '
      'below', () {
    expect(
      named(laid(const [(boundary: 2, label: 'BOOK')], [row('A'), row('C')])),
      ['A', 'BOOK', 'C'],
    );
  });

  test('over the column\'s own row, not one of its name that corrects it', () {
    final corrects = row('A').copyWith(
      id: const LayerId('corrects'),
      mark: const LayerMark(
        process: LayerProcess.key,
        revise: LayerRevise.animationDirector,
      ),
    );
    expect(
      [
        for (final row in laid(
          const [(boundary: 1, label: 'BOOK')],
          [corrects, row('C'), row('A'), row('B')],
        ))
          row.id.value,
      ],
      ['corrects', 'row-C-', 'row-A-', 'made-1', 'row-B-'],
    );
  });

  test('over the row the column is laid on: of two of its name, the one with a '
      'picture', () {
    final blank = row('A').copyWith(id: const LayerId('blank'));
    final drawn = row('A', picture: '1');
    expect(
      [
        for (final row in laid(
          const [(boundary: 1, label: 'BOOK')],
          [blank, row('C'), drawn, row('B')],
          pictured: {drawn.id},
        ))
          row.id.value,
      ],
      ['blank', 'row-C-', 'row-A-1', 'made-1', 'row-B-'],
    );
  });

  test('🎯a book that is there is not made again: by the name it prints, by '
      'its row\'s own, or in a tag of ours that leaves names out', () {
    for (final (label, there) in [
      ('BOOK1', [book('BOOK', picture: '1')]),
      ('BOOK1', [book('BOOK1', picture: '3')]),
      ('BOOK1', [row('BOOK1')]),
      ('BOOKx,y', [book('BOOK', picture: 'x'), book('BOOK', picture: 'y')]),
    ]) {
      final layers = [row('A'), ...there, row('B')];
      expect(laid([(boundary: 1, label: label)], layers), layers);
    }
    expect(
      named(
        laid(
          const [(boundary: 1, label: 'BOOK1,2')],
          [row('A'), book('BOOK1'), row('B')],
        ),
      ),
      ['A', 'BOOK1', 'BOOK2', 'B'],
      reason: 'a new one over the one there',
    );
  });

  test('a tag typed by hand, with whatever comma', () {
    expect(bookNamesIn('BOOK1、2 ，3'), ['BOOK1', 'BOOK2', 'BOOK3']);
    expect(bookNamesIn('BG10,11'), ['BG10', 'BG11']);
    expect(bookNamesIn('1,2'), ['1', '2']);
    expect(bookNamesIn(' , '), isEmpty);
  });
}
