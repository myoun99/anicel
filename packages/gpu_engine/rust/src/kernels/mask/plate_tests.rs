//! A shape's picture on a real GPU, checked against what its outline gives
//! by hand and against the ledger — never against a CPU copy of it
//! (`kernels/mod.rs` has why).

use std::sync::OnceLock;

use super::{MaskPlate, MaskPlates, TileKind};
use crate::device::Engine;
use crate::kernels::composite::TILE;
use crate::kernels::effects::blur::TileRect;
use crate::kernels::mask::region::RegionMask;
use crate::testing::{assert_pinned, first_engine, read_buffer};

struct Rig {
    engine: &'static Engine,
    region: RegionMask,
    plates: MaskPlates,
}

/// One device and one compile for every test here (blend's tests have
/// why).
fn rig() -> &'static Rig {
    static RIG: OnceLock<Rig> = OnceLock::new();
    RIG.get_or_init(|| {
        let engine = first_engine();
        Rig { engine, region: RegionMask::new(engine), plates: MaskPlates::new(engine) }
    })
}

/// Four tiles by three about the canvas's corner: what every shape here is
/// asked over.
const GRID: TileRect = TileRect { x0: -1, y0: -1, columns: 4, rows: 3 };

fn plate(ring: &[[f64; 2]], expansion: i32) -> Option<MaskPlate> {
    MaskPlate::laid(ring, expansion, GRID)
}

fn rect(left: f64, top: f64, right: f64, bottom: f64) -> [[f64; 2]; 4] {
    [[left, top], [right, top], [right, bottom], [left, bottom]]
}

/// A shape's picture read back: the tiles made, and what the others hold.
struct Drawn {
    plate: MaskPlate,
    made: Vec<usize>,
    bytes: Vec<u8>,
}

impl Drawn {
    fn of(plate: MaskPlate) -> Self {
        let Rig { engine, region, plates } = rig();
        let made: Vec<usize> = (0..plate.kinds.len()).filter(|&at| plate.kinds[at] == TileKind::Part).collect();
        if made.is_empty() {
            return Drawn { plate, made, bytes: Vec::new() };
        }
        let out = plates.drawn(engine, region, &plate.pass_over(&made)).expect("drawn");
        let bytes = read_buffer(engine, &out);
        Drawn { plate, made, bytes }
    }

    /// The straight pixel at (x, y) of the canvas, whatever its tile holds.
    fn at(&self, x: i32, y: i32) -> [u8; 4] {
        let TileRect { x0, y0, columns, rows } = self.plate.rect;
        let side = TILE as i32;
        let (column, row) = (x.div_euclid(side) - x0, y.div_euclid(side) - y0);
        if !(0..columns as i32).contains(&column) || !(0..rows as i32).contains(&row) {
            return [0; 4];
        }
        let index = (row as u32 * columns + column as u32) as usize;
        match self.plate.kinds[index] {
            TileKind::Nothing => [0; 4],
            TileKind::Whole => [255; 4],
            TileKind::Part => {
                let tile = self.made.iter().position(|&at| at == index).expect("made");
                let (across, down) = (x.rem_euclid(side) as usize, y.rem_euclid(side) as usize);
                let pixel = (tile * (TILE * TILE) as usize + down * TILE as usize + across) * 4;
                self.bytes[pixel..pixel + 4].try_into().expect("a pixel")
            }
        }
    }

    /// How much of the pixel at (x, y) is covered, of 255.
    fn covers(&self, x: i32, y: i32) -> u8 {
        self.at(x, y)[3]
    }
}

fn drawn(ring: &[[f64; 2]], expansion: i32) -> Drawn {
    Drawn::of(plate(ring, expansion).expect("a shape on the grid"))
}

#[test]
fn a_box_on_the_pixels_edges_covers_its_pixels_and_no_other() {
    let drawn = drawn(&rect(-20.0, 10.0, 150.0, 140.0), 0);
    for y in 5..145 {
        for x in -25..155 {
            let inside = (-20..150).contains(&x) && (10..140).contains(&y);
            let expected = if inside { [255; 4] } else { [0; 4] };
            assert_eq!(drawn.at(x, y), expected, "({x}, {y})");
        }
    }
}

#[test]
fn an_edge_through_a_pixel_covers_the_share_of_it_inside() {
    // The left edge a quarter into pixel 10, the right one half into 50.
    let drawn = drawn(&rect(10.25, 20.0, 50.5, 60.0), 0);
    assert_eq!(drawn.covers(9, 40), 0);
    // 192 of 256 and 128 of 256, of 255.
    assert_eq!(drawn.covers(10, 40), 191);
    assert_eq!(drawn.covers(11, 40), 255);
    assert_eq!(drawn.covers(50, 40), 128);
    assert_eq!(drawn.covers(51, 40), 0);
    // White whatever the share, and nothing where none is.
    assert_eq!(drawn.at(10, 40), [255, 255, 255, 191]);
    assert_eq!(drawn.at(9, 40), [0; 4]);
}

#[test]
fn a_moved_outline_is_as_far_out_as_it_is_moved_and_round_at_its_corners() {
    let out = drawn(&rect(40.0, 40.0, 90.0, 90.0), 10 * 256);
    assert_eq!([out.covers(29, 60), out.covers(30, 60)], [0, 255]);
    assert_eq!([out.covers(99, 60), out.covers(100, 60)], [255, 0]);
    // The corner's circle of ten pixels about (40, 40): the pixel whose
    // middle is (−7.5, −7.5) from it lies 10.6 away, past half a pixel out;
    // the one at (−6.5, −6.5) 9.19, in by more than half.
    assert_eq!([out.covers(32, 32), out.covers(33, 33)], [0, 255]);
    // And (−9.5, −1.5): 9.6177 → 0.3823 in and half a pixel more, 226 of
    // 256 as 256ths round it.
    assert_eq!(out.covers(30, 38), 225);

    let in_ = drawn(&rect(40.0, 40.0, 90.0, 90.0), -10 * 256);
    assert_eq!([in_.covers(49, 60), in_.covers(50, 60)], [0, 255]);
    // Moved in, a corner stays a corner.
    assert_eq!([in_.covers(50, 50), in_.covers(49, 50)], [255, 0]);
}

#[test]
fn a_part_of_a_pixel_moves_an_outline_as_far() {
    let drawn = drawn(&rect(40.0, 40.0, 90.0, 90.0), 64);
    assert_eq!(drawn.covers(39, 60), 64);
    assert_eq!(drawn.covers(40, 60), 255);
}

#[test]
fn a_ring_that_crosses_itself_is_out_where_it_goes_round_twice() {
    // A five-pointed star drawn in one stroke: its middle pentagon is gone
    // round twice, its points once.
    let point = |k: u32| {
        let turn = f64::from(k * 2 % 5) * std::f64::consts::TAU / 5.0;
        [64.0 + 50.0 * turn.sin(), 64.0 - 50.0 * turn.cos()]
    };
    let ring: Vec<[f64; 2]> = (0..5).map(point).collect();
    let drawn = drawn(&ring, 0);
    assert_eq!(drawn.covers(64, 64), 0, "the middle, gone round twice");
    assert_eq!(drawn.covers(64, 30), 255, "its top point");
}

#[test]
fn only_the_tiles_an_outline_passes_through_are_made() {
    use TileKind::{Nothing, Part, Whole};
    // From a pixel into the first column to past the last.
    let wide = plate(&rect(-127.0, -300.0, 700.0, 300.0), 0).expect("a shape");
    assert_eq!(wide.rect, GRID);
    assert_eq!(wide.kinds, [Part, Whole, Whole, Whole].repeat(3));

    // An outline round a tile and two pixels past it, its middle out: a
    // ring's hole is nothing, and nothing is made of it — till it is moved
    // out far enough to come into it.
    let frame: Vec<[f64; 2]> = [rect(-100.0, -100.0, 350.0, 230.0), rect(-2.0, -2.0, 130.0, 130.0)].concat();
    let kind = |expansion: i32| plate(&frame, expansion).expect("a frame").kinds[5];
    assert_eq!([kind(0), kind(256), kind(512)], [Nothing, Part, Part]);
    // Moved out past its middle, all of it is in.
    assert_eq!(kind(200 * 256), Whole);

    // A tile in a shape whose outline stays a pixel off it is white whole
    // till the outline is moved in to it, and nothing once it is past it.
    let held = |expansion: i32| {
        let plate = plate(&rect(-2.0, -2.0, 130.0, 130.0), expansion)?;
        Some(plate.kinds[plate.rect.index_of(0, 0)?])
    };
    assert_eq!([held(0), held(-3 * 256), held(-200 * 256)], [Some(Whole), Some(Part), None]);
}

#[test]
fn a_shape_off_the_tiles_asked_or_of_no_area_is_none() {
    assert!(plate(&rect(900.0, 0.0, 950.0, 40.0), 0).is_none(), "past the last column");
    assert!(plate(&rect(0.0, -900.0, 50.0, -400.0), 0).is_none(), "above the first row");
    assert!(plate(&[[5.0, 5.0]; 4], 0).is_none(), "one point");
    assert!(plate(&[], 0).is_none());
    assert!(plate(&[[f64::NAN, 0.0], [5.0, 5.0], [0.0, 5.0]], 0).is_none());
    // Moved in by more than it holds.
    let gone = drawn_or_nothing(&rect(40.0, 40.0, 50.0, 50.0), -20 * 256);
    assert!((30..60).all(|y| (30..60).all(|x| gone.covers(x, y) == 0)));
    // The last pixel short of the first tile asked still moves into it.
    let moved = drawn(&rect(-300.0, 0.0, -138.0, 40.0), 20 * 256);
    assert_eq!([moved.covers(-128, 20), moved.covers(-119, 20), moved.covers(-118, 20)], [255, 255, 0]);
}

/// [`drawn`], or a picture of nothing where no tile of it is kept.
fn drawn_or_nothing(ring: &[[f64; 2]], expansion: i32) -> Drawn {
    plate(ring, expansion).map_or_else(
        || Drawn {
            plate: MaskPlate { kinds: Vec::new(), edges: Vec::new(), ring: Vec::new(), expansion, rect: TileRect { columns: 0, rows: 0, ..GRID } },
            made: Vec::new(),
            bytes: Vec::new(),
        },
        Drawn::of,
    )
}

#[test]
fn a_point_past_the_reach_is_read_at_it() {
    let drawn = drawn(&rect(-1.0e9, 10.0, 64.0, 1.0e9), 0);
    assert_eq!([drawn.covers(-128, 200), drawn.covers(63, 10), drawn.covers(64, 10), drawn.covers(0, 9)], [255, 255, 0, 0]);
}

#[test]
fn one_ring_is_one_picture_whatever_tiles_are_asked_of_it() {
    // An ellipse of 200 pieces over every tile, moved out 3.5: each tile
    // alone, made of the grid's, is the tile made with the rest.
    let ring = ellipse([120.0, 60.0], [190.0, 95.0], 200);
    let whole = drawn(&ring, 896);
    let mut made = 0;
    for down in 0..3i32 {
        for across in 0..4i32 {
            let one = TileRect { x0: across - 1, y0: down - 1, columns: 1, rows: 1 };
            let Some(alone) = MaskPlate::laid(&ring, 896, one).map(Drawn::of) else {
                continue;
            };
            made += alone.made.len();
            for y in (0..TILE as i32).step_by(3) {
                for x in (0..TILE as i32).step_by(3) {
                    let at = (one.x0 * TILE as i32 + x, one.y0 * TILE as i32 + y);
                    assert_eq!(alone.at(at.0, at.1), whole.at(at.0, at.1), "{at:?}");
                }
            }
        }
    }
    assert!(made > 4, "LIVENESS: the outline passes through more than four tiles");
}

fn ellipse([x, y]: [f64; 2], [across, down]: [f64; 2], pieces: u32) -> Vec<[f64; 2]> {
    (0..pieces)
        .map(|k| f64::from(k) * std::f64::consts::TAU / f64::from(pieces))
        .map(|turn| [x + across * turn.cos(), y + down * turn.sin()])
        .collect()
}

// ---- The ledger ----

#[test]
fn every_device_draws_the_pinned_shape() {
    // Points by hand, no machine's sine: a ring that crosses itself, moved
    // out by a part of a pixel.
    let ring = [[-40.3, 12.7], [180.6, -33.1], [90.25, 160.4], [33.3, -60.9], [210.0, 121.5], [-90.8, 100.2]];
    let drawn = drawn(&ring, 613);
    assert!(drawn.bytes.chunks_exact(4).any(|pixel| pixel[3] != 0 && pixel[3] != 255));
    assert_pinned("mask/plate", &drawn.bytes);
}
