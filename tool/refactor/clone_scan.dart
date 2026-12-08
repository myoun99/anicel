// Structural clone candidates across lib/: the token streams of every
// function body, with identifiers and literals normalised, compared for
// runs of at least `minTokens` tokens that occur in two places. A run is a
// CANDIDATE — connascence (the same algorithm, whatever the text) is the
// judgment, and it is made by reading, not here. The audit's Round 1
// (2026-09-03) worked the list from the top; the architecture ratchet
// keeps the count from growing back. A run with no control flow and no
// operators in it (an argument list, a field list) is a shape, not a law,
// and is not counted — see [_carriesAnAlgorithm]. Near-miss copies, a body
// pasted and then changed, are measured on the same bodies by
// [nearCloneCandidates].
import 'dart:io';
import 'dart:math' as math;

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';

import 'app_sources.dart';

/// One normalised token and where it sits in its file.
class CloneToken {
  CloneToken(this.norm, this.offset, this.named);
  final String norm;
  final int offset;

  /// The token with its NAME kept — an identifier as written, a literal
  /// still folded — for the near-miss measure, where a body pasted and
  /// tweaked keeps most of its names and two bodies of one shape do not.
  final String named;
}

/// One function body: its owner (`Class.method` or a top-level name) and
/// its normalised tokens.
class CloneBody {
  CloneBody(this.file, this.owner, this.tokens, this.lineInfo);
  final String file;
  final String owner;
  final List<CloneToken> tokens;
  final LineInfo lineInfo;

  int lineAt(int tokenIndex) =>
      lineInfo.getLocation(tokens[tokenIndex].offset).lineNumber;
}

/// A run of [length] normalised tokens shared by [a] (from [aStart]) and
/// [b] (from [bStart]).
class CloneCandidate {
  CloneCandidate(this.a, this.aStart, this.b, this.bStart, this.length);
  final CloneBody a;
  final int aStart;
  final CloneBody b;
  final int bStart;
  final int length;

  String describe() {
    String where(CloneBody body, int start) =>
        '${body.file}:${body.lineAt(start)}-'
        '${body.lineAt(start + length - 1)}  ${body.owner}';
    return '$length tokens\n    ${where(a, aStart)}\n    ${where(b, bStart)}';
  }
}

class _Bodies extends RecursiveAstVisitor<void> {
  _Bodies(this.file, this.lineInfo, this.allTokens);
  final String file;
  final LineInfo lineInfo;
  final List<Token> allTokens;
  final out = <CloneBody>[];
  String? owner;

  // Generated-shape members: their text is the class's field list, not an
  // algorithm, so two of them agreeing says nothing.
  static const skipNames = {
    '==',
    'hashCode',
    'toString',
    'copyWith',
    'toJson',
    'fromJson',
    'debugFillProperties',
    'createState',
  };

  void _body(String name, FunctionBody body) {
    if (skipNames.contains(name)) return;
    final toks = <CloneToken>[];
    for (final t in allTokens) {
      if (t.offset < body.offset) continue;
      if (t.offset >= body.end) break;
      toks.add(
        CloneToken(
          _norm(t),
          t.offset,
          t.type == TokenType.IDENTIFIER ? t.lexeme : _norm(t),
        ),
      );
    }
    if (toks.length >= 8) {
      out.add(
        CloneBody(file, owner == null ? name : '$owner.$name', toks, lineInfo),
      );
    }
  }

  static String _norm(Token t) {
    if (t.type == TokenType.IDENTIFIER) return 'I';
    if (t.type == TokenType.STRING ||
        t.type == TokenType.INT ||
        t.type == TokenType.DOUBLE ||
        t.type == TokenType.HEXADECIMAL) {
      return 'L';
    }
    return t.lexeme;
  }

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    owner = node.namePart.typeName.lexeme;
    super.visitClassDeclaration(node);
    owner = null;
  }

  @override
  void visitMixinDeclaration(MixinDeclaration node) {
    owner = node.name.lexeme;
    super.visitMixinDeclaration(node);
    owner = null;
  }

  @override
  void visitMethodDeclaration(MethodDeclaration node) {
    _body(node.name.lexeme, node.body);
  }

  @override
  void visitFunctionDeclaration(FunctionDeclaration node) {
    if (node.parent is FunctionDeclarationStatement) return;
    _body(node.name.lexeme, node.functionExpression.body);
  }

  @override
  void visitConstructorDeclaration(ConstructorDeclaration node) {
    _body(node.name?.lexeme ?? 'new', node.body);
  }
}

/// Every function body under [libRoot] ([appDartFiles]: `lib/dev/`
/// excluded), as normalised token streams.
List<CloneBody> cloneBodies(String libRoot) {
  final bodies = <CloneBody>[];
  for (final path in appDartFiles(libRoot)) {
    final result = parseString(
      content: File(path).readAsStringSync(),
      path: path,
      featureSet: FeatureSet.latestLanguageVersion(),
      throwIfDiagnostics: false,
    );
    final toks = <Token>[];
    for (var t = result.unit.beginToken; !t.isEof; t = t.next!) {
      toks.add(t);
    }
    final shown = path.substring(path.indexOf('lib/'));
    final visitor = _Bodies(shown, result.lineInfo, toks);
    result.unit.accept(visitor);
    bodies.addAll(visitor.out);
  }
  return bodies;
}

/// The clone candidates among [bodies]: the longest shared run per pair of
/// bodies, at least [minTokens] long, longest first. A body repeating
/// itself is not a copy of an algorithm, so same-body runs count only when
/// they do not overlap — or not at all with [crossOnly].
List<CloneCandidate> cloneCandidates(
  List<CloneBody> bodies, {
  int minTokens = 40,
  bool crossOnly = true,
}) {
  final index = <String, List<(int, int)>>{};
  for (var b = 0; b < bodies.length; b++) {
    final toks = bodies[b].tokens;
    for (var i = 0; i + minTokens <= toks.length; i++) {
      final key = toks.sublist(i, i + minTokens).map((t) => t.norm).join(' ');
      (index[key] ??= []).add((b, i));
    }
  }
  final seen = <String>{};
  final hits = <CloneCandidate>[];
  for (final places in index.values) {
    if (places.length < 2) continue;
    for (var x = 0; x < places.length; x++) {
      for (var y = x + 1; y < places.length; y++) {
        final (ba, ia) = places[x];
        final (bb, ib) = places[y];
        if (ba == bb && (ia - ib).abs() < minTokens) continue;
        // Only the leftmost window of a run starts a hit.
        if (ia > 0 &&
            ib > 0 &&
            bodies[ba].tokens[ia - 1].norm == bodies[bb].tokens[ib - 1].norm) {
          continue;
        }
        var len = minTokens;
        while (ia + len < bodies[ba].tokens.length &&
            ib + len < bodies[bb].tokens.length &&
            bodies[ba].tokens[ia + len].norm ==
                bodies[bb].tokens[ib + len].norm) {
          len++;
        }
        if (ba == bb && ia < ib + len && ib < ia + len) continue;
        if (!seen.add('$ba:$ia:$bb:$ib')) continue;
        if (!_carriesAnAlgorithm(bodies[ba].tokens, ia, len)) continue;
        hits.add(CloneCandidate(bodies[ba], ia, bodies[bb], ib, len));
      }
    }
  }
  hits.sort((p, q) => q.length.compareTo(p.length));
  // One hit per body pair: the longest run, dropping its shifted sub-runs.
  final longestPerStart = <String, CloneCandidate>{};
  for (final h in hits) {
    final key = '${h.a.file}#${h.a.owner}#${h.aStart}|${h.b.file}#${h.b.owner}';
    longestPerStart.putIfAbsent(key, () => h);
  }
  final byPair = <String, CloneCandidate>{};
  for (final h in longestPerStart.values) {
    final pair = '${h.a.file}#${h.a.owner}|${h.b.file}#${h.b.owner}';
    final held = byPair[pair];
    if (held == null || h.length > held.length) byPair[pair] = h;
  }
  final result = byPair.values.toList()
    ..sort((p, q) => q.length.compareTo(p.length));
  if (crossOnly) {
    result.removeWhere((h) => identical(h.a, h.b));
  }
  return result;
}

/// Tokens that make a run an ALGORITHM rather than a shape: control flow
/// and operators. Identifiers, literals, punctuation and type syntax are
/// what a named-argument list or a field list is made of.
const _algorithmTokens = {
  'if', 'else', 'for', 'while', 'do', 'switch', 'case', 'default',
  'return', 'break', 'continue', 'throw', 'try', 'catch', 'finally',
  'await', 'yield', 'in', 'is', 'as', //
  '=', '==', '!=', '+', '-', '*', '/', '%', '~/', '<=', '>=', '&&', '||',
  '!', '??', '?.', '..', '?..', '+=', '-=', '*=', '/=', '??=', '++', '--',
  '&', '|', '^', '~', '<<', '>>', '>>>',
};

/// Whether the run of [length] tokens from [start] carries an algorithm.
/// Round 6 (2026-09-04) found the scan counting the named-argument lists
/// of value-object constructions — `name: name,` forty tokens long — as
/// copies of one another across unrelated constructors, and the field
/// reset lists (`x = null;` over and over) of unrelated drags likewise. A
/// run with fewer than three DISTINCT control-flow or operator tokens is
/// a shape, not a law, and is not a candidate.
bool _carriesAnAlgorithm(List<CloneToken> tokens, int start, int length) {
  final kinds = <String>{};
  for (var i = start; i < start + length; i++) {
    final norm = tokens[i].norm;
    if (_algorithmTokens.contains(norm)) {
      kinds.add(norm);
      if (kinds.length >= 3) return true;
    }
  }
  return false;
}

/// Two bodies whose normalised token streams agree in [similarity] of the
/// longer one — a near-miss copy (Type-3): the same algorithm with lines
/// added, dropped or changed, which no shared run of [cloneCandidates]
/// need be long enough to show.
class NearClone {
  NearClone(this.a, this.b, this.similarity);
  final CloneBody a;
  final CloneBody b;
  final double similarity;

  String describe() {
    String where(CloneBody body) =>
        '${body.file}:${body.lineAt(0)}-${body.lineAt(body.tokens.length - 1)}'
        '  ${body.owner} '
        '(${body.tokens.length} tokens)';
    return '${(similarity * 100).round()}%\n    ${where(a)}\n    ${where(b)}';
  }
}

/// The near-miss copies among [bodies] at least [minTokens] long: pairs
/// whose longest common subsequence of tokens is at least [threshold] of
/// the longer body (NiCad's measure, on this scan's tokens), most alike
/// first. With [named] a token keeps its name ([CloneToken.named]); with
/// [algorithmOnly] a body that carries no algorithm ([_carriesAnAlgorithm]
/// over the whole of it) is not compared. The defaults are the reading
/// `one_algorithm_one_place_test` holds its near-miss ceiling at — the
/// tool and the gate one instrument.
///
/// Every pair cannot be compared — tens of thousands of bodies — so a pair
/// is compared only when the bodies share a run of [shingle] tokens that
/// no more than [commonRun] bodies carry (a run every body has, like
/// `I . I ( I ) ;`, says nothing), and when the shorter is at least
/// [threshold] of the longer, which the measure needs anyway.
List<NearClone> nearCloneCandidates(
  List<CloneBody> bodies, {
  int minTokens = 40,
  double threshold = 0.7,
  int shingle = 6,
  int commonRun = 40,
  bool named = true,
  bool algorithmOnly = true,
}) {
  final kept = [
    for (final body in bodies)
      if (body.tokens.length >= minTokens &&
          (!algorithmOnly ||
              _carriesAnAlgorithm(body.tokens, 0, body.tokens.length)))
        body,
  ];
  final read = _TokenIds(named);
  final streams = [for (final body in kept) read(body)];
  final carriers = <int, List<int>>{};
  for (var b = 0; b < kept.length; b++) {
    for (final run in _runs(streams[b], shingle)) {
      (carriers[run] ??= []).add(b);
    }
  }
  final compared = <int>{};
  final hits = <NearClone>[];
  for (final bodiesWithRun in carriers.values) {
    if (bodiesWithRun.length < 2 || bodiesWithRun.length > commonRun) {
      continue;
    }
    for (var x = 0; x < bodiesWithRun.length; x++) {
      for (var y = x + 1; y < bodiesWithRun.length; y++) {
        final i = bodiesWithRun[x];
        final j = bodiesWithRun[y];
        if (!compared.add(i * kept.length + j)) continue;
        final shorter = math.min(streams[i].length, streams[j].length);
        final longer = math.max(streams[i].length, streams[j].length);
        if (shorter < threshold * longer) continue;
        final similarity =
            _commonSubsequence(streams[i], streams[j]) / longer;
        if (similarity >= threshold) {
          hits.add(NearClone(kept[i], kept[j], similarity));
        }
      }
    }
  }
  hits.sort((p, q) => q.similarity.compareTo(p.similarity));
  return hits;
}

/// How alike the bodies owned by [ownerA] and [ownerB] are (the owner as
/// [CloneBody.owner] names it, `Class.method` or a top-level name), as
/// [nearCloneCandidates] measures, with their sizes — or what is missing.
String nearCloneSimilarity(
  List<CloneBody> bodies,
  String ownerA,
  String ownerB, {
  bool named = true,
}) {
  CloneBody? find(String owner) {
    for (final body in bodies) {
      if (body.owner == owner) return body;
    }
    return null;
  }

  final a = find(ownerA);
  final b = find(ownerB);
  if (a == null || b == null) {
    return 'not found: ${[if (a == null) ownerA, if (b == null) ownerB]}';
  }
  final read = _TokenIds(named);
  final longer = math.max(a.tokens.length, b.tokens.length);
  final similarity = _commonSubsequence(read(a), read(b)) / longer;
  return '${(similarity * 100).round()}% '
      '(${a.tokens.length} and ${b.tokens.length} tokens)';
}

/// A body's tokens as numbers, one number per distinct reading — the
/// normalised token, or with [named] the token with its name kept.
class _TokenIds {
  _TokenIds(this.named);
  final bool named;
  final _ids = <String, int>{};

  List<int> call(CloneBody body) => [
    for (final token in body.tokens)
      _ids.putIfAbsent(named ? token.named : token.norm, () => _ids.length),
  ];
}

/// The distinct runs of [length] tokens in [stream], each as a 64-bit
/// hash (`Object.hashAll` keeps 29 bits, and a run that collides with a
/// common one would be dropped with it). A collision otherwise only puts
/// a pair up for the exact measure.
Set<int> _runs(List<int> stream, int length) {
  final runs = <int>{};
  for (var i = 0; i + length <= stream.length; i++) {
    var hash = 0;
    for (var k = i; k < i + length; k++) {
      hash = hash * 1000003 + stream[k];
    }
    runs.add(hash);
  }
  return runs;
}

/// The length of the longest common subsequence of [a] and [b].
int _commonSubsequence(List<int> a, List<int> b) {
  var previous = List<int>.filled(b.length + 1, 0);
  var current = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    final token = a[i - 1];
    for (var j = 1; j <= b.length; j++) {
      current[j] = token == b[j - 1]
          ? previous[j - 1] + 1
          : math.max(previous[j], current[j - 1]);
    }
    final swap = previous;
    previous = current;
    current = swap;
  }
  return previous[b.length];
}
