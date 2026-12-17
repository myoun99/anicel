// The colour matrix run on cases a test hands in — the GPU half of
// `matrix_tests.rs`, appended to matrix.wgsl there. A case is two words:
// where its matrix starts in `matrices`, and the straight RGBA8 word —
// or, for matrix_16's own, three: the matrix, then the straight pixel on
// the 16-bit scale as two words (blend_pack16's), and two words out.

@group(0) @binding(0) var<storage, read> matrices: array<u32>;
@group(0) @binding(1) var<storage, read> cases: array<u32>;
@group(0) @binding(2) var<storage, read_write> results: array<u32>;

fn matrix_word(at: u32) -> u32 {
  return matrices[at];
}

@compute @workgroup_size(64)
fn run_matrices(@builtin(global_invocation_id) id: vec3<u32>) {
  let i = id.x;
  if (i >= arrayLength(&results)) {
    return;
  }
  results[i] = matrix_rgba8(cases[i * 2u], cases[i * 2u + 1u]);
}

// The word widened to the 16-bit scale (blend_unpack8), through
// matrix_16, and each channel stored back as a byte (blend_to8).
@compute @workgroup_size(64)
fn run_matrices_widened(@builtin(global_invocation_id) id: vec3<u32>) {
  let i = id.x;
  if (i >= arrayLength(&results)) {
    return;
  }
  let shown = matrix_16(cases[i * 2u], blend_unpack8(cases[i * 2u + 1u]));
  results[i] = blend_to8(shown.x) | (blend_to8(shown.y) << 8u)
    | (blend_to8(shown.z) << 16u) | (blend_to8(shown.w) << 24u);
}

@compute @workgroup_size(64)
fn run_matrices_16(@builtin(global_invocation_id) id: vec3<u32>) {
  let i = id.x;
  if (i * 2u + 1u >= arrayLength(&results)) {
    return;
  }
  let pixel = blend_unpack16(vec2<u32>(cases[i * 3u + 1u], cases[i * 3u + 2u]));
  let pair = blend_pack16(matrix_16(cases[i * 3u], pixel));
  results[i * 2u] = pair.x;
  results[i * 2u + 1u] = pair.y;
}
