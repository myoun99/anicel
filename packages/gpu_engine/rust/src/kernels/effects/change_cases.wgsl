// The colour change run on cases a test hands in — the GPU half of
// `change_tests.rs`, appended to change.wgsl there. A case is a change's
// twelve words, then the straight pixel on the 16-bit scale as two words
// (blend_pack16's); two words come out.

@group(0) @binding(0) var<storage, read> unused: array<u32>;
@group(0) @binding(1) var<storage, read> cases: array<u32>;
@group(0) @binding(2) var<storage, read_write> results: array<u32>;

var<private> change_from: u32;

fn change_word(at: u32) -> u32 {
  return cases[change_from + at];
}

@compute @workgroup_size(64)
fn run_changes(@builtin(global_invocation_id) id: vec3<u32>) {
  let i = id.x;
  if (i * 2u + 1u >= arrayLength(&results) || arrayLength(&unused) == 0u) {
    return;
  }
  change_from = i * 14u;
  let pixel = blend_unpack16(vec2<u32>(change_word(12u), change_word(13u)));
  let pair = blend_pack16(change_16(pixel));
  results[i * 2u] = pair.x;
  results[i * 2u + 1u] = pair.y;
}
