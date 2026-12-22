// How much of each pixel a mask drawn on a row covers, by its outline — a
// closed ring of straight edges —, the outline moved out by `expansion`
// (in, below 0): AE's mask, its Mask Expansion. A picture of it, white
// with the coverage its alpha, tile after tile, which the executor lays as
// it lays any picture.
//
// A pixel lies as far in as its centre is from the outline — which side of
// it by the selection's own bits (region.wgsl: the even-odd rule, by the
// centre) — and is covered by half of it more than that distance and the
// expansion: whole half a pixel in and nothing half a pixel out, so an
// outline on the pixels' own edges is exact. A corner moved out is round,
// as every point that far from the outline is.
//
// An edge is told each tile on its own, as two lines over the tile's
// pixels: how far off the edge's line the pixel (x, y) lies, v0 + x·vx +
// y·vy in Q.16, and how far along it, u0 + x·ux + y·uy in Q.14. The host
// hands a tile the edges its pixels can lie nearest to and no others
// (plate.rs), which bounds v by what i32 holds.
//
// Needs shared/wide.wgsl before it.

// The bit plane's words a row and how far the outline is moved, Q.8.
struct Plate {
  stride: u32,
  expansion: i32,
  pad0: u32,
  pad1: u32,
}

// A tile: its first pixel from the bit plane's, and its edges.
struct PlateTile {
  x: u32,
  y: u32,
  first: u32,
  count: u32,
}

struct PlateEdge {
  v0: i32,
  vx: i32,
  vy: i32,
  u0: i32,
  ux: i32,
  uy: i32,
  length: i32,
  pad: i32,
}

@group(0) @binding(0) var<uniform> plate: Plate;
@group(0) @binding(1) var<storage, read> plate_tiles: array<PlateTile>;
@group(0) @binding(2) var<storage, read> plate_edges: array<PlateEdge>;
@group(0) @binding(3) var<storage, read> plate_bits: array<u32>;
@group(0) @binding(4) var<storage, read_write> plate_out: array<u32>;

const PLATE_SIDE: u32 = 128u;
// Farther than any pixel lies from an edge its tile is told.
const PLATE_FAR: u32 = 0x7fffffffu;

// How far, Q.8, the pixel (x, y) of `tile` lies from the nearest of its
// edges: off the edge's line where it stands beside it, else from the end
// it stands past.
fn plate_distance(tile: PlateTile, x: i32, y: i32) -> u32 {
  var beside = PLATE_FAR;
  var past = Wide(0xffffffffu, 0x7fffffffu);
  for (var i = tile.first; i < tile.first + tile.count; i++) {
    let edge = plate_edges[i];
    let off = u32(abs(edge.v0 + x * edge.vx + y * edge.vy));
    let along = edge.u0 + x * edge.ux + y * edge.uy;
    let beyond = max(-along, along - edge.length);
    if (beyond <= 0) {
      beside = min(beside, off);
      continue;
    }
    let a = (off + 128u) >> 8u;
    let b = (u32(beyond) + 32u) >> 6u;
    let squared = wide_add(wide_mul_u32(a, a), wide_mul_u32(b, b));
    if (wide_less(squared, past)) {
      past = squared;
    }
  }
  let line = (beside + 128u) >> 8u;
  if (!wide_less(past, wide_mul_u32(line, line))) {
    return line;
  }
  // round(√past): the root of four times it is twice the root.
  return (wide_isqrt(wide_shl(past, 2u)) + 1u) / 2u;
}

@compute @workgroup_size(8, 8, 1)
fn mask_plate(@builtin(global_invocation_id) id: vec3<u32>) {
  let tile = plate_tiles[id.z];
  let x = tile.x + id.x;
  let word = plate_bits[(tile.y + id.y) * plate.stride + x / 32u];
  let inside = ((word >> (x % 32u)) & 1u) != 0u;
  let distance = i32(plate_distance(tile, i32(id.x), i32(id.y)));
  let deep = select(-distance, distance, inside) + plate.expansion;
  let alpha = (u32(clamp(deep + 128, 0, 256)) * 255u + 128u) >> 8u;
  let at = (id.z * PLATE_SIDE + id.y) * PLATE_SIDE + id.x;
  plate_out[at] = select(0u, 0x00ffffffu | (alpha << 24u), alpha != 0u);
}
