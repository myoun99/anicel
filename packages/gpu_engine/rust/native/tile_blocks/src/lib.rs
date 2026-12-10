//! A tile's block of pixels (connection round; the C was qa_engine.c's tile
//! allocator, R20-E1).
//!
//! A tile's pixels live in native memory (`BitmapTile`), one block a tile:
//! asked of the allocator, and given back to it as its tile lets go. A
//! freed block is never handed to another ask: it waits only for the
//! freeing thread ([`free_given_back`]).
//!
//! 🗣️유저 2026-11-21 05:02 (card cel-originals-are-held-twice-in-ram-and-
//! on-the-gpu, Q7 「none 풀을 아예 안 둔다」, 관제 채팅): 「타일풀은 아예
//! 없애는걸로 가자」 — and before it 「근본적으로 타일풀을 없애는건? …
//! 펜에만 안버벅이면 전혀 문제없지않나싶은데」.
//! ↩️Till then a freed block parked here on a list of its exact size, up
//! to a cap the app's memory allowance set, and was handed straight back
//! to the next ask of that size: the lists held 2,159.8 MB of nobody's
//! picture on the user's PC (the memory tab, 03:22 that day).
//!
//! 🔬WHAT THE LISTS BOUGHT, which is what an ask pays now (65,536-byte
//! blocks, each written whole). 2026-11-12, MSVC: 1024 laid and then
//! freed, over and over — 9 µs a block from the lists, 43 µs from malloc;
//! one laid and freed at a time the two were the same (1.2 µs).
//! 2026-11-21, the app's own blocks on the main PC, the machine busy:
//! laid right after the lists were emptied +3 µs a block (112: +0.3 ms ·
//! 2,240: +6 ms); after 0.7 s of rest 112: +0.6 ms · 290: +0.4 ms · 2,240
//! at once on one thread +48 ms; a parked cel thawed (152 blocks) 28.7 ms
//! with the lists full, 26.6 ms emptied — nothing to tell apart.
//! A pen's stroke asks for none: it is drawn on the engine's tiles.
//! ⚠️NOT MEASURED: whether the pages of a freed block go back to the OS
//! on Android and iOS as they do on Windows (기기 대기 — the card).
//! ↩️The C's first reason was the C brush's: every commit adopted its
//! scratch buffers as finished tiles (R19-Z), so a full-canvas 8K fill
//! paid ~1024 fresh mallocs. That commit went with the brush (C ABI 80).
//!
//! 🚨THE COLLECTOR'S THREAD FREES NOTHING (card keep-every-save-light-and-
//! every-file-small, 저장 2026-12-05). `qa_tile_free` is the Dart
//! `NativeFinalizer`'s callback, and Dart runs a finalizer inside the
//! collection that found its tile gone: with the isolate stopped. It only
//! hands the block to the freeing thread, which gives it back to the
//! allocator — every block another hand frees goes the same road.
//! 🔬Surface Pro 11 (8 processors), the app's blocks given back on one
//! thread, a page of each written: 2,000 in the order laid 11 ms · shuffled
//! 21 ms; 5,000 32 · 71 ms; 20,000 152 ms · 1,290 ms — 5.7 to 64.5 µs a
//! block, the allocator's own work. And a big TVPaint project parked
//! behind (あるふぁYOU c28, 393 cels, `flutter test`, two lanes): 6 old-
//! generation collections in 22 s, each 64.7–120.1 ms on the UI isolate,
//! of which the phases the VM records came to 12–15 ms; the UI isolate's
//! samples stood in the heap's free (`NtFreeVirtualMemory` ·
//! `RtlSizeHeap`), and its longest stops were 225–389 ms. Handed off, the
//! same park (one run before, two after): its collections 70.5–115.7 ms,
//! 461 ms in all → 12.2–32.0 ms, 81 · 95 ms; the longest stop 256 → 108 ·
//! 208 ms, and in that 208 ms no collection ran nor anything the VM
//! records on the UI isolate — by the measurements of 2026-12-08, the
//! freeing thread's turn, given back in one breath, held the allocator in
//! most such stops ([`in_bites`]).
//! ↩️Till then the collector's thread gave each block back itself.
//!
//! The allocator is asked from any thread, and the books are behind one
//! lock.

// The checkout this crate is built from, different in each: a build that
// another checkout left in the shared target folder is built again here,
// never run as this one's (gpu_engine's kernels/shared/one_checkout.rs).
const _CHECKOUT: Option<&str> = option_env!("QA_CHECKOUT");

use std::alloc::{Layout, alloc, dealloc};
use std::ffi::c_void;
use std::ptr::null_mut;
use std::sync::{Condvar, Mutex, MutexGuard, OnceLock};
use std::thread;

#[cfg(test)]
mod tests;

/// What stands before a block's bytes: the byte length it was asked at,
/// which the allocator is told again as the block goes back. Sixteen bytes
/// at sixteen, so the bytes after it are aligned for any read of a pixel.
#[repr(C, align(16))]
struct Head {
    size: i64,
}

/// What the books say of the blocks of one size.
struct Book {
    size: i64,
    /// How many were ever laid.
    laid: i64,
    /// How many of them are held now.
    held: i64,
}

/// THE BOOKS — each size's blocks laid and held, the process's one count
/// whichever thread asks. They are a test's eyes
/// ([`qa_tile_blocks_laid`], [`qa_tile_blocks_held`]): no list is left to
/// find a freed block on, and the allocator answers nobody what it holds.
/// By size, so that a test asks at a size no tile of its process wears and
/// reads its own blocks alone — a tile collected meanwhile frees at
/// another.
static BOOKS: Mutex<Vec<Book>> = Mutex::new(Vec::new());

/// The books, locked. No step under the lock can unwind — a book that
/// cannot be added aborts — so a poisoned lock holds books as whole as
/// any.
fn books() -> MutexGuard<'static, Vec<Book>> {
    BOOKS.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// The book of `size`, opened where no block of it was laid yet.
fn book_of(books: &mut Vec<Book>, size: i64) -> &mut Book {
    let at = match books.iter().position(|book| book.size == size) {
        Some(at) => at,
        None => {
            books.push(Book { size, laid: 0, held: 0 });
            books.len() - 1
        }
    };
    &mut books[at]
}

/// What the book of `size` says by `read` — nothing where none was laid.
fn read_of(size: i64, read: impl Fn(&Book) -> i64) -> i64 {
    books().iter().find(|book| book.size == size).map_or(0, read)
}

/// The heads of the blocks freed and not yet given back to the allocator,
/// as addresses — the freeing thread's to give back ([`free_given_back`]).
static GIVEN_BACK: Mutex<Vec<usize>> = Mutex::new(Vec::new());

/// Wakes the freeing thread at each block handed to it — a word to no one
/// while it is giving back a turn's. ↩️Woken only as [`GIVEN_BACK`] stopped
/// being empty, no test could tell a wake missed: the tests free beside
/// each other, and another's block woke it.
static GIVEN: Condvar = Condvar::new();

/// Whether the freeing thread runs: started by the first block laid, so
/// that the collector's thread never starts it. Where it could not be
/// started, each hand that frees a block gives it back itself.
static FREER: OnceLock<bool> = OnceLock::new();

/// The blocks freed, locked. A push or a swap cannot unwind, so a poisoned
/// lock holds them as whole as any.
fn given_back() -> MutexGuard<'static, Vec<usize>> {
    GIVEN_BACK.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
}

fn start_the_freer() -> bool {
    thread::Builder::new()
        .name("tile blocks: give back".into())
        .spawn(free_given_back)
        .is_ok()
}

/// THE FREEING THREAD: gives back to the allocator, in turns, every block
/// freed since its last turn ([`in_bites`]).
fn free_given_back() {
    let mut taken = Vec::new();
    loop {
        {
            let mut given = given_back();
            while given.is_empty() {
                given = GIVEN.wait(given).unwrap_or_else(|poisoned| poisoned.into_inner());
            }
            // Its room goes back to the hands that free, for the next turn.
            std::mem::swap(&mut *given, &mut taken);
        }
        in_bites(
            &mut taken,
            // SAFETY: a head `qa_tile_free` was handed, which nothing holds.
            |head| unsafe { give_back(head as *mut Head) },
            || thread::sleep(REST),
        );
    }
}

/// How many blocks the freeing thread gives back before it rests
/// ([`in_bites`]).
const BITE: usize = 64;

/// How long it rests between two bites.
const REST: std::time::Duration = std::time::Duration::from_micros(500);

/// Gives every block `taken` holds to `give` — by address, so that blocks
/// next to each other are given back one after the other — [`BITE`] at a
/// time, with a `rest` between two bites.
///
/// 🔬By address: Surface Pro 11, 20,000 blocks of a tile's size, a page of
/// each written, given back in a shuffled order 713 · 891 ms, sorted by
/// address first 142 · 258 ms (a collection frees its tiles in no order of
/// theirs).
///
/// 🚨IN BITES, because a turn given back in one breath held the allocator
/// from every other thread (card keep-every-save-light-and-every-file-
/// small, 저장 2026-12-08). A collection hands over thousands of blocks at
/// once, and while they went back the UI isolate stood: 🔬Surface Pro 11,
/// あるふぁYOU c28 parked behind (393 cels, `flutter test`, two lanes,
/// four runs each), its longest stops 57 · 57 · 178 · 94 ms with seven
/// over 50 ms, no collection nor anything the VM records in them, and its
/// few samples there waiting in the kernel (`ZwWaitForAlertByThreadId`).
/// Given back 64 at a time with half a millisecond between, seven runs:
/// 36 · 28 · 49 · 78 · 105 · 32 · 30 ms with three over 50 ms, and the
/// cels parked sooner (19.6–22.6 s after the open against 21.0–23.1 s) —
/// the lanes ask the allocator too. ⚠️FEWER, NOT NONE: what stands the UI
/// isolate in the stops left — of the same look, few samples, nothing
/// recorded — is not read. Nor which lock this was: the process heap's is
/// what the samples suggest. ↩️It gave back a turn in one breath from
/// 2026-12-05, when the blocks left the collector's thread.
fn in_bites(taken: &mut Vec<usize>, mut give: impl FnMut(usize), mut rest: impl FnMut()) {
    taken.sort_unstable();
    for (at, head) in taken.drain(..).enumerate() {
        if at > 0 && at % BITE == 0 {
            rest();
        }
        give(head);
    }
}

/// Gives the block behind `head` back to the allocator.
///
/// # Safety
/// `head` stands before what [`qa_tile_alloc`] answered, and nothing holds
/// that.
unsafe fn give_back(head: *mut Head) {
    // SAFETY: written when the block was made (the caller's promise).
    let size = unsafe { (*head).size };
    let layout = layout_of(size).expect("the layout it was made at");
    // SAFETY: made at this layout, and nobody's.
    unsafe { dealloc(head.cast(), layout) };
}

/// A block of `size` bytes behind its head, as the allocator is asked for
/// it — None for a size no block has.
fn layout_of(size: i64) -> Option<Layout> {
    let bytes = usize::try_from(size).ok()?.checked_add(size_of::<Head>())?;
    Layout::from_size_align(bytes, align_of::<Head>()).ok()
}

/// A block of `size` bytes, fresh from the allocator — null where `size`
/// is none, or the allocator has no more. ⚠️Its bytes are whatever the
/// allocator left there: whoever asks writes every one.
#[unsafe(no_mangle)]
pub extern "C" fn qa_tile_alloc(size: i64) -> *mut c_void {
    if size <= 0 {
        return null_mut();
    }
    let Some(layout) = layout_of(size) else {
        return null_mut();
    };
    FREER.get_or_init(start_the_freer);
    // SAFETY: the layout holds a head at the least, so it is not
    // zero-sized.
    let head = unsafe { alloc(layout) }.cast::<Head>();
    if head.is_null() {
        return null_mut();
    }
    // SAFETY: fresh, and big enough for a head.
    unsafe { head.write(Head { size }) };
    {
        let mut books = books();
        let book = book_of(&mut books, size);
        book.laid += 1;
        book.held += 1;
    }
    // SAFETY: the block's bytes start where its head ends.
    unsafe { head.add(1).cast() }
}

/// Lets `pixels` go: no longer held by the books, and handed to the
/// freeing thread to give back to the allocator. The signature is Dart's
/// `NativeFinalizerFunction`: a tile's finalizer calls this, inside a
/// collection.
///
/// # Safety
/// `pixels` is null, or what [`qa_tile_alloc`] answered and nothing holds.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_tile_free(pixels: *mut c_void) {
    if pixels.is_null() {
        return;
    }
    // SAFETY: its head stands before it (the caller's promise), written
    // when the block was made.
    let (head, size) = unsafe {
        let head = pixels.cast::<Head>().sub(1);
        (head, (*head).size)
    };
    book_of(&mut books(), size).held -= 1;
    if FREER.get() == Some(&true) {
        given_back().push(head as usize);
        GIVEN.notify_one();
        return;
    }
    // SAFETY: the caller's no longer.
    unsafe { give_back(head) };
}

/// How many blocks of exactly `size` bytes this process ever laid.
#[unsafe(no_mangle)]
pub extern "C" fn qa_tile_blocks_laid(size: i64) -> i64 {
    read_of(size, |book| book.laid)
}

/// How many blocks of exactly `size` bytes are held now: laid, and not
/// given back.
#[unsafe(no_mangle)]
pub extern "C" fn qa_tile_blocks_held(size: i64) -> i64 {
    read_of(size, |book| book.held)
}
