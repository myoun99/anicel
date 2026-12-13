// A sheet's halving (sheet.rs): each texel of a level the mean of the two
// by two under it on the level above, a byte rounded once — premultiplied,
// as the sheet holds them, so a texel of nothing adds nothing. A side of
// odd texels takes its last one again past its edge.
//
// Over the box of the level it makes alone: the texels the box under it
// changed reach no others.

struct Halved {
  // The box of the level made, [left, top) and its texels across and
  // down.
  left: u32,
  top: u32,
  across: u32,
  down: u32,
}

@group(0) @binding(0) var<uniform> halved: Halved;
@group(0) @binding(1) var above: texture_2d<f32>;
@group(0) @binding(2) var made: texture_storage_2d<__FORMAT__, write>;

@compute @workgroup_size(8, 8)
fn halve(@builtin(global_invocation_id) id: vec3<u32>) {
  if (id.x >= halved.across || id.y >= halved.down) {
    return;
  }
  let at = vec2<u32>(halved.left + id.x, halved.top + id.y);
  let last = textureDimensions(above) - vec2<u32>(1u);
  var sum = vec4<u32>(0u);
  for (var k = 0u; k < 4u; k++) {
    let under = min(at * 2u + vec2<u32>(k & 1u, k >> 1u), last);
    sum += vec4<u32>(round(textureLoad(above, under, 0) * 255.0));
  }
  textureStore(made, at, vec4<f32>((sum + vec4<u32>(2u)) / 4u) / 255.0);
}
