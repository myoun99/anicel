//! Every free of the C ABI gives back what its new took. A free whose drop
//! is gone answers every other test as one that frees — it only leaks —,
//! so this one counts the heap (관제, connection-round-checklist 2026-11-08
//! 00:06: a leak mutant is not an equivalent one). The table is every free
//! the sources export: one more there, and the scan fails until it is here.
//!
//! A thing is let go of on the thread of the engine that made it
//! (`device::Handed`), and what that thread gave back is counted here as
//! a body's is, its caller's (`device::Callers`) — so a free that waits
//! for its thing to be gone is called from the test's thread, as the app
//! calls it. One the GC calls waits for nothing, nor do those named with
//! why beside them ([`gives_back_unwaited`]).
//! What holds nothing of a device is no engine's (`device::hands_bytes`),
//! and its free lets go of it where it is called, as every free did.

use std::collections::BTreeSet;
use std::sync::Arc;

use super::source_scan::verbs;
use crate::device::{Engine, gpu_engine_close, gpu_engine_stand_hold, gpu_engine_stand_let, hands_bytes};
use crate::off::{MadeOff, gpu_engine_made_off_free};
use crate::kernels::cel_pixel::abi::{
    gpu_engine_cel_passed_free, gpu_engine_cel_pixels_free, gpu_engine_cel_pixels_new,
    gpu_engine_ink_free, gpu_engine_ink_new,
};
use crate::kernels::cel_pixel::Passed;
use crate::kernels::fold::{gpu_engine_fold_free, gpu_engine_fold_new};
use crate::kernels::dab::abi::{
    gpu_engine_dab_table_free, gpu_engine_dab_table_new, gpu_engine_dab_texture_free, gpu_engine_dab_texture_new,
    gpu_engine_finished_free,
    gpu_engine_stamp_landing_free,
    gpu_engine_stamp_landing_new, gpu_engine_stamp_picture_free, gpu_engine_stamp_picture_new,
    gpu_engine_blurs_free, gpu_engine_blurs_new, gpu_engine_stroke_free, gpu_engine_stroke_new,
};
use crate::kernels::dab::landing::Finished;
use crate::kernels::composite::abi::{
    gpu_engine_chain_read_free, gpu_engine_chain_read_new, gpu_engine_composite_free, gpu_engine_composite_new,
    gpu_engine_composited_free, gpu_engine_held_free,
    gpu_engine_held_new, gpu_engine_mask_free, gpu_engine_mask_new, gpu_engine_plan_free, gpu_engine_plan_new,
    gpu_engine_screen_free, gpu_engine_screen_new, gpu_engine_shown_free, gpu_engine_shown_new,
    gpu_engine_tile_set_free, gpu_engine_tile_set_new,
};
use crate::kernels::composite::tests::rig as composite_rig;
use crate::kernels::composite::{Composited, Lent, TILE_TEXELS};
use crate::kernels::export::abi::{
    gpu_engine_export_cover, gpu_engine_export_cover_free, gpu_engine_export_free, gpu_engine_export_new,
    gpu_engine_export_shot, gpu_engine_export_shown_free, gpu_engine_export_shown_opaque,
    gpu_engine_export_stack, gpu_engine_readout_free,
};
use crate::kernels::effects::blur::{Hands, TileRect};
use crate::kernels::fill::{gpu_engine_fill_free, gpu_engine_fill_new};
use crate::kernels::flood::abi::{
    FloodRead, gpu_engine_flood_read_free, gpu_engine_flood_picture_free,
    gpu_engine_flood_picture_new, gpu_engine_floods_free, gpu_engine_floods_new,
};
use crate::kernels::letters::abi::{
    gpu_engine_faces_file, gpu_engine_faces_free, gpu_engine_faces_handed, gpu_engine_faces_of,
    gpu_engine_letters_free, gpu_engine_word_free, gpu_engine_word_new,
    gpu_engine_letters_new,
};
use crate::kernels::letters::glyphs_tests::file;
use crate::kernels::mask::abi::{
    gpu_engine_mask_plate_free, gpu_engine_mask_plate_new, gpu_engine_run_contours_free,
    gpu_engine_selection_masks_free, gpu_engine_selection_masks_new, gpu_engine_selection_runs_free,
};
use crate::kernels::mask::contours::RunContours;
use crate::kernels::mask::runs::SelectionRuns;
use crate::kernels::plugin::PluginMade;
use crate::kernels::plugin::abi::{gpu_engine_plugin_free, gpu_engine_plugin_made_free, gpu_engine_plugin_open};
use crate::kernels::pool::{a_pool, gpu_engine_pool_free, gpu_engine_pool_new};
use crate::kernels::timeline::grid::abi::{
    gpu_engine_grid_free, gpu_engine_grid_lay_free, gpu_engine_grid_lay_new, gpu_engine_grid_new,
    gpu_engine_grid_picture_free, gpu_engine_grid_pictures_new,
};
use crate::kernels::timeline::wave::abi::{
    gpu_engine_wave_free, gpu_engine_wave_new, gpu_engine_wave_peaks_free, gpu_engine_wave_peaks_new,
};
use crate::platform::{Surface, gpu_engine_surface_free, gpu_engine_surface_new, gpu_engine_surface_of_a_shot};
use crate::testing::{an_abi_engine_of_its_own, first_engine, held, last_error};

/// `free` let go of at least `made`'s box on this thread's heap: what the
/// box held may be more — a wgpu object's own bytes —, never less.
fn gives_back<T>(name: &str, made: *mut T, free: unsafe extern "C" fn(*mut T)) {
    assert!(!made.is_null(), "{name}: {}", last_error());
    let before = held();
    // SAFETY: `made` came from the new `free` pairs with, let go of once.
    unsafe { free(made) };
    let (freed, boxed) = (before - held(), size_of::<T>() as isize);
    assert!(freed >= boxed, "{name} gave back {freed} bytes of a {boxed}-byte box");
}

/// The same of a free the GC calls, which hands its thing to the engine's
/// thread and waits for none of it (`device::let_go_unwaited`): called
/// from a body, where the thing is let go of as the free is called. From
/// this thread such a free gives back nothing here, and [`gives_back`]
/// says so of one that came to wait for nothing; that what it hands over
/// is let go of there is the door's own test (`device::tests`).
fn gives_back_unwaited<T>(name: &str, made: *mut T, free: unsafe extern "C" fn(*mut T)) {
    first_engine().on_thread(|| gives_back(name, made, free));
}

/// A surface of `engine`'s, as the platform makes the ones it shows: RGBA
/// where it can, else BGRA — Apple's make BGRA alone (platform/apple.rs).
/// Null where it makes neither.
fn a_surface(engine: *const Engine) -> *mut Surface {
    [false, true]
        .into_iter()
        // SAFETY: the engine is live, by its caller.
        .map(|bgra| unsafe { gpu_engine_surface_new(engine, 4, 4, bgra, true) })
        .find(|surface| !surface.is_null())
        .unwrap_or(std::ptr::null_mut())
}

/// A run's output tiles, one of them, as a box the app frees.
fn composited() -> Composited {
    let usage = wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC;
    let out = first_engine().device().create_buffer(&wgpu::BufferDescriptor {
        label: Some("frees' composited"),
        size: TILE_TEXELS * 4,
        usage,
        mapped_at_creation: false,
    });
    Composited { out, passes: 0 }
}

/// Each free, by its name, and a box of its own made and let go of.
fn frees() -> [(&'static str, fn(&'static str)); 48] {
    [
        ("gpu_engine_close", |name| {
            gives_back(name, first_engine().clone().boxed(), gpu_engine_close)
        }),
        ("gpu_engine_plan_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_plan_new(first_engine()) };
            gives_back_unwaited(name, made, gpu_engine_plan_free)
        }),
        ("gpu_engine_composite_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_composite_new(first_engine()) };
            gives_back(name, made, gpu_engine_composite_free)
        }),
        ("gpu_engine_composited_free", |name| {
            gives_back(name, first_engine().hands(composited()), gpu_engine_composited_free)
        }),
        ("gpu_engine_screen_free", |name| {
            // SAFETY: the engine is live, and the extent holds four words.
            let made = unsafe { gpu_engine_screen_new(first_engine(), [0, 0, 4, 4].as_ptr(), 1.0) };
            gives_back_unwaited(name, made, gpu_engine_screen_free)
        }),
        ("gpu_engine_shown_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_shown_new(first_engine()) };
            gives_back_unwaited(name, made, gpu_engine_shown_free)
        }),
        ("gpu_engine_under_free", |name| {
            #[cfg(windows)]
            {
                let (made, _window) = crate::platform::under::tests::beneath_a_window(first_engine());
                gives_back_unwaited(name, first_engine().hands(made), crate::platform::under::gpu_engine_under_free)
            }
            // Elsewhere none is ever made.
            #[cfg(not(windows))]
            let _ = name;
        }),
        ("gpu_engine_over_free", |name| {
            #[cfg(windows)]
            {
                let engine = first_engine();
                let (under, _window) = crate::platform::under::tests::beneath_a_window(engine);
                let under = engine.hands(under);
                // SAFETY: both live, the screen made on the engine.
                let made = unsafe { crate::platform::under::gpu_engine_under_over(engine, under) };
                assert!(!made.is_null(), "{}", last_error());
                gives_back_unwaited(name, made, crate::platform::under::gpu_engine_over_free);
                // SAFETY: made here, and let go of once.
                unsafe { crate::platform::under::gpu_engine_under_free(under) };
            }
            // Elsewhere none is ever made.
            #[cfg(not(windows))]
            let _ = name;
        }),
        ("gpu_engine_mask_free", |name| {
            // SAFETY: the engine is live, and the bytes hold the mask's one.
            let made = unsafe { gpu_engine_mask_new(first_engine(), [255].as_ptr(), 0, 0, 1, 1) };
            gives_back_unwaited(name, made, gpu_engine_mask_free)
        }),
        ("gpu_engine_held_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_held_new(first_engine()) };
            gives_back(name, made, gpu_engine_held_free)
        }),
        ("gpu_engine_blurs_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_blurs_new(first_engine()) };
            gives_back(name, made, gpu_engine_blurs_free)
        }),
        ("gpu_engine_stroke_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_stroke_new(first_engine()) };
            gives_back(name, made, gpu_engine_stroke_free)
        }),
        ("gpu_engine_stamp_landing_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_stamp_landing_new(first_engine()) };
            gives_back(name, made, gpu_engine_stamp_landing_free)
        }),
        ("gpu_engine_finished_free", |name| {
            let made = first_engine().hands(Finished::of_none_inked(composited().out));
            gives_back_unwaited(name, made, gpu_engine_finished_free)
        }),
        ("gpu_engine_stamp_picture_free", |name| {
            // SAFETY: the engine is live, and the bytes hold the picture's one pixel.
            let made = unsafe { gpu_engine_stamp_picture_new(first_engine(), [255; 4].as_ptr(), 1, 1) };
            gives_back_unwaited(name, made, gpu_engine_stamp_picture_free)
        }),
        ("gpu_engine_dab_texture_free", |name| {
            let alphas = [128u8; 4];
            // SAFETY: four alphas, a side of two.
            gives_back(name, unsafe { gpu_engine_dab_texture_new(alphas.as_ptr(), 2, 2) }, gpu_engine_dab_texture_free);
        }),
        ("gpu_engine_dab_table_free", |name| {
            let entries = [0.5; 4];
            // SAFETY: four entries.
            gives_back(name, unsafe { gpu_engine_dab_table_new(entries.as_ptr(), 4) }, gpu_engine_dab_table_free);
        }),
        ("gpu_engine_tile_set_free", |name| {
            let words = [0, u32::MAX];
            // SAFETY: a word a tile.
            gives_back(name, unsafe { gpu_engine_tile_set_new(0, 0, 2, 1, words.as_ptr()) }, gpu_engine_tile_set_free);
        }),
        ("gpu_engine_chain_read_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_chain_read_new(first_engine()) };
            gives_back_unwaited(name, made, gpu_engine_chain_read_free)
        }),
        ("gpu_engine_export_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_export_new(first_engine()) };
            gives_back(name, made, gpu_engine_export_free)
        }),
        ("gpu_engine_readout_free", |name| {
            // SAFETY: the engine is live.
            let export = unsafe { gpu_engine_export_new(first_engine()) };
            // SAFETY: both are live, made on the engine, and it lays none.
            let frame = unsafe {
                gpu_engine_export_stack(export, first_engine(), 1, 1, 0, std::ptr::null(), std::ptr::null(), 0)
            };
            // SAFETY: all are live, made on the engine.
            let made = unsafe { gpu_engine_export_shown_opaque(export, first_engine(), frame, 1, 1) };
            gives_back_unwaited(name, made, gpu_engine_readout_free);
            // SAFETY: both are live, the frame read by nothing more.
            unsafe {
                gpu_engine_export_shown_free(frame);
                gpu_engine_export_free(export);
            }
        }),
        ("gpu_engine_export_shown_free", |name| {
            // SAFETY: the engine is live.
            let surface = unsafe { gpu_engine_surface_of_a_shot(first_engine(), 4, 4, false) };
            assert!(!surface.is_null(), "{name}: {}", last_error());
            // SAFETY: the engine is live.
            let export = unsafe { gpu_engine_export_new(first_engine()) };
            let whole = (std::ptr::null(), std::ptr::null());
            // SAFETY: all are live, made on the engine.
            let made =
                unsafe { gpu_engine_export_shot(export, first_engine(), surface, 4, 4, 0, whole.0, whole.1) };
            gives_back_unwaited(name, made, gpu_engine_export_shown_free);
            // SAFETY: both are live, and read by nothing more.
            unsafe {
                gpu_engine_surface_free(surface);
                gpu_engine_export_free(export);
            }
        }),
        ("gpu_engine_export_cover_free", |name| {
            let alpha = [255u8; 16];
            // SAFETY: the engine is live; `alpha` holds its 16 bytes.
            let made = unsafe { gpu_engine_export_cover(first_engine(), alpha.as_ptr(), 16, 4, 4) };
            gives_back_unwaited(name, made, gpu_engine_export_cover_free)
        }),
        ("gpu_engine_fill_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_fill_new(first_engine()) };
            gives_back(name, made, gpu_engine_fill_free)
        }),
        ("gpu_engine_floods_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_floods_new(first_engine()) };
            gives_back(name, made, gpu_engine_floods_free)
        }),
        ("gpu_engine_selection_masks_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_selection_masks_new(first_engine()) };
            gives_back(name, made, gpu_engine_selection_masks_free)
        }),
        ("gpu_engine_mask_plate_free", |name| {
            let ring = [0.0, 0.0, 9.0, 0.0, 9.0, 9.0];
            // SAFETY: the ring holds three points and the tiles four words.
            let made = unsafe { gpu_engine_mask_plate_new(ring.as_ptr(), 3, 0, [0, 0, 1, 1].as_ptr()) };
            gives_back(name, made, gpu_engine_mask_plate_free)
        }),
        ("gpu_engine_selection_runs_free", |name| {
            let runs = SelectionRuns { offsets: vec![0, 0], ends: Vec::new() };
            gives_back(name, hands_bytes(runs), gpu_engine_selection_runs_free)
        }),
        ("gpu_engine_run_contours_free", |name| {
            let contours = RunContours { starts: vec![0], points: Vec::new() };
            gives_back(name, hands_bytes(contours), gpu_engine_run_contours_free)
        }),
        ("gpu_engine_flood_picture_free", |name| {
            let rig = composite_rig();
            // SAFETY: the engine is live.
            let (pool, plan) =
                unsafe { (a_pool(rig.engine, u64::MAX, 1 << 20), gpu_engine_plan_new(rig.engine)) };
            // SAFETY: all are live, made on the engine; the extent holds four words.
            let made = unsafe {
                gpu_engine_flood_picture_new(
                    &rig.composite,
                    rig.engine,
                    pool,
                    plan,
                    [0, 0, 4, 4].as_ptr(),
                )
            };
            gives_back(name, made, gpu_engine_flood_picture_free);
            // SAFETY: each came from its new, let go of once.
            unsafe {
                gpu_engine_plan_free(plan);
                gpu_engine_pool_free(pool);
            }
        }),
        ("gpu_engine_flood_read_free", |name| {
            let read = FloodRead { covers: [0, 0, 1, 1], bytes: vec![255] };
            gives_back(name, hands_bytes(read), gpu_engine_flood_read_free)
        }),
        ("gpu_engine_made_off_free", |name| {
            let off = Arc::new(MadeOff::default());
            gives_back(name, hands_bytes(off), gpu_engine_made_off_free)
        }),
        ("gpu_engine_cel_pixels_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_cel_pixels_new(first_engine()) };
            gives_back(name, made, gpu_engine_cel_pixels_free)
        }),
        ("gpu_engine_cel_passed_free", |name| {
            let Composited { out, .. } = composited();
            let passed = Passed { tiles: vec![], out, touched: vec![], runs: vec![], inks: vec![] };
            gives_back_unwaited(name, first_engine().hands(passed), gpu_engine_cel_passed_free)
        }),
        ("gpu_engine_ink_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_ink_new(first_engine()) };
            gives_back(name, made, gpu_engine_ink_free)
        }),
        ("gpu_engine_fold_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_fold_new(first_engine()) };
            gives_back(name, made, gpu_engine_fold_free)
        }),
        ("gpu_engine_faces_free", |name| {
            let face = file("BIZUDPGothic-Regular.ttf");
            let handed = gpu_engine_faces_handed();
            // SAFETY: `handed` is set up once, after its one file; `face`
            // holds its length.
            let made = unsafe {
                gpu_engine_faces_file(handed, 0, face.as_ptr(), face.len());
                gpu_engine_faces_of(handed)
            };
            gives_back(name, made, gpu_engine_faces_free)
        }),
        ("gpu_engine_letters_free", |name| gives_back(name, gpu_engine_letters_new(), gpu_engine_letters_free)),
        ("gpu_engine_word_free", |name| gives_back(name, gpu_engine_word_new(), gpu_engine_word_free)),
        ("gpu_engine_plugin_made_free", |name| {
            let rect = TileRect { x0: 0, y0: 0, columns: 1, rows: 1 };
            let made = PluginMade { rect, tiles: Lent::alone(composited().out), far: 0, hands: Hands::Tiles };
            let made = made.handed(first_engine());
            gives_back_unwaited(name, made, gpu_engine_plugin_made_free)
        }),
        ("gpu_engine_plugin_free", |name| {
            let source = fx_wgsl::sources::INVERT.wgsl;
            // SAFETY: the engine is live; `source` holds its length.
            let made = unsafe { gpu_engine_plugin_open(first_engine(), source.as_ptr(), source.len(), true) };
            gives_back(name, made, gpu_engine_plugin_free)
        }),
        ("gpu_engine_pool_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_pool_new(first_engine(), u64::MAX, 1 << 20) };
            gives_back(name, made, gpu_engine_pool_free)
        }),
        ("gpu_engine_grid_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_grid_new(first_engine()) };
            gives_back(name, made, gpu_engine_grid_free)
        }),
        ("gpu_engine_grid_lay_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_grid_lay_new(first_engine()) };
            gives_back(name, made, gpu_engine_grid_lay_free)
        }),
        ("gpu_engine_grid_picture_free", |name| {
            let mut made = std::ptr::null_mut();
            // SAFETY: the engine is live, and `made` holds one.
            unsafe { gpu_engine_grid_pictures_new(first_engine(), [4, 4].as_ptr(), 1, &mut made) };
            gives_back_unwaited(name, made, gpu_engine_grid_picture_free)
        }),
        ("gpu_engine_wave_free", |name| {
            // SAFETY: the engine is live.
            let made = unsafe { gpu_engine_wave_new(first_engine()) };
            gives_back(name, made, gpu_engine_wave_free)
        }),
        ("gpu_engine_wave_peaks_free", |name| {
            let peaks = [1u16, 2, 3, 4];
            // SAFETY: the engine is live; `peaks` holds two lanes of two.
            let made = unsafe { gpu_engine_wave_peaks_new(first_engine(), peaks.as_ptr(), 2, 2) };
            gives_back_unwaited(name, made, gpu_engine_wave_peaks_free)
        }),
        ("gpu_engine_surface_free", |name| {
            gives_back_unwaited(name, a_surface(first_engine()), gpu_engine_surface_free)
        }),
    ]
}

#[test]
fn every_free_gives_back_its_box() {
    for (name, free) in frees() {
        free(name);
    }
}

/// The frees the sources export: each verb named `gpu_engine_close` or
/// `gpu_engine_…_free`.
fn exported() -> BTreeSet<String> {
    let free = |name: &String| name == "gpu_engine_close" || name.ends_with("_free");
    verbs().into_keys().filter(free).collect()
}

// A surface is let go of with no turn of the engine's thread waited for:
// the app frees a screen's at the end of the frame it goes in, behind all
// that frame handed over (card a-layered-psds-layers-are-cut-one-after-
// another).
#[test]
fn a_surface_is_let_go_of_with_no_turn_of_the_engine_s_thread() {
    // SAFETY: the engine is this test's own, live till its close; the
    // surface is let go of once, the stand let once.
    unsafe {
        let own = an_abi_engine_of_its_own();
        let surface = a_surface(own);
        assert!(!surface.is_null(), "{}", last_error());
        let stand = gpu_engine_stand_hold(own);
        gpu_engine_surface_free(surface);
        assert!(gpu_engine_stand_let(stand), "waited for the engine's thread");
        gpu_engine_close(own);
    }
}

#[test]
fn every_free_the_sources_export_is_in_the_table() {
    let named = frees().into_iter().map(|(name, _)| name);
    let (named, exported): (BTreeSet<String>, _) = (named.map(str::to_owned).collect(), exported());
    let off: Vec<_> = exported.difference(&named).collect();
    assert!(off.is_empty(), "a free the table does not make and let go of: {off:?}");
    let gone: Vec<_> = named.difference(&exported).collect();
    assert!(gone.is_empty(), "no free the sources export: {gone:?}");
}
