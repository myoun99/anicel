//! A blur laid a way at a time, the rows' passes first and then the
//! columns': where each pass reads and puts, whatever it makes of what it
//! reads — the Gaussian's weights (`gaussian`), a box's sum slid along
//! (`boxed`), the most or the least of it (`extreme`).
//!
//! What a blur reads is its picture: past it nothing — the walk's decal —
//! or as its edge has it (`Edge`, edge.wgsl): its nearest pixel — Repeat Edge
//! Pixels, the walk's clamp —, its pixels mirrored, or its far side. What it
//! puts is a rectangle of its own, and nothing outside it: the picture,
//! where the walk's raster is the picture, or the picture grown by the
//! reach, where the walk's filter paints past the image it is drawn from
//! (composite_tree_plan.dart's `_chainOf` says which).
//!
//! The planes between the passes hold held.wgsl's premultiplied 16-bit
//! pixels, or what a kernel of its own keeps there: each pass is told
//! whether it reads what was handed in, and puts what is handed out.

#[cfg(test)]
#[path = "ways_tests.rs"]
mod tests;

use std::fmt::Debug;
use std::marker::PhantomData;

use super::{Dispatch, Edge, Hands, Held, Spends, TileRect, bands, run, words_buffer};
use crate::device::Engine;
use crate::fail;
use crate::kernels::composite::Lent;
use crate::kernels::shared::room;

/// The farthest a way reaches: the picture's coordinates are i32s, and a
/// reach past this would be a picture no plane holds.
pub(crate) const MOST_REACH: u32 = 32767;

/// One pass along a way: way.wgsl's `way_` and `way_tap`.
pub(super) const WAY_WGSL: &str = include_str!("way.wgsl");

/// What puts a blur's passes: a kernel, how a pass of it goes, and what that
/// takes. More kinds of ways than one may go by it.
pub(crate) trait Passes {
    /// The workgroups a pass of its kernel takes.
    fn groups(pass: &Pass) -> (u32, u32);

    /// What a workgroup of a pass that reads so spends.
    fn spends(reads: &Reads) -> Spends;

    /// Its kernel.
    fn compile(engine: &Engine) -> wgpu::ComputePipeline;
}

/// One way of a blur: what its passes sum by, and how.
pub(crate) trait Spread: Copy + Debug {
    /// What puts them.
    type By: Passes;

    /// How many pixels either side of a pixel it reaches — none where the
    /// way is not blurred.
    fn reach(&self) -> u32;

    /// Itself where it is one its kernel can lay; none, the last error, where
    /// it is not.
    fn held(&self) -> Option<()>;

    /// What each of its passes reads, one after another — none where it does
    /// not reach —, the words they sum by added to `words`.
    fn reads(&self, down: bool, words: &mut Vec<u32>) -> Vec<Reads>;

    /// The way it goes once more over what its blur made, both ways gone —
    /// none where it goes once.
    fn again(&self) -> Option<Self> {
        None
    }
}

/// A blur as a chain runs it: its ways, the picture it reads — [left, top,
/// right, bottom) — and how past it, and the rectangle it puts, nothing
/// outside it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Blur<W> {
    pub(crate) across: W,
    pub(crate) down: W,
    pub(crate) picture: [i32; 4],
    pub(crate) edge: Edge,
    pub(crate) puts: [i32; 4],
}

impl<W: Spread> Blur<W> {
    /// How far it reaches across and down.
    pub(crate) fn reaches(&self) -> [u32; 2] {
        [self.across.reach(), self.down.reach()]
    }

    /// What it sums by, pass by pass: the rows' along it, then the columns'
    /// down it — and both once more where its ways go again —, and the words
    /// of them all.
    pub(crate) fn reads(&self) -> (Vec<Reads>, Vec<u32>) {
        let (mut reads, mut words) = (Vec::new(), Vec::new());
        let mut ways = Some((self.across, self.down));
        while let Some((across, down)) = ways {
            let first = reads.len();
            reads.extend(across.reads(false, &mut words));
            reads.extend(down.reads(true, &mut words));
            if let Some(first) = reads.get_mut(first) {
                first.anew = true;
            }
            ways = across.again().zip(down.again());
        }
        (reads, words)
    }
}

/// What a pass reads of a pixel's way: along the rows or down the columns,
/// how many pixels either side of it and how far apart, and a word of its
/// kernel's own.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Reads {
    pub(super) down: bool,
    pub(super) each_side: u32,
    pub(super) stride: u32,
    pub(super) own: u32,
    /// Whether the ways are gone anew from it on ([`Blur::reads`]): the
    /// edge's last pixel, over and over, is then of what they made of the
    /// picture, not of what they made past it.
    pub(super) anew: bool,
}

impl Reads {
    /// How far either side of a pixel they lie.
    fn reach(&self) -> u32 {
        self.stride * self.each_side
    }
}

/// One pass: what it reads ([`Reads`]), the pixels it writes — [first, end)
/// along, lines [line_first, line_end) across — and the picture's edge it
/// reads past, along and across.
pub(crate) struct Pass {
    pub(super) reads: Reads,
    pub(super) along: [i32; 2],
    pub(super) lines: [i32; 2],
    edge: u32,
    edge_along: [i32; 2],
    edge_across: [i32; 2],
    /// Whether it is the first of its blur's, and whether the last.
    ends: [bool; 2],
    from: Held,
    to: Held,
}

impl Pass {
    /// way.wgsl's `WayPass`.
    fn words(&self) -> Vec<u32> {
        vec![
            u32::from(self.reads.down),
            self.reads.each_side,
            self.reads.stride,
            self.along[0] as u32,
            self.along[1] as u32,
            self.lines[0] as u32,
            self.lines[1] as u32,
            self.edge,
            self.edge_along[0] as u32,
            self.edge_along[1] as u32,
            self.edge_across[0] as u32,
            self.edge_across[1] as u32,
            self.reads.own,
            u32::from(self.ends[0]) | u32::from(self.ends[1]) << 1,
        ]
    }

    fn dispatch<By: Passes>(&self) -> Dispatch {
        Dispatch {
            from: self.from,
            to: self.to,
            words: self.words(),
            groups: By::groups(self),
            spends: By::spends(&self.reads),
        }
    }
}

/// The passes putting rows `band` of `blur`'s rectangle by `reads`
/// ([`Blur::reads`]), each reading the plane the one before it put. The
/// first reads what is handed in, and the last puts what is handed out
/// (`ends`).
///
/// A pass's plane holds what the next reads of it: along that one's way as
/// far as it reaches ([`read`]), across it what it puts itself — so across
/// its way a pass past the first reads no edge but its plane's own. Along
/// it, what it reads past is the picture as the passes before left it: a
/// spline laid over a picture with nothing past it, or its last pixel over
/// and over, reaches past it by its own reach, and past that the edge is as
/// it was; one mirrored or wrapped round is so still at the same edge.
fn passes<W>(blur: &Blur<W>, reads: &[Reads], band: [i32; 2], ends: [Held; 2]) -> Vec<Pass> {
    let [left, top, right, bottom] = blur.picture;
    let [put_left, _, put_right, _] = blur.puts;
    // The picture along each way, rows' then columns', as each pass finds it.
    let mut picture = [[left, right], [top, bottom]];
    let found: Vec<[[i32; 2]; 2]> = reads
        .iter()
        .map(|reads| {
            if reads.anew && blur.edge == Edge::Repeat {
                picture = [[left, right], [top, bottom]];
            }
            let found = picture;
            if matches!(blur.edge, Edge::Nothing | Edge::Repeat) {
                let along = &mut picture[usize::from(reads.down)];
                *along = grown(*along, reads.reach());
            }
            found
        })
        .collect();
    let mut puts = [[put_left, put_right], band];
    let mut to = ends[1];
    let mut passes: Vec<Pass> = Vec::with_capacity(reads.len());
    let count = reads.len();
    for (at, reads) in reads.iter().enumerate().rev() {
        let way = usize::from(reads.down);
        let [along, lines] = [puts[way], puts[1 - way]];
        let (from, edge_along, edge_across) = if at == 0 {
            (ends[0], found[at][way], found[at][1 - way])
        } else {
            let (held, edge) = read(along, reads.reach(), found[at][way], blur.edge);
            puts[way] = held;
            let [[x0, x1], [y0, _]] = puts;
            (Held::Plane { x0, y0, width: (x1 - x0) as u32 }, edge, lines)
        };
        passes.push(Pass {
            reads: *reads,
            along,
            lines,
            edge: blur.edge.word(),
            edge_along,
            edge_across,
            ends: [at == 0, at + 1 == count],
            from,
            to,
        });
        to = from;
    }
    passes.reverse();
    passes
}

/// `span` and `reach` past it each side.
fn grown([first, end]: [i32; 2], reach: u32) -> [i32; 2] {
    [first - reach as i32, end + reach as i32]
}

/// What a pass reads of the `picture` along its way putting `span` by taps
/// reaching `reach` — and where its edge is, the edge it reads past it by.
///
/// The span and the reach past it each side, held to the picture — past it
/// the edge stands in, a line inside within the reach of it however it
/// mirrors, and nothing still reads its first or its last line. Save where
/// the `edge` wraps: the line it stands in for is the far side's, which a
/// band near the near side does not reach — so the plane holds the lines
/// past the picture, each as the pass before reads it there, as far as the
/// span reaches; or, where that is the picture or more, the picture's own,
/// the pass wrapping in it.
fn read(span: [i32; 2], reach: u32, picture: [i32; 2], edge: Edge) -> ([i32; 2], [i32; 2]) {
    let [first, end] = grown(span, reach);
    if edge == Edge::Wrap {
        let held = if end - first < picture[1] - picture[0] { [first, end] } else { picture };
        return (held, held);
    }
    let last = picture[1] - 1;
    ([first.clamp(picture[0], last), (end - 1).clamp(picture[0], last) + 1], picture)
}

/// The bytes the largest plane holds for `band` of `blur` going by `reads`
/// — none where one pass goes alone.
pub(super) fn planes<W>(blur: &Blur<W>, reads: &[Reads], band: [i32; 2]) -> u64 {
    passes(blur, reads, band, [Held::Tiles; 2])
        .iter()
        .filter(|pass| matches!(pass.to, Held::Plane { .. }))
        .map(|pass| {
            let [along, lines] = [pass.along, pass.lines].map(|[first, end]| u64::from((end - first) as u32));
            along * lines * 8
        })
        .max()
        .unwrap_or(0)
}

/// The kernel of blurs whose passes go `By` it, compiled once.
pub(crate) struct WayBlur<By> {
    pipeline: wgpu::ComputePipeline,
    by: PhantomData<By>,
}

impl<By: Passes> WayBlur<By> {
    pub(crate) fn new(engine: &Engine) -> Self {
        Self { pipeline: By::compile(engine), by: PhantomData }
    }

    /// `tiles` — what is handed in over `rect`, as `hands[0]` says —
    /// through `blur`: what it put over the same rectangle, as `hands[1]`
    /// says (`Hands`). Submits the work; the caller waits.
    pub(crate) fn run<W: Spread<By = By>>(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        blur: &Blur<W>,
    ) -> Option<Lent> {
        self.run_in(engine, (tiles, rect, hands), blur, room(engine))
    }

    /// `run`, in bands whose plane a binding of `room` bytes holds
    /// ([`bands`]).
    pub(super) fn run_in<W: Spread<By = By>>(
        &self,
        engine: &Engine,
        (tiles, rect, hands): (&wgpu::Buffer, TileRect, [Hands; 2]),
        blur: &Blur<W>,
        room: u64,
    ) -> Option<Lent> {
        if blur.reaches() == [0; 2] {
            return fail("a blur of no reach changes no pixel — a plan leaves it out");
        }
        for way in [blur.across, blur.down] {
            if way.reach() > MOST_REACH {
                return fail(format!("{way:?}: a way reaches {MOST_REACH} pixels at most"));
            }
            way.held()?;
        }
        for (name, inside) in [("picture", blur.picture), ("rectangle put", blur.puts)] {
            if !rect.holds(inside) {
                return fail(format!("{inside:?}: the {name} is no rectangle inside {rect:?}"));
            }
        }
        let (reads, words) = blur.reads();
        let [_, top, _, bottom] = blur.puts;
        let fits = |band| planes(blur, &reads, band) <= room;
        let Some(bands) = bands([top, bottom], fits) else {
            let row = planes(blur, &reads, [top, top + 1]);
            return fail(format!("a band of one row holds {row} bytes, past a binding of {room}"));
        };
        let ends = hands.map(|hand| hand.held(rect));
        let dispatches: Vec<Dispatch> = bands
            .iter()
            .flat_map(|&band| passes(blur, &reads, band, ends))
            .map(|pass| pass.dispatch::<By>())
            .collect();
        // Bound where the kernel sums by any.
        let words = (!words.is_empty())
            .then(|| words_buffer(engine, "blur way words", &words, wgpu::BufferUsages::STORAGE));
        let more: Vec<&wgpu::Buffer> = words.iter().collect();
        let plane = bands.iter().map(|&band| planes(blur, &reads, band)).max().unwrap_or(0);
        run(engine, &self.pipeline, (tiles, rect, hands), (plane, room), &dispatches, (&more, None))
    }
}
