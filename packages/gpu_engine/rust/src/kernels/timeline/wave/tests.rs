//! The waveform pass on a real GPU, checked against the ledger and against
//! what the formula gives by hand — never against a CPU copy of it
//! (`kernels/mod.rs` has why). Each hand case writes its sums out.
//!
//! Most cases draw on 4 pixels a bucket — a frame a second, a bucket a
//! second, 4 pixels a frame (`view`) — so bucket b is strip pixels 4b to
//! 4b + 3, and on a lane 8 pixels across: its middle at 4 pixels (1024 in
//! q8), its reach 4 − 1 = 3 pixels (768).

use super::{WavePeaks, WaveTile, WaveView, chain_of, run_of};
use crate::device::{Engine, storage_texture};
use crate::testing::{assert_pinned, first_engine};

const RGBA: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8Unorm;
const BGRA: wgpu::TextureFormat = wgpu::TextureFormat::Bgra8Unorm;

const FULL: u16 = 65535;
const WHITE: u32 = 0xffff_ffff;

/// An RGBA word.
fn rgba(r: u32, g: u32, b: u32, a: u32) -> u32 {
    r | g << 8 | b << 16 | a << 24
}

/// 4 pixels a bucket, one lane 8 pixels across, white over clear.
fn view() -> WaveView {
    WaveView {
        along0: 0,
        vertical: false,
        frame_q8: 4 * 256,
        fps: (1, 1),
        buckets_per_second: 1,
        leading_frames: 0,
        across_q8: 8 * 256,
        gain_q16: 65536,
        rgba: WHITE,
        length: 1 << 20,
    }
}

/// `lanes` drawn as `view` shows them on a clear `width` x `height` tile
/// — None where the pass refuses them.
fn drawn(
    engine: &Engine,
    (width, height): (u32, u32),
    format: wgpu::TextureFormat,
    lanes: &[&[u16]],
    view: &WaveView,
) -> Option<Vec<u8>> {
    let peaks = WavePeaks::new(engine, lanes)?;
    let texture = storage_texture(engine.device(), width, height, format);
    WaveTile::new(engine).run(engine, &texture, &peaks, view)?;
    engine.read_texture(&texture)
}

/// The same over a tile every pixel of which is `ground`, an RGBA word.
fn drawn_over(
    engine: &Engine,
    (width, height): (u32, u32),
    format: wgpu::TextureFormat,
    ground: u32,
    lanes: &[&[u16]],
    view: &WaveView,
) -> Option<Vec<u8>> {
    let peaks = WavePeaks::new(engine, lanes)?;
    let size = wgpu::Extent3d {
        width,
        height,
        depth_or_array_layers: 1,
    };
    let texture = engine.device().create_texture(&wgpu::TextureDescriptor {
        label: Some("wave ground"),
        size,
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format,
        usage: wgpu::TextureUsages::STORAGE_BINDING
            | wgpu::TextureUsages::COPY_SRC
            | wgpu::TextureUsages::COPY_DST,
        view_formats: &[],
    });
    // The word's bytes as the format stores them.
    let [r, g, b, a] = ground.to_le_bytes();
    let texel = if format == BGRA { [b, g, r, a] } else { [r, g, b, a] };
    let bytes: Vec<u8> = (0..width * height).flat_map(|_| texel).collect();
    engine.queue.write_texture(
        texture.as_image_copy(),
        &bytes,
        wgpu::TexelCopyBufferLayout {
            offset: 0,
            bytes_per_row: Some(width * 4),
            rows_per_image: Some(height),
        },
        size,
    );
    WaveTile::new(engine).run(engine, &texture, &peaks, view)?;
    engine.read_texture(&texture)
}

/// One lane on an RGBA tile.
fn lane(engine: &Engine, size: (u32, u32), peaks: &[u16], view: &WaveView) -> Vec<u8> {
    drawn(engine, size, RGBA, &[peaks], view).expect("the pass draws the lane")
}

/// The pixel at (x, y) of a tile `width` across.
fn at(bytes: &[u8], width: u32, x: u32, y: u32) -> [u8; 4] {
    let i = ((y * width + x) * 4) as usize;
    [bytes[i], bytes[i + 1], bytes[i + 2], bytes[i + 3]]
}

/// Column `x`, top to bottom, of a tile `width` x `height`.
fn column(bytes: &[u8], (width, height): (u32, u32), x: u32) -> Vec<[u8; 4]> {
    (0..height).map(|y| at(bytes, width, x, y)).collect()
}

/// White as it lands over clear at `alpha`, stored straight: white, and
/// `alpha`. A q8 overlap o of a row gives it the 16-bit alpha (o·65535 +
/// 128) >> 8, stored as the byte (alpha + 128) / 257.
fn white(alpha: u8) -> [u8; 4] {
    [255, 255, 255, alpha]
}

const NONE: [u8; 4] = [0; 4];
const ALL: [u8; 4] = [255; 4];

/// A column of a lane 8 pixels across at full scale, half scale and none.
const FULL_COLUMN: [[u8; 4]; 8] = [NONE, ALL, ALL, ALL, ALL, ALL, ALL, NONE];
const HALF_COLUMN: [[u8; 4]; 8] =
    [NONE, NONE, [255, 255, 255, 128], ALL, ALL, [255, 255, 255, 128], NONE, NONE];
const NO_COLUMN: [[u8; 4]; 8] = [NONE; 8];

// Full scale reaches 3 pixels: (65535·768 + 32768) >> 16 = 768, the band
// [256, 1792] in q8 — rows 1 to 6 whole, rows 0 and 7 untouched, and the
// rows below the strip untouched too.
#[test]
fn a_full_peak_reaches_a_pixel_short_of_its_share() {
    let engine = first_engine();
    let bytes = lane(engine, (8, 12), &[FULL; 4], &view());
    for x in 0..8 {
        let mut expected = vec![NONE, ALL, ALL, ALL, ALL, ALL, ALL, NONE];
        expected.extend([NONE; 4]);
        assert_eq!(column(&bytes, (8, 12), x), expected, "column {x}");
    }
}

// A lane 56 pixels across reaches 28 − 1 = 27 pixels, 6912 in q8 —
// 0x1b00, past 4096 and with its 11th bit set, so `scaled` takes it in its
// two parts: 65535 · (6912 >> 12) = 65535 high, 65535 · 2816 + 32768 =
// 184579328 low, and (65535 >> 4) + ((15 << 12) + 184579328) >> 16 = 4095
// + 2817 = 6912 — the band [256, 14080], rows 1 to 54. Half scale: 32768
// high, 92307456 low, 2048 + 1408 = 3456 — [3712, 10624], rows 14 and 41
// by 128.
#[test]
fn a_wide_lane_reaches_as_far_as_a_narrow_one_does_for_its_share() {
    let engine = first_engine();
    let view = WaveView {
        across_q8: 56 * 256,
        ..view()
    };
    let full = lane(engine, (2, 56), &[FULL; 4], &view);
    let rows: Vec<[u8; 4]> = (0..56).map(|y| at(&full, 2, 1, y)).collect();
    let expected: Vec<[u8; 4]> = (0..56)
        .map(|y| if (1..55).contains(&y) { ALL } else { NONE })
        .collect();
    assert_eq!(rows, expected);
    let half = lane(engine, (2, 56), &[32768; 4], &view);
    let rows: Vec<[u8; 4]> = (0..56).map(|y| at(&half, 2, 1, y)).collect();
    let expected: Vec<[u8; 4]> = (0..56)
        .map(|y| match y {
            14 | 41 => white(128),
            15..41 => ALL,
            _ => NONE,
        })
        .collect();
    assert_eq!(rows, expected);
}

// Half scale: (32768·768 + 32768) >> 16 = 384, the band [640, 1408]: row 2
// [512, 768] overlaps it by 128 → (128·65535 + 128) >> 8 = 32768, a byte of
// (32768 + 128) / 257 = 128; row 5 the same, rows 3 and 4 whole.
#[test]
fn a_row_is_covered_by_how_much_of_it_the_band_overlaps() {
    let engine = first_engine();
    let bytes = lane(engine, (8, 8), &[32768; 4], &view());
    let expected = [NONE, NONE, white(128), ALL, ALL, white(128), NONE, NONE];
    assert_eq!(column(&bytes, (8, 8), 3), expected);
}

// On a lane 9 pixels across the middle is row 4's own middle, 1152. Silence
// reaches nothing, and nothing overlaps a band of none — no line through
// the middle.
#[test]
fn silence_draws_nothing() {
    let engine = first_engine();
    let view = WaveView {
        across_q8: 9 * 256,
        ..view()
    };
    assert!(lane(engine, (8, 9), &[0; 4], &view).iter().all(|&byte| byte == 0));
}

/// Each of `expected`'s columns in turn, of a tile as many wide and 8 high.
fn assert_columns(bytes: &[u8], expected: &[[[u8; 4]; 8]]) {
    let size = (expected.len() as u32, 8);
    for (x, expected) in (0..).zip(expected) {
        assert_eq!(column(bytes, size, x), expected, "column {x}");
    }
}

// A silent bucket, a loud one, one half as loud and a silent one: the sound
// starts on pixel 4, its own stretch's first, and ends on pixel 11 — none
// of it in the bucket before, nor in the one after.
#[test]
fn a_bucket_stands_over_its_own_stretch_and_no_other() {
    let engine = first_engine();
    let bytes = lane(engine, (16, 8), &[0, FULL, 32768, 0], &view());
    let mut expected = vec![NO_COLUMN; 4];
    expected.extend([FULL_COLUMN; 4]);
    expected.extend([HALF_COLUMN; 4]);
    expected.extend([NO_COLUMN; 4]);
    assert_columns(&bytes, &expected);
}

// Three buckets over two pixels: pixel 0 lies in buckets 0 and 1, pixel 1
// in 1 and 2 — bucket 1 is drawn in both, and 0 and 2 in one each.
#[test]
fn a_column_that_lies_in_two_buckets_shows_the_louder() {
    let engine = first_engine();
    let view = WaveView {
        frame_q8: 2 * 256,
        buckets_per_second: 3,
        ..view()
    };
    let shown = |peaks: [u16; 3]| lane(engine, (2, 8), &peaks, &view);
    assert_columns(&shown([FULL, 0, 0]), &[FULL_COLUMN, NO_COLUMN]);
    assert_columns(&shown([0, FULL, 0]), &[FULL_COLUMN, FULL_COLUMN]);
    assert_columns(&shown([0, 0, FULL]), &[NO_COLUMN, FULL_COLUMN]);
    assert_columns(&shown([FULL, 32768, 0]), &[FULL_COLUMN, HALF_COLUMN]);
}

// Four buckets are pixels 0 to 15: column 16 stands past the last and shows
// nothing.
#[test]
fn the_band_ends_where_the_last_bucket_does() {
    let engine = first_engine();
    let bytes = lane(engine, (20, 8), &[FULL; 4], &view());
    let mut expected = vec![FULL_COLUMN; 16];
    expected.extend([NO_COLUMN; 4]);
    assert_columns(&bytes, &expected);
}

// A frame of trim moves the band 4 pixels left; a frame before the file
// moves it 4 right, and the strip before the file shows nothing.
#[test]
fn the_trim_moves_the_band_along_the_strip() {
    let engine = first_engine();
    let peaks = [FULL, 32768, 0];
    let trimmed = lane(engine, (8, 8), &peaks, &WaveView { leading_frames: 1, ..view() });
    let mut expected = vec![HALF_COLUMN; 4];
    expected.extend([NO_COLUMN; 4]);
    assert_columns(&trimmed, &expected);
    let early = lane(engine, (12, 8), &peaks, &WaveView { leading_frames: -1, ..view() });
    let mut expected = vec![NO_COLUMN; 4];
    expected.extend([FULL_COLUMN; 4]);
    expected.extend([HALF_COLUMN; 4]);
    assert_columns(&early, &expected);
}

// A tile further along the strip is the same columns: its column 0 is the
// strip's column 5.
#[test]
fn a_tile_along_the_strip_shows_the_strip_where_it_stands() {
    let engine = first_engine();
    let view = WaveView { along0: 5, ..view() };
    let bytes = lane(engine, (4, 8), &[0, FULL, 32768, 0], &view);
    assert_columns(&bytes, &[FULL_COLUMN, FULL_COLUMN, FULL_COLUMN, HALF_COLUMN]);
}

#[test]
fn one_bucket_is_a_stretch_like_any() {
    let engine = first_engine();
    let mut expected = vec![FULL_COLUMN; 4];
    expected.extend([NO_COLUMN; 4]);
    assert_columns(&lane(engine, (8, 8), &[FULL], &view()), &expected);
}

// Seven buckets a pixel over 101 of them — every level of the chain but
// the last two with an odd one out (51, 26, 13, 7, 4, 2, 1): wherever the
// one loud bucket stands, its own column shows it and no other does.
#[test]
fn every_bucket_is_found_by_its_own_column_and_by_no_other() {
    let engine = first_engine();
    let view = WaveView {
        frame_q8: 256,
        buckets_per_second: 7,
        ..view()
    };
    for loud in 0..101 {
        let mut peaks = [0u16; 101];
        peaks[loud] = FULL;
        let mut expected = [NO_COLUMN; 16];
        expected[loud / 7] = FULL_COLUMN;
        let bytes = lane(engine, (16, 8), &peaks, &view);
        for (x, expected) in (0..).zip(&expected) {
            assert_eq!(&column(&bytes, (16, 8), x)[..], expected, "bucket {loud}, column {x}");
        }
    }
}

// Five buckets, then the most of them in twos — three, the last alone —,
// then two, then one.
#[test]
fn a_chain_takes_twice_its_buckets() {
    assert_eq!(chain_of(5), 5 + 3 + 2 + 1);
    assert_eq!(chain_of(1), 1);
    assert_eq!(chain_of(1 << 10), (1 << 11) - 1);
}

// A hundred buckets a pixel, bucket 100x the first of column x's: a peak
// near either end of a column's run (105, 290) and the first of one (400)
// are each found, and that one by no column before its own.
#[test]
fn a_column_over_many_buckets_finds_the_most_of_them() {
    let engine = first_engine();
    let view = WaveView {
        frame_q8: 256,
        buckets_per_second: 100,
        ..view()
    };
    let mut peaks = [0u16; 501];
    peaks[105] = FULL;
    peaks[290] = 32768;
    peaks[400] = FULL;
    let bytes = lane(engine, (6, 8), &peaks, &view);
    assert_columns(
        &bytes,
        &[NO_COLUMN, FULL_COLUMN, HALF_COLUMN, NO_COLUMN, FULL_COLUMN, NO_COLUMN],
    );
}

// Two lanes on 16 pixels: each a share of 8, middles 1024 and 3072, each
// reaching 768 at full scale. Full on top, half below: [2688, 3456] — rows
// 10 and 13 by 128.
#[test]
fn each_lane_has_its_own_share_across() {
    let engine = first_engine();
    let view = WaveView {
        across_q8: 16 * 256,
        ..view()
    };
    let bytes = drawn(engine, (4, 16), RGBA, &[&[FULL; 4], &[32768; 4]], &view).unwrap();
    let expected = [
        NONE, ALL, ALL, ALL, ALL, ALL, ALL, NONE,
        NONE, NONE, white(128), ALL, ALL, white(128), NONE, NONE,
    ];
    assert_eq!(column(&bytes, (4, 16), 2), expected);
}

// Half the gain is half the reach: (768·32768 + 32768) >> 16 = 384, so full
// scale draws as half scale does; a gain past 1 is held to 1.
#[test]
fn the_gain_is_drawn_into_the_band_and_held_to_one() {
    let engine = first_engine();
    let half = WaveView {
        gain_q16: 32768,
        ..view()
    };
    let bytes = lane(engine, (8, 8), &[FULL; 4], &half);
    let expected = [NONE, NONE, white(128), ALL, ALL, white(128), NONE, NONE];
    assert_eq!(column(&bytes, (8, 8), 3), expected);
    let loud = WaveView {
        gain_q16: 98304,
        ..view()
    };
    assert_eq!(
        lane(engine, (8, 8), &[FULL; 4], &loud),
        lane(engine, (8, 8), &[FULL; 4], &view()),
    );
}

// Running down, the strip is the tile turned: x across, y along.
#[test]
fn a_strip_running_down_is_the_same_band_turned() {
    let engine = first_engine();
    let peaks = [0, FULL, 0, 0, 32768, 0];
    let across = lane(engine, (12, 8), &peaks, &view());
    let down = lane(engine, (8, 12), &peaks, &WaveView { vertical: true, ..view() });
    for x in 0..12 {
        for y in 0..8 {
            assert_eq!(at(&across, 12, x, y), at(&down, 8, y, x), "({x}, {y})");
        }
    }
}

// The band is laid over what the tile holds by the normal composite: half
// white over opaque black is opaque grey, 128·257 + 0 over 32896 of
// weight — (65535·32896 + 32767) / 65535 → 32896, a byte of 128.
#[test]
fn the_band_is_laid_over_what_the_tile_holds() {
    let engine = first_engine();
    let view = WaveView {
        rgba: rgba(255, 255, 255, 128),
        ..view()
    };
    let black = rgba(0, 0, 0, 255);
    let bytes = drawn_over(engine, (1, 8), RGBA, black, &[&[FULL; 4]], &view).unwrap();
    assert_eq!(at(&bytes, 1, 0, 0), [0, 0, 0, 255]);
    assert_eq!(at(&bytes, 1, 0, 3), [128, 128, 128, 255]);
}

// A strip 4 pixels long from the tile's column 2, a frame into its sound: the
// sound goes on before it and after, but the band only where the strip is —
// the rest of the tile is what it held.
#[test]
fn a_column_past_either_end_of_the_strip_shows_what_the_tile_holds() {
    let engine = first_engine();
    let view = WaveView {
        along0: -2,
        length: 4,
        leading_frames: 1,
        ..view()
    };
    let black = rgba(0, 0, 0, 255);
    let bytes = drawn_over(engine, (8, 8), RGBA, black, &[&[FULL; 8]], &view).unwrap();
    let ground = vec![[0, 0, 0, 255]; 8];
    let band = vec![[0, 0, 0, 255], ALL, ALL, ALL, ALL, ALL, ALL, [0, 0, 0, 255]];
    for x in 0..8 {
        let expected = if (2..6).contains(&x) { &band } else { &ground };
        assert_eq!(&column(&bytes, (8, 8), x), expected, "column {x}");
    }
}

// 16 pixels a frame at 24000/1001 frames a second, 80 buckets a second:
// pixel e's edge stands at e·256·80·1001 / (4096·24000) = e·20500480 /
// 98304000 — pixel 99 at 20.65, 100 at 20.85, 101 at 21.06.
#[test]
fn a_columns_run_is_where_the_frame_rate_puts_it_exactly() {
    let view = WaveView {
        frame_q8: 16 * 256,
        fps: (24000, 1001),
        buckets_per_second: 80,
        ..view()
    };
    assert_eq!(run_of(&view, 1000, 99), [20, 21]);
    assert_eq!(run_of(&view, 1000, 100), [20, 22]);
    assert_eq!(run_of(&view, 1000, 0), [0, 1]);
    assert_eq!(run_of(&view, 21, 100), [20, 21], "held to the last bucket");
    assert_eq!(run_of(&view, 21, 101), [21, 21], "past the last bucket");
    let early = WaveView {
        leading_frames: -1,
        ..view
    };
    assert_eq!(run_of(&early, 1000, 15), [0, 0], "before the first");
    assert_eq!(run_of(&early, 1000, 16), [0, 1]);
    // An edge that falls on a bucket's is neither's before it nor after:
    // 300 of them a second, a frame at 24 is twelve and a half — pixel 31,
    // the last of frame 1, ends on bucket 25 exactly.
    let even = WaveView {
        fps: (24, 1),
        buckets_per_second: 300,
        ..view
    };
    assert_eq!(run_of(&even, 1000, 31), [24, 25]);
    assert_eq!(run_of(&even, 1000, 32), [25, 26]);
    let short = WaveView { length: 32, ..even };
    assert_eq!(run_of(&short, 1000, 31), [24, 25]);
    assert_eq!(run_of(&short, 1000, 32), [0, 0], "past the strip");
    assert_eq!(run_of(&short, 1000, -1), [0, 0], "before the strip");
}

#[test]
fn a_sound_or_a_view_the_pass_cannot_draw_is_refused() {
    let engine = first_engine();
    let peaks: &[u16] = &[FULL; 4];
    let refused = |lanes: &[&[u16]], view: WaveView| {
        drawn(engine, (4, 4), RGBA, lanes, &view).is_none()
    };
    assert!(refused(&[], view()), "no lane");
    assert!(refused(&[&[]], view()), "an empty lane");
    assert!(refused(&[peaks, &[FULL; 3]], view()), "lanes of two lengths");
    assert!(refused(&[peaks; 65], view()), "65 lanes");
    assert!(!refused(&[peaks; 64], WaveView { across_q8: 64 * 512, ..view() }));
    let views = [
        WaveView { frame_q8: 0, ..view() },
        WaveView { fps: (0, 1), ..view() },
        WaveView { fps: (1, 0), ..view() },
        WaveView { buckets_per_second: 0, ..view() },
        WaveView { across_q8: 0, ..view() },
        WaveView { across_q8: 1 << 24, ..view() },
        WaveView { gain_q16: -1, ..view() },
        WaveView { length: -1, ..view() },
    ];
    for view in views {
        assert!(refused(&[peaks], view), "{view:?}");
    }
    assert!(!refused(&[peaks], WaveView { across_q8: (1 << 24) - 1, ..view() }));
    assert!(!refused(&[peaks], WaveView { gain_q16: 0, ..view() }));
    assert!(!refused(&[peaks], WaveView { length: 0, ..view() }));
}

/// Two lanes of a sound's peaks at 23.976 frames a second with a trim, a
/// gain below 1 and a translucent colour over a grey row, on a 160 x 24
/// strip — or 24 x 160, running down.
fn mixed(engine: &Engine, format: wgpu::TextureFormat, vertical: bool) -> Vec<u8> {
    let left: Vec<u16> = (0..400u32).map(|i| ((i * 7919 + 13) % 65536) as u16).collect();
    let right: Vec<u16> = (0..400u32).map(|i| ((i * i * 31 + 5) % 65536) as u16).collect();
    let view = WaveView {
        along0: 37,
        vertical,
        frame_q8: 1536 + 77,
        fps: (24000, 1001),
        buckets_per_second: 80,
        leading_frames: 3,
        across_q8: 24 * 256 - 40,
        gain_q16: 52429,
        rgba: rgba(100, 180, 255, 200),
        length: 1 << 20,
    };
    let size = if vertical { (24, 160) } else { (160, 24) };
    let grey = rgba(30, 30, 34, 255);
    drawn_over(engine, size, format, grey, &[&left, &right], &view).unwrap()
}

#[test]
fn every_device_writes_the_pinned_bytes() {
    let engine = first_engine();
    assert_pinned("timeline/wave-160x24-mixed-rgba", &mixed(engine, RGBA, false));
    assert_pinned("timeline/wave-24x160-mixed-rgba", &mixed(engine, RGBA, true));
}

// The format moves where each channel sits, not what is stored.
#[test]
fn the_two_orders_differ_only_by_red_and_blue() {
    let engine = first_engine();
    let storable = engine
        .device()
        .features()
        .contains(wgpu::Features::BGRA8UNORM_STORAGE);
    assert!(storable, "this adapter cannot store to bgra8unorm");
    let swapped: Vec<u8> = mixed(engine, BGRA, false)
        .chunks_exact(4)
        .flat_map(|texel| [texel[2], texel[1], texel[0], texel[3]])
        .collect();
    assert_eq!(swapped, mixed(engine, RGBA, false));
}
