import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/controllers/default_project_helpers.dart';
import 'package:anicel/src/services/persistence/anicel_file_service.dart';
import 'package:anicel/src/services/persistence/anicel_project_archive.dart';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/a_file_a_newer_anicel_saved.dart';
import '../../helpers/cel_text_fixture.dart';
import '../../helpers/project_scratch_folder.dart';

/// 🗣️유저 2026-12-09 (card files-open-across-versions-from-the-public-
/// release): 「더 새 파일 만나면 안열리는거, 클튜나 포토샵같은거도
/// 그렇게하나? 그건 아닐거같은데. 열리지않나.」 — an older Anicel opens a
/// newer file: what it knows as it is, what it does not passed over, and
/// said to be a newer one (the session gives it no place to save back to —
/// a_project_a_newer_anicel_saved_opens_with_no_place_test). Refused only
/// where its bones are past this build (`readableFrom`).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('🎯a newer file whose bones this build reads opens, what it knows '
      'as it is — and is said to be a newer one', () {
    final document = decodeAnicelProjectDocument(newerProjectDocument());

    expect(document.savedByANewerAnicel, isTrue);
    expect(
      document.project.toJson(),
      createDefaultProject(
        createdAt: document.project.createdAt,
      ).toJson(),
      reason: 'the words of later passed over, the rest read as written',
    );
  });

  test('a newer file whose bones are past this build is refused by its '
      'number', () {
    expect(
      () => decodeAnicelProjectDocument(
        newerProjectDocument(readableFrom: newerFormat),
      ),
      throwsA(
        isA<AnicelFormatRefused>()
            .having((error) => error.newer, 'newer', isTrue)
            .having((error) => error.saved, 'saved', newerFormat),
      ),
    );
  });

  test('a newer file that says its bones are readable and is not is refused '
      'by its number — not in words naming nothing', () {
    expect(
      () => decodeAnicelProjectDocument(
        newerProjectDocument(project: {'tracks': 'not what they were'}),
      ),
      throwsA(
        isA<AnicelFormatRefused>().having(
          (error) => error.newer,
          'newer',
          isTrue,
        ),
      ),
    );
  });

  test('a file of this build says where its bones are readable from, and is '
      'not a newer one', () {
    final archive = ZipDecoder().decodeBytes(
      buildAnicelArchiveBytes(project: createDefaultProject(), cels: const []),
    );
    final entry =
        archive.find(anicelProjectEntryNameCompressed) ??
        archive.find(anicelProjectEntryName)!;
    final bytes = decodeAnicelProjectEntryBytes(entry.name, entry.readBytes()!);

    expect(
      (jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>)['readableFrom'],
      anicelReadableFromFormatVersion,
    );
    expect(decodeAnicelProjectDocument(bytes).savedByANewerAnicel, isFalse);
  });

  test('opened from its file, a newer project keeps its cels and passes '
      'over the entry it has no reader for', () async {
    final folder = await Directory.systemTemp.createTemp('qa-newer');
    deleteAfterSessionEnds(folder);
    final path = '${folder.path}/newer.anicel';
    writeNewerAnicelFile(path, cel: celTextTestKey);

    final opened = await const AnicelFileService().open(filePath: path);

    expect(opened.savedByANewerAnicel, isTrue);
    expect(opened.cels.keys, [celTextTestKey]);
  });
}
