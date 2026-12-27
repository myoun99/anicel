// fx Find Edges: a line where a picture changes, as dark as what lies on the
// one side of it is unlike what lies on the other — or, light on black, as
// bright.
//
// How unlike is told of all of a colour at once, by the way along which it
// changes most (Di Zenzo, "A note on the gradient of a multi-image", 1986):
// of how much each of its parts changes across and down, the greater root of
//   [ Σ across²       Σ across · down ]
//   [ Σ across · down         Σ down² ]
// The parts are OKLab's three (in_lab.wgsl), by which two colours lie as far
// apart as they look unlike, and how opaque it is: where a drawing ends there
// is a line too, whatever its colour. Each change is taken of the eight round
// a pixel by Scharr's weights, three, ten and three ("Optimale Operatoren in
// der digitalen Bildverarbeitung", 2000), which find a slope as steep
// whichever way it runs. The alpha is kept.
//
// ↩️Till 2026-12-28 each of red, green and blue had a line of its own, by
// Sobel's eight over what is premultiplied, no darker than the pixel is
// opaque: what After Effects 2027's had been seen to do, but for the eight
// themselves said by no source (🗣️유저 12-28: every such effect set up anew —
// card effects-made-our-own-way-Q1).
//
// Its words: the paper's left, top, right and bottom; whether the lines are
// light; how many times as dark as the two sides are unlike a line is.
//
// Needs round.wgsl before it, and what in_lab.wgsl puts before the op.

// All of a part, as its changes are summed: their squares, four parts' and
// two ways', together under 2^32.
const EDGES_WHOLE_BITS: u32 = 14u;

// How much the picture's four parts change, of its eight weighed: sixteen
// times as much on the 16-bit scale, the two colours' a half of the alpha up.
fn edges_change(by: vec4<i32>) -> vec4<i32> {
  let up = by.w / 2;
  return (by - vec4<i32>(0, up, up, 0) + 32) >> vec4<u32>(20u - EDGES_WHOLE_BITS);
}

// √(x² + y²), each under 2^31, right to a part in 2^14.
fn edges_long(x: i32, y: i32) -> u32 {
  let far = vec2<u32>(abs(vec2<i32>(x, y)));
  let down = max(firstLeadingBit(max(far.x, far.y) | 1u), 14u) - 14u;
  let near = far >> vec2<u32>(down);
  return isqrt_round(near.x * near.x + near.y * near.y) << down;
}

fn edges_16(pixel: vec4<u32>, at: vec2<i32>) -> vec4<u32> {
  var across = vec4<i32>(0);
  var down = vec4<i32>(0);
  for (var y = -1; y <= 1; y++) {
    for (var x = -1; x <= 1; x++) {
      let beside = vec4<i32>(round_seen(at + vec2<i32>(x, y), at));
      across += beside * (x * (10 - 7 * abs(y)));
      down += beside * (y * (10 - 7 * abs(x)));
    }
  }
  let a = edges_change(across);
  let d = edges_change(down);
  let of_across = dot(a, a);
  let of_down = dot(d, d);
  let most = (u32(of_across + of_down) + edges_long(of_across - of_down, 2 * dot(a, d))) >> 1u;
  let steep = min((isqrt_round(most) * law_word(5u)) << (16u - EDGES_WHOLE_BITS), 65535u);
  let shown = select(65535u - steep, steep, law_word(4u) == 1u);
  return vec4<u32>(vec3<u32>(shown), pixel.w);
}
