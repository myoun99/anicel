//! What lies beside the module this code is in: Flutter installs every
//! bundled code asset in one folder (windows/CMakeLists.txt,
//! NATIVE_ASSETS_DIR), so the engine finds dxcompiler.dll and its baked
//! shaders there (gpu_engine `platform/windows.rs`) and the video decoder
//! FFmpeg's libraries (native/video `decode/prores/library.rs`).
//! ↩️The engine's own till 2026-12-10, when the decoder came to need it.

use std::ffi::OsString;
use std::os::windows::ffi::OsStringExt;
use std::path::PathBuf;

use windows::Win32::Foundation::HMODULE;
use windows::Win32::System::LibraryLoader::{
    GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS, GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT, GetModuleFileNameW,
    GetModuleHandleExW,
};
use windows::core::PCWSTR;

/// `name` beside the module this code is in — none where the module
/// cannot be named.
pub fn named(name: &str) -> Option<PathBuf> {
    let module = module();
    (!module.as_os_str().is_empty()).then(|| module.with_file_name(name))
}

/// The module this code is in, by its whole path — empty if it cannot be
/// named.
fn module() -> PathBuf {
    let mut module = HMODULE::default();
    let here = PCWSTR(named as fn(&str) -> Option<PathBuf> as *const u16);
    // SAFETY: `here` is an address inside this module; the handle is not
    // counted, so there is nothing to release.
    let found = unsafe {
        GetModuleHandleExW(
            GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
            here,
            &mut module,
        )
    };
    if found.is_err() {
        return PathBuf::new();
    }
    let mut name = vec![0u16; 32_768];
    // SAFETY: writes at most `name.len()` units.
    let length = unsafe { GetModuleFileNameW(Some(module), &mut name) } as usize;
    if length == 0 || length == name.len() {
        return PathBuf::new();
    }
    PathBuf::from(OsString::from_wide(&name[..length]))
}

#[cfg(test)]
mod tests {
    // The test binary is the module here.
    #[test]
    fn what_lies_beside_this_module_is_beside_the_test_binary() {
        let exe = std::env::current_exe().expect("the test binary's path");
        assert_eq!(super::named("x.dll"), Some(exe.with_file_name("x.dll")));
    }
}
