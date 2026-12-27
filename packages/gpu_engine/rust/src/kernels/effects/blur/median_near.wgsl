// fx Median of a small square (median.rs): what median.wgsl puts, in one
// pass — each pixel's middle found a bit at a time, by how many of the
// square's lie under it.
//
// A workgroup is 16 by 16 pixels, and holds what their squares read: its
// first eight bits a word a pixel, and the eight past them another — of a
// clear one, which has no colour, a white, under nothing that is tried.
//
// Needs held.wgsl and median_span.wgsl before it.

// The paper; how far a square reaches, and whether the alpha is a channel
// as the others are, not the pixel's own.
@group(0) @binding(3) var<uniform> near: array<vec4<u32>, 2>;

const NEAR_SIDE: i32 = 16;
// 16 and 8 either side, squared: the farthest a square reaches here
// (median.rs's NEAREST).
const NEAR_HELD: u32 = 1024u;

var<workgroup> near_bytes: array<u32, NEAR_HELD>;
var<workgroup> near_past: array<u32, NEAR_HELD>;

fn near_four(word: u32) -> vec4<u32> {
  return (vec4<u32>(word) >> vec4<u32>(0u, 8u, 16u, 24u)) & vec4<u32>(255u);
}

// Whether the pixel held at `i` is not clear.
fn near_shows(i: i32) -> bool {
  return ((near_bytes[i] | near_past[i]) >> 24u) != 0u;
}

fn near_word(four: vec4<u32>) -> u32 {
  return four.x | (four.y << 8u) | (four.z << 16u) | (four.w << 24u);
}

@compute @workgroup_size(16, 16)
fn near_run(
  @builtin(workgroup_id) id: vec3<u32>,
  @builtin(local_invocation_id) here: vec3<u32>,
  @builtin(local_invocation_index) index: u32,
) {
  let reach = i32(near[1].x);
  let side = NEAR_SIDE + 2 * reach;
  let first = vec2<i32>(held.grid_x0, held.grid_y0) + vec2<i32>(held_group(id).xy) * NEAR_SIDE;
  let corner = first - vec2<i32>(reach);
  for (var i = i32(index); i < side * side; i = i + NEAR_SIDE * NEAR_SIDE) {
    let at = corner + vec2<i32>(i % side, i / side);
    var pixel = vec4<u32>(0u);
    if (held_tile_word(at.x, at.y) >= 0) {
      pixel = held_straight(at.x, at.y);
    }
    pixel = select(pixel, vec4<u32>(65535u, 65535u, 65535u, 0u), pixel.w == 0u);
    near_bytes[i] = near_word(pixel >> vec4<u32>(8u));
    near_past[i] = near_word(pixel & vec4<u32>(255u));
  }
  workgroupBarrier();
  let place = vec2<i32>(here.xy);
  let at = first + place;
  let own = (place.y + reach) * side + place.x + reach;
  let own_alpha = ((near_bytes[own] >> 24u) << 8u) | (near_past[own] >> 24u);
  let with_alpha = near[1].y != 0u;
  var put = vec4<u32>(0u);
  if ((own_alpha != 0u) | with_alpha) {
    let paper = vec4<i32>(near[0]);
    let across = median_span(at.x, reach, paper.x, paper.z) - vec2<i32>(corner.x);
    let down = median_span(at.y, reach, paper.y, paper.w) - vec2<i32>(corner.y);
    var shown = 0u;
    for (var y = down.x; y < down.y; y = y + 1) {
      for (var x = across.x; x < across.y; x = x + 1) {
        shown += select(0u, 1u, near_shows(y * side + x));
      }
    }
    let lines = u32((across.y - across.x) * (down.y - down.x));
    let rank = (max(vec4<u32>(shown, shown, shown, lines), vec4<u32>(1u)) - 1u) / 2u;
    var middle = vec4<u32>(0u);
    for (var bit = 128u; bit > 0u; bit = bit >> 1u) {
      let tried = middle + vec4<u32>(bit);
      var under = vec4<u32>(0u);
      for (var y = down.x; y < down.y; y = y + 1) {
        for (var x = across.x; x < across.y; x = x + 1) {
          under += select(vec4<u32>(0u), vec4<u32>(1u), near_four(near_bytes[y * side + x]) < tried);
        }
      }
      middle = select(middle, tried, rank >= under);
    }
    var count = vec4<u32>(0u);
    var sum = vec4<u32>(0u);
    for (var y = down.x; y < down.y; y = y + 1) {
      for (var x = across.x; x < across.y; x = x + 1) {
        let i = y * side + x;
        let same = (near_four(near_bytes[i]) == middle) & (vec4<bool>(near_shows(i)) | vec4<bool>(false, false, false, true));
        count += select(vec4<u32>(0u), vec4<u32>(1u), same);
        sum += select(vec4<u32>(0u), near_four(near_past[i]), same);
      }
    }
    let made = (middle << vec4<u32>(8u)) | ((sum + count / 2u) / count);
    let alpha = select(own_alpha, made.w, with_alpha);
    put = vec4<u32>(blend_mul(made.x, alpha), blend_mul(made.y, alpha), blend_mul(made.z, alpha), alpha);
  }
  held_write(at.x, at.y, put);
}
