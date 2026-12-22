import 'dart:io';
import 'dart:typed_data';

import 'package:anicel/src/models/user_sheet_form.dart';
import 'package:anicel/src/services/sheet_form_library.dart';
import 'package:anicel/src/services/sheet_form_library_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/a_company_paper.dart';
import '../helpers/temp_dir.dart';

/// 🗣️I-197-Q1 (유저 2026-12-09): 「앱 설정 라이브러리 + 쓰는 프로젝트에 사본」
/// — THE COMPANY PAPERS THIS DEVICE KEEPS: the numbers each was fitted with,
/// the picture they were fitted on. The file one leaves in
/// (「물론 브러시 프리셋처럼 이거도 개별로 내보내기 가능」) is every preset's
/// (`a_preset_file_goes_where_its_presets_are_kept_test.dart`).
void main() {
  late Directory room;
  late SheetFormLibraryService service;
  late SheetFormLibrary library;

  setUp(() {
    room = Directory.systemTemp.createTempSync('anicel_sheet_forms_');
    service = SheetFormLibraryService(directoryPath: '${room.path}/forms');
    library = SheetFormLibrary(service: service);
  });
  tearDown(() {
    library.dispose();
    deleteTempQuietly(room);
  });

  final paper = aCompanyPaper.form;
  final picture = Uint8List.fromList([1, 2, 3, 4]);
  final other = Uint8List.fromList([9, 8, 7]);

  test('a paper kept is kept on a picture under a name of the library\'s, '
      'and read back so by another run', () async {
    final kept = await library.keep(paper, picture: picture);
    expect(kept.picture, isNot(paper.picture));
    expect(isSheetFormPictureName(kept.picture), isTrue);
    expect(kept.withPicture(paper.picture), paper);
    expect(library.forms, [kept]);
    expect(await library.pictureOf(kept), picture);

    final again = SheetFormLibrary(service: service);
    addTearDown(again.dispose);
    await again.load();
    expect(again.forms, [kept]);
  });

  test('fitted again, a paper keeps its place — on its picture where none '
      'is handed, on a new one in place of the old where one is', () async {
    final first = await library.keep(paper, picture: picture);
    final second = await library.keep(
      paper.withPicture('x.png').copyForTest(id: 'second'),
      picture: other,
    );

    final renamed = await library.keep(first.copyForTest(name: 'renamed'));
    expect(library.forms.map((form) => form.id), [paper.id, 'second']);
    expect(renamed.name, 'renamed');
    expect(renamed.picture, first.picture);
    expect(await library.pictureOf(renamed), picture);

    final redrawn = await library.keep(renamed, picture: other);
    expect(redrawn.picture, isNot(first.picture));
    expect(await library.pictureOf(redrawn), other);
    expect(
      await service.readPicture(first.picture),
      isNull,
      reason: 'the picture it was fitted on before is let go',
    );
    expect(library.forms, [redrawn, second]);
  });

  test('a paper never kept cannot be kept without a picture', () async {
    await expectLater(library.keep(paper), throwsArgumentError);
    expect(library.forms, isEmpty);
  });

  test('a paper taken away goes with its picture', () async {
    final kept = await library.keep(paper, picture: picture);
    await library.remove(kept.id);
    expect(library.forms, isEmpty);
    expect(await service.readPicture(kept.picture), isNull);
    final again = SheetFormLibrary(service: service);
    addTearDown(again.dispose);
    await again.load();
    expect(again.forms, isEmpty);
  });

  test('an index naming a picture outside the folder lists no such paper',
      () async {
    final kept = await library.keep(paper, picture: picture);
    final strays = [
      kept.withPicture('../escape.png'),
      kept.withPicture('a/b.png'),
      kept.withPicture('hash-token-paper.jpg'),
    ];
    await service.saveIndex([kept, ...strays]);
    await library.load();
    expect(library.forms, [kept]);
  });
}

extension on UserSheetForm {
  /// This form under another [id] or [name] — through its one spelling, as
  /// [UserSheetForm.withPicture] is.
  UserSheetForm copyForTest({String? id, String? name}) =>
      UserSheetForm.fromJson({
        ...toJson(),
        'id': ?id,
        'name': ?name,
      })!;
}
