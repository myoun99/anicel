// A frame grid's tile (gpu-int-spec-timeline ①): the op stream the grids
// write (timeline_grid_tile_ops.dart) drawn one thread a pixel, each
// walking the ops its bin lists in order (mod.rs `binned` — every op whose
// reach meets the bin) and laying every one that reaches its pixel over
// the last by the blend family's normal composite. Laid in the shader,
// never by the hardware's blending, which a device may round its own way.
// ↩️Every pixel walked the whole stream (F-658-Q3, 12-08: `binned` has
// why).
//
// ↩️The C rasterizer's own byte-rounded premultiplied source-over was
// carried here first; it answers the question blend_composite(normal)
// answers, so it is that (관제 16:2x, CLAUDE.md absolute rule 1). The
// pixel is straight on the 16-bit scale between ops, as every engine
// pixel is (blend.wgsl, 1a ①).
//
// It is STORED straight, as every engine pixel is: the view's screen reads
// it through R1, which takes straight words, and premultiplies once as it
// lays it (lay.wgsl) — Flutter reads the screen, not the tile
// (grid-on-the-engine ⓑ, 관제 2026-11-08 16:42).
// ↩️⚠️Mine (11-05, 관제 20:29 asked it settled before the app is wired):
// stored premultiplied, by the app's one premultiply — the tile was to be
// no engine pixel another pass reads but a surface Flutter shows, and
// Flutter reads one premultiplied; a translucent run or an edge's coverage
// stored straight over the clear tile would show brighter than it is. The
// wave tile is stored so still, for that reason. ↩️Stored straight before
// that; no pixel had reached a screen yet. ↩️The wave tile is stored
// straight too since its picture reached a screen through the lay
// (wave.wgsl, 2026-11-14).
//
// Integers only, as fill.wgsl has why. A rounded rect's field is taken in
// q9 — a pixel is 512 — so a q8 box's half is a whole word and a pixel's
// centre is too; its one square root is isqrt_round.
//
// Needs shared/isqrt.wgsl, blend/blend.wgsl, shared/wide.wgsl and laid.wgsl
// before it.

struct Params {
  width: u32,
  height: u32,
  // The tile's pixel before any op, as an RGBA word: r | g<<8 | b<<16 |
  // a<<24.
  background: u32,
  // A bin's side in pixels, and how many bins a row of them holds.
  bin: u32,
  bins_across: u32,
  atlas_width: u32,
  atlas_height: u32,
  pad0: u32,
}

// A part of the batch's one plane, as the stream is (mod.rs, `GridTile::encode`).
@group(0) @binding(0) var<storage, read> params: Params;
@group(0) @binding(1) var<storage, read> ops: array<i32>;
@group(0) @binding(2) var atlas: texture_2d<u32>;
@group(0) @binding(3) var tile: texture_storage_2d<__FORMAT__, write>;
// A word a bin and one past, where its list starts here; then the lists,
// each op's first word in `ops` (mod.rs `binned`).
@group(0) @binding(4) var<storage, read> bins: array<u32>;

const OP_FILL_RECT: i32 = 1;
const OP_HLINE: i32 = 2;
const OP_VLINE: i32 = 3;
const OP_GLYPH: i32 = 4;
const OP_RRECT_FILL: i32 = 5;
const OP_RRECT_RING: i32 = 6;
const OP_GRIP: i32 = 7;
const OP_TRIANGLE_RING: i32 = 8;

// A pixel's whole width in q9, and half of it.
const ONE: i32 = 512;
const HALF: i32 = 256;

// Whether `p` lies in the box from (x, y), `w` across and `h` down.
fn inside(p: vec2<i32>, x: i32, y: i32, w: i32, h: i32) -> bool {
  return p.x >= x && p.y >= y && p.x < x + w && p.y < y + h;
}

// A rounded box in q9: its centre, its halves, and each corner's radius
// (0 = square) — top left, top right, bottom left, bottom right.
struct Field {
  centre: vec2<i32>,
  half: vec2<i32>,
  radii: vec4<i32>,
}

// The box an RRECT op at `at` states, its corners as its mask picks them,
// each held to what the box can hold.
fn field_at(at: u32) -> Field {
  let x = ops[at + 1u];
  let y = ops[at + 2u];
  let w = ops[at + 3u];
  let h = ops[at + 4u];
  let radius = min(2 * ops[at + 5u], min(w, h));
  let mask = ops[at + 6u];
  let corner = vec4<bool>(
    (mask & 1) != 0,
    (mask & 2) != 0,
    (mask & 4) != 0,
    (mask & 8) != 0,
  );
  return Field(
    vec2<i32>(2 * x + w, 2 * y + h),
    vec2<i32>(w, h),
    select(vec4<i32>(0), vec4<i32>(radius), corner),
  );
}

// The box a ring of `outer` leaves unpainted: `line` in from each side it
// strokes and `line` + 2 pixels past each side `open` leaves open, its
// corners `line` tighter, never below square. Every edge is even in q9,
// so its halves are whole.
//
// No hold to what the hole can hold, though the C rasterizer had one: the
// outer corner is held to the outer box's shorter half and each half of
// the hole is that half less `line` or more, so a corner `line` tighter
// always fits.
fn hole_of(outer: Field, line: i32, open: i32) -> Field {
  let past = line + 2 * ONE;
  let low = outer.centre - outer.half + vec2<i32>(
    select(line, -past, (open & 1) != 0),
    select(line, -past, (open & 2) != 0),
  );
  let high = outer.centre + outer.half - vec2<i32>(
    select(line, -past, (open & 4) != 0),
    select(line, -past, (open & 8) != 0),
  );
  let half = (high - low) / 2;
  return Field(low + half, half, max(outer.radii - vec4<i32>(line), vec4<i32>(0)));
}

// How much of the pixel `p` `f` covers, in q9 (512 is all of it): half a
// pixel less the centre's signed distance to the box, held to [0, 512].
fn coverage(f: Field, p: vec2<i32>) -> i32 {
  let offset = p * ONE + vec2<i32>(HALF) - f.centre;
  var radius: i32;
  if (offset.x < 0) {
    radius = select(f.radii.z, f.radii.x, offset.y < 0);
  } else {
    radius = select(f.radii.w, f.radii.y, offset.y < 0);
  }
  let reach = abs(offset) - (f.half - vec2<i32>(radius));
  let past = max(reach, vec2<i32>(0));
  // Farther past either side than the radius and half a pixel, the
  // distance is more than half a pixel: nothing is covered. The cut also
  // keeps the sum of squares below 2^32, the radius being held to 2^15
  // (mod.rs refuses a larger one).
  if (past.x > radius + HALF || past.y > radius + HALF) {
    return 0;
  }
  let square = vec2<u32>(past) * vec2<u32>(past);
  let outside = i32(isqrt_round(square.x + square.y));
  let within = min(max(reach.x, reach.y), 0);
  return clamp(HALF - (outside + within - radius), 0, ONE);
}

// How much of the pixel `p` the grip at `at` covers, in q9: the right
// triangle in its box's one corner the mask names, its legs on the box's two
// sides there and its far side from the end of one to the end of the other —
// and that corner cut by the PAPER'S circle, `radius` in from both legs and
// `bleed` wider (timeline_exposure_comma_drag_handle.dart, blockEdgeGripPath).
// Each of the three takes half a pixel less the centre's signed distance past
// it, and the pixel the least of them: where two meet, at a tip, it is the
// nearer one's.
fn grip_coverage(at: u32, p: vec2<i32>) -> i32 {
  let x = 2 * ops[at + 1u];
  let y = 2 * ops[at + 2u];
  let w = 2 * ops[at + 3u];
  let h = 2 * ops[at + 4u];
  let radius = 2 * ops[at + 5u];
  let bleed = 2 * ops[at + 6u];
  let corner = ops[at + 7u];
  let centre = p * ONE + vec2<i32>(HALF);
  // (u, v): how far in from the corner, along x and along y.
  let u = select(centre.x - x, x + w - centre.x, (corner & 10) != 0);
  let v = select(centre.y - y, y + h - centre.y, (corner & 12) != 0);
  if (u < -HALF || v < -HALF || u > w + HALF || v > h + HALF) {
    return 0;
  }
  let legs = clamp(HALF + min(u, v), 0, ONE);
  // The far side, h·u + w·v = w·h, over its length — the sum taken whole on
  // two words (shared/wide.wgsl), which a long box takes past an i32. A
  // centre half a pixel or more past it, either way, is all out or all in;
  // only nearer than that is the sum small enough to divide. The length is
  // taken of the sides shifted to under 2^15, so its squares stay in a u32:
  // a box that long loses a part in 2^15 of it.
  let shift = u32(max(i32(firstLeadingBit(u32(max(w, h)))) - 14, 0));
  let ws = u32(w) >> shift;
  let hs = u32(h) >> shift;
  let side = i32(isqrt_round(ws * ws + hs * hs) << shift);
  let sum = wide_add(wide_mul_i32(h, u), wide_mul_i32(w, v - h));
  // HALF·side stays in an i32: each side is held under 2^22 (mod.rs).
  let reach = HALF * side;
  var far = clamp(HALF - bitcast<i32>(sum.x) / side, 0, ONE);
  if (!wide_less(sum, wide(reach))) {
    far = 0;
  } else if (!wide_less(wide(-reach), sum)) {
    far = ONE;
  }
  // The round end: the circle's centre `radius` in from both legs, and how
  // far past it toward the corner the pixel's centre lies. It cuts only
  // there, where the centre is nearer the corner than the circle's both
  // ways: anywhere else the paper is square, and a corner of none cuts
  // nothing the legs keep.
  let past = max(vec2<i32>(radius) - vec2<i32>(u, v), vec2<i32>(0));
  var cut = ONE;
  if (past.x > 0 && past.y > 0) {
    let square = vec2<u32>(past) * vec2<u32>(past);
    let beyond = i32(isqrt_round(square.x + square.y)) - (radius + bleed);
    cut = clamp(HALF - beyond, 0, ONE);
  }
  return min(legs, min(far, cut));
}

// A head's TRIANGLE RING (I-185): the triangle standing in its box — its tip
// at the middle of the box's top, its foot the box's bottom — less the one
// its sides make `line` in (timeline_grid_tile_ops.dart, triangleRing).
// Folded about the box's middle, its two slant sides are one. Each side
// takes half a pixel less the centre's signed distance past it, the
// triangle the least of its sides', and the triangle a line in the same
// sides a line nearer. The slant side's sum is taken whole on two words, as
// the grip's far side's is, and shifted down until its window — half a
// pixel and the line, either way — times its length fits a word: a centre
// past that window is past both triangles' side, or inside both. Nothing
// is drawn half a pixel past its box, as a grip's is not: a flat triangle's
// foot corner is so sharp that its sides would cover a sliver of pixels
// far along the foot's line past it.
fn triangle_ring_coverage(at: u32, p: vec2<i32>) -> i32 {
  let x = 2 * ops[at + 1u];
  let y = 2 * ops[at + 2u];
  let w = 2 * ops[at + 3u];
  let h = 2 * ops[at + 4u];
  let line = 2 * ops[at + 5u];
  let half = w / 2;
  let centre = p * ONE + vec2<i32>(HALF);
  // (u, v): how far from the box's middle, and how far up from its foot.
  let u = abs(centre.x - (x + half));
  let v = y + h - centre.y;
  if (v < -HALF || v > h + HALF || u > half + HALF) {
    return 0;
  }
  // The slant side, h·u + half·v = half·h, over its length — of the sides
  // shifted to under 2^15, as the grip's is.
  let shift = u32(max(i32(firstLeadingBit(u32(max(half, h)))) - 14, 0));
  let hs = u32(h) >> shift;
  let ws = u32(half) >> shift;
  let side = i32(isqrt_round(hs * hs + ws * ws) << shift);
  let window = HALF + line;
  let k = u32(max(
    i32(firstLeadingBit(u32(window))) + i32(firstLeadingBit(u32(side))) + 2 - 30,
    0,
  ));
  let sum = wide_shr(wide_add(wide_mul_i32(h, u), wide_mul_i32(half, v - h)), k);
  let length = side >> k;
  let reach = window * length;
  var slant = 0;
  var slant_in = 0;
  if (!wide_less(wide(-reach), sum)) {
    slant = ONE;
    slant_in = ONE;
  } else if (wide_less(sum, wide(reach))) {
    let past = bitcast<i32>(sum.x) / length;
    slant = clamp(HALF - past, 0, ONE);
    slant_in = clamp(HALF - past - line, 0, ONE);
  }
  let foot = clamp(HALF + v, 0, ONE);
  let foot_in = clamp(HALF + v - line, 0, ONE);
  return min(foot, slant) - min(foot_in, slant_in);
}

// `rgba`'s alpha on the 16-bit scale times a q9 coverage, rounded half up.
fn covered(rgba: u32, c: i32) -> u32 {
  return (u32(c) * (rgba >> 24u) * 257u + u32(HALF)) >> 9u;
}

@compute @workgroup_size(8, 8)
fn grid(@builtin(global_invocation_id) id: vec3<u32>) {
  if (id.x >= params.width || id.y >= params.height) {
    return;
  }
  let p = vec2<i32>(id.xy);
  var pixel = blend_unpack8(params.background);
  let bin = (id.y / params.bin) * params.bins_across + id.x / params.bin;
  let end = bins[bin + 1u];
  // The stream is whole and every op known (mod.rs checks it before a
  // pass); the list holds where each op the bin meets starts, in order.
  for (var next = bins[bin]; next < end; next += 1u) {
    let at = bins[next];
    switch (ops[at]) {
      case OP_FILL_RECT, OP_HLINE: {
        let rgba = bitcast<u32>(ops[at + 5u]);
        if (inside(p, ops[at + 1u], ops[at + 2u], ops[at + 3u], ops[at + 4u])) {
          pixel = laid(pixel, rgba, (rgba >> 24u) * 257u);
        }
      }
      case OP_VLINE: {
        // x, y, length, thickness: the length runs down.
        let rgba = bitcast<u32>(ops[at + 5u]);
        if (inside(p, ops[at + 1u], ops[at + 2u], ops[at + 4u], ops[at + 3u])) {
          pixel = laid(pixel, rgba, (rgba >> 24u) * 257u);
        }
      }
      case OP_GLYPH: {
        // dest x, y, atlas x, y, w, h: the atlas window laid at the
        // destination, its coverage scaling the colour's alpha. Clipped to
        // the atlas here, not left to the device: WGSL lets a load outside
        // a texture return any texel inside it — a neighbour's letter.
        let rgba = bitcast<u32>(ops[at + 7u]);
        let dest = vec2<i32>(ops[at + 1u], ops[at + 2u]);
        let source = vec2<i32>(ops[at + 3u], ops[at + 4u]) + p - dest;
        let room = vec2<i32>(i32(params.atlas_width), i32(params.atlas_height));
        if (inside(p, dest.x, dest.y, ops[at + 5u], ops[at + 6u])
            && all(source >= vec2<i32>(0)) && all(source < room)) {
          let c = textureLoad(atlas, source, 0).r;
          pixel = laid(pixel, rgba, blend_mul((rgba >> 24u) * 257u, c * 257u));
        }
      }
      case OP_RRECT_FILL: {
        let rgba = bitcast<u32>(ops[at + 7u]);
        if (ops[at + 3u] > 0 && ops[at + 4u] > 0) {
          let c = coverage(field_at(at), p);
          if (c > 0) {
            pixel = laid(pixel, rgba, covered(rgba, c));
          }
        }
      }
      case OP_RRECT_RING: {
        // The box's coverage less its hole's: x, y, w, h, radius, corner
        // mask, line, open mask. A ring with no line needs no case of its
        // own: its hole is the box grown by -line, corners and all, and
        // covers every pixel at least as much as the box does.
        let rgba = bitcast<u32>(ops[at + 9u]);
        let line = 2 * ops[at + 7u];
        if (ops[at + 3u] > 0 && ops[at + 4u] > 0) {
          let box = field_at(at);
          var c = coverage(box, p);
          let hole = hole_of(box, line, ops[at + 8u]);
          if (c > 0 && hole.half.x > 0 && hole.half.y > 0) {
            c -= coverage(hole, p);
          }
          if (c > 0) {
            pixel = laid(pixel, rgba, covered(rgba, c));
          }
        }
      }
      case OP_GRIP: {
        // x, y, w, h, the paper's corner, its bleed, the corner (one mask
        // bit), rgba.
        let rgba = bitcast<u32>(ops[at + 8u]);
        if (ops[at + 3u] > 0 && ops[at + 4u] > 0) {
          let c = grip_coverage(at, p);
          if (c > 0) {
            pixel = laid(pixel, rgba, covered(rgba, c));
          }
        }
      }
      case OP_TRIANGLE_RING: {
        // x, y, w, h, line, rgba.
        let rgba = bitcast<u32>(ops[at + 6u]);
        if (ops[at + 3u] > 0 && ops[at + 4u] > 0) {
          let c = triangle_ring_coverage(at, p);
          if (c > 0) {
            pixel = laid(pixel, rgba, covered(rgba, c));
          }
        }
      }
      default: {}
    }
  }
  let packed = blend_pack8(pixel);
  // The one float step, as fill.wgsl's: k/255 stored to an 8-bit unorm
  // texel comes back k on every device.
  textureStore(tile, id.xy, unpack4x8unorm(packed));
}
