import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/mend_ratchets.dart';
import '../../tool/ratchet_better.dart';

const _file = 'test/architecture/a_law_test.dart';

Better _of(String? item, int from, int to) =>
    (file: _file, item: item, from: from, to: to);

const _source = '''
/// 165 → 164: one went.
const ceiling = 164;
const other = 70;

const _why = 'in the call';

const _ledger = <String, String>{
  'lib/a.dart': _why, // the first
  // b's own why.
  'lib/b.dart':
      'two lines '
      'of it', // and a word
  // Over c and d both.
  'lib/c.dart': _why,
  'lib/d.dart': _why,
};

const _counts = {
  'lib/one.dart': 3,
  'lib/two.dart': 1,
};

const _set = {'lib/x.dart', 'lib/y.dart'};
''';

void main() {
  String? mended(Better better) => mendedSource(_source, [better]);

  test('what a ratchet says is read back, wherever it stands in a line', () {
    final better = _of('lib/a b.dart', 3, 1);
    final ceiling = _of(null, 164, 163);
    expect(
      betterIn('00:01 +2\n${betterLine(better)}\r\n'
          '00:02 +3: a test ${betterLine(ceiling)}\n${betterLine(better)}\n'),
      {better, ceiling},
    );
    expect(
      ratchetIn(
        StackTrace.fromString(
          '#0 _tell (file:///C:/w/test/helpers/source_ledger.dart:9:1)\n'
          '#1 main (file:///C:/w/test/architecture/a_law_test.dart:5:3)',
        ),
      ),
      _file,
    );
    expect(ratchetIn(StackTrace.fromString('#0 main (x_test.dart)')), isNull);
  });

  test('a ceiling comes down, and the words that tell of it stay', () {
    expect(
      mended(_of(null, 164, 163)),
      _source.replaceFirst('ceiling = 164', 'ceiling = 163'),
    );
  });

  test('🚨nothing goes up, and nothing is added', () {
    expect(mended(_of(null, 164, 165)), isNull);
    expect(mended(_of(null, 164, 164)), isNull);
    expect(mended(_of('lib/one.dart', 3, 4)), isNull);
    expect(mended(_of('lib/new.dart', 0, 1)), isNull);
  });

  test('a count of a ledger comes down, and at none its line goes', () {
    expect(
      mended(_of('lib/one.dart', 3, 2)),
      _source.replaceFirst("'lib/one.dart': 3", "'lib/one.dart': 2"),
    );
    expect(
      mended(_of('lib/one.dart', 3, 0)),
      _source.replaceFirst("  'lib/one.dart': 3,\n", ''),
    );
  });

  test('a line goes with the words that are its own', () {
    expect(
      mended(_of('lib/a.dart', 1, 0)),
      _source.replaceFirst("  'lib/a.dart': _why, // the first\n", ''),
    );
    expect(
      mended(_of('lib/b.dart', 1, 0)),
      _source.replaceFirst(
        "  // b's own why.\n  'lib/b.dart':\n      'two lines '\n"
        "      'of it', // and a word\n",
        '',
      ),
    );
  });

  test('words that may be over the next line as well stay', () {
    expect(
      mended(_of('lib/c.dart', 1, 0)),
      _source.replaceFirst("  'lib/c.dart': _why,\n", ''),
    );
  });

  test('several of one file go at once', () {
    expect(
      mendedSource(_source, [_of(null, 70, 69), _of('lib/d.dart', 1, 0)]),
      _source
          .replaceFirst('other = 70', 'other = 69')
          .replaceFirst("  'lib/d.dart': _why,\n", ''),
    );
  });

  test('🚨what has no one place of its own is a hand\'s, and so is all', () {
    expect(mended(_of('lib/x.dart', 1, 0)), isNull, reason: 'a line of two');
    expect(mended(_of('lib/z.dart', 1, 0)), isNull, reason: 'none');
    expect(mended(_of('lib/one.dart', 2, 1)), isNull, reason: 'another count');
    expect(mended(_of(null, 99, 98)), isNull);
    expect(
      mendedSource('$_source\nconst more = 70;\n', [_of(null, 70, 69)]),
      isNull,
      reason: 'which of the two',
    );
    expect(
      mendedSource(_source, [_of(null, 70, 69), _of('lib/z.dart', 1, 0)]),
      isNull,
    );
  });

  test('the red files are the words\' first column', () {
    expect(
      redFilesIn('$_file\ta test\twhy\r\n$_file\tanother\twhy\n\n'),
      {_file},
    );
  });

  test('🚨the landing asks the files again, and keeps nothing that is red', () {
    final lane = File('tool/lane.sh').readAsStringSync();
    final from = lane.indexOf('\nbetter_is_mended() {');
    final body = lane.substring(from, lane.indexOf('\n}', from));
    expect(body, contains('tool/mend_ratchets.dart'));
    expect(body, contains('dart analyze --fatal-infos'));
    expect(body, contains('affected_tests --outside-the-line'));
    expect(body, contains('checkout -q -- '));
  });
}
