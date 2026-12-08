// The cuts' own timesheets — the TDTS files beside the あるふぁYOU cuts
// (`00_素材/<cut>/00_timesheet/*.tdts`) — read and laid on the cuts the
// store pictures show, so their rows, their sheet and its memo say what
// the sheet the cut was made by says.
//
// 🗣️store-screenshots-from-alphayou (유저 2026-12-01): 「타임시트대로
// 배치할수있어? 메인프로덕션 컷3 폴더내 타임시트보면 1번셀 4코마 2번셀 3코마
// 이런식이거든」 · 「시트의 액션란이랑 셀란이랑 어긋나는건 업계에선 없어.
// 액션란엔 중간점포함 번호가 쓰여지고, 셀란은 동화작업자가 쓰는데, 액션란이랑
// 타이밍은 그대로야. 거기서 번호만 존재가능하고 그런거. 번호는 물론
// 액션란이랑 달라지고」 · 「소재 없으면 그냥 액션란 비워도되고」 ·
// 「셀은 다시말하지만 A,B,C 이런식이니까」 · 「각 컷 시트 확인해서 메모란에
// 써져있는거 옮겨적어줘」. The app reads no TDTS (it writes XDTS), so the
// pictures' harness reads them; how to read a sheet is in the memory file
// timesheet-reading-industry-practice.
import 'dart:convert';
import 'dart:io';

import 'package:anicel/src/models/cut.dart';
import 'package:anicel/src/models/frame.dart';
import 'package:anicel/src/models/layer.dart';
import 'package:anicel/src/models/timeline_exposure.dart';
import 'package:anicel/src/models/timeline_repeat.dart'
    show rederiveRunBehaviors;
import 'package:anicel/src/models/timeline_run_behavior.dart';

/// What stands on a sheet's cell from [frame] on: a cel number, the
/// in-between mark (`''` — the ● the action column writes where an
/// in-between goes) or nothing (null — the empty ×).
typedef SheetEntry = ({int frame, String? cel});

/// A cut's sheet: how long it runs, the memo its director wrote, and each
/// cel's ACTION track (the key animator's numbers and marks) and CELL track
/// (the inbetweener's numbers), by the cel's letter.
typedef CutSheet = ({
  int duration,
  String memo,
  Map<String, List<SheetEntry>> action,
  Map<String, List<SheetEntry>> cells,
});

/// TDTS field ids: the ACTION block and the CELL block
/// (alphayou-mv-free-test-material — field 0 holds the 原画, 4 the 動画).
const _actionField = 0;
const _cellField = 4;

/// The sheet in the TDTS file [file] — its first time table.
CutSheet readCutSheet(File file) {
  final text = file.readAsStringSync();
  final json = jsonDecode(text.substring(text.indexOf('\n') + 1)) as Map;
  final table = ((json['timeSheets'] as List).first as Map)['timeTables'];
  final first = (table as List).first as Map;
  final names = {
    for (final header in first['timeTableHeaders'] as List)
      (header as Map)['fieldId'] as int: [
        for (final name in header['names'] as List) '$name'.toUpperCase(),
      ],
  };
  Map<String, List<SheetEntry>> tracksOf(int fieldId) => {
    for (final field in first['fields'] as List)
      if ((field as Map)['fieldId'] == fieldId)
        for (final track in field['tracks'] as List)
          names[fieldId]![(track as Map)['trackNo'] as int]: [
            for (final cell in track['frames'] as List) ?_entryOf(cell as Map),
          ],
  };
  return (
    duration: first['duration'] as int,
    memo: '${first['direction'] ?? ''}'.trimRight(),
    action: tracksOf(_actionField),
    cells: tracksOf(_cellField),
  );
}

/// [sheet]'s CELL block as the cel rows are laid by it: a cel whose ACTION
/// track writes numbers alone — no in-between mark, no primed number —
/// leaves the inbetweener nothing to number, and its CELL column writes
/// what its ACTION column does. 🗣️유저 2026-12-03 (cut 56 — its TDTS
/// numbers the CELL A 1 to 6): 「A셀 시트에 중간나누기 없이 번호로만
/// 되있으면 셀란도 똑같은게 기본이야. 중간나누기마크에 번호를 넣는게
/// 동화인거니까. 그래서 셀란도 1 2 3 1 2 3 이렇게 되도록」. A primed number
/// is another drawing, which the CELL column numbers on: 「원화에서는 1'나
/// 1a같은걸 허용해서 그렇게 두지만, 동화에서는 번호만 허용이라 그걸 번호로
/// 바꾸거든. 그래서 1 1' 1 는 1 2 1 이 되는게 맞아」 (cut 30).
///
/// Only the laying reads it: which row is the cel's and which its key's is
/// told by the CELL block the file was made by ([agreement]).
Map<String, List<SheetEntry>> cellsAsWritten(CutSheet sheet) => {
  ...sheet.cells,
  for (final MapEntry(key: cel, value: track) in sheet.action.entries)
    if (sheet.cells.containsKey(cel) && _numbersOnly(track)) cel: track,
};

bool _numbersOnly(List<SheetEntry> track) => track.every(
  (entry) => entry.cel == null || int.tryParse(entry.cel!) != null,
);

/// A TDTS cell as a [SheetEntry]; null for a line that continues the one
/// above (`SYMBOL_HYPHEN`).
SheetEntry? _entryOf(Map cell) {
  final data = (cell['data'] as List).first as Map;
  final value = '${(data['values'] as List).first}';
  final frame = cell['frame'] as int;
  return switch (value) {
    'SYMBOL_HYPHEN' => null,
    'SYMBOL_NULL_CELL' => (frame: frame, cel: null),
    _ when value.startsWith('SYMBOL_TICK') => (frame: frame, cel: ''),
    _ => (frame: frame, cel: value),
  };
}

/// [layer]'s drawings by where their blocks start.
Map<int, Frame> drawingsByStart(Layer layer) => {
  for (final MapEntry(key: start, value: block) in layer.timeline.entries)
    if (block.frameId case final id?) start: ?layer.frameById(id),
};

/// What [layer] shows from each block's start: the drawing's number, or
/// `''` for one without (an in-between's mark).
Map<int, String> labelsByStart(Layer layer) => {
  for (final MapEntry(key: start, value: frame)
      in drawingsByStart(layer).entries)
    start: frame.name?.trim() ?? '',
};

/// How many of [track]'s cells [layer] already shows as the sheet writes
/// them — the same number, or a mark, starting on the same frame.
int agreement(Layer layer, List<SheetEntry> track) {
  final labels = labelsByStart(layer);
  return track.where((e) => e.cel != null && labels[e.frame] == e.cel).length;
}

/// [layer] laid as [track] says, to [duration]: each entry's drawing held
/// to the next entry, an empty entry leaving its frames empty.
///
/// The drawing an entry names is the one of [layer] with that number; on a
/// row whose drawings carry none (a line or fill part — A_KAKI, A_F) the
/// one that stood where the cel's own row ([starts], its numbers' first
/// blocks) showed that number. A mark is the drawing that stood on the
/// mark's own frame. An entry nothing of [layer] answers holds the drawing
/// before it.
Layer layBy(
  Layer layer,
  List<SheetEntry> track,
  int duration,
  Map<String, int> starts,
) {
  final byStart = drawingsByStart(layer);
  final named = {
    for (final frame in layer.frames)
      if (frame.name?.trim() case final name? when name.isNotEmpty) name: frame,
  };
  Frame? drawingFor(SheetEntry entry) => switch (entry.cel) {
    null => null,
    '' => byStart[entry.frame],
    final cel => named[cel] ?? byStart[starts[cel]],
  };
  final laid = <int, TimelineExposure>{};
  int? held;
  for (final (i, entry) in track.indexed) {
    final end = i + 1 < track.length ? track[i + 1].frame : duration;
    if (entry.frame >= duration || end <= entry.frame) continue;
    final length = (end > duration ? duration : end) - entry.frame;
    if (entry.cel == null) {
      held = null;
      continue;
    }
    final drawing = drawingFor(entry);
    if (drawing == null) {
      if (held case final at?) {
        laid[at] = TimelineExposure.drawing(
          laid[at]!.frameId!,
          length: laid[at]!.length! + length,
        );
      }
      continue;
    }
    laid[entry.frame] = TimelineExposure.drawing(drawing.id, length: length);
    held = entry.frame;
  }
  return layer.copyWith(timeline: laid);
}

/// How many of [track]'s first entries the rest repeats — each cycle the
/// same cels for as long — at least twice; null where it does not, or
/// where an empty cell breaks it.
int? cycleOf(List<SheetEntry> track) {
  if (track.any((entry) => entry.cel == null)) return null;
  for (var count = 1; count * 2 <= track.length; count++) {
    final period = track[count].frame - track.first.frame;
    var repeats = true;
    for (var i = count; i < track.length && repeats; i++) {
      repeats =
          track[i].cel == track[i - count].cel &&
          track[i].frame - track[i - count].frame == period;
    }
    if (repeats) return count;
  }
  return null;
}

/// [laid] — a row laid by [track] ([layBy]) — as one cycle of it, its last
/// block repeating the run to [duration]: the app's own repeat, as a
/// person keys a cycle. 🗣️유저 2026-12-03 (cut 56's A, 1 2 3 again and
/// again): 「1 2 3 리피트인데 우리식대로해. 블록. 1 2 3 두고 3을 리피트로하면
/// 똑같은 결과니까」. [laid] where [track] repeats nothing.
Layer repeating(Layer laid, List<SheetEntry> track, int duration) {
  final count = cycleOf(track);
  if (count == null) return laid;
  final last = track[count - 1].frame;
  return rederiveRunBehaviors(
    laid.copyWith(
      timeline: {
        for (final MapEntry(key: start, value: block)
            in laid.timeline.entries)
          if (start <= last)
            start: start == last
                ? block.copyWith(
                    endEdge: const TimelineRunEdgeMark(
                      mode: TimelineRunEdgeMode.repeat,
                    ),
                  )
                : block,
      },
    ),
    drawnFrameCount: duration,
  );
}

/// Where [layer]'s numbers first stand — what the cel's other rows are
/// laid by.
Map<String, int> numberStarts(Layer layer) {
  final starts = <String, int>{};
  for (final MapEntry(key: start, value: label)
      in labelsByStart(layer).entries) {
    if (label.isNotEmpty) starts.putIfAbsent(label, () => start);
  }
  return starts;
}

/// [layer] ending where [cut] now ends, [duration]: its last block held to
/// it where it stopped short, every block cut off there.
Layer fitTo(Layer layer, int duration) {
  if (layer.timeline.isEmpty) return layer;
  final fitted = <int, TimelineExposure>{};
  final last = layer.timeline.lastKey()!;
  for (final MapEntry(key: start, value: block) in layer.timeline.entries) {
    if (start >= duration || block.frameId == null) continue;
    final end = start == last ? duration : start + block.length!;
    fitted[start] = TimelineExposure.drawing(
      block.frameId!,
      length: (end > duration ? duration : end) - start,
    );
  }
  return layer.copyWith(timeline: fitted);
}

/// [cut]'s memo band as its sheet's — page one's, where the director
/// writes.
Cut withSheetMemo(Cut cut, CutSheet sheet) => sheet.memo.isEmpty
    ? cut
    : cut.copyWith(metadata: cut.metadata.withPageNote(0, sheet.memo));
