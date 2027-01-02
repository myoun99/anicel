//! The buffers a walk makes for itself, kept past it for the next walk: what
//! a chained row's tiles, or a buffer's steps, are composited into before
//! the plan is laid ([`Composite::made`](super::Composite)) — as the
//! composite's work buffer is kept from one run to the next
//! ([`Work`](super::Work)), where there are many of them.
//!
//! 🚨WHY (card a-transform-drag-over-folder-rows-draws-a-frame-in-a-third-
//! of-a-second, 2026-11-20): a row with something in hand over it is a
//! buffer of its own in the plan (`_TreePlan._picture`: its tiles, what is
//! held, closed as a row), run first on every compose, and each run made
//! its buffer anew and let it go as the compose ended. 🔬A transform box
//! over 29 rows of S5_BA cut 352 made 29 of 12 to 13 MiB a compose — 350
//! to 510 MiB — and the longest composes of the drag stood 94 to 207 ms
//! in the device's allocator for them (서피스11 캔버스 베이스, the
//! Surface). What is in hand moves with each step, so the buffers are run
//! again each time; made again they need not be.
//!
//! 🚨A BUFFER COMES BACK AS ITS LAST HOLDER LETS GO OF IT ([`Lent`]) — the
//! walk that made it, once the plan it was laid on is submitted, and a
//! hold that keeps it past the walk ([`HeldChains`](super::held::HeldChains))
//! once it lets go. No one says when: who holds a [`Lent`] holds the
//! buffer, and it is no one's to take while any does. ⚠️A bare
//! `wgpu::Buffer` cloned out of one ([`Lent::buffer`]) is lent for the
//! walk it is bound in and no longer: what outlives the walk keeps the
//! [`Lent`].
//!
//! 🚨A KEPT ONE THAT HOLDS THE TILES ASKED SERVES, THE SMALLEST THAT DOES —
//! as the work buffer does (`Work`): a walk puts and reads the tiles it
//! asked for and none past them, and the kernels a chain runs take tiles
//! of no fewer bytes than their rectangle (`effects::blur`). 🔬Of just
//! the size asked alone, the box over 29 rows made 23 of its 24 buffers
//! anew at the one step of sixty where its float crossed a line of tiles
//! — each row's buffer a column of tiles wider, and narrower again as it
//! crosses back (the main PC, 2026-11-20). So a hold may weigh more than
//! its tiles (`Made::bytes`): what it holds is the buffer.
//!
//! ⛔ONE PAST WHAT A BINDING TAKES ([`room`]) SERVES AN ASK OF JUST ITS
//! SIZE ALONE: a walk's own buffer is bound whole — a page of the plan
//! it is laid on (`Pages::entries`), the tiles a chain's kernel reads
//! (`effects::blur`, which refuses tiles past a binding) — so handed to
//! a walk that asked for less, it would be refused where the buffer
//! that walk made itself would not, and one refused compose would leave
//! its refusal to the next (브러시/렌더링 2026-11-20, found reading,
//! before the spares landed; no device has made one).
//!
//! 🚨WHAT A CHAIN'S OPS PUT ARE SPARES TOO, AND WHAT A BLUR KEEPS BETWEEN
//! ITS PASSES (`kernels/chain`, `effects::blur`; card a-blur-run-makes-
//! its-planes-anew-every-time, 2026-11-20) — a colour step's tiles, a
//! row kept for a plug-in and what it made, a map drawn from rows
//! ([`Composite::copied_spare`](super::Composite)), a blur's tiles and
//! its planes: each run made them anew, and let the planes go as it
//! ended. 🔬A Gaussian on one row of S5_BA cut 352, its blurriness
//! scrubbed 1 to 60 pixels: three buffers a step, 79 to 90 MiB — 5.0
//! GiB over the sixty —, and taken again, three in the sixty (the main
//! PC, counted in the engine); on the Surface the process stood near
//! 11 GB while such a scrub lasted (서피스11 캔버스 베이스). What a
//! blur puts is its holder's — the walk it is laid in, a hold that
//! keeps it — and comes back as that lets go, where the driver's
//! letting go of one stood 48 to 62 ms on the engine's thread (the
//! Surface, the same day).
//!
//! 🚨A NEW ONE IS MADE A STEP UP ([`stepped`]): a blur's planes hold the
//! rows its passes read, more with each pixel of reach, so a value
//! scrubbed up asks a larger plane every step — 88 KiB to 3.6 MiB more
//! (🔬the same run) — and no kept one would hold it. 🔢The step is
//! 브러시/렌더링's (2026-11-20; no rule of the user's): an eighth of
//! the power of two under the size, so an eighth more at most.
//!
//! 🚨NOTHING OF WHAT AN EARLIER WALK LEFT IN ONE IS READ: a walk puts every
//! output tile whole — a word for each texel, nothing where it lies
//! outside (to_tiles.wgsl) — and copies each to its place in the output
//! (`Composite::walk_laid`), so a spare is written over whole before
//! anything reads it. A blur puts the pixels of its picture alone, so
//! the tiles it puts are zeroed first, in the encoder its passes are in
//! (`encode_cleared`) — what wgpu did for a buffer made new, at its
//! first use; its planes are read only where the pass before put them,
//! as one band's go to the next band uncleaned (`blur::bands`).
//!
//! 🚨THEY ARE KEPT WHILE A HAND IS AT WORK, AND NONE AT REST
//! ([`Spares::rest`]). 🗣️유저 2026-11-20 23:20 (a-transform-drag-over-
//! folder-rows-draws-a-frame-in-a-third-of-a-second-Q1 = b 「손을 떼면
//! 바로 놓는다」): 「들고있는게 너무 비효율적인거같은데. 첫프레임이멈추는걸
//! 고치려면 이게아니라 근본적으로 안무겁게 작동하게 하는게 맞지않을까?」
//! — and the words of the option chosen: 「끌기가 끝나 손이 쉬면 임시
//! 버퍼를 전부 놓습니다. 끄는 동안에는 … 다시 씁니다.」 So from one
//! compose to the next they are taken again, and once no compose has
//! been handed to the engine for a rest (`GpuEngine.restsAfter`, the
//! app's `EngineTileLedger.rest`) every one kept is let go
//! (`gpu_engine_pictures_rest`) — and from then till a compose takes one
//! again, one that comes home is kept for no one: what a hold kept, let
//! go of as a cache is trimmed, or a read freed. ⛔Not a list of the
//! doors a spare comes home by, each to arm a rest of its own: that a
//! rest keeps none is said in one place ([`Spares::given`]), by the one
//! flag a take ends.
//!
//! ↩️Kept through the hand's rest for some hours of 2026-11-20 (master
//! 9e0bcfe3f), one compose's worth, for the first compose of the next
//! gesture not to make them again — 🔬of S5_BA cut 352, the main PC: 171
//! MiB once the cut's own chains had run (22 with none kept), 222 after
//! a blur scrubbed on a row, 496 after a box over 29 rows. The user's
//! word is above: what a gesture's first compose costs is to be made
//! light where it is heavy, not bought with memory held at rest. ⚠️So
//! each gesture's first compose makes its buffers again — 🔬1 to 14 ms
//! on the main PC; on the Surface the composes that made 29 of them
//! stood 94 to 207 ms (the head of this file).
//!
//! 🚨WITHIN A HAND'S WORK, NO MORE THAN ONE COMPOSE'S WORTH: as a compose
//! that took a spare ends — a kept picture's making, the walk of what
//! moves in it and of the rest (`Kept::run`), or a walk in none —, the
//! spares it did not take are let go: sizes move with a view and a
//! chain's reach, and one of a size no longer asked for would be kept
//! for nothing. ⛔A compose that takes none lets go of none: each kept
//! frame picture is a screen of its own (`EngineFramePicture`), and a
//! band's frame or a shot composed between two steps of a drag is no
//! sign the next step will not take them. What lies here is counted
//! among the bytes the engine keeps for no picture
//! (`gpu_engine_pictures_idle_bytes`) and given back with them at once
//! where memory is asked for (`gpu_engine_pictures_give_back` — a memory
//! warning, a closed project collected, an allowance moved).
//!
//! 🚨WHAT IS LET GO OF WITH NO ONE WAITING FOR IT IS DROPPED ON THE
//! ENGINE'S THREAD FOR PAGES ([`Spares::dropping_on`]): the
//! driver's letting go of one buffer stood 48 to 62 ms on the Surface
//! (above), and stands in no body's way there.
//!
//! 🚨THE BUFFERS A SHOW IS DRAWN THROUGH ARE SPARES TOO (`Drawn::draw_on`,
//! card the-release-engine-carries-the-read-signal, 2026-12-16): a show
//! that opens a buffer — a group thinned or cut as one, the playback's
//! unit and its picture cut to the camera's frame (the app's
//! `canvas_track_stack_view.dart`) — drew it on a texture as large as its
//! target, made anew each show and let go of as the show ended. 🔬One
//! stroke exposed 24 frames, the camera's scale 100% → 103%, played: the
//! Surface's canvas went up 15.6 times a second, each frame's done standing
//! 31 ms behind the engine's bodies and 24 ms in the driver (검증/서피스,
//! U lines of master 098bb82ea); on the main PC each show stood 5.2 ms on
//! the engine's thread, 4.0 of it making its buffers, and the flush after
//! it 3.3 — kept between shows, 1.3 and 1.2 (an app test's probe of each
//! body, a pool of the probe's own). So a show takes them as a compose
//! takes its buffers, by the laws above — one compose's worth while a hand
//! is at work, none at rest, given back where memory is asked for, dropped
//! on the thread for pages —, a show being the compose of its draw
//! buffers: what one show did not take of them is let go of as it ends
//! (sizes move with a view). Kept apart from a walk's buffers
//! ([`Spares`]'s `K`): a show that takes its buffers between two composes
//! of a drag lets go of none of theirs. A take serves its own size alone:
//! the draw is scissored to its rect but laid on the target's texels.
//!
//! 🚨THE FRAMES AN EXPORT MAKES, WHAT IT MAKES OF THEM AND WHAT THEY ARE
//! READ BACK THROUGH ARE SPARES TOO ([`Engine`]'s `exported` and
//! `read_back`; card an-exports-frames-take-the-gpus-memory-anew-each,
//! 2026-12-29): each frame of a run made four buffers of a frame's bytes
//! anew and let them go. Where they lay in the room the device's blocks
//! had left it cost nothing to see; where they did not, each frame made a
//! block — up to 256 MiB (`device.rs` `BLOCKS`) — and gave it back, the
//! allocator keeping no block that is empty. 🔬144 frames of 2340×1654 as
//! PNGs, the Surface, profile: 2.9 s, and 4.6 after a save, by where the
//! blocks stood — in a slow run the engine's thread stood 28.5% of it
//! waiting for a heap to be there and 23.8% giving one back, the UI's
//! behind it.
//!
//! A run is no compose — a frame is read, pressed and let go of while the
//! next is made —, so none ends for its spares to be let go by: where none
//! kept serves, every one kept is let go of ([`Spares::taken_in_a_run`]) —
//! the run's frames are of another size now, a cel cut to its own box,
//! and one too small for this frame would be kept for no one. At rest none
//! is kept, as of every other (`GpuEngine.restsAfter`, which an export's
//! frames put off as a compose does).

use std::panic::Location;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use super::TILE_BYTES;
use crate::device::{Engine, NoWaitHeld, storage_texture};
use crate::kernels::shared::room;
use crate::platform;

/// What spares keep: a buffer a walk makes for itself, or a texture a show
/// is drawn through (the head of this file).
pub(crate) trait Spared: Clone + Send + 'static {
    /// The bytes it holds.
    fn bytes(&self) -> u64;
}

impl Spared for wgpu::Buffer {
    fn bytes(&self) -> u64 {
        self.size()
    }
}


impl Spared for wgpu::Texture {
    fn bytes(&self) -> u64 {
        let texel = self.format().block_copy_size(None).unwrap_or(4);
        u64::from(self.width()) * u64::from(self.height()) * u64::from(texel)
    }
}

/// The engine's spares of a kind ([`Engine`]'s `spares`, a walk's buffers;
/// its `drawn_spares`, a show's; its `shots`, `exported` and `read_back`, an
/// export's): a clone is the same ones.
pub(crate) struct Spares<K = wgpu::Buffer>(Arc<Mutex<Idle<K>>>);

impl<K> Clone for Spares<K> {
    fn clone(&self) -> Self {
        Self(Arc::clone(&self.0))
    }
}

impl<K> Default for Spares<K> {
    fn default() -> Self {
        Self(Arc::new(Mutex::new(Idle {
            kept: Vec::new(),
            composing: 0,
            took: false,
            resting: false,
            drops_on: None,
            #[cfg(test)]
            made: 0,
        })))
    }
}

struct Idle<K> {
    /// Each with whether it came back within the compose under way:
    /// that compose's then, which lets go of the others as it ends.
    kept: Vec<(bool, K)>,
    /// The composes under way: one within another is one — a walk within
    /// a picture's making (`Kept::run`), a walk within a walk.
    composing: u32,
    /// Whether the compose under way took one.
    took: bool,
    /// Whether the hand rests ([`Spares::rest`]), till one is taken
    /// again: what comes home meanwhile is kept for no one.
    resting: bool,
    /// Where what is let go of with no one waiting for it is dropped
    /// ([`Spares::dropping_on`]) — where it is let go, with none.
    drops_on: Option<Unwaited>,
    /// The ones made, for the tests of what is made again.
    #[cfg(test)]
    made: u64,
}

/// The spares' books, held — through no wait ([`NoWaitHeld`]).
///
/// 🚨A LOCK OF THE ENGINE'S (card a-plugin-render-makes-its-buffers-anew-
/// each-time, 2026-12-18): a spare comes home wherever its last holder
/// lets go of it, the engine's thread among them, and asks for these
/// books there. 🔬On a lane whose plug-in runs took their planes from
/// here and brought them home in the job their last batch was told in, a
/// test that wrote over the spares kept, holding the books through its
/// write's wait for that thread, stood that thread off — the crate's tests
/// hung on the Surface and failed by the dozen on the main PC's landing
/// gate, only where they ran beside each other. Held through no wait, the
/// books fail at once where a test runs.
struct HeldIdle<'a, K> {
    idle: MutexGuard<'a, Idle<K>>,
    _held: NoWaitHeld,
}

impl<K> std::ops::Deref for HeldIdle<'_, K> {
    type Target = Idle<K>;

    fn deref(&self) -> &Idle<K> {
        &self.idle
    }
}

impl<K> std::ops::DerefMut for HeldIdle<'_, K> {
    fn deref_mut(&mut self) -> &mut Idle<K> {
        &mut self.idle
    }
}

/// What runs a job handed to it on a thread, its caller waiting for none
/// of it ([`Spares::dropping_on`]).
type Unwaited = Arc<dyn Fn(Box<dyn FnOnce() + Send>) + Send + Sync>;

/// One kept, and the spares it goes back to once no one holds it — none
/// for one that is no spare (`Lent::alone`, a test's).
struct Spare<K: Spared> {
    kept: K,
    home: Option<Spares<K>>,
}

impl<K: Spared> Drop for Spare<K> {
    fn drop(&mut self) {
        if let Some(home) = self.home.take() {
            home.given(self.kept.clone());
        }
    }
}

/// One held: it stays its holders' for as long as one of them lives, a
/// clone being one more holder, and goes back to the spares it came from
/// as the last lets go.
pub(crate) struct Lent<K: Spared = wgpu::Buffer>(Arc<Spare<K>>);

impl<K: Spared> Clone for Lent<K> {
    fn clone(&self) -> Self {
        Self(Arc::clone(&self.0))
    }
}

impl Lent {
    /// `buffer` held as a [`Lent`] is, and no spare: let go of where its
    /// last holder is — a plan's laid blur map, which a lens run apart
    /// reads after the plan (kernels/chain, `MapTiles`), and the tiles a
    /// test hands a chain, made by hand.
    pub(crate) fn alone(buffer: wgpu::Buffer) -> Self {
        Self(Arc::new(Spare { kept: buffer, home: None }))
    }

    /// The buffer, for the walk it is bound in (the head of this file).
    pub(crate) fn buffer(&self) -> &wgpu::Buffer {
        &self.0.kept
    }
}



impl Lent<wgpu::Texture> {
    /// The texture, for the show it is drawn in (the head of this file).
    pub(crate) fn texture(&self) -> &wgpu::Texture {
        &self.0.kept
    }
}

/// A buffer for `tiles` output tiles of a composite, new: nothing in it
/// (wgpu zeroes a new buffer).
pub(crate) fn out_of(engine: &Engine, tiles: usize) -> wgpu::Buffer {
    made_new(engine, "composite out", out_bytes(tiles))
}

/// A buffer of `bytes` a pass puts, another reads and a copy takes, new.
fn made_new(engine: &Engine, label: &str, bytes: u64) -> wgpu::Buffer {
    engine.device().create_buffer(&described(label, bytes))
}

/// What a buffer of `bytes` a pass puts, another reads and a copy takes is.
fn described(label: &str, bytes: u64) -> wgpu::BufferDescriptor<'_> {
    wgpu::BufferDescriptor {
        label: Some(label),
        size: bytes,
        usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_DST | wgpu::BufferUsages::COPY_SRC,
        mapped_at_creation: false,
    }
}

/// From how many bytes on a spare is made apart from wgpu's allocator
/// ([`platform::buffer_apart`]), as a pool's page and a stroke's are.
///
/// 🚨A LARGE ONE HELD WHAT CAME AFTER IT (card a-stroke-on-a-lens-frame-just-
/// stepped-to-waits-for-its-picture, 검증/서피스 2027-01-03): a lens's sums of
/// a new project's canvas are some 125 MB, and the allocator makes a block of
/// the device's memory for them, its one lock held meanwhile — and again as
/// it gives it back.
/// Frames stepped through 0.15 s apart were shown 73 ms after the key, every
/// other one, for 25: behind a lens begun for a frame already left. 🔬A small
/// buffer asked for meanwhile (the Surface, release, quiet): 3.6 · 3.8 · 7.8 ·
/// 27.6 ms behind one of 16 · 32 · 64 · 128 MB in the allocator, 0.1 behind
/// one apart, which takes as long itself (2.3 · 4.1 · 8.1 · 16.0).
/// ⛔Not every spare: a block that stands takes a small one at no cost, where
/// one apart is the driver's to make.
pub(super) const MADE_APART: u64 = 16 << 20;

/// The bytes a spare asked `bytes` is made of: `bytes` up to the next
/// eighth of the power of two under them (the head of this file) — just
/// `bytes` where a binding of `room` bytes takes no more.
fn stepped(bytes: u64, room: u64) -> u64 {
    let step = (bytes.next_power_of_two() / 16).max(4);
    let up = bytes.div_ceil(step) * step;
    if up <= room { up } else { bytes }
}

/// Whether a kept one of `kept` bytes serves an ask of `bytes`, a binding
/// taking `room`: just the size asked, or more that a binding takes whole.
fn serves(kept: u64, bytes: u64, room: u64) -> bool {
    kept == bytes || (kept > bytes && kept <= room)
}

/// The bytes `tiles` output tiles take — one tile's where there is none.
fn out_bytes(tiles: usize) -> u64 {
    (tiles.max(1) as u64) * TILE_BYTES
}

impl<K: Spared> Spares<K> {
    /// Spares whose kept ones, let go of with no one waiting for it, are
    /// dropped in a job handed to `thread` — an engine's, its thread for
    /// pages (`Engine::pages_posted`; the head of this file).
    pub(crate) fn dropping_on(thread: impl Fn(Box<dyn FnOnce() + Send>) + Send + Sync + 'static) -> Self {
        let spares = Self::default();
        spares.idle().drops_on = Some(Arc::new(thread));
        spares
    }

    /// The smallest kept that `serves`, else one `made` — its holder's
    /// till let go of ([`Lent`]). What it holds is whatever its last
    /// holder left there (the head of this file).
    pub(super) fn taken(&self, serves: impl Fn(&K) -> bool, made: impl FnOnce() -> K) -> Lent<K> {
        Lent(Arc::new(Spare { kept: self.taken_out(serves, made), home: Some(self.clone()) }))
    }

    /// [`Spares::taken`], its holder's own from here on: to give back
    /// ([`Spares::given`]), or to let go of as any other.
    fn taken_out(&self, serves: impl Fn(&K) -> bool, made: impl FnOnce() -> K) -> K {
        let kept = {
            let mut idle = self.idle();
            // A take in no compose is no compose's: the next to end, having
            // taken none itself, lets go of none for it.
            idle.took |= idle.composing > 0;
            // A hand is at work again ([`Spares::rest`]).
            idle.resting = false;
            let holds = |(_, (_, kept)): &(usize, &(bool, K))| serves(kept);
            let smallest = idle.kept.iter().enumerate().filter(holds).min_by_key(|(_, (_, kept))| kept.bytes());
            let at = smallest.map(|(at, _)| at);
            at.map(|at| idle.kept.swap_remove(at).1)
        };
        kept.unwrap_or_else(|| {
            #[cfg(test)]
            {
                self.idle().made += 1;
            }
            made()
        })
    }

    /// Lets go of every one kept where none of them `serves`: what a frame
    /// of a run asks before it takes one, no compose ending between two of
    /// its frames (the head of this file).
    fn kept_for_a_run(&self, serves: impl Fn(&K) -> bool) {
        let others = {
            let mut idle = self.idle();
            let served = idle.kept.iter().any(|(_, kept)| serves(kept));
            if served { Vec::new() } else { std::mem::take(&mut idle.kept) }
        };
        self.lets_go_of(others.into_iter().map(|(_, kept)| kept).collect());
    }

    /// `kept` is no one's again: kept for the next take while a hand is
    /// at work, and for no one where it rests ([`Spares::rest`]).
    pub(crate) fn given(&self, kept: K) {
        {
            let mut idle = self.idle();
            if !idle.resting {
                let within = idle.composing > 0;
                idle.kept.push((within, kept));
                return;
            }
        }
        self.lets_go_of(vec![kept]);
    }

    /// A compose is under way till what this answers is let go of — a
    /// picture's making, a walk in none, or a show of the draw buffers it
    /// takes: as the outermost ends, having taken any, the spares that did
    /// not come back within it are let go (the head of this file).
    pub(crate) fn composing(&self) -> Composing<'_, K> {
        self.idle().composing += 1;
        Composing { spares: self }
    }

    /// The hand rests: every spare kept is let go of, and one that comes
    /// home from here on is kept for no one — till one is taken again
    /// ([`Spares::taken`]), a hand at work (the head of this file).
    pub(crate) fn rest(&self) {
        let kept = {
            let mut idle = self.idle();
            idle.resting = true;
            std::mem::take(&mut idle.kept)
        };
        self.lets_go_of(kept.into_iter().map(|(_, kept)| kept).collect());
    }

    /// Lets go of `kept`, no one waiting for it — past the lock.
    fn lets_go_of(&self, kept: Vec<K>) {
        if !kept.is_empty() {
            self.unwaited(move || drop(kept));
        }
    }

    /// `work`, run where these spares drop what they let go of
    /// ([`Spares::dropping_on`]) — here, where they were made with no
    /// thread for it.
    pub(crate) fn unwaited(&self, work: impl FnOnce() + Send + 'static) {
        let on = self.idle().drops_on.clone();
        match on {
            Some(thread) => thread(Box::new(work)),
            None => work(),
        }
    }

    /// The bytes kept here, held by no one.
    pub(crate) fn bytes(&self) -> u64 {
        self.idle().kept.iter().map(|(_, kept)| kept.bytes()).sum()
    }

    /// Lets go of every spare kept — on the thread it is asked on, past
    /// the lock: its caller waits for the bytes to be gone
    /// (`gpu_engine_pictures_give_back`).
    pub(crate) fn let_go(&self) {
        let kept = std::mem::take(&mut self.idle().kept);
        drop(kept);
    }

    /// How many were made here, none kept fitting.
    #[cfg(test)]
    pub(crate) fn made(&self) -> u64 {
        self.idle().made
    }

    fn idle(&self) -> HeldIdle<'_, K> {
        let idle = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        HeldIdle { idle, _held: NoWaitHeld::now() }
    }
}

impl Spares {
    /// A buffer for `tiles` output tiles of a walk's own ([`Spares::of`]).
    #[track_caller]
    pub(crate) fn out(&self, engine: &Engine, tiles: usize) -> Lent {
        self.of(engine, out_bytes(tiles))
    }

    /// A buffer of no fewer than `bytes`, a walk's own or a kernel's of
    /// its: the smallest kept that holds them and a binding takes whole,
    /// else a new one, a step up ([`stepped`]) — its holder's till let go
    /// of ([`Lent`]). What it holds is whatever its last holder left
    /// there (the head of this file).
    ///
    /// One made is told as a part of the body that asked, where it asked
    /// (took.rs, `Whose::Part`): a buffer made can be a block of the
    /// device's memory made (card the-first-stroke-after-launch-holds-one-
    /// screen-61-ms-on-the-surface).
    #[track_caller]
    pub(crate) fn of(&self, engine: &Engine, bytes: u64) -> Lent {
        self.of_in(engine, bytes, room(engine))
    }

    /// [`Spares::of`], a binding taking `room` bytes.
    #[track_caller]
    pub(super) fn of_in(&self, engine: &Engine, bytes: u64, room: u64) -> Lent {
        let asked = Location::caller();
        self.taken(|kept| serves(kept.size(), bytes, room), || Self::new_one(engine, bytes, room, asked))
    }

    /// [`Spares::of`] for a frame an export makes, or a plane it makes of
    /// one ([`Spares::kept_for_a_run`]).
    #[track_caller]
    pub(crate) fn of_a_frame(&self, engine: &Engine, bytes: u64) -> Lent {
        let (asked, room) = (Location::caller(), room(engine));
        let serves = |kept: &wgpu::Buffer| serves(kept.size(), bytes, room);
        self.kept_for_a_run(serves);
        self.taken(serves, || Self::new_one(engine, bytes, room, asked))
    }

    /// A buffer `bytes` of a frame are copied to and the CPU maps
    /// ([`Engine::readback`]), of the spares an export's frames are read
    /// back through ([`Spares::kept_for_a_run`]).
    ///
    /// 🚨NOT A [`Lent`], WHICH COMES HOME AS ITS LAST HOLDER LETS GO: one is
    /// mapped then, or its map was refused and may still be on its way, and
    /// a copy into it is refused by the device. Whoever maps it gives it
    /// back once it has unmapped it ([`Spares::given`]), and lets go of it
    /// where it was not mapped.
    pub(crate) fn to_read(&self, engine: &Engine, bytes: u64) -> wgpu::Buffer {
        let serves = |kept: &wgpu::Buffer| kept.size() >= bytes;
        self.kept_for_a_run(serves);
        let most = engine.device().limits().max_buffer_size;
        self.taken_out(serves, || engine.readback(stepped(bytes, most)))
    }

    /// A new one for `bytes`, a step up ([`stepped`]) — told as a part of
    /// the body that `asked` —, apart where it is large ([`MADE_APART`]); one
    /// the driver refuses there is asked of wgpu, whose refusal is heard.
    ///
    /// ⚠️One apart holds what the driver handed over, which no one reads (the
    /// head of this file: NOTHING OF WHAT AN EARLIER WALK LEFT).
    fn new_one(engine: &Engine, bytes: u64, room: u64, asked: &'static Location<'static>) -> wgpu::Buffer {
        let making = engine.part_begun();
        let bytes = stepped(bytes, room);
        let apart = (bytes >= MADE_APART).then(|| platform::buffer_apart(engine.device(), &described("spare", bytes)));
        let made = apart.flatten().unwrap_or_else(|| made_new(engine, "spare", bytes));
        engine.part_ended(making, asked);
        made
    }

    /// Writes over every spare kept, as holding what some run left there —
    /// taken out of the books meanwhile, a write waiting for the engine's
    /// thread ([`HeldIdle`]), and none of them anyone's to take till then.
    #[cfg(test)]
    pub(crate) fn scribble(&self, engine: &Engine) {
        let kept = std::mem::take(&mut self.idle().kept);
        for (_, kept) in &kept {
            engine.queue.write_buffer(kept, 0, &vec![0xa5; kept.size() as usize]);
        }
        self.idle().kept.extend(kept);
    }
}

impl Spares<wgpu::Texture> {
    /// A texture of `size` and `format` a shot is shown on and copied from
    /// (`platform::Surface::of_a_shot`), of the spares of a run's
    /// ([`Spares::kept_for_a_run`]): just the size asked — what is shown on
    /// it is laid by its size.
    #[track_caller]
    pub(crate) fn of_a_shot(
        &self,
        engine: &Engine,
        size: (u32, u32),
        format: wgpu::TextureFormat,
    ) -> Lent<wgpu::Texture> {
        let asked = Location::caller();
        let serves =
            |kept: &wgpu::Texture| (kept.width(), kept.height()) == size && kept.format() == format;
        self.kept_for_a_run(serves);
        self.taken(serves, || {
            let making = engine.part_begun();
            let made = storage_texture(&engine.device(), size.0, size.1, format);
            engine.part_ended(making, asked);
            made
        })
    }

    /// Paints over every texture kept, as holding what some show left
    /// there — a pass's clear: a show's buffer is drawn on, never copied
    /// to. Taken out of the books meanwhile, as a buffer's are.
    #[cfg(test)]
    pub(crate) fn scribble(&self, engine: &Engine) {
        let kept = std::mem::take(&mut self.idle().kept);
        let mut encoder = engine.device().create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        for (_, kept) in &kept {
            let view = kept.create_view(&wgpu::TextureViewDescriptor::default());
            let scrawl = wgpu::Color { r: 0.65, g: 0.2, b: 0.9, a: 0.65 };
            encoder.begin_render_pass(&wgpu::RenderPassDescriptor {
                label: Some("scribbled over"),
                color_attachments: &[Some(wgpu::RenderPassColorAttachment {
                    view: &view,
                    depth_slice: None,
                    resolve_target: None,
                    ops: wgpu::Operations { load: wgpu::LoadOp::Clear(scrawl), store: wgpu::StoreOp::Store },
                })],
                ..Default::default()
            });
        }
        engine.queue.submit([encoder.finish()]);
        self.idle().kept.extend(kept);
    }
}

/// A compose under way ([`Spares::composing`]).
pub(crate) struct Composing<'a, K: Spared = wgpu::Buffer> {
    spares: &'a Spares<K>,
}

impl<K: Spared> Drop for Composing<'_, K> {
    fn drop(&mut self) {
        let aged: Vec<K> = {
            let mut idle = self.spares.idle();
            idle.composing -= 1;
            if idle.composing > 0 {
                return;
            }
            let took = std::mem::take(&mut idle.took);
            let mut aged = Vec::new();
            for (within, kept) in std::mem::take(&mut idle.kept) {
                if within || !took {
                    idle.kept.push((false, kept));
                } else {
                    aged.push(kept);
                }
            }
            aged
        };
        self.spares.lets_go_of(aged);
    }
}
