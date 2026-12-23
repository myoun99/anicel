import 'dart:convert';
import 'dart:io';

/// One kind of file a settings room holds, as a public release saved it:
/// a new version's first launch copies the last one's room and reads it
/// (-Q1 「판마다 폴더」, 유저 12-09), so what a person made there has to
/// read the same in every build after.
///
/// ⛔ONE SAMPLER FOR EVERY KIND. The brush library had one of its own
/// (12-12), and the palette was the third family to need it (the project
/// is the first) — so the kinds are entries of one list
/// (`publicSettingsKinds`), read by one loop.
final class PublicSettingsKind {
  /// A kind whose store is one file.
  const PublicSettingsKind({
    required this.name,
    required this.version,
    required this.write,
    required this.read,
  }) : isFolder = false;

  /// A kind whose store is a folder of files under an index, `index.json`:
  /// its sample is the folder.
  const PublicSettingsKind.folder({
    required this.name,
    required this.version,
    required this.write,
    required this.read,
  }) : isFolder = true;

  /// The sample's name before `_v<version>` — its store's own in the room.
  final String name;

  /// The version this build writes it in.
  final int version;

  final bool isFolder;

  /// What the room calls it (`appSettingsEntries`).
  String get entry => isFolder ? name : '$name.json';

  /// Writes a sample at the path its store would — a folder's, the folder —
  /// and gives back the facts of what the save was handed — not of the file
  /// it wrote: read back out of the file, a reader that lost something
  /// would write down the loss as the truth.
  final Future<Map<String, Object?>> Function(String path) write;

  /// The facts of what lies at the path, read the way the app reads it.
  ///
  /// ⚠️What a person would see lost, not the file's JSON: a later version
  /// writes the same things in other words, and a field it adds with a
  /// default would mark every public sample changed.
  final Future<Map<String, Object?>> Function(String path) read;
}

/// One sample of a kind: where its store's file or folder lies, and the
/// version it says it was saved in — read off the document, not the name.
final class PublicSettingsSample {
  PublicSettingsSample(this.path, {required bool isFolder})
    : version =
          (jsonDecode(
                File(isFolder ? '$path/index.json' : path).readAsStringSync(),
              )
              as Map<String, dynamic>)['version']
          as int;

  final String path;
  final int version;

  String get name => Uri.file(path).pathSegments.last;

  /// The facts it was saved with, beside it.
  File get facts => File(
    '${path.endsWith('.json') ? path.substring(0, path.length - 5) : path}'
    '.facts.json',
  );
}

/// The samples of [kind] in [folder], oldest version first — none where it
/// is not.
List<PublicSettingsSample> publicSettingsSamplesIn(
  String folder,
  PublicSettingsKind kind,
) {
  final directory = Directory(folder);
  if (!directory.existsSync()) {
    return const [];
  }
  final named = RegExp(
    '^${RegExp.escape(kind.name)}_v\\d+${kind.isFolder ? '' : '\\.json'}\$',
  );
  return [
    for (final entry in directory.listSync())
      if (entry is Directory == kind.isFolder &&
          named.hasMatch(Uri.file(entry.path).pathSegments.last))
        PublicSettingsSample(entry.path, isFolder: kind.isFolder),
  ]..sort((a, b) => a.version.compareTo(b.version));
}

/// Saves the sample of [kind] in THIS build's version into [folder] with
/// its facts, and gives back the sample.
Future<PublicSettingsSample> writePublicSettingsSample(
  String folder,
  PublicSettingsKind kind,
) async {
  final name = '${kind.name}_v${kind.version}${kind.isFolder ? '' : '.json'}';
  final path = '$folder/$name';
  final facts = await kind.write(path);
  final sample = PublicSettingsSample(path, isFolder: kind.isFolder);
  final text = const JsonEncoder.withIndent('  ').convert(facts);
  sample.facts.writeAsStringSync('$text\n');
  return sample;
}
