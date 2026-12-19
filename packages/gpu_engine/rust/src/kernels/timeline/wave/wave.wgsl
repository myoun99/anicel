// A sound's waveform tile (gpu-int-spec-timeline ②): each lane's |peak|
// envelope drawn as a band mirrored about the middle of the lane's share
// of the strip — WaveformPainter's band, one thread a pixel.
//
// Along the strip a bucket is the stretch of the sound it was folded from,
// and a column shows the most of the buckets any of it lies in. Which those
// are is worked out exactly by mod.rs — WGSL has no 64-bit integer — and
// handed over, a run a column.
//
// Across, a row is covered by how much of it the band [middle − reach,
// middle + reach] overlaps, in q8, and the band laid by the normal
// composite (laid.wgsl), and the pixel stored straight, as the grid's is
// (grid.wgsl has why): the view's screen premultiplies it once as it lays
// it, as it lays the grid's tiles (lay.wgsl). ↩️Stored premultiplied
// (11-05) till its picture first reached a screen through that lay
// (the-waveform-is-drawn-on-the-cpu-beside-its-kernel, 2026-11-14): laid
// so, an edge would be premultiplied twice and show darker than it is.
// Integers only, as fill.wgsl has why.
//
// Laid over what the tile holds (`under`, a copy of it): a pixel of no
// band is the tile's own. A frame grid's tile is the paper a sound's
// strip stands on (the-waveform-is-drawn-on-the-cpu-beside-its-kernel-Q2,
// 유저 2026-11-14 「(가) SE 행의 셀 타일에 굽는다」) — the screen copies what
// it lays, so the band must be in the paper's own picture. ↩️Laid over one
// colour handed in (`background`), the tile's whole before the band.
//
// Needs blend/blend.wgsl and laid.wgsl before it.

struct Params {
  width: u32,
  height: u32,
  // Nonzero: the strip runs down, x across.
  vertical: u32,
  lanes: u32,
  buckets: u32,
  // How many u16 a lane's chain takes: its buckets, then each level over
  // them, half as many (mod.rs, `WavePeaks::new`).
  chain: u32,
  across_q8: u32,
  // A lane's full reach, q8, the clip's gain in it.
  scale_q8: u32,
  rgba: u32,
  pad0: u32,
  pad1: u32,
  pad2: u32,
}

// A part of the batch's one plane, as the runs are (mod.rs, `WaveTile::encode`).
@group(0) @binding(0) var<storage, read> params: Params;
// The lanes' chains, two u16 a word: lane, then level, then bucket.
@group(0) @binding(1) var<storage, read> peaks: array<u32>;
// The buckets each column lies in: the first, and the one past the last —
// the same where it lies in none.
@group(0) @binding(2) var<storage, read> runs: array<vec2<u32>>;
@group(0) @binding(3) var tile: texture_storage_2d<__FORMAT__, write>;
// What the tile held before the band.
@group(0) @binding(4) var under: texture_2d<f32>;

// The `at`th u16 of the chains.
fn kept(at: u32) -> u32 {
  return (peaks[at >> 1u] >> ((at & 1u) * 16u)) & 0xffffu;
}

// The most of `lane`'s buckets of `run`, q16: an end that stands inside a
// pair gives its own half of it, and the pairs between are the next level's
// run — so a run of n buckets is read in some 2·log n.
fn most(lane: u32, run: vec2<u32>) -> u32 {
  var level = lane * params.chain;
  var size = params.buckets;
  var low = run.x;
  var end = run.y;
  var most = 0u;
  while (low < end) {
    if ((low & 1u) == 1u) {
      most = max(most, kept(level + low));
      low += 1u;
    }
    if ((end & 1u) == 1u) {
      end -= 1u;
      most = max(most, kept(level + end));
    }
    level += size;
    size = (size + 1u) >> 1u;
    low = low >> 1u;
    end = end >> 1u;
  }
  return most;
}

// A q16 peak times a q8 scale below 2^24, rounded half up — the scale cut
// at its 12th bit so no product passes 32 bits.
fn scaled(peak: u32, scale: u32) -> u32 {
  let high = peak * (scale >> 12u);
  let low = peak * (scale & 0xfffu) + 32768u;
  return (high >> 4u) + ((((high & 15u) << 12u) + low) >> 16u);
}

@compute @workgroup_size(8, 8)
fn wave(@builtin(global_invocation_id) id: vec3<u32>) {
  if (id.x >= params.width || id.y >= params.height) {
    return;
  }
  // The one float step back, as lay.wgsl reads a tile.
  var pixel = blend_unpack8(pack4x8unorm(textureLoad(under, vec2<i32>(id.xy), 0)));
  let along = select(id.x, id.y, params.vertical != 0u);
  let across = select(id.y, id.x, params.vertical != 0u);
  let run = runs[along];
  let middle = across * 256u + 128u;
  // A row past the strip has no lane: its lane would read past the table,
  // and WGSL lets such a read return anything in it — a band there on some
  // devices, though not on the one the tests run on.
  if (run.x < run.y && middle < params.across_q8) {
    // The lane the row's middle falls in: no other lane's band reaches it,
    // each stopping a pixel inside its share.
    let lane = middle * params.lanes / params.across_q8;
    let reach = i32(scaled(most(lane, run), params.scale_q8));
    let centre = i32(params.across_q8 * (2u * lane + 1u) / (2u * params.lanes));
    let top = i32(across * 256u);
    let cover = clamp(min(top + 256, centre + reach) - max(top, centre - reach), 0, 256);
    let rgba = params.rgba;
    pixel = laid(pixel, rgba, (u32(cover) * (rgba >> 24u) * 257u + 128u) >> 8u);
  }
  let packed = blend_pack8(pixel);
  // The one float step, as fill.wgsl's.
  textureStore(tile, id.xy, unpack4x8unorm(packed));
}
