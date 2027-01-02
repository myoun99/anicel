import 'package:flutter_test/flutter_test.dart';

import '../../tool/affected_tests.dart' show gcTagMarker;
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
      'test/ui/a_pin_test.dart': '$gcTagMarker\nlibrary; testWidgets',
    };
    final mac = shareOf(Share.mac, tests);
    final surface = shareOf(Share.surface, tests);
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

  test('🚨a file is green where its bytes are the same and it was green there, '
      'of the same commit alone, and the last word counts', () {
    const files = ['test/a_test.dart', 'test/b_test.dart', 'test/c_test.dart'];
    const mine = {
      'test/a_test.dart': 'aaaaaa0123456789',
      'test/b_test.dart': 'bbbbbb0123456789',
      'test/c_test.dart': 'cccccc0123456789',
    };
    final keys = keysOfShare(files, (file) => mine[file]!);
    final others = keysOfShare(
      files,
      (file) => file == files[1] ? 'b0bbbb0123456789' : mine[file]!,
    );
    Map<String, dynamic> said(
      String keys, {
      String commit = 'c1',
      List<String> not = const [],
      Share share = Share.mac,
    }) => {'note': toldOf(share, commit, keys: keys, not: not)};
    Set<String>? read(List<Map<String, dynamic>> records) => greenTold(
      records,
      share: Share.mac,
      commit: 'c1',
      files: files,
      keys: keys,
    );
    expect(read([said(keys)]), files.toSet());
    expect(read([said(keys, not: [files.last])]), {...files}..remove(files[2]));
    expect(
      read([said(others)]),
      {...files}..remove(files[1]),
      reason: 'the one that read other bytes is asked here',
    );
    expect(read([said(keys, commit: 'c2')]), isNull);
    expect(read([said(keys, share: Share.surface)]), isNull);
    expect(read([said(keys.substring(6))]), isNull, reason: 'other files');
    expect(read(const []), isNull);
    expect(
      read([said(keys), {'note': 'a word'}, said(keys, not: files)]),
      isEmpty,
      reason: 'it was asked again',
    );
  });

  test('🚨a share is run by the tool that tells its keys: this checkout\'s, '
      'and not the one the main checkout holds', () {
    final asked = askOfItsOwn(dart: 'sdk/dart', list: 'l', reds: 'r');
    expect(asked, [
      'sdk/dart', 'tool/affected_tests.dart', //
      '--files-from', 'l', '--reds-to', 'r',
    ]);
    expect(askOfItsOwn(dart: null, list: 'l', reds: 'r').first, 'dart');
  });
}
