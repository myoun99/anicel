import 'package:flutter_test/flutter_test.dart';

import '../helpers/dart_sources.dart';

/// 🚨A LINKED ROW'S PICTURES ARE KEPT AT ONE HOME, AND ONE PLACE WORKS IT
/// OUT — the registry's: its group's first member (`LayerLinkGroup
/// .canonical`), read for a cel's key by `canonicalCelKey` and for a row by
/// `canonicalOf`.
///
/// 🗣️a-drawing-is-gone-after-save-and-reopen (유저 2026-12-14: 「CSM14의
/// 컷98의 B+1의 2번 프레임에서 그림 그리고 저장하면 다시열었을때
/// 사라져있어」 · 「해당건 최대한 근본적/구조적으로 해결해줘」). The store
/// keeps a linked row's cels at that home, and the save writes a cel only
/// where a row of the project still lists it (`CelOwners`) — which read
/// a kept key's cut and row as the one row that lists it, a second
/// reading of where a linked row's pictures are: cut 98's own mirrors were
/// no one's, and every save left them out. The owner question now files
/// every row at the home the registry gives it; this holds the next
/// reader of a home to the same door.
void main() {
  /// A line's code, its `//` comment apart — a comment may name the door
  /// all it likes.
  String code(String line) {
    final comment = line.indexOf('//');
    return comment < 0 ? line : line.substring(0, comment);
  }

  /// The files under `lib/src` whose code matches [pattern], and how many
  /// were read to find them.
  ({List<String> files, int scanned}) spelling(Pattern pattern) {
    final files = <String>[];
    var scanned = 0;
    for (final file in dartFilesUnder('lib/src')) {
      scanned += 1;
      if (file.readAsLinesSync().map(code).any((l) => l.contains(pattern))) {
        files.add(libPath(file));
      }
    }
    return (files: files..sort(), scanned: scanned);
  }

  test('🚨a cel\'s kept key is worked out by the registry alone', () {
    final found = spelling('canonicalCelKey(');
    expect(found.scanned, greaterThan(500), reason: 'the scan found lib/src');
    expect(found.files, [
      // Where it is declared.
      'lib/src/models/layer_link_registry.dart',
      // The registry from before the link is made, asked where the cels
      // the command moves were kept.
      'lib/src/services/commands/convert_to_linked_cut_command.dart',
      // The store's link resolver — every key it is handed goes home here.
      'lib/src/ui/session/render_caches.dart',
    ]);
  });

  test('🚨a row\'s home is asked of the registry where the owner question '
      'files its rows', () {
    final found = spelling('.canonicalOf(');
    expect(found.scanned, greaterThan(500), reason: 'the scan found lib/src');
    expect(found.files, ['lib/src/models/cel_owners.dart']);
  });

  test('a link group\'s first member is read where the registry works out a '
      'home, and by the edits that move a group\'s cels with it', () {
    final found = spelling(
      RegExp(r'(?<!sync)\.canonical\b|[gG]roup\??\.members\.first\b'),
    );
    expect(found.scanned, greaterThan(500), reason: 'the scan found lib/src');
    expect(found.files, [
      // Where it is declared and read for a home.
      'lib/src/models/layer_link_registry.dart',
      // A group parted: the part holding the first member keeps the cels.
      'lib/src/services/commands/link_group_parts.dart',
      // Rows merged: the merged row is keyed where its group keeps cels.
      'lib/src/services/editing/layer_merge_plan.dart',
      // A cut deleted: the first member's cels re-key onto the next.
      'lib/src/services/editing/links_without_cuts.dart',
      // An attached row's mirror cels are minted under the first member.
      'lib/src/services/project_lookup.dart',
      // The rail's folds, worn by a linked row as one, are the first's.
      'lib/src/ui/session/rail_view.dart',
    ]);
  });
}
