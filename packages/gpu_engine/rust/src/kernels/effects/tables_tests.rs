//! The channel tables on a real GPU, checked against what is worked out by
//! hand from tables.wgsl's head — never against a CPU copy of the formula
//! (`kernels/mod.rs` has why; the one the app's eyedropper keeps is held
//! against this kernel on the app's side). The tables are the app's to
//! make; these are made to put one question each.

use std::sync::OnceLock;

use super::tests::run_cases;
use super::{TABLES_WGSL, TABLES_WORDS};
use crate::kernels::blend::BLEND_WGSL;
use crate::kernels::composite::tests::mix;
use crate::kernels::shared::{ISQRT_WGSL, pipeline};
use crate::testing::{assert_pinned, first_engine};

type Pixel = [u32; 4];

const FULL: u32 = 65535;

/// A table that gives each byte back, on the 16-bit scale.
fn same(byte: u32) -> u32 {
    byte * 257
}

/// Four tables' words: each entry what its channel's function makes of the
/// byte it is for.
pub(crate) fn tables(channels: [fn(u32) -> u32; 4]) -> Box<[u32; TABLES_WORDS]> {
    let mut words = Box::new([0; TABLES_WORDS]);
    for (at, word) in words.iter_mut().enumerate() {
        let (channel, byte) = (channels[at / 128], (at % 128) as u32 * 2);
        *word = channel(byte) | (channel(byte + 1) << 16);
    }
    words
}

/// The tables' cases, compiled once for the whole test process.
fn compiled() -> &'static wgpu::ComputePipeline {
    static PIPELINE: OnceLock<wgpu::ComputePipeline> = OnceLock::new();
    PIPELINE.get_or_init(|| {
        let sources = [ISQRT_WGSL, BLEND_WGSL, TABLES_WGSL, include_str!("tables_cases.wgsl")];
        pipeline(first_engine(), &sources, "run_tables")
    })
}

/// Each pixel through `channels`' tables on the GPU, shown where it is
/// clear or not, and the pixels that came out.
fn through(channels: [fn(u32) -> u32; 4], cases: &[(Pixel, bool)]) -> Vec<Pixel> {
    counted(false, channels, cases)
}

/// [`through`], a colour counted in `whole` bytes or not.
fn counted(whole: bool, channels: [fn(u32) -> u32; 4], cases: &[(Pixel, bool)]) -> Vec<Pixel> {
    let words: Vec<u32> = cases
        .iter()
        .flat_map(|&([r, g, b, a], shows)| [r | (g << 16), b | (a << 16), u32::from(shows) | u32::from(whole) << 1])
        .collect();
    run_cases(compiled(), &tables(channels)[..], &words, cases.len() * 2)
        .chunks_exact(2)
        .map(|pair| [pair[0] & 0xffff, pair[0] >> 16, pair[1] & 0xffff, pair[1] >> 16])
        .collect()
}

/// Every byte of each channel comes out as its own table's entry for it,
/// and no other table's.
#[test]
fn a_byte_is_its_own_channel_s_entry() {
    let channels: [fn(u32) -> u32; 4] = [|c| FULL - c * 257, |c| c * c, |c| c * 256 + 7, |c| (c + 1) * 256 - 1];
    let cases: Vec<(Pixel, bool)> = (0..256u32)
        .map(|c| ([c * 257, (255 - c) * 257, (c ^ 85) * 257, (c ^ 170) * 257], true))
        .collect();
    for ((pixel, _), got) in cases.iter().zip(through(channels, &cases)) {
        let byte = pixel.map(|c| c / 257);
        let colour = |c: u32| if byte[3] == 0 { 0 } else { c };
        let want = [
            channels[0](colour(byte[0])),
            channels[1](colour(byte[1])),
            channels[2](colour(byte[2])),
            channels[3](byte[3]),
        ];
        assert_eq!(got, want, "{pixel:?}");
    }
}

/// Between two bytes a value is as far between their entries, to the
/// nearest: every value of the 16-bit scale gives itself back through the
/// table that gives bytes back; and 100 of the 257 from byte 1's 300 to
/// byte 2's 1000 is 572.37, 200 of them 844.75.
#[test]
fn a_value_between_two_bytes_lies_between_their_entries() {
    let every: Vec<(Pixel, bool)> = (0..=FULL).map(|v| ([v, FULL - v, v, FULL], true)).collect();
    for ((pixel, _), got) in every.iter().zip(through([same; 4], &every)) {
        assert_eq!(got, *pixel);
    }
    let steep: fn(u32) -> u32 = |c| [0, 300, 1000][c.min(2) as usize];
    let got = through([steep, steep, same, steep], &[([357, 457, 1, 457], true)]);
    assert_eq!(got, [[572, 845, 1, 845]]);
}

/// Counted in whole bytes a colour is the entry of the byte it is nearest —
/// 128 of the 257 past byte 1 its own still, 129 byte 2's, and what is
/// barely under white white's —, and an alpha lies between two as ever.
#[test]
fn a_colour_in_whole_bytes_is_its_nearest_s_entry() {
    let steep: fn(u32) -> u32 = |c| [0, 300, 1000][c.min(2) as usize];
    let cases = [([385, 386, FULL - 128, 457], true), ([257, 128, FULL - 129, FULL], true)];
    let got = counted(true, [steep, steep, same, steep], &cases);
    assert_eq!(got, [[300, 1000, FULL, 845], [300, 0, FULL - 257, 1000]]);
}

/// A clear pixel is black before it is made to show, whatever its bytes
/// hold, and shows as the tables make a black of no alpha — but not where
/// it is not to. One that is barely there is no clear one.
#[test]
fn a_clear_pixel_is_black_and_shows_where_it_may() {
    let channels: [fn(u32) -> u32; 4] = [|c| 1000 + c, |c| 2000 + c, |c| 3000 + c, |c| 4000 + c * 200];
    let clear = [FULL, 300, 7, 0];
    let barely = [FULL, 257, 0, 257];
    let got = through(channels, &[(clear, true), (clear, false), (barely, false)]);
    assert_eq!(got, [[1000, 2000, 3000, 4000], [0; 4], [1255, 2001, 3000, 4200]]);
}

/// Tables of no even steps over a hashed picture: the ledger's.
#[test]
fn every_device_runs_the_pinned_tables() {
    let channels: [fn(u32) -> u32; 4] = [|c| mix(c) & 0xffff, |c| c * c, |c| FULL - c * c, |c| mix(c ^ 0x55) >> 16];
    let cases: Vec<(Pixel, bool)> = (0..128 * 128)
        .map(|at| {
            let (low, high) = (mix(at ^ 0x3c6e_f372), mix(at ^ 0xa54f_f53a));
            ([low & 0xffff, low >> 16, high & 0xffff, high >> 16], at & 1 == 0)
        })
        .collect();
    let bytes: Vec<u8> = through(channels, &cases)
        .iter()
        .flatten()
        .flat_map(|&channel| (channel as u16).to_le_bytes())
        .collect();
    assert_pinned("effects/channel-tables", &bytes);
}
