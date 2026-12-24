import '../cut_metadata.dart' show CutMetadata;
import '../inbetween_mark.dart';
import '../sheet_sources.dart' show SheetBook;

/// One cut's digital timesheet as a file holds it, an XDTS's and a TDTS's
/// alike — what `readDigitalSheets` reads of either, and the one thing a
/// cut is laid by (card a-digital-timesheet-comes-in-and-goes-out-whole).
///
/// 🗣️유저 2026-12-19: 「읽기관련은 xdts랑 tdts중점적으로 통일해서
/// 할수있게」 — so nothing past the reader knows which of the two it was.
class DigitalSheet {
  const DigitalSheet({
    required this.cut,
    this.scene = '',
    this.episode = '',
    this.tab = '',
    required this.duration,
    this.action,
    this.cell,
    this.eitherBlock,
    this.dialogs = const [],
    this.cameraworks = const [],
    this.books = const [],
    this.memo = '',
  });

  /// This sheet as the cut called [cut] has it.
  DigitalSheet ofCut(String cut) => DigitalSheet(
    cut: cut,
    scene: scene,
    episode: episode,
    tab: tab,
    duration: duration,
    action: action,
    cell: cell,
    eitherBlock: eitherBlock,
    dialogs: dialogs,
    cameraworks: cameraworks,
    books: books,
    memo: memo,
  );

  /// The cut NUMBER its header writes — a cut's name (`39A`).
  final String cut;
  final String scene;

  /// What its box of the episode and the subtitle says, whole — which a TDTS
  /// alone writes, ours the two joined (`tdtsTimeSheet`). ⛔Not the work's
  /// episode: nothing read back may write it there (F-731).
  final String episode;

  /// The name of its timetable: what its tab is called in the Toei's program,
  /// where the sheet of one cut may have several (`readDigitalSheets`).
  final String tab;

  /// How many frames the sheet runs.
  final int duration;

  /// The ACTION block's rows (원화) and the CELL block's (동화), bottom
  /// first — null for the block the file says nothing of: an XDTS holds one
  /// of the two ([XdtsSheetHalf]), and a cut laid by it keeps the other's.
  final List<DigitalSheetCelRow>? action;
  final List<DigitalSheetCelRow>? cell;

  /// The rows of a file with one block of them that does not say which of the
  /// two it is — an XDTS by another program ([XdtsSheetHalf]'s marks are our
  /// files' and the XDTS Viewer's), whose rows are found by their names in
  /// either (`layCelColumns`).
  final List<DigitalSheetCelRow>? eitherBlock;

  /// Every cel row of the sheet, whichever block it is of.
  Iterable<DigitalSheetCelRow> get celRows => [
    ...?action,
    ...?cell,
    ...?eitherBlock,
  ];

  final List<DigitalSheetDialogRow> dialogs;
  final List<DigitalSheetCameraRow> cameraworks;

  /// The ACTION block's books, which a TDTS alone writes.
  final List<SheetBook> books;

  /// What is typed on the sheet, whole — its 指示, which a TDTS alone writes
  /// ([CutMetadata.writtenMemo]).
  final String memo;

  /// Whether anything is written on it: a tab made and never filled has its
  /// columns' names alone.
  bool get isWrittenOn =>
      celRows.any((row) => row.cels.isNotEmpty) ||
      dialogs.any((row) => row.lines.isNotEmpty) ||
      cameraworks.any((row) => row.works.isNotEmpty) ||
      books.isNotEmpty ||
      memo.isNotEmpty;
}

/// A cel column by its name: the drawings held on it, in order.
typedef DigitalSheetCelRow = ({String name, List<DigitalSheetCel> cels});

/// One drawing held on a cel column from [start] for [length] frames.
///
/// [number] is null for a drawing with none: a division mark with no
/// drawing before it to belong to, which [headMark] is. With a number,
/// [headMark] is the ring around it. [marks] are the division marks inside
/// it, by their offset from [start].
///
/// 🗣️(판단 = 관제, 유저가 맡김 2026-12-20, 클튜 기준): a mark after a
/// number is that drawing's, never a nameless one of its own — as Clip
/// Studio and OpenToonz read it, and the nine samples write it.
typedef DigitalSheetCel = ({
  int start,
  int length,
  String? number,
  InbetweenMark? headMark,
  Map<int, InbetweenMark> marks,
});

/// A dialog column by its name: the lines on it, in order.
typedef DigitalSheetDialogRow = ({String name, List<DigitalSheetLine> lines});

typedef DigitalSheetLine = ({
  int start,
  int length,
  String speaker,
  String words,
});

/// A camerawork column by its name: the instructions on it, in order.
typedef DigitalSheetCameraRow = ({
  String name,
  List<DigitalSheetCamerawork> works,
});

/// One camerawork instruction: its [term] as the file says it, and what is
/// written beside it — its own [text], and the names of its two ends.
///
/// [camera] is where the camera stands on each of its frames; null where
/// the file writes no numbers on one of them.
typedef DigitalSheetCamerawork = ({
  int start,
  int length,
  String term,
  String text,
  String? endA,
  String? endB,
  List<DigitalSheetCameraValue>? camera,
});

/// The six numbers a camerawork's frame carries, in their order in the file
/// — read in both programs 2026-12-19: the camera's centre on the canvas,
/// from its top left with its margins in, right and down the greater; how
/// large its frame is, in percent (150 sees more, not less); its turn,
/// clockwise, in degrees; and the point of its frame it turns about.
typedef DigitalSheetCameraValue = ({
  double x,
  double y,
  double scale,
  double rotation,
  double pivotX,
  double pivotY,
});
