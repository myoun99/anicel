import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/import/digital_sheet.dart';
import 'package:anicel/src/services/import/digital_sheet_cuts.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️(판단 = 관제 2026-12-22, 법 가): which cut a sheet starts on, one law —
/// the cases by their answers.
void main() {
  Cut cut(String id, String number, {String scene = ''}) => Cut(
    id: CutId(id),
    name: number,
    duration: 24,
    canvasSize: const CanvasSize(width: 8, height: 8),
    layers: const [],
    metadata: CutMetadata(scene: scene),
  );

  DigitalSheet sheet(String number, {String scene = ''}) =>
      DigitalSheet(cut: number, scene: scene, duration: 24);

  group('🎯where a sheet goes of itself', () {
    SheetComingIn coming(
      String number, {
      int set = 0,
      SheetsOwnCut own = SheetsOwnCut.none,
      PicturesBeside pictures = PicturesBeside.none,
      bool comes = true,
    }) => (
      number: number,
      own: own,
      set: set,
      pictures: pictures,
      comes: comes,
    );
    const open = SheetSeat.open;
    const numbered = SheetSeat.numbered;
    const newCut = SheetSeat.newCut;
    const linked = SheetSeat.linked;
    const nowhere = SheetSeat.nowhere;
    const here = PicturesBeside.here;
    const elsewhere = PicturesBeside.elsewhere;

    for (final (why, sheets, seats) in <(
      String,
      List<SheetComingIn>,
      List<SheetSeat>,
    )>[
      ('one by itself, of a number no cut has', [coming('12')], [open]),
      (
        'one of the open cut\'s number',
        [coming('12', own: SheetsOwnCut.open)],
        [open],
      ),
      (
        'one of another cut\'s, though it is alone',
        [coming('12', own: SheetsOwnCut.another)],
        [numbered],
      ),
      (
        'one of another cut\'s, though its pictures came with it',
        [coming('12', own: SheetsOwnCut.another, pictures: here)],
        [numbered],
      ),
      ('one with its pictures', [coming('12', pictures: here)], [open]),
      (
        'one whose pictures go to a project of their own',
        [coming('12', pictures: elsewhere)],
        [nowhere],
      ),
      (
        '…and one of them that a cut here is of',
        [coming('12', own: SheetsOwnCut.another, pictures: elsewhere)],
        [numbered],
      ),
      (
        'the 원화\'s file and the 동화\'s of one cut',
        [coming('12'), coming('12', set: 1)],
        [open, open],
      ),
      (
        'two files of two cuts',
        [coming('12'), coming('57', set: 1)],
        [newCut, newCut],
      ),
      (
        'one file of three cuts',
        [coming('12'), coming('57'), coming('58')],
        [newCut, linked, linked],
      ),
      (
        'one file of three cuts, the second there',
        [
          coming('12'),
          coming('57', own: SheetsOwnCut.another),
          coming('58'),
        ],
        [linked, numbered, linked],
      ),
      (
        'one file of two cuts, both there',
        [
          coming('12', own: SheetsOwnCut.open),
          coming('57', own: SheetsOwnCut.another),
        ],
        [open, numbered],
      ),
      (
        'sheets of two cuts that share their pictures',
        [coming('12', pictures: here), coming('57', pictures: here)],
        [open, linked],
      ),
      (
        '…the open cut the second one\'s',
        [
          coming('12', pictures: here),
          coming('57', pictures: here, own: SheetsOwnCut.open),
        ],
        [linked, open],
      ),
      (
        '…each in two files, the 원화\'s and the 동화\'s',
        [
          coming('12', pictures: here),
          coming('12', pictures: here),
          coming('57', pictures: here),
          coming('57', pictures: here),
        ],
        [open, open, linked, linked],
      ),
      (
        'sheets of two cuts, each with pictures of its own',
        [
          coming('12', pictures: here),
          coming('57', set: 1, pictures: here),
        ],
        [open, newCut],
      ),
      (
        '…the open cut the second one\'s',
        [
          coming('12', pictures: here),
          coming('57', set: 1, pictures: here, own: SheetsOwnCut.open),
        ],
        [newCut, open],
      ),
      (
        'one with its pictures, and one without',
        [coming('12'), coming('57', set: 1, pictures: here)],
        [newCut, open],
      ),
      (
        'one left out: the first of its set that comes has the pictures',
        [
          coming('12', pictures: here, comes: false),
          coming('57', pictures: here),
          coming('58', pictures: here),
        ],
        [open, open, linked],
      ),
      (
        'one left out of two by themselves: the other stays off the open cut',
        [coming('12', comes: false), coming('57', set: 1)],
        [newCut, newCut],
      ),
      (
        'one left out goes where it would if it came',
        [
          coming('12', pictures: here),
          coming('57', pictures: here, comes: false),
          coming('58', comes: false, set: 1, own: SheetsOwnCut.another),
        ],
        [open, linked, numbered],
      ),
    ]) {
      test(why, () {
        expect(seatsOfSheets(sheets, aCutIsOpen: true), seats);
        // No two numbers on one cut, whatever the case.
        final onTheOpen = {
          for (final (index, seat) in seats.indexed)
            if (seat == open && sheets[index].comes) sheets[index].number,
        };
        expect(onTheOpen.length, lessThan(2));
      });
    }

    test('with no cut open: on one of its own — or the one its pictures '
        'make', () {
      expect(seatsOfSheets([coming('12')], aCutIsOpen: false), [newCut]);
      expect(
        seatsOfSheets([coming('12', pictures: here)], aCutIsOpen: false),
        [open],
      );
    });
  });

  group('🎯the cut of a sheet\'s number', () {
    final cuts = [
      cut('a', '012'),
      cut('b', '12', scene: '3'),
      cut('c', '12', scene: '04'),
      cut('d', '39A'),
      cut('e', '39A'),
      cut('f', '7', scene: '1'),
      cut('g', ''),
    ];
    for (final (why, asked, open, found) in <(
      String,
      DigitalSheet,
      String?,
      String?,
    )>[
      ('its zeros say nothing', sheet('0012'), null, 'a'),
      ('nor its width, nor its case', sheet('３９a'), null, 'd'),
      ('the open one of two', sheet('39A'), 'e', 'e'),
      ('one of its scene', sheet('12', scene: '4'), 'a', 'c'),
      (
        'one with no scene, where none is of the sheet\'s',
        sheet('12', scene: '9'),
        'b',
        'a',
      ),
      ('a sheet with none: a cut with none first', sheet('12'), 'b', 'a'),
      ('…and one with a scene where that is all', sheet('7'), null, 'f'),
      ('no cut of another scene', sheet('7', scene: '2'), 'f', null),
      ('none of the number', sheet('13'), 'a', null),
      ('a sheet with no number is no cut\'s', sheet(' '), 'g', null),
    ]) {
      test(why, () {
        expect(
          CutsByNumber(cuts)
              .of(
                asked,
                open: cuts.where((cut) => cut.id.value == open).firstOrNull,
              )
              ?.id
              .value,
          found,
        );
      });
    }

    test('two sheets are of one cut by the number and the scene, or — with '
        'none written — by their files', () {
      String number(DigitalSheet of) => sheetNumberOf(of, place: 'c012#1');
      expect(number(sheet('012')), number(sheet('12')));
      expect(number(sheet('12')), isNot(number(sheet('12', scene: '3'))));
      expect(number(sheet('')), 'c012#1');
    });
  });

  group('🎯the sheets a picture came with', () {
    List<int> of(
      String picture,
      List<String> sheets, {
      List<String>? numbers,
    }) => SheetsInFolders(
      sheets,
      numbers: numbers ?? [for (final _ in sheets) ''],
    ).ofAPicture(picture);

    test('those in its folder, or in the nearest over it — not another '
        'cut\'s', () {
      const sheets = [r'C:\work\c012\012.xdts', r'C:\work\c013\013.xdts'];
      expect(of(r'C:\work\c012\A\0001.png', sheets), [0]);
      expect(of('c:/Work/C013/B1.png', sheets), [1]);
      expect(of(r'C:\work\bg\bg.png', sheets), [0, 1]);
      expect(of(r'D:\bg.png', sheets), [0, 1]);
    });

    test('beside the folder of the pictures as well as over it', () {
      const sheets = ['/w/c012/ts/a.xdts', '/w/c013/ts/a.xdts'];
      expect(of('/w/c013/A/1.png', sheets), [1]);
    });

    test('of several as near, the one whose number their folder says — and '
        'all, where it says every one\'s or none\'s', () {
      const sheets = ['/w/ts/12.xdts', '/w/ts/13.xdts', '/w/ts/14.xdts'];
      const numbers = ['12', '013', '14'];
      expect(of('/w/c012/A/1.png', sheets, numbers: numbers), [0]);
      expect(of('/w/csm_13/A/1.png', sheets, numbers: numbers), [1]);
      expect(of('/w/12_13/1.png', sheets, numbers: numbers), [0, 1]);
      expect(of('/w/A/1.png', sheets, numbers: numbers), [0, 1, 2]);
    });

    test('are one set, as the sheets of one file are', () {
      const files = ['a.tdts', 'a.tdts', 'b.xdts', 'c.xdts', 'd.xdts'];
      expect(sheetSets(files, const []), [0, 0, 2, 3, 4]);
      expect(
        sheetSets(files, const [
          [2, 3],
          [4],
        ]),
        [0, 0, 2, 2, 4],
      );
      // A picture of a file's one cut and another file's: all of them.
      expect(
        sheetSets(files, const [
          [2, 3],
          [1, 3],
        ]),
        [0, 0, 0, 0, 4],
      );
    });
  });
}
