// Gradient noise: a lattice whose corners each hold a slope of their own,
// drawn any way (Perlin, "An Image Synthesizer", SIGGRAPH 1985), and between
// them what those slopes come to, eased from one to the next by
// 6t^5 - 15t^4 + 10t^3 (Perlin, "Improving Noise", 2002). Two sides of it are
// the plane's, and the third is time. What fx Fractal Noise is made of; the
// app's file has why its slopes are not the twelve of 2002.
//
// One is drawn by where its corner stands (drawn.wgsl) where Perlin looks it
// up in a table of 256: the lattice does not come round.
//
// ⛔NO NOISE IS DEFINED HERE — the app makes the words (`core/
// gradient_noise.dart`, which runs the same steps over the one pixel the
// eyedropper reads), and `effects::perlin_holds` holds them to what the sums
// here do. A noise is two of its host's, read through
//   fn perlin_word(at: u32) -> u32
// :
//   0  the moment, in 2^-16ths of a cell of time
//   1  how many of those come round, 65536 where none do: a moment of 32 bits
//      comes round there by itself
// and a lattice thirteen of its table's, read through
//   fn table_word(at: u32) -> u32
// from the one its first is:
//   0…11  the cells a pixel across, a pixel down and the first one lie at,
//         across and then down, each in 2^-32ths of one, its low word first
//   12    how far on in time it is, in 2^-16ths of a cell
//
// 🚨INTEGERS ALONE, so a cloud is the same on any device, whoever draws it.
//
// Needs effects/drawn.wgsl and shared/wide.wgsl.

fn perlin_entry(at: u32) -> Wide {
  return Wide(table_word(at), table_word(at + 1u));
}

// `v` pixels of `each` cells: what is past 2^32 of those comes round.
fn perlin_steps(each: Wide, v: i32) -> Wide {
  let word = bitcast<u32>(v);
  let steps = wide_by_u32(each, word);
  return Wide(steps.x, steps.y - select(0u, each.x, v < 0));
}

// Where along one side of its lattice the pixel at `at` lies.
fn perlin_side(entries: u32, at: vec2<i32>) -> Wide {
  let across = perlin_steps(perlin_entry(entries), at.x);
  let down = perlin_steps(perlin_entry(entries + 2u), at.y);
  return wide_add(wide_add(across, down), perlin_entry(entries + 4u));
}

fn perlin_come_round(cell: u32) -> u32 {
  let round = perlin_word(1u);
  return select(cell, cell - round, cell >= round);
}

// 6t^5 - 15t^4 + 10t^3 of `part` of 65536, each: under one all the way, and
// within eleven of what it is. ⛔Not its powers rounded: their product with
// what is in the brackets would be past a word.
fn perlin_faded(part: vec3<u32>) -> vec3<u32> {
  let square = (part * part) >> vec3<u32>(16u);
  let cube = (square * part) >> vec3<u32>(16u);
  return (cube * (655360u + 6u * square - 15u * part)) >> vec3<u32>(16u);
}

// 30t^2 (1 - t)^2 of `part` of 65536, each: how steep that is there.
fn perlin_steep(part: vec3<u32>) -> vec3<u32> {
  let both = (part * (65536u - part)) >> vec3<u32>(16u);
  return (15u * ((both * both) >> vec3<u32>(8u))) >> vec3<u32>(7u);
}

// As much of `value`, under 2^21, as `share` of 65536 is — twice it at the
// most —, the nearest whole one: in two parts, the whole of it being past a
// word.
fn perlin_shared(value: i32, share: u32) -> i32 {
  let by = bitcast<i32>(share);
  let low = ((value & 255) * by + 32768) >> 8u;
  return ((value >> 8u) * by + low) >> 8u;
}

fn perlin_between(a: vec2<i32>, b: vec2<i32>, way: u32) -> vec2<i32> {
  return a + vec2<i32>(perlin_shared(b.x - a.x, way), perlin_shared(b.y - a.y, way));
}

// The slope that a `number` says, 8192 to one: five quarters of 1 - p^2 across
// and of 2p - p^2 down, a quarter round to within a sixteenth of a circle, to
// any of the four sides, and of 9/16 on in time or back.
//
// ⛔Neither five quarters nor five halves is a product of five shifted down:
// an Adreno 740 shifts the five (shared/no_product_shifted_down.rs).
fn perlin_slope(number: u32) -> vec3<i32> {
  let part = bitcast<i32>(number >> 19u);
  let square = (part * part) >> 13u;
  let bent = square + (square >> 2u);
  let way = vec3<i32>(10240 - bent, 2 * part + (part >> 1u) - bent, 5760);
  let back = (vec3<u32>(number) & vec3<u32>(1u << 16u, 1u << 17u, 1u << 18u)) != vec3<u32>(0u);
  return select(way, -way, back);
}

// How far it has risen `far` from its corner, 65536 to one.
fn perlin_risen(slope: vec3<i32>, far: vec3<i32>) -> i32 {
  return (slope.x * far.x + slope.y * far.y + slope.z * far.z + 4096) >> 13u;
}

// The two that are drawn for the corner `node`.
fn perlin_corner(node: vec3<u32>, far: vec3<i32>) -> vec2<i32> {
  let drawn = drawn_numbers(node);
  return vec2<i32>(
    perlin_risen(perlin_slope(drawn.x), far),
    perlin_risen(perlin_slope(drawn.y), far),
  );
}

fn perlin_row(node: vec3<u32>, far: vec3<i32>, way: u32) -> vec2<i32> {
  let next = perlin_corner(node + vec3<u32>(1u, 0u, 0u), far - vec3<i32>(65536, 0, 0));
  return perlin_between(perlin_corner(node, far), next, way);
}

fn perlin_plane(node: vec3<u32>, far: vec3<i32>, way: vec3<u32>) -> vec2<i32> {
  let below = perlin_row(node + vec3<u32>(0u, 1u, 0u), far - vec3<i32>(0, 65536, 0), way.x);
  return perlin_between(perlin_row(node, far, way.x), below, way.y);
}

// Where a pixel lies on a lattice: the corner before it, how far past that,
// and the corner after it in time.
struct PerlinPlace {
  node: vec3<u32>,
  part: vec3<u32>,
  next: vec3<u32>,
}

// Where the pixel at `at` lies on the lattice at `first` in the table.
fn perlin_place(first: u32, at: vec2<i32>) -> PerlinPlace {
  let across = perlin_side(first, at);
  let down = perlin_side(first + 6u, at);
  let moment = perlin_word(0u) + table_word(first + 12u);
  let now = perlin_come_round(moment >> 16u);
  return PerlinPlace(
    vec3<u32>(across.y, down.y, now),
    vec3<u32>(across.x >> 16u, down.x >> 16u, moment & 0xffffu),
    vec3<u32>(across.y, down.y, perlin_come_round(now + 1u)),
  );
}

// The two noises there, 65536 to one: about nothing, a quarter off it, and
// seldom past a half.
fn perlin_at(first: u32, at: vec2<i32>) -> vec2<i32> {
  let place = perlin_place(first, at);
  let far = bitcast<vec3<i32>>(place.part);
  let way = perlin_faded(place.part);
  let here = perlin_plane(place.node, far, way);
  return perlin_between(here, perlin_plane(place.next, far - vec3<i32>(0, 0, 65536), way), way.z);
}

// A noise, and how steep it is across and down a cell: of `a` and `b`, `way`
// between them.
fn perlin_tilted(a: vec3<i32>, b: vec3<i32>, way: u32) -> vec3<i32> {
  return a + vec3<i32>(
    perlin_shared(b.x - a.x, way),
    perlin_shared(b.y - a.y, way),
    perlin_shared(b.z - a.z, way),
  );
}

fn perlin_tilted_corner(node: vec3<u32>, far: vec3<i32>) -> vec3<i32> {
  let slope = perlin_slope(drawn_numbers(node).x);
  return vec3<i32>(perlin_risen(slope, far), slope.xy << vec2<u32>(3u));
}

fn perlin_tilted_row(node: vec3<u32>, far: vec3<i32>, way: vec3<u32>, steep: vec3<u32>) -> vec3<i32> {
  let here = perlin_tilted_corner(node, far);
  let next = perlin_tilted_corner(node + vec3<u32>(1u, 0u, 0u), far - vec3<i32>(65536, 0, 0));
  return perlin_tilted(here, next, way.x) + vec3<i32>(0, perlin_shared(next.x - here.x, steep.x), 0);
}

fn perlin_tilted_plane(node: vec3<u32>, far: vec3<i32>, way: vec3<u32>, steep: vec3<u32>) -> vec3<i32> {
  let here = perlin_tilted_row(node, far, way, steep);
  let below = perlin_tilted_row(node + vec3<u32>(0u, 1u, 0u), far - vec3<i32>(0, 65536, 0), way, steep);
  return perlin_tilted(here, below, way.y) + vec3<i32>(0, 0, perlin_shared(below.x - here.x, steep.y));
}

// How steep the first noise is there, across a cell and down one, 65536 to
// one a cell: what lies between its corners told by its own derivative, as
// Perlin's ease of 2002 has one at every place.
fn perlin_slopes_at(first: u32, at: vec2<i32>) -> vec2<i32> {
  let place = perlin_place(first, at);
  let far = bitcast<vec3<i32>>(place.part);
  let way = perlin_faded(place.part);
  let steep = perlin_steep(place.part);
  let here = perlin_tilted_plane(place.node, far, way, steep);
  let next = perlin_tilted_plane(place.next, far - vec3<i32>(0, 0, 65536), way, steep);
  return perlin_tilted(here, next, way.z).yz;
}
