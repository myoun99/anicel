// Carries a .anicel at format 38–40 over to 41, in place — the recipe the
// v41 paragraph of anicel_project_archive.dart gives: a drawing id that
// joined what it was named after into a string is respelled as its family's
// record, in the document and in each cel's entry name and head.
//
// Run with:
//   flutter test tool/carry_to_v41.dart --dart-define=FILE=C:/path/a.anicel
//
// ⚠️`flutter test`, NOT `dart run` (tool/cut_scale_project.dart says why).
//
// It writes the way a save does: the respelled document and the re-keyed
// cels are appended (appendAnicelEntries), their pixels spliced through
// untouched (AnicelCelBlob.reKeyed), the old names let go — and then what
// it wrote is packed down into the holes it let go (compactAnicelInPlace
// from where it found the directory, as every save packs its own write).
// Each new copy is shorter than the old — its name is — so it fits the
// hole its old copy left, and the file ends no longer than it was. A carry
// that dies half way opens as the file before it.
// ⚠️Close the file in the app first: nothing here tells a reader its bytes
// moved.
//
// ⛔ONE-OFF, and outside the app on purpose (유저 2026-10-06 · 10-18: the app
// keeps no reader of an older shape; 관제 12-03: carry the copies the
// round measures and shoots with, so the floor's rise stops none of them).
// It goes once they are carried — card
// a-drawing-is-three-objects-on-the-dart-heap.
// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/models/brush_frame_key.dart';
import 'package:anicel/src/models/envelope/cut_envelope_ink_keys.dart';
import 'package:anicel/src/models/frame_id.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/timesheet_ink_keys.dart';
import 'package:anicel/src/services/persistence/anicel_incremental_writer.dart';
import 'package:anicel/src/services/persistence/anicel_payload_codec.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:anicel/src/services/persistence/brush_drawing_binary_codec.dart';
import 'package:flutter_test/flutter_test.dart';

const String _fileDefine = String.fromEnvironment('FILE');

void main() {
  test('carries the file over to v41', () async {
    if (_fileDefine.isEmpty) {
      fail('--dart-define=FILE=<path> names the file to carry');
    }
    print('carry: ${await carryToV41(_fileDefine)}');
  }, timeout: const Timeout(Duration(minutes: 30)));
}

/// What [carryToV41] did — counts only, never an id or a name.
typedef CarryToV41 = ({
  int fromVersion,
  int documentIds,
  int cels,
  int unresolved,
});

/// Carries the file at [path] over to v41 in place (see the head of this
/// file); a file already at 41 is left as it is.
Future<CarryToV41> carryToV41(String path) async {
  final layout = readAnicelZipLayoutFile(path);
  final docEntry =
      layout.entryNamed(anicelProjectEntryNameCompressed) ??
      layout.entryNamed(anicelProjectEntryName) ??
      (throw const FormatException('No project document in the file.'));
  final document =
      jsonDecode(
            utf8.decode(
              decodeAnicelProjectEntryBytes(
                docEntry.name,
                _bytesOf(path, docEntry),
              ),
            ),
          )
          as Map<String, dynamic>;
  final from = document['formatVersion'] as int? ?? 0;
  if (from == anicelFormatVersion) {
    return (fromVersion: from, documentIds: 0, cels: 0, unresolved: 0);
  }
  if (from < 38 || from > 40) {
    throw FormatException('Carries 38–40 to 41, not $from.');
  }

  final rows = <String>{};
  final drawings = <String>{};
  void gather(Object? node) {
    if (node is Map<String, dynamic>) {
      if (node['frames'] case final List<dynamic> frames) {
        if (node['id'] case {'value': final String row}) rows.add(row);
        for (final frame in frames) {
          switch (frame) {
            case {'id': {'value': final String id}}:
              drawings.add(id);
            // v40's counted drawing, as a mirror's name joined it.
            case {'id': {'value': final int count}}:
              drawings.add(FrameId.read(count).spelling);
          }
        }
      }
      node.values.forEach(gather);
    } else if (node is List<dynamic>) {
      node.forEach(gather);
    }
  }

  gather(document);
  final respeller = _Respeller(rows: rows, drawings: drawings);

  var documentIds = 0;
  Object? respelled(Object? node) {
    if (node is String) {
      final again = respeller.drawing(node);
      if (again == null) return node;
      documentIds += 1;
      return again.jsonValue;
    }
    if (node is Map<String, dynamic>) {
      return {
        for (final MapEntry(:key, :value) in node.entries)
          (respeller.drawing(key)?.spelling ?? key): respelled(value),
      };
    }
    if (node is List<dynamic>) return [for (final n in node) respelled(n)];
    return node;
  }

  final carried = respelled(document)! as Map<String, dynamic>
    ..['formatVersion'] = anicelFormatVersion;
  final packed = compressAnicelPayload(utf8.encode(jsonEncode(carried)));
  final newEntries = <String, Uint8List>{
    anicelProjectEntryNameCompressed: Uint8List(1 + packed.bytes.length)
      ..[0] = packed.codec
      ..setRange(1, 1 + packed.bytes.length, packed.bytes),
  };
  final removeNames = <String>{
    if (docEntry.name != anicelProjectEntryNameCompressed) docEntry.name,
  };

  var cels = 0;
  for (final entry in layout.entries) {
    if (!isAnicelCelEntryName(entry.name)) continue;
    final key = anicelCelKeyOfEntryName(entry.name);
    final again = respeller.celOf(key);
    if (again == null) continue;
    final blob = AnicelCelBlob(_bytesOf(path, entry));
    final rekeyed = AnicelCelBlob.reKeyed(
      blob,
      BrushFrameKey(
        projectId: key.projectId,
        trackId: key.trackId,
        cutId: key.cutId,
        layerId: key.layerId,
        frameId: again,
      ),
    );
    newEntries[anicelCelEntryName(rekeyed.key)] = rekeyed.bytes;
    removeNames.add(entry.name);
    cels += 1;
  }

  final appended = appendAnicelEntries(
    path: path,
    newEntries: newEntries,
    removeNames: removeNames,
    found: layout,
  );
  // No session holds the file, so no ref moves and no range stays.
  await compactAnicelInPlace(
    path: path,
    layout: appended,
    readers: (move: (_) async {}, holding: const {}),
    from: layout.centralDirectoryOffset,
  );
  return (
    fromVersion: from,
    documentIds: documentIds,
    cels: cels,
    unresolved: respeller.unresolved,
  );
}

Uint8List _bytesOf(String path, AnicelZipEntry entry) {
  final file = File(path).openSync();
  try {
    file.setPositionSync(entry.dataOffset);
    return file.readSync(entry.length);
  } finally {
    file.closeSync();
  }
}

/// The older spellings of each family, read back into their records.
final class _Respeller {
  _Respeller({required this.rows, required this.drawings});

  /// The rows and the drawings the document holds, as it spells them —
  /// what tells a mirror's row from its base, both of which may hold `-`.
  final Set<String> rows;
  final Set<String> drawings;

  /// Mirrors whose row and base no split of the document's names gave.
  int unresolved = 0;

  static const _mirror = 'attach-mirror-';
  static final _span = RegExp(r'^(.+)-span-(\d+)(?:-(\d+))?$');

  /// [spelled] as v41 has it where it was a drawing of a family; null for
  /// any other string.
  FrameId? drawing(String spelled) {
    final family = _family(spelled);
    if (family == null && spelled.startsWith(_mirror)) unresolved += 1;
    return family;
  }

  FrameId? _family(String spelled) {
    if (spelled.startsWith(_mirror)) {
      final split = _mirrorSplit(spelled.substring(_mirror.length));
      return split == null
          ? null
          : FrameId.mirror(under: LayerId(split.row), base: split.base);
    }
    if (_span.firstMatch(spelled) case final m? when rows.contains(m[1])) {
      return FrameId.span(
        row: LayerId(m[1]!),
        start: int.parse(m[2]!),
        step: m[3] == null ? 1 : int.parse(m[3]!),
      );
    }
    return null;
  }

  /// The row and the base of a mirror spelled [rest] after its prefix: the
  /// split whose base the document holds as a drawing (or is a family
  /// itself), the row the longest one it holds — and where no base is one
  /// (a mirror outliving the cel it showed: 98 of S5_BA's), the split at
  /// the longest row the document holds.
  ({String row, FrameId base})? _mirrorSplit(String rest) {
    ({String row, FrameId base})? found;
    ({String row, FrameId base})? atALongestRow;
    for (var at = rest.indexOf('-'); at > 0; at = rest.indexOf('-', at + 1)) {
      final row = rest.substring(0, at);
      final base = rest.substring(at + 1);
      if (!rows.contains(row)) continue;
      final family = _family(base);
      final split = (row: row, base: family ?? FrameId.read(base));
      atALongestRow = split;
      if (family != null || drawings.contains(base)) found = split;
    }
    return found ?? atALongestRow;
  }

  /// The id [key]'s cel goes under at v41 — a box or a page of ink, or a
  /// drawing of a family; null where it stays as it is.
  FrameId? celOf(BrushFrameKey key) {
    final spelled = key.frameId.value;
    if (spelled is! String) return null;
    if (isEnvelopeInkKey(key)) {
      final prefix = 'envelope-${key.cutId.value}-';
      return spelled.startsWith(prefix)
          ? FrameId.envelopeBox(spelled.substring(prefix.length))
          : null;
    }
    if (isTimesheetInkKey(key)) {
      final prefix = 'sheet-page-${key.cutId.value}-p';
      final page = spelled.startsWith(prefix)
          ? int.tryParse(spelled.substring(prefix.length))
          : null;
      return page == null ? null : FrameId.sheetPage(page);
    }
    return drawing(spelled);
  }
}
