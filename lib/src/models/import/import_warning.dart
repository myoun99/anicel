import '../frame_id.dart';
import '../layer_id.dart';

/// Something an import could not do, in words any language can say: the
/// stable [key] a string table answers, the ENGLISH wording this layer owns,
/// and the values its placeholders take.
///
/// 🚨THE CONTRACT THE MODELS' OTHER WORDS ALREADY KEEP (I-4; blend modes,
/// effect kinds and the built-in brush names since 2026-09-15): `models` and
/// `services` may not import the UI's string tables, so the English lives at
/// the call site and every other language is a lookup by key —
/// `ImportWarningWords.textFor` in `ui/text/model_vocabulary.dart`.
///
/// ⛔NOT A BARE `String` (F-124, 2026-09-16). A sentence built where it is
/// raised is built in whatever language the developer typed: the import
/// warnings were English, three of them Korean, and neither could be said in
/// the language the reader had actually set.
class ImportWarning {
  const ImportWarning(this.key, this.template, [this.values = const {}]);

  /// A picture a door could not read — [file] the name it is known by — and
  /// what kept it from being read.
  ///
  /// ↩️Built at each door till a third read pictures (H72, 2026-11-25): the
  /// TVPaint and Clip Studio doors spelled this sentence out apiece, and the
  /// PSD's expand said 「no layers to expand」 of a document it could not
  /// read at all.
  factory ImportWarning.celUnreadable(String file, String detail) =>
      ImportWarning(
        'celUnreadable',
        '{file}: the picture could not be read — {detail}',
        {'file': file, 'detail': detail},
      );

  /// A FILE the import could not read, and why (H72, 유저 2026-11-24:
  /// 「갤탭 psd임포트 경고뜨면서 안됨. 읽을수없다면서」): the provider's
  /// refusal, or how far the file arrived. ↩️It said only that it could not
  /// be read, and five roads say that — so a photo of the warning could not
  /// tell which one the Galaxy Tab took.
  factory ImportWarning.fileUnreadable(String file, String detail) =>
      ImportWarning(
        'fileUnreadable',
        '{file}: could not read the file — {detail}',
        {'file': file, 'detail': detail},
      );

  /// A drawing an export left out of its files, at [place] — the person
  /// chose so where it would not read (🗣️an-export-goes-out-without-a-cel-
  /// it-could-not-read-a-moment-Q1, 유저 12-16: 「뺀 채로 내보내는 버튼 …
  /// 내보내고나서 파일에서 빠진것 표시」).
  factory ImportWarning.celLeftOutUnread(String place) => ImportWarning(
    'celLeftOutUnread',
    '{place}: left out — the drawing did not read',
    {'place': place},
  );

  /// The frames of an export at [place] that went out without what they
  /// show, or a file at [place] that was not written — the person chose so
  /// where the graphics card refused to draw it (card a-tall-wave-warp-is-
  /// refused-by-the-engine-and-blanks-the-canvas), as [celLeftOutUnread]'s.
  factory ImportWarning.frameLeftOutRefused(String place) => ImportWarning(
    'frameLeftOutRefused',
    '{place}: left out — the graphics card could not draw it',
    {'place': place},
  );

  /// The sound shown as [name], which an export went out without — wholly,
  /// or where its file did not read: silence, which nothing else says.
  factory ImportWarning.soundLeftOutUnread(String name) => ImportWarning(
    'soundLeftOutUnread',
    '{name}: left out — the sound did not read',
    {'name': name},
  );

  /// What a table answers, without its `importWarning.` prefix.
  final String key;

  /// The English sentence, `{placeholder}`s and all — and the fallback for a
  /// language that has not tabled [key].
  final String template;

  /// What the placeholders stand for.
  final Map<String, String> values;

  /// [template] filled in: what an English reader sees.
  String get english => fill(template);

  /// [text] with this warning's values put in.
  ///
  /// ⚠️ONE PASS OVER THE KEYS, so a value that happens to contain braces —
  /// a file named `{name}.psd` — names nothing and is copied as it is.
  String fill(String text) {
    var out = text;
    for (final entry in values.entries) {
      out = out.replaceAll('{${entry.key}}', entry.value);
    }
    return out;
  }

  @override
  bool operator ==(Object other) {
    if (other is! ImportWarning ||
        other.key != key ||
        other.template != template ||
        other.values.length != values.length) {
      return false;
    }
    for (final entry in values.entries) {
      if (other.values[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(key, template, values.length);

  /// The English sentence — so a log line, a test failure and a `'$warning'`
  /// read the way the plain string they replaced did.
  @override
  String toString() => english;
}

/// [warning] about one drawing of an import — the cel [frameId] of the row
/// [layerId] — said, once the project it lands in stands, by the place the
/// timeline shows it at ([at]): its cut, its row, its cel and the frames
/// its blocks start on. Till then, and where no row of the project holds
/// it, its [namedBy] value names it as the file did.
///
/// 🗣️유저 2026-12-01 (card
/// a-tvpaint-picture-that-will-not-read-is-named-by-an-inner-key, Q1 「모은다」):
/// 「가져오기 알림 중 앱의 타임라인에 자리가 있는 셀을 부르는 것(Clip 의 굽기
/// 알림 전부 · TVPaint 의 파일 없는 인스턴스)을 이번과 같은 한 줄(컷 · 레이어
/// · 셀 · 프레임)로 말한다. 원본에만 있고 행이 없는 것(셀 안의 폴더 등)은 원본
/// 이름 그대로 둔다」. ↩️Each said its drawing as its file did — a layer's name,
/// 「A / 3」, an instance's frame — which names no cut, and one names no cel.
final class DrawingNotice {
  const DrawingNotice({
    required this.layerId,
    required this.frameId,
    required this.warning,
    this.namedBy = 'name',
  });

  final LayerId layerId;
  final FrameId frameId;
  final ImportWarning warning;

  /// Which of [warning]'s values names the drawing.
  final String namedBy;

  /// [warning] said of the drawing at [place].
  ImportWarning at(String place) => ImportWarning(
    warning.key,
    warning.template,
    {...warning.values, namedBy: place},
  );
}

/// A file a reader would not take at all, and why — the [reason] said the
/// way a warning is: the English here, every other language by its key.
///
/// ⚠️One shape for the four readers the brush library asks — the Anicel
/// brush file, Photoshop's .abr, CLIP STUDIO's .sut and TVPaint's .tvpx
/// (since 2026-11-14, card I-86) — so the library
/// says a refusal in one place. Each kept a type of its own and a message
/// built in English, and the import window read those sentences in English
/// whatever the app spoke (F-273).
abstract class ImportRefusal implements Exception {
  const ImportRefusal(this.reason);

  final ImportWarning reason;

  @override
  String toString() => '$runtimeType: $reason';
}

/// A layer of a kind this app does not carry, named — every decoder's one
/// word for it, the layer itself left out.
///
/// 🗣️유저 10-09 (보드 `tvpp-unknown-layer-kinds-come-in-unguarded-Q1`, 1번 —
/// 「미래에 어떤 모르는 레이어가 추가될지도 몰라서 … 이건 클튜나 다른 모든
/// 디코드가 똑같음」): 「이 레이어 종류는 아직 지원되지 않습니다 라고 하는게
/// 정확할듯. 다른 디코드 마찬가지 통일해서」 — then 「아직 이라하면 언젠가
/// 지원할것처럼 보이니까 그 단어는 빼자」: no language says 「yet」. ⛔A
/// decoder does not word its own: the TVPaint parser's unknown header,
/// CLIP STUDIO's text, fill, paper and unknown layers and Photoshop's
/// adjustment layers all say this.
ImportWarning unsupportedLayerKind(String name) => ImportWarning(
  'unsupportedLayerKind',
  '{name}: this kind of layer is not supported.',
  {'name': name},
);

/// A layer that came in without the effects its program drew over its own
/// pixels — Photoshop's layer effects, CLIP STUDIO's layer properties'
/// (a border, a tone, its layer colour …) — named, as every decoder says
/// it: they used to fall away without a word (F-306 for Photoshop; CLIP
/// STUDIO's, 10-17, under 유저 10-07 「없는 기능은 알리는거 ok」).
ImportWarning layerEffectsNotApplied(String name) => ImportWarning(
  'layerEffectsNotApplied',
  '{name}: layer effects not applied.',
  {'name': name},
);

/// A layer clipped to the one under it, come in unclipped — named, as
/// every decoder says it (CLIP STUDIO's, 10-17, by the same 10-07 law as
/// [layerEffectsNotApplied]).
ImportWarning clippingNotApplied(String name) => ImportWarning(
  'clippingNotApplied',
  '{name}: clipping mask not applied.',
  {'name': name},
);

/// A row shown through a track matte the file it went to cannot show it
/// through — a folder of a PSD; a row After Effects lays in another comp
/// than its matte — gone there whole, and named, as what else a file could
/// not hold is (🗣️I-117-Q2).
ImportWarning trackMatteNotApplied(String name) => ImportWarning(
  'trackMatteNotApplied',
  '{name}: track matte not applied.',
  {'name': name},
);

/// A folder that passes its rows through at less than its whole strength,
/// gone where they blend within it alone — After Effects' comps — and named,
/// as what else a file could not hold is (🗣️I-117-Q2).
ImportWarning passThroughNotApplied(String name) => ImportWarning(
  'passThroughNotApplied',
  '{name}: Pass Through not applied.',
  {'name': name},
);

/// A layer whose mask, switched on, came in unapplied — a folder's (유저
/// 10-07: 「폴더마스크는 나중에 구현할예정」), a text layer's, one this
/// import cannot read — named, as every decoder says it. A mask that is
/// baked into its layer's picture says nothing; one switched off is not
/// applied by its program either (보드 `the-clip-import-leaves-masks-and-
/// locks-unsaid`, 10-17).
ImportWarning layerMaskNotApplied(String name) => ImportWarning(
  'layerMaskNotApplied',
  '{name}: layer mask not applied.',
  {'name': name},
);

/// A blur whose Border Type After Effects has none of — Reflect, Wrap
/// Around — written as its Repeat Edge Pixels on, the nearest it has
/// (🗣️I-226-Q4 A), named by the layer that wears it: what an export left
/// out, said when it ends (🗣️I-117-Q2).
ImportWarning borderTypeAsRepeatEdgePixels(String name) => ImportWarning(
  'borderTypeAsRepeatEdgePixels',
  '{name}: Border Type Reflect and Wrap Around are not in After Effects '
      '— written as Repeat Edge Pixels.',
  {'name': name},
);

/// A directional or a radial blur reading past the paper — any Border
/// Type but Black — which After Effects' Directional and Radial Blur have
/// none of, written as reading nothing there (🗣️I-226-Q4 A), named by the
/// layer that wears it: what an export left out, said when it ends
/// (🗣️I-117-Q2).
ImportWarning borderTypeAsBlack(String name) => ImportWarning(
  'borderTypeAsBlack',
  "{name}: After Effects' Directional and Radial Blur have no Border Type "
      '— written as Black.',
  {'name': name},
);

/// A mask whose Mode or Inverted changes along the cut, which After Effects
/// keys neither of, written as what they are where the cut opens, named by
/// the layer that wears it: what an export left out, said when it ends
/// (🗣️I-117-Q2).
ImportWarning maskModeAsItOpens(String name) => ImportWarning(
  'maskModeAsItOpens',
  "{name}: After Effects cannot key a mask's Mode and Inverted — written "
      'as they are on the first frame.',
  {'name': name},
);

/// A Vignette of an ellipse, which After Effects has none to lay a colour
/// beside, written as a circle, named by the layer that wears it: what an
/// export left out, said when it ends (🗣️I-117-Q2).
ImportWarning vignetteAsCircle(String name) => ImportWarning(
  'vignetteAsCircle',
  "{name}: After Effects' Circle has one radius — the Vignette's ellipse "
      'was written as a circle.',
  {'name': name},
);

/// A Gradient Map of more colours than After Effects' Tritone holds, written
/// as its three, named by the layer that wears it: what an export left out,
/// said when it ends (🗣️I-117-Q2).
ImportWarning gradientMapAsTritone(String name) => ImportWarning(
  'gradientMapAsTritone',
  "{name}: After Effects' Tritone holds three colours — the Gradient Map "
      "was written as its two ends' and its middle's.",
  {'name': name},
);

/// A Camera Lens Blur of an edge softened, a rim of colour or a highlight's
/// colour kept, which After Effects' has none of, written without them,
/// named by the layer that wears it: what an export left out, said when it
/// ends (🗣️I-117-Q2).
ImportWarning lensBlurAsHardAndWhite(String name) => ImportWarning(
  'lensBlurAsHardAndWhite',
  "{name}: After Effects' Camera Lens Blur has no Edge Softness, Chromatic "
      'Aberration or Preserve Highlight Color — written without them.',
  {'name': name},
);

/// A direction of the cut [name] whose term is none of the TDTS's, which
/// writes a term by its number alone — S.I, a term of the user's own, a
/// note. Not written there (🗣️a-timesheet-exports-as-tdts-Q2, 유저
/// 2026-12-18), and said when the export ends (🗣️I-117-Q2).
ImportWarning tdtsHasNoSuchTerm(String name, String term) => ImportWarning(
  'tdtsHasNoSuchTerm',
  '{name}: a TDTS has no number for the instruction "{term}" — not written.',
  {'name': name, 'term': term},
);

/// One the TDTS has by its strength alone — a DF, a FOG, a Blur — with none
/// picked for it ([tdtsHasNoSuchTerm]'s kin: this one is written once it is).
ImportWarning tdtsHasTermByStrength(String name, String term) => ImportWarning(
  'tdtsHasTermByStrength',
  '{name}: a TDTS has "{term}" by its strength only — not written where '
      'none was picked.',
  {'name': name, 'term': term},
);

/// What the cut [name]'s instructions say beside their terms — a text, an
/// A → B: a TDTS holds the term's number and nothing else.
ImportWarning tdtsHasNoWritingBeside(String name) => ImportWarning(
  'tdtsHasNoWritingBeside',
  '{name}: a TDTS has no place for the text and the A → B of an '
      'instruction — not written.',
  {'name': name},
);

/// The timesheet of the cut [name] went to a file of its own: none of the
/// TDTS files picked to take it as a tab has a sheet of it (I-231).
ImportWarning tdtsHandedOverLacks(String name) => ImportWarning(
  'tdtsHandedOverLacks',
  '{name}: none of the files picked has a sheet of this cut — exported as a '
      'file of its own.',
  {'name': name},
);

/// A direction of the cut [name] whose term the Toei's program has not: it
/// shows there as the wedge of a fade with no name on it (관제 2026-12-20,
/// the program itself, v3.8.0). The XDTS holds its name all the same —
/// Clip Studio writes it out — so it is said, as what a TDTS leaves out is
/// ([tdtsHasNoSuchTerm]).
ImportWarning xdtsTermToeiLacks(String name, String term) => ImportWarning(
  'xdtsTermToeiLacks',
  '{name}: the Toei digital timesheet has no instruction "{term}" — it '
      'shows there as a fade with no name.',
  {'name': name, 'term': term},
);

/// One the Toei's program has by its strength alone, with none picked for it
/// ([xdtsTermToeiLacks]'s kin, as [tdtsHasTermByStrength] is the TDTS's).
ImportWarning xdtsTermToeiHasByStrength(String name, String term) =>
    ImportWarning(
      'xdtsTermToeiHasByStrength',
      '{name}: the Toei digital timesheet has "{term}" by its strength only '
          '— with none picked it shows there as a fade with no name.',
      {'name': name, 'term': term},
    );

/// A layer that was locked, come in unlocked — no row here carries a lock
/// — named, as every decoder says it (the same card, by the same 10-07 law
/// as [layerEffectsNotApplied]; 유저 10-09 「다른 디코드 마찬가지 통일해서」).
///
/// 🗣️F-503 (유저 2026-10-29: 「잠금상태만 바꼇다고 투명하게하자」): it says
/// the layer came in, unlocked. ↩️It said the lock had not come in, which
/// read as the picture not having come in.
ImportWarning lockNotImported(String name) => ImportWarning(
  'lockNotImported',
  '{name}: came in unlocked.',
  {'name': name},
);
