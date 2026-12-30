//! 🔬Whether a kernel's floats can answer the same on every device, and
//! what that costs (card a-plugin-may-draw-with-floats-and-the-devices-
//! limits, 2026-12-30). Run by hand on each kind of device:
//! `cargo test --release -p gpu_engine --lib -- --ignored --nocapture
//! --test-threads=1 same_floats`. What it prints of `held` and `whole` is to
//! be the same everywhere, to the letter; `raw` is what a device answers
//! left to itself.

use std::time::Instant;

use super::same_floats_pass::{Way, turned};
use crate::testing::first_engine;

const WAYS: [Way; 4] = [Way::Raw, Way::Light, Way::Held, Way::Whole];

struct Rig {
    name: String,
    device: wgpu::Device,
    queue: wgpu::Queue,
}

impl Rig {
    fn new() -> Rig {
        Rig::of(&first_engine().adapter)
    }

    fn of(adapter: &wgpu::Adapter) -> Rig {
        let info = adapter.get_info();
        println!("DEVICE {} · {:?} · {} {}", info.name, info.backend, info.driver, info.driver_info);
        let asked = adapter.request_device(&wgpu::DeviceDescriptor {
            label: Some("same floats"),
            required_limits: wgpu::Limits::downlevel_defaults(),
            ..Default::default()
        });
        let (device, queue) = pollster::block_on(asked).expect("a device");
        Rig { name: info.name, device, queue }
    }

    fn buffer(&self, bytes: u64, usage: wgpu::BufferUsages) -> wgpu::Buffer {
        let usage = usage | wgpu::BufferUsages::COPY_SRC | wgpu::BufferUsages::COPY_DST;
        self.device.create_buffer(&wgpu::BufferDescriptor { label: None, size: bytes, usage, mapped_at_creation: false })
    }

    fn holding(&self, words: &[u32], usage: wgpu::BufferUsages) -> wgpu::Buffer {
        let buffer = self.buffer(words.len() as u64 * 4, usage);
        let bytes: Vec<u8> = words.iter().flat_map(|word| word.to_le_bytes()).collect();
        self.queue.write_buffer(&buffer, 0, &bytes);
        buffer
    }

    fn pipeline(&self, source: &str, way: Way) -> wgpu::ComputePipeline {
        let began = Instant::now();
        let scope = self.device.push_error_scope(wgpu::ErrorFilter::Validation);
        let inner = self.device.push_error_scope(wgpu::ErrorFilter::Internal);
        let module = self.device.create_shader_module(wgpu::ShaderModuleDescriptor {
            label: None,
            source: wgpu::ShaderSource::Wgsl(turned(source, way).into()),
        });
        let made = self.device.create_compute_pipeline(&wgpu::ComputePipelineDescriptor {
            label: None,
            layout: None,
            module: &module,
            entry_point: Some("main"),
            compilation_options: wgpu::PipelineCompilationOptions::default(),
            cache: None,
        });
        if let Some(why) = pollster::block_on(inner.pop()).or(pollster::block_on(scope.pop())) {
            panic!("{way:?}: {why}");
        }
        println!("  compiled {way:?} in {} ms", began.elapsed().as_millis());
        made
    }

    /// Runs it `times` over in one submit: how many milliseconds went by.
    fn run(&self, pipeline: &wgpu::ComputePipeline, buffers: [&wgpu::Buffer; 3], groups: [u32; 2], times: u32) -> f64 {
        let entries: Vec<_> = (0..)
            .zip(buffers)
            .map(|(binding, buffer)| wgpu::BindGroupEntry { binding, resource: buffer.as_entire_binding() })
            .collect();
        let layout = pipeline.get_bind_group_layout(0);
        let group = self.device.create_bind_group(&wgpu::BindGroupDescriptor { label: None, layout: &layout, entries: &entries });
        let began = Instant::now();
        let mut encoder = self.device.create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        for _ in 0..times {
            let mut pass = encoder.begin_compute_pass(&wgpu::ComputePassDescriptor::default());
            pass.set_pipeline(pipeline);
            pass.set_bind_group(0, &group, &[]);
            pass.dispatch_workgroups(groups[0], groups[1], 1);
        }
        self.queue.submit([encoder.finish()]);
        self.device.poll(wgpu::PollType::wait_indefinitely()).expect("done");
        began.elapsed().as_secs_f64() * 1e3
    }

    fn read(&self, buffer: &wgpu::Buffer) -> Vec<u32> {
        let home = self.device.create_buffer(&wgpu::BufferDescriptor {
            label: None,
            size: buffer.size(),
            usage: wgpu::BufferUsages::MAP_READ | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let mut encoder = self.device.create_command_encoder(&wgpu::CommandEncoderDescriptor::default());
        encoder.copy_buffer_to_buffer(buffer, 0, &home, 0, buffer.size());
        self.queue.submit([encoder.finish()]);
        home.slice(..).map_async(wgpu::MapMode::Read, |mapped| mapped.expect("mapped"));
        self.device.poll(wgpu::PollType::wait_indefinitely()).expect("done");
        let words = home
            .slice(..)
            .get_mapped_range()
            .expect("mapped")
            .chunks_exact(4)
            .map(|word| u32::from_le_bytes(word.try_into().expect("four bytes")))
            .collect();
        home.unmap();
        words
    }

    /// Runs it over the picture's rows of groups, as many a submit as
    /// `rows`: how many milliseconds went by. ⛔Never the whole of a slow one
    /// at once: a submit that holds a tablet's GPU for seconds takes the
    /// device down.
    fn strips(&self, pipeline: &wgpu::ComputePipeline, buffers: [&wgpu::Buffer; 3], rows: u32, times: u32) -> f64 {
        (0..GROUPS)
            .step_by(rows as usize)
            .map(|row| {
                self.queue.write_buffer(buffers[2], 4, &(row * 16).to_le_bytes());
                self.run(pipeline, buffers, [GROUPS, rows.min(GROUPS - row)], times)
            })
            .sum()
    }

    /// The kernel's zero, and its knobs.
    fn told(&self, knobs: [f32; 8]) -> wgpu::Buffer {
        let words: Vec<u32> = [0; 4].into_iter().chain(knobs.map(f32::to_bits)).collect();
        self.holding(&words, wgpu::BufferUsages::UNIFORM)
    }
}

/// A number about nothing.
fn thrown(at: u32) -> u32 {
    let mut word = at.wrapping_mul(0x9e37_79b9) ^ 0x85eb_ca6b;
    word = (word ^ (word >> 16)).wrapping_mul(0x7feb_352d);
    word = (word ^ (word >> 15)).wrapping_mul(0x846c_a68b);
    word ^ (word >> 16)
}

fn hash(words: impl IntoIterator<Item = u32>) -> u64 {
    words.into_iter().fold(0xcbf2_9ce4_8422_2325, |hash, word| (hash ^ u64::from(word)).wrapping_mul(0x0000_0100_0000_01b3))
}

/// What the library holds a float to.
fn held(x: f32) -> f32 {
    if x.abs() < f32::from_bits(0x0100_0000) {
        0.0
    } else {
        x.clamp(-f32::MAX, f32::MAX)
    }
}

const HEAD: &str = "
@group(0) @binding(0) var<storage, read> seen: array<u32>;
@group(0) @binding(1) var<storage, read_write> told: array<u32>;
";

const COLUMNS: [&str; 19] = [
    "a + b", "a - b", "a * b", "a * b + c", "(a + b) - a", "a * c + b * c", "a / b", "sqrt |a|", "f32(u32)", "f32(i32)",
    "ceil", "b * 0.1 * 10", "sin", "cos", "exp", "log2", "pow", "fract", "near / 49",
];

const SUMS: &str = "
@compute @workgroup_size(64)
fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
  // Named, or its binding would be none where nothing is held.
  _ = same_told.zero.x;
  let i = gid.x * 3u;
  let at = gid.x * 19u;
  let a = bitcast<f32>(seen[i]);
  let b = bitcast<f32>(seen[i + 1u]);
  let c = bitcast<f32>(seen[i + 2u]);
  let near = f32(i32(seen[i] % 200001u) - 100000) * 0.001;
  told[at] = bitcast<u32>(a + b);
  told[at + 1u] = bitcast<u32>(a - b);
  told[at + 2u] = bitcast<u32>(a * b);
  told[at + 3u] = bitcast<u32>(a * b + c);
  told[at + 4u] = bitcast<u32>((a + b) - a);
  told[at + 5u] = bitcast<u32>(a * c + b * c);
  told[at + 6u] = bitcast<u32>(a / b);
  told[at + 7u] = bitcast<u32>(sqrt(abs(a)));
  told[at + 8u] = bitcast<u32>(f32(seen[i]));
  told[at + 9u] = bitcast<u32>(f32(bitcast<i32>(seen[i + 1u])));
  told[at + 10u] = bitcast<u32>(ceil(near));
  told[at + 11u] = bitcast<u32>(b * 0.1 * 10.0);
  told[at + 12u] = bitcast<u32>(sin(near));
  told[at + 13u] = bitcast<u32>(cos(near));
  told[at + 14u] = bitcast<u32>(exp(near));
  told[at + 15u] = bitcast<u32>(log2(abs(a)));
  told[at + 16u] = bitcast<u32>(pow(abs(near), 1.7));
  told[at + 17u] = bitcast<u32>(fract(near));
  told[at + 18u] = bitcast<u32>(near / 49.0);
}
";

/// Three floats each: any there are but what is no number, and as often two
/// close to each other, and the ends of the range.
fn floats(count: u32) -> Vec<u32> {
    let float = |word: u32| {
        let field = 2 + (word >> 23 & 255) % 253;
        word & 0x807f_ffff | field << 23
    };
    let near = |word: u32, to: u32| {
        let field = ((to >> 23 & 255) as i32 + (word >> 23 & 15) as i32 - 8).clamp(2, 254) as u32;
        word & 0x807f_ffff | field << 23
    };
    let ends = [0, 0x0100_0000, 0x7f7f_ffff, 0x3f80_0000, 0x3f7f_ffff, 0x3f80_0001, 0x8100_0001, 0xff7f_ffff];
    (0..count)
        .flat_map(|at| {
            let a = float(thrown(at * 3));
            let [b, c] = [1, 2].map(|k| thrown(at * 3 + k));
            match at % 4 {
                0 => [a, float(b), float(c)],
                1 => [a, near(b, a), near(c, a)],
                // A sum near one, as a picture's are.
                2 => [a & 0x807f_ffff | 0x3f00_0000, near(b, 0x3f00_0000), near(c, 0x3f00_0000)],
                _ => [ends[(a >> 5 & 7) as usize], ends[(b >> 5 & 7) as usize], near(c, a)],
            }
        })
        .collect()
}

/// What the nearest float is, an operation at a time.
fn by_hand([a, b, c]: [u32; 3]) -> [f32; 12] {
    let [x, y, z] = [a, b, c].map(|word| held(f32::from_bits(word)));
    let near = held((a % 200_001) as i32 as f32 - 100_000.0) * 0.001;
    let made = [
        x + y,
        x - y,
        x * y,
        held(x * y) + z,
        held(x + y) - x,
        held(x * z) + held(y * z),
        if y == 0.0 { if x == 0.0 { 0.0 } else { f32::MAX.copysign(x) } } else { x / y },
        x.abs().sqrt(),
        a as f32,
        b as i32 as f32,
        near.ceil(),
        held(y * 0.1) * 10.0,
    ];
    made.map(held)
}

#[test]
#[ignore = "a measurement, by hand on each kind of device"]
fn same_floats_answer() {
    let rig = Rig::new();
    let count = 1 << 18;
    let given = floats(count);
    let seen = rig.holding(&given, wgpu::BufferUsages::STORAGE);
    let told = rig.told([0.0; 8]);
    let columns = COLUMNS.len();
    let right: Vec<[f32; 12]> = given.chunks_exact(3).map(|three| by_hand(three.try_into().expect("three"))).collect();
    let source = format!("{HEAD}{SUMS}");
    let mut wholes: Vec<u32> = Vec::new();
    for way in [Way::Whole, Way::Raw, Way::Light, Way::Held] {
        let out = rig.buffer(u64::from(count) * columns as u64 * 4, wgpu::BufferUsages::STORAGE);
        rig.run(&rig.pipeline(&source, way), [&seen, &out, &told], [count / 64, 1], 1);
        let made = rig.read(&out);
        if way == Way::Whole {
            wholes.clone_from(&made);
        }
        for (column, name) in COLUMNS.iter().enumerate() {
            let of = |words: &[u32], row: usize| words[row * columns + column];
            let rows = 0..count as usize;
            let mut wrong = [0_u32; 2];
            let mut first = None;
            for row in rows.clone() {
                let word = of(&made, row);
                let should = right[row].get(column).map_or_else(|| of(&wholes, row), |x| x.to_bits());
                if word != should {
                    let held = held(f32::from_bits(word)).to_bits();
                    wrong[usize::from(held != should)] += 1;
                    if held != should && first.is_none() {
                        first = Some((given[row * 3], given[row * 3 + 1], given[row * 3 + 2], word, should));
                    }
                }
            }
            let hash = hash(rows.map(|row| of(&made, row)));
            let by = if column < 12 { "by hand" } else { "whole" };
            println!(
                "ANSWER {way:?} · {name} · {hash:016x} · not {by}: {} by its ends or sign alone, {} more {}",
                wrong[0],
                wrong[1],
                first.map_or_else(String::new, |(a, b, c, is, should)| format!(
                    "(a {a:08x} b {b:08x} c {c:08x}: {is:08x}, should {should:08x})"
                ))
            );
            if matches!(way, Way::Held | Way::Whole) {
                assert_eq!(wrong, [0, 0], "{way:?} {name}");
            }
        }
    }
}

/// The picture's groups each way, of 16 pixels.
const GROUPS: u32 = 64;

const PICTURE: &str = "
const WIDE: i32 = 1024;

fn pixel(x: i32, y: i32) -> u32 {
  if (x < 0 || y < 0 || x >= WIDE || y >= WIDE) {
    return 0u;
  }
  return seen[y * WIDE + x];
}

fn weighed(word: u32) -> vec4<f32> {
  let bytes = vec4<u32>(word & 255u, (word >> 8u) & 255u, (word >> 16u) & 255u, word >> 24u);
  let straight = vec4<f32>(bytes) / 255.0;
  return vec4<f32>(straight.xyz * straight.w, straight.w);
}

fn straight(all: vec4<f32>) -> vec4<f32> {
  if (all.w <= 0.0) {
    return vec4<f32>(0.0);
  }
  return vec4<f32>(all.xyz / all.w, all.w);
}

// The pixel of an invocation of the strip that runs.
fn place(id: vec3<u32>) -> vec2<u32> {
  return vec2<u32>(id.x, id.y + same_told.zero.y);
}

fn write(gid: vec2<u32>, color: vec4<f32>) {
  let bytes = vec4<u32>(clamp(color, vec4<f32>(0.0), vec4<f32>(1.0)) * 255.0 + 0.5);
  told[i32(gid.y) * WIDE + i32(gid.x)] = bytes.x | (bytes.y << 8u) | (bytes.z << 16u) | (bytes.w << 24u);
}
";

/// The SDK's own example, its values the knobs.
const RIPPLE: &str = "
fn between(x: f32, y: f32) -> vec4<f32> {
  let corner = floor(vec2<f32>(x, y));
  let at = vec2<i32>(corner);
  let part = vec2<f32>(x, y) - corner;
  let above = mix(weighed(pixel(at.x, at.y)), weighed(pixel(at.x + 1, at.y)), part.x);
  let below = mix(weighed(pixel(at.x, at.y + 1)), weighed(pixel(at.x + 1, at.y + 1)), part.x);
  return straight(mix(above, below, part.y));
}

@compute @workgroup_size(16, 16)
fn main(@builtin(global_invocation_id) id: vec3<u32>) {
  let gid = place(id);
  let here = vec2<f32>(vec2<i32>(gid));
  let center = same_told.knobs[0].xy;
  let height = same_told.knobs[0].z;
  let wave = max(same_told.knobs[0].w, 1.0);
  let turn = radians(same_told.knobs[1].x);
  let out = here - center;
  let far = length(out);
  let size = vec2<f32>(vec2<i32>(WIDE, WIDE));
  let fade = max(1.0 - 2.0 * far / max(min(size.x, size.y), 1.0), 0.0);
  let moved = height * fade * sin(radians(360.0) * far / wave - turn);
  let source = here + moved * out / max(far, 1.0);
  write(gid, between(source.x, source.y));
}
";

/// A Gaussian over 81 pixels, each weighed where it is read, as a maker
/// writes one first.
const BLUR: &str = "
@compute @workgroup_size(16, 16)
fn main(@builtin(global_invocation_id) id: vec3<u32>) {
  let gid = place(id);
  let sigma = same_told.knobs[1].y;
  let radius = i32(same_told.knobs[1].z);
  var sum = vec4<f32>(0.0);
  var all = 0.0;
  for (var y = -radius; y <= radius; y = y + 1) {
    for (var x = -radius; x <= radius; x = x + 1) {
      let weight = exp(-f32(x * x + y * y) / (2.0 * sigma * sigma));
      sum = sum + weighed(pixel(i32(gid.x) + x, i32(gid.y) + y)) * weight;
      all = all + weight;
    }
  }
  write(gid, straight(sum / all));
}
";

/// The same blur a row at a time, as one who minds its speed writes it: the
/// weights by a table, sums and products alone.
const ROWS: &str = "
@compute @workgroup_size(16, 16)
fn main(@builtin(global_invocation_id) id: vec3<u32>) {
  let gid = place(id);
  let step = same_told.knobs[1].w;
  var sum = weighed(pixel(i32(gid.x), i32(gid.y))) * step;
  var weight = step;
  for (var x = 1; x <= 24; x = x + 1) {
    weight = weight * 0.9;
    let two = weighed(pixel(i32(gid.x) + x, i32(gid.y))) + weighed(pixel(i32(gid.x) - x, i32(gid.y)));
    sum = sum + two * weight;
  }
  write(gid, straight(sum));
}
";

#[test]
#[ignore = "a measurement, by hand on each kind of device"]
fn same_floats_cost() {
    let rig = Rig::new();
    let side = 1024_usize;
    let picture: Vec<u32> = (0..side * side)
        .map(|at| {
            let (x, y) = ((at % side) as u32, (at / side) as u32);
            let there = (x / 32 + y / 32) % 3 != 0;
            let alpha = if there { 255 - (x ^ y) % 90 } else { 0 };
            (x / 4) | (y / 4) << 8 | (thrown(at as u32) & 0x3f) << 16 | alpha << 24
        })
        .collect();
    let seen = rig.holding(&picture, wgpu::BufferUsages::STORAGE);
    let told = rig.told([500.3, 511.7, 14.6, 73.9, 33.3, 1.7, 4.0, 0.054]);
    for (name, body) in [("ripple", RIPPLE), ("blur of 81", BLUR), ("blur of a row", ROWS)] {
        let source = format!("{HEAD}{PICTURE}{body}");
        let mut whole: Vec<u32> = Vec::new();
        let mut raw = 0.0;
        let mut made: Vec<(Way, f64, Vec<u32>)> = Vec::new();
        for way in WAYS {
            let pipeline = rig.pipeline(&source, way);
            let out = rig.buffer((side * side * 4) as u64, wgpu::BufferUsages::STORAGE);
            let buffers = [&seen, &out, &told];
            rig.queue.write_buffer(&told, 4, &0_u32.to_le_bytes());
            let row = rig.run(&pipeline, buffers, [GROUPS, 1], 1);
            let row = row.min(rig.run(&pipeline, buffers, [GROUPS, 1], 1)).max(0.01);
            let rows = (40.0 / row).clamp(1.0, f64::from(GROUPS)) as u32;
            let whole_ms = rig.strips(&pipeline, buffers, rows, 1);
            let times = if rows == GROUPS { (60.0 / whole_ms).clamp(1.0, 100.0) as u32 } else { 1 };
            let mut all: Vec<f64> =
                (0..5).map(|_| rig.strips(&pipeline, buffers, rows, times) / f64::from(times)).collect();
            all.sort_by(f64::total_cmp);
            if way == Way::Raw {
                raw = all[2];
            }
            let words = rig.read(&out);
            if way == Way::Whole {
                whole.clone_from(&words);
            }
            made.push((way, all[2], words));
        }
        for (way, ms, words) in made {
            let apart = words.iter().zip(&whole).filter(|(a, b)| a != b).count();
            // What is wholly clear shows no colour.
            let shown = |word: u32| if word >> 24 == 0 { 0 } else { word };
            let seen_apart = words.iter().zip(&whole).filter(|&(&a, &b)| shown(a) != shown(b)).count();
            let most = words
                .iter()
                .zip(&whole)
                .flat_map(|(&a, &b)| shown(a).to_le_bytes().into_iter().zip(shown(b).to_le_bytes()).map(|(a, b)| a.abs_diff(b)))
                .max();
            println!(
                "COST {name} · {way:?} · {ms:.3} ms · {:.2} times raw · {:016x} · {apart} pixels not whole's, {seen_apart} of them seen, by {} at most",
                ms / raw,
                hash(words),
                most.unwrap_or(0)
            );
            if way == Way::Held {
                assert_eq!(apart, 0, "{name}");
            }
        }
    }
}

const EDGES: &str = "
var<private> own: array<u32, 5>;
var<workgroup> shared_words: array<u32, 5>;

@compute @workgroup_size(1)
fn main(@builtin(global_invocation_id) gid: vec3<u32>) {
  _ = same_told.zero.x;
  let past = seen[0];
  let below = bitcast<i32>(seen[1]);
  var here = array<u32, 5>(11u, 12u, 13u, 14u, 15u);
  let let_there = array<u32, 5>(21u, 22u, 23u, 24u, 25u);
  for (var i = 0u; i < 5u; i = i + 1u) {
    own[i] = 31u + i;
    shared_words[i] = 41u + i;
  }
  var v = vec4<u32>(51u, 52u, 53u, 54u);
  told[0] = own[past];
  told[1] = own[below];
  told[2] = shared_words[past];
  told[3] = shared_words[below];
  told[4] = here[past];
  told[5] = here[below];
  told[6] = let_there[past];
  told[7] = v[past];
  told[8] = v[below];
  here[past] = 99u;
  told[9] = here[4];
  told[10] = here[0];
  own[below] = 98u;
  told[11] = own[0];
  told[12] = own[4];
  let big = bitcast<f32>(seen[2]);
  told[13] = u32(big);
  told[14] = bitcast<u32>(i32(big));
  told[15] = u32(-big);
  told[16] = bitcast<u32>(i32(-big));
  told[17] = u32(big * 1e-12);
  let zero = seen[3];
  told[18] = 7u / zero;
  told[19] = 7u % zero;
  told[20] = bitcast<u32>(bitcast<i32>(seen[4]) / below);
  told[21] = 1u << (past + 24u);
  told[22] = seen[4] >> (past + 25u);
  told[23] = extractBits(seen[1], past + 16u, past + 6u);
}
";

/// What a kernel is answered past the ends of things.
#[test]
#[ignore = "a measurement, by hand on each kind of device"]
fn same_floats_edges() {
    let rig = Rig::new();
    let seen = rig.holding(&[9, u32::MAX, 1e12_f32.to_bits(), 0, 0x8000_0000], wgpu::BufferUsages::STORAGE);
    let told = rig.told([0.0; 8]);
    let out = rig.buffer(24 * 4, wgpu::BufferUsages::STORAGE);
    let source = format!("{HEAD}{EDGES}");
    rig.run(&rig.pipeline(&source, Way::Raw), [&seen, &out, &told], [1, 1], 1);
    let names = [
        "own[9]", "own[-1]", "shared[9]", "shared[-1]", "here[9]", "here[-1]", "let[9]", "vec4[9]", "vec4[-1]",
        "here[4] after here[9] = 99", "here[0]", "own[0] after own[-1] = 98", "own[4]", "u32(1e12)", "i32(1e12)", "u32(-1e12)",
        "i32(-1e12)", "u32(1)", "7 / 0", "7 % 0", "least / -1", "1 << 33", ">> 34", "extractBits past",
    ];
    for (name, word) in names.iter().zip(rig.read(&out)) {
        println!("EDGE {name} = {word} ({word:#x})");
    }
}

/// What a group's invocations do to one another's memory. `raw_…` leaves the
/// order to the device; `step_…` is the same program with the group walked in
/// step: whoever takes part in what may collide says so in its own cell, all
/// wait, and each goes over what was asked in the order of the invocations.
/// `NN` is how many a group is, `WHAT` the program.
const RACES: &str = "
const N = NNu;
const CELLS = 16u;
const NOWHERE = 0xffffffffu;
const ADD = 0u;
const PUT = 1u;
const PUT_IF = 2u;

struct Asked { at: u32, what: u32, by: u32, like: u32 }
var<workgroup> cells: array<atomic<u32>, CELLS>;
var<workgroup> plain: array<u32, N>;
var<workgroup> asked: array<Asked, N>;
var<workgroup> going_on: atomic<u32>;
var<workgroup> on: u32;
var<workgroup> sum: u32;

fn thrown(at: u32) -> u32 {
  var word = (at * 0x9e3779b9u) ^ 0x85ebca6bu;
  word = (word ^ (word >> 16u)) * 0x7feb352du;
  word = (word ^ (word >> 15u)) * 0x846ca68bu;
  return word ^ (word >> 16u);
}

fn applied(now: u32, a: Asked) -> u32 {
  let put = select(a.by, now, a.what == PUT_IF && now != a.like);
  return select(put, now + a.by, a.what == ADD);
}

// The same by the ways of a switch, asked apart: whether the device's
// compiler takes them as they are written.
fn applied_by_ways(now: u32, a: Asked) -> u32 {
  switch a.what {
    case ADD: { return now + a.by; }
    case PUT: { return a.by; }
    default: { return select(now, a.by, now == a.like); }
  }
}
fn step_ways(i: u32, w: u32) -> u32 {
  asked[i] = Asked(w % 4u, PUT, i + 1u, 0u);
  workgroupBarrier();
  var now = 0u;
  var before = 0u;
  for (var o = 0u; o < N; o = o + 1u) {
    let a = asked[o];
    if (o == i) { before = now; }
    if (a.at == w % 4u) { now = applied_by_ways(now, a); }
  }
  return before * 1000u + now;
}
fn raw_ways(i: u32, w: u32) -> u32 { return step_ways(i, w); }

// An atomic as if the group's invocations came one after another: what stood
// in the cell when its turn came.
fn in_step(i: u32, goes: bool, at: u32, what: u32, by: u32, like: u32) -> u32 {
  asked[i] = Asked(select(NOWHERE, at, goes), what, by, like);
  workgroupBarrier();
  var now = atomicLoad(&cells[at]);
  var was = now;
  for (var o = 0u; o < N; o = o + 1u) {
    let a = asked[o];
    if (o == i) { was = now; }
    if (a.at == at) { now = applied(now, a); }
  }
  workgroupBarrier();
  if (goes) { atomicStore(&cells[at], now); }
  workgroupBarrier();
  return was;
}

// A plain store as if they came one after another: the last stays.
fn put_in_step(i: u32, goes: bool, at: u32, by: u32) {
  asked[i] = Asked(select(NOWHERE, at, goes), PUT, by, 0u);
  workgroupBarrier();
  var last = goes;
  for (var o = i + 1u; o < N; o = o + 1u) {
    if (asked[o].at == at) { last = false; }
  }
  if (last) { plain[at] = by; }
  workgroupBarrier();
}

fn any_goes(i: u32, goes: bool) -> bool {
  if (goes) { atomicStore(&going_on, 1u); }
  workgroupBarrier();
  if (i == 0u) { on = atomicLoad(&going_on); }
  let goes_on = workgroupUniformLoad(&on);
  if (i == 0u) { atomicStore(&going_on, 0u); }
  workgroupBarrier();
  return goes_on != 0u;
}

// A list with no gaps, each taking the next ticket.
fn raw_tickets(i: u32, w: u32) -> u32 {
  var ticket = 999u;
  if ((w & 1u) == 1u) {
    ticket = atomicAdd(&cells[0], 1u);
    plain[ticket] = i;
  }
  workgroupBarrier();
  return ticket * 1000u + plain[i];
}
fn step_tickets(i: u32, w: u32) -> u32 {
  let goes = (w & 1u) == 1u;
  let ticket = in_step(i, goes, 0u, ADD, 1u, 0u);
  put_in_step(i, goes, min(ticket, N - 1u), i);
  return select(999u, ticket, goes) * 1000u + plain[i];
}

// Several store to one cell.
fn raw_two_writers(i: u32, w: u32) -> u32 {
  plain[w % 16u] = i + 1u;
  workgroupBarrier();
  return plain[i % 16u];
}
fn step_two_writers(i: u32, w: u32) -> u32 {
  put_in_step(i, true, w % 16u, i + 1u);
  return plain[i % 16u];
}

// Linked lists by exchanges of their heads.
fn raw_lists(i: u32, w: u32) -> u32 {
  let before = atomicExchange(&cells[w % 4u], i + 1u);
  workgroupBarrier();
  return before * 1000u + atomicLoad(&cells[i % 4u]);
}
fn step_lists(i: u32, w: u32) -> u32 {
  let before = in_step(i, true, w % 4u, PUT, i + 1u, 0u);
  return before * 1000u + atomicLoad(&cells[i % 4u]);
}

// A lock about a sum whose order shows. ⛔The device's own is let go of
// after so many tries: nothing says a waiting invocation lets the one that
// has the lock go on.
fn raw_lock(i: u32, w: u32) -> u32 {
  for (var tries = 0u; tries < 512u; tries = tries + 1u) {
    if (atomicCompareExchangeWeak(&cells[1], 0u, 1u).exchanged) {
      plain[0] = plain[0] * 3u + w;
      atomicStore(&cells[1], 0u);
      break;
    }
  }
  workgroupBarrier();
  return plain[0];
}
fn step_lock(i: u32, w: u32) -> u32 {
  var goes = true;
  for (var round = 0u; round <= N; round = round + 1u) {
    if (!any_goes(i, goes)) { break; }
    let has = in_step(i, goes, 1u, PUT_IF, 1u, 0u) == 0u && goes;
    if (has) { sum = sum * 3u + w; }
    in_step(i, has, 1u, PUT, 0u, 0u);
    goes = goes && !has;
  }
  return sum;
}

// A read of what another writes, with nothing between.
fn raw_neighbour(i: u32, w: u32) -> u32 {
  plain[i] = w;
  return plain[(i + 1u) % N];
}
fn step_neighbour(i: u32, w: u32) -> u32 {
  put_in_step(i, true, i, w);
  return plain[(i + 1u) % N];
}

@compute @workgroup_size(NN)
fn main(@builtin(workgroup_id) id: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  _ = seen[0];
  let at = (id.y * 8u + id.x + same_told.zero.y) * N + i;
  told[at] = WHAT(i, thrown(at));
}
";

/// What a group of invocations throwing `words` answers when they come one
/// after another.
fn one_by_one(program: &str, words: &[u32]) -> Vec<u32> {
    let n = words.len();
    let mut plain = vec![0_u32; n];
    match program {
        "tickets" => {
            let going: Vec<usize> = (0..n).filter(|&i| words[i] & 1 == 1).collect();
            for (ticket, &i) in going.iter().enumerate() {
                plain[ticket] = i as u32;
            }
            let ticket = |i| going.iter().position(|&at| at == i).map_or(999, |at| at as u32);
            (0..n).map(|i| ticket(i) * 1000 + plain[i]).collect()
        }
        "two_writers" => {
            for (i, &word) in words.iter().enumerate() {
                plain[word as usize % 16] = i as u32 + 1;
            }
            (0..n).map(|i| plain[i % 16]).collect()
        }
        "lists" => {
            let mut heads = [0_u32; 4];
            let before: Vec<u32> = (1..)
                .zip(words)
                .map(|(name, &word)| std::mem::replace(&mut heads[word as usize % 4], name))
                .collect();
            (0..n).map(|i| before[i] * 1000 + heads[i % 4]).collect()
        }
        "ways" => {
            let mut heads = [0_u32; 4];
            let before: Vec<u32> = (1..)
                .zip(words)
                .map(|(name, &word)| std::mem::replace(&mut heads[word as usize % 4], name))
                .collect();
            (0..n).map(|i| before[i] * 1000 + heads[words[i] as usize % 4]).collect()
        }
        "lock" => vec![words.iter().fold(0_u32, |sum, &word| sum.wrapping_mul(3).wrapping_add(word)); n],
        _ => (0..n).map(|i| words[(i + 1) % n]).collect(),
    }
}

/// Whether what a group's invocations do to one another's memory can be the
/// same everywhere, and what that costs.
#[test]
#[ignore = "a measurement, by hand on each kind of device"]
fn same_floats_races() {
    let rig = Rig::new();
    for n in [64_u32, 256] {
        // As many invocations as a picture of 1024 × 1024 has pixels.
        let full = 1024 * 1024 / n;
        for program in ["tickets", "two_writers", "lists", "lock", "neighbour", "ways"] {
            let groups = if program == "lock" { 64 } else { full };
            let words: Vec<u32> = (0..groups * n).map(thrown).collect();
            let right: Vec<u32> = words.chunks(n as usize).flat_map(|words| one_by_one(program, words)).collect();
            for kind in ["raw", "step"] {
                let source = format!("{HEAD}{RACES}")
                    .replace("NNu", &format!("{n}u"))
                    .replace("(NN)", &format!("({n})"))
                    .replace("WHAT(", &format!("{kind}_{program}("));
                let pipeline = rig.pipeline(&source, Way::Raw);
                let out = rig.buffer(u64::from(groups * n) * 4, wgpu::BufferUsages::STORAGE);
                let told = rig.told([0.0; 8]);
                let seen = rig.holding(&[0; 4], wgpu::BufferUsages::STORAGE);
                let buffers = [&seen, &out, &told];
                // ⛔Never more in one submit than it is seen to bear.
                let one = rig.run(&pipeline, buffers, [8, 1], 1).min(rig.run(&pipeline, buffers, [8, 1], 1)).max(0.01);
                let rows = (40.0 / one).clamp(1.0, f64::from(groups / 8)) as u32;
                let mut answers: Vec<(f64, u64, usize)> = (0..5)
                    .map(|_| {
                        let ms: f64 = (0..groups / 8)
                            .step_by(rows as usize)
                            .map(|row| {
                                rig.queue.write_buffer(&told, 4, &(row * 8).to_le_bytes());
                                rig.run(&pipeline, buffers, [8, rows.min(groups / 8 - row)], 1)
                            })
                            .sum();
                        let words = rig.read(&out);
                        let apart = words.iter().zip(&right).filter(|(a, b)| a != b).count();
                        if kind == "step" && apart > 0 {
                            println!("  first group: {:?}\n  should be:   {:?}", &words[..n as usize], &right[..n as usize]);
                        }
                        (ms, hash(words), apart)
                    })
                    .collect();
                answers.sort_by(|a, b| a.0.total_cmp(&b.0));
                let mut kinds: Vec<u64> = answers.iter().map(|answer| answer.1).collect();
                kinds.sort_unstable();
                kinds.dedup();
                let most = answers.iter().map(|answer| answer.2).max().unwrap_or(0);
                println!(
                    "RACE {program} · group of {n} · {kind} · {:.3} ms a 1024 × 1024 · {} kinds of answer in 5 runs · {most} of {} not as one by one · {:016x}",
                    answers[2].0 * f64::from(full) / f64::from(groups),
                    kinds.len(),
                    right.len(),
                    answers[0].1
                );
                if kind == "step" && program != "ways" {
                    assert_eq!(most, 0, "{program}, a group of {n}");
                }
            }
        }
    }
}

/// A walk whose every step is one of three ways, written as a person may:
/// `WAYS` is the function, or the step itself. No float, and nothing that
/// two invocations race for.
const WALK: &str = "
var<workgroup> asked: array<vec4<u32>, 64>;
var<workgroup> ats: array<u32, 64>;
var<workgroup> whats: array<u32, 64>;
var<workgroup> bys: array<u32, 64>;

fn thrown(at: u32) -> u32 {
  var word = (at * 0x9e3779b9u) ^ 0x85ebca6bu;
  word = (word ^ (word >> 16u)) * 0x7feb352du;
  word = (word ^ (word >> 15u)) * 0x846ca68bu;
  return word ^ (word >> 16u);
}

fn by_switch(now: u32, what: u32, by: u32) -> u32 {
  switch what {
    case 0u: { return now + by; }
    case 1u: { return by; }
    default: { return now ^ by; }
  }
}
fn by_switch_kept(now: u32, what: u32, by: u32) -> u32 {
  var next = now;
  switch what {
    case 0u: { next = now + by; }
    case 1u: { next = by; }
    default: { next = now ^ by; }
  }
  return next;
}
// 🔬An Intel Arc 140V (driver 32.0.101.8425) takes this one wrongly, what it
// is given standing in an array each in shared memory: by the same DXIL
// Windows' own device answers right, and the card does by FXC's.
fn by_switch_or_not(now: u32, what: u32, by: u32) -> u32 {
  switch what {
    case 0u: { return now + by; }
    case 1u: { return by; }
    default: { return now; }
  }
}
fn by_ifs_or_not(now: u32, what: u32, by: u32) -> u32 {
  if (what == 0u) { return now + by; }
  if (what == 1u) { return by; }
  return now;
}
fn by_ifs(now: u32, what: u32, by: u32) -> u32 {
  if (what == 0u) { return now + by; }
  if (what == 1u) { return by; }
  return now ^ by;
}
fn by_else(now: u32, what: u32, by: u32) -> u32 {
  var next = now ^ by;
  if (what == 0u) { next = now + by; } else if (what == 1u) { next = by; }
  return next;
}
fn by_selects(now: u32, what: u32, by: u32) -> u32 {
  return select(select(now ^ by, by, what == 1u), now + by, what == 0u);
}

@compute @workgroup_size(64)
fn main(@builtin(workgroup_id) id: vec3<u32>, @builtin(local_invocation_index) i: u32) {
  _ = same_told.zero.x;
  let at = (id.y * 8u + id.x) * 64u;
  let kinds = seen[0];
  let mine = thrown(at + i) % 4u;
  asked[i] = vec4<u32>(mine, KIND, i + 1u, 0u);
  ats[i] = mine;
  whats[i] = asked[i].y;
  bys[i] = i + 1u;
  workgroupBarrier();
  var now = 0u;
  var before = 0u;
  for (var o = 0u; o < 64u; o = o + 1u) {
    let a = HERE;
    if (o == i) { before = now; }
    if (a.x == mine) { now = WAYS(now, a.y, a.z); }
  }
  told[at + i] = before * 1000u + now;
}
";

/// Every device and compiler there is here: the engine's first.
fn everywhere() -> Vec<Rig> {
    let mut rigs = vec![Rig::new()];
    // Windows' own device, by the same compiler: what the graphics card's
    // driver has no part in.
    let fallback = wgpu::RequestAdapterOptions { force_fallback_adapter: true, ..Default::default() };
    if let Ok(adapter) = pollster::block_on(crate::platform::instance().request_adapter(&fallback)) {
        rigs.push(Rig::of(&adapter));
    }
    // The card itself by Windows' older compiler.
    #[cfg(windows)]
    {
        let mut older = wgpu::InstanceDescriptor::new_without_display_handle();
        older.backends = wgpu::Backends::DX12;
        older.backend_options.dx12.shader_compiler = wgpu::Dx12Compiler::Fxc;
        let first = wgpu::Instance::new(older).request_adapter(&wgpu::RequestAdapterOptions::default());
        if let Ok(adapter) = pollster::block_on(first) {
            let mut rig = Rig::of(&adapter);
            rig.name.push_str(" by FXC");
            rigs.push(rig);
        }
    }
    rigs
}

/// The kernels in the folder `SAME_ASK` names, each asked everywhere: how
/// many of its words are not what the second device — Windows' own, which no
/// card's driver has a part in — says. For finding what of a kernel a driver
/// takes wrongly, with nothing built anew.
#[test]
#[ignore = "a measurement, by hand on each kind of device"]
fn same_floats_ask() {
    let Ok(folder) = std::env::var("SAME_ASK") else { return };
    let rigs = everywhere();
    let mut files: Vec<_> = std::fs::read_dir(folder).expect("a folder").map(|entry| entry.expect("a file").path()).collect();
    files.sort();
    for file in files {
        let source = std::fs::read_to_string(&file).expect("a kernel");
        let answers: Vec<Vec<u32>> = rigs
            .iter()
            .map(|rig| {
                let out = rig.buffer(64 * 64 * 4, wgpu::BufferUsages::STORAGE);
                let seen = rig.holding(&[1; 4], wgpu::BufferUsages::STORAGE);
                let pipeline = rig.pipeline(&format!("{HEAD}{source}"), Way::Raw);
                rig.run(&pipeline, [&seen, &out, &rig.told([0.0; 8])], [8, 8], 1);
                rig.read(&out)
            })
            .collect();
        let truth = &answers[1.min(answers.len() - 1)];
        for (rig, words) in rigs.iter().zip(&answers) {
            let apart = words.iter().zip(truth).filter(|(a, b)| a != b).count();
            println!("ASK {} · {} · {apart} apart · {:?}", file.file_stem().unwrap_or_default().display(), rig.name, &words[..8]);
        }
    }
}

/// Whether a device's compiler takes a person's ways of writing one thing as
/// they are written — asked of each kind of it there is here.
#[test]
#[ignore = "a measurement, by hand on each kind of device"]
fn same_floats_ways() {
    let rigs = everywhere();
    let groups = 1024_usize;
    for rig in &rigs {
        println!("WAYS on {}", rig.name);
        for (kinds, kind) in [("one kind", "1u + 0u * kinds"), ("one kind, read", "kinds"), ("three kinds", "thrown(at + i + 7u) % 3u")] {
            for (place, here) in [
                ("shared", "asked[o]"),
                ("shared, an array each", "vec4<u32>(ats[o], whats[o], bys[o], 0u)"),
                ("worked out", "vec4<u32>(thrown(at + o) % 4u, KIND, o + 1u, 0u)"),
            ] {
                let what = |at: usize| if kinds == "three kinds" { thrown(at as u32 + 7) % 3 } else { 1 };
                let right = |stays: bool| -> Vec<u32> { (0..groups * 64)
                    .map(|at| {
                        let (first, i) = (at / 64 * 64, at % 64);
                        let cell = |o: usize| thrown((first + o) as u32) % 4;
                        let (mut now, mut before) = (0_u32, 0);
                        for o in 0..64 {
                            if o == i {
                                before = now;
                            }
                            let by = o as u32 + 1;
                            if cell(o) == cell(i) {
                                now = match what(first + o) {
                                    0 => now + by,
                                    1 => by,
                                    _ if stays => now,
                                    _ => now ^ by,
                                };
                            }
                        }
                        before * 1000 + now
                    })
                    .collect()
                };
                let every = ["by_switch", "by_switch_kept", "by_ifs", "by_else", "by_selects", "by_switch_or_not", "by_ifs_or_not"];
                for ways in every {
                    let right = right(ways.ends_with("or_not"));
                    let source = format!("{HEAD}{WALK}")
                        .replace("HERE", here)
                        .replacen("KIND", kind, 1)
                        .replacen("KIND", &kind.replace("+ i ", "+ o "), 1)
                        .replace("WAYS(", &format!("{ways}("));
                    let out = rig.buffer(right.len() as u64 * 4, wgpu::BufferUsages::STORAGE);
                    let seen = rig.holding(&[1; 4], wgpu::BufferUsages::STORAGE);
                    rig.run(&rig.pipeline(&source, Way::Raw), [&seen, &out, &rig.told([0.0; 8])], [8, groups as u32 / 8], 1);
                    let apart = rig.read(&out).iter().zip(&right).filter(|(a, b)| a != b).count();
                    println!("WAY {ways} · {kinds} · {place} · {apart} of {} wrong", right.len());
                }
            }
        }
    }
}
