// What a quadrilateral and a cut to one read of an outline (mod.rs's
// Outline and Paint): the coverage an outline leaves a pixel, and the
// colour a quadrilateral lays there — the composite's walk
// (composite.wgsl) and the screen's draws (drawn.wgsl) both, from a step
// laid as the plan lays a quadrilateral's or a cut's (mod.rs `quad_step`).
//
// Needs blend/blend.wgsl and shared/wide.wgsl before it, and a host
// binding the words as `plan`: the composite's plan, or a draw's record.

// Half a pixel on the scale an outline's distance comes out on, Q.38 — a
// Q.8 offset times a Q.30 normal (mod.rs's Outline) —, and less half.
const OUTLINE_HALF: Wide = Wide(0u, 32u);
const OUTLINE_LESS_HALF: Wide = Wide(0u, 0xffffffe0u);

// What an edge at distance `d` inside its line covers of a pixel:
// clamp(½ + d, 0, 1) as a byte, rounded — whole from half a pixel in,
// nothing from half a pixel out.
fn edge_cover(d: Wide) -> u32 {
  if (!wide_less(d, OUTLINE_HALF)) {
    return 255u;
  }
  if (!wide_less(OUTLINE_LESS_HALF, d)) {
    return 0u;
  }
  // Under 2^24: 255 times it stays a u32.
  let share = wide_shr(wide_add(d, OUTLINE_HALF), 14u).x;
  return (share * 255u + 0x800000u) >> 24u;
}

// The coverage the outline at plan word `at` leaves pixel (x, y) (mod.rs's
// Outline): nothing past the pixels it may cover, all of each pixel it
// covers whole, and between the two the least its four edges leave — each
// its anchor and its normal into the shape, the pixel's centre measured
// from the one along the other.
//
// 🔬THE PIXELS IT COVERS WHOLE ARE READ AS SUCH, NO EDGE SUMMED (card
// playback-over-green-frames-is-slow-on-the-tab, 2026-12-13): mod.rs's
// Outline::inner says where, by these sums — each two products of 64 bits
// made of 32, which a tablet's GPU pays for at every pixel of every cut a
// screen's stack lays. The Galaxy Tab S9: a playback's stack 39.6 → 29.3
// ms, its outlines' share 14.8 → 4.8 ms. No byte changes.
fn outline_cover(at: u32, x: i32, y: i32) -> u32 {
  let left = bitcast<i32>(plan[at]);
  let top = bitcast<i32>(plan[at + 1u]);
  if (x < left || y < top || x >= bitcast<i32>(plan[at + 2u]) || y >= bitcast<i32>(plan[at + 3u])) {
    return 0u;
  }
  if (x >= bitcast<i32>(plan[at + 20u]) && y >= bitcast<i32>(plan[at + 21u])
    && x < bitcast<i32>(plan[at + 22u]) && y < bitcast<i32>(plan[at + 23u])) {
    return 255u;
  }
  let centre = vec2<i32>(x, y) * 256 + 128;
  var cover = 255u;
  for (var edge = at + 4u; edge < at + 20u && cover != 0u; edge += 4u) {
    let apart = centre - vec2<i32>(bitcast<i32>(plan[edge]), bitcast<i32>(plan[edge + 1u]));
    let d = wide_add(
      wide_mul_i32(bitcast<i32>(plan[edge + 2u]), apart.x),
      wide_mul_i32(bitcast<i32>(plan[edge + 3u]), apart.y),
    );
    cover = min(cover, edge_cover(d));
  }
  return cover;
}

// floor(n / d) for d > 0.
fn floor_over(n: i32, d: i32) -> i32 {
  return n / d - select(0, 1, n % d < 0);
}

// What the quadrilateral of step `at` lays at pixel (x, y) (mod.rs's
// Paint): its light colour, or its dark one where the checker's cell the
// pixel's centre falls in has an odd column + row — a colour being a
// checker of no cell.
fn quad_colour(at: u32, x: i32, y: i32) -> vec4<u32> {
  let cell = bitcast<i32>(plan[at + 3u]);
  var colour = plan[at + 1u];
  if (cell > 0) {
    let centre = vec2<i32>(x, y) * 256 + 128;
    let column = floor_over(centre.x - bitcast<i32>(plan[at + 4u]), cell);
    let row = floor_over(centre.y - bitcast<i32>(plan[at + 5u]), cell);
    colour = select(colour, plan[at + 2u], ((column + row) & 1) != 0);
  }
  return blend_unpack8(colour);
}
