part of '../expression.dart';

/// The signs that stand between two parts, by how tightly each binds.
enum _Sign {
  or('||', 1),
  and('&&', 2),
  same('==', 3),
  other('!=', 3),
  less('<', 4),
  more('>', 4),
  atMost('<=', 4),
  atLeast('>=', 4),
  plus('+', 5),
  minus('-', 5),
  times('*', 6),
  over('/', 6),
  left('%', 6);

  const _Sign(this.said, this.binds);

  final String said;
  final int binds;

  static final Map<String, _Sign> _bySaid = {
    for (final sign in values) sign.said: sign,
    '===': same,
    '!==': other,
  };
}

enum _PieceKind { number, name, words, mark, end }

/// A piece of the text: a number, a name, words in quotes, or a mark.
/// [begins] says it is the first of its line.
typedef _Piece = ({
  _PieceKind kind,
  String said,
  ExpressionSpan at,
  bool begins,
});

/// Cuts a text into its pieces.
final class _Cutter {
  _Cutter(this.text);

  final String text;

  static final RegExp _space = RegExp(
    r'(?:\s|\u00A0|//[^\n]*|/\*[\s\S]*?\*/)+',
  );
  static final RegExp _number = RegExp(
    r'(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][+-]?\d+)?',
  );
  // Any letter there is: a number's name is the writer's own.
  static final RegExp _name = RegExp(
    r'[\p{L}_$][\p{L}\p{N}_$]*',
    unicode: true,
  );
  static final RegExp _words = RegExp('"([^"\n]*)"|\'([^\'\n]*)\'');
  static final RegExp _mark = RegExp(
    r'===|!==|==|!=|<=|>=|&&|\|\||[-+*/%<>!?:;,.()=]',
  );

  List<_Piece> pieces() {
    final all = <_Piece>[];
    var at = 0;
    var begins = true;
    while (at < text.length) {
      if (_space.matchAsPrefix(text, at) case final space?) {
        begins = begins || space[0]!.contains('\n');
        at = space.end;
        continue;
      }
      final piece = _pieceAt(at, begins: begins);
      all.add(piece);
      at = piece.at.end;
      begins = false;
    }
    return all..add((
      kind: _PieceKind.end,
      said: '',
      at: (start: at, end: at),
      begins: true,
    ));
  }

  _Piece _pieceAt(int at, {required bool begins}) {
    for (final (kind, shape) in [
      (_PieceKind.number, _number),
      (_PieceKind.name, _name),
      (_PieceKind.words, _words),
      (_PieceKind.mark, _mark),
    ]) {
      if (shape.matchAsPrefix(text, at) case final Match found?) {
        return (
          kind: kind,
          said: kind == _PieceKind.words
              ? found[1] ?? found[2]!
              : found[0]!,
          at: (start: at, end: found.end),
          begins: begins,
        );
      }
    }
    final said = text.substring(at, at + 1);
    throw ExpressionFault(
      said == '"' || said == "'"
          ? ExpressionFaultKind.notClosed
          : ExpressionFaultKind.outOfPlace,
      (start: at, end: at + 1),
      said,
    );
  }
}

/// Reads a text into an [Expression]: by the signs' own strength, the
/// tightest first (Pratt, "Top Down Operator Precedence", 1973).
final class _Reader {
  _Reader(this.text);

  final String text;
  late final List<_Piece> _pieces = _Cutter(text).pieces();
  int _at = 0;
  int _deep = 0;
  int _draws = 0;

  final Map<String, int> _names = {};
  final List<ExpressionNumber> _numbers = [];
  final Set<String> _follows = {};
  final List<ExpressionSpan> _named = [];

  _Piece get _next => _pieces[_at];

  Expression read() {
    if (text.length > Expression.longest) {
      throw ExpressionFault(ExpressionFaultKind.tooLong, (
        start: Expression.longest,
        end: text.length,
      ));
    }
    final lines = <_Line>[];
    while (true) {
      while (_takes(';')) {}
      if (_next.kind == _PieceKind.end) {
        break;
      }
      lines.add(_line());
      // A line ends at its semicolon, or where the next begins.
      if (!_takes(';') && !_next.begins) {
        throw _outOfPlace(_next);
      }
    }
    if (lines.isEmpty) {
      throw const ExpressionFault(ExpressionFaultKind.empty, (
        start: 0,
        end: 0,
      ));
    }
    _numbers.sort((a, b) => a.at.start.compareTo(b.at.start));
    return Expression._(
      text,
      lines,
      _names.length,
      numbers: List.unmodifiable(_numbers),
      follows: Set.unmodifiable(_follows),
      named: List.unmodifiable(_named),
      shape: _shape(),
    );
  }

  /// [Expression.shape].
  String _shape() {
    final said = StringBuffer();
    var past = 0;
    final numbers = _numbers.iterator;
    var more = numbers.moveNext();
    for (final piece in _pieces) {
      if (piece.at.start < past) {
        continue;
      }
      if (more && numbers.current.at.start == piece.at.start) {
        said.write('#');
        past = numbers.current.at.end;
        more = numbers.moveNext();
        continue;
      }
      said.write(
        piece.kind == _PieceKind.words ? '"${piece.said}"' : piece.said,
      );
    }
    return said.toString();
  }

  _Line _line() {
    // `var speed = 8;` is said too where these words come from.
    if (const {'var', 'let', 'const'}.contains(_next.said) &&
        _next.kind == _PieceKind.name &&
        _pieces[_at + 1].kind == _PieceKind.name) {
      _at += 1;
    }
    final named = _next;
    if (named.kind != _PieceKind.name ||
        _pieces[_at + 1].kind != _PieceKind.mark ||
        _pieces[_at + 1].said != '=') {
      return (name: null, term: _term(0));
    }
    if (_Given.named(named.said) != null ||
        ExpressionWord.values.asNameMap().containsKey(named.said)) {
      throw ExpressionFault(
        ExpressionFaultKind.nameTaken,
        named.at,
        named.said,
      );
    }
    _at += 2;
    final from = _at;
    final term = _term(0);
    final field = _fieldIn(
      from,
      _at,
      (value, at) => ExpressionNumber._(value, at, name: named.said),
    );
    // Named after it is read: a name stands for what came before it.
    final name = _names.putIfAbsent(named.said, () => _names.length);
    return (name: name, term: field ?? term);
  }

  /// What the pieces [from] … [to] say, where that is a number alone, its
  /// sign with it: one of the expression's own, as [made] has it.
  _Term? _fieldIn(
    int from,
    int to,
    ExpressionNumber Function(double value, ExpressionSpan at) made,
  ) {
    final read = _pieces.sublist(from, to);
    final negative = read.length == 2 && read.first.said == '-';
    if (read.length != (negative ? 2 : 1) ||
        read.last.kind != _PieceKind.number) {
      return null;
    }
    final value = double.parse(_whole(read.last.said));
    final number = made(negative ? -value : value, (
      start: read.first.at.start,
      end: read.last.at.end,
    ));
    _numbers.add(number);
    return _Field(number);
  }

  /// A part, with every sign after it that binds tighter than [binds].
  _Term _term(int binds) {
    if (_deep >= Expression.deepest) {
      throw ExpressionFault(ExpressionFaultKind.tooDeep, _next.at);
    }
    _deep += 1;
    var left = _one();
    for (
      var sign = _signNext();
      sign != null && sign.binds > binds;
      sign = _signNext()
    ) {
      _at += 1;
      left = _Pair(sign, left, _term(sign.binds));
    }
    if (binds == 0 && _takes('?')) {
      final then = _term(0);
      _expect(':', _next);
      left = _Either(left, then, _term(0));
    }
    _deep -= 1;
    return left;
  }

  /// The sign that stands next. One that begins a line goes on from the line
  /// before, as it does where these words come from: `a` and, under it, `-b`
  /// are one sum.
  _Sign? _signNext() =>
      _next.kind == _PieceKind.mark ? _Sign._bySaid[_next.said] : null;

  /// A number, a name, a call, a part in brackets, or one turned.
  _Term _one() {
    final piece = _next;
    _at += 1;
    switch (piece.kind) {
      case _PieceKind.number:
        return _Number(double.parse(_whole(piece.said)));
      case _PieceKind.name:
        return _name(piece);
      case _PieceKind.mark when piece.said == '(':
        final term = _term(0);
        _expect(')', piece);
        return term;
      case _PieceKind.mark when piece.said == '-' || piece.said == '!':
        // Tighter than any sign between two.
        return _Turned(_term(_tightest), whether: piece.said == '!');
      case _PieceKind.mark when piece.said == '+':
        return _term(_tightest);
      case _PieceKind.mark || _PieceKind.words || _PieceKind.end:
        throw _outOfPlace(piece);
    }
  }

  static const int _tightest = 7;

  /// What [first] names — `Math.` before it says nothing.
  _Term _name(_Piece first) {
    var piece = first;
    if (piece.said == 'Math' && _takes('.')) {
      piece = _next;
      _at += 1;
    }
    if (_names[piece.said] case final at?) {
      return _Named(at);
    }
    if (_Given.named(piece.said) case final given?) {
      return _GivenTerm(given);
    }
    final word = ExpressionWord.values.asNameMap()[piece.said];
    if (word == null) {
      throw piece.kind == _PieceKind.name
          ? ExpressionFault(
              ExpressionFaultKind.unknownName,
              piece.at,
              piece.said,
            )
          : _outOfPlace(piece);
    }
    return _call(word, piece);
  }

  /// The call of [word], named at [piece].
  _Term _call(ExpressionWord word, _Piece piece) {
    final opens = _next;
    if (!_takes('(')) {
      throw _outOfPlace(opens);
    }
    // Each from its first piece: what it is is known when all are counted.
    final handed = <({int from, int to, _Term? term, String? words})>[];
    if (!_takes(')')) {
      do {
        final from = _at;
        final words = _next.kind == _PieceKind.words ? _next.said : null;
        final term = words == null ? _term(0) : null;
        if (words != null) {
          _at += 1;
        }
        handed.add((from: from, to: _at, term: term, words: words));
      } while (_takes(','));
      _expect(')', opens);
    }
    final places = word.placesOf(handed.length);
    if (places == null) {
      throw ExpressionFault(
        ExpressionFaultKind.wrongCount,
        piece.at,
        piece.said,
      );
    }
    final taken = <({_Term? term, String? words})>[];
    for (final (index, each) in handed.indexed) {
      if ((each.words != null) != places[index]._isWords) {
        throw _outOfPlace(_pieces[each.from]);
      }
      if (places[index] == ExpressionPlace.row) {
        _named.add(_pieces[each.from].at);
      }
      final place = (word: word, place: places[index]);
      final field = _fieldIn(
        each.from,
        each.to,
        (value, at) => ExpressionNumber._(value, at, place: place),
      );
      taken.add((term: field ?? each.term, words: each.words));
    }
    return _calling(piece, word, taken);
  }

  /// [word], called at [piece] with what is [handed] to it, each as it takes
  /// it.
  _Term _calling(
    _Piece piece,
    ExpressionWord word,
    List<({_Term? term, String? words})> handed,
  ) {
    switch (word) {
      case ExpressionWord.loopOut || ExpressionWord.loopIn:
        final said = handed.firstOrNull?.words ?? ExpressionLoop.cycle.said;
        final loop = ExpressionLoop.named(said);
        if (loop == null) {
          throw ExpressionFault(
            ExpressionFaultKind.unknownLoop,
            piece.at,
            said,
          );
        }
        return _Looped(
          loop,
          handed.length < 2 ? null : handed[1].term,
          before: word == ExpressionWord.loopIn,
        );
      case ExpressionWord.follow:
        final row = handed.first.words!;
        _follows.add(row);
        return _Followed(row, handed.length < 2 ? null : handed[1].term);
      case ExpressionWord.wiggle || ExpressionWord.random:
        _draws += 1;
        return _Called(
          word,
          [for (final each in handed) each.term!],
          drawn: _draws,
        );
      case _:
        return _Called(word, [for (final each in handed) each.term!]);
    }
  }

  bool _takes(String mark) {
    if (_next.kind != _PieceKind.mark || _next.said != mark) {
      return false;
    }
    _at += 1;
    return true;
  }

  /// Takes the [mark] that ends what [opened] began.
  void _expect(String mark, _Piece opened) {
    if (_takes(mark)) {
      return;
    }
    throw _next.kind == _PieceKind.end
        ? ExpressionFault(
            ExpressionFaultKind.notClosed,
            opened.at,
            opened.said,
          )
        : _outOfPlace(_next);
  }

  static ExpressionFault _outOfPlace(_Piece piece) => ExpressionFault(
    piece.kind == _PieceKind.end
        ? ExpressionFaultKind.notClosed
        : ExpressionFaultKind.outOfPlace,
    piece.at,
    piece.said,
  );

  /// `8.` as Dart reads a number.
  static String _whole(String said) =>
      said.replaceFirstMapped(RegExp(r'\.(?=$|[eE])'), (_) => '');
}
