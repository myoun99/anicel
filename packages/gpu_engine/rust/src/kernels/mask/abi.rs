//! The selection's mask, made where it is read (gpu-int-spec-canvas 1b S1 ·
//! S2): the app hands a selection's steps as it holds them, spelled as a
//! program ([`gpu_engine_selection_mask_new`]), with the tool's knobs and
//! the box to make it over, and keeps the plane it is given (`MaskPlane`)
//! for the verbs that read a selection on the GPU. ↩️The app made these
//! bytes itself — `buildSelectionMask`, at every move of a stroke under a
//! selection — and handed them up (`gpu_engine_mask_new`).

#[cfg(test)]
#[path = "abi_tests.rs"]
mod tests;

use super::contours::{RunContours, runs_hold, walked};
use super::plate::{MaskPlate, MaskPlates};
use super::region::{Combine, Operand, RegionMask, Step};
use super::runs::{MaskRuns, SelectionRuns};
use super::within::MaskWithin;
use super::{Finish, Mask, MaskBox, MaskPasses, Part};
use crate::device::{Engine, Sent, hands_bytes, let_go, let_go_bytes, on_thread_of};
use crate::kernels::dab::abi::{reported, told_body};
use crate::fail;
use crate::kernels::composite::abi::MaskPlane;
use crate::kernels::effects::blur::TileRect;
use crate::kernels::pool::{Cel, Pool, Writing};
use crate::kernels::write::Change;
use crate::told::Listener;

/// The selection's passes — its hard mask's and its finishing's — and the
/// picture of a mask drawn on a row, which is laid from the same bits,
/// compiled together: what the app compiles once.
pub struct SelectionMasks {
    region: RegionMask,
    passes: MaskPasses,
    within: MaskWithin,
    runs: MaskRuns,
    plates: MaskPlates,
}

/// The selection's kernels, compiled.
///
/// # Safety
/// `engine` is live; the kernels are freed before it.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_selection_masks_new(
    engine: *const Engine,
) -> *mut SelectionMasks {
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine };
    engine.on_thread(|| {
        let (region, passes) = (RegionMask::new(engine), MaskPasses::new(engine));
        let (within, runs) = (MaskWithin::new(engine), MaskRuns::new(engine));
        let plates = MaskPlates::new(engine);
        engine.hands(SelectionMasks { region, passes, within, runs, plates })
    })
}

/// # Safety
/// `masks` came from `gpu_engine_selection_masks_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_selection_masks_free(masks: *mut SelectionMasks) {
    // SAFETY: see the function's contract.
    unsafe { let_go(masks) };
}

/// The bytes `masks` keeps between its folds: the bit planes a selection
/// is folded in (`RegionMask`).
///
/// # Safety
/// `masks` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_selection_masks_bytes(masks: *const SelectionMasks) -> u64 {
    // SAFETY: see the function's contract.
    unsafe { &*masks }.region.kept_bytes()
}

/// Lets go of what `masks` keeps between its folds.
///
/// # Safety
/// `masks` is live.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_selection_masks_let_go(masks: *const SelectionMasks) {
    // SAFETY: see the function's contract.
    unsafe { on_thread_of(masks, || (*masks).region.let_go()) };
}

/// The mask of the selection `program` spells over `points` ([`steps_of`])
/// on the pixel box `width` × `height` whose top-left pixel is (`x`, `y`),
/// finished by the knobs `grow`, `feather` and `anti_alias`, kept as a
/// plane for the app. The work is submitted, and what reads the plane
/// after it reads it done: no one waits. Null where the program does not spell a selection or a box
/// or point lies past the reach; see the last error.
///
/// # Safety
/// `masks` and `engine` are live, the masks compiled on `engine`;
/// `program` holds `program_length` words and `points` `points_length`.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_selection_mask_new(
    masks: *const SelectionMasks,
    engine: *const Engine,
    program: *const u32,
    program_length: usize,
    points: *const f64,
    points_length: usize,
    x: i32,
    y: i32,
    width: u32,
    height: u32,
    grow: i32,
    feather: f64,
    anti_alias: bool,
) -> *mut MaskPlane {
    // SAFETY: see the function's contract.
    let (masks, engine, program, points) = unsafe {
        (
            &*masks,
            &*engine,
            std::slice::from_raw_parts(program, program_length),
            std::slice::from_raw_parts(points, points_length),
        )
    };
    let size = MaskBox { width, height };
    let finish = Finish { grow, feather, anti_alias };
    engine.on_thread(|| match masked(masks, engine, program, points, (x, y), size, finish) {
        Some(plane) => MaskPlane::kept(engine, plane, (x, y), size),
        None => std::ptr::null_mut(),
    })
}

/// `mask` cut by the selection `by` (within.wgsl) — a fill's range as its
/// mark shows it under a selection: a new plane over `mask`'s box, whole
/// where both hold any of the pixel and 0 elsewhere, kept for the app. The
/// work is submitted, and what reads the plane after it reads it done.
/// Null where either holds less than its box or a plane is past a
/// binding; see the last error.
///
/// # Safety
/// `masks` and `engine` are live, the masks compiled on `engine`, and
/// `mask` and `by` are live planes made on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_selection_mask_cut(
    masks: *const SelectionMasks,
    engine: *const Engine,
    mask: *const MaskPlane,
    by: *const MaskPlane,
) -> *mut MaskPlane {
    // SAFETY: see the function's contract.
    let (masks, engine, mask, by) = unsafe { (&*masks, &*engine, (*mask).mask(), (*by).mask()) };
    engine.on_thread(|| match masks.within.cut(engine, &mask, &by) {
        Some(plane) => MaskPlane::kept(engine, plane, mask.at, mask.size),
        None => std::ptr::null_mut(),
    })
}

/// The window of `mask` over the pixel box `width` × `height` whose
/// top-left pixel is (`x`, `y`) — canvas pixels, a part of the mask's own
/// box — as a plane of its own, kept for the app: the mask's bytes there,
/// cut by the pass an area's pieces are cut by ([`MaskPasses::crop`]). What
/// a verb reads of a selection where it reads a part of it — a lift over
/// the ink its tiles hold, which gathers over its mask's box
/// (`cel_pixel::lift`), not over the selection's whole one. The work is
/// submitted, and what reads the plane after it reads it done: no one
/// waits. Null where the window holds no pixel or is no part of the
/// mask's box; see the last error.
///
/// 🗣️관제 2026-12-01 09:39 (card a-transform-drag-reads-the-whole-
/// selection-box ③′): 「선택 마스크의 창을 내는 ABI 문 하나」 — 🔬a lift
/// told with no wait gathered over the selection's whole box, a picture
/// its size, where the ink it took lay in a corner of it.
///
/// # Safety
/// `masks` and `engine` are live, the masks compiled on `engine`, and
/// `mask` is a live plane made on `engine`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_selection_mask_window(
    masks: *const SelectionMasks,
    engine: *const Engine,
    mask: *const MaskPlane,
    x: i32,
    y: i32,
    width: i32,
    height: i32,
) -> *mut MaskPlane {
    // SAFETY: see the function's contract.
    let (masks, engine, mask) = unsafe { (&*masks, &*engine, (*mask).mask()) };
    engine.on_thread(|| match window(masks, engine, &mask, [x, y, width, height]) {
        Some((plane, size)) => MaskPlane::kept(engine, plane, (x, y), size),
        None => std::ptr::null_mut(),
    })
}

/// [`gpu_engine_selection_mask_window`]'s plane and the box it holds:
/// `part` — left, top, width and height, canvas pixels — of `mask`.
fn window(
    masks: &SelectionMasks,
    engine: &Engine,
    mask: &Mask<'_>,
    part: [i32; 4],
) -> Option<(wgpu::Buffer, MaskBox)> {
    let parts = parts_of(&part, mask.at)?;
    let plane = masks.passes.crop(engine, mask.plane, mask.size, &parts)?.pop()?;
    Some((plane, parts[0].size()))
}

/// The AREA `program` spells over `points` ([`steps_of`]) on the pixel box
/// `width` × `height` whose top-left pixel is (`x`, `y`) — its hard mask,
/// finished as a fill finishes what it flooded ([`MaskPasses::fill`]:
/// grown `expand` generations, softened past its outline where
/// `anti_alias`) — over the `count` parts of the box `parts` names, and cut
/// into a plane for each, kept for the app, written in their order to
/// `planes`. A part is its left, top, width and height, canvas pixels: a
/// run of the tiles the area reaches, which the app lays as a stamp's
/// coverage (`regionFillPieces`), or the box whole, which it reads
/// (`regionFillRange`). The work is submitted, and what reads a plane after
/// it reads it done: no one waits. False where the program does not spell
/// a selection, a box or point lies past the reach, or a part holds no
/// pixel or lies past the box; see the last error.
///
/// 🚨★★★FINISHED ONLY WHERE IT REACHES (board `an-area-dab-costs-its-box`,
/// and `an-areas-finish-is-a-second-spelling-of-the-floods` — 관제
/// 2026-11-14 22:1x): the finish runs over the parts alone, so they hold
/// every pixel it leaves any of, as the app's runs say exactly. ↩️Till 2026-11-15 the app
/// finished each piece in a window of its own on the CPU
/// (`_finishedWindow`), a second spelling of the bucket's finish.
///
/// # Safety
/// `masks` and `engine` are live, the masks compiled on `engine`;
/// `program` holds `program_length` words, `points` `points_length`,
/// `parts` `count` × 4 and `planes` room for `count`.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_area_masks_new(
    masks: *const SelectionMasks,
    engine: *const Engine,
    program: *const u32,
    program_length: usize,
    points: *const f64,
    points_length: usize,
    x: i32,
    y: i32,
    width: u32,
    height: u32,
    expand: u32,
    anti_alias: bool,
    parts: *const i32,
    count: usize,
    planes: *mut *mut MaskPlane,
) -> bool {
    // SAFETY: see the function's contract.
    let (masks, engine, program, points, parts) = unsafe {
        (
            &*masks,
            &*engine,
            std::slice::from_raw_parts(program, program_length),
            std::slice::from_raw_parts(points, points_length),
            std::slice::from_raw_parts(parts, count * 4),
        )
    };
    let size = MaskBox { width, height };
    engine.on_thread(|| {
        let Some(parts) = parts_of(parts, (x, y)) else {
            return false;
        };
        let Some(made) = area(masks, engine, program, points, (x, y), size, expand, anti_alias, &parts)
        else {
            return false;
        };
        for (at, (plane, part)) in made.into_iter().zip(&parts).enumerate() {
            let corner = (x + part.left as i32, y + part.top as i32);
            let kept = MaskPlane::kept(engine, plane, corner, part.size());
            // SAFETY: see the function's contract — room for `count`.
            unsafe { *planes.add(at) = kept };
        }
        true
    })
}

/// `parts` — left, top, width and height each, canvas pixels — as parts
/// of the box whose top-left pixel is `at`; none where one lies before it
/// or holds no pixel (see the last error), as `MaskPasses` refuses one past
/// it.
fn parts_of(parts: &[i32], (x, y): (i32, i32)) -> Option<Vec<Part>> {
    parts
        .chunks_exact(4)
        .map(|part| {
            let &[left, top, width, height] = part else { unreachable!() };
            let from = |at: i32, corner: i32| u32::try_from(i64::from(at) - i64::from(corner)).ok();
            let (Some(left), Some(top)) = (from(left, x), from(top, y)) else {
                return fail(format!("the part {part:?} lies before the box at ({x}, {y})"));
            };
            let (Ok(width), Ok(height)) = (u32::try_from(width), u32::try_from(height)) else {
                return fail(format!("the part {part:?} holds no pixel"));
            };
            // Past what a pixel count holds is past every box: held there,
            // never wrapped back into one.
            Some(Part { left, top, right: left.saturating_add(width), bottom: top.saturating_add(height) })
        })
        .collect()
}

/// [`gpu_engine_area_masks_new`]'s planes.
#[allow(clippy::too_many_arguments)]
fn area(
    masks: &SelectionMasks,
    engine: &Engine,
    program: &[u32],
    points: &[f64],
    at: (i32, i32),
    size: MaskBox,
    expand: u32,
    anti_alias: bool,
    parts: &[Part],
) -> Option<Vec<wgpu::Buffer>> {
    let steps = steps_of(program, points)?;
    let hard = masks.region.selection(engine, &steps, at, size)?;
    let finished = if expand == 0 && !anti_alias {
        hard
    } else {
        masks.passes.fill(engine, &hard, size, expand, anti_alias, parts)?
    };
    masks.passes.crop(engine, &finished, size, parts)
}

/// The hard mask of the selection `program` spells over `points`
/// ([`steps_of`]) on the pixel box `width` × `height` whose top-left pixel
/// is (`x`, `y`), read back as its runs ([`SelectionRuns`]) — where each
/// row's selected pixels start and end, what the app's CPU readers of a
/// selection ask. Writes how many ends they hold to `ends`. Waits for the
/// GPU. Null where the program does not spell a selection or a box or
/// point lies past the reach; see the last error.
///
/// # Safety
/// `masks` and `engine` are live, the masks compiled on `engine`;
/// `program` holds `program_length` words and `points` `points_length`;
/// `ends` is a place to write.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_selection_runs(
    masks: *const SelectionMasks,
    engine: *const Engine,
    program: *const u32,
    program_length: usize,
    points: *const f64,
    points_length: usize,
    x: i32,
    y: i32,
    width: u32,
    height: u32,
    ends: *mut usize,
) -> *mut SelectionRuns {
    // SAFETY: see the function's contract.
    let (masks, engine, program, points) = unsafe {
        (
            &*masks,
            &*engine,
            std::slice::from_raw_parts(program, program_length),
            std::slice::from_raw_parts(points, points_length),
        )
    };
    let size = MaskBox { width, height };
    engine.on_thread(|| {
        let read = steps_of(program, points)
            .and_then(|steps| masks.region.folded(engine, &steps, (x, y), size))
            .and_then(|folded| masks.runs.read(engine, &folded, size));
        let Some(runs) = read else {
            return std::ptr::null_mut();
        };
        // SAFETY: see the function's contract.
        unsafe { ends.write(runs.ends.len()) };
        hands_bytes(runs)
    })
}

/// [`gpu_engine_selection_runs`] with no wait for its caller: the runs
/// folded, counted and read on the engine's thread, and `told` called with
/// `number` from a thread of the engine's once they are read, `out` and
/// `ends` written first — the runs ([`gpu_engine_selection_runs_read`]),
/// their caller's to free, and how many ends they hold — or null and
/// `told` false where it failed: a program that spells no selection, a
/// box or a point past the reach.
///
/// 🚨WHY UNWAITED (card the-ui-isolate-still-waits-for-the-gpu-in-places
/// W3 「선택 런」, 공통 2026-11-25): a selection's ants, its mask for a lift,
/// a clip or a shape's fill each stood on the UI's thread for the GPU to
/// fold and read its runs.
///
/// # Safety
/// `masks` and `engine` are live, the masks compiled on `engine`, and
/// let go of after `told` is called; `program` holds `program_length`
/// words and `points` `points_length` while this runs; `out` and `ends`
/// are live till `told` is called, and `told` is one any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_selection_runs_unwaited(
    masks: *const SelectionMasks,
    engine: *const Engine,
    program: *const u32,
    program_length: usize,
    points: *const f64,
    points_length: usize,
    x: i32,
    y: i32,
    width: u32,
    height: u32,
    out: *mut *mut SelectionRuns,
    ends: *mut usize,
    told: Listener,
    number: u64,
) {
    // SAFETY: see the function's contract — copied before it returns.
    let (engine, program, points) = unsafe {
        (
            &*engine,
            std::slice::from_raw_parts(program, program_length).to_vec(),
            std::slice::from_raw_parts(points, points_length).to_vec(),
        )
    };
    let size = MaskBox { width, height };
    let masked = Sent(masks);
    let read = move |engine: &Engine, _: &[wgpu::Buffer], then: Box<dyn FnOnce(Option<SelectionRuns>) + Send>| {
        // SAFETY: let go of after `told` is called (the function's
        // contract).
        let masks = unsafe { &*masked.taken() };
        let folded = steps_of(&program, &points).and_then(|steps| masks.region.folded(engine, &steps, (x, y), size));
        match folded {
            Some(folded) => masks.runs.read_then(engine, &folded, size, then),
            None => then(None),
        }
    };
    let answer = move |_: &Engine, runs: Option<SelectionRuns>| {
        let Some(runs) = runs else {
            // SAFETY: live till `told` is called (the function's contract).
            unsafe { *out = std::ptr::null_mut() };
            return false;
        };
        // SAFETY: as above.
        unsafe {
            ends.write(runs.ends.len());
            *out = hands_bytes(runs);
        }
        true
    };
    // SAFETY: what `read` holds is let go of on the engine's thread, after
    // it; `out`, `ends` and `told` are the function's contract.
    engine.posted(unsafe { told_body(engine, &[], (told, number), read, answer) });
}

/// Writes `runs`' rows' offsets — the box's height and one more — to
/// `offsets` and their ends to `ends`: row r's are `ends[offsets[r] ..
/// offsets[r + 1]]`, a start and an end in turn, columns from the box's
/// left.
///
/// # Safety
/// `runs` is live; `offsets` holds a word more than its box has rows and
/// `ends` as many as [`gpu_engine_selection_runs`] wrote.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_selection_runs_read(
    runs: *const SelectionRuns,
    offsets: *mut u32,
    ends: *mut u32,
) {
    // SAFETY: see the function's contract.
    let runs = unsafe { &*runs };
    // SAFETY: see the function's contract.
    unsafe {
        offsets.copy_from_nonoverlapping(runs.offsets.as_ptr(), runs.offsets.len());
        ends.copy_from_nonoverlapping(runs.ends.as_ptr(), runs.ends.len());
    }
}

/// # Safety
/// `runs` came from `gpu_engine_selection_runs`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_selection_runs_free(runs: *mut SelectionRuns) {
    // SAFETY: see the function's contract.
    unsafe { let_go_bytes(runs) };
}

/// The closed contours of the pixels the runs hold — row `r`'s
/// `ends[offsets[r] .. offsets[r + 1]]`, a start and an end in turn,
/// columns from the left of a box `width` wide — on the pixel grid
/// ([`walked`]): what the app draws round a selection's pixels and a held
/// fill's (`pixelRunContours`). Writes how many contours and points to
/// `counts`. No device is asked: the runs are the caller's — a selection's
/// read back ([`gpu_engine_selection_runs`]), a fill's its own. Null where
/// the runs are none of a box `width` wide ([`runs_hold`]); see the last
/// error.
///
/// # Safety
/// `offsets` holds `rows` and one more words, `ends` `ends_length`; `counts`
/// is a place for two.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_run_contours(
    offsets: *const u32,
    rows: usize,
    ends: *const u32,
    ends_length: usize,
    width: u32,
    counts: *mut usize,
) -> *mut RunContours {
    // SAFETY: see the function's contract.
    let (offsets, ends) = unsafe {
        (std::slice::from_raw_parts(offsets, rows + 1), std::slice::from_raw_parts(ends, ends_length))
    };
    if !runs_hold(offsets, ends, width) {
        fail::<()>(format!("runs of {rows} rows that are none of a box {width} wide"));
        return std::ptr::null_mut();
    }
    let contours = walked(offsets, ends, width);
    // SAFETY: see the function's contract.
    unsafe {
        counts.write(contours.starts.len() - 1);
        counts.add(1).write(contours.points.len() / 2);
    }
    hands_bytes(contours)
}

/// Writes `contours`' starts — its contours and one more — to `starts` and
/// its points, a column and a line each, to `points`: contour c's are
/// `points[2 * starts[c] .. 2 * starts[c + 1]]`.
///
/// # Safety
/// `contours` is live; `starts` holds a word more than its contours and
/// `points` two a point, as [`gpu_engine_run_contours`] counted them.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_run_contours_read(contours: *const RunContours, starts: *mut u32, points: *mut i32) {
    // SAFETY: see the function's contract.
    let contours = unsafe { &*contours };
    // SAFETY: see the function's contract.
    unsafe {
        starts.copy_from_nonoverlapping(contours.starts.as_ptr(), contours.starts.len());
        points.copy_from_nonoverlapping(contours.points.as_ptr(), contours.points.len());
    }
}

/// # Safety
/// `contours` came from `gpu_engine_run_contours`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_run_contours_free(contours: *mut RunContours) {
    // SAFETY: see the function's contract.
    unsafe { let_go_bytes(contours) };
}

/// [`gpu_engine_selection_mask_new`]'s plane.
fn masked(
    masks: &SelectionMasks,
    engine: &Engine,
    program: &[u32],
    points: &[f64],
    at: (i32, i32),
    size: MaskBox,
    finish: Finish,
) -> Option<wgpu::Buffer> {
    let steps = steps_of(program, points)?;
    let hard = masks.region.selection(engine, &steps, at, size)?;
    if finish.is_hard() {
        return Some(hard);
    }
    masks.passes.selection(engine, &hard, size, finish)
}

/// The shape the ring of `count` points at `ring` — x then y, on the
/// canvas — draws, its outline moved out `expansion` 256ths of a pixel (in,
/// below 0), over the tiles of `within`: a first tile's column and row, and
/// how many columns and rows ([`MaskPlate::laid`]). The CPU's work, where
/// it is called: which tiles it fills, and which its outline passes
/// through. Null where it covers none of them.
///
/// # Safety
/// `ring` holds `2 × count` and `within` four.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_mask_plate_new(
    ring: *const f64,
    count: usize,
    expansion: i32,
    within: *const i32,
) -> *mut MaskPlate {
    // SAFETY: see the function's contract.
    let (ring, &[x0, y0, columns, rows]) =
        unsafe { (std::slice::from_raw_parts(ring, 2 * count), &*within.cast::<[i32; 4]>()) };
    let ring: Vec<[f64; 2]> = ring.chunks_exact(2).map(|point| [point[0], point[1]]).collect();
    let within = TileRect { x0, y0, columns: columns.max(0) as u32, rows: rows.max(0) as u32 };
    match MaskPlate::laid(&ring, expansion, within) {
        Some(plate) => hands_bytes(plate),
        None => std::ptr::null_mut(),
    }
}

/// # Safety
/// `plate` came from `gpu_engine_mask_plate_new`.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_mask_plate_free(plate: *mut MaskPlate) {
    // SAFETY: see the function's contract.
    unsafe { let_go_bytes(plate) };
}

/// Writes to `rect` the tiles `plate` lies on — a first tile's column and
/// row, and how many columns and rows.
///
/// # Safety
/// `plate` is live and `rect` holds four.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_mask_plate_rect(plate: *const MaskPlate, rect: *mut i32) {
    // SAFETY: see the function's contract.
    unsafe {
        let TileRect { x0, y0, columns, rows } = (*plate).rect;
        *rect.cast::<[i32; 4]>() = [x0, y0, columns as i32, rows as i32];
    }
}

/// Writes to `kinds` what each tile of `plate`'s rectangle holds, row by
/// row: 0 nothing, 1 pixels of its own, which
/// [`gpu_engine_mask_plate_land`] makes, 2 white whole.
///
/// # Safety
/// `plate` is live and `kinds` holds as many as its rectangle has tiles.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_mask_plate_kinds(plate: *const MaskPlate, kinds: *mut u8) {
    // SAFETY: see the function's contract.
    unsafe {
        for (at, &kind) in (*plate).kinds.iter().enumerate() {
            *kinds.add(at) = kind as u8;
        }
    }
}

/// Gives each tile of `plate` that `asks` names — its column and row on
/// the grid, `count` of them — a fresh slot of `cel`, and hands the drawing
/// of them by `masks` and their putting there to the engine's thread, as
/// [`gpu_engine_letters_land`] does a picture of letters: what it writes,
/// returns and tells is that verb's. Nothing is kept of `plate`, which may
/// be freed once this returns.
///
/// [`gpu_engine_letters_land`]: crate::kernels::letters::abi::gpu_engine_letters_land
///
/// # Safety
/// Every pointer is live, the pool and the masks made on `engine` and the
/// pool its caller's alone (`gpu_engine_pool_new`); the masks are let go of
/// on the engine's thread, behind this in turn. `asks` holds `2 × count`,
/// `places` and `changes` `count` and `inks` `4 × count`, and `told` is one
/// any thread may call.
#[unsafe(no_mangle)]
#[allow(clippy::too_many_arguments)]
pub unsafe extern "C" fn gpu_engine_mask_plate_land(
    masks: *const SelectionMasks,
    engine: *const Engine,
    plate: *const MaskPlate,
    pool: *mut Pool,
    cel: u32,
    asks: *const i32,
    count: usize,
    places: *mut u32,
    changes: *mut u8,
    inks: *mut i32,
    told: Listener,
    number: u64,
) -> isize {
    // SAFETY: see the function's contract.
    let (engine, plate, pool, asks) =
        unsafe { (&*engine, &*plate, &mut *pool, std::slice::from_raw_parts(asks, 2 * count)) };
    let tiles = asks.chunks_exact(2).map(|tile| plate.rect.index_of(tile[0], tile[1]));
    let Some(tiles) = tiles.collect::<Option<Vec<usize>>>() else {
        return -1;
    };
    let pass = plate.pass_over(&tiles);
    let put = move |engine: &Engine, writing: &Writing| {
        // SAFETY: live till let go of, behind this (the function's
        // contract).
        let masks = unsafe { &*masks };
        let picture = masks.plates.drawn(engine, &masks.region, &pass)?;
        writing.put_from(engine, &picture, 0..count)
    };
    // SAFETY: what `put` holds is let go of on the engine's thread, behind
    // it; `told` is one any thread may call (the function's contract).
    let given = unsafe { pool.lands_unwaited(engine, (Cel(cel), count), (told, number), put) };
    let landed = given.into_iter().map(|at| (Change::Inked, Some(at), None)).collect();
    // SAFETY: see the function's contract.
    unsafe { reported(Some(landed), places, changes, inks) }
}

/// The steps of a selection as the app spells them (`engine_selection_mask`
/// in the app): its steps' count, then each step — its fold
/// (`SelectionCombineMode`'s index, [`Combine`]'s value) and its operand's
/// kind: 0 and its polygons' count, then each polygon's points' count
/// (`CanvasSelectionCopies`), or 1 and a whole selection spelled so
/// (`CanvasSelectionNested`). `points` holds every polygon's points in that
/// order, x then y. None where the words do not spell that, or spell less
/// or more than they hold.
fn steps_of(program: &[u32], points: &[f64]) -> Option<Vec<Step>> {
    let mut read = Program { words: program, points, word: 0, point: 0 };
    let steps = read.steps()?;
    if read.word != program.len() || read.point != points.len() {
        return fail(format!(
            "a selection spelled in {} words of {} and {} points of {}",
            read.word,
            program.len(),
            read.point / 2,
            points.len() / 2,
        ));
    }
    Some(steps)
}

/// A program read from its start: the next word and the next point.
struct Program<'a> {
    words: &'a [u32],
    points: &'a [f64],
    word: usize,
    point: usize,
}

impl Program<'_> {
    fn take(&mut self) -> Option<u32> {
        let Some(&word) = self.words.get(self.word) else {
            return fail("a selection's program ends before its last step");
        };
        self.word += 1;
        Some(word)
    }

    fn steps(&mut self) -> Option<Vec<Step>> {
        let count = self.take()?;
        if count == 0 {
            return fail("a selection of no step");
        }
        (0..count).map(|_| self.step()).collect()
    }

    fn step(&mut self) -> Option<Step> {
        let combine = match self.take()? {
            0 => Combine::Replace,
            1 => Combine::Add,
            2 => Combine::Subtract,
            3 => Combine::Intersect,
            other => return fail(format!("{other} is no way a step folds")),
        };
        let operand = match self.take()? {
            0 => {
                let count = self.take()?;
                if count == 0 {
                    return fail("a step of no polygon");
                }
                Operand::Copies((0..count).map(|_| self.polygon()).collect::<Option<_>>()?)
            }
            1 => Operand::Region(self.steps()?),
            other => return fail(format!("{other} is no kind of operand")),
        };
        Some(Step { combine, operand })
    }

    fn polygon(&mut self) -> Option<Vec<[f64; 2]>> {
        let count = self.take()? as usize;
        let end = self.point + 2 * count;
        let Some(points) = self.points.get(self.point..end) else {
            return fail("a polygon's points run past the points given");
        };
        self.point = end;
        Some(points.chunks_exact(2).map(|point| [point[0], point[1]]).collect())
    }
}
