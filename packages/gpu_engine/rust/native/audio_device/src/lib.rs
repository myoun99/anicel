//! The output device and the transport, and the capture beside it —
//! `qa_audio_device.c` in Rust (native-to-rust, 타임라인/콘티). The OS's
//! sound comes through cpal (native-to-rust-Q7, user 2026-11-06); the
//! exports keep the C's names and contracts (`qa_audio_device.dart` binds
//! them unchanged), and until the connection round the C is the answer key.

// The checkout this crate is built from, different in each: a build that
// another checkout left in the shared target folder is built again here,
// never run as this one's (gpu_engine's kernels/shared/one_checkout.rs).
const _CHECKOUT: Option<&str> = option_env!("QA_CHECKOUT");

#[cfg(target_os = "android")]
mod android;
mod backend;
mod buffer;
mod capture;
mod clock;
mod transport;
#[cfg(test)]
mod tests;

use std::ffi::{CStr, c_char};
use std::slice;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, Ordering::SeqCst};
use std::sync::{Mutex, MutexGuard, PoisonError};
use std::thread;
use std::time::Duration;

use audio_mix::{Clip, EnvelopeKey, Source, slice_or_empty};

use backend::{Backend, Built, Context, Direction, NullHeadset, Running};
use capture::Capture;
use transport::{MAX_BLOCK, Transport};

static PLAYBACK: Transport = Transport::new();
static CAPTURE: Capture = Capture::new();
static PLAYBACK_LATENCY: AtomicI64 = AtomicI64::new(0);
static CAPTURE_LATENCY: AtomicI64 = AtomicI64::new(0);

/// Whether the capture there is stands in for the one chosen
/// ([`Opened::stands_in`]) — told apart from [`DEVICES`], which is held
/// while a lost one is opened again: a take asks as it drains.
static CAPTURE_STANDS_IN: AtomicBool = AtomicBool::new(false);

/// 🚨A DEVICE IS MADE, UNMADE AND LISTED ONE CALL AT A TIME
/// (play-press-first-frame-stall, 10-15). The output opens on a worker, off
/// the thread that draws, while that thread may list the outputs, open the
/// microphone or hand over a schedule — so every door that makes, unmakes
/// or lists a device holds this, and so does the schedule's, whose slots a
/// close frees. ⛔Never a callback and never a transport field: those are
/// atomics, read on the realtime thread, which must never wait.
static DEVICES: Mutex<Devices> = Mutex::new(Devices { context: None, playback: None, capture: None });

struct Devices {
    context: Option<Context>,
    playback: Option<Opened>,
    capture: Option<Opened>,
}

/// A device running, the open that made it, and what it was opened for.
struct Opened {
    running: Running,
    open: u64,
    /// The device the settings name, or none for the system's default.
    chosen: Option<String>,
    /// Whether the default stands in for the one chosen, which was not
    /// there or would not open ([`on_the_chosen_or_the_default`]).
    stands_in: bool,
}

/// Each open of a device, the output's or the capture's — again on a new
/// default too: what a lost device's ask names, so an ask for one since
/// opened again or closed finds it gone.
static OPENS: AtomicU64 = AtomicU64::new(0);

fn devices() -> MutexGuard<'static, Devices> {
    DEVICES.lock().unwrap_or_else(PoisonError::into_inner)
}

impl Devices {
    /// The context of `backend`, made when there is none of it — but
    /// ⛔never yanked out from under an open output: then the one there is.
    fn context(&mut self, backend: Backend) -> Option<&mut Context> {
        let matches = self.context.as_ref().is_some_and(|context| context.backend == backend);
        if !matches && self.playback.is_none() {
            // The old one ends before the new one begins: on iOS both are
            // the app's one session.
            self.context = None;
            self.context = Context::new(backend);
        }
        self.context.as_mut()
    }

    /// `opened` is the output now, looked out from for the one chosen where
    /// it stands in for it.
    fn stand(&mut self, opened: Opened) {
        if let (true, Some(chosen), Some(context)) = (opened.stands_in, &opened.chosen, &self.context) {
            look_out_for_the_chosen(opened.open, context.backend, chosen.clone());
        }
        self.playback = Some(opened);
    }

    /// The device the output `open` stands in for, where it is the one
    /// there is and stands in for any.
    fn stands_in(&self, open: u64) -> Option<String> {
        let opened = self.playback.as_ref().filter(|opened| opened.open == open && opened.stands_in)?;
        opened.chosen.clone()
    }
}

/// The output's callback for `channels`: the transport rendered through a
/// mix bus of its own — or none when the memory is not there.
fn playback_render(channels: i32) -> Option<impl FnMut(&mut [f32]) + Send + 'static> {
    let lanes = channels as usize;
    let mut bus = Vec::new();
    bus.try_reserve_exact(MAX_BLOCK * lanes).ok()?;
    bus.resize(MAX_BLOCK * lanes, 0.0);
    let render = move |out: &mut [f32]| PLAYBACK.render(out, lanes, &mut bus, &transport::mix_slot);
    Some(heard_unless(runs_silent(), render))
}

/// 🚨A RUN STARTED WITH `ANICEL_SILENT` SET MAKES NO SOUND: its output is
/// mixed, metered and handed to the device as any run's, and what it hands
/// is silence ([`heard_unless`]). 🗣️a-measured-app-makes-no-sound (유저
/// 2026-12-08: 「앞으로 앱 켜서 뭐 확인할때 se행은 뮤트해줘. 컴 쓰는데
/// 그거때문에 소리나네」): `tool/qa/drive.ps1 launch` sets it — the one way
/// a session starts the app on a machine somebody uses — so the tool keeps
/// it, not a session's memory. ⛔Not a muted row: a row muted leaves the
/// schedule and is never mixed, and a run measured so weighs less than the
/// person's. ⛔Not `ANICEL_STAY_BEHIND`: whether a run may take the focus
/// and whether it may sound are two questions. Read at each open — a
/// person's start never sets it.
fn runs_silent() -> bool {
    std::env::var_os("ANICEL_SILENT").is_some()
}

/// `render`, what it fills handed on as it is — or, `silent`, as silence
/// once it has filled it: mixed, metered and counted all the same.
fn heard_unless<R: FnMut(&mut [f32])>(silent: bool, mut render: R) -> impl FnMut(&mut [f32]) {
    move |out: &mut [f32]| {
        render(out);
        if silent {
            out.fill(0.0);
        }
    }
}

fn new_open() -> u64 {
    OPENS.fetch_add(1, SeqCst) + 1
}

/// 🚨WHERE A DEVICE IS OPENED, THE ONE RULE: on the one `chosen`, and where
/// that is not there or will not open, on the system's default, never on
/// nothing — and whether the default stands in for it so. Asked at an open
/// and again when a device is lost, of the output and of the microphone.
/// ↩️Three openers in Dart had the first half each, and a device already
/// open had neither (유저 2026-12-30, 「에어팟으로 소리듣다가, 끄고
/// 재생하니까 재생이 시작안되거든?」).
fn on_the_chosen_or_the_default<T>(
    chosen: Option<&str>,
    mut open: impl FnMut(Option<&str>) -> Option<T>,
) -> Option<(T, bool)> {
    if chosen.is_some()
        && let Some(opened) = open(chosen)
    {
        return Some((opened, false));
    }
    open(None).map(|opened| (opened, chosen.is_some()))
}

/// The output called `name`, or the system's default for none, at
/// `(sample_rate, channels)`, made and not yet started: `open` is what its
/// stream asks to open again when it loses its device.
fn build_output(context: &Context, name: Option<&str>, geometry: (i32, i32), open: u64) -> Option<Built> {
    let lost = move || open_again(move || reopen_output(open));
    context.build_playback(name, geometry, &PLAYBACK_LATENCY, || playback_render(geometry.1), lost)
}

/// The capture called `name`, as the output.
fn build_input(context: &Context, name: Option<&str>, sample_rate: i32, open: u64) -> Option<Built> {
    let lost = move || open_again(move || reopen_input(open));
    context.build_capture(name, sample_rate, &CAPTURE_LATENCY, |input, channels| CAPTURE.deliver(input, channels), lost)
}

/// 🚨A DEVICE THAT IS LOST IS OPENED AGAIN (native-to-rust-Q7 ①, user
/// 2026-11-06). miniaudio moved a device on the system's default to each new
/// default; cpal's stays on the one it opened and says it lost it
/// (`backend::on_error`), as one chosen by name does when it goes. So it is
/// opened again by the one rule ([`on_the_chosen_or_the_default`]) — on a
/// thread of its own, never the device's, which waits for nothing — with
/// the transport or the ring untouched: what played plays on where it was,
/// and a take goes on counting.
fn open_again(reopen: impl FnOnce() + Send + 'static) {
    thread::spawn(reopen);
}

/// `built` started where it runs as it has to (`fits`) — else nothing to
/// run, which is an answer ([`reopen_output`]) and not a device that would
/// not open.
fn started_where(fits: bool, built: Built) -> Option<Option<Running>> {
    if fits { built.start().map(Some) } else { Some(None) }
}

/// The output open `open` made, opened again. ⛔Only at the rate and
/// channels the transport runs at — Dart conformed every sound to them: a
/// device that will not take them closes the output, which Dart's next arm
/// opens again, and conforms to. An ask for an output since opened again or
/// closed does nothing.
fn reopen_output(open: u64) {
    let mut devices = devices();
    let Some(Opened { running, chosen, .. }) = devices.playback.take_if(|opened| opened.open == open) else {
        return;
    };
    // The lost device's callback ends before the new one's starts: two
    // would both move the transport.
    drop(running);
    let geometry = (PLAYBACK.sample_rate(), PLAYBACK.channels());
    let open = new_open();
    let again = devices.context.as_ref().and_then(|context| {
        on_the_chosen_or_the_default(chosen.as_deref(), |name| {
            let built = build_output(context, name, geometry, open)?;
            started_where(built.geometry() == geometry, built)
        })
    });
    match again {
        Some((Some(running), stands_in)) => devices.stand(Opened { running, open, chosen, stands_in }),
        _ => PLAYBACK.close(|| {}),
    }
}

/// How often the one chosen is looked for while the default stands in for
/// it ([`look_out_for_the_chosen`]).
const LOOKS_EVERY: Duration = Duration::from_secs(2);

/// 🚨AN OUTPUT GOES BACK TO THE DEVICE CHOSEN WHEN THAT COMES BACK — never
/// under what plays: the next play is heard there. While the default stands
/// in for it on `open`, a thread looks for it by `name` with a host of its
/// own, holding nothing a play or a drawing thread waits for; it ends with
/// that open. ⛔Not asked at a press: listing holds the thread that asks,
/// and every play, scrub and cue would ask for itself.
fn look_out_for_the_chosen(open: u64, backend: Backend, name: String) {
    thread::spawn(move || {
        loop {
            thread::sleep(LOOKS_EVERY);
            if devices().stands_in(open).is_none() {
                return;
            }
            if !PLAYBACK.is_playing() && backend::is_there(backend, Direction::Playback, &name) {
                go_back_to_the_chosen(open);
            }
        }
    });
}

/// The output `open` on the device it was opened for again, where the
/// default stands in for it, that one opens and nothing plays. ⛔What stands
/// in is let go only once the other is made.
fn go_back_to_the_chosen(open: u64) {
    let mut devices = devices();
    let Some(chosen) = devices.stands_in(open).filter(|_| !PLAYBACK.is_playing()) else {
        return;
    };
    let geometry = (PLAYBACK.sample_rate(), PLAYBACK.channels());
    let open = new_open();
    let built = devices.context.as_ref().and_then(|context| build_output(context, Some(&chosen), geometry, open));
    let Some(built) = built else {
        return;
    };
    devices.playback = None;
    match started_where(built.geometry() == geometry, built).flatten() {
        Some(running) => devices.stand(Opened { running, open, chosen: Some(chosen), stands_in: false }),
        None => PLAYBACK.close(|| {}),
    }
}

/// The capture open `open` made, opened again — as the output's, at the
/// ring's rate or not at all; what channels the microphone has are folded
/// to the ring's (`capture::Capture::deliver`).
fn reopen_input(open: u64) {
    let mut devices = devices();
    let Some(Opened { running, chosen, .. }) = devices.capture.take_if(|opened| opened.open == open) else {
        return;
    };
    drop(running);
    let rate = CAPTURE.sample_rate();
    let open = new_open();
    let again = devices.context.as_ref().and_then(|context| {
        on_the_chosen_or_the_default(chosen.as_deref(), |name| {
            let built = build_input(context, name, rate, open)?;
            started_where(built.geometry().0 == rate, built)
        })
    });
    match again {
        Some((Some(running), stands_in)) => {
            CAPTURE_STANDS_IN.store(stands_in, SeqCst);
            devices.capture = Some(Opened { running, open, chosen, stands_in });
        }
        _ => CAPTURE.close(),
    }
}

/// The device a door names: null for the system's default.
///
/// # Safety
/// `name` is null or points at a NUL-terminated text.
unsafe fn named(name: *const c_char) -> Option<String> {
    // SAFETY: the caller's contract.
    (!name.is_null()).then(|| unsafe { CStr::from_ptr(name) }.to_string_lossy().into_owned())
}

/// A clock's point into `out2` — `[0]` what it counts, `[1]` when — and
/// whether there was one.
///
/// # Safety
/// `out2` is null or points at two values.
unsafe fn give_point(point: Option<(i64, i64)>, out2: *mut i64) -> i32 {
    let Some((count, time_us)) = point else {
        return 0;
    };
    // SAFETY: the caller's contract.
    unsafe {
        *out2 = count;
        *out2.add(1) = time_us;
    }
    1
}

// --- The device's own PCM -------------------------------------------------

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_buffer_new(floats: i64) -> *mut f32 {
    buffer::new(floats)
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_buffer_retain(samples: *mut f32) -> *mut f32 {
    buffer::retain(samples)
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_buffer_release(samples: *mut f32) {
    buffer::release(samples)
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_buffer_holds(samples: *mut f32) -> i32 {
    buffer::holds(samples)
}

// --- Listing --------------------------------------------------------------

/// Lists the devices again and how many `kind` has (0 playback, 1
/// capture), or -1 when the context cannot ask. Call before
/// [`qa_audio_device_describe`], which reads the list this caches.
#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_device_count(kind: i32, backend: i32) -> i32 {
    let mut devices = devices();
    let Some(context) = devices.context(Backend::of(backend)) else {
        return -1;
    };
    if !context.refresh() {
        return -1;
    }
    context.listed(Direction::of(kind)).len() as i32
}

/// Device `index`'s UTF-8 name into `out_name`, NUL-terminated and cut to
/// `capacity`, and whether it is the system's default: the name's byte
/// length, or -1 for a bad index or capacity.
///
/// # Safety
/// `out_name` is null or points at `capacity` bytes; `out_is_default` is
/// null or points at one value.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_audio_device_describe(
    kind: i32,
    index: i32,
    out_name: *mut c_char,
    capacity: i32,
    out_is_default: *mut i32,
) -> i32 {
    let devices = devices();
    let Some(context) = &devices.context else {
        return -1;
    };
    let listed = context.listed(Direction::of(kind));
    let Some(info) = usize::try_from(index).ok().and_then(|index| listed.get(index)) else {
        return -1;
    };
    if out_name.is_null() || capacity <= 1 {
        return -1;
    }
    let name = info.name.as_bytes();
    let length = name.iter().take(capacity as usize - 1).take_while(|&&byte| byte != 0).count();
    // SAFETY: the caller's contract; `length` < `capacity`.
    unsafe {
        let out = slice::from_raw_parts_mut(out_name.cast::<u8>(), length + 1);
        out[..length].copy_from_slice(&name[..length]);
        out[length] = 0;
        if !out_is_default.is_null() {
            *out_is_default = i32::from(info.is_default);
        }
    }
    length as i32
}

/// The null backend's headset is taken away (0), connected (1), or
/// connected and stands still, asking for nothing (2) — a bench's, for what
/// a person's does. What is open on it loses its device as it goes.
#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_null_headset(state: i32) {
    let headset = NullHeadset::of(state);
    headset.set();
    let devices = devices();
    for opened in [&devices.playback, &devices.capture].into_iter().flatten() {
        opened.running.null_headset_is(headset);
    }
}

// --- The output -----------------------------------------------------------

/// Opens the output: `backend` 0 the OS's, 1 the null backend; on the
/// device called `device_name`, a UTF-8 text, or where that is null or not
/// there on the system's default ([`on_the_chosen_or_the_default`]). The
/// device's sample rate — the one asked for, or the device's own when it
/// refuses that one — or 0 when it did not open. Open already, the open
/// one's.
///
/// # Safety
/// `device_name` is null or points at a NUL-terminated text.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_audio_device_open_on(
    sample_rate: i32,
    channels: i32,
    backend: i32,
    device_name: *const c_char,
) -> i32 {
    // SAFETY: the caller's contract.
    let chosen = unsafe { named(device_name) };
    let mut devices = devices();
    if devices.playback.is_some() {
        return PLAYBACK.sample_rate();
    }
    if sample_rate <= 0 || channels <= 0 || channels > 8 {
        return 0;
    }
    let Some(context) = devices.context(Backend::of(backend)) else {
        return 0;
    };
    let open = new_open();
    let opened = on_the_chosen_or_the_default(chosen.as_deref(), |name| {
        let built = build_output(context, name, (sample_rate, channels), open)?;
        let (rate, lanes) = built.geometry();
        PLAYBACK.open(rate, lanes);
        let running = built.start();
        if running.is_none() {
            PLAYBACK.not_started();
        }
        running
    });
    let Some((running, stands_in)) = opened else {
        return 0;
    };
    devices.stand(Opened { running, open, chosen, stands_in });
    PLAYBACK.sample_rate()
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_device_close() {
    let mut devices = devices();
    if let Some(opened) = devices.playback.take() {
        PLAYBACK.close(|| drop(opened));
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_device_is_open() -> i32 {
    i32::from(PLAYBACK.is_open())
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_device_sample_rate() -> i32 {
    PLAYBACK.sample_rate()
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_device_channels() -> i32 {
    PLAYBACK.channels()
}

/// The output's own latency in samples — what the picture is pulled
/// forward by so it matches what is heard; what this cannot account for is
/// the residual the user's A/V offset removes.
#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_device_latency_samples() -> i64 {
    if !PLAYBACK.is_open() {
        return 0;
    }
    PLAYBACK_LATENCY.load(SeqCst)
}

// --- The transport --------------------------------------------------------

/// Replaces the schedule (see `Transport::set_schedule`): 1, or 0 for a
/// negative count or a source that plays no buffer of its whole length.
///
/// # Safety
/// Each pointer is null or points at its count of values.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_audio_device_set_schedule(
    clips: *const Clip,
    clip_count: i32,
    sources: *const Source,
    source_count: i32,
    envelope_keys: *const EnvelopeKey,
    envelope_key_count: i32,
) -> i32 {
    let _devices = devices();
    if clip_count < 0 || source_count < 0 || envelope_key_count < 0 {
        return 0;
    }
    // SAFETY: the caller's contract.
    let (clips, sources, keys) = unsafe {
        (
            slice_or_empty(clips, clip_count),
            slice_or_empty(sources, source_count),
            slice_or_empty(envelope_keys, envelope_key_count),
        )
    };
    i32::from(PLAYBACK.set_schedule(clips, sources, keys))
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_device_play(start_sample: i64, stop_sample: i64, looping: i32, lead_samples: i64) -> i32 {
    PLAYBACK.play(start_sample, stop_sample, looping != 0, lead_samples)
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_device_peak(channel: i32) -> f64 {
    PLAYBACK.peak(channel)
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_device_stop() {
    PLAYBACK.stop()
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_device_stop_run(run: i32) {
    PLAYBACK.stop_run(run)
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_device_is_playing() -> i32 {
    i32::from(PLAYBACK.is_playing())
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_device_position() -> i64 {
    PLAYBACK.position()
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_device_seek(sample: i64) {
    PLAYBACK.seek(sample)
}

/// The latest point of the clock's line into `out2` — `[0]` the samples
/// handed when that callback returned, `[1]` when it was asked for them,
/// on [`qa_audio_clock_now_us`]'s clock: 1, or 0 when there is none yet.
///
/// # Safety
/// `out2` is null or points at two values.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_audio_device_clock(out2: *mut i64) -> i32 {
    if out2.is_null() {
        return 0;
    }
    // SAFETY: the caller's contract.
    unsafe { give_point(PLAYBACK.clock(), out2) }
}

/// The time now on the clock the lines' points are stamped with.
#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_clock_now_us() -> i64 {
    clock::now_us()
}

// --- Capture --------------------------------------------------------------

/// Opens the capture at `sample_rate` — the project's, so what lands in
/// the ring needs no conform, unless the device refuses it and runs at its
/// own — of the device's own channel count (read
/// [`qa_audio_capture_channels`] after), and starts it delivering into the
/// ring. `device_name` as the output's. The delivered rate, or 0 — which
/// on macOS, iOS and Android includes "no microphone permission".
///
/// # Safety
/// `device_name` is null or points at a NUL-terminated text.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_audio_capture_start_on(sample_rate: i32, backend: i32, device_name: *const c_char) -> i32 {
    // SAFETY: the caller's contract.
    let chosen = unsafe { named(device_name) };
    let mut devices = devices();
    if CAPTURE.is_open() || sample_rate <= 0 {
        return 0;
    }
    let Some(context) = devices.context(Backend::of(backend)) else {
        return 0;
    };
    let open = new_open();
    let opened = on_the_chosen_or_the_default(chosen.as_deref(), |name| {
        let built = build_input(context, name, sample_rate, open)?;
        let (rate, channels) = built.geometry();
        if !CAPTURE.open(channels, rate) {
            return None;
        }
        let running = built.start();
        if running.is_none() {
            CAPTURE.close();
        }
        running
    });
    let Some((running, stands_in)) = opened else {
        return 0;
    };
    CAPTURE_STANDS_IN.store(stands_in, SeqCst);
    devices.capture = Some(Opened { running, open, chosen, stands_in });
    CAPTURE.sample_rate()
}

/// Drains up to `max_floats` from the ring into `out`: the floats copied.
/// The control thread's alone — the far end from the callback.
///
/// # Safety
/// `out` is null or points at `max_floats` values.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_audio_capture_read(out: *mut f32, max_floats: i32) -> i32 {
    if out.is_null() || max_floats <= 0 {
        return 0;
    }
    // SAFETY: the caller's contract.
    let out = unsafe { slice::from_raw_parts_mut(out, max_floats as usize) };
    CAPTURE.read(out) as i32
}

/// Stops the capture: once its device is unmade its callback can no
/// longer run, and the ring goes. Read the tail BEFORE.
#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_capture_stop() {
    let mut devices = devices();
    if let Some(opened) = devices.capture.take() {
        drop(opened);
        CAPTURE.close();
    }
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_capture_is_open() -> i32 {
    i32::from(CAPTURE.is_open())
}

/// Whether the system's default takes the place of the microphone chosen
/// ([`on_the_chosen_or_the_default`]) — from the start or since it went.
/// Waits for nothing.
#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_capture_stands_in() -> i32 {
    i32::from(CAPTURE.is_open() && CAPTURE_STANDS_IN.load(SeqCst))
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_capture_channels() -> i32 {
    CAPTURE.channels()
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_capture_sample_rate() -> i32 {
    CAPTURE.sample_rate()
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_capture_dropped_frames() -> i64 {
    CAPTURE.dropped_frames()
}

#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_capture_frames() -> i64 {
    CAPTURE.frames()
}

/// The latest point of the capture's line into `out2` — `[0]` the frames
/// the ring had been given when that callback returned, `[1]` when it was
/// asked for them: 1, or 0 with none open or none spoken yet.
///
/// # Safety
/// `out2` is null or points at two values.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn qa_audio_capture_clock(out2: *mut i64) -> i32 {
    if out2.is_null() {
        return 0;
    }
    // SAFETY: the caller's contract.
    unsafe { give_point(CAPTURE.clock(), out2) }
}

/// The capture's own buffering in samples — how far behind now the newest
/// delivered sample is. NOT applied here: the recorder decides what
/// alignment means.
#[unsafe(no_mangle)]
pub extern "C" fn qa_audio_capture_latency_samples() -> i64 {
    if !CAPTURE.is_open() {
        return 0;
    }
    CAPTURE_LATENCY.load(SeqCst)
}
