import 'package:flutter_test/flutter_test.dart';

import '../../tool/refactor/clone_scan.dart';
import '../helpers/source_ledger.dart';

/// 🚨ONE ALGORITHM, ONE PLACE.
///
/// The audit's Round 1 (2026-09-03) worked the clone scan from the top of
/// its list and wrote each law once. This keeps the count from growing
/// back: a candidate is a run of 40+ normalised tokens (identifiers and
/// literals folded) that two bodies share, across `lib/` with `lib/dev/`
/// excluded. It is a CANDIDATE — connascence, the same algorithm whatever
/// the text, is the judgment, made by reading — so the test asks only
/// that the number does not rise. The ceiling is the count when the round
/// closed; a session that unifies more lowers it here, and a session that
/// pastes a body is stopped here with the pair named.
///
/// Round 6 (2026-09-04) refined the scan: a run with fewer than three
/// distinct control-flow or operator tokens — a named-argument list, a
/// field reset list — is a shape, not a law, and no longer counts. The
/// ceiling is the refined scan's count for this tree (the same scan gave
/// 673 at the round-2 commit that set 2157).
///
/// 🚨The ceiling is read from THIS test's own scan, never from a side
/// tool. A scratch counter set it to 660 on 2026-09-04 and the gate then
/// measured 661 on the same tree: two instruments, one number apart.
/// 87 → 88 (2026-09-09, the アンチエイリアス import). The new pair is named:
///
///     41 tokens
///       lib/src/services/sut/sut_decoder.dart  _antiAliasOf
///       lib/src/services/sut/sut_decoder.dart  _blendModeOf
///
/// They ARE one algorithm — "look a Clip Studio menu index up in a table;
/// when it is not there, warn and fall back to a default" — so this is a
/// candidate the reading confirms rather than dismisses.
///
/// ⛔It is not merged, because it is the SECOND. The rule of three holds:
/// merging two would have to reconcile differences that have not yet shown
/// which of them is essential — `_blendModeOf` names the unknown value out of
/// a menu table (`_clipStudioBlendName`) while `_antiAliasOf` has only a
/// number to give, and a shared helper would need a describe-hook invented
/// for a shape seen twice. 🔜**The third index-to-enum importer merges all
/// three and lowers this back**; it will most likely arrive from the .abr
/// side, which has its own menus to map.
/// 88 → 89 (2026-09-10, the preset name's ink). The new pair is named:
///
///     54 tokens
///       lib/src/ui/brush/brush_stroke_preview_cache.dart
///         brushStrokeNameGroundCoverage
///       lib/src/ui/timeline/timeline_grid_tile_store.dart
///         TimelineGridTileStore.boxFilterA8
///
/// The shared core is real: sum an A8 rectangle over a width-strided buffer
/// and divide by the count. So the reading CONFIRMS the candidate.
///
/// ⛔It is not merged, and this one is not the rule of three — it is the
/// SUBJECT. `boxFilterA8` resamples a bitmap: it walks that kernel once per
/// destination pixel and its whole argument (the decision comment above it)
/// is about averaging rather than point-sampling. The brush measures ONE
/// rectangle to answer "how dark is it where the name goes", which is a
/// legibility question, not a resampling one. A shared `meanA8Rect` would
/// have to live outside both subsystems and would leave each caller with a
/// helper that explains neither of them — the count rising with a reason is
/// what this ratchet is FOR, and the alternative is the number-chasing the
/// complexity section refuses.
/// 🔜**A third rectangle-mean makes it a law**, and then it is extracted and
/// this comes back down. ↩️`boxFilterA8` went to the GPU engine on
/// 2026-11-08 and came back on 2026-11-09 (86 → 85 → 86 below).
/// 89 → 88 (2026-09-10, the pixel pass's recipe builder). The pair that left:
///
///     lib/src/services/cel_pixel_overwrite.dart
///       _RestoreBuilder._openStructures
///       _RestoreBuilder._addToStructures
///
/// Both spelled the same "one raw add and one palette index per pixel" loop.
/// The C pass feeds the builder RUNS now and a run is filled in bulk, so
/// neither loop exists any more — the ceiling follows the count down.
/// 88 → 89 (2026-09-11, I-14 — the media viewer's cut). The new pair is
/// named:
///
///     59 tokens
///       lib/src/services/import/raster_cel_import.dart  _laidBlock
///       lib/src/services/media/viewer_document.dart  cropImageRgba
///
/// (76 tokens and `rasterizeImageToSurface` until 2026-10-18, when a lay
/// went a block of tiles at a time — F-374-Q8 ⑦ — and the raster moved
/// into the block's own function. Still the pair, still the reading.)
///
/// They ARE one algorithm — draw an image into a recorded picture the
/// target's size, rasterize it and read it back as straight RGBA, giving
/// the picture and the raster back on every arm — so the reading confirms
/// the candidate.
///
/// ⛔It is not merged, because it is the SECOND. The import's is the middle
/// of a function that places and slices a block into tiles; the cut's is the
/// whole of one that copies a box 1:1. A shared helper would take the
/// paint's filter and the canvas's translation as arguments for a shape
/// seen twice. ⛔Nor is the cut read another way to keep the count: reading
/// the WHOLE image back and slicing rows would hold the page twice at its
/// own size, which on the tablets this app is written for is the worse
/// trade.
/// 🔜**The third picture-to-straight-RGBA read merges all three**, and this
/// comes back down.
/// 89 → 90 (2026-09-11, I-16 — the playhead's pair on the ruler). The new
/// pair is named:
///
///     47 tokens
///       lib/src/ui/timeline/timeline_frame_ruler_painter.dart
///         TimelineFrameRulerPainter.glyphsAt
///       lib/src/ui/timeline/xsheet_timeline_grid.dart
///         XSheetFrameRailPainter.glyphsAt
///
/// The reading split it. WHAT the two strips write — their own writing or
/// the playhead's pair, and in whose ink — was one algorithm spelled twice,
/// and it moved onto the scale they share ([TimelineRulerScale.writingAt],
/// `inkOf`, `secondsInk`). What the scan still finds is WHERE each lays a
/// glyph out: the ruler's two lines, the rail's centred number (R10 R6) —
/// the shape that is left once the law is shared.
/// ⛔It is not merged: two layouts, deliberately different, and a layout
/// spec for two would take the number's style, place and order as
/// arguments for a shape seen twice. 🔜A third strip merges them.
///
/// 90 → 89 (2026-09-11, F-17's key window). The window's TYPE made a THIRD
/// walk of the lane-key verbs' accumulate-and-flag loop — Create, Delete,
/// and the name/type write — so the rule of three merged them into one
/// fold (`_foldedEdits` in `lane_verbs.dart`), and the older Create/Delete
/// pair (63 tokens) went with it.
///
/// 89 → 90 (2026-09-16, storyboard-drop — a sound let go on an SE row's
/// empty cell on the storyboard). The new pair is named:
///
///     44 tokens
///       lib/src/ui/storyboard_panel.dart
///         _StoryboardSeRow._cellDropLayer
///       lib/src/ui/timeline/timeline_frame_cells_row.dart
///         TimelineFrameCellsRow._seCellDropTargets
///
/// The reading CONFIRMS it: a drop place over each empty gap of an SE row,
/// laid on the row's span layer — the timeline's law (「SE 행의 빈 칸 → 새
/// 블록」) asked on the storyboard's axis. The gaps are already one answer
/// ([emptyGapsBetween]); what is spelled twice is laying a place over each.
/// ⛔It is not merged: it is the SECOND. Each asks over the range it owns —
/// the timeline as far as its row is built, the storyboard its window — and
/// each lays its own place (the timeline's
/// hover-and-caret target, the storyboard's press-then-drop), so a shared
/// layer would take both as arguments for a shape seen twice.
/// 🔜**The third surface that lays a place over each empty gap merges all
/// three**, and this comes back down.
///
/// 90 → 91 (2026-09-16, the 3.44.2 → 3.47.4 upgrade). ⛔**NOTHING WAS
/// COPIED. A PAIR THAT WAS ALWAYS THERE CROSSED THE FLOOR.** The new pair
/// is named:
///
///     41 tokens
///       lib/src/ui/brush/brush_preset_library.dart
///         BrushPresetLibrary.rename
///       lib/src/ui/brush/brush_preset_library.dart
///         BrushPresetLibrary.setGroupCollapsed
///
/// 🧪MEASURED, not reasoned: the same scan on master that day returns 90
/// and does NOT name this pair, and the pair comes in at 41 — one token
/// over. 3.47's analyzer started flagging
/// `prefer_if_elements_to_conditional_expressions` (a rule this repo turned
/// on in Round 2, clean until the analyzer got better at it) at 41 sites,
/// and `cond ? a : b` → `if (cond) a else b` adds two tokens. Both bodies
/// grew by two, and 39 became 41. The duplication is the SAME AGE as the
/// two methods.
/// ⛔It is not merged HERE, and the reason is not the rule of three — the
/// third is already in the file (`editGroup`), and a fourth is in
/// `brush_tip_library.dart` (`rename`). It is that the merge has a
/// DECISION in it that an SDK upgrade must not make on the way past:
/// `services/project_tree_editor.dart` already owns `_replacingOne`, whose
/// stated reason to exist is fusing the replacement with a found-flag so
/// the two cannot come apart. The brush libraries want the replacement and
/// NOT the flag, so folding them in means either a no-op callback at every
/// call site or a second general helper — and choosing between those is a
/// round, not a side effect.
/// 🔜**That round takes this back down by at least one**, and probably more:
/// the family is four.
///
/// 91 → 90 (2026-09-16, the round above, run immediately). The pair is gone
/// because both bodies now call a walk that was ALREADY IN THE TREE:
/// `core/mapped_or_same.dart`'s [mappedOrSame], written for four write-time
/// normalizations that had each spelled it out by hand. The brush family's
/// four — `BrushPresetLibrary.rename`, `.editGroup`, `.setGroupCollapsed`
/// and `BrushTipLibrary.rename`, plus the tip library's mask-load write —
/// go through it, and each one's own decision (which item, what it becomes)
/// is what is left at the call site.
/// ⛔**No new helper was authored**, which was the whole worry: the choice
/// was never "no-op callback vs. second general helper", because the third
/// option — the one the rule about investigating what exists is for — was
/// sitting in `core/` already. `mappedOrSame` also does strictly more than
/// the loops it replaced: it hands the SAME list back when nothing changed.
/// ⛔`_replacingOne` in `services/project_tree_editor.dart` is untouched and
/// is not the same thing: it fuses the found-flag into the step, which is
/// its stated reason to exist and which none of these five wants.
/// ⛔`delete` and `deleteGroup` are untouched too — they FILTER, a different
/// verb, and folding a remover into a replacer is how one flag ends up
/// answering two questions.
/// Only one candidate left with it: the others in the family were already
/// under the 40-token floor and never counted.
///
/// 90 → 91 (2026-09-25, the app tooltip). The new pair is
/// `_HoldingRawTooltipState._handleTap` and `._handleLongPress` in
/// `ui/widgets/app_tooltip.dart` — Flutter's two trigger handlers, carried
/// with the rest of `RawTooltip` line for line, because the fork's one rule
/// is that only the pointer route differs from Flutter's tooltip.
/// ⛔Not merged: a shared helper would make the fork a rewrite, and there
/// are two of them — the third is what earns a merge.
///
/// 90 → 91 again (2026-09-25, the conte cover), under the ceiling the
/// tooltip set — a pair had left since without the ceiling following it
/// down. The new pair is `_cover` and `_content` in
/// `models/conte/conte_page_marks.dart`: each prints a media image where
/// the source names one — the cover's picture, the body's company logo.
/// ⛔Not merged: two of them, and the third is what earns a merge.
///
/// 91 → 90 (2026-09-26, I-22's ten-minute floor): the pair
/// `TimelineFrameRulerPainter.paint` and `XSheetFrameRailPainter.paint`
/// left — both strips lay their window through ONE call now
/// (`TimelineRulerScale.paintWindow`), and the widest-digits measure the
/// seconds cadence had copied from the numbers' is one method
/// (`_widestDigits`). 🔬`clones.dart` on master and on the lane: that pair
/// gone, nothing added.
///
/// 87 → 88 (2026-10-08, the narrowed word's average), under the ceiling —
/// three pairs had left since without it following them down.
/// 🔬`clones.dart` on master and on the lane: this pair added, none gone.
///
///     40 tokens
///       lib/src/services/resample/resample_kernel.dart
///         resampleRgbaReferenceInto
///       lib/src/ui/text/word_bake.dart
///         boxFilterA8
///
/// What they share is real, and it is the SHAPE of any weighted mean over a
/// rectangle of taps: two loops, a weight an axis, a sum and a divide.
/// ⛔It is not merged, and not by the rule of three — the reading DISMISSES
/// it. The kernel's Blend weighs under a tent as wide as the reduction; the
/// bake's average is the destination pixel's own box, by area. Those are
/// two filters, and the difference is what the bake is for. 🧪Measured the
/// same day, one raster through each: what a baked word loses through
/// Blend is in the comment over `boxFilterA8`.
///
/// 90 → 89 (2026-10-09, the .clip reader's chains): the pairs
/// `_DocumentReader._picturesById` · `_track` and `_timelines` · `_track`
/// left. Every chain the file keeps — the timelines, a timeline's tracks, a
/// track's labels, a layer's children and its objects, a mipmap's scales —
/// is walked by ONE `_chain` now; the sound objects' walk had been the
/// third copy. The pair that came, `_layer` · `_timelines` (44 tokens), is
/// two calls of it, the walk's arguments and nothing else.
/// 🔬Measured on the lane against its base (`2e56d2a0c`, at 90): those two
/// gone, that one added.
///
/// 89 → 88 (2026-10-10, F-322 — the conte panel's rail selects): the pair
/// `_StoryboardRailRows._railRowAtCrossOffset` · `resolveTrackSeDrop` (44
/// tokens) left. The rail's select drag reads the row under the pointer by
/// the walk the strips' sweep made, so the walk is ONE `_addressedRowAt`
/// both ask now, and the sweep's body no longer holds the index arithmetic
/// the pair had in common.
///
/// 87 → 88 (2026-10-13, I-57 — a kept cells row reads its row at the
/// press), under the ceiling a pair had left. The new pair is the two
/// range layers' `_startDrag` (43 tokens): each begins a select the same
/// way — its mode, its anchor, the grip taken, the first select told — on
/// callbacks of their own. The cells' layer reads its row once at the
/// press now, and the `widget.row` the tail spelled became one name like
/// the lane's `_rowAddress`. ⛔Not merged: two of them, and the third is
/// what earns a merge. The same lane put the cell under a press in ONE
/// place (`frameAtVisibleX`): the cells, the range drag over them and a
/// lane's had read it three ways, and the pair its first spelling made
/// with the lane's `_frameAt` is gone with them.
/// 🔬Measured on the lane against master (`16812efd7`, at 87): that one
/// added, none gone.
/// 🔬Measured on the lane against its base (`71ec1f1f0`, at 89): that one
/// gone, none added.
///
/// 88 → 89 (2026-10-14, F-317 — a text's box takes a height by its top
/// and its bottom), over a ceiling one above the count. Two pairs came,
/// and they are one law twice, on the box's other axis:
///
///     82 tokens
///       lib/src/services/cel_text_box_edits.dart  celTextBoxWidened
///       lib/src/services/cel_text_box_edits.dart  celTextBoxDeepened
///     48 tokens
///       lib/src/ui/canvas/text/cel_text_press.dart  _WidthPress._move
///       lib/src/ui/canvas/text/cel_text_press.dart  _DepthPress._move
///
/// The reading CONFIRMS both: an edge sizes the box — the far edge changes
/// the size alone, the edge the anchor is on carries the anchor by what the
/// size lost — along the letters' way for the width and the way the lines
/// stack for the height, and the press reads the hand's travel along that
/// way. ⛔Not merged: the SECOND, and the rule of three holds. A shared
/// body would take the axis as hooks — the way, the field it writes
/// (`wrapWidth` · `minHeight`) and the floor (the least room · the
/// letters' depth) — invented for a shape seen twice. 🔜The third edge
/// that sizes a box by carrying its anchor merges all three and lowers
/// this back.
/// 🔬Measured on the lane against master (`a33780650`, at 87): these two
/// added, none gone.
///
/// 89 → 88 (2026-10-14, F-351 — a sheet's two axes dragged as one). Its
/// first send came back at 90: born on the same two-way controllers, the
/// timeline grid's `initState` made a THIRD of the follow a kept layer
/// axis gets — 「if the host keeps one, follow it」 — beside the x-sheet's
/// and the conte panel's (42 and 41 tokens). Three copies of one guard is
/// the rule of three met: `followKeptAxis` asks it, once, for a null axis
/// too. The pair the conte panel and the x-sheet had made before the lane
/// went with it.
/// 🔬Measured on the lane against master (`279933153`, at 89): that one
/// gone, none added.
///
/// 88 → 86 (2026-10-14, F-360 — a row's folds and twirls are the row's):
/// the pairs `RailView.followLinks` · `followHeads` (52 tokens) and
/// `LayerController.setLayerBlendMode` · `setLayerOpacity` (40) left. The
/// rail no longer walks a link group or a head to make the twirls agree —
/// a command writes them on every row of the head, as it wrote a folder's
/// fold — so the two walks that did are gone. And a row's verb addressed
/// in its own cut is ONE `_executeInItsCut`: the lane twirl and a lane
/// group's twirl came as the third and fourth copies of the blend's and
/// the opacity's guard-and-execute (the scan named them before they were
/// merged), and the group fold had the same body.
/// 🔬Measured on the lane against F-351's lane (`afcd0ea95`, at 88): those two
/// gone, none added.
///
/// 86 → 87 (2026-10-15, F-343 — a track's conte is one structure every
/// cut's conte wears). The new pair is named:
///
///     41 tokens
///       lib/src/models/track_conte_laying.dart  cutWithoutConteFills
///       lib/src/ui/brush/brush_preset_library.dart
///         BrushPresetLibrary._importBrushFile
///
/// The reading DISMISSES the run: it is the filter both spell — the
/// entries a set names, as a map, and nothing to do when there are none —
/// over a cut's rows (the fills a write gave, each with the folder it is
/// filed in) and over a brush file's hand settings (those whose brush
/// landed). One indexes a list and the other narrows a map; a shared
/// helper would only name the comprehension.
/// What the fills' half does past the run IS a law met before, 폴더 해산's
/// (`DissolveFolderCommand`): a row filed in a folder that goes is filed
/// where that folder was. ⛔Not merged: the SECOND, and the rule of three
/// holds — the command walks one folder through the repository for its
/// undo, the fills a set of them in one pure pass. 🔜A third place that
/// takes folders out and keeps what they held merges the walk.
/// 🔬Measured on the lane against F-360's lane (`9760c59bc`, at 86): this
/// one added, none gone.
///
/// 87 → 88 (2026-10-15, F-363-Q2 — the legend's Show all · Hide all pass
/// the camera). The new pair is named:
///
///     51 tokens
///       lib/src/ui/session/layer_switch_verbs.dart
///         LayerSwitchVerbs.setAllLayersVisibility
///       lib/src/ui/session/opacity_verbs.dart
///         OpacityVerbs.setAllLayersOpacity
///
/// The reading DISMISSES the run: it is the comprehension every legend bulk
/// press spells — the active cut's rows its column reaches, less those
/// already there, handed to the controller as one batch — and the eye's
/// filter took the opacity's shape when it learned to pass the camera. The
/// law in it is WHICH rows a press reaches, and that is one place already:
/// the kind table's columns (`hasPictureEye` · `hasPictureOpacity` — two
/// questions on purpose, the transition answers them apart). The SE mute
/// and the bar's commit spell the same comprehension over their own rows.
/// ⛔A shared helper would take the column and the field as hooks and only
/// name the comprehension, reading worse with no law moved.
/// 🔬Measured on the lane against master (`8929cc433`, at 87): this one
/// added, none gone.
///
/// 88 → 89 (2026-10-16, storyboard-thumbnails-let-go-by-the-one-order — the
/// storyboard's pictures let go by the one order). The new pair is named:
///
///     63 tokens
///       lib/src/ui/sheet/sheet_image_cache.dart
///         SheetImageCache._letGoBeyondBudget
///       lib/src/ui/storyboard_cut_thumbnail_store.dart
///         StoryboardCutThumbnailStore._letGoBeyondBudget
///
/// The reading CONFIRMS it: both hold a map of pictures on one viewer's
/// share of the device and let go by the one order a budget lets go by
/// (`letGoLeastRecentlyUsed` — the thumbnails had written it out as a while
/// loop of their own, which this lane took away). What they share past the
/// call is the bookkeeping: the map in the order it was asked, the count of
/// what it holds, a picture's cost. ⛔Not merged: the SECOND, and the rule
/// of three holds — the sheet's cache gives a picture back at once and the
/// thumbnails after the next frame, forgetting its signature with it, so a
/// shared body would take both as hooks invented for a shape seen twice.
/// 🔜The third map of pictures on a viewer's share merges the bookkeeping
/// (the map, the count, the stand-in at another width, the memory warning)
/// and lowers this back.
/// 🔬Measured on the lane against master (`8d4b7c1fa`, at 88): this one
/// added, none gone.
///
/// 89 → 88 (2026-10-16, every-bounded-cache-is-one-lru — every bounded
/// cache lets go by one LRU). The pair named above is gone: both caches
/// keep an `Lru` (core), and the bookkeeping they shared past the call —
/// the map in the order it was asked, the count of what it holds, a
/// picture's cost — is the `Lru`'s now, as it is the tip masks', the live
/// stroke's results' and the rail's glyphs'. What stays theirs is what
/// differs: the stand-in at another width and the memory warning.
/// 🔬Measured on the lane against master (`8d4b7c1fa`, at 88): the same 88
/// pairs, none added, none gone.
///
/// 88 → 89 (2026-10-17, the-masks-are-baked-and-locks-said — CLIP STUDIO's
/// layer masks come in baked). The new pair is named:
///
///     75 tokens
///       lib/src/services/import/clip_offscreen.dart
///         clipColourRgba
///       lib/src/services/import/clip_offscreen.dart
///         clipMaskPlane
///
/// The reading CONFIRMS it: both lay a picture CLIP STUDIO keeps in
/// 256-pixel blocks onto one plane by the same walk — a block's place by
/// its number on the grid, its pixels cut at the picture's right and bottom
/// edges. What differs is a block's inside and the plane where none is: a
/// colour block is an alpha plane and then B · G · R · unused, turned to
/// straight RGBA over transparency; a mask's block is the plane itself,
/// over the mask's outside value. ⛔Not merged: the SECOND, and the rule of
/// three holds — a shared walk would take the pixel's writing and the empty
/// plane as hooks invented for a shape seen twice. 🔜The third picture read
/// out of these blocks merges the walk and lowers this back.
/// 🔬Measured on the lane against master (`4c997b9cc`, at 88): this one
/// added, none gone.
///
/// 89 → 88 (2026-10-20, a-picture-past-the-texture-limit-is-decoded
/// -squashed — a picture past the engine's side is read by the app). Its
/// reader would have added three, and adds none: a PNG is unfiltered by the
/// Paeth predictor the writer filters by (`pngPaeth`), a picture's straight
/// RGBA is read back one way (`straightRgbaOf`, whose third writer this
/// was), and a palette entry is copied as the four bytes it is. The read
/// back made one took a standing pair with it:
///
///     lib/src/services/import/raster_cel_import.dart  _laidBlock
///     lib/src/services/media/viewer_document.dart     cropImageRgba
///
/// 🔬Measured on the lane against master (`9705c2b3a`, at 89): none added,
/// that one gone.
///
/// 88 → 87 (2026-10-20, a-name-tag-value-is-a-key — F-407: a typed member
/// keys as an fx's parameter does). Keying always left the name tag's
/// typed number one walk with the transform's opacity: parse the number
/// with its `%`, key it at the frame. It was not two — twelve value
/// columns each read their typed number back by their own
/// `double.tryParse(…replaceAll('%', '')…)`, each with its own units. One
/// reader now stands beside the one writer (`columnValueOf` by
/// `columnValueText`), and its two-number form (`columnPairOf`) took a
/// standing pair with it:
///
///     lib/src/ui/timeline/scale_lane_form.dart      TwoScales.scrubbed
///     lib/src/ui/timeline/transform_lane_policy.dart scrubTransformLaneValue
///
/// 🔬Measured on the lane against master (`942ad5e5c`, at 88): none added,
/// that one gone.
///
/// 87 → 88 (2026-10-17, frame-picture-indicator — the storyboard's bar
/// joins its runs, red or not, in a function of its own; 88 → 89 where the
/// lane was cut, and 89 → 90 over the masks' pair once it stood on master,
/// before master took two pairs away). The new pair is named:
///
///     40 tokens
///       lib/src/core/convex_clip.dart  _keptBy
///       lib/src/ui/storyboard_playhead_mapping.dart  storyboardReadyRuns
///
/// The reading DISMISSES it: an empty list, then an index walk that reads
/// the list at the index — a polygon clipped against one edge, and the
/// storyboard's stretches walked to their owners' ready runs. Nothing the
/// two compute is the same; the run showed when the local function that
/// stood between the list and the walk went out of it (`_append`).
/// 🔬Measured on the lane against its base (`ebefaea8b`, at 88): this one
/// added, none gone. Measured again on the lane over master (`d13d76aa6`,
/// at 89): 90, this one added, none gone.
///
/// 88 → 87 (2026-10-22, F-433 pencils-draw-like-pencils — the pencils'
/// three new masks first came with a walk and a draw of their own each, 96;
/// the mask file now lays every texture and every square tip in ONE walk
/// (`_textureMask`) and reads the LCG as fractions in ONE place
/// (`_Draws`)). The pair gone:
///
///     43 tokens
///       lib/src/services/brush_tip_mask_defaults.dart
///         _generateCanvasWeaveMask
///       lib/src/ui/session/editor_voice_recording.dart
///         EditorVoiceRecording._playCountInBeeps
///
/// 🔬Measured on the lane over master (`22c980e4b`, at 88): none added,
/// that one
/// gone.
///
/// 87 → 88 (2026-10-22, I-13 2치화 — the colour edit list's knob rides at
/// its row's end, the threshold's bar beside the row's command). The new
/// pair is named:
///
///     45 tokens
///       lib/src/ui/dialogs/app_prompt_dialog.dart
///         _AppPromptDialogState._besideTrailing
///       lib/src/ui/widgets/panel_flyout.dart  _knobbed
///
/// The reading KEEPS it as a pair and does not merge it, by the rule of
/// three (CLAUDE.md): both lay a widget with something 8 px to its right,
/// or the widget alone where there is nothing — the same row. What sits on
/// the right differs: the prompt's field trailing is as wide as it is,
/// the knob is a fixed column that holds the press over its row's height
/// (「컨트롤 위에서 시작한 제스처는 그 컨트롤의 것이다」). A third such row
/// merges the three.
/// 🔬Measured on the lane over master (`7fde89b50`, at 87): this one
/// added, none gone.
/// 88 → 89 (2026-10-23, graph-box-handles-more ⓔ — AE's 「Show Transform
/// Box」, a header graph's second switch beside its pen). The new pair is
/// named:
///
///     46 tokens
///       lib/src/ui/session/session_row_button_presses.dart
///         SessionRowButtonPresses.penLaneGraph
///       lib/src/ui/session/session_row_button_presses.dart
///         SessionRowButtonPresses.transformBoxLaneGraph
///
/// They ARE one algorithm — "turn one switch of a group's open graph to
/// what the pressed one does not have, on every use of its row" — and the
/// reading KEEPS them a pair, by the rule of three (CLAUDE.md): merged, one
/// verb would take which switch it turns, a flag answering for two
/// buttons. The enlarge button is not the third — it lets every other
/// graph back as well. A third switch merges the three.
/// 🔬Measured on the lane over master (`05733d19d`, at 88): this one
/// added, none gone.
/// 89 → 90 (2026-10-24, D7-2-Q3=a — a frame's one picture, patched where
/// it stands). The new pair is named:
///
///     77 tokens
///       lib/src/ui/playback/frame_picture_store.dart
///         FramePictureStore.enforceBudget
///       lib/src/ui/playback/layer_frame_image_cache.dart
///         LayerFrameImageCache.enforceBudget
///
/// The reading CONFIRMS it: both hand the entries of a keyed map that no
/// screen pins to the one order a budget lets go by (`letGoWantedLatest`,
/// whose doc already says the pinned are not handed over), each entry's
/// recency and bytes its own. The order is shared; what the two spell is
/// the pin filter and the map's wiring onto it. ⛔Not merged: the SECOND
/// cache that pins, and the rule of three holds — the export's rows and a
/// viewer's pages take the order with no pins. 🔜The third pinned cache
/// moves the filter into the order (its entries less the pinned keys) and
/// lowers this back.
/// ↩️The pair left with `07bed0139` (one-picture-per-frame ②-5b — the
/// row cache keeps no pictures, so it has no budget), and the ceiling did
/// not follow it (91 → 90 below).
/// 🔬Measured on the lane over master (`a1317441e`, at 89): this one
/// added, none gone.
/// 90 → 91 (2026-10-24, D7-2 — the patches waiting at the cap laid as
/// one). The new pair is named:
///
///     43 tokens
///       lib/src/ui/playback/frame_picture_store.dart
///         FramePictureStore._layAsOne
///       lib/src/ui/playback/frame_picture_store.dart
///         FramePictureStore._landLevels
///
/// The reading CONFIRMS it: both take a picture's turn for its background
/// GPU work in the quiet between held frames — gone once the picture is
/// let go of, due once a caller waits for its levels (`settled`) — each
/// under its own span. ⛔Not merged: two kinds of one store's work, and
/// the rule of three holds. 🔜A third kind of the store's background work
/// takes the turn through one helper of the entry's, and lowers this
/// back.
/// 🔬Measured on the lane over master (`aa7160aa1`, at 90): this one
/// added, none gone.
/// 91 → 92 (2026-10-24, the-pill-cut-skips-text-and-keys — the shared
/// pill's cut takes the text, the rows, the keys or the frames its copy
/// takes). The new pair is named:
///
///     66 tokens
///       lib/src/ui/timeline/toolbar_panel_context.dart
///         _ClipboardAtThePanelsPlace.cutRun
///       lib/src/ui/timeline/toolbar_panel_context.dart
///         _ClipboardAtThePanelsPlace.copyFrame
///
/// They ARE one algorithm — "press the board the pill takes into
/// (`_boardTaken`) with this button's verb" — and WHICH board is already
/// said once, for both. The reading KEEPS the dispatch a pair, by the rule
/// of three (CLAUDE.md): merged, one press would take each board's verb as
/// an argument, four callbacks for a shape seen twice. A third button that
/// presses the board in hand merges the three.
/// 🔬Measured on the lane over master (`f1e746c91`, at 91): this one
/// added, none gone.
/// 92 → 91 (2026-10-26, F-465 picture-written-at-once — a step is written
/// into its picture's base and every level before it answers). The pair
/// laid at 90 → 91 is gone: no patch waits for a quiet turn, so neither
/// the cap's lay nor the levels' landing is left to take one.
/// 🔬Measured on the lane over master (`12f2dbcfd`, at 86): none added,
/// that one gone.
/// 91 → 90 (2026-10-27, one-picture-per-frame's ceiling). The pair gone:
///
///     46 tokens
///       lib/src/ui/conte/conte_picture_ink.dart
///         _canvasOnPaper
///       lib/src/ui/playback/camera_shot.dart
///         outlineThrough
///
/// A canvas's corners through a map — and a third spelling stood inline in
/// the live conte picture's clip — so the three are one: both conte sites
/// call [outlineThrough]. The pair came unnamed with `0633fca64` (②-5b-3,
/// the outline put back from a level's rect to the canvas's corners), in
/// slack the transition left: the ceiling stayed at 92 when `07bed0139`
/// took three pairs away (the cache budgets above, the row cache's two
/// halvings, the selection's stroke clip beside the stack view's row
/// paint), and came only to 91 when the store's turn pair left, the scan
/// then at 85 (`59469bbe0`).
/// ⚠️Six more came unnamed in that slack on 2026-10-27 (85 → 91 at
/// `dd6e1a1b4`), none of them read here:
///
///       brush_canvas_panel.dart  _landTraced · _showTraced
///       cut_envelope_edit_layer.dart  CutEnvelopeEditLayer.build
///         · timesheet_header_edit_layer.dart  TimesheetHeaderEditLayer.build
///       timeline_frame_range_gesture.dart  the two layers' _startDrag
///         — named below
///       effect_lane_editing.dart  _editInk · _editParameter, and
///         _editStand · _editInk — three bodies of one family
///       editor_canvas_area.dart  _referenceBox · _effectBox
///
/// 🔜Each lane that laid one names it here, or merges it.
/// 🔬Measured on the lane over master (`dd6e1a1b4`, at 91): none added,
/// this one gone.
/// Named at 90 (2026-10-27, clone-pairs-1027-timeline), the count kept:
///
///     43 tokens
///       lib/src/ui/timeline/timeline_frame_range_gesture.dart
///         _TimelineFrameRangeGestureLayerState._startDrag
///       lib/src/ui/timeline/timeline_frame_range_gesture.dart
///         _TimelineLaneRangeGestureLayerState._startDrag
///
/// I-57's pair (87 → 88 above), back. F-468 (`d6ae9d0e8` — one koma
/// selected by the hand's travel) told each select where it was pressed,
/// and that line took the tail both layers begin a select by — the mode,
/// the anchor, the press point, the grip taken — past the scan's floor
/// again. The reading is I-57's: one algorithm twice, each on callbacks of
/// its own, and ⛔not merged — two of them, and the third is what earns a
/// merge (CLAUDE.md 절대명령 1). 🔜A third range layer merges the three,
/// into the first step the two already share (`_RangeDragFirstStep`).
/// 🔬Measured on the lane over master (`556586179`, at 90): none added,
/// none gone.
///
/// 90 → 86 (2026-10-27, clone-pairs-1027 — four of the six, read by the
/// lane that laid them). Two families merged:
///
/// - `_editStand` · `_editInk` · `_editParameter` (three pairs): each found
///   the effect a lane addresses and rebuilt it — one walk, three bodies.
///   They are `_editLane` now, the write twin of `_readLane`.
/// - `_referenceBox` · `_effectBox`: each spelled a placement's way to the
///   canvas and back, which `_shownThrough` already said for the row's box.
///   Both call it, and every box's grabs — the row's, the reference's, the
///   effect's and the camera's — make their edits through `_movedTo`,
///   `_scaledTo`, `_turnedTo` and `_anchoredAt`, spelled four times before.
///
/// Two are named:
///
///     43 tokens
///       lib/src/ui/envelope/cut_envelope_edit_layer.dart
///         CutEnvelopeEditLayer.build
///       lib/src/ui/timesheet/timesheet_header_edit_layer.dart
///         TimesheetHeaderEditLayer.build
///
/// The reading finds NO copy: what the two share is already one — the
/// sheets' one in-place editor ([SheetTextEditLayer]) and the face the
/// paper prints in ([appFaceOf]) — and what each spells is its own sheet's
/// targets and keys. The conte's page is the editor's third caller, with
/// keys of another pattern and its own style, so no law of the call is
/// left to share.
///
///     40 tokens
///       lib/src/ui/brush/brush_canvas_panel.dart
///         _BrushCanvasPanelState._landTraced
///       lib/src/ui/brush/brush_canvas_panel.dart
///         _BrushCanvasPanelState._showTraced
///
/// They ARE one algorithm — "a traced shape lays as one stroke of the
/// brush or as every copy's area" ([ShapeShow]'s two pairs of verbs) — and
/// came over the floor when F-483 handed both the stroke's pressure
/// (`96661a9cc`). ⛔Not merged, by the rule of three (CLAUDE.md): merged,
/// one body would take the show's two verbs as callbacks for a dispatch
/// seen twice. 🔜A third verb of the show (or a shape kind beyond the
/// stroke and the area) moves the dispatch into one value [ShapeShow]
/// takes, and lowers this back.
/// 🔬Measured on the lane over master (`01f37d61d`, at 90): none added,
/// these four gone.
///
/// 86 → 87 (2026-10-28, I-140 — an S row's sound is the fifth home of its
/// keys). Named:
///
///     44 tokens
///       lib/src/ui/menu/opened_files_door.dart
///         sortOpened
///       lib/src/ui/session/lane_homes.dart
///         rowLaneHomes
///
/// The reading finds NO copy: the shared run is the empty lists each
/// begins with — the opened files' kinds, a span's homes — and what each
/// sorts by is its own question (`openedAs`, the lane-id grammar). The
/// fifth list (the 「오디오」 group's lanes) took `rowLaneHomes` over the
/// floor. The lane laid one more pair, `setSeNameTag` · `setSeSound`, and
/// merged it: with the row's clips that made three bodies of one guard,
/// which is `_requireSeRow` now.
/// 🔬Measured on the lane over master (`992516ed9`, at 86): this one added,
/// none gone.
///
/// 87 → 86 (2026-10-30, graph-key-drag-snaps — AE's Snap, a header graph's
/// third switch beside its pen and its transform box). The pair 88 → 89
/// kept by the rule of three left:
///
///     lib/src/ui/session/session_row_button_presses.dart
///       SessionRowButtonPresses.penLaneGraph
///       SessionRowButtonPresses.transformBoxLaneGraph
///
/// The snap is the third switch that note waited for, and the three turn
/// through one body now (`_turnLaneGraphSwitch`), each naming the field it
/// reads and the one it writes — no flag says which switch.
/// 🔬Measured on the lane over master (`f32fe4b06`, at 87): none added,
/// this one gone.
///
/// 86 → 87 (2026-11-04, conform-landing-copies-on-the-ui-thread — a
/// conform's PCM, and each rate it is converted to, placed in the device
/// by the worker that made it). Named:
///
///     54 tokens
///       lib/src/services/audio/audio_conform_runner.dart
///         conformingInto
///       lib/src/services/audio/audio_conform_runner.dart
///         resamplingInto
///
/// They ARE one algorithm — "run the job on a worker that places its PCM
/// in the device's buffers, and adopt what lands; with no device, the
/// plain isolate" — over two jobs whose results differ (a conform keeps
/// its waveform and its rate beside the samples, a conversion is the
/// samples alone). ⛔Not merged, by the rule of three (CLAUDE.md): merged,
/// one body would take the plain runner, the worker's job and the way back
/// into each result as three callbacks for a shape seen twice. 🔜A third
/// kind of PCM that lands where the device plays it merges the three.
/// 🔬Measured on the lane over master (`879992e96`, at 86): this one
/// added, none gone.
/// 87 → 86 (2026-11-04, resample-request-copies-the-conform-to-the-
/// worker — the conform a conversion reads is lent to its worker by
/// address). The pair named at 86 → 87 left the scan: the conversion's
/// runner takes its worker's job inside the device's lend, so the run the
/// two shared is under the floor. ⚠️They are still one algorithm in the
/// part they share (a worker places, the runner adopts) — the 🔜 above
/// stands: a third kind of PCM that lands where the device plays it
/// merges the three.
/// 🔬Measured on the lane over master (`6e22fd0bc`, at 87): none added,
/// that one gone.
/// ✅2026-11-17 (audio-fx-grows-like-the-pros ③): the third came — a span
/// baked through its row's equalizer (`equalizingInto` — `filteringInto`
/// since the compressor) — and the three
/// run through one body now (`_landedWhereTheDevicePlays`), the two that
/// read a conform lending it to their worker through one more
/// (`_pcmFromPcmInto`). The count did not move: the pair had left the scan.
/// 86 → 85 (2026-11-04, fill-gradient — I-160's gradient stamp, the THIRD
/// body to copy a pixel's three colour bytes by hand). The pair it met at
/// 41 tokens:
///
///     lib/src/services/canvas_selection.dart
///       transformStampDabMesh
///       gatherMaskedSurfacePixels
///
/// The third merged the three (CLAUDE.md's rule of three): each copies the
/// colour through `copyRgb` and writes its own alpha — taken whole, taken
/// where it is not clear, or under the coverage.
/// 🔬Measured on the lane over master (`826a20074`, at 86): none added,
/// that one gone.
///
/// 85 → 86 (2026-11-07, viewer-frame-premultiply-on-the-worker — a movie
/// page's frame asked for premultiplied, where it is decoded, and uploaded
/// as it comes). Named:
///
///     46 tokens
///       lib/src/services/media/video_viewer_document.dart
///         VideoViewerDocument.renderPage
///       lib/src/services/media/video_viewer_document.dart
///         VideoViewerDocument.readRegionRgba
///
/// They share one step — "ask the backend for the page's frame, and say
/// it could not be read when it does not come" — which both bodies carried
/// before this round, word for word; what each does with the bytes (an
/// upload at the page's size, a box cut straight out) is its own, and the
/// two ask for different forms of the frame. ⛔Not merged, by the rule of
/// three (CLAUDE.md): two reads of a page's frame. 🔜A third read of a
/// page's frame merges the step.
/// 🔬Measured on the lane over master (`0aa978aae`, at 85): this one
/// added, none gone.
/// 86 → 85 (2026-11-08, the narrowed word's average to the GPU engine,
/// word-bake-Q1): `resampleRgbaReferenceInto` · `boxFilterA8` left with
/// `boxFilterA8` — the average is the engine's `narrowed_cover` now, in
/// Rust, which this scan does not read. 🔬`clones.dart` on the lane over
/// its base (`296c7021a`, at 86): that pair gone, none added.
/// 85 → 86 (2026-11-09, the narrowed word's average back from the GPU
/// engine, connection-round-checklist-Q30): that pair again, the bake's
/// Dart average being what 「화면 글자는 전부 Flutter」 reads back into.
/// 86 → 88 (2026-11-11, the flip lane). 🔬`clones.dart` on the lane over
/// master (`666f7941c`, at 86): two added, none gone. ↩️The two stood
/// under the ceiling while master counted 84 (2026-11-10); master came to
/// its 86 before the lane landed. Two pairs came with the strokes that
/// land on the engine:
///
///     lib/src/services/brush_live_stroke_rasterizer.dart
///       BrushLiveStrokeRasterizer._touch
///       BrushLiveStrokeRasterizer._blendDab
///
/// Both mark the tiles a dab reaches as touched, a blur's from its region
/// and a paint dab's from its plan.
///
///     lib/src/services/bitmap_surface_brush_commit.dart  _pictureOnEngine
///     lib/src/services/brush_live_stroke_rasterizer.dart
///       BrushLiveStrokeRasterizer._laidLast
///
/// Both keep the tiles a landing changed, a picture's and a stroke's, each
/// as what its own caller takes. ⛔Neither merged, by the rule of three
/// (CLAUDE.md): two each. 🔜A third of either merges it. Merged at their
/// thirds in the same lane: the grid of slots (a composite's tile set, the
/// lift, the colour verbs — `TileHold.gridOf`) and the kernels the app
/// keeps one of (`AppKernels`).
/// ⚠️Two more came unnamed in the slack on 2026-11-10 (84 at the flip's
/// base `290038c00` → 86 at `666f7941c`, the ceiling 86). Named
/// (clone-pairs-unnamed-in-masters-slack-1111), 🔬`clones.dart` at both:
///
///     56 tokens
///       lib/src/ui/text/model_vocabulary.dart  LabelStepWords.labelFor
///       lib/src/ui/text/model_vocabulary.dart
///         LabelStepWords.abbreviationFor
///
/// F-578 (`333da50ca` — a 用紙 label says what it is the paper of): both
/// send a label's step to its table by its kind — a stage's or a
/// correction's — one dispatch asked for two words, the name and the
/// chip's abbreviation. The sealed switch has the compiler ask each of them
/// for a new kind of step, so the two cannot part on which table a kind
/// reads. ⛔Not merged, by the rule of three (CLAUDE.md): two words of a
/// step. 🔜A third word of a step merges the dispatch.
///
///     40 tokens
///       lib/src/ui/export/export_plan.dart  exportFramesBefore
///       lib/src/ui/export/export_plan.dart  _trackOwnedSpans
///
/// `b00c57986` (a movie's sound led by what sounded before it): each asked
/// where a frame of the plan stands on its track's axis — the track that
/// holds the cut and the frame there — and `_blocksContiguous` asked it of
/// both sides of a boundary: three readers of one answer. Merged below.
/// 88 → 87 (2026-11-11, clone-pairs-1111): the three ask `_onTheTrack`.
/// 🔬`clones.dart` on the lane over master (`afe46b0f1`, at 88): that pair
/// gone, none added.
/// 87 → 80 (2026-11-13, tip-coverage-is-a-second-r1), under the ceiling —
/// five pairs had left since without it following them down. Two left
/// here: `resampleRgbaReferenceInto` · `boxFilterA8`, with the Dart R1 (a
/// tip's coverage reads down on the engine's now, and the reference's
/// contracts run there), and `softenMaskBoundary` · `paintBrushTipGrid`,
/// with the grid's own average (it draws its picture a cell a byte).
/// 🔬`clones.dart` on the lane over master (`b2f068f57`, at 82): those two
/// gone, none added.
/// 80 → 81 (2026-11-14, the-attach-row-bake-test-waits-a-gpu-read-a-frame-
/// under-load). 🔬`clones.dart` on the lane over master (`b61324025`, at
/// 80): one added, none gone —
///
///     43 tokens
///       lib/src/services/canvas_flood_fill.dart  _colorStampDab
///       lib/src/ui/timeline/baked_frame_ink.dart  inkBoxOf
///
/// A candidate, not a clone: the same walk over a mask — skip the empty,
/// act on the rest — with two algorithms in it. A fill stamps its colour
/// where the mask has coverage; a bake grows the box of a frame's ink where
/// its clear mask names none. ⛔Nothing to merge: the run is the loop's
/// head, and what each does after it is its own.
/// 81 → 82 (2026-11-14, a-selection-mask-is-built-on-the-cpu-at-every-move
/// — an outline's edges found by line and column, not by a hashed vertex).
/// 🔬The scan on the lane over master (`4e511fc6a`, at 80): two added, none
/// gone —
///
///     51 tokens
///       lib/src/services/pixel_run_contours.dart  _EdgeTable._placeOf
///       lib/src/ui/timeline/timeline_row_edges.dart
///         TimelineRowEdges._startingBefore
///
/// They ARE one algorithm — the lower bound of a sorted run — and its
/// shared spelling is package:collection's (`lowerBoundByCompare`, over a
/// range). ⛔Not taken by the outline: 🔬it walked 15–35% slower with it
/// (an inverse 0.31 → 0.42 ms, a 3000-point lasso 3.8 → 4.4; JIT, the
/// Surface) — two calls through closures a halving, on a path asked once
/// an edge. ⛔Not merged, by the rule of three (CLAUDE.md): two hand
/// spellings. 🔜A third hand-spelled lower bound merges the three into one
/// typed helper.
/// 82 → 81 (2026-11-14, card I-86 — TVPaint's brushes, the third brush
/// reader). 🔬`clones.dart` on the lane over master (`fb9a03951`, at 80):
/// one gone, none added —
///
///       lib/src/services/abr/abr_decoder.dart  decodeAbrBrushFile
///       lib/src/services/sut/sut_decoder.dart  _decode
///
/// the readers' one ending — what they made, or the refusal where not one
/// brush came of the file — now `BrushImportResult.orRefused`. Laid on
/// master at 82 (the outline's two above), so 81.
/// 81 → 80 (2026-11-15, the-off-engine-cpu-commit-lives-only-for-tests).
/// 🔬`clones.dart` on the lane over master (`a966f471f`, at 81): one gone,
/// none added —
///
///       lib/src/services/brush_tip_mask_sampling.dart
///         TiledMaskAxisLattice.compute
///       lib/src/services/pixel_run_contours.dart  _EdgeTable.of
///
/// the second of the outline's two above, a candidate and not a clone: the
/// lattice went with the Dart dab loop that read it.
/// 80 → 81 (2026-11-15, H60 — a picture tip smoothed by its step about its
/// own contour). Named:
///
///     40 tokens
///       lib/src/models/brush_tip_mask.dart  brushTipMaskSmoothed
///       lib/src/services/round_tip_profile.dart  _buildSquare
///
/// A candidate and not a clone: what they share is the scaffold — two
/// planes of a side squared, then a walk down the side. One smooths a
/// picture by a box along its rows and then its columns; the other
/// integrates a round tip's profile over each pixel's square. Not one
/// algorithm, so nothing to share. 🔬`clones.dart` on the lane over master
/// (`62254f54d`, at 80): this one added, none gone.
/// 81 → 80 (2026-11-16, pixel-ants-cost-a-frame-while-moving — the
/// outline's walk went to the engine). 🔬`clones.dart` on the lane over
/// master (`464e7e38e`, at 81): one gone, none added —
///
///       lib/src/services/pixel_run_contours.dart  _EdgeTable._placeOf
///       lib/src/ui/timeline/timeline_row_edges.dart
///         TimelineRowEdges._startingBefore
///
/// the outline's hand-spelled lower bound, walked in Rust now
/// (`kernels/mask/contours.rs`, `partition_point`): the 🔜 above has one
/// spelling fewer to wait on.
/// 80 → 79 (2026-11-19, F-619-Q1 — the band follows its blocks whatever
/// edit moves them). 🔬`clones.dart` on the lane over master (`8e9b6d843`,
/// at 80): one gone, none added —
///
///       lib/src/ui/session/edge_drag.dart
///         EdgeDragVerbs.beginStoryboardCommaDrag
///       lib/src/ui/session/edge_drag.dart
///         EdgeDragVerbs.beginStripRowEdgeDrag
///
/// a candidate and not a clone — two grips on the strip, an inner panel's
/// comma and a riding row's edge, handing the same roles on: they hand
/// the comma begin's roles whole now (`ExposureBeginRoles`), which hold
/// the band beside the grip. The two finders of the band's blocks that
/// came in at 81 (`heldSpanOn`, `keptSpanOn`) share one walk
/// (`_spanOn`) and differ only in which blocks they pick.
/// 79 → 80 (2026-11-30, H75 ① — a hand on the conte's panels counts the
/// rows the rail draws, a riding row's lanes and rooms with them). Named:
///
///     44 tokens
///       lib/src/ui/storyboard/storyboard_conte_row.dart
///         _StoryboardConteRow._rowAtSeatOver
///       lib/src/ui/timeline/layer_drop_policy.dart  resolveTrackSeDrop
///
/// A candidate and not a clone: what they share is the scaffold — find
/// where one stands in a list, nothing where it is not, then hand the list
/// to a named reader. One reads which drawn row a hand is over by the
/// rail's heights (`rowIndexForCrossOffset`); the other turns an S row's
/// drop slot into where it lands in the stack (`modelInsertionForSlot`).
/// Not one algorithm, so nothing to share. 🔬`clones.dart` on the lane
/// over master (`85e30eb3d`, at 79): this one added, none gone.
/// 80 → 79 (2026-12-02, I-73-cross-cut-sweep ② — the panels' band is the
/// track's, and a band over the conte trades pictures as the cut's span
/// does, H75). 🔬`clones.dart` on the lane over master (`a3489792e`, at
/// 80): three gone — `beginOnTrackAxis | LaneRangeMoveDrag.begin`,
/// `_cutLocalBlockStartsByLayer | trackSelectionBlockStartsByLayer`,
/// `trackSelectionBlockStartsByLayer | trackSeCreationGaps` (the band's
/// block starts are one walk, `_blockStartsIn`) — and two added:
///
///     42 tokens
///       lib/src/models/conte_line_move.dart  conteRidersCarried
///       lib/src/services/editing/layer_merge_plan.dart  planLayerMerge
///
/// a candidate and not a clone: the scaffold of nested loops over records
/// is all they share — one carries a synced row's cels with the panels
/// they hang on into the cut those join, the other merges rows' cels.
///
///     41 tokens
///       lib/src/ui/storyboard/storyboard_conte_row.dart
///         _StoryboardConteRow.facts
///       lib/src/ui/storyboard_panel.dart  _StoryboardSeRow.facts
///
/// the same three facts of the track's band a row takes part in (what its
/// sweeps select through, what the rail swept, the rows a move may land
/// on), which the conte's rows now take as the S rows do. The three are
/// carried as fields by four row pieces and spelled at each place one is
/// built — 🔜one object for the band a row takes part in (card
/// the-track-band-a-row-takes-part-in-is-one-object), which takes this
/// pair with it.
/// 79 → 80 (2026-12-08, I-186-Q4 a synced row's own block markers).
/// 🔬`clones.dart` on the lane over master (`97cc3fc7c`, at 79): this one
/// added, none gone —
///
///     47 tokens
///       lib/src/controllers/timeline/timeline_marks.dart
///         _TimelineMarks._editRowsAsOneStep
///       lib/src/services/import/tvp_typed_names.dart
///         TvpPicturesOfTypedNames._namesTypedAgainOf
///
/// a candidate and not a clone: the scaffold — a map of records opened,
/// then a walk over another map's entries — is all they share. One gathers
/// each row's edit under the row its markers are written on (a synced
/// row's base) for one undo step; the other names the cels whose TVPaint
/// name was typed again.
/// 80 → 79 (2026-12-08, I-186-Q2 the transition row's spans take block
/// markers). 🔬`clones.dart` on the lane over master (`d906c9a12`, at 80):
/// one gone, none added — `_TimelineMarks.toggleMarkForLayer |
/// _TimelineMarks.toggleMarkerForLayer`: the marker's press takes the
/// row's own cell and writes through the one marker write
/// (`layerWithMarkersEdited`), which every row with blocks shares. Still
/// the same press as the mark's — its ⛔SECOND stands.
/// 79 → 80 (2026-12-12, brush-readers-drop-settings-the-app-has — the
/// Photoshop reader reads its texture's Mode). 🔬`clones.dart` on the lane
/// over master (`fcb6b5b84`, at 79): this one added, none gone —
///
///     69 tokens
///       lib/src/services/abr/abr_decoder.dart  _textureModeOf
///       lib/src/services/sut/sut_decoder.dart  _textureModeOf
///
/// a clone: one algorithm — a paper mode the file names comes in as the
/// app's where it has one (multiply, height), and as multiply, saying
/// which, where it has not — in two vocabularies (Photoshop's `BlnM`
/// terms, Clip Studio's menu index). ⛔Not merged, by the rule of three
/// (CLAUDE.md): two readers. 🔜A third reader that reads a paper's mode
/// merges the three into one law beside `BrushTextureMode`.
/// 80 → 78 (2026-12-17, I-224 fx-presets-window). 🔬`clones.dart` on the
/// lane over master (`86d7d6802`, at 77): one gone, two added. Gone —
/// `decodeBrushPack | decodeSheetFormFile`: the fx preset's reader made
/// the third of one head (a JSON object naming its kind and its format, a
/// newer one refused), read once now (`readAnicelFileHead`). Added —
///
///     80 tokens
///       lib/src/ui/dialogs/fx_preset_doors.dart  pickFxPresetFiles
///       lib/src/ui/dialogs/sheet_form_doors.dart  pickSheetFormFiles
///     45 tokens
///       lib/src/ui/dialogs/fx_preset_doors.dart  bringFxPresetFile
///       lib/src/ui/dialogs/sheet_form_doors.dart  bringSheetFormFile
///
/// a library's door — its files picked, each read and kept, what it added
/// said — in two libraries (the brush library's door reads every brush
/// format, not this one): ⛔not merged, by the rule of three.
/// 78 → 76 (2026-12-17, the-track-band-a-row-takes-part-in-is-one-object).
/// 🔬`clones.dart` on the lane over master (`5a100701c`, at 77 — the
/// ceiling stood one over): one gone, none added —
/// `_StoryboardConteRow.facts | _StoryboardSeRow.facts`, the 🔜 of 80 → 79
/// above. The band a row takes part in is one object (`_StoryboardBand`),
/// made once where the row is made; a row holds it whole, and its facts
/// are the band's.
/// 76 → 72 (2026-12-20, clip-pictures-go-by-rows). 🔬`clones.dart` on the
/// lane over surface11/map-under-a-pose (`72173b277`, at 72 — the ceiling
/// stood four over): one gone, none added — `clipColourRgba |
/// clipMaskPlane`, the 🔜 of 88 → 89 above. A CLIP STUDIO picture's blocks
/// are walked in one place (`_eachBlockOf`), and its colour and its mask
/// say what they put. One over what the lane counts: surface11's lanes on
/// their way over the same tree bring one (`9204eb906`, at 73).
/// 72 → 73 (2026-12-20, a-digital-timesheet-comes-in-and-goes-out-whole).
/// 🔬`clones.dart` on the lane over master (`55b1e588f`): one added —
/// `tdtsTimeSheet | buildXdtsContent`, the two writers naming the same facts
/// of a cut as they hand them to the one reader of each; what they reckon is
/// shared already (`digitalSheetCameraworks`). 🔜 The lane
/// on its way (sheet-columns) writes a TDTS's columns apart.
/// 73 → 71 (2026-12-20, one-file-type-for-every-preset). 🔬`clones.dart` on
/// the lane over the one above: two gone, none added — the two pairs
/// of 80 → 78 above, `pickFxPresetFiles | pickSheetFormFiles` and
/// `bringFxPresetFile | bringSheetFormFile`: the palettes and the shortcut
/// presets came to the same door and made it four, so a preset file has one
/// way in (`bringPresetFile`).
/// 71 → 69 (2026-12-21, clip-studios-ten-papers). 🔬`clones.dart` on the
/// lane over master (`7c14b9f39`), 69 — of them one gone, none added here:
/// `_textureModeOf | _textureModeOf`, the pair the near copies tell of
/// below.
/// 69 → 70 (2026-12-21, photoshops-ways-of-a-paper). 🔬`clones.dart` on
/// the lane over a-stroke-keeps-its-darkest-dab: that pair again —
/// `_textureModeOf | _textureModeOf`: all ten of Photoshop's ways are
/// measured, so its reader too is a table, as Clip Studio's is. ⛔Not
/// merged, by the rule of three, as their comments say.
/// 70 → 69 (2026-12-23, an-edge-in-hand-is-the-rows). 🔬`clones.dart` on
/// the lane over master (`aa7e8e7a9`): one gone, none added —
/// `_BlockEdgeGripState._updateDrag |
/// _TimelineRowEditChromeLayerState._updateGripDrag`, the pair the near
/// copies below read as one algorithm. A grip is the row's, on every row,
/// and its drag is summed in the one place that holds it (I-237).
/// 69 → 71 (2026-12-25, a-workers-file-lets-the-collector-go). 🔬
/// `clones.dart` on the lane over master (`26266fc44`): two added, none
/// gone — `ClipImportDoor.bake | TvppImportDoor.bake` (41 tokens) and
/// `_Room._refuse | _WorkspaceBrushPresets.followBrushTool` (41). Both
/// stood a token or two under the count and neither body was copied. The
/// two bakes each say they are for the session born for them and put their
/// work between the memory log's lines, the one way now
/// (`MemoryBlackBox.during`): two doors, ⛔not merged, by the rule of
/// three. The other two keep an entry of a map where there is one and tell
/// who listens: alike in shape, a movie's keeper and a brush's hand.
/// 71 → 70 (2026-12-26, a-merged-psd-is-cut-on-the-thread-that-paints). 🔬
/// `clones.dart` on the lane over master (`3d6d40f3a`): one gone, none added
/// — `_undoPrediction | psdPlaneToEightBit` (101 tokens): samples step down
/// to eight bits a row at a time, and walk no plane.
void main() {
  const ceiling = 70;

  test(
    'clone candidates across bodies do not grow past the round\'s count',
    () {
      final hits = cloneCandidates(_bodies, minTokens: 40);
      expectUnderCeiling(
        hits.length,
        ceiling,
        slack: 40,
        what: 'copies across bodies',
        grew:
            'a body was copied instead of shared — the longest candidates now '
            'candidates:\n'
            '${hits.take(12).map((h) => h.describe()).join('\n')}',
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  _nearMissCopiesHoldTheirCeiling();
}

/// Every body under `lib/` (`lib/dev/` excluded), parsed once for both
/// ceilings: a top-level final is read the first time a test asks for it,
/// and the parse is the longer half of either scan (15 s on the main PC).
final _bodies = cloneBodies('lib');

/// 🚨NEAR-MISS COPIES (Type-3) — the third layer of card
/// copies-caught-the-professional-way (유저 12-04: 「따로구현이 몇번째인지
/// 모르겠는데 사본래칫 작동하고있는거맞나」 → 「사본같은건 프로들방식대로
/// 잡고」).
///
/// The ceiling above sees a copy only while one stretch of 40 tokens stays
/// unbroken in both bodies. A body pasted and then changed every few lines
/// — a name, a guard, a step added — leaves no such stretch and was never
/// counted. This counts pairs of bodies, each 40+ tokens and carrying an
/// algorithm, whose longest common subsequence of tokens is at least 70% of
/// the longer one: NiCad's measure, on the run scan's bodies
/// ([nearCloneCandidates]; its defaults are this reading, so
/// `dart tool/refactor/near_clones.dart` with no flags prints the list this
/// counts). Same discipline as above: a CANDIDATE, judged by reading; the
/// count may not rise; a session that raises it names the pair here with
/// what the reading found, and one that lowers it follows it down.
/// ⛔No slack below the ceiling: with slack, a copy merged elsewhere would
/// let a new paste in unseen.
///
/// 🔬The reading was chosen by measurement (2026-12-04, over `6f3f55be5`):
///
///     names folded, as the run scan reads      2654 at 70%   579 at 80%
///     names kept                                474 at 70%   185 at 80%
///     names kept, bodies carrying an algorithm  242 at 70%    80 at 80%
///     (the last: 754 at 60%, 425 at 65%, 137 at 75%, 23 at 90%)
///
/// Folded names make every loop of one shape alike — no one can read a
/// ledger of 2654. A pasted body keeps most of its names, and two bodies of
/// one shape do not; a body with no control flow and fewer than three
/// operators (a widget's argument list, a field reset list) is a shape, as
/// the run scan already rules ([_carriesAnAlgorithm]).
///
/// 🔬Recall, on the tree of 12-01 (`cf836d1b2^`, 251 pairs): the two copy
/// families merged since were both on the list —
///   - the cut found by walking the current timeline's tracks by hand
///     (`LayerController._findCutOrNull`, `TimelineController.
///     _findCutOrNull`, `EditorSessionManager.activeCutOrNull`, the
///     storyboard legend's `_legendLayers`: 82%, 78%, 74%, 71%), merged on
///     12-03 by `62b799804`;
///   - the frame grid stack's wash, norishiro line and end line, each
///     riding a trim for itself (89%, 79%, 79%), merged on 12-03 by
///     `6b331c631` — the run ceiling saw them only when the device grid
///     made two of them a run (80 → 81).
/// At 80% one pair of each family is listed; at 70% every member is.
/// ⚠️Out of reach: copies that share a fact rather than a text. The pairs
/// that opened the card are 25–26% alike; the first two layers count those
/// (`a_session_state_is_read_through_its_owner_test`,
/// `a_law_material_is_used_where_the_law_is_test`).
///
/// 🔬Precision, every tenth pair of the 242 from the tenth (17 read):
///   - 7 one algorithm spelled twice — which clipboard a board takes,
///     spelled in each verb (`cutRun`, `copyFrame`); a grip's drag summed,
///     turned to frames and told on change (`_BlockEdgeGripState.
///     _updateDrag`, `_TimelineRowEditChromeLayerState._updateGripDrag`);
///     a seat's label row and its lanes, conte and SE (`_conteRowsFor`,
///     `_seRowsFor`); a layer found by id by hand
///     (`isSyncedAttachedLayerId`, `PixelVerbs._standingLayer`); the
///     tracks walked to find where a layer lives (`Standing._homeOf`,
///     `TrackSeDisplay.trackSeAnywhere`); the first free numbered name
///     (`freeCustomId`, `nextFolderName`); a slider row spelled beside the
///     table that builds the others (`_LetterRows._bar`,
///     `_BoxRows._linePitch`);
///   - 4 borderline — the law shared and the glue around it twice
///     (`containRect`'s guard and size, a preview's and a commit's guard,
///     a decoder's percent read with its own bounds, a rect turned into a
///     record);
///   - 6 a scaffold only (a typed buffer mapped, two searches, argument
///     checks, a fold over entries).
/// About the same in the 80%+ band (3 / 2 / 2 of 7) as below it
/// (4 / 2 / 4 of 10): the threshold buys recall, so it sits at 70%.
///
/// 242 → 241 (2026-12-04, at this ceiling's own landing). 🔬
/// `near_clones.dart` on the lane over master (`dfcc831ff`): one gone,
/// none added —
///
///       lib/src/ui/timeline/timeline_frame_scrub.dart
///         TimelineFrameScrub.dragTo
///         TimelineFrameScrub.steppedBetween
///
/// not merged: `7625b73ad` (the edge pan goes only for an update whose
/// hand moved) handed `dragTo` the drag's update instead of its position,
/// and the body came to 39 tokens, under the 40 a body is measured from
/// (71% alike still). A body that shrinks under the floor leaves the count
/// as one that is shared does.
///
/// 241 → 237 (2026-12-04, near-miss-copies-in-the-timeline-and-conte ①).
/// 🔬`near_clones.dart --top 1000` on the lane over master (`77304894d`):
/// four gone, none added —
///
///       TrackFrameAxis.cutBlockAt          storyboard_panel _cutEntryAt
///       TrackFrameAxis.ownerOf             TrackFrameAxis.cutBlockAt
///       TrackFrameAxis.ownerOf             storyboard_panel _cutEntryAt
///       resolvePlaybackPosition            resolveTrackStackPositions
///
/// merged: 「which cut is on this frame」 is one walk now
/// (`entryLaying`, `StoryboardTimelineLayoutEntry.lays`) — the snap's cut
/// blocks, the storyboard's V and conte rows, playback's position and its
/// two seeks each walked the entries for it. `ownerOf` stays its own: a
/// gap frame is the cut before's runway there, not nobody's.
///
/// 237 → 236 (same day, the same card's ③): one gone, none added —
///
///       Standing._homeOf                   TrackSeDisplay.trackSeAnywhere
///
/// `_homeOf` asks the project's one find of where a layer lives
/// (`cutIdOfLayer`, `cutPositionOf`) instead of walking the tracks for it;
/// `trackSeAnywhere` finds a track's own row, another question.
///
/// 236 → 231 (same day, the same card's twins). 🔬`near_clones.dart
/// --top 1000` on the lane over master (`880c9c149`, again over
/// `5befbcd48`): five gone, none added —
///
///       _TimelineFrameRangeGestureLayerState  _TimelineLaneRangeGesture-
///         ._updateDrag · ._finishDrag · .dispose  LayerState, the same three
///       _LayerTimelineGridState               _XSheetTimelineGridState
///         .didUpdateWidget                      .didUpdateWidget
///       _LayerTimelineGridState               _XSheetGridReveal
///         ._handlePlaybackPage                  .handlePlaybackPage
///
/// merged: a range drag's step, its end and its retirement are the shared
/// first step's (`_RangeDragFirstStep`) for the cell band and the lane
/// band alike; and a grid's scroll to its cursor — a selection brought
/// back, a playing playhead's page — is one `TimelineGridReveal` for the
/// timeline and the x-sheet, asked of each one's own axes.
///
/// 231 → 229 (same day, the same card's ④). 🔬`near_clones.dart --top
/// 1000` on the lane over master (`880c9c149`, again over `700d22751`):
/// two gone, none added —
///
///       _StoryboardRailRows._conteRowsFor  _StoryboardRailRows._seRowsFor
///       _StoryboardRailRows._followingCamera
///                                          _StoryboardRailRows._onTheReaches
///
/// merged: a rail row's unit — its label, its lanes' labels under it while
/// twirled open — is laid by one `_labelUnit` for the camera, a conte seat
/// and an S slot; and a part of the rail that rebuilds with its piece of
/// the drag in flight asks one `_asTheDragShows`.
///
/// 229 → 228 (same day, the same card's ④, the heads). 🔬`near_clones.dart
/// --top 1000` on the lane over master (`880c9c149`, again over
/// `b5f939ca7`): one gone, none added —
///
///       _StoryboardRowsAndLabels._cameraLabelOf
///                                          _StoryboardRowsAndLabels._conteHead
///
/// merged: the eight verbs every rail head carries are handed as one
/// (`_RailHeadVerbs`) to the transition row's, the camera row's, a conte
/// row's and an S row's heads. `cameraLabelRow` and `transitionLabelRow`
/// stay listed: both already ask the one `_keptSelectOnly`, and what is
/// left alike is the call to it.
///
/// 228 → 208 (same day, card near-miss-copies-with-no-single-owner). 🔬
/// `near_clones.dart --top 1000` on the lane over master (`880c9c149`, again
/// over `201116d5b`): twenty gone, none added — lists and a map compared by
/// a hand-written walk (`_same`, `_sameIds`, `_sameBlocks`, `_sameTimeline`
/// onto `listsMatch` · `listEquals` · `mapEquals`: ten pairs, with the byte
/// checks and the run pass they had looked like), a layer and a folder
/// found by id by hand (`attachedBaseOf`, `folderById`,
/// `PixelVerbs._standingLayer`, `isSyncedAttachedLayerId`, `ridesTheConte`,
/// `cutGlobalStartFrameIn` onto `LayerStackQueries.byId` ·
/// `Layer.frameById`: eight), the first free numbered name
/// (`freeCustomId`, `nextFolderName` onto `firstUnusedName`), and the
/// transports under a run (the export preview's and the media viewer's
/// `_player` onto `MediaRun.transportBar`). The five pairs read as one
/// algorithm with no third carry a ⛔SECOND comment where they stand.
///
/// 208 → 209 (same day, I-190-Q8 「타일마다 전부 따로」). 🔬`near_clones.dart
/// --top 1000` on the lane over master (`500425a44`): one added, none
/// gone —
///
///       ExportCelNaming.withPrefix  PerTile.withTile (72%)
///
/// read: one law — a map writes down only what differs from its default,
/// so the default has one spelling — with the default the kind's own in
/// the one and one value for every tile in the other. Two, so not merged
/// (3의 규칙, CLAUDE.md 절대명령 1): each carries a ⛔SECOND comment where
/// it stands, and a third writer of such a map merges the three.
///
/// 209 → 211 (2026-12-05, I-185 — a drawing's head mark, 「그림마다」).
/// 🔬`near_clones.dart --top 400` on the lane over master (`2fa1ef895`):
/// two added, none gone —
///
///       _withNoMarks  _spansOnTheirBlocks (85%)
///       HeadRingOps.headRing  InbetweenMarkOps.inbetweenMark (73%)
///
/// read: the first is one walk — a field put down off a row's blocks and
/// its drawings, the row itself where none held one — now that a row with
/// no marks puts down its drawings' head marks too; the second writes a
/// mark's box into the device pixels with mark 1 the grid's stadium ring,
/// and the two part at mark 2 and at how round a stadium may go. Two each,
/// so not merged (3의 규칙): each carries a ⛔SECOND comment where it
/// stands.
///
/// 211 → 213 (2026-12-05, I-186 the block markers). 🔬`near_clones.dart
/// --top 1000` on the lane over master (`7a0265e40`), the lane rebased on
/// it: one gone, three added —
///
///       ExportCelNaming.withPrefix  PerTile.withTile                gone
///       _TimelineMarks.toggleMarkForLayer
///                                   _TimelineMarks.toggleMarkerForLayer
///       FrameVerbs.canCreateDrawingAtCurrentFrame
///                                   LayerMarks.markerCellAtCurrentFrame
///       FrameVerbs.canRenameFrameAtCurrentFrame
///                                   LayerMarks.markerCellAtCurrentFrame
///
/// merged: the third and fourth writers of a sparse map came — a block's
/// dots and its markers — so the four are one `sparseMapWith`. read: the
/// last two share the session's idiom — the active row, refused where it
/// takes no such thing, then asked at the playhead — and not an algorithm:
/// the two gates ask the controller whether a cel can be made or renamed
/// there, the marker's place answers where the row's own cell is. The
/// two toggles are one press — the edit frame gated, what it holds read,
/// the band's write over the one cell (the mark's since I-185, the
/// marker's with it): two, so not merged (3의 규칙) — each carries a
/// ⛔SECOND comment where it stands.
///
/// 213 → 214 (2026-12-08, F-655 the debug window's caught errors). 🔬
/// `near_clones.dart --top 1000` on the lane over master (`334802372`):
/// none gone, one added —
///
///       CaughtErrors.install  EngineRefusals.install            (90%)
///
/// read: one algorithm — the two doors an error comes through
/// (`FlutterError.onError`, `PlatformDispatcher.instance.onError`) each
/// wrapped, what it held still told — written for a second listener. Two,
//// so not merged (3의 규칙): each carries a ⛔SECOND comment where it
/// stands, and a third merges the three.
///
/// 214 → 215 (2026-12-08, F-667 a big row's blocks wear the cut block's
/// hover). 🔬`near_clones.dart --top 1000` on the lane over master
/// (`fd3e70917`), the lane rebased on it: none gone, one added —
///
///       _StoryboardConteRow._blockAt  TimelineFrameCellsRow._blockAt (80%)
///
/// read: one algorithm — the row's block whose frames hold the pointer's
/// frame, by its start, over `timelineRowBlocks` — each row reading the
/// frame its own way (the timeline's geometry cell, the conte's x). Two,
/// so not merged (3의 규칙): each carries a ⛔SECOND comment where it
/// stands, and a third asker merges the three beside `timelineRowBlocks`.
///
/// 215 → 216 (2026-12-08, I-186-Q4 a synced row's own block markers). 🔬
/// `near_clones.dart --top 1000` on the lane over master (`97cc3fc7c`),
/// the lane rebased on it: none gone, one added —
///
///       TimelineExposure.markersFromJson
///                           TimelineExposure.mirrorMarkersFromJson
///
/// read: the JSON idiom — a list under a key folded into a map by a field
/// of each entry, as `breakdownMarksFromJson` beside them — and not an
/// algorithm: the one keys a block's markers by their frame, the other
/// keys the synced rows by the cel each shows, and its value IS the first
/// reader, called. Nothing is left to share but the fold's two braces.
///
/// 216 → 212 (2026-12-08, I-186-Q2 the transition row's spans take block
/// markers). 🔬`near_clones.dart --top 1000` on the lane over master
/// (`d906c9a12`): four gone, none added — the mark's and the marker's
/// presses (`toggleMarkForLayer | toggleMarkerForLayer`, as at 80 → 79
/// above); the block's two marker readers (`markersFromJson |
/// mirrorMarkersFromJson`, 215 → 216's idiom), the first now the marker's
/// one reader called (`BlockMarker.cellsFromJson`); and the marker window's
/// cell beside the frame verbs' two gates (`markerCellAtCurrentFrame |
/// canCreateDrawingAtCurrentFrame`, `| canRenameFrameAtCurrentFrame`), the
/// cell read on the row's own axis now (`LayerMarks._onRowOwnAxis`).
///
/// 212 → 211 (2026-12-09, alt-press-where-the-hand-is: a held key's
/// eyedropper taken at a press). 🔬`near_clones.dart --top 1000` on the
/// lane over master (`040781131`): none added, one gone —
///
///       _CanvasPanelMappedButtons.move  _CanvasPanelMappedButtons.up (71%)
///
/// read: no algorithm between them — the one samples a held pick along a
/// drag, the other lets it go —, alike by the guard each opened with (the
/// contact pick of this pointer); each now asks it of the key's press too,
/// in its own pattern.
///
/// 211 → 212 (2026-12-09, I-202 a marker's own window and menu). 🔬
/// `near_clones.dart --top 1000` on the lane over master (`4bcf88fde`):
/// none gone, one added —
///
///       Instructions.removeInstructionEventAt
///                           LayerMarks.setMarkerAt
///
/// read: a session verb's idiom — find the cell or stop, one controller
/// write, one notify — and not an algorithm: the one deletes the direction
/// block covering the frame (`_directionBlockAt`), the other puts a marker,
/// or none, on the row's own axis (`_onRowOwnAxis`). Nothing is left to
/// share but the guard and the notify.
///
/// 212 → 210 (2026-12-09, the-pen-poll-ticks-while-the-app-idles: the HID
/// report comes with its own age). 🔬`near_clones.dart --top 1000` on the
/// lane over master (`d53977f1c`): two gone, none added — the raw pen's
/// `_freshState` beside the Wintab service's `freshPacket` and the channel
/// service's `freshContactPressure`: each judged a report by the app's
/// clock against when the app first saw it. The raw pen's is judged by how
/// long ago the native side heard it now; the other two stamp what reaches
/// the app as it does — Wintab's on the tick that drains its queue, the
/// channel's as its stream delivers.
///
/// 210 → 209 (2026-12-09, a-cut-change-remounts-every-timeline-row ②b,
/// an absent plane's checker laid on a screen shown as a stack — 214 → 213
/// on its own base 2026-12-08, rebased over the entries above). 🔬
/// `near_clones.dart --top 1000` on the lane over its base: one gone, none
/// added —
///
///       _checkerTile  _checkerTile  (fill_range_mark · paper_background, 73%)
///
/// read: one algorithm, the tile Flutter repeats for a checker; the stack's
/// checker (`StackChecker`) made it three, and the two tiles are one
/// (`checkerTile`, raster_picture.dart). The shaders over them stay two
/// (⛔SECOND at each).
///
/// 209 → 208 (2026-12-09, block-markers-5: the conte panel's rows wear
/// their block markers — 210 → 209 on its own base, rebased over the entry
/// above). 🔬`near_clones.dart --top 1000` on the lane over master
/// (`2ed14f2a9`): one gone, none added — 211 → 212's pair
/// (`Instructions.removeInstructionEventAt | LayerMarks.setMarkerAt`): a
/// panel's marker write left `LayerMarks` for `PanelBlockMarkers`, which
/// asks the panel where its press stands before it writes.
///
/// 208 → 207 (2026-12-09, lru-moves-a-hit-in-place): 🔬`near_clones.dart
/// --top 1000` on the lane over master (`4d735106c`): one gone, none added
/// — `Lru.use | Lru.take`: a use took its entry out of the map as a take
/// does, and now moves it along the entries' own chain.
///
/// 207 → 208 (2026-12-10, I-197 the paper fitting window): 🔬`near_clones
/// .dart --top 1000` on the lane over its base (`0ac933fc4`): none gone,
/// one added — `SheetFormFitHandle._onScreen | _onPaper` (84%). Read: a
/// mapping and its inverse through the view — millimetres on the paper to
/// the screen (`canvasToViewport`) and back (`viewportToCanvas`) — as
/// `viewportTransformMatrix` and its inverse are, counted among the 207; one
/// body cannot be both, and what they share is the paper's pixels a
/// millimetre.
///
/// 208 → 207 (2026-12-10, I-197 the paper's header): 🔬`near_clones.dart
/// --top 1000` on the lane over its base (`04b6250b9`): one gone, none
/// added — the entry above's `SheetFormFitHandle._onScreen | _onPaper`:
/// the grips' mapping onto the screen and the lines painter's are one
/// (`_shownAt`), which left the grip's too short to count.
///
/// 207 → 206 (2026-12-10, frame-cells-hover — I-211-Q1). 🔬`near_clones.dart
/// --top 1000` on the lane over master (`34665ef1f`): one gone, none added
/// — `_StoryboardConteRow._blockAt | TimelineFrameCellsRow._blockAt` (80%):
/// each big row asked which of its blocks the pointer was over for a hover
/// of its own; the frame area's one hover answers both rows now.
///
/// 206 → 205 (2026-12-10, unknown-rows: a row of a kind this build has no
/// word for kept as a warning row — card
/// files-open-across-versions-from-the-public-release -Q5). 🔬
/// `near_clones.dart --top 1000` on the lane over its base (`67ac487d6`):
/// one gone, none added — `CutVerbs.convertToLinkedCutPreview |
/// CutVerbs.convertActiveCutToLinked`: the convert and its work ahead
/// refuse a cut holding such a row before they link; the preview asks
/// nothing of the rows, its window refusing before it opens.
///
/// 205 → 204 (2026-12-11, sheet-words-measured-once — card
/// the-sheet-lays-its-own-words-every-paint). 🔬`near_clones.dart --top
/// 1000` on the lane over master (`7f07c3d1f`): one gone, none added —
/// `_SheetTextEditLayerState._paragraphOf | _wordsWidth` (76%): the field
/// and the printer each laid a word out afresh to measure it; both ask the
/// one glyph cache now.
///
/// 204 → 205 (2026-12-12, brush-readers-drop-settings-the-app-has).
/// 🔬`near_clones.dart --top 1000` on the lane over master (`fcb6b5b84`):
/// none gone, one added — `_textureModeOf | _textureModeOf` (abr_decoder ·
/// sut_decoder, 78%), the clone the candidates' ledger names at 79 → 80,
/// not merged by the rule of three.
///
/// 205 → 204 (2026-12-12, media-pool-folders — card I-221). 🔬
/// `near_clones.dart --top 1000` on the lane over master (`3f5d43878`):
/// one gone, none added — `MediaPool.renameMediaAsset |
/// MediaPool.editMediaPreset`: each mapped the pool's files to change the
/// one at a path; both hand their edit to `_editAsset` now, which maps with
/// the one `mappedOrSame`.
///
/// 204 → 203 (2026-12-12, a-camera-frame-shows-nothing-past-it — F-695).
/// 🔬`near_clones.dart --top 1000` on the lane over its base (`10b01c524`):
/// one gone, none added — `rectOutwardOnGrid | _tilesMet` (70%): the snap
/// out and the new snap in read one grid (`_onGrid`).
///
/// 203 → 204 (2026-12-13, sync-name-and-swap — I-222). 🔬`near_clones.dart
/// --top 400` on the lane over its base (`e539463cc`): none gone, one added
/// — `readMediaAgain | swapReferenceRows` (71%): a press on reference rows
/// behind the wait window as one undo step, the files its rows refused
/// said in one notice. The drop's swap (`_swapReference`, under the
/// threshold) moved out to be the popover's as well and now takes every
/// row of the press. Read: one shape, two doors — not merged by the rule
/// of three; the rasterize's press keeps a line and a window of its own.
/// 🔬Sharing only the notice left them 73% alike.
///
/// 204 → 205 (2026-12-13, the-shortcut-window-reads-like-the-pros — Q5 a).
/// 🔬`near_clones.dart --top 400` on the lane over master (`ed3fc887b`):
/// none gone, one added — `_headerBoxes | _boardSwitch` (73%, the
/// timesheet format window · the shortcut window): a pill per value of an
/// enum, the one picked lit. Read: the shape `PillStrip` asks of every
/// caller — the strip is the one algorithm, each caller names its values
/// and what a press sets; not merged by the rule of three.
///
/// 205 → 204 (2026-12-13, jis-symbol-keys — card
/// on-windows-a-jis-symbol-key-is-named-by-its-us-twin). 🔬`near_clones.dart
/// --top 400` on the lane over its base (`3da1cc458`): one gone, none added
/// — `_headerBoxes | _boardSwitch`: a board switched to lets the drawing's
/// reading go too, now that the keys are read on the board drawn.
///
/// 204 → 203 (2026-12-14, conte-paper-scans-every-cut-for-each-picture).
/// 🔬`near_clones.dart --top 400` on the lane over master (`618bf6a08`):
/// one gone, none added — `ExportDialogState._conteCutById |
/// ProjectAudio.projectHasAnyAudio` (72%): the export's conte cells found
/// their cut by a walk of the tracks' cuts by hand, and ask the one walk
/// (`cutPositionOnCurrentTimeline`) now.
///
/// 203 → 202 (2026-12-14, the-shortcut-window-shows-each-actions-icon).
/// 🔬`near_clones.dart --top 400` on the lane over master (`a7899ec6d`):
/// one gone, none added — `_addEffectItem | _addAppFxPresetItem`
/// (timeline_bar_menus.dart): both spelled the one effect glyph, and each
/// reads its action's face from the one 「동작 → 아이콘」 table now. Read:
/// the alikeness fell below the line, nothing was merged — the two rows
/// are `PanelFlyoutItem`'s shape, each with its own words and verb.
///
/// 202 → 203 (2026-12-14, conte-paper-follows-the-active-cut-and-the-
/// playhead — Q1 · Q2). 🔬`near_clones.dart --top 400` on the lane over
/// master (`f352aed28`): none gone, one added —
/// `_OnWhatItShowsState.didUpdateWidget |
/// _SheetPlayheadFollowState.didUpdateWidget` (70%): a state that takes a
/// token off what it hears at mount, and hears — and takes it — again
/// when it is handed another source. Read: one shape, two doors (the
/// transport row rebuilds on it, the sheet turns its page) and no helper
/// of the shape anywhere — not merged by the rule of three.
///
/// 203 → 202 (2026-12-16, timesheet-export-words-are-flutters, folded).
/// 🔬`near_clones.dart --top 400` on the lane over master (`b3d6b4b3c`):
/// one gone, none added — `SheetLinePlace.paint | paintScaledText`
/// (76%): a sheet line set its scale out again, the paper's way of setting
/// a word narrow; it calls that way now.
///
/// 202 → 203 (2026-12-16, a-cel-read-says-busy-or-gone). 🔬`near_clones.dart
/// --top 400` on the lane over its base (`5be75aa56`): none gone, one
/// added — `BusyFile.retried | BusyFile.retriedAwaited`: the one law for a
/// file held this moment (four tries, 80 ms apart). Read: the try and its
/// question — tried again or thrown — are one (`BusyFile._answer`); what
/// is left is the loop's wait, a sleep where the caller cannot hand the
/// wait over (a save's walk of its cels, its swap) and an await where it
/// can (the hand's read again, 관제 ②) — one function cannot be both.
/// The pair is `BusyFile._slept | BusyFile.retriedAwaited` since
/// a-gone-file-is-read-once (2026-12-16) gave the swap a door of its own
/// and every read the one judgment (`BusyFile.stands`): 203 measured again.
///
/// 203 → 201 (2026-12-16, brush-textures-ready-before-first-dab).
/// 🔬`near_clones.dart --top 400` on the lane over its base (`3b7428c1d`),
/// and 201 again rebased over the line above (`59b8aad4f`) and over
/// a-gone-file-is-read-once (`948a4e60d`): two gone, none added —
/// `BrushTipMask.alphaOnUnit | int16PcmOf` and
/// `BrushTipMask.alphaOnUnit | audioBusToFloat`: a mask's alphas went to
/// the engine read on 0..1 by hand, eight bytes for each of its own; the
/// engine takes its bytes as they are now (`GpuDabTexture`), and the read
/// by hand is gone.
///
/// 201 → 202 (2026-12-16, I-224 fx-presets-window). 🔬`near_clones.dart
/// --top 400` on the lane over master (`4801302d3`): none gone, one added
/// — `bringFxPresetFile | bringSheetFormFile` (75%): a library file read
/// or refused with the refusal's words, kept, and what it added said.
/// Read: one shape, two libraries (the papers' keep fits a picture, the
/// presets' does not) — not merged by the rule of three. The step that
/// reads a picked file for either was already one, and both windows call
/// it now (`OpenedFilesDoor.bringGranted`).
///
/// 202 → 201 (2026-12-17, tip-reads-leave-the-cpu). 🔬`near_clones.dart
/// --top 400` on the lane over master (`4be571206`): one gone, none added
/// — `evenedLaid | RoundTipProfile.readAt` (70%): two reads of a table
/// between its entries. The profile's went with the CPU's read of a tip,
/// which only tests read once the brush swatch was laid on the engine;
/// the engine reads the tables (dab.wgsl `dab_entry`). The evening
/// table's stays — the ground's mixing reads it.
///
/// 201 → 200 (2026-12-19, bar-writing-in-plain-inks). 🔬`near_clones.dart
/// --top 400` on the lane over master (`2c5f56698`): one gone, none added
/// — `RenderIconButtonPressFace.performLayout |
/// _RenderWritingBox.performLayout` (72%): a box that lays one child out
/// and stands it. A bar's writing is set once for each stretch of its
/// ground now, so its box lays out as many.
///
/// 200 → 197 (2026-12-19, text-plates-land-no-wait). 🔬`near_clones.dart
/// --top 400` on the lane over master (`1b6f86a16`): three gone, none
/// added — `stampLaidOver`, `celTilesWithPlatesLaid` and
/// `celSurfaceWithTextsLaid`, each beside its `…OnceTold` (85–89%): a
/// text's plate goes on its way with no wait for the GPU, so the door told
/// later, which a hand's preview alone asked, went.
///
/// 197 → 196 (2026-12-19, mask-fx). 🔬`near_clones.dart --top 400` on the
/// lane over the matte's: one gone, none added — `_sameLengths |
/// _sameValue` (84%): two lists told alike entry by entry. The After
/// Effects script's is Flutter's own `listEquals`, as a mask's is.
///
/// 196 → 195 (2026-12-20, clip-pictures-go-by-rows). 🔬`near_clones.dart
/// --top 400` on the lane over master (`c55d81b4e`): one gone, none added
/// — `applyMaskToAlpha | eachRgbaRow` (71%): a mask's bake over a picture
/// held whole. No picture a file holds is held whole any more, so the bake
/// is a row's alone (`applyMaskToAlphaRow`).
///
/// 195 → 190 (2026-12-20, directory-without-cels). 🔬`near_clones.dart
/// --top 400` on the lane over master (`ce41a92f1`): six gone, one added —
/// `looksLikeConform`, `_startsLikePng` and `looksLikePsdBytes`, each beside
/// the other two and beside `listsMatch` (73–88%), ask `bytesAreAt` now; it
/// is the one added, beside `listsMatch` (75%): two lists equal throughout
/// is another question than one standing in the other at a place.
///
/// 190 → 189 (2026-12-20, a-row-shows-in-one-colour). 🔬`near_clones.dart
/// --top 1000` on the lane over master (`89870d90a`): one gone, none added
/// — `fxPresetShelf | sheetFormShelf` (70%): an fx preset's and a layer
/// colour's kinds go out and come in through the one window's doors, so
/// what each shelf still says is its own library and its own words.
/// 189 → 188 (2026-12-21, clip-studios-ten-papers). 🔬`near_clones.dart
/// --top 1000` on the lane over master (`7c14b9f39`): one gone, none
/// added — `_textureModeOf | _textureModeOf` (78%), the Photoshop
/// reader's and the Clip Studio one's. Clip Studio's ways of a paper are
/// the app's own by number now, and Photoshop's say which of them were not
/// compared, so the two are no more alike; both keep their ⛔SECOND
/// comment, the law being one still.
///
/// 188 → 189 (2026-12-21, photoshops-ways-of-a-paper). 🔬`near_clones.dart
/// --top 1000` on the lane over a-stroke-keeps-its-darkest-dab: that pair
/// again (81%) — all ten of Photoshop's ways are measured, so its reader
/// too is a table and a word for a mode it has not. ⛔Not merged, by the
/// rule of three, as their comments say.
///
/// 189 → 190 (2026-12-22, a-moved-row-takes-the-pen-anywhere). 🔬
/// `near_clones.dart --top 1000` on the lane over master: one added, none
/// gone — `RenderDrawThrough.hitTestChildren |
/// RenderShiftedChildHitTest.hitTestChildren` (73%): alike in shape, not
/// one algorithm — the shift hits its child through an offset where the
/// press lands, the draw-through through a matrix at the nearest point of
/// the child's box (F-737). Not shared.
///
/// 190 → 189 (2026-12-22, each-labels-short-form-and-suffix-are-set-from-
/// its-list). 🔬`near_clones.dart --top 1000` on the lane over master
/// (`385c2c390`): one gone, none added — `abbreviationFor | labelFor` of
/// the model's vocabulary: a label's short form asks the work's own words
/// first, which its whole name has none of.
///
/// 189 → 188 (2026-12-23, a-front-edge-sweeps-both-ways). 🔬
/// `near_clones.dart --top 2000` on the lane over master: one gone, none
/// added — `leadEdgeLayerForBlock | _leadEdgeRoom`: a lead edge sweeps
/// either way by one plan now (I-237), and what asked for a layer after it
/// is the packing alone (`packedLayerForBlock`), which asks no room.
///
/// 188 → 187 (2026-12-23, an-edge-in-hand-is-the-rows). 🔬
/// `near_clones.dart --top 2000` on the lane over master (`91dadeeba`):
/// one gone, none added — the pair 70 → 69 above tells of.
///
/// 187 → 186 (2026-12-23, a-correction-has-more-than-one-suffix). 🔬
/// `near_clones.dart --top 1000` on the lane over master (`91dadeeba`): one
/// gone, none added — `ReviseLetters.without | ReviseLetters.read` (72%): a
/// correction keeps a list of suffixes, so taking one from every list is no
/// longer shaped as finding whose one is.
///
/// 186 → 185 (2026-12-23, a-window-of-numbers-is-typed-into). 🔬
/// `near_clones.dart --top 1000` on the lane over master (`ecc693359`): one
/// gone, none added — `_CameraSizeDialogState.build |
/// _CanvasSizeDialogState.build` (81%): the two size windows are one
/// (`SizeWindow`).
///
/// 185 → 184 (2026-12-23, a-smooth-key-passes-at-one-speed). 🔬
/// `near_clones.dart --top 2000` on the lane over master (`3930452c7`): one
/// gone, none added — `_TrackTime.paceFrom | _TrackTime.wayFrom`: a roving
/// key has no pace of its own, and the pace asks that first.
///
/// 184 → 182 (2026-12-23, a-cut-row-burns-in-its-name-and-time). 🔬
/// `near_clones.dart --top 2000` on the lane over master: two gone, none
/// added — `updateTrackEffects | updateTrackDisplay` and the two commands'
/// `_currentOrder | _currentEffects`: a V row's lanes are written by one
/// verb and one command, its burn-in's with its chain's (I-234).
///
/// 182 → 181 (2026-12-24, a-cut-hand-walks-the-cuts-it-changed). 🔬
/// `near_clones.dart --top 2000` on the lane over master (`f45649d7e`): one
/// gone, none added — `ProjectRepository.removeCut |
/// ProjectRepository.deleteLayer` (72%): a cut goes in the one write that
/// closes its hole (`DeleteCutCommand`), and the repository takes none out.
///
/// 181 → 177 (2026-12-25, a-workers-file-lets-the-collector-go). 🔬
/// `near_clones.dart --top 2000` on the lane over master (`26266fc44`):
/// four gone, none added — `_FileWindowReader.readIntoSync | readInto`
/// (91%): a file is read one way (`AppFile`); `BrushTipLibraryService.
/// loadMask` beside each of `loadVersionedSettings` and its `…Sync` (78,
/// 71%): what a settings file still waits to be written is read first; and
/// `recordRecentProject | storeRecentProjects` (70%): the one asks the
/// other.
///
/// ⚠️177 → 178 (2026-12-27, the-open-holds-its-file). 🔬`near_clones.dart
/// --top 2000` on the lane over master (`27bcfd030`): one added, none gone —
/// `_FileWindowReader.readIntoSync | FileReaderApart.readInto`, the first of
/// the four above come back. What of a window lies inside its medium is one
/// function (`withinMedium`); what is left is 「to its place, and read」, by
/// `AppFile` on a worker, which waits, and by `dart:io` for the thread that
/// draws, which does not (`MediaReaderApart` has why): no one body is both
/// waited for and awaited.
///
/// 178 → 177 (2026-12-28, a-steadied-line-looks-draws-nothing). 🔬
/// `near_clones.dart --top 2000` on the lane over the tree 1119's lanes make
/// (`835dcd0bce`): one gone, none added — `_BrushEditOverlay.
/// _stepAtTheNextFrame | _BrushEditShapeShow._askFrame` (71%): a stroke's
/// next step asks only to look (`askOnlyToLook`), a shape's show asks for a
/// frame drawn.
///
/// 177 → 176 (2026-12-28, a-paper-tiles-by-its-own-sides). 🔬
/// `near_clones.dart --top 500` on the lane over master (`5c8dd393de`):
/// three gone, two added. Gone: Clip Studio's `_textureScaleOf` beside
/// `_textureDensityOf`, `_signedPercent` and `_percentRatio`: a paper's
/// scale is told by `brushPaperScale`, Photoshop's by the same. Added:
/// `coverageOverBlack` beside `audioBusToFloat` and `int16PcmOf` — the one
/// loop that three wrote each its own spreads a byte into a pixel's alpha,
/// those two scale a sample to another kind: alike in shape alone.
///
/// 176 → 175 (2026-12-30, the-layers-stand-in-a-panel). 🔬
/// `near_clones.dart --top 300` on the lane over its base (`e95ca983a7`):
/// one gone, none added — `TimelineLayerControlsRow._laneToggle | _fxSwitch`:
/// the twirl asks what a row has under it, which is its lanes or its cels.
///
/// 175 → 174 (2026-12-30, a-letter-says-how-a-row-goes-on): a third body
/// wrote one line of small quiet words, and the three are one `quietLine`.
///
/// 174 → 173 (2026-12-31, a-cels-layers-are-in-the-panel). 🔬
/// `near_clones.dart --top 400` on the lane over its base (`d0d52bcb1d`):
/// one gone, none added — `_layBlockPictures | layBakedPictures`: a merge
/// of blocks says of each cel which layers it is drawn with, and the two
/// are no longer alike enough to count. Nothing was shared for it.
///
/// 173 → 172 (2026-12-31, what-is-laid-over-comes-back). 🔬
/// `near_clones.dart --top 400` on the lane over its base (`a3e73f3433`):
/// one gone, none added — `CutVerbs.convertToLinkedCutPreview |
/// convertActiveCutToLinkedAhead`: the window says what is replaced from
/// the pictures it has to read, which the way ahead of it does not.
///
/// 172 → 171 (2026-12-31, a-lasso-grows-by-its-end). 🔬
/// `near_clones.dart --top 400` on the lane over its base (`ada0806092`):
/// one gone, none added — `_checkerShader | _checkerPaint`: the ants' tile
/// is the third repeated so, and the three are one `RepeatedTile`.
///
/// 171 → 170 (2026-12-31, a-cels-layers-are-kept-as-a-preset). 🔬
/// `near_clones.dart --top 400` on the lane over its base (`5f78e99636`):
/// one gone, none added — `rowPoseSpace | rowWearsBaseComposite`: a third
/// asked which cut holds a row's write, and the three ask one
/// `cutHoldingTheWriteOf`.
///
/// 170 → 169 (2027-01-01, a-linked-cel-trades-once). 🔬
/// `near_clones.dart --top 400` on the lane over its base (`9bb1c31d14`):
/// one gone, none added — `celBankLanesOf | attachedMirrorGroupOf`: the
/// bank names the rows linked with its own, and not their lanes alone.
///
/// 169 → 168 (2027-01-01, a-cel-shown-beside-stays-in-its-bank). 🔬
/// `near_clones.dart --top 400` on the lane over its base (`eb58271b67`):
/// one gone, none added — `linkedBeyondItsSync | linkMirrorTargets`: the
/// first answers a row linked with none before it asks its sync's.
///
/// 168 → 166 (2026-12-31, a-sheet-takes-every-tool). 🔬`near_clones.dart
/// --top 400` on the lane over master (`6182df069f`): two gone, none added.
/// `_landTraced | _showTraced`: what an outline becomes on a cel is worked
/// out once for both (`_tracedOn`), and what is left of each lands it or
/// shows it. `_SheetInkLayerState.didChangeDependencies` beside
/// `_LayerRowDragTargetState`'s: a third widget followed what stands over
/// it, and the three are one `followed`. (`_landedOn | _landedOnceTold`
/// moved file and is the pair it was.)
///
/// 166 → 165 (2027-01-02, a-linked-cuts-movie-bakes). 🔬
/// `near_clones.dart --top 1000` on the lane over its base (`0a48660785`):
/// one gone, none added — `_blockMoveLattice | _onionSweepLayers`: the
/// lattice asks whose blocks change rows, and not whose move.
///
/// 165 → 164 (2027-01-02, every-picture-picked-is-copied). 🔬`near_clones.dart
/// --top 400` on the whole line over its base (`f0e900b3b5`): one gone, none
/// added — `_takeOffTheCel` of the canvas and of the pixel verbs: a cel is
/// taken off for a copy in one place.
///
/// 163 → 162 (2027-01-02, small-pictures-by-composite). 🔬`near_clones.dart
/// --top 400` on the lane over its base (`4718b207ea`): one gone, none added
/// — `_timelineDigest` of a cut's small pictures, which an import's warning
/// read like: what a picture shows is told by its composite.
void _nearMissCopiesHoldTheirCeiling() {
  const ceiling = 162;

  test(
    'near-miss copies across bodies do not grow past their count',
    () {
      final hits = nearCloneCandidates(_bodies);
      expectUnderCeiling(
        hits.length,
        ceiling,
        what: 'near-miss copies went',
        grew:
            'a body was pasted and changed instead of shared — name the pair '
            'near_clones.dart lists over master here, with what the reading '
            'found; the most alike now:\n'
            '${hits.take(12).map((h) => h.describe()).join('\n')}',
      );
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
