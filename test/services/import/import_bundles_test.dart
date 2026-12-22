import 'package:anicel/src/models/import/cut_folder_parse.dart';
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

    test('⛔which is no name for the folder it is turned into', () {
      final turned = third.copyWith(
        numberSaid: '5',
        kind: ImportBundleKind.folder,
      );
      expect(turned.name, '003_gen');
      expect(turned.copyWith(nameSaid: 'BG').name, 'BG');
    });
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
