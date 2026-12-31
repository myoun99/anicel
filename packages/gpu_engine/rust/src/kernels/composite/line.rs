//! A LINE OVER A SHOW: a strip as wide as a line under the hand is on the
//! screen, light, with dark dashes along it — the ants of a selection as it
//! is drawn —, laid over all a show lays on a target (drawn.rs), in the
//! same pass.
//!
//! 🗣️유저 2026-12-31 (card an-outline-drawn-by-hand-keeps-up-with-the-
//! cursor): 「지금 사실상 브러시보다 선택도구의 개미행렬선택이 더 느리거든?
//! 긋는동안? 벡터니까 이게 더 빨라야하고 이건 거의 커서랑 동일한곳에
//! 있을수준으로 빨라야할거같은데」. ↩️The app drew it in a frame of its own
//! over the picture seen beneath its window (platform/under.rs), which the
//! compositor shows from its next frame on: 🔬on the Surface the line stood
//! 11–12 ms behind the pen and a brush's 9 (2027-01-01).
//!
//! The strip is the caller's, as it is laid for the app's own drawing of it
//! (`lib/src/ui/canvas/strip_turns.dart`): two corners at each turn of the
//! line, one either side, and how far along the line they stand. The
//! shader makes its edge and the dashes' ends soft by what they cover of a
//! pixel (drawn.wgsl `line_dashes`).

use crate::fail;

/// A turn of the line: the corner one side of it and the other, (x, y) of
/// the target's pixels each, and how far along the line it is.
pub(crate) type Turn = [f32; 5];

/// How a line looks, in the target's pixels: half its width; its dashes,
/// `on` of each `period`, the first `from` before the line's start; and its
/// two colours, straight `A<<24 | B<<16 | G<<8 | R`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Dashes {
    pub(crate) half: f32,
    pub(crate) period: f32,
    pub(crate) on: f32,
    pub(crate) from: f32,
    pub(crate) light: u32,
    pub(crate) dark: u32,
}

/// Lines of one look, their turns one line's after another's and how many
/// each has.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Lines {
    dashes: Dashes,
    turns: Vec<Turn>,
    each: Vec<u32>,
}

/// The words before the turns (drawn.wgsl's `LINE_TURNS`): the target's
/// size and the look.
const HEAD: usize = 8;

impl Lines {
    /// None, saying so, where `each` counts other than the turns there are,
    /// or the look is one no dash can be laid by.
    pub(crate) fn new(dashes: Dashes, turns: Vec<Turn>, each: Vec<u32>) -> Option<Self> {
        let counted: u64 = each.iter().copied().map(u64::from).sum();
        if counted != turns.len() as u64 {
            return fail(format!("the lines have {} turns, not {counted}", turns.len()));
        }
        let Dashes { half, period, on, from, .. } = dashes;
        if !(half > 0.0 && period > 0.0 && (0.0..=period).contains(&on) && from.is_finite() && half.is_finite()) {
            return fail(format!("{dashes:?} dash no line"));
        }
        Some(Self { dashes, turns, each })
    }

    /// The words the shader reads, on a target of `width` × `height`.
    pub(crate) fn words(&self, width: u32, height: u32) -> Vec<u32> {
        let Dashes { half, period, on, from, light, dark } = self.dashes;
        let mut words = Vec::with_capacity(HEAD + self.turns.len() * 5);
        words.extend([width as f32, height as f32, half, period, on, from].map(f32::to_bits));
        words.extend([light, dark]);
        words.extend(self.turns.iter().flatten().map(|value| value.to_bits()));
        words
    }

    /// The corners of each line's strip — two a turn —, one after another:
    /// none of a line of one turn, which goes nowhere.
    pub(crate) fn strips(&self) -> impl Iterator<Item = std::ops::Range<u32>> + '_ {
        let mut begins = 0;
        self.each.iter().filter_map(move |&turns| {
            let strip = 2 * begins..2 * (begins + turns);
            begins += turns;
            (turns > 1).then_some(strip)
        })
    }
}

/// The part of a target a show draws: boxes, [left, top, right, bottom) of
/// its pixels each, NONE OVER ANOTHER — a step is laid on every one of them
/// before the next is —, and the line it lays over all of it there, if any.
#[derive(Clone, Debug)]
pub(crate) struct Part {
    pub(crate) rects: Vec<[u32; 4]>,
    pub(crate) over: Option<Lines>,
}

impl From<[u32; 4]> for Part {
    /// One box, and no line.
    fn from(rect: [u32; 4]) -> Self {
        Self { rects: vec![rect], over: None }
    }
}
