//! WINDOWS' FILE WINDOW, ON A THREAD OF ITS OWN: the app goes on while the
//! system builds it and while the place it opens at does not answer.
//!
//! Card the-app-stands-while-windows-builds-its-file-window (관제
//! 2026-12-26): the user's app stood five times in eighteen seconds, 6 s the
//! longest, its thread in the system's own window code (comdlg32, SHELL32,
//! DUI70). The plugin the app picked files through (`file_selector_windows`)
//! puts the window up on the thread the app draws on, and waits there.
//!
//! The window belongs to the app's, which is held from the moment one is
//! asked for till it is answered: nothing of it is pressed or typed in under a
//! window on its way.

// The checkout this crate is built from, different in each: a build that
// another checkout left in the shared target folder is built again here,
// never run as this one's (gpu_engine's kernels/shared/one_checkout.rs).
const _CHECKOUT: Option<&str> = option_env!("QA_CHECKOUT");

#[cfg(windows)]
mod c;
#[cfg(all(test, windows))]
mod tests;
#[cfg(windows)]
mod win;

#[cfg(windows)]
pub use c::{
    FileWindowAnswer, FileWindowAsk, qa_file_window_answer, qa_file_window_forget, qa_file_window_let_go,
    qa_file_window_open,
};
#[cfg(windows)]
pub use win::FileWindow;
