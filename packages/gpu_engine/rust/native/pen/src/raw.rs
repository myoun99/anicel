//! The pen's BUTTON truth out of the HID digitizer report itself,
//! underneath Windows Ink and underneath Wintab. The HID usage tables
//! define each of these as its own usage on page 0x0D:
//!
//!   0x42 Tip Switch   0x44 Barrel Switch   0x45 Eraser
//!   0x3C Invert       0x5A Secondary Barrel Switch
//!
//! so "the barrel is down" and "this is the eraser end" arrive as bits the
//! hardware DECLARES, not as something inferred from pressure or from a
//! vendor-specific cursor index. That is the whole reason this exists:
//! Windows Ink rewrites a barrel press into a phantom pen tap before Flutter
//! ever sees it, and Wintab has no portable eraser test (CSR_TYPE is
//! manufacturer-defined, and Wacom's own docs warn it answers with garbage
//! on a freshly plugged tablet).
//!
//! And the pen's LEAN (desktop-pen-tilt): X Tilt 0x3D and Y Tilt 0x3E, read
//! in the unit the descriptor declares (hid_axis.rs). Flutter's Windows
//! embedder takes POINTER_PEN_INFO's pressure and rotation and drops its
//! tilt, so a brush that leans with the pen had nothing to read. And its
//! TWIST (F-176-Q9): Twist 0x41, the turn of the pen about its own barrel —
//! what a Wacom Art Pen reports as it rolls in the fingers — read the same
//! way. A pen that cannot turn reports none, or a constant 0 on a tablet
//! that declares the axis for the pens that can.
//!
//! WHERE A PEN REPORTS: page 0x0D names two top-level collections a pen's
//! report comes through — Pen 0x02, a Windows tablet's own pen, and
//! Digitizer 0x01, an external tablet's. A Wacom Cintiq 24 (DTH246, its own
//! driver, Windows Ink on; measured 2026-10-21) declares both and sends
//! every report, tilt included, through the Digitizer one alone. Listening
//! to Pen only, this reader heard nothing there, and the brush that leans
//! with the pen drew upright (F-176-Q8). So it listens to both.
//!
//! PURE OBSERVATION, by construction:
//! - A message-only window on the receiver's thread receives WM_INPUT
//!   ([`crate::receiver`], the one thread that receives off the UI's).
//!   Flutter's window and message loop are never touched, so nothing here
//!   can change how input is delivered to the app.
//! - RIDEV_INPUTSINK, and NEVER RIDEV_NOLEGACY: the legacy WM_MOUSE*
//!   messages are what the whole app actually runs on, and asking the
//!   system to stop sending them would brick it exactly the way the
//!   non-system Wintab context did.
//! - hid.dll is loaded DYNAMICALLY and its absence is a normal silent
//!   state, as wintab32.dll's is.

use std::cell::RefCell;
use std::ffi::c_void;
use std::mem::offset_of;
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicI64, AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock, PoisonError};
use std::time::Instant;

use windows::Win32::Foundation::{HANDLE, HWND, LPARAM, WPARAM};
use windows::Win32::System::LibraryLoader::{GetProcAddress, LoadLibraryW};
use windows::Win32::UI::Input::{
    GetRawInputData, GetRawInputDeviceInfoW, GetRawInputDeviceList, HRAWINPUT, RAWHID, RAWINPUT,
    RAWINPUTDEVICE, RAWINPUTDEVICE_FLAGS, RAWINPUTDEVICELIST, RAWINPUTHEADER, RID_DEVICE_INFO,
    RID_DEVICE_INFO_HID, RID_INPUT, RIDEV_DEVNOTIFY, RIDEV_INPUTSINK, RIDEV_REMOVE, RIDI_DEVICEINFO,
    RIDI_PREPARSEDDATA, RIM_TYPEHID, RegisterRawInputDevices,
};
use windows::core::{PCSTR, s, w};

use crate::hid_axis::Axis;
use crate::own_kept::Make;
use crate::points_win::now_micros;
use crate::{own_win, receiver};
use crate::report::{self, PAGE_DIGITIZER, USAGE_TWIST, USAGE_X_TILT, USAGE_Y_TILT};

const STATUS_SUCCESS: i32 = 0x0011_0000;
const REPORT_TYPE_INPUT: i32 = 0;

/// HIDP_VALUE_CAPS: the declaration of one value — its range, its unit.
/// Every field is at most four bytes wide and none is a pointer, so the
/// layout is the same 72 bytes in a 32-bit and a 64-bit process.
#[repr(C)]
#[derive(Clone, Copy, Default)]
pub(crate) struct ValueCaps {
    usage_page: u16,
    report_id: u8,
    is_alias: u8,
    bit_field: u16,
    link_collection: u16,
    link_usage: u16,
    link_usage_page: u16,
    is_range: u8,
    is_string_range: u8,
    is_designator_range: u8,
    is_absolute: u8,
    has_null: u8,
    reserved: u8,
    pub(crate) bit_size: u16,
    report_count: u16,
    reserved2: [u16; 5],
    pub(crate) units_exp: u32,
    pub(crate) units: u32,
    pub(crate) logical_min: i32,
    pub(crate) logical_max: i32,
    pub(crate) physical_min: i32,
    pub(crate) physical_max: i32,
    /// The NotRange / Range union; not read here.
    usage_or_range: [u16; 8],
}

const _: () = assert!(size_of::<ValueCaps>() == 72);

pub(crate) type GetUsages =
    unsafe extern "system" fn(i32, u16, u16, *mut u16, *mut u32, *const c_void, *const u8, u32)
        -> i32;
pub(crate) type GetSpecificValueCaps =
    unsafe extern "system" fn(i32, u16, u16, u16, *mut ValueCaps, *mut u16, *const c_void) -> i32;
pub(crate) type GetUsageValue = unsafe extern "system" fn(
    i32,
    u16,
    u16,
    u16,
    *mut u32,
    *const c_void,
    *const u8,
    u32,
) -> i32;

/// hid.dll's parsing entry points: the buttons need the first, the lean
/// and the twist the other two, which are allowed to be missing.
#[derive(Clone, Copy)]
pub(crate) struct Hid {
    pub(crate) get_usages: GetUsages,
    pub(crate) get_specific_value_caps: Option<GetSpecificValueCaps>,
    pub(crate) get_usage_value: Option<GetUsageValue>,
}

impl Hid {
    fn load() -> Option<Self> {
        // SAFETY: a library loaded by name; nothing runs but its entry.
        let library = unsafe { LoadLibraryW(w!("hid.dll")) }.ok()?;
        let find = |name: PCSTR| {
            // SAFETY: the library just loaded, which stays loaded.
            unsafe { GetProcAddress(library, name) }
        };
        let Some(get_usages) = find(s!("HidP_GetUsages")) else {
            // SAFETY: the library this loaded, and nothing of it kept.
            let _ = unsafe { windows::Win32::Foundation::FreeLibrary(library) };
            return None;
        };
        // SAFETY: each is the entry point of its name, of hidpi.h's
        // declaration.
        unsafe {
            Some(Self {
                get_usages: std::mem::transmute::<_, GetUsages>(get_usages),
                get_specific_value_caps: find(s!("HidP_GetSpecificValueCaps"))
                    .map(|entry| std::mem::transmute::<_, GetSpecificValueCaps>(entry)),
                get_usage_value: find(s!("HidP_GetUsageValue"))
                    .map(|entry| std::mem::transmute::<_, GetUsageValue>(entry)),
            })
        }
    }
}

/// One digitizer's preparsed data and the axes it declares. Preparsed data
/// is per DEVICE and immutable, so one is kept for the normal case (a
/// single pen digitizer): a different device simply replaces it.
pub(crate) struct Device {
    handle: isize,
    /// As the system hands it, in words: room aligned for what reads it.
    preparsed: Vec<u64>,
    /// A lean is two tilts: a device that declares one alone reports none.
    tilt: Option<(Axis, Axis)>,
    twist: Option<Axis>,
}

impl Device {
    pub(crate) fn declared(hid: &Hid, handle: isize, preparsed: Vec<u64>) -> Self {
        let data = preparsed.as_ptr().cast();
        let tilt = axis_of(hid, data, USAGE_X_TILT)
            .and_then(|x| axis_of(hid, data, USAGE_Y_TILT).map(|y| (x, y)));
        let twist = axis_of(hid, data, USAGE_TWIST);
        Self { handle, preparsed, tilt, twist }
    }

    /// The flag word and the pose of `report`; None when it is not one
    /// the device declares.
    pub(crate) fn read(&self, hid: &Hid, report: &[u8]) -> Option<(i32, i64)> {
        let data = self.preparsed.as_ptr().cast();
        let mut usages = [0u16; 32];
        let mut count = usages.len() as u32;
        // SAFETY: room for `count` usages, this device's data and a report
        // of its length.
        let status = unsafe {
            (hid.get_usages)(
                REPORT_TYPE_INPUT,
                PAGE_DIGITIZER,
                0,
                usages.as_mut_ptr(),
                &mut count,
                data,
                report.as_ptr(),
                report.len() as u32,
            )
        };
        if status != STATUS_SUCCESS {
            return None;
        }
        let flags = report::flags(&usages[..(count as usize).min(usages.len())]);
        let angle = |usage: u16, axis: &Axis| angle_in(hid, data, report, usage, axis);
        let tilt = self.tilt.and_then(|(x, y)| {
            angle(USAGE_X_TILT, &x).and_then(|x| angle(USAGE_Y_TILT, &y).map(|y| (x, y)))
        });
        let twist = self.twist.and_then(|axis| angle(USAGE_TWIST, &axis));
        Some((flags, report::pose(tilt, twist)))
    }
}

/// How `usage` is declared on `preparsed`; None when the device declares
/// no such value.
fn axis_of(hid: &Hid, preparsed: *const c_void, usage: u16) -> Option<Axis> {
    let get = hid.get_specific_value_caps?;
    // Room for a device that declares the usage in more than one report;
    // the pen's own is the first.
    let mut caps = [ValueCaps::default(); 8];
    let mut length = caps.len() as u16;
    // SAFETY: room for `length` declarations, and a device's data.
    let status = unsafe {
        get(REPORT_TYPE_INPUT, PAGE_DIGITIZER, 0, usage, caps.as_mut_ptr(), &mut length, preparsed)
    };
    if status != STATUS_SUCCESS || length == 0 {
        return None;
    }
    let caps = caps[0];
    Some(Axis {
        bit_size: u32::from(caps.bit_size),
        logical_min: caps.logical_min,
        logical_max: caps.logical_max,
        physical_min: caps.physical_min,
        physical_max: caps.physical_max,
        units: caps.units,
        units_exp: caps.units_exp,
    })
}

/// `usage`'s angle in `report`, in degrees; None when the report carries
/// none (another report ID) or its axis declares no angle.
fn angle_in(
    hid: &Hid,
    preparsed: *const c_void,
    report: &[u8],
    usage: u16,
    axis: &Axis,
) -> Option<f64> {
    let get = hid.get_usage_value?;
    let mut raw = 0u32;
    // SAFETY: a device's data and a report of its length.
    let status = unsafe {
        get(
            REPORT_TYPE_INPUT,
            PAGE_DIGITIZER,
            0,
            usage,
            &mut raw,
            preparsed,
            report.as_ptr(),
            report.len() as u32,
        )
    };
    if status != STATUS_SUCCESS {
        return None;
    }
    axis.degrees(raw)
}

pub(crate) static STARTED: AtomicBool = AtomicBool::new(false);
// The latest decoded report. The counter lets Dart tell "nothing new" from
// "a report that happens to repeat the previous flags".
pub(crate) static FLAGS: AtomicI32 = AtomicI32::new(0);
static SEQUENCE: AtomicI32 = AtomicI32::new(0);
pub(crate) static POSE: AtomicI64 = AtomicI64::new(0);
/// When the latest report was heard, on [`now`]'s clock — 0 for none since
/// the start. Its age goes with it, so Dart reads at the ask whether it
/// still speaks for the pen with no tick of its own
/// (the-pen-poll-ticks-while-the-app-idles: a 125 Hz timer stamping when
/// Dart first saw it was three quarters of an idle app's CPU).
pub(crate) static HEARD_AT: AtomicU64 = AtomicU64::new(0);

/// The observer's millisecond clock: 1 at its first reading, never 0.
pub(crate) fn now() -> u64 {
    static EPOCH: OnceLock<Instant> = OnceLock::new();
    EPOCH.get_or_init(Instant::now).elapsed().as_millis() as u64 + 1
}

/// hid.dll's parser, loaded at the first start: None till then, or where
/// it is not there.
static HID: Mutex<Option<Hid>> = Mutex::new(None);

thread_local! {
    /// What the receiver's thread reads reports with, and the device it
    /// last read — on that thread alone, so nothing else ever sees it.
    static READING: RefCell<Option<(Hid, Option<Device>)>> = const { RefCell::new(None) };
    /// The tablets' own reports it hears ([`hear_own`]).
    static OWN: RefCell<Own> = RefCell::default();
}

/// The devices whose reports are a tablet's own, and the collections — page
/// and usage — they are heard by.
#[derive(Debug, Default, PartialEq)]
pub(crate) struct Own {
    pub(crate) devices: Vec<isize>,
    pub(crate) collections: Vec<(u16, u16)>,
}

/// Where a maker's own pages of HID's begin.
const MAKERS_OWN: u16 = 0xFF00;

impl Own {
    /// Those of `devices`: every collection on a page of its maker's own, of a
    /// device that has a pen's too — the same maker's and make.
    pub(crate) fn of(devices: &[(isize, RID_DEVICE_INFO_HID)]) -> Self {
        let make = |hid: &RID_DEVICE_INFO_HID| (hid.dwVendorId, hid.dwProductId);
        let a_pen = |hid: &RID_DEVICE_INFO_HID| {
            hid.usUsagePage == PAGE_DIGITIZER && [report::USAGE_PEN, report::USAGE_DIGITIZER].contains(&hid.usUsage)
        };
        let tablets: Vec<_> = devices.iter().filter(|(_, hid)| a_pen(hid)).map(|(_, hid)| make(hid)).collect();
        let mut own = Self::default();
        for (device, hid) in devices {
            if hid.usUsagePage < MAKERS_OWN || !tablets.contains(&make(hid)) {
                continue;
            }
            own.devices.push(*device);
            let collection = (hid.usUsagePage, hid.usUsage);
            if !own.collections.contains(&collection) {
                own.collections.push(collection);
            }
        }
        own
    }

    /// What each of its devices is, of all `devices`.
    pub(crate) fn makes(&self, devices: &[(isize, RID_DEVICE_INFO_HID)]) -> Vec<(isize, Make)> {
        let make = |hid: &RID_DEVICE_INFO_HID| Make {
            vendor: hid.dwVendorId,
            product: hid.dwProductId,
            version: hid.dwVersionNumber,
            page: hid.usUsagePage,
            usage: hid.usUsage,
        };
        let own = devices.iter().filter(|device| self.devices.contains(&device.0));
        own.map(|(device, hid)| (*device, make(hid))).collect()
    }

    /// Its collections delivered to `window`, as `flags` say: whether they
    /// are — of none, not.
    fn registered(&self, window: HWND, flags: RAWINPUTDEVICE_FLAGS) -> bool {
        let every = self.collections.iter().map(|&(page, usage)| of_page(page, usage, window, flags));
        let every: Vec<_> = every.collect();
        !every.is_empty() && register(&every)
    }
}

/// On the receiver's thread: every tablet's own reports delivered to its
/// `window` from now on — of the tablets there now —, or no more.
///
/// ⛔Not INPUTSINK: what a pen says over another program is nobody's here.
pub(crate) fn hear_own(window: HWND, on: bool) {
    OWN.take().registered(HWND::default(), RIDEV_REMOVE);
    if !on {
        return;
    }
    let told = |device| Some((device, told_of(device)?));
    let devices: Vec<_> = devices().into_iter().flatten().filter_map(told).collect();
    let own = Own::of(&devices);
    if own.registered(window, RAWINPUTDEVICE_FLAGS(0)) {
        own_win::hears(own.makes(&devices));
        OWN.set(own);
    }
}

/// Listens to the pen's HID reports — on the receiver's thread, whose
/// window they come to ([`crate::receiver`]). True when raw pen reports
/// will flow. Idempotent; a machine without hid.dll or without a digitizer
/// simply answers false and stays silent.
pub(crate) fn start() -> bool {
    let mut hid = HID.lock().unwrap_or_else(PoisonError::into_inner);
    if STARTED.load(Ordering::SeqCst) {
        return true;
    }
    if hid.is_none() {
        *hid = Hid::load();
    }
    let Some(hid) = hid.as_ref() else {
        return false;
    };
    let at = LPARAM(std::ptr::from_ref(hid) as isize);
    receiver::ask(receiver::WM_LISTEN, WPARAM(0), at) == 1
}

/// Stops listening, the latest report forgotten. The receiver's thread
/// goes on: it is the Wintab drain's and the mouse history's too.
pub(crate) fn stop() {
    let _hid = HID.lock().unwrap_or_else(PoisonError::into_inner);
    if !STARTED.load(Ordering::SeqCst) {
        return;
    }
    receiver::ask(receiver::WM_LISTEN, WPARAM(0), LPARAM(0));
    FLAGS.store(0, Ordering::SeqCst);
    HEARD_AT.store(0, Ordering::SeqCst);
    POSE.store(0, Ordering::SeqCst);
}

/// Snapshots the newest decoded report into `out` ([`report::snapshot`]).
/// False when the observer is not live.
pub(crate) fn poll(out: &mut [f32]) -> bool {
    if !STARTED.load(Ordering::SeqCst) {
        return false;
    }
    let flags = FLAGS.load(Ordering::SeqCst);
    let sequence = SEQUENCE.load(Ordering::SeqCst);
    let age = report::age(HEARD_AT.load(Ordering::SeqCst), now());
    report::snapshot(flags, sequence, POSE.load(Ordering::SeqCst), age, out);
    true
}

/// On the receiver's thread: both collections a pen reports through
/// delivered to its `window`, read with the `Hid` that `hid` points at —
/// or, where it points at none, delivered no more. Whether they are.
pub(crate) fn listen(window: HWND, hid: LPARAM) -> bool {
    // SAFETY: a Hid its asker holds while it waits for the answer
    // ([`start`]), or none.
    let hid = unsafe { (hid.0 as *const Hid).as_ref() }.copied();
    let listened = match hid {
        Some(hid) => {
            READING.with(|reading| *reading.borrow_mut() = Some((hid, None)));
            // INPUTSINK = deliver even when this (invisible) window is not in
            // the foreground. NOLEGACY is deliberately absent — see the
            // module's head.
            register(&collections(window, RIDEV_INPUTSINK))
        }
        None => {
            // Unregistered before anything else: the target goes on living.
            register(&collections(HWND::default(), RIDEV_REMOVE));
            READING.with(|reading| *reading.borrow_mut() = None);
            false
        }
    };
    STARTED.store(listened, Ordering::SeqCst);
    listened
}

/// On the receiver's thread: its `window` told of every touchpad that comes
/// or goes for as long as it lives (WM_INPUT_DEVICE_CHANGE), and those there
/// now looked for — whether it is told.
///
/// ⛔Not INPUTSINK: what a pad reports is nobody's here.
pub(crate) fn see_pads(window: HWND) -> bool {
    let told = register(&[collection(report::USAGE_TOUCH_PAD, window, RIDEV_DEVNOTIFY)]);
    if told {
        look_for_pads();
    }
    told
}

/// Looks whether the machine has a touchpad ([`crate::panning::pads`]).
pub(crate) fn look_for_pads() {
    if let Some(devices) = devices() {
        crate::panning::pads(devices.into_iter().any(a_touchpad));
    }
}

/// Every device of the machine's; None where Windows does not say.
fn devices() -> Option<Vec<isize>> {
    let size = size_of::<RAWINPUTDEVICELIST>() as u32;
    let mut count = 0u32;
    // SAFETY: a count query, writing nothing.
    if unsafe { GetRawInputDeviceList(None, &mut count, size) } != 0 {
        return None;
    }
    // One may come between the two asks.
    count += 8;
    let mut list = vec![RAWINPUTDEVICELIST::default(); count as usize];
    // SAFETY: room for `count`.
    let got = unsafe { GetRawInputDeviceList(Some(list.as_mut_ptr()), &mut count, size) };
    list.truncate((got != u32::MAX).then_some(got as usize)?);
    Some(list.into_iter().map(|device| device.hDevice.0 as isize).collect())
}

/// Both collections a pen reports through, to `window` as `flags` say.
fn collections(window: HWND, flags: RAWINPUTDEVICE_FLAGS) -> [RAWINPUTDEVICE; 2] {
    [report::USAGE_PEN, report::USAGE_DIGITIZER].map(|usage| collection(usage, window, flags))
}

fn collection(usage: u16, window: HWND, flags: RAWINPUTDEVICE_FLAGS) -> RAWINPUTDEVICE {
    of_page(PAGE_DIGITIZER, usage, window, flags)
}

fn of_page(page: u16, usage: u16, window: HWND, flags: RAWINPUTDEVICE_FLAGS) -> RAWINPUTDEVICE {
    RAWINPUTDEVICE { usUsagePage: page, usUsage: usage, dwFlags: flags, hwndTarget: window }
}

/// What the device `handle` says it is; None where it is no HID device.
fn told_of(handle: isize) -> Option<RID_DEVICE_INFO_HID> {
    let mut info = RID_DEVICE_INFO { cbSize: size_of::<RID_DEVICE_INFO>() as u32, ..Default::default() };
    let mut size = info.cbSize;
    let device = Some(HANDLE(handle as *mut c_void));
    // SAFETY: room for one, its size said.
    let got = unsafe { GetRawInputDeviceInfoW(device, RIDI_DEVICEINFO, Some((&raw mut info).cast()), &mut size) };
    if got == u32::MAX || got == 0 || info.dwType != RIM_TYPEHID {
        return None;
    }
    // SAFETY: a HID device's is its `hid`.
    Some(unsafe { info.Anonymous.hid })
}

/// Whether the device `handle` is a touchpad.
fn a_touchpad(handle: isize) -> bool {
    told_of(handle).is_some_and(|hid| is_a_touchpad(hid.usUsagePage, hid.usUsage))
}

/// Whether a device whose top collection is `page` and `usage` is one.
pub(crate) fn is_a_touchpad(page: u16, usage: u16) -> bool {
    (page, usage) == (PAGE_DIGITIZER, report::USAGE_TOUCH_PAD)
}

/// Registers `devices` with the system: whether it took them.
fn register(devices: &[RAWINPUTDEVICE]) -> bool {
    // SAFETY: the devices, and their size.
    unsafe { RegisterRawInputDevices(devices, size_of::<RAWINPUTDEVICE>() as u32) }.is_ok()
}

/// Reads the reports of one WM_INPUT into the latest.
pub(crate) fn take(input: HRAWINPUT) {
    let header = size_of::<RAWINPUTHEADER>() as u32;
    let mut size = 0u32;
    // SAFETY: a size query, writing nothing.
    if unsafe { GetRawInputData(input, RID_INPUT, None, &mut size, header) } != 0 || size == 0 {
        return;
    }
    let mut words = vec![0u64; (size as usize).max(size_of::<RAWINPUT>()).div_ceil(8)];
    let room = words.as_mut_ptr().cast();
    // SAFETY: room for the size just given.
    if unsafe { GetRawInputData(input, RID_INPUT, Some(room), &mut size, header) } != size {
        return;
    }
    let Some((handle, reports, stride)) = hid_reports(&words, size as usize) else {
        return;
    };
    if OWN.with_borrow(|own| own.devices.contains(&handle)) {
        own_win::hear(handle, reports, stride, now_micros());
        return;
    }
    READING.with(|reading| {
        let mut reading = reading.borrow_mut();
        let Some((hid, kept)) = reading.as_mut() else {
            return;
        };
        let Some(device) = known(hid, kept, handle) else {
            return;
        };
        for report in reports.chunks_exact(stride) {
            let Some((flags, pose)) = device.read(hid, report) else {
                continue;
            };
            POSE.store(pose, Ordering::SeqCst);
            FLAGS.store(flags, Ordering::SeqCst);
            HEARD_AT.store(now(), Ordering::SeqCst);
            SEQUENCE.fetch_add(1, Ordering::SeqCst);
        }
    });
}

/// The device, the reports and their length of a HID input, as the system
/// wrote it: `size` bytes of `words`. None for any other input, or one
/// that holds no report.
pub(crate) fn hid_reports(words: &[u64], size: usize) -> Option<(isize, &[u8], usize)> {
    if words.len() * 8 < size.max(size_of::<RAWINPUT>()) {
        return None;
    }
    // SAFETY: room for a RAWINPUT, aligned for it.
    let raw = unsafe { &*words.as_ptr().cast::<RAWINPUT>() };
    if raw.header.dwType != RIM_TYPEHID.0 {
        return None;
    }
    // SAFETY: a HID input's data is its `hid`.
    let hid = unsafe { raw.data.hid };
    let (count, stride) = (hid.dwCount as usize, hid.dwSizeHid as usize);
    if count == 0 || stride == 0 {
        return None;
    }
    // SAFETY: the words' own bytes, `size` of them.
    let bytes = unsafe { std::slice::from_raw_parts(words.as_ptr().cast::<u8>(), size) };
    // ⛔THE REPORTS ARE READ ONLY WHERE THE SYSTEM WROTE: the C stepped
    // `count` strides on from the first without a look at the size it was
    // handed (native-memory-safety).
    let first = offset_of!(RAWINPUT, data) + offset_of!(RAWHID, bRawData);
    // Two 32-bit counts: their product and the offset fit a 64-bit size.
    let reports = bytes.get(first..first + count * stride)?;
    Some((raw.header.hDevice.0 as isize, reports, stride))
}

/// The device `handle` is, from what was kept or asked of the system; None
/// when the system gives no preparsed data for it.
fn known<'a>(hid: &Hid, kept: &'a mut Option<Device>, handle: isize) -> Option<&'a Device> {
    if kept.as_ref().is_some_and(|device| device.handle == handle) {
        return kept.as_ref();
    }
    // A pad's tip is a finger's: the system hands its reports here too,
    // where the app is in front ([`see_pads`]).
    if a_touchpad(handle) {
        return None;
    }
    let device = Some(HANDLE(handle as *mut c_void));
    let mut size = 0u32;
    // SAFETY: a size query, writing nothing.
    let asked = unsafe { GetRawInputDeviceInfoW(device, RIDI_PREPARSEDDATA, None, &mut size) };
    if asked != 0 || size == 0 {
        return None;
    }
    let mut preparsed = vec![0u64; (size as usize).div_ceil(8)];
    let room = preparsed.as_mut_ptr().cast();
    // SAFETY: room for the size just given.
    let got = unsafe { GetRawInputDeviceInfoW(device, RIDI_PREPARSEDDATA, Some(room), &mut size) };
    if got == u32::MAX {
        return None;
    }
    *kept = Some(Device::declared(hid, handle, preparsed));
    kept.as_ref()
}
