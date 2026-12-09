import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:anicel/src/models/canvas_size.dart';
import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/cut_id.dart';
import 'package:anicel/src/models/cut_metadata.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/layer_id.dart';
import 'package:anicel/src/models/media_asset.dart';
import 'package:anicel/src/models/project.dart';
import 'package:anicel/src/models/project_id.dart';
import 'package:anicel/src/models/timesheet_sheet_kind.dart';
import 'package:anicel/src/models/track.dart';
import 'package:anicel/src/models/track_id.dart';
import 'package:anicel/src/models/user_sheet_form.dart';
import 'package:anicel/src/services/media/media_asset_uses.dart';
import 'package:anicel/src/services/media/media_moves.dart';
import 'package:anicel/src/ui/editor_session_manager.dart';
import 'package:anicel/src/ui/text/app_strings.dart';
import 'package:anicel/src/ui/text/place_lines.dart';

import '../../helpers/a_company_paper.dart';
import '../../helpers/temp_dir.dart';

const _studio = 'C:/papers/studio.png';
const _other = 'C:/papers/other.png';

Cut _cut(String id, String name, TimesheetSheet paper) => Cut(
  id: CutId(id),
  name: name,
  duration: 12,
  canvasSize: const CanvasSize(width: 640, height: 360),
  layers: [Layer(id: LayerId('$id-a'), name: 'A', frames: const [])],
  metadata: CutMetadata(sheetKind: paper),
);

final _onStudio = CompanySheet(aCompanyPaper.form.withPicture(_studio));

/// Cuts 39 and 40 printing on the studio's paper, its picture in the pool;
/// cut 41 on the six-second sheet.
Project _project() => Project(
  id: const ProjectId('papers'),
  name: 'Papers',
  createdAt: DateTime.utc(2026, 12, 10),
  mediaAssets: [
    MediaAsset(path: _studio, name: 'OO 스튜디오'),
    MediaAsset(path: _other, name: 'other.png'),
  ],
  tracks: [
    Track(
      id: const TrackId('t1'),
      name: 'Video',
      cuts: [
        _cut('c1', '39', _onStudio),
        _cut('c2', '40', _onStudio),
        _cut('c3', '41', TimesheetSheetKind.sixSeconds),
      ],
    ),
  ],
);

TimesheetSheet _paperOf(EditorSessionManager session, String cut) =>
    session.cutById(CutId(cut))!.metadata.sheetKind;

/// 🗣️I-197-Q1 (유저 2026-12-09): 「앱 설정 라이브러리 + 쓰는 프로젝트에
/// 사본」 — a cut on a company's paper carries its own copy: the numbers in
/// its metadata, the picture in the project's pool, where every verb of the
/// pool reaches it.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a cut\'s paper is a use of its picture — named by the cut and the '
      'sheet paper — and of no other file', () {
    final session = EditorSessionManager(initialProject: _project());
    addTearDown(session.dispose);
    final uses = session.mediaPool.mediaAssetUses(_studio).toList();
    expect([for (final use in uses) (use as CutPaperMediaUse).cutId], const [
      CutId('c1'),
      CutId('c2'),
    ]);
    expect(
      mediaAssetUseLine(uses.first, framePlace: session.framePlaceLabel),
      '39 · ${AppText.strings.sheetPaper}',
    );
    expect(session.mediaPool.mediaAssetUses(_other), isEmpty);
  });

  test('a picture that moves takes the papers drawn from it along, and '
      'leaves every other cut as it was', () {
    final project = _project();
    final moved = projectWithMediaMoved(project, {
      _studio: 'D:/moved/studio.png',
    });
    final cuts = moved.tracks.single.cuts;
    expect(
      [for (final cut in cuts) cut.metadata.sheetKind],
      [
        CompanySheet(aCompanyPaper.form.withPicture('D:/moved/studio.png')),
        CompanySheet(aCompanyPaper.form.withPicture('D:/moved/studio.png')),
        TimesheetSheetKind.sixSeconds,
      ],
    );
    expect(identical(cuts[2], project.tracks.single.cuts[2]), isTrue);
    expect(
      identical(projectWithMediaMoved(project, {_other: 'D:/x.png'}).tracks
          .single.cuts.first, project.tracks.single.cuts.first),
      isTrue,
      reason: 'a paper whose picture stayed keeps its cut',
    );
  });

  test('taking the picture out of the pool puts its cuts back on the paper '
      'a cut prints on where none was picked — one step with the removal',
      () {
    final session = EditorSessionManager(initialProject: _project());
    addTearDown(session.dispose);
    expect(session.mediaPool.removeMediaAsset(_studio), isTrue);
    expect(_paperOf(session, 'c1'), TimesheetSheetKind.sixSeconds);
    expect(_paperOf(session, 'c2'), TimesheetSheetKind.sixSeconds);
    expect(
      session.mediaPool.mediaAssets.map((asset) => asset.path),
      [_other],
    );

    session.undo();
    expect(_paperOf(session, 'c1'), _onStudio);
    expect(_paperOf(session, 'c2'), _onStudio);
    expect(session.mediaPool.mediaAssets, hasLength(2));
  });

  group('a paper picked from this device', () {
    late Directory room;
    late String picture;

    setUp(() {
      room = Directory.systemTemp.createTempSync('anicel_paper_carry_');
      picture = '${room.path}/forms/hash-0123abcd-paper.png';
      File(picture)
        ..createSync(recursive: true)
        ..writeAsBytesSync(Uint8List.fromList(List.filled(64, 7)));
    });
    tearDown(() => deleteTempQuietly(room));

    test('comes with its picture CARRIED into the pool, in the format\'s '
        'one step — and a second paper on that picture shares the copy',
        () async {
      final session = EditorSessionManager(initialProject: _project());
      addTearDown(session.dispose);
      final info = session.timesheetInfo;
      final picked = CompanySheet(aCompanyPaper.form.withPicture(picture));
      final path = normalizedMediaPath(picture);

      await session.updateTimesheetFormat(
        info: info,
        cutId: const CutId('c3'),
        kind: picked,
      );
      final record = session.mediaPool.mediaAssets.singleWhere(
        (asset) => asset.path == path,
      );
      expect(record.kind, MediaAssetKind.image);
      expect(record.carriedAs, isNotNull, reason: 'the project holds it');
      expect(record.name, aCompanyPaper.form.name);
      expect(
        _paperOf(session, 'c3'),
        CompanySheet(aCompanyPaper.form.withPicture(path)),
      );

      session.undo();
      expect(_paperOf(session, 'c3'), TimesheetSheetKind.sixSeconds);
      expect(
        session.mediaPool.mediaAssets.where((asset) => asset.path == path),
        isEmpty,
        reason: 'one undo takes the picture with the paper',
      );

      session.redo();
      // Fitted again on the same picture: its cells a millimetre narrower.
      final narrower = CompanySheet(
        UserSheetForm.fromJson({
          ...aCompanyPaper.form.toJson(),
          'cellWidth': aCompanyPaper.form.cellsColWidthMm - 1,
          'picture': picture,
        })!,
      );
      await session.updateTimesheetFormat(
        info: info,
        cutId: const CutId('c3'),
        kind: narrower,
      );
      expect(
        session.mediaPool.mediaAssets.where((asset) => asset.path == path),
        hasLength(1),
      );
      expect(
        _paperOf(session, 'c3'),
        CompanySheet(narrower.form.withPicture(path)),
      );
    });

    test('whose picture is gone saves the rest and leaves the paper as it '
        'was', () async {
      final session = EditorSessionManager(initialProject: _project());
      addTearDown(session.dispose);
      final before = session.timesheetInfo;
      final after = before.copyWith(sheetFixedText: !before.sheetFixedText);
      File(picture).deleteSync();

      await session.updateTimesheetFormat(
        info: after,
        cutId: const CutId('c3'),
        kind: CompanySheet(aCompanyPaper.form.withPicture(picture)),
      );
      expect(session.timesheetInfo, after);
      expect(_paperOf(session, 'c3'), TimesheetSheetKind.sixSeconds);
      expect(session.mediaPool.mediaAssets, hasLength(2));
    });
  });
}
