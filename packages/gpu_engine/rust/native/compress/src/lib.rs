//! The cel compressor (R-COMP): zstd, memory to memory — the C engine's
//! `qa_compress.c` over zstd 1.5.6, in Rust (native-to-rust, 저장). The C
//! was the answer key until the connection round deleted it
//! (connection-round-checklist H, 2026-11-08): the tests hold every export
//! to what it answered, kept in the ledger and in `fixtures/c_frames.bin`.
//!
//! zstd is ported, not swapped for a Rust zstd: the one there is decodes
//! the same bytes 3.8 times slower and compresses at one level only
//! (native-to-rust 2026-11-06 10:01, measured on the 617 frames of a real
//! project) — a cel is decompressed in frame time when it is first looked
//! at, so the decoder's speed is the scrubbing speed. This one takes 0.97
//! to 0.99 of the C's time on those 617 frames (2026-11-06) — by the C's
//! own wide copies (`frame::execute_fast`): copied byte-exact, a sequence
//! at a time, it took 1.65 times the C's.
//!
//! Why zstd at all: cel blobs are compressed once per save and decompressed
//! **on the main isolate, in frame time**, every time a cold cel is promoted
//! to hot. Measured on a real 22.8MB project — deflate -9: 3.35ms the median
//! cel, 70ms the largest; zstd -9: **0.11ms** and 55ms. Smaller *and*
//! faster — 30× on the cel size that actually occurs. deflate was not a bad
//! choice; it is simply older than the problem. ⛔What was rejected, and why:
//! - **xz / LZMA** — 30% smaller than deflate but the slowest to decompress
//!   of everything measured. The cost would land on the promotion path.
//! - **OpenZL** (Meta, 2025) — format-aware and genuinely aimed at data like
//!   ours, but its README says the compressed format *will* change, and it
//!   needed C++17 in a native build that was C. A project file is the wrong
//!   place to take a moving format. Worth measuring again when it settles.
//! - **A newer general codec** — there is not one that beats zstd on the
//!   axis that binds us (decompress speed at a good ratio).
//!
//! ↩️(This was the vendored zstd's `README.anicel.md`, which went with the
//! amalgamation — zstd 1.5.6, tag `v1.5.6`, commit `794ea1b` — in the
//! connection round.)
//!
//! The decoder and the level-9 compressor ([`compress`], which says why
//! there is one level).
//!
//! The contract with Dart mirrors the rest of the engine: the caller owns
//! both buffers, sizes are exact, and a failure is a zero/negative return
//! rather than a partial write.

// The checkout this crate is built from, different in each: a build that
// another checkout left in the shared target folder is built again here,
// never run as this one's (gpu_engine's kernels/shared/one_checkout.rs).
const _CHECKOUT: Option<&str> = option_env!("QA_CHECKOUT");

mod bits;
mod encode;
mod frame;
pub mod frame_header;
mod fse;
mod huffman;
pub mod pcm16;
mod sequences;
mod unpress;
pub use unpress::Unpress;
mod xxhash;

pub use encode::Press;

/// A frame that cannot be decoded, for whatever reason: the C's error
/// codes all come out of the exports as the same 0.
#[derive(Debug, PartialEq, Eq)]
pub(crate) struct Corrupt;

/// `ZSTD_MAX_INPUT_SIZE`: the bound refuses sizes it could overflow on.
const MAX_INPUT: usize = if usize::BITS == 64 { 0xFF00_FF00_FF00_FF00u64 as usize } else { 0xFF00_FF00 };
/// `ZSTD_error_srcSize_wrong`, which `ZSTD_compressBound` answers as a
/// negative size.
const SRC_SIZE_WRONG: usize = 72;

/// `ZSTD_compressBound`.
fn compress_bound(size: usize) -> usize {
    const SMALL: usize = 128 << 10;
    if size >= MAX_INPUT {
        return 0usize.wrapping_sub(SRC_SIZE_WRONG);
    }
    size + (size >> 8) + if size < SMALL { (SMALL - size) >> 11 } else { 0 }
}

/// The most bytes `src_size` can compress to — the caller sizes its
/// destination with this before compressing.
#[unsafe(no_mangle)]
pub extern "C" fn qa_zstd_compress_bound(src_size: i64) -> i64 {
    if src_size <= 0 {
        return 0;
    }
    compress_bound(src_size as usize) as i64
}

/// The exact decompressed size a frame states, or -1 when the frame does
/// not carry one (zstd allows that; every frame this app writes does).
///
/// # Safety
/// `src` is null or holds `src_size` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_zstd_decompressed_size(src: *const u8, src_size: i64) -> i64 {
    if src.is_null() || src_size <= 0 {
        return -1;
    }
    // SAFETY: the caller's contract.
    let src = unsafe { std::slice::from_raw_parts(src, src_size as usize) };
    match frame_header::content_size(src) {
        frame_header::UNKNOWN | frame_header::ERROR => -1,
        size => size as i64,
    }
}

/// Every frame of `src` decompressed into `dst` (`ZSTD_decompress`): the
/// bytes written, or None when it does not decode — for the crates that
/// read zstd themselves.
pub fn decompress(dst: &mut [u8], src: &[u8]) -> Option<usize> {
    frame::decompress(dst, src).ok()
}

/// Decompresses into `dst`, answering the byte count, or 0 on failure.
///
/// # Safety
/// `dst` is null or holds `dst_capacity` bytes; `src` is null or holds
/// `src_size`; the two do not overlap.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_zstd_decompress(dst: *mut u8, dst_capacity: i64, src: *const u8, src_size: i64) -> i64 {
    if dst.is_null() || src.is_null() || dst_capacity <= 0 || src_size <= 0 {
        return 0;
    }
    // SAFETY: the caller's contract.
    let (dst, src) = unsafe {
        (std::slice::from_raw_parts_mut(dst, dst_capacity as usize), std::slice::from_raw_parts(src, src_size as usize))
    };
    frame::decompress(dst, src).map_or(0, |written| written as i64)
}

/// The frame `src` is, to be decompressed a stretch at a time ([`Unpress`]):
/// null where it is none that is read so ([`Unpress::new`]).
/// [`qa_zstd_unpress_close`]'s to free; `src` is read before this returns.
///
/// # Safety
/// `src` is null or holds `src_size` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_zstd_unpress_open(src: *const u8, src_size: i64) -> *mut Unpress {
    if src.is_null() || src_size <= 0 {
        return std::ptr::null_mut();
    }
    // SAFETY: the caller's contract.
    let src = unsafe { std::slice::from_raw_parts(src, src_size as usize) };
    Unpress::new(src).map_or(std::ptr::null_mut(), |unpress| Box::into_raw(Box::new(unpress)))
}

/// How much of what `unpress`'s frame holds is still to be decompressed.
///
/// # Safety
/// `unpress` is [`qa_zstd_unpress_open`]'s, not closed, and in no other
/// call.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_zstd_unpress_left(unpress: *const Unpress) -> i64 {
    // SAFETY: the caller's contract.
    unsafe { unpress.as_ref() }.map_or(0, |unpress| unpress.left() as i64)
}

/// The room [`qa_zstd_unpress_fill`] is given to leave `count` bytes not
/// read yet, where the frame holds as many ([`Unpress::room_for`]).
///
/// # Safety
/// `unpress` as [`qa_zstd_unpress_left`] asks.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_zstd_unpress_room(unpress: *const Unpress, count: i64) -> i64 {
    // SAFETY: the caller's contract.
    unsafe { unpress.as_ref() }.map_or(0, |unpress| unpress.room_for(count.max(0) as usize) as i64)
}

/// Decompresses on into the `capacity` bytes at `out` ([`Unpress::fill`]):
/// 1, or 0 where the frame does not decode. `at` is two numbers, told and
/// answered: how far `out` is read, and how far it is filled.
///
/// # Safety
/// `unpress` as [`qa_zstd_unpress_left`] asks; `out` holds `capacity`
/// bytes and `at` its two numbers, in no other call's hands.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_zstd_unpress_fill(unpress: *mut Unpress, out: *mut u8, capacity: i64, at: *mut [i64; 2]) -> i64 {
    if unpress.is_null() || out.is_null() || at.is_null() || capacity < 0 {
        return 0;
    }
    // SAFETY: the caller's contract.
    let (unpress, out, at) = unsafe { (&mut *unpress, std::slice::from_raw_parts_mut(out, capacity as usize), &mut *at) };
    // A number below nothing is one past the buffer, refused as that is.
    let [mut read, mut have] = at.map(|number| number as usize);
    let filled = unpress.fill(out, &mut read, &mut have).is_ok();
    *at = [read as i64, have as i64];
    i64::from(filled)
}

/// `unpress` freed: 1 when all it holds was decompressed and the frame was
/// all there was, as [`qa_zstd_decompress`] asks of one it decodes, else 0.
///
/// # Safety
/// `unpress` as [`qa_zstd_unpress_least`] asks; it is gone after this.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_zstd_unpress_close(unpress: *mut Unpress) -> i64 {
    if unpress.is_null() {
        return 0;
    }
    // SAFETY: the caller's contract.
    i64::from(unsafe { Box::from_raw(unpress) }.whole())
}

/// `src` compressed at level 9 into `dst` — the frame the C engine's
/// `qa_zstd_compress(…, 9)` wrote: the bytes written, or None when they do
/// not fit (`qa_zstd_compress_bound` is room enough) or `src` is empty.
///
/// THE LEVEL, AND THERE IS EXACTLY ONE (moved here from the app's
/// `anicelZstdLevel` when the level left the contract with Dart,
/// connection-round-checklist H, 관제 2026-11-08 06:21 — a level the caller
/// could pass was a wrong state the contract could hold).
///
/// 🪦19 WAS OFFERED AND REJECTED — 유저 확정 2026-08-30: 「9로통일이고
/// 19의 남은잔재는 깔끔하게 삭제하고싶어」. The numbers that settled it,
/// re-measured on cels from a real project, because the 「6ms → 30ms on a
/// 1MB cel」 that used to stand there did NOT reproduce:
///
/// | cel    | level 9 | level 19 |     | smaller |
/// |--------|---------|----------|-----|---------|
/// | 512KB  | 4.1ms   | 48ms     | 12× | 6–8%    |
/// | 768KB  | 4.1ms   | 50ms     | 12× | 6.9%    |
/// | 17.9MB | 256ms   | 5.4s     | 21× | 10.1%   |
///
/// So 19 bought 6–10% for 12–21× the compression time, and the multiplier
/// GREW with the cel — one big cel costs five seconds. Reading is
/// unaffected either way (1,522 MB/s against 1,496, which is noise), so
/// the whole cost sat on the save.
///
/// ⛔And it could never have been a simple flag on 「save」: a cel's level
/// is fixed when it COOLS (the app's `BrushFrameStore._coolLoop`), and a
/// save hands cold and file-backed bytes through untouched. Offering it
/// meant re-inflating and re-compressing every cel a save would otherwise
/// have copied — which is exactly the incremental-append fast path.
///
/// ⛔22 was never offered either: 0.4% smaller than 19 and 36× slower on
/// the same cel (measured 2026-08-29).
///
/// ⚠️This paragraph is the record, not a proposal. Anyone reaching for a
/// second level should read the table first.
pub fn compress(dst: &mut [u8], src: &[u8]) -> Option<usize> {
    encode::compress(dst, src)
}

/// Compresses `src` into `dst` at the one level ([`compress`]), answering
/// the byte count, or 0 when it does not fit or there is nothing to
/// compress. ↩️The C engine's took the level as a fifth argument, and the
/// app passed 9 alone.
///
/// # Safety
/// `dst` is null or holds `dst_capacity` bytes; `src` is null or holds
/// `src_size`; the two do not overlap.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_zstd_compress(dst: *mut u8, dst_capacity: i64, src: *const u8, src_size: i64) -> i64 {
    if dst.is_null() || src.is_null() || dst_capacity <= 0 || src_size <= 0 {
        return 0;
    }
    // SAFETY: the caller's contract.
    let (dst, src) = unsafe {
        (std::slice::from_raw_parts_mut(dst, dst_capacity as usize), std::slice::from_raw_parts(src, src_size as usize))
    };
    compress(dst, src).map_or(0, |written| written as i64)
}

/// A frame of `size` bytes that come a piece at a time
/// ([`qa_zstd_press_push`]) — the bytes [`qa_zstd_compress`] writes of them
/// held whole ([`encode::Press`], which says what is held instead) — or null
/// where there is no frame of so many. [`qa_zstd_press_close`]'s to free.
#[unsafe(no_mangle)]
pub extern "C" fn qa_zstd_press_open(size: i64) -> *mut Press {
    let press = usize::try_from(size).ok().and_then(Press::new);
    press.map_or(std::ptr::null_mut(), |press| Box::into_raw(Box::new(press)))
}

/// The next `size` bytes of the input: how many of the frame are written
/// and not taken yet ([`qa_zstd_press_take`]), or -1, nothing read, when
/// they are more than the input has left.
///
/// # Safety
/// `press` is [`qa_zstd_press_open`]'s, not closed, and in no other call;
/// `src` holds `size` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_zstd_press_push(press: *mut Press, src: *const u8, size: i64) -> i64 {
    if press.is_null() || src.is_null() || size <= 0 {
        return -1;
    }
    // SAFETY: the caller's contract.
    let (press, src) = unsafe { (&mut *press, std::slice::from_raw_parts(src, size as usize)) };
    press.push(src).map_or(-1, |written| written as i64)
}

/// What is written of the frame and not taken yet, into `dst`: as many bytes
/// as the last [`qa_zstd_press_push`] answered.
///
/// # Safety
/// `press` as [`qa_zstd_press_push`] asks; `dst` holds that many bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_zstd_press_take(press: *mut Press, dst: *mut u8) {
    if press.is_null() || dst.is_null() {
        return;
    }
    // SAFETY: the caller's contract.
    unsafe {
        let written = (*press).written();
        std::ptr::copy_nonoverlapping(written.as_ptr(), dst, written.len());
        (*press).take();
    }
}

/// `press` freed: 1 when every byte of its input had come and the frame is
/// whole, else 0.
///
/// # Safety
/// `press` as [`qa_zstd_press_push`] asks; it is gone after this.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_zstd_press_close(press: *mut Press) -> i64 {
    if press.is_null() {
        return 0;
    }
    // SAFETY: the caller's contract.
    i64::from(unsafe { Box::from_raw(press) }.whole())
}

/// The `size` bytes at `data`, predicted in place as 16-bit PCM of
/// `channels` channels ([`pcm16`]) — a conform's block, before the app's
/// writer hands it to [`qa_zstd_compress`] and names it in the framed index
/// by [`qa_pcm16_filter_id`]. 1, or 0 — nothing touched — where `channels`
/// is not a count the index can name.
///
/// # Safety
/// `data` is null or holds `size` bytes the caller lets this write.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_pcm16_predict(data: *mut u8, size: i64, channels: i64) -> i64 {
    let Some(channels) = usize::try_from(channels).ok().filter(|&n| pcm16::filter_id(n).is_some()) else {
        return 0;
    };
    if data.is_null() || size <= 0 {
        return 0;
    }
    // SAFETY: the caller's contract.
    pcm16::predict(unsafe { std::slice::from_raw_parts_mut(data, size as usize) }, channels);
    1
}

/// The byte a framed index carries beside each block
/// [`qa_pcm16_predict`] predicted for `channels` channels, or 0 where it
/// can name none.
#[unsafe(no_mangle)]
pub extern "C" fn qa_pcm16_filter_id(channels: i64) -> i64 {
    usize::try_from(channels).ok().and_then(pcm16::filter_id).map_or(0, i64::from)
}

#[cfg(test)]
mod tests;
