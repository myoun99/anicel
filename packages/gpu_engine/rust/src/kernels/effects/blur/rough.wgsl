// fx Roughen Edges: a picture eaten into from its edges, as far as clouds say
// at each pixel (clouds.wgsl) — a shape whose surface a noise moves, told by
// how deep within it a place lies (Perlin and Hoffert, "Hypertexture",
// SIGGRAPH 1989).
//
// What the op before put (put.wgsl) is how deep each pixel lies (depth.wgsl),
// and the picture the source (held_straight).
//
// ⛔NOTHING IS DEFINED HERE — the app makes the words
// (`core/rough_edge.dart`): clouds.wgsl's nine, and then
//   9    how much a pixel of depth is: an edge itself lies half of one deep
//   10   how much deeper it is eaten where the clouds are white
//   11   over how much of a depth it goes from gone to there
//   12…14 a colour, straight, that lies where it is gone
// all depths of the 16-bit scale, as what was put is; and its first, whether
// what is eaten stays, and the rest goes (1), and whether that colour lies
// where it is gone (2), or nothing does.
//
// Needs shared/wide.wgsl, effects/drawn.wgsl, effects/perlin.wgsl,
// effects/toned.wgsl, effects/clouds.wgsl, shared/tile.wgsl,
// blend/blend.wgsl, held.wgsl and put.wgsl.

const ROUGH_TURNED: u32 = 1u;
const ROUGH_COLOURED: u32 = 2u;

struct Rough {
  how: u32,
  // put.wgsl's three.
  from_x: u32,
  from_y: u32,
  put_tiles: u32,
  words: array<vec4<u32>, 4>,
}

@group(0) @binding(3) var<uniform> rough: Rough;
@group(0) @binding(5) var<storage, read> rough_table: array<u32>;

fn law_word(at: u32) -> u32 {
  return rough.words[at / 4u][at % 4u];
}

fn table_word(at: u32) -> u32 {
  return rough_table[at];
}

@compute @workgroup_size(8, 8)
fn rough_run(@builtin(global_invocation_id) here: vec3<u32>) {
  let place = vec2<u32>(rough.from_x, rough.from_y) + held_id(here).xy;
  if (!put_in_grid(place)) {
    return;
  }
  let x = held.grid_x0 + i32(place.x);
  let y = held.grid_y0 + i32(place.y);
  let own = held_straight(x, y);
  let pixel = law_word(9u);
  let over = law_word(11u);
  let depth = put_read(x, y, rough.put_tiles).w;
  // No cloud reaches one that lies deeper than all of them eat.
  var grey = 0u;
  if (depth < pixel / 2u + law_word(10u) + over) {
    grey = clouds_grey(vec2<i32>(x, y));
  }
  let eaten = pixel / 2u + blend_mul(grey, law_word(10u));
  // At most 65535 · 65535 and a half of it, both here and below.
  let past = i32(depth) - i32(eaten) + i32(over / 2u);
  let left = (u32(clamp(past, 0, i32(over))) * W_ONE + over / 2u) / over;
  // What is left of a pixel is of all of it: one that is partly covered is no
  // fainter till less is left than that.
  let covered = max(min(depth, pixel), 1u);
  let kept = blend_mul(own.w, min((left * pixel + covered / 2u) / covered, W_ONE));
  let stays = select(kept, own.w - kept, (rough.how & ROUGH_TURNED) != 0u);
  let gone = select(0u, own.w - stays, (rough.how & ROUGH_COLOURED) != 0u);
  let colour = vec3<u32>(law_word(12u), law_word(13u), law_word(14u));
  held_write(x, y, vec4<u32>(
    blend_mul(own.x, stays) + blend_mul(colour.x, gone),
    blend_mul(own.y, stays) + blend_mul(colour.y, gone),
    blend_mul(own.z, stays) + blend_mul(colour.z, gone),
    stays + gone,
  ));
}
