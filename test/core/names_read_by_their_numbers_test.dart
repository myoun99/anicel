import 'package:anicel/src/core/names_by_value.dart';
import 'package:flutter_test/flutter_test.dart';

/// 🗣️F-702-Q1 (유저 2026-12-12): the pool's 「이름순」 reads a name's numbers
/// by their value (s2 < s10).
void main() {
  List<String> sorted(List<String> names) =>
      [...names]..sort(compareNamesByValue);

  test('a name\'s numbers stand by their value, each run on its own', () {
    expect(sorted(['s10', 's2', 's1']), ['s1', 's2', 's10']);
    expect(sorted(['c2 t10', 'c2 t9', 'c10 t1']), [
      'c2 t9',
      'c2 t10',
      'c10 t1',
    ]);
    expect(sorted(['s', 's1', 's1a', 'r9']), ['r9', 's', 's1', 's1a']);
  });

  test('words stand without their case; what is alike stands by how it '
      'is spelled, the same on every run', () {
    expect(sorted(['beta', 'Alpha', 'alpha2']), ['Alpha', 'alpha2', 'beta']);
    expect(sorted(['a', 'A']), ['A', 'a']);
    expect(sorted(['007', '7', '07']), ['007', '07', '7']);
    expect(compareNamesByValue('s1', 's1'), 0);
  });

  test('a number stands before a word, as their characters do', () {
    expect(sorted(['a1', '1a', 'a']), ['1a', 'a', 'a1']);
  });

  test('two runs of digits stand by their value', () {
    expect(compareDigitsByValue('2', '10'), lessThan(0));
    expect(compareDigitsByValue('0010', '9'), greaterThan(0));
    expect(compareDigitsByValue('007', '7'), 0);
  });
}
