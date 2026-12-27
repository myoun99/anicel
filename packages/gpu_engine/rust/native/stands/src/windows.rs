//! Windows' threads: every one of this process but the asker's, where it
//! stands and what it was called from.

use std::ffi::c_void;
use std::fmt::Write as _;
use std::time::{Duration, Instant};

use windows::Win32::Foundation::{CloseHandle, HANDLE, HLOCAL, HMODULE, LocalFree};
use windows::Win32::System::Diagnostics::Debug::{
    CONTEXT, CONTEXT_FLAGS, GetThreadContext, ReadProcessMemory, RtlLookupFunctionEntry,
};
use windows::Win32::System::Diagnostics::ToolHelp::{
    CreateToolhelp32Snapshot, TH32CS_SNAPTHREAD, THREADENTRY32, Thread32First, Thread32Next,
};
use windows::Win32::System::LibraryLoader::{
    GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS, GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
    GetModuleFileNameW, GetModuleHandleExW,
};
use windows::Win32::System::ProcessStatus::{GetProcessMemoryInfo, PROCESS_MEMORY_COUNTERS};
use windows::Win32::System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX};
use windows::Win32::System::Threading::{
    GetCurrentProcess, GetCurrentProcessId, GetCurrentThread, GetCurrentThreadId,
    GetThreadDescription, GetThreadTimes, OpenThread, ResumeThread, SetThreadPriority,
    SuspendThread, THREAD_GET_CONTEXT, THREAD_PRIORITY_HIGHEST, THREAD_QUERY_LIMITED_INFORMATION,
    THREAD_SUSPEND_RESUME,
};
use windows::Win32::UI::WindowsAndMessaging::{CURSORINFO, GetCursorInfo};
use windows::core::PCWSTR;

/// How many places of the app's thread are told, and of each other one.
const DEEP: usize = 40;
const OTHERS_DEEP: usize = 12;

/// How many places are told of a thread seen early: what a frame builds is
/// far out from where it stands, past the framework's own.
const EARLY_DEEP: usize = 160;

/// How much of a stack is copied, in words: 64 KB from its top.
const WORDS: usize = 8192;
const PAGE: usize = 4096;

pub(crate) fn this_thread() -> u32 {
    // SAFETY: asks nothing.
    unsafe { GetCurrentThreadId() }
}

/// Has the calling thread run before the rest: a machine full of work is
/// when the app stands, and a look that waits for its turn there comes when
/// the stand is over.
pub(crate) fn comes_first() {
    // SAFETY: the calling thread's own; refused, it stays where it was.
    let _ = unsafe { SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST) };
}

/// Tells what every thread stands in now, `app`'s first: a line a thread —
/// its name, the processor time it has had, and its places, the innermost
/// first. Then for how long they were stopped for it: `app`, all of them one
/// after another, and the longest — what a look adds to a stand, to be taken
/// off it.
///
/// 🔬A thread is stopped 0.05 ms (the middle of 3000, main PC 2026-12-24);
/// on a machine full of work one in a hundred 14–33 ms, the longest 63: it
/// stops where it next has the processor, and that is what it waits for.
pub(crate) fn look(app: u32, tell: &mut dyn FnMut(&str)) {
    let mut read = Read::default();
    let (mut its, mut all, mut longest) = (Duration::ZERO, Duration::ZERO, Duration::ZERO);
    let mut threads = threads();
    threads.sort_by_key(|&id| id != app);
    for id in threads {
        if let Some(line) = line(id, if id == app { DEEP } else { OTHERS_DEEP }, &mut read) {
            tell(&line);
        }
        let stopped = std::mem::take(&mut read.stopped);
        its += if id == app { stopped } else { Duration::ZERO };
        all += stopped;
        longest = longest.max(stopped);
    }
    let us = |time: Duration| time.as_micros();
    tell(&format!("stopped-us its {} all {} longest {}\n", us(its), us(all), us(longest)));
}

/// A thread seen and not told: its stack as it was, and whose — which places
/// in it are code's is asked only as it is told ([`Seen::told`]), for most of
/// what is seen early is nobody's stand.
#[derive(Default)]
pub(crate) struct Seen {
    read: Read,
    whose: Option<(u64, Whose)>,
}

impl Seen {
    /// Sees thread `id`, `at` milliseconds in — it stopped as a look stops
    /// it, and no other.
    pub(crate) fn see(&mut self, id: u32, at: u64) {
        self.whose = seen(id, &mut self.read).map(|whose| (at, whose));
    }

    /// What was seen, once: when, the thread's line, and how long it was
    /// stopped for it.
    pub(crate) fn told(&mut self) -> Option<String> {
        let (at, whose) = self.whose.take()?;
        let stopped = std::mem::take(&mut self.read.stopped);
        let line = said(&whose, EARLY_DEEP, &self.read);
        Some(format!("seen at {at} ms, stopped {} us\n{line}", stopped.as_micros()))
    }
}

/// How many times this process waited for a page, what of it stands in
/// memory, and what the machine has left, of memory and of what it may
/// promise: a stand while its pages come back shows here from look to look.
pub(crate) fn memory() -> String {
    let mut counters = PROCESS_MEMORY_COUNTERS::default();
    let size = size_of::<PROCESS_MEMORY_COUNTERS>() as u32;
    // SAFETY: a local of the size said.
    let _ = unsafe { GetProcessMemoryInfo(GetCurrentProcess(), &mut counters, size) };
    let mut machine =
        MEMORYSTATUSEX { dwLength: size_of::<MEMORYSTATUSEX>() as u32, ..Default::default() };
    // SAFETY: a local that says its size.
    let _ = unsafe { GlobalMemoryStatusEx(&mut machine) };
    format!(
        "faults {} working-set-mb {} private-mb {} free-mb {} commit-free-mb {}",
        counters.PageFaultCount,
        counters.WorkingSetSize >> 20,
        counters.PagefileUsage >> 20,
        machine.ullAvailPhys >> 20,
        machine.ullAvailPageFile >> 20
    )
}

/// The cursor's place and what is said of its picture — none where the
/// desktop asked about is not the caller's.
pub(crate) fn cursor() -> Option<[i32; 3]> {
    let mut says = CURSORINFO { cbSize: size_of::<CURSORINFO>() as u32, ..Default::default() };
    // SAFETY: a local that says its size.
    unsafe { GetCursorInfo(&mut says) }.ok()?;
    Some([says.ptScreenPos.x, says.ptScreenPos.y, says.flags.0 as i32])
}

/// This process's threads but the asker's.
fn threads() -> Vec<u32> {
    let mut ids = Vec::new();
    // SAFETY: a snapshot of its own, closed, and a local that says its size.
    unsafe {
        let (mine, asker) = (GetCurrentProcessId(), GetCurrentThreadId());
        let Ok(all) = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0) else {
            return ids;
        };
        let mut entry =
            THREADENTRY32 { dwSize: size_of::<THREADENTRY32>() as u32, ..Default::default() };
        let mut more = Thread32First(all, &mut entry).is_ok();
        while more {
            if entry.th32OwnerProcessID == mine && entry.th32ThreadID != asker {
                ids.push(entry.th32ThreadID);
            }
            more = Thread32Next(all, &mut entry).is_ok();
        }
        let _ = CloseHandle(all);
    }
    ids
}

/// One thread's line — none where it has ended since it was listed.
fn line(id: u32, deep: usize, read: &mut Read) -> Option<String> {
    seen(id, read).map(|whose| said(&whose, deep, read))
}

/// A thread read: its number, its name, and the processor time it has had,
/// in milliseconds.
struct Whose {
    id: u32,
    name: String,
    cpu: u64,
}

/// Reads thread `id` — none where it has ended.
fn seen(id: u32, read: &mut Read) -> Option<Whose> {
    let access = THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_QUERY_LIMITED_INFORMATION;
    // SAFETY: a handle of this process's own thread, closed below.
    let thread = unsafe { OpenThread(access, false, id) }.ok()?;
    read.of(thread);
    let mut times = [Default::default(); 4];
    let [made, gone, kernel, user] = &mut times;
    // SAFETY: locals to write.
    let _ = unsafe { GetThreadTimes(thread, made, gone, kernel, user) };
    let had = |time: &windows::Win32::Foundation::FILETIME| {
        (u64::from(time.dwHighDateTime) << 32 | u64::from(time.dwLowDateTime)) / 10_000
    };
    let (name, cpu) = (name_of(thread), had(kernel) + had(user));
    // SAFETY: opened above, used by nothing after.
    let _ = unsafe { CloseHandle(thread) };
    Some(Whose { id, name, cpu })
}

/// The line of the thread `read`.
fn said(Whose { id, name, cpu }: &Whose, deep: usize, read: &Read) -> String {
    let mut told = format!("{id} [{name}] cpu-ms {cpu} |");
    for place in read.places(deep) {
        let _ = write!(told, " {}", named(place));
    }
    told.push('\n');
    told
}

fn name_of(thread: HANDLE) -> String {
    // SAFETY: a string the system made, read to its end and given back.
    unsafe {
        let Ok(name) = GetThreadDescription(thread) else {
            return String::new();
        };
        let said = String::from_utf16_lossy(name.as_wide());
        LocalFree(Some(HLOCAL(name.0.cast())));
        said
    }
}

/// A module and how far into it — the file's name alone, never its folder.
/// A place in no module is code made as the app ran, or the app's own Dart,
/// told by where it lies.
fn named(place: u64) -> String {
    let flags =
        GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT;
    let (mut module, mut file) = (HMODULE::default(), [0u16; 260]);
    // SAFETY: an address only asked about, and locals to write.
    let length = unsafe {
        if GetModuleHandleExW(flags, PCWSTR(place as *const u16), &mut module).is_err() {
            return format!("?+{place:x}");
        }
        GetModuleFileNameW(Some(module), &mut file)
    };
    let whole = String::from_utf16_lossy(&file[..length as usize]);
    let name = whole.rsplit('\\').next().unwrap_or("");
    format!("{name}+{:x}", place - module.0 as u64)
}

/// A thread's registers as x64 and ARM64 name them.
#[cfg(target_arch = "x86_64")]
fn stands_at(context: &CONTEXT) -> (u64, u64) {
    (context.Rip, context.Rsp)
}
#[cfg(target_arch = "aarch64")]
fn stands_at(context: &CONTEXT) -> (u64, u64) {
    (context.Pc, context.Sp)
}
/// Which registers are asked for: the control ones alone.
#[cfg(target_arch = "x86_64")]
const CONTROL: CONTEXT_FLAGS = CONTEXT_FLAGS(0x0010_0001);
#[cfg(target_arch = "aarch64")]
const CONTROL: CONTEXT_FLAGS = CONTEXT_FLAGS(0x0040_0001);

/// Aligned as the system asks: it refuses one that is not.
#[repr(align(16))]
struct Registers(CONTEXT);

/// One thread's stack as it was copied, and where the thread stood.
struct Read {
    stack: Vec<u64>,
    words: usize,
    at: u64,
    /// How long the thread was stopped for it.
    stopped: Duration,
}

impl Default for Read {
    fn default() -> Self {
        Self { stack: vec![0; WORDS], words: 0, at: 0, stopped: Duration::ZERO }
    }
}

impl Read {
    /// Copies `thread`'s, stopped only for that (the crate's head).
    fn of(&mut self, thread: HANDLE) {
        (self.words, self.at) = (0, 0);
        let mut context = Registers(CONTEXT { ContextFlags: CONTROL, ..Default::default() });
        // SAFETY: a live handle of this process's own thread, not the
        // caller's; the room is of the size said, and a read past the
        // stack's end fails.
        unsafe {
            let from = Instant::now();
            if SuspendThread(thread) == u32::MAX {
                return;
            }
            if GetThreadContext(thread, &mut context.0).is_ok() {
                let (at, top) = stands_at(&context.0);
                self.at = at;
                self.copy(top as usize);
            }
            ResumeThread(thread);
            self.stopped = from.elapsed();
        }
    }

    /// The stack from `from` on, a page a call: the last page it has ends
    /// it. ⛔Allocates nothing — a thread stands stopped.
    ///
    /// # Safety
    /// None is asked: an address with nothing behind it fails the read.
    fn copy(&mut self, from: usize) {
        while self.words < WORDS {
            let here = from + self.words * 8;
            let some = (PAGE - here % PAGE).min((WORDS - self.words) * 8);
            let (into, mut got) = (self.stack[self.words..].as_mut_ptr(), 0);
            // SAFETY: `some` bytes of room are left behind `into`.
            let read = unsafe {
                ReadProcessMemory(
                    GetCurrentProcess(),
                    here as *const c_void,
                    into.cast(),
                    some,
                    Some(&mut got),
                )
            };
            if read.is_err() || got < 8 {
                return;
            }
            self.words += got / 8;
        }
    }

    /// Where it stood, then every word of its stack that lies behind a call
    /// in code, `deep` at most.
    fn places(&self, deep: usize) -> impl Iterator<Item = u64> {
        std::iter::once(self.at)
            .chain(self.stack[..self.words].iter().copied().filter(|&word| is_behind_a_call(word)))
            .take(deep)
    }
}

/// Whether `word` is a place in code a call returns to: in a function the
/// system knows, and what stands before it is a call.
fn is_behind_a_call(word: u64) -> bool {
    if word < 0x10000 || word >> 47 != 0 {
        return false;
    }
    let mut base = 0;
    // SAFETY: an address only asked about, and a local to write.
    if unsafe { RtlLookupFunctionEntry(word as _, &mut base, None) }.is_null() {
        return false;
    }
    let mut before = [0u8; 8];
    // SAFETY: a local of the size said; a read of nothing fails.
    let read = unsafe {
        ReadProcessMemory(
            GetCurrentProcess(),
            (word - 8) as *const c_void,
            before.as_mut_ptr().cast(),
            before.len(),
            None,
        )
    };
    read.is_ok() && ends_in_a_call(&before)
}

/// Whether the code `before` a place ends in a call: near, or through a
/// register or memory in any of its lengths.
#[cfg(target_arch = "x86_64")]
fn ends_in_a_call(before: &[u8; 8]) -> bool {
    let through = |length: usize| {
        before[8 - length] == 0xFF && before[8 - length + 1] >> 3 & 7 == 2
    };
    before[3] == 0xE8 || [2, 3, 4, 6, 7].into_iter().any(through)
}
#[cfg(target_arch = "aarch64")]
fn ends_in_a_call(before: &[u8; 8]) -> bool {
    let [.., a, b, c, d] = *before;
    let word = u32::from_le_bytes([a, b, c, d]);
    // BL, and BLR with its authenticated kinds.
    word >> 26 == 0b100101 || word & 0xFEFF_F800 == 0xD63F_0000 || word & 0xFFFF_FC1F == 0xD63F_0000
}
