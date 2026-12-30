import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../core/path_names.dart' show fileNameOfPath;
import '../models/brush_tip_entry.dart';
import '../models/brush_tip_mask.dart';
import '../models/media_asset.dart' show isOneStoredName, mediaNameParts;
import 'brush_tip_image_codec.dart';
import 'persistence/app_support_path.dart';
import 'persistence/named_file_folder.dart';
import 'persistence/versioned_settings_file.dart';

/// Reads and writes the shared brush tip library: a FOLDER of PNGs plus a
/// small index.
///
/// Clip Studio keeps the same three things — the image is a PNG, a catalog
/// maps brushes to it, and a thumbnail sits alongside so the palette can
/// draw without decoding the original (see `sut/sut_decoder.dart`, which
/// reads exactly that layout out of a `.sut`). The difference here is a
/// folder instead of a database, so the tips are files the user can look at,
/// copy and back up.
///
/// Tips are app state, not project data: an artwork's pixels are already
/// committed, so a missing tip costs a brush preset, never a drawing.
class BrushTipLibraryService {
  BrushTipLibraryService({String? directoryPath})
    : directoryPath = directoryPath ?? defaultBrushTipDirectoryPath();

  /// Folder holding `index.json` and one PNG per tip.
  final String directoryPath;

  /// ⚠️Sandboxed under `FLUTTER_TEST`, as the presets that point at these
  /// tips are: the workspace builds this library itself, so a widget test
  /// reaches it through the production wiring.
  static String defaultBrushTipDirectoryPath() =>
      testRedirectedAppSettingsPath('brush_tips', sandbox: 'brush_tips');

  /// Index file format version.
  static const int indexVersion = 1;

  String get indexPath => '$directoryPath/index.json';

  /// The folder, holding the pictures under names of its own
  /// ([isOneStoredName]) — nothing is kept under another
  /// ([NamedFileFolder.pathOf], board `law-저장`).
  NamedFileFolder get _folder =>
      NamedFileFolder(directoryPath, isName: isOneStoredName);

  /// The same folder as an earlier release kept it: each picture under its
  /// tip's id, whatever letters it was in — a `.sut`'s Korean name. Read
  /// where [_folder] has none, and deleted with it, for an id that names a
  /// file of this folder and none beside it; ⛔never written.
  ///
  /// ⛔AND NEVER RENAMED INTO THE OTHER: a picture on its way between two
  /// names is at neither for whoever asks meanwhile, and an import that
  /// comes while the library still loads asks whether the id is taken
  /// (`BrushTipLibrary.standIn`) — it wrote its own there, and the old one
  /// was then put over it (2026-12-29, before it shipped).
  NamedFileFolder get _asKeptBefore => NamedFileFolder(
    directoryPath,
    isName: (file) => fileNameOfPath(file) == file,
  );

  /// Where the picture of the tip [id] is kept.
  @visibleForTesting
  String imagePathFor(String id) => _folder.pathOf(_fileOf(id))!;

  /// The name the picture of the tip [id] is kept under, whatever the id
  /// says.
  ///
  /// 🚨★★★**AN ID IS READ OUT OF A BRUSH FILE, AND A BRUSH FILE COMES FROM
  /// ANYWHERE** (card `a-brush-files-tip-id-is-a-file-name-unchecked`,
  /// 2026-12-29). It was the file's name as it stood: importing a tip called
  /// `../x` wrote `x.png` beside the folder, and deleting that tip deleted
  /// whatever stood there. So an id that is one stored name is its
  /// picture's name, and any other's picture is kept under a name made of
  /// it, by the one derivation of those ([mediaNameParts]).
  ///
  /// ⛔The id itself is left as it came: the presets and the hand's settings
  /// name their tip by it.
  static String _fileOf(String id) {
    if (isOneStoredName(id)) {
      return '$id.png';
    }
    final (:hash, :safe) = mediaNameParts(id);
    return '$hash-$safe.png';
  }

  /// Reads the index — names, sizes and thumbnails, no image decoding.
  /// A missing or unreadable index means an empty library, never an error:
  /// the built-in tips are added by the caller and always exist.
  Future<List<BrushTipEntry>> loadIndex() async {
    try {
      final file = File(indexPath);
      if (!await file.exists()) {
        return const <BrushTipEntry>[];
      }
      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final entries = decoded['tips'] as List<dynamic>;
      final seen = <String>{};
      return [
        for (final entry in entries)
          BrushTipEntry.fromJson(entry as Map<String, dynamic>),
      ].where((entry) => seen.add(entry.id)).toList();
    } on Object catch (_) {
      return const <BrushTipEntry>[];
    }
  }

  /// Decodes one tip's image. Returns `null` when the file is gone or
  /// unreadable — a tip that cannot be read degrades to the parametric round
  /// tip with a warning, the same rule Clip Studio import already follows
  /// for a missing material.
  Future<BrushTipMask?> loadMask(String id) async {
    final bytes =
        await _folder.read(_fileOf(id)) ??
        await _asKeptBefore.read('$id.png');
    if (bytes == null) {
      return null;
    }
    try {
      return await decodeBrushTipImage(bytes, id: id);
    } on Object catch (_) {
      return null;
    }
  }

  Future<void> saveIndex(List<BrushTipEntry> entries) => saveVersionedSettings(
    filePath: indexPath,
    version: indexVersion,
    json: {
      'tips': [
        for (final entry in entries)
          if (!entry.builtIn) entry.toJson(),
      ],
    },
  );

  /// Writes [mask] as this library's copy of a tip and returns its entry.
  /// The caller owns the index; this only puts the image on disk.
  Future<BrushTipEntry> writeImage(
    BrushTipMask mask, {
    required String name,
  }) async {
    await _folder.write(_fileOf(mask.id), await encodeBrushTipImage(mask));
    return BrushTipEntry(
      id: mask.id,
      name: name,
      size: mask.size,
      thumbnail: await brushTipThumbnailAlpha(
        mask,
        side: brushTipThumbnailSide,
      ),
      mask: mask,
    );
  }

  /// Removes a tip's image. A missing file is not an error — the index is
  /// the record that matters, and it is written by the caller.
  Future<void> deleteImage(String id) async {
    await _folder.delete(_fileOf(id));
    await _asKeptBefore.delete('$id.png');
  }
}

/// Mints an id for a tip the user adds by hand.
///
/// The counter is not decoration: registering a folder of PNGs at once puts
/// several tips in the SAME millisecond, and two tips sharing an id would
/// mean two brushes sharing a file.
String nextUserBrushTipId({required int sequence}) =>
    'tip-${DateTime.now().millisecondsSinceEpoch}-$sequence';
