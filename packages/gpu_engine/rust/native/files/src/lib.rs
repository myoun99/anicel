//! A file, opened, read and written for Dart with its collector free to
//! run meanwhile.
//!
//! 🚨WHY NOT `dart:io` (card
//! the-app-halts-for-two-seconds-just-after-the-pen-is-down, 2026-12-25).
//! The app's isolates share one heap, and its collector begins only once
//! every one of them stands where it can be stopped. `readIntoSync` and
//! `writeFromSync` hold the Dart list they read into or write from for as
//! long as the OS takes (`Dart_TypedDataAcquireData`, runtime/bin/file.cc),
//! and an isolate that holds one stands nowhere: a worker's read of a cloud
//! drive's file, or of a disk at its limit, held the isolate the app is
//! drawn on for all of it — the brush's cursor with it. 🔬A worker's read
//! that waited 2,012 ms: the other isolate stood 1,950 ms, 2 ms where the
//! read held no list.
//!
//! Called from Dart these run as native code that holds nothing of the
//! heap's: ⛔never bind one as a leaf (`isLeaf: true`), whose caller cannot
//! be stopped either.
//!
//! Every answer is a number, 0 or more, or the OS's refusal as
//! [`refusal`] writes it.

use std::fs::{File, OpenOptions};
use std::io::{self, ErrorKind, Read, Seek, SeekFrom, Write};
use std::ptr::null_mut;
use std::slice::{from_raw_parts, from_raw_parts_mut};

// The checkout this crate is built from, different in each: a build that
// another checkout left in the shared target folder is built again here,
// never run as this one's (gpu_engine's kernels/shared/one_checkout.rs).
const _CHECKOUT: Option<&str> = option_env!("QA_CHECKOUT");

#[cfg(test)]
mod tests;

/// How a file is opened: `dart:io`'s `FileMode`s, by their numbers here.
const READ: i32 = 0;
const WRITE: i32 = 1;
const APPEND: i32 = 2;
const WRITE_ONLY: i32 = 3;
const WRITE_ONLY_APPEND: i32 = 4;

/// The OS's `error` as an answer: −1 less its number, so that one the OS
/// gave no number is told apart from an answer too.
fn refusal(error: &io::Error) -> i64 {
    -1 - i64::from(error.raw_os_error().unwrap_or(0))
}

fn answer(asked: io::Result<u64>) -> i64 {
    asked.map_or_else(|error| refusal(&error), |answered| answered as i64)
}

/// The file at `path` as `dart:io` opens it in `mode`: one to be written
/// made where there is none, and an append's place its end.
fn opened(path: &str, mode: i32) -> io::Result<File> {
    let mut asked = OpenOptions::new();
    asked.read(matches!(mode, READ | WRITE | APPEND)).write(mode != READ).create(mode != READ);
    asked.truncate(matches!(mode, WRITE | WRITE_ONLY));
    // Another may read and write it meanwhile, and nobody take it away —
    // Rust's own default lets it go. A project's open file is what keeps it
    // from vanishing (`open_project_file.dart`).
    #[cfg(windows)]
    std::os::windows::fs::OpenOptionsExt::share_mode(&mut asked, 0x1 | 0x2);
    let mut file = asked.open(path)?;
    // A directory opens to be read on every OS but Windows, and refuses only
    // the read.
    #[cfg(unix)]
    if file.metadata()?.is_dir() {
        const EISDIR: i32 = 21;
        return Err(io::Error::from_raw_os_error(EISDIR));
    }
    if matches!(mode, APPEND | WRITE_ONLY_APPEND) {
        file.seek(SeekFrom::End(0))?;
    }
    Ok(file)
}

/// `into` filled by `reads` — some of what is left of it, and how far it
/// is filled — or as far as the file goes.
fn filled(
    into: &mut [u8],
    mut reads: impl FnMut(&mut [u8], usize) -> io::Result<usize>,
) -> io::Result<u64> {
    let mut read = 0;
    while read < into.len() {
        match reads(&mut into[read..], read) {
            Ok(0) => break,
            Ok(more) => read += more,
            Err(error) if error.kind() == ErrorKind::Interrupted => {}
            Err(error) => return Err(error),
        }
    }
    Ok(read as u64)
}

/// Some of `file` from `at` on, wherever its place is.
fn read_at(file: &File, into: &mut [u8], at: u64) -> io::Result<usize> {
    #[cfg(windows)]
    return std::os::windows::fs::FileExt::seek_read(file, into, at);
    #[cfg(unix)]
    std::os::unix::fs::FileExt::read_at(file, into, at)
}

/// The file whose path is the UTF-8 `path` of `length` bytes, opened in
/// `mode` — null where it is refused, the refusal in `refused`. Closed by
/// [`qa_file_close`].
///
/// # Safety
/// `path` has `length` bytes, and `refused` is one to be written.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_open(
    path: *const u8,
    length: usize,
    mode: i32,
    refused: *mut i64,
) -> *mut File {
    // SAFETY: the caller's promise.
    let path = unsafe { from_raw_parts(path, length) };
    let path = std::str::from_utf8(path).map_err(io::Error::other);
    held(path.and_then(|path| opened(path, mode)), refused)
}

/// `file` for who asked, or null and its refusal in `refused`.
fn held(file: io::Result<File>, refused: *mut i64) -> *mut File {
    match file {
        Ok(file) => Box::into_raw(Box::new(file)),
        Err(error) => {
            // SAFETY: both callers' own callers promise it.
            unsafe { refused.write(refusal(&error)) };
            null_mut()
        }
    }
}

/// Reads up to `length` bytes of `file` into `into`, from its place on:
/// how many — fewer only where the file ends first.
///
/// # Safety
/// `file` is [`qa_file_open`]'s, open, and no other thread's now; `into`
/// has room for `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_read(file: *mut File, into: *mut u8, length: usize) -> i64 {
    // SAFETY: the caller's promise.
    let (file, into) = unsafe { (&mut *file, from_raw_parts_mut(into, length)) };
    answer(filled(into, |left, _| file.read(left)))
}

/// As [`qa_file_read`], from `at` on whatever its place is — and where
/// that is after is not said: Windows takes it along, others leave it.
///
/// # Safety
/// `file` is [`qa_file_open`]'s or [`qa_file_again`]'s, and open; `into`
/// has room for `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_read_at(
    file: *const File,
    at: u64,
    into: *mut u8,
    length: usize,
) -> i64 {
    // SAFETY: the caller's promise.
    let (file, into) = unsafe { (&*file, from_raw_parts_mut(into, length)) };
    answer(filled(into, |left, read| read_at(file, left, at + read as u64)))
}

/// The very file `file` is, held once more — whatever has its name by now —
/// or null where the OS refuses, the refusal in `refused`. Asks nothing of
/// the disk. ⚠️They share one place: whoever reads by it reads wrong where
/// the other reads too ([`qa_file_read_at`]). Closed by [`qa_file_close`].
///
/// # Safety
/// `file` is [`qa_file_open`]'s, open, and `refused` one to be written.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_again(file: *const File, refused: *mut i64) -> *mut File {
    // SAFETY: the caller's promise.
    held(unsafe { &*file }.try_clone(), refused)
}

/// Writes the `length` bytes at `from` to `file`, at its place, whole.
///
/// # Safety
/// `file` is [`qa_file_open`]'s, open, and no other thread's now; `from`
/// has `length` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_write(file: *mut File, from: *const u8, length: usize) -> i64 {
    // SAFETY: the caller's promise.
    let (file, from) = unsafe { (&mut *file, from_raw_parts(from, length)) };
    answer(file.write_all(from).map(|()| length as u64))
}

/// Where `file` is read and written next.
///
/// # Safety
/// `file` is [`qa_file_open`]'s, open, and no other thread's now.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_place(file: *mut File) -> i64 {
    // SAFETY: the caller's promise.
    answer(unsafe { &mut *file }.stream_position())
}

/// Reads and writes `file` from `at` on.
///
/// # Safety
/// As [`qa_file_place`]'s.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_goes_to(file: *mut File, at: u64) -> i64 {
    // SAFETY: the caller's promise.
    answer(unsafe { &mut *file }.seek(SeekFrom::Start(at)))
}

/// How many bytes `file` has.
///
/// # Safety
/// As [`qa_file_place`]'s.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_length(file: *mut File) -> i64 {
    // SAFETY: the caller's promise.
    answer(unsafe { &*file }.metadata().map(|told| told.len()))
}

/// Cuts `file` to `length` bytes, or fills it out to them: its place is
/// that end after. (`dart:io` leaves it there on Windows and where it was
/// elsewhere.)
///
/// # Safety
/// As [`qa_file_place`]'s.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_cut(file: *mut File, length: u64) -> i64 {
    // SAFETY: the caller's promise.
    let file = unsafe { &mut *file };
    answer(file.set_len(length).and_then(|()| file.seek(SeekFrom::Start(length))))
}

/// Has the OS put what was written to `file` on its disk, and waits for it.
///
/// # Safety
/// As [`qa_file_place`]'s.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_flush(file: *mut File) -> i64 {
    // SAFETY: the caller's promise.
    answer(unsafe { &*file }.sync_all().map(|()| 0))
}

/// Closes `file` — or lets go of one nobody closed: the signature is Dart's
/// `NativeFinalizerFunction`.
///
/// # Safety
/// `file` is [`qa_file_open`]'s, and nobody's after.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_close(file: *mut File) {
    // SAFETY: the caller's promise.
    drop(unsafe { Box::from_raw(file) });
}

/// What the OS says of its refusal `code`, in its own words: as many of
/// their UTF-8 bytes in `into` as it has `room` for, and how many there are.
///
/// # Safety
/// `into` has room for `room` bytes.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_says(code: i32, into: *mut u8, room: usize) -> usize {
    let words = io::Error::from_raw_os_error(code).to_string();
    // Rust says its number behind its words; Dart says it itself.
    let words = words.rsplit_once(" (os error ").map_or(&*words, |(words, _)| words);
    let said = words.floor_char_boundary(room);
    // SAFETY: the caller's promise.
    unsafe { from_raw_parts_mut(into, said) }.copy_from_slice(&words.as_bytes()[..said]);
    said
}
