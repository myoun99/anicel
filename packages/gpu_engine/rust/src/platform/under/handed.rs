//! The screen beneath the app's window where the compositor shows a buffer as
//! it is (Android, iOS and macOS, `display::Beneath`): the app's own surface
//! handed over, with its place.
//!
//! 🚨THE SURFACE ITSELF, AND NO COPY OF IT: a step of a stroke draws what it
//! changed alone, and nothing beneath the window passes over the rest. 관제
//! 2026-12-24, of the tablets' first way there (never landed), which copied
//! each picture whole onto one of the compositor's own and laid its floor
//! under it: 🔬3.3 to 3.4 ms of a Galaxy Tab's GPU a step, 3264 × 2176, and
//! four pictures as large besides the app's three. The floor is in the
//! picture (`StackedFloor`), and which surface may be drawn on again is the
//! app's to say of all alike (`ScreenTurns`) — the compositor one more who
//! reads them (reads.rs).
//!
//! ⛔Not a swap chain on that place: its present says neither when a picture
//! stands nor where, and a look ([`Under::look`]) has only the compositor's
//! word here — no app reads its own window off the screen.

use std::ptr::NonNull;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};
use std::time::{Duration, Instant};

use super::super::Surface;
use super::Came;
use super::reads::Reads;
use crate::device::Engine;
use crate::fail;

/// What the compositor reads still of a surface it was handed.
#[derive(Clone, Default)]
pub(crate) struct ReadBeneath(Arc<Reads<display::Fence>>);

impl ReadBeneath {
    pub(super) fn unread(&self) -> u64 {
        self.0.unread(display::windows(), display::Fence::passed)
    }
}

/// A screen of the app's own frames has the one shown, the one Flutter reads
/// still and the one drawn on (`ScreenTurns`). Beneath the window there are
/// four: a pen says where it is twice in a frame of a 120 Hz screen's, and so
/// besides the one that is seen two go up before the compositor's next.
pub(super) const SURFACES_MORE: u32 = 1;

/// None is laid over the picture here: a brush's outline is Flutter's.
pub enum Over {}

impl Over {
    pub(super) fn lays(&self, _: &Engine, _: &[u8], _: (u32, u32)) -> Option<()> {
        match *self {}
    }

    pub(super) fn stands(&self, _: Option<(i32, i32)>) -> bool {
        match *self {}
    }
}

/// How many pictures the compositor had in a frame of its own, and who is to
/// be told once it had as many ([`Under::look`]).
#[derive(Default)]
struct Seen {
    composed: u64,
    looks: Option<(u64, Came)>,
}

impl Seen {
    /// Whoever waits for the picture `number`, or one before it, is told
    /// that it is not to be known.
    fn missed(&mut self, number: u64) -> Option<(u64, Came)> {
        self.looks.take_if(|(asked, _)| *asked <= number)
    }

    /// Who is told now, its number come.
    fn due(&mut self) -> Option<Came> {
        let due = |(number, _): &(u64, Came)| *number <= self.composed;
        self.looks.take_if(|look| due(look)).map(|(_, came)| came)
    }
}

/// A picture the GPU is through with, to be handed to the compositor.
struct Put {
    buffer: display::Buffer,
    at: (i32, i32),
    number: u64,
    reads: ReadBeneath,
    /// Whose place it takes.
    stood: Option<(ReadBeneath, u64)>,
}

/// MEASURING ALONE: one picture a beat. The next is handed over once the
/// compositor has taken the one before, and of those the GPU is through with
/// meanwhile the newest alone.
#[derive(Default)]
struct Beat {
    /// Since when the one handed over last waits to be taken.
    handed: Option<Instant>,
    next: Option<Put>,
}

/// Past this the compositor's word is not waited for: a window that went
/// tells nothing.
const UNTOLD: Duration = Duration::from_millis(30);

/// Who hands the pictures of an [`Under`] over.
struct Hands {
    beneath: display::Beneath,
    seen: Mutex<Seen>,
    beat: Mutex<Beat>,
}

impl Hands {
    fn beat(&self) -> MutexGuard<'_, Beat> {
        self.beat.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// The GPU is through with `put`.
    fn drawn(self: &Arc<Self>, mut put: Put) {
        {
            let mut beat = self.beat();
            if beat.handed.is_some_and(|since| since.elapsed() < UNTOLD) {
                if let Some(never) = beat.next.take() {
                    never.reads.0.lets_go(never.number, None);
                    put.stood = never.stood;
                }
                beat.next = Some(put);
                return;
            }
            if let Some(never) = beat.next.take() {
                never.reads.0.lets_go(never.number, None);
                put.stood = never.stood;
            }
            beat.handed = Some(Instant::now());
        }
        self.hands(put);
    }

    /// The compositor took the one handed over last.
    fn taken(self: &Arc<Self>) {
        let next = {
            let mut beat = self.beat();
            let next = beat.next.take();
            beat.handed = next.as_ref().map(|_| Instant::now());
            next
        };
        if let Some(put) = next {
            self.hands(put);
        }
    }

    fn hands(self: &Arc<Self>, put: Put) {
        let Put { buffer, at, number, reads: _, stood } = put;
        let (before, told, takes) = (stood.clone(), self.clone(), self.clone());
        let composed = move |fence| {
            if let Some((reads, put)) = stood {
                reads.0.lets_go(put, fence);
            }
            let due = {
                let mut seen = told.seen.lock().unwrap_or_else(PoisonError::into_inner);
                seen.composed = seen.composed.max(number);
                seen.due()
            };
            if let Some(came) = due {
                came.to(true);
            }
        };
        if !self.beneath.puts_up(buffer, at, move || takes.taken(), composed) {
            // No window to be up in: nothing says the one before is let
            // go of, and nothing holds it.
            if let Some((reads, put)) = before {
                reads.0.lets_go(put, None);
            }
            self.beat().handed = None;
            let _untold = self.seen.lock().unwrap_or_else(PoisonError::into_inner).missed(number);
        }
    }
}

/// A screen beneath the app's window ([`super::gpu_engine_under_new`]). ⚠️What
/// is up on it goes with the place it stands in: the compositor says nothing
/// of it then, and reads it a frame more at the most.
pub struct Under {
    hands: Arc<Hands>,
    /// The app's window as it last drew here ([`display::windows`]).
    windows: u64,
    /// How many were put up, and the one put up last.
    puts: u64,
    up: Option<(ReadBeneath, u64)>,
}

impl Under {
    pub(super) fn new(_engine: &Engine, beneath: display::Beneath) -> Option<Self> {
        Some(Self {
            hands: Arc::new(Hands { beneath, seen: Mutex::default(), beat: Mutex::default() }),
            windows: display::windows(),
            puts: 0,
            up: None,
        })
    }

    /// `surface` up, its corner at `at` of the window's pixels: handed over
    /// once the GPU is through with what was drawn on it, waited for by none.
    ///
    /// ⚠️Before whoever asks for a done behind this is told of it
    /// ([`Engine::done_then`]), and so before the app lays a hole over it.
    pub(super) fn show(&mut self, engine: &Engine, surface: &Surface, at: (i32, i32)) -> Option<()> {
        let Some(buffer) = NonNull::new(surface.shared.raw()) else {
            return fail("a surface with no buffer to hand over".to_owned());
        };
        // SAFETY: the surface's own, live through this.
        let buffer = unsafe { display::Buffer::of(buffer) };
        let windows = display::windows();
        if windows != self.windows {
            self.windows = windows;
            if let Some((up, put)) = &self.up {
                up.0.is_up(*put, windows);
            }
        }
        self.puts += 1;
        let (put, reads) = (self.puts, surface.beneath.clone());
        reads.0.is_up(put, windows);
        let stood = self.up.replace((reads.clone(), put));
        let hands = self.hands.clone();
        engine.once_through(move || hands.drawn(Put { buffer, at, number: put, reads, stood }));
        Some(())
    }

    /// As [`Self::show`]: nothing here reads a mark ([`Self::look`]).
    pub(super) fn show_marked(&mut self, engine: &Engine, surface: &Surface, at: (i32, i32)) -> Option<()> {
        self.show(engine, surface, at)
    }

    /// Nothing is read for a mark nothing reads.
    pub(super) fn reads(&mut self, _: &Engine, _: &Surface, _: (u32, u32), came: Came) -> Option<()> {
        came.to(true);
        Some(())
    }

    /// Tells `came` once the compositor had the picture put up last in a
    /// frame. ⚠️That is its word, and no reading of the window: no app is
    /// given what the display shows here.
    pub(super) fn look(&mut self, came: Came) {
        let due = {
            let mut seen = self.hands.seen.lock().unwrap_or_else(PoisonError::into_inner);
            // One asked before is told now that it is not to be known.
            let _before = seen.looks.replace((self.puts, came));
            seen.due()
        };
        if let Some(came) = due {
            came.to(true);
        }
    }
}

impl Under {
    pub(super) fn over(&self, _: &Engine) -> Option<Over> {
        fail("this platform lays nothing over the picture beneath the window".to_owned())
    }
}

impl Drop for Under {
    fn drop(&mut self) {
        if let Some((reads, put)) = self.up.take() {
            reads.0.lets_go(put, None);
        }
    }
}
