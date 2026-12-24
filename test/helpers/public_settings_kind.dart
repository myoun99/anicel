import 'dart:convert';
import 'dart:io';

/// One kind of file that holds what a person made of the app's own, as a
/// public release saved it. In the settings room: a new version's first
/// launch copies the last one's room and reads it (-Q1 「판마다 폴더」, 유저
/// 12-09). Or handed on: a brush file, a preset file and the file of every
/// setting go to other people and other years. Either has to read the same
/// in every build after.
///
/// ⛔ONE SAMPLER FOR EVERY KIND. The brush library had one of its own
/// (12-12), and the palette was the third family to need it (the project
/// is the first) — so the kinds are entries of a list
/// (`publicSettingsKinds`, `publicHandedOnKinds`), read by one loop.
final class PublicSettingsKind {
  /// A kind whose store is one file of the room.
  const PublicSettingsKind({
    required this.name,
    required this.version,
    required this.write,
    required this.read,
  }) : _end = '.json',
       _document = '',
       _versionWord = 'version';

  /// A kind whose store is a folder of files under an index, `index.json`:
  /// its sample is the folder.
  const PublicSettingsKind.folder({
    required this.name,
    required this.version,
    required this.write,
    required this.read,
  }) : _end = '',
       _document = '/index.json',
       _versionWord = 'version';

  /// A kind a person hands on as a file named by [extension], which says
  /// its version under [versionWord].
  const PublicSettingsKind.handedOn({
    required this.name,
    required String extension,
    required String versionWord,
    required this.version,
    required this.write,
    required this.read,
  }) : _end = '.$extension',
       _document = '',
       _versionWord = versionWord;

  /// The sample's name before `_v<version>` — a store's own in the room.
  final String name;

  /// The version this build writes it in.
  final int version;

  /// How a sample's name ends: its extension, or nothing for a folder.
  final String _end;

  /// Where in a sample its document lies: itself, or a folder's index.
  final String _document;

  final String _versionWord;

  /// What the room calls it (`appSettingsEntries`).
  String get entry => '$name$_end';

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

  PublicSettingsSample _sampleAt(String path) => (
    path: path,
    name: Uri.file(path).pathSegments.last,
    version:
        (jsonDecode(File('$path$_document').readAsStringSync())
                as Map<String, dynamic>)[_versionWord]
            as int,
    facts: File(
      '${path.substring(0, path.length - _end.length)}.facts.json',
    ),
  );
}

/// One sample of a kind: where its file or folder lies and what that is
/// called, the version it says it was saved in — read off the document, not
/// the name — and, beside it, the facts it was saved with.
typedef PublicSettingsSample = ({
  String path,
  String name,
  int version,
  File facts,
});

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
    '^${RegExp.escape(kind.name)}_v\\d+${RegExp.escape(kind._end)}\$',
  );
  return [
    for (final entry in directory.listSync())
      if (named.hasMatch(Uri.file(entry.path).pathSegments.last))
        kind._sampleAt(entry.path),
  ]..sort((a, b) => a.version.compareTo(b.version));
}

/// Saves the sample of [kind] in THIS build's version into [folder] with
/// its facts, and gives back the sample.
Future<PublicSettingsSample> writePublicSettingsSample(
  String folder,
  PublicSettingsKind kind,
) async {
  final path = '$folder/${kind.name}_v${kind.version}${kind._end}';
  final facts = await kind.write(path);
  final sample = kind._sampleAt(path);
  final text = const JsonEncoder.withIndent('  ').convert(facts);
  sample.facts.writeAsStringSync('$text\n');
  return sample;
}
