import 'package:flutter/foundation.dart' show visibleForTesting;

import '../core/read_each_once.dart';
import '../core/run_count.dart';
import 'frame_id.dart';
import '../core/copy_with_sentinel.dart';
import 'app_frame_grid_settings.dart';
import 'cel_layers.dart';
import 'dialogue_reading.dart';
import 'inbetween_mark.dart';
import 'layer_kind.dart';
import 'se_dialogue_spacing.dart';
import 'se_line_type.dart';

export 'inbetween_mark.dart';

/// The mark a drawing without a cel number wears where the number would
/// stand — the one Preferences ▸ Display picks
/// ([AppFrameGridSettings.unnamedMark], F-489), drawn as the mark inside a
/// block is (유저 2026-09-24), on the sheet, the timeline, the flip HUD,
/// the storyboard and in a save's notice — on every row but one whose
/// picture is the layer ([drawingHeadOf]).
///
/// Read LIVE by what writes it at once ([drawingHeadNow]); a surface that
/// draws it is handed it by its host, which hears the pick, so it is drawn
/// again when the pick changes. ↩️Mark 1, the ○, with no choice (F-469);
/// mark 2, the filled ●, before that (F-149).
InbetweenMark get unnamedDrawingMark =>
    AppFrameGridSettings.settings.value.unnamedMark;

/// What a drawing's head wears where its block starts: a [word] — its cel
/// number — [ring]ed where a hand marked the drawing (I-185: mark 1 a
/// circle, mark 2 a triangle), or, with no word, a [mark] in its place.
///
/// ⛔Two fields, never one: a surface that draws no ring yet draws the
/// word as it did, where a [mark] beside a word would have drawn the mark
/// in the number's place. A head has a [mark] only with no word, and a
/// [ring] only with one.
typedef DrawingHead = ({String word, InbetweenMark? mark, InbetweenMark? ring});

/// What a drawing named [name] on a row of [kind] wears where its block
/// starts, as DATA: its cel number — ringed by [headMark], the mark a hand
/// gave the drawing ([Frame.headMark], I-185) — or, with none, no word, and
/// on the one kind whose unnamed drawing is an in-between
/// ([LayerKind.unnamedDrawingIsInbetween], animation) [headMark] or, where
/// no hand chose, [unnamedMark]; nothing at all on every other kind
/// (유저 2026-09-26: 「애니메이션 이외 레이어는 이름없으면 진짜 이름없도록
/// 통일」 — 09-25 the image layer first: 「중간나누기 마크가아니라 이름을
/// 안보이게」; I-185 「이름없으면 비우는건 지금이랑 동일」).
///
/// 🗣️I-185 (유저 2026-12-01): 「이름있는 경우에서는 마크1 수동설정일경우
/// 이름에 동그라미 침 … 참고넘버엔 삼각형」 · 「이름없음으로 변경하면 당연히
/// 수동마크 설정한 마크로 돌아가는 결과」.
///
/// 🚨ONE ANSWER for every surface that shows a drawing's head — the
/// timeline's rows, the flip window, the folded strip, the storyboard's
/// panels, the sheet — so the mark it wears is the mark of the dot inside a
/// block, drawn by the same code (유저 2026-09-24). The [kind] is required
/// so that no surface can answer for a row without asking what it is,
/// [unnamedMark] — [unnamedDrawingMark], as the surface's host heard it —
/// so that none can draw the mark without being drawn again when it is
/// picked anew, and [headMark] so that none can answer for a drawing
/// without its hand's mark.
DrawingHead drawingHeadOf(
  String? name, {
  required LayerKind kind,
  required InbetweenMark unnamedMark,
  required InbetweenMark? headMark,
}) => switch (celNumberOf(name)) {
  final celNumber? => (word: celNumber, mark: null, ring: headMark),
  null when kind.unnamedDrawingIsInbetween => (
    word: '',
    mark: headMark ?? unnamedMark,
    ring: null,
  ),
  null => (word: '', mark: null, ring: null),
};

/// The cel number a drawing named [name] prints: [name] trimmed, or null
/// when nothing is left of it.
///
/// 🚨★★ONE ANSWER TO 「DOES THIS DRAWING HAVE A NAME」 (C-save-percent,
/// 2026-09-15). The sheet and the cel export asked [Frame.celNumber], where
/// a blank name is no name; seven places on screen asked again with
/// `name.isEmpty`, so a name of spaces printed as spaces on the timeline and
/// as the mark on the sheet. A painter holds a name, not a frame — so the
/// answer is a function of the name, and the getter asks it too.
///
/// A WRITTEN name ([writtenDrawingName]) prints none: it is the drawing's
/// to link by, and nobody's to read.
String? celNumberOf(String? name) {
  if (isWrittenDrawingName(name)) {
    return null;
  }
  final trimmed = name?.trim() ?? '';
  return trimmed.isEmpty ? null : trimmed;
}

/// What a WRITTEN name starts with — a name a drawing is given by what its
/// block says, never by a hand (a direction block's,
/// `linkNameOfWriting`). No keyboard types U+001F, so no typed name is one.
const String _writtenNameMark = '\u001F';

/// The name [parts] write — linked by as a typed name is
/// (「같은 이름 = 같은 그림」), and printed nowhere ([celNumberOf]).
///
/// 🗣️유저 2026-09-12, of a direction row's drawings: 「이름을 안보이게,
/// 수정못하게」. ↩️Then they had no name, so that no two could link; since
/// I-72-direction-link they link by what they say, and the name stays out
/// of sight and out of reach.
String writtenDrawingName(Iterable<String> parts) =>
    '$_writtenNameMark${parts.join(_writtenNameMark)}';

/// Whether [name] is one [writtenDrawingName] wrote.
bool isWrittenDrawingName(String? name) =>
    name?.startsWith(_writtenNameMark) ?? false;

/// The head [drawing] wears on a row of [kind] as the mark is picked NOW:
/// [drawingHeadOf], its mark the hand's ([Frame.headMark]) or
/// [unnamedDrawingMark] — for what writes the head at once, as text
/// ([celNumberOrMark]) or as a cel number's letters. A surface that draws
/// it is handed the mark by its host. No drawing wears an unnamed one's.
DrawingHead drawingHeadNow(Frame? drawing, {required LayerKind kind}) =>
    drawingHeadOf(
      drawing?.name,
      kind: kind,
      unnamedMark: unnamedDrawingMark,
      headMark: drawing?.headMark,
    );

/// What [drawing] on a row of [kind] WRITES where its block starts, as
/// TEXT — a file name, a notice: [drawingHeadNow], its mark spelled
/// as its glyph, and a number as itself — a ring is drawn, not written. A
/// surface that draws asks [drawingHeadOf] and draws the mark. No drawing
/// writes as an unnamed one does.
String celNumberOrMark(Frame? drawing, {required LayerKind kind}) {
  final head = drawingHeadNow(drawing, kind: kind);
  return head.mark?.glyph ?? head.word;
}

/// One DRAWING in a layer's cel bank.
///
/// Memos are deliberately NOT here: a frame is the picture, and the same
/// picture may be exposed twice in a cut and shared across linked cuts, so
/// a memo hanging off it would be shared by everything that draws it. They
/// live on the exposure instead ([TimelineExposure.memo]).
///
/// Its pixels are its cel's, kept by the drawings' store under its key —
/// not here. ↩️A vector `strokes` list stood here from the first model
/// (06-02); nothing filled it once the vector canvas went (09-24), and it
/// was taken out with what still read it (12-03, card
/// a-drawing-is-three-objects-on-the-dart-heap).
class Frame {
  Frame({
    required this.id,
    required this.duration,
    this.name,
    String? seName,
    SeLineTypes seTypes = SeLineTypes.allOn,
    SeDialogueSpacing seSpacing = SeDialogueSpacing.standard,
    InbetweenMark? headMark,
    SeReading? seReading,
    CelLayers? layers,
    this.filePicture,
  }) : _rare = _rareOf(
         (
           seName: seName,
           seTypes: seTypes,
           spacing: seSpacing,
           reading: seReading,
         ),
         headMark,
         layers == null || layers.isPlain ? null : layers,
       ) {
    // 🚨Said as the drawing is made, whoever makes it — a hand, a link, a
    // paste, a file's read: every number a layer of this cel ever wore is
    // the run's to count past ([nextLayerNumber]).
    if (_rare?.layers case final held?) {
      for (final layer in held.layers) {
        countedPastWithin(id, layer.number);
      }
    }
  }

  /// The number the next layer made in this cel takes: one none of its ever
  /// wore this run ([countInRunWithin]).
  int nextLayerNumber() {
    countedPastWithin(id, CelLayer.first.number);
    return countInRunWithin(id);
  }

  final FrameId id;
  final int duration;
  final String? name;

  /// The printed cel number, or null when this drawing is an in-between
  /// division mark (中割).
  ///
  /// 🚨ONE RULE FOR THE SHEET AND THE EXPORT. A drawing without a name is
  /// not "cel N by position" — it is the mark. 유저 2026-09-09: 「프레임
  /// 이름을 그대로 셀 번호 이름으로 출력시키고, 프레임 이름 없으면 그냥
  /// 출력 안 하도록. 이름 없으면 중간나누기 마크인 거니까」. The timesheet
  /// already printed it that way (R5-④, 「never an invented number」) while
  /// the cel export invented `index + 1`, so one drawing was ○ on the sheet
  /// and `A2.png` on disk. Both ask here now; a blank name is no name.
  String? get celNumber => celNumberOf(name);

  /// SE rows only: the speaker/effect name shown in the accent box at the
  /// block start. [name] stays the dialogue there (it predates this field,
  /// so legacy SE labels keep reading as dialogue).
  String? get seName => _rare?.seName;

  /// SE rows only: the line's delivery in each cut it plays in — ON / OFF /
  /// MONO (I-20, F-386). ON when a block never chose, which is also what a
  /// drawing carries and ignores. ⛔There is no cut-less delivery to read:
  /// a surface says which cut it shows ([SeLineTypes.inCut]).
  SeLineTypes get seTypes => _rare?.seTypes ?? SeLineTypes.allOn;

  /// SE rows only: where the dialogue starts on its block and how many
  /// frames each glyph takes (F-496 ③) — what every drawing carries and
  /// ignores.
  SeDialogueSpacing get seSpacing =>
      _rare?.spacing ?? SeDialogueSpacing.standard;

  /// SE rows only: the reading a hand wrote for the dialogue, and the line
  /// it was written for (I-217-Q2) — null where none did, and the timesheet
  /// writes the dialogue's draft.
  SeReading? get seReading => _rare?.reading;

  /// The mark the drawing's HEAD wears, chosen by a hand — on every block
  /// that shows it (I-185): with a name, the name ringed — mark 1 a circle,
  /// a key drawing (원화); mark 2 a triangle, a reference (참고) — and with
  /// none, this mark in place of the one Preferences picks
  /// ([drawingHeadOf]). Null where no hand chose: the name bare, and an
  /// unnamed drawing the preference's mark.
  ///
  /// 🗣️I-185-Q1 (유저 2026-12-04 → `drawing`): 「링크되있으니까 이게 당연함.
  /// 번호는 같은데 하나는 동그라미 하나는 삼각형을 할 일이 애초에
  /// 존재하지않음」 — the drawing's, not a block's, as its name is.
  InbetweenMark? get headMark => _rare?.headMark;

  /// The layers the cel holds inside it, and how it lays what they make
  /// together — one plain layer where no hand made more
  /// ([CelLayers.plain]).
  CelLayers get layers => _rare?.layers ?? CelLayers.plain;

  /// The fields most drawings leave at their defaults, as one — the SE
  /// block's four, the head's mark and the layers inside it — held only by a
  /// drawing where one of them is not its default, so every other drawing
  /// holds nothing for them.
  ///
  /// ↩️The SE fields were three fields of every drawing (I-20, F-496): two
  /// words each on 277,135 drawings in the 1500-cut file, all but a few SE
  /// blocks' at their defaults. Folded into one (유저 2026-12-03, card
  /// a-drawing-is-three-objects-on-the-dart-heap -Q1 「B+C 한 라운드」), a
  /// drawing is 48 bytes, not 64 — and the head's mark (I-185) joined them
  /// here rather than as a field of its own, which would have made every
  /// drawing 64 again.
  ///
  /// 🚨Null exactly where all six are their defaults ([_rareOf]): a
  /// drawing whose fields went back to them equals one that never had any.
  final _DrawingRare? _rare;

  /// Whether this drawing holds fields of its own ([_rare]) — what no
  /// behaviour shows: a record of the defaults reads and equals as none
  /// does, and costs a record a drawing.
  @visibleForTesting
  bool get debugHoldsRareFields => _rare != null;

  /// REFERENCE rows only: which picture of the row's file this cel is — a
  /// still's one, a GIF's frame, a PDF's page — counted in the FILE, so the
  /// cel can be made from it again where the row's reference fx stands it
  /// (I-68 — 유저 2026-10-10 「가」: 칸마다 「파일의 몇 번째 그림」을
  /// 기록한다). Null for a cel drawn by hand, and for a movie row's held cel,
  /// whose pictures are decoded as they are shown.
  ///
  /// ⚠️It is the reference's: a row that lets go of its file (rasterized)
  /// lets go of these with it.
  final int? filePicture;

  Frame copyWith({
    FrameId? id,
    int? duration,
    Object? name = copyWithSentinel,
    Object? seName = copyWithSentinel,
    SeLineTypes? seTypes,
    SeDialogueSpacing? seSpacing,
    Object? headMark = copyWithSentinel,
    Object? seReading = copyWithSentinel,
    CelLayers? layers,
    Object? filePicture = copyWithSentinel,
  }) {
    return Frame(
      id: id ?? this.id,
      duration: duration ?? this.duration,
      name: identical(name, copyWithSentinel) ? this.name : name as String?,
      seName: identical(seName, copyWithSentinel)
          ? this.seName
          : seName as String?,
      seTypes: seTypes ?? this.seTypes,
      seSpacing: seSpacing ?? this.seSpacing,
      headMark: identical(headMark, copyWithSentinel)
          ? this.headMark
          : headMark as InbetweenMark?,
      seReading: identical(seReading, copyWithSentinel)
          ? this.seReading
          : seReading as SeReading?,
      layers: layers ?? _rare?.layers,
      filePicture: identical(filePicture, copyWithSentinel)
          ? this.filePicture
          : filePicture as int?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id.toJson(),
    'duration': duration,
    if (name != null) 'name': name,
    if (seName != null) 'seName': seName,
    // ON is the absent field — every drawing, and every block that never
    // chose, reads back as ON.
    ...seTypes.toJson(),
    ...seSpacing.toJson(),
    if (headMark case final mark?) 'headMark': mark.name,
    if (seReading case (:final kana, :final line)) ...{
      'seReading': kana,
      'seReadingOf': line,
    },
    if (filePicture != null) 'filePicture': filePicture,
    // A cel of one plain layer writes none of it, as it always did.
    if (!layers.isPlain) 'inner': layers.toJson(),
  };

  /// A name read in a read is the one string that read holds for it
  /// ([theOne] — card a-cut-holds-four-thousand-objects-on-the-dart-heap,
  /// 12-02: drawings and rows name one another alike, 115 names of their
  /// own in S5_BA).
  factory Frame.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String?;
    final seName = json['seName'] as String?;
    final reading = json['seReading'] as String?;
    return Frame(
      id: FrameId.fromJson(json['id'] as Map<String, dynamic>),
      duration: json['duration'] as int,
      name: name == null ? null : theOne(name),
      seName: seName == null ? null : theOne(seName),
      seTypes: SeLineTypes.fromJson(json),
      seSpacing: SeDialogueSpacing.fromJson(json),
      headMark: InbetweenMark.values.asNameMap()[json['headMark']],
      seReading: reading == null
          ? null
          : (kana: reading, line: json['seReadingOf'] as String? ?? ''),
      filePicture: json['filePicture'] as int?,
      layers: switch (json['inner']) {
        final Map<String, dynamic> inner => CelLayers.fromJson(inner),
        _ => null,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Frame &&
          other.id == id &&
          other.duration == duration &&
          other.name == name &&
          other._rare == _rare &&
          other.filePicture == filePicture;

  @override
  int get hashCode => Object.hash(id, duration, name, _rare, filePicture);

  @override
  String toString() =>
      'Frame(id: $id, duration: $duration, name: $name, '
      'seName: $seName, seTypes: $seTypes, seSpacing: $seSpacing'
      '${headMark == null ? '' : ', headMark: $headMark'}'
      '${layers.isPlain ? '' : ', layers: $layers'})';

  /// The fields [Frame._rare] holds: none where all six are their
  /// defaults — [layers] null for one plain layer.
  static _DrawingRare? _rareOf(
    SeEntryFields se,
    InbetweenMark? headMark,
    CelLayers? layers,
  ) =>
      se.seName == null &&
          se.seTypes == SeLineTypes.allOn &&
          se.spacing == SeDialogueSpacing.standard &&
          se.reading == null &&
          headMark == null &&
          layers == null
      ? null
      : (
          seName: se.seName,
          seTypes: se.seTypes,
          spacing: se.spacing,
          reading: se.reading,
          headMark: headMark,
          layers: layers,
        );
}

/// [Frame._rare]'s record: an SE block's own fields ([SeEntryFields]), the
/// head's mark and the layers inside it, flat — one object for a drawing that
/// holds any.
typedef _DrawingRare = ({
  String? seName,
  SeLineTypes seTypes,
  SeDialogueSpacing spacing,
  SeReading? reading,
  InbetweenMark? headMark,
  CelLayers? layers,
});
