/// WHAT AN EXPRESSION SAYS — a value of a row written as a sum of its own
/// keys, the time and a few functions: `loopOut("cycle")`,
/// `wiggle(8, 24)`, `follow("…") * 2`.
///
/// 🗣️유저 2026-12-29 (the-fx-system-grows-with-its-users-Q2): 「A 전부.」 — a
/// letter picks one, its numbers are fields, a name keeps it, and it is
/// there to be read and written. One written by hand and one picked are the
/// same thing: the picked one's numbers are where its text has them
/// ([Expression.numbers]).
///
/// The words are After Effects' where it has them, and mean what they do
/// there: a sine is of radians, a wiggle is added to the value, `Math.` may
/// stand before a function and a semicolon after a line.
///
/// 🚨THE SAME NUMBER ON EVERY DEVICE: IEEE's own operations, the sines of
/// `alike_maths.dart`, and what is thrown read off integers
/// ([drawnNumbers]). ⛔Nothing here goes back: there is no loop to write and
/// no function to make, so what one costs is what is written, and that has
/// an end ([Expression.longest]).
library;

import 'dart:math' as math;

import 'alike_maths.dart';
import 'drawn_numbers.dart';

part 'expression/expression_reader.dart';
part 'expression/expression_terms.dart';
part 'expression/expression_words.dart';

/// The row an expression is asked for, at one frame of it.
abstract interface class ExpressionScene {
  /// The frame asked for — between two as well as on one.
  double get frame;

  /// How many frames a second has.
  double get framesPerSecond;

  /// What the row's own keys make of [frame], no expression asked.
  double valueAt(double frame);

  /// The frames of the row's keys, the first first.
  List<int> get keyFrames;

  /// What tells what is thrown for this row from what is for another's.
  int get seed;

  /// What the row called [row] comes to at this frame, its own expression
  /// asked — null where there is none.
  double? followed(String row);
}

/// Where in an expression's text something stands.
typedef ExpressionSpan = ({int start, int end});

/// A number written in an expression that has a name — a field of its own
/// where the expression is shown by its numbers: one given a name
/// (`speed = 8;`), or one handed to a function at a place that has one
/// (`wiggle(8, 24)`).
final class ExpressionNumber {
  const ExpressionNumber._(this.value, this.at, {this.name, this.place});

  final double value;

  /// Where it is written, its sign with it.
  final ExpressionSpan at;

  /// The name it was given, or null for one at a [place].
  final String? name;

  /// The function it is handed to and what it is there.
  final ({ExpressionWord word, ExpressionPlace place})? place;
}

/// Why a text is no expression, and where.
final class ExpressionFault implements Exception {
  const ExpressionFault(this.kind, this.at, [this.said = '']);

  final ExpressionFaultKind kind;
  final ExpressionSpan at;

  /// The word it is about.
  final String said;

  @override
  String toString() => 'ExpressionFault(${kind.name} "$said" at ${at.start})';
}

enum ExpressionFaultKind {
  /// Nothing is written.
  empty,

  /// Longer than [Expression.longest].
  tooLong,

  /// Brackets in brackets past [Expression.deepest].
  tooDeep,

  /// Not what can stand there — a sign, a bracket, a word out of place.
  outOfPlace,

  /// A bracket or a quote with no end.
  notClosed,

  /// A name nothing goes by.
  unknownName,

  /// A name of the language's own, given to a number.
  nameTaken,

  /// A function handed too few numbers, or too many.
  wrongCount,

  /// A way to loop there is not.
  unknownLoop,
}

/// An expression, read.
final class Expression {
  Expression._(
    this.text,
    this._lines,
    this._names, {
    required this.numbers,
    required this.follows,
    required this.shape,
    required List<ExpressionSpan> named,
  }) : _named = named;

  /// Reads [text]. Throws an [ExpressionFault] where it is none.
  factory Expression.read(String text) => _Reader(text).read();

  /// [text] read, or why it is no expression.
  static ({Expression? expression, ExpressionFault? fault}) tryRead(
    String text,
  ) {
    try {
      return (expression: Expression.read(text), fault: null);
    } on ExpressionFault catch (fault) {
      return (expression: null, fault: fault);
    }
  }

  /// The most characters one may have.
  static const int longest = 2000;

  /// How far brackets may stand in brackets.
  static const int deepest = 32;

  final String text;
  final List<_Line> _lines;

  /// How many names it gives.
  final int _names;

  /// Its numbers that have a name, in the order they are written.
  final List<ExpressionNumber> numbers;

  /// The rows it asks for ([ExpressionScene.followed]) — what says, before
  /// it is taken, whether two would ask for each other.
  final Set<String> follows;

  /// Where it names them, the first first, the quotes with each.
  final List<ExpressionSpan> _named;

  /// What it says but for how much: its text with no space and no comment,
  /// and a `#` for each of its [numbers] — alike for two that differ in
  /// those alone, which is what says that a row wears a kept one.
  final String shape;

  /// What it comes to on [scene], or null where that is no number: a
  /// division by nought, a row that is not there. [numberOf] says what one
  /// of its [numbers] is there, for a row that keys them; each is as it is
  /// written where nothing says.
  double? on(
    ExpressionScene scene, {
    double Function(ExpressionNumber number)? numberOf,
  }) {
    final run = _Run(scene, List.filled(_names, 0), numberOf);
    var said = double.nan;
    for (final line in _lines) {
      said = line.term.on(run);
      if (line.name case final name?) {
        run.names[name] = said;
      }
    }
    return said.isFinite ? said : null;
  }

  /// Its text with [number] now [value].
  String textWith(ExpressionNumber number, double value) =>
      text.replaceRange(number.at.start, number.at.end, _written(value));

  /// Its text with every row it asks for called what [rowOf] calls it.
  String textFollowing(String Function(String row) rowOf) {
    var said = text;
    for (final (:start, :end) in _named.reversed) {
      final row = text.substring(start + 1, end - 1);
      said = said.replaceRange(start + 1, end - 1, rowOf(row));
    }
    return said;
  }

  /// [value] as one writes it: no `.0` on a whole one, no power of ten.
  static String _written(double value) {
    final whole = value.roundToDouble();
    if (value == whole && value.abs() < 1e15) {
      return whole.toStringAsFixed(0).replaceFirst(RegExp(r'^-0$'), '0');
    }
    final said = value.toString();
    return said.contains('e')
        ? value.toStringAsFixed(12).replaceFirst(RegExp(r'\.?0+$'), '')
        : said;
  }
}
