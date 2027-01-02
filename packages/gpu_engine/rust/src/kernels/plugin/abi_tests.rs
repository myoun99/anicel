//! The plugin's C ABI: what the app hands it reaches the plugin as the
//! words prelude.wgsl names, and what the plugin draws over a chain's
//! tiles comes back on them at the app's place. The device's run against
//! the CPU's is tests.rs's.

use std::sync::mpsc;
use std::time::Duration;
use crate::told::Listener;

use super::abi::{
    Asked, CHANNELS, FIXED, WHOLE, gpu_engine_plugin_free, gpu_engine_plugin_made_free, gpu_engine_plugin_made_land,
    gpu_engine_plugin_open, gpu_engine_plugin_reach, gpu_engine_plugin_reads_anicel,
    gpu_engine_plugin_reads_the_moment, gpu_engine_plugin_render_read_unwaited,
};
use super::{Plugin, PluginMade};
use super::tests::hashed;
use crate::kernels::chain::tests::put_over;
use crate::kernels::chain::{ChainRead, Kept, each_pixel, picture_bytes};
use crate::kernels::composite::{Lent, TILE, TILE_BYTES, TileAt};
use crate::kernels::effects::blur::{Hands, TileRect};
use crate::kernels::pool::Pool;
use crate::kernels::pool::folded_tests::{has_told, numbered, told, told_within};
use crate::kernels::shared::{le_bytes, le_words};
use crate::testing::{first_engine, last_error, read_buffer};

const INVERT: &str = fx_wgsl::sources::INVERT.wgsl;
const BLUR: &str = fx_wgsl::sources::BLUR.wgsl;
const LAYER: &str = fx_wgsl::sources::LAYER.wgsl;
const ENDLESS: &str = fx_wgsl::sources::ENDLESS;
const FLOAT: &str = fx_wgsl::sources::FLOAT;

/// Writes what it is handed along its row from its left, a word in two
/// pixels — its low half, then its high, in red and green, opaque: a pixel
/// no alpha shows is laid clear — the moment's four, the paper's size, then
/// each value's four words.
const PROBE: &str = r"
@compute @workgroup_size(16, 1)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  let i = i32(at.x) / 2;
  var word = 0;
  switch i {
    case 0: { word = anicel_frame(); }
    case 1: { word = anicel_time(); }
    case 2: { word = anicel_rate(); }
    case 3: { word = anicel_scale(); }
    case 4: { word = anicel_size().x; }
    case 5: { word = anicel_size().y; }
    default: { word = anicel_value((i - 6) / 4, (i - 6) % 4); }
  }
  let bits = bitcast<u32>(word);
  let half = select(bits & 0xffffu, bits >> 16u, at.x % 2u == 1u);
  anicel_out(half | 0xff000000u);
}

fn anicel_reach() -> u32 {
  return 0u;
}
";

/// Reaches as far as value 0 says, across to its left and down to its
/// bottom, and as far as the paper is wide and high to the others.
const SIDED: &str = r"
@compute @workgroup_size(16, 1)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  anicel_out(0u);
}

fn anicel_reach() -> vec4<u32> {
  let size = vec2<u32>(anicel_size());
  return vec4<u32>(u32(anicel_value(0, 0)), size.y, size.x, u32(anicel_value(0, 1)));
}
";

/// Writes every other pixel of its row, from its left, and leaves the rest.
const EVERY_OTHER: &str = r"
@compute @workgroup_size(16, 1)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  if (at.x % 2u == 0u) {
    anicel_out(0xffffffffu);
  }
}

fn anicel_reach() -> u32 {
  return 0u;
}
";

/// Reaches as far as value 0 says, a turn of its loop a pixel.
const COUNTED_REACH: &str = r"
@compute @workgroup_size(16, 16)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  anicel_out(0u);
}

fn anicel_reach() -> u32 {
  var reach = 0u;
  for (var turn = 0; turn < anicel_value(0, 0); turn++) {
    reach += 1u;
  }
  return reach;
}
";

/// A moment — frame 7, 1.25 s, 24 frames a second, half scale — on a paper
/// 640 by 360.
const MOMENT: [f64; 6] = [7.0, 1.25, 24.0, 0.5, 640.0, 360.0];

/// More than any of these plugins spends.
const PLENTY: u32 = 1 << 30;

/// What a run that told it failed is answered with ([`Opened::ran`]):
/// a body handed over unwaited tells only whether it worked.
const FAILED: &str = "told it failed";

/// As long as a telling is waited for before its test fails.
const LONG: Duration = Duration::from_secs(120);

/// A plugin opened through the ABI, freed when dropped.
struct Opened(*mut Plugin);

impl Opened {
    fn new(source: &[u8], cut: bool) -> Result<Self, String> {
        // SAFETY: the engine is live; `source` holds its length.
        let plugin = unsafe { gpu_engine_plugin_open(first_engine(), source.as_ptr(), source.len(), cut) };
        if plugin.is_null() { Err(last_error()) } else { Ok(Opened(plugin)) }
    }

    fn of(source: &str) -> Self {
        Opened::new(source.as_bytes(), true).expect("the fixture opens")
    }

    /// [`Self::ran_then`], nothing done between.
    #[allow(clippy::too_many_arguments)]
    fn ran(
        &self,
        read: &ChainRead,
        picture: [i32; 4],
        at: [i32; 2],
        values: &[f64],
        kinds: &[u32],
        share: u32,
        since: Option<([i32; 4], u32)>,
    ) -> Result<(*mut PluginMade, [i32; 4], u32), String> {
        self.ran_then(read, picture, at, values, kinds, share, since, (0, |_| ()))
    }

    /// Its run over `read` at `picture` — handed over with no wait
    /// ([`gpu_engine_plugin_render_read_unwaited`]), `between` done with
    /// the number it is told by, and waited for here —, `since` the tiles
    /// changed since a run that read as far as it says, and the word that
    /// says whether it is given up: what it made, its
    /// caller's to free, and the rect and far it wrote; or the last error
    /// where it was refused as it was asked, and [`FAILED`] where it told
    /// it failed.
    #[allow(clippy::too_many_arguments)]
    fn ran_then(
        &self,
        read: &ChainRead,
        picture: [i32; 4],
        at: [i32; 2],
        values: &[f64],
        kinds: &[u32],
        share: u32,
        since: Option<([i32; 4], u32)>,
        (given_up, between): (u32, impl FnOnce(u64)),
    ) -> Result<(*mut PluginMade, [i32; 4], u32), String> {
        let (mut rect, mut far, mut made) = ([0; 4], u32::MAX, std::ptr::null_mut());
        let (changed, far_before) = since.as_ref().map_or((std::ptr::null(), 0), |(changed, far)| (changed.as_ptr(), *far));
        let number = numbered();
        // SAFETY: each holds what its count says and lives till it is
        // told, the engine is live and the plugin was opened on it.
        let handed = unsafe {
            gpu_engine_plugin_render_read_unwaited(
                self.0,
                first_engine(),
                read,
                picture.as_ptr(),
                at.as_ptr(),
                values.as_ptr(),
                kinds.as_ptr(),
                kinds.len(),
                MOMENT.as_ptr(),
                share,
                changed,
                far_before,
                &given_up,
                rect.as_mut_ptr(),
                &mut far,
                &mut made,
                Listener::of(told),
                number,
            )
        };
        if !handed {
            return Err(last_error());
        }
        between(number);
        match told_within(number, LONG).expect("it told") {
            true => Ok((made, rect, far)),
            false => Err(FAILED.into()),
        }
    }

    fn reach(&self, values: &[f64], kinds: &[u32], share: u32) -> Result<[u32; 4], String> {
        let mut reach = [u32::MAX; 4];
        // SAFETY: each holds what its count says, `reach` its four.
        let said = unsafe {
            gpu_engine_plugin_reach(
                self.0,
                values.as_ptr(),
                kinds.as_ptr(),
                kinds.len(),
                MOMENT.as_ptr(),
                share,
                reach.as_mut_ptr(),
            )
        };
        assert!(said || reach == [u32::MAX; 4], "nothing written where it does not say");
        if said { Ok(reach) } else { Err(last_error()) }
    }

    /// [`Opened::render_from`], the paper at the origin of the tiles' grid.
    fn render(&self, pictures: &[([i32; 4], Vec<u32>)], values: &[f64], kinds: &[u32], share: u32) -> Result<Vec<u32>, String> {
        self.render_from([0, 0], pictures, values, kinds, share)
    }

    /// The plugin's picture of `pictures`' first over the rest as its
    /// layers, each its rect on the tiles' grid — laid on the tiles under
    /// them all as a chain keeps its read ([`ChainRead`]), the plug-in told
    /// the first's place on the paper, which lies `at` from the grid's —
    /// read back off the tiles it made at the first's place.
    fn render_from(
        &self,
        at: [i32; 2],
        pictures: &[([i32; 4], Vec<u32>)],
        values: &[f64],
        kinds: &[u32],
        share: u32,
    ) -> Result<Vec<u32>, String> {
        let engine = first_engine();
        let edges = |[left, top, width, height]: [i32; 4]| [left, top, left + width.max(0), top + height.max(0)];
        let rect = tiles_under(pictures.iter().map(|(at, _)| edges(*at)));
        let laid = |(at, pixels): &([i32; 4], Vec<u32>)| put_over(engine, rect, edges(*at), &le_bytes(pixels));
        let Some(tiles) = laid(&pictures[0]) else {
            return Err(last_error());
        };
        let rows = pictures[1..].iter().map(|row| laid(row).map(Lent::alone));
        let rows = rows.collect::<Option<Vec<_>>>().ok_or_else(last_error)?;
        let [left, top, width, height] = pictures[0].0;
        let told = [left - at[0], top - at[1], width, height];
        let read = ChainRead::kept_as(Kept { tiles: Lent::alone(tiles), hands: Hands::Tiles, rect, rows, map: None });
        let (made, made_rect, far) = self.ran(&read, told, at, values, kinds, share, None)?;
        // SAFETY: made above, freed below.
        let (bytes, at, made_far) = unsafe { (read_buffer(engine, (*made).tiles.buffer()), (*made).rect, (*made).far) };
        // SAFETY: made above.
        unsafe { gpu_engine_plugin_made_free(made) };
        assert_eq!(made_rect, [at.x0, at.y0, at.columns as i32, at.rows as i32], "the rect it says is its own");
        assert_eq!(far, made_far, "the far it says is its own");
        assert_eq!(at, rect, "it made the chain's rectangle of tiles");
        let picture = edges(pictures[0].0);
        let mut drawn = vec![0u8; picture_bytes(picture)];
        each_pixel(picture, rect, |to, from| drawn[to..to + 4].copy_from_slice(&bytes[from..from + 4]));
        Ok(le_words(&drawn))
    }
}

/// The fewest tiles under every one of `pictures`' edges — one at the
/// origin's for none.
fn tiles_under(pictures: impl Iterator<Item = [i32; 4]>) -> TileRect {
    let side = TILE as i32;
    let ([left, top], [right, bottom]) = pictures.fold(([0, 0], [1, 1]), |([l, t], [r, b]), [left, top, right, bottom]| {
        ([l.min(left), t.min(top)], [r.max(right), b.max(bottom)])
    });
    let (x0, y0) = (left.div_euclid(side), top.div_euclid(side));
    let (x1, y1) = ((right - 1).div_euclid(side) + 1, (bottom - 1).div_euclid(side) + 1);
    TileRect { x0, y0, columns: (x1 - x0) as u32, rows: (y1 - y0) as u32 }
}

impl Drop for Opened {
    fn drop(&mut self) {
        // SAFETY: opened, let go of once.
        unsafe { gpu_engine_plugin_free(self.0) };
    }
}

/// The inverse of `pixel`'s colour, its alpha kept: invert.wgsl's.
fn inverted(pixel: u32) -> u32 {
    pixel & 0xFF00_0000 | !pixel & 0x00FF_FFFF
}

/// `pixel` as the run lays what a plug-in drew on the tiles: nothing where
/// no alpha shows it.
fn as_laid(pixel: u32) -> u32 {
    if pixel >> 24 == 0 { 0 } else { pixel }
}

#[test]
fn a_plugin_opens_from_its_wgsl_or_says_why() {
    assert!(Opened::new(INVERT.as_bytes(), true).is_ok(), "{}", last_error());
    assert_eq!(Opened::new(&[0x66, 0xFF, 0x6E], true).err().as_deref(), Some("the plugin's source is no UTF-8"));
    let asked_first = FLOAT.replace("return 0u;", "return u32(0.5);");
    let refusal = fx_wgsl::open(&asked_first).err().expect("the check refuses a float in the reach").to_string();
    assert!(refusal.starts_with(|c: char| c.is_ascii_digit()), "the refusal names its line: {refusal}");
    assert_eq!(Opened::new(asked_first.as_bytes(), true).err(), Some(refusal));
}

#[test]
fn a_plugin_draws_with_floats() {
    let drawn = Opened::of(FLOAT).render(&[([0, 0, 3, 1], vec![0xff00_0000, 0xff00_0009, 0xff00_00ff])], &[], &[], PLENTY);
    // Half the red, and its word alone: no alpha shows it, so it lays clear.
    assert_eq!(drawn, Ok(vec![0; 3]));
    let shown = FLOAT.replace("anicel_out(u32(red));", "anicel_out(u32(red) | 0xff000000u);");
    let drawn = Opened::of(&shown).render(&[([0, 0, 3, 1], vec![0xff00_0000, 0xff00_0009, 0xff00_00ff])], &[], &[], PLENTY);
    assert_eq!(drawn, Ok(vec![0xff00_0000, 0xff00_0004, 0xff00_007f]));
}

/// This device's limits are the engine's own (`Engine::open_first`): what
/// every device gives, and no more.
#[test]
fn a_plugin_that_asks_more_than_the_device_gives_is_refused_by_all_it_lacks() {
    let of = |size: &str, shared: usize| {
        format!(
            "var<workgroup> kept: array<atomic<u32>, {shared}>;\nfn anicel_reach() -> u32 {{ return 0u; }}\n\
             @compute @workgroup_size({size})\nfn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {{ atomicAdd(&kept[0], 1u); }}\n"
        )
    };
    let refused = Opened::new(of("32, 16", 5000).as_bytes(), true).err().expect("too large for this device");
    assert!(refused.starts_with("this device gives a plugin less: 512 invocations a group, of 256, "), "{refused}");
    assert!(refused.contains("of 16384"), "and what its group shares: {refused}");
    assert!(Opened::new(of("16, 16", 1000).as_bytes(), true).is_ok(), "{}", last_error());
}

#[test]
fn the_open_says_whether_the_device_cuts_the_plugin() {
    // 🗣️-Q18 「끊지 않음」: compiled with no charge, its reach still cut on
    // the CPU by the share it is handed.
    for cut in [true, false] {
        let opened = Opened::new(ENDLESS.as_bytes(), cut).expect("opens");
        // SAFETY: opened just now, freed as `opened` drops.
        let kernel = unsafe { &(*opened.0).kernel };
        assert_eq!(kernel.cut(), cut);
        let plugin_part = kernel.source().split(fx_wgsl::PRELUDE).next().expect("the plugin comes first");
        assert_eq!(plugin_part.contains("anicel_host_spend("), cut, "{plugin_part}");
        assert!(opened.reach(&[], &[], 1_000).is_err(), "cut: {cut}");
    }
}

#[test]
fn the_open_says_whether_the_plugin_reads_the_moment() {
    // card a-plugin-step-is-keyed-by-a-moment-it-may-not-read: the app
    // signs a run of one that does not alike at every frame.
    let fixtures = [
        ("the invert", INVERT, false),
        ("the blur", BLUR, false),
        ("the probe", PROBE, true),
    ];
    for (what, source, reads) in fixtures {
        let opened = Opened::of(source);
        // SAFETY: opened just now, freed as `opened` drops.
        assert_eq!(unsafe { gpu_engine_plugin_reads_the_moment(opened.0) }, reads, "{what}");
    }
}

#[test]
fn a_build_says_whether_it_reads_a_plugin_of_the_anicel_it_needs() {
    // SAFETY: the bytes are the text's.
    let read = |version: &[u8]| unsafe { gpu_engine_plugin_reads_anicel(version.as_ptr(), version.len()) };
    let needs = fx_wgsl::open(BLUR).expect("Box blur").needs().to_string();
    assert_eq!(needs, "1.0.1", "LIVENESS: it says what its pixels spend");
    for (version, said) in
        [("1.0.0", 1), (needs.as_str(), 1), ("4000000000.0.0", 0), ("", -1), ("1.0", -1), ("later", -1)]
    {
        assert_eq!(read(version.as_bytes()), said, "{version:?}");
    }
    assert_eq!(read(&[0x31, 0xff]), -1, "no UTF-8");
}

#[test]
fn the_moment_and_every_kind_of_value_reach_the_plugin_as_its_words() {
    let values = [-1.0, 2.0, 0.0, 1.0, 1.5, -0.25, 0.0, 100.0, 1.0, 0.5, 0.0, 128.0 / 255.0];
    let kinds = [WHOLE, FIXED, CHANNELS];
    let row = |probe: &str| Opened::of(probe).render(&[([5, -3, 36, 1], vec![0; 36])], &values, &kinds, PLENTY);
    let drawn = row(PROBE);
    // A word in two pixels: its low half, then its high.
    let halves = drawn.expect("it draws");
    let words: Vec<i32> = halves.chunks_exact(2).map(|half| (half[0] & 0xFFFF | half[1] << 16) as i32).collect();
    #[rustfmt::skip]
    let handed = [
        7, 5 << 14, 24 << 16, 1 << 15,
        640, 360,
        -1, 2, 0, 1,
        3 << 15, -(1 << 14), 0, 100 << 16,
        65535, 32768, 0, 32896,
    ];
    assert_eq!(words, handed);
    // And as its floats: each value as the app has it.
    let floats = row(&PROBE.replace("word = anicel_value((i - 6) / 4, (i - 6) % 4);", "word = bitcast<i32>(anicel_float((i - 6) / 4, (i - 6) % 4));"));
    let halves = floats.expect("it draws");
    let floats = halves.chunks_exact(2).skip(6).map(|half| f32::from_bits(half[0] & 0xFFFF | half[1] << 16));
    assert_eq!(floats.collect::<Vec<_>>(), values.map(|value| value as f32));
}

#[test]
fn a_value_past_a_word_is_the_words_end_and_whole_in_its_float() {
    // 🗣️an-endless-plugin-stalls-the-app-Q15 (유저 2026-11-10): a plugin
    // that reads floats may have values past Q.16's ±32768.
    let read = |value: f64, kind: u32| {
        let asked = Asked::new(&[0.0, 0.0, value, 0.0], &[kind], MOMENT).expect("read");
        (asked.values[0].words[2], asked.values[0].floats[2])
    };
    assert_eq!(read(32767.5, FIXED), ((32767 << 16) + (1 << 15), 32767.5));
    assert_eq!(read(32768.0, FIXED), (i32::MAX, 32768.0));
    assert_eq!(read(-32768.0, FIXED), (i32::MIN, -32768.0));
    assert_eq!(read(-1e30, FIXED), (i32::MIN, -1e30));
    assert_eq!(read(3e9, WHOLE), (i32::MAX, 3e9));
}

#[test]
fn a_moment_past_an_i32_is_refused_by_name() {
    let refused = |values: &[f64], kinds: &[u32], at: [f64; 6]| {
        assert_eq!(Asked::new(values, kinds, at), None);
        last_error()
    };
    assert_eq!(refused(&[0.0; 4], &[3], MOMENT), "value 0 is of kind 3, none the host knows");
    assert_eq!(refused(&[], &[], [0.0, 40000.0, 24.0, 1.0, 1.0, 1.0]), "the time is 40000, past an i32 in Q.16");
    assert_eq!(
        refused(&[], &[], [3e9, 0.0, 24.0, 1.0, 1.0, 1.0]),
        "the frame's number is 3000000000, past an i32 in Q.0"
    );
    assert_eq!(refused(&[], &[], [0.0, 0.0, 24.0, 1.0, f64::NAN, 1.0]), "the paper's width is NaN, past an i32 in Q.0");
}

#[test]
fn a_reach_says_each_side_of_its_own() {
    let sided = Opened::of(SIDED);
    assert_eq!(sided.reach(&[3.0, 7.0, 0.0, 0.0], &[WHOLE], PLENTY), Ok([3, 360, 640, 7]));
}

#[test]
fn the_reach_reads_its_value_as_its_kind_says() {
    let blur = Opened::of(BLUR);
    // In output pixels (fx-plugin-sdk-fixes-before-release, 12-09): 6.8 at
    // the moment's half scale is 3.4, cut.
    assert_eq!(blur.reach(&[6.8, 0.0, 0.0, 0.0], &[FIXED], PLENTY), Ok([3; 4]));
    assert_eq!(blur.reach(&[3.4, 0.0, 0.0, 0.0], &[WHOLE], PLENTY), Ok([0; 4]), "3 is 3 / 65536 pixels in Q.16");
    let cut = Opened::of(ENDLESS).reach(&[], &[], 100_000);
    assert_eq!(cut, Err("the plugin's reach spent its share of 100000 and was cut".into()));
}

/// The fewest share `yes` answers yes on — no on none, yes on 2^20.
fn fewest_that(yes: impl Fn(u32) -> bool) -> u32 {
    let (mut low, mut high) = (0, 1 << 20);
    assert!(yes(high) && !yes(low));
    while high - low > 1 {
        let mid = (low + high) / 2;
        if yes(mid) { high = mid } else { low = mid }
    }
    high
}

#[test]
fn each_pixel_spends_the_share_it_is_given_however_many_there_are() {
    // 🗣️an-endless-plugin-stalls-the-app-Q19: the same blur draws on the
    // same share at any size — none of it is the limit over the pixels.
    let blur = Opened::of(BLUR);
    let radius = [2.0, 0.0, 0.0, 0.0];
    let draws = |width: i32, share: u32| {
        let picture = ([0, 0, width, 1], vec![0xFF80_4020; width as usize]);
        blur.render(&[picture], &radius, &[FIXED], share).is_ok()
    };
    // The fewest a pixel of this blur spends: one pixel draws on it.
    let fewest = fewest_that(|share| draws(1, share));
    assert!(draws(300, fewest), "three hundred pixels, each the share one spent");
    assert!(!draws(300, fewest - 1), "three hundred pixels, a charge short");
}

#[test]
fn the_reach_spends_the_share_it_is_given() {
    let counted = Opened::of(COUNTED_REACH);
    let answers = |share: u32| counted.reach(&[40.0, 0.0, 0.0, 0.0], &[WHOLE], share);
    let fewest = fewest_that(|share| answers(share).is_ok());
    assert_eq!(answers(fewest), Ok([40; 4]));
    assert!(answers(fewest - 1).is_err(), "a charge short");
}

#[test]
fn a_render_lays_its_picture_and_layers_where_the_app_placed_them() {
    let (rect, input) = ([5, -3, 37, 23], hashed(37 * 23, 4));
    let drawn = Opened::of(INVERT).render(&[(rect, input.clone())], &[], &[], PLENTY);
    assert_eq!(drawn, Ok(input.iter().map(|&pixel| as_laid(inverted(pixel))).collect::<Vec<_>>()));

    // The input clear on every third pixel, a layer the value does not
    // name, and the one it names in slot 1: 4 by 4 at (5, 1), over part of
    // the input.
    let on = [2, 3, 6, 5];
    let input: Vec<u32> = hashed(30, 5)
        .iter()
        .enumerate()
        .map(|(at, &pixel)| if at % 3 == 0 { pixel & 0x00FF_FFFF } else { pixel | 0x0100_0000 })
        .collect();
    let (other, shown) = (([2, 3, 6, 5], hashed(30, 7)), ([5, 1, 4, 4], hashed(16, 6)));
    let pictures = [(on, input.clone()), other, shown.clone()];
    let drawn = Opened::of(LAYER).render(&pictures, &[1.0, 0.0, 0.0, 0.0], &[WHOLE], PLENTY).expect("it draws");
    for (at, (&own, &drew)) in input.iter().zip(&drawn).enumerate() {
        let (x, y) = (2 + at as i32 % 6, 3 + at as i32 / 6);
        let (column, row) = (x - 5, y - 1);
        let behind = if (0..4).contains(&column) && (0..4).contains(&row) { shown.1[(row * 4 + column) as usize] } else { 0 };
        assert_eq!(drew, if own >> 24 == 0 { as_laid(behind) } else { own }, "at ({x}, {y})");
    }
}

/// The plug-in is told its picture's place on the paper, which lies `at`
/// from the tiles' grid: it reads the tiles where they lie, and what it
/// made lies there.
#[test]
fn a_render_told_the_papers_place_reads_the_tiles_where_they_lie() {
    let (rect, input) = ([5, -3, 37, 23], hashed(37 * 23, 4));
    let drawn = Opened::of(INVERT).render_from([-6, 4], &[(rect, input.clone())], &[], &[], PLENTY);
    assert_eq!(drawn, Ok(input.iter().map(|&pixel| as_laid(inverted(pixel))).collect::<Vec<_>>()));
}

#[test]
fn a_pixel_the_render_writes_none_of_is_transparent() {
    let drawn = Opened::of(EVERY_OTHER).render(&[([0, 0, 16, 1], vec![0xFF00_00FF; 16])], &[], &[], PLENTY);
    let every_other: Vec<u32> = (0..16).map(|x| if x % 2 == 0 { u32::MAX } else { 0 }).collect();
    assert_eq!(drawn, Ok(every_other));
}

/// A plug-in reads its SDK's RGBA8: a read kept unrounded — a lens's
/// (kernels/chain, `Op::Read`) — is no plug-in's to run over, and the run
/// tells it failed.
#[test]
fn a_read_kept_unrounded_is_no_plug_in_s_to_run_over() {
    let engine = first_engine();
    let rect = TileRect { x0: 0, y0: 0, columns: 1, rows: 1 };
    let picture = [0, 0, 5, 3];
    let tiles = || put_over(engine, rect, picture, &le_bytes(&hashed(15, 4))).expect("laid");
    let kept = |hands| ChainRead::kept_as(Kept { tiles: Lent::alone(tiles()), hands, rect, rows: Vec::new(), map: None });
    let invert = Opened::of(INVERT);
    let (made, ..) = invert.ran(&kept(Hands::Tiles), picture, [0, 0], &[], &[], PLENTY, None).expect("the premise: it runs");
    // SAFETY: made by the run, freed once.
    unsafe { gpu_engine_plugin_made_free(made) };
    let refused = invert.ran(&kept(Hands::Plane), picture, [0, 0], &[], &[], PLENTY, None);
    assert_eq!(refused.map(|_| ()), Err(FAILED.into()));
}

#[test]
fn an_endless_render_is_cut_and_tells_it_failed() {
    // That it was cut, not failed on the device, is the run's own word
    // (tests.rs): a body handed over unwaited tells only whether it worked.
    let drawn = Opened::of(ENDLESS).render(&[([0, 0, 4, 4], vec![0; 16])], &[], &[], 1_000_000);
    assert_eq!(drawn, Err(FAILED.into()));
}

#[test]
fn a_run_handed_over_lets_a_body_behind_it_go_before_it_is_told() {
    // 🚨Card the-first-stroke-on-a-frame-come-to-runs-its-plugins-once
    // (관제 2026-11-25): each batch's cut is read with no wait, so the
    // engine's thread is a body's handed it behind the run before the run
    // is told — not the run's till it ends. The run compiled first: a body
    // waiting for a compile lets the ones behind it by.
    // The run and the body behind it are handed over while the engine's
    // thread is held, so they stand in turn with no rest between, and the
    // body looks on that thread, as it runs, whether the run has told —
    // leaving the telling to be waited for.
    // ↩️Till 2026-12-14 the body was waited for here and the telling taken
    // after it (`told_within`): under load the engine's thread rested
    // between the two, the run was told in the rest, the look took the
    // telling, and the run's own wait for it ran out 120 s on — a red that
    // named the wait, not the order (card an-abi-pin-outwaits-120s-under-
    // load).
    let engine = first_engine();
    let rect = TileRect { x0: 0, y0: 0, columns: 1, rows: 1 };
    let picture = [0, 0, 37, 23];
    let tiles = put_over(engine, rect, [0, 0, 37, 23], &le_bytes(&hashed(37 * 23, 3))).expect("laid");
    let read = ChainRead::kept_as(Kept { tiles: Lent::alone(tiles), hands: Hands::Tiles, rect, rows: Vec::new(), map: None });
    let invert = Opened::of(INVERT);
    let free = |(made, ..): (*mut PluginMade, [i32; 4], u32)| {
        // SAFETY: made by the run, freed once.
        unsafe { gpu_engine_plugin_made_free(made) }
    };
    free(invert.ran(&read, picture, [0, 0], &[], &[], PLENTY, None).expect("it ran"));
    let (let_go, released) = mpsc::channel::<()>();
    engine.posted(move || released.recv_timeout(LONG).ok());
    let (look, looked) = mpsc::channel();
    let release = let_go.clone();
    let behind = |number| {
        engine.posted(move || look.send(has_told(number)).ok());
        let _ = let_go.send(());
    };
    let ran = invert.ran_then(&read, picture, [0, 0], &[], &[], PLENTY, None, (0, behind));
    // The engine every test shares let go where the run was refused too.
    let _ = release.send(());
    free(ran.expect("it ran"));
    assert_eq!(looked.recv_timeout(LONG), Ok(false), "told only after the body behind it");
}

#[test]
fn a_run_given_up_is_told_as_one_that_failed() {
    let invert = Opened::of(INVERT);
    let rect = TileRect { x0: 0, y0: 0, columns: 1, rows: 1 };
    let picture = [0, 0, 4, 4];
    let tiles = put_over(first_engine(), rect, picture, &[255; 64]).expect("laid");
    let read = ChainRead::kept_as(Kept { tiles: Lent::alone(tiles), hands: Hands::Tiles, rect, rows: Vec::new(), map: None });
    let ran = |given_up| invert.ran_then(&read, picture, [0, 0], &[], &[], PLENTY, None, (given_up, |_| ()));
    let (made, ..) = ran(0).expect("it ran");
    // SAFETY: made by the run, freed once.
    unsafe { gpu_engine_plugin_made_free(made) };
    assert_eq!(ran(1).map(|_| ()), Err(FAILED.into()));
}

#[test]
fn a_picture_of_a_negative_side_is_refused() {
    let invert = Opened::of(INVERT);
    let pictures = [([0, 0, -1, 4], vec![])];
    assert_eq!(invert.render(&pictures, &[], &[], PLENTY), Err("a picture -1 by 4".into()));
    let pictures = [([0, 0, 4, -1], vec![])];
    assert_eq!(invert.render(&pictures, &[], &[], PLENTY), Err("a picture 4 by -1".into()));
    assert_eq!(invert.render(&[([0, 0, 0, 0], vec![])], &[], &[], PLENTY), Ok(vec![]));
}

/// What a plug-in made lands in the pool as it lies: each tile asked, in
/// whatever order, in a fresh slot of the cel holding that tile's bytes —
/// and a tile off its rectangle is refused, by its place.
#[test]
fn what_it_made_lands_tile_by_tile_where_it_lies() {
    let engine = first_engine();
    let side = TILE as i32;
    // Across a seam of tiles both ways.
    let (rect, picture) = (TileRect { x0: 0, y0: 0, columns: 2, rows: 2 }, [side - 5, side - 3, 9, 7]);
    let [left, top, width, height] = picture;
    let edges = [left, top, left + width, top + height];
    let tiles = put_over(engine, rect, edges, &le_bytes(&hashed(63, 8))).expect("laid");
    let read = ChainRead::kept_as(Kept { tiles: Lent::alone(tiles), hands: Hands::Tiles, rect, rows: Vec::new(), map: None });
    let invert = Opened::of(INVERT);
    let (made, ..) = invert.ran(&read, picture, [0, 0], &[], &[], PLENTY, None).expect("it ran");
    // SAFETY: made above, freed below.
    let whole = read_buffer(engine, unsafe { (*made).tiles.buffer() });
    let mut pool = Pool::new(engine, u64::MAX).expect("pool");
    let cel = pool.cel();
    let land = |pool: &mut Pool, asks: &[i32]| {
        let count = asks.len() / 2;
        let (mut places, mut changes) = (vec![0; count], vec![0; count]);
        let mut inks = vec![0i32; 4 * count];
        // SAFETY: every pointer is live, `asks` holds `2 × count` and the
        // rest `count`.
        let landed = unsafe {
            gpu_engine_plugin_made_land(
                engine,
                made,
                pool,
                cel.0,
                asks.as_ptr(),
                count,
                places.as_mut_ptr(),
                changes.as_mut_ptr(),
                inks.as_mut_ptr(),
            )
        };
        (landed, places, changes)
    };

    // Right to left, then up: a tile is found by its place, not its turn.
    let asks = [1, 1, 0, 1, 1, 0, 0, 0];
    let (landed, places, changes) = land(&mut pool, &asks);
    assert_eq!(landed, 4, "{}", last_error());
    assert!(changes.iter().all(|&change| change == 1), "each landed inked");
    let places: Vec<TileAt> = places.into_iter().map(|word| TileAt::of_word(word).expect("a slot")).collect();
    let tile = TILE_BYTES as usize;
    let mut bytes = vec![0; places.len() * tile];
    pool.read(engine, &places, &mut bytes).expect("read");
    for (turn, ask) in asks.chunks_exact(2).enumerate() {
        let index = rect.index_of(ask[0], ask[1]).expect("on the rectangle");
        let (landed, made) = (&bytes[turn * tile..][..tile], &whole[index * tile..][..tile]);
        assert!(landed == made, "tile {ask:?} landed as another");
    }

    assert_eq!(land(&mut pool, &[2, 0]).0, -1);
    assert_eq!(last_error(), "tile (2, 0) is off the 2 × 2 tiles at (0, 0)");
    // Off it down as well, and before its first tile.
    assert_eq!(land(&mut pool, &[0, 2]).0, -1);
    assert_eq!(last_error(), "tile (0, 2) is off the 2 × 2 tiles at (0, 0)");
    assert_eq!(land(&mut pool, &[-1, 1]).0, -1);
    assert_eq!(last_error(), "tile (-1, 1) is off the 2 × 2 tiles at (0, 0)");
    // A plane — a lens blur's — lands nowhere, however its tiles are asked.
    let as_a_plane = made;
    // SAFETY: made above, live till it is freed below.
    unsafe { (*as_a_plane).hands = Hands::Plane };
    assert_eq!(land(&mut pool, &asks).0, -1);
    assert_eq!(last_error(), "a plane lands nowhere: a plan puts it as it is");
    // SAFETY: made above.
    unsafe { gpu_engine_plugin_made_free(made) };
}

#[test]
fn a_run_since_another_says_the_tiles_it_drew_again_and_how_far_it_read() {
    // The door's `changed` and `far_before` are the run's `Since`: a blur
    // of radius 3 over 4 × 3 tiles, its corner tile changed since a run
    // that read 3, is drawn again a tile round it and says it read 3; told
    // the run before read 200, two tiles round it and 200; where nothing
    // changed, over no tile, saying the far it was handed. Radius 3 in
    // output pixels: 6 at the moment's half scale (fx-plugin-sdk-fixes-
    // before-release, 12-09).
    let engine = first_engine();
    let rect = TileRect { x0: 0, y0: 0, columns: 4, rows: 3 };
    let [left, top, right, bottom] = rect.pixels();
    let picture = [left, top, right - left, bottom - top];
    let words = hashed((picture[2] * picture[3]) as usize, 5);
    let tiles = put_over(engine, rect, rect.pixels(), &le_bytes(&words)).expect("laid");
    let read = ChainRead::kept_as(Kept { tiles: Lent::alone(tiles), hands: Hands::Tiles, rect, rows: Vec::new(), map: None });
    let blur = Opened::of(BLUR);
    let run = |changed: Option<[i32; 4]>, far_before: u32| {
        let since = changed.map(|changed| (changed, far_before));
        let (made, at, far) = blur.ran(&read, picture, [0, 0], &[6.0, 0.0, 0.0, 0.0], &[FIXED], PLENTY, since).expect("it ran");
        // SAFETY: made above.
        unsafe { gpu_engine_plugin_made_free(made) };
        (at, far)
    };
    assert_eq!(run(None, 0), ([0, 0, 4, 3], 3), "the whole");
    assert_eq!(run(Some([3, 2, 1, 1]), 3), ([2, 1, 2, 2], 3), "a tile round the corner");
    assert_eq!(run(Some([3, 2, 1, 1]), 200), ([1, 0, 3, 3], 200), "two tiles round it");
    assert_eq!(run(Some([1, 1, 0, 0]), 5), ([0, 0, 0, 0], 5), "nothing changed");
    assert_eq!(run(Some([1, 1, -2, 1]), 5), ([0, 0, 0, 0], 5), "a negative side is none");
}
