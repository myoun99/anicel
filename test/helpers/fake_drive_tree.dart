import 'dart:io';

import 'package:anicel/src/core/path_names.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart';

import 'files_written_under.dart';

/// A document provider's tree with no filesystem path — Google Drive's,
/// which Android's folder window lists — as the native side answers for it
/// (MainActivity's `documentIn` · `documentsIn` · `writeDocument`): every
/// document an entry under [root], named by its path below it.
///
/// Hand [call] to [ProviderDocuments.debugChannel].
final class FakeDriveTree {
  FakeDriveTree(this.root);

  final Directory root;

  /// Names the provider will not make or open a document of.
  final Set<String> refused = {};

  /// Makes a document, and will not write into it.
  bool refusesWrites = false;

  /// What the provider says of a write it refused ([refusesWrites]).
  static const String writeError = 'EACCES (the provider said no)';

  /// Will not list a folder's documents.
  bool refusesListing = false;

  /// Every method asked of it, in order.
  final List<String> calls = [];

  /// The folder at the top of the tree, as a folder window hands it over.
  ProviderDocument get top =>
      ProviderDocument(uri: _uriOf(root.path), name: 'Drive');

  /// The folder [name] directly at the top, made where it is not.
  ProviderDocument folder(String name) {
    final path = '${root.path}/$name';
    Directory(path).createSync(recursive: true);
    return ProviderDocument(uri: _uriOf(path), name: name);
  }

  /// The files the tree holds, by their paths below the top, in name order
  /// ([filesWrittenUnder] — the one walk of what a run wrote).
  List<String> get holds => filesWrittenUnder(root);

  /// The bytes of the file at [below], its path below the top.
  String read(String below) => File('${root.path}/$below').readAsStringSync();

  /// Where the documents at [uris] stand, as [holds] says it.
  List<String> standing(List<String> uris) => [
    for (final uri in uris) _pathOf(uri).substring(root.path.length + 1),
  ]..sort();

  /// Each document's URI, by the entry behind it, and back. A provider's
  /// URI names a document by an id of its own, as Drive's does — never by
  /// its name, so a name is known only where the app was told it.
  final Map<String, String> _uriOfPath = {};
  final Map<String, String> _pathOfUri = {};

  String _uriOf(String path) => _uriOfPath.putIfAbsent(
    path.replaceAll(r'\', '/'),
    () {
      final uri = 'content://drive/document/${_uriOfPath.length}';
      _pathOfUri[uri] = path.replaceAll(r'\', '/');
      return uri;
    },
  );

  String _pathOf(Object? uri) => _pathOfUri[uri]!;

  Map<String, Object?> _item(String path) => {
    'uri': _uriOf(path),
    'name': fileNameOfPath(path),
    'size': FileSystemEntity.isFileSync(path) ? File(path).lengthSync() : null,
  };

  Future<Map<Object?, Object?>?> call(
    String method,
    Map<String, Object?> arguments,
  ) async {
    calls.add(method);
    switch (method) {
      case 'documentIn':
        final name = arguments['name']! as String;
        final isFolder = arguments['folder']! as bool;
        final path = '${_pathOf(arguments['uri'])}/$name';
        final standing = FileSystemEntity.typeSync(path);
        if (refused.contains(name) ||
            (standing != FileSystemEntityType.notFound &&
                (standing == FileSystemEntityType.directory) != isFolder)) {
          return {'status': 'refused', 'error': name};
        }
        if (isFolder) {
          Directory(path).createSync();
        } else if (standing == FileSystemEntityType.notFound) {
          File(path).createSync();
        }
        return {
          'status': 'granted',
          'items': [_item(path)],
        };
      case 'documentsIn':
        if (refusesListing) {
          return {'status': 'unavailable'};
        }
        // A provider answers in an order of its own — here, backwards by
        // name — so the order a test sees is the app's.
        final files = [
          for (final entry in Directory(_pathOf(arguments['uri'])).listSync())
            if (entry is File) entry.path,
        ]..sort((a, b) => b.compareTo(a));
        return {
          'status': 'granted',
          'items': [for (final path in files) _item(path)],
        };
      case 'writeDocument':
        final path = _pathOf(arguments['uri']);
        if (refusesWrites) {
          return {'status': 'refused', 'error': writeError};
        }
        File(arguments['sourcePath']! as String).copySync(path);
        return {'status': 'granted'};
      case 'documentTransferred':
        return {'value': 0};
    }
    return null;
  }
}
