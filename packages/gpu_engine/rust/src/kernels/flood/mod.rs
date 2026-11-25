//! A bucket fill's reach on the GPU (gpu-canonical-store stage 5): the
//! pixels a bucket fills — 4-joined to the seed through pixels within the
//! tolerance of the seed's colour — as a plane of bits, and their box;
//! then that finished as the app finishes an area, a mask of bytes over a
//! box of its own (`kernels/mask`'s grow and soften — the app's
//! `test/native/an_area_is_finished_as_the_bucket_is_test.dart` holds the
//! two to one another). A fill that closes gaps floods the same way over
//! what lies past its gap from every barrier, by `kernels/mask`'s
//! distances. ↩️Till 2026-11-12 the app flooded on the CPU as well
//! (`floodFillRegion` · `_gapCloseFloodRegion` · `_cropAndFinishFloodRegion`
//! in lib/src/services/canvas_flood_fill.dart, and qa_engine.c's wave);
//! where a comment here says 「the app's bytes」 it is those it means.
//! flood.wgsl has the planes and why any order of spreading gives the
//! app's bytes. What a fill finished is laid in its colour, or its
//! gradient's, as a stroke row on the stamp path (`dab::stamp`).
//!
//! The picture the fill reads is what the screen shows — the composite's
//! output tiles (유저 gpu-canonical-store-Q1, 11-06): the fill and the
//! eyedropper read one picture with the screen, blend modes, folders and
//! effects as they show, where the app summed the layers by a rule of its
//! own. `picture` makes it, and picks the eyedropper's pixel of it.
//!
//! 🚨A FLOOD IS TOLD, NOT WAITED FOR (card
//! the-ui-isolate-still-waits-for-the-gpu-in-places W3, 공통 2026-11-25):
//! between its rounds a flood asks the GPU whether one moved nothing, and
//! once more for its box — each a read the thread that asked stood behind,
//! the UI's at a press of the bucket. Each step now goes on where the read
//! is told ([`read_back`]). ↩️Till 2026-11-25 `spread` and `bounds` read
//! with `Engine::read_buffer`, waiting.

pub(crate) mod abi;
pub(crate) mod picture;
#[cfg(test)]
mod tests;

use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc;

use crate::device::{Engine, Sent, counts_a_wait_here};
use crate::kernels::composite::{TILE, TILE_BYTES};
use crate::kernels::mask::{MaskBox, MaskPasses};
use crate::kernels::shared::{Counted, Encoded, PREMULTIPLY_WGSL, encode, encode_on, fits};
use crate::kernels::shared::{flat, pipeline, plane, range, whole, words_buffer};
use crate::{fail, put_last_error, take_last_error};

/// The rounds encoded between two looks at whether one moved nothing.
const ROUNDS: usize = 8;
/// The bytes between two rounds' flags: a storage binding's offset steps.
const FLAG_STEP: u64 = 256;
/// The widest gap a fill closes: 3 × it, its threshold, is a word.
const MOST_GAP: u32 = u32::MAX / 3;

/// The bytes of every picture a fill reads ([`picture::Shown`]) and every
/// fill finished for the app ([`abi::Filled`]) that is alive, counted where
/// each is made and dropped ([`counted`]). Each is one press's: what is
/// still counted once the press is over was never freed
/// ([`abi::gpu_engine_flood_bytes`]).
static FLOOD_BYTES: AtomicU64 = AtomicU64::new(0);

/// The bytes the fill's pictures and finished fills hold alive.
pub(crate) fn flood_bytes() -> u64 {
    FLOOD_BYTES.load(Ordering::Relaxed)
}

/// `buffer`'s bytes among the fill's ([`FLOOD_BYTES`]), for as long as
/// what this gives lives beside it.
pub(crate) fn counted(buffer: &wgpu::Buffer) -> Counted {
    Counted::among(&FLOOD_BYTES, buffer.size())
}

/// The picture a fill reads: the composite's output tiles over a grid of
/// `across` × `down` tiles, row after row, and the box in the grid's pixels
/// it covers — a fill reaches nothing past it. A flood on its way holds
/// it till it is told ([`Flood::region_then`]).
#[derive(Clone)]
pub(crate) struct Picture {
    pub(crate) tiles: wgpu::Buffer,
    pub(crate) across: u32,
    pub(crate) down: u32,
    pub(crate) inside: Extent,
}

/// A box of pixels: its left and top, and its right and bottom past it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Extent {
    pub(crate) left: u32,
    pub(crate) top: u32,
    pub(crate) right: u32,
    pub(crate) bottom: u32,
}

/// The pixels a flood filled: a plane of bits over the picture's grid,
/// `stride` words a row, inside the picture's box.
pub(crate) struct Flooded {
    pub(crate) filled: wgpu::Buffer,
    pub(crate) stride: u32,
    pub(crate) bounds: Bounds,
    pub(crate) inside: Extent,
}

/// A finished fill: the mask it lays its colour through, bytes over
/// `crop` (mask.wgsl's layout) — the app's `FloodFillRegion`.
pub(crate) struct Finished {
    pub(crate) mask: wgpu::Buffer,
    pub(crate) crop: Extent,
}

/// The filled pixels' least and most x and y — the app's `minX`, `maxX`,
/// `minY`, `maxY`. A flood fills its seed at least, so it is never empty.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Bounds {
    pub(crate) left: u32,
    pub(crate) right: u32,
    pub(crate) top: u32,
    pub(crate) bottom: u32,
}

/// What a step of a flood is told, on the engine's thread ([`read_back`]):
/// what the step made, or none where it failed — the last error says why.
pub(crate) type Then<T> = Box<dyn FnOnce(&Engine, Option<T>) + Send>;

/// The passes, compiled once.
#[derive(Clone)]
pub(crate) struct Flood {
    tolerance: wgpu::ComputePipeline,
    round: wgpu::ComputePipeline,
    bounds: wgpu::ComputePipeline,
    mask: wgpu::ComputePipeline,
    gap: wgpu::ComputePipeline,
    eroded: wgpu::ComputePipeline,
    regrown: wgpu::ComputePipeline,
}

/// What a flood starts from: its words, the plane of what may fill and
/// the two of what has filled — the first holding the seed —, a plane's
/// row of words and bytes, and the workgroups that put a plane's words.
struct Begun {
    words: wgpu::Buffer,
    fillable: wgpu::Buffer,
    filled: [wgpu::Buffer; 2],
    stride: u32,
    bytes: u64,
    groups: (u32, u32),
}

/// A flood spreading ([`Flood::spread_then`]): its words, the plane of
/// what may fill, the two of what has filled — `at` the one the last round
/// put —, the flags each round sets where it moved a pixel, and the
/// picture's grid of tiles.
struct Spreading {
    words: wgpu::Buffer,
    fillable: wgpu::Buffer,
    filled: [wgpu::Buffer; 2],
    at: usize,
    flags: wgpu::Buffer,
    tiles: (u32, u32),
}

impl Spreading {
    /// `filled` — the first holding what has filled — to spread through
    /// `fillable` over `picture`, as `words` read.
    fn new(
        engine: &Engine,
        words: wgpu::Buffer,
        fillable: wgpu::Buffer,
        filled: [wgpu::Buffer; 2],
        picture: &Picture,
    ) -> Self {
        let flags = engine.device().create_buffer(&wgpu::BufferDescriptor {
            label: Some("flood moved"),
            size: FLAG_STEP * ROUNDS as u64,
            usage: wgpu::BufferUsages::STORAGE
                | wgpu::BufferUsages::COPY_SRC
                | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let tiles = (picture.across, picture.down);
        Spreading { words, fillable, filled, at: 0, flags, tiles }
    }
}

impl Flood {
    pub(crate) fn new(engine: &Engine) -> Self {
        let source = [PREMULTIPLY_WGSL, include_str!("flood.wgsl")];
        Self {
            tolerance: pipeline(engine, &source, "flood_tolerance"),
            round: pipeline(engine, &source, "flood_round"),
            bounds: pipeline(engine, &source, "flood_bounds"),
            mask: pipeline(engine, &source, "flood_mask"),
            gap: pipeline(engine, &source, "flood_gap"),
            eroded: pipeline(engine, &source, "flood_eroded"),
            regrown: pipeline(engine, &source, "flood_regrown"),
        }
    }

    /// [`Self::region_then`], its caller waiting for what it tells
    /// ([`waited`]).
    pub(crate) fn region(
        &self,
        engine: &Engine,
        picture: &Picture,
        seed: (u32, u32),
        tolerance: u32,
    ) -> Option<Flooded> {
        let (flood, picture) = (self.clone(), picture.clone());
        waited(engine, move |engine, then| {
            flood.region_then(engine, picture, seed, tolerance, then);
        })
    }

    /// [`Self::gap_closed_then`], its caller waiting for what it tells
    /// ([`waited`]).
    pub(crate) fn gap_closed(
        &self,
        engine: &Engine,
        masks: &MaskPasses,
        picture: &Picture,
        seed: (u32, u32),
        tolerance: u32,
        gap: u32,
    ) -> Option<Flooded> {
        let (flood, masks, picture) = (self.clone(), masks.clone(), picture.clone());
        waited(engine, move |engine, then| {
            flood.gap_closed_then(engine, &masks, picture, seed, tolerance, gap, then);
        })
    }

    /// What a fill seeded at `(x, y)` — the grid's pixels — reaches in
    /// `picture`, through pixels whose channels each lie within `tolerance`
    /// of the seed's: told to `then`, the GPU asked between rounds with no
    /// wait for it. Asked on the engine's thread.
    pub(crate) fn region_then(
        &self,
        engine: &Engine,
        picture: Picture,
        seed: (u32, u32),
        tolerance: u32,
        then: Then<Flooded>,
    ) {
        let Some(begun) = self.begin(engine, &picture, seed, tolerance, 0) else {
            return then(engine, None);
        };
        let Begun { words, fillable, filled, stride, .. } = begun;
        let flood = self.clone();
        let spreading = Spreading::new(engine, words.clone(), fillable, filled, &picture);
        let spread: Then<wgpu::Buffer> = Box::new(move |engine, filled| match filled {
            Some(filled) => flood.flooded_then(engine, &words, filled, stride, &picture, then),
            None => then(engine, None),
        });
        self.spread_then(engine, spreading, spread);
    }

    /// What a fill seeded at `(x, y)` that closes gaps of `gap` pixels
    /// reaches in `picture`: it floods, as
    /// [`Flood::region_then`] does, only what lies farther than 3 × gap
    /// chamfer units from every pixel off the tolerance — the gap halved
    /// until the seed does —, so it leaks through no gap narrower than about
    /// twice that; then it takes back what may fill within as much of what
    /// it flooded. A gap of 0 floods as [`Flood::region_then`] does. Told to
    /// `then`, the GPU asked between rounds with no wait for it. Asked on
    /// the engine's thread.
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn gap_closed_then(
        &self,
        engine: &Engine,
        masks: &MaskPasses,
        picture: Picture,
        seed: (u32, u32),
        tolerance: u32,
        gap: u32,
        then: Then<Flooded>,
    ) {
        let inside = picture.inside;
        let begun = || {
            if gap > MOST_GAP {
                return fail(format!("a gap of {gap} pixels is past {MOST_GAP}"));
            }
            let begun = self.begin(engine, &picture, seed, tolerance, gap)?;
            let (may, size) = self.cropped(engine, &begun.fillable, begun.stride, inside)?;
            let barriers = masks.distances(engine, &may, size, 0, gap)?;
            Some((begun, size, barriers))
        };
        let Some((begun, size, barriers)) = begun() else {
            return then(engine, None);
        };
        let Begun { words, fillable, filled, stride, bytes, groups } = begun;
        let storage = wgpu::BufferUsages::STORAGE;
        let erode_past = words_buffer(engine, "flood erode past", &[0], storage);
        let eroded = plane(engine, "flood eroded", bytes);
        encode(
            engine,
            &[
                Encoded {
                    pipeline: &self.gap,
                    bound: whole(&[(0, &words), (10, &barriers), (11, &erode_past)]),
                    groups: (1, 1, 1),
                },
                Encoded {
                    pipeline: &self.eroded,
                    bound: whole(&[
                        (0, &words),
                        (1, &fillable),
                        (6, &eroded),
                        (10, &barriers),
                        (11, &erode_past),
                    ]),
                    groups: flat(groups),
                },
            ],
        );
        let (flood, masks) = (self.clone(), masks.clone());
        let spreading = Spreading::new(engine, words.clone(), eroded, filled, &picture);
        let spread: Then<wgpu::Buffer> = Box::new(move |engine, flooded| {
            let regrown = || {
                let (reached, _) = flood.cropped(engine, flooded.as_ref()?, stride, inside)?;
                let grown = masks.distances(engine, &reached, size, 255, gap)?;
                let filled = plane(engine, "flood filled", bytes);
                encode(
                    engine,
                    &[Encoded {
                        pipeline: &flood.regrown,
                        bound: whole(&[
                            (0, &words),
                            (1, &fillable),
                            (3, &filled),
                            (10, &grown),
                            (11, &erode_past),
                        ]),
                        groups: flat(groups),
                    }],
                );
                Some(filled)
            };
            match regrown() {
                Some(filled) => flood.flooded_then(engine, &words, filled, stride, &picture, then),
                None => then(engine, None),
            }
        });
        self.spread_then(engine, spreading, spread);
    }

    /// `filled` — a flood of `words` over `picture`, `stride` words a row —
    /// as [`Flooded`], told to `then` once the GPU has said its box.
    fn flooded_then(
        &self,
        engine: &Engine,
        words: &wgpu::Buffer,
        filled: wgpu::Buffer,
        stride: u32,
        picture: &Picture,
        then: Then<Flooded>,
    ) {
        let (tiles, inside, read) = ((picture.across, picture.down), picture.inside, filled.clone());
        let bounded: Then<Bounds> = Box::new(move |engine, bounds| {
            then(engine, bounds.map(|bounds| Flooded { filled, stride, bounds, inside }));
        });
        self.bounds_then(engine, words, &read, tiles, bounded);
    }

    /// The planes a flood seeded at `(x, y)` within `tolerance` starts
    /// from, its seed filled and what may fill put — where `picture` holds
    /// the seed. `gap` is the gap close's, 0 for a plain flood.
    fn begin(
        &self,
        engine: &Engine,
        picture: &Picture,
        (x, y): (u32, u32),
        tolerance: u32,
        gap: u32,
    ) -> Option<Begun> {
        let Picture {
            ref tiles,
            across,
            down,
            inside,
        } = *picture;
        let Extent {
            left,
            top,
            right,
            bottom,
        } = inside;
        if right > across * TILE || bottom > down * TILE {
            return fail(format!("{inside:?} is no box of {across} × {down} tiles"));
        }
        // A box that holds the seed holds a pixel at least (mutant r06,
        // 11-06: an empty box was refused twice).
        if x < left || x >= right || y < top || y >= bottom {
            return fail(format!("a seed at ({x}, {y}) is off the picture's {inside:?}"));
        }
        let picture_bytes = u64::from(across * down) * TILE_BYTES;
        if tiles.size() < picture_bytes {
            return fail(format!("{} bytes hold no {across} × {down} tiles", tiles.size()));
        }
        let stride = across * 4;
        let bytes = u64::from(stride) * u64::from(down * TILE) * 4;
        let words_groups = (stride.div_ceil(8), (down * TILE).div_ceil(8));
        let groups = [words_groups, (across, down)].into_iter();
        fits(engine, &[picture_bytes, bytes], groups)?;
        let words = [left, top, right, bottom, x, y, tolerance, across, down, stride, gap, 0];
        let words = words_buffer(engine, "flood", &words, wgpu::BufferUsages::UNIFORM);
        let fillable = plane(engine, "flood fillable", bytes);
        let filled = [0, 1].map(|_| plane(engine, "flood filled", bytes));
        encode(
            engine,
            &[Encoded {
                pipeline: &self.tolerance,
                bound: whole(&[(0, &words), (3, &filled[0]), (5, tiles), (6, &fillable)]),
                groups: flat(words_groups),
            }],
        );
        Some(Begun {
            words,
            fillable,
            filled,
            stride,
            bytes,
            groups: words_groups,
        })
    }

    /// `spreading` spread round after round until one moves nothing: the
    /// plane the last round put, told to `then` — the GPU asked after every
    /// [`ROUNDS`] whether one did, with no wait for it ([`read_back`]).
    fn spread_then(&self, engine: &Engine, spreading: Spreading, then: Then<wgpu::Buffer>) {
        let spreading = self.rounds(engine, spreading);
        let (flood, flags) = (self.clone(), spreading.flags.clone());
        read_back(engine, &flags, move |engine, moved| match moved {
            None => then(engine, None),
            Some(moved) if moved_nothing(&moved) => {
                then(engine, spreading.filled.into_iter().nth(spreading.at));
            }
            Some(_) => flood.spread_then(engine, spreading, then),
        });
    }

    /// [`ROUNDS`] rounds of `spreading` submitted, each setting its flag
    /// where it moved a pixel: where it stands after them.
    fn rounds(&self, engine: &Engine, spreading: Spreading) -> Spreading {
        self.submit_rounds(engine, &spreading);
        Spreading { at: (spreading.at + ROUNDS) % 2, ..spreading }
    }

    /// [`ROUNDS`] rounds of `spreading`, submitted.
    fn submit_rounds(&self, engine: &Engine, spreading: &Spreading) {
        let Spreading { words, fillable, filled, at, flags, tiles } = spreading;
        let (at, tiles) = (*at, *tiles);
        let mut encoder = engine
            .device()
            .create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        encoder.clear_buffer(flags, 0, None);
        let rounds: Vec<Encoded> = (0..ROUNDS)
            .map(|round| {
                let (from, to) = (&filled[(at + round) % 2], &filled[(at + round + 1) % 2]);
                let step = round as u64 * FLAG_STEP;
                let mut bound = whole(&[(0, words), (1, fillable), (2, from), (3, to)]);
                bound.push(wgpu::BindGroupEntry {
                    binding: 4,
                    resource: range(flags, step..step + 4),
                });
                Encoded {
                    pipeline: &self.round,
                    bound,
                    groups: flat(tiles),
                }
            })
            .collect();
        encode_on(engine, &mut encoder, &rounds);
        engine.queue.submit([encoder.finish()]);
    }

    /// `flooded` finished as a fill is: cropped to its box grown by what the
    /// finish reaches (`fillFinishReach` — the expand, and a pixel more
    /// where it anti-aliases: its ramp spreads a pixel past its own edge),
    /// cut at the picture's box, then grown `expand` generations and
    /// softened past its outline where it anti-aliases. Submits the work;
    /// the caller waits.
    pub(crate) fn finish(
        &self,
        engine: &Engine,
        masks: &MaskPasses,
        flooded: &Flooded,
        expand: u32,
        anti_alias: bool,
    ) -> Option<Finished> {
        let (bounds, inside) = (flooded.bounds, flooded.inside);
        let reach = expand.saturating_add(u32::from(anti_alias));
        // The bounds' right and bottom are the last pixels filled; the
        // crop's lie past its own.
        let past = reach.saturating_add(1);
        let crop = Extent {
            left: bounds.left.saturating_sub(reach).max(inside.left),
            top: bounds.top.saturating_sub(reach).max(inside.top),
            right: bounds.right.saturating_add(past).min(inside.right),
            bottom: bounds.bottom.saturating_add(past).min(inside.bottom),
        };
        let (cropped, size) = self.cropped(engine, &flooded.filled, flooded.stride, crop)?;
        let mask = if expand == 0 && !anti_alias {
            cropped
        } else {
            masks.fill(engine, &cropped, size, expand, anti_alias, &[size.whole()])?
        };
        Some(Finished { mask, crop })
    }

    /// `bits` — a plane of bits, `stride` words a row — as a mask of bytes
    /// over `crop`, 255 where a bit is set and 0 where not: what a fill is
    /// finished from, and what the gap close measures distances over.
    /// Submits the work; the caller waits.
    fn cropped(
        &self,
        engine: &Engine,
        bits: &wgpu::Buffer,
        stride: u32,
        crop: Extent,
    ) -> Option<(wgpu::Buffer, MaskBox)> {
        let size = MaskBox {
            width: crop.right - crop.left,
            height: crop.bottom - crop.top,
        };
        let groups = (size.stride().div_ceil(8), size.height.div_ceil(8));
        fits(engine, &[size.bytes()], [groups].into_iter())?;
        let words = [crop.left, crop.top, size.width, size.height, stride, size.stride(), 0, 0];
        let words = &words_buffer(engine, "flood crop", &words, wgpu::BufferUsages::UNIFORM);
        let cropped = plane(engine, "flood mask", size.bytes());
        encode(
            engine,
            &[Encoded {
                pipeline: &self.mask,
                bound: whole(&[(2, bits), (8, words), (9, &cropped)]),
                groups: flat(groups),
            }],
        );
        Some((cropped, size))
    }

    /// The box of what `filled` holds, told to `then` once the GPU has
    /// said it ([`read_back`]).
    fn bounds_then(
        &self,
        engine: &Engine,
        words: &wgpu::Buffer,
        filled: &wgpu::Buffer,
        tiles: (u32, u32),
        then: Then<Bounds>,
    ) {
        let usage = wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC;
        let bounds = words_buffer(engine, "flood bounds", &[u32::MAX, 0, u32::MAX, 0], usage);
        encode(
            engine,
            &[Encoded {
                pipeline: &self.bounds,
                bound: whole(&[(0, words), (2, filled), (7, &bounds)]),
                groups: flat(tiles),
            }],
        );
        read_back(engine, &bounds, move |engine, read| {
            then(engine, read.as_deref().and_then(bounds_of));
        });
    }
}

/// Whether one of the [`ROUNDS`] rounds whose flags `moved` holds moved
/// nothing.
fn moved_nothing(moved: &[u8]) -> bool {
    (0..ROUNDS).any(|round| {
        let step = round * FLAG_STEP as usize;
        moved[step..step + 4] == [0; 4]
    })
}

/// The box the flood's bounds pass put in `read`: none where it filled
/// nothing, not even its seed.
fn bounds_of(read: &[u8]) -> Option<Bounds> {
    let [left, right, top, bottom] =
        [0, 1, 2, 3].map(|k| u32::from_le_bytes(read[k * 4..k * 4 + 4].try_into().unwrap()));
    if left > right {
        return fail("a flood filled nothing, not even its seed");
    }
    Some(Bounds {
        left,
        right,
        top,
        bottom,
    })
}

/// `buffer`'s bytes once the GPU has written them, told to `then` back on
/// the engine's thread, which waits for none of it
/// ([`Engine::read_buffer_then`]): none where the read failed.
///
/// 🚨BACK ON THE ENGINE'S THREAD: a read is told on a thread of the
/// engine's that waits for the GPU (`tells`), and a flood's next step
/// submits — which is the bodies' thread's (the-ui-thread-never-enters-the-
/// driver). ⚠️A flood is the first verb told that asks the GPU again once
/// a read is told (a lift, a fold and a write each read once and are
/// done): kept here till a second verb does (rule of three).
pub(crate) fn read_back(
    engine: &Engine,
    buffer: &wgpu::Buffer,
    then: impl FnOnce(&Engine, Option<Vec<u8>>) + Send + 'static,
) {
    let back = Sent(engine.clone());
    engine.read_buffer_then(buffer, move |read| {
        let read = read.map(<[u8]>::to_vec);
        let engine = back.taken();
        let posted = Sent(engine.clone());
        engine.posted(move || {
            let engine = posted.taken();
            if read.is_none() {
                fail::<()>("the GPU gave none of a flood's read back");
            }
            then(&engine, read);
            Some(())
        });
    });
}

/// What `ask` tells, its caller waiting for it: asked on the engine's
/// thread, the caller — no thread of the engine's — standing till it is
/// told, a failure's last error carried back to it. A wait for the GPU
/// here, counted so (`gpu_engine_waits_here`). ⏳The fill's waited
/// door waits so till the app asks unwaited (card
/// the-ui-isolate-still-waits-for-the-gpu-in-places W3); the tests do.
pub(crate) fn waited<T: Send + 'static>(
    engine: &Engine,
    ask: impl FnOnce(&Engine, Then<T>) + Send + 'static,
) -> Option<T> {
    debug_assert!(!engine.is_its_thread(), "a flood waited for where it is told");
    let (answer, answered) = mpsc::channel();
    let asked = Sent(engine.clone());
    engine.posted(move || {
        let engine = asked.taken();
        let told: Then<T> = Box::new(move |_, made| {
            let _ = answer.send(made.ok_or_else(take_last_error));
        });
        ask(&engine, told);
        Some(())
    });
    counts_a_wait_here();
    match answered.recv() {
        Ok(Ok(made)) => Some(made),
        Ok(Err(error)) => {
            put_last_error(error);
            None
        }
        Err(_) => fail("a flood was never told"),
    }
}
