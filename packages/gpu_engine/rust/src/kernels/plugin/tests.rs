//! The device's run of a plugin held to the CPU's, pixel for pixel and cut
//! for cut. That is no CPU copy of a kernel's formula (kernels/mod.rs): a
//! plugin's formula is written once, by its author, and both runs run the
//! same counted module — the CPU's is the run the chain's plan asks the
//! reach of anyway (fx_wgsl's run.rs), and what it computes is WGSL's.

use std::sync::OnceLock;
use std::sync::atomic::{AtomicU32, Ordering};
use std::time::Duration;

use fx_wgsl::{Cut, Frame, INPUT, Kernel, ROWS, Value, open, open_uncut};

use super::pace::AHEAD_BUDGET;
use super::{Batches, Begun, Chunked, GivenUp, Laid, Pace, Plugin, PluginMade, Since, Tiled, batched_then};
use crate::device::{Engine, gpu_engine_close, gpu_engine_open_first, gpu_engine_waits_here};
use crate::kernels::chain::tests::put_over;
use crate::kernels::composite::{TILE, TILE_BYTES};
use crate::kernels::effects::blur::TileRect;
use crate::kernels::shared::{le_bytes, le_words};
use crate::kernels::shared::{Encoded, encode, pipeline_or_why, whole};
use crate::testing::{a_device_of_its_own, an_engine_of_its_own, first_engine};

const INVERT: &str = fx_wgsl::sources::INVERT.wgsl;
const BLUR: &str = fx_wgsl::sources::BLUR.wgsl;
const LAYER: &str = fx_wgsl::sources::LAYER.wgsl;
const RIPPLE: &str = fx_wgsl::sources::RIPPLE.wgsl;
const SHADOW: &str = fx_wgsl::sources::SHADOW.wgsl;
const IRIS: &str = fx_wgsl::sources::IRIS.wgsl;
const BLINK: &str = fx_wgsl::sources::BLINK.wgsl;
const SHARED_BLUR: &str = fx_wgsl::sources::SHARED_BLUR.wgsl;
const ENDLESS: &str = fx_wgsl::sources::ENDLESS;
const ROW_BLUR: &str = fx_wgsl::sources::ROW_BLUR;
const HISTOGRAM: &str = fx_wgsl::sources::HISTOGRAM;
const GROUP_SUM: &str = fx_wgsl::sources::GROUP_SUM;
const MIRROR: &str = fx_wgsl::sources::MIRROR;
const DISPLACE: &str = fx_wgsl::sources::DISPLACE;
const BESIDE: &str = fx_wgsl::sources::BESIDE;

/// `count` words, each its place hashed — every channel and every bit
/// varied.
pub(super) fn hashed(count: usize, seed: u32) -> Vec<u32> {
    (0..count as u32).map(|i| (i ^ seed).wrapping_mul(2654435761).rotate_left(i % 29) ^ seed).collect()
}

/// What one run is handed: its output `size` at canvas (10, 20), its input
/// and two layer planes `reach` wider, and `values`.
pub(super) struct Given {
    size: [i32; 2],
    reach: i32,
    input: Vec<u32>,
    rows: Vec<u32>,
    values: Vec<Value>,
    fuel: u32,
}

/// Values of `words` alone: what a plugin that reads no float is handed.
fn of_words(words: &[[i32; 4]]) -> Vec<Value> {
    words.iter().map(|&words| Value { words, ..Value::default() }).collect()
}

impl Given {
    pub(super) fn new(size: [i32; 2], reach: i32, values: &[[i32; 4]]) -> Self {
        let plane = ((size[0] + 2 * reach) * (size[1] + 2 * reach)) as usize;
        Given { size, reach, input: hashed(plane, 1), rows: hashed(2 * plane, 2), values: of_words(values), fuel: 1_000_000 }
    }

    fn frame(&self) -> Frame<'_> {
        Frame {
            out_origin: [10, 20],
            out_size: self.size,
            in_origin: [10 - self.reach, 20 - self.reach],
            in_size: [self.size[0] + 2 * self.reach, self.size[1] + 2 * self.reach],
            frame: 3,
            time_q16: 3 << 16,
            rate_q16: 24 << 16,
            scale_q16: 1 << 16,
            size: [640, 360],
            fuel: self.fuel,
            input: &self.input,
            rows: &self.rows,
            values: &self.values,
        }
    }
}

/// `source`'s picture, and how far it read or its cut, from the device and
/// from the CPU, each run from the same output words.
pub(super) fn both(source: &str, given: &Given) -> [(Vec<u32>, Result<u32, Cut>); 2] {
    let engine = first_engine();
    let kernel = open(source).unwrap_or_else(|refusal| panic!("refused: {refusal}"));
    let frame = given.frame();
    let start = hashed((given.size[0] * given.size[1]) as usize, 3);
    let mut cpu = start.clone();
    let cpu_cut = kernel.render_far(&frame, &mut cpu);
    let plugin = Plugin::open(engine, kernel).unwrap_or_else(|why| panic!("the device refused: {why}"));
    let mut gpu = start;
    let gpu_cut = plugin.render(engine, &frame, &mut gpu).expect("the device ran it");
    [(gpu, gpu_cut), (cpu, cpu_cut)]
}

/// The first pixel the two runs differ at, as (x, y, device, CPU).
fn first_apart(size: [i32; 2], gpu: &[u32], cpu: &[u32]) -> Option<(i32, i32, u32, u32)> {
    let at = gpu.iter().zip(cpu).position(|(a, b)| a != b)? as i32;
    Some((at % size[0], at / size[0], gpu[at as usize], cpu[at as usize]))
}

/// What `source` draws otherwise on the device than on the CPU, a line for
/// each of its rows (`row_of` a pixel's y) that does, by name.
pub(super) fn apart_by_row(given: &Given, source: &str, row_of: impl Fn(usize) -> String) -> Vec<String> {
    let [(gpu, _), (cpu, _)] = both(source, given);
    let across = given.size[0] as usize;
    let mut apart = std::collections::BTreeMap::<String, Vec<String>>::new();
    for (at, (gpu, cpu)) in gpu.iter().zip(&cpu).enumerate().filter(|(_, (gpu, cpu))| gpu != cpu) {
        let (x, y) = (at % across, at / across);
        apart.entry(row_of(y)).or_default().push(format!("({x}, {y}) device {gpu:#010x} cpu {cpu:#010x}"));
    }
    apart.iter().map(|(row, of)| format!("{row}: {} apart, first {}", of.len(), of[0])).collect()
}

pub(super) fn assert_alike(name: &str, given: &Given, source: &str) -> Result<(), Cut> {
    let [(gpu, gpu_cut), (cpu, cpu_cut)] = both(source, given);
    assert_eq!(gpu_cut, cpu_cut, "{name}: cut on one run alone, or read as far on neither");
    // A cut run's words are no picture — the host keeps none of them — and
    // an invocation that enters once the run is cut is handed no share
    // (prelude `anicel_host_enter`, Q19 ③), so what each drew before the
    // cut reached it is the order the two ran their invocations in.
    if gpu_cut.is_ok() {
        assert_eq!(first_apart(given.size, &gpu, &cpu), None, "{name}: (x, y, device, CPU)");
    }
    gpu_cut.map(drop)
}

#[test]
fn every_fixture_draws_on_the_device_what_the_cpu_draws() {
    // 37 × 23 leaves every workgroup shape a part group at the right and
    // the bottom; the blur's reach is its value's radius.
    for (name, source, given) in &fixtures([37, 23]) {
        assert_eq!(assert_alike(name, given, source), Ok(()), "{name}: not cut");
    }
}

/// A plugin's group is any shape of 256 invocations on every device
/// (`fx_wgsl::EVERY_DEVICE`), so the tallest is one across and 256 down —
/// which the device the engine opens gives a group for it (`used`, in
/// `device.rs`: the engine's own groups go 16 down).
#[test]
fn a_group_one_across_and_256_down_draws_on_the_device_what_the_cpu_draws() {
    let source = "@compute @workgroup_size(1, 256)\nfn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {\n\
                  let here = anicel_here();\nanicel_out(anicel_in(here.x, here.y) ^ u32(here.x * 31 + here.y));\n}\n\
                  fn anicel_reach() -> u32 { return 0u; }";
    assert_eq!(assert_alike("one across, 256 down", &Given::new([3, 300], 0, &[]), source), Ok(()));
}

/// What 2.5.0 opened of what draws alike everywhere: a group's sum and its
/// flipped bits, kept by a helper that waits for them, an override, and the
/// picture's size.
const OPENED: &str = "override turn: u32 = 7u;\nvar<workgroup> total: atomic<u32>;\nvar<workgroup> flips: atomic<u32>;\n\
    fn summed(word: u32) -> u32 {\n  atomicAdd(&total, word & 0xffu);\n  atomicXor(&flips, word * turn);\n  workgroupBarrier();\n  \
    return atomicLoad(&total) ^ atomicLoad(&flips);\n}\n\
    @compute @workgroup_size(8, 4)\nfn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {\n  let here = anicel_here();\n  \
    let sum = summed(anicel_in(here.x, here.y));\n  let size = vec2<u32>(anicel_size());\n  anicel_out(sum ^ (size.x << 16u) ^ size.y);\n}\n\
    fn anicel_reach() -> vec4<u32> { return vec4<u32>(0u); }";

#[test]
fn what_a_group_may_do_now_draws_on_the_device_what_the_cpu_draws() {
    assert_eq!(assert_alike("opened", &Given::new([37, 23], 0, &[]), OPENED), Ok(()));
}

/// A device opened as the app opens it (`asked`) gives a plugin's group all
/// its adapter does: one past what every device gives draws there, and is
/// refused where the adapter gives no more.
#[test]
fn a_group_past_what_every_device_gives_draws_where_the_device_gives_it() {
    let _turn = a_device_of_its_own();
    let engine = Engine::open_first_as_the_app().expect("the adapter");
    let source = OPENED.replace("@workgroup_size(8, 4)", "@workgroup_size(32, 16)");
    let given = Given::new([70, 40], 0, &[]);
    let kernel = open(&source).unwrap_or_else(|refusal| panic!("refused: {refusal}"));
    let mut cpu = vec![0; 70 * 40];
    kernel.render(&given.frame(), &mut cpu).expect("not cut");
    match Plugin::open(&engine, kernel) {
        Err(why) => {
            assert!(engine.device().limits().max_compute_invocations_per_workgroup < 512, "{why}");
            assert_eq!(why, "this device gives a plugin less: 512 invocations a group, of 256");
        }
        Ok(plugin) => {
            let mut gpu = vec![0; 70 * 40];
            assert!(matches!(plugin.render(&engine, &given.frame(), &mut gpu), Some(Ok(_))));
            assert_eq!(first_apart(given.size, &gpu, &cpu), None);
        }
    }
}

/// Ripple's picture by its own words, worked out in doubles: a pixel of the
/// device's is no more than a step from it. Its values as the app hands
/// them, the paper 48 by 32 at the picture's place.
#[test]
fn a_ripple_draws_what_its_formula_says() {
    let size = [48i32, 32];
    let input: Vec<u32> = hashed((size[0] * size[1]) as usize, 1).iter().map(|word| word | 0xff00_0000).collect();
    let values = [[20.5f32, 14.0, 0.0, 0.0], [5.0, 0.0, 0.0, 0.0], [13.0, 0.0, 0.0, 0.0], [40.0, 0.0, 0.0, 0.0]]
        .map(|floats| Value { words: floats.map(|x| (x * 65536.0) as i32), floats });
    let drawn = |height: f32| {
        let mut values = values;
        values[1].floats[0] = height;
        let frame = Frame { input: &input, ..over([0, 0, size[0], size[1]], &values) };
        let plugin = Plugin::open(first_engine(), open(RIPPLE).expect("opens")).expect("compiled");
        let mut words = vec![0; input.len()];
        assert!(matches!(plugin.render(first_engine(), &frame, &mut words), Some(Ok(_))));
        words
    };
    assert_eq!(drawn(0.0), input, "a ring of no height moves nothing");
    let channel = |x: i32, y: i32, k: u32| {
        let inside = (0..size[0]).contains(&x) && (0..size[1]).contains(&y);
        if inside { f64::from(input[(y * size[0] + x) as usize] >> (8 * k) & 0xff) } else { 0.0 }
    };
    let mut moved = 0;
    for (at, &word) in drawn(5.0).iter().enumerate() {
        let (x, y) = (at as i32 % size[0], at as i32 / size[0]);
        let (dx, dy) = (f64::from(x) - 20.5, f64::from(y) - 14.0);
        let far = dx.hypot(dy);
        let fade = (1.0 - 2.0 * far / 32.0).max(0.0);
        let by = 5.0 * fade * (360f64.to_radians() * far / 13.0 - 40f64.to_radians()).sin() / far.max(1.0);
        let (sx, sy) = (f64::from(x) + by * dx, f64::from(y) + by * dy);
        // Clear of the picture's edge, where every pixel read is opaque.
        if !(1.0..f64::from(size[0] - 2)).contains(&sx) || !(1.0..f64::from(size[1] - 2)).contains(&sy) {
            continue;
        }
        let (left, top) = (sx.floor(), sy.floor());
        let (across, down) = (sx - left, sy - top);
        for k in 0..4 {
            let read = |i: i32, j: i32| channel(left as i32 + i, top as i32 + j, k);
            let upper = read(0, 0) * (1.0 - across) + read(1, 0) * across;
            let lower = read(0, 1) * (1.0 - across) + read(1, 1) * across;
            let said = upper * (1.0 - down) + lower * down;
            let made = f64::from(word >> (8 * k) & 0xff);
            assert!((made - said).abs() <= 1.0, "({x}, {y}) channel {k}: {made}, not {said}");
        }
        moved += u32::from(word != input[at]);
    }
    assert!(moved > 300, "LIVENESS: {moved} pixels moved");
}

#[test]
fn an_endless_plugin_is_cut_on_the_device_where_the_cpu_cuts_it() {
    let mut given = Given::new([19, 7], 0, &[]);
    given.fuel = 5_000;
    assert_eq!(assert_alike("endless", &given, ENDLESS), Err(Cut));
}

#[test]
fn a_pixel_the_plugin_does_not_write_keeps_its_word_on_the_device() {
    let source = "@compute @workgroup_size(8, 8)\nfn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {\n\
                  let here = anicel_here();\nif ((here.x & 1) == 0) { anicel_out(anicel_in(here.x, here.y)); }\n}\n\
                  fn anicel_reach() -> u32 { return 0u; }";
    let given = Given::new([13, 9], 0, &[]);
    let [(gpu, _), (cpu, _)] = both(source, &given);
    let start = hashed(13 * 9, 3);
    assert_eq!(first_apart(given.size, &gpu, &cpu), None);
    assert_eq!(gpu[1], start[1], "an odd pixel keeps the word it started with");
    assert_eq!(gpu[0], given.input[0], "an even one is the input's");
}

#[test]
fn a_blur_given_no_values_binds_them_all_the_same() {
    // No value at all: the values' binding still holds a value's words,
    // none of them read — `anicel_value` answers 0 past the count.
    assert_eq!(assert_alike("blur, no values", &Given::new([9, 9], 0, &[]), BLUR), Ok(()));
}

#[test]
fn an_empty_output_runs_nothing_on_either() {
    assert_eq!(assert_alike("empty", &Given::new([0, 5], 0, &[]), INVERT), Ok(()));
}

#[test]
fn the_devices_integers_are_wgsls_as_the_cpu_computes_them() {
    // A row a family of operations, each pixel its own operands: where a
    // backend lowers one apart from WGSL — a division by zero, the most
    // negative over -1, a shift past 31, an index past an array's end, a
    // field past a word's end, an unsigned pack inside a wider expression
    // (fx_wgsl count.rs's 🔧) — the row and the column say which.
    let source = "\
fn op(row: i32, x: i32, y: i32, wide: i32) -> u32 {
  let low = anicel_value(0, 2);
  let minus = anicel_value(0, 1);
  let d = y - 2;
  let w = u32(wide);
  var table = array<u32, 5>(11u, 22u, 33u, 44u, 55u);
  var r = 0u;
  switch row {
    case 0: { r = u32(x / d) ^ ((w / u32(d)) << 7u); }
    case 1: { r = u32(x % d) ^ ((w % u32(d)) << 9u); }
    case 2: {
      r = u32(select(x, low, (x & 1) == 0) / select(d, minus, (x & 2) == 0))
        ^ u32(select(x, low, (x & 4) == 0) % minus);
    }
    case 3: { r = (w << u32(x + 16)) ^ u32(wide >> u32(x + 20)) ^ (w >> u32(x + 24)); }
    case 4: {
      table[u32(x)] = 99u;
      r = table[u32(x - 3)] ^ (table[4] << 8u) ^ (table[w % 9u] << 16u);
    }
    case 5: {
      r = countOneBits(w) ^ (u32(countLeadingZeros(wide)) << 6u) ^ (countTrailingZeros(w) << 12u)
        ^ (u32(firstLeadingBit(wide)) << 18u) ^ (firstTrailingBit(w) << 24u) ^ reverseBits(u32(x));
    }
    case 6: {
      r = u32(extractBits(wide, u32(x + 20), u32(y * 9))) ^ extractBits(w, u32(x + 25), 12u)
        ^ insertBits(w, u32(x), u32(y * 7), u32(x + 22));
    }
    case 7: {
      r = pack4xI8Clamp(vec4<i32>(x * 40, -wide, wide, y)) ^ pack4xU8Clamp(vec4<u32>(u32(x * 30), w, 3u, 0u))
        ^ u32(dot4I8Packed(w, u32(x) * 16843009u)) ^ dot4U8Packed(w, 0x01ff7f80u)
        ^ u32(dot(unpack4xI8(w), vec4<i32>(1, -2, 3, -4)));
    }
    case 8: {
      r = u32(abs(select(wide, low, (x & 1) == 0))) ^ u32(sign(wide)) ^ u32(-select(wide, low, (x & 2) == 0))
        ^ u32(clamp(wide, -x * 1000, x * 1000)) ^ u32(min(wide, x) + max(wide, y));
    }
    case 9: {
      let v = vec4<u32>(u32(x * 30), w, 3u, w >> 24u);
      r = (pack4xU8(v) + 1u) ^ (pack4xU8Clamp(v) << 3u) ^ u32(pack4xU8(v) == w) ^ (pack4xI8(vec4<i32>(v)) * 3u)
        ^ dot(unpack4xU8(w) + vec4<u32>(1u), vec4<u32>(1u, 2u, 3u, 4u));
    }
    default: { r = u32(wide * 1103515245 + 12345) ^ (u32(x) - w); }
  }
  return r;
}

@compute @workgroup_size(16, 4)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  let here = anicel_here();
  let x = here.x - 10 - 20;
  let y = (here.y - 20) / 11;
  let wide = i32((u32(x) ^ (u32(y) << 16u)) * 2654435761u);
  anicel_out(op((here.y - 20) % 11, x, y, wide));
}

fn anicel_reach() -> u32 { return 0u; }";
    let given = Given::new([40, 55], 0, &[[0, -1, i32::MIN, 33]]);
    assert_eq!(apart_by_row(&given, source, |y| format!("case {}", y % 11)), Vec::<String>::new());
}

/// 🚨What a driver has wrong of whole numbers as they are written (fx_wgsl's
/// whole.wgsl, 2026-12-30), each a row. Qualcomm's (an Adreno 740): a product
/// cut off by a shift, by every number it was found wrong by, by one that
/// comes by a variable and by a loop's turn; a remainder; and the zeros of
/// nothing. NVIDIA's (an RTX 4080): what is made of the size of the least
/// number there is.
#[test]
fn what_a_driver_has_wrong_of_whole_numbers_is_the_cpus() {
    let bytes = (3..32).filter(|by: &u32| !by.is_power_of_two()).map(|by| format!("((w & 0xffu) * {}u) >> 8u", by * 8));
    let twelve = [
        12, 24, 48, 96, 192, 240, 252, 384, 480, 504, 768, 960, 1008, 1020, 1536, 1920, 2016, 2040, 3000, 3072, 3840, 4032,
        4080, 4092, 7152, 8160, 16320, 32640, 65280, 65520, 1_048_560,
    ];
    let twelve = twelve.map(|by| format!("((w & 0xfffu) * {by}u) >> 12u"));
    let rests = [3, 5, 10, 257].into_iter().flat_map(|by| [format!("w % {by}u"), format!("w - w / {by}u * {by}u")]);
    let others = ["countLeadingZeros(w & 3u)", "by_a_variable(w)", "by_its_turn(w)", "dot(vec3(w, w >> 9u, 1u) & vec3(255u), vec3(24u, 40u, 0u)) >> 8u"];
    let sizes = ["bitcast<u32>(abs(least(w)))", "bitcast<u32>(size(least(w)))"];
    let of_sizes = ["SIZE >> 1u", "SIZE / 3u", "SIZE % 10u", "SIZE / (w >> 20u)", "(SIZE * 5u) >> 2u", "u32(SIZE > 9u)"];
    let of_sizes = sizes.iter().flat_map(|size| of_sizes.map(|form| form.replace("SIZE", size)));
    let forms: Vec<String> = bytes.chain(twelve).chain(rests).chain(others.map(String::from)).chain(of_sizes).collect();
    let cases: String = forms.iter().enumerate().map(|(row, form)| format!("    case {row}: {{ return {form}; }}\n")).collect();
    let source = format!(
        "\
fn by_a_variable(w: u32) -> u32 {{
  var by = 24u;
  if (w == 1u) {{ by = 40u; }}
  return ((w & 0xffu) * by) >> 8u;
}}
fn by_its_turn(w: u32) -> u32 {{
  var r = 0u;
  for (var i = 1u; i < 12u; i++) {{ r += (((w >> i) & 0xffu) * (i * 8u)) >> 8u; }}
  return r;
}}
fn least(w: u32) -> i32 {{ return bitcast<i32>(select(w, 0x80000000u, (w & 3u) == 0u)); }}
fn size(s: i32) -> i32 {{ return select(s, -s, s < 0); }}
fn form(row: i32, w: u32) -> u32 {{
  switch row {{
{cases}    default: {{ return 0u; }}
  }}
}}

@compute @workgroup_size(16, 4)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {{
  let here = anicel_here();
  anicel_out(form(here.y - 20, anicel_in(here.x, here.y)));
}}

fn anicel_reach() -> u32 {{ return 0u; }}"
    );
    let given = Given::new([512, forms.len() as i32], 0, &[]);
    assert_eq!(apart_by_row(&given, &source, |y| forms[y].clone()), Vec::<String>::new());
}

#[test]
fn what_the_device_will_not_compile_comes_back_as_why() {
    let why = pipeline_or_why(first_engine(), &["@compute @workgroup_size(1) fn main() { let x: u32 = 1.5; }"], "main")
        .expect_err("refused");
    assert!(!why.is_empty());
}

#[test]
fn a_foreign_shader_reads_no_word_a_workgroup_before_it_left() {
    // 🔬256 words over 64 workgroups read clean with the zeroing off on the
    // RTX 4080; the whole 16 KiB over 4096 reddens every run (2026-11-09).
    const LEFT_OVER: &str = "
        @group(0) @binding(0) var<storage, read_write> seen: array<u32>;
        var<workgroup> left: array<u32, 4096>;
        @compute @workgroup_size(1)
        fn main(@builtin(global_invocation_id) at: vec3<u32>) {
            var any = 0u;
            for (var i = 0u; i < 4096u; i++) {
                any |= left[i];
                left[i] = (at.x + 1u) * 0x01010101u + i;
            }
            seen[at.x] = any;
        }";
    const GROUPS: u32 = 4096;
    let engine = first_engine();
    let pipeline = pipeline_or_why(engine, &[LEFT_OVER], "main").expect("compiled");
    let size = u64::from(GROUPS) * 4;
    let seen = engine.device().create_buffer(&wgpu::BufferDescriptor {
        label: None,
        size,
        usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC,
        mapped_at_creation: false,
    });
    encode(engine, &[Encoded { pipeline: &pipeline, bound: whole(&[(0, &seen)]), groups: (GROUPS, 1, 1) }]);
    assert_eq!(crate::testing::read_buffer(engine, &seen), vec![0u8; size as usize]);
}


#[test]
fn a_big_plugin_compiles_whatever_thread_asks() {
    // 🔬One of 12 thousand IR expressions and 20 loops overflowed a 1 MiB
    // stack in D3D12's compiler (release, 2026-11-08) — Windows' main
    // thread has 1 MiB. Asked from such a thread, it compiles on its own.
    let mut body = String::from("let here = anicel_here();\nvar a = u32(here.x);\nvar b = u32(here.y);\n");
    for i in 0..1000 {
        if i % 50 == 0 {
            body.push_str(&format!("for (var i{i} = 0u; i{i} < b % 3u; i{i}++) {{ a = a ^ (b >> {}u); }}\n", i % 31));
        } else {
            body.push_str(&format!("a = a * {}u + (b ^ {}u);\nb = (b << {}u) ^ a;\n", 2 * i + 3, i, i % 31));
        }
    }
    let source = format!(
        "@compute @workgroup_size(16, 16)\nfn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {{\n{body}\
         anicel_out(a ^ b);\n}}\nfn anicel_reach() -> u32 {{ return 0u; }}"
    );
    let kernel = open(&source).unwrap_or_else(|refusal| panic!("refused: {refusal}"));
    let small = std::thread::Builder::new().stack_size(1 << 20);
    let opened = small.spawn(move || Plugin::open(first_engine(), kernel).map(|_| ())).expect("a thread").join();
    assert_eq!(opened.expect("the asking thread lived"), Ok(()));
}

/// The fixtures, each with what it is handed over `size`.
fn fixtures(size: [i32; 2]) -> [(&'static str, &'static str, Given); 13] {
    [
        ("invert", INVERT, Given::new(size, 0, &[])),
        ("blur", BLUR, Given::new(size, 3, &[[3 << 16, 0, 0, 0]])),
        ("layer", LAYER, Given::new(size, 0, &[[1, 0, 0, 0]])),
        // Moved 3 across and 5 up, in a color at 0.6, over hashed alphas.
        ("shadow", SHADOW, Given::new(size, 5, &[[3 << 16, 0, 0, 0], [-5 << 16, 0, 0, 0], [13107, 26214, 39321, 39321]])),
        // A square of radius 9 turned 30° about (28.5, 31) — half a pixel
        // off the grid — the second layer laid outside over hashed alphas.
        ("iris", IRIS, Given::new(size, 0, &[[57 << 15, 31 << 16, 0, 0], [9 << 16, 0, 0, 0], [1, 0, 0, 0], [30 << 16, 0, 0, 0], [13107, 26214, 39321, 39321], [1, 0, 0, 0], [0, 0, 0, 0]])),
        // At frame 3 and 3 s: blinking from 3 s, a beat of 6 frames, 4 off —
        // hidden, where a frame later or a second sooner would not be.
        ("blink", BLINK, Given::new(size, 0, &[[3 << 16, 0, 0, 0], [1 << 14, 0, 0, 0], [4 << 16, 0, 0, 0]])),
        ("shared blur", SHARED_BLUR, Given::new(size, 3, &[[3 << 16, 0, 0, 0]])),
        ("row blur", ROW_BLUR, Given::new(size, 0, &[])),
        ("histogram", HISTOGRAM, Given::new(size, 0, &[])),
        ("group sum", GROUP_SUM, Given::new(size, 0, &[])),
        ("mirror", MIRROR, Given::new(size, 0, &[[20, 0, 0, 0]])),
        ("displace", DISPLACE, Given::new(size, 4, &[])),
        ("beside", BESIDE, Given::new(size, 0, &[[25, 0, 0, 0], [1, 0, 0, 0], [3, 0, 0, 0]])),
    ]
}

/// Every pixel's ids, as one dispatch of the whole would hand them.
const IDS: &str = "@compute @workgroup_size(4, 2)\n\
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>, @builtin(workgroup_id) group: vec3<u32>,\n\
                 @builtin(num_workgroups) groups: vec3<u32>, @builtin(local_invocation_id) inside: vec3<u32>) {\n\
  anicel_out(at.x | at.y << 6u | group.x << 12u | group.y << 16u | groups.x << 20u | groups.y << 24u\n\
             | inside.x << 28u | inside.y << 30u);\n\
}\n\
fn anicel_reach() -> u32 { return 0u; }";

/// `source`'s picture, and how far it read or its cut, from the device in
/// chunks of `most` workgroups and from the CPU.
fn both_in_chunks(source: &str, given: &Given, most: u64) -> [(Vec<u32>, Result<u32, Cut>); 2] {
    both_of(open(source).unwrap_or_else(|refusal| panic!("refused: {refusal}")), given, most)
}

/// [`both_in_chunks`] of a kernel opened already.
fn both_of(kernel: Kernel, given: &Given, most: u64) -> [(Vec<u32>, Result<u32, Cut>); 2] {
    let engine = first_engine();
    let frame = given.frame();
    let start = hashed((given.size[0] * given.size[1]) as usize, 3);
    let mut cpu = start.clone();
    let cpu_cut = kernel.render_far(&frame, &mut cpu);
    let plugin = Plugin::open(engine, kernel).unwrap_or_else(|why| panic!("the device refused: {why}"));
    let mut gpu = start;
    let gpu_cut = plugin.run(engine, &frame, &mut gpu, most, Batches::default()).expect("the device ran it");
    [(gpu, gpu_cut), (cpu, cpu_cut)]
}

#[test]
fn a_plugin_opened_uncut_draws_on_the_device_what_the_cpu_draws() {
    // 🗣️-Q18 「끊지 않음」: the device's text has no charge, the CPU's
    // module its count — a plugin that ends draws the same on both.
    for (name, source, given) in &fixtures([37, 23]) {
        let kernel = open_uncut(source).unwrap_or_else(|refusal| panic!("{name}: refused: {refusal}"));
        let [(gpu, gpu_cut), (cpu, cpu_cut)] = both_of(kernel, given, 2);
        assert_eq!(gpu_cut, cpu_cut, "{name}: read as far on neither");
        assert!(gpu_cut.is_ok(), "{name}: cut");
        assert_eq!(first_apart(given.size, &gpu, &cpu), None, "{name}: (x, y, device, CPU)");
    }
}

#[test]
fn a_run_in_chunks_draws_what_the_cpu_draws_in_one() {
    // 37 × 23 is 3 × 2 groups of 16 × 16 (and 5 × 6 of 8 × 4): one group a
    // chunk, a part of a row, a row and a part, and rows.
    for most in [1, 2, 4, 7] {
        for (name, source, given) in &fixtures([37, 23]) {
            let [(gpu, gpu_cut), (cpu, cpu_cut)] = both_in_chunks(source, given, most);
            assert_eq!(gpu_cut, cpu_cut, "{name} in chunks of {most}: read as far on neither");
            assert!(gpu_cut.is_ok(), "{name} in chunks of {most}: cut");
            assert_eq!(first_apart(given.size, &gpu, &cpu), None, "{name} in chunks of {most}: (x, y, device, CPU)");
        }
    }
}

#[test]
fn a_run_in_chunks_hands_the_render_the_ids_of_one_dispatch() {
    // 13 × 7 is 4 × 4 groups of 4 × 2, the last of each a part one; 12 × 6
    // is 3 × 3 whole ones.
    for (size, groups) in [([13, 7], 4 | 4 << 4), ([12, 6], 3 | 3 << 4)] {
        let given = Given::new(size, 0, &[]);
        let last = (size[0] * size[1] - 1) as usize;
        for most in [1, 3, 5, 16] {
            let [(gpu, _), (cpu, _)] = both_in_chunks(IDS, &given, most);
            assert_eq!(first_apart(given.size, &gpu, &cpu), None, "{size:?} in chunks of {most}: (x, y, device, CPU)");
            assert_eq!(gpu[last] >> 20 & 0xff, groups, "the run's groups, {size:?} in chunks of {most}");
        }
    }
}

#[test]
fn an_endless_plugin_in_chunks_is_cut() {
    let mut given = Given::new([19, 7], 0, &[]);
    given.fuel = 5_000;
    for most in [1, 2] {
        let [(_, gpu_cut), (_, cpu_cut)] = both_in_chunks(ENDLESS, &given, most);
        assert_eq!((gpu_cut, cpu_cut), (Err(Cut), Err(Cut)), "in chunks of {most}");
    }
}

#[test]
fn every_group_lies_in_one_chunk_of_no_more_than_the_most() {
    for groups in [[1, 1], [3, 2], [5, 6], [240, 135]] {
        for most in [1, 2, 3, 5, 7, 240, 241, 500, u64::MAX] {
            let mut covered = vec![0; (groups[0] * groups[1]) as usize];
            for ([left, top], [wide, high]) in super::chunks(groups, most) {
                assert!(u64::from(wide * high) <= most.max(1), "{groups:?} by {most}: {wide} × {high}");
                for y in top..top + high {
                    for x in left..left + wide {
                        covered[(y * groups[0] + x) as usize] += 1;
                    }
                }
            }
            assert!(covered.iter().all(|&times| times == 1), "{groups:?} by {most}: {covered:?}");
        }
    }
    assert!(super::chunks([0, 4], 3).is_empty());
}

#[test]
fn a_chunk_holds_what_finishes_within_the_budget_at_the_whole_share() {
    // 🔬The Surface Pro 11's pace (11-11 11:22): 6.4 ns a charge on a lane
    // alone, 2.5 ps over a pixel of a full device; groups of 16 × 16.
    let pace = Pace::new(6.4e-9, 2.5e-12);
    assert_eq!(pace.chunk(10_000, 256), 15_625, "0.1 s over 10⁴ × 2.5 ps × 256");
    assert_eq!(pace.chunk(1_000_000, 256), 156, "the default share");
    assert_eq!(pace.chunk(100_000_000, 256), 10, "a lane alone takes 0.64 s: as many as finish with it");
    assert_eq!(pace.chunk(0, 256), pace.chunk(1, 256), "a share of none is spent as one");
    assert_eq!(Pace::new(1.0, 1.0).chunk(u32::MAX, 256), 1, "one group at the least");
}

#[test]
fn a_batch_doubles_while_its_chunks_come_back_quick_and_halves_when_slow() {
    use super::pace::{CHUNK_BUDGET, MOST_IN_A_BATCH};
    let mut batches = Batches::default();
    assert_eq!(batches.size(), 1, "one chunk at first");
    let mut after = |took: Duration| {
        batches.took(took);
        batches.size()
    };
    let quick: Vec<_> = (0..6).map(|_| after(CHUNK_BUDGET / 2)).collect();
    assert_eq!(quick, [2, 4, 8, 16, 16, 16], "doubled up to the most");
    assert_eq!(MOST_IN_A_BATCH, 16);
    assert_eq!(after(CHUNK_BUDGET), 16, "within a chunk's budget but not half: as it was");
    assert_eq!(after(CHUNK_BUDGET + Duration::from_micros(1)), 8, "past it: halved");
    let slow: Vec<_> = (0..5).map(|_| after(3 * CHUNK_BUDGET)).collect();
    assert_eq!(slow, [4, 2, 1, 1, 1], "one at the least");
    let begun = |chunks| Batches::beginning_with(chunks).size();
    assert_eq!([0, 1, 5, 16, 17].map(begun), [1, 1, 5, 16, 16], "begun with as many, one at the least, the most at most");
    let mut held = Batches::within(Duration::from_secs(1));
    held.took(Duration::from_millis(400));
    assert_eq!(held.size(), 2, "held to its own budget, not a chunk's");
    held.took(Duration::from_millis(600));
    assert_eq!(held.size(), 2, "within it but not half: as it was");
    held.took(Duration::from_millis(1001));
    assert_eq!(held.size(), 1);
}

#[test]
fn a_quick_run_in_many_chunks_waits_for_the_device_a_batch_at_a_time() {
    // 64 × 64 is 16 × 32 of IDS' groups of 4 × 2: 512 chunks of one.
    let given = Given::new([64, 64], 0, &[]);
    let engine = first_engine();
    let plugin = Plugin::open(engine, open(IDS).expect("opened")).expect("compiled");
    let mut output = hashed(64 * 64, 3);
    // Held to a budget no wait passes, however loaded the machine: the
    // waits are the batches' alone.
    let quick = Batches::within(Duration::MAX);
    let waits = gpu_engine_waits_here();
    let run = plugin.run(engine, &given.frame(), &mut output, 1, quick).expect("the device ran it");
    let waited = gpu_engine_waits_here() - waits;
    assert_eq!(run, Ok(0), "it reads no picture");
    // Batches of 1, 2, 4 and 8, then 31 of 16 and the last one, and the
    // output read — 513 were it a wait a chunk.
    assert_eq!(waited, 4 + 31 + 1 + 1, "waits for 512 chunks");
    // Held to one no batch keeps: a wait a chunk, as before batches.
    let none = Batches::within(Duration::ZERO);
    let waits = gpu_engine_waits_here();
    plugin.run(engine, &given.frame(), &mut output, 1, none).expect("the device ran it").expect("not cut");
    assert_eq!(gpu_engine_waits_here() - waits, 512 + 1, "a wait a chunk");
}

#[test]
fn the_engines_pace_is_measured_once() {
    let engine = first_engine();
    let pace = Pace::of(engine).expect("measured");
    assert!(pace.chunk(1_000_000, 256) >= 1);
    assert_eq!(engine.plugin_pace.get(), Some(&pace), "kept on the engine");
    assert_eq!(Pace::of(engine), Some(pace));
}

#[test]
fn a_pace_a_clone_of_the_engine_measures_is_the_engines() {
    // A run told unwaited is handed a clone of the engine (`told_body`):
    // what it measured was the clone's alone, measured again at every run,
    // till 2026-11-25. An engine of the test's own, its pace unmeasured.
    let _turn = a_device_of_its_own();
    let engine = gpu_engine_open_first();
    assert!(!engine.is_null(), "{}", crate::testing::last_error());
    // SAFETY: opened above, closed below once the clone is gone.
    let theirs = unsafe {
        let clone = (*engine).clone();
        let measured = Pace::of(&clone).expect("measured");
        drop(clone);
        ((*engine).plugin_pace.get().copied(), measured)
    };
    // SAFETY: opened above, nothing of it held.
    unsafe { gpu_engine_close(engine) };
    assert_eq!(theirs.0, Some(theirs.1), "kept on the engine it is a clone of");
}

/// A probe's runs as the 512² probe's ran (🔬main PC, 11-18): `own` of
/// their own — the quicker of two jumping by 2 ms every other size — and
/// `turn` a turn beside it; and the turns each was given.
fn probe_runs(
    own: f64,
    turn: f64,
) -> (impl FnMut(u32) -> Option<f64>, std::rc::Rc<std::cell::RefCell<Vec<u32>>>) {
    let asked = std::rc::Rc::new(std::cell::RefCell::new(Vec::new()));
    let seen = asked.clone();
    let runs = move |turns: u32| {
        let jump = if seen.borrow().len() % 2 == 1 { 0.002 } else { 0.0 };
        seen.borrow_mut().push(turns);
        Some(own + jump + f64::from(turns) * turn)
    };
    (runs, asked)
}

#[test]
fn a_probe_is_paced_by_what_its_turns_add_not_by_its_runs_own_cost() {
    use super::pace::{MOST_TURNS, turn_time_of};
    let turn = 1e-6;
    let (runs, asked) = probe_runs(0.010, turn);
    let paced = turn_time_of(runs, 256, MOST_TURNS).expect("measured");
    // ↩️Stopped once a run passed 10 ms, a doubling's 2 ms jump over 512
    // turns: 4.9 µs a turn.
    assert!((paced / turn - 1.0).abs() < 0.25, "{paced:e} s a turn, for {turn:e}");
    assert_eq!(*asked.borrow(), [256, 256, 1024, 4096, 16384], "grown fourfold till they added 10 ms");
    // What the last growth added, 4,096 → 16,384 turns, the 2 ms its runs'
    // own cost fell by in it — not what every growth since the first did.
    let last = (12_288.0 * turn - 0.002) / 12_288.0;
    assert!((paced - last).abs() < 1e-12, "{paced:e} s a turn, the last growth's {last:e}");
}

#[test]
fn a_probe_whose_turns_never_add_enough_is_paced_at_the_most_turns() {
    use super::pace::{MOST_TURNS, turn_time_of};
    let (runs, asked) = probe_runs(0.010, 0.0);
    let paced = turn_time_of(runs, 1 << 12, MOST_TURNS).expect("measured");
    assert_eq!(asked.borrow().last(), Some(&MOST_TURNS));
    assert_eq!(paced, 0.012 / f64::from(MOST_TURNS), "the whole run over its turns: slower, never quicker");
    let failed = turn_time_of(|_| None, 1 << 12, MOST_TURNS);
    assert_eq!(failed, None, "a run the device did not make measures nothing");
}

// 🚨A probe's run is timed by the GPU's own clock where the device has one
// (`GpuClock`), else by the body's own (`OwnClock`; 🗣️브러시/렌더링
// 2026-12-09, ⓒ on the card gpu-engine-done-and-screen-tests-flicker-
// under-load): back from each wait for the GPU, the body waits for the job
// on the engine's turn to end — no time of the device's, and the pace is
// kept on the engine for the session. Each clock leaves it out: the
// body's is read beside the run's.
#[test]
fn a_probe_run_leaves_out_the_jobs_on_the_turn_it_waited_to_have_back() {
    use super::pace::{PROBE, runs};
    use crate::device::OwnClock;
    use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
    use std::time::Instant;
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    let plugin = Plugin::open(engine, open(PROBE).expect("the probe"))
        .unwrap_or_else(|why| panic!("the device refused the probe: {why}"));
    let held = Duration::from_millis(200);
    let over = AtomicBool::new(false);
    let started = AtomicU64::new(0);
    let (own, body_s, wall, behind) = std::thread::scope(|scope| {
        // Jobs on the turn `held` long, one handed as the last is through,
        // each counted as it starts.
        scope.spawn(|| {
            while !over.load(Ordering::Relaxed) {
                engine.on_thread(|| {
                    started.fetch_add(1, Ordering::Relaxed);
                    std::thread::sleep(held);
                });
            }
        });
        let timed = engine.on_thread(|| {
            // 🚨THE PREMISE IS THE TEST'S TO GIVE, AND IT IS A FACT: a job
            // started while the run went on — the run holds the turn but
            // where it waits, so a job that started then took the turn its
            // wait left. Run again till one did. ↩️A job handed behind the
            // run was taken for it (12-11, after three runs at the most on
            // 12-10): the job's thread may wake later than the run's wait
            // ends, and the run takes its turn back before the job has it —
            // 🔬저장's release gates, 12-13 03:11 · 03:33, a Surface with
            // three affected runs beside: 18.76 · 31.75 ms, no job in them.
            let deadline = Instant::now() + Duration::from_secs(20);
            let mut run = runs(engine, &plugin, 16);
            loop {
                while engine.jobs_handed_not_taken() == 0 && Instant::now() < deadline {
                    std::thread::yield_now();
                }
                let before = started.load(Ordering::Relaxed);
                let (wall, body_s) = (Instant::now(), OwnClock::start());
                let own = run(256)?;
                let (wall, body_s) = (wall.elapsed(), body_s.elapsed());
                let behind = started.load(Ordering::Relaxed) > before;
                if behind || Instant::now() >= deadline {
                    return Some((own, body_s, wall, behind));
                }
            }
        });
        over.store(true, Ordering::Relaxed);
        timed.expect("the device ran the probe")
    });
    assert!(behind, "⛔premise: no job took the run's turn in 20 s of runs");
    assert!(wall >= held, "a job of {held:?} ran inside a run of {wall:?}");
    // A job of `held` behind its first wait at the least: a GPU done within
    // half of that leaves half of it out.
    let half = held.as_secs_f64() / 2.0;
    for (clock, own) in [("the run's", own), ("the body's", body_s.as_secs_f64())] {
        let left_out = wall.as_secs_f64() - own;
        assert!(left_out >= half, "{clock}: {own} s its own of {wall:?}, behind jobs of {held:?}");
    }
}

// A probe's run on a device with a clock of its own is timed by it
// (`GpuClock`): what another handed the GPU ahead of the run, which the
// run's waits wait out, is not the device's pace. 🔬By the body's own
// clock, beside bursts of another's work handed unwaited, the Surface's
// pace read up to thirty times slower (device.rs's `GpuClock`). The work
// handed ahead holds the GPU well past the run's own, as long as this
// machine's GPU takes (`clears_past`) — the run held to it read alone
// right beside it, the least of a few runs (`testing::least_took`), in
// one pair of many at the least (`testing::one_pair_holds`).
#[test]
fn a_probe_run_leaves_out_the_work_handed_the_gpu_ahead_of_it() {
    use super::pace::{PROBE, runs};
    use crate::testing::{least_took, one_pair_holds};
    use std::time::Duration;
    let turn = a_device_of_its_own();
    let engine = &turn.engine();
    if engine.queue.clock.is_none() {
        return;
    }
    let plugin = Plugin::open(engine, open(PROBE).expect("the probe"))
        .unwrap_or_else(|why| panic!("the device refused the probe: {why}"));
    let mut run = runs(engine, &plugin, 16);
    let alone = run(256).expect("the device ran the probe");
    let past = Duration::from_secs_f64(8.0 * alone).max(Duration::from_millis(1));
    let ahead = crate::testing::clears_past(engine, past)
        .unwrap_or_else(|| panic!("⛔premise: {}, the run {alone} s alone", crate::testing::last_error()));
    let held = one_pair_holds(
        || {
            let heavy = least_took(engine, &|| {}, &|| ahead.submit(engine)).expect("the clock read");
            ahead.submit(engine);
            (heavy.as_secs_f64(), run(256).expect("the device ran the probe"))
        },
        |(heavy, own)| own * 2.0 < heavy,
    );
    assert!(held.is_ok(), "the work ahead alone and the run behind it, read in pairs ({alone} s alone): {held:?}");
}

/// `words`, a picture over `whole` — (left, top, right, bottom) — at
/// `at`'s (left, top, width, height), row after row: clear past `whole`.
fn cropped(words: &[u32], [left, top, right, bottom]: [i32; 4], [x0, y0, width, height]: [i32; 4]) -> Vec<u32> {
    let mut out = Vec::with_capacity((width * height).max(0) as usize);
    for y in y0..y0 + height {
        for x in x0..x0 + width {
            let inside = (left..right).contains(&x) && (top..bottom).contains(&y);
            out.push(if inside { words[((y - top) * (right - left) + (x - left)) as usize] } else { 0 });
        }
    }
    out
}

/// A chain's tiles over `rect`, each pixel its place hashed by `seed`, and
/// those words row after row over the tiles' pixels.
fn chain_tiles(engine: &crate::device::Engine, rect: TileRect, seed: u32) -> (wgpu::Buffer, Vec<u32>, [i32; 4]) {
    let side = TILE as i32;
    let whole = [rect.x0 * side, rect.y0 * side, (rect.x0 + rect.columns as i32) * side, (rect.y0 + rect.rows as i32) * side];
    let words = hashed(((whole[2] - whole[0]) * (whole[3] - whole[1])) as usize, seed);
    let tiles = put_over(engine, rect, whole, &le_bytes(&words)).expect("laid");
    (tiles, words, whole)
}

#[test]
fn a_run_over_a_chains_tiles_lays_on_them_what_the_cpu_draws() {
    // The CPU's run over the very pixels the tiles hold at the input's
    // place, what it drew put as a chain puts it — a pixel no alpha shows
    // zeroed (hashed words leave some at alpha 0, with colour). Past the
    // tiles the input reads clear: the second rectangle ends at x = 128,
    // inside the picture, and is two tiles high — a word past a row of
    // tiles' right edge is the next row's, so only the check makes it
    // clear (one row high, the word lay past the buffer, which this device
    // reads as 0). The second tells the plug-in a place 6 right of and 4
    // above where it lies on the tiles: the paper is not at the canvas's
    // origin.
    let engine = first_engine();
    let rects = [
        (TileRect { x0: -1, y0: 0, columns: 2, rows: 1 }, None, [0, 0]),
        (TileRect { x0: 0, y0: 0, columns: 1, rows: 2 }, Some([116, 16]), [-6, 4]),
    ];
    for (rect, origin, at) in rects {
        for (name, source, given) in &fixtures([37, 23]) {
            let base = given.frame();
            let [x, y] = origin.unwrap_or(base.in_origin);
            let reach = given.reach;
            let frame = Frame { in_origin: [x, y], out_origin: [x + reach, y + reach], ..base };
            let read = [x + at[0], y + at[1], frame.in_size[0], frame.in_size[1]];
            let (input, input_words, whole) = chain_tiles(engine, rect, 7);
            let layers: Vec<_> = (0..2).map(|slot| chain_tiles(engine, rect, 11 + slot)).collect();
            let cpu_input = cropped(&input_words, whole, read);
            let cpu_rows: Vec<u32> = layers.iter().flat_map(|(_, words, _)| cropped(words, whole, read)).collect();
            let kernel = open(source).unwrap_or_else(|refusal| panic!("refused: {refusal}"));
            let mut drawn = vec![0; (given.size[0] * given.size[1]) as usize];
            let cpu_far = kernel.render_far(&Frame { input: &cpu_input, rows: &cpu_rows, ..frame }, &mut drawn);
            let cpu_far = cpu_far.unwrap_or_else(|Cut| panic!("{name}: cut"));
            for word in &mut drawn {
                if *word >> 24 == 0 {
                    *word = 0;
                }
            }
            let [left, top] = frame.out_origin;
            let [left, top] = [left + at[0], top + at[1]];
            let put = [left, top, left + given.size[0], top + given.size[1]];
            let expected = put_over(engine, rect, put, &le_bytes(&drawn)).expect("put");
            let plugin = Plugin::open(engine, kernel).unwrap_or_else(|why| panic!("the device refused: {why}"));
            let rows: Vec<_> = layers.iter().map(|(tiles, _, _)| Tiled { tiles, rect }).collect();
            let made = rendered(&plugin, engine, &frame, at, Tiled { tiles: &input, rect }, &rows, None)
                .expect("the device ran it")
                .unwrap_or_else(|Cut| panic!("{name}: cut"));
            assert_eq!((made.rect, made.far), (rect, cpu_far), "{name}: the chain's tiles, read as far as on the CPU");
            let (made, expected) =
                (engine.read_buffer(made.tiles.buffer()).expect("read"), engine.read_buffer(&expected).expect("read"));
            let apart = made.chunks(4).zip(expected.chunks(4)).position(|(a, b)| a != b);
            assert_eq!(apart, None, "{name} over {rect:?}: the first word apart, tile after tile");
        }
    }
}

#[test]
fn an_endless_run_over_a_chains_tiles_is_told_it_was_cut() {
    // What the door's caller is told is only that it failed (abi_tests.rs,
    // a body handed over unwaited tells no more): that it was cut, not
    // failed on the device, is the run's own word.
    let engine = first_engine();
    let rect = TileRect { x0: 0, y0: 0, columns: 1, rows: 1 };
    let (input, _, _) = chain_tiles(engine, rect, 7);
    let kernel = open(ENDLESS).unwrap_or_else(|refusal| panic!("refused: {refusal}"));
    let plugin = Plugin::open(engine, kernel).unwrap_or_else(|why| panic!("the device refused: {why}"));
    let ran = rendered(&plugin, engine, &over([0, 0, 19, 7], &[]), [0, 0], Tiled { tiles: &input, rect }, &[], None);
    assert!(matches!(ran, Some(Err(Cut))), "cut, not drawn nor failed");
}

/// The fixtures a run over a chain's tiles since another is held to, with
/// values for a picture tiles wide — the mirror's column and the far
/// reader's side inside it —, and how many tiles across and down a change
/// of one tile is drawn again over: its reach in tiles each side (`None`,
/// all of them — a mirror reads across the whole, a group that shares
/// runs whole).
fn since_fixtures() -> [(&'static str, &'static str, Vec<[i32; 4]>, Option<[u32; 2]>); 9] {
    [
        ("invert", INVERT, vec![], Some([1, 1])),
        ("blur", BLUR, vec![[3 << 16, 0, 0, 0]], Some([2, 2])),
        ("layer", LAYER, vec![[1, 0, 0, 0]], Some([1, 1])),
        ("row blur", ROW_BLUR, vec![], None),
        ("histogram", HISTOGRAM, vec![], None),
        ("group sum", GROUP_SUM, vec![], None),
        ("mirror", MIRROR, vec![[300, 0, 0, 0]], None),
        ("displace", DISPLACE, vec![], Some([2, 2])),
        ("beside", BESIDE, vec![[300, 0, 0, 0], [1, 0, 0, 0], [129, 0, 0, 0]], Some([3, 3])),
    ]
}

/// The frame a run over a chain's tiles is handed at `picture` — (left,
/// top, width, height), the input and the output alike, as the app's
/// (abi.rs's `Asked::frame`).
fn over(picture: [i32; 4], values: &[Value]) -> Frame<'_> {
    let [left, top, width, height] = picture;
    Frame {
        out_origin: [left, top],
        out_size: [width, height],
        in_origin: [left, top],
        in_size: [width, height],
        frame: 3,
        time_q16: 3 << 16,
        rate_q16: 24 << 16,
        scale_q16: 1 << 16,
        size: [width, height],
        fuel: 1_000_000,
        input: &[],
        rows: &[],
        values,
    }
}

/// A chain's input and two layers over `rect`, row after row over its
/// tiles' pixels, each pixel its place hashed by `seed`.
fn pictures(rect: TileRect, seed: u32) -> [Vec<u32>; 3] {
    let [left, top, right, bottom] = rect.pixels();
    let count = ((right - left) * (bottom - top)) as usize;
    std::array::from_fn(|k| hashed(count, seed + k as u32))
}

/// `before`, each pixel under `changed`'s tiles hashed again by `seed`.
fn changed_under(before: &[Vec<u32>; 3], rect: TileRect, changed: TileRect, seed: u32) -> [Vec<u32>; 3] {
    let [left, top, right, bottom] = rect.pixels();
    let [x0, y0, x1, y1] = changed.pixels();
    let fresh = pictures(rect, seed);
    std::array::from_fn(|k| {
        let mut words = before[k].clone();
        for y in y0.max(top)..y1.min(bottom) {
            for x in x0.max(left)..x1.min(right) {
                let at = ((y - top) * (right - left) + (x - left)) as usize;
                words[at] = fresh[k][at];
            }
        }
        words
    })
}

/// `pictures` laid on tiles over `rect`, as a chain holds them.
fn laid(rect: TileRect, pictures: &[Vec<u32>; 3]) -> Vec<wgpu::Buffer> {
    let engine = first_engine();
    pictures.iter().map(|words| put_over(engine, rect, rect.pixels(), &le_bytes(words)).expect("laid")).collect()
}

/// What a test's run is over ([`super::Over`]): its frame, held whole,
/// and the input's tiles and each row's over `rect`.
struct Held {
    frame: [i32; 12],
    size: [i32; 2],
    fuel: u32,
    values: Vec<Value>,
    input: wgpu::Buffer,
    rows: Vec<wgpu::Buffer>,
    rect: TileRect,
}

impl Held {
    fn of(frame: &Frame<'_>, input: Tiled, rows: &[Tiled]) -> Self {
        let Frame { out_origin: [ox, oy], out_size: [ow, oh], in_origin: [ix, iy], in_size: [iw, ih], .. } = *frame;
        let [frame_number, time, rate, scale] = [frame.frame, frame.time_q16, frame.rate_q16, frame.scale_q16];
        Held {
            frame: [ox, oy, ow, oh, ix, iy, iw, ih, frame_number, time, rate, scale],
            size: frame.size,
            fuel: frame.fuel,
            values: frame.values.to_vec(),
            input: input.tiles.clone(),
            rows: rows.iter().map(|row| row.tiles.clone()).collect(),
            rect: input.rect,
        }
    }
}

impl super::Over for Held {
    fn over<T>(&self, run: impl FnOnce(&Frame<'_>, Tiled, &[Tiled]) -> T) -> T {
        let [ox, oy, ow, oh, ix, iy, iw, ih, frame, time_q16, rate_q16, scale_q16] = self.frame;
        let frame = Frame {
            out_origin: [ox, oy],
            out_size: [ow, oh],
            in_origin: [ix, iy],
            in_size: [iw, ih],
            frame,
            time_q16,
            rate_q16,
            scale_q16,
            size: self.size,
            fuel: self.fuel,
            input: &[],
            rows: &[],
            values: &self.values,
        };
        let rows: Vec<Tiled> = self.rows.iter().map(|tiles| Tiled { tiles, rect: self.rect }).collect();
        run(&frame, Tiled { tiles: &self.input, rect: self.rect }, &rows)
    }
}

/// What [`Plugin::render_tiled_then`] told, asked on the engine's thread
/// as the app asks it and waited for here.
fn rendered(
    plugin: &Plugin,
    engine: &Engine,
    frame: &Frame<'_>,
    at: [i32; 2],
    input: Tiled,
    rows: &[Tiled],
    since: Option<Since>,
) -> Option<Result<PluginMade, Cut>> {
    let (tell, heard) = std::sync::mpsc::channel();
    let then = move |_: &Engine, ran| tell.send(ran).expect("heard");
    let held = Held::of(frame, input, rows);
    engine.on_thread(|| plugin.render_tiled_then(engine, held, at, (since, GivenUp::NEVER), then));
    heard.recv_timeout(Duration::from_secs(120)).expect("told")
}

/// `plugin`'s run over `tiles` — the input, then the layers — over
/// `rect`: the rectangle of tiles it made, their bytes and how far it read.
fn run_over(
    plugin: &Plugin,
    frame: &Frame<'_>,
    at: [i32; 2],
    rect: TileRect,
    tiles: &[wgpu::Buffer],
    since: Option<Since>,
) -> (TileRect, Vec<u8>, u32) {
    let engine = first_engine();
    let rows: Vec<_> = tiles[1..].iter().map(|tiles| Tiled { tiles, rect }).collect();
    let made = rendered(plugin, engine, frame, at, Tiled { tiles: &tiles[0], rect }, &rows, since)
        .expect("the device ran it")
        .unwrap_or_else(|Cut| panic!("cut"));
    (made.rect, engine.read_buffer(made.tiles.buffer()).expect("read"), made.far)
}

/// `before`, tiles over `rect`, with each of `again`'s — tiles over
/// `over`, inside it — laid in its place: what the app holds after a run
/// since another.
fn laid_again(mut before: Vec<u8>, rect: TileRect, again: &[u8], over: TileRect) -> Vec<u8> {
    let tile = TILE_BYTES as usize;
    for row in over.y0..over.y0 + over.rows as i32 {
        for column in over.x0..over.x0 + over.columns as i32 {
            let from = over.index_of(column, row).expect("its own") * tile;
            let to = rect.index_of(column, row).expect("inside the chain's") * tile;
            before[to..to + tile].copy_from_slice(&again[from..from + tile]);
        }
    }
    before
}

/// The first word two runs' tiles differ at.
fn first_word_apart(a: &[u8], b: &[u8]) -> Option<usize> {
    assert_eq!(a.len(), b.len(), "as many tiles");
    a.chunks(4).zip(b.chunks(4)).position(|(a, b)| a != b)
}

#[test]
fn a_run_since_another_laid_on_what_that_made_is_a_whole_runs_picture() {
    // 🚨Card first-ink ② (관제 2026-11-25 07:3x): every fixture — the ones
    // that read far, and by what they read — run since another and laid
    // over what that one made, held byte for byte to a whole run over the
    // same pictures: tiles changed in a corner, across a seam, past the
    // chain's tiles, all of them and none, the input and its layers alike,
    // the paper where the grid is and off it. A run since another is told
    // no less far than the whole run read.
    let engine = first_engine();
    let rect = TileRect { x0: -1, y0: 0, columns: 6, rows: 3 };
    let corner = TileRect { x0: -1, y0: 0, columns: 1, rows: 1 };
    let changes = [
        corner,
        TileRect { x0: 1, y0: 1, columns: 2, rows: 1 },
        TileRect { x0: 4, y0: 2, columns: 3, rows: 2 },
        rect,
        TileRect { x0: 2, y0: 1, columns: 0, rows: 0 },
    ];
    let [left, top, right, bottom] = rect.pixels();
    let before = pictures(rect, 7);
    let before_tiles = laid(rect, &before);
    let nows: Vec<_> = changes.iter().zip(40..).map(|(&changed, seed)| laid(rect, &changed_under(&before, rect, changed, seed))).collect();
    for at in [[0, 0], [-6, 4]] {
        // Inside the tiles, its edges off theirs.
        let picture = [left + 5 - at[0], top + 9 - at[1], right - left - 13, bottom - top - 20];
        for (name, source, values, drawn_again) in &since_fixtures() {
            let plugin = Plugin::open(engine, open(source).expect("opened")).expect("compiled");
            let values = of_words(values);
            let frame = over(picture, &values);
            let (_, made, far) = run_over(&plugin, &frame, at, rect, &before_tiles, None);
            for (&changed, now) in changes.iter().zip(&nows) {
                let (_, whole, whole_far) = run_over(&plugin, &frame, at, rect, now, None);
                let (again, drawn, again_far) = run_over(&plugin, &frame, at, rect, now, Some(Since { changed, far }));
                let apart = first_word_apart(&laid_again(made.clone(), rect, &drawn, again), &whole);
                assert_eq!(apart, None, "{name} at {at:?} since {changed:?}, drawn again over {again:?}");
                assert!(again_far >= whole_far, "{name} since {changed:?}: told {again_far}, the whole read {whole_far}");
                if changed == corner {
                    let [columns, rows] = drawn_again.unwrap_or([rect.columns, rect.rows]);
                    let expected = TileRect { columns, rows, ..corner };
                    assert_eq!(again, expected, "{name} at {at:?}: drawn again where its reach of the corner lies");
                }
            }
        }
    }
}

#[test]
fn a_run_since_another_lays_of_its_pictures_what_its_pixels_can_ask() {
    // 🚨Card first-ink (관제 2026-11-25 「입력 전체 깔기」): the input's plane
    // and each row's hold the pixels the dispatched workgroups draw and the
    // run before's far round them, as a whole run lays them, and are clear
    // past them. The layer fixture over 6 × 3 tiles, its corner tile
    // changed since a run that read 3: the 2 × 2 tiles a tile round it
    // drawn again — 256 × 256 pixels, 3 round them laid.
    let engine = first_engine();
    let rect = TileRect { x0: 0, y0: 0, columns: 6, rows: 3 };
    let [left, top, right, bottom] = rect.pixels();
    let (width, height) = (right - left, bottom - top);
    let tiles = laid(rect, &pictures(rect, 7));
    let plugin = Plugin::open(engine, open(LAYER).expect("opened")).expect("compiled");
    let values = of_words(&[[1, 0, 0, 0]]);
    let frame = over([left, top, width, height], &values);
    let rows: Vec<_> = tiles[1..].iter().map(|tiles| Tiled { tiles, rect }).collect();
    let planes = |since: Option<Since>| {
        let input = Tiled { tiles: &tiles[0], rect };
        let begun = engine.on_thread(|| plugin.begun(engine, &frame, [0, 0], input, &rows, (since, Laid::Asked, &GivenUp::NEVER)));
        let Some(Begun::Rendering(rendering)) = begun else { panic!("it draws") };
        let plane = |name: &str| {
            let bound = plugin.kernel.bindings();
            let number = bound.iter().find(|bound| bound.name == name).expect("it binds it").number;
            let (_, buffer) = rendering.chunking.bound.iter().find(|(bound, _)| *bound == number).expect("bound");
            le_words(&engine.read_buffer(buffer).expect("read"))
        };
        (plane(INPUT), plane(ROWS))
    };
    let changed = TileRect { x0: 0, y0: 0, columns: 1, rows: 1 };
    let (input, rows_laid) = planes(Some(Since { changed, far: 3 }));
    let (whole_input, whole_rows) = planes(None);
    let area = (width * height) as usize;
    let laid_at = |at: usize| {
        let (x, y) = ((at % area) as i32 % width, (at % area) as i32 / width);
        x < 256 + 3 && y < 256 + 3
    };
    for (name, ours, whole) in [("input", &input, &whole_input), ("rows", &rows_laid, &whole_rows)] {
        let count = if name == "rows" { 2 * area } else { area };
        let apart = (0..count).find(|&at| ours[at] != if laid_at(at) { whole[at] } else { 0 });
        assert_eq!(apart.map(|at| ((at % area) as i32 % width, (at % area) as i32 / width, at / area)), None, "{name}: (x, y, slot)");
        assert!((0..count).any(|at| !laid_at(at) && whole[at] != 0), "⛔CONTROL: {name} laid whole holds pixels past");
    }
}

/// An engine whose pace is said, not measured: 40 groups of 16 × 16 run in
/// the time one lane takes, as on an RTX 4080.
///
/// 🔬Asked of the first engine, a chunk was as many groups as the pace
/// measured there said — and the crate's release run, over a thousand tests
/// beside its probe, read a lane slow enough for all 256 groups to go at
/// once: red on land, green alone (2026-12-19).
fn a_paced_engine() -> &'static Engine {
    static PACED: OnceLock<Engine> = OnceLock::new();
    PACED.get_or_init(|| {
        let engine = an_engine_of_its_own();
        let lane = 4e-9;
        engine.plugin_pace.set(Pace::new(lane, lane / f64::from(40 * 16 * 16))).expect("a fresh engine's pace");
        engine
    })
}

/// How many chunks a run of `source` over `tiles` × `tiles` of a chain's
/// goes in with `fuel` a pixel, as the app's runs begin — or its cut.
fn chunks_of(source: &str, cut: bool, tiles: u32, values: &[[i32; 4]], fuel: u32) -> Result<usize, Cut> {
    chunks_told(source, cut, tiles, values, fuel, &GivenUp::NEVER)
}

/// [`chunks_of`] a run `given_up` tells of.
fn chunks_told(
    source: &str,
    cut: bool,
    tiles: u32,
    values: &[[i32; 4]],
    fuel: u32,
    given_up: &GivenUp,
) -> Result<usize, Cut> {
    let engine = a_paced_engine();
    let kernel = if cut { open(source) } else { open_uncut(source) };
    let plugin = Plugin::open(engine, kernel.expect("opened")).expect("compiled");
    let rect = TileRect { x0: 0, y0: 0, columns: tiles, rows: tiles };
    let [left, top, right, bottom] = rect.pixels();
    let values = of_words(values);
    let frame = Frame { fuel, ..over([left, top, right - left, bottom - top], &values) };
    let laid = laid(rect, &pictures(rect, 7));
    let input = Tiled { tiles: &laid[0], rect };
    match engine.on_thread(|| plugin.begun(engine, &frame, [0, 0], input, &[], (None, Laid::Whole, given_up))) {
        Some(Begun::Rendering(rendering)) => Ok(rendering.chunking.left.len()),
        Some(Begun::Cut) => Err(Cut),
        _ => panic!("it draws"),
    }
}

/// A render that loops ten turns and says its pixels spend what value 0
/// holds.
const SAYING: &str = "@compute @workgroup_size(16, 16)\nfn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {\n\
                      var n = 0u;\nfor (var i = 0u; i < 10u; i++) { n += at.x; }\nanicel_out(n | 0xff000000u);\n}\n\
                      fn anicel_reach() -> u32 { return 0u; }\n\
                      fn anicel_spends() -> u32 { return u32(anicel_value(0, 0)); }\n";

/// 🚨WHAT NOBODY ASKED FOR KEEPS THE DEVICE NO LONGER THAN A SCREEN'S
/// PICTURE: a run ahead of what it is for goes in chunks a sixth as large —
/// and as it always did once it is waited for.
#[test]
fn a_run_nobody_waits_for_yet_goes_in_chunks_of_a_screens_picture() {
    static WORD: AtomicU32 = AtomicU32::new(GivenUp::AHEAD);
    // SAFETY: the word lives for good.
    let given_up = unsafe { GivenUp::told_by(WORD.as_ptr()) };
    let spends = [[2_000_000, 0, 0, 0]];
    let told = |given_up: &GivenUp| chunks_told(SAYING, true, 2, &spends, 1 << 24, given_up).expect("not cut");
    let (ahead, waited) = (told(&given_up), told(&GivenUp::NEVER));
    assert!(ahead >= 4 * waited, "{ahead} ahead, {waited} waited for");
    WORD.store(0, Ordering::Relaxed);
    assert_eq!(told(&given_up), waited, "waited for by now");
}

/// Chunks that take longer each than a screen's picture, and how many of them
/// each batch took.
struct Counted {
    left: usize,
    sent: usize,
    batches: Vec<usize>,
}

impl Chunked for Counted {
    type Ended = Vec<usize>;

    fn goes_on(&self) -> bool {
        self.left > 0
    }

    fn submit_next(&mut self, _: &Engine) {
        std::thread::sleep(AHEAD_BUDGET + Duration::from_millis(1));
        self.left -= 1;
        self.sent += 1;
    }

    fn told(&self) -> Option<wgpu::Buffer> {
        None
    }

    fn heard(&mut self, _: &[u8]) -> Option<Self::Ended> {
        self.batches.push(std::mem::take(&mut self.sent));
        (!self.goes_on()).then(|| std::mem::take(&mut self.batches))
    }
}

/// And its batches keep what is asked meanwhile waiting no longer than that:
/// as many chunks as come back within it, and no more.
#[test]
fn a_run_nobody_waits_for_yet_goes_in_batches_of_a_screens_picture() {
    static WORD: AtomicU32 = AtomicU32::new(GivenUp::AHEAD);
    // SAFETY: the word lives for good.
    let ahead = unsafe { GivenUp::told_by(WORD.as_ptr()) };
    let engine = first_engine();
    let went = |given_up: GivenUp| {
        let (tell, told) = std::sync::mpsc::channel();
        let counted = Counted { left: 7, sent: 0, batches: Vec::new() };
        // A budget no batch takes, whatever else the machine does.
        let batches = Batches::within(Duration::from_secs(3600));
        engine.on_thread(|| {
            batched_then(engine, counted, batches, given_up, move |_, ran| {
                let _ = tell.send(ran);
            });
        });
        told.recv_timeout(Duration::from_secs(120)).expect("told").expect("it ran")
    };
    assert_eq!(went(ahead.clone()), [1; 7]);
    assert_eq!(went(GivenUp::NEVER), [1, 2, 4], "⛔CONTROL: waited for, they grow");
    let after = |given_up: &GivenUp, took: &[u64]| {
        let mut batches = given_up.held(Batches::default());
        took.iter().for_each(|took| batches.took(Duration::from_millis(*took)));
        batches.size()
    };
    assert_eq!(after(&ahead, &[1, 2, 4]), 8, "it grows while they come back soon");
    assert_eq!(after(&ahead, &[1, 2, 4, 20]), 4, "past a screen's picture it shrinks");
    assert_eq!(after(&ahead, &[1, 2, 12]), 4, "and near it stays");
    assert_eq!(after(&GivenUp::NEVER, &[1, 2, 4, 20]), 16, "⛔CONTROL: waited for, 20 ms is soon");
}

#[test]
fn a_run_goes_in_chunks_of_what_a_pixel_of_it_may_run() {
    // 🗣️a-plugin-render-makes-its-buffers-anew-each-time-Q1 (유저
    // 2026-12-18) 「플러그인이 자기 몫을 적는다」. On the greatest share a
    // chunk is the few groups one lane's time covers; what spends none of
    // it, or says it spends little, goes whole.
    let most = u32::MAX;
    let little = [[5_000, 0, 0, 0]];
    assert_eq!(chunks_of(INVERT, true, 2, &[], most), Ok(1), "it has no loop");
    assert_eq!(chunks_of(SAYING, true, 2, &little, most), Ok(1), "it says it spends little");
    assert_eq!(chunks_of(BLUR, true, 2, &[[1 << 16, 0, 0, 0]], most), Ok(1), "as Box blur says");
    let silent = SAYING.replace("anicel_spends", "spends");
    let whole = chunks_of(&silent, true, 2, &little, most).expect("not cut");
    // Two of its 16 rows of 16 groups in a chunk of 40.
    assert_eq!(whole, 8, "⛔CONTROL: one that says nothing may spend it all");
    assert_eq!(chunks_of(SAYING, true, 2, &[[-1, 0, 0, 0]], most), Ok(whole), "as one that says as much");
    assert_eq!(chunks_of(SAYING, false, 2, &little, most), Ok(whole), "nothing cuts an uncut one at what it says");
}

#[test]
fn a_pixel_that_spends_more_than_its_plugin_says_is_cut_on_the_device() {
    let ten = 10 * open(SAYING).expect("opened").loops()[0].turn as i32;
    let given = |says: i32| Given::new([19, 7], 0, &[[says, 0, 0, 0]]);
    assert_eq!(assert_alike("says enough", &given(ten), SAYING), Ok(()));
    assert_eq!(assert_alike("says a charge too few", &given(ten - 1), SAYING), Err(Cut));
}

#[test]
fn a_plugin_that_never_says_what_it_spends_is_cut_before_it_is_dispatched() {
    let body = "var n = 0u;\nloop { n += 1u; if n == 0u { break; } }\nreturn n;";
    let source = SAYING.replace("return u32(anicel_value(0, 0));", body);
    assert_eq!(chunks_of(&source, true, 1, &[], 5_000), Err(Cut));
    let mut given = Given::new([19, 7], 0, &[]);
    given.fuel = 5_000;
    assert_eq!(assert_alike("never says", &given, &source), Err(Cut));
    let rect = TileRect { x0: 0, y0: 0, columns: 1, rows: 1 };
    let tiles = laid(rect, &pictures(rect, 7));
    let frame = Frame { fuel: 5_000, ..over([0, 0, 64, 64], &[]) };
    let plugin = Plugin::open(first_engine(), open(&source).expect("opened")).expect("compiled");
    let told = rendered(&plugin, first_engine(), &frame, [0, 0], Tiled { tiles: &tiles[0], rect }, &[], None);
    assert!(matches!(told, Some(Err(Cut))), "a chain's run of it is told cut");
}

#[test]
fn a_run_since_another_that_asks_farther_than_was_laid_is_run_again_laid_whole() {
    // A blur of radius 3 told the run before read 0: the tile that changed
    // is drawn again alone, its pictures laid as far as its own pixels —
    // so its edges ask 3 past what was laid, and the run is run again over
    // the same tile laid whole: the tile a whole run draws, told far 3.
    let engine = first_engine();
    let rect = TileRect { x0: 0, y0: 0, columns: 3, rows: 3 };
    let [left, top, right, bottom] = rect.pixels();
    let values = of_words(&[[3 << 16, 0, 0, 0]]);
    let frame = over([left, top, right - left, bottom - top], &values);
    let tiles = laid(rect, &pictures(rect, 7));
    let plugin = Plugin::open(engine, open(BLUR).expect("opened")).expect("compiled");
    let middle = TileRect { x0: 1, y0: 1, columns: 1, rows: 1 };
    let (_, whole, _) = run_over(&plugin, &frame, [0, 0], rect, &tiles, None);
    let (again, drawn, far) = run_over(&plugin, &frame, [0, 0], rect, &tiles, Some(Since { changed: middle, far: 0 }));
    assert_eq!((again, far), (middle, 3), "the tile that changed alone, told as far as it read");
    let (tile, at) = (TILE_BYTES as usize, rect.index_of(1, 1).expect("inside") * TILE_BYTES as usize);
    assert_eq!(first_word_apart(&drawn, &whole[at..at + tile]), None, "the tile as a whole run draws it");
}

#[test]
fn a_run_since_a_run_since_another_is_told_the_farthest_of_both() {
    // 관제 2026-11-25 07:4x ①: what a run since another is told to have
    // read is the more of the two runs' — its pixels not drawn again read
    // as far as they did before. The beside fixture reads its layer 129
    // right of each pixel left of x 300, its own pixel past it: a change
    // at the right edge draws again only pixels that read their own; a
    // change after it under where the left ones read must still reach two
    // tiles back.
    let engine = first_engine();
    let rect = TileRect { x0: 0, y0: 0, columns: 6, rows: 2 };
    let [left, top, right, bottom] = rect.pixels();
    let values = of_words(&[[300, 0, 0, 0], [1, 0, 0, 0], [129, 0, 0, 0]]);
    let frame = over([left, top, right - left, bottom - top], &values);
    let plugin = Plugin::open(engine, open(BESIDE).expect("opened")).expect("compiled");
    let first = pictures(rect, 7);
    let (_, made, far) = run_over(&plugin, &frame, [0, 0], rect, &laid(rect, &first), None);
    assert_eq!(far, 129, "the left side's read");
    let right_edge = TileRect { x0: 5, y0: 0, columns: 1, rows: 2 };
    let second = changed_under(&first, rect, right_edge, 50);
    let since = Some(Since { changed: right_edge, far });
    let (again, drawn, far) = run_over(&plugin, &frame, [0, 0], rect, &laid(rect, &second), since);
    assert_eq!(again, TileRect { x0: 3, y0: 0, columns: 3, rows: 2 }, "right of x 300 alone, drawn again");
    assert_eq!(far, 129, "the far of the pixels not drawn again");
    let made = laid_again(made, rect, &drawn, again);
    let read_from = TileRect { x0: 3, y0: 0, columns: 1, rows: 2 };
    let third = laid(rect, &changed_under(&second, rect, read_from, 60));
    let (again, drawn, _) = run_over(&plugin, &frame, [0, 0], rect, &third, Some(Since { changed: read_from, far }));
    let (_, whole, _) = run_over(&plugin, &frame, [0, 0], rect, &third, None);
    assert_eq!(first_word_apart(&laid_again(made, rect, &drawn, again), &whole), None, "drawn again over {again:?}");
}

#[test]
fn a_run_since_another_that_read_farther_than_it_tells_its_own_far() {
    // 관제 2026-11-25 07:4x ①, the other side of the more of the two: where
    // the pixels a run since another drew again read farther than the run
    // before did, it is told their far — a change beside them later must
    // still draw them again. The displace fixture over an input that moves
    // no pixel reads nothing round it; the middle tile changed moves its
    // pixels as far as eight; a change right of it after draws it again.
    let engine = first_engine();
    let rect = TileRect { x0: 0, y0: 0, columns: 3, rows: 1 };
    let [left, top, right, bottom] = rect.pixels();
    let frame = over([left, top, right - left, bottom - top], &[]);
    let plugin = Plugin::open(engine, open(DISPLACE).expect("opened")).expect("compiled");
    let mut first = pictures(rect, 11);
    for word in &mut first[0] {
        *word = *word & 0xffff_0000 | 0x0404;
    }
    let (_, made, far) = run_over(&plugin, &frame, [0, 0], rect, &laid(rect, &first), None);
    assert_eq!(far, 0, "⛔premise: no pixel moved");
    let middle = TileRect { x0: 1, y0: 0, columns: 1, rows: 1 };
    let second = changed_under(&first, rect, middle, 51);
    let since = Some(Since { changed: middle, far });
    let (again, drawn, far) = run_over(&plugin, &frame, [0, 0], rect, &laid(rect, &second), since);
    assert_eq!(again, middle, "the changed tile alone");
    assert_eq!(far, 8, "its moved pixels' far, not the run before's");
    let made = laid_again(made, rect, &drawn, again);
    let beside = TileRect { x0: 2, ..middle };
    let third = laid(rect, &changed_under(&second, rect, beside, 61));
    let (again, drawn, _) = run_over(&plugin, &frame, [0, 0], rect, &third, Some(Since { changed: beside, far }));
    let (_, whole, _) = run_over(&plugin, &frame, [0, 0], rect, &third, None);
    assert_eq!(first_word_apart(&laid_again(made, rect, &drawn, again), &whole), None, "drawn again over {again:?}");
}
