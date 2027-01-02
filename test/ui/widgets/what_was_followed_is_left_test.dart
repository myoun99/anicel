import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/ui/widgets/followed.dart';

void main() {
  test('what was followed is left and what is now is joined, and nothing is '
      'said where they are one', () {
    final said = <String>[];
    Object? follow(Object? was, Object? now) => followed(
      was,
      now,
      leaves: (was) => said.add('leaves $was'),
      joins: (now) => said.add('joins $now'),
    );

    expect(follow(null, 'one'), 'one');
    expect(said, ['joins one']);
    said.clear();

    expect(follow('one', 'one'), 'one');
    expect(follow(null, null), isNull);
    expect(said, isEmpty);

    expect(follow('one', 'two'), 'two');
    expect(said, ['leaves one', 'joins two']);
    said.clear();

    expect(follow('two', null), isNull);
    expect(said, ['leaves two']);
  });
}
