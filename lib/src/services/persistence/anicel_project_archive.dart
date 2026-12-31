/// The .anicel container (P3): ONE self-contained ZIP — `project.json`
/// (timeline + metadata, with a formatVersion), `cels/<n>.bin` (baked tile
/// rasters, compressed — zstd or the deflate floor) and `media/<hash>-<name>` (the assets
/// the project carries).
///
/// Drawings AND media live INSIDE the file — user direction, no scattered
/// sidecars. WHICH media travels is [MediaAsset.carried] and nothing else:
/// the import window sets it, and every file starts carried whatever its
/// kind or size.
///
/// 🪦This paragraph used to say「decided by KIND … video stays a
/// reference」. That ceiling died 2026-08-14 — a movie the user had
/// explicitly asked the project to hold was being dropped on the way to
/// the archive, the flag saying yes while the save said no. The size
/// protection then moved to a warning in the import window — a warning and
/// never a refusal, their file and their disk — and the kind's default and
/// that warning both went 2026-09-16 (user decisions, on
/// `seedImportSettings`).
///
/// A referenced file keeps a save-directory-relative path so a Drive
/// folder opened on another machine relinks by itself, and its
/// security-scoped token rides along in `grants` so the next launch can
/// still open it.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../../core/path_names.dart';
import '../../core/screens_turn.dart';
import '../../core/signed_memo.dart';
import '../../models/brush_frame_key.dart';
import '../../models/cut.dart';
import '../../models/media_asset.dart'
    show
        MediaCarry,
        isOneStoredName,
        mediaCarryName,
        mediaNameParts,
        mintMediaCarry;
import '../../models/project.dart';
import '../media/media_fingerprints.dart';
import 'anicel_payload_codec.dart';
import 'anicel_project_carry.dart';
import 'brush_drawing_binary_codec.dart';
import 'cel_layers_as_rows.dart';
import 'cel_names_in_file.dart';
import 'media_blob_codec.dart';

/// The project file's extension, without the dot — what a picker filter
/// wants. Every filter, suffix check and suggested filename reads it from
/// here; spelled out at each site instead, a rename would have to find
/// eight of them and would silently half-work if it missed one.
const String anicelProjectExtension = 'anicel';

/// The same thing with the dot, for `endsWith` and filename building.
const String anicelProjectSuffix = '.$anicelProjectExtension';

/// What the USER calls the project at [path]: its file name with the
/// `.anicel` taken off.
///
/// 🗣️유저 2026-09-16 (F-146): 「최근 연 프로젝트에 **.anicel 필요없으니까
/// 안보이게**」. The top strip's own title already read this way, so the
/// recent list showing the extension was one name spelled two ways — this
/// is the one spelling.
String projectDisplayName(String path) {
  final file = fileNameOfPath(path);
  return file.endsWith(anicelProjectSuffix)
      ? file.substring(0, file.length - anicelProjectSuffix.length)
      : file;
}

/// v48 (2027-01-01, card a-file-that-kept-a-deleted-rows-pictures-offers-
/// them-back): nothing is written another way. The number says who wrote the
/// file: a build that hands a row's pictures on to the rows linked with it as
/// it is deleted. One before left those rows empty, the pictures in the file
/// under the deleted row's name — and nothing else in the file tells that
/// from a row emptied on purpose. The file's bones stay v41's
/// ([anicelReadableFromFormatVersion]), and a v47 file opens here unchanged.
///
/// v47 (2026-12-30, card a-cel-holds-layers-of-its-own — 유저 2026-12-29:
/// 「셀안에 별개로 레이어 두자는것도 직관적이고 마음에들어」): a cel says the
/// layers it holds (`inner`, `CelLayers.toJson`) where they are not the one
/// plain layer every cel is born with, and the file holds the same layers a
/// second time as attach rows, for an older reader to show
/// ([CelLayersAsRows]) — so the file's bones stay v41's
/// ([anicelReadableFromFormatVersion]), and each picture is in it once,
/// under the row that reader finds it in ([CelNamesInFile]). A project whose
/// cels hold one plain layer each is written as it was, and a v46 file opens
/// here unchanged.
///
/// v46 (2026-12-23, card the-cameras-percent-grows-as-its-frame-shrinks —
/// 유저: 「다른 프로 애니메이션툴에 맞게 바꾸자」): a cut's camera says how
/// large its frame is (`frameScale`, `CutCamera.toJson`) where it said how
/// large the picture came out of it (`scale`). A v45 file's is carried up as
/// it is read, every key where it stood and the way between two of them as it
/// went ([carryAnicelProjectUp]). A v45 reader passes the new word over, and
/// reads the zoom in its own word and sense, laid beside it since 2026-12-29
/// ([savedCutJson]) — so the file's bones stay v41's
/// ([anicelReadableFromFormatVersion]).
///
/// v45 (2026-12-22, I-234): a track says its burn-in (`burnIn`,
/// `TrackBurnIn`) once a person has touched it. A v44 reader passes it over
/// and plays the film with none, so the file's bones stay v41's
/// ([anicelReadableFromFormatVersion]); a track whose burn-in was never
/// touched is written as it was, and a v44 file opens here unchanged.
///
/// v44 (2026-12-22, card `a-position-splits-into-its-x-and-its-y`): a
/// transform whose position is told apart keys its X and its Y
/// (`positionX`, `positionY` — both there, keyed or not), and says the two
/// put together as `position` beside them (`TransformTrack.toJson`). A v43
/// reader passes the two over and stands the row where they do on every key
/// — straight between, where they ease apart — so the file's bones stay
/// v41's ([anicelReadableFromFormatVersion]); a transform never told apart
/// is written as it was, and a v43 file opens here unchanged.
///
/// v43 (2026-12-22, F-744 — 유저: 「글로벌아닌이상 링크되야하고」): a 겸용's
/// direction rows are linked, as every row its cut holds is. A file from
/// before holds them apart, and nothing in it says so but its format: they
/// are linked as it opens ([projectWithItsDirectionRowsLinked]). An older
/// reader reads a link group of any kind of row, so the bones stay v41's
/// ([anicelReadableFromFormatVersion]).
///
/// v42 (2026-12-17, I-226-Q5 — 유저: 「순 파랑(0000FF)이었음」): a colour
/// key's share is its effect opacity (`effectOpacity`, whole by default)
/// where it was its Amount (`amount`, none by default), and its key colour
/// is blue by default where it was black — the colour key keys as it is
/// added, as AE's Linear Color Key does. It is written as
/// `linearColorKey`, a word v41 has none for, where v41 wrote `colorKey`
/// (fx-color-key-opacity-Q1): a v41 reader keeps it as an effect it cannot
/// read, so the file's bones stay v41's ([anicelReadableFromFormatVersion]).
///
/// 🚨THE FIRST FORMAT AFTER A PUBLIC RELEASE (1.0.0 wrote v41), so v41 is
/// carried up as it is read, not dropped with the floor
/// ([carryAnicelProjectUp]): each colour key is named anew, and its Amount
/// becomes its effect opacity, value for value and key for key — both lay
/// that share of what it keys in its one pass (`CelColorKey.amount`) — an
/// Amount it does not name its none, and a key colour it does not name
/// black. Read as v42, a v41 key left at its Amount of none would key
/// whole, and one left black would key blue: the picture would change with
/// no word.
///
/// v41 (2026-12-03, card a-drawing-is-three-objects-on-the-dart-heap — 유저
/// -Q2: 「가족을 값 레코드로」): a drawing named after something else is a
/// record of what it is named after, not a string joining it — a mirror,
/// a span's cel, a box and a page of ink (`FrameId.mirror` …) — and written
/// as its spelling: `\u0001`, the family's letter, and each field after
/// `\u001f` (`FrameId.spelling`), in the document and in a cel's entry and
/// head alike. A v40 build reads one as a name no row derives, so its rows
/// would make their mirrors anew and lose their ink; the bump refuses the
/// file up front instead ([decodeAnicelProjectDocument]).
///
/// ⛔The older spellings are not read (the save law), and the floor rose
/// with them ([anicelOldestReadFormatVersion]): read as names, a row's
/// mirrors and a sheet's ink would be drawings nothing asks for, and the
/// next save would make that the truth. One that has to open is carried
/// over by hand — every drawing id spelled the older way, in the document
/// (a frame's and a link's `"value"`, an SE take's `"frame"`) and in each
/// cel's entry name and head, respelled:
/// `attach-mirror-<row>-<base>` → `\u0001m\u001f<row>\u001f<base>` (the
/// base respelled the same way first — a mirror of a mirror nests) ·
/// `<row>-span-<start>` → `\u0001s\u001f<row>\u001f<start>\u001f1`, and
/// `<row>-span-<start>-<n>` with `<n>` last · `envelope-<cut>-<box>` →
/// `\u0001e\u001f<box>` · `sheet-page-<cut>-p<page>` →
/// `\u0001p\u001f<page>` — and the file's `formatVersion` says 41. A movie
/// cel and a folder band were never written.
///
/// v40 (2026-12-03, card a-drawing-is-three-objects-on-the-dart-heap — 유저
/// -Q1: 「B+C 한 라운드 — 정수 id + Frame 다이어트」): a drawing the app
/// makes is named by a NUMBER of the run's count (`FrameId.minted`), and
/// written so — `{"value": 7}` where a drawing's id is, and `\u0001`
/// before the number where ids are joined into one name (a cel's entry and
/// its head — `FrameId.spelling`). A v39 build casts the id to a string and
/// fails the open on it, naming nothing a person could act on; the bump
/// refuses the file up front instead ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape went for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a spelled id is still one this
/// version writes — a mirror's, a span's, a page of ink's — so a v39 file
/// is a document whose drawings are all spelled, and opens as it is.
///
/// v39 (2026-11-30, H103 — 유저: 「미술 색라벨 부활」): a colour label has
/// 美術 again — `LayerProcess.art`, written `"process": "art"`, and a 用紙
/// label may be the paper of it (`"paperOf": "art"`). A v38 build knows no
/// such word: the label opens there as no label at all, its revise gone
/// with it, and the next save makes that the truth — and nothing said. The
/// bump turns that into a refusal ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): 유저 H103-Q7 「라벨은 그대로 둔다」 —
/// a row that v35 carried from 美術 to LO stays LO, and a document that
/// labels nothing 美術 is one at THIS version too, so a v38 file is such a
/// document. Carrying one over rewrites its number and nothing else.
///
/// v38 (2026-11-16, I-175 — 유저: 「레이어의 어태치 접기/펼치기버튼을
/// 위아래로 나눠서 위 펼치기 아래 펼치기 이렇게 두개 두고싶음」): a base
/// folds each side of its attach group on its own — `foldedAttaches`, the
/// sides folded, written only where there is one, on a row and on a
/// conte's head alike — and `collapsed` is a FOLDER's alone. A v37 build
/// knows no such word: it drops the sides on open, and its next save writes
/// the base back open — and nothing said. The bump turns that into a
/// refusal ([decodeAnicelProjectDocument]).
///
/// ⛔A base's `"collapsed": true` — its whole group folded, as v37 said it —
/// is not read (the save law), and the floor rose with it
/// ([anicelOldestReadFormatVersion]): read as nothing, the group would open,
/// and the next save would make that the truth. One that has to open is
/// carried over by hand: on every row that is not a folder (`"kind"` not
/// `"folder"`), and on every conte head whose row is not one,
/// `"collapsed": true` goes and `"foldedAttaches": ["below", "above"]`
/// takes its place — both sides, as the one fold folded both — and the
/// file's `formatVersion` says 38.
///
/// v37 (2026-11-14, I-169 — 유저: 「타임라인 룰러에 북마크? 메모
/// 넣는기능」 · 「마커로 명명할건데」): a ruler holds its MARKERS — a cut's
/// own ruler (`CutMetadata.rulerMarkers`) and a timeline's
/// (`ProjectTimeline.rulerMarkers`), each a list written only where there
/// is one. A v36 build knows no such word: it drops the list on open, and
/// its next save writes the cut and the timeline back with no marker —
/// and nothing said. The bump turns that into a refusal
/// ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a cut and a timeline that list none
/// hold no marker at THIS version too, so a v36 file is such a document.
/// Carrying one over rewrites its number and nothing else (the save lane's
/// ask, 2026-11-14: what carries a file over reads these paragraphs as its
/// recipe).
///
/// v36 (2026-11-14, F-589 — 유저 F-589-Q1: 「품을 때의 날짜를 적어 두고
/// 그것을 띄운다」): a carried asset records when the file its bytes came
/// from had last changed (`carriedModified`, written only where there is
/// one — [MediaCarriedAs]). A v35 build knows no such word: it drops it on
/// open, and its next save writes the carry back with no date, and nothing
/// said. The bump turns that into a refusal ([decodeAnicelProjectDocument]).
///
/// ⚠️Nothing to carry over, and the floor did not move
/// ([anicelOldestReadFormatVersion]): a carry with no date is one at THIS
/// version too, so a v35 file opens as it is and its carries show none. Its
/// `sourceStamp` is not read any more — nothing had written one since
/// 08-13 (`a34926a79`), so no file at the floor holds one.
///
/// v35 (2026-11-10, F-578 — 유저: 「색라벨의 미술이란 공정 없앨까
/// 생각중 … 공정을 나눌 필요가 없음」): a colour label has no 美術 —
/// `LayerProcess` lost `art`. An older file's `"process": "art"` names no
/// process here, and its label would open as no label at all — a 美術+作監
/// row quietly unlabelled, its revise gone with it, and the next save
/// making that the truth. The bump is what lets the floor turn such a
/// file away instead ([decodeAnicelProjectDocument]).
///
/// ⛔The older word is not read (the save law), and the floor rose with it
/// ([anicelOldestReadFormatVersion]). One that has to open is carried over
/// by hand: in every `mark` — a row's and a cut's own — `"process": "art"`
/// becomes `"process": "layout"`, its `revise` and `take` kept (유저
/// F-578: 美術 rows go to LO with the same revise), and the file's
/// `formatVersion` says 35.
///
/// And a 用紙 label names what it is the paper of (F-578 — 유저: 「용지는
/// 용지-소재가 아니라 용지-LO 이런식으로」): a stage under `paperOf`, or a
/// correction under `revise`. An older file's bare `{"process": "paper"}`
/// names neither and opens as no label, so it is carried by the same hand:
/// it gains `"paperOf": "layout"` (용지-LO — 유저: every paper row there
/// is moves to 용지-LO).
///
/// v34 (2026-11-04, I-150 ⑤ — 유저 I-150-Q3: 「다른 타임라인끼리는 단순
/// 겸용컷 작동안하게 … 타임라인 링크컷?으로 작동하게」): the link registry
/// keeps its 동기컷 (`LayerLinkRegistry.syncs`, written only where there
/// is one) — a cut kept one across timelines, its rows linked. A v33 build
/// knows no such word: it drops it on open, and its next save writes the
/// rows back linked across timelines with no sync — a 겸용 between
/// timelines, the very thing the answer says does not work — and nothing
/// said. The bump turns that into a refusal ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a registry that says none has no
/// sync at THIS version too, so a v33 file is such a document.
///
/// v33 (2026-11-03, I-150 — 유저: 「새로운 타임라인을 만들수있음」): a
/// project holds its TIMELINES (`Project.timelines` — each its tracks and
/// its trailing gap) and says which one is open (`currentTimeline`), where
/// its one set of tracks and its trailing gap stood right under it. A v32
/// build finds no `tracks` there and fails the open on the cast, naming
/// nothing a person could act on — so the bump refuses the file up front
/// instead, as a newer Anicel's ([decodeAnicelProjectDocument]).
///
/// ⛔The older shape is not read (the save law, and the save lane's word on
/// this one), and the floor rose with it ([anicelOldestReadFormatVersion]).
/// One that has to open is carried over by hand: its `tracks` and
/// `trailingFrames` go into one timeline, `timelines: [{id: {value:
/// timeline-1}, number: 1, tracks, trailingFrames}]`, beside
/// `currentTimeline: {value: timeline-1}`.
///
/// v32 (2026-11-03, I-151 — 유저: 「출력창, 셀 탭에 영상도 출력하는 기능
/// 추가」): the Cels tab writes a cut's film as one of the cut's documents,
/// so a film turned off on its list is kept in the project's export
/// overrides as a page of the document `video` (`ExportCelsCutDelta`'s
/// skipped pages). A v31 build knows no such document: it drops the word
/// on open, and its next save writes the film back on — and nothing said.
/// The bump turns that into a refusal ([decodeAnicelProjectDocument]).
///
/// v31 (2026-11-02, F-542 — 유저: 「둘 다 동일한 메모고」, 「고정텍스트를
/// 카메라 움직임처럼 전체설정이랑 현재컷 설정 두개로 나눔」): a timesheet
/// page has a memo on its right as on its left (`CutMetadata.rightPageNotes`,
/// a list written only when a page has one), and whether a paper writes its
/// fixed lines is said for the work (`TimesheetInfo.sheetFixedText`, written
/// only where it is off) and for a cut (`CutMetadata.conteFixedText` ·
/// `sheetFixedText`, written only where the cut says). A v30 build reads
/// none of the words: it opens the cut without its right memos and its
/// settings, and its next save writes it back without them — and nothing
/// said. The bump turns that into a refusal ([decodeAnicelProjectDocument]).
///
/// ⚠️A number of its own, though v30 landed the same morning: a build made
/// between the two says v30 and loses these words, and the number is the
/// only thing that tells them apart. That weighing is mine, not the user's.
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a cut that says none of them has no
/// right memo and takes the format window's setting at THIS version too, so
/// a v30 file is such a document.
///
/// v30 (2026-11-02, F-544 — 유저: 「선 밀도는 소실점별로 정하게」,
/// 「192까지 늘려도될듯」, 「가이드별로 색 바꿀수있게」, 「불투명도 막대」): a
/// vanishing point says how densely it draws (`lineDensity` on the point,
/// where it stood on the shape), up to 192; a guide says its `opacity` and
/// `color`, an eye level its `eyeLevelColor`. A v29 build refuses a point
/// of more than 48 lines with an error that names nothing a person could
/// act on, and reads none of the rest — its next save writes the guide back
/// plain. The bump turns both into a refusal
/// ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a v29 document opens, the word
/// `lineDensity` on its shape goes unread, and each of its points draws
/// twelve. One bar puts that back; a floor would refuse every v29 file for
/// it. That weighing is mine, not the user's.
///
/// v29 (2026-10-24, card `a-cooled-empty-cel-reads-drawn`): a cel's blob
/// says in its head whether its picture shows anything (cel blob v4,
/// `AnicelCelBlob.showsSomething`), so a cel kept in a file answers whether
/// its block is drawn without being decoded — and answers it as its picture
/// does, where it answered 「그려짐」 by being kept at all. A v28 build
/// stops at such a blob with 「Unsupported cel blob version」 the first time
/// it shows that cel; the bump turns that into the refusal of a newer
/// Anicel's file ([decodeAnicelProjectDocument]).
///
/// ⛔A blob that does not say (v3) is NOT read here (the save law), and with
/// it goes every file older than this one ([anicelOldestReadFormatVersion])
/// — 🗣️유저 10-06 「안열려도되」 · 10-18 (F-382-Q1) 「법 그대로 — 바닥을
/// 올린다」. What to carry when one is asked for: every `cels/*.celz` gets
/// the version byte 4 and, right after its codec byte, one byte — 1 when
/// the picture its stream decodes to holds a text, a photo or a tile with
/// any ink in it, else 0 — the rest of it as it was. Nothing else: every
/// cel of a v28 file was written since that floor (2026-10-21), so its
/// stream is already the v5 one this build reads (cel stream v5 is
/// 10-18's).
///
/// v28 (2026-10-21, anchor-walks-a-path ② — 유저 10-13 「구조는 최대한
/// AE랑 통일하려고」): a key on a path holds a handle on each side — in one
/// line through the key (`joined`: the way the handle ahead points and the
/// two reaches) or apart (`split`) — where it held one handle and its
/// mirror (`tangent`). A v27 build turns the whole file away at such a key
/// with 「Unknown key path」, a sentence that names nothing a person could
/// act on. The bump turns that into the refusal of a newer Anicel's file
/// ([decodeAnicelProjectDocument]).
///
/// ⛔A key's `tangent` is NOT read here (the save law), and with it goes
/// every file older than this one ([anicelOldestReadFormatVersion]) — 🗣️유저
/// 10-06 「안열려도되」 · 10-18 (F-382-Q1) 「법 그대로 — 바닥을 올린다」, and
/// 10-21 (anchor-walks-a-path-Q5) 「이 레인에서 같이 올린다」. What to carry
/// when one is asked for: a key's `{"tangent": {"x": x, "y": y}}` was the
/// handle ahead and the one behind its mirror, so it becomes
/// `{"joined": {"degrees": atan2(y, x) in degrees, "ahead": √(x² + y²),
/// "behind": √(x² + y²)}}`. Nothing else: v27 did not move the floor, so a
/// v26 document is a v27 one.
///
/// v27 (2026-10-20, anchor-walks-a-path ① · ④ — 유저 10-13 「구조는 최대한
/// AE랑 통일하려고」): an anchor point's keys walk a path as a position's
/// do, so a key on the anchor's lane may rove (`rove: true`, `walksAPath`).
/// A v26 build turns the whole file away at such a key — as one that roves
/// on a lane walking no path, a sentence that names nothing a person could
/// act on. The bump turns that into the refusal of a newer Anicel's file
/// ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): an anchor key that does not rove is
/// read as it was, so a v26 file is such a document.
///
/// v26 (2026-10-18, F-382 — 유저 10-17 「뷰어패널에서 파일을 마지막에
/// 봣던 상태를 기억하게하고싶음」): the page a viewer was at is the FILE's,
/// kept beside the project with the framing each viewer left it at
/// (`ProjectResume.mediaFileViews`, by the file's path), and a viewer's
/// bookmark says its file and no longer its page (`MediaViewerBookmark` —
/// its `position` is neither written nor read). A v25 build reads such a
/// bookmark as one at the first page, and its next save writes the resume
/// back without the views. The bump turns that into a refusal
/// ([decodeAnicelProjectDocument]).
///
/// ⛔A bookmark's page is NOT read here (the save law), and with it goes
/// every file older than this one ([anicelOldestReadFormatVersion]) — 🗣️유저
/// 10-18 (F-382-Q1): 「법 그대로 — 바닥을 26 으로 올린다」, over keeping
/// every older file open with its viewers at their first pages. What to
/// carry when one is asked for: in the document, each
/// `mediaViewerBookmarks` entry's `position` becomes the `page` of its
/// `path` under `resume` → `mediaFileViews` (a file two viewers held at
/// two pages keeps either — a file has one page now), and the entry loses
/// the word. Nothing else: no version from v14 to v25 moved the floor, so
/// a v13 document is a v25 one.
///
/// v25 (2026-10-18, text-letters-lean-and-underline ④⑤ — Q1 「일곱 전부」):
/// each paragraph of a text says how it is aligned and how far apart its
/// lines are (`CelTextContent.paragraphs`). A text whose paragraphs are all
/// set alike is written as it was, its `align` and `lineHeight` on the
/// text; only one set apart writes a `paragraphs` list. A v24 build reads
/// that text without them: it opens every paragraph centred — what it
/// reads where a text names no alignment — at the pitch a text has by
/// default, and the first edit bakes them so and writes the text back
/// without them — and nothing said. The bump turns that into a refusal; no
/// older shape was read for it, and the floor stays where it is: a text
/// that says no paragraphs is set alike at this version too.
///
/// v24 (2026-10-18, text-letters-lean-and-underline ⑥ — Q1 「일곱 전부」):
/// a text says how wide its letters are drawn (`CelTextContent
/// .letterWidth`, written only where it is not 1). A v23 build reads the
/// text without it: it opens the letters at their own width, and the
/// first edit bakes them so and writes the text back without it — and
/// nothing said. The bump turns that into a refusal; no older shape was
/// read for it, and the floor stays where it is: a text that says none is
/// drawn at its letters' own width at this version too.
///
/// v23 (2026-10-18, text-letters-lean-and-underline — 유저 10-17 「기울임/밑줄
/// 같은것도 어차피 넣어야할 기능이니까 넣도록」): a letter says whether it
/// leans and whether a line runs under it or through it
/// (`TextLetterStyle.italic` · `underline` · `strikethrough`, each written
/// only where it is so), and an SE row's name tag keys the three as it
/// keys bold (`SeNameTagTrack`). A v22 build reads a letter without the
/// words: it opens the text upright and bare, and the first edit of it
/// bakes the letters so and writes them back without the words — and
/// nothing said. The bump turns that into a refusal
/// ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a letter that says none of them is an
/// upright, bare one at THIS version too, so a v22 file is such a document.
///
/// v22 (2026-10-18, F-374-Q8 — 유저 「맞춘다 — 참조 그림은 벽 밖까지
/// 통째로」): a cel says WHERE A FILE'S PICTURE LIES on it, past the
/// pasteboard when the picture is larger (cel stream v5,
/// `anicelCelBinaryVersion`). A v21 build stops at such a cel with
/// 「Unsupported cel entry version」 the first time it shows it — one cel at
/// a time, deep in a session, with the rest of the project open — so the
/// bump refuses the whole file up front instead, as a newer Anicel's
/// ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a cel no file was laid on says so at
/// THIS version too, and a v4 cel stream is read as one.
///
/// v21 (2026-10-17, F-374 — 유저 「참조fx도 똑같이 fx로서 법 통일 …
/// 움직여도 키 안생긴다거나」): a reference row's reference fx holds KEYS —
/// `fx` on its reference (`MediaReference.toJson`), a transform track of
/// position, scale and turn — and where its file's pixels are laid is said
/// apart from where it was placed (`laid` beside `pose`) once the two part.
/// A v20 build reads neither: it opens the row standing still where its
/// pixels were laid, and its next save writes the reference back without
/// its keys. The bump turns that into a refusal
/// ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a reference with no keys, laid where
/// it was placed, says neither at THIS version too, so a v20 file is such a
/// document.
///
/// v20 (2026-10-16, vanishing-point-types — 유저 09-17 「소실점 몇개든
/// 추가할수있게」, Q4 「가이드마다 막대 하나」): a perspective guide holds
/// any number of vanishing points, and says how densely they draw
/// (`lineDensity` on its shape, `PerspectiveShape.toJson`). A v19 build
/// refuses a guide of four points with an error that names nothing a person
/// could act on, and reads no density — its next save writes the guide back
/// drawing twelve. The bump turns both into a refusal
/// ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a guide that says no density draws
/// twelve at THIS version too (`PerspectiveShape.toJson` leaves the word out
/// there), so a v19 file is such a document.
///
/// v19 (2026-10-15, I-97 — a sheet's photos; 유저 I-97-Q1 「사진으로
/// 남게(셀의 텍스트처럼)」): a cel's entry carries the PHOTOS laid on its
/// picture after its texts (cel stream v4, `anicelCelBinaryVersion`) — a
/// sheet's ink holds them, and any other entry writes a zero. A v18 build
/// stops at such an entry with 「Unsupported cel entry version」 the first
/// time it shows that cel, so the bump refuses the whole file up front
/// instead, as a newer Anicel's ([decodeAnicelProjectDocument]).
///
/// ⚠️It did not move the floor ([anicelOldestReadFormatVersion]): v18 files
/// open here unchanged — their cel streams say v3 and are read as v3, with
/// no photos.
///
/// v18 (2026-10-15, F-360's second half — the storyboard rail's twirls):
/// a track keeps its V row's twirl and the effect groups open inside it —
/// `lanesExpanded` and `expandedLaneGroups` on a track (`Track.toJson`),
/// as a layer row keeps its own since v16. A v17 build reads neither and
/// its next save writes the track back without them. The bump turns that
/// into a refusal ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a track that says neither is a shut
/// one at THIS version too (`Track.toJson` leaves each out until it is
/// set), so a v17 file is such a document. The S rows' twirls needed no
/// number: an S row is a layer, and kept its own since v16.
///
/// v17 (2026-10-14, F-343 — 「콘티행을 확실하게 글로벌행으로」): a track
/// keeps the STRUCTURE its cuts' contes wear — `conte` on a track
/// (`TrackConte.toJson`: the conte's head, and the rows and 공정 folders
/// riding it, in order, each with what it wears) — and each row riding a
/// conte names its row of it, `conteKey` on a layer. A v16 build reads
/// neither: it opens the contes as each cut holds them, and its next save
/// writes them back without the structure, so the rows it added to one
/// cut's conte stay that cut's. The bump turns that into a refusal
/// ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a track that says no structure has
/// it laid from its cuts' contes on the first write, seat by seat — the
/// rule every write keeps for a row that names none
/// (`trackWithItsConteLaid`) — so a v16 file is such a document.
///
/// v16 (2026-10-14, F-360 — 유저: 「어태치레이어 분명 접은채로 저장했는데
/// 다시열면 펼쳐져있음 … 제대로 기록되도록」): a row keeps its folds and
/// twirls — a base's attach group in `collapsed` beside a folder's, and
/// `lanesExpanded` and `expandedLaneGroups` on a layer (`Layer.toJson`). A
/// v15 build reads the attach fold as nothing and the twirls not at all,
/// and its next save writes the rows back without the twirls — opened as
/// the person left them here, saved there, and open again. The bump turns
/// that into a refusal ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a row that says none of them is an
/// open one at THIS version too (`Layer.toJson` leaves each out until it is
/// set), so a v15 file is such a document.
///
/// v15 (2026-10-12, I-89 ④ — a roving key, After Effects' Rove Across
/// Time; I-89 ①: 「위치에만, 처음 · 끝 키 시간 고정, 가운데 키는 시간을
/// 풀어 속도를 고르게」): a position key between others may give up its
/// time — `rove` on a key (`PropertyTrack.toJson`, written only where it
/// roves) — and the keys either side that keep theirs walk the way through
/// it at one pace. A v14 build reads a key without the word: it holds the
/// key to the frame it was placed on, so the walk around it speeds and
/// slows again, and its next save writes the key back without it. The bump
/// turns that into a refusal ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a key that does not say keeps its
/// time at THIS version too, so a v14 file was such a document.
///
/// v14 (2026-10-12, I-89 ④ — the path a position walks in space, After
/// Effects' spatial interpolation): a key says how the path bends through
/// it — `path` on a key (`PropertyTrack.toJson`): `auto`, or the handle's
/// `tangent`, written only where it bends (`KeyPath.toJson`). A v13 build
/// reads a key without the word: it walks every bent path in straight
/// lines, and its next save writes the keys back without it. The bump
/// turns that into a refusal ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a key that does not say is a straight
/// one at THIS version too, so a v13 file was such a document.
///
/// v13 (2026-10-10, I-89 — 유저 10-10 「키 양쪽. 업계 표준인 전문 툴대로
/// 하고싶어. 그게 ae고」): a key eases with two sides, After Effects'
/// incoming and outgoing temporal interpolation — `in` and `out` on a key
/// (`PropertyTrack.toJson`, each written only where it is not linear;
/// `KeyExit.toJson`), where a key carried one `interpolation` for the
/// segment leaving it. A v12 build reads neither word: it opens every eased
/// key as a straight one and every hold as a ramp, and its next save
/// writes them back so — the bump turns that into a refusal
/// ([decodeAnicelProjectDocument]).
///
/// ⛔The one `interpolation` is NOT read here (the save law), and with it
/// goes every file older than this one ([anicelOldestReadFormatVersion]).
/// What to carry when one is asked for: each key's `interpolation: hold`
/// becomes `out: hold`, and a key without the word stays without either.
///
/// v12 (2026-10-10, I-68 — the reference fx): a media reference says WHERE
/// its file's picture stands — `pose`, its centre on the canvas with a
/// scale per axis over the picture's own pixels and a turn about that
/// centre — and `size`, the picture's own size (`MediaReference.toJson`);
/// and each cel of a row that shows a still, a GIF or a PDF says which
/// picture of the file it is (`filePicture`, `Frame.toJson`). A v11 build
/// reads a reference without them and fits the file to the canvas as it is
/// each time it lays it — a movie at every decode, a still when it is
/// swapped — so a canvas grown since puts the picture in its middle, and its
/// next save writes the reference and the cels back without them. The bump
/// turns that into a refusal ([decodeAnicelProjectDocument]).
///
/// ⛔A reference without them is NOT read (the save law), and with it goes
/// every file older than this one ([anicelOldestReadFormatVersion]): where
/// such a reference's picture stands is written nowhere in it. What to
/// carry when one is asked for: each layer's `mediaReference` gets `size` —
/// its file's picture (a movie's frame, a PDF's first page at 1:1) — and
/// the `pose` its picture stands at NOW. A movie's is its pool entry's fit
/// (the entry's `fit`, `contain` when it says none) on the cut's canvas,
/// every frame having been fitted so (`fitPose`). A still's, a sequence's
/// and a PDF's is that too, unless the cut's canvas was resized after the
/// file was placed: that moved its cels by the resize's offset, so read the
/// offset off a cel — where its picture lies against the fit's rect — and
/// move the pose's centre by it. Each cel of such a row gets the picture of
/// the file it shows: a still's `0`, a GIF's frame and a PDF's page found
/// by matching the cel against the file's pictures. A cel left without one
/// keeps its row from being laid again, and that is all.
///
/// v11 (2026-10-08, F-301 — 유저 10-05 「타임시트의 메모란은 페이지별로
/// 다름 … 페이지별로 독립」): a cut's memo is one per page of its timesheet
/// (`CutMetadata.pageNotes`, a list written only when a page has one)
/// where it was one per cut (`note`). A v10 build would open a v11 file
/// without its memos and save it back with none — so the bump turns that
/// into a refusal ([decodeAnicelProjectDocument]).
///
/// ⛔The one note is NOT read here (the save law), and with it goes every
/// file older than this one ([anicelOldestReadFormatVersion]). What to
/// carry when one is asked for: each cut's `note` becomes its first page's
/// memo (`pageNotes: [note]`, left out when the note is empty) — the page
/// the envelope shows (F-301-Q1).
///
/// v10 (2026-10-08, F-252 — 유저 10-01 「잉크는 용지에 귀속됨」): a
/// timesheet's ink is the paper's, one surface per page
/// (`sheet-page-<cut>-p<n>`), and the frame-anchored plane over its column
/// grid (`sheet-strip-<cut>-b<n>`, one surface per band of frame rows) is
/// gone. A v9 build would open a v10 file and lay its next stroke on the
/// grid into the plane this build no longer reads — so the bump turns that
/// into a refusal ([decodeAnicelProjectDocument]).
///
/// ⛔The strip cels are NOT read here (the save law), and with them goes
/// every file older than this one ([anicelOldestReadFormatVersion]). What
/// to carry when one is asked for: each strip cel's writing onto the pages
/// it showed on — a band's rows lie in its page's two halves, and in two
/// pages' on the 3-second sheet — then every `sheet-strip-*` cel dropped.
///
/// v9 (2026-10-07, the text tool's vertical writing — R9-rest): a text on a
/// cel says when it is written in columns (`CelTextContent.vertical`,
/// written only where it is). A v8 build reads the text without the word:
/// it sets the letters in lines over a plate that shows them in columns,
/// its box, caret and presses all measured in lines — and the first edit
/// bakes the lines and writes the text back without the word. The bump
/// turns that into a refusal ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor: a
/// text that does not say is one in lines at THIS version too.
///
/// v8 (2026-10-07, the text tool's AA switch — R9-rest): a letter says
/// whether its edges are smoothed (`TextLetterStyle.antialias`, written
/// only where they are not). A v7 build reads a letter without the word:
/// it opens the text as a smooth one, and the first edit of it bakes its
/// pixels smooth and writes the letters back without the word — hard
/// letters gone soft, and nothing said. The bump turns that into a refusal
/// ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a letter that does not say is a
/// smooth one at THIS version too (`TextLetterStyle.toJson` leaves the
/// word out), so a v7 file was such a document.
///
/// v7 (2026-10-07, the text tool's fonts — R9-rest): a project carries the
/// font files its texts are set with — a `fonts` list in the document
/// (`Project.fonts`) and an entry apiece under `fonts/`
/// ([anicelFontEntryName]). A v6 build reads neither: it opens the project
/// without them and its next save writes the document back without the
/// list, so the fonts are the project's no longer and a machine that was
/// never brought them sets those texts in another face. The bump turns that
/// into a refusal ([decodeAnicelProjectDocument]).
///
/// ⚠️No older shape was read for it, and it did not move the floor
/// ([anicelOldestReadFormatVersion]): a document that lists no fonts is
/// what a project that carries none writes at THIS version
/// (`Project.toJson` leaves the list out), so a v6 file was such a
/// document.
///
/// v6 (2026-10-06, F-256-Q1 — a layer's Scale keys an axis apiece): a
/// transform track's `scale` lane holds `{x, y}` where it held one number
/// (`TransformTrack.toJson` — a layer's `transform`, a cut's `camera`). A
/// v5 build casts that value to a number and fails the open on the cast,
/// naming nothing a person could act on, so the bump refuses the file up
/// front instead, as a newer Anicel's ([decodeAnicelProjectDocument]).
///
/// ⛔The one number is NOT read here (🗣️유저 2026-10-06: 「옛파일 읽는코드는
/// 필요없다고 확신했어」 — the save law), and with it goes every file older
/// than this one ([anicelOldestReadFormatVersion]). One that has to open
/// is carried over by hand when it is asked for, and for this version this
/// is what to carry: each scale key's number `n` becomes `{x: n, y: n}`.
/// ↩️The round's first commit read the one number as both axes; that reader
/// went the same day, with the pin beside it.
/// ↩️So where a paragraph below says an older file 「opens here」, it did
/// until that floor.
///
/// v5 (2026-10-06, the text tool — R9-rest): a cel's entry carries the
/// TEXTS set on its picture after its tiles (cel stream v3,
/// `anicelCelBinaryVersion`). A v4 build stops at such an entry with
/// 「Unsupported cel entry version」 the first time it shows that cel — one
/// cel at a time, deep in a session, with the rest of the project open — so
/// the bump refuses the whole file up front instead, as a newer Anicel's
/// ([decodeAnicelProjectDocument]). v4 files open here unchanged: their
/// cel streams say v2 and are read as v2.
///
/// v4 (audit 09-25, card `audit-0925-carry-follow`): `carriedAs` holds a
/// carry's WHOLE name, minted when it is carried ([mintMediaCarry] —
/// `<path hash>-<random>-<file name>`). A v3 build reads it as a bare token
/// and derives a name no entry of this file wears: it opens the project
/// reading the originals in place of the carried bytes, or nothing, and
/// its next save carries none of them forward. The bump turns that into a
/// refusal ([decodeAnicelProjectDocument]). 🗣️유저 2026-09-25: 「형식버전
/// 그냥 올리면 되는거아닌가?」 — it had stayed 3 since 07-29 through every
/// format change, the 09-24 carry token among them, because no file anyone
/// keeps was at stake (08-25); a build that loses carried bytes quietly is
/// reason enough on its own. v3 files opened here until the floor rose:
/// [mediaCarryName] kept both older readings until floor 11.
///
/// v3 (R20-A1 cold-cel tiering): cels persist as PRE-COMPRESSED blobs
/// (`cels/<n>.celz`, STORE'd — the payload is already compressed). The
/// blob layout is identical to the in-RAM cold-cel form, so untouched
/// cold cels save with zero re-encode and opens keep every cel cold
/// (no pixel decode) until first access. The v1 command-drawing reader
/// is DELETED (R20-E3) and the v2 raw-cel reader retired with the format
/// bump: no production file of either version exists (user-confirmed);
/// legacy entries are simply ignored.
const int anicelFormatVersion = 48;

/// The oldest format this build reads. A file below it is turned away at
/// the door, by its number ([decodeAnicelProjectDocument]).
///
/// 🗣️유저 2026-10-06 (the save law — board `law-저장`): 「옛파일 읽는코드는
/// 필요없다고 확신했어」, then, of what an older file shows when it is
/// opened, 「아까 답변 범위 ok 옛파일 열었을때 보이는거 ok.」 — an older
/// shape is not read, and the file that holds one is refused in a sentence
/// that says which format it is, so that it can be asked to be carried
/// over.
///
/// ⛔A change that takes the reading of an older shape out raises this
/// WITH it. Left behind, the older file dies on a cast that names nothing a
/// person could act on — or, worse, opens with the value it could not say
/// filled in by a default, and the next save makes the default the truth.
///
/// 🚨UNTIL THE PUBLIC RELEASE. 🗣️유저 2026-12-09 (card
/// files-open-across-versions-from-the-public-release): 「파일 호환은
/// 프로들 하는방식대로. 공개하면 마이그레이션 해야하긴하겟지.」 — every
/// format a public release saved in keeps a sample
/// (`a_file_a_public_release_saved_opens_test.dart`), and this stays at or
/// under the oldest: from then on an older shape is carried up when it is
/// read, not dropped with the floor.
///
/// 6: a scale's one number is no longer read (v6 above).
/// 10: a timesheet's strip ink is no longer read (v10 above).
/// 11: a cut's one note is no longer read (v11 above).
/// 12: a reference that does not say where it stands is no longer read
/// (v12 above).
/// 13: a key's one interpolation is no longer read (v13 above).
/// 26: a viewer bookmark's page is no longer read (v26 above).
/// 28: a key's one handle and its mirror are no longer read (v28 above).
/// 29: a cel blob that does not say whether it shows anything is no longer
/// read (v29 above).
/// 33: a project's tracks and trailing gap right under it, in no timeline,
/// are no longer read (v33 above).
/// 35: a label of 美術 is no longer read (v35 above).
/// 38: a base's one fold is no longer read (v38 above).
/// 41: a drawing id that joins what it is named after into a string is no
/// longer read (v41 above).
const int anicelOldestReadFormatVersion = 41;

/// The oldest format whose reader reads the bones of a file this build
/// writes — what an older Anicel weighs before it opens one
/// ([decodeAnicelProjectDocument]). Written beside the format, as
/// `readableFrom`.
///
/// 🗣️유저 2026-12-09 (card files-open-across-versions-from-the-public-
/// release, ↩️관제's 01:45 correction): 「더 새 파일 만나면 안열리는거,
/// 클튜나 포토샵같은거도 그렇게하나? 그건 아닐거같은데. 열리지않나.」 — an
/// older Anicel opens a newer file too: what it knows as it is, what it
/// does not passed over, said so, and with no place to save back to, so the
/// file is never written over by a build that could not read all of it.
/// It refuses one only where it cannot read the bones.
///
/// ⛔So a format that adds what an older reader passes over — a field, an
/// entry of a name it does not list — leaves this where it is; one that an
/// older reader would MISREAD — a field read another way, a cel encoded
/// another way — raises it to the new format. A field read another way can
/// be written under a new name instead, which an older reader passes over:
/// v42's colour key.
///
/// 🗣️fx-color-key-opacity-Q1 (유저 2026-12-18): 「열되 컬러키만 경고로」 —
/// v42 renamed its colour key (v42 above) so 1.0.0 opens a file this build
/// saves, the keys passed over. ↩️42: a v41 reader read a v42 key's share
/// as its Amount and its key colour as black, so 1.0.0 turned away every
/// file this build saved, a file keying nothing among them.
const int anicelReadableFromFormatVersion = 41;

/// A project document the format numbers refuse — saved by a NEWER Anicel
/// whose bones this one cannot read, or in a format older than
/// [anicelOldestReadFormatVersion] — with the format it says it is in
/// ([saved]; 0 when it says none).
///
/// Still a [FormatException], its English for the logs and for whatever
/// catches one. ↩️It WAS only that, and the person read it as it was:
/// 「FormatException: This project is in format 9, …」, English in every
/// language. What a person reads is said where a file error becomes words
/// (`showFileError`), in the program language, by this number.
class AnicelFormatRefused extends FormatException {
  AnicelFormatRefused(this.saved)
    : super(
        saved > anicelFormatVersion
            ? 'This project was saved by a newer Anicel.'
            : 'This project is in format $saved, older than this Anicel '
                  'reads ($anicelOldestReadFormatVersion).',
      );

  final int saved;

  bool get newer => saved > anicelFormatVersion;
}

/// A parsed .anicel archive: the project (media paths NOT yet resolved — see
/// `projectWithMediaMoved`), its baked cels in COLD form (headers parsed,
/// pixels still compressed) and the saved relative-path manifest
/// ({absolute path at save time: save-dir-relative path}).
class AnicelArchiveContents {
  const AnicelArchiveContents({
    required this.project,
    required this.cels,
    required this.mediaRelativePaths,
    this.session = AnicelOpenedSessionFields.none,
  });

  final Project project;
  final List<AnicelCelBlob> cels;
  final Map<String, String> mediaRelativePaths;

  /// What the file carried beside the project, as read.
  final AnicelOpenedSessionFields session;
}

/// What a `.anicel` carries BESIDE the project, as READ — the other end of
/// [AnicelSessionFields]: the grants still raw (a bookmark only becomes
/// usable by being handed back to the OS, and the answer may carry a
/// DIFFERENT path — it follows a file that moved), the fingerprints typed,
/// and where the work stood as written.
///
/// 🚨★★ONE VALUE, NOT A FIELD PER CARRIER (session-fields-read-side,
/// 2026-09-16). The three fields rode the document, the whole-archive parse
/// and the open result each as its own trio; a fourth session field had to
/// be added to every carrier and to what built each one — five places for
/// one fact, and the whole-archive parse had already lost the resume
/// point on the way.
///
/// Every field is empty for a project written before it was kept.
class AnicelOpenedSessionFields {
  const AnicelOpenedSessionFields({
    this.grants = const [],
    this.mediaFingerprints = const MediaFingerprints.empty(),
    this.resume = const {},
  });

  /// Security-scoped tokens for the media the project references, raw and
  /// unresolved — the type that understands them reaches for a
  /// `MethodChannel`, and this file is read from inside an isolate.
  final List<Map<String, Object?>> grants;

  /// What the project knows about its media's CONTENT, for telling one
  /// `A1.png` from another when a reference has to be found again.
  final MediaFingerprints mediaFingerprints;

  /// Where the work stood when it was saved, as written — see
  /// [AnicelSessionFields.resume].
  final Map<String, Object?> resume;

  static const AnicelOpenedSessionFields none = AnicelOpenedSessionFields();

  /// The same fields with the fingerprints replaced — an open remaps them
  /// to wherever the references actually resolved.
  AnicelOpenedSessionFields withFingerprints(MediaFingerprints fingerprints) =>
      AnicelOpenedSessionFields(
        grants: grants,
        mediaFingerprints: fingerprints,
        resume: resume,
      );
}

/// Everything media lives under, so the save path can tell an asset's
/// bytes from a cel's by name alone.
const String anicelMediaEntryPrefix = 'media/';

/// Where a carried CONFORM lives — the decoded, resampled PCM of a piece
/// of the project's audio.
///
/// 🚨★★★**A SEPARATE PREFIX BECAUSE IT IS A DIFFERENT KIND OF THING.**
/// Media is the user's content and cannot be rebuilt; a conform is derived
/// and can. Sharing `media/` would have made「which of these can I drop」
/// a question nothing could answer, and dropping is the whole reason the
/// settings-change sweep exists.
const String anicelConformEntryPrefix = 'conform/';

/// Where a font file the project carries lives (R9-rest, the text tool's
/// faces).
///
/// A prefix of its own, as a conform's is, because it is another kind of
/// thing with another rule for leaving: media leaves when the pool lets go
/// of it, a conform when the audio settings move, and a font when a person
/// takes it out of the project (`Project.fonts` — 유저 2026-10-06: 「뺄때까지
/// 두는게 맞지않나 싶은데. 글꼴을 사실상 등록하는거잖아」).
const String anicelFontEntryPrefix = 'fonts/';

/// The archive entry the font file registered as [carriedAs] is stored
/// under (`ProjectFontFile.carriedAs`).
///
/// The name was minted when the font was registered, as a carry's is
/// ([anicelMediaEntryName]), so it means ONE set of bytes for good: a font
/// is written once and never edited, and an entry already in the file is
/// not written again.
String anicelFontEntryName(String carriedAs) =>
    '$anicelFontEntryPrefix$carriedAs';

/// Every prefix under which a project carries something BESIDE its cels and
/// its manifest — the kinds a save sweeps by name, and whose bulk a
/// rewrite copies for nothing ([anicelNeedsCompaction]).
///
/// ↩️Two kinds were named at each place that asked — `media/ || conform/` —
/// and fonts are the third (2026-10-06): one list, asked by
/// [anicelEntryIsCarried].
const List<String> anicelCarriedEntryPrefixes = [
  anicelMediaEntryPrefix,
  anicelConformEntryPrefix,
  anicelFontEntryPrefix,
];

/// Whether the entry called [name] is something the project carries beside
/// its cels ([anicelCarriedEntryPrefixes]).
bool anicelEntryIsCarried(String name) =>
    anicelCarriedEntryPrefixes.any(name.startsWith);

/// What fraction of the media a rewrite must copy for nothing has to be
/// reclaimed before that copying is worth doing.
///
/// A rewrite streams every asset through to the new file whether or not
/// anything about it changed, so a project carrying five hundred megabytes
/// of sound pays five hundred megabytes to reclaim whatever the cels left
/// behind. At five percent that asks for twenty-five megabytes of waste
/// before it will — and a project with NO media pays nothing, so the rule
/// leaves the old behaviour exactly where it was.
const double anicelMediaRewriteRatio = 0.05;

/// Whether an append would leave more dead bytes behind than it is worth,
/// given the file's size and what its live entries weigh.
///
/// 🔑 Media is out of the DENOMINATOR, not out of the garbage — it makes
/// none. An imported sound is written once and never shadowed, so it can
/// only dilute the ratio: five hundred megabytes of media beside ten of
/// cels turns eight megabytes of dead cel bytes into 1.6% of the file, and
/// compaction stops running at all while the cel area fills with garbage
/// indefinitely. Judging the part that actually rots keeps the threshold
/// meaning what it always meant.
///
/// 🚨**CONFORMS COUNT AS MEDIA HERE**, and the reason is the sentence
/// above rather than what they are. What the exclusion is really about is
/// bulk a rewrite has to copy FOR NOTHING, and a carried conform is the
/// bulkiest thing in an audio project — an hour of dialogue is ~428MB
/// compressed against a cel area of a few tens. Leaving it in the
/// denominator is the same bug the media exclusion was written to fix,
/// only larger.
///
/// ⚠️Unlike media, a conform CAN be shadowed: it is derived, and a rebuilt
/// one is re-streamed under the same name. That garbage is counted like
/// any other — it is only the denominator this changes — so a conform that
/// really was replaced still asks for the compaction that reclaims it.
///
/// 🚨**SO DO THE FONTS A PROJECT CARRIES**, for the same sentence: a CJK
/// font is ten to thirty megabytes written once and never shadowed, and in
/// the denominator one of them would hold compaction off until the cels
/// had rotted by half its size ([anicelCarriedEntryPrefixes]).
///
/// A named function rather than four lines inside the save isolate,
/// because it is a rule and rules need somewhere to be checked.
bool anicelNeedsCompaction({
  required int fileLength,
  required Iterable<({String name, int length})> entries,
  double garbageRatio = 0.5,
  double mediaRewriteRatio = anicelMediaRewriteRatio,
}) {
  var activeBytes = 0;
  var activeMediaBytes = 0;
  for (final entry in entries) {
    activeBytes += entry.length;
    if (anicelEntryIsCarried(entry.name)) {
      activeMediaBytes += entry.length;
    }
  }
  final garbageBytes = fileLength - activeBytes;
  // A floor as well as a ratio, and taking media out of the denominator is
  // what made it necessary. The rotting area is now just the cels and
  // `project.json`, which in a project that is mostly sound can be a few
  // kilobytes — so two superseded copies of `project.json` cross fifty
  // percent of it and ask for a rewrite that re-streams every megabyte of
  // media to reclaim four.
  //
  // Proportional to that copying rather than a flat number, deliberately:
  // a project with no media pays nothing to be rewritten, so it keeps
  // exactly the behaviour it always had, while one carrying half a
  // gigabyte has to be wasting a proportionate amount before it is worth
  // moving those bytes again.
  if (garbageBytes < activeMediaBytes * mediaRewriteRatio) {
    return false;
  }
  final rottingBytes = fileLength - activeMediaBytes;
  if (rottingBytes <= 0) {
    return false;
  }
  return garbageBytes > rottingBytes * garbageRatio;
}

/// The archive entry a piece of media is stored under.
///
/// The carry's name ([mediaCarryName]) so the same carry lands on the same
/// name every save — the entry has to be findable again after a compaction
/// has moved every byte in the file, and the only thing that survives that
/// is the name. The basename rides along behind the hash because a person
/// looking inside a `.anicel` with an unzip tool should be able to tell
/// what they are looking at.
///
/// ⚠️ Not derived from CONTENT. Two identical files imported under
/// different names are two assets to the pool, and giving them one entry
/// would make deleting either take the other's bytes with it.
///
/// 🚨[framed] appends [mediaFramedEntrySuffix]. The name is what tells a
/// reader whether the entry holds a framed blob or the file itself — see
/// [MediaBlobHeader] for why it is the name and not a byte at the front.
///
/// 🚨★★★**NAMED FROM THE CARRY, NOT THE PATH** ([MediaAsset.carriedAs]).
/// Media is written once and never edited — an entry already in the file
/// is not written again — so a name has to mean ONE set of bytes for good.
/// The path alone did not: carried again after a removal, the same path
/// found the old entry and kept its bytes (card
/// `recarry-after-remove-reads-the-old`). The name is minted with the carry
/// ([mintMediaCarry]) and goes where it goes — a relink moves the path, not
/// the name; the carry a project had before carries had names (`''`) gets
/// the name the path alone gave, which is what that project's file holds.
String anicelMediaEntryName(MediaCarry carry, {bool framed = false}) =>
    '$anicelMediaEntryPrefix${mediaCarryName(carry)}'
    '${framed ? mediaFramedEntrySuffix : ''}';

/// Both names [carry]'s entry may wear — whether it compressed is a
/// property of the bytes ([anicelConformEntryNames]'s rule).
List<String> anicelMediaEntryNames(MediaCarry carry) => [
  for (final framed in const [true, false])
    anicelMediaEntryName(carry, framed: framed),
];

/// The archive entry a piece of media's CONFORM is stored under.
///
/// Made of the same parts as a carry's name ([mediaNameParts]) under a
/// different prefix, so one asset's audio and its conform sit side by side.
/// 유저 2026-08-30 chose to carry these (`conform-in-project` =
/// always): opening the project on another machine plays immediately
/// instead of decoding every sound first. ↩️All but a sound that is its own
/// conform — a 16-bit WAV at the project's rate (유저 2026-12-03,
/// keep-every-save-light-and-every-file-small-Q4; `conformIsItsSound`).
///
/// 🚨★★★**THE SETTINGS ARE IN THE NAME, AND THAT IS WHAT MAKES THE SWEEP
/// SAFE.** A conform's contents depend on the project's sample rate and
/// audio speed, so an entry built under others is dead — and the sweep has
/// to be able to say so without reading anything.
///
/// 🪦The first shape of this left them OUT and swept by「is there a
/// conform at the current settings' cache path」. That question has two
/// meanings and they are not the same: **the cache is also empty on a
/// machine that has only just opened the project.** Open it somewhere new,
/// draw one stroke, save — and every conform the file carried would have
/// been swept as dead, on the exact journey carrying them exists to serve.
/// One condition answering two questions is the shape this repo has been
/// burned by before ([[never-invent-a-convenience-rule]]).
///
/// With the settings in the name, the two separate cleanly:
///
/// - **settings changed** → the current settings' name is nowhere, so
///   nothing is carried under it and the old name is not one this project
///   may hold. Removed.
/// - **not built here yet** → the name is the same one the archive already
///   holds, so the entry survives untouched, and the save streams nothing.
///
/// ⚠️Which also means the ONE conform per asset that this promises is a
/// property of the SWEEP, not of the name: nothing stops a file holding
/// two, and the incremental save is what takes the other away.
String anicelConformEntryName(
  String poolPath, {
  required int sampleRate,
  required int speedNumerator,
  required int speedDenominator,
  bool framed = false,
}) {
  final (:hash, :safe) = mediaNameParts(poolPath);
  // Readable rather than folded into the hash: someone looking inside a
  // `.anicel` should be able to see WHY there are two conforms of one
  // sound, and the answer is right there in the name.
  final settings = '$sampleRate-${speedNumerator}x$speedDenominator';
  return '$anicelConformEntryPrefix$hash-$settings-$safe'
      '${framed ? mediaFramedEntrySuffix : ''}';
}

/// Every name [poolPath]'s conform may legitimately wear at these settings
/// — both spellings, because whether it compressed is a property of the
/// bytes.
List<String> anicelConformEntryNames(
  String poolPath, {
  required int sampleRate,
  required int speedNumerator,
  required int speedDenominator,
}) => [
  for (final framed in const [true, false])
    anicelConformEntryName(
      poolPath,
      sampleRate: sampleRate,
      speedNumerator: speedNumerator,
      speedDenominator: speedDenominator,
      framed: framed,
    ),
];

/// The cel's STABLE archive entry name (R22-C): derived from the key
/// alone, so an incremental append of the same cel SHADOWS its previous
/// entry by name. Base64url over the NUL-joined key parts — reversible,
/// collision-free, and filename-safe regardless of what the ids contain.
///
/// 🔬Spelled in one pass — the parts' UTF-8 laid into one buffer with a NUL
/// between, read out in base64url straight into the name's characters, no
/// padding: the very characters `base64Url.encode` of the joined UTF-8
/// gives with its `=` taken off. 189,682 names — the 1500-cut file's clean
/// cels, which every save lists ([cleanRefsLeftInPlace]) — took 270 ms
/// through a joined string, its UTF-8, a padded spelling and a replace;
/// 115 ms so (flutter test, 저장 2026-12-03).
String anicelCelEntryName(BrushFrameKey key) {
  var length = _laidAsUtf8(key.projectId.value, 0);
  for (final id in [
    key.trackId.value,
    key.cutId.value,
    key.layerId.value,
    key.pictureId.spelling,
  ]) {
    length = _laidAsUtf8(id, _laidAsUtf8('\u0000', length));
  }
  return _celEntryNameSpelling(length);
}

const _celEntryFolder = 'cels/';
const _celEntryEnding = '.celz';

/// The base64url letter of each six bits — `base64Url`'s own, read off it:
/// the 48 bytes whose sixes count 0 to 63, spelled. The names have always
/// been its spelling, so the letters come from it rather than a second copy
/// of its alphabet.
final Uint8List _base64UrlLetter = Uint8List.fromList(
  base64Url.encode([
    for (var six = 0; six < 64; six += 4) ...[
      six << 2 | (six + 1) >> 4,
      ((six + 1) & 15) << 4 | (six + 2) >> 2,
      ((six + 2) & 3) << 6 | (six + 3),
    ],
  ]).codeUnits,
);

/// Each base64url letter's six bits, by its character; -1 for any other
/// character below 128.
final Int8List _sixBitsOfLetter = () {
  final bits = Int8List(128)..fillRange(0, 128, -1);
  for (var i = 0; i < _base64UrlLetter.length; i += 1) {
    bits[_base64UrlLetter[i]] = i;
  }
  return bits;
}();

/// The bytes a cel's name spells ([anicelCelEntryName],
/// [anicelCelKeyOfEntryName]) and the name's characters — kept from one
/// name to the next, grown when a longer key asks.
Uint8List _celNameBytes = Uint8List(256);
Uint8List _celNameCharacters = Uint8List(512);

/// [id]'s UTF-8 laid into [_celNameBytes] from [at]: where it ends.
int _laidAsUtf8(String id, int at) {
  final room = at + id.length * 3;
  if (room > _celNameBytes.length) {
    _celNameBytes = Uint8List(room * 2)..setRange(0, at, _celNameBytes);
  }
  for (var i = 0; i < id.length; i += 1) {
    final unit = id.codeUnitAt(i);
    if (unit >= 0x80) {
      final encoded = utf8.encode(id);
      _celNameBytes.setRange(at, at + encoded.length, encoded);
      return at + encoded.length;
    }
    _celNameBytes[at + i] = unit;
  }
  return at + id.length;
}

/// The cel entry name of the first [length] of [_celNameBytes].
String _celEntryNameSpelling(int length) {
  final room =
      _celEntryFolder.length + (length * 4 + 2) ~/ 3 + _celEntryEnding.length;
  if (room > _celNameCharacters.length) {
    _celNameCharacters = Uint8List(room * 2);
  }
  final out = _celNameCharacters;
  final bytes = _celNameBytes;
  out.setRange(0, _celEntryFolder.length, _celEntryFolder.codeUnits);
  var at = _celEntryFolder.length;
  var i = 0;
  for (; i + 3 <= length; i += 3) {
    final word = bytes[i] << 16 | bytes[i + 1] << 8 | bytes[i + 2];
    out[at] = _base64UrlLetter[word >> 18];
    out[at + 1] = _base64UrlLetter[word >> 12 & 63];
    out[at + 2] = _base64UrlLetter[word >> 6 & 63];
    out[at + 3] = _base64UrlLetter[word & 63];
    at += 4;
  }
  final left = length - i;
  if (left > 0) {
    final word = bytes[i] << 16 | (left == 2 ? bytes[i + 1] << 8 : 0);
    out[at] = _base64UrlLetter[word >> 18];
    out[at + 1] = _base64UrlLetter[word >> 12 & 63];
    at += 2;
    if (left == 2) {
      out[at] = _base64UrlLetter[word >> 6 & 63];
      at += 1;
    }
  }
  out.setRange(at, at + _celEntryEnding.length, _celEntryEnding.codeUnits);
  return String.fromCharCodes(out, 0, at + _celEntryEnding.length);
}

/// Whether [name] names a cel's entry ([anicelCelEntryName]).
bool isAnicelCelEntryName(String name) => name.endsWith(_celEntryEnding);

/// The key [name] was made of ([anicelCelEntryName]), read back — what an
/// open takes a cel's key from when its directory record tells the rest:
/// a record tells it only of a cel named by its own head's key
/// ([anicelEntrySummaryOf]).
///
/// 🔬Read in one pass, as it is spelled ([anicelCelEntryName]): an open
/// reads every cel's name — 189,682 at 1500 cuts, 280 ms through a padded
/// string, its bytes, their UTF-8 and a split, and the key made of them;
/// 190 ms so (flutter test, 저장 2026-12-03).
BrushFrameKey anicelCelKeyOfEntryName(String name) {
  final ids = _idsBetweenNuls(_celEntryNameBytes(name));
  if (ids.length != 5) {
    throw FormatException('Not a cel entry name: $name');
  }
  final next = ids.iterator;
  return anicelCelKeyOf(() => (next..moveNext()).current);
}

/// The bytes [name]'s base64url spells, laid into [_celNameBytes]: how
/// many. Throws a [FormatException] where it spells none.
int _celEntryNameBytes(String name) {
  const start = _celEntryFolder.length;
  final end = name.length - _celEntryEnding.length;
  if (end < start || (end - start) % 4 == 1) {
    throw FormatException('Not a cel entry name: $name');
  }
  final room = (end - start) * 3 ~/ 4;
  if (room > _celNameBytes.length) {
    _celNameBytes = Uint8List(room * 2);
  }
  int bits(int at, int shift) {
    final unit = name.codeUnitAt(at);
    final six = unit < 128 ? _sixBitsOfLetter[unit] : -1;
    if (six < 0) {
      throw FormatException('Not a cel entry name: $name');
    }
    return six << shift;
  }

  final bytes = _celNameBytes;
  var length = 0;
  var at = start;
  for (; at + 4 <= end; at += 4) {
    final word =
        bits(at, 18) | bits(at + 1, 12) | bits(at + 2, 6) | bits(at + 3, 0);
    bytes[length++] = word >> 16;
    bytes[length++] = word >> 8 & 255;
    bytes[length++] = word & 255;
  }
  final left = end - at;
  if (left > 0) {
    final word =
        bits(at, 18) | bits(at + 1, 12) | (left == 3 ? bits(at + 2, 6) : 0);
    bytes[length++] = word >> 16;
    if (left == 3) {
      bytes[length++] = word >> 8 & 255;
    }
  }
  return length;
}

/// The first [length] of [_celNameBytes] as UTF-8, split at each NUL — no
/// NUL is ever inside a character's UTF-8, so splitting the bytes is
/// splitting the text.
List<String> _idsBetweenNuls(int length) {
  final bytes = _celNameBytes;
  final ids = <String>[];
  var from = 0;
  var ascii = true;
  for (var at = 0; at <= length; at += 1) {
    if (at == length || bytes[at] == 0) {
      ids.add(
        ascii
            ? String.fromCharCodes(bytes, from, at)
            : utf8.decode(Uint8List.sublistView(bytes, from, at)),
      );
      from = at + 1;
      ascii = true;
    } else if (bytes[at] >= 0x80) {
      ascii = false;
    }
  }
  return ids;
}

/// What the directory record of the entry [name] tells of its [bytes]
/// (`AnicelZipEntry.summary`): a cel's [AnicelCelBlob.summary] — only where
/// [name] is the one its head's key makes, so the key an open reads off
/// the name is the head's ([anicelCelKeyOfEntryName]) — and nothing of any
/// other entry.
///
/// ⚠️Bytes that do not read as a cel's head are written as handed and told
/// nothing: the ZIP layer carries whatever it is given (its own tests hand
/// it a few bytes under a cel's name), and the reader of such an entry
/// reads it, as every reader did before any record told.
Uint8List? anicelEntrySummaryOf(String name, Uint8List bytes) {
  if (!isAnicelCelEntryName(name)) {
    return null;
  }
  final AnicelCelBlob blob;
  try {
    blob = AnicelCelBlob(bytes);
  } on FormatException {
    return null;
  }
  return anicelCelEntryName(blob.key) == name ? blob.summary : null;
}

/// The `project.json` payload bytes — shared verbatim by the full-archive
/// builder and the incremental appender so both save paths write the
/// identical entry. [saveDirectory] (the folder the file stands in, as
/// [folderOfPath] answers it) keys the relative-path manifest: media living
/// under it is recorded relative, everything else stays absolute-only.
/// [grants] are the security-scoped tokens the project needs to reopen the
/// media it REFERENCES — top level, beside `mediaPaths`, because they are
/// bookkeeping about the machine rather than anything about the film.
///
/// ⛔ Deliberately not on [Project]. Apple re-issues a bookmark on every
/// resolve, so a grant that lived in the model would mark the project
/// dirty every time it was opened — an edit the user never made, and a
/// "save your changes?" they cannot explain.
///
/// 🔑 Taken as plain JSON rather than as the picker's grant type. This
/// runs inside the save isolate, and the type lives in a file that reaches
/// for `file_selector` and a `MethodChannel` — neither of which works
/// there. Deciding WHICH grants are worth keeping needs to know what the
/// project references, which is the session's business anyway; the format
/// The entry the project manifest lives in.
///
/// 🚨★★★**Two names, and the reader prefers the compressed one.** The
/// JSON compresses ~14× (measured: 53,910 → 3,899 on a small project with
/// deflate, before zstd; the file service notes it「can be megabytes」on a
/// large one), but the archive STOREs every entry on purpose — the
/// incremental appender needs `bytes == the payload` to hand out file
/// refs. So the compression goes INSIDE our format, exactly the way a
/// `.celz` carries its own.
///
/// ⛔The suffix is not decoration: a person opening a `.anicel` with an
/// unzip tool should be able to tell what they are looking at, and
/// `project.json` holding compressed bytes would lie to them.
const String anicelProjectEntryName = 'project.json';
const String anicelProjectEntryNameCompressed = 'project.json.z';

/// What a session hands a `.anicel` to carry BESIDE the project, already
/// reduced to plain JSON: the types that understand these fields cannot
/// cross into the isolate that writes the file (a grant reaches for a
/// `MethodChannel`).
///
/// 🚨★★ONE VALUE, NOT A PARAMETER PER FIELD (F-123, 2026-09-15). The grants
/// and the fingerprints rode seven signatures side by side, from the
/// session's save call down to this writer; where the work stood would have
/// been the third field down that road, and every road would have had to
/// learn it again.
///
/// ⛔None of these is part of [Project], and for one reason each time: none
/// of them is an edit. A bookmark the OS re-issues, a checksum read on
/// import — kept in the model, they would mark the film dirty for
/// something the person never did.
class AnicelSessionFields {
  const AnicelSessionFields({
    this.grants = const [],
    this.mediaCrcs = const {},
    this.resume = const {},
  });

  /// Security-scoped tokens for the media the project references.
  final List<Map<String, Object?>> grants;

  /// Pool path → CRC-32 hex, for the media somebody has read the bytes of
  /// — see [MediaFingerprints].
  final Map<String, Object?> mediaCrcs;

  /// Where the work stood when it was saved — the cut, the row, the frame
  /// and what the tools were holding — as the session wrote it (F-123).
  final Map<String, Object?> resume;

  static const AnicelSessionFields none = AnicelSessionFields();
}

/// The entry a save should WRITE: the compressed one, always — through
/// [AnicelProjectPieces.entry], which a save calls on the pieces it carried.
///
/// An old file keeps an uncompressed `project.json`, and the reader takes
/// that too — so such a file is refused by its format number, not as 「not
/// an Anicel project」. It prefers the compressed name, so an incremental
/// append can shadow the old entry without a compaction.
({String name, Uint8List bytes}) buildAnicelProjectEntry({
  required Project project,
  String? saveDirectory,
  Map<String, String> mediaEntryNames = const {},
  AnicelSessionFields sessionFields = AnicelSessionFields.none,
}) => AnicelProjectPieces.of(project).entry(
  saveDirectory: saveDirectory,
  mediaEntryNames: mediaEntryNames,
  sessionFields: sessionFields,
);

/// The manifest bytes an entry holds — decompressed when the entry is the
/// compressed one, handed back as-is when it is an old `project.json`.
///
/// 🚨ONE function, because every reader asks the same question and the
/// NAME is the only thing that answers it. A reader that forgot would put
/// compressed bytes into `jsonDecode` and report a corrupt project — which
/// is exactly what happened to the ownership check on the save path, and
/// it turned every save into a full rewrite without failing anything.
Uint8List decodeAnicelProjectEntryBytes(String name, Uint8List bytes) {
  if (name != anicelProjectEntryNameCompressed) {
    return bytes;
  }
  // ⛔`bytes.first` on an empty entry is `StateError: No element`, and
  // `_showFileError` puts whatever is thrown on the screen verbatim. A
  // truncated archive is a thing that happens; answering it with a Dart
  // collection error tells the person nothing about their file.
  if (bytes.isEmpty) {
    throw const FormatException(
      'this project has an empty manifest — the file is truncated',
    );
  }
  return decompressAnicelPayload(bytes.first, Uint8List.sublistView(bytes, 1));
}

/// The manifest's JSON, as UTF-8 — what [buildAnicelProjectEntry]
/// compresses. [AnicelProjectPieces.jsonBytes] has how it is made.
Uint8List buildAnicelProjectJsonBytes({
  required Project project,
  String? saveDirectory,
  Map<String, String> mediaEntryNames = const {},
  AnicelSessionFields sessionFields = AnicelSessionFields.none,
}) => AnicelProjectPieces.of(project).jsonBytes(
  saveDirectory: saveDirectory,
  mediaEntryNames: mediaEntryNames,
  sessionFields: sessionFields,
);

/// The JSON each cut makes, kept on the cut — on THIS isolate, each has its
/// own — under the format it was made for.
///
/// ⚠️Kept on the cut OBJECT ([SignedMemo] keeps by identity): a cut is an
/// immutable model, so the same object always writes the same JSON, and a
/// cut that changed is a new object — an equal cut rebuilt is made again.
/// The signature is the format, so a build that writes another one makes
/// its own.
final SignedMemo<int, Uint8List> _cutJson = SignedMemo('anicel cut json');

/// [cut]'s JSON, as UTF-8 — kept on this isolate ([_cutJson]), made now
/// where it is not.
Uint8List _cutJsonOf(Cut cut) => _cutJson.resolve(
  cut,
  anicelFormatVersion,
  () => _jsonBytesOf(cutJsonWithRowsOfCelLayers(cut)),
);

/// [value] as `jsonEncode` writes it, as UTF-8 — written as bytes from the
/// start, with no string between: the very bytes of
/// `utf8.encode(jsonEncode(value))`.
///
/// 🔬1500 cuts (76.8 MB of JSON, F-534, 12-01): 0.78–0.89 s through the
/// string, 0.50–0.55 s straight — the first save after an open makes them
/// all (-Q2), on the screen's isolate.
Uint8List _jsonBytesOf(Object? value) =>
    _jsonAsUtf8.convert(value) as Uint8List;

final _jsonAsUtf8 = JsonUtf8Encoder();

/// The project as its manifest is written, in the pieces a save carries
/// across to the isolate that writes it: the project with no cuts in its
/// tracks, each cut as the JSON this isolate already made of it — or, the
/// first time, as the cut itself — and the media it names.
///
/// 🔬F-534 (card a-save-of-the-1500-cut-file-holds-the-hand-nine-seconds,
/// 11-30, measured read-only on the file): the manifest is 76.9 MB of JSON
/// and 99.97% of it is cuts. Every save carried the whole [Project] into
/// its isolate, and that copy is made on the isolate that SENDS it — 1.2 to
/// 1.8 s of the 3.1 s the screen stood still before the save's window drew
/// (1,157 ms of 1,441 ms on a 2 ms timer) — and the isolate then wrote all
/// 76.9 MB again (1.4 to 2.2 s). Now what crosses is only what changed
/// since the JSON was made: a cut drawn on is a new cut, so it is made;
/// every other cut is bytes already made, copied across as bytes.
///
/// 🚨A save makes its cuts HERE before they cross ([madeHere]), kept on the
/// cuts this side holds: made in the save's isolate they would die with
/// it, and every save would be a first one. ↩️Till 2026-11-30 the save's
/// isolate made them and handed them back to be kept — and the cuts it
/// made crossed to it as cuts, the copy that stood the screen still on the
/// first save after an open (1.9 s at 1500 cuts, F-534).
final class AnicelProjectPieces {
  AnicelProjectPieces._({
    required Project shell,
    required List<List<List<Object>?>> cuts,
    required Set<String> mediaPaths,
  }) : _shell = shell,
       _cuts = cuts,
       _mediaPaths = mediaPaths;

  /// [project] in its pieces: each cut whose JSON this isolate keeps, as
  /// that JSON.
  factory AnicelProjectPieces.of(Project project) {
    Object pieceOf(Cut cut) =>
        _cutJson.keptUnder(cut, anicelFormatVersion) ?? cut;

    final told = CelLayersAsRows.of(project).toldIn(project);
    return AnicelProjectPieces._(
      shell: told.copyWith(
        timelines: [
          for (final timeline in told.timelines)
            timeline.copyWith(
              tracks: [
                for (final track in timeline.tracks)
                  track.copyWith(cuts: const []),
              ],
            ),
        ],
      ),
      cuts: [
        for (final timeline in project.timelines)
          [
            for (final track in timeline.tracks)
              if (track.unread == null)
                [for (final cut in track.cuts) pieceOf(cut)]
              else
                null,
          ],
      ],
      // Asked of the whole project: a cut's rows name media too.
      mediaPaths: projectMediaPaths(project),
    );
  }

  /// The project with every track's cuts taken out — what the manifest
  /// holds beside the cuts.
  final Project _shell;

  /// Timeline by timeline, track by track, each cut: its JSON as made
  /// ([Uint8List]) or the [Cut] still to make. Null for a track of a kind
  /// this build has no word for (`Track.unread`): its cuts are in what its
  /// file wrote, which its shell's JSON holds as it came — ↩️they were laid
  /// over with the none this build read, and a save lost them (저장
  /// 2026-12-11).
  final List<List<List<Object>?>> _cuts;

  /// The cuts [_cuts] holds still to make, in the order they stand there —
  /// what would cross as cuts.
  List<Cut> get _toMake => [
    for (final tracks in _cuts)
      for (final cuts in tracks)
        for (final piece in cuts ?? const <Object>[])
          if (piece is Cut) piece,
  ];

  final Set<String> _mediaPaths;

  /// How many cuts these pieces still have to make — none, for a project
  /// whose every cut this isolate has made before.
  @visibleForTesting
  int get cutsToMake => _toMake.length;

  /// The manifest entry: [jsonBytes], compressed.
  ///
  /// The bytes are a codec byte followed by the payload — the same shape a
  /// cel blob's tail has, through the same [compressAnicelPayload], so zstd
  /// and the deflate floor are chosen in ONE place for both.
  ({String name, Uint8List bytes}) entry({
    String? saveDirectory,
    Map<String, String> mediaEntryNames = const {},
    AnicelSessionFields sessionFields = AnicelSessionFields.none,
  }) {
    final compressed = compressAnicelPayload(
      jsonBytes(
        saveDirectory: saveDirectory,
        mediaEntryNames: mediaEntryNames,
        sessionFields: sessionFields,
      ),
    );
    return (
      name: anicelProjectEntryNameCompressed,
      bytes: Uint8List(1 + compressed.bytes.length)
        ..[0] = compressed.codec
        ..setRange(1, 1 + compressed.bytes.length, compressed.bytes),
    );
  }

  /// The manifest's JSON as UTF-8, each cut still to make made here and
  /// kept on this isolate.
  ///
  /// 🚨THE SAME BYTES the whole project made in one `jsonEncode`: the cuts'
  /// own and everything around them are each `jsonEncode`d and laid side by
  /// side as that one call lays them — opening only the containers the
  /// cuts stand in; every other value is one call of its own.
  Uint8List jsonBytes({
    String? saveDirectory,

    /// The entry each medium inside the archive is stored under — the
    /// names the archive HOLDS, handed in.
    ///
    /// 🚨Not derived here. A framed entry's name carries its suffix, and
    /// this used to derive every name from the path alone: from framing's
    /// arrival (2026-08-31) to 2026-09-24 the manifest named the unframed
    /// entry while the archive held the framed one, so a reopened project
    /// looked for media the file did not have — and refused to save once
    /// the original was gone.
    Map<String, String> mediaEntryNames = const {},

    /// What the session keeps beside the project — kept out of `project`
    /// on purpose, see [AnicelSessionFields].
    AnicelSessionFields sessionFields = AnicelSessionFields.none,
  }) {
    final mediaRelativePaths = <String, String>{};
    final mediaEntries = <String, String>{};
    for (final path in _mediaPaths) {
      // Two ways for the project to find its media again, and which one
      // applies is a property of the asset, not of the project: what lives
      // INSIDE travels with the file and can never be lost or moved, while
      // what stays outside is a path that may or may not still resolve.
      // Inside wins where both could describe the same asset — the copy
      // the project carries is the one it is sure of.
      final inside = mediaEntryNames[path];
      if (inside != null) {
        mediaEntries[path] = inside;
        continue;
      }
      if (saveDirectory != null) {
        final relative = _relativeTo(path, saveDirectory);
        if (relative != null) {
          mediaRelativePaths[path] = relative;
        }
      }
    }
    final project = _shell.toJson();
    final envelope = <String, Object?>{
      'formatVersion': anicelFormatVersion,
      'readableFrom': anicelReadableFromFormatVersion,
      'project': project,
      if (mediaRelativePaths.isNotEmpty) 'mediaPaths': mediaRelativePaths,
      if (mediaEntries.isNotEmpty) 'mediaEntries': mediaEntries,
      if (sessionFields.grants.isNotEmpty) 'grants': sessionFields.grants,
      if (sessionFields.mediaCrcs.isNotEmpty)
        'mediaCrcs': sessionFields.mediaCrcs,
      if (sessionFields.resume.isNotEmpty) 'resume': sessionFields.resume,
    };
    final out = BytesBuilder(copy: false);
    _writeJsonOpening(out, envelope, _layCutsInto(project)..add(envelope));
    return out.takeBytes();
  }

  /// [project] — [_shell]'s JSON — with each track's cuts laid in as the
  /// JSON made of them, each cut still to make made now. Answers the maps
  /// and lists opened on the way to them.
  Set<Object> _layCutsInto(Map<String, Object?> project) {
    final opened = Set<Object>.identity()..add(project);
    final timelines = project['timelines']! as List<Object?>;
    opened.add(timelines);
    for (final (t, timeline) in timelines.indexed) {
      final timelineJson = timeline! as Map<String, Object?>;
      final tracks = timelineJson['tracks']! as List<Object?>;
      opened.addAll([timelineJson, tracks]);
      for (final (k, track) in tracks.indexed) {
        final trackJson = track! as Map<String, Object?>;
        opened.add(trackJson);
        final pieces = _cuts[t][k];
        if (pieces == null) {
          continue;
        }
        trackJson['cuts'] = _MadeCuts([
          for (final piece in pieces)
            switch (piece) {
              final Uint8List made => made,
              final Cut cut => _cutJsonOf(cut),
              _ => throw StateError('a cut piece is bytes or a cut'),
            },
        ]);
      }
    }
    return opened;
  }

  /// These pieces with each cut still to make made on THIS isolate and
  /// kept here — a stretch of [stretch] at a time, the screen taking its
  /// turn between two ([aStretchAtATime]) — so only bytes cross.
  ///
  /// 🔬F-534 (card a-save-of-the-1500-cut-file-holds-the-hand-nine-seconds,
  /// 11-30): on the first save after an open — and the first autosave —
  /// the 1500 cuts crossed as cuts, copied with the screen standing still
  /// (the longest stall 1.9 s of a 6.5 s save), and the save's isolate then
  /// made them (1.4 s). 🗣️-Q2 (유저 2026-11-30): the first save makes them,
  /// not the open — so they are made here, between frames.
  Future<AnicelProjectPieces> madeHere({
    Duration stretch = const Duration(milliseconds: 8),
  }) async {
    await aStretchAtATime(_toMake.map(_cutJsonOf), stretch: stretch);
    return AnicelProjectPieces._(
      shell: _shell,
      cuts: [
        for (final tracks in _cuts)
          [
            for (final cuts in tracks)
              if (cuts == null)
                null
              else
                [
                  for (final piece in cuts)
                    switch (piece) {
                      final Cut cut => _cutJsonOf(cut),
                      _ => piece,
                    },
                ],
          ],
      ],
      mediaPaths: _mediaPaths,
    );
  }
}

/// A track's cuts as JSON already made: written as `jsonEncode` writes a
/// list of them.
final class _MadeCuts {
  const _MadeCuts(this.pieces);

  final List<Uint8List> pieces;
}

/// [value] as `jsonEncode` writes it, as UTF-8 — opening only the maps and
/// lists in [opened] to lay in the [_MadeCuts] they hold.
void _writeJsonOpening(BytesBuilder out, Object? value, Set<Object> opened) {
  const comma = 0x2C;
  switch (value) {
    case _MadeCuts(:final pieces):
      out.addByte(0x5B);
      for (final (index, piece) in pieces.indexed) {
        if (index > 0) {
          out.addByte(comma);
        }
        out.add(piece);
      }
      out.addByte(0x5D);
    case final Map<Object?, Object?> map when opened.contains(map):
      out.addByte(0x7B);
      for (final (index, MapEntry(:key, value: item))
          in map.entries.indexed) {
        if (index > 0) {
          out.addByte(comma);
        }
        out
          ..add(_jsonBytesOf(key))
          ..addByte(0x3A);
        _writeJsonOpening(out, item, opened);
      }
      out.addByte(0x7D);
    case final List<Object?> list when opened.contains(list):
      out.addByte(0x5B);
      for (final (index, item) in list.indexed) {
        if (index > 0) {
          out.addByte(comma);
        }
        _writeJsonOpening(out, item, opened);
      }
      out.addByte(0x5D);
    default:
      out.add(_jsonBytesOf(value));
  }
}

/// Builds the .anicel bytes whole, IN MEMORY.
///
/// No longer how a SAVE writes: `writeAnicelArchiveFile` streams entry by
/// entry so a full save never holds the project twice. This survives
/// because it can hand back BYTES without a file — which is what fixtures
/// want, and what `tool/cut_scale_project.dart` builds with.
///
/// ⚠️ Keep it READ-compatible with the streaming writer or fixtures stop
/// standing in for what production writes. Not byte-compatible, and that
/// is deliberate: production always writes the ZIP64 records
/// (`anicelAlwaysZip64`) while `ZipEncoder` here writes plain ZIP — so a
/// fixture built here also exercises the "older (plain) files still
/// open" half of the reader contract (zip64_test: "a reader opens both
/// shapes, whichever wrote the file"). Both writers are pinned against
/// `parseAnicelArchiveBytes`, which is what makes all of it checkable.
Uint8List buildAnicelArchiveBytes({
  required Project project,
  required List<AnicelCelBlob> cels,
  String? saveDirectory,
  AnicelSessionFields sessionFields = AnicelSessionFields.none,
}) {
  // R22-C: EVERY entry is STORE'd — readers (and the file-backed cold
  // tier) address raw bytes by {offset, length} without inflating.
  final projectEntry = buildAnicelProjectEntry(
    project: project,
    saveDirectory: saveDirectory,
    sessionFields: sessionFields,
  );
  final archive = Archive()
    ..add(
      ArchiveFile.bytes(projectEntry.name, projectEntry.bytes)
        ..compression = CompressionType.none,
    );
  // v3: cel blobs carry their own compression — STORE them as-is (an
  // inner deflate over a zstd frame would only burn CPU). Entry names are
  // stable per key so later incremental appends shadow them.
  final names = CelLayersAsRows.of(project).names(project);
  for (final cel in cels) {
    final filed = cel.named(names.of(cel.key));
    archive.add(
      ArchiveFile.bytes(anicelCelEntryName(filed.key), filed.bytes)
        ..compression = CompressionType.none,
    );
  }
  return ZipEncoder().encodeBytes(archive);
}

/// A `.anicel`'s `project.json`, read: the project plus every field the
/// document carries around it.
class AnicelProjectDocument {
  const AnicelProjectDocument({
    required this.project,
    required this.mediaRelativePaths,
    required this.mediaEntryNames,
    required this.session,
    required this.carriesNamedAnew,
    required this.saved,
    required this.celNames,
  });

  final Project project;

  /// What the file calls [project]'s pictures.
  final CelNamesInFile celNames;

  /// Pool path → where that asset sits relative to the `.anicel`.
  final Map<String, String> mediaRelativePaths;

  /// Pool path → the archive entry holding that asset's bytes.
  final Map<String, String> mediaEntryNames;

  /// What the file carried beside the project, as written.
  final AnicelOpenedSessionFields session;

  /// Whether the read gave a carry a name of its own
  /// ([projectWithEveryCarryNamed]): the file holds what [project] no
  /// longer says, and its next save is what carries those bytes.
  final bool carriesNamedAnew;

  /// The format the file says it was saved in.
  final int saved;

  /// Whether a NEWER Anicel wrote the file — one whose bones this build
  /// reads ([anicelReadableFromFormatVersion]), and some of whose words it
  /// may have passed over. Such a file is opened with no place to save back
  /// to, so what this build could not read is never written over.
  bool get savedByANewerAnicel => saved > anicelFormatVersion;

  /// Whether the file may hold rows a delete emptied, their pictures under
  /// the name of the one deleted (v48, `rowsEmptiedByADelete`).
  bool get mayHoldEmptiedRows => saved < 48;

  /// Whether the file is from before a 겸용's direction rows were linked
  /// (v43, [projectWithItsDirectionRowsLinked]).
  bool get holdsDirectionRowsApart => saved < 43;
}

/// The project a `.anicel`'s `project.json` bytes hold, with its format
/// version already checked, and the fields around it already read.
///
/// ⛔BOTH READERS COME THROUGH HERE. The streaming open and the
/// whole-archive parse each decoded, version-checked and rebuilt the
/// project on their own; a reader that lost the check would open a file
/// saved by a NEWER Anicel as if it had read all of it — and the project
/// the user then saved back would be shortened by everything it passed
/// over. A newer file is read here and SAID to be one
/// ([AnicelProjectDocument.savedByANewerAnicel]), or refused where even its
/// bones are past this build ([anicelReadableFromFormatVersion]).
///
/// The other side is checked here as well: nothing reads the shapes of a
/// file older than [anicelOldestReadFormatVersion], so it is refused by
/// its number rather than left to fail wherever its first old value is —
/// and one at or above it is carried up to this build's format before a
/// word of it is read ([carryAnicelProjectUp]).
///
/// The raw map does not leave: the two readers were still reading the
/// fields around the project field by field, each its own way, which is
/// the same split one layer down.
AnicelProjectDocument decodeAnicelProjectDocument(List<int> projectBytes) {
  final decoded = jsonDecode(utf8.decode(projectBytes)) as Map<String, dynamic>;
  final saved = decoded['formatVersion'] as int? ?? 0;
  final readableFrom = decoded['readableFrom'] as int? ?? saved;
  if (saved < anicelOldestReadFormatVersion ||
      readableFrom > anicelFormatVersion) {
    throw AnicelFormatRefused(saved);
  }
  carryAnicelProjectUp(
    decoded['project'] as Map<String, dynamic>,
    saved: saved,
  );
  if (saved <= anicelFormatVersion) {
    return _documentOf(decoded, saved: saved);
  }
  // A file that SAYS its bones are readable and is not — a newer writer
  // that left `readableFrom` where it should have raised it — is refused
  // as one past this build, not left to fail in words naming nothing.
  try {
    return _documentOf(decoded, saved: saved);
  } on Object {
    throw AnicelFormatRefused(saved);
  }
}

AnicelProjectDocument _documentOf(
  Map<String, dynamic> decoded, {
  required int saved,
}) {
  final json = decoded['project'] as Map<String, dynamic>;
  final layersAsRows = CelLayersAsRows.takenOutOf(json);
  final written = Project.fromJson(json);
  final project = projectWithEveryCarryNamed(written);
  return AnicelProjectDocument(
    project: project,
    mediaRelativePaths: anicelStringMapField(decoded['mediaPaths']),
    mediaEntryNames: anicelStringMapField(decoded['mediaEntries']),
    session: AnicelOpenedSessionFields(
      grants: anicelGrantsField(decoded['grants']),
      mediaFingerprints: MediaFingerprints.fromJson(decoded['mediaCrcs']),
      resume: anicelObjectMapField(decoded['resume']),
    ),
    carriesNamedAnew: !identical(project, written),
    saved: saved,
    celNames: layersAsRows.names(project),
  );
}

/// [project] with a name of its own for every carry whose name holds no
/// bytes of its own: one that is not ONE stored name ([isOneStoredName]),
/// or one another carry of the pool wears too. Each then finds nothing
/// under its name — not in the file, not staged — and reads its original,
/// and the next save carries that under the new name
/// (`storedMediaBytesFor`); an original that is gone is a missing file the
/// relink hunt finds. [project] itself when every name is its own.
///
/// 🗣️F-550-Q2 (유저 2026-11-04: 「원본에서 다시 품는다」). A carry made
/// before carries had names (`''`, before 09-24) was read as the entry its
/// path alone named, until edebae921 (10-08) stopped reading that shape —
/// such a file would be refused by its format number. FU had been saved
/// again by newer builds, a new number with the old carries inside, and
/// opened: every nameless carry asked for the ONE entry `media/`, and the
/// next save wrote each one's original under it in turn and kept the last.
/// A picture and two sounds became one sound.
///
/// ⚠️The save law's one exception, for this shape — and it reads nothing of
/// the old meaning: what the old name pointed at is left behind.
Project projectWithEveryCarryNamed(Project project) {
  final worn = <String>{};
  final shared = {
    for (final asset in project.mediaAssets)
      if (asset.carriedAs?.token case final name? when !worn.add(name)) name,
  };
  bool holdsNoneOfItsOwn(String? name) =>
      name != null && (!isOneStoredName(name) || shared.contains(name));
  if (!project.mediaAssets.any(
    (asset) => holdsNoneOfItsOwn(asset.carriedAs?.token),
  )) {
    return project;
  }
  return project.copyWith(
    mediaAssets: [
      for (final asset in project.mediaAssets)
        if (asset.carriedAs case final carried?
            when holdsNoneOfItsOwn(carried.token))
          // A new name; the file it was carried from is as old as it was.
          asset.copyWith(
            carriedAs: (
              token: mintMediaCarry(asset.path),
              modified: carried.modified,
            ),
          )
        else
          asset,
    ],
  );
}

/// A document field read as a `{string: string}` map — anything that is
/// not a string pair is not one, and is left out rather than throwing.
Map<String, String> anicelStringMapField(Object? json) => {
  if (json is Map)
    for (final entry in json.entries)
      if (entry.key is String && entry.value is String)
        entry.key as String: entry.value as String,
};

/// A document field read as a string-keyed map, on the same terms as
/// [anicelStringMapField]: anything that is not a map reads as empty, and a
/// key that is not a string is left out rather than throwing.
///
/// One coercion for every field that holds such a map — each grant, and the
/// resume point (F-123), read through it.
Map<String, Object?> anicelObjectMapField(Object? json) => {
  if (json is Map)
    for (final field in json.entries)
      if (field.key is String) field.key as String: field.value,
};

/// A document field read as a list of string-keyed maps, on the same terms
/// as [anicelStringMapField]: anything that is not one is left out.
List<Map<String, Object?>> anicelGrantsField(Object? json) => [
  if (json is List)
    for (final entry in json)
      if (entry is Map) anicelObjectMapField(entry),
];

/// Parses .anicel bytes; throws [FormatException] on a format this build
/// does not read — a newer one, or one older than
/// [anicelOldestReadFormatVersion] — or a missing project entry.
AnicelArchiveContents parseAnicelArchiveBytes(Uint8List bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);

  // The compressed entry wins when both are present: an incremental append
  // shadows an old `project.json` by adding `project.json.z` beside it,
  // and until a compaction rewrites the file the stale one is still there.
  final compressed = archive.find(anicelProjectEntryNameCompressed);
  final projectEntry = compressed ?? archive.find(anicelProjectEntryName);
  if (projectEntry == null) {
    throw const FormatException('Not an Anicel project (.anicel).');
  }
  final projectBytes = decodeAnicelProjectEntryBytes(
    projectEntry.name,
    projectEntry.readBytes()!,
  );
  final document = decodeAnicelProjectDocument(projectBytes);

  // v3 truth: cold cel blobs — header parse only, pixels stay compressed
  // until the store's first access. (v1 drawings/tips and v2 cels/*.bin
  // entries are ignored — readers deleted, no production file exists.)
  final cels = <AnicelCelBlob>[
    for (final file in archive.files)
      if (file.isFile && isAnicelCelEntryName(file.name))
        if (AnicelCelBlob(file.readBytes()!) case final cel)
          cel.named(document.celNames.read(cel.key)),
  ];

  return AnicelArchiveContents(
    project: document.project,
    cels: cels,
    mediaRelativePaths: document.mediaRelativePaths,
    session: document.session,
  );
}

/// The distinct media file paths a project references (pool + clips).
///
/// Public because the session asks the same question when it decides which
/// grants are still worth saving — the alternative was a second walk of
/// the same tree that could drift from this one.
Set<String> projectMediaPaths(Project project) {
  final paths = <String>{for (final asset in project.mediaAssets) asset.path};
  for (final track in project.tracksOfEveryTimeline) {
    for (final layer in track.seLayers) {
      for (final clip in layer.audioClips) {
        paths.add(clip.filePath);
      }
    }
    for (final cut in track.cuts) {
      for (final layer in cut.layers) {
        for (final clip in layer.audioClips) {
          paths.add(clip.filePath);
        }
      }
    }
  }
  return paths;
}

/// [path] relative to [directory] when it lives underneath it (separator-
/// and case-insensitively on the drive prefix); null otherwise. Forward
/// slashes throughout so the manifest is portable across platforms.
/// [directory] is a folder as [folderOfPath] answers one: a root keeps its
/// slash, and a bare file name stands in no folder, under which nothing is.
String? _relativeTo(String path, String directory) {
  if (directory.isEmpty) {
    return null;
  }
  final normalizedPath = path.replaceAll('\\', '/');
  // The folder with one slash after it — a root's own, not a second.
  final under = pathInFolder(directory.replaceAll('\\', '/'), '');
  if (normalizedPath.toLowerCase().startsWith(under.toLowerCase())) {
    return normalizedPath.substring(under.length);
  }
  return null;
}
