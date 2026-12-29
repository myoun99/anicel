//! The devices a context lists and opens: the OS's, through cpal — or the
//! null backend's, which runs the real callback on a real thread with no
//! hardware: how the transport is tested on a runner with no sound card.
//! The null devices are miniaudio's, as the C opened them: one of each,
//! the default, a period of 10ms and three of them in the buffer — and a
//! headset a test connects, takes away and has stand still ([`NullHeadset`]).

use std::sync::Arc;
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicI64, Ordering::SeqCst};
use std::thread::{self, JoinHandle};
use std::time::{Duration, Instant};

use cpal::traits::{DeviceTrait, HostTrait, StreamTrait};

/// Which devices a context reaches: the door's `backend` — 1 the null
/// backend, anything else the OS's.
#[derive(Clone, Copy, PartialEq)]
pub(crate) enum Backend {
    System,
    Null,
}

impl Backend {
    pub(crate) fn of(backend: i32) -> Backend {
        if backend == 1 { Backend::Null } else { Backend::System }
    }
}

/// Which way a device's sound goes: the door's `kind` — 1 capture,
/// anything else playback.
#[derive(Clone, Copy, PartialEq)]
pub(crate) enum Direction {
    Playback,
    Capture,
}

impl Direction {
    pub(crate) fn of(kind: i32) -> Direction {
        if kind == 1 { Direction::Capture } else { Direction::Playback }
    }
}

/// One listed device, as `qa_audio_device_describe` tells it.
pub(crate) struct Info {
    pub(crate) name: String,
    pub(crate) is_default: bool,
}

const NULL_PERIOD_MS: i64 = 10;
const NULL_PERIODS: i64 = 3;
const NULL_CHANNELS: i32 = 2;

/// The context (AUDIO-PRO R4): it outlives devices — listing and opening
/// by index both need one — with the list the last count cached, which a
/// describe reads.
pub(crate) struct Context {
    pub(crate) backend: Backend,
    host: Option<cpal::Host>,
    playback: Vec<Info>,
    capture: Vec<Info>,
}

impl Context {
    /// The context of `backend` — or none when the OS's will not come up.
    pub(crate) fn new(backend: Backend) -> Option<Context> {
        let host = match backend {
            Backend::Null => None,
            Backend::System => {
                session::begin()?;
                Some(cpal::default_host())
            }
        };
        Some(Context { backend, host, playback: Vec::new(), capture: Vec::new() })
    }

    /// Lists the devices again, the cache with them; false when the OS
    /// cannot say.
    pub(crate) fn refresh(&mut self) -> bool {
        let Some(host) = &self.host else {
            self.playback = null_list(Direction::Playback);
            self.capture = null_list(Direction::Capture);
            return true;
        };
        let (Some(playback), Some(capture)) =
            (system_list(host, Direction::Playback), system_list(host, Direction::Capture))
        else {
            return false;
        };
        self.playback = playback.into_iter().map(|(info, _)| info).collect();
        self.capture = capture.into_iter().map(|(info, _)| info).collect();
        true
    }

    /// The cached list of `direction`.
    pub(crate) fn listed(&self, direction: Direction) -> &[Info] {
        match direction {
            Direction::Playback => &self.playback,
            Direction::Capture => &self.capture,
        }
    }

    /// The device called `name` in a FRESH list, or the system's default
    /// for none. ⛔A name nothing goes by finds nothing rather than
    /// something else: the fallback to the default is the one rule's
    /// (`on_the_chosen_or_the_default`).
    fn pick(&self, direction: Direction, name: Option<&str>) -> Option<Picked> {
        let Some(name) = name else {
            return Some(match &self.host {
                None => Picked::Null { headset: false },
                Some(host) => Picked::System(match direction {
                    Direction::Playback => host.default_output_device()?,
                    Direction::Capture => host.default_input_device()?,
                }),
            });
        };
        match &self.host {
            None => {
                let there = null_list(direction).into_iter().map(|info| {
                    let headset = info.name == NULL_HEADSET_NAME;
                    (info, Picked::Null { headset })
                });
                called(there, name)
            }
            Some(host) => called(system_list(host, direction)?, name).map(Picked::System),
        }
    }

    /// The playback device called `name`, or the system's default for none,
    /// of `channels` at `sample_rate` — or at the
    /// device's own rate when it refuses that one ([`at_rate_or_its_own`]) —
    /// made and not yet started. `make_render` makes the callback that fills
    /// each buffer it asks for, interleaved; `lost` is asked for when it
    /// loses its device ([`on_error`]).
    pub(crate) fn build_playback<R: FnMut(&mut [f32]) + Send + 'static>(
        &self,
        name: Option<&str>,
        (sample_rate, channels): (i32, i32),
        latency: &'static AtomicI64,
        make_render: impl Fn() -> Option<R>,
        lost: impl Fn() + Clone + Send + 'static,
    ) -> Option<Built> {
        match self.pick(Direction::Playback, name)? {
            Picked::Null { headset } => {
                let period = null_period(sample_rate);
                latency.store(period as i64 * NULL_PERIODS, SeqCst);
                let mut render = make_render()?;
                let mut buffer = vec![0.0f32; period * channels as usize];
                let body = move |told: &Told| {
                    // Handed up to a full buffer ahead of what the wall has played.
                    paced(told, sample_rate, period, period as i64 * NULL_PERIODS, || render(&mut buffer));
                };
                Some(Built::null(body, lost, headset, (sample_rate, channels)))
            }
            Picked::System(device) => {
                let build = |rate: i32| {
                    let config = cpal::StreamConfig {
                        channels: u16::try_from(channels).ok()?,
                        sample_rate: u32::try_from(rate).ok()?,
                        buffer_size: cpal::BufferSize::Default,
                    };
                    let mut render = make_render()?;
                    let callback = move |out: &mut [f32], info: &cpal::OutputCallbackInfo| {
                        let stamp = info.timestamp();
                        report(latency, stamp.playback.duration_since(stamp.callback), rate);
                        render(out);
                    };
                    latency.store(0, SeqCst);
                    let errors = on_error(lost.clone());
                    device.build_output_stream::<f32, _, _>(config, callback, errors, None).ok()
                };
                let own = || Some(device.default_output_config().ok()?.sample_rate() as i32);
                let (stream, sample_rate) = at_rate_or_its_own(sample_rate, own, build)?;
                latency.fetch_max(stream.buffer_size().map_or(0, i64::from), SeqCst);
                Some(Built { device: Starting::System(stream), sample_rate, channels })
            }
        }
    }

    /// The capture device called `name`, or the system's default for none,
    /// at `sample_rate` — or at its own rate, as the
    /// playback's — of its own channel count, made and not yet started:
    /// `deliver` takes each buffer it fills, interleaved, and its channels. `lost` as the
    /// playback's.
    pub(crate) fn build_capture(
        &self,
        name: Option<&str>,
        sample_rate: i32,
        latency: &'static AtomicI64,
        deliver: fn(&[f32], i32),
        lost: impl Fn() + Clone + Send + 'static,
    ) -> Option<Built> {
        match self.pick(Direction::Capture, name)? {
            Picked::Null { headset } => {
                let period = null_period(sample_rate);
                latency.store(period as i64 * NULL_PERIODS, SeqCst);
                // A headset's microphone is one.
                let channels = if headset { 1 } else { NULL_CHANNELS };
                let buffer = vec![0.0f32; period * channels as usize];
                let body = move |told: &Told| {
                    // Delivered once the wall has taken it in: silence.
                    paced(told, sample_rate, period, 0, || deliver(&buffer, channels));
                };
                Some(Built::null(body, lost, headset, (sample_rate, channels)))
            }
            Picked::System(device) => {
                let native = device.default_input_config().ok()?;
                let channels = i32::from(native.channels());
                let build = |rate: i32| {
                    let config = cpal::StreamConfig {
                        channels: native.channels(),
                        sample_rate: u32::try_from(rate).ok()?,
                        buffer_size: cpal::BufferSize::Default,
                    };
                    let callback = move |input: &[f32], info: &cpal::InputCallbackInfo| {
                        let stamp = info.timestamp();
                        report(latency, stamp.callback.duration_since(stamp.capture), rate);
                        deliver(input, channels);
                    };
                    latency.store(0, SeqCst);
                    let errors = on_error(lost.clone());
                    device.build_input_stream::<f32, _, _>(config, callback, errors, None).ok()
                };
                let own = || Some(native.sample_rate() as i32);
                let (stream, sample_rate) = at_rate_or_its_own(sample_rate, own, build)?;
                latency.fetch_max(stream.buffer_size().map_or(0, i64::from), SeqCst);
                Some(Built { device: Starting::System(stream), sample_rate, channels })
            }
        }
    }
}

impl Drop for Context {
    fn drop(&mut self) {
        if self.host.is_some() {
            session::end();
        }
    }
}

/// The stream `build` makes at `asked`, and that rate — or, refused, the
/// one it makes at the device's `own` rate when that is another, and that
/// rate. ↩️miniaudio converted a refused rate itself; cpal does not, so the
/// rate the device runs at goes back to the caller, who conforms to it, as
/// the doors always said a device's rate might (`qa_audio_device_open`).
pub(crate) fn at_rate_or_its_own<T>(
    asked: i32,
    own: impl FnOnce() -> Option<i32>,
    mut build: impl FnMut(i32) -> Option<T>,
) -> Option<(T, i32)> {
    if let Some(built) = build(asked) {
        return Some((built, asked));
    }
    let own = own().filter(|&own| own != asked)?;
    build(own).map(|built| (built, own))
}

/// The first of `listed` that goes by `name`.
fn called<T>(listed: impl IntoIterator<Item = (Info, T)>, name: &str) -> Option<T> {
    listed.into_iter().find_map(|(info, device)| (info.name == name).then_some(device))
}

/// Whether a device called `name` is there now — listed by a host of its
/// own, so nobody's context is waited for.
pub(crate) fn is_there(backend: Backend, direction: Direction, name: &str) -> bool {
    match backend {
        Backend::Null => called(null_list(direction).into_iter().map(|info| (info, ())), name).is_some(),
        Backend::System => system_list(&cpal::default_host(), direction).is_some_and(|all| called(all, name).is_some()),
    }
}

/// A stream's error callback: one whose device is lost asks for `lost`.
/// cpal's WASAPI stream never moves to a new default, and says it lost the
/// old one instead — invalidated, or unavailable when no default is left;
/// one on a device chosen by name says so when that is taken away. ⚠️On
/// the device's thread: `lost` waits for nothing.
///
/// ↩️A device chosen by name never asked — 「it stays the one chosen」 —
/// and stood open and dead: nothing it was asked to play began (유저
/// 2026-12-30, a-chosen-output-that-goes-away-stops-every-play).
pub(crate) fn on_error(lost: impl Fn() + Send + 'static) -> impl FnMut(cpal::Error) + Send + 'static {
    use cpal::ErrorKind::{DeviceNotAvailable, StreamInvalidated};
    move |error| {
        if matches!(error.kind(), StreamInvalidated | DeviceNotAvailable) {
            lost();
        }
    }
}

/// F-190 (user 2026-09-27: a Bluetooth headset plays every other app, and
/// this one out of the speaker). iOS keeps ONE audio session per app, and
/// the C set it to PlayAndRecord — the voice take needs the input — with
/// DefaultToSpeaker and AllowBluetoothA2DP: under PlayAndRecord a headset
/// is an allowed output only when the session says so. cpal sets no
/// category at all (native-to-rust-Q7 ②), so the context does, and
/// activates the session as miniaudio's did; elsewhere there is none.
#[cfg(target_os = "ios")]
mod session {
    use objc2_avf_audio::{AVAudioSession, AVAudioSessionCategoryOptions, AVAudioSessionCategoryPlayAndRecord};

    /// The session set and active — or none, and the OS's context does not
    /// come up, as the C's did not.
    pub(super) fn begin() -> Option<()> {
        // SAFETY: the app's one session, and a category the framework
        // defines.
        unsafe {
            let session = AVAudioSession::sharedInstance();
            let options =
                AVAudioSessionCategoryOptions::DefaultToSpeaker | AVAudioSessionCategoryOptions::AllowBluetoothA2DP;
            session.setCategory_withOptions_error(AVAudioSessionCategoryPlayAndRecord?, options).ok()?;
            session.setActive_error(true).ok()
        }
    }

    pub(super) fn end() {
        // SAFETY: as above.
        let _ = unsafe { AVAudioSession::sharedInstance().setActive_error(false) };
    }
}

#[cfg(target_os = "android")]
mod session {
    /// Up once the plugin has handed the context cpal's AAudio host asks
    /// the JVM through (`crate::android`) — before, the OS's context does
    /// not come up, and an open fails as one the OS refused rather than
    /// panicking in the host.
    pub(super) fn begin() -> Option<()> {
        crate::android::context_handed().then_some(())
    }

    pub(super) fn end() {}
}

#[cfg(not(any(target_os = "ios", target_os = "android")))]
mod session {
    pub(super) fn begin() -> Option<()> {
        Some(())
    }

    pub(super) fn end() {}
}

enum Picked {
    Null { headset: bool },
    System(cpal::Device),
}

/// A device made: the geometry it runs at, and its callback not yet
/// asked to run.
pub(crate) struct Built {
    device: Starting,
    pub(crate) sample_rate: i32,
    pub(crate) channels: i32,
}

enum Starting {
    Null(Box<dyn FnOnce() -> Option<NullThread> + Send>),
    System(cpal::Stream),
}

impl Built {
    /// A null device running `body` on its thread, `headset` or the
    /// default; it asks for `lost` when it loses its device
    /// ([`NullThread::lose`]).
    fn null(
        body: impl FnOnce(&Told) + Send + 'static,
        lost: impl Fn() + Send + 'static,
        headset: bool,
        (sample_rate, channels): (i32, i32),
    ) -> Built {
        let start = move || NullThread::spawn(body, lost, headset);
        Built { device: Starting::Null(Box::new(start)), sample_rate, channels }
    }

    pub(crate) fn geometry(&self) -> (i32, i32) {
        (self.sample_rate, self.channels)
    }

    /// Starts it — or none, and it is gone.
    pub(crate) fn start(self) -> Option<Running> {
        match self.device {
            Starting::Null(start) => start().map(Running::Null),
            Starting::System(stream) => stream.play().ok().map(|()| Running::System(stream)),
        }
    }
}

/// A device running. ⚠️Dropped, it stops, and once the drop returns its
/// callback can no longer run — the C's ma_device_uninit, which joins the
/// device thread: cpal's streams join theirs or stop their unit.
pub(crate) enum Running {
    Null(NullThread),
    #[expect(dead_code, reason = "held for its drop, which unmakes the device")]
    System(cpal::Stream),
}

impl Running {
    /// The null headset is `headset` now: one running on it hears so.
    pub(crate) fn null_headset_is(&self, headset: NullHeadset) {
        if let Running::Null(thread) = self
            && thread.headset
        {
            thread.told.still.store(headset == NullHeadset::Still, SeqCst);
            if headset == NullHeadset::Away {
                thread.lose();
            }
        }
    }
}

/// The null backend's second device: a headset that a test connects and
/// takes away, as a person does theirs — an output and a microphone.
#[derive(Clone, Copy, PartialEq)]
pub(crate) enum NullHeadset {
    Away,
    There,
    /// There, and its thread asks for nothing: a device whose clock stands.
    Still,
}

impl NullHeadset {
    pub(crate) fn of(state: i32) -> NullHeadset {
        match state {
            1 => NullHeadset::There,
            2 => NullHeadset::Still,
            _ => NullHeadset::Away,
        }
    }

    fn now() -> NullHeadset {
        NullHeadset::of(NULL_HEADSET.load(SeqCst))
    }

    /// This from here on.
    pub(crate) fn set(self) {
        NULL_HEADSET.store(self as i32, SeqCst);
    }
}

static NULL_HEADSET: AtomicI32 = AtomicI32::new(NullHeadset::Away as i32);

pub(crate) const NULL_HEADSET_NAME: &str = "NULL Headset";

/// The null backend's device thread.
pub(crate) struct NullThread {
    headset: bool,
    told: Arc<Told>,
    thread: Option<JoinHandle<()>>,
}

/// What a null device's thread is told: to stop — its drop —, that its
/// device is lost, or that it stands still.
#[derive(Default)]
struct Told {
    stop: AtomicBool,
    lost: AtomicBool,
    still: AtomicBool,
}

impl NullThread {
    fn spawn(
        body: impl FnOnce(&Told) + Send + 'static,
        lost: impl Fn() + Send + 'static,
        headset: bool,
    ) -> Option<NullThread> {
        let still = headset && NullHeadset::now() == NullHeadset::Still;
        let told = Arc::new(Told { still: AtomicBool::new(still), ..Told::default() });
        let seen = Arc::clone(&told);
        let run = move || {
            body(&seen);
            // As a system stream's error is: said on the device's own
            // thread, which runs no more.
            if seen.lost.load(SeqCst) {
                lost();
            }
        };
        let thread = thread::Builder::new().name("null audio device".into()).spawn(run).ok()?;
        Some(NullThread { headset, told, thread: Some(thread) })
    }

    /// Its device lost, as the system's default changing under a stream
    /// loses it: the thread says so, and runs no more.
    pub(crate) fn lose(&self) {
        self.told.lost.store(true, SeqCst);
        self.told.stop.store(true, SeqCst);
    }
}

impl Drop for NullThread {
    fn drop(&mut self) {
        self.told.stop.store(true, SeqCst);
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

fn null_list(direction: Direction) -> Vec<Info> {
    let default = match direction {
        Direction::Playback => "NULL Playback Device",
        Direction::Capture => "NULL Capture Device",
    };
    let mut list = vec![Info { name: default.to_owned(), is_default: true }];
    if NullHeadset::now() != NullHeadset::Away {
        list.push(Info { name: NULL_HEADSET_NAME.to_owned(), is_default: false });
    }
    list
}

fn null_period(sample_rate: i32) -> usize {
    (i64::from(sample_rate) * NULL_PERIOD_MS / 1000) as usize
}

/// Runs `tick` once a `period`, on the wall: each `period` frames ticked no
/// further than `ahead` frames past what the wall has run — until `told` to
/// stop, and none while it stands still.
fn paced(told: &Told, sample_rate: i32, period: usize, ahead: i64, mut tick: impl FnMut()) {
    let started = Instant::now();
    let mut ticked = 0i64;
    while !told.stop.load(SeqCst) {
        let ran = frames_in(started.elapsed(), sample_rate);
        if ticked + period as i64 <= ran + ahead && !told.still.load(SeqCst) {
            tick();
            ticked += period as i64;
        } else {
            thread::sleep(Duration::from_millis(1));
        }
    }
}

/// THE DEVICE'S LATENCY, in frames: how long after its callback what it
/// hands is heard — or before it what it is handed was taken in — the
/// span the picture is pulled forward by. The LARGEST the stream has
/// reported, not the latest: the first callbacks find the buffer empty and
/// report too little, and a figure that moved at every callback would move
/// the picture with it; the largest is bounded by the buffer. Seeded with
/// a callback's frames until one has spoken. ↩️miniaudio's period ×
/// periods — the buffer — fixed at open.
fn report(latency: &AtomicI64, span: Duration, sample_rate: i32) {
    latency.fetch_max(frames_in(span, sample_rate), SeqCst);
}

/// The frames `span` lasts at `sample_rate`.
fn frames_in(span: Duration, sample_rate: i32) -> i64 {
    (span.as_nanos() * sample_rate as u128 / 1_000_000_000) as i64
}

/// The OS's devices of `direction`, each with what describe tells of it —
/// or none when the OS cannot say.
fn system_list(host: &cpal::Host, direction: Direction) -> Option<Vec<(Info, cpal::Device)>> {
    let (devices, default) = match direction {
        Direction::Playback => (host.output_devices().ok()?.collect::<Vec<_>>(), host.default_output_device()),
        Direction::Capture => (host.input_devices().ok()?.collect::<Vec<_>>(), host.default_input_device()),
    };
    let default = default.and_then(|device| device.id().ok());
    let listed = devices
        .into_iter()
        .map(|device| {
            let is_default = default.is_some() && device.id().ok() == default;
            let name = device.description().map_or_else(|_| String::new(), |description| description.name().to_owned());
            (Info { name, is_default }, device)
        })
        .collect();
    Some(listed)
}
