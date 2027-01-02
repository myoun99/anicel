import 'package:flutter_test/flutter_test.dart';

import '../../tool/affected_tests.dart';

/// 관제 2027-01-02: a lane a landing had laid on two others was measured as
/// its own, and a wrong answer went as far as 유저.
void main() {
  String? said(Map<String, String> merged, {String branch = 'work/mine'}) =>
      onOtherLanes(
        merged: merged,
        head: 'end',
        branch: branch,
        commits: (tip) => {'a': 3, 'b': 12, 'end': 14}[tip]!,
      );

  test('🚨a tree that holds the commits of other lanes names them, and how '
      'many they are', () {
    expect(
      said({'work/one': 'a', 'work/two': 'b', 'work/mine': 'end'}),
      startsWith('⚠️this tree lies on 12 commit(s) master does not hold, of '
          'other lanes: work/one, work/two — '),
    );
  });

  test('one that lies on master alone says nothing — a lane, or a checkout '
      'that stands where a lane ends', () {
    expect(said(const {}), isNull);
    expect(said({'work/mine': 'end'}), isNull);
    expect(said({'work/mine': 'a'}), isNull, reason: 'its own, further back');
    expect(said({'work/theirs': 'end'}, branch: ''), isNull);
  });

  test('🚨a base asked for by name that is no commit here is refused — not '
      'read as one nothing has changed since', () {
    String? said(String? asked) =>
        baseRefusal(asked, isACommit: (name) => name == 'master');
    expect(said('work/landed-and-gone'), contains('work/landed-and-gone'));
    expect(said('master'), isNull);
    expect(said(null), isNull, reason: 'none was asked for');
  });
}
