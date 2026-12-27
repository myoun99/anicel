//! Anicel's GPU engine (gpu-engine-skeleton). Measurement only so far —
//! nothing in the app calls it yet.
//!
//! One place per job, so an area's session writes only its own folder
//! (the frame posted on gpu-engine-skeleton, 2026-11-05):
//! - `device` — the wgpu device every kernel runs on.
//! - `platform` — the texture Flutter shows, one file per platform.
//! - `kernels/<area>` — an area's shaders, its C ABI and its GPU tests.
//! - `fingerprint` — the CRC-32 pinned bytes are compared by.
//! - `screen_reads` — what Flutter's GPU has still to read of a screen.
//! - `submits` — what the GPU was handed and has not said it finished.
//! - `took` — how long each place of the engine took, while it is timed.
//! - `testing` — what the GPU tests share.

// The checkout this crate is built from, different in each: a build that
// another checkout left in the shared target folder is built again here,
// never run as this one's (kernels/shared/one_checkout.rs).
const _CHECKOUT: Option<&str> = option_env!("QA_CHECKOUT");

mod clock;
mod device;
mod fingerprint;
mod kernels;
mod off;
mod platform;
mod screen_reads;
mod submits;
mod took;
mod told;
mod uploads;
#[cfg(test)]
mod testing;

// THE APP LOADS ONE RUST LIBRARY, AND IT CARRIES EACH native/ CRATE THE APP
// CALLS (connection-round-checklist A; the fx plugin host first, 관제
// 2026-11-08 03:39): a crate this one depends on but never names is not
// linked, and its extern "C" functions are not exported (Cargo.toml's
// workspace note, measured 2026-11-06) — named here, they are.
//
// The sound decoder (H ⑤, 관제 2026-11-08 20:18): `qa_audio_decode_*` and
// `qa_audio_stream_*` are answered here, and the C's are gone — the last of
// its media, so the C engine is the raster engine alone. The app binds them
// with `@Native` (qa_audio_decoder.dart), for the reason the device's note
// below gives.
pub use audio;
// The device and the mixer it plays (H, 관제 2026-11-08 07:26): the
// `qa_audio_device_*` · `qa_audio_capture_*` · `qa_audio_buffer_*` doors and
// `qa_audio_mix` · `qa_audio_bus_to_*` · `qa_audio_*_sizeof` — with the
// conform's resampler, `qa_audio_resample*` · `qa_audio_resampler_*` (H,
// 05:58), and a sound row's `qa_audio_filter*` (its equalizer, compressor
// and noise removal, 11-17 · 11-18 — a voice take's noise removal too,
// board voice-take-denoise-lands-late) — are answered here, and the C's
// are gone in the same landing. 🚨The app binds them with
// `@Native` (qa_audio_device.dart, qa_audio_native.dart) — never through
// `DynamicLibrary.process()`, which on Apple's searches the C linked into
// the executable first: while both carried a name, its answer was the
// order the images loaded in (타임라인/콘티 06:17).
pub use audio_device;
pub use audio_mix;
pub use compress;
pub use display;
// Windows' file window on a thread of its own (card
// the-app-stands-while-windows-builds-its-file-window, 2026-12-26):
// `qa_file_window_*` are answered here (windows_file_window.dart).
pub use file_window;
// A file opened, read and written while Dart's collector is free to run
// (card the-app-halts-for-two-seconds-just-after-the-pen-is-down,
// 2026-12-25): `qa_file_*` are answered here, each called from Dart as
// native code that holds nothing of its heap's (app_file.dart).
pub use files;
// The still decoder (a-raster-import-goes-gpu-cpu-gpu-cpu-Q2, 2026-11-15):
// `qa_image_decode_jpg_*` are answered here — a JPEG read on the worker
// that lays it (qa_image_decoder.dart).
pub use image_decode;
pub use image_encode;
// The span reader and the movie writer and reader (H, 관제 2026-11-08 06:56
// ③④): `qa_media_span_*` · `qa_video_export_*` · `qa_video_decode_*` are
// answered here, and the C's are gone — ↩️the span's five last, with the C's
// audio decoder they stayed for (관제 03:59). The app binds these with
// `@Native`, for the reason the device's note above gives.
pub use media;
// The four memory questions (H, 관제 2026-11-08 14:51):
// `qa_physical_memory_bytes` · `qa_process_footprint_bytes` ·
// `qa_available_memory_bytes` · `qa_app_memory_limit_bytes` are answered
// here, and the C's are gone.
pub use memory;
pub use pen;
// A tile's bytes premultiplied for its picture's upload (board
// what-still-runs-on-the-cpu, 2026-11-13): `qa_premultiply_rgba_copy` is
// answered here, and the C's is gone. The app binds it with `@Native`
// (premultiplied_copy.dart).
pub use premultiply;
// A dialogue's reading drafted (I-217, 유저 2026-12-12 「앱이 초안 + 손으로
// 고침」): `qa_reading_draft` · `qa_reading_release` are answered here. The
// app binds them with `@Native` (reading_draft.dart).
pub use reading;
// Where the app's threads stood while its own, or the engine's in a job
// (`EngineThread::works`), gave no turn (card
// the-app-halts-for-two-seconds-just-after-the-pen-is-down, 2026-12-24):
// `qa_stands_beat` is answered here (app_stands.dart).
pub use stands;
// A tile's block of pixels (board what-still-runs-on-the-cpu,
// 2026-11-12): `qa_tile_alloc` · `qa_tile_free` are answered here, and
// the C's are gone — with `qa_tile_blocks_laid` · `qa_tile_blocks_held`,
// the blocks' books a test reads. ↩️`qa_tile_pool_cached_bytes` ·
// `qa_tile_pool_trim` · `qa_tile_pool_set_byte_cap` went with the lists a
// freed block waited on (2026-11-21). The app binds them with `@Native`
// (tile_blocks.dart), so a block is the process's whichever isolate asks
// for it or frees it.
pub use tile_blocks;
pub use video;

// The Runner finds the pen ledger's class by name (ios/Runner/
// AppDelegate.swift), and an initializer of the pen crate registers it as
// the image it is in loads — this library, carried here: no code calls the
// initializer, and it must be linked all the same (보드/인프라 2026-11-08
// 03:49 ⓔ). The test binary links the crate as the library does.
#[cfg(all(test, target_vendor = "apple"))]
#[test]
fn the_pen_ledger_s_class_is_registered_as_the_library_loads() {
    assert!(objc2::runtime::AnyClass::get(c"QaPenLedger").is_some());
}

use std::cell::RefCell;

thread_local! {
    static LAST_ERROR: RefCell<String> = const { RefCell::new(String::new()) };
}

/// Records `message` as this thread's last error, for the caller to read
/// through `gpu_engine_last_error` after a call reports failure.
pub(crate) fn fail<T>(message: impl Into<String>) -> Option<T> {
    LAST_ERROR.with(|last| *last.borrow_mut() = message.into());
    None
}

/// This thread's last error, as [`fail`] recorded it.
pub(crate) fn last_error() -> String {
    LAST_ERROR.with(|last| last.borrow().clone())
}

/// This thread's last error, taken from it: a verb's body runs on the
/// engine's thread with its caller's (`Callers`, in `device.rs`).
pub(crate) fn take_last_error() -> String {
    LAST_ERROR.with(RefCell::take)
}

/// `error`, this thread's last error from here on ([`take_last_error`]).
pub(crate) fn put_last_error(error: String) {
    LAST_ERROR.with(|last| *last.borrow_mut() = error);
}

/// Copies `text` into a caller's buffer of `capacity` bytes; returns its
/// full length, which may exceed `capacity`.
pub(crate) fn copy_out(text: &str, buffer: *mut u8, capacity: usize) -> usize {
    let bytes = text.as_bytes();
    if !buffer.is_null() && capacity > 0 {
        let count = bytes.len().min(capacity);
        // SAFETY: the caller hands a buffer of `capacity` bytes.
        unsafe { std::ptr::copy_nonoverlapping(bytes.as_ptr(), buffer, count) };
    }
    bytes.len()
}

/// Copies this thread's last error (UTF-8) into `buffer`; returns its
/// full length.
///
/// # Safety
/// `buffer` holds `capacity` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn gpu_engine_last_error(buffer: *mut u8, capacity: usize) -> usize {
    LAST_ERROR.with(|last| copy_out(&last.borrow(), buffer, capacity))
}
