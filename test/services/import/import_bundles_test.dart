import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/import/cut_folder_parse.dart';
import 'package:anicel/src/services/import/digital_sheet_cuts.dart';
import 'package:anicel/src/services/import/import_bundles.dart';
import 'package:flutter_test/flutter_test.dart';

/// THE BUNDLES OF THE IMPORT WINDOW — 🗣️I-233 (유저 2026-12-21): 「컷이라는
/// 항목이 폴더처럼 존재해서 거기다 드래그해서 항목을 넣을수있게」.
void main() {
  group('🎯the cut a folder is of, by its name', () {
    for (final (name, number) in [
      // The studios' own (`title_episode_cut_stage`, and a number alone).
      ('upn_02_063_lo_ss_k', '063'),
      ('003_gen', '003'),
      ('069_077_086_loeks', '069'),
      ('14', '14'),
      ('c012', '012'),
      ('cut39A', '39A'),
      ('カット 7', '7'),
      // The first of several marked as a cut's.
      ('c007_009', '007'),
      ('ep02_c014_015', '014'),
      // None, and more than one that no rule tells apart.
      ('LO', null),
      ('참고', null),
      ('s01-c012', null),
      ('012gen', null),
    ]) {
      test('$name is ${number ?? 'of none'}', () {
        expect(cutNumberInFolderName(name), number);
      });
    }
  });

  group('🎯the size of the cut a bundle makes', () {
    const first = CanvasSize(width: 1, height: 1);
    const second = CanvasSize(width: 2, height: 2);
    const third = CanvasSize(width: 3, height: 3);
    BundledPictures pictures(
      int numbered,
      CanvasSize? size, {
      bool onASheet = false,
    }) => (numbered: numbered, onASheet: onASheet, size: size);

    for (final (what, rows, size) in [
      ('a run\'s, past a picture before it',
          [pictures(0, first), pictures(8, second), pictures(8, third)],
          second),
      ('a row\'s a sheet calls, past a run before it',
          [pictures(8, first), pictures(1, second, onASheet: true)], second),
      ('a run\'s, past a numbered picture alone before it',
          [pictures(1, first), pictures(2, second)], second),
      ('a numbered picture\'s alone, past one of no number',
          [pictures(0, first), pictures(1, second)], second),
      ('the first picture\'s, none of them numbered',
          [pictures(0, first), pictures(0, second)], first),
      ('⚠️not of a row whose pixels could not be read',
          [pictures(8, null, onASheet: true), pictures(0, second)], second),
      ('none, with no picture', <BundledPictures>[], null),
    ]) {
      test('is $what', () => expect(sizeOfABundlesCut(rows), size));
    }
  });

  group('the number of a bundle\'s cut', () {
    const third = ImportBundle(1, folder: '003_gen');

    test('is its folder\'s, short of the zeros before it', () {
      expect(third.numberWith(const []), '3');
      expect(third.numberWith(const ['', ' ']), '3');
    });

    test('and the one a sheet in it says, where they are others', () {
      expect(third.numberWith(const ['57', '58']), '57');
      expect(third.numberWith(const ['57', '003']), '3');
      expect(const ImportBundle(1).numberWith(const ['012']), '12');
    });

    test('and the person\'s before either — none, too', () {
      expect(third.copyWith(numberSaid: '03A').numberWith(['57']), '03A');
      expect(third.copyWith(numberSaid: '').numberWith(['57']), '');
    });

    test('where nothing says one, its cut is called by the folder — but not '
        'where the person said none', () {
      const its = ImportBundle(1, folder: '참고');
      expect(its.numberWith(const []), '');
      expect(its.cutNameWith(const []), '참고');
      expect(its.cutNameWith(const ['57']), '57');
      expect(its.copyWith(numberSaid: '').cutNameWith(const []), '');
      expect(third.cutNameWith(const []), '3');
      expect(const ImportBundle(1).cutNameWith(const []), '');
    });

    test('⛔which is no name for the folder it is turned into', () {
      final turned = third.copyWith(
        numberSaid: '5',
        kind: ImportBundleKind.folder,
      );
      expect(turned.name, '003_gen');
      expect(turned.copyWith(nameSaid: 'BG').name, 'BG');
    });
  });

  group('the timesheets in a bundle', () {
    test('🎯are its cut\'s where they write its number, or none', () {
      expect(sheetsOfItsCut(['57', '012', ''], number: '12'), [
        false,
        true,
        true,
      ]);
    });

    test('and the first\'s are, where the person called it by a number none '
        'of them writes', () {
      expect(sheetsOfItsCut(['57', '58', '057'], number: '9'), [
        true,
        false,
        true,
      ]);
      expect(sheetsOfItsCut(const [], number: '9'), isEmpty);
    });

    const its = (its: true, own: SheetsOwnCut.none);
    const itsThere = (its: true, own: SheetsOwnCut.another);
    const itsOpen = (its: true, own: SheetsOwnCut.open);
    const other = (its: false, own: SheetsOwnCut.none);
    const otherThere = (its: false, own: SheetsOwnCut.another);
    const otherOpen = (its: false, own: SheetsOwnCut.open);
    for (final (kind, sheets, seats) in [
      (
        ImportBundleKind.cut,
        [its, itsThere, itsOpen, other, otherThere, otherOpen],
        [
          SheetSeat.newCut,
          SheetSeat.numbered,
          SheetSeat.open,
          SheetSeat.linked,
          SheetSeat.numbered,
          SheetSeat.open,
        ],
      ),
      (
        ImportBundleKind.folder,
        [its, itsThere, other, otherThere],
        [
          SheetSeat.open,
          SheetSeat.open,
          SheetSeat.linked,
          SheetSeat.numbered,
        ],
      ),
      (
        ImportBundleKind.newProject,
        [its, itsThere, other, otherThere],
        [
          SheetSeat.newCut,
          SheetSeat.newCut,
          SheetSeat.linked,
          SheetSeat.linked,
        ],
      ),
      (
        ImportBundleKind.media,
        [its, otherThere],
        [SheetSeat.nowhere, SheetSeat.nowhere],
      ),
    ]) {
      test('go where it does: a ${kind.name}', () {
        expect(seatsInABundle(kind, sheets), seats);
      });
    }
  });

  group('which rows stand in which', () {
    late ImportBundles bundles;
    late int first;
    late int second;

    /// The rows as they are laid out, each bundle by its folder.
    List<String> laid(List<String> keys) => [
      for (final (:bundle, :rows) in bundles.laidOut(keys))
        '${bundle?.folder ?? '-'}: ${rows.join(' ')}'.trim(),
    ];

    setUp(() {
      bundles = ImportBundles();
      first = bundles.add(folder: '14').id;
      second = bundles.add(folder: '16').id;
      bundles
        ..put(['a', 'b'], first)
        ..put(['c'], second);
    });

    test('🎯the ones in none first, then each bundle\'s, in the order the '
        'window has them', () {
      expect(laid(['b', 'x', 'c', 'a', 'y']), ['-: x y', '14: b a', '16: c']);
    });

    test('a row put in another is out of the one it was in, and one put in '
        'none out of any', () {
      bundles
        ..put(['b'], second)
        ..put(['c'], null);
      expect(laid(['a', 'b', 'c']), ['-: c', '14: a', '16: b']);
      expect(bundles.of('b')?.id, second);
      expect(bundles.of('c'), isNull);
    });

    test('a bundle let go of leaves its rows', () {
      bundles.dissolve(first);
      expect(laid(['a', 'b', 'c']), ['-: a b', '16: c']);
      bundles.put(['a'], first);
      expect(bundles.of('a'), isNull, reason: 'it is not there to be put in');
    });

    test('one all of whose rows landed is gone, and one with a row left, or '
        'that never had any, is not', () {
      final empty = bundles.add().id;
      bundles.landed(['a', 'c']);
      expect(bundles.all.map((bundle) => bundle.id), [first, empty]);
      expect(laid(['b']), ['-:', '14: b', ':']);
    });
  });
}
