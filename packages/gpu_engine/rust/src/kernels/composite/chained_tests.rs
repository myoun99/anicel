//! Effect chains a plan names, on a real GPU: a chained row or buffer lays
//! what its chain puts as a row, each checked against the chain run by
//! hand and laid so. What a chain puts is checked against its kernels' own
//! hands in kernels/chain. A buffer closed as a row, run first as a chained
//! one is, likewise.

use std::sync::OnceLock;

use super::tests::{
    Pool, Rig, chained, contrast, keyed, masked_row, matrixed, pose, rig, row, texel, with_map,
};
use super::held::HeldChains;
use super::parts::parts_of;
use super::spares::Lent;
use super::{Budget, NO_EDGE, Over, Plan, Step, TILE, TILE_BYTES, TileSet, WHOLE, check_depth};
use crate::kernels::blend::mode::{MULTIPLY, NORMAL, SCREEN};
use crate::kernels::chain::tests::lens;
use crate::kernels::chain::{Against, Chain, ChainRead, Chained, MapTiles, Op, Put, Stored, laid_as, tiles_of};
use crate::kernels::effects::blur::TileRect;
use crate::kernels::effects::blur::colour::Colour;
use crate::kernels::effects::blur::Edge;
use crate::kernels::effects::blur::gaussian::{Blur, Way};
use crate::kernels::effects::blur::iris::Focus;
use crate::kernels::effects::blur::lens::{BlurMap, MapChannel};
use crate::kernels::effects::{MATRIX_WORDS, matrix_words};
use crate::kernels::mask::Mask;
use crate::kernels::mask::tests::masked;
use crate::kernels::shared::{Copied, ResampleMap, copied};
use crate::device::{Encoding, Engine};
use crate::testing::read_buffer;

/// The output: two by two tiles from the origin.
pub(super) const TILES: [(i32, i32); 4] = [(0, 0), (1, 0), (0, 1), (1, 1)];

/// Where a chain runs: wider than the output and left of it, so a chain
/// run over the output's tiles, or counted from the wrong corner, puts
/// elsewhere.
pub(super) const RECT: TileRect = TileRect {
    x0: -1,
    y0: 0,
    columns: 3,
    rows: 2,
};

/// Taller than [`RECT`] and above it, for a chain that is not its.
const TALL: TileRect = TileRect {
    x0: 0,
    y0: -1,
    columns: 2,
    rows: 3,
};

/// The executor's chain: the one it compiles where a plan first names one.
fn chain() -> &'static Chain {
    let rig = rig();
    rig.composite.chain.get_or_init(|| Chain::new(rig.engine))
}

/// The one colour matrix here — matrix 0 of every plan —, made once so a
/// plan can borrow it.
fn matrix() -> &'static [u32; MATRIX_WORDS] {
    static MATRIX: OnceLock<[u32; MATRIX_WORDS]> = OnceLock::new();
    MATRIX.get_or_init(|| matrix_words(&contrast()).expect("a matrix in range"))
}

/// A Gaussian of `sigmas` reaching `reaches` over the whole of `rect`'s
/// tiles, nothing past them.
pub(super) fn gaussian(rect: TileRect, sigmas: (f64, f64), reaches: (u32, u32)) -> Op<'static> {
    let whole = rect.pixels();
    Op::Gaussian(Blur {
        across: Way { sigma: sigmas.0, reach: reaches.0 },
        down: Way { sigma: sigmas.1, reach: reaches.1 },
        picture: whole,
        edge: Edge::Nothing,
        puts: whole,
    })
}

/// A blur, then a colour matrix between it and the final paint.
pub(super) fn blurred() -> Vec<Op<'static>> {
    blurred_over(RECT)
}

/// [`blurred`] over `rect`.
pub(super) fn blurred_over(rect: TileRect) -> Vec<Op<'static>> {
    vec![gaussian(rect, (1.0, 0.7), (3, 2)), Op::Colour(Colour::Matrix(*matrix()))]
}

/// A blur along the rows alone.
pub(super) fn across() -> Vec<Op<'static>> {
    across_over(RECT)
}

/// [`across`] over `rect`.
pub(super) fn across_over(rect: TileRect) -> Vec<Op<'static>> {
    vec![gaussian(rect, (1.7, 0.0), (5, 0))]
}

/// A blur down the columns alone, over [`TALL`].
fn down() -> Vec<Op<'static>> {
    vec![gaussian(TALL, (0.0, 1.3), (0, 4))]
}

/// A buffer's close at `opacity` in `mode`, through matrix `matrix` if any.
pub(super) fn close(opacity: u32, mode: u32, matrix: Option<usize>) -> Step {
    Step::Close {
        opacity,
        mode,
        matrix,
        chain: None,
    }
}

/// The pages and tile sets the plans here lay, and the sets a chain run by
/// hand adds.
pub(super) struct Laying {
    pages: Vec<wgpu::Buffer>,
    sets: Vec<TileSet>,
    /// What the chains run by hand put, laid as pages: held, as a spare
    /// let go of is the next run's to write over (spares.rs).
    held: Vec<Lent>,
}

impl Laying {
    /// Row n of `rows` — its origin and size in tiles — on page n, its
    /// pixels [`texel`]'s of seed 81 + n, on the tests' engine.
    pub(super) fn new(rows: &[((i32, i32), (u32, u32))]) -> Self {
        Self::on(rig().engine, rows)
    }

    /// [`Laying::new`], its pages on `engine`.
    pub(super) fn on(engine: &Engine, rows: &[((i32, i32), (u32, u32))]) -> Self {
        let mut pool = Pool::default();
        let sets = (0..rows.len())
            .map(|n| {
                let (origin, size) = rows[n];
                let pixel = move |x, y| texel(81 + n as u32, x, y);
                pool.drawn(pixel, origin, size, |_, _| Some(n as u16))
            })
            .collect();
        Self {
            pages: pool.upload(engine),
            sets,
            held: Vec::new(),
        }
    }

    /// The plan laying `steps` through `chains`, under `mask` if any.
    pub(super) fn plan<'a>(
        &'a self,
        chains: &'a [Chained<'a>],
        steps: &'a [Step],
        mask: Option<&'a Mask<'a>>,
    ) -> Plan<'a> {
        Plan {
            pages: &self.pages,
            sets: &self.sets,
            keys: &[],
            matrices: std::slice::from_ref(matrix()),
            chains,
            steps,
            mask,
            stamps: None,
            variant: 0,
        }
    }

    /// `steps` through `chains` over the output `tiles` within `budget`,
    /// under `mask` if any: the output's bytes, or `None` where the plan was
    /// refused.
    pub(super) fn over(
        &self,
        tiles: &[(i32, i32)],
        (chains, steps): (&[Chained], &[Step]),
        mask: Option<&Mask>,
        budget: Budget,
    ) -> Option<Vec<u8>> {
        let rig = rig();
        let plan = self.plan(chains, steps, mask);
        let done = rig.composite.run(rig.engine, &plan, tiles, NO_EDGE, budget)?;
        Some(read_buffer(rig.engine, &done.out))
    }

    /// [`Laying::over`] [`TILES`].
    fn composited(
        &self,
        chains: &[Chained],
        steps: &[Step],
        mask: Option<&Mask>,
        budget: Budget,
    ) -> Option<Vec<u8>> {
        self.over(&TILES, (chains, steps), mask, budget)
    }

    /// [`Laying::composited`] at all the device lets a pass take.
    pub(super) fn widest(&self, chains: &[Chained], steps: &[Step], mask: Option<&Mask>) -> Vec<u8> {
        let budget = rig().composite.widest();
        self.composited(chains, steps, mask, budget).expect("composite")
    }

    /// `tiles` over `rect` laid as a tile set of their own on a page of
    /// their own: that set.
    pub(super) fn laid(&mut self, tiles: wgpu::Buffer, rect: TileRect) -> usize {
        self.sets.push(laid_as(rect, self.pages.len() as u16));
        self.pages.push(tiles);
        self.sets.len() - 1
    }

    /// `tiles` — over `rect` — through `ops`, [`Laying::laid`].
    fn through(&mut self, tiles: wgpu::Buffer, rect: TileRect, ops: &[Op]) -> usize {
        let rig = rig();
        let stored = Stored { pages: &self.pages, sets: &self.sets };
        let tiles = Lent::alone(tiles);
        let put = chain().run(rig.engine, &rig.composite, stored, Some(tiles), (rect, rect), ops).expect("chain");
        self.held.push(put.clone());
        self.laid(put.buffer().clone(), rect)
    }

    /// `steps` composited alone over `rect`, with no edge: the tiles.
    fn alone(&self, steps: &[Step], rect: TileRect) -> wgpu::Buffer {
        let rig = rig();
        let plan = self.plan(&[], steps, None);
        let widest = rig.composite.widest();
        let done = rig.composite.run(rig.engine, &plan, &tiles_of(rect), NO_EDGE, widest);
        done.expect("composite").out
    }

    /// Set `set`'s tiles over `rect`, as they are stored, through `ops`, by
    /// hand: the set they are laid as.
    fn row_by_hand(&mut self, set: usize, rect: TileRect, ops: &[Op]) -> usize {
        let Self { pages, sets, .. } = &*self;
        let (rig, read) = (rig(), tiles_of(rect));
        let widest = rig.composite.widest();
        let copied = rig.composite.copied(rig.engine, pages, &sets[set], &read, widest);
        self.through(copied.expect("copy").out, rect, ops)
    }

    /// `steps` composited alone over `rect`, with no edge, through `ops`, by
    /// hand: the set they are laid as.
    fn buffer_by_hand(&mut self, steps: &[Step], rect: TileRect, ops: &[Op]) -> usize {
        let tiles = self.alone(steps, rect);
        self.through(tiles, rect, ops)
    }
}

// A row's chain runs on its stored tiles over its rectangle, in its own
// space; what it puts is laid as the row was — posed, through its matrix,
// at its opacity in its mode, under the plan's mask.
#[test]
fn a_chained_row_lays_what_its_chain_puts_as_it_was_laid() {
    let mut laying = Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1))]);
    let selection = masked((-20, 10), (300, 200), |x, y| (x ^ y) as u8);
    let mask = Some(selection.mask());
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let posed = |set| matrixed(masked_row(with_map(set, pose("turn"), 50000, MULTIPLY)), 0);
    let chains = [Chained {
        ops: blurred(),
        rect: RECT,
        held: None,
    }];
    let got = laying.widest(&chains, &[base, chained(posed(1), 0)], mask.as_ref());
    assert!(got != laying.widest(&[], &[base, posed(1)], mask.as_ref()), "the chain ran");
    let put = laying.row_by_hand(1, RECT, &blurred());
    assert!(got == laying.widest(&[], &[base, posed(put)], mask.as_ref()));
}

// A walk whose chain runs first has it run by a walk of its own
// (`Composite::chained`): what the walk's encoding holds ahead of it — here
// the chained row's tiles, copied back onto its page — is submitted first,
// so the chain reads them and not what lay there before (`Encoding`).
#[test]
fn a_walk_s_chain_reads_the_tiles_its_encoding_copied_ahead_of_it() {
    let rows = [((0, 0), (2, 2)), ((0, 0), (2, 1))];
    let laying = Laying::new(&rows);
    let steps = [row(0, (0, 0), WHOLE, NORMAL), chained(row(1, (0, 0), WHOLE, NORMAL), 0)];
    let chains = [Chained {
        ops: across(),
        rect: RECT,
        held: None,
    }];
    let all = laying.widest(&chains, &steps, None);
    let Rig { engine, composite } = rig();
    // The same rows again: the chained row's tiles as they were.
    let kept = Laying::new(&rows).pages.swap_remove(1);
    let page = &laying.pages[1];
    let bytes = page.size();
    let usage = wgpu::BufferUsages::COPY_SRC;
    let nothing = engine.filled("nothing", &vec![0; bytes as usize], usage);
    let wiped = Copied { from: (&nothing, 0), into: (page, 0), bytes };
    engine.on_thread(|| copied(Encoding::new(engine).encoder(), [wiped]));
    assert!(laying.widest(&chains, &steps, None) != all, "the premise: the tiles wiped read otherwise");
    let plan = laying.plan(&chains, &steps, None);
    let done = engine.on_thread(|| {
        let mut encoding = Encoding::new(engine);
        copied(encoding.encoder(), [Copied { from: (&kept, 0), into: (page, 0), bytes }]);
        let done = composite.run_on(&mut encoding, engine, &plan, &TILES, NO_EDGE, composite.widest());
        encoding.submit();
        done
    });
    let done = done.expect("composite");
    assert!(read_buffer(engine, &done.out) == all, "the chain ran on the tiles copied");
}

// A buffer's chain runs on its rows composited alone on the canvas over its
// rectangle; what it puts is laid in their place as one row, unposed, at
// the close's opacity, mode and matrix.
#[test]
fn a_chained_buffer_lays_what_its_chain_puts_as_its_close_does() {
    let mut laying = Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1)), ((-1, 1), (2, 1))]);
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let rows = [row(1, (3, -2), 50000, NORMAL), row(2, (-5, 4), 40000, MULTIPLY)];
    let closing = close(45000, SCREEN, Some(0));
    let chains = [Chained {
        ops: blurred(),
        rect: RECT,
        held: None,
    }];
    let buffer = |close| [base, Step::Open, rows[0], rows[1], close];
    let got = laying.widest(&chains, &buffer(chained(closing, 0)), None);
    assert!(got != laying.widest(&[], &buffer(closing), None), "the chain ran");
    let put = laying.buffer_by_hand(&rows, RECT, &blurred());
    let laid = matrixed(row(put, (0, 0), 45000, SCREEN), 0);
    assert!(got == laying.widest(&[], &[base, laid], None));
}

/// `ops`, what they put laid against what the chain ran on at `mix`: an
/// adjustment's chain ([`Against::Head`]).
pub(super) fn at_a_mix<'a>(mut ops: Vec<Op<'a>>, mix: u32) -> Vec<Op<'a>> {
    ops.push(Op::Mix { mix, against: Against::Head, by: None });
    ops
}

// An adjustment's chain lays what it put against the buffer it ran on at
// its mix, its last op (composeAdjustmentScope, I-226 ②): the close lays
// what the chain put, as any chain's.
#[test]
fn a_buffer_chained_at_a_mix_lays_what_its_chain_put_against_its_rows() {
    let mut laying = Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1)), ((-1, 1), (2, 1))]);
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let rows = [row(1, (3, -2), 50000, NORMAL), row(2, (-5, 4), 40000, MULTIPLY)];
    let chains = |ops| [Chained { ops, rect: RECT, held: None }];
    let buffer = [base, Step::Open, rows[0], rows[1], chained(close(45000, SCREEN, None), 0)];
    let got = laying.widest(&chains(at_a_mix(blurred(), 20000)), &buffer, None);
    assert!(got != laying.widest(&chains(blurred()), &buffer, None), "the mix");
    let put = laying.buffer_by_hand(&rows, RECT, &at_a_mix(blurred(), 20000));
    assert!(got == laying.widest(&[], &[base, row(put, (0, 0), 45000, SCREEN)], None));
}

// An adjustment's mix goes by the picture its masks draw, drawn alone over
// the chain's rectangle as a lens's map is: what they leave out is the
// scope, ungraded. Inside a blur map too — a mask reads no row, so it is
// no map of the map's.
#[test]
fn a_buffer_chained_at_a_mix_goes_by_the_picture_its_masks_draw() {
    let mut laying = Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1)), ((-1, 1), (2, 1))]);
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let graded = [row(1, (3, -2), 50000, NORMAL)];
    let masks = [row(2, (-5, 4), 40000, NORMAL)];
    let by = |tiles| {
        let mut ops = blurred();
        ops.push(Op::Mix { mix: 50000, against: Against::Head, by: tiles });
        ops
    };
    let buffer = [base, Step::Open, graded[0], chained(close(45000, SCREEN, None), 0)];
    let chains = |tiles| [Chained { ops: by(tiles), rect: RECT, held: None }];
    let got = laying.widest(&chains(Some(MapTiles::Drawn(&masks))), &buffer, None);
    assert!(got != laying.widest(&chains(None), &buffer, None), "the masks");
    let drawn = Lent::alone(laying.alone(&masks, RECT));
    let put = laying.buffer_by_hand(&graded, RECT, &by(Some(MapTiles::Laid(&drawn))));
    let by_hand = [base, row(put, (0, 0), 45000, SCREEN)];
    assert!(got == laying.widest(&[], &by_hand, None));
    // Read as a map.
    let buffer = [base, Step::Open, graded[0], chained(close(45000, SCREEN, None), 1)];
    let reading = [
        Chained { ops: lensed(MapTiles::Drawn(&buffer)), rect: RECT, held: None },
        Chained { ops: by(Some(MapTiles::Drawn(&masks))), rect: RECT, held: None },
    ];
    let reader = [chained(row(1, (0, 0), WHOLE, NORMAL), 0)];
    assert!(laying.composited(&reading, &reader, None, rig().composite.widest()).is_some());
}

// A plug-in's put on an adjustment's chain at a mix lays what it put
// against the scope, as any chain's: the scope is drawn, though no op of
// the chain before the mix reads it.
#[test]
fn a_buffer_chained_at_a_mix_lays_what_its_put_lays_against_its_rows() {
    let mut laying = Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1)), ((-1, 1), (2, 1))]);
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let rows = [row(1, (3, -2), 50000, NORMAL), row(2, (-5, 4), 40000, MULTIPLY)];
    let chains = |ops| [Chained { ops, rect: RECT, held: None }];
    let buffer = [base, Step::Open, rows[0], rows[1], chained(close(45000, SCREEN, None), 0)];
    let put = || vec![Op::Put(Put::Landed(2))];
    let got = laying.widest(&chains(at_a_mix(put(), 20000)), &buffer, None);
    assert!(got != laying.widest(&chains(put()), &buffer, None), "the mix");
    let put = laying.buffer_by_hand(&rows, RECT, &at_a_mix(put(), 20000));
    assert!(got == laying.widest(&[], &[base, row(put, (0, 0), 45000, SCREEN)], None));
}

/// A lens blur over [`RECT`] whose map, read by its luma, is `tiles`.
pub(super) fn lensed(tiles: MapTiles<'_>) -> Vec<Op<'_>> {
    let map = BlurMap {
        tiles,
        channel: MapChannel::Luminance,
        focus: Focus {
            focal: 128.0,
            inverts: false,
        },
    };
    let picture = RECT.pixels();
    vec![Op::Lens {
        picture,
        lens: lens(),
        map: Some(map),
    }]
}

// A lens blur's map drawn from rows is those rows drawn alone over the
// chain's rectangle as they show by themselves — a chained one through its
// own chain, and with no edge, as far as the rectangle reaches — and a row
// that draws nothing is a map with nothing on it. Seen over the whole
// rectangle, left of the canvas too.
#[test]
fn a_map_drawn_from_rows_is_those_rows_drawn_alone_over_the_rectangle() {
    let mut laying = Laying::new(&[((0, 0), (2, 2)), ((-1, 0), (3, 1)), ((-1, 0), (3, 2))]);
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let reader = chained(row(1, (0, 0), WHOLE, NORMAL), 0);
    let map_rows = [chained(row(2, (4, -3), 50000, NORMAL), 1)];
    let nothing: [Step; 0] = [];
    fn reading(rows: &[Step]) -> [Chained<'_>; 2] {
        [
            Chained {
                ops: lensed(MapTiles::Drawn(rows)),
                rect: RECT,
                held: None,
            },
            Chained {
                ops: across(),
                rect: RECT,
                held: None,
            },
        ]
    }
    fn seen(laying: &Laying, chains: &[Chained], steps: &[Step]) -> Vec<u8> {
        let budget = rig().composite.widest();
        laying.over(&tiles_of(RECT), (chains, steps), None, budget).expect("composite")
    }
    let got = seen(&laying, &reading(&map_rows), &[base, reader]);
    let got_nothing = seen(&laying, &reading(&nothing), &[base, reader]);
    assert!(got != got_nothing, "the map");
    let map_put = laying.row_by_hand(2, RECT, &across());
    let map = laying.alone(&[row(map_put, (4, -3), 50000, NORMAL)], RECT);
    let put = laying.row_by_hand(1, RECT, &lensed(MapTiles::Laid(&Lent::alone(map))));
    assert!(got == seen(&laying, &[], &[base, row(put, (0, 0), WHOLE, NORMAL)]));
    let blank = laying.alone(&nothing, RECT);
    let put = laying.row_by_hand(1, RECT, &lensed(MapTiles::Laid(&Lent::alone(blank))));
    assert!(got_nothing == seen(&laying, &[], &[base, row(put, (0, 0), WHOLE, NORMAL)]));
}

// A read for a lens run apart keeps the lens's map drawn from rows as the
// lens in the chain reads it — those rows drawn alone over the chain's
// rectangle — with its channel and focus.
#[test]
fn a_read_for_a_lens_keeps_its_map_drawn_as_the_lens_reads_it() {
    let mut laying = Laying::new(&[((0, 0), (2, 2)), ((-1, 0), (3, 1)), ((-1, 0), (3, 2))]);
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let reader = chained(row(1, (0, 0), WHOLE, NORMAL), 0);
    let map_rows = [chained(row(2, (4, -3), 50000, NORMAL), 1)];
    let read = ChainRead::default();
    let focus = Focus { focal: 128.0, inverts: true };
    let map = BlurMap { tiles: MapTiles::Drawn(&map_rows), channel: MapChannel::Blue, focus };
    let reading = Op::Read { read: read.clone(), rows: Vec::new(), map: Some(map), unrounded: true };
    let chains = [
        Chained { ops: vec![reading], rect: RECT, held: None },
        Chained { ops: across(), rect: RECT, held: None },
    ];
    laying.widest(&chains, &[base, reader], None);
    let kept = read.kept().expect("kept").map.expect("its map");
    let map_put = laying.row_by_hand(2, RECT, &across());
    let drawn = laying.alone(&[row(map_put, (4, -3), 50000, NORMAL)], RECT);
    let bytes = |buffer| read_buffer(rig().engine, buffer)[..(RECT.columns * RECT.rows) as usize * TILE_BYTES as usize].to_vec();
    assert!(bytes(kept.tiles.buffer()) == bytes(&drawn), "the map the lens in the chain reads");
    assert_eq!(format!("{:?}", (kept.channel, kept.focus)), format!("{:?}", (MapChannel::Blue, focus)));
}

// A map's rows read no map of their own (🗣️I-132-Q22 a — the app takes it
// off them): a plan whose map's rows name one is refused, not drawn a level
// further.
#[test]
fn a_map_s_rows_read_no_map_of_their_own() {
    let laying = Laying::new(&[((0, 0), (2, 2)), ((-1, 0), (3, 1)), ((-1, 0), (3, 2))]);
    let deeper = [row(0, (0, 0), WHOLE, NORMAL)];
    let plain = [row(2, (4, -3), 50000, NORMAL)];
    let reading_one = [chained(row(2, (4, -3), 50000, NORMAL), 1)];
    let chains = |rows| {
        [
            Chained {
                ops: lensed(MapTiles::Drawn(rows)),
                rect: RECT,
                held: None,
            },
            Chained {
                ops: lensed(MapTiles::Drawn(&deeper)),
                rect: RECT,
                held: None,
            },
        ]
    };
    let budget = rig().composite.widest();
    let steps = [chained(row(1, (0, 0), WHOLE, NORMAL), 0)];
    assert!(laying.composited(&chains(&plain), &steps, None, budget).is_some());
    assert!(laying.composited(&chains(&reading_one), &steps, None, budget).is_none());
}

// A folder's rows' chains run before its own, and a folder in it before it:
// what each puts is what the one around it composites — a folder in it
// that runs no chain among them. Cut into passes of one page, one tile and
// two levels, the same.
#[test]
fn chains_run_innermost_first() {
    let mut laying = Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1)), ((-1, 1), (2, 1))]);
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let inner = row(2, (-3, 0), WHOLE, SCREEN);
    let plain = [
        Step::Open,
        row(1, (-7, 3), 30000, SCREEN),
        close(WHOLE, MULTIPLY, None),
    ];
    let steps = [
        &[base, Step::Open, chained(row(1, (2, 1), 50000, NORMAL), 0)][..],
        &[Step::Open, inner, chained(close(40000, MULTIPLY, None), 2)],
        &plain,
        &[chained(close(50000, NORMAL, Some(0)), 1)],
    ]
    .concat();
    let chains = [
        Chained {
            ops: blurred(),
            rect: RECT,
            held: None,
        },
        Chained {
            ops: across(),
            rect: RECT,
            held: None,
        },
        Chained {
            ops: down(),
            rect: TALL,
            held: None,
        },
    ];
    let got = laying.widest(&chains, &steps, None);
    let narrowest = Budget { pages: 1, tiles: 1, levels: 2, ..rig().composite.widest() };
    let cut = laying.composited(&chains, &steps, None, narrowest);
    assert!(cut.as_ref() == Some(&got), "cut into passes");
    let row_put = laying.row_by_hand(1, RECT, &blurred());
    let inner_put = laying.buffer_by_hand(&[inner], TALL, &down());
    let rows = [
        &[row(row_put, (2, 1), 50000, NORMAL), row(inner_put, (0, 0), 40000, MULTIPLY)][..],
        &plain,
    ]
    .concat();
    let outer_put = laying.buffer_by_hand(&rows, RECT, &across());
    let laid = matrixed(row(outer_put, (0, 0), 50000, NORMAL), 0);
    assert!(got == laying.widest(&[], &[base, laid], None));
}

// A step names an effect chain the plan has, and a row names keys or a
// chain, not both: both run on its stored pixels before its pose, so
// neither order would be the plan's.
#[test]
fn a_plan_names_the_chains_it_has_and_keys_no_chained_row() {
    let a_row = row(0, (0, 0), WHOLE, NORMAL);
    assert!(check_depth(&[chained(a_row, 1)], 1, 0, 0, 2).is_some());
    assert!(check_depth(&[chained(a_row, 1)], 1, 0, 0, 1).is_none());
    let scope = [Step::Open, chained(close(WHOLE, NORMAL, None), 1)];
    assert!(check_depth(&scope, 1, 0, 0, 2).is_some());
    assert!(check_depth(&scope, 1, 0, 0, 1).is_none());
    assert!(check_depth(&[keyed(a_row, 0)], 1, 1, 0, 1).is_some());
    assert!(check_depth(&[chained(keyed(a_row, 0), 0)], 1, 1, 0, 1).is_none());
}

// A buffer opened on the one under it holds what is under it, which its
// steps alone do not lay: its chain is refused, not run on what they lay.
#[test]
fn a_buffer_opened_on_the_one_under_it_runs_no_chain() {
    let laying = Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1))]);
    let chains = [Chained {
        ops: across(),
        rect: RECT,
        held: None,
    }];
    let budget = rig().composite.widest();
    let scope = |open| [row(0, (0, 0), WHOLE, NORMAL), open, row(1, (0, 0), WHOLE, MULTIPLY)];
    let closed = |open| [&scope(open)[..], &[chained(close(WHOLE, NORMAL, None), 0)]].concat();
    let composited = |open| laying.composited(&chains, &closed(open), None, budget);
    assert!(composited(Step::Open).is_some());
    assert!(composited(Step::OpenOpaque).is_none());
}

/// A buffer closed as the row its picture is, over `over`, posed by `map`,
/// through matrix 0, at 45000 in screen.
pub(super) fn closed_as_a_row(over: Over, map: ResampleMap) -> Step {
    Step::CloseRow {
        over,
        map,
        matrix: Some(0),
        opacity: 45000,
        mode: SCREEN,
    }
}

/// A row's own tiles: a column of two from the origin. Its picture is
/// wider — a tile past it each way, but right of it two — so what lies
/// outside them is there to be left out, on every side a turn reads past.
pub(super) const OWN: TileRect = TileRect {
    x0: 0,
    y0: 0,
    columns: 1,
    rows: 2,
};

/// The base, a row's picture over more than [`OWN`] and a float over it.
fn held_over_a_row() -> Laying {
    Laying::new(&[((0, 0), (2, 2)), ((-1, -1), (4, 4)), ((0, 0), (1, 1))])
}

/// The row's picture and what a hand holds over it, in the row's space.
fn held() -> [Step; 2] {
    [row(1, (0, 0), WHOLE, NORMAL), row(2, (37, 21), 50000, MULTIPLY)]
}

// A row with what a hand holds over it is one picture in its own space —
// its rows drawn alone over its tiles there and nothing past them —, laid
// as the row is: posed once, through its matrix, at its opacity in its
// mode. Every way R1 poses, a homography's over all its tiles.
#[test]
fn a_buffer_closed_as_a_row_lays_its_picture_as_the_row() {
    let mut laying = held_over_a_row();
    let base = row(0, (0, 0), WHOLE, NORMAL);
    for name in ["turn", "shrink-pick", "tilt"] {
        let closing = closed_as_a_row(Over::Tiles(OWN), pose(name));
        let got = laying.widest(&[], &[&[base, Step::Open][..], &held(), &[closing]].concat(), None);
        assert!(got != laying.widest(&[], &[base], None), "{name}: it lays");
        let picture = laying.alone(&held(), OWN);
        let put = laying.laid(picture, OWN);
        let laid = matrixed(with_map(put, pose(name), 45000, SCREEN), 0);
        assert!(got == laying.widest(&[], &[base, laid], None), "{name}");
    }
}

// Its chain runs on that picture, over the chain's rectangle, as a row's
// runs on its own, before the pose.
#[test]
fn a_buffer_closed_as_a_row_runs_its_chain_on_its_picture() {
    let mut laying = held_over_a_row();
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let chains = [Chained {
        ops: blurred(),
        rect: RECT,
        held: None,
    }];
    let buffer = |over| [&[base, Step::Open][..], &held(), &[closed_as_a_row(over, pose("turn"))]].concat();
    let got = laying.widest(&chains, &buffer(Over::Chain(0)), None);
    assert!(got != laying.widest(&chains, &buffer(Over::Tiles(RECT)), None), "the chain ran");
    let put = laying.buffer_by_hand(&held(), RECT, &blurred());
    let laid = matrixed(with_map(put, pose("turn"), 45000, SCREEN), 0);
    assert!(got == laying.widest(&[], &[base, laid], None));
}

// Of its tiles, only those its output reads through its pose are drawn: a
// row of more than a page holds shows as the few of them read do, over an
// output of no tiles none, and one moved away from the output lays nothing.
#[test]
fn a_buffer_closed_as_a_row_draws_the_tiles_its_output_reads() {
    let laying = held_over_a_row();
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let buffer = |rect, map| [&[base, Step::Open][..], &held(), &[closed_as_a_row(Over::Tiles(rect), map)]].concat();
    let wide = TileRect {
        x0: -(1 << 16),
        y0: -1,
        columns: 1 << 17,
        rows: 4,
    };
    let picture = TileRect {
        x0: -1,
        y0: -1,
        columns: 4,
        rows: 4,
    };
    let got = laying.widest(&[], &buffer(wide, pose("turn")), None);
    assert!(got == laying.widest(&[], &buffer(picture, pose("turn")), None));
    let budget = rig().composite.widest();
    assert!(laying.over(&[], (&[], &buffer(wide, pose("turn"))), None, budget).is_some());
    // Away one way at a time: moved both ways, the rows it no longer reads
    // would hide columns that ran past those it does.
    for away in [ResampleMap::moved(-10_000, 0), ResampleMap::moved(0, -10_000)] {
        let away = laying.widest(&[], &buffer(picture, away), None);
        assert!(away == laying.widest(&[], &[base], None));
    }
}

/// The row [`held`] is held over closed as a buffer that moves nothing, over
/// its tiles `over`, through `matrix` if any, at 45000 in screen; and its
/// picture — set `put` — laid by hand as that row is.
fn unmoved(over: TileRect, matrix: Option<usize>, put: usize) -> (Step, Step) {
    let stays = ResampleMap::moved(0, 0);
    let closing = Step::CloseRow {
        over: Over::Tiles(over),
        map: stays,
        matrix,
        opacity: 45000,
        mode: SCREEN,
    };
    let laid = with_map(put, stays, 45000, SCREEN);
    (closing, matrix.map_or(laid, |at| matrixed(laid, at)))
}

// A row that moves nothing, with what a hand holds over it, is closed where
// it is (Step::CloseInPlace): the bytes of its picture composited alone and
// laid as the row — rounded as a stored pixel is through a matrix or none,
// nothing past its own tiles on any side —, on the canvas, in a folder and
// in one closed through a chain, and cut into passes of one page, one tile
// and two levels the same.
#[test]
fn a_buffer_closed_as_a_row_that_moves_nothing_lays_its_picture_as_the_row() {
    let mut laying = held_over_a_row();
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let narrow = Budget { pages: 1, tiles: 1, levels: 2, ..rig().composite.widest() };
    let chains = held_chain(None, false);
    // Its own column of two; then the output's first tile alone, and its
    // last: the output's other tiles lie past it down and right, up and
    // left. Then the one right of the first — as far across as no tile is
    // down: a column asked as a row, or a row as a column, holds none of it.
    let one = |x0, y0| TileRect {
        x0,
        y0,
        columns: 1,
        rows: 1,
    };
    for over in [OWN, one(0, 0), one(1, 1), one(1, 0)] {
        let picture = laying.alone(&held(), over);
        let put = laying.laid(picture, over);
        for matrix in [Some(0), None] {
            let said = format!("{over:?} through {matrix:?}");
            let (closing, laid) = unmoved(over, matrix, put);
            let buffer = [&[Step::Open][..], &held(), &[closing]].concat();
            let by_hand = laying.widest(&[], &[base, laid], None);
            assert!(by_hand != laying.widest(&[], &[base], None), "{said}: it lays");
            let on_the_canvas = [&[base][..], &buffer].concat();
            assert!(laying.widest(&[], &on_the_canvas, None) == by_hand, "{said}");
            let cut = laying.composited(&[], &on_the_canvas, None, narrow);
            assert!(cut.expect("composite") == by_hand, "{said}: cut into passes");
            let folder = |rows: &[Step], closed: Step| [&[base, Step::Open][..], rows, &[closed]].concat();
            let plain = close(30000, MULTIPLY, None);
            let in_a_folder = laying.widest(&[], &folder(&[laid], plain), None);
            assert!(laying.widest(&[], &folder(&buffer, plain), None) == in_a_folder, "{said}: in a folder");
            let cut = laying.composited(&[], &folder(&buffer, plain), None, narrow);
            assert!(cut.expect("composite") == in_a_folder, "{said}: in a folder, cut into passes");
            let through = chained(close(WHOLE, NORMAL, None), 0);
            let in_a_chained = laying.widest(&chains, &folder(&[laid], through), None);
            assert!(laying.widest(&chains, &folder(&buffer, through), None) == in_a_chained, "{said}: under a chain");
        }
    }
}

// The walk makes no buffer for it, and none of its steps leaves the walk: a
// row in a pose keeps its buffer, as one opened on the buffer under it is
// still refused. Closed where it is, it names a matrix the plan has.
#[test]
fn a_buffer_closed_as_a_row_that_moves_nothing_takes_no_buffer_of_its_own() {
    let laying = held_over_a_row();
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let rig = rig();
    let widest = rig.composite.widest();
    let buffer = |open, closing| [&[base, open][..], &held(), &[closing]].concat();
    let walked = |steps: &[Step]| {
        let plan = laying.plan(&[], steps, None);
        let parts = parts_of(&plan, &TILES, Budget { together: u64::MAX, ..rig.composite.widest() });
        let (pages, _, steps, lent) = rig.composite.chained(rig.engine, &plan, &parts, widest)?;
        Some((pages.len() - laying.pages.len(), steps, lent.len()))
    };
    let (closing, _) = unmoved(OWN, Some(0), 0);
    let (pages, steps, lent) = walked(&buffer(Step::Open, closing)).expect("chained");
    assert_eq!((pages, lent, steps.len()), (0, 0, 5));
    let own = |step: &Step| matches!(*step, Step::CloseInPlace { over, matrix: Some(0), opacity: 45000, mode: SCREEN } if over == OWN);
    assert!(steps.last().is_some_and(own), "{:?}", steps.last());
    let in_place = [Step::Open, base, steps[4]];
    assert!(check_depth(&in_place, 1, 0, 1, 0).is_some());
    assert!(check_depth(&in_place, 1, 0, 0, 0).is_none());
    let posed = closed_as_a_row(Over::Tiles(OWN), pose("turn"));
    let (pages, steps, lent) = walked(&buffer(Step::Open, posed)).expect("chained");
    assert_eq!((pages, lent, steps.len()), (1, 1, 2));
    assert!(walked(&buffer(Step::OpenOpaque, closing)).is_none());
}

// A buffer closed where it is is walked on the output tiles where its
// close lays something, and its steps — the open, its rows, the close — on
// no other (super::spared): not past its row's own tiles, where even a row
// in it that reads a tile is let go of, nor on one of them where every row
// in it is dead and nothing else in it makes a pixel of none — a solid
// does, and a close through a matrix may, its own too. One a pass opens
// and another closes is walked everywhere, as it was laid.
#[test]
fn a_buffer_closed_where_it_is_is_walked_where_it_lays_something() {
    let laying = held_over_a_row();
    let base = row(0, (0, 0), WHOLE, NORMAL);
    // Live on the output's first tile alone, and on every one.
    let float = row(2, (0, 0), WHOLE, NORMAL);
    let picture = row(1, (0, 0), WHOLE, NORMAL);
    let closed = |matrix| Step::CloseInPlace { over: OWN, matrix, opacity: 45000, mode: SCREEN };
    let solid = Step::Solid { colour: 0xff20_4060, rect: [0, 0, 256, 256] };
    let walked = |steps: &[Step], pages_per_pass: usize| {
        let pages = laying.pages.len();
        let laid = super::lay(steps, &laying.sets, &TILES, pages, pages_per_pass).expect("lay");
        let batches = super::cut(&laid, pages_per_pass, 8).expect("cut");
        let spared = super::spared(&laid, &batches, &TILES);
        spared.into_iter().map(|each| each.live).collect::<Vec<_>>()
    };
    // The output's tiles: (0, 0), (1, 0), (0, 1), (1, 1) — OWN holds the
    // first and the third.
    let everywhere = vec![true; 4];
    let first = vec![true, false, false, false];
    let own = vec![true, false, true, false];
    assert_eq!(
        walked(&[base, Step::Open, float, closed(None)], 3),
        [everywhere.clone(), first.clone(), first.clone(), first.clone()],
        "where its rows are dead it is nothing",
    );
    assert_eq!(
        walked(&[base, Step::Open, picture, closed(None)], 3),
        [everywhere.clone(), own.clone(), own.clone(), own.clone()],
        "past its row's tiles it lays nothing, whatever reads one there",
    );
    assert_eq!(
        walked(&[base, Step::Open, solid, float, closed(None)], 3),
        [everywhere.clone(), own.clone(), own.clone(), first.clone(), own.clone()],
        "a solid makes a pixel of none",
    );
    assert_eq!(
        walked(&[base, Step::Open, float, closed(Some(0))], 3),
        [everywhere.clone(), own.clone(), first.clone(), own.clone()],
        "its matrix may make one",
    );
    let inner = [Step::Open, float, close(WHOLE, NORMAL, Some(0))];
    assert_eq!(
        walked(&[&[base, Step::Open][..], &inner, &[closed(None)]].concat(), 3),
        [everywhere.clone(), own.clone(), own.clone(), first.clone(), own.clone(), own.clone()],
        "a matrix in it may make one",
    );
    let inner = [Step::Open, float, close(WHOLE, NORMAL, None)];
    assert_eq!(
        walked(&[&[base, Step::Open][..], &inner, &[closed(None)]].concat(), 3),
        [everywhere.clone(), first.clone(), first.clone(), first.clone(), first.clone(), first.clone()],
        "a buffer in it is nothing where its rows are dead",
    );
    let inner = [Step::OpenCopy, float, Step::CloseMixed { share: 30000 }];
    assert_eq!(
        walked(&[&[base, Step::Open][..], &inner, &[closed(None)]].concat(), 3),
        [everywhere.clone(), first.clone(), first.clone(), first.clone(), first.clone(), first.clone()],
        "and so is one mixed with what it was opened on",
    );
    // A page a pass: the float's page starts a second pass inside it.
    assert_eq!(
        walked(&[base, Step::Open, float, closed(None)], 1),
        [everywhere.clone(), everywhere.clone(), first.clone(), everywhere.clone()],
        "cut into passes it is walked as it was laid",
    );
}

// What a buffer closed where it is holds besides rows is laid where its
// rows are dead too: a solid over the row's second tile, where nothing of
// its rows is, shows there as it does in its picture composited alone.
#[test]
fn a_buffer_closed_where_it_is_lays_what_is_in_it_where_its_rows_are_dead() {
    let mut laying = held_over_a_row();
    let base = row(0, (0, 0), WHOLE, NORMAL);
    // The float's one tile is the output's first; the solid is on the
    // second of the row's own, under it.
    let rows = [
        row(2, (0, 0), WHOLE, NORMAL),
        Step::Solid { colour: 0xc020_4060, rect: [16, 144, 100, 240] },
    ];
    let picture = laying.alone(&rows, OWN);
    let put = laying.laid(picture, OWN);
    let (closing, laid) = unmoved(OWN, None, put);
    let buffer = [&[base, Step::Open][..], &rows, &[closing]].concat();
    let by_hand = laying.widest(&[], &[base, laid], None);
    let plain = laying.widest(&[], &[base], None);
    let third = 2 * TILE_BYTES as usize..3 * TILE_BYTES as usize;
    assert!(by_hand[third.clone()] != plain[third], "the solid shows on the row's second tile");
    assert!(laying.widest(&[], &buffer, None) == by_hand);
}

// A buffer closed as a row names a matrix and a chain the plan has, and
// closes one that is open; one opened on the one under it, which holds
// what its steps alone do not lay, is refused.
#[test]
fn a_buffer_closed_as_a_row_is_checked_as_a_close() {
    let a_row = row(0, (0, 0), WHOLE, NORMAL);
    let closing = |over| closed_as_a_row(over, pose("turn"));
    let buffer = |over| [Step::Open, a_row, closing(over)];
    assert!(check_depth(&buffer(Over::Tiles(OWN)), 1, 0, 1, 0).is_some());
    assert!(check_depth(&buffer(Over::Tiles(OWN)), 1, 0, 0, 0).is_none());
    assert!(check_depth(&buffer(Over::Chain(1)), 1, 0, 1, 2).is_some());
    assert!(check_depth(&buffer(Over::Chain(1)), 1, 0, 1, 1).is_none());
    assert!(check_depth(&[a_row, closing(Over::Tiles(OWN))], 1, 0, 1, 0).is_none());
    let laying = held_over_a_row();
    let opened = |open| [open, a_row, closing(Over::Tiles(OWN))];
    let budget = rig().composite.widest();
    assert!(laying.composited(&[], &opened(Step::Open), None, budget).is_some());
    assert!(laying.composited(&[], &opened(Step::OpenOpaque), None, budget).is_none());
}

/// [`blurred`] over [`RECT`] — or where `tall` [`down`] over [`TALL`] —
/// held by `held` under the number it names, if any.
pub(super) fn held_chain<'a>(held: Option<(&'a HeldChains, u32)>, tall: bool) -> [Chained<'a>; 1] {
    let (ops, rect) = if tall { (down(), TALL) } else { (blurred(), RECT) };
    [Chained { ops, rect, held }]
}

// A chained row whose chain's hold keeps what it put over its rectangle is
// laid from that, not run: another row under the same number lays it too —
// until the hold lets it go, or the chain runs over another rectangle.
#[test]
fn a_held_row_lays_what_its_chain_put_while_its_hold_keeps_it() {
    let laying = Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1)), ((-1, 1), (2, 1))]);
    let held = HeldChains::default();
    let holding = |tall| held_chain(Some((&held, 7)), tall);
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let over = |set| [base, chained(row(set, (3, -2), 50000, MULTIPLY), 0)];
    let first = laying.widest(&holding(false), &over(1), None);
    assert!(first == laying.widest(&held_chain(None, false), &over(1), None), "a miss runs it");
    // What its chain put is one of the engine's spares, of six tiles or of
    // more where another test here left one (spares_tests has it to the
    // byte, on an engine of its own).
    assert!(held.bytes_of(7) >= 6 * TILE_BYTES);
    assert!(laying.widest(&holding(false), &over(2), None) == first, "what it put laid");
    let other = laying.widest(&held_chain(None, false), &over(2), None);
    assert!(other != first, "row 2 shows otherwise");
    held.let_go(7);
    assert_eq!(held.bytes_of(7), 0);
    assert!(laying.widest(&holding(false), &over(2), None) == other, "let go, it runs");
    let taller = laying.widest(&held_chain(None, true), &over(1), None);
    assert!(laying.widest(&holding(true), &over(1), None) == taller, "over another, it runs");
}

// A chained buffer whose chain's hold keeps what it put is laid from that,
// its steps — a clip among them — not walked: other rows in it under the
// same number lay it too.
#[test]
fn a_held_buffer_lays_what_its_chain_put_and_walks_none_of_its_steps() {
    let laying = Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1)), ((-1, 1), (2, 1))]);
    let held = HeldChains::default();
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let closing = chained(close(45000, SCREEN, Some(0)), 0);
    let buffer = |rows: &[Step]| [&[base, Step::Open][..], rows, &[closing]].concat();
    let rows = [
        row(1, (3, -2), 50000, NORMAL),
        Step::Open,
        row(2, (-5, 4), WHOLE, NORMAL),
        Step::OpenOpaque,
        row(1, (1, 1), WHOLE, MULTIPLY),
        Step::CloseAtop,
        close(40000, NORMAL, None),
    ];
    let other = [
        Step::Open,
        row(2, (1, 0), WHOLE, NORMAL),
        Step::OpenOpaque,
        row(1, (2, 2), WHOLE, MULTIPLY),
        Step::CloseAtop,
        close(WHOLE, NORMAL, None),
    ];
    let holding = held_chain(Some((&held, 3)), false);
    let first = laying.widest(&holding, &buffer(&rows), None);
    assert!(first == laying.widest(&held_chain(None, false), &buffer(&rows), None));
    assert!(laying.widest(&holding, &buffer(&other), None) == first, "what it put laid");
    assert!(laying.widest(&held_chain(None, false), &buffer(&other), None) != first);
}

// A buffer whose chain lays what it put against what it ran on is laid
// from its hold as any is: the hold keeps what the chain put, its mix
// with them (I-226 ②) — no tiles beside it.
#[test]
fn a_held_buffer_at_a_mix_lays_what_its_hold_keeps() {
    let laying = Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1)), ((-1, 1), (2, 1))]);
    let held = HeldChains::default();
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let closing = chained(close(45000, SCREEN, None), 0);
    let buffer = |rows: &[Step]| [&[base, Step::Open][..], rows, &[closing]].concat();
    let rows = [row(1, (3, -2), 50000, NORMAL), row(2, (-5, 4), 40000, MULTIPLY)];
    let other = [row(2, (1, 0), WHOLE, NORMAL)];
    let chains = |held| [Chained { ops: at_a_mix(blurred(), 20000), rect: RECT, held }];
    let first = laying.widest(&chains(Some((&held, 5))), &buffer(&rows), None);
    assert!(first == laying.widest(&chains(None), &buffer(&rows), None), "a miss runs it");
    assert!(laying.widest(&chains(Some((&held, 5))), &buffer(&other), None) == first, "laid");
    assert!(laying.widest(&chains(None), &buffer(&other), None) != first);
}

// 🚨A picture made ahead goes a chain at a time (card on-the-tablet-a-stroke-
// soon-after-another-waits-behind-a-blurred-cuts-frames): each run of the
// next one runs the first its hold keeps nothing of, innermost first, and no
// other — none that nothing asked for reaches, none that no hold keeps —,
// till none is left. The compose then lays what they put, as it lays it
// where it runs them all itself.
#[test]
fn chains_run_one_at_a_time_are_the_ones_a_compose_runs() {
    let laying = Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1)), ((-1, 1), (2, 1))]);
    let held = HeldChains::default();
    let far = (100 * TILE as i32, 0);
    let steps = [
        row(0, (0, 0), WHOLE, NORMAL),
        chained(row(2, (4, 1), 40000, NORMAL), 3),
        chained(row(1, far, WHOLE, NORMAL), 4),
        Step::Open,
        chained(row(1, (2, 1), 50000, NORMAL), 0),
        Step::Open,
        row(2, (-3, 0), WHOLE, SCREEN),
        chained(close(40000, MULTIPLY, None), 1),
        chained(close(50000, NORMAL, Some(0)), 2),
    ];
    fn chains(held: Option<&HeldChains>) -> Vec<Chained<'_>> {
        let chain = |ops, rect, id: Option<u32>| Chained { ops, rect, held: held.and_then(|held| Some((held, id?))) };
        vec![
            chain(blurred(), RECT, Some(1)),
            chain(down(), TALL, Some(2)),
            chain(across(), RECT, Some(3)),
            chain(blurred(), RECT, None),
            chain(blurred(), RECT, Some(4)),
        ]
    }
    let (composite, engine) = (&rig().composite, rig().engine);
    let holding = chains(Some(&held));
    let plan = laying.plan(&holding, &steps, None);
    let extent = [0, 0, 2 * TILE as i32, 2 * TILE as i32];
    let kept = || [1, 2, 3, 4].map(|id| held.bytes_of(id) > 0);
    let mut after = Vec::new();
    for _ in 0..4 {
        composite.run_a_chain(engine, &plan, extent, composite.widest()).expect("run");
        after.push(kept());
    }
    let [row, inner, outer] = [[true, false, false, false], [true, true, false, false], [true, true, true, false]];
    assert_eq!(after, [row, inner, outer, outer], "one each time, and none once none is left");
    let laid = laying.widest(&holding, &steps, None);
    assert!(laid == laying.widest(&chains(None), &steps, None), "the compose's own bytes");
    for id in [1, 2] {
        held.let_go(id);
    }
    composite.run_a_chain(engine, &plan, extent, composite.widest()).expect("run");
    assert_eq!(kept(), [false, false, true, false], "what is in one kept is laid by none");
}

// Two places far apart, each a run of its own for what it holds of chains no
// hold keeps: a chain at a time all the same — the first run's alone, and
// the other's the next time.
#[test]
fn chains_run_one_at_a_time_where_each_lies_in_a_run_of_its_own() {
    let laying = Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1)), ((-1, 1), (2, 1))]);
    let held = HeldChains::default();
    let (composite, engine) = (&rig().composite, rig().engine);
    let chain = |id: Option<u32>| Chained { ops: blurred(), rect: RECT, held: id.map(|id| (&held, id)) };
    let chains = [chain(Some(1)), chain(Some(2)), chain(None)];
    let far = (40 * TILE as i32, 0);
    let laid = |at, chain| chained(row(0, at, WHOLE, NORMAL), chain);
    // Three of no hold's in each, for a half to hold a quarter less.
    let steps = [(0, 0), far].into_iter().zip(0..).flat_map(|(at, held)| [held, 2, 2, 2].map(|chain| laid(at, chain)));
    let steps: Vec<_> = steps.collect();
    let plan = laying.plan(&chains, &steps, None);
    let extent = [0, 0, 42 * TILE as i32, TILE as i32];
    let budget = Budget { together: chains[0].holds(), ..composite.widest() };
    let tiles = super::kept::laid_on(&plan, extent).expect("tiles");
    let runs = super::runs_of(engine, &plan, &tiles, budget).expect("runs");
    let reached = |run: &super::parts::Run| run.parts.iter().filter(|part| part.is_some()).count();
    assert_eq!(runs.iter().map(reached).filter(|&many| many > 0).collect::<Vec<_>>(), [4, 4], "⛔premise");
    let kept = || [1, 2].iter().filter(|&&id| held.bytes_of(id) > 0).count();
    let after = [(); 3].map(|()| {
        composite.run_a_chain(engine, &plan, extent, budget).expect("run");
        kept()
    });
    assert_eq!(after, [1, 2, 2]);
}

// A step run apart in a chain under a hold that keeps what the chain put
// is met by none (Op::Held): the buffer is laid from the hold, the chain
// not run. Its hold keeping nothing of it, the run fails, and the hold
// keeps nothing after: no picture the step is missing from is laid, or
// kept — and what it kept of another rectangle is let go of, so the app
// meets the steps the next time.
#[test]
fn a_step_under_a_hold_is_laid_from_it_and_fails_where_the_hold_keeps_none() {
    let laying = Laying::new(&[((0, 0), (2, 2)), ((0, 0), (2, 1)), ((-1, 1), (2, 1))]);
    let held = HeldChains::default();
    let base = row(0, (0, 0), WHOLE, NORMAL);
    let closing = chained(close(45000, SCREEN, None), 0);
    let buffer = |rows: &[Step]| [&[base, Step::Open][..], rows, &[closing]].concat();
    let rows = [row(1, (3, -2), 50000, NORMAL), row(2, (-5, 4), 40000, MULTIPLY)];
    let chains = |ops, held| [Chained { ops, rect: RECT, held }];
    let stepped = || [blurred(), vec![Op::Held]].concat();
    let budget = rig().composite.widest();
    let unheld = laying.composited(&chains(stepped(), Some((&held, 6))), &buffer(&rows), None, budget);
    assert!(unheld.is_none(), "run, it fails");
    assert_eq!(held.bytes_of(6), 0, "and keeps nothing");
    let first = laying.widest(&chains(blurred(), Some((&held, 6))), &buffer(&rows), None);
    assert!(held.bytes_of(6) > 0, "⛔premise: the run without the step is kept");
    let laid = laying.widest(&chains(stepped(), Some((&held, 6))), &buffer(&rows), None);
    assert!(laid == first, "laid from the hold");
    let taller = [Chained { ops: [down(), vec![Op::Held]].concat(), rect: TALL, held: Some((&held, 6)) }];
    assert!(laying.composited(&taller, &buffer(&rows), None, budget).is_none(), "over another, it fails");
    assert_eq!(held.bytes_of(6), 0, "and lets go of what its hold kept");
}
