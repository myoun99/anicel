//! A picture laid over a frame the export makes (gpu-export-path ①⑵), at a
//! strength, under a cover where one is given: what a shot shows over its
//! picture, a cel's ink cut to its box, and what a frame holds past the
//! pictures it is made with (`stack.rs`). `lay.wgsl` has the pass,
//! `laid_over.wgsl` the law.

use std::ops::Range;

use super::{Dispatch, FramePass, Picture, Plane, Shown, over_bands};
use crate::device::Engine;
use crate::fail;
use crate::kernels::blend::BLEND_WGSL;
use crate::kernels::composite::Lent;
use crate::kernels::shared::{ISQRT_WGSL, buffer_holds, le_words, room, words_buffer};

/// How much of what is laid each pixel of a frame takes: a byte each, four
/// a word, the low byte first — the canvas's edge as a view cuts it, which
/// the app rasters ([`Lay::run`]).
pub struct Cover {
    bytes: wgpu::Buffer,
    width: u32,
    height: u32,
}

impl Cover {
    /// `alpha`, a byte a pixel of `picture` row after row — none, with why,
    /// unless it holds as many.
    pub(crate) fn of(engine: &Engine, alpha: &[u8], picture: Picture) -> Option<Self> {
        picture.check()?;
        let pixels = picture.pixels();
        if alpha.len() as u64 != pixels {
            return fail(format!(
                "a {}x{} cover is {pixels} bytes, not {}",
                picture.width,
                picture.height,
                alpha.len()
            ));
        }
        let mut words = vec![0u32; alpha.len().div_ceil(4)];
        for (at, &byte) in alpha.iter().enumerate() {
            words[at / 4] |= u32::from(byte) << (at % 4 * 8);
        }
        buffer_holds(engine, words.len() as u64 * 4)?;
        Some(Self {
            bytes: words_buffer(engine, "export cover", &words, wgpu::BufferUsages::STORAGE),
            width: picture.width,
            height: picture.height,
        })
    }

    /// None, with why, unless it covers `frame`, a pixel for each of its.
    pub(super) fn is_of(&self, frame: Picture) -> Option<()> {
        if (self.width, self.height) != (frame.width, frame.height) {
            return fail(format!(
                "a {}x{} cover is not a {}x{} frame's",
                self.width, self.height, frame.width, frame.height
            ));
        }
        Some(())
    }

    /// The words of a cover that say what the words `frame` of its frame
    /// take: a byte for each, four a word.
    fn words_of(frame: &Range<u64>) -> Range<u64> {
        frame.start / 4..frame.end.div_ceil(4)
    }

    /// Runs `words` — those of its frame a band's rows lie on — as the
    /// plane a pass reads of `cover`: none where there is none.
    pub(super) fn plane<'a>(
        cover: Option<&'a Self>,
        words: &'a dyn Fn(&Range<u32>) -> Range<u64>,
    ) -> Option<Plane<'a>> {
        cover.map(|cover| Plane { rows: &cover.bytes, words })
    }

    /// The words of a cover the rows of a band take, `frame` those of its
    /// frame they lie on.
    pub(super) fn under(frame: impl Fn(&Range<u32>) -> Range<u64>) -> impl Fn(&Range<u32>) -> Range<u64> {
        move |band| Self::words_of(&frame(band))
    }
}

impl Shown {
    /// A frame of `picture` the export makes, `rows` its own: what a pass
    /// that puts all of it does.
    pub(super) fn made(rows: Lent, Picture { width, height }: Picture) -> Self {
        Self { rows, width, height, made: true }
    }

    /// `rgba`, a picture's premultiplied pixels four bytes each, red first,
    /// row after row — what the app rasters to lay over a frame — or none,
    /// with why, unless it holds `picture`'s.
    pub(crate) fn uploaded(engine: &Engine, rgba: &[u8], picture: Picture) -> Option<Self> {
        picture.check()?;
        let bytes = picture.pixels() * 4;
        if rgba.len() as u64 != bytes {
            return fail(format!(
                "a {}x{} picture is {bytes} bytes, not {}",
                picture.width,
                picture.height,
                rgba.len()
            ));
        }
        buffer_holds(engine, bytes)?;
        let words = le_words(rgba);
        let rows = words_buffer(engine, "export picture", &words, wgpu::BufferUsages::STORAGE);
        let Picture { width, height } = picture;
        Some(Self { rows: Lent::alone(rows), width, height, made: false })
    }

    /// A frame the export made as it lies — its premultiplied RGBA, row
    /// after row with nothing between — to read back: what a picture of a
    /// panel is made of. None, with why, for a frame the export did not
    /// make, or not as `picture`.
    pub(crate) fn laid_rows(&self, picture: Picture) -> Option<Lent> {
        if !self.made {
            return fail("a frame is read back where the export made it".to_owned());
        }
        if (self.width, self.height) != (picture.width, picture.height) {
            return fail(format!(
                "a {}x{} frame is read back whole, not as {}x{}",
                self.width, self.height, picture.width, picture.height
            ));
        }
        Some(self.rows.clone())
    }
}

/// The lay pass.
pub(crate) struct Lay {
    pub(super) pass: FramePass,
}

impl Lay {
    pub(crate) const fn new() -> Self {
        Self {
            pass: FramePass::new(
                &[
                    ISQRT_WGSL,
                    BLEND_WGSL,
                    include_str!("laid_over.wgsl"),
                    include_str!("covering.wgsl"),
                    include_str!("lay.wgsl"),
                ],
                "lay_pass",
            ),
        }
    }

    /// Lays a frame's picture, its top-left at a pixel of `onto` — past its
    /// edges where it lies past them —, over `onto` at `opacity`, each pixel
    /// taking of it what `cover` says where one is given — and only within
    /// the pixels `within`, [left, top, right, bottom), where those are —
    /// and submits the work — none, with why, where `cover` is not `onto`'s
    /// size.
    pub(crate) fn run(
        &self,
        engine: &Engine,
        onto: &Shown,
        source: (&Shown, (i32, i32)),
        opacity: u16,
        cover: Option<&Cover>,
        within: Option<[i32; 4]>,
    ) -> Option<()> {
        self.laid_by(engine, (onto, source), (opacity, cover, within), room(engine))
    }

    /// [`Self::run`], each pass binding no more than `room` bytes of a
    /// plane — a test's fewer than the device's, to see a frame laid a
    /// band of rows at a time.
    ///
    /// 🚨A PASS BINDS THE ROWS IT LAYS, NOT THE FRAMES WHOLE, and lays no
    /// more rows than each plane's fit a binding (board
    /// the-engine-binds-a-plane-past-the-device-limit, 2026-11-17: a bake's
    /// frame of 139,332,960 bytes was refused past lavapipe's 128 MiB). Each
    /// band's bindings begin where the device lets them, at or before its
    /// first row, and lay.wgsl counts from there (`onto_base`, `cover_base`;
    /// the source's by `sx`).
    pub(super) fn laid_by(
        &self,
        engine: &Engine,
        (onto, (source, at)): (&Shown, (&Shown, (i32, i32))),
        (opacity, cover, within): (u16, Option<&Cover>, Option<[i32; 4]>),
        room: u64,
    ) -> Option<()> {
        if let Some(cover) = cover {
            cover.is_of(Picture { width: onto.width, height: onto.height })?;
        }
        let [x0, y0, width, height, sx, sy] =
            overlap(region(onto, within), (source.width, source.height), at);
        if width == 0 || height == 0 {
            return Some(());
        }
        // The words of a plane `stride` words a row that rows `top` to
        // `bottom` hold from `left` on, `width` of each.
        let words_of = |stride: u32, (left, top, bottom): (u32, u32, u32)| {
            let (stride, left, top, last) =
                (u64::from(stride), u64::from(left), u64::from(top), u64::from(bottom - 1));
            top * stride + left..last * stride + left + u64::from(width)
        };
        // The source's row the frame's row `row` takes.
        let source_row = |row: u32| sy + (row - y0);
        let source_words =
            |band: &Range<u32>| words_of(source.width, (sx, source_row(band.start), source_row(band.end)));
        let onto_words = |band: &Range<u32>| words_of(onto.width, (x0, band.start, band.end));
        over_bands(
            engine,
            self.pass.pipeline(engine),
            (Dispatch { rows: y0..y0 + height, unit: 1, across: width.div_ceil(64) }, room),
            [
                (1, Some(Plane { rows: source.rows.buffer(), words: &source_words })),
                (2, Some(Plane { rows: onto.rows.buffer(), words: &onto_words })),
                (3, Cover::plane(cover, &Cover::under(onto_words))),
            ],
            &[],
            |band, bases| {
                let [source_base, onto_base, cover_base] = bases.map(|base| base as u32);
                let rows = band.end - band.start;
                vec![
                    source.width,
                    onto.width,
                    x0,
                    band.start,
                    width,
                    rows,
                    sx,
                    source_row(band.start),
                    u32::from(opacity),
                    u32::from(cover.is_some()),
                    onto_base,
                    cover_base,
                    source_base,
                    0,
                    0,
                    0,
                ]
            },
        )
    }
}

/// The pixels of `onto` a pass may lay — [left, top, right, bottom) — all
/// of it, cut to `within` where that is given.
pub(super) fn region(onto: &Shown, within: Option<[i32; 4]>) -> [i64; 4] {
    let [left, top, right, bottom] =
        within.map_or([i64::MIN, i64::MIN, i64::MAX, i64::MAX], |edges| edges.map(i64::from));
    [left.max(0), top.max(0), right.min(i64::from(onto.width)), bottom.min(i64::from(onto.height))]
}

/// Where a picture of `width` x `height`, its top-left at (`x`, `y`),
/// meets `region`: the box's top-left, its size, and the picture's pixel
/// at its top-left — an empty box where they do not meet.
fn overlap([left, top, right, bottom]: [i64; 4], (width, height): (u32, u32), (x, y): (i32, i32)) -> [u32; 6] {
    let span = |at: i32, own: u32, low: i64, high: i64| {
        let at = i64::from(at);
        let start = at.max(low);
        let end = (at + i64::from(own)).min(high);
        if end <= start {
            return (0, 0, 0);
        }
        // Inside u32: the box lies in the frame laid onto, and what is
        // skipped of the picture is under its own size.
        (start as u32, (end - start) as u32, (start - at) as u32)
    };
    let (x0, width, sx) = span(x, width, left, right);
    let (y0, height, sy) = span(y, height, top, bottom);
    [x0, y0, width, height, sx, sy]
}
