// Pixels through tables, on cases a test hands in — the GPU half of
// `tables_tests.rs`, appended to tables.wgsl there. The first 512 words are
// the tables; a case is the straight pixel on the 16-bit scale as two words
// (blend_pack16's), then whether it shows where it is clear, and twice
// whether its colour is counted in whole bytes; two words come out.

@group(0) @binding(0) var<storage, read> tables: array<u32>;
@group(0) @binding(1) var<storage, read> cases: array<u32>;
@group(0) @binding(2) var<storage, read_write> results: array<u32>;

fn table_word(at: u32) -> u32 {
  return tables[at];
}

@compute @workgroup_size(64)
fn run_tables(@builtin(global_invocation_id) id: vec3<u32>) {
  let i = id.x;
  if (i * 2u + 1u >= arrayLength(&results)) {
    return;
  }
  let pixel = blend_unpack16(vec2<u32>(cases[i * 3u], cases[i * 3u + 1u]));
  let pair = blend_pack16(tables_16(pixel, (cases[i * 3u + 2u] & 1u) == 1u, cases[i * 3u + 2u] > 1u));
  results[i * 2u] = pair.x;
  results[i * 2u + 1u] = pair.y;
}
