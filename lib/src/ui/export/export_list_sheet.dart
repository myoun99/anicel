import '../../models/cut_id.dart';
import '../../models/export_overrides.dart';

/// Why a file the Cels list shows is not written as things stand — what its
/// block says when it is pressed (F-289, 유저 2026-10-06: 「나갈 수 없는
/// 그림은 작동하려하면 이유 띄우자」).
///
/// ↩️Two more stood here — its row is off, and it rides its base's cels —
/// while the list showed every layer. It shows FILE rows now, and a row
/// none of whose drawings can be a file is not in it (export-four-tabs ②,
/// 유저 2026-10-09: 「결국 나가는건 파일 하나니까 파일기준 행」).
enum ExportCelRefusal {
  /// The rows of its cel that are on hold no picture for it (「그림이
  /// 존재하는 영역만 출력」).
  noPicture,

  /// No cut places it on the timeline (「애초에 타임라인에 안놓은 셀은 출력에
  /// 포함하지않음」).
  notPlaced,

  /// A row of the same name files its unnamed picture first (「순서상 첫
  /// 블록만」).
  sameName,
}

/// ONE FILE the Cels tab could write, as its list shows it — a BLOCK: a
/// cel, a page of the cut's timesheet, the cut envelope.
///
/// The list draws these and nothing else, so a cel and a document are
/// turned off, stood on and told apart by ONE law — the timesheet and the
/// envelope came into the tab as kinds of what it writes (유저 2026-10-05:
/// 「타임시트 탭을 그냥 셀 탭의 내부로 편입. 컷봉투탭도 셀 내부로 편입」).
abstract class ExportListSheet {
  const ExportListSheet();

  /// Names it among its row's blocks: its widget key, and where the list
  /// stands.
  String get idValue;

  /// The cut whose delta holds what the hand did to it.
  CutId get deltaCut;

  /// What its block reads.
  String get word;

  /// Its whole name, for where there is the room to say it.
  String get fullName;

  /// The file it is written as — empty while it is [refused].
  String get fileName;

  /// The user turned it off — by its own block ([isOffIn]) or with its row
  /// ([isRowOffIn]). Kept while it is [refused] too.
  bool get skipped;

  /// Why it is no file as things stand, or null for a PLANNED one.
  ExportCelRefusal? get refused;

  /// Whether a direction is laid over it.
  bool get directionLaid;

  /// Whether the camera's work is laid over it (CAM, I-89-Q18).
  bool get cameraLaid;

  /// Whether the cut's guides are laid over it (I-105).
  bool get guidesLaid;

  bool get planned => refused == null;

  /// Whether a file is written for it.
  bool get written => planned && !skipped;

  /// Whether its own block is off in [delta], its cut's ([deltaCut]) —
  /// whatever its row's switch says.
  bool isOffIn(ExportCelsCutDelta delta);

  /// [delta] with its block turned off, or back on.
  ExportCelsCutDelta offIn(ExportCelsCutDelta delta, {required bool off});

  /// Whether the switch of the row it stands on is off in [delta].
  bool isRowOffIn(ExportCelsCutDelta delta);

  /// [delta] with the switch of its row turned off, or back on.
  ExportCelsCutDelta rowOffIn(ExportCelsCutDelta delta, {required bool off});
}
