// Six numbers that a corner of a lattice holds, each about nothing, 65536
// from the least to the most, and going on in time: from one drawn for it to
// the next, eased as Perlin's noise is (perlin.wgsl) — each corner in a time
// of its own, by the plane's golden ratio (Roberts, "The Unreasonable
// Effectiveness of Quasirandom Sequences", 2018), for all at rest at once
// would show. What fx Cell Pattern's points stand by, and the lines of fx
// Focus Lines and Speed Lines.
//
// 🚨STEP FOR STEP WITH THE APP'S `core/wandered_numbers.dart`.
//
// Needs effects/drawn.wgsl and effects/perlin.wgsl.

struct Wandered {
  one: vec3<i32>,
  other: vec3<i32>,
}

fn wandered_between(here: vec3<u32>, next: vec3<u32>, way: u32) -> vec3<i32> {
  let by = bitcast<vec3<i32>>(next) - bitcast<vec3<i32>>(here);
  return bitcast<vec3<i32>>(here) - 32768 + vec3<i32>(
    perlin_shared(by.x, way),
    perlin_shared(by.y, way),
    perlin_shared(by.z, way),
  );
}

fn wandered(node: vec2<u32>) -> Wandered {
  let moment = perlin_word(0u) + ((node.x * 49471u + node.y * 37345u) & 0xffffu);
  let now = perlin_come_round(moment >> 16u);
  let here = drawn_numbers(vec3<u32>(node, now));
  let next = drawn_numbers(vec3<u32>(node, perlin_come_round(now + 1u)));
  let way = perlin_faded(vec3<u32>(moment & 0xffffu)).x;
  let high = vec3<u32>(16u);
  return Wandered(
    wandered_between(here >> high, next >> high, way),
    wandered_between(here & vec3<u32>(0xffffu), next & vec3<u32>(0xffffu), way),
  );
}
