use std::path::PathBuf;

use super::*;

/// A path of this test's own, gone with it.
struct Kept(PathBuf);

impl Kept {
    fn named(name: &str) -> Self {
        Self(std::env::temp_dir().join(format!("anicel-files-{}-{name}", std::process::id())))
    }

    fn open(&self, mode: i32) -> Result<*mut File, i64> {
        let (path, mut refused) = (self.0.to_str().unwrap(), 0);
        // SAFETY: the path's own bytes, and a number to be written.
        let file = unsafe { qa_file_open(path.as_ptr(), path.len(), mode, &mut refused) };
        if file.is_null() { Err(refused) } else { Ok(file) }
    }
}

impl Drop for Kept {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.0);
    }
}

fn write(file: *mut File, bytes: &[u8]) -> i64 {
    // SAFETY: open, and this thread's alone.
    unsafe { qa_file_write(file, bytes.as_ptr(), bytes.len()) }
}

fn read(file: *mut File, room: usize) -> (i64, Vec<u8>) {
    let mut into = vec![0; room];
    // SAFETY: open, and this thread's alone.
    let read = unsafe { qa_file_read(file, into.as_mut_ptr(), room) };
    into.truncate(read.max(0) as usize);
    (read, into)
}

#[test]
fn a_file_written_is_read_from_the_place_said() {
    let kept = Kept::named("places");
    let file = kept.open(WRITE).unwrap();
    // SAFETY: open, and this thread's alone, all of this test.
    unsafe {
        assert_eq!(write(file, b"0123456789"), 10);
        assert_eq!((qa_file_place(file), qa_file_length(file)), (10, 10));
        assert_eq!(qa_file_goes_to(file, 4), 4);
        assert_eq!(read(file, 3), (3, b"456".to_vec()));
        assert_eq!(read(file, 9), (3, b"789".to_vec()), "as far as it goes");
        assert_eq!(read(file, 9), (0, vec![]));
        assert_eq!(qa_file_flush(file), 0);
        qa_file_close(file);
    }
    assert_eq!(std::fs::read(&kept.0).unwrap(), b"0123456789");
}

/// What the OS gives a read of it may be less than was asked, with more to
/// come: a pipe's here, a device's or a network drive's there.
#[test]
fn a_read_goes_on_till_it_is_filled_or_the_file_ends() {
    let (reader, mut writer) = std::io::pipe().unwrap();
    #[cfg(windows)]
    let mut file = File::from(std::os::windows::io::OwnedHandle::from(reader));
    #[cfg(unix)]
    let mut file = File::from(std::os::fd::OwnedFd::from(reader));
    writer.write_all(b"ab").unwrap();
    let writes = std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_millis(50));
        writer.write_all(b"cde").unwrap();
    });
    assert_eq!(read(&mut file, 4), (4, b"abcd".to_vec()));
    assert_eq!(read(&mut file, 4), (1, b"e".to_vec()));
    writes.join().unwrap();
}

/// By the very file, not by a name that is another's by now — and wherever
/// the one who asked reads meanwhile.
#[test]
fn a_file_held_again_is_that_file_whatever_has_its_name() {
    let kept = Kept::named("again");
    std::fs::write(&kept.0, b"0123456789").unwrap();
    let mut here = File::open(&kept.0).unwrap();
    let mut refused = 0;
    // SAFETY: open, and a number to be written.
    let again = unsafe { qa_file_again(&here, &mut refused) };
    assert!(!again.is_null(), "{refused}");
    let away = Kept::named("again-away");
    std::fs::rename(&kept.0, &away.0).unwrap();
    std::fs::write(&kept.0, b"another's bytes").unwrap();
    here.seek(SeekFrom::Start(2)).unwrap();

    let read_at = |at, room| {
        let mut into = vec![0; room];
        // SAFETY: open till the end of this test, with room for what is asked.
        let read = unsafe { qa_file_read_at(again, at, into.as_mut_ptr(), room) };
        into.truncate(read.max(0) as usize);
        (read, into)
    };
    assert_eq!(read_at(6, 3), (3, b"678".to_vec()));
    assert_eq!(read_at(8, 9), (2, b"89".to_vec()), "as far as it goes");
    assert_eq!(read_at(10, 9), (0, vec![]));
    drop(here);
    assert_eq!(read_at(0, 2), (2, b"01".to_vec()), "it is held for itself");
    // SAFETY: nobody's after.
    unsafe { qa_file_close(again) };
}

#[test]
fn a_file_cut_is_written_on_from_its_new_end() {
    let kept = Kept::named("cut");
    let file = kept.open(WRITE).unwrap();
    // SAFETY: open, and this thread's alone, all of this test.
    unsafe {
        assert_eq!(write(file, b"0123456789"), 10);
        assert_eq!(qa_file_cut(file, 4), 4);
        assert_eq!((qa_file_place(file), qa_file_length(file)), (4, 4));
        assert_eq!(write(file, b"ab"), 2);
        qa_file_close(file);
    }
    assert_eq!(std::fs::read(&kept.0).unwrap(), b"0123ab");
}

/// What each mode keeps of a file there is, where it stands, and what it
/// refuses.
#[test]
fn a_mode_opens_as_dart_io_s_does() {
    let kept = Kept::named("modes");
    for (mode, stands, reads, writes) in [
        (READ, 0, true, false),
        (APPEND, 3, true, true),
        (WRITE_ONLY_APPEND, 3, false, true),
        (WRITE, 0, true, true),
        (WRITE_ONLY, 0, false, true),
    ] {
        std::fs::write(&kept.0, b"abc").unwrap();
        let file = kept.open(mode).unwrap();
        // SAFETY: open, and this thread's alone, all of this test.
        unsafe {
            assert_eq!(qa_file_place(file), stands, "mode {mode}");
            assert_eq!(write(file, b"x") == 1, writes, "mode {mode}");
            qa_file_goes_to(file, 0);
            assert_eq!(read(file, 1).0 >= 0, reads, "mode {mode}");
            qa_file_close(file);
        }
        let left = std::fs::read(&kept.0).unwrap();
        let expected: &[u8] = match mode {
            READ => b"abc",
            WRITE | WRITE_ONLY => b"x",
            _ => b"abcx",
        };
        assert_eq!(left, expected, "mode {mode}");
    }
}

#[test]
fn a_file_that_is_not_there_is_refused_by_the_os_s_number_and_words() {
    let kept = Kept::named("nowhere");
    let refused = kept.open(READ).unwrap_err();
    // ENOENT and ERROR_FILE_NOT_FOUND alike.
    assert_eq!(refused, -1 - 2);
    let mut words = vec![0; 256];
    // SAFETY: room for what is said.
    let said = unsafe { qa_file_says(2, words.as_mut_ptr(), words.len()) };
    let words = std::str::from_utf8(&words[..said]).unwrap();
    assert!(!words.is_empty() && !words.contains("os error"), "{words}");
    // SAFETY: room for one byte, and no more is written.
    assert!(unsafe { qa_file_says(2, [0u8].as_mut_ptr(), 1) } <= 1);
}

#[test]
fn a_directory_is_refused() {
    let folder = Kept(std::env::temp_dir());
    assert!(folder.open(READ).is_err());
    std::mem::forget(folder);
}

/// An open file is nobody's to take away: `open_project_file.dart` holds a
/// project's for that.
#[cfg(windows)]
#[test]
fn a_file_open_cannot_be_deleted_meanwhile() {
    let kept = Kept::named("held");
    std::fs::write(&kept.0, b"abc").unwrap();
    let file = kept.open(READ).unwrap();
    assert!(std::fs::remove_file(&kept.0).is_err());
    assert!(std::fs::read(&kept.0).is_ok(), "and read by who asks");
    // SAFETY: open, and nobody's after.
    unsafe { qa_file_close(file) };
    assert!(std::fs::remove_file(&kept.0).is_ok());
}
