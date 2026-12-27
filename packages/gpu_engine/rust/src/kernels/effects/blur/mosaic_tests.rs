//! fx Mosaic on a real GPU, checked against the ledger and against its
//! blocks worked out by hand, in fractions of their own.

use std::sync::OnceLock;

use super::super::pictures::{Blurred, LEDGER_TILES, ONE_TILE, WHITE, pattern, tiles, white};
use super::super::{Hands, TileRect};
use super::{MOST_BLOCKS, Mosaic, Mosaics};
use crate::kernels::composite::TILE_TEXELS;
use crate::kernels::effects::tests::rgba;
use crate::kernels::shared::room;
use crate::testing::{assert_pinned, first_engine};

/// The tiles of `rect` holding `pixel`, as `mosaic` makes them in planes of
/// `room` bytes — `None` where it refused them.
fn blocked_in(rect: TileRect, mosaic: &Mosaic, pixel: impl Fn(i32, i32) -> u32, room: u64) -> Option<Blurred> {
    static KERNEL: OnceLock<Mosaics> = OnceLock::new();
    let engine = first_engine();
    let kernel = KERNEL.get_or_init(|| Mosaics::new(engine));
    let out = kernel.run_in(engine, (&tiles(engine, rect, pixel), rect, [Hands::Tiles; 2]), mosaic, room)?;
    Some(Blurred::read(engine, rect, &out))
}

fn blocked(rect: TileRect, mosaic: &Mosaic, pixel: impl Fn(i32, i32) -> u32) -> Option<Blurred> {
    blocked_in(rect, mosaic, pixel, room(first_engine()))
}

fn mosaic(paper: [i32; 4], blocks: [u32; 2]) -> Mosaic {
    Mosaic { paper, blocks, alone: false }
}

/// Two blocks of five pixels: the pixel they share is half of each, and lies
/// between them. Past the paper the blocks go on.
#[test]
fn a_pixel_two_blocks_share_is_mixed_of_both() {
    let paper = [40, 40, 45, 45];
    // White from 43 on: of the first block's 2.5 pixels none, of the
    // second's 2 of them — and from 47.5 on all.
    let lit = |x: i32, _| if x >= 43 { WHITE } else { 0 };
    let put = blocked(ONE_TILE, &mosaic(paper, [2, 1]), lit).expect("laid");
    // Four fifths of 255 is 204, half of that 102.
    assert_eq!(put.row(41, 37..52), white(&[0, 0, 0, 0, 0, 102, 204, 204, 255, 255, 255, 255, 255, 255, 255]));
    let down = |x: i32, y: i32| lit(y, x);
    let put = blocked(ONE_TILE, &mosaic(paper, [1, 2]), down).expect("laid");
    assert_eq!(put.column(41, 37..52), white(&[0, 0, 0, 0, 0, 102, 204, 204, 255, 255, 255, 255, 255, 255, 255]));
}

/// A sharp block is the colour of the pixel its middle lies in — of an even
/// many the one past it —; one of as many pixels as the paper is every pixel
/// as it was.
#[test]
fn a_sharp_block_is_the_pixel_its_middle_lies_in() {
    let paper = [0, 0, 100, 60];
    let shade = |x: i32, y: i32| rgba(x as u32, y as u32, 7, 255);
    let alone = Mosaic { alone: true, ..mosaic(paper, [4, 5]) };
    let put = blocked(ONE_TILE, &alone, shade).expect("laid");
    for (at, from) in [((0, 0), (12, 6)), ((24, 11), (12, 6)), ((25, 12), (37, 18)), ((99, 59), (87, 54))] {
        assert_eq!(put.at(at.0, at.1), shade(from.0, from.1), "{at:?}");
    }
    // 33.3 a block, their middles at 16.7, 50 and 83.3: the first shares 33
    // with the second.
    let put = blocked(ONE_TILE, &Mosaic { alone: true, ..mosaic(paper, [3, 60]) }, shade).expect("laid");
    assert_eq!([0, 32, 34, 65, 67].map(|x| put.at(x, 9)), [16, 16, 50, 50, 83].map(|x| shade(x, 9)));
    assert_eq!(put.at(33, 9), shade(39, 9), "a third of the first, two of the second");
    let every = blocked(ONE_TILE, &mosaic(paper, [100, 60]), pattern).expect("laid");
    for (x, y) in [(0, 0), (31, 17), (99, 59), (127, 127)] {
        let was = pattern(x, y);
        assert_eq!(every.at(x, y), if was >> 24 == 0 { 0 } else { was }, "({x}, {y})");
    }
}

/// Every pixel of a picture the mean of its blocks, whole ones and ones two
/// share, by each pixel's part of each — on papers that begin inside the
/// tiles, wider blocks than a run of threads and narrower than a pixel.
#[test]
fn a_block_is_the_mean_of_what_lies_in_it() {
    let rect = TileRect { x0: -1, y0: -1, columns: 3, rows: 2 };
    let grey = |x: i32, y: i32| rgba(pattern(x, y) & 255, 0, 0, 255);
    for (paper, blocks) in [([-70, -90, 230, 118], [7, 3]), ([5, -100, 105, 20], [160, 11])] {
        let put = blocked(rect, &mosaic(paper, blocks), grey).expect("laid");
        let part = |way: usize, p: i32, block: i32| {
            let (first, long) = (f64::from(paper[way]), f64::from(paper[way + 2] - paper[way]));
            let wide = long / f64::from(blocks[way]);
            let from = first + f64::from(block) * wide;
            ((f64::from(p) + 1.0).min(from + wide) - f64::from(p).max(from)).max(0.0)
        };
        let touching = |way: usize, p: i32| {
            let wide = f64::from(paper[way + 2] - paper[way]) / f64::from(blocks[way]);
            let at = f64::from(p - paper[way]) / wide;
            (at.floor() as i32 - 1..=(at + 1.0 / wide).floor() as i32 + 1)
                .filter(move |&block| part(way, p, block) > 0.0)
        };
        let mean = |column: i32, row: i32| {
            let (mut sum, mut whole) = (0.0, 0.0);
            for y in -128..128 {
                for x in -128..256 {
                    let share = part(0, x, column) * part(1, y, row);
                    sum += share * f64::from(grey(x, y) & 255);
                    whole += share;
                }
            }
            sum / whole
        };
        for (x, y) in [(20, -30), (60, -10), (101, 3)] {
            let mut want = 0.0;
            for row in touching(1, y) {
                for column in touching(0, x) {
                    want += part(0, x, column) * part(1, y, row) * mean(column, row);
                }
            }
            let got = f64::from(put.at(x, y) & 255);
            assert!((got - want).abs() < 0.6, "({x}, {y}) of {blocks:?}: {got}, {want}");
        }
    }
}

/// In bands as whole, byte for byte.
#[test]
fn a_mosaic_in_bands_is_the_whole_one() {
    let rect = TileRect { x0: -1, y0: -1, columns: 2, rows: 5 };
    let it = mosaic([-90, -60, 100, 470], [170, 31]);
    let whole = blocked(rect, &it, pattern).expect("laid").words;
    let narrow = (rect.tiles() * TILE_TEXELS * 4).max(it.planes(rect, [0, 60]));
    assert!(it.planes(rect, [-128, 512]) > narrow, "⛔premise: it goes in bands");
    assert!(blocked_in(rect, &it, pattern, narrow).expect("laid").words == whole);
}

#[test]
fn a_mosaic_of_no_blocks_or_no_paper_is_refused() {
    let paper = [0, 0, 100, 60];
    for (paper, blocks) in [
        (paper, [0, 3]),
        (paper, [3, 0]),
        (paper, [MOST_BLOCKS + 1, 3]),
        ([10, 0, 10, 60], [3, 3]),
        ([1 << 18, 0, (1 << 18) + 9, 60], [3, 3]),
    ] {
        assert!(blocked(ONE_TILE, &mosaic(paper, blocks), pattern).is_none(), "{paper:?} {blocks:?}");
    }
}

#[test]
fn every_device_lays_the_pinned_mosaic() {
    let paper = [-100, 10, 190, 200];
    let scenes = [
        mosaic(paper, [9, 14]),
        Mosaic { alone: true, ..mosaic(paper, [9, 14]) },
        mosaic(LEDGER_TILES.pixels(), [500, 2]),
    ];
    let bytes: Vec<u8> = scenes
        .iter()
        .flat_map(|mosaic| blocked(LEDGER_TILES, mosaic, pattern).expect("laid").words)
        .flat_map(|word| word.to_le_bytes())
        .collect();
    assert_pinned("effects/mosaic", &bytes);
}
