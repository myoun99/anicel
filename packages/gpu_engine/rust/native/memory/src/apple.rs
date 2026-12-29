//! Apple: the hardware's memory size, the task's VM info, and a Mac's own
//! account of its pages. Only the
//! iPhone family (iOS and iPadOS — TARGET_OS_IPHONE) gives an app an
//! allowance of its own.

use std::mem::size_of;
use std::ptr::null_mut;
#[cfg(target_os = "macos")]
use std::sync::LazyLock;

use mach2::kern_return::KERN_SUCCESS;
use mach2::message::mach_msg_type_number_t;
#[cfg(target_os = "macos")]
use mach2::port::mach_port_t;
use mach2::task::task_info;
use mach2::task_info::{TASK_VM_INFO, task_vm_info};
use mach2::traps::mach_task_self;
use mach2::vm_types::natural_t;

pub(crate) fn physical() -> Option<u64> {
    let mut bytes: i64 = 0;
    let mut length = size_of::<i64>();
    let mut name = [libc::CTL_HW, libc::HW_MEMSIZE];
    // SAFETY: a two-level name, and an i64 to write that the length names.
    let said = unsafe {
        libc::sysctl(
            name.as_mut_ptr(),
            2,
            (&raw mut bytes).cast(),
            &mut length,
            null_mut(),
            0,
        )
    };
    (said == 0).then_some(bytes as u64)
}

/// The footprint the system's own tools and jetsam count: `phys_footprint`.
pub(crate) fn footprint() -> Option<u64> {
    let mut info = task_vm_info::default();
    // The header's TASK_VM_INFO_COUNT: the struct in natural_t words.
    let mut count = (size_of::<task_vm_info>() / size_of::<natural_t>()) as mach_msg_type_number_t;
    // SAFETY: this task's VM info, into a struct as long as the count says.
    let said = unsafe {
        task_info(mach_task_self(), TASK_VM_INFO, (&raw mut info).cast(), &mut count)
    };
    (said == KERN_SUCCESS).then_some(info.phys_footprint)
}

#[cfg(not(target_os = "macos"))]
unsafe extern "C" {
    /// <os/proc.h>: what is left of THIS APP's allowance — the only number
    /// that predicts a jetsam kill. Declared here: neither libc nor mach2
    /// binds it, and it is one function of no arguments.
    fn os_proc_available_memory() -> usize;
}

#[cfg(not(target_os = "macos"))]
pub(crate) fn available() -> Option<u64> {
    // SAFETY: no arguments; it only reads.
    Some(unsafe { os_proc_available_memory() } as u64)
}

/// What of the Mac's memory nothing holds, and what it would take back
/// without a word: the free pages, the files' it keeps in case, and what
/// apps gave up to be taken — all but Activity Monitor's 「Memory Used」, its
/// free and its 「Cached Files」. As Windows says it: free, or on standby.
///
/// ↩️It said none (card a-mac-never-says-how-much-memory-is-left,
/// 2026-12-29), and the Preferences wrote 「—」 on a Mac alone. ⛔No limit on
/// this app: that stays none ([`app_limit`]).
///
/// ⚠️The free count holds the pages read ahead of an asking, which the
/// files' count holds too (XNU's `host_statistics64`): taken off once.
#[cfg(target_os = "macos")]
pub(crate) fn available() -> Option<u64> {
    /// The host's port, asked for once: each asking takes a right on it.
    static HOST: LazyLock<mach_port_t> =
        // SAFETY: no arguments; it hands this task's right on its host.
        LazyLock::new(|| unsafe { mach2::mach_init::mach_host_self() });
    // SAFETY: a struct of integers alone.
    let mut pages: libc::vm_statistics64 = unsafe { std::mem::zeroed() };
    let mut count = libc::HOST_VM_INFO64_COUNT;
    // SAFETY: the host's VM counts, into a struct as long as the count says.
    let said = unsafe {
        libc::host_statistics64(
            *HOST,
            libc::HOST_VM_INFO64,
            (&raw mut pages).cast(),
            &mut count,
        )
    };
    // SAFETY: set before the process's first line, and never after.
    let page = unsafe { mach2::vm_page_size::vm_page_size } as u64;
    let free = u64::from(pages.free_count).saturating_sub(u64::from(pages.speculative_count));
    let taken_back = u64::from(pages.external_page_count) + u64::from(pages.purgeable_count);
    (said == KERN_SUCCESS).then_some((free + taken_back) * page)
}

/// Apple has no per-mapping account a process can read of itself: the line
/// that names what holds the footprint is the Linux kernel's (`crate::mappings`).
pub(crate) fn mappings() -> Option<Vec<(String, u64)>> {
    None
}

/// What it holds and what it may still take, as the C added them: with no
/// footprint, the allowance alone.
#[cfg(not(target_os = "macos"))]
pub(crate) fn app_limit() -> Option<u64> {
    Some(footprint().unwrap_or(0) + available().unwrap_or(0))
}

#[cfg(target_os = "macos")]
pub(crate) fn app_limit() -> Option<u64> {
    None
}
