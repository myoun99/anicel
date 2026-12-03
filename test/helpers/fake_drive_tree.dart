import 'dart:io';

import 'package:anicel/src/core/path_names.dart';
import 'package:anicel/src/services/persistence/provider_documents.dart';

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
  ProviderDocument get top => ProviderDocument(uri: _uriOf(''), name: 'Drive');

  /// The folder [name] directly at the top, made where it is not.
  ProviderDocument folder(String name) {
    Directory('${root.path}/$name').createSync(recursive: true);
    return ProviderDocument(uri: _uriOf(name), name: name);
  }

  /// What the tree holds, by its path below the top — a folder's ending in
  /// `/` — sorted.
  List<String> get holds {
    final prefix = root.path.replaceAll(r'\', '/').length + 1;
    return [
      for (final entry in root.listSync(recursive: true))
        '${entry.path.replaceAll(r'\', '/').substring(prefix)}'
            '${entry is Directory ? '/' : ''}',
    ]..sort();
  }

  /// The bytes of the file at [below], its path below the top.
  String read(String below) => File('${root.path}/$below').readAsStringSync();

  static const String _scheme = 'content://drive/tree/';

  String _uriOf(String below) => '$_scheme$below';

  String _pathOf(Object? uri) {
    final below = (uri! as String).substring(_scheme.length);
    return below.isEmpty ? root.path : '${root.path}/$below';
  }

  String _belowOf(String path) {
    final top = root.path.replaceAll(r'\', '/');
    final spelled = path.replaceAll(r'\', '/');
    return spelled == top ? '' : spelled.substring(top.length + 1);
  }

  Map<String, Object?> _item(String path) => {
    'uri': _uriOf(_belowOf(path)),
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
        return {
          'status': 'granted',
          'items': [
            for (final entry in Directory(
              _pathOf(arguments['uri']),
            ).listSync())
              if (entry is File) _item(entry.path),
          ],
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
