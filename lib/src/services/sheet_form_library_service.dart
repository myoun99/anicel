import 'dart:typed_data';

import '../models/media_asset.dart' show isOneStoredName, mintMediaCarry;
import '../models/user_sheet_form.dart';
import 'persistence/app_support_path.dart';
import 'persistence/named_file_folder.dart';
import 'persistence/settings_file.dart';
import 'persistence/versioned_settings_file.dart';

/// Reads and writes THE COMPANY PAPERS THIS DEVICE KEEPS (I-197): a folder
/// of the pictures they were fitted on, plus a small index of the numbers
/// each was fitted with — the fonts' layout (`FontLibraryService`), for the
/// same reason: files a person can look at, copy and back up.
///
/// 🗣️I-197-Q1 (유저 2026-12-09): 「앱 설정 라이브러리 + 쓰는 프로젝트에 사본」
/// — a paper is this device's, in the settings room, and a cut that prints
/// on one carries its own copy (`CompanySheet`), so the library can change
/// or lose it without a cut's sheet changing.
class SheetFormLibraryService {
  SheetFormLibraryService({String? directoryPath})
    : directoryPath = directoryPath ?? defaultDirectoryPath();

  /// Folder holding `index.json` and one picture per paper.
  final String directoryPath;

  /// The folder's name in the settings room — its files' in a settings file
  /// under it ([sheetFormSettingsFile]). ⚠️Spelled out again below, as the
  /// palettes' is (`ColorPaletteFileService.fileName`).
  static const String entry = 'sheet_forms';

  /// The index's name in a settings file.
  static const String indexEntry = '$entry/index.json';

  /// ⚠️Sandboxed under `FLUTTER_TEST`, as every library of the room is: a
  /// widget test reaching it through the production wiring would list, and
  /// write into, the developer's own papers.
  static String defaultDirectoryPath() =>
      testRedirectedAppSettingsPath('sheet_forms', sandbox: 'sheet_forms');

  /// Index file format version.
  static const int indexVersion = 1;

  String get indexPath => '$directoryPath/index.json';

  /// The folder, holding the pictures under names of its own
  /// ([isSheetFormPictureName]) — nothing is kept, read or deleted under
  /// another ([NamedFileFolder.pathOf], board `law-저장`).
  NamedFileFolder get _folder =>
      NamedFileFolder(directoryPath, isName: isSheetFormPictureName);

  /// A name to keep a new paper's picture under — minted, so never one a
  /// picture was kept under before.
  String mintPictureName() =>
      mintMediaCarry('$directoryPath/paper.png');

  /// The papers of the library, in the order they were brought. A missing
  /// or unreadable index is an empty library, never an error; a paper whose
  /// picture is not a name of the folder's is left out.
  Future<List<UserSheetForm>> loadIndex() async =>
      await loadVersionedSettings(
        filePath: indexPath,
        version: indexVersion,
        fromJson: (json) => [
          for (final form in _formsIn(json))
            if (isSheetFormPictureName(form.picture)) form,
        ],
      ) ??
      const [];

  Future<void> saveIndex(List<UserSheetForm> forms) => saveVersionedSettings(
    filePath: indexPath,
    version: indexVersion,
    json: _indexOf(forms),
  );

  /// Where the picture kept under [file] lies — [file] a name of the
  /// folder's ([isSheetFormPictureName]), as every paper of the index is.
  String picturePathOf(String file) => _folder.pathOf(file)!;

  Future<void> writePicture(String file, Uint8List bytes) =>
      _folder.write(file, bytes);

  Future<Uint8List?> readPicture(String file) => _folder.read(file);

  Future<void> deletePicture(String file) => _folder.delete(file);
}

Map<String, dynamic> _indexOf(List<UserSheetForm> forms) => {
  'forms': [for (final form in forms) form.toJson()],
};

List<UserSheetForm> _formsIn(Map<String, dynamic> json) => [
  for (final entry in json['forms'] as List<dynamic>)
    ?UserSheetForm.fromJson(entry),
];

/// [form] alone, on [picture], as a settings file: the library's own index
/// holding just it, and its picture beside it — what a paper leaves this
/// device as, and comes into another's as (🗣️I-197, 유저 2026-12-07:
/// 「물론 브러시 프리셋처럼 이거도 개별로 내보내기 가능」).
String sheetFormSettingsFile(UserSheetForm form, Uint8List picture) =>
    encodeSettingsFile(
      {
        SheetFormLibraryService.indexEntry: versionedSettingsDocument(
          SheetFormLibraryService.indexVersion,
          _indexOf([form]),
        ),
      },
      files: {_pictureEntryOf(form): picture},
    );

/// The papers [file] holds, each with the picture it was fitted on — null
/// where it holds none this build reads.
///
/// ⚠️A paper's picture is found under the name the form says, and kept
/// under none: the receiving library mints its own
/// (`SheetFormLibrary.keep`).
List<({UserSheetForm form, Uint8List picture})>? sheetFormsInSettingsFile(
  SettingsFile file,
) => readStoreDocument(
  file,
  SheetFormLibraryService.indexEntry,
  version: SheetFormLibraryService.indexVersion,
  read: (json) => [
    for (final form in _formsIn(json))
      if (file.files[_pictureEntryOf(form)] case final picture?
          when picture.isNotEmpty)
        (form: form, picture: picture),
  ],
);

String _pictureEntryOf(UserSheetForm form) =>
    '${SheetFormLibraryService.entry}/${form.picture}';

/// Whether the library keeps a paper's picture under [file]: a name it
/// mints ([SheetFormLibraryService.mintPictureName]) — one stored name, a
/// PNG.
bool isSheetFormPictureName(String file) =>
    file.length <= 120 && isOneStoredName(file) && file.endsWith('.png');
