//! 🗣️The CPU's grid raster held to the GPU's bytes (cpu.rs has why — Q2 =
//! 「GPU 와 같은 바이트로 핀을 건다」): its normal composite and its integer
//! root against the shaders' own over cases at every edge and a million
//! drawn at random, and whole tiles against the pass over random streams of
//! every op.

use super::cpu::{self, Atlas};
use super::{ATLAS_SIDE, GridTile, Put};
use crate::device::{Engine, storage_texture};
use crate::kernels::blend::BLEND_WGSL;
use crate::kernels::shared::{Encoded, ISQRT_WGSL, encode, flat, pipeline, whole};
use crate::kernels::timeline::LAID_WGSL;
use crate::testing::{first_engine, read_buffer};

/// A fixed stream of numbers, so a failure is the same failure again.
struct Draws(u64);

impl Draws {
    fn next(&mut self) -> u32 {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        (self.0 >> 32) as u32
    }

    /// One of `low..high`.
    fn within(&mut self, low: i32, high: i32) -> i32 {
        low + (self.next() % (high - low) as u32) as i32
    }
}

fn words_of(bytes: &[u8]) -> Vec<u32> {
    bytes
        .chunks_exact(4)
        .map(|word| u32::from_le_bytes(word.try_into().unwrap()))
        .collect()
}

/// Runs `entry` of `sources` one invocation a case over `asks` (`stride`
/// words a case), answering `answer` words a case.
fn on_the_gpu(engine: &Engine, sources: &[&str], entry: &str, asks: &[u32], stride: usize, answer: usize) -> Vec<u32> {
    let cases = asks.len() / stride;
    let kernel = pipeline(engine, sources, entry);
    let bytes: Vec<u8> = asks.iter().flat_map(|word| word.to_le_bytes()).collect();
    let input = engine.filled("cpu twin cases", &bytes, wgpu::BufferUsages::STORAGE);
    let output = engine.device().create_buffer(&wgpu::BufferDescriptor {
        label: Some("cpu twin answers"),
        size: (cases * answer * 4) as u64,
        usage: wgpu::BufferUsages::STORAGE | wgpu::BufferUsages::COPY_SRC,
        mapped_at_creation: false,
    });
    let groups = cases.div_ceil(64) as u32;
    encode(
        engine,
        &[Encoded {
            pipeline: &kernel,
            bound: whole(&[(0, &input), (1, &output)]),
            groups: flat((groups, 1)),
        }],
    );
    words_of(&read_buffer(engine, &output))
}

const PROBE_HEAD: &str = "\
@group(0) @binding(0) var<storage, read> asks: array<u32>;
@group(0) @binding(1) var<storage, read_write> got: array<u32>;
";

/// Every 16-bit edge a composite meets, and between them.
const EDGES: [u32; 14] = [0, 1, 2, 127, 128, 255, 256, 257, 32767, 32768, 65278, 65534, 65535, 40000];

#[test]
fn the_cpus_normal_composite_lays_as_the_gpus() {
    let engine = first_engine();
    let mut asks = Vec::new();
    let bytes = [0u32, 1, 127, 128, 254, 255];
    for &a_d in &EDGES {
        for &alpha in &EDGES {
            for &c in &bytes {
                for &d in &[0u32, 1, 257, 32896, 65534, 65535] {
                    let rgba = c | (255 - c) << 8 | ((7 * c) % 256) << 16 | c << 24;
                    asks.extend([d, 65535 - d, d / 2, a_d, rgba, alpha]);
                }
            }
        }
    }
    let mut draws = Draws(0x5eed_1a1d);
    for _ in 0..1_000_000 {
        let under = [0; 4].map(|_: u32| draws.next() & 0xffff);
        asks.extend(under);
        asks.extend([draws.next(), draws.next() & 0xffff]);
    }
    let probe = [
        PROBE_HEAD,
        ISQRT_WGSL,
        BLEND_WGSL,
        LAID_WGSL,
        "@compute @workgroup_size(64)
fn lay(@builtin(global_invocation_id) id: vec3<u32>) {
  let i = id.x;
  if (i * 6u >= arrayLength(&asks)) { return; }
  let under = vec4<u32>(asks[i * 6u], asks[i * 6u + 1u], asks[i * 6u + 2u], asks[i * 6u + 3u]);
  let out = laid(under, asks[i * 6u + 4u], asks[i * 6u + 5u]);
  got[i * 4u] = out.x; got[i * 4u + 1u] = out.y; got[i * 4u + 2u] = out.z; got[i * 4u + 3u] = out.w;
}",
    ];
    let gpu = on_the_gpu(engine, &probe, "lay", &asks, 6, 4);
    for (i, case) in asks.chunks_exact(6).enumerate() {
        let cpu = cpu::laid([case[0], case[1], case[2], case[3]], case[4], case[5]);
        assert_eq!(cpu, gpu[i * 4..i * 4 + 4], "case {i}: {case:?}");
    }
}

#[test]
fn the_cpus_integer_root_is_the_gpus() {
    let engine = first_engine();
    let mut asks: Vec<u32> = (0..70_000).collect();
    asks.extend([u32::MAX, u32::MAX - 1, 1 << 31, (1 << 30) - 1, 65535 * 65535, 4_294_836_225]);
    let mut draws = Draws(0x0071_5047);
    asks.extend((0..1_000_000).map(|_| draws.next()));
    let probe = [
        PROBE_HEAD,
        ISQRT_WGSL,
        "@compute @workgroup_size(64)
fn root(@builtin(global_invocation_id) id: vec3<u32>) {
  if (id.x >= arrayLength(&asks)) { return; }
  got[id.x] = isqrt_round(asks[id.x]);
}",
    ];
    let gpu = on_the_gpu(engine, &probe, "root", &asks, 1, 1);
    for (i, &n) in asks.iter().enumerate() {
        assert_eq!(cpu::isqrt_round(n), gpu[i], "√{n}");
    }
}

const FILL_RECT: i32 = 1;
const HLINE: i32 = 2;
const VLINE: i32 = 3;
const GLYPH: i32 = 4;
const RRECT_FILL: i32 = 5;
const RRECT_RING: i32 = 6;
const GRIP: i32 = 7;
const TRIANGLE_RING: i32 = 8;

/// A colour, opaque about a third of the time and else translucent.
fn colour(draws: &mut Draws) -> i32 {
    let word = draws.next();
    let alpha = if draws.next() % 3 == 0 { 255 } else { word >> 24 };
    ((word & 0x00ff_ffff) | alpha << 24) as i32
}

/// One op of every kind in turn, its places on and past a `w` × `h` tile,
/// its sizes from none to past the tile.
fn op(draws: &mut Draws, kind: i32, (w, h): (i32, i32)) -> Vec<i32> {
    let q = |draws: &mut Draws, low: i32, high: i32| draws.within(low * 256, high * 256);
    match kind {
        FILL_RECT | HLINE | VLINE => vec![
            kind,
            draws.within(-4, w + 4),
            draws.within(-4, h + 4),
            draws.within(0, w + 2),
            draws.within(0, h + 2),
            colour(draws),
        ],
        GLYPH => vec![
            GLYPH,
            draws.within(-4, w),
            draws.within(-4, h),
            draws.within(0, 40),
            draws.within(0, 40),
            draws.within(1, 14),
            draws.within(1, 14),
            colour(draws),
        ],
        RRECT_FILL => vec![
            RRECT_FILL,
            q(draws, -6, w),
            q(draws, -6, h),
            q(draws, 0, w + 6),
            q(draws, 0, h + 6),
            q(draws, 0, 12),
            draws.within(0, 16),
            colour(draws),
        ],
        RRECT_RING => vec![
            RRECT_RING,
            q(draws, -6, w),
            q(draws, -6, h),
            q(draws, 0, w + 6),
            q(draws, 0, h + 6),
            q(draws, 0, 12),
            draws.within(0, 16),
            q(draws, 0, 5),
            draws.within(0, 16),
            colour(draws),
        ],
        GRIP => vec![
            GRIP,
            q(draws, -6, w),
            q(draws, -6, h),
            q(draws, 0, w + 6),
            q(draws, 0, h + 6),
            q(draws, 0, 10),
            q(draws, 0, 3),
            [1, 2, 4, 8][(draws.next() % 4) as usize],
            colour(draws),
        ],
        _ => vec![
            TRIANGLE_RING,
            q(draws, -6, w),
            q(draws, -6, h),
            q(draws, 0, w + 6),
            q(draws, 0, h + 6),
            q(draws, 0, 5),
            colour(draws),
        ],
    }
}

#[test]
fn the_cpu_draws_every_tile_the_pass_draws_alike() {
    let engine = first_engine();
    let mut draws = Draws(0x6e1d_7113);
    let side = 32u32;
    let coverage: Vec<u8> = (0..side * side).map(|_| draws.next() as u8).collect();
    let letters = [Put {
        at: [0, 0, side, side],
        bytes: &coverage,
    }];
    let mut held = vec![0u8; (ATLAS_SIDE * ATLAS_SIDE) as usize];
    for row in 0..side {
        let from = (row * side) as usize;
        let to = (row * ATLAS_SIDE) as usize;
        held[to..to + side as usize].copy_from_slice(&coverage[from..from + side as usize]);
    }
    let atlas = Atlas {
        bytes: &held,
        width: ATLAS_SIDE,
        height: ATLAS_SIDE,
    };
    let mut grid = GridTile::new(engine);
    grid.put_letters(engine, &letters).expect("the letters go on the atlas");
    let mut drawn = 0;
    for tile in 0..600 {
        // Up to six bins across and three down (mod.rs `binned`), so ops
        // meet bins on every side of them.
        let (w, h) = (draws.within(1, 97), draws.within(1, 49));
        let background = if tile % 4 == 0 { 0 } else { colour(&mut draws) as u32 };
        let ops: Vec<i32> = (0..draws.within(1, 13))
            .flat_map(|_| {
                let kind = draws.within(FILL_RECT, TRIANGLE_RING + 1);
                op(&mut draws, kind, (w, h))
            })
            .collect();
        let texture = storage_texture(engine.device(), w as u32, h as u32, wgpu::TextureFormat::Rgba8Unorm);
        if grid.run(engine, &texture, background, &ops).is_none() {
            continue;
        }
        let gpu = engine.read_texture(&texture).expect("the tile reads back");
        let cpu = cpu::raster((0, 0), w as u32, h as u32, background, &ops, atlas);
        assert_eq!(cpu, gpu, "tile {tile}, {w} × {h} over {background:#x}: {ops:?}");
        drawn += 1;
    }
    assert!(drawn > 500, "{drawn} of 600 streams drawn: the draws ask what the pass refuses");
}

/// The pass and the CPU each lay an op only on the pixels its reach holds
/// (mod.rs `reach_of`), so the tiles above stay alike were a reach to miss
/// a pixel: held here to every pixel walked through the whole stream.
#[test]
fn an_op_lays_nothing_past_its_reach() {
    let mut draws = Draws(0x2ea_c4ed);
    let side = 32u32;
    let held: Vec<u8> = (0..ATLAS_SIDE * ATLAS_SIDE).map(|_| draws.next() as u8).collect();
    let atlas = Atlas {
        bytes: &held,
        width: ATLAS_SIDE,
        height: ATLAS_SIDE,
    };
    let mut walked = 0;
    for tile in 0..1500 {
        let (w, h) = (draws.within(1, side as i32 + 17), draws.within(1, side as i32 + 1));
        let background = if tile % 4 == 0 { 0 } else { colour(&mut draws) as u32 };
        let ops: Vec<i32> = (0..draws.within(1, 7))
            .flat_map(|_| {
                let kind = draws.within(FILL_RECT, TRIANGLE_RING + 1);
                op(&mut draws, kind, (w, h))
            })
            .collect();
        if super::fault_in(&ops, true).is_some() {
            continue;
        }
        let (w, h) = (w as u32, h as u32);
        let reached = cpu::raster((0, 0), w, h, background, &ops, atlas);
        assert_eq!(reached, cpu::walked_whole(w, h, background, &ops, atlas), "tile {tile}, {w} × {h}: {ops:?}");
        walked += 1;
    }
    assert!(walked > 1200, "{walked} of 1500 streams walked: the draws ask what the pass refuses");
}

/// What one span of a row takes to draw here — a 504 × 42 tile, the size a
/// row's span is at 1.5 (a-span-on-the-cpu-measure): a block every 24
/// pixels, its paper's two rounded ends, a frame line every 12, a number
/// and two grips a block, the row's bottom line. Run by hand:
/// `cargo test --release --lib a_span_on_the_cpu -- --ignored --nocapture`.
#[test]
#[ignore]
fn a_span_on_the_cpu_takes() {
    let (w, h) = (504, 42);
    let mut ops = vec![FILL_RECT, 0, 0, w, h, rgba_word(30, 30, 34, 255)];
    for block in 0..w / 24 {
        let x = block * 24 * 256;
        ops.extend([RRECT_FILL, x + 128, 3 * 256, 23 * 256, 36 * 256, 6 * 256, 15, rgba_word(240, 230, 200, 255)]);
        ops.extend([GLYPH, block * 24 + 4, 8, (block * 10) % 200, 0, 10, 12, rgba_word(20, 20, 20, 255)]);
        ops.extend([GRIP, x + 128, 3 * 256, 11 * 256, 18 * 256, 6 * 256, 128, 1, rgba_word(90, 90, 90, 200)]);
        ops.extend([GRIP, x + 12 * 256, 21 * 256, 11 * 256, 18 * 256, 6 * 256, 128, 8, rgba_word(90, 90, 90, 200)]);
    }
    for frame in 0..w / 12 {
        ops.extend([VLINE, frame * 12, 0, h, 1, rgba_word(60, 60, 66, 160)]);
    }
    ops.extend([HLINE, 0, h - 1, w, 1, rgba_word(90, 90, 99, 255)]);
    let held = vec![128u8; (ATLAS_SIDE * ATLAS_SIDE) as usize];
    let atlas = Atlas {
        bytes: &held,
        width: ATLAS_SIDE,
        height: ATLAS_SIDE,
    };
    let mut times: Vec<u128> = (0..210)
        .map(|_| {
            let clock = std::time::Instant::now();
            std::hint::black_box(cpu::raster((0, 0), w as u32, h as u32, 0, &ops, atlas));
            clock.elapsed().as_micros()
        })
        .skip(10)
        .collect();
    times.sort_unstable();
    println!(
        "[span] {} words · median {} µs · p90 {} µs",
        ops.len(),
        times[times.len() / 2],
        times[times.len() * 9 / 10]
    );
}

fn rgba_word(r: u32, g: u32, b: u32, a: u32) -> i32 {
    (r | g << 8 | b << 16 | a << 24) as i32
}

/// The same, on the very streams a row's span writes (a-span-on-the-cpu-
/// measure's harness, `SPAN_DUMP`): `SPAN_OPS=<that file>` and as above.
#[test]
#[ignore]
fn a_rows_span_on_the_cpu_takes() {
    let Ok(path) = std::env::var("SPAN_OPS") else {
        println!("[span] no SPAN_OPS");
        return;
    };
    let text = std::fs::read_to_string(path).expect("the dumped streams");
    for line in text.lines() {
        let words: Vec<i32> = line.split(' ').map(|word| word.parse().unwrap()).collect();
        let (w, h, aw, ah) = (words[0] as u32, words[1] as u32, words[2] as u32, words[3] as u32);
        let ops = &words[4..];
        let held = vec![128u8; (aw.max(1) * ah.max(1)) as usize];
        let atlas = Atlas {
            bytes: &held,
            width: aw,
            height: ah,
        };
        let mut times: Vec<u128> = (0..210)
            .map(|_| {
                let clock = std::time::Instant::now();
                std::hint::black_box(cpu::raster((0, 0), w, h, 0, ops, atlas));
                clock.elapsed().as_micros()
            })
            .skip(10)
            .collect();
        times.sort_unstable();
        println!(
            "[span] {w}×{h} · {} words · median {} µs · p90 {} µs",
            ops.len(),
            times[times.len() / 2],
            times[times.len() * 9 / 10]
        );
    }
}

/// A block's paper longer than the span it stands in — a long cut's block,
/// its box reaching past the tile's far side, every bin of the tile
/// listing it — drawn alike by the pass and the CPU, square and with its
/// two left corners rounded. The tiles above are never longer than their
/// boxes reach past by six pixels.
#[test]
fn a_paper_longer_than_its_tile_is_drawn_alike() {
    let engine = first_engine();
    let mut grid = GridTile::new(engine);
    let (w, h) = (777u32, 42u32);
    let paper = rgba_word(131, 131, 130, 255);
    let no_letters = Atlas { bytes: &[], width: 0, height: 0 };
    for (length, radius, corners) in [(807 * 256, 9 * 256, 5), (807 * 256, 0, 0), (777 * 256, 0, 0), (4000 * 256, 0, 0)] {
        let ops = [RRECT_FILL, 0, 0, length, 40 * 256 + 128, radius, corners, paper];
        let texture = storage_texture(engine.device(), w, h, wgpu::TextureFormat::Rgba8Unorm);
        grid.run(engine, &texture, 0, &ops).expect("the pass draws it");
        let gpu = engine.read_texture(&texture).expect("the tile reads back");
        let cpu = cpu::raster((0, 0), w, h, 0, &ops, no_letters);
        let differ = gpu.chunks(4).zip(cpu.chunks(4)).filter(|(a, b)| a != b).count();
        assert_eq!(differ, 0, "{length} long, corner {radius}: pixels the pass and the CPU lay apart");
    }
}
