//! 🚨A PLUGIN'S FLOATS ARE THE SAME BITS ON EVERY DEVICE: the device's run
//! held to the CPU's (tests.rs), over every operation on floats a plugin may
//! write and numbers of every size. The app draws one picture of a project
//! wherever it is opened, and what a plugin draws with floats is put through
//! answers of the host's own to keep it (fx_wgsl's same.rs): this is where a
//! driver, or a naga taken newer, that answers one its own way shows.
//!
//! 🗣️유저 2026-12-30: 「전플랫폼 동일결과는 지켜지는거지? 그거만 지켜지면 뭘
//! 하든 상관없어」 (card a-plugin-may-draw-with-floats-and-the-devices-limits).

use fx_wgsl::{open, sources};

use super::floats::{ASKED, SIDE, UNLIKE, by_the_cpu, draws, words};
use super::tests::{Given, apart_by_row, assert_alike};
use super::Plugin;
use crate::device::Engine;
use crate::testing::{a_device_of_its_own, first_engine};

/// A row a family of operations, each pixel its own numbers: any bits at all
/// at a third of the places, numbers of a picture's size at another and
/// parts of one at the last.
const EVERY_OPERATION: &str = "\
struct Two { m: mat3x2<f32>, n: mat2x3<f32> }

fn number(word: u32, kind: i32) -> f32 {
  if (kind == 0) { return bitcast<f32>(word); }
  if (kind == 1) { return f32(bitcast<i32>(word)) / 16777216.0; }
  return f32(word) / 4294967296.0;
}

fn bits(v: f32) -> u32 { return bitcast<u32>(v); }
fn bits2(v: vec2<f32>) -> u32 { return bits(v.x) ^ (bits(v.y) * 3u); }
fn bits3(v: vec3<f32>) -> u32 { return bits2(v.xy) ^ (bits(v.z) * 5u); }
fn bits4(v: vec4<f32>) -> u32 { return bits3(v.xyz) ^ (bits(v.w) * 7u); }

fn op(row: i32, a: f32, b: f32, c: f32) -> u32 {
  let v = vec3<f32>(a, b, c);
  switch row {
    case 0: { return bits(a + b); }
    case 1: { return bits(a - b); }
    case 2: { return bits(a * b); }
    case 3: { return bits(a * b + c); }
    case 4: { return bits(a * c - b * c); }
    case 5: { return bits(a / b); }
    case 6: { return bits(a / 49.0) ^ bits3(v / 255.0); }
    case 7: { return bits(sqrt(a)); }
    case 8: { return bits(a % b); }
    case 9: { return bits(-a) ^ bits(abs(b)); }
    case 10: { return bits(min(a, b)) ^ (bits(max(b, c)) * 3u) ^ bits(clamp(a, b, c)); }
    case 11: { return bits(floor(a)) ^ (bits(ceil(a)) * 3u); }
    case 12: { return bits(trunc(a)) ^ (bits(round(a * 0.5)) * 3u); }
    case 13: { return bits(fract(a)) ^ (bits(sign(b)) * 3u) ^ bits(step(a, b)) ^ bits(saturate(c)); }
    case 14: { return u32(a) ^ u32(i32(b)) ^ u32(a < b) ^ (u32(b == c) << 1u) ^ (u32(a >= c) << 2u); }
    case 15: { return bits(f32(bitcast<u32>(a))) ^ bits(f32(bitcast<i32>(b))); }
    case 16: { return bits(sin(a)); }
    case 17: { return bits(cos(a)); }
    case 18: { return bits(tan(a)); }
    case 19: { return bits(asin(a)); }
    case 20: { return bits(acos(a)); }
    case 21: { return bits(atan(a)); }
    case 22: { return bits(atan2(a, b)); }
    case 23: { return bits(sinh(a)); }
    case 24: { return bits(cosh(a)); }
    case 25: { return bits(tanh(a)); }
    case 26: { return bits(asinh(a)); }
    case 27: { return bits(acosh(a)); }
    case 28: { return bits(atanh(a)); }
    case 29: { return bits(exp(a)); }
    case 30: { return bits(exp2(a)); }
    case 31: { return bits(log(a)); }
    case 32: { return bits(log2(a)); }
    case 33: { return bits(pow(a, b)); }
    case 34: { return bits(inverseSqrt(a)) ^ bits(radians(b)) ^ bits(degrees(c)); }
    case 35: { return bits(mix(a, b, c)) ^ (bits(fma(a, b, c)) * 3u); }
    case 36: { return bits(smoothstep(a, b, c)); }
    case 37: { return bits(modf(a).fract) ^ (bits(modf(a).whole) * 3u); }
    case 38: { return bits(frexp(a).fract) ^ (u32(frexp(a).exp) * 3u) ^ bits(ldexp(b, i32(c))); }
    case 39: { return bits(dot(v, v.zxy)) ^ bits(length(v)) ^ bits(distance(v.xy, v.yz)); }
    case 40: { return bits3(normalize(v)) ^ bits2(normalize(v.xy)) ^ bits3(cross(v, v.yzx * 0.5)); }
    case 41: { return bits3(reflect(v, normalize(v.zxy))) ^ bits3(refract(normalize(v), normalize(v.zxy), 0.7)); }
    case 42: { return bits4(faceForward(vec4<f32>(v, a), vec4<f32>(b), vec4<f32>(c, v))); }
    case 43: {
      let two = Two(mat3x2<f32>(a, b, c, a, b, c), mat2x3<f32>(c, a, b, b, c, a));
      let square = two.m * two.n;
      return bits2(square[0]) ^ bits2(two.m * v) ^ bits3(v.xy * two.m) ^ bits3((two.n + two.n * 0.3)[1]) ^ bits2(transpose(two.n)[2]);
    }
    case 44: { return bits(determinant(mat3x3<f32>(v, v.zxy, v.yyx))) ^ bits(determinant(mat2x2<f32>(a, b, c, a))); }
    case 45: { return bits(determinant(mat4x4<f32>(a, b, c, 1.0, c, a, b, 0.5, b, b, a, c, 1.0, a, a, b))); }
    case 46: { return pack4x8unorm(vec4<f32>(v, 0.5)) ^ pack4x8snorm(vec4<f32>(v, -0.5)); }
    case 47: { return pack2x16unorm(v.xy) ^ pack2x16snorm(v.yz); }
    case 48: {
      let word = bitcast<u32>(a);
      return bits4(unpack4x8unorm(word)) ^ bits4(unpack4x8snorm(word)) ^ bits2(unpack2x16unorm(word)) ^ bits2(unpack2x16snorm(word));
    }
    case 49: { return pack2x16float(v.xy) ^ bits2(unpack2x16float(bitcast<u32>(c))) ^ bits(quantizeToF16(a * 0.7)); }
    default: { return bits(((a - b) - a) + b) ^ bits(a * 0.1 * 10.0) ^ bits((a + b) * 0.0); }
  }
}

@compute @workgroup_size(16, 4)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  let here = anicel_here();
  let kind = here.x % 3;
  let a = number(anicel_in(here.x, here.y), kind);
  let b = number(anicel_row(0, here.x, here.y), kind);
  let c = number(anicel_row(1, here.x, here.y), kind);
  anicel_out(op((here.y - 20) % 51, a, b, c));
}

fn anicel_reach() -> u32 { return 0u; }";

#[test]
fn every_operation_on_floats_is_the_cpus_to_the_bit() {
    // Every row twice, a hundred and seventy of each kind of number in it.
    let given = Given::new([510, 102], 0, &[]);
    let apart = apart_by_row(&given, EVERY_OPERATION, |y| format!("case {}", y % 51));
    assert_eq!(apart, Vec::<String>::new());
}

/// A group's shared memory and its variables hold a float as it is, and a
/// loop that turns by one turns as often.
#[test]
fn a_float_kept_anywhere_is_the_cpus_to_the_bit() {
    let source = "\
struct Kept { at: vec2<f32>, row: array<f32, 3> }
var<workgroup> cells: array<Kept, 64>;
var<private> last: Kept;
fn halved(x: ptr<function, f32>) { *x = *x / 3.0; }

@compute @workgroup_size(8, 8)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  let here = anicel_here();
  let color = unpack4x8unorm(anicel_in(here.x, here.y));
  cells[i] = Kept(color.xy * vec2<f32>(here), array<f32, 3>(color.z, sin(color.w * 9.0), pow(color.x, 2.2)));
  workgroupBarrier();
  var sum = vec2<f32>(0.0);
  var weight = 0.0;
  for (var o = 0u; o < 64u; o++) {
    let near = exp(-0.01 * dot(cells[o].at - cells[i].at, cells[o].at - cells[i].at));
    weight += near;
    sum += near * vec2<f32>(cells[o].row[o % 3u], cells[o].at.y);
  }
  last = Kept(sum / weight, array<f32, 3>(weight, sum.x, 0.0));
  halved(&last.row[0]);
  loop { last.row[2] += 0.1; continuing { break if last.row[2] > color.x; } }
  anicel_out(bitcast<u32>(last.at.x + last.at.y * last.row[0]) ^ bitcast<u32>(last.row[2] + last.row[1]));
}

fn anicel_reach() -> u32 { return 0u; }"
        .replace("fn halved(x: ptr<function, f32>) { *x = *x / 3.0; }\n", "fn halved(x: ptr<private, f32>) { *x = *x / 3.0; }\n");
    assert_eq!(assert_alike("kept", &Given::new([72, 40], 0, &[]), &source), Ok(()));
}

/// 🚨Intel's driver (32.0.101.8425, Arc 140V, D3D12) went the wrong way in a
/// `switch` over a word of a group's shared memory: 3,752 of 4,096 answers
/// of this kernel's (2026-12-30, card an-intel-driver-takes-a-switch-over-
/// shared-arrays-wrongly). A plugin is given to a device with each one taken
/// apart into `if`s (fx_wgsl's same.rs).
#[test]
fn a_way_chosen_by_a_groups_memory_is_the_cpus() {
    let source = "\
var<workgroup> places: array<u32, 64>;
var<workgroup> kinds: array<u32, 64>;
var<workgroup> sizes: array<u32, 64>;

@compute @workgroup_size(8, 8)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  let here = anicel_here();
  let word = anicel_in(here.x, here.y);
  places[i] = word % 4u;
  kinds[i] = (word >> 8u) % 3u;
  sizes[i] = i + 1u;
  workgroupBarrier();
  var now = 0u;
  for (var o = 0u; o < 64u; o++) {
    if (places[o] == word % 4u) {
      switch kinds[o] {
        case 0u: { now = now + sizes[o]; }
        case 1u: { now = sizes[o]; }
        default: { }
      }
    }
  }
  anicel_out(now);
}

fn anicel_reach() -> u32 { return 0u; }";
    assert_eq!(assert_alike("ways", &Given::new([64, 64], 0, &[]), source), Ok(()));
}

/// `source` opened on `engine`, or what it is refused with.
fn refusal(engine: &Engine, source: &str) -> Option<String> {
    let kernel = open(source).unwrap_or_else(|refusal| panic!("refused: {refusal}"));
    Plugin::open(engine, kernel).err()
}

#[test]
fn a_device_is_asked_of_floats_by_the_first_plugin_that_holds_one() {
    let _turn = a_device_of_its_own();
    let engine = Engine::open_first().expect("the adapter");
    assert_eq!(refusal(&engine, sources::INVERT.wgsl), None);
    assert_eq!(engine.plugin_floats.get(), None, "an integer plugin asks nothing");
    assert_eq!(refusal(&engine, sources::FLOAT), None);
    assert_eq!(engine.plugin_floats.get(), Some(&true), "kept for the run, every clone's");
}

#[test]
fn a_device_that_works_floats_out_its_own_way_opens_no_plugin_that_holds_one() {
    let _turn = a_device_of_its_own();
    let engine = Engine::open_first().expect("the adapter");
    engine.plugin_floats.set(false).expect("a fresh engine's");
    assert_eq!(refusal(&engine, sources::FLOAT).as_deref(), Some(UNLIKE));
    assert_eq!(refusal(&engine, sources::INVERT.wgsl), None, "one of integers opens");
}

/// What a device that cuts the rest off a sum and a product would draw is
/// another picture at half its pixels, and one word apart is told.
#[test]
fn what_a_device_is_asked_tells_one_that_cuts_from_one_that_rounds() {
    let kernel = || open(ASKED).unwrap_or_else(|refusal| panic!("refused: {refusal}"));
    let mut right = by_the_cpu(&kernel());
    // 📐The true sum and the true product of two floats this near fit a
    // double's fifty-three bits.
    let (mut apart, rows) = (0, SIDE / 5);
    for (at, word) in words().into_iter().enumerate() {
        let a = f64::from(f32::from_bits(0x3f80_0000 | (word & 0x7f_ffff)));
        let b = f64::from(f32::from_bits(0x3e80_0000 | (word.wrapping_mul(2654435761) >> 9)));
        let exact = match at / SIDE % 5 {
            0 => a + b,
            1 => a * b,
            _ => continue,
        };
        let nearest = exact as f32;
        let cut = if f64::from(nearest) > exact { nearest.next_down() } else { nearest };
        assert_eq!(right[at], nearest.to_bits(), "pixel {at}");
        apart += usize::from(cut != nearest);
    }
    assert!((SIDE * rows * 2 / 3..SIDE * rows * 4 / 3).contains(&apart), "{apart} of {}", SIDE * rows * 2);
    assert_eq!(draws(first_engine(), kernel(), &right), Some(true));
    right[SIDE] ^= 1;
    assert_eq!(draws(first_engine(), kernel(), &right), Some(false));
}

/// 🚨A device may divide whole numbers wrongly where the number divided is
/// large (fx_wgsl's whole.wgsl has the one that does), so a plugin's are
/// divided by the host's own: by a number the text says, by one it reads,
/// signed and not.
#[test]
fn whole_numbers_divide_as_the_cpus() {
    let source = "\
@compute @workgroup_size(16, 4)
fn anicel_render(@builtin(global_invocation_id) at: vec3<u32>) {
  let here = anicel_here();
  let a = anicel_in(here.x, here.y) >> (u32(here.x & 3) * 8u);
  let b = anicel_row(0, here.x, here.y) >> (u32(here.y & 3) * 8u);
  let s = bitcast<i32>(a);
  let t = bitcast<i32>(b);
  var made = a / b;
  switch (here.y >> 2u) & 7 {
    case 0: { made = a % b; }
    case 1: { made = bitcast<u32>(s / t); }
    case 2: { made = bitcast<u32>(s % t); }
    case 3: { made = (a / 3u) ^ (a % 3u); }
    case 4: { made = (a / 200001u) ^ (a % 200001u); }
    case 5: { made = bitcast<u32>((s / -7) ^ (s % 10)); }
    case 6: { made = ((a >> 1u) + 24574u) / 49149u; }
    default: { }
  }
  anicel_out(made);
}

fn anicel_reach() -> u32 { return 0u; }";
    assert_eq!(assert_alike("divided", &Given::new([256, 128], 0, &[]), source), Ok(()));
}
