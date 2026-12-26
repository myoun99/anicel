//! The window put up: built, shown and answered on a thread made for it.

use std::ffi::c_void;
use std::thread::{self, JoinHandle};

use windows::Win32::Foundation::{E_FAIL, ERROR_CANCELLED, HWND};
use windows::Win32::System::Com::{
    CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED, CoCreateInstance, CoInitializeEx, CoTaskMemFree,
    CoUninitialize,
};
use windows::Win32::UI::Input::KeyboardAndMouse::{
    EnableWindow, GetActiveWindow, GetFocus, IsWindowEnabled, SetFocus,
};
use windows::Win32::UI::Shell::Common::COMDLG_FILTERSPEC;
use windows::Win32::UI::Shell::{
    FOS_ALLOWMULTISELECT, FOS_PICKFOLDERS, FileOpenDialog, FileSaveDialog, IFileDialog, IFileOpenDialog,
    IShellItem, SHCreateItemFromParsingName, SIGDN_FILESYSPATH,
};
use windows::core::{HRESULT, HSTRING, Interface, PCWSTR, Result};

/// What a window is asked to pick.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Kind {
    File,
    Folder,
    /// Where a file is to be written.
    Place,
}

/// What a window is put up with.
pub struct Ask {
    pub kind: Kind,
    pub many: bool,
    /// Where it opens, if it can.
    pub folder: Option<HSTRING>,
    pub name: Option<HSTRING>,
    /// The word on its button.
    pub button: Option<HSTRING>,
    /// The kinds of file it shows: what each is called, and its patterns.
    pub filters: Vec<(HSTRING, HSTRING)>,
}

/// What a person made of a window.
#[derive(PartialEq, Eq, Debug)]
pub enum Answer {
    /// The paths picked, and which filter stood, counted from one (0 none).
    Picked { paths: Vec<HSTRING>, filter: u32 },
    Cancelled,
    Failed(HRESULT),
}

/// The window's owner, held: nothing of it is pressed or typed in till this
/// goes. One held already is left as it is.
///
/// 🚨MADE AND LET GO ON THE OWNER'S OWN THREAD, which alone says which of its
/// windows is typed into: an owner disabled leaves the keys with the window
/// it draws in — the shortcut that asked for this one, pressed again, would
/// ask for another — and one shown again while it is held is refused them
/// (`SetFocus` within a window disabled), so they are given back here.
pub(crate) struct Held {
    owner: HWND,
    typed_into: HWND,
}

impl Held {
    pub(crate) fn hold(owner: HWND) -> Option<Self> {
        // SAFETY: a window's own state; one that is gone is refused.
        unsafe {
            IsWindowEnabled(owner).as_bool().then(|| {
                let typed_into = GetFocus();
                let _ = EnableWindow(owner, false);
                let _ = SetFocus(None);
                Self { owner, typed_into }
            })
        }
    }
}

impl Drop for Held {
    fn drop(&mut self) {
        // SAFETY: as in `hold`.
        unsafe {
            let _ = EnableWindow(self.owner, true);
            // Not where a person is at another program meanwhile: the owner
            // hands the keys on itself, brought forward.
            if GetActiveWindow() == self.owner && !self.typed_into.is_invalid() {
                let _ = SetFocus(Some(self.typed_into));
            }
        }
    }
}

/// A window on its way, up, or answered: its owner is held till this goes,
/// on the thread that opened it ([`Held`]).
pub struct FileWindow {
    answering: Option<JoinHandle<Answer>>,
    _held: Option<Held>,
}

impl FileWindow {
    /// One put up over `owner` — a window of this thread's — for `ask`, on a
    /// thread of its own: at once.
    pub fn open(owner: Option<HWND>, ask: Ask) -> std::io::Result<Self> {
        let held = owner.and_then(Held::hold);
        let owner = owner.map(|owner| owner.0 as isize);
        let answering = thread::Builder::new()
            .name("file window".into())
            .spawn(move || {
                answered(owner.map(|owner| HWND(owner as *mut c_void)), &ask)
            })?;
        Ok(Self { answering: Some(answering), _held: held })
    }

    /// What was made of it, asked once: what waits for it ([`Answering`]),
    /// on whichever thread.
    pub fn answering(&mut self) -> Answering {
        Answering(self.answering.take())
    }
}

/// The answer of a window, to be waited for.
pub struct Answering(Option<JoinHandle<Answer>>);

impl Answering {
    /// ⚠️Waits for a person.
    pub fn answer(self) -> Answer {
        self.0.and_then(|answering| answering.join().ok()).unwrap_or(Answer::Failed(E_FAIL))
    }
}

/// The window's thread's apartment: a window of the shell's stands in one
/// of its own.
struct Apartment;

impl Apartment {
    fn enter() -> Result<Self> {
        // SAFETY: this thread was made for the window, and is in none.
        unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) }.ok().map(|()| Self)
    }
}

impl Drop for Apartment {
    fn drop(&mut self) {
        // SAFETY: entered in `enter`, on this thread.
        unsafe { CoUninitialize() };
    }
}

pub(crate) fn answered(owner: Option<HWND>, ask: &Ask) -> Answer {
    let asked = Apartment::enter().and_then(|_apartment| shown(owner, ask));
    match asked {
        Ok(answer) => answer,
        Err(error) if error.code() == ERROR_CANCELLED.to_hresult() => Answer::Cancelled,
        Err(error) => Answer::Failed(error.code()),
    }
}

/// The window of `ask` built and shown over `owner`: what was picked, or
/// why nothing was.
fn shown(owner: Option<HWND>, ask: &Ask) -> Result<Answer> {
    let window = built(ask)?;
    // SAFETY: the window's own calls, on the thread that made it.
    unsafe {
        window.Show(owner)?;
        Ok(Answer::Picked { paths: picked(&window)?, filter: window.GetFileTypeIndex().unwrap_or(0) })
    }
}

fn built(ask: &Ask) -> Result<IFileDialog> {
    let class = if ask.kind == Kind::Place { &FileSaveDialog } else { &FileOpenDialog };
    // SAFETY: a class of the system's, and calls on what it made, given
    // words that live through each.
    unsafe {
        let window: IFileDialog = CoCreateInstance(class, None, CLSCTX_INPROC_SERVER)?;
        let mut options = window.GetOptions()?;
        if ask.kind == Kind::Folder {
            options |= FOS_PICKFOLDERS;
        }
        if ask.many {
            options |= FOS_ALLOWMULTISELECT;
        }
        window.SetOptions(options)?;
        if let Some(folder) = &ask.folder {
            // A hint: where it is no place, the window opens where it will.
            if let Ok(folder) = SHCreateItemFromParsingName::<_, _, IShellItem>(folder, None) {
                window.SetFolder(&folder)?;
            }
        }
        if let Some(name) = &ask.name {
            window.SetFileName(name)?;
        }
        if let Some(button) = &ask.button {
            window.SetOkButtonLabel(button)?;
        }
        if !ask.filters.is_empty() {
            let filters: Vec<_> = ask
                .filters
                .iter()
                .map(|(name, patterns)| COMDLG_FILTERSPEC {
                    pszName: PCWSTR(name.as_ptr()),
                    pszSpec: PCWSTR(patterns.as_ptr()),
                })
                .collect();
            window.SetFileTypes(&filters)?;
        }
        Ok(window)
    }
}

/// The paths a person picked in `window`.
///
/// # Safety
/// On the thread that made `window`, once it was answered.
unsafe fn picked(window: &IFileDialog) -> Result<Vec<HSTRING>> {
    // SAFETY: see the function's contract.
    unsafe {
        let Ok(many) = window.cast::<IFileOpenDialog>() else {
            return Ok(vec![path_of(&window.GetResult()?)?]);
        };
        let items = many.GetResults()?;
        (0..items.GetCount()?).map(|at| path_of(&items.GetItemAt(at)?)).collect()
    }
}

fn path_of(item: &IShellItem) -> Result<HSTRING> {
    // SAFETY: the system's own words, copied before they are given back.
    unsafe {
        let words = item.GetDisplayName(SIGDN_FILESYSPATH)?;
        let path = HSTRING::from_wide(words.as_wide());
        CoTaskMemFree(Some(words.0 as *const c_void));
        Ok(path)
    }
}
