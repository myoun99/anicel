//! The Raw Input half: its life — started, polled, stopped — as the C's was
//! measured, and its reading of a report on a HID parser's answers made up
//! here.

use std::cell::RefCell;
use std::collections::HashMap;
use std::ffi::c_void;
use std::mem::offset_of;
use std::sync::atomic::Ordering;
use std::sync::{Mutex, MutexGuard, PoisonError};

use windows::Win32::Foundation::HANDLE;
use windows::Win32::UI::Input::{RAWHID, RAWINPUT, RID_DEVICE_INFO_HID};

use crate::own_kept::Make;
use crate::raw::{Device, FLAGS, HEARD_AT, Hid, Own, POSE, ValueCaps, hid_reports};
use crate::report::{pose, snapshot};

/// The `qpr_*` exports of one observer.
#[derive(Clone, Copy)]
struct Observer {
    abi_version: unsafe extern "C" fn() -> i32,
    start: unsafe extern "C" fn() -> i32,
    stop: unsafe extern "C" fn(),
    poll: unsafe extern "C" fn(*mut f32, i32) -> i32,
}

const RUST: Observer = Observer {
    abi_version: crate::qpr_abi_version,
    start: crate::qpr_start,
    stop: crate::qpr_stop,
    poll: crate::qpr_poll,
};

/// Room no observer wrote: a NaN no report holds.
const UNWRITTEN: u32 = 0x7FC0_DEAD;

/// What a poll of `cap` floats answers, and how many it wrote — always the
/// first of them. Their values are a pen's, when one is in reach.
fn polled(observer: Observer, cap: i32) -> (i32, usize) {
    let mut room = [f32::from_bits(UNWRITTEN); 9];
    // SAFETY: room for `cap` floats.
    let answer = unsafe { (observer.poll)(room.as_mut_ptr(), cap) };
    let written = room.iter().take_while(|value| value.to_bits() != UNWRITTEN).count();
    assert!(room[written..].iter().all(|value| value.to_bits() == UNWRITTEN), "{room:?}");
    (answer, written)
}

/// A process registers one window per collection: one observer at a time.
pub(super) fn one_at_a_time() -> MutexGuard<'static, ()> {
    static ONE_AT_A_TIME: Mutex<()> = Mutex::new(());
    ONE_AT_A_TIME.lock().unwrap_or_else(PoisonError::into_inner)
}

/// What a poll of seven floats reads, a report's whole.
fn seven(observer: Observer) -> [f32; 7] {
    let mut out = [f32::NAN; 7];
    // SAFETY: room for seven floats.
    assert_eq!(unsafe { (observer.poll)(out.as_mut_ptr(), 7) }, 1, "a live observer");
    out
}

/// What a poll of eight floats reads once `write` has written the latest
/// report: asked again till no pen's own report came between the two.
///
/// 🔬the-pen-hearing-age-test-goes-red-when-a-hand-moves (관제 12-13 09:15,
/// 025546 · 브러시 07:5x): the gates run on the user's machine, and a started
/// observer hears its digitizer — a pen in reach writes its report over the
/// one written here (`raw::take`), its hearing 4 ms old where 20 was
/// written. The counter tells it: none moved, none came.
fn heard_alone(observer: Observer, write: impl Fn()) -> [f32; 8] {
    let poll = || {
        let mut out = [f32::NAN; 8];
        // SAFETY: room for eight floats.
        assert_eq!(unsafe { (observer.poll)(out.as_mut_ptr(), 8) }, 1, "a live observer");
        out
    };
    for _ in 0..1000 {
        let counted = poll()[1];
        write();
        let out = poll();
        if out[1] == counted {
            return out;
        }
    }
    panic!("a pen's report came between every write and its ask");
}

#[derive(Debug, PartialEq)]
struct Life {
    abi: i32,
    before: Vec<(i32, usize)>,
    started: [i32; 2],
    live: Vec<(i32, usize)>,
    into_nothing: i32,
    after: Vec<(i32, usize)>,
}

fn life(observer: Observer) -> Life {
    let caps = [-1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9];
    let polls = || caps.iter().map(|&cap| polled(observer, cap)).collect();
    // SAFETY: each export of its declaration.
    unsafe {
        let abi = (observer.abi_version)();
        let before = polls();
        let started = [(observer.start)(), (observer.start)()];
        let live = polls();
        let into_nothing = (observer.poll)(std::ptr::null_mut(), 7);
        (observer.stop)();
        (observer.stop)();
        Life { abi, before, started, live, into_nothing, after: polls() }
    }
}

// Measured of the C 2026-11-07 and held since it is gone (connection-round-
// checklist A): nothing before a start and after the stop, and live, a
// record into room for two floats and more.
#[test]
fn the_observers_life() {
    let _turn = one_at_a_time();
    let none = vec![(0, 0); 11];
    let live = vec![
        (0, 0), (0, 0), (0, 0), (1, 2), (1, 2), (1, 2), (1, 5), (1, 5), (1, 7), (1, 8), (1, 8),
    ];
    let abi = super::bridge_asks("rawAbiVersion");
    let most = live.iter().map(|&(_, written)| written).max();
    assert_eq!(most, Some(super::bridge_asks("rawFloats") as usize), "the room the bridge hands over");
    assert_eq!(life(RUST), Life { abi, before: none.clone(), started: [1, 1], live, into_nothing: 0, after: none });
}

#[test]
fn the_latest_report_is_forgotten_at_stop() {
    let _turn = one_at_a_time();
    assert_eq!(crate::qpr_start(), 1);
    // A report no pen makes: all five buttons, and a lean and a twist.
    let heard = heard_alone(RUST, || {
        FLAGS.store(0x1F, Ordering::SeqCst);
        POSE.store(pose(Some((10.0, 20.0)), Some(30.0)), Ordering::SeqCst);
    });
    assert_eq!((heard[0], &heard[2..7]), (31.0, &[10.0, 20.0, 1.0, 30.0, 1.0][..]));
    crate::qpr_stop();
    assert_eq!(crate::qpr_start(), 1);
    let after = seven(RUST);
    crate::qpr_stop();
    assert_ne!(after[0], heard[0], "its buttons, stopped and started");
    assert_ne!(&after[2..], &heard[2..7], "its pose, stopped and started");
}

// the-pen-poll-ticks-while-the-app-idles: Dart reads at the ask whether the
// report still speaks for the pen.
#[test]
fn a_report_is_handed_over_with_its_age_and_its_hearing_forgotten_at_stop() {
    let _turn = one_at_a_time();
    assert_eq!(crate::qpr_start(), 1);
    // The clock twenty past its first millisecond, so a hearing 20 ms ago is
    // one of its own.
    crate::raw::now();
    std::thread::sleep(std::time::Duration::from_millis(20));
    let out = heard_alone(RUST, || HEARD_AT.store(crate::raw::now() - 20, Ordering::SeqCst));
    crate::qpr_stop();
    assert!((20.0..5_000.0).contains(&out[7]), "heard 20 ms ago: {}", out[7]);
    assert_eq!(HEARD_AT.load(Ordering::SeqCst), 0, "none heard, stopped");
}

/// What the HID parser answers, and what it was handed.
#[derive(Default)]
struct Parser {
    refuses: bool,
    usages: Vec<u16>,
    /// How many usages it says it wrote, when not as many as it did.
    claims: Option<u32>,
    caps: HashMap<u16, Vec<ValueCaps>>,
    /// Whether it writes the declarations and says it wrote none.
    says_none: bool,
    values: HashMap<u16, u32>,
    /// The reports and the first word of the device's data it was handed.
    reports: Vec<Vec<u8>>,
    data: Vec<u64>,
}

thread_local! {
    static PARSER: RefCell<Parser> = RefCell::new(Parser::default());
}

const SUCCESS: i32 = 0x0011_0000;
const NOT_THERE: i32 = 0xC011_0004_u32 as i32;

/// # Safety
/// As HidP_GetUsages.
unsafe extern "system" fn get_usages(
    _kind: i32,
    _page: u16,
    _link: u16,
    usages: *mut u16,
    count: *mut u32,
    data: *const c_void,
    report: *const u8,
    length: u32,
) -> i32 {
    PARSER.with(|parser| {
        let mut parser = parser.borrow_mut();
        // SAFETY: the caller's contract.
        unsafe {
            parser.data.push(data.cast::<u64>().read());
            parser.reports.push(std::slice::from_raw_parts(report, length as usize).to_vec());
            if parser.refuses {
                return NOT_THERE;
            }
            let given = parser.usages.len().min(*count as usize);
            usages.copy_from_nonoverlapping(parser.usages.as_ptr(), given);
            *count = parser.claims.unwrap_or(given as u32);
        }
        SUCCESS
    })
}

/// # Safety
/// As HidP_GetSpecificValueCaps.
unsafe extern "system" fn get_specific_value_caps(
    _kind: i32,
    _page: u16,
    _link: u16,
    usage: u16,
    caps: *mut ValueCaps,
    length: *mut u16,
    _data: *const c_void,
) -> i32 {
    PARSER.with(|parser| {
        let parser = parser.borrow();
        let Some(declared) = parser.caps.get(&usage) else {
            return NOT_THERE;
        };
        // SAFETY: the caller's contract.
        unsafe {
            let given = declared.len().min(*length as usize);
            caps.copy_from_nonoverlapping(declared.as_ptr(), given);
            *length = if parser.says_none { 0 } else { given as u16 };
        }
        SUCCESS
    })
}

/// # Safety
/// As HidP_GetUsageValue.
unsafe extern "system" fn get_usage_value(
    _kind: i32,
    _page: u16,
    _link: u16,
    usage: u16,
    value: *mut u32,
    _data: *const c_void,
    _report: *const u8,
    _length: u32,
) -> i32 {
    PARSER.with(|parser| match parser.borrow().values.get(&usage) {
        Some(&raw) => {
            // SAFETY: the caller's contract.
            unsafe { value.write(raw) };
            SUCCESS
        }
        None => NOT_THERE,
    })
}

const HID: Hid = Hid {
    get_usages,
    get_specific_value_caps: Some(get_specific_value_caps),
    get_usage_value: Some(get_usage_value),
};

/// A value declared over `logical`, `bit_size` bits wide, in degrees to
/// the power `units_exp`.
fn caps(bit_size: u16, logical: (i32, i32), units_exp: u32) -> ValueCaps {
    let mut caps = ValueCaps::default();
    caps.bit_size = bit_size;
    caps.logical_min = logical.0;
    caps.logical_max = logical.1;
    caps.physical_min = logical.0;
    caps.physical_max = logical.1;
    caps.units = 0x14;
    caps.units_exp = units_exp;
    caps
}

/// A pen whose X Tilt counts in hundredths of a degree, its Y Tilt in
/// degrees over a byte, and its twist in degrees.
fn pen() -> Parser {
    Parser {
        usages: vec![0x42, 0x45],
        caps: HashMap::from([
            (0x3D, vec![caps(16, (-9000, 9000), 0x0E)]),
            (0x3E, vec![caps(8, (-90, 90), 0)]),
            (0x41, vec![caps(9, (0, 359), 0)]),
        ]),
        values: HashMap::from([(0x3D, 4500), (0x3E, 0x100 - 30), (0x41, 270)]),
        ..Parser::default()
    }
}

/// What `hid` reads of `report` on a device of `parser`'s, as a snapshot of
/// seven floats.
fn read(parser: Parser, hid: Hid, report: &[u8]) -> Option<[f32; 7]> {
    PARSER.with(|kept| *kept.borrow_mut() = parser);
    let device = Device::declared(&hid, 7, vec![0xFEED, 0]);
    let (flags, pose) = device.read(&hid, report)?;
    let mut out = [f32::NAN; 7];
    snapshot(flags, 0, pose, 0.0, &mut out);
    Some(out)
}

#[test]
fn a_report_reads_its_buttons_lean_and_twist() {
    let read = read(pen(), HID, &[9, 8, 7, 6, 5]);
    assert_eq!(read, Some([5.0, 0.0, 45.0, -30.0, 1.0, 270.0, 1.0]));
    PARSER.with(|parser| {
        let parser = parser.borrow();
        assert_eq!(parser.reports, [vec![9, 8, 7, 6, 5]], "the report, whole");
        assert_eq!(parser.data, [0xFEED], "the device's own data");
    });
}

#[test]
fn a_lean_is_two_tilts() {
    for alone in [0x3D, 0x3E] {
        let mut parser = pen();
        parser.caps.retain(|&usage, _| usage != alone);
        let read = read(parser, HID, &[1]).expect("a report");
        assert_eq!(&read[2..], &[0.0, 0.0, 0.0, 270.0, 1.0], "without {alone:#x}");
    }
    for missing in [0x3D, 0x3E] {
        let mut parser = pen();
        parser.values.remove(&missing);
        let read = read(parser, HID, &[1]).expect("a report");
        assert_eq!(&read[2..], &[0.0, 0.0, 0.0, 270.0, 1.0], "a report without {missing:#x}");
    }
}

#[test]
fn a_report_without_a_twist_carries_none() {
    let mut parser = pen();
    parser.values.remove(&0x41);
    assert_eq!(read(parser, HID, &[1]).map(|read| [read[5], read[6]]), Some([0.0, 0.0]));
    let mut parser = pen();
    parser.caps.remove(&0x41);
    assert_eq!(read(parser, HID, &[1]).map(|read| [read[5], read[6]]), Some([0.0, 0.0]));
}

#[test]
fn what_declares_no_angle_reads_none() {
    let mut parser = pen();
    for declared in parser.caps.values_mut() {
        declared[0].units = 0;
    }
    assert_eq!(read(parser, HID, &[1]), Some([5.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]));
}

#[test]
fn the_first_declaration_is_the_pens() {
    let mut parser = pen();
    let other = caps(16, (-90, 90), 0);
    parser.caps.get_mut(&0x3D).expect("X Tilt").push(other);
    assert_eq!(read(parser, HID, &[1]).map(|read| read[2]), Some(45.0));
    let mut parser = pen();
    parser.caps.insert(0x3D, vec![]);
    assert_eq!(read(parser, HID, &[1]).map(|read| read[4]), Some(0.0), "declared nowhere");
    let parser = Parser { says_none: true, ..pen() };
    let read = read(parser, HID, &[1]);
    assert_eq!(read, Some([5.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]), "written, and said to be none");
}

#[test]
fn without_the_parsers_value_entries_the_buttons_alone() {
    let hid = Hid { get_specific_value_caps: None, ..HID };
    assert_eq!(read(pen(), hid, &[1]), Some([5.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]));
    let hid = Hid { get_usage_value: None, ..HID };
    assert_eq!(read(pen(), hid, &[1]), Some([5.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]));
}

#[test]
fn a_report_the_parser_refuses_is_not_read() {
    let parser = Parser { refuses: true, ..pen() };
    assert_eq!(read(parser, HID, &[1]), None);
}

#[test]
fn a_parser_is_not_read_past_the_room_it_was_handed() {
    let mut usages = vec![0x30; 32];
    usages[0] = 0x44;
    usages[31] = 0x42;
    let parser = Parser { usages, claims: Some(40), ..pen() };
    assert_eq!(read(parser, HID, &[1]).map(|read| read[0]), Some(3.0));
}

/// A raw input of `kind` holding `count` reports of `stride` bytes, the
/// system's bytes for them `reports`, and how many bytes it says it wrote.
fn input(kind: u32, stride: u32, count: u32, reports: &[u8]) -> (Vec<u64>, usize) {
    let first = offset_of!(RAWINPUT, data) + offset_of!(RAWHID, bRawData);
    let size = first + reports.len();
    let mut words = vec![0u64; size.max(size_of::<RAWINPUT>()).div_ceil(8)];
    let mut raw = RAWINPUT::default();
    raw.header.dwType = kind;
    raw.header.hDevice = HANDLE(0x1234 as *mut c_void);
    raw.data.hid = RAWHID { dwSizeHid: stride, dwCount: count, bRawData: [0] };
    // SAFETY: room for a RAWINPUT and the reports after its first byte.
    unsafe {
        words.as_mut_ptr().cast::<RAWINPUT>().write(raw);
        let bytes = words.as_mut_ptr().cast::<u8>().add(first);
        bytes.copy_from_nonoverlapping(reports.as_ptr(), reports.len());
    }
    (words, size)
}

#[test]
fn a_hid_input_holds_its_reports() {
    let written: &[u8] = &[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12];
    let (words, size) = input(2, 4, 3, written);
    let (device, reports, stride) = hid_reports(&words, size).expect("a HID input");
    assert_eq!((device, reports, stride), (0x1234, written, 4));
}

#[test]
fn reports_are_read_only_where_the_system_wrote() {
    let (words, size) = input(2, 4, 3, &[0; 12]);
    assert!(hid_reports(&words, size - 1).is_none(), "one byte short");
    let (words, size) = input(2, 4, 4, &[0; 12]);
    assert!(hid_reports(&words, size).is_none(), "one report more than written");
    let (words, size) = input(2, u32::MAX, u32::MAX, &[0; 12]);
    assert!(hid_reports(&words, size).is_none(), "more than there could be");
    let (words, size) = input(2, 4, 3, &[0; 12]);
    assert!(hid_reports(&words[..2], size).is_none(), "less room than an input");
}

#[test]
fn only_a_hid_input_with_reports_is_read() {
    let (words, size) = input(0, 4, 3, &[0; 12]);
    assert!(hid_reports(&words, size).is_none(), "a mouse's");
    let (words, size) = input(2, 4, 0, &[0; 12]);
    assert!(hid_reports(&words, size).is_none(), "no report");
    let (words, size) = input(2, 0, 3, &[0; 12]);
    assert!(hid_reports(&words, size).is_none(), "reports of no length");
}

#[test]
fn a_tablet_s_own_reports_are_its_maker_s_pages_of_the_device_that_has_the_pen() {
    let hid = |make: (u32, u32), page: u16, usage: u16| RID_DEVICE_INFO_HID {
        dwVendorId: make.0,
        dwProductId: make.1,
        usUsagePage: page,
        usUsage: usage,
        ..RID_DEVICE_INFO_HID::default()
    };
    let (tablet, mouse) = ((0x056A, 0x03FD), (0x046D, 0xC547));
    // 🔬A Cintiq's collections as Windows names them, 2026-12-26: its glass
    // and its keys beside its pen's — and a mouse of the same page.
    let devices = [
        (1, hid(tablet, 0xFF00, 0x04)),
        (2, hid(tablet, 0x0D, 0x04)),
        (3, hid(tablet, 0x0D, 0x01)),
        (4, hid(tablet, 0xFF00, 0x0A)),
        (5, hid(mouse, 0xFF00, 0x0A)),
        (6, hid(mouse, 0x01, 0x02)),
        (7, hid(tablet, 0xFF00, 0x0A)),
        (8, hid(tablet, 0x01, 0x80)),
    ];
    let own = Own { devices: vec![1, 4, 7], collections: vec![(0xFF00, 0x04), (0xFF00, 0x0A)] };
    assert_eq!(Own::of(&devices), own, "each collection once, however many devices have it");
    // What each of them is, for a form found of its reports to be known by.
    let is = |usage| Make { vendor: tablet.0, product: tablet.1, version: 0, page: 0xFF00, usage };
    assert_eq!(own.makes(&devices), [(1, is(0x04)), (4, is(0x0A)), (7, is(0x0A))]);
    // A pen page's other name; and a touch screen's is no pen's.
    assert_eq!(Own::of(&[(1, hid(tablet, 0xFF00, 0x04)), (2, hid(tablet, 0x0D, 0x02))]).devices, [1]);
    assert_eq!(Own::of(&devices[..2]), Own::default());
}
