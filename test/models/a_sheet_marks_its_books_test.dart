// D24 후반 — THE SHEET MARKS ITS BOOKS (유저 2026-09-25, 사진 셋; H103
// 2026-11-30 「색라벨이 미술쪽이면 북으로서 등장」): a picture row labelled
// 美術 — an image row, or an animation row holding one picture —, whatever
// its name and its correction, is a book; it sits at the boundary of the
// cel columns under it, tagged with its row's name and its picture's;
// several at one boundary share a tag (`a,b`); none under the first cel
// column, the one over the last marked. ↩️An image row the ACTION block
// counts was the book while 美術 was out of the labels (F-578, 11-10).
import 'package:flutter_test/flutter_test.dart';

import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/layer_kind.dart';
import 'package:anicel/src/models/layer_mark.dart';
import 'package:anicel/src/models/layer_process.dart';
import 'package:anicel/src/models/sheet_sources.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timesheet_document.dart';
import 'package:anicel/src/models/timesheet_info.dart';

Layer cels(String name, {bool onTimesheet = true}) => Layer(
  id: LayerId(name),
  name: name,
  frames: const [],
  onTimesheet: onTimesheet,
);

var _pictures = 0;

/// An image row holding one picture named [frame], labelled 미술LO — attached
/// to the row [attachedTo] names when it is given.
Layer picture(
  String name, {
  String? frame,
  LayerMark mark = const LayerMark(process: LayerProcess.art),
  bool onTimesheet = true,
  String? attachedTo,
}) {
  _pictures += 1;
  return Layer(
    id: LayerId('picture-$_pictures'),
    name: name,
    kind: LayerKind.image,
    mark: mark,
    onTimesheet: onTimesheet,
    attachedToLayerId: attachedTo == null ? null : LayerId(attachedTo),
    frames: [
      Frame(
        id: FrameId('picture-$_pictures-f'),
        duration: 1,
        strokes: const [],
        name: frame,
      ),
    ],
  );
}

/// A cut of [layers], bottom first.
Cut cutOf(List<Layer> layers) => Cut(
  id: const CutId('cut'),
  name: '1',
  duration: 24,
  canvasSize: const CanvasSize(width: 1920, height: 1080),
  layers: layers,
);

extension on SheetSources {
  /// Each boundary's books as a sheet tags them with every name written
  /// out.
  List<SheetBook> get tagged => actionBookTags(shortened: false);
}

/// [names] as books, each `row` or `row:picture`.
List<SheetBookName> booksNamed(List<String> names) => [
  for (final name in names)
    switch (name.split(':')) {
      [final row, final picture] => (row: row, picture: picture),
      _ => (row: name, picture: null),
    },
];

void main() {
  test('a book sits at the boundary of the cel columns under it, tagged '
      'with its row\'s name and its picture\'s — by its label, never by '
      'its name', () {
    final books = SheetSources.of(
      cut: cutOf([
        picture('BG', frame: '1'),
        cels('A'),
        picture('BOOK', frame: '1'),
        cels('B'),
        cels('C'),
        picture('BOOK', frame: '2'),
        picture(
          'LO',
          frame: '3',
          mark: const LayerMark(
            process: LayerProcess.art,
            revise: LayerRevise.director,
          ),
        ),
        picture(
          'BOOK',
          frame: '4',
          mark: const LayerMark.paper(LayerProcess.layout),
        ),
      ]),
    ).tagged;

    expect(books, [
      (boundary: 1, label: 'BOOK1'),
      (boundary: 3, label: 'BOOK2,LO3'),
    ]);
  });

  test('🗣️H103: an image row is a book where it is labelled 美術, whatever '
      'the correction — and under no other label, nor under none', () {
    // 유저 2026-11-30: 「색라벨이 미술쪽이면 북으로서 등장」.
    // ↩️F-578: LO, ラフ原, 原画 and no label made an image row the book.
    for (final label in everyLayerMark()) {
      final marked = SheetSources.of(
        cut: cutOf([cels('A'), picture('BOOK', frame: '1', mark: label)]),
      ).tagged;

      expect(
        marked,
        label.process == LayerProcess.art
            ? [(boundary: 1, label: 'BOOK1')]
            : isEmpty,
        reason: label.keySlug,
      );
    }
  });

  test('🗣️H103-Q4: an animation row labelled 美術 that holds one picture is '
      'marked as an image row is — and with more it is written in a column '
      'of the ACTION block, the columns over it counting it', () {
    // 유저 2026-11-30: 「애니메이션레이어인데 미술라벨인데 토메(1장홀드)면
    // 이미지레이어랑 동일하게. 북쪽에 적히도록」 · 「북이긴 한데, 타임시트
    // 자체는 셀쪽에 적힘 … bg나 북에서 타이밍을 적는 일이 있기때문」.
    Layer drawn(String name, int pictures) => Layer(
      id: LayerId(name),
      name: name,
      mark: const LayerMark(process: LayerProcess.art),
      frames: [
        for (var i = 1; i <= pictures; i += 1)
          Frame(
            id: FrameId('$name-$i'),
            duration: 1,
            strokes: const [],
            name: '$i',
          ),
      ],
    );

    final held = SheetSources.of(
      cut: cutOf([cels('A'), drawn('BOOK', 1), drawn('EMPTY', 0)]),
    );
    expect(held.tagged, [(boundary: 1, label: 'BOOK1,EMPTY')]);
    expect([for (final layer in held.actionLayers) layer.name], ['A']);

    final timed = SheetSources.of(
      cut: cutOf([cels('A'), drawn('BOOK', 2), drawn('TOP', 1)]),
    );
    expect([for (final layer in timed.actionLayers) layer.name], ['A', 'BOOK']);
    expect(timed.cellLayers, isEmpty);
    expect(timed.tagged, [(boundary: 2, label: 'TOP1')]);
  });

  test('a picture without a name tags the book with its row\'s alone', () {
    final books = SheetSources.of(
      cut: cutOf([cels('A'), picture('BOOK', frame: '  ')]),
    ).tagged;

    expect(books, [(boundary: 1, label: 'BOOK')]);
  });

  test('⛔the tag names the picture the row SHOWS — its bank holds a 겸용 '
      'cut\'s picture of the row too', () {
    // F-98 (유저 2026-09-12: 「이름 안정해지면 별개것임」): each 겸용 cut's
    // image row is born with a picture of its own, and every member's bank
    // holds all of them.
    Frame cel(String id, String name) =>
        Frame(id: FrameId(id), duration: 1, strokes: const [], name: name);
    final books = SheetSources.of(
      cut: cutOf([
        cels('A'),
        Layer(
          id: const LayerId('book'),
          name: 'BOOK',
          kind: LayerKind.image,
          mark: const LayerMark(process: LayerProcess.art),
          frames: [cel('theirs', '7'), cel('mine', '2')],
          timeline: const {
            0: TimelineExposure.drawing(FrameId('mine'), length: 1),
          },
        ),
      ]),
    ).tagged;

    expect(books, [(boundary: 1, label: 'BOOK2')]);
  });

  test('a row whose sheet switch is off marks nothing — the switch an '
      'image row kept for this', () {
    final books = SheetSources.of(
      cut: cutOf([
        cels('A'),
        picture('BOOK', frame: '1', onTimesheet: false),
      ]),
    ).tagged;

    expect(books, isEmpty);
  });

  test('an attach row marks nothing — it carries no sheet switch of its '
      'own (W5)', () {
    final books = SheetSources.of(
      cut: cutOf([cels('A'), picture('BOOK', frame: '1', attachedTo: 'A')]),
    ).tagged;

    expect(books, isEmpty);
  });

  test('only a picture row is a book — a conte row labelled 美術 is not', () {
    final books = SheetSources.of(
      cut: cutOf([
        cels('A'),
        Layer(
          id: const LayerId('board'),
          name: 'BOOK',
          kind: LayerKind.storyboard,
          frames: const [],
          mark: const LayerMark(process: LayerProcess.art),
        ),
      ]),
    ).tagged;

    expect(books, isEmpty);
  });

  test('the boundary counts the columns the sheet prints, not the rows', () {
    final books = SheetSources.of(
      cut: cutOf([
        cels('A'),
        cels('B', onTimesheet: false),
        picture('BOOK', frame: '1'),
      ]),
    ).tagged;

    expect(books, [(boundary: 1, label: 'BOOK1')]);
  });

  test('the sheet carries the books its sources give it', () {
    final document = TimesheetDocument.fromCut(
      cut: cutOf([cels('A'), picture('BOOK', frame: '1'), cels('B')]),
      projectName: 'P',
      fps: 24,
    );

    expect(document.books, [(boundary: 1, label: 'BOOK1')]);
  });

  group('🗣️F-576 (유저 2026-11-09): a tag leaves out the names the book '
      'before it wrote', () {
    test('a row named as the one before prints its picture alone — the '
        'user\'s own example', () {
      expect(
        sheetBookTag(
          booksNamed(['BOOK:1', 'BOOK:2', 'BOOK:3', 'boo:1', 'boo:2', 'BOOK:4']),
          shortened: true,
        ),
        'BOOK1,2,3,boo1,2,BOOK4',
      );
    });

    test('a book named as the one before, picture and all, is left out — '
        'and one with no picture name keeps its row\'s', () {
      expect(
        sheetBookTag(
          booksNamed(['BOOK:1', 'BOOK:2', 'BOOK:2', 'BOOK', 'BOOK']),
          shortened: true,
        ),
        'BOOK1,2,BOOK',
      );
    });

    test('taken off, every name is written out', () {
      expect(
        sheetBookTag(
          booksNamed(['BOOK:1', 'BOOK:2', 'BOOK:2', 'BOOK']),
          shortened: false,
        ),
        'BOOK1,BOOK2,BOOK2,BOOK',
      );
    });

    test('the sheet tags its books as the work\'s format says — shortened '
        'unless taken off', () {
      final cut = cutOf([
        cels('A'),
        picture('BOOK', frame: '1'),
        picture('BOOK', frame: '2'),
      ]);
      TimesheetDocument sheet(TimesheetInfo info) => TimesheetDocument.fromCut(
        cut: cut,
        projectName: 'P',
        fps: 24,
        info: info,
      );

      expect(sheet(TimesheetInfo.empty).books, [
        (boundary: 1, label: 'BOOK1,2'),
      ]);
      expect(
        sheet(
          TimesheetInfo.empty.copyWith(sheetBookNamesShortened: false),
        ).books,
        [(boundary: 1, label: 'BOOK1,BOOK2')],
      );
    });
  });
}
