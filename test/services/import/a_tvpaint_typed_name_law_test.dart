import 'package:anicel/src/services/import/tvp_typed_names.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️tvpp-repeats-of-one-name-come-in-as-1-1-Q1 (유저 2026-12-01)
/// 「같은 그림은 한 셀 · 다른 그림은 다음 숫자」, and 「셀란엔 숫자만들어가」:
/// what a TVPaint layer's typed names make of its drawings, asked of the
/// one law the plan and the bake both ask ([tvpCelsOfTypedNames]).
void main() {
  // Cut 23's B as TVPaint names it (あるふぁYOU, read 2026-12-01): 1 and 2
  // four times each, then 3 to 6.
  const b = [
    (cel: 0, name: '1'),
    (cel: 3, name: '2'),
    (cel: 6, name: '1'),
    (cel: 9, name: '2'),
    (cel: 12, name: '1'),
    (cel: 15, name: '2'),
    (cel: 18, name: '1'),
    (cel: 21, name: '2'),
    (cel: 24, name: '3'),
    (cel: 27, name: '4'),
    (cel: 30, name: '5'),
    (cel: 33, name: '6'),
  ];

  test('🚨a name and its picture again is the one cel: B reads 1 · 2 · 1 · 2',
      () {
    final made = tvpCelsOfTypedNames(
      b,
      pictureOf: (cel) => cel < 24 ? (cel % 6 == 0 ? 'one' : 'two') : cel,
    );
    expect(made.joins, {6: 0, 12: 0, 18: 0, 9: 3, 15: 3, 21: 3});
    expect(made.names, {0: '1', 3: '2', 24: '3', 27: '4', 30: '5', 33: '6'});
  });

  test('🚨a name and another picture is the first number the layer wears '
      'nowhere — never 「1-1」', () {
    final made = tvpCelsOfTypedNames(
      b,
      pictureOf: (cel) =>
          cel == 12 ? 'another' : (cel % 6 == 0 ? 'one' : 'two'),
    );
    expect(made.names[12], '7', reason: 'B wears 1 to 6');
    expect(made.joins, {6: 0, 18: 0, 9: 3, 15: 3, 21: 3});
  });

  test('the number skips a name the layer wears only later', () {
    final made = tvpCelsOfTypedNames(const [
      (cel: 'a', name: '1'),
      (cel: 'b', name: '1'),
      (cel: 'c', name: '2'),
    ], pictureOf: (cel) => cel);
    expect(made.names, {'a': '1', 'b': '3', 'c': '2'});
  });

  test('a picture the name took a number for, again, is that cel', () {
    final made = tvpCelsOfTypedNames(const [
      (cel: 'a', name: '1'),
      (cel: 'b', name: '1'),
      (cel: 'c', name: '1'),
    ], pictureOf: (cel) => cel == 'a' ? 'one' : 'another');
    expect(made.names, {'a': '1', 'b': '2'});
    expect(made.joins, {'c': 'b'});
  });

  test('a picture not known is another picture; an unnamed drawing is '
      'neither named nor joined', () {
    final made = tvpCelsOfTypedNames(const [
      (cel: 'a', name: '1'),
      (cel: 'b', name: ''),
      (cel: 'c', name: '1'),
      (cel: 'd', name: ''),
    ]);
    expect(made.names, {'a': '1', 'c': '2'});
    expect(made.joins, isEmpty);
  });

  test('a picture is the same only under its own name', () {
    final made = tvpCelsOfTypedNames(const [
      (cel: 'a', name: '1'),
      (cel: 'b', name: '2'),
    ], pictureOf: (_) => 'one');
    expect(made.joins, isEmpty);
    expect(made.names, {'a': '1', 'b': '2'});
  });

  test('the names typed again are the ones typed for two drawings', () {
    expect(tvpNamesTypedAgain(b), {'1', '2'});
    expect(
      tvpNamesTypedAgain(const [(cel: 0, name: ''), (cel: 1, name: '')]),
      isEmpty,
    );
  });
}
