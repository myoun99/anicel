// The audit's "nobody calls it" sweep: every top-level declaration of the
// app that its `main` never reaches.
//
//   dart tool/refactor/unreferenced.dart <repoRoot>
//
// REACHED, not named: a declaration is alive when `main` names it, or
// something alive does. ↩️Till 2026-12-22 it was alive when any other line
// of lib/ held its name, so a class was kept by its own constructor, by a
// comment, by a State of its own, and by another dead one — and a widget
// that nothing but its test ever built landed as the fix it was to be (card
// the-nobody-calls-it-sweep-misses-classes: DrawThroughTransform).
//
// ⚠️By NAMES, with no types resolved, so it errs one way: two of one name are
// alive together, and what it says is dead is.
import 'dart:io';

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';

import 'app_sources.dart';

/// One top-level declaration of the app.
class TopDeclaration {
  TopDeclaration({
    required this.file,
    required this.library,
    required this.kind,
    required this.name,
    required this.names,
    required this.members,
    required this.opens,
    required this.entry,
  });

  /// The file it stands in, from the repository's root.
  final String file;

  /// The file of the library it is of — its own, or the one it is a part of.
  final String library;
  final String kind;
  final String name;

  /// What it names of the top level: every identifier in it that is no
  /// member of something (`a.b` names `a`).
  final Set<String> names;

  /// Every identifier in it, members and all: what brings an extension in.
  final Set<String> members;

  /// An extension's own members — it is used by naming one of them; null for
  /// anything else.
  final Set<String>? opens;

  /// Called from outside the app's Dart: its `main`, a VM entry point.
  final bool entry;

  bool get isPrivate => name.startsWith('_');

  /// How a ledger names it.
  String get id => '$file · $name';
}

/// The declarations under [root]'s `lib/` that its `main` never reaches —
/// the lab's (`lib/dev/`) neither asked for nor counted as a use.
List<TopDeclaration> unreachedDeclarations(String root) =>
    unreachedIn(_sourcesUnder(root));

/// The same of [sources], each file's text by its path from the
/// repository's root.
List<TopDeclaration> unreachedIn(Map<String, String> sources) =>
    _unreachedOf(_declarationsOf(sources));

List<TopDeclaration> _unreachedOf(List<TopDeclaration> all) {
  final byName = <String, List<TopDeclaration>>{};
  final byMember = <String, List<TopDeclaration>>{};
  for (final each in all) {
    (byName[each.name] ??= []).add(each);
    for (final member in each.opens ?? const <String>{}) {
      (byMember[member] ??= []).add(each);
    }
  }
  final reached = {
    for (final each in all)
      if (each.entry) each,
  };
  final toRead = [...reached];
  while (toRead.isNotEmpty) {
    final from = toRead.removeLast();
    final named = [
      for (final name in from.names)
        for (final each in byName[name] ?? const <TopDeclaration>[])
          if (!each.isPrivate || each.library == from.library) each,
      for (final member in from.members) ...?byMember[member],
    ];
    toRead.addAll(named.where(reached.add));
  }
  return [
    for (final each in all)
      if (!reached.contains(each)) each,
  ];
}

Map<String, String> _sourcesUnder(String root) {
  final base = root.replaceAll('\\', '/');
  return {
    for (final path in appDartFiles('$base/lib'))
      path.substring(base.length + 1): File(path).readAsStringSync(),
  };
}

List<TopDeclaration> _declarationsOf(Map<String, String> sources) => [
  for (final MapEntry(key: file, value: source) in sources.entries)
    ..._declarationsIn(file, source),
];

List<TopDeclaration> _declarationsIn(String file, String source) {
  final unit = parseString(
    content: source,
    featureSet: FeatureSet.latestLanguageVersion(),
    throwIfDiagnostics: false,
  ).unit;
  final library = _libraryOf(unit, file);
  final prefixes = {
    for (final directive in unit.directives.whereType<ImportDirective>())
      ?directive.prefix?.name,
  };
  TopDeclaration declared(
    String kind,
    String name,
    AnnotatedNode node, {
    Set<String>? opens,
  }) {
    final tokens = _identifiersOf(node).toList();
    return TopDeclaration(
      file: file,
      library: library,
      kind: kind,
      name: name,
      names: {
        for (final token in tokens)
          if (!_isMember(token, prefixes)) token.lexeme,
      },
      members: {for (final token in tokens) token.lexeme},
      opens: opens,
      entry:
          (file == 'lib/main.dart' && name == 'main') ||
          node.toSource().contains("'vm:entry-point'"),
    );
  }

  return [
    for (final each in unit.declarations)
      ...switch (each) {
        FunctionDeclaration() => [declared('function', each.name.lexeme, each)],
        ClassDeclaration() => [
          declared('class', each.namePart.typeName.lexeme, each),
        ],
        MixinDeclaration() => [declared('mixin', each.name.lexeme, each)],
        EnumDeclaration() => [
          declared('enum', each.namePart.typeName.lexeme, each),
        ],
        ExtensionTypeDeclaration() => [
          declared(
            'extension type',
            each.primaryConstructor.typeName.lexeme,
            each,
          ),
        ],
        ExtensionDeclaration() => [
          declared(
            'extension',
            each.name?.lexeme ?? '_',
            each,
            opens: _membersOf(each),
          ),
        ],
        TypeAlias() => [declared('typedef', each.name.lexeme, each)],
        TopLevelVariableDeclaration() => [
          for (final variable in each.variables.variables)
            declared('variable', variable.name.lexeme, each),
        ],
        _ => const <TopDeclaration>[],
      },
  ];
}

/// The file of the library [unit] is of: a `part of '…'` names it.
String _libraryOf(CompilationUnit unit, String file) {
  final uri = unit.directives
      .whereType<PartOfDirective>()
      .firstOrNull
      ?.uri
      ?.stringValue;
  return uri == null ? file : Uri.parse(file).resolve(uri).path;
}

/// Every identifier of [node], comments and strings left out — what a string
/// writes in (`$name`) is one.
Iterable<Token> _identifiersOf(AnnotatedNode node) sync* {
  for (
    // Not `beginToken`, which is the doc comment's, and no code follows that.
    Token? token = node.firstTokenAfterCommentAndMetadata;
    token != null && token.offset < node.end && !token.isEof;
    token = token.next
  ) {
    if (token.isIdentifier) {
      yield token;
    }
  }
}

/// Whether [token] is named as something's member — `b` of `a.b`, but where
/// `a` is an import's prefix.
bool _isMember(Token token, Set<String> prefixes) {
  final before = token.previous;
  return before != null &&
      const {'.', '?.', '..', '?..'}.contains(before.lexeme) &&
      !prefixes.contains(before.previous?.lexeme);
}

Set<String> _membersOf(ExtensionDeclaration extension) => {
  for (final member in extension.body.members)
    ...switch (member) {
      MethodDeclaration() => [member.name.lexeme],
      FieldDeclaration() => [
        for (final field in member.fields.variables) field.name.lexeme,
      ],
      _ => const <String>[],
    },
};

void main(List<String> args) {
  final root = args[0].replaceAll('\\', '/');
  final all = _declarationsOf(_sourcesUnder(root));
  final unreached = _unreachedOf(all);
  final word = RegExp(r'[A-Za-z_$][\w$]*');
  final outside = {
    for (final dir in ['test', 'integration_test', 'tool', 'lib/dev'])
      if (Directory('$root/$dir').existsSync())
        for (final file in Directory('$root/$dir').listSync(recursive: true))
          if (file is File && file.path.endsWith('.dart'))
            for (final each in word.allMatches(file.readAsStringSync()))
              each[0]!,
  };

  stdout.writeln('top-level declarations: ${all.length}');
  void list(String head, Iterable<TopDeclaration> these) {
    stdout.writeln('\n$head (${these.length}):');
    for (final each in these) {
      stdout.writeln('  ${each.kind.padRight(9)} ${each.name}  — ${each.file}');
    }
  }

  final outsideOnly = unreached.where((e) => outside.contains(e.name)).toSet();
  list('NOBODY NAMES IT', unreached.where((e) => !outsideOnly.contains(e)));
  list('ONLY test/, tool/ OR lib/dev/ NAMES IT', outsideOnly);
}
