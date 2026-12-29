//! WHAT THE APP COMPILES AHEAD, MADE OFF ITS ISOLATES: a bundle of kernels
//! made on a thread of the engine's own, its number told once it is made
//! ([`gpu_engine_made_off`]) — no isolate of the app's stands in a native
//! call meanwhile.
//!
//! 🚨★★★A CLOSING APP WAITS FOR NO COMPILE (card
//! a-closing-app-waits-out-the-kernels-it-compiles-ahead, 관제 12-13
//! 23:31 (A)): each bundle was made by a worker isolate (`Isolate.run`) in
//! one call, which returned once all its kernels were compiled, and the
//! VM, shutting down as the app closed, waited for every isolate to come
//! out of its call. 🔬공통 12-13, master's release on the main PC, a fresh
//! shader cache: closed while the kernels compiled with no DXIL baked (a
//! device that says shader model 6.9, or Linux), the process stayed 6.3 s
//! and 8.3 s after its window went, its pipelines still written to disk;
//! with them baked, 1.1 s once in eight. A thread of the engine's is no
//! isolate: the process ends over it. And it tells the app through the one
//! door (`crate::told`), which tells nothing once the app has gone.

#[cfg(test)]
#[path = "off_tests.rs"]
mod tests;

use std::ffi::c_void;
use std::sync::atomic::{AtomicPtr, Ordering};
use std::sync::{Arc, Mutex, PoisonError};

use crate::device::{Engine, Sent, hands_bytes, let_go_bytes};
use crate::kernels::cel_pixel::abi::{gpu_engine_cel_pixels_new, gpu_engine_ink_new};
use crate::kernels::composite::abi::{gpu_engine_composite_chains, gpu_engine_composite_showing};
use crate::kernels::dab::abi::{
    gpu_engine_blurs_compile_strips, gpu_engine_blurs_new, gpu_engine_stamp_landing_new,
    stroke_with_a_page_ahead,
};
use crate::kernels::export::abi::gpu_engine_export_warm;
use crate::kernels::flood::abi::gpu_engine_floods_new;
use crate::kernels::fold::gpu_engine_fold_new;
use crate::kernels::mask::abi::gpu_engine_selection_masks_new;
use crate::kernels::plugin::abi::gpu_engine_plugin_open;
use crate::kernels::timeline::grid::abi::{
    gpu_engine_grid_lay_new, gpu_engine_grid_lay_ready, gpu_engine_grid_new,
};
use crate::kernels::timeline::wave::abi::gpu_engine_wave_new;
use crate::told::Listener;
use crate::{copy_out, fail, take_last_error};

/// A bundle the app has made off its isolates, by the name the app gives
/// it — its `_Bundle`'s (gpu_engine.dart): ⛔no number stands for one on
/// both sides, so none can name another.
#[derive(Clone, Copy)]
enum Bundle {
    Blurs,
    Stroke,
    StampLanding,
    Fold,
    Ink,
    CelPixels,
    Floods,
    SelectionMasks,
    Grid,
    Wave,
    /// The composite with the pass that shows on a screen, `bgra` or not.
    CompositeShowing,
    /// A grid's lay, ready for a screen `bgra` or not.
    GridLay,
    /// The export's passes, warmed on the export it is handed.
    ExportWarm,
    /// The effect chains' kernels, on the composite it is handed.
    Chains,
    BlurStrips,
    /// A plug-in of the source it is handed, cut as `flag` says.
    Plugin,
}

impl Bundle {
    fn named(name: &str) -> Option<Self> {
        Some(match name {
            "blurs" => Self::Blurs,
            "stroke" => Self::Stroke,
            "stampLanding" => Self::StampLanding,
            "fold" => Self::Fold,
            "ink" => Self::Ink,
            "celPixels" => Self::CelPixels,
            "floods" => Self::Floods,
            "selectionMasks" => Self::SelectionMasks,
            "grid" => Self::Grid,
            "wave" => Self::Wave,
            "compositeShowing" => Self::CompositeShowing,
            "gridLay" => Self::GridLay,
            "exportWarm" => Self::ExportWarm,
            "chains" => Self::Chains,
            "blurStrips" => Self::BlurStrips,
            "plugin" => Self::Plugin,
            _ => return None,
        })
    }

    /// Made on `engine` as each verb makes it, on this thread: what it
    /// made — null for one that hands nothing back — and whether it went
    /// well.
    ///
    /// # Safety
    /// As the verb's: `engine` — and `of`, for one handed it — is alive
    /// till this returns.
    unsafe fn made(self, engine: *const Engine, of: *mut c_void, flag: bool, source: &[u8]) -> (*mut c_void, bool) {
        fn handed<T>(made: *mut T) -> (*mut c_void, bool) {
            (made.cast(), !made.is_null())
        }
        // SAFETY: see the function's contract.
        unsafe {
            match self {
                Self::Blurs => handed(gpu_engine_blurs_new(engine)),
                Self::Stroke => handed(stroke_with_a_page_ahead(engine)),
                Self::StampLanding => handed(gpu_engine_stamp_landing_new(engine)),
                Self::Fold => handed(gpu_engine_fold_new(engine)),
                Self::Ink => handed(gpu_engine_ink_new(engine)),
                Self::CelPixels => handed(gpu_engine_cel_pixels_new(engine)),
                Self::Floods => handed(gpu_engine_floods_new(engine)),
                Self::SelectionMasks => handed(gpu_engine_selection_masks_new(engine)),
                Self::Grid => handed(gpu_engine_grid_new(engine)),
                Self::Wave => handed(gpu_engine_wave_new(engine)),
                Self::CompositeShowing => handed(gpu_engine_composite_showing(engine, flag)),
                Self::GridLay => {
                    let lay = gpu_engine_grid_lay_new(engine);
                    if !lay.is_null() {
                        gpu_engine_grid_lay_ready(lay, engine, flag);
                    }
                    handed(lay)
                }
                Self::ExportWarm => {
                    gpu_engine_export_warm(of.cast(), engine, flag);
                    (std::ptr::null_mut(), true)
                }
                Self::Chains => {
                    gpu_engine_composite_chains(of.cast(), engine);
                    (std::ptr::null_mut(), true)
                }
                Self::BlurStrips => (std::ptr::null_mut(), gpu_engine_blurs_compile_strips(engine)),
                Self::Plugin => handed(gpu_engine_plugin_open(engine, source.as_ptr(), source.len(), flag)),
            }
        }
    }
}

/// A bundle made off the app's isolates ([`gpu_engine_made_off`]): what it
/// made, and why where it was refused — the thread's last error, which
/// only that thread could read.
#[derive(Default)]
pub struct MadeOff {
    made: AtomicPtr<c_void>,
    refused: Mutex<String>,
}

/// The handle the app holds to a bundle made off its isolates — shared
/// with the thread making it, which writes what it made into it. Named, so
/// the scan that pairs a thing with its free (`one_handing_out`) reads it
/// as its own and not as every `Arc` the ABI hands out.
pub type HandedOff = Arc<MadeOff>;

/// Makes the bundle named `name` (UTF-8, `name_length` bytes) on `engine`
/// on a thread of its own, and tells `number` by `told` once it is made —
/// true where it went well: what it made is read from what this returns
/// ([`gpu_engine_made_off_made`]). `of` is what a bundle is made on — the
/// composite its chains are, the export its passes warmed —, `flag` the
/// screen's `bgra` or a plug-in's cut, `source` a plug-in's, copied here.
/// Null — with the last error — for a name no bundle has, or where no
/// thread could be made; nothing is told then.
///
/// # Safety
/// `engine` is live, and may be closed before `number` is told: the thread
/// that makes the bundle holds it (`HeldApart`). `of`, where the bundle is
/// made on one, is alive till then; `name` and `source` hold their lengths'
/// bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_made_off(
    engine: *const Engine,
    name: *const u8,
    name_length: usize,
    of: *mut c_void,
    flag: bool,
    source: *const u8,
    source_length: usize,
    told: Listener,
    number: u64,
) -> *mut HandedOff {
    let told = told.now();
    // SAFETY: see the function's contract.
    let (name, source) = unsafe { (bytes(name, name_length), bytes(source, source_length).to_vec()) };
    let Some(bundle) = std::str::from_utf8(name).ok().and_then(Bundle::named) else {
        let _: Option<()> = fail(format!("no bundle is named {}", String::from_utf8_lossy(name)));
        return std::ptr::null_mut();
    };
    let off = Arc::new(MadeOff::default());
    // SAFETY: see the function's contract.
    let engine = unsafe { &*engine }.held_apart();
    let (theirs, handed) = (Arc::clone(&off), Sent((engine, of)));
    let making = std::thread::Builder::new().name("gpu_engine_made_off".into()).spawn(move || {
        let (engine, of) = handed.taken();
        // SAFETY: the engine is held here, and `of` alive till `number` is
        // told (the function's contract).
        let (made, ok) = unsafe { bundle.made(&*engine, of, flag, &source) };
        theirs.made.store(made, Ordering::Release);
        if !ok {
            *theirs.refused.lock().unwrap_or_else(PoisonError::into_inner) = take_last_error();
        }
        told.tell(number, ok);
    });
    match making {
        Ok(_) => hands_bytes(off),
        Err(why) => {
            let _: Option<()> = fail(format!("no thread to make a bundle on: {why}"));
            std::ptr::null_mut()
        }
    }
}

/// What the bundle `off` made, once its number is told: null for one that
/// hands nothing back, or that was refused ([`gpu_engine_made_off_refused`]).
///
/// # Safety
/// `off` came from [`gpu_engine_made_off`], and is not let go of.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_made_off_made(off: *const HandedOff) -> *mut c_void {
    // SAFETY: see the function's contract.
    unsafe { &*off }.made.load(Ordering::Acquire)
}

/// Why the bundle `off` was refused, once its number is told — copied into
/// `buffer` as [`crate::copy_out`] copies; its whole length.
///
/// # Safety
/// `off` came from [`gpu_engine_made_off`], and is not let go of; `buffer`
/// holds `capacity` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_made_off_refused(
    off: *const HandedOff,
    buffer: *mut u8,
    capacity: usize,
) -> usize {
    // SAFETY: see the function's contract.
    let refused = unsafe { &*off }.refused.lock().unwrap_or_else(PoisonError::into_inner);
    copy_out(&refused, buffer, capacity)
}

/// Lets go of `off` — what it made stays the app's.
///
/// # Safety
/// `off` came from [`gpu_engine_made_off`], and is let go of once.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_made_off_free(off: *mut HandedOff) {
    // SAFETY: see the function's contract.
    unsafe { let_go_bytes(off) };
}

/// `length` bytes at `at` — none where there are none.
///
/// # Safety
/// `at` holds `length` bytes where `length` is not 0.
unsafe fn bytes<'a>(at: *const u8, length: usize) -> &'a [u8] {
    match length {
        0 => &[],
        // SAFETY: see the function's contract.
        length => unsafe { std::slice::from_raw_parts(at, length) },
    }
}
