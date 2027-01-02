// Lowers the ceilings and takes out the ledger lines that a red run of
// test/architecture said are paid off (tool/ratchet_better.dart):
//
//   dart tool/mend_ratchets.dart <checkout> <the run's log> <its red words>
//
// The red words are affected_tests' `--red-words`: a file, a test and a
// reason a line. Each file it wrote is a line on stdout. Exit: 0 every red
// file is written · 1 nothing was: one of them is red for something else, or
// what fell is not to be told from its neighbours there and is a hand's. The
// gate that asks it runs those files again and commits them (`lane.sh`,
// better_is_mended).
//
// 🚨DOWN ONLY (관제 2027-01-02: 「숫자 천장은 내려가는 쪽만, 장부는 빼는
// 쪽만」): a count that grew, or a line to be added, is what a ratchet is for.
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';

import 'ratchet_better.dart';

typedef _Edit = ({int start, int end, String text});

/// [source] with all of [better] in it — null where one of them goes up, or
/// is in no place of its own.
String? mendedSource(String source, Iterable<Better> better) {
  final found = _Ledgers();
  parseString(content: source, throwIfDiagnostics: false).unit.accept(found);
  final edits = <_Edit>[];
  for (final one in better) {
    final edit = one.to >= one.from || one.to < 0
        ? null
        : one.item == null
        ? _ceiling(found, one)
        : _line(source, found, one);
    if (edit == null) return null;
    edits.add(edit);
  }
  edits.sort((a, b) => b.start.compareTo(a.start));
  var mended = source;
  for (final (:start, :end, :text) in edits) {
    mended = mended.replaceRange(start, end, text);
  }
  return mended;
}

_Edit? _ceiling(_Ledgers found, Better one) {
  final of = [
    for (final number in found.ceilings)
      if (number.value == one.from) number,
  ];
  return of.length == 1 ? _numberOf(of.single, one.to) : null;
}

_Edit _numberOf(IntegerLiteral number, int to) =>
    (start: number.offset, end: number.end, text: '$to');

_Edit? _line(String source, _Ledgers found, Better one) {
  final of = [
    for (final literal in found.literals)
      for (final (at, element) in literal.elements.indexed)
        if (_itemOf(element) == one.item) (literal, at, element),
  ];
  if (of.length != 1) return null;
  final (literal, at, element) = of.single;
  if (one.to > 0) {
    return switch (element) {
      MapLiteralEntry(value: final IntegerLiteral value)
          when value.value == one.from =>
        _numberOf(value, one.to),
      _ => null,
    };
  }
  int lineAfter(int offset) => source.indexOf('\n', offset) + 1;
  // From the line under what stands before it, to the end of its own last.
  final before = at == 0
      ? literal.leftBracket.end
      : literal.elements[at - 1].endToken.next!.end;
  final comma = element.endToken.next!;
  if (comma.lexeme != ',') return null;
  final start = lineAfter(before);
  final end = lineAfter(comma.end);
  final next = at + 1 < literal.elements.length
      ? literal.elements[at + 1].offset
      : null;
  if (start == 0 || start > element.offset || end == 0) return null;
  if (end > (next ?? literal.rightBracket.offset)) return null;
  // Words over it are its own where the next line has its own, or there is
  // none; else they may be over those after it as well, and they stay.
  final alone = next == null || source.substring(end, next).trim().isNotEmpty;
  return (
    start: alone ? start : source.lastIndexOf('\n', element.offset) + 1,
    end: end,
    text: '',
  );
}

String? _itemOf(CollectionElement element) => switch (element) {
  MapLiteralEntry(key: final StringLiteral key) => key.stringValue,
  final StringLiteral item => item.stringValue,
  _ => null,
};

/// The literals a ledger may be, and the numbers a ceiling may.
class _Ledgers extends RecursiveAstVisitor<void> {
  final literals = <SetOrMapLiteral>[];
  final ceilings = <IntegerLiteral>[];

  @override
  void visitSetOrMapLiteral(SetOrMapLiteral node) {
    literals.add(node);
    super.visitSetOrMapLiteral(node);
  }

  @override
  void visitVariableDeclaration(VariableDeclaration node) {
    if (node.initializer case final IntegerLiteral number) {
      ceilings.add(number);
    }
    super.visitVariableDeclaration(node);
  }
}

/// The files of a run's red [words].
Set<String> redFilesIn(String words) => {
  for (final line in words.split('\n'))
    if (line.trim().isNotEmpty) line.split('\t').first.trim(),
};

void main(List<String> args) {
  final [checkout, log, words] = args;
  final better = betterIn(File(log).readAsStringSync());
  final mended = <String, String>{};
  for (final file in redFilesIn(File(words).readAsStringSync())) {
    final its = better.where((one) => one.file == file);
    final source = its.isEmpty
        ? null
        : mendedSource(File('$checkout/$file').readAsStringSync(), its);
    if (source == null) {
      stderr.writeln('mend_ratchets: $file is a hand\'s to mend');
      exit(1);
    }
    mended[file] = source;
  }
  if (mended.isEmpty) exit(1);
  for (final MapEntry(key: file, value: source) in mended.entries) {
    File('$checkout/$file').writeAsStringSync(source);
    stdout.writeln(file);
  }
}
