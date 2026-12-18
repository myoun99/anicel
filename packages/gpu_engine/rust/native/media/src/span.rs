//! The one reader of a medium stored in a span of a file — as its own
//! bytes, or framed in zstd blocks — read a window at a time, for every
//! decoder in this library and for Dart. ↩️The C engine's `qa_media_span.c`
//! until the connection round deleted it (connection-round-checklist H,
//! 2026-11-08).
//!
//! 🚨★★★**THERE WERE THREE READERS OF A PLAIN SPAN AND NONE OF A FRAMED
//! ONE.** The audio decoder's cursor read `base + position` through a
//! `FILE*`, the Windows byte stream through `ReadFile`, Apple's resource
//! loader through `NSFileHandle` — the same three lines each time, and each
//! file carried a comment warning that getting them wrong reads the
//! archive's own header as media. A FRAMED span (a medium the save
//! compressed in blocks, see `media_blob_codec.dart`) had no native reader
//! at all, so every OS decoder needed the original file, and the sound of a
//! carried movie was assembled whole in memory before anything could decode
//! it (2026-09-24, board `carried-movie-compressed`: 유저 「압축 유지 +
//! 풀면서 디코더에 먹이는 리더를 플랫폼마다 만든다」, 「최대한 통일할거
//! 통일해줘」).
//!
//! ⚠️THE FORMAT IS WRITTEN IN ONE PLACE, AND IT IS NOT HERE — the writer is
//! `writeMediaBlob` in Dart. This reads what that writes, and
//! `test/services/media/framed_media_reads_only_the_blocks_it_needs_test.dart`
//! reads files that writer wrote through this, so the two cannot drift
//! unseen:
//!
//! ```text
//!   u32  blockBytes   uncompressed bytes per block
//!   u64  totalLength  uncompressed length of the whole medium
//!   u32  blockCount
//!   u32  ×blockCount  each block, in order: its compressed length in the
//!                     low 24 bits, its filter in the high 8
//!   then each block, a zstd frame
//! ```
//!
//! A block's filter is 0 for a block as it is, else what
//! `compress::pcm16` predicted it by — undone here once the block is
//! decoded. 🗣️keep-every-save-light-and-every-file-small (2026-12-03,
//! 「저장크기가 우선」): a conform's blocks a third smaller. ⛔The high
//! byte was free, not taken: no block a writer of this format wrote came
//! near 16 MiB compressed (its blocks are 512 KiB, 4 MiB before), so every
//! entry written before reads as filter 0.
//!
//! all little-endian. ⚠️The reader's authority is the HEADER's block size,
//! never a constant: entries written when the writer used 4MB still live in
//! files.
//!
//! The tests hold every answer and what each read cost to the ledger — the
//! C's answers, pinned before it went. ↩️Until the connection round the C
//! was the answer key: every export held to the engine's, the reads and
//! what they cost alike.

use std::ffi::{CStr, c_char};
use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::sync::Arc;
use std::sync::atomic::{AtomicI64, Ordering};

/// How far into a medium its readers have read: the furthest byte any
/// span sharing it ([Span::reaching]) handed back — the one count of a
/// decoder's reading, whichever decoder reads and on whichever thread.
///
/// 🗣️유저 11-23 (decoder-reads-skip-the-percent-Q2, 「디코더가 읽은
/// 바이트를 센다」): the import window's percent is the bytes read from the
/// user's file of the bytes to read (F-608-Q2), and a sound's decoder read
/// the file where the window could not see it — a movie on the cloud stood
/// 47 s at one number while its sound was made (🔬저장 11-23, 910 MB).
#[derive(Clone, Default)]
pub struct Reach(Arc<AtomicI64>);

impl Reach {
    /// The furthest byte read, counted from the medium's first.
    pub fn get(&self) -> i64 {
        self.0.load(Ordering::Relaxed)
    }

    /// Counted again from nothing: what a decoder read finding its way
    /// around the medium is not how far it has walked through it.
    pub fn from_nothing(&self) {
        self.0.store(0, Ordering::Relaxed);
    }

    fn read_to(&self, end: i64) {
        self.0.fetch_max(end, Ordering::Relaxed);
    }
}

/// Bytes before the block lengths: blockBytes, totalLength, blockCount.
const PREFIX: i64 = 16;

/// A block size no writer of this format has used, and no reader should
/// trust — the header is read from a file, and a number this size would
/// have one allocation take everything.
const MAX_BLOCK: i64 = 64 * 1024 * 1024;

/// What a framed span keeps: where each block lies, and the one block the
/// last window landed in — a document reads in windows far smaller than a
/// block, and decoding 512KB for each of them is the cost this exists to
/// not pay.
struct Framed {
    block_bytes: i64,
    /// Where each block starts in the stored bytes, and where the last ends.
    starts: Vec<i64>,
    /// Each block's filter (0: as it is).
    filters: Vec<u8>,
    stored_block: Vec<u8>,
    block: Vec<u8>,
    /// What undoing a filter works through — sized once, as [block] is.
    scratch: Vec<u8>,
    block_index: Option<i64>,
    block_size: i64,
}

/// A medium in `[base, base + stored_length)` of a file.
///
/// ⛔Nothing here is shared between threads: one span serves one reader,
/// and a platform that calls from more than one thread serializes around it
/// (`media_foundation::span_stream`, `served_span`).
pub struct Span {
    file: File,
    base: i64,
    stored_length: i64,
    size: i64,
    framed: Option<Framed>,
    blocks_decoded: i64,
    stored_bytes_read: i64,
    reach: Reach,
}

fn u32_at(bytes: &[u8], at: usize) -> u32 {
    u32::from_le_bytes(bytes[at..at + 4].try_into().expect("4 bytes"))
}

impl Span {
    /// The medium stored in `[offset, offset + length)` of `path` — its own
    /// bytes, or a framed blob of them. None when the span is not inside
    /// the file, or a framed header does not hold together with the span
    /// it sits in.
    pub fn open(path: &CStr, offset: i64, length: i64, framed: bool) -> Option<Span> {
        if offset < 0 || length < 0 {
            return None;
        }
        // ⛔Opened sharing reading and writing (std's way on Windows), never
        // in a mode that shuts out writers: a save or an export over a file
        // being read would be refused. ↩️The C opened it with `_wfsopen`
        // for that reason, not the `_wfopen_s` MSVC's C4996 names.
        let mut file = File::open(crate::path::file(path)?).ok()?;
        // ⛔The span must be INSIDE the file. One that promises bytes the
        // file cannot supply is a truncated medium, which reads as a corrupt
        // one rather than as a span that was wrong.
        let file_size = i64::try_from(file.seek(SeekFrom::End(0)).ok()?).ok()?;
        if offset.checked_add(length).is_none_or(|end| end > file_size) {
            return None;
        }
        let mut span = Span {
            file,
            base: offset,
            stored_length: length,
            size: length,
            framed: None,
            blocks_decoded: 0,
            stored_bytes_read: 0,
            reach: Reach::default(),
        };
        if framed {
            span.framed = Some(span.open_framed()?);
        }
        Some(span)
    }

    /// Exactly `out.len()` stored bytes from `at` (from the span's base).
    fn read_stored(&mut self, at: i64, out: &mut [u8]) -> bool {
        let want = out.len() as i64;
        if at < 0 || at + want > self.stored_length {
            return false;
        }
        let read = self.file.seek(SeekFrom::Start((self.base + at) as u64)).is_ok() && self.file.read_exact(out).is_ok();
        if read {
            self.stored_bytes_read += want;
        }
        read
    }

    /// Reads the framed header and sizes the buffers, or None when it does
    /// not hold together with the span it sits in.
    fn open_framed(&mut self) -> Option<Framed> {
        let mut prefix = [0u8; PREFIX as usize];
        if !self.read_stored(0, &mut prefix) {
            return None;
        }
        let block_bytes = i64::from(u32_at(&prefix, 0));
        let total = u64::from(u32_at(&prefix, 4)) | u64::from(u32_at(&prefix, 8)) << 32;
        let block_count = i64::from(u32_at(&prefix, 12));
        if block_bytes <= 0 || block_bytes > MAX_BLOCK {
            return None;
        }
        // ⛔The count must be the one the length implies: a header that says
        // otherwise was not written by this format's writer. It bounds the
        // total too — a u32 count of blocks no bigger than MAX_BLOCK holds
        // under 2^58 bytes, so the C's own `total > INT64_MAX` refusal is
        // never the one that answers.
        if i128::from(block_count) != (i128::from(total) + i128::from(block_bytes) - 1) / i128::from(block_bytes) {
            return None;
        }
        let header_length = PREFIX + 4 * block_count;
        if header_length > self.stored_length {
            return None;
        }
        let mut lengths = vec![0u8; 4 * block_count as usize];
        if block_count > 0 && !self.read_stored(PREFIX, &mut lengths) {
            return None;
        }
        let mut starts = Vec::with_capacity(block_count as usize + 1);
        let mut filters = Vec::with_capacity(block_count as usize);
        let mut at = header_length;
        let mut largest = 0;
        for block in 0..block_count as usize {
            let word = u32_at(&lengths, 4 * block);
            let length = i64::from(word & 0x00FF_FFFF);
            filters.push((word >> 24) as u8);
            starts.push(at);
            at += length;
            // A block that runs past the span is a torn entry, and reading
            // it would decode whatever follows it in the file.
            if length <= 0 || at > self.stored_length {
                return None;
            }
            largest = largest.max(length);
        }
        starts.push(at);
        self.size = total as i64;
        let (stored_block, block) =
            if block_count > 0 { (vec![0; largest as usize], vec![0; block_bytes as usize]) } else { (vec![], vec![]) };
        // A scratch only for an entry that has a filter to undo — a movie
        // read a window at a time pays nothing for this.
        let scratch = if filters.iter().any(|&filter| filter != 0) { vec![0; block_bytes as usize] } else { vec![] };
        Some(Framed { block_bytes, starts, filters, stored_block, block, scratch, block_index: None, block_size: 0 })
    }

    /// How many bytes the MEDIUM has — for a framed span, the decoded
    /// length.
    pub fn size(&self) -> i64 {
        self.size
    }

    /// Makes block `index` the decoded one, through the one-block cache.
    fn load_block(&mut self, index: i64) -> bool {
        let Some(mut framed) = self.framed.take() else {
            return false;
        };
        let loaded = self.decode_block(&mut framed, index);
        self.framed = Some(framed);
        loaded
    }

    fn decode_block(&mut self, framed: &mut Framed, index: i64) -> bool {
        if framed.block_index == Some(index) {
            return true;
        }
        let start = framed.starts[index as usize];
        let stored = (framed.starts[index as usize + 1] - start) as usize;
        let count = framed.starts.len() as i64 - 1;
        // The last block is short; every other one is exactly block_bytes.
        let expected = if index == count - 1 { self.size - framed.block_bytes * index } else { framed.block_bytes };
        framed.block_index = None;
        if !self.read_stored(start, &mut framed.stored_block[..stored]) {
            return false;
        }
        // ⛔A block that decodes to any other length is a broken file, not
        // a short one: the window it serves would be the wrong bytes.
        if compress::decompress(&mut framed.block, &framed.stored_block[..stored]) != Some(expected as usize) {
            return false;
        }
        let filter = framed.filters[index as usize];
        if filter != 0
            && !compress::pcm16::restore(&mut framed.block[..expected as usize], &mut framed.scratch, filter)
        {
            return false;
        }
        self.blocks_decoded += 1;
        framed.block_index = Some(index);
        framed.block_size = expected;
        true
    }

    /// How far its readers have read ([Reach]) — this span's, and every one
    /// sharing it.
    pub fn reach(&self) -> Reach {
        self.reach.clone()
    }

    /// This span, counting what it reads into [reach] — the count of the
    /// span it was opened again for (`audio::container`'s, for the OS
    /// stage that reads on threads of its own).
    #[must_use]
    pub fn reaching(mut self, reach: Reach) -> Span {
        self.reach = reach;
        self
    }

    /// The medium's bytes from `position` into `out`: how many landed —
    /// short only at the end, 0 past it — or None when the file would not
    /// read or a block would not decode. What landed counts as read
    /// ([Reach]).
    pub fn read(&mut self, position: i64, out: &mut [u8]) -> Option<usize> {
        let landed = self.read_landing(position, out)?;
        if landed > 0 {
            self.reach.read_to(position + landed as i64);
        }
        Some(landed)
    }

    /// [Span::read] as a source served to an OS reader answers it
    /// (`served_span` — Android's `AMediaDataSource`): the bytes that
    /// landed, 0 at the medium's end, and -1 only where the file would not
    /// read or a block would not decode.
    ///
    /// 🚨★★★**THE END IS 0, AS A FILE'S OWN READ ANSWERS IT — NOT THE -1
    /// THE NDK'S DOC NAMES** (「Return -1 to indicate that end of stream is
    /// reached」). Measured 2026-12-18 on an API 37 emulator, a 16 KB MP4
    /// whose `moov` ends the file: the extractor asked 2048 bytes at 15093,
    /// had the 1340 there, asked the 708 left at the end — and a source
    /// answering -1 for those found NO track, one answering 0 (or the
    /// platform's own end-of-stream code) found both. On the Galaxy Tab
    /// every movie the save kept framed opened no track and stood blank,
    /// while a movie kept plain opens by descriptor and never asks this
    /// (card an-android-movie-the-hardware-decoder-refuses-opens-on-the-
    /// software-one, 검증/메인PC 12-18). ↩️-1 was the end too, here and in
    /// the C's `qa_ndk_served_read_at` before it.
    pub fn served_answer(&mut self, position: i64, out: &mut [u8]) -> isize {
        self.read(position, out).map_or(-1, |landed| landed as isize)
    }

    fn read_landing(&mut self, position: i64, out: &mut [u8]) -> Option<usize> {
        if position < 0 || out.is_empty() || position >= self.size {
            return Some(0);
        }
        let want = (out.len() as i64).min(self.size - position);
        let out = &mut out[..want as usize];
        if self.framed.is_none() {
            // 🚨base + position. Reading at `position` alone hands back
            // whatever precedes the medium in the file as if it were it.
            return self.read_stored(position, out).then_some(want as usize);
        }
        let mut wrote = 0;
        while wrote < want {
            let at = position + wrote;
            let block_bytes = self.framed.as_ref().expect("framed").block_bytes;
            let index = at / block_bytes;
            if !self.load_block(index) {
                return None;
            }
            let framed = self.framed.as_ref().expect("framed");
            let from = at - index * block_bytes;
            let take = (framed.block_size - from).min(want - wrote);
            out[wrote as usize..(wrote + take) as usize]
                .copy_from_slice(&framed.block[from as usize..(from + take) as usize]);
            wrote += take;
        }
        Some(wrote as usize)
    }

    /// What the span has cost so far: blocks decoded, and stored bytes read
    /// (the header included).
    pub fn stats(&self) -> (i64, i64) {
        (self.blocks_decoded, self.stored_bytes_read)
    }
}

/// `qa_media_span_open`.
///
/// # Safety
/// `utf8_path` is null or a NUL-terminated string.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_media_span_open(utf8_path: *const c_char, offset: i64, length: i64, framed: i32) -> *mut Span {
    if utf8_path.is_null() {
        return std::ptr::null_mut();
    }
    // SAFETY: the caller's contract.
    let path = unsafe { CStr::from_ptr(utf8_path) };
    Span::open(path, offset, length, framed != 0).map_or(std::ptr::null_mut(), |span| Box::into_raw(Box::new(span)))
}

/// `qa_media_span_size`.
///
/// # Safety
/// `span` is null or one [qa_media_span_open] answered and not closed.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_media_span_size(span: *const Span) -> i64 {
    // SAFETY: the caller's contract.
    unsafe { span.as_ref() }.map_or(0, Span::size)
}

/// `qa_media_span_read`: -1 where [Span::read] answers None.
///
/// # Safety
/// `span` as for [qa_media_span_size]; `out` is null or holds `want` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_media_span_read(span: *mut Span, position: i64, out: *mut u8, want: i64) -> i64 {
    // SAFETY: the caller's contract.
    let Some(span) = (unsafe { span.as_mut() }) else {
        return 0;
    };
    if out.is_null() || want <= 0 {
        return 0;
    }
    // SAFETY: the caller's contract.
    let out = unsafe { std::slice::from_raw_parts_mut(out, want as usize) };
    span.read(position, out).map_or(-1, |wrote| wrote as i64)
}

/// `qa_media_span_close`.
///
/// # Safety
/// `span` as for [qa_media_span_size]; not used after.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_media_span_close(span: *mut Span) {
    if !span.is_null() {
        // SAFETY: the caller's contract — one of ours, closed once.
        drop(unsafe { Box::from_raw(span) });
    }
}

/// `qa_media_span_stats`.
///
/// # Safety
/// `span` as for [qa_media_span_size]; each out pointer null or writable.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_media_span_stats(span: *const Span, blocks_decoded: *mut i64, stored_bytes_read: *mut i64) {
    // SAFETY: the caller's contract.
    let (blocks, bytes) = unsafe { span.as_ref() }.map_or((0, 0), Span::stats);
    // SAFETY: the caller's contract.
    unsafe {
        if let Some(out) = blocks_decoded.as_mut() {
            *out = blocks;
        }
        if let Some(out) = stored_bytes_read.as_mut() {
            *out = bytes;
        }
    }
}

#[cfg(test)]
mod tests;
