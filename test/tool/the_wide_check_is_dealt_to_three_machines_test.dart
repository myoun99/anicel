import 'package:flutter_test/flutter_test.dart';

import '../../tool/shared_check.dart';

/// 유저 2027-01-02 「작업을 최대한 분산해 속도를 높이려는데」: what each machine
/// runs of the wide check, and when its word is taken for a green.
void main() {
  test('🚨the Mac has what leans on no machine, the Surface no picture and no '
      'engine, and no file is two machines\'', () {
    final plain = {
      for (var i = 0; i < 200; i++)
        'test/ui/panel_${i}_test.dart': "testWidgets('it opens', f);",
    };
    final tests = {
      ...plain,
      'test/core/a_sum_test.dart': "test('it adds', f);",
      'test/core/a_clock_test.dart': 'f(DateTime.now());',
      'test/services/a_file_test.dart': 'Directory.systemTemp.createTempSync()',
      'test/native/a_stroke_test.dart': "test('it strokes', f);",
      'test/ui/a_photo_test.dart': 'expect(f, matchesGoldenFile(g));',
      'test/ui/a_layer_test.dart': 'testWidgets; await layer.toImage(1, 1);',
      'test/ui/a_pin_test.dart': "@Tags(['gc'])\nlibrary; testWidgets",
    };
    final mac = shareOf(Share.mac, tests), surface = shareOf(Share.surface, tests);
    expect(mac, ['test/core/a_sum_test.dart']);
    expect(mac.toSet().intersection(surface.toSet()), isEmpty);
    for (final none in tests.keys.where((f) => !plain.containsKey(f)).skip(3)) {
      expect(surface, isNot(contains(none)));
    }
    final widgets = surface.where(plain.containsKey).length;
    expect(widgets, inInclusiveRange(90, 150), reason: '$kSurfacesPart of 100');
  });

  test('🚨nothing goes to the public repository but what has landed, is ours, '
      'is text and holds none of the words kept out of it', () {
    const ours = '289863120+myoun99@users.noreply.github.com';
    String? sent({
      bool landed = true,
      Set<String> authors = const {ours},
      List<String> added = const ['+ a line'],
      List<String> binaries = const [],
      List<String>? words = const ['secret-film', r'pen\d+'],
    }) => refusalToSend(
      landed: landed,
      authors: authors,
      added: added,
      binaries: binaries,
      words: words,
    );
    expect(sent(), isNull);
    expect(sent(landed: false), contains('landed'));
    expect(sent(authors: {ours, 'a@b.c'}), contains('1 other'));
    expect(sent(authors: {ours, 'a@b.c'}), isNot(contains('a@b.c')));
    expect(sent(binaries: ['a.png']), contains('a.png'));
    expect(sent(words: null), contains('not here'));
    expect(sent(words: ['', ' ']), contains('not here'));
    final held = sent(added: ['+ fine', '+ the Secret-Film of 3']);
    expect(held, contains('line 2'));
    expect(held, isNot(contains('Film')), reason: 'it is not said again');
  });

  test('🚨a word is taken for the same files on the same bytes of the same '
      'commit alone, and the last one counts', () {
    const files = ['test/a_test.dart', 'test/b_test.dart'];
    final key = keyOfShare(files, (file) => 'bytes of $file');
    Map<String, dynamic> said(String commit, String key, List<String> not) => {
      'note': toldOf(Share.mac, commit, files: 2, key: key, not: not),
    };
    Set<String>? read(List<Map<String, dynamic>> records, {int files = 2}) =>
        notGreenOf(
          records,
          share: Share.mac,
          commit: 'c1',
          files: files,
          key: key,
        );
    expect(read([said('c1', key, [])]), isEmpty);
    expect(read([said('c1', key, [files.last])]), {files.last});
    expect(read([said('c2', key, [])]), isNull, reason: 'another commit');
    expect(read([said('c1', 'abc', [])]), isNull, reason: 'other bytes');
    expect(read([said('c1', key, [])], files: 3), isNull);
    expect(
      read([said('c1', key, []), {'note': 'a word'}, said('c1', 'abc', [])]),
      isNull,
      reason: 'it was asked again and is other now',
    );
    expect(
      keyOfShare(files, (file) => 'other bytes of $file'),
      isNot(key),
    );
  });
}
