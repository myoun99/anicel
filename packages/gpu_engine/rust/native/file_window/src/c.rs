//! The window as the app asks for one (windows_file_window.dart).

use std::ptr::null_mut;

use windows::Win32::Foundation::E_FAIL;
use windows::core::{HSTRING, PCWSTR};

use crate::win::{Answer, Answering, Ask, FileWindow, Kind};

/// What a window is put up with. A null word is one not given.
#[repr(C)]
pub struct FileWindowAsk {
    /// 0 a file to open, 1 a folder, 2 the place a file is written to.
    pub kind: i32,
    /// Not 0: as many as a person takes.
    pub many: i32,
    pub folder: *const u16,
    pub name: *const u16,
    pub button: *const u16,
    /// What each kind of file shown is called, and its patterns, one after
    /// the other: `2 * filter_count` words, each ended by its NUL.
    pub filters: *const u16,
    pub filter_count: i32,
}

/// What was made of a window.
#[repr(C)]
pub struct FileWindowAnswer {
    /// 1 picked, 0 cancelled, else the system's refusal (an `HRESULT`).
    pub status: i32,
    /// Which filter stood, counted from one; 0 none.
    pub filter: i32,
    /// The paths, a NUL between one and the next: `length` units in all, none
    /// where nothing was picked.
    pub paths: *const u16,
    pub length: i32,
}

/// An answer handed out, and the paths it points into.
#[repr(C)]
struct Told {
    // First: what is handed out is a pointer to this.
    answer: FileWindowAnswer,
    _paths: Vec<u16>,
}

/// # Safety
/// `word` is null or ends in a NUL.
unsafe fn word(word: *const u16) -> Option<HSTRING> {
    let word = PCWSTR(word);
    // SAFETY: see the function's contract.
    (!word.is_null()).then(|| HSTRING::from_wide(unsafe { word.as_wide() }))
}

/// # Safety
/// `ask`'s words are as [`FileWindowAsk`] says.
pub(crate) unsafe fn read(ask: &FileWindowAsk) -> Ask {
    let mut filters = Vec::new();
    let mut at = PCWSTR(ask.filters);
    let mut next = || {
        // SAFETY: see the function's contract: as many words as are read.
        unsafe {
            let said = HSTRING::from_wide(at.as_wide());
            at = PCWSTR(at.0.add(said.len() + 1));
            said
        }
    };
    for _ in 0..ask.filter_count {
        filters.push((next(), next()));
    }
    // SAFETY: see the function's contract.
    unsafe {
        Ask {
            kind: match ask.kind {
                1 => Kind::Folder,
                2 => Kind::Place,
                _ => Kind::File,
            },
            many: ask.many != 0,
            folder: word(ask.folder),
            name: word(ask.name),
            button: word(ask.button),
            filters,
        }
    }
}

pub(crate) fn told(answer: Answer) -> *mut FileWindowAnswer {
    let (status, filter, paths) = match answer {
        Answer::Picked { paths, filter } => (1, filter as i32, paths),
        Answer::Cancelled => (0, 0, Vec::new()),
        Answer::Failed(why) => (why.0, 0, Vec::new()),
    };
    let paths = paths.iter().map(|path| &path[..]).collect::<Vec<_>>().join(&0);
    let answer = FileWindowAnswer { status, filter, paths: paths.as_ptr(), length: paths.len() as i32 };
    Box::into_raw(Box::new(Told { answer, _paths: paths })).cast()
}

/// A window put up over the app's for `ask`, on its way as this returns: to
/// be waited for by [`qa_file_window_answer`], once, and given back by
/// [`qa_file_window_let_go`]. Null where the system gave it no thread.
///
/// # Safety
/// On the app's thread. `ask` and its words are as [`FileWindowAsk`] says;
/// read before this returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_window_open(ask: *const FileWindowAsk) -> *mut FileWindow {
    // SAFETY: see the function's contract.
    let ask = unsafe { read(&*ask) };
    FileWindow::open(display::app_window(), ask)
        .map_or(null_mut(), |window| Box::into_raw(Box::new(window)))
}

/// What was made of `window`, to be given back by
/// [`qa_file_window_forget`]. ⚠️Waits for a person: off the app's thread.
///
/// # Safety
/// `window` is null or [`qa_file_window_open`]'s, not given back yet; nothing
/// else is asked of it till this returns.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_window_answer(window: *mut FileWindow) -> *mut FileWindowAnswer {
    // SAFETY: see the function's contract.
    let answering = unsafe { window.as_mut() }.map(FileWindow::answering);
    told(answering.map_or(Answer::Failed(E_FAIL), Answering::answer))
}

/// Gives `window` back, answered: the app is pressed and typed into again.
///
/// # Safety
/// On the app's thread. `window` is null or [`qa_file_window_open`]'s, not
/// given back yet, and not being waited for.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_window_let_go(window: *mut FileWindow) {
    if !window.is_null() {
        // SAFETY: see the function's contract.
        drop(unsafe { Box::from_raw(window) });
    }
}

/// # Safety
/// `answer` is [`qa_file_window_answer`]'s, not given back yet.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_file_window_forget(answer: *mut FileWindowAnswer) {
    // SAFETY: see the function's contract: a `Told` by its first field.
    drop(unsafe { Box::from_raw(answer.cast::<Told>()) });
}
